"""
Smoke and dust flipbooks, raymarched from a 3D noise volume (user,
2026-12-06: our smoke and dust are "SUPER cartoony"). The old puffs are flat
cel drawings: three hard tones and holes punched out. Real-ish smoke reads
from interior detail and soft self-shadowing, so each frame here is a little
volume render: a cloud of fractal noise grows fast then slows, rises a
little and is eaten away from its thin parts, lit from above with its own
shadow and a soft alpha edge.

Every sheet is GREY with alpha: the game tints it (gunsmoke grey-white, sand
for dust) through ParticleEmitter.Color. 4x4 flipbook, 256 px cells, 1024 px
sheet (Roblox's largest image), read left to right, top to bottom (Grid4x4).

Looks (STYLES):
  soft    few, broad lumps and gentle shading: painterly, the closest to
          anime without cel steps
  billow  cauliflower lumps with deep self-shadowing: the battleground and
          Red Dead look, for dust and heavy smoke
  wisp    thin, torn, more see-through: black-powder smoke drifting off

Writes tools/vfx/out/smoke/<style>.png and <style>_strip.png (the 16 frames
in a row on sand, for checking). Run from anywhere:
  python tools/vfx/smoke_flipbook.py [style ...]
"""

import math
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "out", "smoke")
GRID = 4
FRAMES = GRID * GRID
CELL = 256
N = 128  # voxels a side
LIGHT_STEPS = 14  # samples toward the light for the self-shadow
LIGHT_STEP = (-1, 2, 1)  # voxels per light sample (x, y up, z toward the viewer): light from the upper left, a little in front
SAND = (222, 196, 152)


class Noise3:
    """Smooth 3D value noise, wrapping every `size` units."""

    def __init__(self, seed, size=64):
        self.g = np.random.default_rng(seed).random((size, size, size)).astype(np.float32)
        self.n = size

    def __call__(self, x, y, z):
        n, g = self.n, self.g
        x0, y0, z0 = np.floor(x).astype(np.int32), np.floor(y).astype(np.int32), np.floor(z).astype(np.int32)
        fx, fy, fz = x - x0, y - y0, z - z0
        fx, fy, fz = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy), fz * fz * (3 - 2 * fz)
        x0, y0, z0 = x0 % n, y0 % n, z0 % n
        x1, y1, z1 = (x0 + 1) % n, (y0 + 1) % n, (z0 + 1) % n

        def lerp(a, b, t):
            return a + (b - a) * t

        c00 = lerp(g[x0, y0, z0], g[x1, y0, z0], fx)
        c10 = lerp(g[x0, y1, z0], g[x1, y1, z0], fx)
        c01 = lerp(g[x0, y0, z1], g[x1, y0, z1], fx)
        c11 = lerp(g[x0, y1, z1], g[x1, y1, z1], fx)
        return lerp(lerp(c00, c10, fy), lerp(c01, c11, fy), fz)


def rotation(seed):
    """A fixed random rotation: each octave samples the lattice at its own
    angle, so the value noise's grid lines don't line up and show."""
    q, _ = np.linalg.qr(np.random.default_rng(seed).normal(size=(3, 3)))
    return q.astype(np.float32)


TURNS = [rotation(100 + i) for i in range(8)]


def fbm(noise, x, y, z, octaves, billow):
    total, amp, norm = 0.0, 1.0, 0.0
    for i in range(octaves):
        k = 2.0 ** i
        m = TURNS[i]
        rx, ry, rz = (m[0, 0] * x + m[0, 1] * y + m[0, 2] * z, m[1, 0] * x + m[1, 1] * y + m[1, 2] * z,
                      m[2, 0] * x + m[2, 1] * y + m[2, 2] * z)
        v = noise(rx * k + i * 17.3, ry * k + i * 5.1, rz * k + i * 11.7)
        if billow:
            v = 1 - np.abs(2 * v - 1)  # cauliflower lumps
        total = total + amp * v
        norm += amp
        amp *= 0.5
    return total / norm


def ease_out(t):
    return 1 - (1 - t) ** 3


