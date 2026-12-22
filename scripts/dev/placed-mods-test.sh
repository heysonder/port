#!/bin/zsh
# Tries the rules for games whose mods are loose files (PlacedMods) on made-up game folders in /tmp. No real game,
# cellar or setting is read or changed.
#   scripts/dev/placed-mods-test.sh <Port binary>
set -u
PORT=$1; W=$(mktemp -d /tmp/port-mods-work.XXXX); export PORT_HOME=$W/home; mkdir -p $PORT_HOME; S=$W/src
p() { local app=$1 folder=$2; shift 2; "$PORT" --mods $app $W/$folder "$@" }
ok() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fi }
no() { local why=$1 want=$2; shift 2; local said; if said=$(p "$@"); then echo "FAIL $why: accepted"; elif [[ $said == *$want* ]]; then echo "PASS refused: $why"; else echo "FAIL $why: $said"; fi }
f() { mkdir -p "${1:h}"; print -rn -- "${2:-x}" > "$1" }
z() { (cd "$S/$1" && bsdtar -a -cf "$W/$2" .) }
# A plugin with one master, as the game writes them: esp <file> <master> [header size]
esp() { mkdir -p "${1:h}"; perl -e '($f,$m,$h)=@ARGV; $d="HEDR".pack("v",12).("\0"x12); $d.="MAST".pack("v",length($m)+1)."$m\0" if $m; open F,">",$f; print F "TES4".pack("V",length $d).("\0"x($h-8)).$d' "$1" "$2" "${3:-24}" }
tree() { (cd $W/$1 && find . | sort) }

echo "== Unreal (Stray)"; G=stray; P=Hk_project/Content/Paks; f $W/$G/$P/game.pak game; tree $G > $W/before
f $S/s1/cat_P.pak one; z s1 "Orange_Cat-70-1-0-1658000000.zip"; p 1332010 $G add $W/Orange_Cat-70-1-0-1658000000.zip | tee $W/o
ok "added to ~mods, with Nexus's numbers off its name" '[[ -f $W/$G/$P/~mods/cat_P.pak ]] && grep -q $'"'"'on\t3\tOrange Cat$'"'"' $W/o'
no "same again" "already here" 1332010 $G add $W/Orange_Cat-70-1-0-1658000000.zip
f $S/s2/cat_P.pak two2; no "two that clash" "change the same thing" 1332010 $G add $S/s2
p 1332010 $G off mod1 | tee $W/o; ok "off" '[[ ! -e $W/$G/$P/~mods && -f $W/$G/port-mods-off/mod1/$P/~mods/cat_P.pak ]] && grep -q "mod1.off" $W/o'
p 1332010 $G add $S/s2 >/dev/null; no "on while the other is" "change the same thing" 1332010 $G on mod1
p 1332010 $G | tee $W/o; ok "only the other shows as on" 'grep -q "mod1.off" $W/o && grep -q "mod2.on" $W/o'
z s1 Third.zip; p 1332010 $G off mod2 >/dev/null; p 1332010 $G add $W/Third.zip >/dev/null; p 1332010 $G remove mod2 >/dev/null
ok "removing one that is off leaves the other's file" '[[ $(<$W/$G/$P/~mods/cat_P.pak) == one && ! -e $W/$G/port-mods-off/mod2 ]]'
p 1332010 $G remove mod3 >/dev/null; p 1332010 $G on mod1 | tee $W/o; ok "on again" 'grep -q "mod1.on" $W/o && [[ ! -e $W/$G/port-mods-off ]]'
f $S/s3/A/x.pak; f $S/s3/B/y.pak; no "versions to choose from" "several versions" 1332010 $G add $S/s3
f $S/s4/a.pak; f $S/s4/a.ucas; no "part missing" "missing" 1332010 $G add $S/s4
f $S/s5/a.pak; f $S/s5/ue4ss/main.lua; no "needs UE4SS" "UE4SS" 1332010 $G add $S/s5
f $S/s6/t_P.pak; f $S/s6/t_P.ucas; f $S/s6/t_P.utoc; p 1332010 $G add $S/s6/t_P.pak >/dev/null; ok "a .pak brings the two beside it" '[[ -f $W/$G/$P/~mods/t_P.ucas && -f $W/$G/$P/~mods/t_P.utoc ]]'
f $W/$G/$P/~mods/hand.pak hand; f $S/s7/hand.pak other; no "one put there by hand" "wasn’t put there by Port" 1332010 $G add $S/s7; ok "which is still as it was" '[[ $(<$W/$G/$P/~mods/hand.pak) == hand ]]'
rm $W/$G/$P/~mods/hand.pak; p 1332010 $G remove mod1 >/dev/null; p 1332010 $G remove mod2; ok "as it was before" 'tree $G | cmp - $W/before'
for g in "990080 Phoenix" "1623730 Pal"; do set -- ${=g}; p $1 g$1 add $S/s2 >/dev/null; ok "$2" "[[ -f $W/g$1/$2/Content/Paks/~mods/cat_P.pak ]]"; done

