"""Town NPC outfits drawn as Roblox classic clothing for R6 bodies (user,
2026-12-04: NPCs are R6 and the town is full of them, so the costume is drawn
on and only a few shared 3D pieces go on top).

Every garment is described on the body, not on the picture: a mask over body
points (studs, Roblox axes, feet on y = 0; see template.py) and a fabric. The
template maps each pixel to its body point, so a belt, a yoke seam or an
apron edge runs on round the body without lining faces up by hand.

Style: the game's painted look at classic-clothing size (64 px a stud). Flat
fabric with gentle per-face light, darker outlines, stitching, a few folds and
wear; bold enough to read from across the street, no logos or text.

    python tools/npcs/outfits.py      writes art/npcs/outfits/<outfit>_shirt.png and
                                      _pants.png (585x559, real alpha) for every OUTFITS entry

Transparent pixels show the body's own colour (Roblox BodyColors), which the
NPC sets to its skin: hands, rolled-up forearms and open collars are left
clear on purpose. On the torso the Shirt is drawn over the Pants, so a shirt
stops at WAIST and the Pants draw the belt below it.

Needs Pillow and numpy (normal Python; Blender's Python has no Pillow).
"""
import zlib
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Optional

import numpy as np
from PIL import Image

import template as T

HERE = Path(__file__).resolve().parent
OUT = HERE.parent.parent / "art" / "npcs" / "outfits"

RGB = tuple[int, int, int]
Fabric = Callable[[T.Face, np.random.Generator], np.ndarray]
MaskFn = Callable[[T.Face], Optional[np.ndarray]]

PX = 1 / T.STUD_PX  # one template pixel, in studs
WAIST = 2.3  # the Shirt stops here on the torso; the Pants' belt runs below
BELT = (2.14, 2.3)
HAND = 2.2  # sleeves stop here: the bottom of an R6 arm is its hand
GRAIN = 0.03

# Roblox lights the boxes as well, so the painted light stays gentle.
FACE_LIGHT = {"front": 1.0, "back": 0.95, "right": 0.94, "left": 0.94, "up": 1.04, "down": 0.84}
# Faces that sit against another part and stay in its shadow.
TUCKED = {("Torso", "right"), ("Torso", "left"), ("RightArm", "left"), ("LeftArm", "right"),
          ("RightLeg", "left"), ("LeftLeg", "right")}
TUCKED_LIGHT = 0.88
TOP_LIGHT = 0.05  # how much brighter a side face is per stud higher up

TORSO_AROUND = {"right": 0.0, "front": 1.0, "left": 3.0, "back": 4.0}
LIMB_AROUND = {"right": 0.0, "front": 1.0, "left": 2.0, "back": 3.0}
ARMS = ("RightArm", "LeftArm")
LEGS = ("RightLeg", "LeftLeg")
SIDES = ("front", "back", "left", "right")


def col(c: RGB) -> np.ndarray:
    return np.array(c, dtype=float) / 255


# ---------------------------------------------------------------- canvas
class Canvas:
    """One sheet (Shirt or Pants) being painted, in straight-alpha RGBA floats."""

    def __init__(self, sheet: str, seed: int):
        self.faces = T.faces(sheet)
        self.rgba = np.zeros((T.CANVAS[1], T.CANVAS[0], 4))
        self.rng = np.random.default_rng(seed)

    def view(self, f: T.Face) -> np.ndarray:
        x, y, w, h = f.rect
        return self.rgba[y:y + h, x:x + w]

    def over(self, f: T.Face, rgb: np.ndarray, alpha: np.ndarray):
        v = self.view(f)
        a = alpha[..., None]
        out = a + v[..., 3:] * (1 - a)
        v[..., :3] = (rgb * a + v[..., :3] * v[..., 3:] * (1 - a)) / np.where(out > 0, out, 1)
        v[..., 3:] = out

    def multiply(self, f: T.Face, k: np.ndarray):
        """Darken (k < 1) or lighten (k > 1) what is already painted."""
        v = self.view(f)
        v[..., :3] *= k[..., None]

    def shade(self):
        """The painted light: per face, darker where tucked against a neighbour,
        a little brighter toward the top of each side face."""
        for f in self.faces:
            k = FACE_LIGHT[f.side] * (TUCKED_LIGHT if (f.part, f.side) in TUCKED else 1.0)
            centre = T.TORSO_CENTRE[1] if f.part in ("Torso",) + ARMS else 1.0
            grad = 1 + TOP_LIGHT * (f.y - centre) if f.side in SIDES else np.ones(f.shape)
            self.multiply(f, k * grad)

    def bleed(self):
        """Copy each face's edge pixels one pixel out into the template's 2 px
        gutters, so texture filtering at a block's edge picks up the garment
        instead of the gap (which would show as a light seam)."""
        inside = np.zeros(self.rgba.shape[:2], bool)
        for f in self.faces:
            x, y, w, h = f.rect
            inside[y:y + h, x:x + w] = True
        src = self.rgba.copy()
        for f in self.faces:
            x, y, w, h = f.rect
            padded = np.pad(src[y:y + h, x:x + w], ((1, 1), (1, 1), (0, 0)), mode="edge")
            region = self.rgba[y - 1:y + h + 1, x - 1:x + w + 1]
            free = ~inside[y - 1:y + h + 1, x - 1:x + w + 1]
            region[free] = padded[free]

    def save(self, path: Path):
        px = np.clip(self.rgba * 255 + 0.5, 0, 255).astype(np.uint8)
        Image.fromarray(px, "RGBA").save(path)


