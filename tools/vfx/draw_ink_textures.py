"""
Ink Brand's sumi-e textures (2026-12-02, the anime-styles set: user wanted
"different anime styles but the same underlying stuff"). Drawn WHITE on
transparent like every Legendary layer, so the game tints them (ink black,
or any other ink). A dry brush is simulated: dozens of bristles, each with
its own ink, running dry along the stroke, so the tail breaks into streaks.

Run (from the repo root):  python tools/vfx/draw_ink_textures.py [out folder]
(needs pillow and numpy). Default out: tools/vfx/out/ink_tex.

  enso.png    1020 px, a 3x3 sheet of 340 px cells, read left to right, top
              to bottom. Cells 0-5: the circle painted one stroke further
              each (a wet tip where the brush is); 6: closed, with the
              flick off the end; 7: the ink erupting (spikes out of the
              ring, splats); 8: broken apart. The circle's radius is 130 px
              of a 340 px cell (InkBrandArt sizes the ground panel from
              that: ENSO_RADIUS_SHARE).
  splat.png   512 px: an ink splat where a shot hits the dirt.
  stroke.png  1024 x 128: one dry-brush stroke lying on its side, the dry
              tail at the left and the wet head at the right. A Beam runs its
              texture left to right from Attachment0 to Attachment1, so the
              head lands at Attachment1 (StyleKit.Ink.flick).
  review.png  all of them in black on rice paper, to look at.

Shapes come from seeded random plans: a re-run gives the same pictures.
Never red, never droplet-shaped blood: ink is black and the stamp (in game)
is a flat red square.
"""

import math
import os
import random
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "tools", "vfx", "out", "ink_tex")
os.makedirs(OUT, exist_ok=True)

SS = 2  # supersampling
CELL = 340
RADIUS = 130  # the circle's radius in a cell
START = math.radians(200)  # where the brush goes down (0 = +x, counter-clockwise, y up)
SWEEP = math.radians(338)  # how far round it goes
STROKES = 6


def bristles(n, rng):
    return [(-1 + 2 * (j + 0.5) / n, rng.uniform(0.75, 1.35), rng.uniform(0.0, 1.0)) for j in range(n)]


def brush(draw, path, width, rng_seed, upto=1.0, tip=True, dry=1.0, n=56):
    """Paint `path` (a list of (x, y) samples, in supersampled pixels) up to
    the fraction `upto` with a dry brush whose half width at s (0..1) is
    width(s). Each bristle runs out of ink at its own pace."""
    rng = random.Random(rng_seed)
    brs = bristles(n, rng)
    last = max(2, int(len(path) * upto))
    # the press where the brush goes down: round, never cut flat
    x, y = path[0]
    r = width(0.0) * 0.92
    draw.ellipse([x - r, y - r, x + r, y + r], fill=255)
    for offset, ink, phase in brs:
        prev = None
        for i in range(1, last):
            s = i / (len(path) - 1)
            x0, y0 = path[i - 1]
            x1, y1 = path[i]
            dx, dy = x1 - x0, y1 - y0
            length = math.hypot(dx, dy) or 1.0
            nx, ny = -dy / length, dx / length
            w = width(s)
            wobble = 0.08 * math.sin(s * 23.0 + phase * 6.28)
            px = x1 + nx * w * (offset + wobble)
            py = y1 + ny * w * (offset + wobble)
            # the ink left on this bristle: edges dry first, everything dries along the stroke
            left = ink - dry * s * (1.0 + 0.9 * abs(offset) ** 1.5) + 0.25 * math.sin(s * 40.0 * (0.5 + phase) + phase * 9)
            on = left > 0.12
            if on and prev is not None:
                draw.line([prev, (px, py)], fill=255, width=max(1, int(w * 2.4 / n * SS * 1.6)))
            prev = (px, py) if on else None
    if tip and upto < 1.0:
        x, y = path[last - 1]
        r = width(upto) * 1.05
        draw.ellipse([x - r, y - r, x + r, y + r], fill=255)


def circle_path(cx, cy, r, sweep, samples=700, flick=False):
    pts = []
    for i in range(samples):
        t = i / (samples - 1)
        a = START - sweep * t  # clockwise on screen (y down)
        rr = r * (1.0 + 0.025 * math.sin(t * 7.0))
        if flick and t > 0.93:
            rr += r * 0.9 * (t - 0.93) ** 1.6 * 8
        pts.append((cx + rr * math.cos(a), cy - rr * math.sin(a)))
    return pts


def enso_width(s):
    # a heavy press, a long body, thinning to the lift
    press = 1.0 + 0.6 * math.exp(-((s - 0.02) / 0.04) ** 2)
    return SS * 17.0 * press * (1.0 - 0.6 * s ** 1.4)


def soften(mask):
    return mask.filter(ImageFilter.GaussianBlur(0.6 * SS))


def white(mask):
    alpha = np.array(mask, dtype=np.uint8)
    rgba = np.zeros((alpha.shape[0], alpha.shape[1], 4), dtype=np.uint8)
    rgba[..., :3] = 255
    rgba[..., 3] = alpha
    return Image.fromarray(rgba, "RGBA")


