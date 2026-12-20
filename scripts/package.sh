#!/bin/zsh
# Wraps Port in a disk image that opens as an install window: the app, an arrow, and a shortcut to Applications.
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
rm -rf "$STAGE" build/Port.dmg build/Port-rw.dmg
mkdir -p "$STAGE/.background"
cp -R "$APP" "$STAGE/Port.app"
ln -s /Applications "$STAGE/Applications"
# The window people see when they open it: Port on the left, an arrow, Applications on the right.
swift scripts/dmg-background.swift build/dmg-bg.png 1 && swift scripts/dmg-background.swift build/dmg-bg@2x.png 2
tiffutil -cathidpicheck build/dmg-bg.png build/dmg-bg@2x.png -out "$STAGE/.background/background.tiff" >/dev/null 2>&1
rm -f build/dmg-bg.png build/dmg-bg@2x.png
hdiutil create -volname Port -srcfolder "$STAGE" -format UDRW -ov build/Port-rw.dmg >/dev/null
rm -rf "$STAGE"
DEVICE=$(hdiutil attach -readwrite -noverify -noautoopen build/Port-rw.dmg | awk '/Apple_HFS|APFS/ {print $1; exit}')
VOLUME=/Volumes/Port
osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "Port"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    try
      set pathbar visible of container window to false
    end try
    set the bounds of container window to {200, 120, 680, 448}
    set options to the icon view options of container window
    set arrangement of options to not arranged
    set icon size of options to 96
    set text size of options to 12
    set background picture of options to file ".background:background.tiff"
    set position of item "Port.app" of container window to {128, 142}
    set position of item "Applications" of container window to {352, 142}
    update without registering applications
    delay 1
    close
  end tell
end tell
APPLESCRIPT
chflags hidden "$VOLUME/.background" 2>/dev/null || true
sync
hdiutil detach "$DEVICE" -quiet || hdiutil detach "$DEVICE" -force -quiet
hdiutil convert build/Port-rw.dmg -format ULFO -o build/Port.dmg -ov >/dev/null
rm -f build/Port-rw.dmg

if xcrun stapler validate "$APP" >/dev/null 2>&1; then
  echo "Built build/Port.dmg ($(du -sh build/Port.dmg | cut -f1)): notarized app inside, opens without a warning."
else
  echo "Built build/Port.dmg ($(du -sh build/Port.dmg | cut -f1)): the app inside is NOT notarized; the other Mac must approve it once."
fi
