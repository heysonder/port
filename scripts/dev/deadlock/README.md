# Deadlock frame pacing

Run from the Port repo root with Python 3.9 or newer. No dependencies, build or server.

## Measure a private match

Open Steam through Port and sign in. Leave Deadlock closed.

```sh
python3 scripts/dev/deadlock run --label baseline
```

Choose **Spectate** at hero selection. Keep the game visible and the camera still. The benchmark
waits for the Midtown bot match and spectator markers, warms up for 30 seconds, then measures
three consecutive 60-second passes. It prints the path to `index.html`. Quit Deadlock normally
afterward. Ctrl+C stops the measurement and leaves the game open.

This mode starts Deadlock from Port’s main Steam library with Wine, Metal HUD logging,
`-insecure -condebug -novid +fps_max 0 +exec citadel_botmatch_practice_6v6 +map dl_midtown`.
It uses Port’s default D3DMetal, graphics profile and blur and MetalFX files. It skips Port’s
companion and game-specific launch options. `PORT_HOME`, `PORT_ENGINE` and `PORT_GPU` overrides
work. The runner sends no input and edits no preferences. The game itself can save settings
and write its console log. The private output folder also contains a raw `game.log` that can
include Steam IDs. Share the HTML alone.

## Measure a normal Port launch

Enable Port’s frame rate counter before launching Deadlock. Once in the scene, run the command
and return to the game during warmup.

```sh
python3 scripts/dev/deadlock capture --label port
```

This reads only new Metal HUD batches for the running Deadlock PID in Port’s Steam log. It
doesn't launch anything. Map, spectator state and Source 2 events are unavailable in this mode.
Use this to measure changes involving Port itself, including the companion.

## Compare changes

Keep the same mode, build except for the intended change, graphics settings, resolution, power
source and camera. For a quick comparison, repeat the baseline command with `--label candidate`,
then combine the most recent two completed captures.

```sh
python3 scripts/dev/deadlock report --recent 2
```

For a stronger comparison, repeat fresh launches in A, B, B, A order and use `--recent 4`.
Check pass medians, the spread of 1% lows, P99 and long frames per minute. Consecutive passes
share a game and caches. Bots move and the scene evolves, so repeat the same pass positions across
launches. Changes smaller than ordinary baseline variation are inconclusive. Keep the game visible
and avoid other GPU workloads. Do a practice launch first if shader caches are cold.

## Revisit logs

```sh
python3 scripts/dev/deadlock report
python3 scripts/dev/deadlock report build/dev/deadlock-bench/{base1,base2}.log --warmup 30 --seconds 40 --focus base2 --reference base1
```

With no arguments, `report` uses the old benchmark’s `results.txt` and checks the measured tail
of each log against its recorded FPS, count and frames over 25 ms. A raw `.log` uses its
`-console.log` sibling to find Spectate if possible, otherwise the first HUD batch.
Use `--pid` for mixed raw logs. You can also pass saved report directories or `report.json` files.

Live modes and raw logs accept `--warmup`, `--seconds` and `--passes` (one pass by default for
raw logs). The first batch crossing the warmup cutoff is discarded. Each pass ends at the first
whole frame reaching its requested duration. Missing or malformed data can stop a run.

Every report gets a new folder under `build.noindex/dev/deadlock-reports/`.

- `index.html` works offline. Select a run and reference, drag to zoom, or select a slow frame.
- `summary.csv` has per-pass metrics. `frames.csv` has all frame and paired GPU times.
- `report.json` contains the measured data, console events and available settings for reanalysis.

The 1% low follows Port’s percentile convention. See **Method** in the report for definitions.
The per-frame clock is estimated backwards from each HUD batch. Console times only resolve to
seconds. Nearby events are clues, and GPU time cannot identify a CPU bottleneck on its own.
File hashes identify installed files at capture start. They cannot prove which code is loaded.

Run the tests without opening a game with `python3 -B -m unittest discover -s scripts/dev/deadlock`.