# ---------------------------------------------------------------- masks and marks
def erode(m: np.ndarray, n: int = 1) -> np.ndarray:
    """Shrink a mask by n pixels. Face borders count as inside, since a garment
    runs on to the next face."""
    for _ in range(n):
        p = np.pad(m, 1, mode="edge")
        m = m & p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:]
    return m


def edge(m: np.ndarray) -> np.ndarray:
    return m & ~erode(m)


def ring(m: np.ndarray, inset: int) -> np.ndarray:
    return erode(m, inset) & ~erode(m, inset + 1)


def dashes(f: T.Face, on: int = 3, off: int = 2) -> np.ndarray:
    h, w = f.shape
    i, j = np.meshgrid(np.arange(w), np.arange(h))
    return (i + j) % (on + off) < on


def around(f: T.Face) -> np.ndarray:
    """Studs round the part (continuous across its side faces), for patterns."""
    table = TORSO_AROUND if f.part == "Torso" else LIMB_AROUND
    return table[f.side] + f.s if f.side in table else f.x


def height(f: T.Face) -> np.ndarray:
    """The pattern's other direction: up the body, or across the top and bottom faces."""
    return f.y if f.side in SIDES else f.z


def dist3(f: T.Face, c) -> np.ndarray:
    return np.sqrt((f.x - c[0]) ** 2 + (f.y - c[1]) ** 2 + (f.z - c[2]) ** 2)


def seg3(f: T.Face, a, b):
    """Distance from each pixel's body point to segment ab, and how far along it."""
    a, b = np.array(a, float), np.array(b, float)
    d = b - a
    t = ((f.x - a[0]) * d[0] + (f.y - a[1]) * d[1] + (f.z - a[2]) * d[2]) / max(d @ d, 1e-9)
    t = np.clip(t, 0, 1)
    px, py, pz = a[0] + t * d[0] - f.x, a[1] + t * d[1] - f.y, a[2] + t * d[2] - f.z
    return np.sqrt(px * px + py * py + pz * pz), t


def is_part(f: T.Face, *parts: str) -> bool:
    return f.part in parts


def mottle(f: T.Face, seed: int, freq=(3.0, 9.0), waves: int = 6) -> np.ndarray:
    """Smooth -1..1 variation over the body (continuous across faces)."""
    rs = np.random.default_rng(seed)
    acc = np.zeros(f.shape)
    for _ in range(waves):
        k = rs.normal(size=3)
        k = k / np.linalg.norm(k) * rs.uniform(*freq)
        acc += np.sin(k[0] * f.x + k[1] * f.y + k[2] * f.z + rs.uniform(0, 2 * np.pi))
    return acc / np.sqrt(waves / 2)


# ---------------------------------------------------------------- fabrics
def _grain(f, rng, colour, amount=GRAIN):
    base = np.broadcast_to(col(colour), (*f.shape, 3)).copy()
    return base * (1 + amount * rng.standard_normal(f.shape))[..., None]


def plain(colour: RGB, grain: float = GRAIN) -> Fabric:
    return lambda f, rng: _grain(f, rng, colour, grain)


def dim(fabric: Fabric, k: float) -> Fabric:
    return lambda f, rng: fabric(f, rng) * k


def check(base: RGB, dark: RGB, line: RGB, period: float = 0.5) -> Fabric:
    """A work-shirt check: broad dark bands both ways (darker where they cross)
    and a thin light line between them."""
    def fill(f, rng):
        c = _grain(f, rng, base)
        u, v = (around(f) / period) % 1, (height(f) / period) % 1
        bands = (u < 0.3).astype(float) + (v < 0.3).astype(float)
        c = c * (1 - 0.3 * bands)[..., None] + col(dark) * (0.3 * bands)[..., None] * 0.6
        thin = (np.abs(u - 0.65) < 0.5 * PX / period * 1.2) | (np.abs(v - 0.65) < 0.5 * PX / period * 1.2)
        c[thin] = c[thin] * 0.45 + col(line) * 0.55
        return c
    return fill


def pinstripe(base: RGB, stripe: RGB, period: float = 0.125, strength: float = 0.5) -> Fabric:
    def fill(f, rng):
        c = _grain(f, rng, base, 0.02)
        on = ((around(f) / period) % 1) < PX / period
        c[on] = c[on] * (1 - strength) + col(stripe) * strength
        return c
    return fill


def denim(base: RGB) -> Fabric:
    """Twill lines on the diagonal and faded streaks running down the leg."""
    def fill(f, rng):
        c = _grain(f, rng, base, 0.04)
        h, w = f.shape
        i, j = np.meshgrid(np.arange(w), np.arange(h))
        c *= (1 + 0.06 * ((i - j) % 3 == 0))[..., None]
        streak = 0.05 * np.sin(around(f) * 37.0) * np.sin(around(f) * 11.0 + 1.3)
        return c * (1 + streak)[..., None]
    return fill


