#!/bin/zsh
# Copies the installed engine to build/engine as it goes into a release, and names its version.
#   scripts/stage-engine.sh <version>      for example 26.4: the year, then a count of that year's engines
# Raise the count whenever the engine changes: Port replaces an installed engine whose version differs.
# Which CrossOver source the engine is built from is in docs/ENGINEERING.md, not in the number.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=${1:?usage: scripts/stage-engine.sh <version>}
[[ $VERSION =~ '^[0-9]{2}\.[0-9]+$' ]] || { echo "The engine's version is the year and a count, like 26.4" >&2; exit 1; }
FROM="$HOME/Library/Application Support/Port/Iridium"; [[ -d $FROM ]] || FROM="$HOME/Library/Application Support/Port/Engine"   # as 1.2 and earlier named it
TO=build/engine
rm -rf "$TO"; mkdir -p "$TO"
# Only these two. d3dmetal-4, if there is one, is a beta and not ours to hand out.
cp -R "$FROM/wine" "$FROM/d3dmetal" "$TO/"
# A few files are taken from engine/work/build when they were built after the installed engine's copy, for work
# that was built but not installed. Never an older one: the build folder also keeps what was tried and dropped,
# and that must not replace a newer file that is installed. Each one taken is named, so it can be checked.
newer() {  # newer <built file> <place in the staged engine>: true when the built one is the later of the two
  [[ -f $1 && $1 -nt "$FROM/${2#$TO/}" ]] && echo "   from engine/work/build, newer than the installed one: ${1#engine/work/build/}"
}
if newer engine/work/build/dlls/ntdll/i386-windows/ntdll.dll "$TO/wine/lib/wine/i386-windows/ntdll.dll"; then
  cp engine/work/build/dlls/ntdll/i386-windows/ntdll.dll "$TO/wine/lib/wine/i386-windows/ntdll.dll"
  /opt/homebrew/opt/mingw-w64/bin/i686-w64-mingw32-strip --strip-debug "$TO/wine/lib/wine/i386-windows/ntdll.dll"
fi
for arch in i686:i386 x86_64:x86_64; do   # which flags Steam's web helper is started with
  if newer engine/work/build/dlls/kernelbase/${arch#*:}-windows/kernelbase.dll "$TO/wine/lib/wine/${arch#*:}-windows/kernelbase.dll"; then
    cp engine/work/build/dlls/kernelbase/${arch#*:}-windows/kernelbase.dll "$TO/wine/lib/wine/${arch#*:}-windows/kernelbase.dll"
    /opt/homebrew/opt/mingw-w64/bin/${arch%:*}-w64-mingw32-strip --strip-debug "$TO/wine/lib/wine/${arch#*:}-windows/kernelbase.dll"
  fi
done
if newer engine/work/build/dlls/winemac.drv/winemac.so "$TO/wine/lib/wine/x86_64-unix/winemac.so"; then
  cp engine/work/build/dlls/winemac.drv/winemac.so "$TO/wine/lib/wine/x86_64-unix/winemac.so"
  strip -S -x "$TO/wine/lib/wine/x86_64-unix/winemac.so" 2>/dev/null
fi
# The window code of 1.1, for the Classic full-screen choice. It must be those very files.
cp -R engine/classic-26 "$TO/classic"; rm -f "$TO/classic/README.md"
(cd "$TO/classic" && grep -E '^ +[0-9a-f]{40}  ' "$OLDPWD/engine/classic-26/README.md" | sed 's/^ *//' | shasum -c --quiet) || { echo "engine/classic-26 isn't the window code of 1.1" >&2; exit 1; }
python3 engine/hide-paths.py "$TO" "$PWD"
codesign --verify "$TO/d3dmetal/external/D3DMetal.framework" || { echo "D3DMetal isn't as Apple signed it" >&2; exit 1; }
echo "$VERSION" > "$TO/version.txt"
echo "Staged engine $VERSION ($(du -sh "$TO" | cut -f1))"
