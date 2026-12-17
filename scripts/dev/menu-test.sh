#!/bin/zsh
# Opens a Steam game, presses a key several times to open and close its menu, and reports how evenly the frames
# around each press were drawn. Only for screens with nobody else in them, such as Deadlock's hideout.
#   scripts/dev/menu-test.sh <app id> <exe name> <seconds to load> <virtual key, decimal> <presses>
#   NOW=1 starts without waiting for the Mac to be idle
#   PROFILE=1 also records what the game's threads are doing for the 8 seconds after its window opens, which slows it down a little
# With 0 presses it times the start instead: a picture every two seconds and the frame rate of each second.
# Like launch-test.sh, it waits for the Mac to be idle and needs Port closed. Results: build/dev/menu-test/
set -u
cd "$(dirname "$0")/../.."
ID=$1 EXE=$2 LOAD=$3 KEY=$4 COUNT=$5
source scripts/dev/session.sh
if [[ -n ${ENGINE:-} ]]; then R="$ENGINE"; WINE="$R/bin/wine"; export DYLD_FALLBACK_LIBRARY_PATH="$R/lib:$D/external:/usr/lib"; fi   # ENGINE=<wine folder> tries another build
export WINEDLLOVERRIDES="winemenubuilder.exe=d;vulkan-1=b" PORT_METALFX_FILE="$P/MetalFX.txt" PORT_MOTION_BLUR_FILE="$P/MotionBlur.txt"
export PORT_WINE_DIRECT3D_FOR="launcher.exe;socialclubhelper.exe" MTL_HUD_OPACITY=0.8
OUT="$PWD/build/dev/menu-test/$(date +%m%d-%H%M)"; mkdir -p "$OUT"
idle() { ioreg -c IOHIDSystem -d 4 | awk '/"HIDIdleTime"/ {print int($NF/1000000000); exit}'; }
game() { ps -axo pid=,command= | awk -v e="$EXE" 'tolower($0) ~ /^ *[0-9]+ c:/ && index(tolower($0), "\\" tolower(e)) {print $1; exit}'; }
window() { build/dev/pidwins $1 | awk '$2=="on" && $6>600 && $7>400 {print $1; exit}'; }
picture() { screencapture -x -o -l "$(window $(game))" "$OUT/$1.png" && sips -Z 1400 "$OUT/$1.png" >/dev/null; }
stamp() { python3 -I -c 'import datetime; print(datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S.%f"))'; }
[[ ${NOW:-0} == 1 ]] || until (( $(idle) >= 60 )); do sleep 5; done
if pgrep -x Port >/dev/null || [[ -n $(game) ]] || pgrep -f "$R/.*wineserver" >/dev/null; then echo "Close Port, Steam and the game first."; exit 1; fi
caffeinate -d -i -w $$ &
# A game resets its video settings when it thinks the graphics card changed. Keep them, and put them back at the end.
SAVED="$OUT/settings"; for d in "$P/Cellar/drive_c/Program Files (x86)/Steam/userdata"/*/$ID/local(N/); do mkdir -p "$SAVED/${d:h:h:t}" && cp -Rp "$d" "$SAVED/${d:h:h:t}/"; done
restore() { for d in "$SAVED"/*(N/); do cp -Rp "$d/local/" "$P/Cellar/drive_c/Program Files (x86)/Steam/userdata/${d:t}/$ID/local/"; done; }
export PORT_GPU="${PORT_GPU:-0x2882;Apple M5 Pro (NVIDIA GeForce RTX 4060)}"
trap 'p=$(game); [[ -n $p ]] && kill -9 $p; "$R/bin/wineserver" -k 2>/dev/null; sleep 3; restore' EXIT; trap 'exit 1' INT TERM
( cd "$P/Cellar/drive_c/Program Files (x86)/Steam" && exec "$R/bin/wine" steam.exe -silent -applaunch $ID >> "$OUT/steam.log" 2>&1 ) &
profiling=""
for i in {1..900}; do
  p=$(game)
  if [[ -n $p && ${PROFILE:-0} == 1 && -z $profiling && -n $(window $p) ]]; then   # from its window on: attached any sooner, sample stops the game for good
    profiling=1; stamp > "$OUT/process.txt"
    ( sample $p 8 2 -mayDie -file "$OUT/startup.txt" >/dev/null 2>&1 ) &
    ( for k in {1..60}; do echo "$(stamp) $(ps -axo pcpu=,comm= | awk -v g=$p '/MTLCompilerService/ {m+=$1} /wineserver/ {w+=$1} /oahd/ {o+=$1} END {print "compiler",m+0,"wineserver",w+0,"rosetta",o+0}') game $(ps -o pcpu= -p $p)"; sleep 0.3; done > "$OUT/cpu.txt" ) &
  fi
  [[ -n $p && -n $(window $p) ]] && break; sleep 0.1
done
[[ -z $p || -z $(window $p) ]] && { echo "no window"; exit 1; }
if (( COUNT == 0 )); then
  stamp > "$OUT/window.txt"
  for ((s = 0; s < LOAD; s += 2)); do picture "start-${(l:2::0:)s}"; sleep 1.6; done
  python3 -I - "$OUT" <<'PY'
import sys,re,collections
from datetime import datetime,timedelta
out=sys.argv[1]; z=datetime.strptime(open(out+'/window.txt').read().strip(),'%Y-%m-%d %H:%M:%S.%f'); s=collections.OrderedDict()
for l in open(out+'/steam.log',errors='ignore'):
    m=re.match(r'(\d{4}-\d\d-\d\d \S+) .*metal-HUD:(.*)',l)
    if not m: continue
    v=[]
    for x in m[2].strip().split(','):
        try: v.append(float(x))
        except ValueError: pass
    iv,g=v[3::2],v[4::2]; t=datetime.strptime(m[1],'%Y-%m-%d %H:%M:%S.%f')-timedelta(milliseconds=sum(iv))
    for a,b in zip(iv,g): t+=timedelta(milliseconds=a); s.setdefault(int((t-z).total_seconds()),[]).append((a,b))
for k,f in s.items(): print('%3ds after the window: %3d frames, worst %4d ms, GPU %.1f ms'%(k,len(f),max(a for a,_ in f),sum(b for _,b in f)/len(f)))
PY
  echo "pictures and log in $OUT"; exit 0
fi
sleep $LOAD; picture before
for n in {1..$COUNT}; do
  echo "$(stamp) press $n" >> "$OUT/presses.txt"; wi key $KEY 60; sleep 1; (( n <= 2 )) && picture "after-$n"; sleep 3
done
python3 -I - "$OUT" <<'PY'
import sys,re
from datetime import datetime,timedelta
out=sys.argv[1]; frames=[]
for l in open(out+'/steam.log',errors='ignore'):
    m=re.match(r'(\d{4}-\d\d-\d\d \S+) .*metal-HUD:(.*)',l)
    if not m: continue
    v=[]
    for x in m[2].strip().split(','):
        try: v.append(float(x))
        except ValueError: pass
    iv,g=v[3::2],v[4::2]; t=datetime.strptime(m[1],'%Y-%m-%d %H:%M:%S.%f')-timedelta(milliseconds=sum(iv))
    for a,b in zip(iv,g): t+=timedelta(milliseconds=a); frames.append((t,a,b))
for l in open(out+'/presses.txt'):
    t=datetime.strptime(l[:26],'%Y-%m-%d %H:%M:%S.%f'); w=[(round((f-t).total_seconds(),2),round(a),round(g,1)) for f,a,g in frames if 0<=(f-t).total_seconds()<3]
    if w: print(l[27:].strip(),'| frames',len(w),'| worst',max(a for _,a,_ in w),'ms | over 20 ms:',[x for x in w if x[1]>20])
PY
echo "pictures and log in $OUT"