def leather(base: RGB, seed: int, amount: float = 0.1) -> Fabric:
    def fill(f, rng):
        c = _grain(f, rng, base, 0.025)
        return c * (1 + amount * mottle(f, seed))[..., None]
    return fill


def dotted(base: RGB, dot: RGB, spacing: float = 0.11, radius: float = 0.022) -> Fabric:
    def fill(f, rng):
        c = _grain(f, rng, base)
        u, v = around(f) / spacing, height(f) / spacing
        v2 = v + 0.5 * (np.floor(u) % 2)  # every other column offset
        d = np.hypot((u % 1) - 0.5, (v2 % 1) - 0.5) * spacing
        c[d < radius] = col(dot)
        return c
    return fill


# ---------------------------------------------------------------- laying garments
@dataclass(frozen=True)
class Look:
    outline: float = 0.55  # the edge pixel's colour, as a share of the fabric's
    stitch: Optional[RGB] = None
    stitch_inset: int = 2
    burn: float = 0.0  # darkens the last few pixels toward the edge (leather)


def lay(c: Canvas, mask_fn: MaskFn, fabric: Fabric, look: Look = Look()):
    """Paint one garment: on every face, where mask_fn says, in its fabric."""
    for f in c.faces:
        m = mask_fn(f)
        if m is None:
            continue
        m = np.asarray(m, bool) & np.ones(f.shape, bool)
        if not m.any():
            continue
        rgb = fabric(f, c.rng)
        if look.burn:
            for k in range(3):
                rgb[ring(m, k)] *= 1 - look.burn * (3 - k) / 3
        if look.stitch:
            st = ring(m, look.stitch_inset) & dashes(f)
            rgb[st] = col(look.stitch)
        rgb[edge(m)] *= look.outline
        c.over(f, rgb, m.astype(float))


def mark(c: Canvas, mask_fn: MaskFn, colour: RGB, alpha: float = 1.0):
    """A flat mark (seam line, stitch row, button) over what is painted."""
    for f in c.faces:
        m = mask_fn(f)
        if m is None:
            continue
        m = np.asarray(m, bool) & np.ones(f.shape, bool)
        if m.any():
            c.over(f, np.broadcast_to(col(colour), (*f.shape, 3)).copy(), m * alpha)


def crease(c: Canvas, a, b, sides, parts, width: float = 0.022, depth: float = 0.24):
    """A fold from a to b (body points): a dark groove with a lit ridge above it,
    fading out at both ends. Only on painted pixels."""
    a, b = np.array(a, float), np.array(b, float)
    lift = np.array((0, 1.6 * width, 0))
    for f in c.faces:
        if f.part not in parts or f.side not in sides:
            continue
        d, t = seg3(f, a, b)
        taper = np.sin(np.pi * t)
        groove = np.exp(-(d / width) ** 2) * taper
        dr, tr = seg3(f, a + lift, b + lift)
        ridge = np.exp(-(dr / width) ** 2) * np.sin(np.pi * tr)
        painted = c.view(f)[..., 3] > 0
        c.multiply(f, np.where(painted, (1 - depth * groove) * (1 + 0.45 * depth * ridge), 1.0))


def blotch(c: Canvas, centre, radius: float, k: float, seed: int):
    """A stain or scorch: multiplies the colour by k in a soft patch round a body
    point, broken up by smooth noise so it never reads as a drawn shape."""
    for f in c.faces:
        d = dist3(f, centre)
        if d.min() > radius * 2.5:
            continue
        w = np.exp(-(d / radius) ** 2) * np.clip(0.7 + 0.45 * mottle(f, seed, freq=(10.0, 22.0)), 0, 1)
        painted = c.view(f)[..., 3] > 0
        c.multiply(f, np.where(painted, 1 - (1 - k) * w, 1.0))


def stud(c: Canvas, centre, radius: float, colour: RGB, rim: RGB):
    """A button or rivet: a disc with a dark rim and a highlight."""
    mark(c, lambda f: dist3(f, centre) < radius, rim)
    mark(c, lambda f: dist3(f, centre) < radius - 1.2 * PX, colour)
    hi = (centre[0] + 0.3 * radius, centre[1] + 0.3 * radius, centre[2])
    mark(c, lambda f: dist3(f, hi) < 0.35 * radius, (255, 244, 214), 0.8)


# ---------------------------------------------------------------- shapes on the body
def front(f: T.Face) -> bool:
    return f.side == "front"


def torso_above(f: T.Face, y0: float):
    if f.part != "Torso" or f.side == "down":
        return None
    return f.y >= y0


def boot_top(f: T.Face, top: float, scallop: float) -> np.ndarray:
    """The top of a boot shaft: dips at the front and back, peaks at the sides."""
    if f.side in ("front", "back"):
        return top - scallop * np.cos(np.pi * (f.s - 0.5))
    return np.full(f.shape, top)


def leg_outer(f: T.Face) -> bool:
    return (f.part, f.side) in (("RightLeg", "right"), ("LeftLeg", "left"))


def arm_outer(f: T.Face) -> bool:
    return (f.part, f.side) in (("RightArm", "right"), ("LeftArm", "left"))


