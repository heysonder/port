"""Explicit live modes. Never stop a process or edit a game or Port file. Input is sent only when
DEADLOCK_CLICK=1 asks for Spectate to be clicked.

DEADLOCK_STACK picks what run starts the game with: port (Iridium 26, the default), port27 (Iridium 27)
or crossover (CrossOver's own Wine and the bottle CX_BOTTLE names, Steam by default)."""
import hashlib
import json
import os
from pathlib import Path
import platform
import plistlib
import re
import subprocess
import time
from datetime import datetime

from pacing import Console, Measurement, hud

HOME = Path(os.getenv("PORT_HOME") or Path.home() / "Library/Application Support/Port").expanduser().absolute()
STACK = os.getenv("DEADLOCK_STACK", "port")
ENGINE = Path(os.getenv("PORT_ENGINE") or HOME / ("Iridium" if (HOME / "Iridium").is_dir() else "Engine")).absolute()
PREFIX = HOME / "Cellar"
WINE = ENGINE / "wine/bin/wine"
SERVER = ENGINE / "wine"   # the running wineserver's path starts with this
D3D = ENGINE / "d3dmetal"
BOTTLE = os.getenv("CX_BOTTLE", "Steam")
if STACK == "port27":
    ENGINE = Path(os.getenv("PORT_ENGINE") or HOME / "Iridium 27").absolute()
    PREFIX, WINE, SERVER, D3D = HOME / "Cellar 27", ENGINE / "bin/wine", ENGINE, ENGINE / "lib/d3dmetal"
elif STACK == "crossover":
    APP = next((p for p in [Path.home() / "Applications/CrossOver.app", Path("/Applications/CrossOver.app")] if p.is_dir()), Path("/Applications/CrossOver.app"))
    ENGINE = APP / "Contents/SharedSupport/CrossOver"
    PREFIX = Path.home() / "Library/Application Support/CrossOver/Bottles" / BOTTLE
    WINE, SERVER, D3D = ENGINE / "bin/wine", ENGINE, ENGINE / "lib64/apple_gptk"
elif STACK != "port":
    raise SystemExit("DEADLOCK_STACK is port, port27 or crossover.")
STEAM = PREFIX / "drive_c/Program Files (x86)/Steam"
GAME = STEAM / "steamapps/common/Deadlock/game"
INPUT = Path(__file__).resolve().parents[3] / "build/dev/wininput.exe"
OPTIONS = ["-insecure", "-condebug", "-novid", "+fps_max", "0",
           "+exec", "citadel_botmatch_practice_6v6", "+map", "dl_midtown"]


def setting(name):
    return (HOME / "Settings" if (HOME / "Settings").is_dir() else HOME) / name


def read(path):
    return path.read_text(errors="replace").strip() if path.is_file() else ""


def digest(path):
    if not path.is_file():
        return "Missing"
    signature = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            signature.update(block)
    return signature.hexdigest()[:12]


def system(*args):
    return subprocess.check_output(args, text=True, errors="replace", timeout=10).strip()


def conditions():
    """What else could move the numbers: power, heat, and how busy the Mac already was."""
    power = system("/usr/bin/pmset", "-g", "batt").splitlines()[0]
    heat = system("/usr/bin/pmset", "-g", "therm")
    limit = re.search(r"CPU_Speed_Limit\s*=\s*(\d+)", heat)
    return {
        "Power": "Adapter" if "AC Power" in power else "Battery",
        "Low Power Mode": "On" if re.search(r"lowpowermode\s+1", system("/usr/bin/pmset", "-g")) else "Off",
        "CPU speed limit": f"{limit[1]}%" if limit else "None reported",
        "Load before start": system("/usr/sbin/sysctl", "-n", "vm.loadavg").strip("{} "),
        "Display": "; ".join(re.findall(r"Resolution: (.+)", system("/usr/sbin/system_profiler", "SPDisplaysDataType")))[:80],
    }


def build():
    manifest = read(STEAM / "steamapps/appmanifest_1422450.acf")
    found = re.search(r'"buildid"\s+"(\d+)"', manifest)
    return found[1] if found else "Unknown"