echo "== Cyberpunk"; mkdir -p $W/cp/archive/pc/content; f $S/c1/archive/pc/mod/hair.archive; f $S/c1/readme.txt; z c1 Hair.7z
p 1091500 cp add $W/Hair.7z | tee $W/o; ok "archive, without the readme" '[[ -f $W/cp/archive/pc/mod/hair.archive && -z $(find $W/cp -name "readme*") ]]'
for t in "a.archive.xl ArchiveXL" "r6/scripts/a.reds redscript" "bin/x64/plugins/cyber_engine_tweaks/mods/a/init.lua Cyber" "r6/tweaks/a.yaml TweakXL" "red4ext/plugins/a.dll RED4ext"; do set -- ${=t}; rm -rf $S/cx; f $S/cx/b.archive; f $S/cx/$1; no "needs $2" "$2" 1091500 cp add $S/cx; done

echo "== Witcher"; mkdir -p $W/w3/Content; f $S/w1/Mods/modHair/content/blob0.bundle; f $S/w1/DLC/dlcHair/content/blob0.bundle; f $S/w1/readme.txt; z w1 w1.rar.zip
p 292030 w3 add $W/w1.rar.zip >/dev/null; ok "mod and dlc folders" '[[ -f $W/w3/Mods/modHair/content/blob0.bundle && -f $W/w3/DLC/dlcHair/content/blob0.bundle ]]'
f $S/w2/modA/content/scripts/game/player.ws; f $S/w3/modB/content/scripts/game/player.ws; p 292030 w3 add $S/w2/modA >/dev/null; ok "a mod's own folder dropped" '[[ -f $W/w3/Mods/modA/content/scripts/game/player.ws ]]'
no "two with the same script" "change the same thing" 292030 w3 add $S/w3
f $S/w4/modC/content/a.bundle; f $S/w4/bin/config/r4game/user_config_matrix/pc/modC.xml; no "settings menu" "settings menu" 292030 w3 add $S/w4
f $S/w5/textures/a.dds; no "no mod folder" "content" 292030 w3 add $S/w5

echo "== Skyrim"; mkdir -p $W/sky/Data; esp $W/sky/Data/Skyrim.esm ""; L="$PORT_HOME/Cellar/drive_c/users/port/AppData/Local/Skyrim Special Edition/Plugins.txt"
esp $S/k1/Data/Base.esp Skyrim.esm; f $S/k1/Data/textures/a.dds; z k1 Base.zip; esp $S/k2/Patch.esp Base.esp
no "master missing" "needs “Base.esp”" 489830 sky add $S/k2
p 489830 sky add $W/Base.zip; L=$(find $PORT_HOME -name Plugins.txt); echo "list: $L"; ok "plugin, texture and list" '[[ -f $W/sky/Data/Base.esp && -f $W/sky/Data/textures/a.dds && $(<$L) == $'"'"'*Base.esp\r'"'"' ]]'
printf '# caf\xe9\r\n*Mine.esp\r\n' > $L; cp $L $W/list; p 489830 sky | tee $W/o; ok "off when the game has unlisted it" 'grep -q "mod1.off" $W/o'
p 489830 sky on mod1 | tee $W/o; ok "on lists it again" 'grep -q "mod1.on" $W/o && grep -q "^\*Base.esp" $L'; p 489830 sky add $S/k2 >/dev/null; ok "master there" '[[ -f $W/sky/Data/Patch.esp ]]'
p 489830 sky remove mod2 >/dev/null; p 489830 sky off mod1 >/dev/null; ok "list as it was, to the byte" 'cmp $L $W/list'
f $S/k3/fomod/ModuleConfig.xml; f $S/k3/a/textures/a.dds; no "FOMOD" "which parts" 489830 sky add $S/k3
f $S/k4/SKSE/Plugins/a.dll; f $S/k4/textures/z.dds; no "SKSE" "SKSE" 489830 sky add $S/k4
f $S/k5/2K/textures/z.dds; f $S/k5/4K/textures/y.dds; no "2K or 4K" "several versions" 489830 sky add $S/k5; p 489830 sky add $S/k5/2K >/dev/null; ok "one of them" '[[ -f $W/sky/Data/textures/z.dds ]]'

echo "== Oblivion"; O=$W/ob/OblivionRemastered/Content; D=$O/Dev/ObvData/Data; esp $D/Oblivion.esm "" 20; printf 'Oblivion.esm\r\n' > $D/Plugins.txt; cp $D/Plugins.txt $W/list
f $S/o1/a_P.pak; esp $S/o1/New.esp Oblivion.esm 20; z o1 New.zip; p 2623190 ob add $W/New.zip | tee $W/o; ok "pak and plugin" '[[ -f $O/Paks/~mods/a_P.pak && -f $D/New.esp ]] && grep -q "^New.esp" $D/Plugins.txt'
esp $S/o2/B.esp Gone.esm 20; no "master missing" "Gone.esm" 2623190 ob add $S/o2
cp $W/list $D/Plugins.txt; p 2623190 ob mend >/dev/null; ok "mended after an update" 'grep -q "^New.esp" $D/Plugins.txt'; p 2623190 ob remove mod1; ok "list as it was, to the byte" 'cmp $D/Plugins.txt $W/list && [[ ! -e $W/ob/port-mods.json ]]'
ok "scratch cleaned" '[[ -z $(find $PORT_HOME $TMPDIR/sh.cmf.port.setup -name "mod-*" 2>/dev/null) ]]'
echo "work folder: $W"
