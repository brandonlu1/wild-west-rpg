"""
The swing slash, drawn the YorusDevs way (user, 2026-12-05: "rebuild it his
way"; his method: youtu.be/7VQpF5ERE0M, skills vfx-draw-layered-textures and
vfx-anime-look): every layer drawn by code, pure white so the game tints it,
16 frames that grow in, live and break apart.

  rim   the outline: the body grown a little, behind it (tinted blue in game)
  body  the slash: a crescent round the swing's pivot, thick head at the
        blade, long thin tail, inner edge torn along the flow in slanted
        teeth, thin pointed rips inside, the tail frayed into strands
  core  a thin band along the outer (blade) edge of the front of the body
No glow layer: the user's rule is that the slash does not glow.

Frames: 0 to 3 grow in (a strong first frame, the tail reaching back),
4 to 9 live (drifting out a little, the edges crackling), 10 to 15 break
apart (eaten from the tail, holes opening along the flow, the core first).
Every frame's ends taper to points, and nothing comes within MARGIN px of a
cell's edge (a box would show in game).

Sheet (one per layer, 1024 x 1024, 8 x 4 cells of 128 x 256): frame f at
column f % 4, row f // 4; columns 4 to 7 hold the same frames mirrored left
to right, for the card that shows the slash from its other side.

Cell layout: the swing's pivot sits at PIVOT px; the slash's outer edge is
on radius R px from it; the head points up (cell -y), the tail sweeps round
to the right (cell +x) and down. In game the card's +X is cell +x (the way
the slash trails, opposite to the swing) and its +Z is cell +y.

Writes art/vfx/slash_{rim,body,core}.png, tools/vfx/out/slash_preview.png
(the frames tinted on sand) and Shared/Tables/SlashFlipbook.luau (the
layout above, for the game).

Run from the repo root:  python tools/vfx/slash_flipbook.py
"""

import math
import os
import random

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
ART = os.path.join(ROOT, "art", "vfx")
OUT = os.path.join(HERE, "out")
LUAU = os.path.join(ROOT, "src", "ReplicatedStorage", "Shared", "Tables", "SlashFlipbook.luau")

FRAMES = 16
GRID = 4  # frames per row and rows (4 x 4)
CELL_W, CELL_H = 128, 256
SHEET = 1024
R = 102  # px: the slash's outer edge from the pivot (room for the rim inside the cell)
PIVOT = (11, 128)  # px in the cell
MARGIN = 4  # px nothing may come within, from a cell's edge
SS = 4  # supersampling
# The rim: the body grown by about this (blur px at twice the cell size). It is
# the dark outline that holds the slash on bright sand, since it may not glow.
RIM_GROW = 7.0

SPAN = math.radians(150)  # how far round the tail reaches behind the head
W0 = 0.30  # the head's width, a share of R
HEAD = 0.13  # share of the span the head swells over (from a point)
TAIL = 1.25  # how fast the width runs out towards the tail

SEED = 20261205


# ---------------------------------------------------------------- noise
class Noise:
    """Smooth value noise on a periodic lattice, seeded."""

    def __init__(self, seed, size=64):
        self.g = np.random.default_rng(seed).random((size, size))
        self.size = size

    def __call__(self, x, y):
        n = self.size
        x0 = np.floor(x).astype(int)
        y0 = np.floor(y).astype(int)
        fx, fy = x - x0, y - y0
        fx = fx * fx * (3 - 2 * fx)
        fy = fy * fy * (3 - 2 * fy)
        g = self.g
        a = g[x0 % n, y0 % n]
        b = g[(x0 + 1) % n, y0 % n]
        c = g[x0 % n, (y0 + 1) % n]
        d = g[(x0 + 1) % n, (y0 + 1) % n]
        return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy

    def fbm(self, x, y, octaves=3):
        total, amp, norm = 0.0, 1.0, 0.0
        for o in range(octaves):
            total = total + amp * self(x * 2**o + 17.3 * o, y * 2**o + 9.1 * o)
            norm += amp
            amp *= 0.5
        return total / norm


def smooth(t):
    t = np.clip(t, 0.0, 1.0)
    return t * t * (3 - 2 * t)


# ---------------------------------------------------------------- the plan (seeded)
rng = random.Random(SEED)
wobble = Noise(SEED + 1)
holes = Noise(SEED + 2)
fray = Noise(SEED + 3)
front = Noise(SEED + 4)

# Tears along the inner edge: teeth of uneven length, each a spike swept back
# towards the tail (evenly spaced teeth facing the head read as stairs).
tooth_edges = [rng.uniform(-0.05, 0.03)]
while tooth_edges[-1] < 1.1:
    tooth_edges.append(tooth_edges[-1] + rng.uniform(0.07, 0.19))
