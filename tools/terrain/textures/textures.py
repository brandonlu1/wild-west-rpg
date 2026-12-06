"""Seamless anime-style terrain textures for the Wild West RPG (review set, nothing uploaded).

Style (user, 2026-12-05): plain anime RPG ground like Genshin's: each ground one near-flat colour
with a few very large, soft shifts; no grain, flecks, ripples, stripes or lines ("they dont need to
be so detailed", Roblox's own grounds "look too grainy"). Grass and leafy grass get plain textures
too (Roblox still grows its blades on them). Mesas, cliffs and mountains are models
(tools/terrain/cliffkit.py), so the terrain only paints ground. Old West land only.

Each texture writes <name>.png (colour) and <name>_h.png (height, for bump/normal maps later),
plus manifest.json. Everything is built on a periodic lattice so every tile is seamless.

    python textures.py <out_dir> [res]
"""
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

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


# ------------------------------------------------------------------ the set
def soft_ground(seed, stops, period=2):
    """Genshin-style ground: one near-flat colour with two or three very large, soft, low-contrast
    shifts; no grain, flecks, ripples or lines (user 2026-12-05: "they dont need to be so detailed",
    Roblox's own grounds "look too grainy")."""
    x, y = grid()
    big = warped(x, y, period, seed, 0.5, octaves=2)
    return ramp(big, stops), big


def salt(seed=12):
    """Salt flats keep a faint polygon crust so they read as salt, warm beige, never white: under
    bright anime lighting white salt reads as snow (user rule: no snow). Studio's daylight brightens
    it more than the previews did (seen 2026-12-06: #d9c8ac read as snow at player height)."""
    x, y = grid()
    f1, f2 = voronoi(x, y, 30, seed, 0.9)
    ridge = 1 - smooth(0.0, 0.012, f2 - f1)
    col, h = soft_ground(seed + 1, [(0, "#c6ad8a"), (0.5, "#ccb492"), (1, "#d2bb9a")])
    return blend(col, "#dcc8a9", 0.2 * ridge), h + 0.2 * ridge


def mud(seed=14):
    """Riverbank mud: flat brown with soft darker wet patches."""
    x, y = grid()
    col, h = soft_ground(seed, [(0, "#735c47"), (0.5, "#7a624d"), (1, "#816953")])
    wet = smooth(0.45, 0.65, fbm(x, y, 2, seed + 4, 2))
    return blend(col, "#5e4b3c", 0.35 * wet), h


PLAIN = {  # name: (seed, dark, mid, light): close tones, so each reads as one colour
    "sand": (1, "#e6be8a", "#ecc795", "#f2d1a1"),
    "hardpan": (18, "#d2a97c", "#d8b184", "#deb98d"),  # the desert road: a shade darker than the sand
    "ground": (2, "#c09166", "#c69870", "#cc9f78"),
    "earth_bank": (5, "#ad7e53", "#b4855a", "#bb8c61"),
    "dirt_road": (15, "#cfa679", "#d5ae82", "#dbb68b"),
    "footpath": (16, "#dcbf96", "#e2c69f", "#e8cda8"),
    "grass": (3, "#8e994a", "#959f50", "#9ca657"),  # plainer than Roblox's grainy stock grass
    "leafy_grass": (4, "#61803c", "#678640", "#6e8d46"),
    "sandstone_top": (6, "#e39a63", "#e8a36c", "#edac75"),
    "sandstone_side": (7, "#d58056", "#da895e", "#df9266"),
    # rock and slate: warm and dark (territory.luau's old tints), since Studio's sky light turned
    # light cool greys into snowy mountains (seen 2026-12-06 on the Sawtooth Sierra; user rule: no snow)
    "rock_top": (8, "#857a6d", "#8b8072", "#918678"),
    "rock_side": (9, "#786e62", "#7e7467", "#847a6d"),
    "slate": (10, "#5c5754", "#625d5a", "#686360"),
    "basalt": (11, "#433b43", "#493f47", "#4f444b"),
    # warm buff, not cream: the generator's limestone bands and hoodoo tops read as snow (2026-12-06)
    "limestone": (13, "#c8a87e", "#ceaf85", "#d4b68c"),
}


def plain_builder(name):
    seed, dark, mid, light = PLAIN[name]
    return lambda: soft_ground(seed, [(0, dark), (0.5, mid), (1, light)])


LABELS = {"sand": "Sand", "hardpan": "Hardpan (desert road)", "ground": "Ground", "earth_bank": "Earth bank (sides)",
          "dirt_road": "Dirt road", "footpath": "Footpath", "grass": "Grass", "leafy_grass": "Leafy grass",
          "sandstone_top": "Sandstone top", "sandstone_side": "Sandstone side", "rock_top": "Rock top", "rock_side": "Rock side",
          "slate": "Slate", "basalt": "Basalt", "limestone": "Limestone"}
PLAIN_STUDS_PER_TILE = 96  # big tiles: the soft shifts never visibly repeat

# name: (builder, label, studs per tile in game)
TEXTURES = {name: (plain_builder(name), LABELS[name], PLAIN_STUDS_PER_TILE) for name in PLAIN}
TEXTURES["salt"] = (salt, "Salt", 64)
TEXTURES["mud"] = (mud, "Mud", 64)

# terrain material -> (top texture, side texture); Roblox draws the side one on steep faces.
# DirtRoad, Footpath and Hardpan are new custom materials (Expanded Terrain). Grass and LeafyGrass
# get plain textures too; Roblox still grows its grass blades on them.
TERRAIN_SLOTS = {
    "Sand": ("sand", "sand"),
    "Hardpan": ("hardpan", "sand"),
    "Ground": ("ground", "earth_bank"),
    "DirtRoad": ("dirt_road", "earth_bank"),
    "Footpath": ("footpath", "earth_bank"),
    "Grass": ("grass", "earth_bank"),
    "LeafyGrass": ("leafy_grass", "earth_bank"),
    "Sandstone": ("sandstone_top", "sandstone_side"),
    "Rock": ("rock_top", "rock_side"),
    "Slate": ("slate", "slate"),
    "Basalt": ("basalt", "basalt"),
    "Salt": ("salt", "salt"),
    "Limestone": ("limestone", "limestone"),
    "Mud": ("mud", "mud"),
}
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
        "water": WATER,
    }
    (out / "manifest.json").write_text(json.dumps(manifest, indent=1))
    print("wrote", len(TEXTURES), "textures to", out)


if __name__ == "__main__":
    main()