# ---------------------------------------------------------------- garments
def long_sleeve_shirt(c: Canvas, fabric: Fabric, cuff: Fabric, p: dict):
    def body(f):
        if f.side == "down":
            return None
        return f.y >= (WAIST if f.part == "Torso" else HAND)
    lay(c, body, fabric, Look(outline=0.6))
    lay(c, lambda f: is_part(f, *ARMS) and f.side in SIDES and (f.y >= HAND) & (f.y < HAND + 0.14), cuff,
        Look(outline=0.5))
    mark(c, lambda f: arm_outer(f) and dist3(f, (f.x.mean(), HAND + 0.07, -0.25)) < 0.03, p["button"])
    # Western back yoke: a pointed seam across the shoulders, stitched below.
    yoke = lambda x: 3.62 - 0.16 * np.clip(1 - np.abs(x), 0, 1)
    mark(c, lambda f: f.part == "Torso" and f.side == "back" and np.abs(f.y - yoke(f.x)) < 0.6 * PX, p["seam"], 0.8)
    mark(c, lambda f: f.part == "Torso" and f.side == "back" and (np.abs(f.y - yoke(f.x) + 3 * PX) < 0.6 * PX) & dashes(f),
         p["stitch"], 0.7)
    # Placket and buttons down the front.
    mark(c, lambda f: f.part == "Torso" and front(f) and (np.abs(np.abs(f.x) - 0.07) < 0.6 * PX) & (f.y >= WAIST),
         p["seam"], 0.6)
    for y in np.arange(2.45, 3.9, 0.28):
        stud(c, (0.0, y, -0.5), 0.032, p["shirt_button"], p["seam"])
    # Collar points either side of the neck.
    def collar(f):
        if f.part != "Torso" or not front(f):
            return None
        ax = np.abs(f.x)
        return (ax > 0.1) & (ax < 0.46) & (f.y > 4.0 - 0.3 * (0.46 - ax) / 0.36 - 0.02)
    lay(c, collar, dim(fabric, 1.06), Look(outline=0.45))
    for s in (1, -1):  # elbows and the bunch above each cuff
        x = 1.5 * s
        crease(c, (x - 0.35 * s, 3.08, -0.5), (x + 0.25 * s, 2.95, -0.5), ("front",), ARMS)
        crease(c, (x - 0.3 * s, 2.86, -0.5), (x + 0.2 * s, 2.8, -0.5), ("front",), ARMS)
        crease(c, (x - 0.3 * s, 2.5, -0.5), (x + 0.3 * s, 2.42, -0.5), ("front",), ARMS, depth=0.18)
        crease(c, (x + 0.5 * s, 3.1, 0.3), (x + 0.5 * s, 2.9, -0.3), ("right", "left"), ARMS)


def rolled_shirt(c: Canvas, fabric: Fabric, p: dict, roll: float = 3.04):
    """Sleeves rolled to the elbow, a band collar with a brass stud."""
    def body(f):
        if f.side == "down":
            return None
        return f.y >= (WAIST if f.part == "Torso" else roll + 0.17)
    lay(c, body, fabric, Look(outline=0.6))
    lay(c, lambda f: is_part(f, *ARMS) and f.side != "down" and (f.y >= roll) & (f.y < roll + 0.19),
        dim(fabric, 1.08), Look(outline=0.45))
    for y in (roll + 0.065, roll + 0.125):
        mark(c, lambda f: is_part(f, *ARMS) and f.side in SIDES and (np.abs(f.y - y) < 0.6 * PX), p["seam"], 0.55)
    mark(c, lambda f: f.part == "Torso" and f.side == "back" and np.abs(f.y - 3.62) < 0.6 * PX, p["seam"], 0.7)
    lay(c, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x) < 0.44) & (f.y > 3.88), dim(fabric, 1.05),
        Look(outline=0.45))
    stud(c, (0.0, 3.94, -0.5), 0.03, p["button"], p["seam"])
    mark(c, lambda f: f.part == "Torso" and front(f) and (np.abs(np.abs(f.x) - 0.06) < 0.6 * PX) & (f.y >= WAIST)
         & (f.y < 3.88), p["seam"], 0.6)
    stud(c, (0.0, 3.72, -0.5), 0.028, p["shirt_button"], p["seam"])
    for s in (1, -1):
        x = 1.5 * s
        crease(c, (x - 0.3 * s, 3.5, -0.5), (x + 0.3 * s, 3.4, -0.5), ("front",), ARMS, depth=0.16)
        crease(c, (x - 0.32 * s, 3.85, -0.5), (x + 0.2 * s, 3.66, -0.5), ("front",), ARMS, depth=0.14)


def sleeve_garters(c: Canvas, p: dict, y: float = 3.5):
    lay(c, lambda f: is_part(f, *ARMS) and f.side in SIDES and (f.y >= y) & (f.y < y + 0.08),
        plain(p["garter"]), Look(outline=0.5))
    mark(c, lambda f: arm_outer(f) and (np.abs(f.z) < 0.05) & (f.y >= y - 0.01) & (f.y < y + 0.09),
         p["garter_clasp"])


