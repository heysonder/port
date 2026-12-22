#!/bin/zsh
# Iridium 27, the experimental engine (Wine 12 for Apple silicon, D3DMetal 4, Apple's translator). Port downloads it
# from a GitHub release of heysonder/port the first time someone picks it (EngineKind.Iridium27Download); a
# development build also finds it in "Iridium 27" beside its other folders, or downloads what iridium27.url names.
#
#   scripts/dev/iridium27.sh install [engine]     copy an engine into place (APFS clone: instant, takes no room)
#   scripts/dev/iridium27.sh pack [engine]        slim it down, give it its own copies of the Homebrew libraries, put
#                                                 the Developer ID loader in, and pack it as build/iridium27/Iridium27.aar
#   scripts/dev/iridium27.sh sign                 sign Iridium27.aar into Iridium27.aar.sig with "Port update key",
#                                                 write its version and sizes into EngineKind.swift, print the upload
#   scripts/dev/iridium27.sh loader-input [engine] stage the engine's loader for engine/iridium27-loader (Xcode)
#   scripts/dev/iridium27.sh loader <Iridium.app> check the loader Xcode exported (Direct Distribution) and keep it
#                                                 in build/iridium27/loader for pack
#   scripts/dev/iridium27.sh resign <profile> [engine]  the same without Xcode's export: sign the engine's loader with a
#                                                 local Developer ID certificate and a Developer ID profile
#   scripts/dev/iridium27.sh libraries [engine]   give an installed engine its own Homebrew libraries, in place
#   scripts/dev/iridium27.sh remove               take the installed engine away again (its cellar stays)
#
# [engine] is an installed Wine 12 build put together by engine/work/native/assemble-12.sh; dist12s by default.
# IRIDIUM27_VERSION names the packed engine (27.2 by default). IRIDIUM27_DEV_LOADER=1 lets pack use the engine's own
# development-signed loader, which runs on the Macs in its profile only; sign refuses such an archive.
# Nothing here touches Iridium 26 ("Iridium") or either cellar.
set -euo pipefail
N=${0:A:h:h:h}/engine/work/native
PORT="$HOME/Library/Application Support/Port"
DEST="$PORT/Iridium 27"
REPO=${0:A:h:h:h}
OUT=${IRIDIUM27_OUT:-$REPO/build/iridium27}
VERSION=${IRIDIUM27_VERSION:-27.2}
TAG=iridium-$VERSION
BREW=${HOMEBREW_PREFIX:-/opt/homebrew}
MOLTENVK=$REPO/engine/work/moltenvk-1.4.1/Package/Release/MoltenVK/dynamic/dylib/macOS/libMoltenVK.dylib
LOADER=lib/wine/aarch64-unix/wine.app

running() { pgrep -f "$DEST/.*wineserver" >/dev/null 2>&1; }
check() {   # the loader carries the cross-architecture entitlement through its signature and provisioning profile
  codesign --verify --strict "$1/$LOADER" || { echo "The loader's signature doesn't hold in $1" >&2; exit 1; }
  [[ -f "$1/lib/external/libd3dshared.dylib" && -x "$1/bin/wineserver" ]] || { echo "$1 isn't a whole engine" >&2; exit 1; }
}
profile() { security cms -D -i "$1/Contents/embedded.provisionprofile" 2>/dev/null; }
# A Developer ID profile names no Macs (ProvisionsAllDevices); a development one lists the Macs it runs on.
is_distribution() { local p; p=$(profile "$1") || return 1; [[ $p == *ProvisionsAllDevices* && $p != *ProvisionedDevices* ]]; }
# The build of a loader (the linker's UUID, which signing leaves alone): whether a signed copy was made from this
# engine's loader. The same sources give the same UUID, so a rebuild that leaves loader/ alone keeps it.
uuid() { otool -l "$1" | awk '/LC_UUID/ {getline; getline; print $2}'; }
loader_code() { uuid "$1/Contents/MacOS/wine"; }

