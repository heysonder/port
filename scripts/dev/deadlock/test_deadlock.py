"""No Wine, game, live process inspection or network needed."""
import contextlib
from datetime import datetime
import io
import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import benchmark
import capture
from pacing import Console, hud, legacy, stats, windows

HERE = Path(__file__).resolve().parent
ARCHIVE = HERE.parents[2] / "build.noindex/dev/deadlock-bench"


def line(second, pid=239):
    return f"2026-12-16 22:51:{second:02d}.100 wine[{pid}:420] metal-HUD: 50,1,2048" + ",20,6.25" * 50 + "\n"


class Timing(unittest.TestCase):
    def test_hud(self):
        self.assertIsNone(hud(line(1), 123))
        self.assertIsNone(hud("unrelated"))
        self.assertEqual(hud(line(1)).frames[-1][:3], [20, 6.25, 2048])
        for bad in ["nan", "inf", "?", "-1", ""]:
            with self.assertRaises(ValueError):
                hud(line(1).replace("6.25", bad, 1))

    def test_percentiles(self):
        m = stats([[10, 7, 2048, 0]] * 990 + [[30, 8, 2048, 0]] * 9 + [[130, 55, 2048, 0]])
        self.assertEqual((m["p99"], m["p999"], m["shortGPU"]), (30, 130, 9))
        self.assertEqual(m["slow1"], 25)
        self.assertAlmostEqual(m["low1"], 1000 / 30)
        self.assertEqual((m["peakGiB"], m["over25"], m["over50"], m["over100"]), (2, 10, 1, 1))

    def test_cutoff_and_passes(self):
        batches = [hud(line(i)) for i in range(10)]
        a, b = windows(batches, batches[3].end - 50, 3, 2)
        self.assertEqual(a[0], batches[4].frames[0])
        self.assertEqual(b[-1], batches[9].frames[-1])
        self.assertEqual((len(a), len(b)), (150, 150))
        self.assertEqual(windows(batches[:-1], batches[3].end, 3, 2), [a])
        with self.assertRaises(ValueError):
            windows([batches[0], batches[4]], 0, 3, 1)

    def test_scene(self):
        console = Console()
        for msg in ["[CommandLine] +exec citadel_botmatch_practice_6v6", 'Loading map "dl_midtown"',
                    "Citadel HLTV Director, Entering game state: 7 (GameInProgress)"]:
            console.feed("12/16 22:51:00 " + msg, 2026)
        self.assertFalse(console.ready)
        console.feed("12/16 22:51:01 Player [0]Sample changing team 0->1 in game mode 0", 2026)
        self.assertTrue(console.ready)
        console.feed("12/16 22:51:01 Player [0]Sample changing team 1->2 in game mode 0", 2026)
        self.assertFalse(console.ready)

    @unittest.skipUnless((ARCHIVE / "results.txt").exists(), "No local benchmark archive")
    def test_existing_logs(self):
        runs = {r["name"]: r for r in legacy(ARCHIVE)}
        self.assertTrue(runs)
        if "base2" in runs and runs["base2"]["metrics"]["frames"] == 4778:
            r = runs["base2"]
            self.assertEqual((r["metrics"]["over25"], r["metrics"]["shortGPU"]), (20, 19))
            self.assertTrue(any(e.get("exclusive") == 239.87 for e in r["events"]))


