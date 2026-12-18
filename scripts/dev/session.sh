# Source this for a shell set up the way Port runs the engine, plus helpers for driving the test game:
#   source scripts/dev/session.sh
# Honors PORT_HOME like the app does. Defines start_game, wi (Windows-side input), shot, gp, stop_all, stop_game, steam_up.
P="${PORT_HOME:-$HOME/Library/Application Support/Port}"; E="$P/Iridium"; [[ -d $E ]] || E="$P/Engine"; R="$E/wine"; D="$E/d3dmetal"
DEV="${0:A:h:h:h}/build/dev"; [[ -d $DEV ]] || DEV="$PWD/build/dev"
export WINEPREFIX="$P/Cellar" WINEDEBUG=-all WINEMSYNC=1 MVK_CONFIG_LOG_LEVEL=0 WINEDLLOVERRIDES="winemenubuilder.exe=d;mscoree,mshtml="
export WINEDLLPATH="$D/wine" CX_APPLEGPTK_LIBD3DSHARED_PATH="$D/external/libd3dshared.dylib"
export DYLD_FALLBACK_LIBRARY_PATH="$R/lib:$D/external:/usr/lib"
export MTL_HUD_ENABLED=1 MTL_HUD_LOG_ENABLED=1 MTL_HUD_ELEMENTS=fps MTL_HUD_ALIGNMENT=topleft MTL_HUD_SCALE=0.1
WINE="$R/bin/wine"
steam_up() { pgrep -f "steam.exe -silent -applaunch 1671340 -screen-fullscreen" >/dev/null && pgrep -f "$R.*wineserver" >/dev/null; }   # a Steam that start_game started on this engine is still running
stop_game() { "$WINE" taskkill /F /IM "Fears To Fathom.exe" >/dev/null 2>&1; /bin/sleep 2; }   # ends the test game, leaves Steam up
gp() { ps -axo pid,command | grep -iE "steamapps.common.*Fears To Fathom.exe" | grep -v grep | awk '{print $1}' | head -1; }
stop_all() {
  for q in $(ps -axo pid,command | grep -i "steamapps.common" | grep -v grep | awk '{print $1}'); do kill -9 $q; done
  "$R/bin/wineserver" -k 2>/dev/null; /bin/sleep 5
}
start_game() {  # start_game <w> <h> <fullscreen> <logfile>; returns once the game's main window is up
  ( cd "$WINEPREFIX/drive_c/Program Files (x86)/Steam" && "$R/bin/wine" steam.exe -silent -applaunch 1671340 -screen-fullscreen $3 -screen-width $1 -screen-height $2 >> "$4" 2>&1 & )
  local p=""; for i in {1..60}; do /bin/sleep 3; p=$(gp); [[ -n $p && -n $("$DEV/pidwins" $p | grep -i Configuration) ]] && break; done
  [[ -z $p ]] && return 1
  /bin/sleep 2; "$R/bin/wine" "$DEV/clickplay.exe" >/dev/null 2>&1   # macOS blocks synthetic clicks; press Play from inside Wine
  for i in {1..20}; do /bin/sleep 2; [[ -n $("$DEV/pidwins" $p | grep -vi Configuration | awk '$6>600 && $7>400') ]] && return 0; done
  return 1
}
wi() { "$R/bin/wine" "$DEV/wininput.exe" "$@" 2>/dev/null; }
shot() {  # shot <name>: capture the game window to build/dev/<name>.png, scaled for viewing
  local id=$("$DEV/pidwins" $(gp) | grep -vi Configuration | awk '$6>600 && $7>400 {print $1}' | head -1)
  screencapture -x -o -l "$id" "$DEV/$1.png" && sips -Z 1100 "$DEV/$1.png" --out "$DEV/$1.png" >/dev/null
}
