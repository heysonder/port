"""One measured Deadlock run on Port or on CrossOver, for comparing the two.

    python3 -B scripts/dev/versus.py <port27|crossover> <label> [--replay NAME] [--dwell 15] [--warmup 40] [--video FILE] [key=value ...]

The game is started by that product's own Steam, as its Play button starts it (a game started any other way gets no
DLSS, on either product). That Steam must be open and signed in. Everything else goes through the game's remote
console: a private Midtown match of twelve bots, the camera following each bot in turn for --dwell seconds, and the
game's own frame logger (cl_showfps 4) running over exactly that tour. So both sides are measured by the same code,
inside the game. With --replay NAME no match is played: the recording build/dev/versus/NAME.dem of one (made with
tv_record) is played back from 90 s in, paused until the measurement starts, so every run on either side draws the
very same fight; live matches pick new heroes each time and differ by 20 fps from one to the next. key=value pairs change video settings for this run (mat_viewportscale=1, say).

Keeps, in build/dev/versus/<time>-<label>/: the game's frame histogram, its console log, the video settings it ended
with, a picture before and after the tour, and result.json. One line a run is added to build/dev/versus/results.jsonl.
Needs the screen unlocked and awake; it stops if it is not.
"""
import json
import os
import re
import shutil
import socket
import struct
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "build/dev/versus"
POLICY = "/Applications/Xcode.app/Contents/Developer/usr/bin/gamepolicyctl"
NOISY = ("mediaanalysisd", "photoanalysisd", "ANECompilerService", "mds_stores", "mdworker", "backupd", "softwareupdated", "XProtect")


class Console:
    """The game's remote console (-vconport)."""

    def __init__(self):
        self.socket = socket.create_connection(("127.0.0.1", 29000), timeout=3)
        self.socket.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.pending = b""

    def send(self, text):
        body = text.encode() + b"\0"
        self.socket.sendall(b"CMND" + struct.pack(">IHH", 0x00D40000, 12 + len(body), 0) + body)

    def read(self, seconds):
        lines, end = [], time.time() + seconds
        self.socket.settimeout(0.05)
        while time.time() < end:
            try:
                data = self.socket.recv(65536)
            except socket.timeout:
                continue
            if not data:
                raise RuntimeError("The game closed its console.")
            self.pending += data
            while len(self.pending) >= 12:
                size = struct.unpack(">I", self.pending[6:10])[0]
                if size < 12 or len(self.pending) < size:
                    break
                packet, self.pending = self.pending[:size], self.pending[size:]
                if packet[:4] == b"PRNT":
                    lines.append(packet[40:].rstrip(b"\0").decode("utf8", "replace").strip())
        return lines


class TextConsole:
    """The game's plain-text console (-netconport): CS2 ignores commands sent to the other one."""

    def __init__(self):
        self.socket = socket.create_connection(("127.0.0.1", 29001), timeout=3)
        self.socket.settimeout(0.05)

    def send(self, text):
        self.socket.sendall(text.encode() + b"\n")

    def read(self, seconds):
        data, end = b"", time.time() + seconds
        while time.time() < end:
            try:
                data += self.socket.recv(65536)
            except socket.timeout:
                continue
        return data.decode("utf8", "replace").splitlines()


def sh(*args, **more):
    return subprocess.run(args, capture_output=True, text=True, errors="replace", timeout=more.pop("timeout", 30), **more).stdout


def busiest():
    rows = []
    for line in sh("/bin/ps", "-Ao", "pcpu=,comm=", "-r").splitlines()[:8]:
        share, _, name = line.strip().partition(" ")
        rows.append((float(share), name.strip().replace("\\", "/").rsplit("/", 1)[-1][:40]))
    return rows


def histogram(path):
    """The game's "Frame Rate, Number of Frames" table: frames at each whole frame rate."""
    table = {}
    for line in path.read_text(errors="replace").splitlines():
        row = re.fullmatch(r"\s*(\d+),\s*(\d+),\s*[\d.]+\s*", line)
        if row and int(row[2]):
            table[int(row[1])] = int(row[2])
    return table


def low(table, share):
    """The frame rate that the slowest `share` of frames fall at or below."""
    total, seen = sum(table.values()), 0
    for rate in sorted(table):
        seen += table[rate]
        if seen >= total * share:
            return rate