def vest(c: Canvas, fabric: Fabric, p: dict):
    def opening(y):
        return np.where(y < 3.05, 0.07, 0.07 + (y - 3.05) * 0.4)

    def panel(f):
        if f.part != "Torso" or f.side == "down":
            return None
        ax = np.abs(f.x)
        armhole = (f.y > 3.78) & (ax > 0.84)
        if f.side == "front":
            hem = 2.2 + 0.11 * np.clip((ax - 0.07) / 0.93, 0, 1)
            return (ax >= opening(f.y)) & (f.y >= hem) & ~armhole
        if f.side == "up":
            return (ax >= 0.45) & (ax <= 0.84)
        if f.side == "back":
            return (f.y >= 2.28) & ~armhole
        return (f.y >= 2.3) & (f.y <= 3.3)  # under the arms
    lay(c, panel, fabric, Look(outline=0.45, stitch=p["stitch"], stitch_inset=2, burn=0.12))
    for sx in (1, -1):  # welt pockets
        mark(c, lambda f: f.part == "Torso" and front(f) and
             (seg3(f, (0.36 * sx, 2.72, -0.5), (0.66 * sx, 2.76, -0.5))[0] < 1.1 * PX), p["seam"], 0.9)
        mark(c, lambda f: f.part == "Torso" and front(f) and
             (seg3(f, (0.36 * sx, 2.72 - 2 * PX, -0.5), (0.66 * sx, 2.76 - 2 * PX, -0.5))[0] < 0.6 * PX),
             p["stitch"], 0.6)
    mark(c, lambda f: f.part == "Torso" and front(f) and
         (seg3(f, (-0.5, 3.32, -0.5), (-0.74, 3.34, -0.5))[0] < 1.1 * PX), p["seam"], 0.9)
    for y in (2.45, 2.72, 2.99):
        stud(c, (float(opening(np.array(y))) + 0.075, y, -0.5), 0.03, p["button"], p["seam"])
    # Back cinch strap with a little buckle.
    lay(c, lambda f: f.part == "Torso" and f.side == "back" and (np.abs(f.x) < 0.36) & (np.abs(f.y - 2.56) < 0.04),
        dim(fabric, 0.8), Look(outline=0.45))
    mark(c, lambda f: f.part == "Torso" and f.side == "back" and (np.abs(f.x - 0.06) < 0.045) & (np.abs(f.y - 2.56) < 0.05),
         p["button"])
    for sx in (1, -1):
        crease(c, (0.2 * sx, 2.4, -0.5), (0.55 * sx, 2.6, -0.5), ("front",), ("Torso",), depth=0.15)


def bandana(c: Canvas, fabric: Fabric, p: dict):
    lay(c, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x) <= 0.44) & (f.y >= 3.48 + 0.52 * np.abs(f.x) / 0.44),
        fabric, Look(outline=0.5))
    for sx in (1, -1):
        crease(c, (0.3 * sx, 3.98, -0.5), (0.04 * sx, 3.56, -0.5), ("front",), ("Torso",), depth=0.2)
    # The knot at the back of the neck and its two tails.
    def knot(f):
        if f.part != "Torso" or f.side != "back":
            return None
        lobes = (np.hypot(np.abs(f.x) - 0.07, f.y - 3.92) < 0.07)
        tails = (np.abs(np.abs(f.x) - (0.03 + 0.1 * (3.9 - f.y))) < 0.035) & (f.y > 3.64) & (f.y < 3.9)
        return lobes | tails
    lay(c, knot, fabric, Look(outline=0.5))


def apron_top(c: Canvas, fabric: Fabric, p: dict, seed: int):
    """A smith's leather bib apron (Shirt half): bib, neck straps, waist ties,
    a chest pocket with a pencil and a screwdriver, scorch marks."""
    def bib_w(y):
        t = np.clip((3.3 - y) / 0.9, 0, 1)
        return 0.5 + 0.3 * t * t * (3 - 2 * t)

    def bib(f):
        if f.part != "Torso" or not front(f):
            return None
        return (np.abs(f.x) <= bib_w(f.y)) & (f.y <= 3.66)

    def straps(f):
        if f.part != "Torso" or not front(f):
            return None
        centre = 0.46 - 0.12 * (f.y - 3.62) / 0.38
        return (np.abs(np.abs(f.x) - centre) < 0.04) & (f.y >= 3.6)

    def ties(f):
        if f.part != "Torso" or f.side not in ("left", "right", "back"):
            return None
        band = np.abs(f.y - 2.4) < 0.04
        if f.side != "back":
            return band
        knot = (np.abs(f.x) < 0.07) & (np.abs(f.y - 2.4) < 0.07)
        tails = (np.abs(np.abs(f.x) - (0.04 + 0.07 * (2.38 - f.y))) < 0.028) & (f.y < 2.38) & (f.y > 2.03)
        return band | knot | tails

    look = Look(outline=0.42, stitch=p["apron_stitch"], stitch_inset=2, burn=0.18)
    lay(c, ties, dim(fabric, 0.85), Look(outline=0.45))
    lay(c, straps, dim(fabric, 0.9), Look(outline=0.45))
    lay(c, bib, fabric, look)
    pocket = lambda f: f.part == "Torso" and front(f) and (f.x > -0.43) & (f.x < -0.1) & (f.y > 3.0) & (f.y < 3.32)
    lay(c, lambda f: f.part == "Torso" and front(f) and (f.x > -0.21) & (f.x < -0.165) & (f.y >= 3.3) & (f.y < 3.5),
        plain(p["pencil"]), Look(outline=0.5))
    mark(c, lambda f: f.part == "Torso" and front(f) and (f.x > -0.21) & (f.x < -0.165) & (f.y >= 3.46) & (f.y < 3.5),
         p["button"])
    lay(c, lambda f: f.part == "Torso" and front(f) and (np.hypot((f.x + 0.31) / 0.04, (f.y - 3.38) / 0.09) < 1),
        plain(p["handle"]), Look(outline=0.5))
    lay(c, pocket, dim(fabric, 0.92), Look(outline=0.42, stitch=p["apron_stitch"], stitch_inset=2, burn=0.1))
    for corner in ((-0.42, 3.31), (-0.11, 3.31), (0.47, 3.62), (-0.47, 3.62)):
        stud(c, (corner[0], corner[1], -0.5), 0.026, p["button"], p["seam"])
    rs = np.random.default_rng(seed)
    for centre, r, k in (((0.3, 2.5), 0.11, 0.7), ((-0.45, 2.3), 0.09, 0.74), ((-0.2, 2.7), 0.16, 0.86),
                         ((0.45, 2.95), 0.12, 0.88)):
        blotch(c, (centre[0], centre[1], -0.5), r, k, int(rs.integers(1 << 30)))
    for sx in (1, -1):
        crease(c, (0.1 * sx, 2.3, -0.5), (0.45 * sx, 2.75, -0.5), ("front",), ("Torso",), depth=0.12)