# A loader for other people's Macs: Developer ID, hardened runtime, Apple's entitlement granted by a Developer ID
# profile (one that names no Macs), no debugging allowed.
verify_loader() {
  local APP=$1 info ents
  codesign --verify --strict --deep "$APP" || { echo "Its signature doesn't hold" >&2; exit 1; }
  info=$(codesign -dvv "$APP" 2>&1); ents=$(codesign -d --entitlements - --xml "$APP" 2>/dev/null || true)
  [[ $info == *"Authority=Developer ID Application:"* ]] || { echo "It isn't signed with a Developer ID" >&2; exit 1; }
  [[ $info == *"(runtime)"* ]] || { echo "It doesn't have the hardened runtime, which notarization needs" >&2; exit 1; }
  [[ $info == *"Identifier=sh.cmf.port.wine"* && $info == *"TeamIdentifier=R8VQT6V47K"* ]] || { echo "It isn't sh.cmf.port.wine of team R8VQT6V47K" >&2; exit 1; }
  for e in com.apple.developer.cross-architecture-support com.apple.security.cs.disable-library-validation com.apple.security.cs.allow-dyld-environment-variables; do
    [[ $ents == *"<key>$e</key><true/>"* || $ents == *"<key>$e</key>"*"<true/>"* ]] || { echo "It lacks $e" >&2; exit 1; }
  done
  [[ $ents != *"get-task-allow</key><true/>"* ]] || { echo "It still allows debugging (get-task-allow), which a Developer ID copy mustn't" >&2; exit 1; }
  is_distribution "$APP" || { echo "Its provisioning profile isn't a Developer ID one (it lists Macs, or there is none)" >&2; exit 1; }
  profile "$APP" | grep -q cross-architecture-support || { echo "Its profile doesn't grant the cross-architecture entitlement" >&2; exit 1; }
  echo "Signed: $(print -r -- "$info" | sed -n 's/^Authority=\(Developer ID Application.*\)/\1/p'), hardened runtime, Developer ID profile \"$(profile "$APP" | plutil -extract Name raw -)\""
  if xcrun stapler validate "$APP" >/dev/null 2>&1; then echo "Notarized, ticket stapled."
  else echo "Not stapled. Port's download isn't quarantined, so Gatekeeper doesn't look; spctl says: $(spctl -a -t exec "$APP" 2>&1 | tr '\n' ' ')"; fi
}
keep_loader() {
  rm -rf "$OUT/loader"; mkdir -p "$OUT/loader"; ditto "$1" "$OUT/loader/wine.app"
  echo "Kept in $OUT/loader/wine.app; pack puts it in every engine built from the same loader."
}

