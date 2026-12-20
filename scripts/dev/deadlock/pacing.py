"""Metal HUD intervals and Source 2 diagnostics. Timings are milliseconds."""
import math
import re
from dataclasses import dataclass
from datetime import datetime
from statistics import mean


@dataclass
class Batch:
    end: int
    pid: int
    # Frame interval, paired GPU time, HUD memory, estimated wall clock at presentation.
    frames: list


def hud(line, pid=None):
    if "metal-HUD:" not in line:
        return None
    prefix, payload = line.split("metal-HUD:", 1)
    match = re.search(r"\[(\d+):", prefix)
    if not match or (pid is not None and int(match[1]) != pid):
        return None
    try:
        end = round(datetime.fromisoformat(prefix[:23]).timestamp() * 1000)
        values = [float(v) for v in payload.strip().split(",")]
        if len(values) < 5 or len(values) % 2 != 1 or not all(map(math.isfinite, values)):
            raise ValueError()
        if min(values[3::2]) <= 0 or min(values[4::2]) < 0 or values[2] < 0:
            raise ValueError()
    except ValueError:
        # Never strip one bad token and accidentally pair intervals with the next GPU sample.
        raise ValueError(f"Invalid Metal HUD batch at {prefix[:23]}.") from None
    frames = []
    clock = end
    for i in range(len(values) - 2, 2, -2):
        frames.append([values[i], values[i + 1], values[2], round(clock)])
        clock -= values[i]
    return Batch(end, int(match[1]), frames[::-1])


def load_hud(path, pid=None):
    batches, info = [], {}
    with path.open(errors="replace") as source:
        for line in source:
            batch = hud(line, pid)
            if batch:
                batches.append(batch)
            if line.startswith("port metalfx:") and pid is None:
                info["MetalFX log"] = line.split(":", 1)[1].strip()[:100]
    if not batches:
        raise ValueError(f"{path.name} has no Metal HUD samples.")
    if len({b.pid for b in batches}) != 1:
        raise ValueError(f"Multiple processes in {path.name}. Select Deadlock with --pid.")
    return batches, info


class Measurement:
    """Consume each batch once and discard the one straddling the warmup boundary."""

    def __init__(self, start, seconds, passes):
        self.start, self.seconds, self.passes = start, seconds, passes
        self.samples, self.current = [], []
        self.elapsed = 0
        self.last = None

    def add(self, batch):
        if batch.end < self.start or len(self.samples) == self.passes:
            return
        if self.last is not None:
            if not 0 < batch.end - self.last <= 2500:
                raise ValueError("HUD timestamps jumped or stopped during measurement. Repeat the run.")
            for frame in batch.frames:
                self.current.append(frame)
                self.elapsed += frame[0]
                if self.elapsed >= self.seconds * 1000:
                    self.samples.append(self.current)
                    self.current, self.elapsed = [], 0
                    if len(self.samples) == self.passes:
                        break
        self.last = batch.end


def windows(batches, start, seconds, passes):
    measurement = Measurement(start, seconds, passes)
    for batch in batches:
        measurement.add(batch)
    return measurement.samples


