#!/bin/zsh
# Puts the native engine together after a Wine build: FEX, DXMT, Port's app ID and Apple's permission, signature.
set -e; cd ${0:A:h}/../work/native
W=dist/lib/wine/aarch64-windows U=dist/lib/wine/aarch64-unix A=dist/lib/wine/aarch64-unix/wine.app X=dxmt/v0.81
cp fex-build-arm64ec/Bin/libarm64ecfex.dll $W/xtajit64.dll; cp fex-build-aarch64/Bin/libwow64fex.dll $W/xtajit.dll
for n in libarm64ecfex libwow64fex; do /usr/bin/clang++ -std=c++17 -O2 -shared -fPIC -o $U/$n.so recipe/fex/fexunixlib_darwin.cpp; codesign -f -s - $U/$n.so 2>/dev/null; done
cp $X/aarch64-windows/*.dll $W/; cp $X/i386-windows/*.dll dist/lib/wine/i386-windows/; cp shims/nvapi64.dll $W/nvapi64.dll; cp $X/aarch64-unix/winemetal.so $U/
otool -l $U/winemetal.so | grep -q 'path @loader_path/ ' || install_name_tool -add_rpath @loader_path/ $U/winemetal.so 2>/dev/null; codesign -f -s - $U/winemetal.so 2>/dev/null
plutil -replace CFBundleIdentifier -string sh.cmf.port.wine $A/Contents/Info.plist; cp signing/PortEngine.provisionprofile $A/Contents/embedded.provisionprofile
SHA=$(codesign -d --extract-certificates=signing/cert "$(find signing/dd/Build/Products -name PortEngine.app -maxdepth 3 | head -1)" 2>/dev/null; shasum signing/cert0 | cut -d' ' -f1 | tr a-f A-F)
codesign -f -s "$SHA" --entitlements signing/loader.entitlements --generate-entitlement-der $A 2>/dev/null; codesign --verify --strict $A && echo "engine assembled and signed"
for p in prefix cellar; do [[ -d $p/drive_c/windows/system32 ]] || continue; cp $X/aarch64-windows/*.dll $W/nvapi64.dll shims/nvapi64_dxmt.dll $p/drive_c/windows/system32/; cp $X/i386-windows/*.dll $p/drive_c/windows/syswow64/; done
