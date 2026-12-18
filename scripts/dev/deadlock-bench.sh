#!/bin/zsh
# Times Deadlock in the same private, offline scene, to compare engine settings.
#   scripts/dev/deadlock-bench.sh <label> <seconds to load> <seconds to measure> [NAME=value ...] [-- game options]
# Port's Steam must be running; it is left alone. The game is started beside it with -insecure, so it cannot join
# an online match. It waits for a minute without keyboard or mouse use, and stops as soon as someone is back.
# The player's settings are copied first and put back at the end. One line a run goes to build/dev/deadlock-bench/results.txt
set -u
cd "$(dirname "$0")/../.."
label=$1 LOAD=$2 TIME=$3; shift 3
source scripts/dev/session.sh
# Where Port keeps the lists the engine reads: in Settings since 1.3, loose in the folder before.
SET="$P/Settings"; [[ -d $SET ]] || SET="$P"
export WINEDLLOVERRIDES="winemenubuilder.exe=d;vulkan-1=b" PORT_METALFX_FILE="$SET/MetalFX.txt" PORT_MOTION_BLUR_FILE="$SET/MotionBlur.txt"
export PORT_WINE_DIRECT3D_FOR="launcher.exe;socialclubhelper.exe" PORT_GPU="${PORT_GPU:-0x2882;Apple M5 Pro (NVIDIA GeForce RTX 4060)}"
export SteamAppId=1422450 SteamGameId=1422450
while (( $# )) && [[ $1 != -- ]]; do export "$1"; shift; done; (( $# )) && shift
OUT="$PWD/build/dev/deadlock-bench"; mkdir -p "$OUT"; LOG="$OUT/$label.log"; : > "$LOG"
if [[ -n ${ENGINE:-} ]]; then WINE="$ENGINE/bin/wine"; export DYLD_FALLBACK_LIBRARY_PATH="$ENGINE/lib:$D/external:/usr/lib"; fi   # ENGINE=<wine folder> tries another build
S="$WINEPREFIX/drive_c/Program Files (x86)/Steam"
idle() { ioreg -c IOHIDSystem -d 4 | awk '/"HIDIdleTime"/ {print int($NF/1000000000); exit}'; }
game() { ps -axo pid=,command= | awk 'tolower($0) ~ /^ *[0-9]+ +([a-z]:.*\\)?deadlock\.exe/ {print $1; exit}'; }
window() { build/dev/pidwins $1 | awk '$2=="on" && $6>600 && $7>400 {print $1; exit}'; }
until (( $(idle) >= ${IDLE:-60} )); do sleep 5; done
[[ -n $(game) ]] && { echo "Deadlock is open; not starting"; exit 1; }
pgrep -f "$R/.*wineserver" >/dev/null || { echo "Port's Steam is not running"; exit 1; }
caffeinate -d -i -w $$ &
SAVED="$OUT/settings-$(date +%H%M%S)"; U=("$S"/userdata/*/1422450(N/)); mkdir -p "$SAVED"
for d in $U; do cp -Rp "$d" "$SAVED/${d:h:t}"; done
[[ -n ${VIDEO:-} ]] && for d in $U; do cp "$VIDEO" "$d/local/cfg/video.txt"; done   # VIDEO=<file> tries other video settings
p=""
finish() { [[ -n $p ]] && kill -9 $p 2>/dev/null; sleep 4; for d in $U; do for f in "$SAVED/${d:h:t}"/{local,remote}(N/); do cp -Rp "$f/" "$d/${f:t}/"; done; done; }   # not remotecache.vdf, Steam's own record
trap finish EXIT; trap 'exit 1' INT TERM
( cd "$S/steamapps/common/Deadlock/game/bin/win64" && exec "$WINE" deadlock.exe -insecure -condebug -novid "$@" >> "$LOG" 2>&1 ) &
for i in {1..90}; do p=$(game); [[ -n $p ]] && break; sleep 1; done
[[ -z $p ]] && { echo "$label: never started"; exit 1; }
for ((i = 0; i < LOAD + TIME; i++)); do
  if [[ -z ${NOCLICK:-} ]] && (( i == LOAD - 10 )); then   # Spectate, on the Choose Hero screen. NOCLICK=1 when starting at the menu
    read -r cw ch <<< "$(wi size | tr -d '\r')"; echo "window $cw $ch"; wi click $((cw / 2)) $((ch * 638 / 1000))
  fi
  (( i == LOAD + 2 )) && screencapture -x -o -l $(window $p) "$OUT/$label-start.png" && sips -Z 1000 "$OUT/$label-start.png" >/dev/null
  sleep 1; kill -0 $p 2>/dev/null || { echo "$label: the game closed after ${i}s"; p=""; exit 1; }
  (( $(idle) < 3 )) && { echo "$label: someone is back; stopped"; exit 2; }
  if [[ -n ${PRESS:-} ]] && (( i >= LOAD + 5 && (i - LOAD - 5) % 10 == 0 )); then   # PRESS=<virtual key> presses it every 10 seconds, with a picture before each
    n=$(( (i - LOAD - 5) / 10 )); screencapture -x -o -l $(window $p) "$OUT/$label-press$n.png" && sips -Z 1000 "$OUT/$label-press$n.png" >/dev/null; wi key $PRESS 60
  fi
  (( i == LOAD )) && from=$(date '+%Y-%m-%d %H:%M:%S')
done
w=$(window $p); [[ -n $w ]] && screencapture -x -o -l $w "$OUT/$label.png" && sips -Z 1400 "$OUT/$label.png" >/dev/null
C="$S/steamapps/common/Deadlock/game/citadel/console.log"; cp "$C" "$OUT/$label-console.log"; grep -aE 'PIX/NSIGHT|asynchronous shader' "$C" | cut -c16-120
python3 -I - "$LOG" "$from" "$label" "$*" <<'PY' | tee -a "$OUT/results.txt"
import sys
iv=[];g=[];mem=0
for l in open(sys.argv[1],errors='ignore'):
    if 'metal-HUD:' not in l or l[:19]<=sys.argv[2]: continue
    v=[]
    for x in l.split('metal-HUD:')[1].strip().split(','):
        try: v.append(float(x))
        except ValueError: pass
    iv+=v[3::2]; g+=v[4::2]; mem=v[2]
if not iv: print(sys.argv[3],'no frames'); sys.exit()
s=sorted(iv); q=sorted(g); n=len(iv)
print('%-18s fps %5.1f  1%%low %3.0f  gpu mean %.2f median %.2f ms  >25ms %d  mem %.1fG  frames %d'%(sys.argv[3],1000*n/sum(iv),1000/s[int(n*.99)],sum(g)/len(g),q[len(q)//2],sum(x>25 for x in iv),mem/1024,n))
PY
