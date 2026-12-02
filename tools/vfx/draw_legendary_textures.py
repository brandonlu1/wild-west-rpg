"""
The 2026-12-01 Legendaries' drawn textures (skills vfx-draw-layered-textures
and vfx-anime-look). Every effect is drawn as separate WHITE layers, so the
game tints each (one drawing, any colour), and every animated one is a 4x4
flipbook (Roblox ParticleEmitter, FlipbookLayout Grid4x4). Shapes come from
seeded random plans, so a re-run gives the same pictures and a new seed a
variant.

Run (from the repo root):  python tools/vfx/draw_legendary_textures.py [out folder]
(needs pillow and numpy). Default out: tools/vfx/out/legendary_tex.

  puff_body/puff_shade/puff_light.png  4x4 (256 cells): a cloud of steam or
        dust. body is the whole lumpy shape; shade is its dark side (lit from
        the upper left), light its bright side, so three tints give a flat,
        three-tone cel cloud. It pops in at full size, billows, then holes eat
        in and it breaks apart like a cloud.
  burst_body/burst_core.png  4x4: a hit burst, asymmetric spikes splitting
        into shards; core is the hot middle, gone halfway.
  ring.png  4x4: a torn shock ring, widening and thinning until it breaks.
  streak.png  64x512: a slash streak for Trails, thick head at the top, long
        thin tail, torn along the flow.
  card_*.png  256x358: Dead Man's Hand's cards, coloured (not tinted): the
        black aces and eights, the nine of diamonds hole card, and the back.
  domain_ring.png  1024: a ring of suit marks for the domain's ground (white).

Art rules: flat colours, light that cuts off instead of fading, everything
moving, no dark outlines on effects, never a red droplet shape.
"""

import math
import os
import random
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "tools", "vfx", "out", "legendary_tex")
os.makedirs(OUT, exist_ok=True)
SKILL = os.path.expanduser("~/.claude/skills/vfx-draw-layered-textures/scripts")

CELL, GRID, PAD = 256, 4, 8
SS = 2  # draw at twice the size, then shrink: clean edges


def blank(size=CELL):
    return Image.new("L", (size * SS, size * SS), 0)


def finish(mask, size=CELL, margin=6):
    """Shrink, then clear a border so nothing comes within `margin` px of the
    cell edge (a square shows in game otherwise)."""
    img = mask.resize((size, size), Image.LANCZOS)
    a = np.array(img)
    a[:margin, :] = 0
    a[-margin:, :] = 0
    a[:, :margin] = 0
    a[:, -margin:] = 0
    return a


def white(alpha):
    h, w = alpha.shape
    rgba = np.zeros((h, w, 4), np.uint8)
    rgba[..., :3] = 255
    rgba[..., 3] = alpha
    return Image.fromarray(rgba, "RGBA")


def pack(frames, name):
    """16 alpha frames -> one 4x4 sheet with PAD between the cells."""
    step = CELL + PAD
    sheet = Image.new("RGBA", (GRID * step, GRID * step), (255, 255, 255, 0))
    for i, a in enumerate(frames):
        x, y = (i % GRID) * step + PAD // 2, (i // GRID) * step + PAD // 2
        sheet.paste(white(a), (x, y))
    # Roblox reads a Grid4x4 sheet as four equal columns: keep it square and
    # let the padding sit inside each quarter.
    sheet = sheet.resize((GRID * CELL, GRID * CELL), Image.LANCZOS)
    path = os.path.join(OUT, name)
    sheet.save(path)
    print("wrote", path)
    return path


def blob(draw, cx, cy, r, lobes, rng, phase=0.0, k=SS):
    """A lumpy round outline: radius wobbling with `lobes` bumps (seeded)."""
    pts = []
    amps = [rng.uniform(0.06, 0.16) for _ in range(lobes)]
    offs = [rng.uniform(0, 2 * math.pi) for _ in range(lobes)]
    for i in range(96):
        t = 2 * math.pi * i / 96
        w = 1.0
        for j in range(lobes):
            w += amps[j] * math.sin((j + 2) * t + offs[j] + phase)
        pts.append((k * (cx + r * w * math.cos(t)), k * (cy + r * w * math.sin(t))))
    draw.polygon(pts, fill=255)