def metadata():
    common = {
        "Chip": system("/usr/sbin/sysctl", "-n", "machdep.cpu.brand_string"),
        "macOS": platform.mac_ver()[0],
        "Game build": build(),
        "Game binary": digest(GAME / "bin/win64/deadlock.exe"),
        "Video profiles": ", ".join(sorted(digest(p) for p in (STEAM / "userdata").glob("*/1422450/local/cfg/video.txt"))) or "Unknown",
        **conditions(),
    }
    if STACK == "crossover":
        conf = read(PREFIX / "cxbottle.conf")
        value = lambda key: (re.search(rf'^"{key}"\s*=\s*"([^"]*)"', conf, re.M) or [None, "Unset"])[1]
        plist = plistlib.loads((APP / "Contents/Info.plist").read_bytes())
        d3d = D3D / "external/D3DMetal.framework/Resources/Info.plist"
        return {**common,
                "CrossOver": plist.get("CFBundleShortVersionString", "Unknown"),
                "D3DMetal": plistlib.loads(d3d.read_bytes()).get("CFBundleShortVersionString", "Unknown") if d3d.is_file() else "Missing",
                "Graphics backend": value("CX_GRAPHICS_BACKEND").replace("Unset", "Auto"),
                "MSync": value("WINEMSYNC"), "Wine code": "Intel, through Rosetta"}
    if STACK == "port27":
        return {**common,
                "Engine on disk": read(ENGINE / "version.txt")[:60] or "Unversioned",
                "D3DMetal": digest(ENGINE / "lib/external/libd3dshared.dylib"),
                "MetalFX file": "Listed" if "Deadlock" in read(setting("MetalFX.txt")).splitlines() else "Unlisted",
                "Wine code": "Apple silicon"}
    return {
        **common,
        "Engine on disk": read(ENGINE / "version.txt")[:60] or "Unversioned",
        "winemac.so": digest(ENGINE / "wine/lib/wine/x86_64-unix/winemac.so"),
        "D3DMetal": digest(D3D / "external/libd3dshared.dylib"),
        "Blur file": read(setting("MotionBlur.txt"))[:32] or "Unset",
        "MetalFX file": "Listed" if "Deadlock" in read(setting("MetalFX.txt")).splitlines() else "Unlisted",
        "Retina marker": read(HOME / "Cellar/.port-retina")[:8] or "Unknown",
    }


def graphics_card(chip):
    # Same device selection as GraphicsCard.swift. Keeps the game's auto quality stable.
    devices = plistlib.loads(subprocess.check_output(
        ["/usr/sbin/ioreg", "-a", "-r", "-d", "1", "-c", "AGXAccelerator"], timeout=10))
    cores = next((d["gpu-core-count"] for d in devices if isinstance(d.get("gpu-core-count"), int)), 8)
    generation = re.search(r"\bM(\d+)", chip)
    score = cores * [4, 4, 4.6, 5.7, 7.5, 8][min(int(generation[1]), 5) if generation else 1]
    for limit, device, model in [(100, "2507", 3050), (180, "2882", 4060), (320, "2786", 4070), (float("inf"), "2704", 4080)]:
        if score < limit:
            return f"0x{device};{chip} (NVIDIA GeForce RTX {model})"


HUD = dict(MTL_HUD_ENABLED="1", MTL_HUD_LOG_ENABLED="1", MTL_HUD_ELEMENTS="fps",
           MTL_HUD_ALIGNMENT="topleft", MTL_HUD_SCALE="0.1", MTL_HUD_OPACITY="0.8")


