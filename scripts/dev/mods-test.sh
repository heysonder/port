#!/bin/zsh
# Tries the Deadlock mod rules on a made-up game folder in /tmp; the real game is only read.
#   scripts/dev/mods-test.sh <Port binary> <gameinfo.gi as Valve ships it> <gameinfo.gi with Project Sol's edit>
set -u
PORT=$1; STOCK=$2; SOL=$3; W=$(mktemp -d /tmp/port-mods-work.XXXX); export PORT_HOME=$W/home; mkdir -p $PORT_HOME
G=$W/Deadlock; C=$G/game/citadel; mkdir -p $C/maps; cp "$2" $C/gameinfo.gi; touch $C/maps/dl_midtown.vpk
p() { "$PORT" --mods 1422450 $G "$@" }
ok() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fi }
vpk() { mkdir -p "${1:h}"; printf '\x34\x12\xaa\x55\x01\x00\x00\x00%s' "$2" > "$1" }
S=$W/src; vpk "$S/a/Red_Haze.vpk" one; vpk "$S/b/pak01_dir.vpk" two2; vpk $S/c/big_dir.vpk three33; vpk $S/c/big_000.vpk part; vpk $S/m/dl_midtown.vpk map
vpk $S/v/red/pak01_dir.vpk vred; vpk $S/v/blue/pak01_dir.vpk vblue2
echo x > $S/bad.vpk; mkdir $S/s; echo hi > $S/s/Install.bat; ln -s /etc/hosts $S/s/link.vpk
(cd $S/b && bsdtar -a -cf "$W/Cool Skin.zip" .); (cd $S/c && bsdtar --format 7zip -cf $W/big.7z .); (cd $S/s && bsdtar -a -cf $W/script.zip Install.bat); (cd $S/s && bsdtar -a -cf $W/link.zip .); (cd $S/v && bsdtar -a -cf $W/variants.zip .)
head -c 40 "$W/Cool Skin.zip" > $W/broken.zip
p add "$S/a/Red_Haze.vpk"; ok "vpk added" '[[ -f $C/addons/pak01_dir.vpk ]]'
ok "gameinfo lists addons, CRLF kept" '[[ $(grep -c "added by Port" $C/gameinfo.gi) == 5 && $(grep -vc $'"'"'\r$'"'"' $C/gameinfo.gi) == 0 ]]'; sed -n 47,90p $C/gameinfo.gi
p add "$W/Cool Skin.zip" | tee $W/o; ok "zip takes the archive name" 'grep -q "Cool Skin" $W/o'
p add $W/big.7z; ok "7z in parts" '[[ -f $C/addons/pak03_dir.vpk && -f $C/addons/pak03_000.vpk ]]'
p add $W/variants.zip | tee $W/o; ok "several in one, named by folder" 'grep -q red $W/o && grep -q blue $W/o'
for f in $S/bad.vpk $S/m/dl_midtown.vpk $W/script.zip $W/link.zip $W/broken.zip $S/s/Install.bat "$W/Cool Skin.zip"; do p add $f && echo "FAIL $f was accepted" || echo "PASS refused ${f:t}"; done
ok "nothing extra left" '[[ $(ls $C/addons | grep -c vpk) == 6 ]]'
ok "scratch cleaned" '[[ -z $(find $TMPDIR/sh.cmf.port.setup -name "mod-*" 2>/dev/null) ]]'
p off pak01 >/dev/null; ok "off" '[[ -f $C/addons/pak01_dir.vpk.off ]]'; p on pak01 >/dev/null; ok "on" '[[ -f $C/addons/pak01_dir.vpk ]]'
cp "$2" $C/gameinfo.gi; p mend >/dev/null; ok "mended after an update" 'grep -q "added by Port" $C/gameinfo.gi'
for i in 1 2 3 4 5; do p remove pak0$i >/dev/null; done; ok "gameinfo back to the byte" 'cmp $C/gameinfo.gi "$STOCK"'; ok "nothing of Port's left" '[[ -z $(ls -A $C/addons) ]]'
cp "$3" $C/gameinfo.gi; mkdir -p $C/addons/maps; vpk $C/addons/maps/dl_hideout.vpk sol
p add "$S/a/Red_Haze.vpk"; p remove pak01; ok "Project Sol untouched" 'cmp $C/gameinfo.gi "$SOL" && [[ -f $C/addons/maps/dl_hideout.vpk ]]'
M=$C/addons/maps; vpk $M/dl_midtown.vpk sol2; touch $C/gameinfo.gi.project_sol_backup
p | tee $W/o; ok "Project Sol is one mod" '[[ $(wc -l < $W/o) -eq 1 ]] && grep -q "maps.on.*Project Sol" $W/o'
p off maps | tee $W/o; ok "maps off" '[[ -f $M/dl_midtown.vpk.off && -f $M/dl_hideout.vpk.off ]] && grep -q "maps.off" $W/o && cmp $C/gameinfo.gi "$SOL"'
p on maps | tee $W/o; ok "maps on" '[[ -f $M/dl_midtown.vpk && -f $M/dl_hideout.vpk ]] && grep -q "maps.on" $W/o'
cp "$STOCK" $C/gameinfo.gi; p mend | tee $W/o; ok "maps are off after an update" 'grep -q "maps.off" $W/o && cmp $C/gameinfo.gi "$STOCK"'
p add "$S/a/Red_Haze.vpk" | tee $W/o; ok "and stay off when a mod is added" 'grep -q "maps.off" $W/o && grep -q "pak01.on" $W/o'
p on maps | tee $W/o; ok "and can be turned on again" 'grep -q "maps.on" $W/o'; p remove pak01 >/dev/null; ok "still looked for" 'grep -q "added by Port" $C/gameinfo.gi'
p off maps >/dev/null; ok "gameinfo back to the byte again" 'cmp $C/gameinfo.gi "$STOCK"'
echo "SearchPaths { }" > $C/gameinfo.gi; p add "$S/a/Red_Haze.vpk" && echo "FAIL odd gameinfo accepted" || ok "odd gameinfo refused, nothing copied" '[[ ! -f $C/addons/pak01_dir.vpk ]]'
cp "$STOCK" $C/gameinfo.gi
for l in deadlock-mod-manager:https://example.com/mmdl/1,Mod,2 deadlock-mod-manager:https://gamebanana.com.example.com/mmdl/1 deadlock-mod-manager:https://gamebanana.com/mmdl/../1 other:https://gamebanana.com/mmdl/1,Mod,2; do p get $l | grep -q "not a link" && echo "PASS refused $l" || echo "FAIL took $l"; done
echo "work folder: $W"
