"""
The textures for Deadeye's gold beam in the game (user, 2026-12-01: "lets go
with the gold version"), baked from tools/vfx/deadeye_anime_beam.py's look:
crisp edges, a colour ramp inside each piece (white-hot -> warm -> gold ->
ember), no outlines. Colour is in the texture, so the game tints them white.

Run (numpy comes with Blender):
  blender.exe --background --factory-startup --python tools/vfx/draw_deadeye_gold.py -- <out folder>

  core_a/b.png   128x256  Beam texture (soft white glow, fades into the body). A Beam lays its texture transposed:
                          X runs ACROSS the beam, Y ALONG it (tiles), so the
                          ramp is across X; the edge wobbles along Y
  body_a/b.png   128x256  the glow shell round the core: faint in the middle,
                          solid at the rim, warm -> gold -> ember outward
  crescent.png   512x512  a crescent arc (about 200 degrees), hot in its
                          thick middle, ember at the pointed tips
  burst.png      1024x1024 2x2 sheet: four ragged bursts, hot centre to gold rim
  teardrop.png   64x256   a spark, head at the top, hot head to ember tail
  chunk.png      64x64    a dark debris chunk
"""

import math
import os
import sys

import bpy
import numpy as np

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "deadeye_gold_tex")
os.makedirs(OUT, exist_ok=True)

HOT = np.array([255, 255, 246]) / 255
WARM = np.array([255, 238, 150]) / 255
GOLDEN = np.array([255, 196, 64]) / 255
EMBER = np.array([255, 132, 36]) / 255


def ramp(t, stops):
    """Colour at t (array) along [(pos, rgb), ...], eased between stops."""
    t = np.clip(t, 0, 1)
    out = np.zeros(t.shape + (3,))
    out[...] = stops[0][1]
    for (p0, c0), (p1, c1) in zip(stops, stops[1:]):
        u = np.clip((t - p0) / max(p1 - p0, 1e-6), 0, 1)
        u = u * u * (3 - 2 * u)
        inside = t >= p0
        out[inside] = (c0 + (c1 - c0) * u[..., None])[inside]
    return out


def crisp(sd, px):
    """Signed distance (negative inside) to a crisp alpha, about 1.5 px soft."""
    return np.clip(0.5 - sd / (1.5 * px), 0, 1)


def save(name, rgb, alpha):
    h, w = alpha.shape
    img = bpy.data.images.new(name, w, h, alpha=True)
    px = np.concatenate([rgb, alpha[..., None]], axis=-1)[::-1]  # Blender rows start at the bottom
    img.pixels.foreach_set(px.astype(np.float32).ravel())
    img.filepath_raw = os.path.join(OUT, name + ".png")
    img.file_format = "PNG"
    img.save()


def waves(v, seed, amp):
    """Wobble along the beam (v in 0..1), tiling: whole periods only."""
    r = np.random.default_rng(seed)
    s = np.zeros_like(v)
    for k in (2, 3, 5, 7):
        s += r.uniform(0.4, 1) * np.sin(2 * math.pi * (k * v + r.uniform(0, 1))) / k
    return amp * s


def beam_tex(name, seed, shell):
    """Blended, not banded (user, 2026-12-01: "the colors arent blended"):
    the body carries the whole ramp across its width, white-hot in the
    middle through warm yellow and gold to ember at its crisp, wobbly edge;
    the core is a soft white glow fading out into the body (no edge of its
    own), so the two read as one continuous gradient."""
    w, h = 128, 256
    y, x = np.mgrid[0:h, 0:w]
    d = np.abs((x + 0.5) / w * 2 - 1)  # 0 middle, 1 edge of the image
    v = (y + 0.5) / h
    if shell:
        edge = 0.9 + waves(v, seed, 0.08)
        t = d / edge
        rgb = ramp(t, [(0, HOT), (0.22, HOT), (0.5, WARM), (0.78, GOLDEN), (1, EMBER)])
        a = crisp(d - edge, 2 / w)
    else:
        edge = 0.85 + waves(v, seed, 0.06)
        t = np.clip(d / edge, 0, 1)
        rgb = ramp(t, [(0, HOT), (1, WARM)])
        a = (1 - t) ** 1.3  # soft: it fades into the body
    save(name, rgb, a)