def environment(chip):
    env = os.environ.copy()
    settings = json.loads(read(setting("Settings.json")) or "{}")
    fullscreen = settings.get("fullScreen", "belowNotch")
    if STACK == "crossover":
        # CrossOver's launcher works the rest out from the bottle, as it does for its own Steam.
        env.update(HUD, SteamAppId="1422450", SteamGameId="1422450")
        return env
    if STACK == "port27":
        # Engine.environment27, with Apple's overlay as the frame-rate counter and the add-on loaded as Port loads it.
        env.update(
            HUD, WINEPREFIX=str(PREFIX), WINEDEBUG="-all", WINEMSYNC="1", MVK_CONFIG_LOG_LEVEL="0", USER="port",
            WINEDLLOVERRIDES="winemenubuilder.exe=d;winedbg.exe=d;d3d10,d3d11,d3d12,d3d12core,dxgi=b",
            WINEDLLPATH=str(D3D), PORT_WINE_DIRECT3D_FOR="launcher.exe",
            DYLD_FALLBACK_LIBRARY_PATH=f"{ENGINE}/lib:{ENGINE}/lib/external:/usr/lib",
            D3DM_DEVICE_REVISION="0xa1", SteamAppId="1422450", SteamGameId="1422450",
            PORT_MOTION_BLUR_FILE=str(setting("MotionBlur.txt")), PORT_METALFX_FILE=str(setting("MetalFX.txt")),
            PORT_GPU=env.get("PORT_GPU") or graphics_card(chip),
        )
        companion = Path("/Applications/Port.app/Contents/Frameworks/companion.dylib")
        if companion.is_file() and not os.getenv("DEADLOCK_NO_COMPANION"):
            env.update(DYLD_INSERT_LIBRARIES=str(companion), PORT_GAME_IDS=str(setting("GameIDs.txt")),
                       PORT_ICONS=str(HOME / "Artwork/Icons"), PORT_SESSIONS=str(HOME / "Logs/Sessions 27"))
            if settings.get("recordsFreezes", True):
                env["PORT_RECORD_FREEZES"] = "1"
        if os.getenv("DEADLOCK_SPACE"):   # 1 whole screen, 2 below the notch: tries the other without changing Port's setting
            env["PORT_FULLSCREEN_SPACE"] = os.environ["DEADLOCK_SPACE"]
        elif fullscreen != "desktop":
            env["PORT_FULLSCREEN_SPACE"] = "1" if fullscreen == "wholeScreen" else "2"
        return env
    env.update(
        WINEPREFIX=str(HOME / "Cellar"), WINEDEBUG="-all", WINEMSYNC="1", MVK_CONFIG_LOG_LEVEL="0",
        WINEDLLOVERRIDES="winemenubuilder.exe=d;winedbg.exe=d;vulkan-1=b", WINEDLLPATH=str(D3D / "wine"),
        CX_APPLEGPTK_LIBD3DSHARED_PATH=str(D3D / "external/libd3dshared.dylib"),
        DYLD_FALLBACK_LIBRARY_PATH=f"{ENGINE}/wine/lib:{D3D}/external:/usr/lib",
        SteamAppId="1422450", SteamGameId="1422450",
        PORT_GPU=env.get("PORT_GPU") or graphics_card(chip),
        MTL_HUD_ENABLED="1", MTL_HUD_LOG_ENABLED="1", MTL_HUD_ELEMENTS="fps",
        MTL_HUD_ALIGNMENT="topleft", MTL_HUD_SCALE="0.1", MTL_HUD_OPACITY="0.8",
        PORT_METALFX_FILE=str(setting("MetalFX.txt")), PORT_MOTION_BLUR_FILE=str(setting("MotionBlur.txt")),
    )
    if fullscreen == "desktop":
        env.pop("PORT_FULLSCREEN_SPACE", None)
        if (ENGINE / "classic/x86_64-unix/winemac.so").exists():
            env["WINEDLLPATH"] = f"{ENGINE}/classic:" + env["WINEDLLPATH"]
    else:
        env["PORT_FULLSCREEN_SPACE"] = "1" if fullscreen == "wholeScreen" else "2"
    return env


def command(*arguments):
    """A Windows program in the stack's Wine session."""
    if STACK == "crossover":
        # Its launcher looks a program up inside the bottle, so name it as Windows does: C: is the bottle, Y: the home folder.
        program = Path(arguments[0])
        for drive, root in [("C:", PREFIX / "drive_c"), ("Y:", Path.home())]:
            if program.is_absolute() and program.is_relative_to(root):
                program = drive + "\\" + "\\".join(program.relative_to(root).parts)
                break
        return [str(WINE), "--bottle", BOTTLE, "--no-update", "--cx-app", str(program), *map(str, arguments[1:])]
    return [str(WINE), *map(str, arguments)]


