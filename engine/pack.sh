#!/bin/zsh
# pack.sh <wine install dir> <d3dmetal dir> <output dir>
# Turns a Wine install tree into the engine the app ships: only the files needed at run time, with debug
# information stripped. Output layout:  <output>/wine/{bin,lib,share}   <output>/d3dmetal/{wine,external}
set -euo pipefail
SRC=$1 D3D=$2 OUT=$3
MINGW=/opt/homebrew/opt/mingw-w64/bin
rm -rf "$OUT/wine"; mkdir -p "$OUT/wine/bin" "$OUT/wine/share"
cp "$SRC/bin/wine" "$SRC/bin/wineserver" "$OUT/wine/bin/"
cp -R "$SRC/lib" "$OUT/wine/lib"
cp -R "$SRC/share/wine" "$OUT/wine/share/wine"
echo port > "$OUT/wine/share/wine/port-user"                    # what this engine calls the Windows user (patch 0026)
find "$OUT/wine/lib" -name '*.a' -delete                       # import libraries are only for building against Wine
# Windows-side modules: the debug sections are most of their size.
for arch tool in x86_64-windows x86_64-w64-mingw32-strip i386-windows i686-w64-mingw32-strip; do
  find "$OUT/wine/lib/wine/$arch" -type f \( -name '*.dll' -o -name '*.exe' -o -name '*.drv' -o -name '*.sys' -o -name '*.ocx' \
       -o -name '*.cpl' -o -name '*.acm' -o -name '*.ax' -o -name '*.ds' -o -name '*.com' -o -name '*.msstyles' \) -print0 \
    | xargs -0 -n 64 -P 8 $MINGW/$tool --strip-debug 2>/dev/null || true
done
# Mac-side binaries.
find "$OUT/wine/bin" "$OUT/wine/lib" -type f \( -name '*.so' -o -name '*.dylib' -o -perm -u+x \) -print0 | while IFS= read -r -d '' f; do
  file -b "$f" | grep -q Mach-O && strip -S -x "$f" 2>/dev/null || true
done
if [[ "$D3D" != "$OUT/d3dmetal" ]]; then rm -rf "$OUT/d3dmetal"; cp -R "$D3D" "$OUT/d3dmetal"; fi
du -sh "$OUT/wine" "$OUT/d3dmetal"