# Wine's Unix modules open FreeType, GnuTLS and SDL by name (dlopen "libfreetype.6.dylib"). On a development Mac
# dyld finds them in Homebrew; an engine handed out carries its own in lib/external, which Port puts on
# DYLD_FALLBACK_LIBRARY_PATH. Each copy and everything it links outside the system is brought along, linked by
# @loader_path, and signed again (ad hoc). Repeatable: it works on whatever engine is being packed.
bundle_libraries() {
  local E=$1 X=$1/lib/external
  local -a names queue; local -A done_
  names=(${(u)${(f)"$(strings -a $E/lib/wine/*-unix/*.so | grep -E '^lib[A-Za-z0-9_.+-]+\.dylib$' || true)"}})
  # MoltenVK, for games that draw with Vulkan, is Port's own build (engine/patches/moltenvk), not Homebrew's.
  if [[ ${names[(Ie)libMoltenVK.dylib]} != 0 && ! -e $X/libMoltenVK.dylib ]]; then
    [[ -f $MOLTENVK ]] || { echo "The engine has Vulkan and needs MoltenVK, which isn't in $MOLTENVK" >&2; exit 1; }
    lipo "$MOLTENVK" -thin arm64 -output "$X/libMoltenVK.dylib"
    codesign -f -s - "$X/libMoltenVK.dylib" 2>/dev/null
    echo "  lib/external/libMoltenVK.dylib  (Port's own build)"
  fi
  for n in $names; do
    [[ -e $X/$n ]] && continue
    if [[ -e $BREW/lib/$n ]]; then queue+=("$n|$BREW/lib/$n"); else echo "  (no $n in $BREW/lib: Wine does without it)"; fi
  done
  (( ${#queue} )) || return 0
  [[ -d $BREW/lib ]] || { echo "Homebrew isn't in $BREW, and the engine needs its libraries" >&2; exit 1; }
  while (( ${#queue} )); do
    local item=${queue[1]}; shift queue
    local name=${item%%|*} src=${item#*|}
    [[ -n ${done_[$name]:-} ]] && continue; done_[$name]=1
    local real=${src:A} to=$X/$name
    [[ -f $real ]] || { echo "Can't find $src, which the engine needs" >&2; exit 1; }
    cp -f "$real" "$to"; chmod u+w "$to"
    local id=$(otool -D "$to" | sed -n 2p)
    local -a change=(-id "@rpath/$name")
    for dep in ${(f)"$(otool -L "$to" | tail -n +2 | awk '{print $1}')"}; do
      [[ $dep == $id ]] && continue
      case $dep in
        /usr/lib/*|/System/*) continue;;
        $BREW/*|/usr/local/*) queue+=("${dep:t}|$dep");;
        @rpath/*|@loader_path/*|@executable_path/*)
          local found=""
          for d in ${real:h} ${src:h} $BREW/lib; do [[ -e $d/${dep:t} ]] && { found=$d/${dep:t}; break; }; done
          [[ -n $found ]] || { echo "$name links $dep, which isn't anywhere" >&2; exit 1; }
          queue+=("${dep:t}|$found");;
        *) echo "$name links $dep, which isn't on other Macs" >&2; exit 1;;
      esac
      change+=(-change "$dep" "@loader_path/${dep:t}")
    done
    for r in ${(f)"$(otool -l "$to" | awk '/cmd LC_RPATH/ {getline; getline; print $2}')"}; do change+=(-delete_rpath "$r"); done
    install_name_tool "${change[@]}" "$to" 2>/dev/null
    codesign -f -s - "$to" 2>/dev/null
    echo "  lib/external/$name  (from ${real#$BREW/})"
  done
}

# Nothing in the engine may link or name a path that only a development Mac has.
check_portable() {
  local E=$1 bad=0
  for f in $E/lib/wine/*-unix/*.so(N) $E/lib/external/*.dylib(N) $E/bin/*(N) $E/$LOADER/Contents/MacOS/*(N); do
    [[ -f $f && ! -L $f ]] || continue
    file -b "$f" | grep -q Mach-O || continue
    if otool -L "$f" | tail -n +2 | grep -qE "^\s+($BREW|/usr/local|$HOME)/"; then echo "${f#$E/} links outside the engine:" >&2; otool -L "$f" | grep -E "$BREW|/usr/local|$HOME" >&2; bad=1; fi
    if [[ $f == $E/lib/external/* ]]; then
      for dep in ${(f)"$(otool -L "$f" | tail -n +2 | awk '{print $1}' | grep '^@loader_path/' || true)"}; do
        [[ -e $E/lib/external/${dep#@loader_path/} ]] || { echo "${f#$E/} needs $dep, which isn't there" >&2; bad=1; }
      done
      codesign --verify "$f" 2>/dev/null || { echo "${f#$E/} isn't signed" >&2; bad=1; }
    fi
  done
  (( bad == 0 )) || exit 1
}

# Wine's license asks for the changes to go with it: engine/patches-27, and nothing from a development Mac.
add_changes() {
  local FROM=$REPO/engine/patches-27 TO="$1/share/port/Changes to Wine"
  rm -rf "$TO"; mkdir -p "$TO/patches"
  cp "$FROM"/*.patch "$TO/patches/"
  cp "$FROM/README.md" "$FROM/CHANGELOG.md" "$FROM/LICENSE" "$TO/"
  print "Upstream source: https://dl.winehq.org/wine/source/12.0/wine-12.0-rc3.tar.xz. Port's changes are the patches in\npatches/, applied in order. README.md says how to build them. The files it links to are in\nhttps://github.com/heysonder/port." > "$TO/README.txt"
  if grep -rlE '/Users/|/private/|/var/folders/' "$TO"; then echo "Those files name a path on this Mac" >&2; exit 1; fi
}

# The build folder's path, which names whoever built it, out of an engine. Its loader is left out: it is signed, and
# loader-input takes the path out before Xcode signs it.
hide_paths() {
  local ASIDE=$OUT/loader-aside.app
  rm -rf "$ASIDE"; mv "$1/$LOADER" "$ASIDE"
  python3 "$REPO/engine/hide-paths.py" "$1" "${N:A:h:h:h}"
  mv "$ASIDE" "$1/$LOADER"
}

case ${1:-} in
install)
  SRC=${2:-$N/dist12s}; check "$SRC"
  running && { echo "Iridium 27's Steam is running. Stop it in Port first." >&2; exit 1; }
  rm -rf "$DEST.new"; cp -cR "$SRC" "$DEST.new"   # -c: a clone, sharing the files' blocks until one is changed
  rm -rf "$DEST.new/include"
  echo "Libraries from Homebrew:"; bundle_libraries "$DEST.new"; check_portable "$DEST.new"
  echo "27 dev" > "$DEST.new/version.txt"
  check "$DEST.new"
  rm -rf "$DEST"; mv "$DEST.new" "$DEST"
  echo "Iridium 27 is in $DEST ($(cat "$DEST/version.txt"), from ${SRC:t})";;
pack)
  SRC=${2:-$N/dist12s}; check "$SRC"
  STAGE=$OUT/stage
  rm -rf "$STAGE"; mkdir -p "$OUT"; cp -cR "$SRC" "$STAGE"
  rm -rf "$STAGE/include"
  ( cd "$STAGE/bin" && for f in *; do [[ $f == wine || $f == wineserver ]] || rm -f "$f"; done )
  find "$STAGE/lib" -name '*.a' -delete                 # import libraries are only for building against Wine
  # Wine's own Windows modules are mostly debug information. Apple's and FEX's are left exactly as they came:
  # Apple signs nvngx.dll, and games check that signature before they use DLSS. D3DMetal is in lib/d3dmetal (from
  # 27.2), which isn't stripped; Apple's translator and FEX are among Wine's.
  keep=(libcrossarchitecture.dll xtajit.dll xtajit64.dll)
  for arch in aarch64-windows i386-windows; do
    find "$STAGE/lib/wine/$arch" -type f \( -name '*.dll' -o -name '*.exe' -o -name '*.drv' -o -name '*.sys' -o -name '*.ocx' -o -name '*.cpl' \
         -o -name '*.acm' -o -name '*.ax' -o -name '*.ds' -o -name '*.com' -o -name '*.tlb' \) -print0 \
      | while IFS= read -r -d '' f; do (( ${keep[(Ie)${f:t}]} )) || print -r -- "$f"; done \
      | tr '\n' '\0' | xargs -0 -n 64 -P 8 $N/llvm-mingw/bin/llvm-strip --strip-debug 2>/dev/null || true
  done
  echo "Libraries from Homebrew:"; bundle_libraries "$STAGE"; hide_paths "$STAGE"; check_portable "$STAGE"
  # The loader: the one Xcode exported with a Developer ID profile, if it was made from this engine's loader.
  if [[ -d $OUT/loader/wine.app ]] && [[ $(loader_code "$OUT/loader/wine.app") == $(loader_code "$STAGE/$LOADER") || ${IRIDIUM27_ANY_LOADER:-} == 1 ]]; then
    rm -rf "$STAGE/$LOADER"; ditto "$OUT/loader/wine.app" "$STAGE/$LOADER"
    echo "Loader: Developer ID ($(codesign -dvv "$STAGE/$LOADER" 2>&1 | sed -n 's/^Authority=\(Developer ID.*\)/\1/p' | head -1))"
  elif [[ ${IRIDIUM27_DEV_LOADER:-} == 1 ]]; then
    echo "Loader: the engine's own, development-signed. It runs on the Macs its profile lists, and no others."
  else
    [[ -d $OUT/loader/wine.app ]] && echo "The Developer ID loader in $OUT/loader was made from another build's loader (IRIDIUM27_ANY_LOADER=1 uses it anyway)." >&2
    echo "No Developer ID loader for this engine: run loader-input, archive engine/iridium27-loader in Xcode, then loader <Iridium.app>." >&2
    echo "(IRIDIUM27_DEV_LOADER=1 packs it anyway, for this Mac only.)" >&2
    rm -rf "$STAGE"; exit 1
  fi
  echo "$VERSION" > "$STAGE/version.txt"
  add_changes "$STAGE"
  # Apple's notices go with every copy of D3DMetal (the toolkit's license, section 2A).
  mkdir -p "$STAGE/share/port/Game Porting Toolkit"
  cp "$N/gptk4/License.rtf" "$N/gptk4/Acknowledgements.rtf" "$STAGE/share/port/Game Porting Toolkit/"
  # MoltenVK's license asks for a copy of itself and for what was changed.
  if [[ -f $STAGE/lib/external/libMoltenVK.dylib ]]; then
    mkdir -p "$STAGE/share/port/MoltenVK"
    cp "$REPO/engine/work/moltenvk-1.4.1/LICENSE" "$REPO"/engine/patches/moltenvk/*.patch "$STAGE/share/port/MoltenVK/"
  fi
  check "$STAGE"
  if grep -rlaF "$HOME/" "$STAGE" >&2; then
    echo "Those name your home folder. For the loader, run loader-input again and export a new one in Xcode." >&2
    [[ ${IRIDIUM27_DEV_LOADER:-} == 1 ]] || { rm -rf "$STAGE"; exit 1; }
  fi
  rm -f "$OUT/Iridium27.aar" "$OUT/Iridium27.aar.sig"
  aa archive -d "$STAGE" -o "$OUT/Iridium27.aar" -a lzfse
  echo "$VERSION" > "$OUT/Iridium27Version.txt"
  du -sk "$STAGE" | awk '{print $1 * 1024}' > "$OUT/Iridium27Unpacked.txt"
  # The newest macOS any of its programs was built for: Port doesn't offer it on an older one.
  for f in $STAGE/bin/wine* $STAGE/$LOADER/Contents/MacOS/wine $STAGE/lib/wine/aarch64-unix/*.so $STAGE/lib/external/*.dylib; do
    vtool -show-build "$f" 2>/dev/null | awk '/minos/ {print $2}'
  done | sort -t. -k1,1n -k2,2n -k3,3n | tail -1 > "$OUT/Iridium27MinOS.txt"
  is_distribution "$STAGE/$LOADER" && echo distribution > "$OUT/Iridium27Loader.txt" || echo development > "$OUT/Iridium27Loader.txt"
  echo "Iridium $VERSION: unpacked $(du -sh "$STAGE" | cut -f1), download $(du -h "$OUT/Iridium27.aar" | cut -f1): $OUT/Iridium27.aar"
  rm -rf "$STAGE"
  echo "Next: scripts/dev/iridium27.sh sign"
  echo "Or point a development Port at it as it is:  defaults write sh.cmf.port iridium27.url 'file://$OUT/Iridium27.aar'";;
sign)
  A=$OUT/Iridium27.aar
  [[ -f $A && -f $OUT/Iridium27Version.txt && -f $OUT/Iridium27Unpacked.txt && -f $OUT/Iridium27MinOS.txt ]] || { echo "Pack it first" >&2; exit 1; }
  [[ $(<$OUT/Iridium27Loader.txt) == distribution || ${IRIDIUM27_DEV_LOADER:-} == 1 ]] \
    || { echo "That archive's loader is development-signed: it wouldn't run on anyone else's Mac" >&2; exit 1; }
  V=$(<$OUT/Iridium27Version.txt)
  mkdir -p "$REPO/build"; swiftc -o "$REPO/build/update-key" "$REPO/scripts/update-key.swift" 2>/dev/null
  key() { security find-generic-password -s "Port update key" -a port -w; }
  [[ $(key | "$REPO/build/update-key" public) == $(plutil -extract PortUpdateKey raw "$REPO/Resources/Info.plist") ]] \
    || { echo "The key in the keychain isn't the one Port trusts" >&2; exit 1; }
  key | "$REPO/build/update-key" sign "$A" > "$A.sig"
  SIZE=$(stat -f %z "$A") UNPACKED=$(<$OUT/Iridium27Unpacked.txt) MINOS=$(<$OUT/Iridium27MinOS.txt)
  # Port knows what it downloads: its version, its size and how much room it takes unpacked.
  F=$REPO/Sources/Port/Engine/EngineKind.swift
  sed -i '' -E -e "s|(static let version = )\"[^\"]*\"|\1\"$V\"|" -e "s|(static let size: Int64 = )[0-9_]+|\1$SIZE|" \
                -e "s|(static let unpackedSize: Int64 = )[0-9_]+|\1$UNPACKED|" -e "s|(static let tag = )\"[^\"]*\"|\1\"iridium-$V\"|" -e "s|(static let minimumMacOS = )\"[^\"]*\"|\1\"$MINOS\"|" "$F"
  grep -nE 'static let (version|size|unpackedSize|tag|minimumMacOS)' "$F"
  ls -l "$A" "$A.sig"
  echo "To publish (a pre-release, so that Port's own updater keeps finding the latest Port release):"
  echo "  gh release create iridium-$V --repo heysonder/port --prerelease --latest=false --title 'Iridium $V' --notes 'The Iridium 27 engine, which Port downloads by itself.' '$A' '$A.sig'"
  echo "Then check what GitHub serves:  curl -sIL https://github.com/heysonder/port/releases/download/iridium-$V/Iridium27.aar | grep -i content-length";;
loader-input)
  # What engine/iridium27-loader/Iridium.xcodeproj builds its app from: this engine's loader and its Info.plist.
  SRC=${2:-$N/dist12s}; check "$SRC"
  I=$OUT/loader-input; rm -rf "$I"; mkdir -p "$I"
  cp "$SRC/$LOADER/Contents/MacOS/wine" "$I/wine"; codesign --remove-signature "$I/wine"
  python3 "$REPO/engine/hide-paths.py" "$I" "${N:A:h:h:h}"
  cp "$SRC/$LOADER/Contents/Info.plist" "$I/Info.plist"
  plutil -replace CFBundleIdentifier -string sh.cmf.port.wine "$I/Info.plist"
  plutil -replace CFBundleShortVersionString -string "$VERSION" "$I/Info.plist"
  plutil -replace CFBundleVersion -string "$VERSION" "$I/Info.plist"
  # Its name where macOS shows one. The bundle and its program stay "wine": the engine starts them by that path.
  plutil -replace CFBundleName -string "Iridium 27" "$I/Info.plist"
  plutil -replace CFBundleDisplayName -string "Iridium 27" "$I/Info.plist"
  # Its icon, which the Dock shows for a Windows program Port hasn't given one of its own: Iridium's layers icon.
  mkdir -p "$I/Resources"
  xcrun actool "$REPO/Resources/icon-options/Iridium-layers.icon" --compile "$I/Resources" --app-icon Iridium-layers \
    --output-partial-info-plist "$I/icon.plist" --platform macosx --minimum-deployment-target 14.0 --target-device mac >/dev/null
  plutil -replace CFBundleIconFile -string Iridium-layers "$I/Info.plist"
  plutil -replace CFBundleIconName -string Iridium-layers "$I/Info.plist"
  rm -f "$I/icon.plist"
  echo "Staged ${SRC:t}'s loader in $I. Now, in Xcode: open engine/iridium27-loader/Iridium.xcodeproj, Product > Archive,"
  echo "Distribute App > Direct Distribution > Distribute; when it says the app is notarized, Export it, then:"
  echo "  scripts/dev/iridium27.sh loader <exported folder>/Iridium.app";;
loader)
  APP=${2:?usage: loader <Iridium.app exported by Xcode>}; APP=${APP:A}
  verify_loader "$APP"
  [[ -f $OUT/loader-input/wine && $(loader_code "$APP") == $(uuid "$OUT/loader-input/wine") ]] \
    || { echo "Its program isn't the loader loader-input staged (Xcode built something else?)" >&2; exit 1; }
  keep_loader "$APP";;
resign)
  # Without Xcode's export: a Developer ID Application certificate in the keychain (Xcode > Settings > Accounts >
  # Manage Certificates > + > Developer ID Application, which only the team's Account Holder can make) and a
  # Developer ID provisioning profile for sh.cmf.port.wine with the capability, downloaded from the developer site.
  # NOTARY_PROFILE names a `xcrun notarytool store-credentials` profile, to have Apple notarize it as well.
  PROFILE=${2:?usage: resign <Developer ID .provisionprofile> [engine]}; SRC=${3:-$N/dist12s}; check "$SRC"
  ID=$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application: .*\(R8VQT6V47K\)/ {print $2; exit}')
  [[ -n $ID ]] || { echo "No Developer ID Application certificate of team R8VQT6V47K in the keychain" >&2; exit 1; }
  W=$OUT/resign; rm -rf "$W"; mkdir -p "$W"; ditto "$SRC/$LOADER" "$W/wine.app"
  cp "$PROFILE" "$W/wine.app/Contents/embedded.provisionprofile"
  plutil -replace CFBundleShortVersionString -string "$VERSION" "$W/wine.app/Contents/Info.plist"
  plutil -replace CFBundleVersion -string "$VERSION" "$W/wine.app/Contents/Info.plist"
  cp "$REPO/engine/iridium27-loader/loader.entitlements" "$W/loader.entitlements"
  plutil -insert com.apple.application-identifier -string R8VQT6V47K.sh.cmf.port.wine "$W/loader.entitlements"
  plutil -insert com.apple.developer.team-identifier -string R8VQT6V47K "$W/loader.entitlements"
  codesign -f -s "$ID" --options runtime --timestamp --entitlements "$W/loader.entitlements" --generate-entitlement-der "$W/wine.app"
  verify_loader "$W/wine.app"
  if [[ -n ${NOTARY_PROFILE:-} ]]; then
    ditto -ck --keepParent "$W/wine.app" "$W/wine.zip"
    xcrun notarytool submit "$W/wine.zip" --keychain-profile "$NOTARY_PROFILE" --wait && xcrun stapler staple "$W/wine.app"
  fi
  keep_loader "$W/wine.app";;
libraries)
  # An engine installed before Port stopped looking in Homebrew gets its own copies, in place.
  E=${2:-$DEST}; [[ $E == $DEST ]] && running && { echo "Iridium 27's Steam is running. Stop it in Port first." >&2; exit 1; }
  check "$E"; bundle_libraries "$E"; check_portable "$E"; echo "$E has its own libraries.";;
remove)
  running && { echo "Iridium 27's Steam is running. Stop it in Port first." >&2; exit 1; }
  rm -rf "$DEST" "$DEST.new"; echo "Removed $DEST. Its cellar, \"$PORT/Cellar 27\", is still there.";;
*)
  sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit 1;;
esac