tooth_edges = np.array(tooth_edges)
tooth_amp = np.array([rng.uniform(0.2, 0.6) for _ in tooth_edges])
RIPS = [  # u0 (share of the span), length, depth across (0 outer .. 1 inner), half thickness, slope
    (rng.uniform(0.06, 0.5), rng.uniform(0.07, 0.16), rng.uniform(0.35, 0.7), rng.uniform(0.04, 0.07), rng.uniform(-0.6, 0.6))
    for _ in range(5)
]


def frame_params(f):
    """span (share of SPAN shown), width scale, outward drift, erosion 0..1, hole threshold."""
    grow = [0.5, 0.78, 0.94]
    span = grow[f] if f < len(grow) else 1.0
    width = [0.8, 0.95, 1.05][f] if f < 3 else 1.0 - 0.015 * (f - 3)
    drift = 1.0 + 0.0035 * f
    erode = max(0.0, (f - 9) / 6)
    hole = 0.0 if f < 7 else 0.05 * (f - 6)
    if erode > 0:
        hole = 0.15 + 0.5 * erode
        width *= 1 - 0.45 * erode
    return span, width, drift, erode, hole


# ---------------------------------------------------------------- one frame's layers
H, W = CELL_H * SS, CELL_W * SS
py, px = np.mgrid[0:H, 0:W].astype(np.float64) + 0.5
cx = (px - PIVOT[0] * SS) / (R * SS)
cz = (py - PIVOT[1] * SS) / (R * SS)
theta = np.arctan2(cx, -cz)  # 0 at the head (up), growing round to the right
radius = np.hypot(cx, cz)
U = theta / SPAN  # 0 head .. 1 tail, over the whole span


def draw(f):
    span, width, drift, erode, hole = frame_params(f)
    uv = U / span  # 0 head .. 1 the tail this frame
    inside_span = (theta >= 0) & (uv <= 1)

    # Width: from a sharp point at the head, thick, then running out to a point at the tail.
    w = W0 * width * smooth(uv / HEAD) ** 0.6 * np.clip(1 - uv, 0, 1) ** TAIL
    # Tears: each tooth starts cut deep and grows back out towards the tail,
    # ending in a spike that points the way the slash trails.
    i = np.clip(np.searchsorted(tooth_edges, U, side="right") - 1, 0, len(tooth_edges) - 2)
    frac = (U - tooth_edges[i]) / (tooth_edges[i + 1] - tooth_edges[i])
    w_eff = w * (1 - tooth_amp[i] * np.clip(1 - frac, 0, 1) ** 1.6)

    r_out = drift * (1 + 0.012 * (wobble(U * 6 + f * 0.05, 3.0) - 0.5))
    across = (r_out - radius) / np.maximum(w_eff, 1e-6)  # 0 at the outer edge, 1 at the inner
    body = inside_span & (radius <= r_out) & (across <= 1)

    # Rips: thin slits along the flow, pointed at both ends.
    for u0, length, depth, half, slope in RIPS:
        length *= 1 + 0.02 * f
        s = (U - u0) / length
        on = (s > 0) & (s < 1)
        half_now = half * np.sin(np.pi * np.clip(s, 0, 1))
        body &= ~(on & (np.abs(across - depth - slope * (U - u0)) < half_now))

    # The tail frays into strands along the flow.
    tail = np.clip((uv - 0.72) / 0.28, 0, 1)
    body &= ~((tail > 0) & (fray(U * 4 + f * 0.02, across * 7) < tail * 0.7))

    # Breaking apart: eaten from the tail on a ragged front, holes opening along the flow.
    if erode > 0:
        edge = 1 - erode * 1.1 + 0.18 * (front(across * 3, U * 2 + f) - 0.5)
        body &= uv <= edge
    if hole > 0:
        body &= holes.fbm(U * 8 + f * 0.15, across * 2.5) >= hole

    # Core: a thin band near the blade edge over the front of the slash; it goes first.
    core_len = 0.65 * (1 - min(1.0, erode * 1.6))
    if core_len > 0.05:
        cu = uv / core_len
        band = 0.07 + 0.24 * smooth(cu / 0.12) * np.clip(1 - cu, 0, 1)
        core = body & (cu <= 1) & (across >= 0.07) & (across <= band)
    else:
        core = np.zeros_like(body)

    return {"body": body, "core": core}


def to_alpha(mask):
    """A supersampled mask to an 8-bit alpha cell."""
    img = Image.fromarray((mask * 255).astype(np.uint8), "L")
    return img.reduce(SS)


