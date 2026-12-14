"""
The roll's air: a soft, see-through wisp flipbook (user, 2026-12-14: "use one of the softer
and more subtle wind effects and use that to just show air movement when we roll instead of
the 3D shit"). The look is the "soft, semi-transparent wind wisps" on the wind style board
(Gabriel Aguiar's Yasuo wisp): a few blurred streaks running along the flow, brighter in
their cores, soft at every edge, that drift apart and fray from the tail as they thin away.
No ink line and no hard edge: it is air, not a band.

The top of a cell is the head (the way the air moves), the bottom the tail; the game plays it
on a ParticleEmitter with Orientation VelocityParallel, which turns a texture's top toward the
particle's velocity. Every sheet is GREY with alpha (the game tints it through
ParticleEmitter.Color). 4x4 flipbook, 256 px cells, 1024 px sheet, read left to right, top to
bottom (Grid4x4).

Frames: snaps in at 70% of its length on the first frame (anime reacts on frame one), grows
to full fast then slow, holds its look to about 40% of its life, then widens, drifts apart
and frays from the tail until it is gone (Tables.SwingWind's laws of air 5 and 6).

Writes tools/vfx/out/air/wisp.png and wisp_strip.png (the 16 frames in a row on sand, tinted
the game's way, for checking). Run from anywhere:  python tools/vfx/air_wisp_flipbook.py
A kept drawing is copied to art/vfx/air_wisp.png: the upload (VfxArt.AIR.wisp) and the
movement review page (tools/animations/mocap/review) use that copy.
"""

import os

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "out", "air")
GRID = 4
FRAMES = GRID * GRID
CELL = 256
SUPER = 2  # drawn at twice the size, then shrunk: smooth edges without a blur pass
SAND = (222, 196, 152)
TINT = (150, 156, 166)  # the strip's tint: SwingWind.ROLL.air colour, a cool mid grey (pale tints blow out to white in this place's light)
SEED = 14

FIRST_LENGTH = 0.7  # share of the full length on the first frame
GROW_UNTIL = 0.2  # life share by which it reaches full length
HOLD_UNTIL = 0.4  # life share it keeps its look before thinning
PEAK_ALPHA = 0.8  # the densest core; the game's Transparency thins it further
STREAKS = 8
HAZE = 0.3  # alpha of the faint body of air the streaks run through


def ease_out(t):
    return 1 - (1 - t) ** 3


class Noise2:
    """Smooth 2D value noise on a wrapping lattice."""

    def __init__(self, seed, size=64):
        self.g = np.random.default_rng(seed).random((size, size)).astype(np.float32)
        self.n = size

    def __call__(self, x, y):
        n, g = self.n, self.g
        x0, y0 = np.floor(x).astype(np.int32), np.floor(y).astype(np.int32)
        fx, fy = x - x0, y - y0
        fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
        x0, y0 = x0 % n, y0 % n
        x1, y1 = (x0 + 1) % n, (y0 + 1) % n
        top = g[y0, x0] + (g[y0, x1] - g[y0, x0]) * fx
        bottom = g[y1, x0] + (g[y1, x1] - g[y1, x0]) * fx
        return top + (bottom - top) * fy


def fibres(noise, x, v, drift):
    """Grain that runs along the flow: fine across it, long along it, sliding tailward."""
    return (0.6 * noise(x * 26.0, v * 2.2 - drift) + 0.4 * noise(x * 55.0 + 19.0, v * 4.5 - drift * 1.6 + 7.0))


def streaks(seed):
    """Each streak: across-centre, width, brightness, length share, head start, bend."""
    rng = np.random.default_rng(seed)
    centres = np.linspace(-0.5, 0.5, STREAKS) + rng.uniform(-0.06, 0.06, STREAKS)
    return [dict(x=float(c), width=float(rng.uniform(0.04, 0.13)), bright=float(rng.uniform(0.35, 1.0)),
                 length=float(rng.uniform(0.6, 0.9)), start=float(rng.uniform(0.04, 0.2)),
                 bend=float(rng.uniform(-0.1, 0.1)), seed=float(rng.uniform(0, 40))) for c in centres]


