#!/bin/zsh
# Builds Port's engine from source.
#
#   engine/build.sh [--fresh] [output folder]      default: ~/Library/Application Support/Port/Engine
#
# The Wine source is unpacked and patched once, into engine/work/wine, and after that built as it is there, so
# that it can be worked on in place. --fresh throws that folder and the build away and starts again from the
# download and engine/patches-26: use it for a release, and whenever the patches have changed. Without it, the
# script says so when the folder no longer matches the patches.
#
# What it builds: Wine 11.0 from the source CodeWeavers publishes for CrossOver 26.3 (the Wine with the Mac
# fixes Steam needs), plus the patches in engine/patches-26, as a 64-bit Intel build that runs under Rosetta and
# handles 32-bit Windows programs through WoW64. Apple's D3DMetal comes prebuilt from the Game Porting Toolkit.
#
# Needs: Xcode, Rosetta, and from Homebrew: mingw-w64 bison pkgconf freetype gnutls sdl2
# Everything it downloads and builds stays in engine/work (about 6 GB). A full build takes about ten minutes.
set -euo pipefail
cd "$(dirname "$0")"
FRESH=0; [[ ${1:-} == --fresh ]] && { FRESH=1; shift; }
HERE=$PWD; WORK=$HERE/work; OUT=${1:-$HOME/Library/Application Support/Port/Engine}
export PATH="/opt/homebrew/opt/bison/bin:/opt/homebrew/opt/mingw-w64/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
unset SDKROOT
mkdir -p "$WORK/downloads"

fetch() {  # fetch <url> <sha256>: download once, and refuse a file that doesn't match
  local file="$WORK/downloads/${1:t}"
  [[ -f $file ]] || curl -fL --retry 3 -o "$file" "$1"
  [[ $(shasum -a 256 "$file" | cut -d' ' -f1) == $2 ]] || { echo "checksum mismatch: $file" >&2; exit 1; }
}

echo "== sources"
fetch https://media.codeweavers.com/pub/crossover/source/crossover-sources-26.3.0.tar.gz \
      ac99c8ca4b3848f3e81784135f023df266b61c2345726ea55a50b3e030dd6872
# WineHQ's official macOS package, used only for its prebuilt Intel support libraries (FreeType, GnuTLS, SDL2,
# MoltenVK and what they depend on). Wine loads them at run time.
fetch https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.0_1/wine-stable-11.0_1-osx64.tar.xz \
      b50dc50ec7f41d58b115a6b685d4d1315ba3c797bd3aa0f49213f2703cb82388
# Apple's Game Porting Toolkit 3.0, repackaged by Gcenx: the source of D3DMetal.
fetch https://github.com/Gcenx/game-porting-toolkit/releases/download/Game-Porting-Toolkit-3.0-3/game-porting-toolkit-3.0-3.tar.xz \
      d377683937340f914823dbb2e1252b329cbf834ff58907d0293db8cebf0e392e

# What the patches are right now, as one number: their names and contents.
PATCHES=$(cd "$HERE/patches-26" && shasum -a 256 *.patch | shasum -a 256 | cut -d' ' -f1)
if (( FRESH )); then
  echo "   starting again from the download and engine/patches-26"
  rm -rf "$WORK/wine" "$WORK/build" "$WORK/dist"