def shifted(volume, step):
    """The volume moved by an integer voxel step, with zeros shifted in."""
    out = np.zeros_like(volume)
    src, dst = [], []
    for s, size in zip(step, volume.shape):
        if s >= 0:
            src.append(slice(0, size - s))
            dst.append(slice(s, size))
        else:
            src.append(slice(-s, size))
            dst.append(slice(0, size + s))
    out[tuple(dst)] = volume[tuple(src)]
    return out


STYLES = {
    # freq: noise scale across the puff; octaves; billow lumps; amp: how much
    # the noise carves the ball; shadow: how dark the self-shadow gets;
    # ambient: light that reaches the shadowed side; erode: how far the thin
    # parts are eaten away by the end; density: how thick it looks.
    "soft": dict(freq=1.5, octaves=2, billow=False, amp=0.7, shadow=1.4, ambient=0.62, erode=0.6, density=7.0, rise=0.25, seed=3),
    "billow": dict(freq=2.1, octaves=5, billow=True, amp=1.1, shadow=2.8, ambient=0.38, erode=1.05, density=9.0, rise=0.15, seed=5),
    "wisp": dict(freq=2.8, octaves=5, billow=False, amp=1.4, shadow=1.8, ambient=0.5, erode=1.05, density=5.0, rise=0.45, seed=9),
}


def frame(style, noise, t, coords):
    """One cell: (grey, alpha) float images, CELL px square."""
    s = STYLES[style]
    x, y, z = coords
    radius = 0.3 + 0.42 * ease_out(t)  # pops out fast, then slows; lobes add up to ~0.25 more, so it stays inside its cell
    cy = s["rise"] * t
    qx, qy, qz = x / radius, (y - cy) / radius, z / radius
    r = np.sqrt(qx * qx + qy * qy + qz * qz)
    # The noise is sampled in the puff's own space, so its lumps grow with it,
    # and slides upward through it as it rolls.
    f = s["freq"]
    # Big slow lobes bend the outline (no cotton ball); the detail carves the
    # surface and the inside. Both only matter near the puff: far out, 1 - r
    # is strongly negative, so the box around it stays clear.
    lobes = fbm(noise, qx * 0.8 + 40.0, qy * 0.8 + 20.0 - t * 0.4, qz * 0.8 + 30.0, 2, False)
    detail = fbm(noise, qx * f + 7.0, qy * f + 3.0 - t * 0.9, qz * f + 11.0, s["octaves"], s["billow"])
    field = (1.0 - r) + (lobes - 0.5) * 1.2 + (detail - 0.5) * s["amp"]
    erode = s["erode"] * t ** 1.3
    density = np.clip(field - erode, 0.0, None)
    density *= min(1.0, t / 0.06 + 0.35)  # thickens over the first frame or two
    density = density.astype(np.float32)

    # Self-shadow: optical depth toward the light, summed along LIGHT_STEP.
    depth = np.zeros_like(density)
    moved = density
    for _ in range(LIGHT_STEPS):
        moved = shifted(moved, tuple(-c for c in LIGHT_STEP))
        depth += moved
    lit = s["ambient"] + (1 - s["ambient"]) * np.exp(-s["shadow"] * depth * (2.0 / N) * s["density"] * 0.5)

    # March front to back along z (the viewer looks down -z: index N-1 is nearest).
    dz = 2.0 / N
    transmit = np.ones((N, N), dtype=np.float32)
    colour = np.zeros((N, N), dtype=np.float32)
    for k in range(N - 1, -1, -1):
        a = 1.0 - np.exp(-density[:, :, k] * s["density"] * dz * 4.0)
        colour += transmit * a * lit[:, :, k]
        transmit *= 1.0 - a
    alpha = 1.0 - transmit
    grey = np.where(alpha > 1e-4, colour / np.maximum(alpha, 1e-4), lit.mean())  # clear texels keep a grey, not black
    # Volume axes are (x, y, z); an image is (row = -y, column = x).
    grey, alpha = np.flipud(grey.T), np.flipud(alpha.T)
    up = lambda a: np.asarray(Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).resize((CELL, CELL), Image.LANCZOS),
                              dtype=np.float32) / 255
    return up(grey), up(alpha)