def frame(t, noise, lines):
    """One cell: (grey, alpha) float images, CELL px square, at life share t."""
    size = CELL * SUPER
    axis = np.linspace(-1.0, 1.0, size, dtype=np.float32)
    x, v = np.meshgrid(axis, (axis + 1.0) / 2.0)  # x across, v from the head (0, top) to the tail (1)
    grow = FIRST_LENGTH + (1 - FIRST_LENGTH) * ease_out(min(1.0, t / GROW_UNTIL))
    late = max(0.0, (t - HOLD_UNTIL) / (1 - HOLD_UNTIL))  # 0 while it holds, 1 at the end
    spread = 1.0 + 0.35 * ease_out(late)  # the streaks drift apart
    widen = 1.0 + 1.3 * late  # and diffuse
    grain = fibres(noise, x, v, 1.2 * t)

    alpha = np.zeros_like(x)
    core = np.zeros_like(x)
    for s in lines:
        head, tail = s["start"], s["start"] + s["length"] * grow
        centre = s["x"] * spread + s["bend"] * ((v - head) / max(tail - head, 1e-3)) ** 2
        across = np.exp(-0.5 * ((x - centre) / (s["width"] * widen)) ** 2)
        along = np.clip((v - head) / 0.1, 0, 1) * np.clip((tail - v) / (0.45 * (tail - head)), 0, 1)
        along = along * along * (3 - 2 * along)  # a soft head, a long soft tail
        # Fraying: the grain eats the streak from the tail first, more as it thins away.
        eat = (0.15 + 0.85 * late) * (0.35 + 0.65 * np.clip((v - head) / max(tail - head, 1e-3), 0, 1))
        torn = np.clip((grain - eat) / 0.25 + 0.5, 0, 1)
        patches = 0.45 + 0.55 * noise(s["seed"] + x * 3.0, v * 1.6 - 0.8 * t + s["seed"])  # brighter and dimmer stretches
        a = across * along * torn * patches * s["bright"] / widen ** 0.5
        alpha = 1 - (1 - alpha) * (1 - np.clip(a, 0, 1))
        core = np.maximum(core, across ** 3 * along)
    body = np.exp(-0.5 * (x / (0.34 * spread)) ** 2) * np.clip(v / 0.15, 0, 1) * np.clip((0.97 - v) / 0.5, 0, 1)
    alpha = 1 - (1 - alpha) * (1 - HAZE * body * (0.6 + 0.4 * grain))
    fade = 1.0 - ease_out(late) * 0.15 - late ** 2 * 0.85  # holds, then thins to nothing
    alpha = np.clip(alpha * PEAK_ALPHA * fade * min(1.0, 0.75 + t / GROW_UNTIL), 0, 1)
    grey = 0.82 + 0.18 * core  # brighter cores; clear texels keep a real grey, not black

    def shrink(a):
        return np.asarray(Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).resize((CELL, CELL), Image.LANCZOS),
                          dtype=np.float32) / 255
    return shrink(grey), shrink(alpha)


def build():
    os.makedirs(OUT, exist_ok=True)
    noise = Noise2(SEED)
    lines = streaks(SEED)
    sheet = np.zeros((GRID * CELL, GRID * CELL, 4), dtype=np.uint8)
    strip = Image.new("RGB", (FRAMES * CELL // 2, CELL // 2), SAND)
    tint = np.array(TINT, dtype=np.float32) / 255
    for i in range(FRAMES):
        grey, alpha = frame(i / (FRAMES - 1), noise, lines)
        g8 = (grey * 255).astype(np.uint8)
        a8 = (alpha * 255).astype(np.uint8)
        row, col = divmod(i, GRID)
        sheet[row * CELL:(row + 1) * CELL, col * CELL:(col + 1) * CELL] = np.dstack([g8, g8, g8, a8])
        rgb = (grey[..., None] * tint * 255).astype(np.uint8)
        cell = Image.fromarray(np.dstack([rgb, a8]), "RGBA").resize((CELL // 2, CELL // 2), Image.LANCZOS)
        strip.paste(cell, (i * CELL // 2, 0), cell)
    Image.fromarray(sheet, "RGBA").save(os.path.join(OUT, "wisp.png"))
    strip.save(os.path.join(OUT, "wisp_strip.png"))
    print(os.path.join(OUT, "wisp.png"))


if __name__ == "__main__":
    build()
