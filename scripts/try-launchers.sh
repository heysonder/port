#!/bin/zsh
# Opens this copy of Port, with Epic Games and Battle.net, as "Port Launchers": an app of its own with its own folder,
# engine, cellar, settings and logins. The real Port and its engine are neither read nor changed.
#
#   scripts/try-launchers.sh             open it
#   scripts/try-launchers.sh engine <E>  put an Iridium 27 built here into its folder (an APFS clone)
#   scripts/try-launchers.sh app         only make build/Port Launchers.app from build/Port.app
#   scripts/try-launchers.sh remove      take away its folder, settings and app
#
# It doesn't open while the real Port or its Steam is running: the real Port would count this one's Windows programs as
# its own, and both Steams answer the same calls to show their windows.
set -euo pipefail
cd "$(dirname "$0")/.."
FOLDER="$HOME/Library/Application Support/Port Launchers"
APP="$PWD/build/Port Launchers.app"
ID=sh.cmf.portlaunchers

ours() { pgrep -f "$FOLDER/Iridium 27/.*wineserver|Port Launchers.app/Contents/MacOS" >/dev/null; }

make_app() {
  [[ -d build/Port.app ]] || { echo "Build the app first (scripts/build.sh)." >&2; exit 1; }
  rm -rf "$APP"; cp -cR build/Port.app "$APP"
  local info="$APP/Contents/Info.plist"
  # Its own identity, so macOS gives it its own preferences and caches; no links of Port's, which would open the wrong one.
  plutil -replace CFBundleIdentifier -string $ID "$info"
  plutil -replace CFBundleName -string "Port Launchers" "$info"
  plutil -replace CFBundleDisplayName -string "Port Launchers" "$info"
  plutil -remove CFBundleURLTypes "$info"
  # Read by main.swift before anything else. No updates: one would put the released Port in this one's place.
  plutil -replace PortEnvironment -json '{"PORT_HOME":"~/Library/Application Support/Port Launchers","PORT_IRIDIUM":"27","PORT_UPDATE_FEED":"file:///dev/null"}' "$info"
  codesign -f -s - --preserve-metadata=entitlements "$APP" 2>/dev/null
  codesign --verify --strict "$APP"
}

case ${1:-open} in
app) make_app; echo "Made $APP";;
engine)
  SRC=${2:?usage: try-launchers.sh engine <engine folder>}
  ours && { echo "Quit Port Launchers and stop its programs first." >&2; exit 1; }
  [[ -x $SRC/bin/wine && -x $SRC/bin/wineserver && -f $SRC/lib/external/libd3dshared.dylib ]] || { echo "$SRC isn't a whole engine" >&2; exit 1; }
  codesign --verify --strict "$SRC/lib/wine/aarch64-unix/wine.app"
  mkdir -p "$FOLDER"; rm -rf "$FOLDER/Iridium 27.new"; cp -cR "$SRC" "$FOLDER/Iridium 27.new"
  rm -rf "$FOLDER/Iridium 27"; mv "$FOLDER/Iridium 27.new" "$FOLDER/Iridium 27"
  echo "Iridium $(<"$FOLDER/Iridium 27/version.txt") is in $FOLDER";;
open)
  if pgrep -f '^/Applications/Port\.app/Contents/MacOS/Port|/Port\.app/Contents/MacOS/Port$' >/dev/null; then echo "Quit Port first, then run this again."; exit 1; fi
  if pgrep -f 'Application Support/Port/(Engine|Iridium|Iridium 27)/.*wineserver' >/dev/null; then
    echo "Port's Steam is still running. Open Port, stop Steam there, quit Port, then run this again."; exit 1
  fi
  [[ -x "$FOLDER/Iridium 27/bin/wine" ]] || { echo "Its engine isn't there yet: scripts/try-launchers.sh engine <engine folder>" >&2; exit 1; }
  ours || make_app
  open "$APP" && echo "Opened Port Launchers.";;
remove)
  ours && { echo "Quit Port Launchers and stop its programs first." >&2; exit 1; }
  rm -rf "$FOLDER" "$APP" "$HOME/Library/Caches/$ID" "$HOME/Library/HTTPStorages/$ID" "$HOME/Library/Saved Application State/$ID.savedState"
  defaults delete $ID 2>/dev/null || true
  echo "Removed Port Launchers.";;
*) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 1;;
esac
