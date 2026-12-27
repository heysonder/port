#!/bin/zsh
# Clones Port's Windows environment for the native engine: everything but the other games.
set -e; setopt null_glob; cd ${0:A:h}/../work/native
C="$HOME/Library/Application Support/Port/Cellar"; PF="Program Files (x86)"
pgrep -f 'Application Support/Port/Engine/wine/.*wineserver' >/dev/null && { echo "Port's Steam is running"; exit 1; }
mkdir -p "cellar/drive_c/$PF/Steam/steamapps/common"
for f in "$C"/*(D); do [[ ${f:t} == drive_c ]] || cp -cRp "$f" cellar/; done
for f in "$C/drive_c"/*(D); do [[ ${f:t} == $PF ]] || cp -cRp "$f" cellar/drive_c/; done
for f in "$C/drive_c/$PF"/*(D); do [[ ${f:t} == Steam ]] || cp -cRp "$f" "cellar/drive_c/$PF/"; done
for f in "$C/drive_c/$PF/Steam"/*(D); do [[ ${f:t} == steamapps ]] || cp -cRp "$f" "cellar/drive_c/$PF/Steam/"; done
A="$C/drive_c/$PF/Steam/steamapps"; T="cellar/drive_c/$PF/Steam/steamapps"
cp -cp "$A/appmanifest_1422450.acf" "$A/appmanifest_228980.acf" "$A/libraryfolders.vdf" "$T/"
cp -cRp "$A/common/Deadlock" "$A/common/Steamworks Shared" "$T/common/"