# --- puff ---------------------------------------------------------------------

def puff():
    rng = random.Random(11)
    # the cloud: a few overlapping lumps round the middle
    lumps = [(rng.uniform(-30, 30), rng.uniform(-22, 22), rng.uniform(42, 60), rng.randint(3, 5), rng.random()) for _ in range(6)]
    holes = [(rng.uniform(-60, 60), rng.uniform(-60, 60), rng.uniform(10, 24), rng.randint(2, 4)) for _ in range(9)]
    body, shade, light = [], [], []
    for f in range(16):
        u = f / 15
        grow = min(1.0, 0.82 + 0.6 * u) if f > 0 else 0.82  # pops in big, keeps billowing out
        drift = -10 * u  # rises a little
        m = blank()
        d = ImageDraw.Draw(m)
        for (x, y, r, lobes, ph) in lumps:
            blob(d, 128 + x * grow, 128 + y * grow + drift, r * grow * 0.95, lobes, random.Random(int(ph * 1000)), phase=u * 2.2)
        a = np.array(m)
        # holes eat in from halfway, growing until it breaks apart
        eat = max(0.0, (u - 0.45) / 0.55)
        if eat > 0:
            cut = blank()
            cd = ImageDraw.Draw(cut)
            for (x, y, r, lobes) in holes:
                blob(cd, 128 + x * grow, 128 + y * grow + drift, r * (0.4 + 2.6 * eat), lobes, random.Random(int(x * 7 + y)), phase=u * 3)
            a = np.minimum(a, 255 - np.array(cut))
        # the shade: the body shifted toward the light (up-left) and taken
        # away from itself leaves the lower-right side, a hard crescent
        sh = np.roll(np.roll(a, -18 * SS, axis=0), -14 * SS, axis=1)
        shade_a = np.where((a > 0) & (sh == 0), 255, 0).astype(np.uint8)
        lt = np.roll(np.roll(a, 16 * SS, axis=0), 12 * SS, axis=1)
        light_a = np.where((a > 0) & (lt == 0), 255, 0).astype(np.uint8)
        body.append(finish(Image.fromarray(a)))
        shade.append(finish(Image.fromarray(shade_a)))
        light.append(finish(Image.fromarray(light_a)))
    return [pack(body, "puff_body.png"), pack(shade, "puff_shade.png"), pack(light, "puff_light.png")]


# --- burst --------------------------------------------------------------------

def burst():
    rng = random.Random(23)
    spikes = []
    for i in range(9):
        a = 2 * math.pi * i / 9 + rng.uniform(-0.25, 0.25)
        spikes.append((a, rng.uniform(0.6, 1.0), rng.uniform(0.18, 0.32)))
    body, core = [], []
    for f in range(16):
        u = f / 15
        m = blank()
        d = ImageDraw.Draw(m)
        reach = 112 * (0.75 + 0.25 * min(1, u * 3))  # full size at once, a little more
        split = max(0.0, (u - 0.3) / 0.7)  # the spikes break away from the middle
        for (a, length, width) in spikes:
            r1 = reach * length
            r0 = 20 + split * r1 * 0.8  # the inner end moving out: shards
            thin = max(0.05, 1 - split * 0.9)
            w = width * thin
            tip = (128 + r1 * math.cos(a), 128 + r1 * math.sin(a))
            l = (128 + r0 * math.cos(a - w), 128 + r0 * math.sin(a - w))
            rr = (128 + r0 * math.cos(a + w * 0.6), 128 + r0 * math.sin(a + w * 0.6))  # lopsided
            back = (128 + max(0, r0 - 14) * math.cos(a), 128 + max(0, r0 - 14) * math.sin(a))
            if r1 - r0 > 6:
                d.polygon([(p[0] * SS, p[1] * SS) for p in (back, l, tip, rr)], fill=255)
        if split < 0.35:
            blob(d, 128, 128, 34 * (1 - split * 2), 4, random.Random(f), phase=f)
        body.append(finish(m))
        c = blank()
        if u < 0.5:
            blob(ImageDraw.Draw(c), 128, 128, 30 * (1 - u * 1.6) + 4, 3, random.Random(f + 50), phase=f * 0.7)
        core.append(finish(c))
    return [pack(body, "burst_body.png"), pack(core, "burst_core.png")]


