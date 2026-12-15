#!/bin/zsh
# bench-game.sh <label> <width> <height>
# In-game benchmark on the test game (Fears to Fathom - Home Alone, Steam app 1671340, which must be installed
# and signed in): opens the game in a window of exactly that many pixels, clicks Episodes > Home Alone, clicks
# through the story text, then walks and looks around the first room for about 20 seconds while the Metal HUD
# logs frame times. Steam is started if it isn't running and left running afterwards, so the next run skips
# its startup; BENCH_FRESH=1 restarts it first, BENCH_STOP=1 stops it at the end.
# Needs the screen unlocked and the display awake. Appends one line to build/dev/bench-results.txt.
cd "$(dirname "$0")/../.."
label=$1 w=$2 h=$3; OUT=build/dev/bench-results.txt
source scripts/dev/session.sh
LOG="$P/Logs/bench-steam.log"   # one log for every run: the game writes to the log of the Steam that started it
say() { echo "$*" | tee -a $OUT; }
if ioreg -n Root -d1 -a | grep -A1 CGSSessionScreenIsLocked | grep -q true; then say "[$label] skipped: the screen is locked"; exit 1; fi
caffeinate -d -u -w $$ &
if [[ -z $BENCH_FRESH ]] && steam_up; then stop_game; else stop_all; : > "$LOG"; fi
done_run() { if [[ -n $BENCH_STOP ]]; then stop_all; else stop_game; fi; }
start_game $w $h 0 "$LOG" || { say "[$label] ${w}x${h}: the game didn't reach its main window"; stop_all; exit 0; }
/bin/sleep ${BENCH_LOAD:-12}
read -r cw ch <<< "$(wi size | tr -d '\r')"   # the helper is a Windows program: CRLF line endings
[[ -z $cw || $cw == no ]] && { say "[$label] ${w}x${h}: input helper found no game window"; stop_all; exit 0; }
at() { wi click $(( $1 * cw / 1280 )) $(( $2 * ch / 720 )); }   # coordinates measured on a 1280x720 client area
at 952 313; /bin/sleep 2.5          # Episodes
at 975 264; /bin/sleep 9         # Home Alone, then the date card
for i in {1..16}; do at 640 400; /bin/sleep ${BENCH_TEXT:-1.2}; done   # story text
/bin/sleep 3
p=$(gp); [[ -z $p ]] && { say "[$label] ${w}x${h}: the game exited before gameplay"; stop_all; exit 0; }
start_lines=$(grep -a "metal-HUD" "$LOG" | grep -a -c "\[$p:")   # this game's lines so far; the log also holds earlier runs
for round in {1..3}; do wi look 600 1500; wi key 87 1500; wi look -900 1500; wi key 83 1000; wi look 300 800; done
p=$(gp); [[ -z $p ]] && { say "[$label] ${w}x${h}: the game exited during gameplay"; stop_all; exit 0; }
win=$("$DEV/pidwins" $p | grep -vi Configuration | awk '$6>600 && $7>400 {print $6"x"$7}' | head -1)
gpu=""; for r in 1 2 3; do gpu="$gpu $(ioreg -r -d 1 -w 0 -c IOAccelerator 2>/dev/null | grep -oE '"Device Utilization %"=[0-9]+' | head -1 | sed 's/.*=//')"; /bin/sleep 1; done
shot "bench-$label"
grep -a "metal-HUD" "$LOG" | grep -a "\[$p:" | tail -n +$((start_lines + 1)) > /tmp/vent-hud.txt
stats=$(python3 -I - <<'PY'
iv=[];gpu=[]
for l in open('/tmp/vent-hud.txt',errors='replace'):
    nums=[]
    for x in l.split('metal-HUD:')[1].strip().split(',')[3:]:
        try: nums.append(float(x))
        except ValueError: pass
    iv+=nums[0::2]; gpu+=nums[1::2]
iv=[x for x in iv if x>0]; gpu=[x for x in gpu if x>0]
if not iv: print("no frame-time lines logged")
else:
    n=len(iv); s=sorted(iv)
    print(f"{1000*n/sum(iv):.0f} fps avg | slowest 1%: {1000/s[int(n*0.99)]:.0f} fps | GPU {sum(gpu)/len(gpu):.2f} ms/frame | {n} frames over {sum(iv)/1000:.0f}s")
PY
)
say "[$label] ${w}x${h} (client ${cw}x${ch}, window ${win}pt) | $stats | GPU load%$gpu"
done_run
