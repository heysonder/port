#!/bin/zsh
# Builds build/Port.app from the Xcode project, signed ad hoc, without opening Xcode.
#   scripts/build.sh                 the app alone (it uses the engine already in ~/Library/Application Support/Port)
#   scripts/build.sh --install       ...and copy it to /Applications
#   scripts/build.sh --with-engine   pack the installed engine inside the app, so it can set itself up on another Mac
#
# For a release other people can open without a warning, archive in Xcode instead (see docs/RELEASING.md).
set -euo pipefail
cd "$(dirname "$0")/.."
unset SDKROOT
ENGINE=0; [[ " $* " == *" --with-engine "* ]] && ENGINE=1

# build is a link to build.noindex: Spotlight skips folders with that ending, so the copies of
# Port.app in here don't show up next to the installed one when you search for Port.
[[ -e build ]] || { mkdir -p build.noindex; ln -s build.noindex build; }
if ! xcodebuild -project Port.xcodeproj -scheme Port -configuration Release -derivedDataPath build/xcode \
     CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PORT_WITH_ENGINE=$ENGINE \
     DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES STRIP_STYLE=all STRIP_SWIFT_SYMBOLS=YES build > build/xcodebuild.log 2>&1; then
  grep -E "error" build/xcodebuild.log | head -20 >&2   # a failed build must not fall through to an older app
  echo "The build failed. Full log: build/xcodebuild.log" >&2
  exit 1
fi
# An engine packed by an earlier --with-engine build stays in Xcode's folder. Left in an ordinary build it is taken
# for this app's own, and Port puts it in place of the installed one, however old it is.
if [[ $ENGINE == 0 ]]; then
  rm -f build/xcode/Build/Products/Release/Port.app/Contents/Resources/Engine.aar \
        build/xcode/Build/Products/Release/Port.app/Contents/Resources/EngineVersion.txt
fi
rm -rf build/Port.app
cp -R build/xcode/Build/Products/Release/Port.app build/Port.app
echo "Built build/Port.app ($(du -sh build/Port.app | cut -f1))"

if [[ " $* " == *" --install "* ]]; then
  rm -rf /Applications/Port.app
  cp -R build/Port.app /Applications/Port.app
  touch /Applications/Port.app
  echo "Installed /Applications/Port.app"
fi