class Console:
    """Keep only scene markers and performance events. Ignore player names and chat."""

    def __init__(self):
        self.map = None
        self.spectate = None
        self.in_match = False
        self.bots = False
        self.events = []
        self.spike = None

    def feed(self, line, year):
        match = re.match(r"(\d\d/\d\d \d\d:\d\d:\d\d) (.*)", line)
        if not match:
            return
        text = match[2]
        if text.startswith("[CommandLine]") and "citadel_botmatch_practice_6v6" in text:
            self.bots = True
        if text.startswith('Loading map "'):
            self.map = text.split('"')[1]
            self.spectate = None
            self.in_match = False
        if "Citadel HLTV Director, Entering game state:" in text:
            self.in_match = "(GameInProgress)" in text
        team = re.match(r"Player \[0\].* changing team \d+->(\d+) in game mode", text)
        wait = re.search(r"QueuePresentAndWait\(\) looped for (\d+)", text)
        total = re.match(r"FrameTotal:\s+([\d.]+)ms", text)
        if team or wait or total:
            clock = int(datetime.strptime(f"{year}/{match[1]}", "%Y/%m/%d %H:%M:%S").timestamp()) * 1000
            if team:
                self.spectate = clock if team[1] == "1" else None
            if wait:
                self.events.append(dict(at=clock, loops=int(wait[1])))
            if total:
                self.spike = dict(at=clock, ms=float(total[1]))
                self.events.append(self.spike)
        elif self.spike:
            row = re.match(r"\s*([\d.]+)ms\s+([\d.]+)%\s+[\d.]+ms\s+(.+)", text)
            if row:  # Source 2 sorts groups by exclusive time, largest first.
                self.spike.update(group=row[3].strip()[:60], exclusive=float(row[1]), share=float(row[2]))
                self.spike = None

    @property
    def ready(self):
        return self.bots and self.map == "dl_midtown" and self.in_match and self.spectate is not None

    @property
    def scene(self):
        return "Midtown · 6v6 bots · Spectate" if self.ready else self.map or "Unverified scene"


def console_for(path, end):
    console = Console()
    log = path.with_name(path.stem + "-console.log")
    if log.is_file():
        year = datetime.fromtimestamp(end / 1000).year
        with log.open(errors="replace") as source:
            for line in source:
                console.feed(line, year)
    return console


def stats(frames):
    n = len(frames)
    if not n:
        raise ValueError("Empty measurement.")
    times = sorted(f[0] for f in frames)
    gpu = sorted(f[1] for f in frames)
    duration = sum(times) / 1000
    # Preserve the exact percentile convention used by deadlock-bench.sh.
    p99 = times[int(n * .99)]
    p999 = times[int(n * .999)]
    long = [f for f in frames if f[0] > 25]
    return dict(
        frames=n, seconds=duration, fps=n / duration, low1=1000 / p99, low01=1000 / p999,
        slow1=1000 / mean(times[-math.ceil(n / 100):]),
        p50=times[n // 2], p95=times[int(n * .95)], p99=p99, p999=p999, worst=times[-1],
        gpuMean=mean(gpu), gpuP99=gpu[int(n * .99)], peakGiB=max(f[2] for f in frames) / 1024,
        over25=len(long), over50=sum(t > 50 for t in times), over100=sum(t > 100 for t in times),
        longPerMin=len(long) * 60 / duration, shortGPU=sum(f[1] <= 16.67 for f in long),
    )


def run(name, frames, console, info, series=None):
    metrics = stats(frames)
    start = frames[0][3] - frames[0][0]
    end = frames[-1][3]
    if abs(end - start - metrics["seconds"] * 1000) > max(1500, metrics["seconds"] * 50):
        raise ValueError(f"{name} has a gap between HUD clock time and sample time.")
    return dict(name=name, series=series, metrics=metrics, frames=frames, scene=console.scene,
                date=datetime.fromtimestamp(start / 1000).isoformat(timespec="seconds"),
                events=[e for e in console.events if start <= e["at"] + 999 and e["at"] <= end],
                info=info)


def legacy(folder):
    """Reconstruct the original sample window, excluding warmup and abandoned jobs."""
    results = []
    for line in (folder / "results.txt").read_text().splitlines():
        if not line.strip() or line.endswith(" no frames"):
            continue
        row = re.fullmatch(r"([\w.-]+)\s+fps\s+([\d.]+).*?>25ms\s+(\d+).*frames\s+(\d+)\s*", line)
        if not row:
            raise ValueError(f"Unexpected results.txt entry in {folder.name}.")
        name, fps, spikes, count = row.groups()
        path = folder / (name + ".log")
        batches, info = load_hud(path)
        frames = [f for batch in batches for f in batch.frames][-int(count):]
        console = console_for(path, batches[-1].end)
        info["Window"] = "Saved benchmark · original frame count"
        result = run(name, frames, console, info)
        m = result["metrics"]
        if len(frames) != int(count) or abs(m["fps"] - float(fps)) > .051 or m["over25"] != int(spikes):
            raise ValueError(f"{name}.log no longer matches results.txt. Import the log separately.")
        results.append(result)
    return results
