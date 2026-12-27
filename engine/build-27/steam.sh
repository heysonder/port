#!/bin/zsh
# Starts Steam on the native engine:  steam.sh [steam arguments]
cd ${0:A:h}/../work/native; export WINEPREFIX=$PWD/cellar WINEDEBUG=${WINEDEBUG:-err+all,fixme-all,+loaddll} WINEDLLOVERRIDES="winemenubuilder.exe=d"; source run.sh; export WINEDLLOVERRIDES="winemenubuilder.exe=d"
export MTL_HUD_ENABLED=1 MTL_HUD_ELEMENTS=fps MTL_HUD_ALIGNMENT=topleft MTL_HUD_SCALE=0.1 MTL_HUD_LOG_ENABLED=1 DXMT_ENABLE_NVEXT=1
export DXMT_CONFIG='dxgi.customVendorId=10de;dxgi.customDeviceId=2882;dxgi.customDeviceDesc="Apple M5 Pro (NVIDIA GeForce RTX 4060)"'
cd "cellar/drive_c/Program Files (x86)/Steam" && exec "$N/dist/bin/wine" steam.exe "$@" >> "$N/steam.log" 2>&1