fi
if [[ ! -d $WORK/wine ]]; then
  tar -xzf "$WORK/downloads/crossover-sources-26.3.0.tar.gz" -C "$WORK" sources/wine
  mv "$WORK/sources/wine" "$WORK/wine"; rmdir "$WORK/sources"
  for patch in "$HERE"/patches-26/*.patch; do
    echo "   applying ${patch:t}"
    patch -d "$WORK/wine" -p1 --quiet < "$patch"
  done
  echo "$PATCHES" > "$WORK/wine/.port-patches"
elif [[ $(cat "$WORK/wine/.port-patches" 2>/dev/null) != $PATCHES ]]; then
  echo "!! engine/work/wine was not made from the patches as they are now: it is built as it is." >&2
  echo "!! What comes out may not be what engine/patches-26 describes. For that, run: engine/build.sh --fresh" >&2
fi

if [[ ! -d $WORK/libs ]]; then
  mkdir -p "$WORK/libs-unpack" && tar -xf "$WORK/downloads/wine-stable-11.0_1-osx64.tar.xz" -C "$WORK/libs-unpack"
  mkdir "$WORK/libs"; cp -R "$WORK"/libs-unpack/*.app/Contents/Resources/wine/lib/*.dylib "$WORK/libs/"
  rm -rf "$WORK/libs-unpack"
fi

if [[ ! -d $WORK/d3dmetal ]]; then
  mkdir -p "$WORK/gptk-unpack" && tar -xf "$WORK/downloads/game-porting-toolkit-3.0-3.tar.xz" -C "$WORK/gptk-unpack"
  G=$(echo "$WORK"/gptk-unpack/*.app/Contents/Resources/wine/lib)
  mkdir -p "$WORK/d3dmetal/wine/x86_64-windows" "$WORK/d3dmetal/wine/x86_64-unix"
  cp -R "$G/external" "$WORK/d3dmetal/external"
  # Each Direct3D DLL pairs with a Mac-side library of the same name; all of those are libd3dshared.
  for name in atidxx64 d3d10 d3d11 d3d12 dxgi nvapi64 nvngx; do
    cp "$G/wine/x86_64-windows/$name.dll" "$WORK/d3dmetal/wine/x86_64-windows/"
    ln -s ../../external/libd3dshared.dylib "$WORK/d3dmetal/wine/x86_64-unix/$name.so"
  done
  cp "$G/wine/x86_64-windows/d3d10core.dll" "$WORK/d3dmetal/wine/x86_64-windows/"
  rm -rf "$WORK/gptk-unpack"
fi

echo "== configure"
mkdir -p "$WORK/build" && cd "$WORK/build"
for lib in "$WORK"/libs/*.dylib; do ln -sf "$lib" .; done   # build tools that use FreeType look for it beside themselves
if [[ ! -f Makefile ]]; then
  # The two ac_cv values pin the names Wine uses to load FreeType and GnuTLS; configure misreads them from
  # these particular libraries, and Wine then finds no fonts.
  CC="clang -arch x86_64" CXX="clang++ -arch x86_64" MACOSX_DEPLOYMENT_TARGET=12.0 \
  LDFLAGS="-L$WORK/libs" \
  FREETYPE_CFLAGS="-I/opt/homebrew/opt/freetype/include/freetype2" FREETYPE_LIBS="-L$WORK/libs -lfreetype" \
  GNUTLS_CFLAGS="-I/opt/homebrew/opt/gnutls/include" GNUTLS_LIBS="-L$WORK/libs -lgnutls" \
  SDL2_CFLAGS="-I/opt/homebrew/include/SDL2 -D_THREAD_SAFE" SDL2_LIBS="-L$WORK/libs -lSDL2" \
  arch -x86_64 ../wine/configure --build=x86_64-apple-darwin --enable-archs=i386,x86_64 --prefix="$WORK/dist" \
    --disable-tests --without-x --without-alsa --without-capi --without-dbus --without-oss --without-pulse \
    --without-udev --without-v4l2 --without-gphoto --without-sane --without-cups --without-krb5 --without-netapi \
    --without-gstreamer --without-pcap --without-usb --without-wayland --without-ffmpeg --without-pcsclite \
    --with-freetype --with-gnutls --with-sdl --with-vulkan --with-coreaudio --with-mingw \
    ac_cv_lib_soname_freetype=libfreetype.6.dylib ac_cv_lib_soname_gnutls=libgnutls.30.dylib > configure.log 2>&1
fi

echo "== build"
arch -x86_64 make -j"$(sysctl -n hw.ncpu)" > make.log 2>&1
rm -rf "$WORK/dist"
arch -x86_64 make install -j"$(sysctl -n hw.ncpu)" > install.log 2>&1
cp -R "$WORK"/libs/*.dylib "$WORK/dist/lib/"

echo "== pack"
mkdir -p "$OUT"
"$HERE/pack.sh" "$WORK/dist" "$WORK/d3dmetal" "$OUT"
echo "Engine ready in $OUT"
