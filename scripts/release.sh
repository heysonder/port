#!/bin/zsh
# Builds everything a GitHub release of Port needs, into build/release. It publishes nothing.
#   scripts/release.sh <version> <engine version>              for example 1.1 26.3.0-1
#   scripts/release.sh <version> <engine version> <Port.app>   the same from an app notarized through Xcode (see docs/RELEASING.md)
#
#   Port.dmg        for people installing Port
#   Port.zip        what Port downloads to update itself
#   Port.zip.sig    proves that file came from here; Port refuses an update without it
#
# The key is "Port update key" in the login keychain (scripts/update-key.swift makes one). Keep a copy somewhere
# safe: with it gone, the copies of Port already out there can't be updated.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=${1:?usage: scripts/release.sh <version> <engine version>}; ENGINE=${2:?usage: scripts/release.sh <version> <engine version>}
APP=${3:+${3:A}}
if [[ -z $APP ]]; then
sed -i '' -E "s/MARKETING_VERSION = [^;]+;/MARKETING_VERSION = $VERSION;/" Port.xcodeproj/project.pbxproj
scripts/stage-engine.sh "$ENGINE"
export PORT_ENGINE=$PWD/build/engine
scripts/package.sh
APP=$PWD/build/Port.app
else
scripts/package.sh "$APP"
fi
[[ $(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist") == $VERSION && $(<"$APP/Contents/Resources/EngineVersion.txt") == $ENGINE ]] \
  || { echo "That app isn't version $VERSION with engine $ENGINE" >&2; exit 1; }
if grep -rqaF "$HOME/" "$APP" build/engine; then echo "Something in the release names your home folder" >&2; exit 1; fi
OUT=build/release; rm -rf "$OUT"; mkdir -p "$OUT"
mv build/Port.dmg "$OUT/"
ditto -ck --sequesterRsrc --keepParent "$APP" "$OUT/Port.zip"
swiftc -o build/update-key scripts/update-key.swift
key() { security find-generic-password -s "Port update key" -a port -w; }
[[ $(key | build/update-key public) == $(plutil -extract PortUpdateKey raw "$APP/Contents/Info.plist") ]] \
  || { echo "The key in the keychain isn't the one this app trusts" >&2; exit 1; }
key | build/update-key sign "$OUT/Port.zip" > "$OUT/Port.zip.sig"
ls -lh "$OUT"
echo "To publish:"
echo "  cd build/release && gh release create v$VERSION 'Port.dmg#Download Port for Mac (Port.dmg)' 'Port.zip#Only for automatic updates (Port.zip)' 'Port.zip.sig#Only for automatic updates (Port.zip.sig)' --title 'Port $VERSION' --notes-file <notes>"