# --- ring ---------------------------------------------------------------------

def ring():
    rng = random.Random(37)
    tears = [(rng.uniform(0, 2 * math.pi), rng.uniform(0.15, 0.4)) for _ in range(5)]
    frames = []
    for f in range(16):
        u = f / 15
        m = blank()
        d = ImageDraw.Draw(m)
        r = 40 + 76 * (1 - (1 - u) ** 2)
        thick = 22 * (1 - u) + 2
        gap = u * 1.6  # tears widen
        for i in range(180):
            t0 = 2 * math.pi * i / 180
            t1 = 2 * math.pi * (i + 1) / 180
            torn = any(abs(((t0 - a + math.pi) % (2 * math.pi)) - math.pi) < w * gap for a, w in tears)
            if torn:
                continue
            wob = thick * (0.7 + 0.3 * math.sin(5 * t0 + f))
            pts = [(128 + (r - wob / 2) * math.cos(t0), 128 + (r - wob / 2) * math.sin(t0)),
                   (128 + (r + wob / 2) * math.cos(t0), 128 + (r + wob / 2) * math.sin(t0)),
                   (128 + (r + wob / 2) * math.cos(t1), 128 + (r + wob / 2) * math.sin(t1)),
                   (128 + (r - wob / 2) * math.cos(t1), 128 + (r - wob / 2) * math.sin(t1))]
            d.polygon([(x * SS, y * SS) for x, y in pts], fill=255)
        frames.append(finish(m))
    return [pack(frames, "ring.png")]


# --- streak -------------------------------------------------------------------

def streak():
    """64 wide, 512 long: head at the top (y 0), tail at the bottom; torn
    edges running along its length, a few rips inside."""
    w, h = 64, 512
    img = Image.new("L", (w * SS, h * SS), 0)
    d = ImageDraw.Draw(img)
    rng = random.Random(5)
    left, right = [], []
    for i in range(65):
        v = i / 64
        half = 26 * (1 - v) ** 1.6 + 0.6  # thick head, thin tail
        wob = rng.uniform(-3, 3) * (1 - v)
        y = 8 + v * (h - 20)
        left.append(((w / 2 - half + wob) * SS, y * SS))
        right.append(((w / 2 + half + wob * 0.5) * SS, y * SS))
    d.polygon(left + right[::-1], fill=255)
    for _ in range(6):
        y = rng.uniform(80, 380)
        half = 26 * (1 - y / h) ** 1.6
        x = w / 2 + rng.uniform(-half * 0.4, half * 0.4)
        d.polygon([(x * SS, y * SS), ((x + 1.5) * SS, (y + 30) * SS), ((x - 1.5) * SS, (y + 30) * SS)], fill=0)
    a = np.array(img.resize((w, h), Image.LANCZOS))
    a[:4, :] = 0
    a[-4:, :] = 0
    a[:, :3] = 0
    a[:, -3:] = 0
    path = os.path.join(OUT, "streak.png")
    white(a).save(path)
    print("wrote", path)
    return [path]


# --- cards --------------------------------------------------------------------

PAPER = (246, 236, 212)
INK = (34, 32, 44)
RED = (196, 46, 40)
GOLD = (236, 186, 70)
BACK = (24, 92, 86)


