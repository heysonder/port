"""Run from the repository root with python3 scripts/dev/deadlock."""
import argparse
import csv
import json
from pathlib import Path
import re
import statistics
import tempfile
from datetime import datetime

from capture import collect
from pacing import console_for, legacy, load_hud, run, stats, windows

HERE = Path(__file__).resolve().parent
DEV = HERE.parents[2] / "build.noindex/dev"
REPORTS = DEV / "deadlock-reports"
SCHEMA = "port.deadlock.1"


def new_folder():
    REPORTS.mkdir(parents=True, exist_ok=True)
    return Path(tempfile.mkdtemp(prefix=datetime.now().strftime("%Y%m%d-%H%M%S-"), dir=REPORTS))


def passes(args, samples, console, info, label):
    if len(samples) != args.passes:
        raise ValueError(f"Only {len(samples)} complete passes. Reduce --seconds or --passes.")
    info.update({"Warmup": f"{args.warmup} s", "Pass length": f"{args.seconds} s"})
    return [run(label if len(samples) == 1 else f"{label} · {i}", frames, console, info, label)
            for i, frames in enumerate(samples, 1)]


def read_runs(args, path):
    if path.is_dir() and (path / "results.txt").exists():
        return legacy(path)
    if path.suffix == ".log":
        batches, info = load_hud(path, args.pid)
        console = console_for(path, batches[-1].end)
        anchor = console.spectate if console.ready else batches[0].end
        info["Window"] = "From Spectate" if console.ready else "From first HUD batch"
        samples = windows(batches, anchor + args.warmup * 1000, args.seconds, args.passes)
        return passes(args, samples, console, info, path.stem)
    data = json.loads(((path / "report.json") if path.is_dir() else path).read_text())
    if data["schema"] != SCHEMA:
        raise ValueError(f"Unknown report schema in {path}.")
    for item in data["runs"]:
        item["metrics"] = stats(item["frames"])
    return data["runs"]


def write(folder, runs, focus=None, reference=None, live=False):
    if not runs:
        raise ValueError("No completed measurements.")
    names = [item["name"] for item in runs]
    data = json.dumps(dict(schema=SCHEMA, runs=runs, focus=names.index(focus) if focus else 0,
                           reference=names.index(reference) if reference else -1), separators=(",", ":"), allow_nan=False)
    (folder / "report.json").write_text(data, encoding="utf-8")
    template = (HERE / "report.html").read_text(encoding="utf-8").replace("/*SCRIPT*/", (HERE / "report.js").read_text())
    (folder / "index.html").write_text(template.replace("/*REPORT*/", data.replace("<", r"\u003c")), encoding="utf-8")
    with (folder / "summary.csv").open("w", newline="") as summary, (folder / "frames.csv").open("w", newline="") as frames:
        table, raw = csv.writer(summary), csv.writer(frames)
        table.writerow(["run", *runs[0]["metrics"]])
        raw.writerow(["run", "frame", "elapsed_ms", "interval_ms", "gpu_ms", "hud_memory_mb", "approx_unix_ms"])
        print(f"{'Run':25}  Avg FPS   1% low   P99 ms   >25 ms/min   Frames")
        for item in runs:
            name, m = item["name"], item["metrics"]
            print(f"{name[:25]:25}  {m['fps']:7.1f}  {m['low1']:7.1f}  {m['p99']:7.2f}  {m['longPerMin']:11.1f}  {m['frames']:7}")
            cell = "'" + name if name.lstrip().startswith(("=", "-", "+", "@")) else name
            table.writerow([cell, *m.values()])
            elapsed = 0
            for i, (interval, gpu, mb, wall) in enumerate(item["frames"], 1):
                elapsed += interval
                raw.writerow([cell, i, round(elapsed, 3), interval, gpu, mb, wall])
    for label in dict.fromkeys(item["series"] for item in runs if item["series"]):
        group = [item["metrics"] for item in runs if item["series"] == label]
        if len(group) > 1:
            lows = [m["low1"] for m in group]
            print(f"{label} median across {len(group)} passes   {statistics.median(m['fps'] for m in group):.1f} FPS"
                  f"   {statistics.median(lows):.1f} FPS 1% low   range {min(lows):.1f}–{max(lows):.1f}")
    print(f"\n{folder / 'index.html'}")
    if live:
        (folder / "capture.done").touch()


def main(argv=None):
    parser = argparse.ArgumentParser(description="Deadlock frame pacing for Port. Only run starts a game.")
    modes = parser.add_subparsers(dest="command", required=True)
    for key, help_text in [
        ("report", "Read saved logs or combine results. Defaults to the old benchmark folder."),
        ("capture", "Measure an open game through Port’s FPS counter. No game controls."),
        ("run", "Start a private Midtown bot match through Wine. Choose Spectate once."),
    ]:
        cmd = modes.add_parser(key, help=help_text, description=help_text)
        if key == "report":
            cmd.add_argument("paths", nargs="*", type=Path, help="Legacy folder, report folder, report.json or raw HUD .log")
            cmd.add_argument("--pid", type=int, help="Filter a raw HUD log to one process")
            cmd.add_argument("--focus", help="Run name to display first")
            cmd.add_argument("--reference", help="Run name to compare against")
            cmd.add_argument("--recent", type=int, help="Combine the latest N completed live captures")
        else:
            cmd.add_argument("--label", default=key, help="Configuration name, e.g. baseline")
        cmd.add_argument("--warmup", type=int, default=30, help="Seconds discarded before the first pass (default 30)")
        cmd.add_argument("--seconds", type=int, default=60, help="Measured seconds per pass (default 60)")
        cmd.add_argument("--passes", type=int, default=1 if key == "report" else 3,
                         help="Consecutive passes, default 3 live or 1 for a raw log")
    args = parser.parse_args(argv)
    if args.warmup < 0 or args.seconds < 1 or args.passes < 1:
        parser.error("Use nonnegative warmup and positive seconds and passes.")
    if args.command == "report":
        runs = []
        if args.recent is not None:
            if args.paths or args.recent < 1:
                parser.error("--recent takes a positive count and no input paths.")
            done = sorted(REPORTS.glob("*/capture.done"), key=lambda p: p.stat().st_mtime_ns)
            if len(done) < args.recent:
                parser.error(f"Found only {len(done)} completed live captures.")
            args.paths = [marker.parent for marker in done[-args.recent:]]
        for index, path in enumerate(args.paths or [DEV / "deadlock-bench"], 1):
            group = read_runs(args, path)
            names = {old["name"] for old in runs}
            if any(item["name"] in names for item in group):
                for item in group:
                    item["name"] += f" ({index})"
                    if item["series"]:
                        item["series"] += f" ({index})"
            runs.extend(group)
        if args.recent and args.recent > 1:
            args.focus = args.focus or group[0]["name"]
            args.reference = args.reference or runs[0]["name"]
        write(new_folder(), runs, args.focus, args.reference)
    else:
        if not re.fullmatch(r"[\w][\w .+-]{0,47}", args.label):
            parser.error("Use a short label starting with a letter or number.")
        folder = new_folder()
        print(f"Results in {folder}", flush=True)
        samples, console, info = collect(args, folder)
        write(folder, passes(args, samples, console, info, args.label), live=True)
        if args.command == "run":
            print("Measurement complete. You can quit the game normally.")
