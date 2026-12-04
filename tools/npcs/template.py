"""The R6 classic clothing template: where each body face sits in the 585x559
Shirt / Pants image, and where every pixel of it lands on an R6 body.

Pure Python + numpy, so both the painter (outfits.py, normal Python) and the
Blender preview (preview.py) use the same layout.

Layout measured from Roblox's Classic-Clothing-Templates.zip (the barber game's
art/outfits/make_outfits.py, 2026-11-24). One stud is 64 px on every face.
Each face is drawn as seen from outside the body, upright, and the side faces
wrap in the order right > front > left > back, so a face's right edge meets
the next face's left edge.

R6 body (Roblox axes: x right, y up, -z ahead; studs; feet on y = 0):
  Torso 2x2x1 centred (0, 3, 0); arms and legs 1x2x1, arms at x = +-1.5,
  legs at x = +-0.5. The Shirt dresses the torso and arms, the Pants the torso
  (under the shirt) and legs.
"""
from dataclasses import dataclass

import numpy as np

CANVAS = (585, 559)
STUD_PX = 64

Rect = tuple[int, int, int, int]  # x, y, width, height in template pixels

TORSO: dict[str, Rect] = {
    "up": (231, 8, 128, 64),
    "right": (165, 74, 64, 128),
    "front": (231, 74, 128, 128),
    "left": (361, 74, 64, 128),
    "back": (427, 74, 128, 128),
    "down": (231, 204, 128, 64),
}
# The limb on the template's left is the right arm (Shirt) or right leg (Pants).
RIGHT_LIMB: dict[str, Rect] = {
    "up": (217, 289, 64, 64),
    "left": (19, 355, 64, 128),
    "back": (85, 355, 64, 128),
    "right": (151, 355, 64, 128),
    "front": (217, 355, 64, 128),
    "down": (217, 485, 64, 64),
}
LEFT_LIMB: dict[str, Rect] = {
    "up": (308, 289, 64, 64),
    "front": (308, 355, 64, 128),
    "left": (374, 355, 64, 128),
    "back": (440, 355, 64, 128),
    "right": (506, 355, 64, 128),
    "down": (308, 485, 64, 64),
}

NORMALS = {
    "front": (0, 0, -1), "back": (0, 0, 1), "right": (1, 0, 0),
    "left": (-1, 0, 0), "up": (0, 1, 0), "down": (0, -1, 0),
}


@dataclass(frozen=True)
class Part:
    name: str
    sheet: str  # "shirt" or "pants": which image dresses this part
    rects: dict[str, Rect]
    centre: tuple[float, float, float]
    size: tuple[float, float, float]


TORSO_CENTRE = (0.0, 3.0, 0.0)
PARTS = (
    Part("Torso", "shirt", TORSO, TORSO_CENTRE, (2, 2, 1)),
    Part("RightArm", "shirt", RIGHT_LIMB, (1.5, 3.0, 0.0), (1, 2, 1)),
    Part("LeftArm", "shirt", LEFT_LIMB, (-1.5, 3.0, 0.0), (1, 2, 1)),
    Part("RightLeg", "pants", RIGHT_LIMB, (0.5, 1.0, 0.0), (1, 2, 1)),
    Part("LeftLeg", "pants", LEFT_LIMB, (-0.5, 1.0, 0.0), (1, 2, 1)),
)
# The Pants also dress the torso, under the Shirt.
PANTS_TORSO = Part("Torso", "pants", TORSO, TORSO_CENTRE, (2, 2, 1))


def corners(part: Part, side: str):
    """The face's top-left, top-right and bottom-left corners (body space), as the
    template draws it: seen from outside, upright; up and down faces have the
    front edge at the bottom and top of their picture respectively."""
    cx, cy, cz = part.centre
    hx, hy, hz = (s / 2 for s in part.size)
    l, r, b, t, f, k = cx + hx, cx - hx, cy - hy, cy + hy, cz - hz, cz + hz  # l/r = the picture's left/right on the front
    table = {
        "front": ((l, t, f), (r, t, f), (l, b, f)),
        "back": ((r, t, k), (l, t, k), (r, b, k)),
        "right": ((l, t, k), (l, t, f), (l, b, k)),
        "left": ((r, t, f), (r, t, k), (r, b, f)),
        "up": ((l, t, k), (r, t, k), (l, t, f)),
        "down": ((l, b, f), (r, b, f), (l, b, k)),
    }
    return tuple(np.array(c, dtype=float) for c in table[side])


@dataclass
class Face:
    """One face of the template with the body point under each of its pixels."""
    part: str
    side: str
    rect: Rect
    x: np.ndarray  # body-space coordinates per pixel, shape (h, w)
    y: np.ndarray
    z: np.ndarray
    s: np.ndarray  # studs across the face from its picture's left edge
    t: np.ndarray  # studs down the face from its picture's top edge

    @property
    def normal(self):
        return NORMALS[self.side]

    @property
    def shape(self):
        return self.rect[3], self.rect[2]


def face(part: Part, side: str) -> Face:
    rect = part.rects[side]
    _, _, w, h = rect
    tl, tr, bl = corners(part, side)
    u = (np.arange(w) + 0.5) / w
    v = (np.arange(h) + 0.5) / h
    uu, vv = np.meshgrid(u, v)
    p = tl[None, None, :] + uu[..., None] * (tr - tl)[None, None, :] + vv[..., None] * (bl - tl)[None, None, :]
    return Face(part.name, side, rect, p[..., 0], p[..., 1], p[..., 2], uu * w / STUD_PX, vv * h / STUD_PX)


def faces(sheet: str) -> list[Face]:
    """Every face the Shirt or the Pants image paints."""
    parts = [p for p in PARTS if p.sheet == sheet]
    if sheet == "pants":
        parts.insert(0, PANTS_TORSO)
    return [face(p, side) for p in parts for side in p.rects]


def uv_quad(part: Part, side: str):
    """The face's four corners (top-left, top-right, bottom-right, bottom-left;
    body space) and their texture coordinates (0..1, v up), for the preview."""
    tl, tr, bl = corners(part, side)
    br = tr + bl - tl
    x, y, w, h = part.rects[side]
    cw, ch = CANVAS
    u0, u1 = x / cw, (x + w) / cw
    v0, v1 = 1 - y / ch, 1 - (y + h) / ch
    return (tl, tr, br, bl), ((u0, v0), (u1, v0), (u1, v1), (u0, v1))