def suit(d, kind, cx, cy, s, colour):
    """A suit mark of height ~2s centred at (cx, cy)."""
    if kind == "diamond":
        d.polygon([(cx, cy - s), (cx + s * 0.72, cy), (cx, cy + s), (cx - s * 0.72, cy)], fill=colour)
    elif kind == "spade":
        r = s * 0.5
        d.ellipse([cx - s * 0.95, cy - r * 0.2, cx - s * 0.95 + 2 * r, cy - r * 0.2 + 2 * r], fill=colour)
        d.ellipse([cx + s * 0.95 - 2 * r, cy - r * 0.2, cx + s * 0.95, cy - r * 0.2 + 2 * r], fill=colour)
        d.polygon([(cx, cy - s), (cx + s * 0.95, cy + r * 0.6), (cx, cy + r * 0.9), (cx - s * 0.95, cy + r * 0.6)], fill=colour)
        d.polygon([(cx, cy + r * 0.4), (cx + s * 0.4, cy + s), (cx - s * 0.4, cy + s)], fill=colour)
    elif kind == "club":
        r = s * 0.44
        for ox, oy in ((0, -s * 0.5), (-s * 0.5, s * 0.08), (s * 0.5, s * 0.08)):
            d.ellipse([cx + ox - r, cy + oy - r, cx + ox + r, cy + oy + r], fill=colour)
        d.ellipse([cx - r * 0.6, cy - r * 0.6, cx + r * 0.6, cy + r * 0.6], fill=colour)
        d.polygon([(cx, cy), (cx + s * 0.38, cy + s), (cx - s * 0.38, cy + s)], fill=colour)