def build(style):
    noise = Noise3(STYLES[style]["seed"])
    axis = np.linspace(-1, 1, N, dtype=np.float32)
    coords = np.meshgrid(axis, axis, axis, indexing="ij")
    sheet = np.zeros((GRID * CELL, GRID * CELL, 4), dtype=np.uint8)
    strip = Image.new("RGB", (FRAMES * CELL // 2, CELL // 2), SAND)
    for i in range(FRAMES):
        grey, alpha = frame(style, noise, i / (FRAMES - 1), coords)
        g8 = (np.clip(grey, 0, 1) * 255).astype(np.uint8)
        a8 = (np.clip(alpha, 0, 1) * 255).astype(np.uint8)
        row, col = divmod(i, GRID)
        sheet[row * CELL:(row + 1) * CELL, col * CELL:(col + 1) * CELL] = np.dstack([g8, g8, g8, a8])
        cell = Image.fromarray(np.dstack([g8, g8, g8, a8]), "RGBA").resize((CELL // 2, CELL // 2), Image.LANCZOS)
        strip.paste(cell, (i * CELL // 2, 0), cell)
        print(f"  {style} frame {i + 1}/{FRAMES}", flush=True)
    Image.fromarray(sheet, "RGBA").save(os.path.join(OUT, f"{style}.png"))
    strip.save(os.path.join(OUT, f"{style}_strip.png"))


REPO_MAIN = "C:/Users/brand/Documents/Projects/wild-west-rpg"  # the main checkout, read only: the game's current art
CEL_TONES = (0.86, 0.6, 0.98)  # body, shade, light: the cel puff's three tones as greys, tinted later like the rest


def build_before():
    """The game's current looks, for side by side previews (read from the
    main checkout and tools/vfx/out/legendary_tex, which
    draw_legendary_textures.py writes):
      cel.png         LegendFx's three-tone cel puff flipbook, as one grey sheet
      smoke_puff.png  the drawn cream puff with an ink outline (VfxArt.smokePuff)
      disc.png        RockArt's flat sand disc with its outline (a Frame, UICorner, UIStroke)"""
    layers = [np.asarray(Image.open(os.path.join(HERE, "out", "legendary_tex", f"puff_{n}.png")).convert("RGBA"), dtype=np.float32) / 255
              for n in ("body", "shade", "light")]
    grey = np.zeros(layers[0].shape[:2], dtype=np.float32)
    alpha = np.zeros_like(grey)
    for tone, layer in zip(CEL_TONES, layers):  # stacked body, shade, light, as LegendFx's ZOffsets stack them
        a = layer[:, :, 3]
        grey = grey * (1 - a) + tone * a
        alpha = alpha + a * (1 - alpha)
    g8 = (grey * 255).astype(np.uint8)
    Image.fromarray(np.dstack([g8, g8, g8, (alpha * 255).astype(np.uint8)]), "RGBA").save(os.path.join(OUT, "cel.png"))
    Image.open(os.path.join(REPO_MAIN, "art", "vfx", "smoke_puff.png")).convert("RGBA").save(os.path.join(OUT, "smoke_puff.png"))
    size, stroke = 256, 8  # RockArt's 2 px stroke on a disc about 60 px across
    disc = Image.new("RGBA", (size, size), (176, 124, 78, 0))
    from PIL import ImageDraw
    ImageDraw.Draw(disc).ellipse((stroke, stroke, size - stroke, size - stroke), fill=(238, 204, 150, 255), outline=(176, 124, 78, 255),
                                 width=stroke)
    disc.save(os.path.join(OUT, "disc.png"))
    print("wrote before: cel, smoke_puff, disc")


def main():
    os.makedirs(OUT, exist_ok=True)
    chosen = sys.argv[1:] or list(STYLES)
    for style in chosen:
        if style == "before":
            build_before()
            continue
        assert style in STYLES, f"unknown style {style!r}; styles: before, {', '.join(STYLES)}"
        build(style)
        print("wrote", style)


if __name__ == "__main__":
    main()
