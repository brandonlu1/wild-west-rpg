"""
Wind band textures, drawn by code (user, 2026-12-06: the plain 3D roll bands
"looks not good", then "show me ... different styles too"). A Roblox mesh can
show soft edges, streaks and torn tails only through its texture's alpha, so
the wind bands (swing_wind.py Band1..3) wear one of these, wrapped along
their length.

Layout (all): u (x, 0 -> 1) runs along the band from its head to its tail;
v (y, top -> bottom) across it from the leading edge (the band's upper edge)
to its lower edge. Colours are baked, since a textured MeshPart does not take
Part.Color, and every clear texel still carries a visible colour: Roblox
filters alpha unpremultiplied, so a clear texel's colour bleeds into the edge.
In game the part needs Transparency > 0 (0.02) or the alpha is ignored.

Styles:
  gust, streak  anemo: a bright edge over an ink line, a soft body fading to
                clear, streaks along the flow, a torn tail (Genshin's Anemo)
  cel           anime cel: flat tones, a white edge over an ink line, the
                tail torn into strands, hard edges
  curl          toon curls: white lines with a blue outline that end in
                spirals (the classic cartoon gust)
  lines         speed lines: tapered white strokes, no body
  dust          desert dust: a lumpy sand-coloured cloud in two cel tones

Writes tools/vfx/out/windband/<name>.png (1024 x 256, RGBA) and
contact_sheet.png (all of them on sand). Copy the ones a style ships with
into art/vfx before uploading them.

Run:  python tools/vfx/wind_band_texture.py
"""

import math
import os
import random

import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "out", "windband")
W, H = 1024, 256
SS = 2  # supersampling of the field-drawn styles
PEN_SS = 4  # supersampling of the pen-drawn ones

WHITE = (255, 255, 255)
INK = (40, 105, 215)  # the dark line under a bright edge: it holds on bright sand
SKY_TOP = (125, 198, 255)  # a body just under its edge
SKY_LOW = (70, 140, 232)  # deeper as it fades out
DUST_LIGHT = (242, 226, 192)
DUST_MID = (206, 170, 120)
DUST_SHADE = (150, 108, 66)
SAND = (222, 196, 152)


class Noise:
    """Smooth value noise, wrapping every `size` units."""

    def __init__(self, seed, size=256):
        self.g = np.random.default_rng(seed).random((size, size))
        self.n = size

    def __call__(self, x, y):
        n = self.n
        x0, y0 = np.floor(x).astype(int), np.floor(y).astype(int)
        fx, fy = x - x0, y - y0
        fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
        g = self.g
        a, b = g[x0 % n, y0 % n], g[(x0 + 1) % n, y0 % n]
        c, d = g[x0 % n, (y0 + 1) % n], g[(x0 + 1) % n, (y0 + 1) % n]
        return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def fbm(noise, x, y, octaves=4):
    total, amp, norm = 0.0, 1.0, 0.0
    for i in range(octaves):
        total = total + amp * noise(x * 2 ** i + i * 7.3, y * 2 ** i + i * 3.1)
        norm += amp
        amp *= 0.5
    return total / norm


