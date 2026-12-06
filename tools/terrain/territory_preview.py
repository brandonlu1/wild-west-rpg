"""Draws a top-down picture of the territory from territory.luau's preview sample.

In Studio (Edit): _G.TerritoryPreview = 128, then run territory.luau. It
returns a text block: a header line, a water-level line, one base64 char of
height per sample (square-root scale, -120..980 studs) and the top materials
run-length coded (one letter each, A = Sand ... M = Water, as PREVIEW_MATS).

    python territory_preview.py SAMPLE.txt OUT.png [DOC_MAP.jpg]

SAMPLE.txt may also be a Claude Code session transcript (.jsonl): the last
tool result that starts with "N <n> STEP" is used.
Draws material colours (the terrain palette from territory.luau) with hill
shading, labels from the design doc, and, if DOC_MAP is given, the doc's
territory render beside it at the same size.
"""

import json
import re
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
# A..O, the order of PREVIEW_MATS in territory.luau
MAT_RGB = [
    (226, 194, 138),  # Sand
    (190, 106, 68),  # Sandstone
    (228, 190, 140),  # Limestone
    (176, 140, 100),  # Ground
    (150, 158, 80),  # Grass
    (106, 134, 62),  # LeafyGrass
    (128, 117, 106),  # Rock
    (94, 90, 92),  # Slate
    (66, 62, 74),  # Basalt
    (238, 233, 220),  # Salt
    (108, 88, 66),  # Mud
    (236, 242, 248),  # Snow
    (64, 116, 124),  # Water
    (213, 174, 130),  # DirtRoad (Pavement): textures.py dirt_road
    (216, 185, 141),  # Hardpan (Asphalt): textures.py hardpan
]

SIZE = 12288
CX, CZ = 1380, -692
TPX = SIZE / 1400

def T(x, z):  # world studs -> territory render px
    return (x - CX) / TPX + 700, (z - CZ) / TPX + 700


LABELS = [  # region names at their thirds; places at their world positions (territory.luau)
    ("Timberline", 233, 120), ("Boot Hill", 700, 120), ("Lost Mountains", 1166, 120),
    ("Tallgrass", 233, 560), ("Iron Line", 1166, 560),
    ("Badlands", 233, 1060), ("San Lazaro", 616, 1210), ("Saguaro Basin", 1166, 1000),
    ("Silver Lake", 245, 230), ("Meridian City", 952, 640),
    ("Dustwater", *T(80, 120)), ("Salt Flats", *T(1980, -50)), ("Starfall Crater", *T(2419, -2250)),
]


def load_sample(path):
    text = open(path, encoding="utf-8").read()
    if path.endswith(".jsonl"):
        found = None
        for line in text.splitlines():
            if '"N ' not in line or "STEP" not in line:
                continue
            try:
                rec = json.loads(line)
            except ValueError:
                continue
            for s in walk_strings(rec):
                if re.match(r"N \d+ STEP", s):
                    found = s
        if not found:
            sys.exit("no preview sample in " + path)
        text = found
    lines = text.strip().splitlines()
    head, info, heights, mats = lines[0], lines[1], lines[2], lines[3]
    n = int(head.split()[1])
    return n, head, info, heights, mats


def walk_strings(o):
    if isinstance(o, str):
        yield o
    elif isinstance(o, dict):
        for v in o.values():
            yield from walk_strings(v)
    elif isinstance(o, list):
        for v in o:
            yield from walk_strings(v)


def decode(n, heights, mats):
    q = np.array([B64.index(c) for c in heights], dtype=np.float64)
    assert q.size == n * n, (q.size, n * n)
    y = (q / 63.0) ** 2 * 1100 - 120
    m = []
    for letter, count in re.findall(r"([A-Z?])(\d*)", mats):
        m += [ord(letter) - 65 if letter != "?" else 0] * (int(count) if count else 1)
    assert len(m) == n * n, (len(m), n * n)
    return y.reshape(n, n), np.array(m).reshape(n, n)


def render(n, y, m, scale):
    rgb = np.array(MAT_RGB, dtype=np.float64)[m]
    step = SIZE / n
    gy, gx = np.gradient(y, step)
    # light from the north-west, a little exaggerated so low hills read
    shade = np.clip(1.0 + (-gx * 0.9 - gy * 0.9) * 2.2, 0.55, 1.35)
    shade[m == 12] = 1.0
    img = np.clip(rgb * shade[..., None], 0, 255).astype(np.uint8)
    pic = Image.fromarray(img, "RGB").resize((n * scale, n * scale), Image.NEAREST)
    return pic


def main():
    src, out = sys.argv[1], sys.argv[2]
    doc = sys.argv[3] if len(sys.argv) > 3 else None
    n, head, info, heights, mats = load_sample(src)
    y, m = decode(n, heights, mats)
    side = 700
    pic = render(n, y, m, max(1, side // n)).resize((side, side), Image.LANCZOS)
    d = ImageDraw.Draw(pic)
    try:
        font = ImageFont.truetype("arial.ttf", 13)
    except OSError:
        font = ImageFont.load_default()
    k = side / 1400
    for name, px, py in LABELS:
        d.text((px * k + 1, py * k + 1), name, fill=(0, 0, 0), font=font, anchor="mm")
        d.text((px * k, py * k), name, fill=(255, 255, 255), font=font, anchor="mm")
    # the spawn and the 3 x 3 region grid
    sx, sz = (0 - CX) / TPX + 700, (0 - CZ) / TPX + 700
    d.ellipse([sx * k - 3, sz * k - 3, sx * k + 3, sz * k + 3], outline=(255, 40, 40), width=2)
    for t in (1, 2):
        d.line([(side * t / 3, 0), (side * t / 3, side)], fill=(255, 255, 255, 80), width=1)
        d.line([(0, side * t / 3), (side, side * t / 3)], fill=(255, 255, 255, 80), width=1)
    if doc:
        ref = Image.open(doc).convert("RGB").resize((side, side), Image.LANCZOS)
        both = Image.new("RGB", (side * 2 + 20, side), (24, 24, 28))
        both.paste(ref, (0, 0))
        both.paste(pic, (side + 20, 0))
        pic = both
    pic.save(out, quality=92)
    print(head)
    print(info)
    print("height range %.0f..%.0f; material shares:" % (y.min(), y.max()))
    names = "Sand Sandstone Limestone Ground Grass Leafy Rock Slate Basalt Salt Mud Snow Water DirtRoad Hardpan".split()
    counts = np.bincount(m.ravel(), minlength=len(names))
    print(", ".join("%s %.0f%%" % (names[i], 100 * c / m.size) for i, c in enumerate(counts) if c))


if __name__ == "__main__":
    main()
