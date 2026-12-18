#!/bin/zsh
# Opens and closes a Steam game over and over, to catch a launch that hangs before its window appears.
#   scripts/dev/launch-test.sh <app id> <exe name> <launches> [WINEDEBUG channels]
# It takes over the screen, so run it only when nobody is using the Mac: it waits until the keyboard and mouse
# have been idle for a minute, and stops as soon as someone touches them. Results and what was recorded from any
# hang go to build/dev/launch-test/. Port should be closed.
#   HUD=1        with Apple's frame-rate overlay loaded, as Port's FPS counter does
#   METALFX=0    without MetalFX, whatever the game normally uses
set -u
cd "$(dirname "$0")/../.."
ID=$1 EXE=$2 COUNT=$3 CHANNELS=${4:-}
P="${PORT_HOME:-$HOME/Library/Application Support/Port}"; E="$P/Iridium"; [[ -d $E ]] || E="$P/Engine"; R="$E/wine"; D="$E/d3dmetal"
OUT="$PWD/build/dev/launch-test/$(date +%m%d-%H%M)"; mkdir -p "$OUT"
export WINEPREFIX="$P/Cellar" WINEMSYNC=1 MVK_CONFIG_LOG_LEVEL=0 WINEDEBUG="-all${CHANNELS:+,$CHANNELS}"
export WINEDLLOVERRIDES="winemenubuilder.exe=d;vulkan-1=b" WINEDLLPATH="$D/wine" PORT_METALFX_FILE="$P/MetalFX.txt"
export PORT_WINE_DIRECT3D_FOR="launcher.exe;socialclubhelper.exe" CX_APPLEGPTK_LIBD3DSHARED_PATH="$D/external/libd3dshared.dylib"
export DYLD_FALLBACK_LIBRARY_PATH="$R/lib:$D/external:/usr/lib" PORT_MOTION_BLUR_FILE="$P/MotionBlur.txt"
[[ ${METALFX:-1} == 0 ]] && unset PORT_METALFX_FILE
[[ ${HUD:-0} == 1 ]] && export MTL_HUD_ENABLED=1 MTL_HUD_ELEMENTS=fps MTL_HUD_ALIGNMENT=topleft MTL_HUD_SCALE=0.1 MTL_HUD_OPACITY=0.8 MTL_HUD_LOG_ENABLED=1

idle() { ioreg -c IOHIDSystem -d 4 | awk '/"HIDIdleTime"/ {print int($NF/1000000000); exit}'; }
game() { ps -axo pid=,command= | awk -v e="$EXE" 'tolower($0) ~ /^ *[0-9]+ c:/ && index(tolower($0), "\\" tolower(e)) {print $1; exit}'; }
window() { build/dev/pidwins $1 | awk '$2=="on" && $6>600 && $7>400 {print $1; exit}'; }
say() { echo "$(date +%T) $*" | tee -a "$OUT/results.txt"; }

if pgrep -x Port >/dev/null; then echo "Close Port first."; exit 1; fi
if [[ -n $(game) ]]; then echo "The game is already running."; exit 1; fi
if pgrep -f "$R/.*wineserver" >/dev/null; then echo "Steam is still running. Stop it from Port first."; exit 1; fi
until (( $(idle) >= 60 )); do sleep 5; done
pgrep -x Port >/dev/null && { echo "Port was opened meanwhile."; exit 1; }
caffeinate -d -i -w $$ &   # a game draws nothing while the display is asleep

# A game resets its video settings when it thinks the graphics card changed. Keep them, and put them back at the end.
SAVED="$OUT/settings"; for d in "$P/Cellar/drive_c/Program Files (x86)/Steam/userdata"/*/$ID/local(N/); do mkdir -p "$SAVED/${d:h:h:t}" && cp -Rp "$d" "$SAVED/${d:h:h:t}/"; done
restore() { for d in "$SAVED"/*(N/); do cp -Rp "$d/local/" "$P/Cellar/drive_c/Program Files (x86)/Steam/userdata/${d:t}/$ID/local/"; done; }
export PORT_GPU="${PORT_GPU:-0x2882;Apple M5 Pro (NVIDIA GeForce RTX 4060)}"
opened=0 hung=0 gone=0
say "metalfx ${METALFX:-1}, hud ${HUD:-0}${CHANNELS:+, logging $CHANNELS}"
cleanup() { p=$(game); [[ -n $p ]] && kill -9 $p; "$R/bin/wineserver" -k 2>/dev/null; sleep 3; restore; say "opened $opened, hung $hung, exited early $gone"; }
trap cleanup EXIT; trap 'exit 1' INT TERM
for n in {1..$COUNT}; do
  (( $(idle) < 5 )) && { say "someone is back; stopping"; break; }
  if (( n > 1 && n % 8 == 1 )); then   # Steam stops answering after a dozen or so quick launches
    "$R/bin/wineserver" -k 2>/dev/null; sleep 6
  fi
  ( cd "$P/Cellar/drive_c/Program Files (x86)/Steam" && exec "$R/bin/wine" steam.exe -silent -applaunch $ID >> "$OUT/steam.log" 2>&1 ) &
  p=""; for i in {1..90}; do p=$(game); [[ -n $p ]] && break; sleep 1; done
  [[ -z $p ]] && { say "$n: the game never started"; gone=$((gone+1)); continue; }
  t=$SECONDS; w=""
  while (( SECONDS - t < 40 )); do w=$(window $p); [[ -n $w ]] && break; kill -0 $p 2>/dev/null || break; sleep 1; done
  if [[ -n $w ]]; then
    opened=$((opened+1)); say "$n: window after $((SECONDS-t))s"; sleep 10
    "$R/bin/wine" taskkill /IM "$EXE" >/dev/null 2>&1            # asks the window to close
  elif kill -0 $p 2>/dev/null; then
    hung=$((hung+1)); say "$n: HUNG, recording"
    sample $p 3 -file "$OUT/hang-$n.txt" >/dev/null 2>&1; vmmap -w $p > "$OUT/hang-$n-maps.txt" 2>/dev/null
    tail -n 4000 "$OUT/steam.log" > "$OUT/hang-$n-wine.txt"; kill -9 $p
  else gone=$((gone+1)); say "$n: exited before its window"; fi
  for i in {1..20}; do kill -0 $p 2>/dev/null || break; sleep 1; done; kill -9 $p 2>/dev/null; sleep 4
done