def card(rank, kind, name):
    W, H = 256, 358
    k = 2
    img = Image.new("RGBA", (W * k, H * k), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([6 * k, 6 * k, (W - 6) * k, (H - 6) * k], radius=22 * k, fill=PAPER)
    d.rounded_rectangle([16 * k, 16 * k, (W - 16) * k, (H - 16) * k], radius=14 * k, outline=GOLD, width=3 * k)
    colour = RED if kind in ("diamond", "heart") else INK
    font = ImageFont.truetype("C:/Windows/Fonts/ROCKEB.TTF", 54 * k)
    for flip in (False, True):
        layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
        ld = ImageDraw.Draw(layer)
        ld.text((30 * k, 22 * k), rank, font=font, fill=colour)
        suit(ld, kind, 48 * k, 104 * k, 17 * k, colour)
        if flip:
            layer = layer.rotate(180)
        img.alpha_composite(layer)
    # the middle: one big mark for an ace, the pips for the rest
    if rank == "A":
        suit(d, kind, W / 2 * k, H / 2 * k, 62 * k, colour)
    else:
        n = int(rank)
        rows = {8: [(0.33, 0.2), (0.67, 0.2), (0.5, 0.35), (0.33, 0.5), (0.67, 0.5), (0.5, 0.65), (0.33, 0.8), (0.67, 0.8)],
                9: [(0.33, 0.2), (0.67, 0.2), (0.33, 0.4), (0.67, 0.4), (0.5, 0.5), (0.33, 0.6), (0.67, 0.6), (0.33, 0.8), (0.67, 0.8)]}[n]
        for px, py in rows:
            suit(d, kind, (128 + (px - 0.5) * 200) * k, (40 + py * 278) * k, 20 * k, colour)
    img = img.resize((W, H), Image.LANCZOS)
    path = os.path.join(OUT, f"card_{name}.png")
    img.save(path)
    print("wrote", path)
    return path


def card_back():
    W, H = 256, 358
    k = 2
    img = Image.new("RGBA", (W * k, H * k), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([6 * k, 6 * k, (W - 6) * k, (H - 6) * k], radius=22 * k, fill=BACK)
    d.rounded_rectangle([16 * k, 16 * k, (W - 16) * k, (H - 16) * k], radius=14 * k, outline=GOLD, width=5 * k)
    # a diamond lattice in a lighter teal, and a gold six-point star in the middle
    for i in range(-8, 16):
        x0 = i * 34 * k
        d.line([(x0, 20 * k), (x0 + 340 * k, 360 * k)], fill=(44, 132, 120), width=3 * k)
        d.line([(x0 + 340 * k, 20 * k), (x0, 360 * k)], fill=(44, 132, 120), width=3 * k)
    d.rounded_rectangle([6 * k, 6 * k, (W - 6) * k, (H - 6) * k], radius=22 * k, outline=BACK, width=10 * k)
    d.rounded_rectangle([16 * k, 16 * k, (W - 16) * k, (H - 16) * k], radius=14 * k, outline=GOLD, width=5 * k)
    cx, cy = W / 2 * k, H / 2 * k
    pts = []
    for i in range(12):
        r = (60 if i % 2 == 0 else 30) * k
        a = math.pi * i / 6 - math.pi / 2
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    d.polygon(pts, fill=GOLD)
    d.ellipse([cx - 16 * k, cy - 16 * k, cx + 16 * k, cy + 16 * k], fill=(255, 240, 190))
    # trim the lattice to the card's rounded shape
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([6 * k, 6 * k, (W - 6) * k, (H - 6) * k], radius=22 * k, fill=255)
    img.putalpha(Image.fromarray(np.minimum(np.array(img.getchannel("A")), np.array(mask))))
    img = img.resize((W, H), Image.LANCZOS)
    path = os.path.join(OUT, "card_back.png")
    img.save(path)
    print("wrote", path)
    return path


# --- the domain ring ------------------------------------------------------------

def domain_ring():
    S = 1024
    k = 2
    img = Image.new("L", (S * k, S * k), 0)
    d = ImageDraw.Draw(img)
    c = S * k / 2
    # two thin rings with a band of suit marks between them, and a broken
    # inner ring of dashes (white: the game tints it gold)
    for r, w in ((486, 10), (404, 6)):
        d.ellipse([c - r * k, c - r * k, c + r * k, c + r * k], outline=255, width=w * k)
    kinds = ["spade", "heart", "club", "diamond"]
    for i in range(24):
        a = 2 * math.pi * i / 24
        x, y = c + 446 * k * math.cos(a), c + 446 * k * math.sin(a)
        mark = Image.new("L", (90 * k, 90 * k), 0)
        md = ImageDraw.Draw(mark)
        kind = kinds[i % 4]
        if kind == "heart":
            s = 28 * k
            r = s * 0.55
            md.ellipse([45 * k - s, 45 * k - s * 0.6, 45 * k - s + 2 * r, 45 * k - s * 0.6 + 2 * r], fill=255)
            md.ellipse([45 * k + s - 2 * r, 45 * k - s * 0.6, 45 * k + s, 45 * k - s * 0.6 + 2 * r], fill=255)
            md.polygon([(45 * k - s, 45 * k - s * 0.05), (45 * k + s, 45 * k - s * 0.05), (45 * k, 45 * k + s)], fill=255)
        else:
            suit(md, kind, 45 * k, 45 * k, 28 * k, 255)
        mark = mark.rotate(-math.degrees(a) - 90, resample=Image.BICUBIC)
        img.paste(255, (int(x - 45 * k), int(y - 45 * k)), mark)
    for i in range(48):
        if i % 2:
            continue
        a0 = 2 * math.pi * i / 48
        a1 = 2 * math.pi * (i + 1) / 48
        d.arc([c - 380 * k, c - 380 * k, c + 380 * k, c + 380 * k], math.degrees(a0), math.degrees(a1), fill=255, width=8 * k)
    a = np.array(img.resize((S, S), Image.LANCZOS))
    path = os.path.join(OUT, "domain_ring.png")
    white(a).save(path)
    print("wrote", path)
    return [path]


if __name__ == "__main__":
    made = []
    made += puff()
    made += burst()
    made += ring()
    made += streak()
    for rank, kind, name in (("A", "spade", "ace_spades"), ("A", "club", "ace_clubs"), ("8", "spade", "eight_spades"),
                             ("8", "club", "eight_clubs"), ("9", "diamond", "nine_diamonds")):
        made.append(card(rank, kind, name))
    made.append(card_back())
    made += domain_ring()
    # contact sheet of everything, for review
    thumbs = [Image.open(p).convert("RGBA") for p in made]
    tile = 300
    sheet = Image.new("RGBA", (tile * 5, tile * ((len(thumbs) + 4) // 5)), (70, 90, 110, 255))
    for i, t in enumerate(thumbs):
        t.thumbnail((tile - 10, tile - 10))
        sheet.alpha_composite(t, ((i % 5) * tile + 5, (i // 5) * tile + 5))
    sheet.save(os.path.join(OUT, "review.png"))
    print("wrote review.png")
