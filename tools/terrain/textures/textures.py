"""Seamless anime-style terrain textures for the Wild West RPG (review set, nothing uploaded).

Style (user, 2026-12-05): anime RPG ground like Genshin's: near-flat colour with a few big,
low-contrast shifts and rare soft flecks; no stripes, crack networks or edge bands ("something
more subtle"). Sand and the Hardpan desert road keep the look the user liked. Grass is not here:
grassland keeps Roblox's own grass. Mesas and mountains become models (landforms.py), so the
terrain only paints ground. Old West land only.

Each texture writes <name>.png (colour) and <name>_h.png (height, for bump/normal maps later),
plus manifest.json. Everything is built on a periodic lattice so every tile is seamless.

    python textures.py <out_dir> [res]
"""
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

RES = int(sys.argv[2]) if len(sys.argv) > 2 else 512


def hexc(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float32)


# ------------------------------------------------------------------ periodic noise
def grid():
    u = (np.arange(RES, dtype=np.float32) + 0.5) / RES
    return np.meshgrid(u, u)  # x, y in [0, 1)


def value_noise(x, y, period, seed):
    """Smooth value noise, periodic over the unit tile; x, y are arrays in tile units."""
    g = np.random.default_rng(seed).random((period, period)).astype(np.float32)
    px, py = x * period, y * period
    x0, y0 = np.floor(px).astype(int), np.floor(py).astype(int)
    fx, fy = px - x0, py - y0
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    x0, y0 = x0 % period, y0 % period
    x1, y1 = (x0 + 1) % period, (y0 + 1) % period
    top = g[y0, x0] * (1 - fx) + g[y0, x1] * fx
    bottom = g[y1, x0] * (1 - fx) + g[y1, x1] * fx
    return top * (1 - fy) + bottom * fy


def fbm(x, y, period, seed, octaves=3, gain=0.5):
    total, amp, norm = 0.0, 1.0, 0.0
    for o in range(octaves):
        total = total + amp * value_noise(x, y, period * 2 ** o, seed + 31 * o)
        norm += amp
        amp *= gain
    return total / norm