def splat_into(draw, cx, cy, size, rng):
    """A lumpy ink blob with flung specks and short tails, round (cx, cy)."""
    lobes = rng.randint(7, 11)
    pts = []
    for i in range(90):
        a = 2 * math.pi * i / 90
        r = size * (0.7 + 0.1 * math.sin(a * lobes + rng.random()) + 0.07 * math.sin(a * 3 + 1.3))
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    draw.polygon(pts, fill=255)
    for _ in range(rng.randint(10, 16)):
        a = rng.uniform(0, 2 * math.pi)
        d = size * rng.uniform(0.85, 1.7)
        r = size * rng.uniform(0.03, 0.11)
        x, y = cx + d * math.cos(a), cy + d * math.sin(a)
        draw.ellipse([x - r, y - r, x + r * 1.6, y + r], fill=255)
    for _ in range(rng.randint(2, 3)):
        a = rng.uniform(0, 2 * math.pi)
        d0, d1 = size * 0.6, size * rng.uniform(1.05, 1.3)
        w0 = size * 0.09
        ux, uy = math.cos(a), math.sin(a)
        vx, vy = -uy, ux
        draw.polygon([(cx + ux * d0 + vx * w0, cy + uy * d0 + vy * w0), (cx + ux * d1, cy + uy * d1),
                      (cx + ux * d0 - vx * w0, cy + uy * d0 - vy * w0)], fill=255)


def enso():
    big = CELL * SS
    sheet = Image.new("L", (big * 3, big * 3), 0)
    for index in range(9):
        cell = Image.new("L", (big, big), 0)
        d = ImageDraw.Draw(cell)
        c = big / 2
        flick = index >= 6
        path = circle_path(c, c, RADIUS * SS, SWEEP + (math.radians(10) if flick else 0), flick=flick)
        upto = min(1.0, (index + 1) / STROKES) if index < 6 else 1.0
        brush(d, path, enso_width, 11, upto=upto, tip=index < 5)
        rng = random.Random(100 + index)
        if index == 7 or index == 8:
            # erupting: tapered spikes out of the ring and splats inside it
            for k in range(14):
                a = 2 * math.pi * k / 14 + rng.uniform(-0.12, 0.12)
                r0 = RADIUS * SS * rng.uniform(0.9, 1.0)
                r1 = r0 + SS * rng.uniform(30, 44)
                w = SS * rng.uniform(5, 9)
                ux, uy = math.cos(a), math.sin(a)
                vx, vy = -uy, ux
                d.polygon([(c + ux * r0 + vx * w, c + uy * r0 + vy * w), (c + ux * r1, c + uy * r1),
                           (c + ux * r0 - vx * w, c + uy * r0 - vy * w)], fill=255)
            for _ in range(5):
                a = rng.uniform(0, 2 * math.pi)
                dd = RADIUS * SS * rng.uniform(0.0, 0.6)
                splat_into(d, c + dd * math.cos(a), c + dd * math.sin(a), SS * rng.uniform(12, 22), rng)
        cell = soften(cell)
        if index == 8:
            # broken apart: holes eat in, the outer specks go
            arr = np.array(cell, dtype=np.float32)
            yy, xx = np.mgrid[0:big, 0:big]
            noise = np.zeros_like(arr)
            nrng = np.random.default_rng(7)
            for scale in (9, 23, 51):
                small = Image.fromarray((nrng.random((big // scale + 2, big // scale + 2)) * 255).astype(np.uint8))
                noise += np.array(small.resize((big, big), Image.BICUBIC), dtype=np.float32) / 255.0
            noise /= 3.0
            arr[noise > 0.55] = 0
            cell = Image.fromarray(arr.astype(np.uint8)).filter(ImageFilter.GaussianBlur(0.8 * SS))
        # keep clear of the cell edge (mip bleed): fade nothing, cut hard
        arr = np.array(cell)
        m = 6 * SS
        arr[:m, :] = 0
        arr[-m:, :] = 0
        arr[:, :m] = 0
        arr[:, -m:] = 0
        sheet.paste(Image.fromarray(arr), ((index % 3) * big, (index // 3) * big))
    out = white(sheet.resize((CELL * 3, CELL * 3), Image.LANCZOS))
    out.save(os.path.join(OUT, "enso.png"))
    return out


def splat():
    big = 512 * SS
    img = Image.new("L", (big, big), 0)
    d = ImageDraw.Draw(img)
    splat_into(d, big / 2, big / 2, big * 0.27, random.Random(5))
    img = soften(img).resize((512, 512), Image.LANCZOS)
    out = white(img)
    out.save(os.path.join(OUT, "splat.png"))
    return out


def stroke():
    w, h = 128 * SS, 1024 * SS
    img = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(img)
    path = [(w / 2 + 6 * SS * math.sin(i / 120.0), 64 * SS + (h - 100 * SS) * i / 599) for i in range(600)]

    def width(s):
        return SS * 34.0 * (1.0 + 0.4 * math.exp(-((s - 0.03) / 0.05) ** 2)) * (1.0 - 0.75 * s ** 1.2)

    brush(d, path, width, 21, dry=1.25)
    img = soften(img).resize((128, 1024), Image.LANCZOS)
    out = white(img).rotate(-90, expand=True)  # head (top) to the right
    out.save(os.path.join(OUT, "stroke.png"))
    return out


def review(images):
    paper = (238, 228, 206, 255)
    width = sum(i.width for i in images) + 20 * (len(images) + 1)
    height = max(i.height for i in images) + 40
    sheet = Image.new("RGBA", (width, height), paper)
    x = 20
    for img in images:
        ink = Image.new("RGBA", img.size, (18, 16, 20, 255))
        ink.putalpha(img.getchannel("A"))
        sheet.alpha_composite(ink, (x, 20))
        x += img.width + 20
    sheet.save(os.path.join(OUT, "review.png"))


if __name__ == "__main__":
    e = enso()
    s = splat()
    t = stroke()
    review([e, s, t])
    print("wrote", OUT)
