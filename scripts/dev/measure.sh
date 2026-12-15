#!/bin/zsh
# Reports what the running game is limited by: engine, renderer, window size, the Metal HUD's logged frame
# rate (needs the FPS counter on), GPU utilization and per-thread CPU load. It only reads; it never
# starts, stops or signals anything.
#   scripts/dev/measure.sh [seconds to wait first]
cd "$(dirname "$0")/../.."
[[ -x build/dev/pidwins ]] || swiftc -O scripts/dev/pidwins.swift -o build/dev/pidwins
gp() { ps -axo pid,command | grep -iE "steamapps.common" | grep -vE "grep|UnityCrashHandler" | awk '{print $1}' | head -1; }
/bin/sleep ${1:-0}
p=$(gp); [[ -z $p ]] && { echo "no game is running"; exit 0; }
maps=$(vmmap $p 2>/dev/null)
rend=$(echo "$maps" | grep -oE "D3DMetal\.framework|winemetal\.so|wined3d|dxvk" | sort -u | tr '\n' ' ')
echo "game: $(ps -o command= -p $p | sed 's/.*\\//' | cut -c1-40) (pid $p)   renderer: $rend"
echo "window (points): $(build/dev/pidwins $p | awk '$6>500 && $7>300 {print $6"x"$7" "$2}' | head -1)"
for r in 1 2 3 4 5; do
  g=$(ioreg -r -d 1 -w 0 -c IOAccelerator 2>/dev/null | grep -oE '"Device Utilization %"=[0-9]+' | head -1 | sed 's/.*=//')
  echo "GPU ${g}%   game CPU $(ps -o pcpu= -p $p | tr -d ' ')%   busiest threads $(ps -M -p $p -o pcpu | tail -n +2 | awk '{print $NF}' | sort -rn | head -3 | tr '\n' ' ')"
  /bin/sleep 2
done
echo "--- Metal HUD log, last 10s"
log show --last 10s --style compact --predicate "processID == $p" 2>/dev/null | grep -iE "hud|fps" | tail -4 | cut -c1-300
