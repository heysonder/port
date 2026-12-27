import json, os, sys, shutil
from PIL import Image, ImageDraw
O = sys.argv[1]; S = 1024

def draw(rows, cell, pal, dy=0):
    h, w = len(rows), max(len(r) for r in rows)
    ox, oy = (S - w * cell) // 2, (S - h * cell) // 2 + dy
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

# A: glass of port
glass = ["..gggggggggg..", "..gGggggggGg..", "..rRrrrrrrrr..", "..rRrrrrrrrd..", "..rRrrrrrrrd..", "..rrrrrrrrdd..",
         "...rrrrrrdd...", "....rrrrdd....", ".....gggg.....", "......gg......", "......gg......", "......gg......",
         "......gg......", "....gggggg....", "...gggggggg..."]
doc("A-glass", draw(glass, 50, {"g": (236, 232, 240), "G": (255, 255, 255), "r": (196, 30, 74), "R": (236, 84, 120), "d": (150, 18, 58)}))

# B: porthole
R = 8; rows = []
for y in range(-R, R + 1):
    line = ""
    for x in range(-R, R + 1):
        dist = (x * x + y * y) ** 0.5
        if dist > R + 0.3: ch = "."
        elif dist > 5.6:
            ch = "o" if (abs(x), abs(y)) in ((7, 0), (0, 7), (5, 5)) else ("B" if y < -abs(x) * 0.4 - 1 else "b")
        elif y < -1: ch = "s"
        elif y == -1: ch = "w" if x % 4 in (0, 1) else "s"
        elif y == 0: ch = "w" if x % 4 in (2, 3) else "W"
        else: ch = "D" if y > 3 else "W"
        line += ch
    rows.append(line)
doc("B-porthole", draw(rows, 46, {"b": (226, 168, 72), "B": (250, 208, 120), "o": (150, 100, 36), "s": (150, 214, 250), "w": (255, 255, 255), "W": (40, 132, 226), "D": (26, 96, 184)}))

# C: anchor
anchor = ["......###......", ".....##.##.....", ".....##.##.....", "......###......", ".......#.......", "...#########...", "...#########...",
          ".......#.......", ".......#.......", "#......#......#", "##.....#.....##", "###....#....###", ".##....#....##.", "..###..#..###..",
          "...#########...", ".....#####....."]
anchor = [r.replace(".......#.......", "......###......") for r in anchor]
doc("C-anchor", draw(anchor, 46, {"#": (70, 214, 196)}))

# D: sailboat
boat = [".......m........", ".......mw.......", ".......mww......", ".......mwww.....", ".......mwwww....", ".......mwwwww...", ".......mwwwwww..",
        ".......mwwwwwww.", ".......m........", "hhhhhhhhhhhhhhhh", ".hHHHHHHHHHHHHh.", "..hhhhhhhhhhhh..", "................", "aa..aaaa..aaaa..", "..aa....aa....aa"]
doc("D-sailboat", draw(boat, 46, {"m": (226, 168, 72), "w": (246, 244, 250), "h": (232, 64, 84), "H": (250, 110, 124), "a": (64, 156, 240)}))