def apron_legs(c: Canvas, fabric: Fabric, p: dict, hem: float = 0.72):
    """The apron's skirt (Pants half): over the front of both legs, split between them."""
    def skirt(f):
        if not is_part(f, *LEGS) or not front(f):
            return None
        return (np.abs(f.x) <= 0.8) & (f.y >= hem)
    lay(c, skirt, fabric, Look(outline=0.42, stitch=p["apron_stitch"], stitch_inset=2, burn=0.18))
    tool = lambda f: f.part == "RightLeg" and front(f) and (f.x > 0.28) & (f.x < 0.64) & (f.y > 1.4) & (f.y < 1.74)
    for x0 in (0.36, 0.5):  # file handles in the tool pocket
        lay(c, lambda f: f.part == "RightLeg" and front(f) and (np.abs(f.x - x0) < 0.03) & (f.y >= 1.7) & (f.y < 1.86),
            plain(p["handle"]), Look(outline=0.5))
    lay(c, tool, dim(fabric, 0.9), Look(outline=0.42, stitch=p["apron_stitch"], stitch_inset=2, burn=0.1))
    # The loop over the left thigh that the hammer hangs in (props.py hammer).
    lay(c, lambda f: f.part == "LeftLeg" and front(f) and (np.abs(f.x + 0.6) < 0.075) & (f.y > 1.72) & (f.y < 1.8),
        dim(fabric, 0.7), Look(outline=0.45))
    rs = np.random.default_rng(7)
    for centre, r, k in (((-0.3, 1.2), 0.1, 0.74), ((0.2, 0.95), 0.14, 0.86), ((0.55, 1.95), 0.08, 0.78)):
        blotch(c, (centre[0], centre[1], -0.5), r, k, int(rs.integers(1 << 30)))
    for sx in (1, -1):
        crease(c, (0.5 * sx, 1.9, -0.5), (0.45 * sx, 1.1, -0.5), ("front",), LEGS, depth=0.12)


def trousers(c: Canvas, fabric: Fabric, p: dict, bottom: float):
    """Trousers from the waist down to `bottom` (where the boots take over)."""
    def body(f):
        if f.part == "Torso":
            if f.side == "up":
                return None
            return np.ones(f.shape, bool) if f.side == "down" else f.y < BELT[0]
        if f.side == "up":
            return np.ones(f.shape, bool)
        if f.side == "down":
            return None
        return f.y >= bottom
    lay(c, body, fabric, Look(outline=0.6))
    mark(c, lambda f: leg_outer(f) and np.abs(f.s - 0.5) < 0.6 * PX, p["seam"], 0.7)
    mark(c, lambda f: leg_outer(f) and (np.abs(f.s - 0.5 - 2.5 * PX) < 0.6 * PX) & dashes(f), p["trouser_stitch"], 0.6)
    for leg, sx in (("RightLeg", 1), ("LeftLeg", -1)):  # front pockets on the hips
        mark(c, lambda f: f.part == leg and front(f) and
             (seg3(f, (0.98 * sx, 1.68, -0.5), (0.62 * sx, 2.0, -0.5))[0] < 1.0 * PX), p["seam"], 0.85)
        lay(c, lambda f: f.part == leg and f.side == "back" and
            (np.abs(np.abs(f.x) - 0.52) < 0.2) & (f.y > 1.5) & (f.y < 1.86),
            dim(fabric, 0.96), Look(outline=0.6, stitch=p["trouser_stitch"], stitch_inset=2))
        knee = lambda f: f.part == leg and front(f)
        for f in c.faces:
            if knee(f):
                w = np.exp(-(((f.x - 0.5 * sx) / 0.28) ** 2 + ((f.y - 1.12) / 0.2) ** 2))
                c.multiply(f, 1 + 0.12 * w)
        crease(c, (0.85 * sx, 1.18, 0.5), (0.2 * sx, 1.0, 0.5), ("back",), (leg,), depth=0.22)
        crease(c, (0.8 * sx, 0.98, 0.5), (0.25 * sx, 0.92, 0.5), ("back",), (leg,), depth=0.18)
        crease(c, (0.12 * sx, 1.96, -0.5), (0.4 * sx, 1.62, -0.5), ("front",), (leg,), depth=0.16)
        crease(c, (0.2 * sx, bottom + 0.22, -0.5), (0.8 * sx, bottom + 0.12, -0.5), ("front",), (leg,), depth=0.18)


