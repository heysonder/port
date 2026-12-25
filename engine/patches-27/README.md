# Iridium 27's patches

Port's changes to Wine for Iridium 27, the Apple silicon engine. [CHANGELOG.md](CHANGELOG.md) says what they do for
games, and each patch starts with what it is for and where its code comes from. Like
[Iridium 26's](../../docs/PATCHES.md), they were written with AI. They are under Wine's license,
[LGPL 2.1 or later](LICENSE).

## Applying them

They go on [Wine 12.0-rc3](https://dl.winehq.org/wine/source/12.0/wine-12.0-rc3.tar.xz) (SHA-256
`99e8c611ad69ceeabc62862d9bea4b11e8b81d8e3c3f9dcdf503311dfd3b60e5`), in number order. In the unpacked source:

```sh
for p in /path/to/engine/patches-27/*.patch; do patch -p1 < "$p" || break; done
```

0100 has to go first: it holds the [Highball](https://github.com/gauthierpiarrette/highball-engine) patches that others
build on. Without it, 0101, 0113, 0114, 0115 and 0117 don't apply to plain Wine.

Numbers 0103 and 0138 are missing on purpose. 0103 isn't used. 0138, for games without raw input, isn't finished.

0136 and 0137 are new in 27.4, and 0135 changed in it. 0139 is new in 27.5, and 0140 in 27.6. 0141 to 0144 came
with Battle.net, and aren't in a released engine yet; 0144 is for every 32-bit program.

## Building

You need an Apple silicon Mac with Xcode, [llvm-mingw](https://github.com/mstorsjo/llvm-mingw) (Clang 23.1.2 was used)
and, from Homebrew, `bison`, `pkgconf`, `gettext`, `freetype`, `gnutls` and `sdl2` (and `cmake` and `ninja` for FEX).
With llvm-mingw's `bin` and Homebrew's `bison` first on `PATH`, in an empty folder beside the source:

```sh
../wine-12.0-rc3/configure --prefix="$PWD/../dist" --enable-archs=arm64ec,aarch64,i386 --with-mingw --disable-tests \
  --without-x --without-alsa --without-capi --with-coreaudio --without-cups --without-dbus --without-fontconfig \
  --with-freetype --with-gnutls --without-gphoto --without-gstreamer --without-krb5 --without-netapi --without-oss \
  --without-pulse --without-sane --with-sdl --without-udev --without-usb --without-v4l2 --without-pcap \
  --without-ffmpeg ac_cv_lib_soname_MoltenVK=libMoltenVK.dylib CC=/usr/bin/clang CXX=/usr/bin/clang++ \
  arm64ec_CC=arm64ec-w64-mingw32-clang \
  aarch64_CC=aarch64-w64-mingw32-clang i386_CC=i686-w64-mingw32-clang
make -j"$(sysctl -n hw.ncpu)" && make install
```

These are the options Iridium 27 is built with. `ac_cv_lib_soname_MoltenVK` turns Vulkan on without MoltenVK
installed; the engine opens it by that name, from `lib/external`. Port's is MoltenVK 1.4.1 with the patch in
[`../patches/moltenvk`](../patches/moltenvk), for arm64.

## Making it an engine

Wine alone isn't the whole engine. In `dist/lib`, it also needs:

- **FEX 2610**, for 32-bit programs, with Highball's FEX patches. [`engine/native/build.sh`](../native/build.sh) builds
  it, and [`engine/native/assemble.sh`](../native/assemble.sh) shows how its Unix helper is built. The two DLLs become
  `xtajit64.dll` and `xtajit.dll` in `wine/aarch64-windows`.
- **D3DMetal 4 and Apple's translator**, from Apple's Game Porting Toolkit 4.0 beta 4, which has its own license and
  isn't in this repository. `external` goes in as it is, `libcrossarchitecture` beside Wine's own files, and the rest
  into `d3dmetal/aarch64-windows` and `d3dmetal/aarch64-unix`, which `WINEDLLPATH` names. `nvngx-on-metalfx.dll`
  becomes `nvngx.dll`, and `nvngx.so` is a link to `external/libd3dshared.dylib`.
- **A signature** on `wine/aarch64-unix/wine.app` with [`loader.entitlements`](../native/loader.entitlements) and a
  provisioning profile that allows `com.apple.developer.cross-architecture-support`, for your own team and app ID.

[`scripts/dev/iridium27.sh`](../../scripts/dev/iridium27.sh) then packs it: `loader-input` and `loader` for a Developer
ID loader made in Xcode, `pack` for the archive, and `sign` for Port's update signature. It expects the engine,
llvm-mingw and the toolkit in `engine/work/native`, which isn't in the repository.