def smooth(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


def step(field, at, width):
    """1 where field > at, with an anti-aliased ramp `width` wide."""
    return smooth((field - at) / width + 0.5)


def grid():
    h, w = H * SS, W * SS
    y, x = np.mgrid[0:h, 0:w].astype(np.float64)
    return (x + 0.5) / w, (y + 0.5) / h


def paint(colour, shape):
    return np.broadcast_to(np.asarray(colour, dtype=np.float64), (*shape, 3))


def over(base_rgb, layers):
    """Composites (rgb, alpha) layers back to front over a clear image whose
    texels keep base_rgb (or the colour of the layer under them)."""
    rgb = np.array(base_rgb, dtype=np.float64)
    alpha = np.zeros(rgb.shape[:2])
    for layer_rgb, a in layers:
        out_a = a + alpha * (1 - a)
        mixed = (layer_rgb * a[..., None] + rgb * (alpha * (1 - a))[..., None]) / np.maximum(out_a, 1e-6)[..., None]
        rgb = np.where(out_a[..., None] > 1e-4, mixed, rgb)
        alpha = out_a
    return rgb, np.clip(alpha, 0, 1)


# ---------------------------------------------------------------- anemo
def soft(seed, edge_px, body_reach, body_alpha, streaks, streak_alpha):
    """Edge thickness (px), how far down the body reaches (share of the
    height), its alpha under the edge, streak count, their strongest alpha."""
    rng = random.Random(seed)
    noise = Noise(seed)
    u, v = grid()
    h = H * SS

    along = smooth(u / 0.08) * smooth((1 - u) / 0.45)  # a soft head, a long tail running out
    top = 0.06 + 0.03 * (noise(u * 10, 1.5) - 0.5)  # the edge isn't ruler straight
    edge_w = edge_px * SS / h * (0.35 + 0.65 * along)
    edge = smooth(1 - np.abs(v - top) / np.maximum(edge_w, 1e-6)) * along
    ink = smooth(1 - np.abs(v - top - edge_w * 1.3) / np.maximum(edge_w * 0.9, 1e-6)) * along * 0.9

    # The body fades to clear lower down; breakup eats in from below and the tail.
    depth = np.clip((v - top) / body_reach, 0, 1)
    body = (v > top) * (1 - depth) ** 1.6 * body_alpha * along
    eat = noise(u * 7 + 3.1, v * 3) * 0.6 + noise(u * 23, v * 9) * 0.4
    body *= smooth((eat - depth * 0.9 + 0.25) / 0.25)

    lines = np.zeros_like(u)
    for _ in range(streaks):
        v0 = top.mean() + rng.uniform(0.06, 0.85) * body_reach
        u0 = rng.uniform(0.0, 0.35)
        u1 = min(1.0, u0 + rng.uniform(0.35, 0.8))
        thick = rng.uniform(1.2, 3.0) * SS / h
        strength = rng.uniform(0.35, 1.0) * streak_alpha
        drift = rng.uniform(-0.04, 0.04)  # streaks spread a little as they trail
        s = np.clip((u - u0) / (u1 - u0), 0, 1)
        taper = np.sin(np.pi * s) ** 0.7 * ((u > u0) & (u < u1))
        lines = np.maximum(lines, smooth(1 - np.abs(v - (v0 + drift * s)) / thick) * taper * strength)
    lines *= smooth((1 - u) / 0.3)

    sky = paint(SKY_TOP, u.shape) * (1 - depth[..., None]) + paint(SKY_LOW, u.shape) * depth[..., None]
    white = paint(WHITE, u.shape)
    return over(sky, [(sky, body), (paint(INK, u.shape), ink), (white, lines), (white, edge)])


# ---------------------------------------------------------------- cel
def cel(seed):
    """Flat tones with hard, anti-aliased edges: white edge, ink line, a light
    and a deep body tone; the lower edge rises towards the tail, which tears
    into strands that each end at their own place."""
    noise = Noise(seed)
    u, v = grid()
    aa_v, aa_u = 1.2 / H, 1.2 / W

    top = 0.07 + 0.025 * (noise(u * 9, 1.5) - 0.5)
    bottom = 0.8 - 0.45 * u ** 1.2 + 0.08 * (noise(u * 12, 4.2) - 0.5)
    bottom = top + (bottom - top) * np.sqrt(np.clip(u / 0.18, 0, 1))  # a rounded, pointed head
    mid = top + (bottom - top) * (0.45 + 0.15 * (noise(u * 6, 8.8) - 0.5))
    edge_w = 0.06 * (1 - 0.5 * u)
    ink_w = 0.03 * (1 - 0.5 * u)

    strand = noise(v * 22 + 0.5, u * 1.5 + 7)  # stripes across the band, slow along it
    tear = step(strand - (u - 0.5) * 1.1, 0, 0.04)  # more gaps towards the tail
    ends = step(0.8 + 0.2 * noise(v * 22 + 0.5, 9.1) - u, 0, aa_u)
    shape = step(v, top, aa_v) * step(bottom, v, aa_v) * tear * ends * step(u, 0.02, aa_u)

    z_white = step(top + edge_w, v, aa_v)
    z_ink = step(v, top + edge_w, aa_v) * step(top + edge_w + ink_w, v, aa_v)
    z_light = step(v, top + edge_w + ink_w, aa_v) * step(mid, v, aa_v)
    z_deep = step(v, mid, aa_v)
    zones = ((WHITE, 1.0, z_white), (INK, 1.0, z_ink), (SKY_TOP, 0.85, z_light), (SKY_LOW, 0.65, z_deep))
    total = sum(z for _, _, z in zones) + 1e-6
    rgb = sum(paint(c, u.shape) * z[..., None] for c, _, z in zones) / total[..., None]
    alpha = shape * sum(a * z for _, a, z in zones) / total
    rgb = np.where(alpha[..., None] > 1e-4, rgb, paint(SKY_LOW, u.shape))
    return rgb, alpha


# ---------------------------------------------------------------- dust
def dust(seed):
    """A lumpy cloud along the band, thick at the head and the leading edge,
    thinning to the tail; lit on top, shaded below, with mid-tone strands."""
    rng = random.Random(seed)
    noise = Noise(seed)
    u, v = grid()

    cloud = fbm(noise, u * 12, v * 3)
    env = smooth(u / 0.15) * (1 - u) ** 0.7 * smooth(v / 0.12) * smooth((0.95 - v) / 0.5)
    density = cloud + 0.7 * env - 0.55  # lumpy everywhere, thick where the envelope is
    alpha = step(density, 0.28, 0.03) * 0.92
    lit = step(0.35 + 0.2 * (fbm(noise, u * 8 + 40, v * 2) - 0.5), v, 0.01)

    strands = np.zeros_like(u)
    for _ in range(10):
        v0, u0 = rng.uniform(0.1, 0.8), rng.uniform(0.05, 0.4)
        u1 = min(1.0, u0 + rng.uniform(0.3, 0.6))
        s = np.clip((u - u0) / (u1 - u0), 0, 1)
        taper = np.sin(np.pi * s) * ((u > u0) & (u < u1))
        strands = np.maximum(strands, step(rng.uniform(1.5, 3) / H - np.abs(v - v0 - 0.05 * s), 0, 1 / H) * taper)

    rgb = paint(DUST_LIGHT, u.shape) * lit[..., None] + paint(DUST_SHADE, u.shape) * (1 - lit[..., None])
    rgb = rgb * (1 - strands[..., None] * 0.8) + paint(DUST_MID, u.shape) * (strands[..., None] * 0.8)
    alpha = np.maximum(alpha, strands * 0.85 * smooth((1 - u) / 0.3))
    rgb = np.where(alpha[..., None] > 1e-4, rgb, paint(DUST_SHADE, u.shape))
    return rgb, alpha


# ---------------------------------------------------------------- pen styles
def aspect(u):
    """How much taller than wide a texel is on Band1/Band2 (their width
    narrows 45% towards the tail): pen strokes stretch by it to look round."""
    return 1.1 / (1 - 0.45 * u)


def pen(strokes, outline_px):
    """Draws strokes (lists of (x, y, radius) in final pixels) with round nibs,
    white over an INK outline; returns (rgb, alpha)."""
    size = (W * PEN_SS, H * PEN_SS)
    fill, edge = Image.new("L", size, 0), Image.new("L", size, 0)
    df, de = ImageDraw.Draw(fill), ImageDraw.Draw(edge)
    for stroke in strokes:
        for x, y, r in stroke:
            a = aspect(x / W)
            for d, extra in ((de, outline_px), (df, 0)):
                rx, ry = (r + extra) * PEN_SS, (r + extra) * a * PEN_SS
                d.ellipse((x * PEN_SS - rx, y * PEN_SS - ry, x * PEN_SS + rx, y * PEN_SS + ry), fill=255)
    fill = np.asarray(fill.resize((W, H), Image.LANCZOS), dtype=np.float64) / 255
    edge = np.asarray(edge.resize((W, H), Image.LANCZOS), dtype=np.float64) / 255
    shape = (H, W)
    return over(paint(INK, shape), [(paint(INK, shape), edge), (paint(WHITE, shape), fill)])


def curl_stroke(x0, y0, length, thick, curl_r, wave, phase, turns=1.1):
    """A line along the flow that grows from a point, then rolls forward and
    down into a spiral that tightens to a point."""
    pts = []
    for i in range(int(length)):
        s = i / length
        r = thick * min(1.0, s / 0.25) ** 0.7
        pts.append((x0 + i, y0 + wave * math.sin(s * math.pi * 1.3 + phase), r))
    xe, ye, _ = pts[-1]
    a = aspect(xe / W)
    cx, cy = xe, ye + curl_r * a
    total = turns * 2 * math.pi
    n = int(total * curl_r * 2)
    for i in range(n):
        th = total * i / n
        k = 1 - th / (total * 1.15)  # the spiral tightens inwards
        pts.append((cx + curl_r * k * math.sin(th), cy - curl_r * k * math.cos(th) * a,
                    thick * max(0.15, (1 - th / total) ** 0.8)))
    return pts


def curls(seed):
    rng = random.Random(seed)
    return pen([
        curl_stroke(20, 0.30 * H, 0.72 * W, 7, 38, 6, rng.uniform(0, 6)),
        curl_stroke(150, 0.55 * H, 450, 5, 24, 4, rng.uniform(0, 6)),
        curl_stroke(300, 0.78 * H, 220, 3.5, 14, 3, rng.uniform(0, 6)),
    ], outline_px=2.0)


def speed_lines(seed, count=22):
    """Tapered spindles along the flow, thicker and longer near the leading edge."""
    rng = random.Random(seed)
    strokes = []
    for _ in range(count):
        depth = rng.uniform(0.06, 0.92)
        x0 = rng.uniform(0.0, 0.4) * W
        length = rng.uniform(0.25, 0.7) * W * (1.2 - 0.5 * depth)
        thick = rng.uniform(1.5, 4.0) * (1.2 - 0.6 * depth)
        drift = rng.uniform(-6, 6)
        n = int(length)
        strokes.append([(x0 + i, depth * H + drift * i / n, thick * math.sin(math.pi * i / n) ** 0.6) for i in range(n)])
    return pen(strokes, outline_px=1.2)


# ---------------------------------------------------------------- output
TEXTURES = {
    "gust": lambda: soft(seed=7, edge_px=13, body_reach=0.92, body_alpha=0.95, streaks=9, streak_alpha=0.8),
    "streak": lambda: soft(seed=19, edge_px=9, body_reach=0.8, body_alpha=0.8, streaks=16, streak_alpha=0.95),
    "cel": lambda: cel(seed=23),
    "curl": lambda: curls(seed=5),
    "lines": lambda: speed_lines(seed=31),
    "dust": lambda: dust(seed=13),
}


def save(name, rgb, alpha):
    img = Image.fromarray(np.dstack([rgb, alpha * 255]).round().astype(np.uint8), "RGBA")
    if img.size != (W, H):
        img = img.resize((W, H), Image.LANCZOS)
    img.save(os.path.join(OUT, f"{name}.png"))
    return img


def main():
    os.makedirs(OUT, exist_ok=True)
    gap = 16
    sheet = Image.new("RGB", (W, len(TEXTURES) * (H + gap) - gap), SAND)
    for i, (name, make) in enumerate(TEXTURES.items()):
        img = save(name, *make())
        sheet.paste(img, (0, i * (H + gap)), img)
        ImageDraw.Draw(sheet).text((W - 80, i * (H + gap) + 6), name, fill=(60, 40, 20))
    sheet.save(os.path.join(OUT, "contact_sheet.png"))
    print("wrote", len(TEXTURES), "textures to", OUT)


if __name__ == "__main__":
    main()
