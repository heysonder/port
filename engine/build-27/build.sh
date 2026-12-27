#!/bin/zsh
# Builds the pieces of Port's native Apple silicon engine: upstream Wine 11.23 and FEX 2610.
set -u
cd ${0:A:h}/../work/native; N=$PWD
unset SDKROOT; export PATH="$N/llvm-mingw/bin:/opt/homebrew/opt/bison/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
echo "== FEX $(date +%T)"
git -C fex submodule update -q --init External/fmt External/range-v3 External/rpmalloc External/unordered_dense External/xxhash Source/Common/cpp-optparse || exit 1
if [[ ! -f fex/.port-patched ]]; then for p in recipe/fex/patches/*.patch; do git -C fex apply "$N/$p" || { echo "FEX patch failed: $p"; exit 1; }; done; touch fex/.port-patched; fi
for t in arm64ec:arm64ecfex aarch64:wow64fex; do triple=${t%%:*}; target=${t##*:}
  cmake -G Ninja -S fex -B fex-build-$triple -DCMAKE_TOOLCHAIN_FILE="$N/fex/Data/CMake/toolchain_mingw.cmake" -DMINGW_TRIPLE=$triple-w64-mingw32 -DCMAKE_BUILD_TYPE=Release -DENABLE_LTO=False -DBUILD_TESTING=OFF -DENABLE_ASSERTIONS=OFF -DBUILD_FEXCONFIG=OFF -DTUNE_CPU=generic -DTUNE_ARCH=generic > fex-$triple.log 2>&1 || { tail -20 fex-$triple.log; exit 1; }
  ninja -C fex-build-$triple $target >> fex-$triple.log 2>&1 || { grep -iE 'error' fex-$triple.log | head; exit 1; }
done
ls -la fex-build-arm64ec/Bin/*.dll fex-build-aarch64/Bin/*.dll
echo "== Wine $(date +%T)"
mkdir -p wine-build && cd wine-build
if [[ ! -f Makefile ]]; then ../wine/configure --prefix="$N/dist" --enable-archs=arm64ec,aarch64,i386 --with-mingw --disable-tests --without-x --without-alsa --without-capi --with-coreaudio --without-cups --without-dbus --without-fontconfig --with-freetype --with-gnutls --without-gphoto --without-gstreamer --without-krb5 --without-netapi --without-oss --without-pulse --without-sane --with-sdl --without-udev --without-usb --without-v4l2 --without-pcap --without-ffmpeg --without-vulkan CC=/usr/bin/clang CXX=/usr/bin/clang++ arm64ec_CC=arm64ec-w64-mingw32-clang aarch64_CC=aarch64-w64-mingw32-clang i386_CC=i686-w64-mingw32-clang > ../wine-configure.log 2>&1 || { tail -15 ../wine-configure.log; exit 1; }; fi
grep -E 'warning|WARNING|provision' ../wine-configure.log | head -12
nice -n 5 make -j$(sysctl -n hw.ncpu) > ../wine-make.log 2>&1 || { grep -nE 'error|Error' ../wine-make.log | head -12; exit 1; }
make install > ../wine-install.log 2>&1 || { tail -8 ../wine-install.log; exit 1; }
echo "== done $(date +%T)"; find "$N/dist" -maxdepth 4 | head -20; file "$(find "$N/dist" -name ntdll.so | head -1)"
