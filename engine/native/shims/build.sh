#!/bin/zsh
# Builds Port's nvapi64 stand-in (ARM64X, marked as one of Wine's own) and puts it in place.
set -e; cd ${0:A:h}/../../work/native; B=$PWD/llvm-mingw/bin
$B/arm64ec-w64-mingw32-clang -O2 -c -o shims/ec.o shims/nvapi64.c; $B/aarch64-w64-mingw32-clang -O2 -c -o shims/a64.o shims/nvapi64.c
$B/arm64ec-w64-mingw32-clang -marm64x -shared -o shims/nvapi64.dll shims/ec.o shims/a64.o -ld3d11; wine-build/tools/winebuild/winebuild --builtin shims/nvapi64.dll
for d in dist/lib/wine/aarch64-windows prefix/drive_c/windows/system32 cellar/drive_c/windows/system32; do cp shims/nvapi64.dll $d/nvapi64.dll.new; mv -f $d/nvapi64.dll.new $d/nvapi64.dll; done; echo "nvapi64 built"
