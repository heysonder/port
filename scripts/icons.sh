#!/bin/zsh
# Builds what Port ships from the Icon Composer documents in Resources/icon-options: a picture of each icon for the
# picker, and the app's own icon (Assets.car and Port.icns). Run it after changing an icon.
set -e
cd "${0:A:h}/.."
tool="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
for pair in H-pixel-port-porthole:wine-porthole A-glass:glass B-porthole:porthole C-anchor:anchor D-sailboat:sailboat J-lighthouse:lighthouse I-eggplant:eggplant K-cannon:cannon; do
    "$tool" "Resources/icon-options/${pair%%:*}.icon" --export-image --output-file "Sources/Port/Icons/icon-${pair##*:}.png" \
        --platform macOS --rendition Dark --width 512 --height 512 --scale 1 >/dev/null
done
# Iridium 27's, in the same dark look as the others.
"$tool" Resources/icon-options/Iridium-layers.icon --export-image --output-file Sources/Port/Icons/iridium-layers.png \
    --platform macOS --rendition Dark --width 640 --height 640 --scale 1 >/dev/null
work=$(mktemp -d)
cp -R Resources/icon-options/H-pixel-port-porthole.icon "$work/Port.icon"
mkdir "$work/out"
xcrun actool "$work/Port.icon" --compile "$work/out" --app-icon Port --platform macosx --minimum-deployment-target 14.0 \
    --output-partial-info-plist "$work/info.plist" >/dev/null
cp "$work/out/Assets.car" Sources/Port/Icons/Assets.car
cp "$work/out/Port.icns" Resources/Port.icns
/bin/rm -rf "$work"
echo "Icons built"
