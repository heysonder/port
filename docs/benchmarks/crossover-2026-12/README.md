# Port vs CrossOver: Deadlock and Counter-Strike 2 on an M5 Pro

Measured 25–26 December 2026 by Port's developer. Because I make Port, everything needed to check or repeat this is
in this folder: the replay files, the settings, the script, and the game's own frame log from every run.

## Result

| Game | Port 1.9.4 | CrossOver 26.3 | Port ahead by |
|---|---|---|---|
| Deadlock, average fps | 118 (settled) · 114 (all runs) | 101 | 17% (settled) · 13% (all runs) |
| Deadlock, 1% low | 73 (settled) · 68 (all runs) | 59 | 22% (settled) · 14% (all runs) |
| Counter-Strike 2, average fps | 135 | 109 | 24% |
| Counter-Strike 2, 1% low | 116 | 96 | 22% |

Every run, in the order it was made (average fps over three minutes):

| Game | Port | CrossOver |
|---|---|---|
| Deadlock | 103.6, 108.1, 113.3, 117.1, 118.5, 118.3, 118.5 | 104.3, 101.2, 101.7, 101.2, 96.3, 101.1 |
| Counter-Strike 2 | 132.7, 135.9, 135.8, 135.9 | 109.3, 109.4, 107.3, 110.7 |

"Settled" is Port's last three Deadlock runs. Its first four climbed from 104 to 117 before holding at 118, and its
first run was level with CrossOver. See "Port's slow first runs" below. Both figures are given so you can use the
one you think is fairer.

## How it was tested

1. **The same scene, exactly.** One bot match in each game was recorded as a replay, and every run on either
   product plays that file. Playback is held paused on the same tick, then the camera follows a player and moves to
   the next one every 15 seconds, for three minutes. The paused start frame is saved as a picture for every run.
2. **Each product starts the game its own way.** Port's Steam starts it on Port, CrossOver's Steam on CrossOver.
   (Deadlock only offers DLSS when Steam starts it, on both products.)
3. **The same settings.** One settings file is written to both before each run, and the run checks afterwards that
   the game kept it. Deadlock: 3024 × 1900 fullscreen, DLSS at half render scale. Counter-Strike 2: 3024 × 1900 and
   the same FSR setting (CS2 has no DLSS). Vsync off and no frame cap on both.
4. **DLSS on both in Deadlock.** No run's console log contains the game's "DLSS is not available" message.
5. **The game counts the frames.** The figures come from the game's own frame logger (`cl_showfps 4`), the same
   code on both products, divided by the real length of the run. Neither product's overlay is used.
6. **Order.** Deadlock: Port, CrossOver, Port, CrossOver. CS2: CrossOver, Port, CrossOver. CrossOver's numbers did
   not move between its early and late runs in either game.
7. **Game Mode.** Port turns macOS Game Mode on for its games; macOS left it off for CrossOver's. In Deadlock,
   CrossOver was run both ways: forced on (101.2, 101.2) and left alone (104.3, 101.7, 96.3, 101.1). No difference.
8. **One Steam at a time**, the one belonging to the product under test. The game in front, the screen unlocked
   and awake, on the power adapter, Low Power Mode off.

## Setup

- MacBook Pro, Apple M5 Pro, macOS 27.3, built-in display (3024 × 1964).
- Port 1.9.4 with its Iridium 27.6 engine: Wine built for Apple silicon, D3DMetal 4.0 beta 4, no Rosetta.
- CrossOver 26.3, a fresh Steam bottle, graphics set to D3DMetal (3.0), MSync on, high-resolution mode on. CrossOver
  runs Intel Wine through Rosetta.
- Deadlock build 27678042, Counter-Strike 2 build 27459479. CrossOver's copies are clones of Port's game files.

## What this does not show

- **It is a replay of a bot match, not live play.** A replay doesn't run the bots or a game server, so it is
  lighter on the processor. In live bot matches Port did about 85 fps in Deadlock. Live matches differ too much
  from one to the next to compare with (the same product swung from 62 to 85 fps).
- **Port's slow first runs (Deadlock).** Port's log shows shaders still being built during its first four runs
  (short freezes with slow shader work in each) and none in the last three, so part of the climb is its shader
  cache filling. Those freezes add up to too little time to explain all of it; the rest I can't account for.
- **1% lows are for comparing the two, not absolute.** The game's logger groups frames by whole frame rates and
  misses some of the slowest. The replay itself also pauses briefly at the same moments on both products.
- **CS2 picture size.** Port has a setting for where a game sits on a notched screen and was on "below the notch"
  (3024 × 1900). CrossOver has no such setting and drew CS2 over the whole screen (3024 × 1964), about 3% more
  picture. In Deadlock both drew the same size.
- **D3DMetal versions differ** (4.0 beta in Port, 3.0 in CrossOver). That is part of what each ships.
- **One Mac, two games, one resolution.**
- **The video's clips are not the measurement.** Recording the screen costs frame rate, so they were filmed in
  separate runs, and the replay's pauses were trimmed from both.

## What is in this folder

| Path | What it is |
|---|---|
| `all-runs.csv` | One line per run: product, game, average fps, 1% low, frames, seconds, DLSS, Game Mode |
| `replays/` | The two replay files every run played. The one human player's name and account number are swapped for neutral ones of the same length, and their picture is blurred in the CS2 screenshots; nothing else differs |
| `settings/` | The video settings written to both products |
| `script/versus.py` | The runner (`capture.py` is the helper it loads) |
| `runs/<run>/frames-by-the-game.csv` | The game's own frame log for that run |
| `runs/<run>/result.json` | The figures worked out from it, with the machine's state |
| `runs/<run>/console.log` | The game's console log (account names, IDs and addresses removed) |
| `runs/<run>/settings-after-run.txt` | The settings the game ended the run with |
| `runs/<run>/before.jpg`, `after.jpg` | The screen at the paused start frame and at the end |

## Repeating it

Put a replay file in the game's folder (`game/citadel` for Deadlock, `game/csgo` for CS2), copy the settings file
over the game's own, and start the game from Steam with `-insecure -condebug -novid` and a console port. Then:
`playdemo <file>`, `demo_pause`, `demo_gototick 5760` (Deadlock) or `3840` (CS2), `spec_next`, then `demo_resume`
and `cl_showfps 4` together; `spec_next` every 15 seconds, twelve times; `cl_showfps 0`. The game writes its frame
log to `prof_<map>.csv`: total frames divided by the seconds you ran is the average.
