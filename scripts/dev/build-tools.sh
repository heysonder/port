#!/bin/zsh
# Compiles the helper programs the other scripts here use, into build/dev:
#   pidwins        lists a process's windows (Mac side)
#   clickplay.exe  presses "Play!" in a Unity launcher window (Windows side, run inside Wine)
#   wininput.exe   clicks, holds keys and moves the mouse in the game window (Windows side)
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p build/dev
swiftc -O scripts/dev/pidwins.swift -o build/dev/pidwins
for tool in clickplay wininput; do
  /opt/homebrew/opt/mingw-w64/bin/x86_64-w64-mingw32-gcc -O2 -o build/dev/$tool.exe scripts/dev/$tool.c
done
ls build/dev/pidwins build/dev/clickplay.exe build/dev/wininput.exe