class Capture(unittest.TestCase):
    def test_process_filter(self):
        ps = {1: r"C:\Games\Deadlock\deadlock.exe -novid", 2: r"steam.exe -silent",
              3: r"C:\Steam\steamwebhelper.exe C:\Steam\steam.exe", 4: "grep deadlock.exe",
              5: r"D:\My Games\game\DEADLOCK.exe", 6: "deadlock.exe"}
        self.assertEqual(capture.executables(ps, "deadlock.exe"), [1, 5, 6])
        self.assertEqual(capture.executables(ps, "steam.exe"), [2])

    def test_tail(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "test"
            p.write_text("old\npartial")
            stream = capture.Tail(p)
            self.assertEqual(list(stream.lines()), ["old"])
            with p.open("a") as output:
                output.write(" data\n")
            self.assertEqual(list(stream.lines()), ["partial data"])
            p.write_text("new\n")
            self.assertEqual(list(stream.lines()), ["new"])

    def replay(self, mode):
        args = SimpleNamespace(command=mode, warmup=2, seconds=2, passes=3)
        with tempfile.TemporaryDirectory() as tmp, contextlib.ExitStack() as stack:
            root = Path(tmp)
            steam = root / "Logs/steam.log"
            console = root / "citadel/console.log"
            binary = root / "bin/win64/deadlock.exe"
            for path in [steam, console, binary]:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.touch()
            steam.write_text(line(0))
            log = root / "game.log" if mode == "run" else steam
            ps = {1: f"{root}/wine/bin/wineserver", 2: "steam.exe"}
            if mode == "capture":
                ps[239] = r"C:\game\deadlock.exe"
            for name, value in [("GAME", root), ("ENGINE", root), ("HOME", root),
                                ("processes", lambda: ps), ("metadata", lambda: {"Chip":"test"}),
                                ("environment", lambda chip: {})]:
                stack.enter_context(patch.object(capture, name, value))
            second = 0

            def step(_):
                nonlocal second
                second += 1
                if second == 1:
                    console.write_text("".join("12/16 22:51:01 "+s+"\n" for s in [
                        "[CommandLine] +exec citadel_botmatch_practice_6v6", 'Loading map "dl_midtown"',
                        "Citadel HLTV Director, Entering game state: 7 (GameInProgress)",
                        "Player [0]Sample changing team 0->1 in game mode 0"]))
                with log.open("a") as stream:
                    if mode == "capture":
                        stream.write(line(second, 333))
                    stream.write(line(second))

            launch = stack.enter_context(patch.object(capture.subprocess, "Popen"))
            clock = stack.enter_context(patch.object(capture, "time"))
            clock.time.side_effect = lambda: datetime(datetime.now().year, 12, 16, 22, 51, second).timestamp()
            clock.sleep.side_effect = step
            stack.enter_context(contextlib.redirect_stdout(io.StringIO()))
            samples, scene, info = capture.collect(args, root)
            self.assertEqual([len(x) for x in samples], [100]*3)
            if mode == "run":
                self.assertTrue(scene.ready)
                self.assertIn("-insecure", launch.call_args.args[0])
                self.assertEqual(launch.call_count, 1)
            else:
                launch.assert_not_called()

    def test_attached(self):
        self.replay("capture")

    def test_offline(self):
        self.replay("run")

    def test_report(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            log = path / "baseline.log"
            log.write_text("".join(line(i) for i in range(9)))
            with patch.object(benchmark, "REPORTS", path), contextlib.redirect_stdout(io.StringIO()):
                benchmark.main(["report", str(log), "--warmup", "2", "--seconds", "2", "--passes", "3"])
            out = next(path.glob("*/report.json"))
            data = json.loads(out.read_text())
            self.assertEqual(len(data["runs"]), 3)
            self.assertEqual(len((out.parent/"frames.csv").read_text().splitlines()), 301)
            self.assertNotIn("/*REPORT*/", (out.parent/"index.html").read_text())
            with patch.object(benchmark, "REPORTS", path), contextlib.redirect_stdout(io.StringIO()):
                benchmark.main(["report", str(out), str(out.parent)])
            self.assertEqual(len(list(path.glob("*/index.html"))), 2)

    def test_recent(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(benchmark, "REPORTS", Path(tmp)), \
                contextlib.redirect_stdout(io.StringIO()):
            fake_data = ([hud(line(1)).frames], Console(), {})
            with patch.object(benchmark, "collect", return_value=fake_data):
                for label in ("before", "after"):
                    benchmark.main(["capture", "--label", label, "--passes", "1", "--seconds", "1"])
            benchmark.main(["report", "--recent", "2"])
            merged = next(f for f in Path(tmp).glob("*/report.json") if not (f.parent/"capture.done").exists())
            data = json.loads(merged.read_text())
            self.assertEqual([r["name"] for r in data["runs"]], ["before", "after"])
            self.assertEqual((data["focus"], data["reference"]), (1, 0))
