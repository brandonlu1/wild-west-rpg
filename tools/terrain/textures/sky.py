"""Paints an anime-style sky backdrop for the previews: deep blue to a pale horizon, with lumpy,
flat-bottomed cumulus that are white on top and turn soft lavender toward the base. In game the
same painting would become the Sky object's six faces.

    python sky.py <out.png>
"""
import random
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

W, H = 1920, 1080
HORIZON = 0.62  # share of the frame height where the preview cameras put the horizon
SKY_STOPS = [(0.0, (47, 127, 214)), (0.38, (111, 176, 236)), (HORIZON, (214, 236, 247)), (1.0, (214, 236, 247))]
CLOUD_LIGHT, CLOUD_SHADE = np.array([255, 255, 255], np.float32), np.array([200, 205, 236], np.float32)
CLOUDS = [  # centre x, base line y (shares of the frame), width (share of the frame), puffs, opacity
    (0.16, 0.26, 0.22, 11, 1.0), (0.55, 0.16, 0.26, 13, 1.0), (0.88, 0.30, 0.18, 9, 1.0),
    (0.36, 0.44, 0.13, 8, 0.8), (0.72, 0.47, 0.11, 7, 0.7),
]
SEED = 3


def gradient():
    t = np.arange(H, dtype=np.float32) / H
    cols = np.stack([np.interp(t, [s[0] for s in SKY_STOPS], [s[1][c] for s in SKY_STOPS]) for c in range(3)], -1)
    return np.repeat(cols[:, None, :], W, axis=1)


def cloud_mask(cx, base, width, puffs, rng):
    """Puffs of mixed sizes along a mound, a few smaller ones riding on top, cut flat at the base."""
    mask = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(mask)
    w = width * W
    left = cx * W - w / 2
    for k in range(puffs):
        t = (k + rng.uniform(0.2, 0.8)) / puffs
        hump = (np.sin(np.pi * t) ** 0.6)
        r = w / puffs * rng.uniform(0.9, 1.6) * (0.7 + 1.1 * hump)
        x = left + t * w
        y = base * H - r * 0.55 - hump * w * 0.05
        d.ellipse([x - r, y - r, x + r, y + r], fill=255)
        if rng.random() < 0.45:  # a small puff riding on this one
            r2 = r * rng.uniform(0.45, 0.7)
            x2, y2 = x + rng.uniform(-0.4, 0.4) * r, y - r * 0.75
            d.ellipse([x2 - r2, y2 - r2, x2 + r2, y2 + r2], fill=255)
    d.rectangle([0, int(base * H), W, H], fill=0)
    return mask


def smoothstep(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def main():
    rng = random.Random(SEED)
    sky = gradient()
    rows = np.arange(H, dtype=np.float32)[:, None]
    for cx, base, width, puffs, opacity in CLOUDS:
        mask = np.asarray(cloud_mask(cx, base, width, puffs, rng).filter(ImageFilter.GaussianBlur(1.6)), np.float32) / 255
        filled = np.where(mask.max(axis=1) > 0.5)[0]
        top, bottom = filled.min(), base * H
        up = np.clip((bottom - rows) / max(1.0, bottom - top), 0, 1)  # 0 at the base, 1 at the crown
        light = smoothstep(0.08, 0.55, up)[..., None]
        colour = CLOUD_SHADE * (1 - light) + CLOUD_LIGHT * light
        alpha = (mask * opacity)[..., None]
        sky = sky * (1 - alpha) + colour * alpha
    Image.fromarray(np.clip(sky, 0, 255).astype(np.uint8)).save(sys.argv[1])
    print("wrote", sys.argv[1])


if __name__ == "__main__":
    main()
