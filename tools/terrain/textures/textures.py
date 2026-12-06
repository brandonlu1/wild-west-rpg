"""Hand-painted, seamless terrain textures for the Wild West RPG (review set, nothing uploaded).

Style: the rock pack's look (soft painted gradients, light lips, dark painted cracks, no photo
noise), Old West land only. Each texture writes <name>.png (colour) and <name>_h.png (height,
for bump/normal maps later). Everything is built on a periodic lattice so every tile is seamless.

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
    """F1, F2 and cell id with wrap-around distance (periodic)."""
    rng = np.random.default_rng(seed)
    side = int(np.ceil(np.sqrt(count)))
    pts = [((i + 0.5 + jitter * (rng.random() - 0.5)) / side, (j + 0.5 + jitter * (rng.random() - 0.5)) / side)
           for j in range(side) for i in range(side)]
    f1 = np.full(x.shape, 9.0, np.float32)
    f2 = np.full(x.shape, 9.0, np.float32)
    ids = np.zeros(x.shape, np.int32)
    for k, (cx, cy) in enumerate(pts):
        dx = (x - cx + 0.5) % 1.0 - 0.5
        dy = (y - cy + 0.5) % 1.0 - 0.5
        d = np.sqrt(dx * dx + dy * dy)
        closer = d < f1
        f2 = np.where(closer, f1, np.minimum(f2, d))
        ids = np.where(closer, k, ids)
        f1 = np.where(closer, d, f1)
    return f1, f2, ids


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


# ------------------------------------------------------------------ drawn details (wrapped)
def stamp_layer(draw_fn, supersample=2):
    """Draws onto an RGBA layer 9 times offset by the tile, so strokes wrap seamlessly."""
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
            d.ellipse([cx - rr, cy - ry + rr * 0.18, cx + rr, cy + ry + rr * 0.18], fill=(0, 0, 0, 60))  # contact shadow
            d.ellipse([cx - rr, cy - ry, cx + rr, cy + ry], fill=rgba(dark))
            d.ellipse([cx - rr * 0.92, cy - ry * 0.95, cx + rr * 0.8, cy + ry * 0.55], fill=rgba(mid))
            d.ellipse([cx - rr * 0.6, cy - ry * 0.75, cx + rr * 0.15, cy - ry * 0.05], fill=rgba(light))
    return stamp_layer(draw)


def grass_blades(seed, clumps, per_clump, length, colours, spread=0.035):
    rng = np.random.default_rng(seed)
    blades = []
    for _ in range(clumps):
        cx, cy = rng.random(), rng.random()
        for _ in range(per_clump):
            ang = -np.pi / 2 + (rng.random() - 0.5) * 1.5
            blade_len = length * (0.55 + 0.6 * rng.random())
            bx, by = cx + (rng.random() - 0.5) * spread, cy + (rng.random() - 0.5) * spread * 0.6
            blades.append((bx, by, ang, blade_len, colours[rng.integers(len(colours))]))
    blades.sort(key=lambda b: b[1])  # back to front

    def draw(d, ox, oy, size):
        for bx, by, ang, blade_len, col in blades:
            x0, y0 = bx * size + ox, by * size + oy
            x1, y1 = x0 + np.cos(ang) * blade_len * size, y0 + np.sin(ang) * blade_len * size
            w = max(2, int(size * 0.006))
            nx, ny = -np.sin(ang) * w, np.cos(ang) * w
            d.polygon([(x0 - nx, y0 - ny), (x0 + nx, y0 + ny), (x1, y1)], fill=rgba(col))
    return stamp_layer(draw)


# ------------------------------------------------------------------ the set
def sand(seed=1):
    x, y = grid()
    patch = warped(x, y, 3, seed, 0.6)
    ripple_phase = (y * 9 + 0.9 * (fbm(x, y, 3, seed + 5, 2) - 0.5) * 3) % 1.0
    ripple = smooth(0.0, 0.18, ripple_phase) * (1 - smooth(0.18, 0.55, ripple_phase))
    v = painterly(0.55 * patch + 0.45 * fbm(x, y, 6, seed + 9, 2))
    col = ramp(v, [(0, "#d6b47c"), (0.5, "#e7cc96"), (1, "#f2dfb2")])
    col = blend(col, "#f8ebc6", 0.35 * ripple * smooth(0.35, 0.7, patch))
    col = over(col, pebbles(seed + 7, 12, 0.003, 0.008, "#f3e7cb", "#d9bf92", "#c2a77e"))  # soft, so they never read as holes
    return col, 0.5 * patch + 0.25 * ripple


def ground(seed=2):
    x, y = grid()
    patch = warped(x, y, 4, seed, 0.8)
    v = painterly(0.6 * patch + 0.4 * fbm(x, y, 8, seed + 3, 2), 4, 0.5)
    col = ramp(v, [(0, "#8f6a45"), (0.45, "#b48a5c"), (1, "#cfa677")])
    f1, f2, _ = wobbly_voronoi(x, y, 9, seed + 4, 0.14)
    crack = (1 - smooth(0.0, 0.005, f2 - f1)) * smooth(0.5, 0.65, fbm(x, y, 4, seed + 8, 2))
    col = blend(col, "#6e4f33", 0.5 * crack)
    col = over(col, pebbles(seed + 5, 34, 0.005, 0.016, "#d8c4a2", "#a38866", "#6f5a44"))
    return col, 0.5 * patch - 0.4 * crack


def grass(seed=3, palette=("#7d8040", "#a8a456", "#d0c977"), blades=("#8f9447", "#b3ad5c", "#d6cf7a", "#c2b765"), soil="#b49766"):
    x, y = grid()
    patch = warped(x, y, 3, seed, 0.7)
    v = painterly(0.6 * patch + 0.4 * fbm(x, y, 7, seed + 2, 2))
    col = ramp(v, [(0, palette[0]), (0.55, palette[1]), (1, palette[2])])
    bare = smooth(0.62, 0.72, fbm(x, y, 4, seed + 11, 3))
    col = blend(col, soil, 0.65 * bare)
    col = over(col, grass_blades(seed + 4, 55, 16, 0.05, list(blades)))
    return col, 0.4 * patch


def leafy_grass(seed=4):
    # leans teal to sit with the approved pines
    return grass(seed, ("#3f6b3f", "#5f8f4a", "#93b867"), ("#4f8050", "#6c9a52", "#9cbd68", "#4f8a64"), "#8c9a5a")


def earth_bank(seed=5):
    """Side texture under grass and dirt: soft soil layers with a few embedded stones."""
    x, y = grid()
    layer = (y * 5 + 0.25 * (fbm(x, y, 3, seed, 2) - 0.5)) % 1.0
    bands = painterly(0.5 + 0.5 * np.sin(layer * 2 * np.pi), 3, 0.6)
    v = 0.5 * bands + 0.5 * fbm(x, y, 5, seed + 3, 2)
    col = ramp(v, [(0, "#73533a"), (0.5, "#9c7550"), (1, "#bb926a")])
    col = over(col, pebbles(seed + 9, 22, 0.006, 0.02, "#c9b8a0", "#9a8a78", "#5f5348", squash=0.6))
    return col, 0.6 * bands


def wobbly_voronoi(x, y, count, seed, wobble):
    """Voronoi on warped coordinates so cell walls wander like real cracks instead of paving."""
    wx = fbm(x, y, 4, seed + 501, 3) - 0.5
    wy = fbm(x, y, 4, seed + 502, 3) - 0.5
    return voronoi((x + wobble * wx) % 1.0, (y + wobble * wy) % 1.0, count, seed)


def cracked_plates(seed, count, palette, crack, lip, patch_period=3, crack_w=0.007, wobble=0.1, keep=0.65,
                   tone_weight=0.35):
    """Rock plates; keep is the share of cell walls drawn as cracks (the rest fade), so no full grid shows."""
    x, y = grid()
    f1, f2, ids = wobbly_voronoi(x, y, count, seed, wobble)
    cell_tone = np.random.default_rng(seed + 1).random(ids.max() + 1)[ids]
    patch = warped(x, y, patch_period, seed + 2, 0.5)
    v = painterly((0.8 - tone_weight) * patch + tone_weight * cell_tone + 0.2 * smooth(0.0, 0.12, f2 - f1), 4, 0.5)
    col = ramp(v, palette)
    edge = f2 - f1
    visible = smooth(1 - keep - 0.06, 1 - keep + 0.06, fbm(x, y, 5, seed + 3, 2))
    line = (1 - smooth(0.0, crack_w, edge)) * visible
    lip_mask = (1 - smooth(crack_w, crack_w * 2.6, edge)) * (1 - line) * visible
    col = blend(col, lip, 0.55 * lip_mask)
    col = blend(col, crack, 0.9 * line)
    return col, 0.6 * smooth(0.0, 0.05, edge) + 0.2 * patch - 0.5 * line


def sandstone_top(seed=6):
    col, h = cracked_plates(seed, 7, [(0, "#b45f36"), (0.5, "#cf7a45"), (1, "#e59c62")], "#6d321e", "#f0b47a",
                            wobble=0.12, keep=0.7, tone_weight=0.2)
    x, y = grid()
    sand_in = smooth(0.66, 0.78, fbm(x, y, 5, seed + 21, 2))
    return blend(col, "#e5be86", 0.7 * sand_in), h


def strata(seed, palette, bands_per_tile=7, crack_count=9):
    """Side texture: horizontal ledges (light lip on top, shade below) with vertical joints."""
    x, y = grid()
    rng = np.random.default_rng(seed)
    widths = rng.random(bands_per_tile) + 0.45
    edges = np.concatenate([[0], np.cumsum(widths / widths.sum())])
    yy = (y + 0.018 * (fbm(x, y, 4, seed + 3, 2) - 0.5)) % 1.0
    idx = np.clip(np.searchsorted(edges, yy, side="right") - 1, 0, bands_per_tile - 1)
    t_in = (yy - edges[idx]) / (edges[idx + 1] - edges[idx])
    tones = np.array([hexc(palette[i % len(palette)]) for i in rng.permutation(bands_per_tile)])
    col = tones[idx] * (0.92 + 0.12 * fbm(x, y, 6, seed + 5, 2))[..., None]
    col = col * (1 - 0.22 * smooth(0.55, 1.0, t_in))[..., None]  # each ledge darkens to its underside
    col = blend(col, "#fbe0b4", 0.45 * (1 - smooth(0.0, 0.08, t_in)))  # light lip on its top
    joints = np.zeros_like(x)
    for k in range(crack_count):
        # a joint runs down through two to four ledges, so the face never reads as brickwork
        jx = rng.random()
        first, span = rng.integers(bands_per_tile), rng.integers(3, 7)
        in_span = ((idx - first) % bands_per_tile) < span
        wobble = 0.04 * (fbm(x, y, 6, seed + 40 + k, 2) - 0.5) + 0.06 * (rng.random() - 0.5) * y  # long, slightly slanted
        dx = np.abs(((x - jx + wobble) + 0.5) % 1.0 - 0.5)
        joints = np.maximum(joints, (1 - smooth(0.0015, 0.0045, dx)) * in_span)
    col = blend(col, "#5e2a18", 0.8 * joints)
    return col, 1 - 0.7 * t_in - 0.3 * joints


def sandstone_side(seed=7):
    return strata(seed, ["#a94f30", "#c4643a", "#d9884f", "#e8b07a", "#b8583a", "#efc79a", "#c97046"], crack_count=3)


def rock_top(seed=8):
    # warm, sun-baked granite: cool pale greys read as snow at a distance (user rule: no snow)
    return cracked_plates(seed, 6, [(0, "#7f7a72"), (0.5, "#9c968c"), (1, "#bab3a7")], "#4b4640", "#d0c9bc", 3, 0.006,
                          wobble=0.14, keep=0.6, tone_weight=0.1)


def rock_side(seed=9):
    """Granite faces: tall blocks split by joints, light lips along the edges."""
    x, y = grid()
    f1, f2, ids = voronoi(x, (y * 0.45) % 1.0, 10, seed)
    cell_tone = np.random.default_rng(seed + 1).random(ids.max() + 1)[ids]
    v = painterly(0.5 * cell_tone + 0.5 * warped(x, y, 3, seed + 2, 0.4), 4, 0.5)
    col = ramp(v, [(0, "#78736b"), (0.5, "#958f85"), (1, "#b5aea2")])
    line = 1 - smooth(0.0, 0.008, f2 - f1)
    col = blend(col, "#cbc4b7", 0.45 * (1 - smooth(0.008, 0.02, f2 - f1)) * (1 - line))
    col = blend(col, "#48433d", 0.9 * line)
    return col, 0.6 * smooth(0.0, 0.05, f2 - f1) - 0.5 * line


def slate(seed=10):
    x, y = grid()
    layer = ((y + 0.35 * x) * 6 + 0.3 * (fbm(x, y, 3, seed, 2) - 0.5)) % 1.0  # tilted cleavage
    v = painterly(0.5 * (1 - layer) + 0.5 * fbm(x, y, 5, seed + 2, 2), 4, 0.55)
    col = ramp(v, [(0, "#45474f"), (0.5, "#646771"), (1, "#8d909a")])
    col = blend(col, "#a9acb5", 0.5 * (1 - smooth(0.0, 0.06, layer)))
    col = blend(col, "#2f3036", 0.6 * smooth(0.9, 1.0, layer))
    return col, 1 - layer


def basalt(seed=11):
    col, h = cracked_plates(seed, 20, [(0, "#2a2427"), (0.5, "#3a3236"), (1, "#574b4e")], "#141113", "#6a5c5e", 3, 0.006,
                            wobble=0.04, keep=0.95)  # columnar joints stay near-complete, as on real basalt
    x, y = grid()
    rust = smooth(0.62, 0.8, warped(x, y, 3, seed + 9, 0.6))
    col = blend(col, "#6b3f30", 0.45 * rust)
    col = over(col, pebbles(seed + 3, 40, 0.002, 0.005, "#2b2427", "#1c1719", "#100d0e", squash=0.9))  # vesicles
    return col, h


def salt(seed=12):
    x, y = grid()
    f1, f2, _ = voronoi(x, y, 30, seed, 0.9)
    edge = f2 - f1
    ridge = 1 - smooth(0.0, 0.012, edge)
    shade = 1 - smooth(0.012, 0.03, edge)
    patch = warped(x, y, 3, seed + 2, 0.5)
    col = ramp(painterly(patch, 3, 0.4), [(0, "#ddd6c8"), (0.5, "#ece6d8"), (1, "#f6f2e8")])
    col = blend(col, "#cfd6dc", 0.45 * shade * (1 - ridge))
    col = blend(col, "#ffffff", 0.85 * ridge)
    return col, 0.8 * ridge + 0.2 * patch


def limestone(seed=13):
    x, y = grid()
    layer = (y * 4 + 0.2 * (fbm(x, y, 3, seed, 2) - 0.5)) % 1.0
    v = painterly(0.4 * (1 - layer) + 0.6 * warped(x, y, 3, seed + 2, 0.5), 4, 0.5)
    col = ramp(v, [(0, "#c4a878"), (0.5, "#e2c99c"), (1, "#f2e2c2")])
    col = over(col, pebbles(seed + 6, 30, 0.003, 0.008, "#b79d74", "#a88f68", "#8d7656", squash=0.9))  # pitting
    return col, 1 - 0.5 * layer


def mud(seed=14):
    x, y = grid()
    patch = warped(x, y, 3, seed, 0.7)
    col = ramp(painterly(patch, 4, 0.5), [(0, "#4e3d2e"), (0.55, "#6e5640"), (1, "#866b51")])
    wet = smooth(0.4, 0.55, fbm(x, y, 3, seed + 4, 3))
    col = blend(col, "#3f3226", 0.5 * wet)
    col = blend(col, "#a58a6c", 0.35 * smooth(0.75, 0.9, fbm(x, y, 9, seed + 7, 2)) * wet)  # sheen
    f1, f2, _ = voronoi(x, y, 14, seed + 5)
    dry_crack = (1 - smooth(0.0, 0.006, f2 - f1)) * (1 - wet)
    col = blend(col, "#2e241b", 0.85 * dry_crack)
    return col, 0.4 * patch - 0.5 * dry_crack


# name: (builder, label, studs per tile in game)
TEXTURES = {
    "sand": (sand, "Sand", 32),
    "ground": (ground, "Ground", 24),
    "grass": (grass, "Grass", 24),
    "leafy_grass": (leafy_grass, "Leafy grass", 24),
    "earth_bank": (earth_bank, "Earth bank (sides)", 24),
    "sandstone_top": (sandstone_top, "Sandstone top", 40),
    "sandstone_side": (sandstone_side, "Sandstone side", 48),
    "rock_top": (rock_top, "Rock top", 32),
    "rock_side": (rock_side, "Rock side", 40),
    "slate": (slate, "Slate", 32),
    "basalt": (basalt, "Basalt", 32),
    "salt": (salt, "Salt", 40),
    "limestone": (limestone, "Limestone", 32),
    "mud": (mud, "Mud", 24),
}


# Roblox terrain material -> (top texture, side texture); Roblox draws the side one on steep faces
TERRAIN_SLOTS = {
    "Sand": ("sand", "sand"),
    "Ground": ("ground", "earth_bank"),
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
        print("wrote", name)
    manifest = {
        "textures": {name: {"label": label, "studsPerTile": spt} for name, (_, label, spt) in TEXTURES.items()},
        "slots": {material: {"top": top, "side": side} for material, (top, side) in TERRAIN_SLOTS.items()},
        "water": WATER,
    }
    (out / "manifest.json").write_text(json.dumps(manifest, indent=1))


if __name__ == "__main__":
    main()
