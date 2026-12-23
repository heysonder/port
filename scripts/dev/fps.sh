#!/bin/zsh
# Frame-rate statistics for a game pid from the Metal HUD lines in Port's Steam log (FPS counter must be on, and set to Apple's Metal overlay).
#   scripts/dev/fps.sh <pid> [last N log lines, default all]
L="$HOME/Library/Application Support/Port/Logs/steam.log"
grep -a "metal-HUD" "$L" | grep -a "\[$1:" | tail -n ${2:-100000} > /tmp/vent-hud.txt
python3 -I - <<'PY'
iv=[];gpu=[];first=last=None
for l in open('/tmp/vent-hud.txt',errors='replace'):
    t=l[:23]; first=first or t; last=t
    nums=[]
    for x in l.split('metal-HUD:')[1].strip().split(',')[3:]:
        try: nums.append(float(x))
        except ValueError: pass
    iv+=nums[0::2]; gpu+=nums[1::2]
iv=[x for x in iv if x>0]; gpu=[x for x in gpu if x>0]
if not iv: print("no frame-rate lines in the log for that game (is the FPS counter on, and set to Apple's Metal overlay?)"); raise SystemExit
n=len(iv); s=sorted(iv); avg=sum(iv)/n
print(f"{first[11:19]} to {last[11:19]}, {n} frames")
print(f"average {1000/avg:.0f} fps;  slowest 1% of frames {1000/s[int(n*0.99)]:.0f} fps;  worst single frame {s[-1]:.0f} ms")
print(f"frames at 8.33 ms (120 Hz): {sum(1 for x in iv if x<9)/n*100:.0f}%   at 16.67 ms: {sum(1 for x in iv if 15<x<18)/n*100:.0f}%   slower: {sum(1 for x in iv if x>=18)/n*100:.1f}%")
if gpu: print(f"GPU work per frame: {sum(gpu)/len(gpu):.2f} ms")
PY