def grow(alpha_cell, px_out):
    """The rim: the body grown by about px_out px, round (blur then threshold)."""
    from PIL import ImageFilter

    big = alpha_cell.resize((CELL_W * 2, CELL_H * 2), Image.BILINEAR).filter(ImageFilter.GaussianBlur(px_out))
    a = np.asarray(big, dtype=np.float64) / 255
    a = np.clip((a - 0.12) / 0.2, 0, 1)
    return Image.fromarray((a * 255).astype(np.uint8), "L").resize((CELL_W, CELL_H), Image.LANCZOS)


# ---------------------------------------------------------------- sheets
os.makedirs(ART, exist_ok=True)
os.makedirs(OUT, exist_ok=True)
layers = {name: Image.new("L", (SHEET, SHEET), 0) for name in ("rim", "body", "core")}
cells = []
for f in range(FRAMES):
    m = draw(f)
    body = to_alpha(m["body"])
    core = to_alpha(m["core"])
    rim = grow(body, RIM_GROW)
    cells.append({"rim": rim, "body": body, "core": core})
    col, row = f % GRID, f // GRID
    for name, cell in (("rim", rim), ("body", body), ("core", core)):
        layers[name].paste(cell, (col * CELL_W, row * CELL_H))
        layers[name].paste(cell.transpose(Image.FLIP_LEFT_RIGHT), ((GRID + col) * CELL_W, row * CELL_H))

# Edge check: nothing within MARGIN px of any cell's border.
bad = []
for name, sheet in layers.items():
    a = np.asarray(sheet)
    for row in range(SHEET // CELL_H):
        for col in range(SHEET // CELL_W):
            c = a[row * CELL_H:(row + 1) * CELL_H, col * CELL_W:(col + 1) * CELL_W]
            ring = np.ones_like(c, dtype=bool)
            ring[MARGIN:-MARGIN, MARGIN:-MARGIN] = False
            if c[ring].max() > 0:
                bad.append(f"{name} cell ({col},{row})")
if bad:
    raise SystemExit("paint within %d px of a cell edge: %s" % (MARGIN, ", ".join(bad)))

for name, sheet in layers.items():
    white = Image.new("L", (SHEET, SHEET), 255)
    out = Image.merge("RGBA", (white, white, white, sheet))  # white everywhere, alpha carries the shape
    path = os.path.join(ART, f"slash_{name}.png")
    out.save(path)
    print("wrote", path)

# Preview: the frames tinted (rim deep blue, body light blue, core white) on sand, stacked as in game.
TINT = {"rim": (40, 125, 235), "body": (175, 215, 255), "core": (255, 255, 255)}  # as Tables.SwingWind.SLASH_TINT
SAND = (222, 196, 152)
scale = 2
pv = Image.new("RGB", (GRID * 2 * CELL_W * scale // 2 * 2, 2 * CELL_H * scale), SAND)
pv = Image.new("RGB", (8 * CELL_W * scale, 2 * CELL_H * scale), SAND)
for f, cell in enumerate(cells):
    x, y = (f % 8) * CELL_W * scale, (f // 8) * CELL_H * scale
    tile = Image.new("RGB", (CELL_W, CELL_H), SAND)
    for name in ("rim", "body", "core"):
        tile.paste(Image.new("RGB", (CELL_W, CELL_H), TINT[name]), (0, 0), cell[name])
    pv.paste(tile.resize((CELL_W * scale, CELL_H * scale), Image.NEAREST), (x, y))
pv.save(os.path.join(OUT, "slash_preview.png"))
print("wrote", os.path.join(OUT, "slash_preview.png"))

# The layout for the game.
lua = f"""--!strict
--[[
	SlashFlipbook: the layout of the swing slash's flipbook sheets
	(art/vfx/slash_rim|body|core.png, ids in VfxArt.slash). GENERATED by
	tools/vfx/slash_flipbook.py: do not edit by hand.

	Each sheet is {SHEET} x {SHEET} px: {SHEET // CELL_W} x {SHEET // CELL_H} cells of {CELL_W} x {CELL_H}. Frame f (0 to
	{FRAMES - 1}) is at column f % {GRID}, row f // {GRID}; columns {GRID} to {2 * GRID - 1} hold the same frames
	mirrored left to right.
	In a cell the swing's pivot is at `pivot` px, the slash's outer edge on
	radius `radius` px round it, the head up (cell -y) and the tail round to
	the right (cell +x).
]]

return {{
	sheet = {SHEET},
	cell = Vector2.new({CELL_W}, {CELL_H}),
	frames = {FRAMES},
	grid = {GRID},
	mirrorColumn = {GRID},
	pivot = Vector2.new({PIVOT[0]}, {PIVOT[1]}),
	radius = {R},
}}
"""
with open(LUAU, "w", encoding="utf-8", newline="\n") as fh:
    fh.write(lua)
print("wrote", LUAU)
