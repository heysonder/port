#!/bin/zsh
# Wraps Port in a disk image: the app, a shortcut to Applications, and a short note.
#   scripts/package.sh path/to/Port.app     a notarized app exported from Xcode's Organizer (see docs/RELEASING.md)
#   scripts/package.sh                      builds one here instead, signed ad hoc; another Mac has to be told to open it
# The result is build/Port.dmg.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -ge 1 ]]; then
  APP=${1:A}
  [[ -f "$APP/Contents/Resources/Engine.aar" ]] || { echo "$APP has no engine inside. Archive it in Xcode, or build with --with-engine." >&2; exit 1; }
else
  scripts/build.sh --with-engine
  APP=$PWD/build/Port.app
fi

STAGE=build/dmg
rm -rf "$STAGE" build/Port.dmg
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/Port.app"
ln -s /Applications "$STAGE/Applications"
cp Resources/"Read Me.txt" "$STAGE/Read Me.txt"
hdiutil create -volname Port -srcfolder "$STAGE" -format ULFO -ov build/Port.dmg >/dev/null 2>&1
rm -rf "$STAGE"

if xcrun stapler validate "$APP" >/dev/null 2>&1; then
  echo "Built build/Port.dmg ($(du -sh build/Port.dmg | cut -f1)): notarized app inside, opens without a warning."
else
  echo "Built build/Port.dmg ($(du -sh build/Port.dmg | cut -f1)): the app inside is NOT notarized; the other Mac must approve it once."
fi