def spectate(env):
    """Click Spectate on the hero screen, from inside Wine: macOS blocks synthetic input from outside."""
    quiet = dict(env=env, stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20)
    try:
        size = subprocess.run(command(INPUT, "size"), stdout=subprocess.PIPE, text=True, **quiet).stdout.split()
        if len(size) == 2 and size[0].isdigit():
            width, height = int(size[0]), int(size[1])
            subprocess.run(command(INPUT, "click", width // 2, height * 638 // 1000), stdout=subprocess.DEVNULL, **quiet)
    except subprocess.TimeoutExpired:
        pass


def processes():
    result = {}
    for line in system("/bin/ps", "-axo", "pid=,command=").splitlines():
        fields = line.strip().split(None, 1)
        if len(fields) == 2 and fields[0].isdigit():
            result[int(fields[0])] = fields[1]
    return result


def executables(processes, name):
    # Process titles can contain spaces in the path and other executable names in arguments.
    pattern = re.compile(r'^"?(?:[a-z]:\\.*?)?([^\\"]+?\.exe)"?(?:\s|$)', re.I)
    return [pid for pid, cmd in processes.items() if (match := pattern.match(cmd)) and match[1].lower() == name]


class Tail:
    """Only consume complete new lines, even if the writer flushes mid-batch."""

    def __init__(self, path, skip=False):
        self.path = path
        self.offset = path.stat().st_size if skip and path.exists() else 0
        self.inode = path.stat().st_ino if path.exists() else None

    def lines(self):
        if not self.path.is_file():
            return
        stat = self.path.stat()
        if self.inode != stat.st_ino or stat.st_size < self.offset:
            self.offset = 0
        self.inode = stat.st_ino
        with self.path.open("rb") as source:
            source.seek(self.offset)
            for line in source:
                if not line.endswith(b"\n"):
                    break
                self.offset += len(line)
                yield line.decode(errors="replace").rstrip()


def collect(args, folder):
    launching = args.command == "run"
    ps = processes()
    games = executables(ps, "deadlock.exe")
    console = Console()
    if launching:
        if games:
            raise ValueError("Deadlock is already open. Use capture, or quit the game before run.")
        if not executables(ps, "steam.exe") or not any(str(SERVER) in cmd and "wineserver" in cmd for cmd in ps.values()):
            raise ValueError("Open Steam in Port (or in CrossOver) and sign in before running the offline benchmark.")
        if not (GAME / "bin/win64/deadlock.exe").is_file():
            raise ValueError("Deadlock is missing from the main Steam library.")
        info = metadata()
        env = environment(info["Chip"])
        if STACK == "crossover":
            info["Mode"] = "CrossOver's Wine · uncapped"
        else:
            info.update({"Mode": "Direct Wine · D3DMetal · uncapped", "Fullscreen space": env.get("PORT_FULLSCREEN_SPACE", "Classic")})
        clicking, clicked = os.getenv("DEADLOCK_CLICK") == "1", 0
        log = folder / "game.log"
        source = Tail(GAME / "citadel/console.log")
        started = time.time()
        with log.open("xb") as output:
            subprocess.Popen(command(GAME / "bin/win64/deadlock.exe" if STACK == "crossover" else "deadlock.exe", *OPTIONS), cwd=GAME / "bin/win64",
                             env=env, stdin=subprocess.DEVNULL, stdout=output,
                             stderr=subprocess.STDOUT, start_new_session=True)
        # Wine can hand off to another PID. This new private log is exclusive to our launch.
        pid, start = None, None
        print("Choose Spectate on the hero screen, then leave the camera still. Waiting for Midtown…", flush=True)
    else:
        if len(games) != 1:
            raise ValueError("Open exactly one Deadlock game through Port with the FPS counter enabled.")
        pid = games[0]
        info = metadata()
        info["Mode"] = "Port · attached to running game"
        log = HOME / "Logs/steam.log"
        if not log.exists():
            raise ValueError("No Port Steam log. Enable the FPS counter before launching Deadlock.")
        started = start = time.time()
        print(f"Reading new HUD samples for Deadlock PID {pid}. Return to the game now.", flush=True)

    stream = Tail(log, skip=not launching)
    measuring = None
    last_hud = None
    last_progress = None
    # console.log may still contain an older game or be rewritten between polls.
    new_console = False
    while True:
        now = time.time()
        if launching:
            year = datetime.fromtimestamp(now).year
            for line in source.lines():
                if "[CommandLine]" in line and "citadel_botmatch_practice_6v6" in line:
                    try:
                        stamp = datetime.strptime(f"{year}/{line[:14]}", "%Y/%m/%d %H:%M:%S")
                        new_console = int(started) <= stamp.timestamp() <= now + 1
                    except ValueError:
                        new_console = False
                if new_console:
                    console.feed(line, year)
            if start is None and console.ready and console.spectate >= int(started) * 1000:
                start = now
            elif start is None and clicking and console.map == "dl_midtown" and last_hud and now - clicked > 6:
                clicked = now
                spectate(env)
            elif start is not None and not console.ready:
                raise ValueError("Left the spectator scene. No score was saved.")
        if start is not None and measuring is None:
            measuring = Measurement(round((start + args.warmup) * 1000), args.seconds, args.passes)
        for line in stream.lines():
            if launching and line.startswith("port metalfx:"):
                info["MetalFX log"] = line.split(":", 1)[1].strip()[:100]
            batch = hud(line, pid)
            if batch and batch.end >= int(started) * 1000:
                pid = batch.pid
                last_hud = batch.end / 1000
                if measuring:
                    measuring.add(batch)
        if start is None:
            if now - started > 480:
                raise ValueError("No new Midtown bot match in Spectate after 480s. Check the game and console log.")
        else:
            if now - start > 10 and (last_hud is None or now - last_hud > 10):
                raise ValueError("Deadlock HUD data stopped. Check the FPS counter and keep the game visible.")
            samples = measuring.samples
            if len(samples) == args.passes:
                return samples, console, info
            if now - start > args.warmup + args.seconds * args.passes + 20:
                raise ValueError("Incomplete HUD data. No score was saved.")
            phase = "Warming up" if now < start + args.warmup else f"Measuring {len(samples)+1}/{args.passes}"
            if phase != last_progress:
                print(phase, flush=True)
                last_progress = phase
        time.sleep(.5)