def belt(c: Canvas, p: dict, cartridges: bool):
    lay(c, lambda f: f.part == "Torso" and f.side in SIDES and (f.y >= BELT[0]) & (f.y < BELT[1]),
        leather(p["belt"], 31), Look(outline=0.5, stitch=p["belt_stitch"], stitch_inset=2))
    if cartridges:  # a gun belt: brass rounds in loops round the sides and back
        def rounds(f):
            if f.part != "Torso" or f.side not in ("back", "left", "right"):
                return None
            u = (around(f) / 0.075) % 1
            return (u < 0.45) & (f.y >= BELT[0] + 0.02) & (f.y < BELT[1] + 0.03)
        lay(c, rounds, plain(p["brass"]), Look(outline=0.55))
        mark(c, lambda f: f.part == "Torso" and f.side in ("back", "left", "right") and
             (np.abs(f.y - (BELT[0] + 0.07)) < 0.035), p["belt"])
    lay(c, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x) < 0.13) & (f.y >= BELT[0] - 0.03) & (f.y < BELT[1] + 0.03),
        plain(p["brass"]), Look(outline=0.5))
    lay(c, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x) < 0.075) & (f.y >= BELT[0] + 0.025) & (f.y < BELT[1] - 0.025),
        leather(p["belt"], 31), Look(outline=0.6))
    mark(c, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x + 0.01) < 0.9 * PX) & (np.abs(f.y - 2.22) < 0.06),
         p["brass"])


def cowboy_boots(c: Canvas, fabric: Fabric, p: dict, top: float = 1.0):
    def shaft(f):
        if not is_part(f, *LEGS) or f.side == "up":
            return None
        if f.side == "down":
            return np.ones(f.shape, bool)
        return f.y < boot_top(f, top, 0.09)
    lay(c, shaft, fabric, Look(outline=0.5, burn=0.1))
    for f in c.faces:  # the foot: darker, with a toe cap, a welt and the sole
        if not is_part(f, *LEGS) or f.side not in SIDES:
            continue
        c.multiply(f, np.where(f.y < 0.3, 0.78, 1.0))
    mark(c, lambda f: is_part(f, *LEGS) and f.side in SIDES and np.abs(f.y - 0.3) < 0.6 * PX, p["seam"], 0.7)
    mark(c, lambda f: is_part(f, *LEGS) and front(f) and np.abs(f.y - (0.17 + 0.06 * np.cos(np.pi * (f.s - 0.5)))) < 0.7 * PX,
         p["seam"], 0.8)
    mark(c, lambda f: is_part(f, *LEGS) and f.side in SIDES and (np.abs(f.y - 0.065) < 0.6 * PX), p["boot_stitch"], 0.8)
    mark(c, lambda f: is_part(f, *LEGS) and f.side in SIDES and (f.y < 0.04), p["sole"])
    mark(c, lambda f: is_part(f, *LEGS) and f.side == "down", p["sole"])
    for row in (0.62, 0.74):  # decorative stitch rows on the shaft
        mark(c, lambda f: is_part(f, *LEGS) and f.side in SIDES and
             (np.abs(f.y - (row + 0.1 * np.cos(2 * np.pi * (f.s - 0.5)))) < 0.6 * PX) & dashes(f, 2, 2),
             p["boot_stitch"], 0.85)
    lay(c, lambda f: is_part(f, *LEGS) and f.side in ("left", "right") and
        (np.abs(f.s - 0.5) < 0.09) & (f.y >= top - 0.02) & (f.y < top + 0.08),
        dim(fabric, 0.85), Look(outline=0.5))


def work_boots(c: Canvas, fabric: Fabric, p: dict, top: float = 0.42):
    def boot(f):
        if not is_part(f, *LEGS) or f.side == "up":
            return None
        return np.ones(f.shape, bool) if f.side == "down" else f.y < top
    lay(c, boot, fabric, Look(outline=0.5, burn=0.12))
    for y in np.arange(0.15, top - 0.02, 0.055):  # laces with brass eyelets
        mark(c, lambda f: is_part(f, *LEGS) and front(f) and (np.abs(f.s - 0.5) < 0.13) & (np.abs(f.y - y) < 0.8 * PX),
             p["lace"])
        for ds in (-0.14, 0.14):
            mark(c, lambda f: is_part(f, *LEGS) and front(f) and (np.hypot(f.s - 0.5 - ds, f.y - y) < 0.018), p["brass"])
    mark(c, lambda f: is_part(f, *LEGS) and front(f) and np.abs(f.y - (0.13 + 0.05 * np.cos(np.pi * (f.s - 0.5)))) < 0.7 * PX,
         p["seam"], 0.8)
    mark(c, lambda f: is_part(f, *LEGS) and f.side in SIDES and (f.y < 0.045), p["sole"])
    mark(c, lambda f: is_part(f, *LEGS) and f.side == "down", p["sole"])