def crescent_tex():
    n = 512
    y, x = np.mgrid[0:n, 0:n]
    u = (x + 0.5) / n * 2 - 1
    v = (y + 0.5) / n * 2 - 1
    r = np.sqrt(u * u + v * v)
    ang = np.arctan2(v, u)  # 0 points right; the arc's middle is at the top
    off = np.abs(np.angle(np.exp(1j * (ang + math.pi / 2))))  # 0 at the top, pi at the bottom
    span = math.radians(200) / 2
    k = np.clip(off / span, 0, 1.5)  # 0 middle of the arc, 1 at the tips
    half = 0.11 * np.clip(1 - k, 0, 1) ** 0.8  # thick middle, points at the tips
    sd = np.abs(r - 0.82) - half
    a = crisp(sd, 2 / n) * (k < 1)
    rgb = ramp(k, [(0, HOT), (0.12, WARM), (0.5, GOLDEN), (1, EMBER)])
    save("crescent", rgb, a)


def burst_tex():
    n, cell = 1024, 512
    rgb = np.zeros((n, n, 3))
    a = np.zeros((n, n))
    y, x = np.mgrid[0:cell, 0:cell]
    u = (x + 0.5) / cell * 2 - 1
    v = (y + 0.5) / cell * 2 - 1
    r = np.sqrt(u * u + v * v)
    ang = np.arctan2(v, u)
    for i in range(4):
        rng = np.random.default_rng(40 + i)
        edge = 0.62 * np.ones_like(ang)
        for _ in range(9):  # long jagged spikes
            c, wdt, ln = rng.uniform(-math.pi, math.pi), rng.uniform(0.05, 0.14), rng.uniform(0.15, 0.36)
            dd = np.abs(np.angle(np.exp(1j * (ang - c))))
            edge = np.maximum(edge, 0.62 + ln * np.clip(1 - dd / wdt, 0, 1))
        for k in (11, 17, 23):  # fine crackle
            edge += rng.uniform(0.015, 0.035) * np.sin(k * ang + rng.uniform(0, 6))
        sd = r - edge
        cell_a = crisp(sd, 2 / cell)
        cell_rgb = ramp(r / edge, [(0, HOT), (0.45, HOT), (0.75, WARM), (1, GOLDEN)])
        oy, ox = (i // 2) * cell, (i % 2) * cell
        rgb[oy:oy + cell, ox:ox + cell] = cell_rgb
        a[oy:oy + cell, ox:ox + cell] = cell_a
    save("burst", rgb, a)


def teardrop_tex():
    w, h = 64, 256
    y, x = np.mgrid[0:h, 0:w]
    s = (y + 0.5) / h  # 0 head (top) .. 1 tail
    across = np.abs((x + 0.5) / w * 2 - 1)
    half = np.where(s < 0.18, np.sqrt(np.clip(1 - ((0.18 - s) / 0.18) ** 2, 0, 1)), (1 - (s - 0.18) / 0.82) ** 0.9) * 0.9
    sd = across - half
    a = crisp(sd, 2 / w)
    rgb = ramp(s, [(0, HOT), (0.3, WARM), (1, EMBER)])
    save("teardrop", rgb, a)


def chunk_tex():
    n = 64
    y, x = np.mgrid[0:n, 0:n]
    u = (x + 0.5) / n * 2 - 1
    v = (y + 0.5) / n * 2 - 1
    corners = [(-0.7, -0.5), (0.4, -0.8), (0.8, 0.3), (-0.1, 0.75), (-0.75, 0.35)]
    inside = np.ones((n, n), dtype=bool)
    for (x0, y0), (x1, y1) in zip(corners, corners[1:] + corners[:1]):
        inside &= (x1 - x0) * (v - y0) - (y1 - y0) * (u - x0) >= 0
    rgb = np.zeros((n, n, 3)) + np.array([40, 34, 30]) / 255
    save("chunk", rgb, inside.astype(float))


beam_tex("core_a", 1, False)
beam_tex("core_b", 2, False)
beam_tex("body_a", 3, True)
beam_tex("body_b", 4, True)
crescent_tex()
burst_tex()
teardrop_tex()
chunk_tex()
print("drew deadeye gold textures in", OUT)