def warped(x, y, period, seed, strength, octaves=3):
    wx = fbm(x, y, max(2, period // 2), seed + 101, 2) - 0.5
    wy = fbm(x, y, max(2, period // 2), seed + 202, 2) - 0.5
    return fbm(x + strength * wx, y + strength * wy, period, seed, octaves)


def painterly(v, steps=4, mix=0.45):
    """Soft posterise: blends a few flat tones into the smooth field, like brush passes."""
    v = np.clip(v, 0, 1)
    return (1 - mix) * v + mix * np.round(v * steps) / steps


def voronoi(x, y, count, seed, jitter=1.0):
    """F1, F2 with wrap-around distance (periodic)."""
    rng = np.random.default_rng(seed)
    side = int(np.ceil(np.sqrt(count)))
    pts = [((i + 0.5 + jitter * (rng.random() - 0.5)) / side, (j + 0.5 + jitter * (rng.random() - 0.5)) / side)
           for j in range(side) for i in range(side)]
    f1 = np.full(x.shape, 9.0, np.float32)
    f2 = np.full(x.shape, 9.0, np.float32)
    for cx, cy in pts:
        dx = (x - cx + 0.5) % 1.0 - 0.5
        dy = (y - cy + 0.5) % 1.0 - 0.5
        d = np.sqrt(dx * dx + dy * dy)
        closer = d < f1
        f2 = np.where(closer, f1, np.minimum(f2, d))
        f1 = np.where(closer, d, f1)
    return f1, f2


def wobbly_voronoi(x, y, count, seed, wobble):
    """Voronoi on warped coordinates so cell walls wander like real crazing instead of paving."""
    wx = fbm(x, y, 4, seed + 501, 3) - 0.5
    wy = fbm(x, y, 4, seed + 502, 3) - 0.5
    return voronoi((x + wobble * wx) % 1.0, (y + wobble * wy) % 1.0, count, seed)


def ramp(v, stops):
    """Colour ramp: stops = [(t, '#hex'), ...] ascending."""
    v = np.clip(v, 0, 1)
    ts = np.array([s[0] for s in stops], np.float32)
    cs = np.stack([hexc(s[1]) for s in stops])
    out = np.empty(v.shape + (3,), np.float32)
    for ch in range(3):
        out[..., ch] = np.interp(v, ts, cs[:, ch])
    return out


def blend(base, colour, mask):
    return base * (1 - mask[..., None]) + hexc(colour) * mask[..., None]


def smooth(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# ------------------------------------------------------------------ soft flecks (wrapped)
def stamp_layer(draw_fn, supersample=2):
    """Draws onto an RGBA layer 9 times offset by the tile, so shapes wrap seamlessly."""
    size = RES * supersample
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for ox in (-size, 0, size):
        for oy in (-size, 0, size):
            draw_fn(d, ox, oy, size)
    return np.asarray(layer.resize((RES, RES), Image.LANCZOS)).astype(np.float32) / 255


def over(base, layer):
    a = layer[..., 3:4]
    return base * (1 - a) + layer[..., :3] * 255 * a


def rgba(colour, alpha=255):
    return tuple(int(c) for c in hexc(colour)) + (alpha,)


def pebbles(seed, count, rmin, rmax, light, mid, dark, squash=0.75):
    rng = np.random.default_rng(seed)
    specs = [(rng.random(), rng.random(), rmin + (rmax - rmin) * rng.random() ** 2) for _ in range(count)]

    def draw(d, ox, oy, size):
        for px, py, r in specs:
            cx, cy, rr = px * size + ox, py * size + oy, r * size
            ry = rr * squash
            d.ellipse([cx - rr, cy - ry + rr * 0.18, cx + rr, cy + ry + rr * 0.18], fill=(0, 0, 0, 40))  # contact shade
            d.ellipse([cx - rr, cy - ry, cx + rr, cy + ry], fill=rgba(dark))
            d.ellipse([cx - rr * 0.92, cy - ry * 0.95, cx + rr * 0.8, cy + ry * 0.55], fill=rgba(mid))
            d.ellipse([cx - rr * 0.6, cy - ry * 0.75, cx + rr * 0.15, cy - ry * 0.05], fill=rgba(light))
    return stamp_layer(draw)


# ------------------------------------------------------------------ the set
def soft_ground(seed, stops, flecks=None, period=2, detail=0.15):
    """Anime ground: one near-flat colour with two or three big, low-contrast shifts and a few
    soft flecks. flecks = (count, light, mid, dark), or None."""
    x, y = grid()
    big = warped(x, y, period, seed, 0.6)
    fine = fbm(x, y, 6, seed + 1, 2)
    col = ramp(painterly((1 - detail) * big + detail * fine, 3, 0.35), stops)
    if flecks:
        count, light, mid, dark = flecks
        col = over(col, pebbles(seed + 2, count, 0.003, 0.007, light, mid, dark))
    return col, 0.6 * big + 0.2 * fine


def sand(seed=1):
    """Kept as the user liked it: soft wind ripples, few pebbles."""
    x, y = grid()
    patch = warped(x, y, 3, seed, 0.6)
    ripple_phase = (y * 9 + 0.9 * (fbm(x, y, 3, seed + 5, 2) - 0.5) * 3) % 1.0
    ripple = smooth(0.0, 0.18, ripple_phase) * (1 - smooth(0.18, 0.55, ripple_phase))
    v = painterly(0.55 * patch + 0.45 * fbm(x, y, 6, seed + 9, 2))
    col = ramp(v, [(0, "#e0b47f"), (0.5, "#eec896"), (1, "#f8e0b6")])
    col = blend(col, "#fff0cf", 0.4 * ripple * smooth(0.35, 0.7, patch))
    col = over(col, pebbles(seed + 7, 8, 0.003, 0.008, "#f6ead0", "#dcc095", "#c4a582"))  # soft, so they never read as holes
    return col, 0.5 * patch + 0.25 * ripple


def hardpan(seed=18):
    """Kept as the user liked it: the desert road bed, sand packed a shade darker, faint crazing."""
    x, y = grid()
    patch = warped(x, y, 3, seed, 0.6)
    col = ramp(painterly(patch, 4, 0.45), [(0, "#c99f74"), (0.5, "#d9b285"), (1, "#e7c79c")])
    f1, f2 = wobbly_voronoi(x, y, 12, seed + 3, 0.12)
    craze = (1 - smooth(0.0, 0.005, f2 - f1)) * smooth(0.45, 0.6, fbm(x, y, 4, seed + 4, 2))
    col = blend(col, "#a5806a", 0.35 * craze)
    col = over(col, pebbles(seed + 6, 10, 0.003, 0.008, "#f3e3c6", "#c9a882", "#8a7266"))
    return col, 0.4 * patch - 0.3 * craze


def salt(seed=12):
    """Salt flats keep their polygon crust, but faint: a hint, not a tile grid. Warm cream, never
    white: under bright anime lighting white salt reads as snow (user rule: no snow)."""
    x, y = grid()
    f1, f2 = voronoi(x, y, 30, seed, 0.9)
    ridge = 1 - smooth(0.0, 0.012, f2 - f1)
    col, h = soft_ground(seed + 1, [(0, "#cdb99a"), (0.5, "#d7c5a8"), (1, "#e0d0b5")])
    return blend(col, "#ebdfca", 0.35 * ridge), h + 0.3 * ridge


def mud(seed=14):
    """Riverbank mud: flat brown with soft darker wet patches."""
    x, y = grid()
    col, h = soft_ground(seed, [(0, "#6f5844"), (0.5, "#7c6450"), (1, "#88705a")])
    wet = smooth(0.45, 0.6, fbm(x, y, 3, seed + 4, 3))
    return blend(col, "#58463a", 0.45 * wet), h


SOFT = {  # name: (seed, colour stops dark/mid/light, flecks)
    "ground": (2, ("#b98a62", "#c99b70", "#d6ab7e"), (10, "#ecd6b6", "#c9a57f", "#a07f66")),
    "earth_bank": (5, ("#a8794f", "#b98a5e", "#c79a6c"), None),
    "dirt_road": (15, ("#c9a074", "#d6b083", "#e2c195"), (8, "#f1e3c8", "#cfb08a", "#9c8370")),
    "footpath": (16, ("#d6b98f", "#e2c7a0", "#ecd5b1"), (5, "#f6ecd8", "#d7bf9a", "#a89480")),
    "sandstone_top": (6, ("#e0955f", "#eaa66e", "#f2b980"), None),
    "sandstone_side": (7, ("#d27c52", "#de8c5f", "#e89d6d"), None),
    "rock_top": (8, ("#a29a8d", "#b0a798", "#bdb4a4"), None),
    "rock_side": (9, ("#968e82", "#a39a8c", "#b0a797"), None),
    "slate": (10, ("#7f7f8c", "#8c8c99", "#9a99a5"), None),
    "basalt": (11, ("#3f3840", "#4b4048", "#5a4a4c"), None),
    "limestone": (13, ("#e3cfa8", "#ebd9b6", "#f2e4c6"), None),
}


def soft_builder(name):
    seed, (dark, mid, light), flecks = SOFT[name]
    return lambda: soft_ground(seed, [(0, dark), (0.5, mid), (1, light)], flecks)


# name: (builder, label, studs per tile in game); big tiles, so the soft shifts never visibly repeat
TEXTURES = {
    "sand": (sand, "Sand", 32),
    "hardpan": (hardpan, "Hardpan (desert road)", 28),
    "ground": (soft_builder("ground"), "Ground", 48),
    "earth_bank": (soft_builder("earth_bank"), "Earth bank (sides)", 48),
    "dirt_road": (soft_builder("dirt_road"), "Dirt road", 32),
    "footpath": (soft_builder("footpath"), "Footpath", 28),
    "sandstone_top": (soft_builder("sandstone_top"), "Sandstone top", 64),
    "sandstone_side": (soft_builder("sandstone_side"), "Sandstone side", 64),
    "rock_top": (soft_builder("rock_top"), "Rock top", 56),
    "rock_side": (soft_builder("rock_side"), "Rock side", 56),
    "slate": (soft_builder("slate"), "Slate", 56),
    "basalt": (soft_builder("basalt"), "Basalt", 48),
    "salt": (salt, "Salt", 48),
    "limestone": (soft_builder("limestone"), "Limestone", 56),
    "mud": (mud, "Mud", 40),
}

# terrain material -> (top texture, side texture); Roblox draws the side one on steep faces.
# DirtRoad, Footpath and Hardpan are new custom materials (Expanded Terrain).
TERRAIN_SLOTS = {
    "Sand": ("sand", "sand"),
    "Hardpan": ("hardpan", "sand"),
    "Ground": ("ground", "earth_bank"),
    "DirtRoad": ("dirt_road", "earth_bank"),
    "Footpath": ("footpath", "earth_bank"),
    "Sandstone": ("sandstone_top", "sandstone_side"),
    "Rock": ("rock_top", "rock_side"),
    "Slate": ("slate", "slate"),
    "Basalt": ("basalt", "basalt"),
    "Salt": ("salt", "salt"),
    "Limestone": ("limestone", "limestone"),
    "Mud": ("mud", "mud"),
}
# grassland keeps Roblox's own textures; previews draw these flat colours (the live material colours) as stand-ins
STOCK_STANDINS = {"Grass": "#969e50", "LeafyGrass": "#6a863e"}
WATER = {"colour": "#3f8794", "transparency": 0.35, "current": "#40747c"}  # proposed vs live Terrain.WaterColor


def soften_seamless(img):
    """PIL filters clamp at the border; filter a 3x3 tiling and keep the middle so the tile stays seamless."""
    w, h = img.size
    tiled = Image.new(img.mode, (w * 3, h * 3))
    for i in range(3):
        for j in range(3):
            tiled.paste(img, (i * w, j * h))
    return tiled.filter(ImageFilter.SMOOTH).crop((w, h, 2 * w, 2 * h))


def main():
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    for name, (build, _, _) in TEXTURES.items():
        col, h = build()
        soften_seamless(Image.fromarray(np.clip(col, 0, 255).astype(np.uint8))).save(out / f"{name}.png")
        h = (h - h.min()) / max(1e-6, h.max() - h.min())
        Image.fromarray((h * 255).astype(np.uint8)).save(out / f"{name}_h.png")
    manifest = {
        "textures": {name: {"label": label, "studsPerTile": spt} for name, (_, label, spt) in TEXTURES.items()},
        "slots": {material: {"top": top, "side": side} for material, (top, side) in TERRAIN_SLOTS.items()},
        "stockStandins": STOCK_STANDINS,
        "water": WATER,
    }
    (out / "manifest.json").write_text(json.dumps(manifest, indent=1))
    print("wrote", len(TEXTURES), "textures to", out)


if __name__ == "__main__":
    main()