def turn_ups(c: Canvas, fabric: Fabric, bottom: float):
    lay(c, lambda f: is_part(f, *LEGS) and f.side in SIDES and (f.y >= bottom) & (f.y < bottom + 0.1),
        dim(fabric, 0.92), Look(outline=0.5))


# ---------------------------------------------------------------- outfits
@dataclass(frozen=True)
class Outfit:
    kind: str  # the painter in PAINTERS
    colours: dict


COMMON = {
    "seam": (40, 30, 24), "stitch": (196, 164, 118), "button": (206, 166, 92), "brass": (204, 162, 86),
    "shirt_button": (226, 214, 190), "belt": (48, 31, 21), "belt_stitch": (150, 112, 74),
    "trouser_stitch": (170, 138, 96), "boot_stitch": (196, 160, 104), "sole": (28, 21, 17),
}

OUTFITS = {
    # Cowhands. Same cut, four colourways.
    "drover": Outfit("cowboy", {
        "shirt": (124, 46, 38), "shirt_dark": (64, 24, 22), "shirt_line": (214, 170, 130),
        "vest": (92, 61, 38), "bandana": (194, 140, 62), "bandana_dot": (242, 228, 196),
        "trousers": (66, 80, 100), "boots": (70, 43, 28)}),
    "trailhand": Outfit("cowboy", {
        "shirt": (56, 70, 94), "shirt_dark": (26, 32, 46), "shirt_line": (170, 178, 186),
        "vest": (40, 36, 34), "bandana": (154, 42, 36), "bandana_dot": (236, 222, 200),
        "trousers": (140, 114, 80), "boots": (52, 34, 24)}),
    "wrangler": Outfit("cowboy", {
        "shirt": (98, 112, 78), "shirt_dark": (52, 60, 40), "shirt_line": (210, 200, 160),
        "vest": (116, 80, 50), "bandana": (224, 212, 182), "bandana_dot": (150, 60, 44),
        "trousers": (60, 58, 56), "boots": (92, 56, 34)}),
    "duster": Outfit("cowboy", {
        "shirt": (178, 138, 60), "shirt_dark": (98, 70, 30), "shirt_line": (236, 214, 160),
        "vest": (70, 52, 40), "bandana": (52, 104, 104), "bandana_dot": (226, 214, 186),
        "trousers": (54, 66, 88), "boots": (60, 38, 26)}),
    # The gunsmith (the weaponsmith): two colourways.
    "gunsmith": Outfit("smith", {
        "shirt": (226, 218, 198), "stripe": (92, 104, 126), "apron": (122, 77, 45),
        "apron_stitch": (204, 168, 118), "garter": (122, 34, 30), "garter_clasp": (188, 190, 196),
        "trousers": (68, 62, 56), "boots": (86, 57, 36), "lace": (40, 30, 24),
        "pencil": (206, 164, 62), "handle": (140, 96, 56)}),
    "gunsmith_b": Outfit("smith", {
        "shirt": (126, 146, 172), "stripe": (84, 100, 128), "apron": (78, 52, 34),
        "apron_stitch": (178, 140, 96), "garter": (40, 36, 34), "garter_clasp": (206, 166, 92),
        "trousers": (88, 78, 62), "boots": (62, 42, 28), "lace": (34, 26, 20),
        "pencil": (206, 164, 62), "handle": (140, 96, 56)}),
}


def paint_cowboy(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    fabric = check(p["shirt"], p["shirt_dark"], p["shirt_line"])
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.86), p)
    vest(shirt, leather(p["vest"], seed, 0.08), p)
    bandana(shirt, dotted(p["bandana"], p["bandana_dot"]), p)
    trousers(pants, denim(p["trousers"]), p, bottom=0.9)
    belt(pants, p, cartridges=True)
    cowboy_boots(pants, leather(p["boots"], seed + 1), p)


def paint_smith(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    rolled_shirt(shirt, pinstripe(p["shirt"], p["stripe"]), p)
    sleeve_garters(shirt, p)
    apron = leather(p["apron"], seed, 0.12)
    apron_top(shirt, apron, p, seed)
    trousers(pants, pinstripe(p["trousers"], (p["trousers"][0] + 14,) * 3, 0.25, 0.25), p, bottom=0.42)
    turn_ups(pants, plain(p["trousers"]), 0.42)
    belt(pants, p, cartridges=False)
    work_boots(pants, leather(p["boots"], seed + 1), p)
    apron_legs(pants, apron, p)


PAINTERS = {"cowboy": paint_cowboy, "smith": paint_smith}


def paint(name: str) -> tuple[Canvas, Canvas]:
    outfit = OUTFITS[name]
    seed = zlib.crc32(name.encode())
    shirt, pants = Canvas("shirt", seed), Canvas("pants", seed + 1)
    PAINTERS[outfit.kind](shirt, pants, {**COMMON, **outfit.colours}, seed)
    for sheet in (shirt, pants):
        sheet.shade()
        sheet.bleed()
    return shirt, pants


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name in OUTFITS:
        shirt, pants = paint(name)
        shirt.save(OUT / f"{name}_shirt.png")
        pants.save(OUT / f"{name}_pants.png")
        print("wrote", name)


if __name__ == "__main__":
    main()