def main():
    args = sys.argv[1:]
    if len(args) < 2 or args[0] not in ("port27", "crossover"):
        raise SystemExit(__doc__)
    stack, label, rest = args[0], args[1], args[2:]
    option = lambda name, default: type(default)(rest[rest.index(name) + 1]) if name in rest else default
    dwell, warmup = option("--dwell", 15.0), option("--warmup", 40.0)
    base = Path(option("--video", str(OUT / "video-deadlock.txt")))
    replay = option("--replay", "")
    film, stops = option("--film", ""), option("--stops", 12)   # --film FILE: record the game's window during the tour; such a run is not a measurement
    cs2 = "--cs2" in rest   # Counter-Strike 2 in place of Deadlock; replay only
    if cs2 and not replay:
        raise SystemExit("--cs2 needs --replay.")
    changes = dict(item.split("=", 1) for item in rest if "=" in item and not item.startswith("--"))

    os.environ["DEADLOCK_STACK"] = stack
    sys.path.insert(0, str(ROOT / "scripts/dev/deadlock"))
    import capture

    if "CGSSessionScreenIsLocked" in sh("/usr/sbin/ioreg", "-n", "Root", "-d1"):
        raise SystemExit("The screen is locked. Unlock it first.")
    ps = capture.processes()
    app, exe, mod, video_name, level, start_tick = ("730", "cs2.exe", capture.STEAM / "steamapps/common/Counter-Strike Global Offensive/game/csgo", "cs2_video.txt", "de_dust2", 3840) if cs2 else \
        ("1422450", "deadlock.exe", capture.GAME / "citadel", "video.txt", "dl_midtown", 5760)
    if capture.executables(ps, exe):
        raise SystemExit("The game is already open.")
    if not any(str(capture.SERVER) in cmd and "wineserver" in cmd for cmd in ps.values()):
        raise SystemExit(f"Open Steam in {'CrossOver' if stack == 'crossover' else 'Port'} and sign in first.")

    folder = OUT / f"{datetime.now():%m%d-%H%M%S}-{label}"
    folder.mkdir(parents=True)
    say = lambda text: print(f"{datetime.now():%H:%M:%S} {label}: {text}", flush=True)
    awake = subprocess.Popen(["/usr/bin/caffeinate", "-d", "-i", "-u", "-w", str(os.getpid())])

    # Wait for macOS's own background work to finish rather than measure beside it.
    for _ in range(24):
        loud = [row for row in busiest() if row[0] > 40 and row[1].startswith(NOISY)]
        if not loud:
            break
        time.sleep(5)
    before = busiest()

    # The same video settings on both sides. The game throws them away unless they name the card it sees.
    text = base.read_text()
    card = {} if cs2 else {"DeviceID": "26287" if stack == "crossover" else "10370"}
    for key, value in {**card, **{k if k.endswith("ID") else "setting." + k: v for k, v in changes.items()}}.items():
        text, count = re.subn(rf'("{re.escape(key)}"\s+)"[^"]*"', lambda m: m[1] + f'"{value}"', text)
        if count != 1:
            raise SystemExit(f"No {key} in {base.name}.")
    videos = list((capture.STEAM / "userdata").glob(f"*/{app}/local/cfg/{video_name}"))
    for video in videos:
        video.write_text(text)

    # The match is loaded as the game starts, by its own startup file. Loaded later, from the hideout, the bots
    # stand in their base all match (Steam swallows "+exec" and "+map" on its command line, so they cannot go there).
    auto = mod / "cfg/autoexec.cfg"
    if auto.exists():
        raise SystemExit(f"{auto} exists; not replacing it.")
    auto.write_text("fps_max 0\n" if replay else "fps_max 0\nexec citadel_botmatch_practice_6v6\nmap dl_midtown\n")
    if replay and not (mod / f"{replay}.dem").exists():
        shutil.copy(OUT / f"{replay}.dem", mod / f"{replay}.dem")
    import atexit
    atexit.register(lambda: auto.unlink(missing_ok=True))

    info = capture.metadata()
    env = capture.environment(info["Chip"])
    quiet = dict(env=env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    log = mod / "console.log"
    started = time.time()
    subprocess.Popen(capture.command(capture.STEAM / "steam.exe" if stack == "crossover" else "steam.exe", "-applaunch", app,
                                     "-insecure", "-condebug", "-novid", "-vconport", "29000", *(["-netconport", "29001"] if cs2 else [])),
                     cwd=capture.STEAM, start_new_session=True, **quiet)

    def logged(word, timeout, what, after=""):
        end = time.time() + timeout
        while time.time() < end:
            if log.is_file() and log.stat().st_mtime > started and word in (lambda t: t.rpartition(after)[2] if after in t and after else ("" if after else t))(log.read_text(errors="replace")):
                return time.time()
            time.sleep(1)
        raise SystemExit(f"{label}: {what} did not happen in {timeout} s.")

    if replay:
        logged("execing server_default.cfg" if cs2 else 'Loading map "dl_hideout"', 300, "the game reaching its menu")
        match = time.time()
    else:
        logged('Loading map "dl_midtown"', 300, "the game starting")
        match = logged("(GameInProgress)", 180, "the bot match starting", after='Loading map "dl_midtown"')
        say("match started")
    console = None
    for _ in range(40):
        try:
            console = TextConsole() if cs2 else Console()
            break
        except OSError:
            time.sleep(1)
    if not console:
        raise SystemExit(f"{label}: no remote console.")
    pid = next(iter(capture.executables(capture.processes(), exe)), None)
    time.sleep(12 if cs2 else 6)
    # The game in front, as when someone plays it: macOS treats a game behind another app differently.
    sh("/usr/bin/osascript", "-e", f'tell application "System Events" to set frontmost of (first process whose unix id is {pid}) to true')
    if stack == "crossover" and not cs2:   # "Graphics Driver Out-of-Date": Ignore. A click that lands on nothing when it is not showing.
        size = sh(*capture.command(capture.INPUT, "size"), env=env).split()
        if len(size) == 2 and size[0].isdigit():
            subprocess.run(capture.command(capture.INPUT, "click", int(size[0]) * 527 // 1000, int(size[1]) * 596 // 1000), timeout=20, **quiet)
    time.sleep(2)

    console.send("fps_max 0")
    console.read(4)
    def heard(word, timeout, what):
        end = time.time() + timeout
        while time.time() < end:
            if any(word in line for line in console.read(1)):
                return
        raise SystemExit(f"{label}: {what} did not happen in {timeout} s.")

    if replay:
        console.send(f"playdemo {replay}")
        heard("Demo Skipping finished" if cs2 else "GameInProgress", 120, "the replay loading")
        console.read(10)
        console.send("demo_pause")
        console.read(1)
        console.send(f"demo_gototick {start_tick}")
        heard("Demo Skipping finished" if cs2 else "GameInProgress", 60, "the replay jumping to its start point")
        console.read(6)
        if cs2:
            console.send("spec_mode 2")
        console.send("spec_next")
        console.read(4)
        say("replay ready")
    else:
        console.send("changeteam 1")
        console.read(4)
        console.send("spec_next")
        console.read(max(1, match + warmup - time.time()))
    front = (re.search(r'"([^"]*)"', sh("/usr/bin/lsappinfo", "info", "-only", "name", sh("/usr/bin/lsappinfo", "front").strip())) or ["", "unknown"])[1]
    mode = re.sub(r"\x1b\[[0-9;]*m", "", sh(POLICY, "game-mode", "status")).splitlines()[:1] if os.access(POLICY, os.X_OK) else ["unknown"]
    subprocess.run(["/usr/sbin/screencapture", "-x", str(folder / "before.png")])
    console.read(3)

    table = mod / "prof_de_dust2.csv" if cs2 else mod / "addons/prof_dl_midtown.csv"
    heroes = []
    camera = None
    if film:
        Path(film + ".stop").unlink(missing_ok=True)
        camera = subprocess.Popen([str(OUT / "recorder"), str(pid), film, film + ".stop"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        while "FIRST" not in camera.stdout.readline():
            if camera.poll() is not None:
                raise SystemExit(f"{label}: the recorder did not start.")
        console.read(1)
    if replay:
        console.send("demo_resume")
    if not film:   # the logger prints across the picture
        console.send("cl_showfps 4")
    begin = time.time()
    for stop in range(stops):
        heroes += re.findall(r'VMDL Camera Pose Success! "models/[^"]*/([^/"]+)\.vmdl"', "\n".join(console.read(dwell)))
        if stop < stops - 1:
            console.send("spec_next")
    console.send("cl_showfps 0")
    window = time.time() - begin
    if camera:
        Path(film + ".stop").touch()
        camera.wait(timeout=60)
        Path(film + ".stop").unlink(missing_ok=True)
        console.send("quit")
        for _ in range(25):
            time.sleep(1)
            if not capture.executables(capture.processes(), exe):
                break
        else:
            os.kill(pid, 9)
        say(f"filmed {window:.0f} s")
        return
    console.read(2)
    subprocess.run(["/usr/sbin/screencapture", "-x", str(folder / "after.png")])
    for picture in ("before.png", "after.png"):
        sh("/usr/bin/sips", "-Z", "1600", str(folder / picture))
    if not table.is_file() or table.stat().st_mtime < begin:
        raise SystemExit(f"{label}: the game wrote no frame log.")
    shutil.copy(table, folder / "frames.csv")
    shutil.copy(log, folder / "console.log")
    for video in videos:
        shutil.copy(video, folder / f"video-{video.parents[3].name}.txt")
    if stack == "port27":
        shutil.copy(capture.HOME / "Logs/steam.log", folder / "port-steam.log")
    console.send("quit")
    for _ in range(25):
        time.sleep(1)
        if not capture.executables(capture.processes(), exe):
            break
    else:
        os.kill(pid, 9)
    awake.terminate()

    frames = histogram(folder / "frames.csv")
    count = sum(frames.values())
    words = (folder / "console.log").read_text(errors="replace")
    kept = [re.sub(r"\s+", " ", video.read_text()).strip() == re.sub(r"\s+", " ", text).strip() for video in videos]
    result = {
        "label": label, "stack": stack, "folder": str(folder), "date": datetime.fromtimestamp(begin).isoformat(timespec="seconds"),
        "window_s": round(window, 2), "frames": count, "fps": round(count / window, 2),
        "fps_by_game_clock": round(count / sum(n / rate for rate, n in frames.items() if rate), 2),
        "low_1pct": low(frames, 0.01), "low_01pct": low(frames, 0.001), "slowest": min(frames),
        "under_60_pct": round(100 * sum(n for rate, n in frames.items() if rate < 60) / count, 2),
        "under_30_pct": round(100 * sum(n for rate, n in frames.items() if rate < 30) / count, 2),
        "replay": replay, "bots_fight": bool(replay) or "Unknown command: citadel_bot_attack_enemies" not in words and "dl_hideout" not in words,
        "game": "cs2" if cs2 else "deadlock",
        "dlss": "not in this game" if cs2 else "available" if "UPSCALER_NVIDIA_DLSS is not available" not in words else "NOT available, fell back",
        "metalfx_setup_logged": "MetalFX setup" in (folder / "port-steam.log").read_text(errors="replace") if stack == "port27" else None,
        "settings_kept": all(kept), "settings_changed": changes, "front_app": front, "game_mode": mode[0] if mode else "",
        "heroes_followed": heroes, "match_seconds_at_start": round(begin - match, 1), "dwell_s": dwell,
        "busiest_before": before, "info": {**info, "Game build": (re.search(r'"buildid"\s+"(\d+)"', (capture.STEAM / f"steamapps/appmanifest_{app}.acf").read_text()) or ["", "?"])[1]}, "histogram": frames,
    }
    (folder / "result.json").write_text(json.dumps(result, indent=1))
    with (OUT / ("filmed.jsonl" if film else "results.jsonl")).open("a") as lines:
        lines.write(json.dumps({k: v for k, v in result.items() if k != "histogram"}) + "\n")
    say(f"{result['fps']:.1f} fps over {window:.0f} s ({count} frames), 1% low {result['low_1pct']}, 0.1% low {result['low_01pct']}, "
        f"under 60 fps {result['under_60_pct']}%, DLSS {result['dlss']}, bots fight {result['bots_fight']}, settings kept {all(kept)}, front {front}, {mode[0] if mode else ''}")


if __name__ == "__main__":
    main()
