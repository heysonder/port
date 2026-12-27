#!/bin/zsh
# Builds companion.dylib, which Port loads beside the programs its engine runs. The engine itself stays as it is.
#   engine/companion/build.sh [where to put it] [signing identity]
# Xcode runs this while it builds the app.
set -e; cd ${0:A:h}
OUT=${1:-../../build/companion.dylib}; mkdir -p ${OUT:h}
xcrun --sdk macosx clang -arch x86_64 -arch arm64 -mmacosx-version-min=14.0 -O2 -Wall -fno-objc-arc -dynamiclib -framework Foundation \
  -install_name @rpath/companion.dylib recorder.m counter.m identity.m icon.m hide.m guard.c images.c -o $OUT
# Apple notarizes only code signed for the hardened runtime, with the time noted.
if [[ ${2:--} == - ]]; then codesign -f -s - $OUT 2>/dev/null; else codesign -f -s $2 -o runtime --timestamp $OUT; fi
echo "Built $OUT"
