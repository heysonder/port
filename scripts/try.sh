#!/bin/zsh
# Opens this copy of Port with the engine built here, using the games, login and settings already on this Mac.
# The installed Port stays as it is. Only one of them can run at a time.
cd "$(dirname "$0")/.."
ENGINE=$PWD/engine/work/test-engine
if pgrep -x Port >/dev/null; then echo "Quit Port first, then run this again."; exit 1; fi
if pgrep -f 'Port/(Engine|Iridium)/wine/bin/wineserver|port-dock-names/' >/dev/null; then
  echo "Port's Steam is still running. Open Port, stop Steam there, quit Port, then run this again."; exit 1
fi
[[ -x $ENGINE/wine/bin/wine && -d build/Port.app ]] || { echo "Build the app (scripts/build.sh) and the engine first."; exit 1; }
open -n --env PORT_ENGINE="$ENGINE" "$PWD/build/Port.app" && echo "Opened the test copy of Port."
