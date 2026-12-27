"""Two more pixel icons for Port's icon picker (same recipe as port.py)."""
import json, os, sys, shutil
from PIL import Image, ImageDraw
O = os.path.dirname(os.path.abspath(__file__)); S = 1024

def draw(rows, cell, pal):
    h, w = len(rows), max(len(r) for r in rows)
    ox, oy = (S - w * cell) // 2, (S - h * cell) // 2
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    for r, row in enumerate(rows):
        for q, ch in enumerate(row):
            if ch in pal:
                d.rectangle([ox + q * cell, oy + r * cell, ox + (q + 1) * cell - 1, oy + (r + 1) * cell - 1], fill=pal[ch] + (255,))
    return im

def doc(name, im):
    d = os.path.join(O, name + ".icon"); shutil.rmtree(d, ignore_errors=True); os.makedirs(os.path.join(d, "Assets"))
    im.save(os.path.join(d, "Assets", "art.png"))
    json.dump({"fill": {"automatic-gradient": "extended-srgb:0.11000,0.11000,0.12500,1.00000"},
               "groups": [{"layers": [{"glass": True, "image-name": "art.png", "name": "art"}],
                           "shadow": {"kind": "neutral", "opacity": 0.5},
                           "translucency": {"enabled": False, "value": 0.5}}],
               "supported-platforms": {"squares": ["macOS"]}}, open(os.path.join(d, "icon.json"), "w"), indent=2)

eggplant = ["...........gg...", "..........gg....", "........gggggg..", ".......gGggggg..", "......ppgggpp...", ".....pPppgpppp..",
            "....pPpppppppp..", "...pPppppppppp..", "..pPpppppppppd..", "..pPpppppppppd..", "..pPppppppppdd..", "..ppppppppppd...",
            "..pppppppppdd...", "...ppppppddd....", "....ppdddd......"]
doc("I-eggplant", draw(eggplant, 50, {"g": (88, 190, 96), "G": (140, 226, 140), "p": (140, 72, 214), "P": (188, 134, 246), "d": (104, 48, 170)}))

light = ["......yyyy......", ".....rrrrrr.....", "......wyyw......", "......wyyw......", ".....rrrrrr.....", "......wwwS......", "......rrrR......",
         ".....wwwwwS.....", ".....rrrrrR.....", ".....wwwwwS.....", "....rrrrrrrR....", "....wwwwwwwS....", "....rrrrrrrR....", "...wwwwwwwwwS...",
         "..bbbbbbbbbbbb.."]
doc("J-lighthouse", draw(light, 50, {"y": (255, 214, 90), "r": (232, 64, 84), "R": (184, 40, 62), "w": (246, 244, 250), "S": (206, 200, 222), "b": (64, 156, 240)}))

# K: a ship's cannon, barrel up, with its two cannonballs at the base
import math
N = 17; a, b = (7.4, 12.2), (11.2, 3.4)
rows = []
for y in range(N):
    line = ""
    for x in range(N):
        px, py = x + 0.5, y + 0.5
        vx, vy = b[0] - a[0], b[1] - a[1]; L2 = vx * vx + vy * vy
        t = max(0, min(1, ((px - a[0]) * vx + (py - a[1]) * vy) / L2))
        d = math.hypot(px - (a[0] + t * vx), py - (a[1] + t * vy))
        side = (px - a[0]) * vy - (py - a[1]) * vx          # which side of the barrel
        ch = "."
        for cx, cy in ((4.6, 13.0), (10.4, 13.6)):
            r = math.hypot(px - cx, py - cy)
            if r <= 2.5: ch = "h" if (px - cx < -0.6 and py - cy < -0.6) else ("k" if r > 1.9 and px - cx > 0 else "i")
        if d <= (2.5 if t > 0.86 else 1.8): ch = "M" if t > 0.86 else ("H" if side > 0.7 else ("D" if side < -0.9 else "B"))
        line += ch
    rows.append(line)
doc("K-cannon", draw(rows, 48, {"B": (226, 168, 72), "H": (252, 214, 130), "D": (176, 120, 44), "M": (250, 200, 104),
                                "i": (126, 134, 154), "h": (196, 202, 218), "k": (88, 94, 112)}))
