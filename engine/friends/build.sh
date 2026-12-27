#!/bin/zsh
# Builds port-friends.exe, the small Windows program Port runs beside Steam to ask who is online (friends.c).
#   engine/friends/build.sh [where to put it]
# Xcode runs this while it builds the app. It needs the Windows compiler the engine is built with
# (brew install mingw-w64); without one the app is built without it, and Home has no Friends.
set -e; cd ${0:A:h}
OUT=${1:-../../build/port-friends.exe}; mkdir -p ${OUT:h}
CC=${MINGW_CC:-$(PATH=$PATH:/opt/homebrew/bin:/usr/local/bin whence -p x86_64-w64-mingw32-gcc || true)}
if [[ -z $CC ]]; then
  rm -f $OUT
  echo "warning: no x86_64-w64-mingw32-gcc, so port-friends.exe was not built and Home will have no Friends"
  exit 0
fi
PATH=${CC:h}:$PATH $CC -O2 -s -Wall -Wl,--no-insert-timestamp -o $OUT friends.c -ladvapi32
echo "Built $OUT"
