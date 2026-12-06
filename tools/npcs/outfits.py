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

    python tools/npcs/outfits.py [name ...]   writes art/npcs/outfits/<outfit>_shirt.png and
                                              _pants.png (585x559, real alpha) for the named
                                              outfits, or every OUTFITS entry

Transparent pixels show the body's own colour (Roblox BodyColors), which the
NPC sets to its skin: hands, rolled-up forearms and open collars are left
clear on purpose. On the torso the Shirt is drawn over the Pants, so a shirt
stops at WAIST and the Pants draw the belt below it.

Needs Pillow and numpy (normal Python; Blender's Python has no Pillow).
"""
import sys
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


def tone(c: RGB, k: float) -> RGB:
    return tuple(int(max(0, min(255, round(v * k)))) for v in c)


def stripes(base: RGB, stripe: RGB, period: float = 0.11, width: float = 0.04) -> Fabric:
    """Bold vertical stripes (a bartender's waistcoat)."""
    def fill(f, rng):
        c = _grain(f, rng, base, 0.025)
        on = ((around(f) / period) % 1) < width / period
        c[on] = col(stripe) * (1 + 0.025 * rng.standard_normal(on.sum()))[:, None]
        return c
    return fill


CREAM = (242, 240, 232)


def gingham(base: RGB, period: float = 0.14) -> Fabric:
    """Gingham: cream crossed with the colour in even bands, solid where two bands cross."""
    def fill(f, rng):
        u = ((around(f) / period) % 1 < 0.5).astype(float)
        v = ((height(f) / period) % 1 < 0.5).astype(float)
        k = ((u + v) / 2)[..., None]
        c = col(CREAM) * (1 - k) + col(base) * k
        return c * (1 + 0.02 * rng.standard_normal(f.shape))[..., None]
    return fill


def calico(base: RGB, flower: RGB, leaf: RGB, spacing: float = 0.09) -> Fabric:
    """Calico print: a small two-colour sprig repeated on a plain ground."""
    def fill(f, rng):
        c = _grain(f, rng, base, 0.02)
        u, v = around(f) / spacing, height(f) / spacing
        v = v + 0.5 * (np.floor(u) % 2)
        du, dv = (u % 1) - 0.5, (v % 1) - 0.5
        c[np.hypot(du, dv) * spacing < 0.014] = col(flower)
        c[np.hypot(du - 0.32, dv + 0.18) * spacing < 0.008] = col(leaf)
        return c
    return fill


def blanket(colours, widths) -> Fabric:
    """A woven blanket (poncho, serape): bands of colour repeating up the body."""
    total = sum(widths)

    def fill(f, rng):
        c = _grain(f, rng, colours[0], 0.04)
        pos = height(f) % total
        start = 0.0
        for colour, w in zip(colours, widths):
            band = (pos >= start) & (pos < start + w)
            c[band] = col(colour) * (1 + 0.04 * rng.standard_normal(int(band.sum())))[:, None]
            start += w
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


VEST_NECK = 0.45  # half-width of the V at the top of the torso


def vest(c: Canvas, fabric: Fabric, p: dict, v_start: float = 3.05, gap: float = 0.07,
         buttons=(2.45, 2.72, 2.99)):
    """A waistcoat. `gap` is how far open the front hangs below the V (0 = closed
    and buttoned down the middle), `v_start` where the V neck begins."""
    slope = (VEST_NECK - gap) / (4.0 - v_start)

    def opening(y):
        return np.where(y < v_start, gap, gap + (y - v_start) * slope)

    def hem(ax):
        return 2.2 + 0.11 * np.clip((ax - gap) / (1 - gap), 0, 1)

    def panel(f):
        if f.part != "Torso" or f.side == "down":
            return None
        ax = np.abs(f.x)
        armhole = (f.y > 3.78) & (ax > 0.84)
        if f.side == "front":
            return (ax >= opening(f.y)) & (f.y >= hem(ax)) & ~armhole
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
    if gap == 0:  # closed: the front edges meet down the middle
        mark(c, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x) < 0.6 * PX) & (f.y < v_start)
             & (f.y >= hem(np.abs(f.x))), p["seam"], 0.8)
    for y in buttons:
        x = 0.0 if gap == 0 else float(opening(np.array(y))) + 0.075
        stud(c, (x, y, -0.5), 0.03, p["button"], p["seam"])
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


def trousers(c: Canvas, fabric: Fabric, p: dict, bottom: float, rise: float = BELT[0]):
    """Trousers from `rise` on the torso (up to the belt, or to WAIST when there
    is no belt) down to `bottom` (where the boots take over)."""
    def body(f):
        if f.part == "Torso":
            if f.side == "up":
                return None
            return np.ones(f.shape, bool) if f.side == "down" else f.y < rise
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


def shoes(c: Canvas, fabric: Fabric, p: dict, top: float = 0.26):
    """Low town shoes: a toe cap, a hint of laces, the sole."""
    def shoe(f):
        if not is_part(f, *LEGS) or f.side == "up":
            return None
        return np.ones(f.shape, bool) if f.side == "down" else f.y < top
    lay(c, shoe, fabric, Look(outline=0.5))
    mark(c, lambda f: is_part(f, *LEGS) and front(f) and np.abs(f.y - (0.12 + 0.05 * np.cos(np.pi * (f.s - 0.5)))) < 0.7 * PX,
         p["seam"], 0.8)
    for y in (0.17, 0.215):
        mark(c, lambda f: is_part(f, *LEGS) and front(f) and (np.abs(f.s - 0.5) < 0.09) & (np.abs(f.y - y) < 0.7 * PX),
             p["seam"], 0.9)
    mark(c, lambda f: is_part(f, *LEGS) and f.side in SIDES and (f.y < 0.035), p["sole"])
    mark(c, lambda f: is_part(f, *LEGS) and f.side == "down", p["sole"])


# ---------------------------------------------------------------- town wear
def string_tie(c: Canvas, colour: RGB, tip: RGB, y: float = 3.91):
    lay(c, lambda f: f.part == "Torso" and front(f) and (np.hypot(f.x / 0.045, (f.y - y) / 0.032) < 1),
        plain(colour), Look(outline=0.6))
    for sx in (1, -1):
        mark(c, lambda f: f.part == "Torso" and front(f) and
             (seg3(f, (0.012 * sx, y - 0.02, -0.5), (0.05 * sx, y - 0.32, -0.5))[0] < 0.9 * PX), colour)
        mark(c, lambda f: f.part == "Torso" and front(f) and dist3(f, (0.05 * sx, y - 0.33, -0.5)) < 0.02, tip)


def bow_tie(c: Canvas, colour: RGB, y: float = 3.9):
    lay(c, lambda f: f.part == "Torso" and front(f) and
        (np.abs(f.x) < 0.17) & (np.abs(f.y - y) < 0.022 + 0.05 * np.abs(f.x) / 0.17), plain(colour), Look(outline=0.55))
    lay(c, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x) < 0.035) & (np.abs(f.y - y) < 0.034),
        dim(plain(colour), 1.3), Look(outline=0.5))


def star_badge(c: Canvas, centre, r: float, metal: RGB, p: dict):
    """A six-point lawman's star with ball tips, pinned on the front of the torso."""
    cx, cy = centre

    def star(f):
        if f.part != "Torso" or not front(f):
            return None
        dx, dy = f.x - cx, f.y - cy
        u = (np.arctan2(dx, dy) / (np.pi / 3)) % 1  # 0 on a point, 0.5 between two
        bound = r - 0.5 * r * np.abs(u - np.round(u)) * 2
        tips = np.zeros(f.shape, bool)
        for k in range(6):
            a = k * np.pi / 3
            tips |= np.hypot(dx - 0.97 * r * np.sin(a), dy - 0.97 * r * np.cos(a)) < 0.17 * r
        return (np.hypot(dx, dy) < bound) | tips
    lay(c, star, plain(metal, 0.02), Look(outline=0.35))
    mark(c, lambda f: f.part == "Torso" and front(f) and np.abs(np.hypot(f.x - cx, f.y - cy) - 0.38 * r) < 0.7 * PX,
         p["seam"], 0.55)
    mark(c, lambda f: f.part == "Torso" and front(f) and dist3(f, (cx + 0.3 * r, cy + 0.32 * r, -0.5)) < 0.16 * r,
         (255, 255, 250), 0.7)


def watch_chain(c: Canvas, a, b, sag: float, colour: RGB, links: int = 18):
    """A pocket watch chain hanging in a curve between two points on the front."""
    for t in np.linspace(0, 1, links):
        x = a[0] + (b[0] - a[0]) * t
        y = a[1] + (b[1] - a[1]) * t - sag * 4 * t * (1 - t)
        mark(c, lambda f, x=x, y=y: f.part == "Torso" and front(f) and dist3(f, (x, y, -0.5)) < 0.016, colour)


def coat_opening(y):
    """Half-width of a long_coat's open front at height y: straight below the lapels, widening above."""
    return np.where(y < 3.0, 0.2, 0.2 + (y - 3.0) * 0.27)


def long_coat(shirt: Canvas, pants: Canvas, fabric: Fabric, p: dict, hem: float = 1.12, skirt: bool = True):
    """A knee-length duster, open at the front over the vest, with lapels, turned-back
    cuffs, hip pocket flaps and a half belt at the back. Its skirt goes on the legs
    (Pants), split between them like any R6 coat, and stops above the 3D boots.
    skirt=False makes a suit jacket instead: hip length, no half belt."""
    opening = coat_opening

    def body(f):
        if f.side == "down":
            return None
        if f.part == "Torso":
            if f.side == "up":
                return np.abs(f.x) >= 0.47
            if front(f):
                return np.abs(f.x) >= opening(f.y)
            return np.ones(f.shape, bool)
        return f.y >= HAND if f.part in ARMS else None
    coat_look = Look(outline=0.45, burn=0.06)
    lay(shirt, body, fabric, coat_look)
    lay(shirt, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x) >= opening(f.y))
        & (np.abs(f.x) < opening(f.y) + 0.13) & (f.y > 3.05), dim(fabric, 1.15), Look(outline=0.45))
    lay(shirt, lambda f: is_part(f, *ARMS) and f.side in SIDES and (f.y >= HAND) & (f.y < HAND + 0.16),
        dim(fabric, 0.82), Look(outline=0.45))
    for sx in (1, -1):
        lay(shirt, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x - 0.64 * sx) < 0.2) & (f.y > 2.3) & (f.y < 2.4),
            dim(fabric, 0.88), Look(outline=0.45))
        if skirt:
            stud(shirt, (0.34 * sx, 2.44, 0.5), 0.025, p["coat_button"], p["seam"])
        x = 1.5 * sx
        crease(shirt, (x - 0.35 * sx, 3.05, -0.5), (x + 0.25 * sx, 2.92, -0.5), ("front",), ARMS)
        crease(shirt, (x - 0.3 * sx, 2.55, -0.5), (x + 0.3 * sx, 2.48, -0.5), ("front",), ARMS, depth=0.16)
    mark(shirt, lambda f: f.part == "Torso" and f.side == "back" and (np.abs(f.x) < 0.6 * PX) & (f.y < 3.5),
         p["seam"], 0.7)
    if not skirt:
        return
    lay(shirt, lambda f: f.part == "Torso" and f.side == "back" and (np.abs(f.x) < 0.42) & (np.abs(f.y - 2.44) < 0.05),
        dim(fabric, 0.86), Look(outline=0.45))

    def coat_skirt(f):
        if not is_part(f, *LEGS) or f.side in ("up", "down"):
            return None
        below = f.y >= hem
        if front(f):
            return below & (np.abs(f.x) >= 0.3)
        if f.side == "back" or leg_outer(f):
            return below
        return None  # the inner faces, between the legs
    lay(pants, coat_skirt, fabric, coat_look)
    for leg, sx in (("RightLeg", 1), ("LeftLeg", -1)):
        crease(pants, (0.7 * sx, 1.95, 0.5), (0.55 * sx, 1.25, 0.5), ("back",), (leg,), depth=0.14)
        crease(pants, (0.85 * sx, 1.9, -0.5), (0.8 * sx, 1.2, -0.5), ("front",), (leg,), depth=0.12)


def waist_apron(shirt: Canvas, pants: Canvas, fabric: Fabric, p: dict, hem: float, look: Look,
                top: float = 2.4, tools: bool = False):
    """A long apron tied at the waist: across the front of the torso's bottom
    (Shirt), down the front of both legs and round the front half of their outer
    sides (Pants); its strings go round the back to a knot."""
    lay(shirt, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x) <= 0.92) & (f.y <= top), fabric, look)
    band = top - 0.03
    lay(shirt, lambda f: f.part == "Torso" and f.side in ("left", "right", "back") and (np.abs(f.y - band) < 0.03),
        dim(fabric, 0.9), Look(outline=0.5))
    lay(shirt, lambda f: f.part == "Torso" and f.side == "back" and (
        ((np.abs(f.x) < 0.06) & (np.abs(f.y - band) < 0.06)) |
        ((np.abs(np.abs(f.x) - (0.035 + 0.06 * (band - f.y))) < 0.022) & (f.y < band) & (f.y > band - 0.36))),
        dim(fabric, 0.9), Look(outline=0.5))

    def skirt(f):
        if not is_part(f, *LEGS):
            return None
        if front(f):
            return (np.abs(f.x) <= 0.92) & (f.y >= hem)
        if leg_outer(f):
            return (f.z < 0.05) & (f.y >= hem)
        return None
    lay(pants, skirt, fabric, look)
    for sx in (1, -1):
        crease(pants, (0.62 * sx, 1.95, -0.5), (0.58 * sx, hem + 0.15, -0.5), ("front",), LEGS, depth=0.1)
        crease(pants, (0.25 * sx, 1.9, -0.5), (0.3 * sx, hem + 0.25, -0.5), ("front",), LEGS, depth=0.08)
    if tools:  # a pocket of awls and a round knife on the right thigh
        for x0 in (0.4, 0.52):
            lay(pants, lambda f, x0=x0: f.part == "RightLeg" and front(f) and (np.abs(f.x - x0) < 0.032)
                & (f.y >= 1.72) & (f.y < 1.9), plain(p["handle"]), Look(outline=0.5))
        lay(pants, lambda f: f.part == "RightLeg" and front(f) and (np.abs(f.x - 0.64) < 0.05) & (f.y >= 1.72)
            & (f.y < 1.86), plain(p["seam"]), Look(outline=0.7))
        lay(pants, lambda f: f.part == "RightLeg" and front(f) and (f.x > 0.3) & (f.x < 0.72) & (f.y > 1.42) & (f.y < 1.76),
            dim(fabric, 0.9), Look(outline=0.45, stitch=look.stitch, stitch_inset=2, burn=0.1))


def suspenders(c: Canvas, colour: RGB, p: dict, seed: int):
    """Braces: straight down the front, a Y at the back."""
    def straps(f):
        if f.part != "Torso":
            return None
        if front(f):
            return (np.abs(np.abs(f.x) - 0.42) < 0.05) & (f.y >= WAIST)
        if f.side == "up":
            return np.abs(np.abs(f.x) - 0.42) < 0.05
        if f.side == "back":
            upper = (f.y > 3.3) & (np.abs(np.abs(f.x) - 0.42 * (f.y - 3.3) / 0.7) < 0.05)
            lower = (f.y <= 3.36) & (f.y >= WAIST) & (np.abs(f.x) < 0.05)
            return upper | lower
        return None
    lay(c, straps, leather(colour, seed, 0.06), Look(outline=0.45))
    for sx in (1, -1):
        stud(c, (0.42 * sx, WAIST + 0.06, -0.5), 0.03, p["button"], p["seam"])
    stud(c, (0.0, WAIST + 0.06, 0.5), 0.03, p["button"], p["seam"])


def wrist_cuffs(c: Canvas, fabric: Fabric, p: dict, top: float = 2.5):
    lay(c, lambda f: is_part(f, *ARMS) and f.side in SIDES and (f.y >= HAND) & (f.y < top), fabric,
        Look(outline=0.45, stitch=p["stitch"], stitch_inset=2, burn=0.1))
    for y in (HAND + 0.1, top - 0.1):
        mark(c, lambda f, y=y: arm_outer(f) and dist3(f, (f.x.mean(), y, 0.0)) < 0.026, p["button"])


def overalls_bib(c: Canvas, fabric: Fabric, p: dict, bib_top: float = 3.42):
    """Bib overalls (Shirt half): the bib and its pocket, straps over the shoulders
    crossing at the back, the waist round the sides and back, brass buttons."""
    def bib(f):
        if f.part != "Torso" or f.side in ("up", "down"):
            return None
        if front(f):
            return (np.abs(f.x) <= 0.56) & (f.y <= bib_top)
        return f.y <= (2.5 if f.side == "back" else 2.36)
    look = Look(outline=0.5, stitch=p["trouser_stitch"], stitch_inset=2)
    lay(c, bib, fabric, look)
    lay(c, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x) < 0.24) & (f.y > 2.9) & (f.y < 3.28),
        dim(fabric, 1.06), look)

    def straps(f):
        if f.part != "Torso":
            return None
        if front(f):
            centre = 0.44 + 0.08 * (f.y - bib_top) / (4.0 - bib_top)
            return (np.abs(np.abs(f.x) - centre) < 0.055) & (f.y >= bib_top - 0.05)
        if f.side == "up":
            return np.abs(np.abs(f.x) - 0.52) < 0.055
        if f.side == "back":
            centre = 0.52 - 0.98 * (4.0 - f.y) / 1.5  # each strap crosses to the other side
            return ((np.abs(f.x - centre) < 0.055) | (np.abs(f.x + centre) < 0.055)) & (f.y >= 2.45)
        return None
    lay(c, straps, dim(fabric, 0.94), Look(outline=0.5, stitch=p["trouser_stitch"], stitch_inset=1))
    for sx in (1, -1):
        stud(c, (0.44 * sx, bib_top - 0.05, -0.5), 0.04, p["brass"], p["seam"])
        stud(c, (1.0 * sx, 2.24, -0.2), 0.035, p["brass"], p["seam"])


def knee_patches(c: Canvas, fabric: Fabric, p: dict):
    lay(c, lambda f: is_part(f, *LEGS) and front(f) and (np.abs(np.abs(f.x) - 0.5) < 0.24) & (np.abs(f.y - 1.1) < 0.19),
        fabric, Look(outline=0.5, stitch=p["trouser_stitch"], stitch_inset=2))


def pocket_rag(c: Canvas, colour: RGB, dot: RGB):
    """A rag hanging out of the right back pocket."""
    lay(c, lambda f: f.part == "RightLeg" and f.side == "back" and (f.y < 1.86) & (f.y > 1.42)
        & (np.abs(f.x - 0.5) < 0.17 * (f.y - 1.42) / 0.44 + 0.02), dotted(colour, dot), Look(outline=0.5))


# ---------------------------------------------------------------- outlaws
GANG_RED = (150, 40, 34)  # every outlaw wears it somewhere, so players read the gang at a glance


def grime(c: Canvas, seed: int, spots=((0.4, 2.6, -0.5), (-0.5, 3.1, -0.5), (1.5, 2.5, -0.5), (-1.5, 2.8, 0.5),
                                       (0.2, 3.3, 0.5))):
    for i, spot in enumerate(spots):
        blotch(c, spot, 0.16, 0.84, seed + i)


def poncho(c: Canvas, fabric: Fabric, fringe: RGB, hem: float = 2.45, sleeve: float = 3.25):
    """A blanket poncho over the torso and the tops of the arms, pointed at the front
    and back, fringed all round the hem."""
    def hem_y(f):
        return hem - 0.13 * (1 - np.abs(f.x)) if f.part == "Torso" and f.side in ("front", "back") else (
            np.full(f.shape, hem if f.part == "Torso" else sleeve))

    def body(f):
        if f.side == "down" or f.part not in ("Torso",) + ARMS:
            return None
        return np.ones(f.shape, bool) if f.side == "up" else f.y >= hem_y(f)
    lay(c, body, fabric, Look(outline=0.5))
    lay(c, lambda f: f.part in ("Torso",) + ARMS and f.side in SIDES and (f.y < hem_y(f)) & (f.y >= hem_y(f) - 0.07)
        & ((around(f) / 0.05) % 1 < 0.5), plain(fringe, 0.05), Look(outline=0.7))
    mark(c, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x) < 0.8 * PX) & (f.y > 3.6), (40, 30, 24), 0.8)


def bandolier(c: Canvas, p: dict, width: float = 0.13, rounds: bool = True, flip: bool = False):
    """A cartridge belt slung from the left shoulder to the right hip, front and back
    (flip: the right shoulder to the left hip). rounds=False leaves a plain strap
    (a long gun's sling, a bag's strap)."""
    top, bottom = ((0.8, 4.0), (-0.8, 2.35)) if flip else ((-0.8, 4.0), (0.8, 2.35))

    def strap(f):
        if f.part != "Torso":
            return None
        if f.side == "up":
            return np.abs(f.x - top[0]) < width / 2
        if f.side in ("front", "back"):
            z = -0.5 if front(f) else 0.5
            return seg3(f, (top[0], top[1], z), (bottom[0], bottom[1], z))[0] < width / 2
        return None
    lay(c, strap, leather(p["belt"], 41), Look(outline=0.5))
    if not rounds:
        return
    for t in np.linspace(0.06, 0.94, 17):
        x, y = top[0] + (bottom[0] - top[0]) * t, top[1] + (bottom[1] - top[1]) * t
        mark(c, lambda f, x=x, y=y: f.part == "Torso" and front(f) and dist3(f, (x, y, -0.5)) < 0.028, p["brass"])


def chaps(c: Canvas, fabric: Fabric, p: dict, top: float = 1.98, hem: float = 1.06):
    """Leather chaps over the front and outer side of each leg, open at the crotch,
    fringed down the outer seam, studded."""
    def leg(f):
        if not is_part(f, *LEGS) or f.side in ("up", "down"):
            return None
        span = (f.y >= hem) & (f.y <= top)
        if front(f):
            return span & (np.abs(f.x) >= 0.12)
        if leg_outer(f):
            return span
        if f.side == "back":
            return span & (np.abs(f.x) >= 0.6)
        return None
    lay(c, leg, fabric, Look(outline=0.45, stitch=p["stitch"], stitch_inset=2, burn=0.12))
    lay(c, lambda f: leg_outer(f) and (f.z > 0.36) & (f.y >= hem - 0.04) & (f.y <= top) & ((f.y * 22) % 1 < 0.5),
        dim(fabric, 1.25), Look(outline=0.6))
    for y in (1.75, 1.42, 1.1):
        mark(c, lambda f, y=y: leg_outer(f) and dist3(f, (f.x.mean(), y, 0.22)) < 0.032, p["button"])


def armband(c: Canvas, colour: RGB, p: dict, arm: str = "LeftArm", y: float = 3.42):
    """A bandana knotted round the upper arm: a band all round, the knot and two
    tails on the outer side."""
    outer = "left" if arm == "LeftArm" else "right"
    lay(c, lambda f: f.part == arm and f.side in SIDES and (f.y >= y) & (f.y < y + 0.13),
        plain(colour, 0.03), Look(outline=0.5))
    for f_side_tail in (-1, 1):
        lay(c, lambda f, s=f_side_tail: f.part == arm and f.side == outer and (f.y < y + 0.02) & (f.y > y - 0.26)
            & (np.abs(f.z - s * (0.04 + 0.12 * (y - f.y))) < 0.035), plain(colour, 0.03), Look(outline=0.5))
    lay(c, lambda f: f.part == arm and f.side == outer and (np.hypot(f.z / 0.06, (f.y - y - 0.06) / 0.06) < 1),
        dim(plain(colour), 0.85), Look(outline=0.5))


def necktie(c: Canvas, colour: RGB, top: float = 3.92, bottom: float = 3.15):
    """A long tie: knot at the collar, the blade widening to a point."""
    lay(c, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x) < 0.05 - 0.012 * (top - f.y) / 0.08)
        & (f.y > top - 0.08) & (f.y <= top), dim(plain(colour), 0.85), Look(outline=0.5))
    lay(c, lambda f: f.part == "Torso" and front(f) and (f.y <= top - 0.08) & (f.y > bottom)
        & (np.abs(f.x) < np.minimum(0.035 + 0.04 * (top - f.y) / (top - bottom), (f.y - bottom) * 1.2)),
        plain(colour, 0.03), Look(outline=0.5))


def pocket_square(c: Canvas, colour: RGB, at=(-0.58, 3.36)):
    lay(c, lambda f: f.part == "Torso" and front(f) and (f.y >= at[1]) & (f.y < at[1] + 0.09)
        & (np.abs(f.x - at[0]) < 0.11 - (f.y - at[1]) * 0.9), plain(colour), Look(outline=0.5))
    mark(c, lambda f: f.part == "Torso" and front(f) and (np.abs(f.y - at[1]) < 0.7 * PX) & (np.abs(f.x - at[0]) < 0.14),
         (30, 26, 24), 0.9)


# ---------------------------------------------------------------- women's wear
def blouse(c: Canvas, fabric: Fabric, p: dict, collar: Optional[Fabric] = None, brooch: Optional[RGB] = None):
    """A high-collared blouse: long sleeves gathered at the shoulder, cuffs, pintucks."""
    def body(f):
        if f.side == "down":
            return None
        return f.y >= (WAIST if f.part == "Torso" else HAND)
    lay(c, body, fabric, Look(outline=0.6))
    for f in c.faces:  # the puffed tops of the sleeves catch the light
        if f.part in ARMS and f.side in SIDES:
            c.multiply(f, 1 + 0.09 * np.clip((f.y - 3.35) / 0.65, 0, 1))
    for sx in (1, -1):
        x = 1.5 * sx
        crease(c, (x - 0.3 * sx, 3.95, -0.5), (x - 0.1 * sx, 3.55, -0.5), ("front",), ARMS, depth=0.16)
        crease(c, (x + 0.25 * sx, 3.95, -0.5), (x + 0.1 * sx, 3.58, -0.5), ("front",), ARMS, depth=0.16)
        crease(c, (x - 0.3 * sx, 2.48, -0.5), (x + 0.3 * sx, 2.42, -0.5), ("front",), ARMS, depth=0.14)
        mark(c, lambda f, sx=sx: f.part == "Torso" and front(f) and (np.abs(f.x - 0.13 * sx) < 0.6 * PX)
             & (f.y > 3.25) & (f.y < 3.8), p["seam"], 0.35)
    lay(c, lambda f: is_part(f, *ARMS) and f.side in SIDES and (f.y >= HAND) & (f.y < HAND + 0.12),
        dim(fabric, 0.92), Look(outline=0.5))
    lay(c, lambda f: f.part == "Torso" and f.side in SIDES and (f.y > 3.84) & (np.abs(f.x) < 0.4 if f.side in
        ("front", "back") else True), collar or dim(fabric, 1.05), Look(outline=0.5))
    for y in np.arange(2.45, 3.8, 0.2):
        stud(c, (0.0, y, -0.5), 0.022, p["shirt_button"], p["seam"])
    if brooch:
        stud(c, (0.0, 3.9, -0.5), 0.045, brooch, p["seam"])


def long_skirt(shirt: Canvas, pants: Canvas, fabric: Fabric, p: dict, hem: float = 0.14, waist: float = 2.36,
               band: Optional[Fabric] = None):
    """A skirt from the waist to `hem`: on R6 it covers each leg all round (split between
    them like any R6 skirt). Its waistband goes on the Shirt so the blouse tucks in."""
    def body(f):
        if f.part == "Torso":
            if f.side == "up":
                return None
            return np.ones(f.shape, bool) if f.side == "down" else f.y < waist
        if f.side == "down":
            return None
        return np.ones(f.shape, bool) if f.side == "up" else f.y >= hem
    lay(pants, body, fabric, Look(outline=0.55))
    lay(pants, lambda f: is_part(f, *LEGS) and f.side in SIDES and (f.y >= hem) & (f.y < hem + 0.09),
        dim(fabric, 0.84), Look(outline=0.5))
    for leg, sx in (("RightLeg", 1), ("LeftLeg", -1)):
        for x, side, z in ((0.3, "front", -0.5), (0.72, "front", -0.5), (0.4, "back", 0.5), (0.75, "back", 0.5)):
            crease(pants, (x * sx, 1.95, z), (x * sx + 0.05 * sx, max(hem + 0.2, 0.3), z), (side,), (leg,), depth=0.12)
    lay(shirt, lambda f: f.part == "Torso" and f.side in SIDES and (f.y >= waist - 0.08) & (f.y < waist + 0.02),
        band or dim(fabric, 0.9), Look(outline=0.5))


def concho_belt(c: Canvas, p: dict, y0: float, y1: float, spacing: float = 0.25):
    """A leather belt set with silver concho discs all the way round."""
    lay(c, lambda f: f.part == "Torso" and f.side in SIDES and (f.y >= y0) & (f.y < y1),
        leather(p["belt"], 53), Look(outline=0.5))
    mid, ry = (y0 + y1) / 2, (y1 - y0) * 0.62
    for f_side in SIDES:
        def disc(f, f_side=f_side):
            if f.part != "Torso" or f.side != f_side:
                return None
            u = (around(f) / spacing) % 1 - 0.5
            return np.hypot(u * spacing / (ry * 1.25), (f.y - mid) / ry) < 1
        lay(c, disc, plain(p["silver"], 0.02), Look(outline=0.45))


def moccasins(c: Canvas, fabric: Fabric, p: dict, top: float = 1.02):
    """Knee-high wrapped moccasins: a folded cuff, a seam down the front, a row of
    silver buttons up the outer side, a pale rawhide sole."""
    def boot(f):
        if not is_part(f, *LEGS) or f.side == "up":
            return None
        return np.ones(f.shape, bool) if f.side == "down" else f.y < top
    lay(c, boot, fabric, Look(outline=0.5))
    lay(c, lambda f: is_part(f, *LEGS) and f.side in SIDES and (f.y >= top - 0.12) & (f.y < top),
        dim(fabric, 1.1), Look(outline=0.5))
    mark(c, lambda f: is_part(f, *LEGS) and front(f) and (np.abs(f.s - 0.5) < 0.6 * PX) & (f.y < top - 0.12),
         p["seam"], 0.5)
    for y in np.arange(0.22, top - 0.15, 0.15):
        mark(c, lambda f, y=y: leg_outer(f) and dist3(f, (f.x.mean(), y, -0.15)) < 0.03, p["silver"])
    mark(c, lambda f: is_part(f, *LEGS) and (f.side in SIDES) and (f.y < 0.04), p["rawhide"])
    mark(c, lambda f: is_part(f, *LEGS) and f.side == "down", p["rawhide"])


def necklace(c: Canvas, p: dict, top: float = 3.95, drop: float = 0.45, half: float = 0.3):
    """Silver beads with turquoise in a loop down the front, a crescent pendant at the bottom."""
    beads = 19
    for i in range(beads):
        t = i / (beads - 1)
        x = -half + 2 * half * t
        y = top - drop * (1 - (2 * t - 1) ** 2)
        colour, r = (p["turquoise"], 0.028) if i % 3 == 1 else (p["silver"], 0.018)
        mark(c, lambda f, x=x, y=y, r=r: f.part == "Torso" and front(f) and dist3(f, (x, y, -0.5)) < r, colour)
    cy = top - drop - 0.05
    mark(c, lambda f: f.part == "Torso" and front(f) and (np.abs(np.hypot(f.x, f.y - cy) - 0.06) < 0.016) & (f.y < cy),
         p["silver"])


# ---------------------------------------------------------------- bare skin (working men)
SKIN_SHADE = (60, 34, 24)
FRONT_Z, BACK_Z = -0.5, 0.5


def skin_stroke(c: Canvas, a, b, width: float, alpha: float, sides=("front",), parts=("Torso",)):
    """A soft shadow line over bare skin. It is see-through, so the body's own colour
    (any skin tone) shows under it."""
    a, b = np.array(a, float), np.array(b, float)
    shade = col(SKIN_SHADE)
    for f in c.faces:
        if f.part not in parts or f.side not in sides:
            continue
        d, t = seg3(f, a, b)
        g = np.exp(-(d / width) ** 2) * np.sin(np.pi * t) ** 0.5 * alpha
        if g.max() > 0.01:
            c.over(f, np.broadcast_to(shade, (*f.shape, 3)).copy(), g)


def bare_torso(c: Canvas):
    """A bare chest and arms: collarbones, chest, a lean stomach, shoulder blades and
    spine, all as faint shadow so the skin itself stays the body's colour."""
    for s in (1, -1):
        skin_stroke(c, (0.15 * s, 3.86, FRONT_Z), (0.75 * s, 3.93, FRONT_Z), 0.03, 0.22)
        skin_stroke(c, (0.04 * s, 3.2, FRONT_Z), (0.45 * s, 3.14, FRONT_Z), 0.045, 0.28)
        skin_stroke(c, (0.45 * s, 3.14, FRONT_Z), (0.86 * s, 3.46, FRONT_Z), 0.045, 0.28)
        skin_stroke(c, (0.62 * s, 2.95, FRONT_Z), (0.42 * s, 2.3, FRONT_Z), 0.035, 0.15)
        for y in (2.88, 2.62):
            skin_stroke(c, (0.06 * s, y, FRONT_Z), (0.3 * s, y + 0.02, FRONT_Z), 0.02, 0.15)
        skin_stroke(c, (0.3 * s, 3.78, BACK_Z), (0.36 * s, 3.08, BACK_Z), 0.04, 0.13, ("back",))  # shoulder blades
        skin_stroke(c, (0.36 * s, 3.1, BACK_Z), (0.66 * s, 3.04, BACK_Z), 0.04, 0.09, ("back",))
        arm = 1.5 * s
        skin_stroke(c, (arm - 0.3, 3.55, FRONT_Z), (arm + 0.3, 3.6, FRONT_Z), 0.04, 0.14, ("front",), ARMS)
        skin_stroke(c, (arm - 0.2, 2.95, FRONT_Z), (arm + 0.2, 2.95, FRONT_Z), 0.03, 0.12, ("front",), ARMS)
    skin_stroke(c, (0.0, 3.75, FRONT_Z), (0.0, 3.15, FRONT_Z), 0.025, 0.18)
    skin_stroke(c, (0.0, 3.05, FRONT_Z), (0.0, 2.3, FRONT_Z), 0.022, 0.16)
    skin_stroke(c, (0.0, 3.92, BACK_Z), (0.0, 2.3, BACK_Z), 0.03, 0.2, ("back",))
    mark(c, lambda f: f.part == "Torso" and front(f) and dist3(f, (0.0, 2.42, FRONT_Z)) < 0.025, SKIN_SHADE, 0.35)


def ketoh(c: Canvas, p: dict, arm: str = "LeftArm"):
    """A Dine bow guard: a leather wrist band with a silver plate on the outside."""
    outer = "left" if arm == "LeftArm" else "right"
    lay(c, lambda f: f.part == arm and f.side in SIDES and (f.y >= HAND) & (f.y < HAND + 0.24),
        leather(p["ketoh"], 61, 0.06), Look(outline=0.45, stitch=p["stitch"], stitch_inset=2))
    lay(c, lambda f: f.part == arm and f.side == outer and (np.hypot(f.z / 0.17, (f.y - HAND - 0.12) / 0.085) < 1),
        plain(p["silver"], 0.02), Look(outline=0.4))
    mark(c, lambda f: f.part == arm and f.side == outer and dist3(f, (f.x.mean(), HAND + 0.12, 0.0)) < 0.035,
         p["turquoise"])


# ---------------------------------------------------------------- more trades
def full_top(f: T.Face, hem: float = 2.0):
    """Torso from `hem` up and both arms to the wrist (a coat, robe or uniform closed all round)."""
    if f.side == "down":
        return None
    if f.part == "Torso":
        return f.y >= hem
    return f.y >= HAND if f.part in ARMS else None


def robe(shirt: Canvas, pants: Canvas, fabric: Fabric, p: dict):
    """A friar's habit from neck to ankle: a cord belt with knotted ends, a hood on the back."""
    lay(shirt, full_top, fabric, Look(outline=0.5))
    long_skirt(shirt, pants, fabric, p, hem=0.1, band=plain(p["cord"], 0.03))
    lay(pants, lambda f: f.part == "RightLeg" and front(f) and (np.abs(f.x - 0.32) < 0.025) & (f.y > 1.3),
        plain(p["cord"], 0.03), Look(outline=0.5))
    for y in (1.75, 1.52, 1.32):
        mark(pants, lambda f, y=y: f.part == "RightLeg" and front(f) and dist3(f, (0.32, y, -0.5)) < 0.04, p["cord"])
    lay(shirt, lambda f: f.part == "Torso" and f.side == "back" and (np.hypot(f.x / 0.46, (f.y - 3.62) / 0.36) < 1),
        dim(fabric, 0.9), Look(outline=0.45))


def uniform_jacket(c: Canvas, fabric: Fabric, trim: RGB, p: dict, buttons: int = 5):
    """A cavalry blouse buttoned to the throat: standing collar and cuffs in the arm's colour."""
    lay(c, full_top, fabric, Look(outline=0.5))
    lay(c, lambda f: f.part == "Torso" and f.side in SIDES and f.y >= 3.86, plain(trim, 0.02), Look(outline=0.5))
    lay(c, lambda f: is_part(f, *ARMS) and f.side in SIDES and (f.y >= HAND) & (f.y < HAND + 0.1), plain(trim, 0.02),
        Look(outline=0.5))
    mark(c, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x) < 0.6 * PX) & (f.y < 3.86), p["seam"], 0.7)
    for y in np.linspace(2.4, 3.72, buttons):
        stud(c, (0.0, y, -0.5), 0.032, p["brass"], p["seam"])
    lay(c, lambda f: f.part == "Torso" and f.side in SIDES and (f.y >= 2.2) & (f.y < 2.34), leather((30, 26, 24), 71),
        Look(outline=0.5))
    lay(c, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x) < 0.12) & (f.y >= 2.18) & (f.y < 2.36),
        plain(p["brass"]), Look(outline=0.5))


def side_stripe(c: Canvas, colour: RGB, width: float = 0.07, bottom: float = 0.3):
    """A stripe down the outside of each trouser leg (cavalry yellow)."""
    lay(c, lambda f: leg_outer(f) and (np.abs(f.s - 0.5) < width / 2) & (f.y >= bottom), plain(colour, 0.02),
        Look(outline=0.6))


def shoulder_boards(c: Canvas, colour: RGB):
    lay(c, lambda f: f.part == "Torso" and f.side == "up" and (np.abs(np.abs(f.x) - 0.76) < 0.14) & (np.abs(f.z) < 0.2),
        plain(colour), Look(outline=0.45))
    lay(c, lambda f: f.part == "Torso" and front(f) and (np.abs(np.abs(f.x) - 0.76) < 0.14) & (f.y > 3.93),
        plain(colour), Look(outline=0.45))


def sash(c: Canvas, colour: RGB, y0: float = 2.16, y1: float = 2.46):
    """A wide sash round the waist, knotted on the left hip with two ends."""
    lay(c, lambda f: f.part == "Torso" and f.side in SIDES and (f.y >= y0) & (f.y < y1), plain(colour, 0.04),
        Look(outline=0.5))
    for f_dz in (-0.12, 0.12):
        lay(c, lambda f, dz=f_dz: f.part == "Torso" and f.side == "left" and (np.abs(f.z - dz) < 0.06) & (f.y >= 2.0)
            & (f.y < y0), dim(plain(colour), 0.85), Look(outline=0.5))


def bolero(c: Canvas, fabric: Fabric, trim: RGB):
    """A short open jacket ending above the waist, its edges and cuffs worked in silver."""
    def jacket(f):
        if f.side == "down":
            return None
        if f.part == "Torso":
            if front(f):
                return (np.abs(f.x) >= 0.28 + 0.1 * np.clip((3.9 - f.y) / 0.9, 0, 1)) & (f.y >= 2.95)
            return f.y >= (2.7 if f.side == "back" else 2.95)
        return f.y >= HAND + 0.12 if f.part in ARMS else None
    lay(c, jacket, fabric, Look(outline=0.45, stitch=trim, stitch_inset=2))
    for y in np.arange(3.05, 3.85, 0.13):
        for sx in (1, -1):
            edge_x = 0.28 + 0.1 * np.clip((3.9 - y) / 0.9, 0, 1) + 0.05
            mark(c, lambda f, x=sx * edge_x, y=y: f.part == "Torso" and front(f) and dist3(f, (x, y, -0.5)) < 0.022, trim)


def side_buttons(c: Canvas, colour: RGB, y0: float = 0.4, y1: float = 1.9, step: float = 0.16):
    for y in np.arange(y0, y1, step):
        mark(c, lambda f, y=y: leg_outer(f) and dist3(f, (f.x.mean(), y, 0.0)) < 0.028, colour)


def gloves(c: Canvas, colour: RGB):
    lay(c, lambda f: is_part(f, *ARMS) and (f.side == "down" or (f.side in SIDES and f.y < HAND)),
        plain(colour, 0.03), Look(outline=0.6))


def tape_measure(c: Canvas, colour: RGB, p: dict):
    """A tailor's tape hung round the neck, both ends down the front, marked every inch."""
    def tape(f):
        if f.part != "Torso":
            return None
        if front(f):
            return (np.abs(np.abs(f.x) - 0.26) < 0.04) & (f.y > 3.0)
        if f.side == "up":
            return np.abs(np.abs(f.x) - 0.3) < 0.04
        return (f.y > 3.88) & (np.abs(f.x) < 0.34) if f.side == "back" else None
    lay(c, tape, plain(colour, 0.02), Look(outline=0.55))
    for y in np.arange(3.05, 3.95, 0.06):
        mark(c, lambda f, y=y: f.part == "Torso" and front(f) and (np.abs(np.abs(f.x) - 0.26) < 0.04)
             & (np.abs(f.y - y) < 0.5 * PX), p["seam"], 0.7)


def card_in_cuff(c: Canvas):
    """An ace peeking out of the right cuff."""
    lay(c, lambda f: f.part == "RightArm" and front(f) and (np.abs(f.x - 1.62) < 0.05) & (f.y > 2.22) & (f.y < 2.36),
        plain((246, 244, 236), 0.01), Look(outline=0.5))
    mark(c, lambda f: f.part == "RightArm" and front(f) and dist3(f, (1.62, 2.3, -0.5)) < 0.018, (170, 30, 30))


def fringe_band(c: Canvas, colour: RGB, mask_fn: MaskFn, across: bool):
    """Buckskin fringe: thin strands inside the band, running down (across=False) or out (across=True)."""
    def strands(f):
        m = mask_fn(f)
        if m is None:
            return None
        u = (f.y * 22) % 1 if across else (around(f) * 20) % 1
        return np.asarray(m, bool) & (u < 0.5)
    lay(c, strands, plain(colour, 0.04), Look(outline=0.7))


def coat_pockets(c: Canvas, fabric: Fabric, spots, size=(0.2, 0.16)):
    for x, y in spots:
        lay(c, lambda f, x=x, y=y: f.part == "Torso" and front(f) and (np.abs(f.x - x) < size[0] / 2)
            & (np.abs(f.y - y) < size[1] / 2), dim(fabric, 0.86), Look(outline=0.45, stitch=(150, 130, 100), stitch_inset=2))


def knickers(pants: Canvas, fabric: Fabric, stockings: RGB, p: dict, knee: float = 1.0):
    """A boy's knee breeches, buckled under the knee, and wool stockings to the shoes."""
    trousers(pants, fabric, p, bottom=knee, rise=WAIST)
    lay(pants, lambda f: is_part(f, *LEGS) and f.side in SIDES and (f.y >= knee) & (f.y < knee + 0.08),
        dim(fabric, 0.85), Look(outline=0.5))
    lay(pants, lambda f: is_part(f, *LEGS) and f.side in SIDES and (f.y < knee) & (f.y >= 0.2),
        plain(stockings, 0.05), Look(outline=0.6))


def buffalo(base: RGB, dark: RGB, period: float = 0.4) -> Fabric:
    """Buffalo check: big even blocks of the colour and black, darkest where they cross."""
    def fill(f, rng):
        u = ((around(f) / period) % 1 < 0.5).astype(float)
        v = ((height(f) / period) % 1 < 0.5).astype(float)
        k = ((u + v) / 2)[..., None]
        c = col(base) * (1 - k) + col(dark) * k
        return c * (1 + 0.04 * rng.standard_normal(f.shape))[..., None]
    return fill


def tweed(base: RGB, fleck: RGB, share: float = 0.06) -> Fabric:
    """Tweed: a coarse grain with flecks of a second colour."""
    def fill(f, rng):
        c = _grain(f, rng, base, 0.06)
        on = rng.random(f.shape) < share
        c[on] = c[on] * 0.4 + col(fleck) * 0.6
        return c
    return fill


def corduroy(base: RGB, period: float = 0.05) -> Fabric:
    """Corduroy: soft ribs running down the garment."""
    def fill(f, rng):
        c = _grain(f, rng, base, 0.03)
        rib = 0.5 + 0.5 * np.cos(2 * np.pi * around(f) / period)
        return c * (0.9 + 0.12 * rib)[..., None]
    return fill


def figured(base: RGB, figure: RGB, spacing: float = 0.16) -> Fabric:
    """A figured silk for a fancy waistcoat: small diamonds, a dot between them, half-drop repeat."""
    def fill(f, rng):
        c = _grain(f, rng, base, 0.02)
        u, v = around(f) / spacing, height(f) / spacing
        v = v + 0.5 * (np.floor(u) % 2)
        du, dv = np.abs((u % 1) - 0.5), np.abs((v % 1) - 0.5)
        c[(du + dv) * spacing < 0.035] = col(figure)
        c[np.hypot(0.5 - du, 0.5 - dv) * spacing < 0.012] = col(figure)
        return c
    return fill


def henley(c: Canvas, fabric: Fabric, p: dict):
    """A wool union-suit top worn as a shirt: long sleeves to ribbed cuffs, a round neck, three buttons."""
    def neck(f):
        return np.hypot(f.x / 0.3, (f.y - 4.0) / 0.16) < 1

    def body(f):
        if f.side == "down":
            return None
        if f.part == "Torso":
            return (f.y >= WAIST) & ~(neck(f) if front(f) else np.zeros(f.shape, bool))
        return f.y >= HAND
    lay(c, body, fabric, Look(outline=0.6))
    lay(c, lambda f: f.part == "Torso" and front(f) and (np.abs(np.hypot(f.x / 0.3, (f.y - 4.0) / 0.16) - 1.08) < 0.08),
        dim(fabric, 0.86), Look(outline=0.5))
    lay(c, lambda f: is_part(f, *ARMS) and f.side in SIDES and (f.y >= HAND) & (f.y < HAND + 0.13), dim(fabric, 0.88),
        Look(outline=0.5))
    mark(c, lambda f: is_part(f, *ARMS) and f.side in SIDES and (f.y >= HAND) & (f.y < HAND + 0.13)
         & ((around(f) / 0.045) % 1 < 0.3), p["seam"], 0.3)
    mark(c, lambda f: f.part == "Torso" and front(f) and (np.abs(np.abs(f.x) - 0.06) < 0.6 * PX) & (f.y > 3.42)
         & (f.y < 3.84), p["seam"], 0.6)
    for y in (3.52, 3.64, 3.76):
        stud(c, (0.0, y, -0.5), 0.026, p["shirt_button"], p["seam"])
    for sx in (1, -1):
        crease(c, (1.5 * sx - 0.3 * sx, 3.0, -0.5), (1.5 * sx + 0.3 * sx, 2.9, -0.5), ("front",), ARMS, depth=0.16)


def oversleeves(c: Canvas, colour: RGB, top: float = 3.05):
    """Black cotton sleeve protectors from the wrist to above the elbow, gathered at both ends."""
    lay(c, lambda f: is_part(f, *ARMS) and f.side in SIDES and (f.y >= HAND) & (f.y < top), plain(colour, 0.03),
        Look(outline=0.6))
    for y in (HAND + 0.05, top - 0.05):
        mark(c, lambda f, y=y: is_part(f, *ARMS) and f.side in SIDES and (np.abs(f.y - y) < 0.04)
             & ((around(f) / 0.05) % 1 < 0.3), tone(colour, 1.8), 0.5)


def cravat(c: Canvas, colour: RGB, pin: RGB, y: float = 3.95):
    """A puffed silk cravat filling the open collar, a stickpin through it."""
    def shape(f):
        if f.part != "Torso" or not front(f):
            return None
        widen = 0.12 + 0.05 * np.clip((y - f.y) / 0.25, 0, 1)
        return (np.abs(f.x) < widen) & (f.y <= y) & (f.y > y - 0.46 + 0.6 * np.abs(f.x))
    lay(c, shape, plain(colour, 0.03), Look(outline=0.5))
    for sx in (1, -1):
        crease(c, (0.1 * sx, y - 0.04, -0.5), (0.02 * sx, y - 0.32, -0.5), ("front",), ("Torso",), width=0.015, depth=0.25)
    stud(c, (0.0, y - 0.18, -0.5), 0.026, pin, (40, 30, 24))


def pincushion(c: Canvas, p: dict, arm: str = "LeftArm"):
    """A tailor's pincushion strapped to the wrist, stuck with pins."""
    outer = "left" if arm == "LeftArm" else "right"
    lay(c, lambda f: f.part == arm and f.side in SIDES and (f.y >= HAND + 0.03) & (f.y < HAND + 0.09),
        plain(p["band"], 0.03), Look(outline=0.5))
    cy = HAND + 0.07
    lay(c, lambda f: f.part == arm and f.side == outer and (np.hypot(f.z / 0.15, (f.y - cy) / 0.12) < 1),
        plain(p["cushion"], 0.04), Look(outline=0.45))
    for dz, dy, head in ((-0.06, 0.04, (40, 60, 140)), (0.02, 0.07, (236, 230, 210)), (0.07, 0.0, (40, 120, 60)),
                         (-0.02, -0.04, (220, 190, 60)), (0.05, -0.06, (40, 60, 140))):
        mark(c, lambda f, dz=dz, dy=dy: f.part == arm and f.side == outer and dist3(f, (f.x.mean(), cy + dy, dz)) < 0.018,
             head)


def scissors(c: Canvas, at, colour: RGB, part: str = "RightLeg"):
    """Shears in a pocket: the two finger rings sticking up out of it."""
    x, y = at
    for dx in (-0.045, 0.045):
        mark(c, lambda f, dx=dx: f.part == part and front(f) and (np.abs(dist3(f, (x + dx, y, -0.5)) - 0.038) < 0.012),
             colour)
    mark(c, lambda f: f.part == part and front(f) and (np.abs(f.x - x) < 0.02) & (f.y < y - 0.03) & (f.y > y - 0.09),
         colour)


def news_bag(shirt: Canvas, pants: Canvas, p: dict):
    """A newsboy's canvas bag: the strap from the left shoulder to the right hip, the bag on the
    right hip with folded papers standing out of it."""
    bandolier(shirt, {**p, "belt": p["strap"]}, width=0.1, rounds=False)
    bag = plain(p["bag"], 0.04)
    look = Look(outline=0.5, stitch=p["trouser_stitch"], stitch_inset=2)

    def papers(f):
        if f.part == "Torso" and front(f):
            return (f.x > 0.36) & (f.x < 0.9) & (f.y < 2.1)
        if f.part == "RightLeg" and front(f):
            return (f.x > 0.36) & (f.x < 0.9) & (f.y >= 1.85)
        return None
    for sheet in (shirt, pants):
        lay(sheet, papers, plain(p["papers"], 0.02), Look(outline=0.6))
        for y in (1.93, 1.99, 2.05):
            mark(sheet, lambda f, y=y: papers(f) is not None and (np.abs(f.y - y) < 0.6 * PX) & (f.x > 0.42)
                 & (f.x < 0.84), p["print"], 0.7)
    lay(pants, lambda f: f.part == "RightLeg" and ((front(f) & (f.x > 0.28)) if f.side == "front" else
                                                   (f.z < 0.1) if f.side == "right" else False)
        & (f.y > 1.3) & (f.y < 1.95), bag, look)


def gauntlets(c: Canvas, fabric: Fabric, p: dict, top: float = 2.62):
    """Leather gauntlets: the hand and a flared cuff halfway to the elbow."""
    lay(c, lambda f: is_part(f, *ARMS) and (f.side == "down" or (f.side in SIDES and f.y < top)), fabric,
        Look(outline=0.45, burn=0.1))
    mark(c, lambda f: is_part(f, *ARMS) and f.side in SIDES and np.abs(f.y - HAND) < 0.6 * PX, p["seam"], 0.6)
    mark(c, lambda f: is_part(f, *ARMS) and f.side in SIDES and (np.abs(f.y - (top - 0.05)) < 0.6 * PX) & dashes(f),
         p["stitch"], 0.7)


def fleece_collar(c: Canvas, colour: RGB, seed: int):
    """A sheepskin collar turned down over the shoulders of a coat."""
    def collar(f):
        if f.part != "Torso":
            return None
        if f.side == "up":
            return np.ones(f.shape, bool)
        if front(f):
            return (np.abs(f.x) >= coat_opening(f.y) - 0.02) & (np.abs(f.x) < coat_opening(f.y) + 0.24) & (f.y > 3.5)
        return f.y > 3.72
    lay(c, collar, leather(colour, seed, 0.14), Look(outline=0.55))


def sandals(c: Canvas, colour: RGB):
    """Leather sandals on bare feet: the sole and a strap over the toes."""
    mark(c, lambda f: is_part(f, *LEGS) and f.side in SIDES and (f.y < 0.035), colour)
    mark(c, lambda f: is_part(f, *LEGS) and f.side == "down", colour)
    mark(c, lambda f: is_part(f, *LEGS) and f.side in SIDES and (np.abs(f.y - 0.075) < 0.022), colour)


def cross_pendant(c: Canvas, p: dict, y: float = 3.1):
    """A plain wooden cross on a cord round the neck."""
    for sx in (1, -1):
        mark(c, lambda f, sx=sx: f.part == "Torso" and front(f) and
             (seg3(f, (0.3 * sx, 4.0, -0.5), (0.0, y + 0.13, -0.5))[0] < 0.7 * PX), p["cord"])
    lay(c, lambda f: f.part == "Torso" and front(f) and (((np.abs(f.x) < 0.025) & (np.abs(f.y - y) < 0.12))
        | ((np.abs(f.x) < 0.08) & (np.abs(f.y - y - 0.04) < 0.025))), plain(p["wood"], 0.04), Look(outline=0.5))


def running_iron(c: Canvas, colour: RGB):
    """A rustler's running iron (a bare branding rod) pushed through the belt on the left hip."""
    mark(c, lambda f: f.part == "LeftLeg" and f.side == "left" and (np.abs(f.z + 0.12) < 0.025) & (f.y > 1.25)
         & (f.y < 2.0), colour)
    mark(c, lambda f: f.part == "LeftLeg" and f.side == "left" and (np.abs(dist3(f, (-1.0, 1.25, -0.04)) - 0.07) < 0.022)
         & (f.y < 1.25), colour)


def stained_hands(c: Canvas, colour: RGB = (60, 44, 36)):
    """A photographer's hands, browned in spots by the silver bath."""
    for spot in ((1.6, 2.1, -0.5), (1.35, 2.05, -0.5), (-1.55, 2.12, -0.5), (-1.4, 2.04, -0.5), (1.7, 2.15, 0.5)):
        mark(c, lambda f, spot=spot: is_part(f, *ARMS) and f.side in SIDES and (dist3(f, spot) < 0.06), colour, 0.4)


def coat_facing(shirt: Canvas, pants: Canvas, colour: RGB, hem: float, width: float = 0.07):
    """A long_coat's lining showing as a strip down both front edges."""
    lay(shirt, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x) >= coat_opening(f.y))
        & (np.abs(f.x) < coat_opening(f.y) + width), plain(colour, 0.03), Look(outline=0.5))
    lay(pants, lambda f: is_part(f, *LEGS) and front(f) and (np.abs(f.x) >= 0.3) & (np.abs(f.x) < 0.3 + width)
        & (f.y >= hem), plain(colour, 0.03), Look(outline=0.5))


def pocket_watch(c: Canvas, at, metal: RGB, dial: RGB = (240, 234, 220)):
    """A pocket watch showing at a pocket's mouth: the case, the dial, two hands."""
    x, y = at
    stud(c, (x, y, -0.5), 0.055, metal, (40, 30, 24))
    mark(c, lambda f: f.part == "Torso" and front(f) and dist3(f, (x, y, -0.5)) < 0.036, dial)
    mark(c, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x - x) < 0.6 * PX) & (f.y > y) & (f.y < y + 0.026),
         (30, 26, 24))
    mark(c, lambda f: f.part == "Torso" and front(f) and (np.abs(f.y - y) < 0.6 * PX) & (f.x > x) & (f.x < x + 0.02),
         (30, 26, 24))


def spats(c: Canvas, colour: RGB, p: dict, top: float = 0.34):
    """Cloth spats over the shoes, buttoned up the outer side."""
    lay(c, lambda f: is_part(f, *LEGS) and f.side in SIDES and (f.y >= 0.11) & (f.y < top), plain(colour, 0.02),
        Look(outline=0.55))
    for y in (0.17, 0.24, 0.3):
        mark(c, lambda f, y=y: leg_outer(f) and dist3(f, (f.x.mean(), y, -0.2)) < 0.018, p["seam"])


def wool_socks(c: Canvas, colour: RGB, stripe: RGB, bottom: float, top: float):
    """Thick wool socks showing between the boots and the cut-off trouser legs, a stripe round the top."""
    lay(c, lambda f: is_part(f, *LEGS) and f.side in SIDES and (f.y >= bottom) & (f.y < top), plain(colour, 0.05),
        Look(outline=0.6))
    mark(c, lambda f: is_part(f, *LEGS) and f.side in SIDES and (f.y >= top - 0.05) & (f.y < top - 0.02), stripe)


def pouch(c: Canvas, part: str, centre, size, fabric: Fabric, tie: RGB):
    """A small drawstring pouch hanging on the front of a leg (a gold poke, a possibles bag)."""
    x, y = centre
    w, h = size
    lay(c, lambda f: f.part == part and front(f) and (np.hypot((f.x - x) / (w / 2), np.maximum(f.y - y, 0) / (h * 0.3)
        + np.maximum(y - f.y, 0) / (h * 0.7)) < 1), fabric, Look(outline=0.5, burn=0.1))
    mark(c, lambda f: f.part == part and front(f) and (np.abs(f.y - y - 0.2 * h) < 0.012) & (np.abs(f.x - x) < w * 0.35),
         tie)


def apron_bib(shirt: Canvas, fabric: Fabric, p: dict, look: Look, top: float = 3.5):
    """The bib of a pinafore apron and its straps over the shoulders, crossed at the back."""
    def bib(f):
        if f.part != "Torso":
            return None
        if front(f):
            half = 0.42 + 0.1 * np.clip((2.9 - f.y) / 0.6, 0, 1)
            straps = (np.abs(np.abs(f.x) - 0.38) < 0.045) & (f.y >= top - 0.04)
            return ((np.abs(f.x) <= half) & (f.y <= top) & (f.y >= 2.0)) | straps
        if f.side == "up":
            return np.abs(np.abs(f.x) - 0.38) < 0.045
        if f.side == "back":
            centre = 0.38 - 0.76 * (4.0 - f.y) / 1.6
            return ((np.abs(f.x - centre) < 0.045) | (np.abs(f.x + centre) < 0.045)) & (f.y >= 2.4)
        return None
    lay(shirt, bib, fabric, look)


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
    # The sheriff: a duster over a black waistcoat, string tie, the star on the coat.
    "sheriff": Outfit("sheriff", {
        "shirt": (232, 224, 204), "vest": (34, 32, 32), "tie": (24, 22, 22), "tie_tip": (190, 192, 198),
        "coat": (70, 52, 40), "coat_button": (40, 32, 28), "star": (204, 206, 212),
        "trousers": (74, 70, 66), "boots": (52, 34, 24)}),
    "sheriff_b": Outfit("sheriff", {
        "shirt": (226, 216, 194), "vest": (54, 40, 32), "tie": (30, 26, 24), "tie_tip": (206, 166, 92),
        "coat": (112, 106, 96), "coat_button": (60, 54, 48), "star": (214, 172, 92),
        "trousers": (96, 78, 58), "boots": (70, 43, 28)}),
    # The general store clerk: shirt sleeves and garters, waistcoat and watch chain, a long shop apron.
    "clerk": Outfit("clerk", {
        "shirt": (238, 234, 224), "garter": (30, 28, 28), "garter_clasp": (190, 192, 198),
        "vest": (52, 74, 58), "chain": (214, 172, 92), "tie": (28, 26, 26),
        "apron": (214, 204, 180), "apron_stitch": (170, 156, 128), "trousers": (86, 84, 82), "shoes": (30, 27, 25)}),
    "clerk_b": Outfit("clerk", {
        "shirt": (236, 230, 216), "garter": (130, 30, 28), "garter_clasp": (206, 166, 92),
        "vest": (110, 40, 38), "chain": (206, 206, 212), "tie": (34, 30, 30),
        "apron": (236, 232, 222), "apron_stitch": (190, 182, 166), "trousers": (60, 56, 52), "shoes": (40, 30, 24)}),
    # The saddler: rolled sleeves, leather wrist cuffs, braces, a leather apron of tools.
    "saddler": Outfit("saddler", {
        "shirt": (118, 138, 162), "suspenders": (58, 38, 26), "cuffs": (96, 60, 36),
        "apron": (104, 66, 40), "apron_stitch": (200, 160, 110), "trousers": (148, 124, 88),
        "boots": (76, 50, 32), "lace": (40, 30, 24), "handle": (150, 104, 60)}),
    "saddler_b": Outfit("saddler", {
        "shirt": (150, 66, 50), "suspenders": (34, 26, 22), "cuffs": (70, 46, 30),
        "apron": (64, 42, 30), "apron_stitch": (176, 140, 96), "trousers": (92, 84, 70),
        "boots": (58, 40, 28), "lace": (30, 24, 20), "handle": (150, 104, 60)}),
    # The farmer: bib overalls over a work shirt, patched knees, a rag in the back pocket.
    "farmer": Outfit("farmer", {
        "shirt": (170, 82, 64), "overalls": (70, 92, 124), "patch": (104, 126, 152),
        "rag": (164, 40, 34), "rag_dot": (240, 226, 200), "boots": (92, 62, 40), "lace": (40, 30, 24)}),
    "farmer_b": Outfit("farmer", {
        "shirt": (126, 144, 170), "overalls": (128, 98, 62), "patch": (156, 126, 84),
        "rag": (52, 92, 120), "rag_dot": (230, 222, 200), "boots": (70, 48, 32), "lace": (34, 26, 20)}),
    # The bartender: striped waistcoat, bow tie, garters, a long white bar apron tied high.
    "bartender": Outfit("bartender", {
        "shirt": (240, 238, 232), "garter": (150, 30, 30), "garter_clasp": (200, 202, 208),
        "vest": (96, 28, 34), "stripe": (34, 20, 22), "chain": (214, 172, 92), "tie": (24, 22, 22),
        "apron": (240, 238, 232), "trousers": (40, 38, 38), "shoes": (24, 22, 22)}),
    "bartender_b": Outfit("bartender", {
        "shirt": (236, 232, 222), "garter": (40, 36, 34), "garter_clasp": (206, 166, 92),
        "vest": (40, 70, 56), "stripe": (20, 36, 28), "chain": (206, 206, 212), "tie": (30, 26, 24),
        "apron": (226, 218, 198), "trousers": (66, 56, 48), "shoes": (36, 28, 22)}),
    # Outlaws for the quest (user, 2026-12-04: "stop bandits and gunslingers and gangsters").
    # Three bandits, one per place the bandana goes (user, 2026-12-04: "one with the mask,
    # one with the bandana around the neck, and one with it around their arm").
    "bandit": Outfit("bandit", {
        "style": "poncho", "bandana": "mask", "shirt": (150, 132, 108), "trousers": (112, 92, 66),
        "boots": (60, 40, 28), "poncho": ((120, 64, 40), (64, 40, 28), (176, 150, 110), GANG_RED, (64, 40, 28)),
        "fringe": (176, 150, 110)}),
    "bandit_b": Outfit("bandit", {
        "style": "chaps", "bandana": "neck", "shirt": (96, 88, 80), "vest": (54, 40, 30), "chaps": (98, 64, 40),
        "trousers": (80, 72, 62), "boots": (52, 34, 24)}),
    "bandit_c": Outfit("bandit", {
        "style": "duster", "bandana": "arm", "shirt": (120, 110, 96), "coat": (138, 118, 88),
        "coat_button": (60, 48, 36), "trousers": (70, 62, 54), "boots": (58, 38, 26)}),
    "gunslinger": Outfit("gunslinger", {
        "shirt": (36, 34, 36), "shirt_dark": (20, 20, 22), "vest": (24, 22, 22), "button": (200, 202, 208),
        "trousers": (60, 58, 60), "boots": (30, 24, 20)}),
    "gunslinger_b": Outfit("gunslinger", {
        "shirt": (92, 86, 78), "shirt_dark": (60, 56, 50), "vest": (98, 70, 46),
        "trousers": (72, 60, 50), "boots": (60, 40, 28)}),
    "gangster": Outfit("gangster", {
        "shirt": (238, 234, 226), "suit": (54, 52, 56), "vest": (40, 38, 42), "chain": (200, 202, 208),
        "coat_button": (30, 28, 30), "trousers": (54, 52, 56), "shoes": (24, 22, 22)}),
    "gangster_b": Outfit("gangster", {
        "shirt": (232, 226, 210), "suit": (86, 72, 58), "vest": (60, 48, 38), "chain": (214, 172, 92),
        "coat_button": (44, 34, 28), "trousers": (86, 72, 58), "shoes": (40, 30, 24)}),
    # Women of the town and the trail (user, 2026-12-04: "a few women npcs, maybe a waitress ... a pioneer one").
    "waitress": Outfit("waitress", {
        "dress": (30, 30, 36), "apron": (244, 242, 236), "apron_stitch": (206, 202, 192), "shoes": (24, 22, 22)}),
    "waitress_b": Outfit("waitress", {
        "dress": (52, 66, 96), "apron": (244, 242, 236), "apron_stitch": (206, 202, 192), "shoes": (30, 26, 24)}),
    "pioneer": Outfit("pioneer", {
        "dress": (92, 112, 150), "flower": (232, 222, 196), "leaf": (150, 60, 50),
        "apron": (226, 216, 192), "apron_stitch": (178, 164, 136), "shoes": (70, 48, 32)}),
    "pioneer_b": Outfit("pioneer", {
        "dress": (128, 84, 60), "flower": (230, 214, 180), "leaf": (70, 96, 70),
        "apron": (220, 212, 192), "apron_stitch": (170, 156, 130), "shoes": (54, 38, 26)}),
    "teacher": Outfit("teacher", {
        "shirt": (238, 234, 226), "brooch": (206, 166, 92), "skirt": (52, 64, 54), "band": (36, 30, 26),
        "shoes": (30, 26, 24)}),
    "cowgirl": Outfit("cowgirl", {
        "shirt": (164, 48, 40), "vest": (120, 84, 52), "skirt": (150, 118, 80), "boots": (70, 43, 28)}),
    # The chapel, the jail and the railway (user, 2026-12-04: "preacher, deputy, train
    # station worker / conductor that checks out tickets in a train").
    "preacher": Outfit("preacher", {
        "shirt": (236, 232, 224), "vest": (24, 22, 22), "tie": (20, 18, 18), "tie_tip": (190, 192, 198),
        "coat": (30, 28, 30), "coat_button": (20, 18, 18), "trousers": (32, 30, 32), "shoes": (20, 18, 18)}),
    "deputy": Outfit("deputy", {
        "shirt": (118, 138, 162), "vest": (92, 62, 40), "star": (204, 206, 212), "neckerchief": (196, 170, 120),
        "trousers": (96, 84, 70), "boots": (70, 43, 28)}),
    "conductor": Outfit("conductor", {
        "shirt": (238, 234, 226), "tie": (24, 22, 26), "vest": (34, 40, 60), "chain": (214, 172, 92),
        "jacket": (36, 44, 66), "coat_button": (204, 162, 86), "braid": (214, 176, 96), "punch": (196, 198, 204),
        "shoes": (22, 20, 20)}),
    # Native Americans as people of the territory with their own trades, dressed after
    # 1880s Dine (Navajo) clothing; no headdresses, war paint or caricature.
    "scout": Outfit("scout", {
        "shirt": (150, 52, 42), "flower": (232, 214, 180), "leaf": (40, 40, 60), "vest": (110, 76, 48),
        "trousers": (76, 66, 56), "moccasin": (176, 140, 100), "silver": (200, 202, 208),
        "rawhide": (214, 196, 160)}),
    "weaver": Outfit("weaver", {
        "blouse": (84, 40, 74), "shirt_button": (204, 206, 212), "silver": (204, 206, 212),
        "turquoise": (64, 170, 170), "skirt": (176, 92, 60), "shoes": (170, 130, 92)}),
    # Working men stripped to the waist for hot work (user agreed 2026-12-04: shirtless
    # because of the job, never because of who they are).
    "horse_breaker": Outfit("horse_breaker", {
        "trousers": (96, 84, 70), "ketoh": (92, 60, 38), "silver": (204, 206, 212), "turquoise": (64, 170, 170),
        "moccasin": (176, 140, 100), "rawhide": (214, 196, 160)}),
    "forge_smith": Outfit("forge_smith", {
        "apron": (82, 52, 32), "apron_stitch": (176, 140, 96), "cuffs": (64, 42, 28), "trousers": (60, 56, 52),
        "boots": (54, 38, 26), "lace": (30, 24, 20), "pencil": (206, 164, 62), "handle": (140, 96, 56)}),
    "miner": Outfit("miner", {
        "suspenders": (60, 40, 28), "trousers": (120, 102, 76), "patch": (96, 82, 62), "boots": (70, 48, 32),
        "lace": (34, 26, 20)}),
    # The trades batch (user, 2026-12-05). Shopkeepers for the town screens.
    "doctor": Outfit("doctor", {
        "shirt": (238, 234, 224), "vest": (70, 58, 50), "chain": (214, 172, 92), "tie": (24, 22, 22),
        "coat": (92, 86, 78), "fleck": (150, 140, 118), "pencil": (206, 164, 62), "trousers": (58, 56, 58),
        "shoes": (24, 22, 22)}),
    "banker": Outfit("banker", {
        "shirt": (240, 238, 232), "vest": (150, 146, 140), "button": (90, 86, 82), "chain": (222, 180, 92),
        "tie": (110, 30, 44), "pin": (236, 232, 220), "coat": (34, 32, 36), "coat_button": (24, 22, 24),
        "trousers": (70, 68, 72), "stripe": (150, 148, 152), "shoes": (22, 20, 20), "spats": (196, 192, 184)}),
    "tailor": Outfit("tailor", {
        "blouse": (120, 52, 72), "collar": (240, 236, 226), "brooch": (206, 166, 92), "skirt": (48, 50, 64),
        "band": (30, 30, 36), "shoes": (30, 26, 24), "apron": (214, 200, 170), "apron_stitch": (160, 144, 118),
        "steel": (196, 198, 204), "tape": (226, 196, 90), "cushion": (176, 44, 40)}),
    "stable_master": Outfit("stable_master", {
        "shirt": (204, 194, 168), "stripe": (120, 84, 60), "vest": (88, 58, 40), "bandana": (60, 84, 120),
        "bandana_dot": (230, 222, 200), "gloves": (176, 140, 96), "trousers": (92, 84, 72), "boots": (66, 44, 30),
        "chaps": (120, 84, 52)}),
    "hotel_clerk": Outfit("hotel_clerk", {
        "shirt": (240, 238, 232), "vest": (206, 190, 146), "figure": (150, 110, 60), "tie": (40, 82, 62),
        "pin": (214, 172, 92), "coat": (112, 32, 42), "trousers": (40, 38, 40), "shoes": (22, 20, 20),
        "keys": (204, 166, 88)}),
    "assayer": Outfit("assayer", {
        "shirt": (228, 224, 212), "stripe": (120, 110, 96), "sleeves": (30, 30, 32), "tie": (30, 28, 28),
        "apron": (118, 110, 88), "apron_stitch": (182, 170, 140), "pencil": (206, 164, 62), "handle": (140, 96, 56),
        "trousers": (70, 64, 58), "shoes": (30, 26, 24)}),
    "trapper": Outfit("trapper", {
        "buckskin": (150, 106, 68), "fringe": (210, 176, 128), "trousers": (52, 58, 92), "moccasin": (102, 72, 48),
        "silver": (156, 126, 84), "rawhide": (214, 196, 160), "lace": (90, 62, 40), "belt": (60, 40, 28),
        "strap": (92, 64, 42), "sheath": (84, 56, 36), "beads": (52, 130, 150)}),
    "fence": Outfit("fence", {
        "shirt": (176, 166, 144), "vest": (120, 40, 54), "vest_stripe": (220, 190, 120), "chain": (214, 172, 92),
        "silver": (204, 206, 212), "tie": (72, 92, 62), "coat": (146, 116, 62), "coat_dark": (92, 70, 40),
        "coat_line": (60, 50, 40), "coat_button": (60, 46, 30), "trousers": (82, 74, 66), "patch": (112, 98, 82),
        "shoes": (56, 42, 32)}),
    "stage_driver": Outfit("stage_driver", {
        "shirt": (70, 92, 120), "shirt_dark": (32, 42, 58), "shirt_line": (190, 196, 200), "vest": (56, 40, 30),
        "bandana": (206, 164, 66), "trousers": (82, 76, 66), "boots": (60, 40, 28), "coat": (184, 162, 122),
        "coat_button": (90, 70, 50), "gloves": (118, 80, 50)}),
    "undertaker": Outfit("undertaker", {
        "shirt": (240, 238, 232), "vest": (26, 24, 26), "tie": (20, 18, 20), "pin": (130, 130, 140),
        "trousers": (62, 62, 66), "stripe": (118, 118, 122), "shoes": (18, 16, 16), "coat": (24, 22, 24),
        "coat_button": (14, 12, 14), "gloves": (22, 20, 22), "crepe": (12, 10, 12)}),
    # Locals of the themed towns: Boot Hill, Fort Ransom, San Lazaro, Elkhorn, Bonanza, Perdition, Meridian City.
    "gravedigger": Outfit("gravedigger", {
        "shirt": (176, 168, 150), "vest": (64, 60, 56), "trousers": (96, 90, 80), "rope": (180, 156, 110),
        "patch": (122, 106, 86), "boots": (60, 44, 32), "lace": (34, 26, 20)}),
    "trooper": Outfit("trooper", {
        "jacket": (36, 46, 80), "trim": (214, 170, 60), "neckerchief": (214, 176, 70), "trousers": (118, 146, 182),
        "boots": (30, 26, 24), "belt": (28, 24, 22)}),
    "officer": Outfit("officer", {
        "jacket": (30, 36, 64), "jacket_trim": (30, 36, 64), "trim": (220, 180, 80), "sash": (196, 158, 70),
        "gloves": (236, 232, 222), "trousers": (118, 146, 182), "boots": (24, 20, 18), "belt": (24, 20, 18),
        "brass": (222, 184, 90)}),
    "padre": Outfit("padre", {
        "habit": (104, 78, 56), "cord": (226, 218, 200), "wood": (120, 84, 52), "sandal": (90, 60, 40)}),
    "vaquero": Outfit("vaquero", {
        "shirt": (240, 236, 226), "trousers": (38, 34, 36), "silver": (210, 212, 218), "boots": (72, 44, 28),
        "jacket": (48, 38, 32), "sash": (46, 106, 80), "tie": (24, 22, 22)}),
    "lumberjack": Outfit("lumberjack", {
        "shirt": (172, 38, 34), "shirt_dark": (30, 24, 24), "suspenders": (40, 34, 30), "trousers": (86, 86, 82),
        "fleck": (146, 144, 136), "socks": (222, 214, 198), "sock_stripe": (172, 38, 34), "boots": (66, 46, 32),
        "lace": (34, 26, 20)}),
    "prospector": Outfit("prospector", {
        "shirt": (156, 58, 48), "suspenders": (62, 42, 28), "trousers": (132, 114, 86), "patch": (100, 88, 70),
        "pouch": (112, 80, 52), "boots": (76, 54, 38), "lace": (40, 30, 24)}),
    "card_sharp": Outfit("card_sharp", {
        "shirt": (242, 240, 234), "vest": (112, 30, 46), "figure": (204, 164, 84), "chain": (214, 172, 92),
        "tie": (20, 18, 18), "tie_tip": (206, 208, 214), "coat": (26, 24, 26), "coat_button": (16, 14, 16),
        "trousers": (70, 68, 72), "shoes": (18, 16, 16)}),
    "piano_player": Outfit("piano_player", {
        "shirt": (240, 230, 228), "stripe": (186, 78, 92), "garter": (40, 40, 44), "garter_clasp": (206, 166, 92),
        "vest": (36, 34, 36), "tie": (40, 70, 120), "trousers": (84, 72, 60), "shoes": (50, 36, 28)}),
    "newsboy": Outfit("newsboy", {
        "shirt": (226, 220, 206), "knickers": (96, 86, 72), "fleck": (156, 146, 124), "stockings": (52, 50, 54),
        "shoes": (44, 32, 26), "jacket": (112, 98, 76), "patch": (76, 66, 52), "strap": (176, 160, 124),
        "bag": (200, 186, 150), "papers": (238, 234, 222), "print": (120, 116, 110)}),
    "photographer": Outfit("photographer", {
        "blouse": (238, 232, 216), "brooch": (206, 166, 92), "skirt": (54, 62, 50), "band": (36, 40, 32),
        "shoes": (32, 26, 22), "jacket": (78, 56, 46)}),
    "rail_worker": Outfit("rail_worker", {
        "shirt": (122, 128, 120), "overalls": (56, 68, 98), "stripe": (222, 222, 212), "bandana": (206, 164, 66),
        "gloves": (150, 116, 80), "boots": (64, 46, 32), "lace": (34, 26, 20)}),
    # The caravan crew.
    "wagon_master": Outfit("wagon_master", {
        "shirt": (120, 50, 40), "shirt_dark": (60, 26, 22), "shirt_line": (210, 176, 140), "bandana": (40, 40, 44),
        "bandana_dot": (220, 214, 200), "trousers": (60, 72, 92), "boots": (66, 42, 28), "coat": (110, 78, 50),
        "fleece": (222, 210, 184), "gloves": (150, 108, 70)}),
    "cook": Outfit("cook", {
        "shirt": (128, 142, 162), "trousers": (96, 84, 70), "boots": (62, 44, 30), "lace": (34, 26, 20),
        "apron": (232, 226, 210), "apron_stitch": (190, 180, 160), "bandana": (236, 232, 220)}),
    # More outlaws for the quest; all wear the gang's red.
    "gang_leader": Outfit("gang_leader", {
        "shirt": (32, 30, 32), "vest": (44, 38, 42), "tie": (20, 18, 18), "tie_tip": (206, 208, 214),
        "trousers": (46, 42, 44), "boots": (26, 22, 20), "coat": (36, 32, 32), "coat_button": (20, 18, 18),
        "belt": (30, 24, 20)}),
    "rustler": Outfit("rustler", {
        "shirt": (128, 120, 104), "trousers": (70, 82, 100), "boots": (64, 42, 28), "iron": (60, 58, 60),
        "jacket": (150, 128, 90)}),
    "claim_jumper": Outfit("claim_jumper", {
        "shirt": (112, 104, 92), "suspenders": (50, 36, 26), "trousers": (118, 102, 78), "patch": (92, 80, 64),
        "boots": (58, 40, 28), "lace": (30, 24, 20)}),
    "train_robber": Outfit("train_robber", {
        "shirt": (62, 58, 54), "vest": (30, 28, 28), "trousers": (64, 60, 56), "boots": (40, 30, 24),
        "coat": (216, 206, 182), "coat_button": (120, 104, 80)}),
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


def white_shirt(shirt: Canvas, p: dict):
    fabric = plain(p["shirt"], 0.02)
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.94), p)


def town_trousers(pants: Canvas, p: dict, stripe: bool = True):
    """Town trousers to low shoes, with a plain belt."""
    fabric = pinstripe(p["trousers"], tone(p["trousers"], 1.3), 0.2, 0.3) if stripe else plain(p["trousers"], 0.03)
    trousers(pants, fabric, p, bottom=0.26)
    belt(pants, p, cartridges=False)
    shoes(pants, plain(p["shoes"], 0.02), p)


def paint_sheriff(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    white_shirt(shirt, p)
    vest(shirt, plain(p["vest"], 0.02), p, v_start=3.35, gap=0.0, buttons=(2.5, 2.76, 3.02, 3.26))
    string_tie(shirt, p["tie"], p["tie_tip"])
    trousers(pants, pinstripe(p["trousers"], tone(p["trousers"], 1.25), 0.2, 0.3), p, bottom=0.9)
    belt(pants, p, cartridges=True)
    cowboy_boots(pants, leather(p["boots"], seed + 1), p)
    long_coat(shirt, pants, leather(p["coat"], seed, 0.05), p)
    star_badge(shirt, (-0.6, 3.3), 0.14, p["star"], p)


def paint_clerk(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    white_shirt(shirt, p)
    sleeve_garters(shirt, p)
    vest(shirt, plain(p["vest"], 0.025), p, v_start=3.4, gap=0.0, buttons=(2.45, 2.7, 2.95, 3.2))
    watch_chain(shirt, (0.0, 2.95), (-0.55, 2.76), 0.12, p["chain"])
    bow_tie(shirt, p["tie"])
    town_trousers(pants, p)
    waist_apron(shirt, pants, plain(p["apron"], 0.03), p, hem=0.55,
                look=Look(outline=0.5, stitch=p["apron_stitch"], stitch_inset=2))


def paint_saddler(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    rolled_shirt(shirt, denim(p["shirt"]), p, roll=2.66)  # a chambray work shirt
    suspenders(shirt, p["suspenders"], p, seed + 3)
    wrist_cuffs(shirt, leather(p["cuffs"], seed + 2), p)
    trousers(pants, plain(p["trousers"], 0.04), p, bottom=0.42, rise=WAIST)
    work_boots(pants, leather(p["boots"], seed + 1), p)
    waist_apron(shirt, pants, leather(p["apron"], seed, 0.12), p, hem=0.8, tools=True,
                look=Look(outline=0.42, stitch=p["apron_stitch"], stitch_inset=2, burn=0.18))


def paint_farmer(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    rolled_shirt(shirt, plain(p["shirt"], 0.04), p, roll=2.72)
    overalls = denim(p["overalls"])
    overalls_bib(shirt, overalls, p)
    trousers(pants, overalls, p, bottom=0.42, rise=WAIST)
    turn_ups(pants, dim(overalls, 1.18), 0.42)
    knee_patches(pants, plain(p["patch"], 0.04), p)
    pocket_rag(pants, p["rag"], p["rag_dot"])
    work_boots(pants, leather(p["boots"], seed + 1), p)


def paint_bartender(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    white_shirt(shirt, p)
    sleeve_garters(shirt, p)
    vest(shirt, stripes(p["vest"], p["stripe"]), p, v_start=3.4, gap=0.0, buttons=(2.5, 2.74, 2.98, 3.2))
    watch_chain(shirt, (0.0, 2.98), (0.55, 2.78), 0.12, p["chain"])
    bow_tie(shirt, p["tie"])
    town_trousers(pants, p, stripe=False)
    waist_apron(shirt, pants, plain(p["apron"], 0.025), p, hem=0.42, top=2.5, look=Look(outline=0.6))


def paint_bandit(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    fabric = plain(p["shirt"], 0.05)
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.9), p)
    grime(shirt, seed)
    trousers(pants, plain(p["trousers"], 0.05), p, bottom=0.9)
    belt(pants, p, cartridges=True)
    cowboy_boots(pants, leather(p["boots"], seed + 1), p)
    for i, spot in enumerate(((0.5, 1.15, -0.5), (-0.5, 1.2, -0.5), (0.5, 1.3, 0.5))):
        blotch(pants, spot, 0.2, 0.84, seed + 10 + i)
    style = p["style"]
    if style == "poncho":
        poncho(shirt, blanket(p["poncho"], (0.16, 0.05, 0.08, 0.05, 0.05)), p["fringe"])
    elif style == "chaps":
        vest(shirt, leather(p["vest"], seed, 0.1), p)
        chaps(pants, leather(p["chaps"], seed + 2, 0.12), p)
    elif style == "duster":
        duster = leather(p["coat"], seed + 3, 0.08)
        long_coat(shirt, pants, duster, p)
        grime(shirt, seed + 30, spots=((0.8, 2.5, -0.5), (-0.7, 2.4, -0.5), (0.0, 2.8, 0.5)))
        for i, spot in enumerate(((0.75, 1.3, 0.5), (-0.75, 1.25, 0.5), (0.85, 1.4, -0.5))):
            blotch(pants, spot, 0.22, 0.82, seed + 40 + i)
    else:
        raise ValueError(f"unknown bandit style {style!r}")
    # Where the gang's red bandana goes: over the face (the mask is a 3D piece
    # plus the face picture), round the neck, or knotted round the left arm.
    wear = p["bandana"]
    if wear == "neck":
        bandana(shirt, plain(GANG_RED, 0.03), p)
    elif wear == "arm":
        armband(shirt, GANG_RED, p)
    elif wear != "mask":
        raise ValueError(f"unknown bandana placement {wear!r}")
    if style == "chaps":
        bandolier(shirt, p)


def paint_gunslinger(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    fabric = plain(p["shirt"], 0.03)
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.9), p)
    vest(shirt, plain(p["vest"], 0.03), p, buttons=(2.45, 2.65, 2.85, 3.05))
    bandana(shirt, plain(GANG_RED, 0.03), p)
    trousers(pants, pinstripe(p["trousers"], tone(p["trousers"], 1.3), 0.2, 0.3), p, bottom=0.9)
    belt(pants, p, cartridges=True)
    cowboy_boots(pants, leather(p["boots"], seed + 1), p)


def paint_gangster(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    white_shirt(shirt, p)
    necktie(shirt, GANG_RED)
    vest(shirt, plain(p["vest"], 0.025), p, v_start=3.4, gap=0.0, buttons=(2.45, 2.7, 2.95, 3.2))
    watch_chain(shirt, (0.0, 2.95), (0.55, 2.76), 0.12, p["chain"])
    suit = pinstripe(p["suit"], tone(p["suit"], 1.45), 0.16, 0.35)
    long_coat(shirt, pants, suit, p, skirt=False)
    pocket_square(shirt, GANG_RED)
    town_trousers(pants, {**p, "trousers": p["suit"]})


def paint_waitress(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    dress = plain(p["dress"], 0.03)
    blouse(shirt, dress, p, collar=plain(p["apron"], 0.02))
    long_skirt(shirt, pants, dress, p)
    shoes(pants, plain(p["shoes"], 0.02), p, top=0.14)
    look = Look(outline=0.6, stitch=p["apron_stitch"], stitch_inset=2)
    apron_bib(shirt, plain(p["apron"], 0.02), p, look)
    waist_apron(shirt, pants, plain(p["apron"], 0.02), p, hem=0.32, look=look)


def paint_pioneer(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    dress = calico(p["dress"], p["flower"], p["leaf"])
    blouse(shirt, dress, p)
    long_skirt(shirt, pants, dress, p)
    shoes(pants, leather(p["shoes"], seed), p, top=0.14)
    look = Look(outline=0.55, stitch=p["apron_stitch"], stitch_inset=2)
    apron_bib(shirt, plain(p["apron"], 0.03), p, look)
    waist_apron(shirt, pants, plain(p["apron"], 0.03), p, hem=0.45, look=look)
    for i, spot in enumerate(((0.4, 0.6, -0.5), (-0.6, 0.45, -0.5), (0.5, 0.5, 0.5))):  # trail dust at the hem
        blotch(pants, spot, 0.22, 0.86, seed + 20 + i)


def paint_teacher(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    blouse(shirt, plain(p["shirt"], 0.02), p)
    bow_tie(shirt, p["band"])
    stud(shirt, (0.0, 3.7, -0.5), 0.05, p["brooch"], p["seam"])
    long_skirt(shirt, pants, plain(p["skirt"], 0.03), p, band=plain(p["band"], 0.03))
    shoes(pants, plain(p["shoes"], 0.02), p, top=0.14)


def paint_cowgirl(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    blouse(shirt, gingham(p["shirt"]), p)
    vest(shirt, leather(p["vest"], seed, 0.1), p)
    long_skirt(shirt, pants, leather(p["skirt"], seed + 2, 0.06), p, hem=0.98)  # a split riding skirt
    cowboy_boots(pants, leather(p["boots"], seed + 1), p)
    belt(pants, p, cartridges=False)


def paint_preacher(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    white_shirt(shirt, p)
    vest(shirt, plain(p["vest"], 0.02), p, v_start=3.4, gap=0.0, buttons=(2.5, 2.75, 3.0, 3.24))
    string_tie(shirt, p["tie"], p["tie_tip"])
    town_trousers(pants, p, stripe=False)
    long_coat(shirt, pants, plain(p["coat"], 0.03), p, hem=0.7)  # a frock coat to below the knee


def paint_deputy(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    fabric = denim(p["shirt"])
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.9), p)
    vest(shirt, leather(p["vest"], seed, 0.08), p)
    bandana(shirt, plain(p["neckerchief"], 0.03), p)
    star_badge(shirt, (-0.55, 3.12), 0.11, p["star"], p)
    bandolier(shirt, p, rounds=False)  # the sling of the shotgun on his back
    trousers(pants, plain(p["trousers"], 0.04), p, bottom=0.9)
    belt(pants, p, cartridges=True)
    cowboy_boots(pants, leather(p["boots"], seed + 1), p)


def paint_conductor(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    white_shirt(shirt, p)
    necktie(shirt, p["tie"])
    vest(shirt, plain(p["vest"], 0.025), p, v_start=3.4, gap=0.0, buttons=(2.45, 2.7, 2.95, 3.2))
    watch_chain(shirt, (0.0, 2.95), (0.17, 2.76), 0.05, p["chain"], links=8)
    long_coat(shirt, pants, plain(p["jacket"], 0.03), p, skirt=False)
    for sx in (1, -1):  # a double row of brass buttons
        for y in (2.55, 2.8, 3.05):
            stud(shirt, (0.34 * sx, y, -0.5), 0.032, p["coat_button"], p["seam"])
    for y in (HAND + 0.19, HAND + 0.23):  # gold braid round the cuffs
        mark(shirt, lambda f, y=y: is_part(f, *ARMS) and f.side in SIDES and np.abs(f.y - y) < 0.8 * PX, p["braid"])
    watch_chain(shirt, (0.62, 2.72), (0.66, 2.56), 0.0, p["punch"], links=5)  # the ticket punch on its chain
    lay(shirt, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x - 0.66) < 0.05) & (f.y > 2.42) & (f.y < 2.56),
        plain(p["punch"], 0.02), Look(outline=0.45))
    town_trousers(pants, {**p, "trousers": p["jacket"]}, stripe=False)


def paint_scout(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    fabric = calico(p["shirt"], p["flower"], p["leaf"], spacing=0.11)
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.9), p)
    vest(shirt, leather(p["vest"], seed, 0.1), p)
    trousers(pants, plain(p["trousers"], 0.04), p, bottom=0.95)
    concho_belt(pants, p, *BELT)
    moccasins(pants, leather(p["moccasin"], seed + 1, 0.06), p)


def paint_weaver(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    blouse(shirt, leather(p["blouse"], seed, 0.08), p)  # velveteen: a soft sheen
    for y in np.arange(2.4, 3.85, 0.18):  # silver buttons down the outside of each sleeve
        mark(shirt, lambda f, y=y: arm_outer(f) and dist3(f, (f.x.mean(), y, 0.0)) < 0.026, p["silver"])
    skirt = plain(p["skirt"], 0.03)
    long_skirt(shirt, pants, skirt, p)
    for y in (1.42, 0.82):  # the tiers, each gathered onto the one above
        lay(pants, lambda f, y=y: is_part(f, *LEGS) and f.side in SIDES and (f.y >= y) & (f.y < y + 0.07),
            dim(skirt, 0.86), Look(outline=0.55))
    concho_belt(shirt, {**p, "belt": (54, 36, 26)}, 2.26, 2.42)
    necklace(shirt, p)
    shoes(pants, leather(p["shoes"], seed + 1), p, top=0.14)


def paint_horse_breaker(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    bare_torso(shirt)
    ketoh(shirt, p)
    trousers(pants, plain(p["trousers"], 0.04), p, bottom=0.95)
    concho_belt(pants, p, *BELT)
    moccasins(pants, leather(p["moccasin"], seed + 1, 0.06), p)
    for i, spot in enumerate(((0.5, 1.3, -0.5), (-0.5, 1.2, -0.5))):  # corral dust
        blotch(pants, spot, 0.22, 0.84, seed + 10 + i)


def paint_forge_smith(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    bare_torso(shirt)
    for s in (1, -1):  # soot up the forearms
        skin_stroke(shirt, (1.5 * s, 2.8, FRONT_Z), (1.45 * s, 3.3, FRONT_Z), 0.12, 0.22, ("front",), ARMS)
    wrist_cuffs(shirt, leather(p["cuffs"], seed + 2), p, top=2.78)  # long gauntlets
    apron = leather(p["apron"], seed, 0.12)
    apron_top(shirt, apron, p, seed)
    trousers(pants, plain(p["trousers"], 0.04), p, bottom=0.42)
    belt(pants, p, cartridges=False)
    work_boots(pants, leather(p["boots"], seed + 1), p)
    apron_legs(pants, apron, p)


def paint_miner(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    bare_torso(shirt)
    for spot in ((0.4, 2.7, FRONT_Z), (-0.6, 3.3, FRONT_Z), (1.5, 2.6, FRONT_Z)):  # mine dirt
        skin_stroke(shirt, spot, (spot[0] + 0.1, spot[1] + 0.12, spot[2]), 0.12, 0.2,
                    ("front",), ("Torso",) + ARMS)
    suspenders(shirt, p["suspenders"], p, seed + 3)
    trousers(pants, plain(p["trousers"], 0.05), p, bottom=0.42, rise=WAIST)
    knee_patches(pants, plain(p["patch"], 0.04), p)
    for i, spot in enumerate(((0.5, 1.0, -0.5), (-0.5, 0.8, -0.5), (0.4, 1.4, 0.5), (-0.6, 1.6, -0.5))):
        blotch(pants, spot, 0.24, 0.8, seed + 10 + i)
    work_boots(pants, leather(p["boots"], seed + 1), p)


# ---------------------------------------------------------------- the trades batch (user, 2026-12-05:
# "lets make models for all of these": the shopkeepers the town screens need, locals for each
# themed town, the caravan crew, and more outlaws)
def paint_doctor(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    white_shirt(shirt, p)
    vest(shirt, plain(p["vest"], 0.025), p, v_start=3.4, gap=0.0, buttons=(2.45, 2.7, 2.95, 3.2))
    watch_chain(shirt, (0.0, 2.95), (-0.18, 2.76), 0.05, p["chain"], links=8)
    cravat(shirt, p["tie"], p["chain"])
    coat = tweed(p["coat"], p["fleck"])
    long_coat(shirt, pants, coat, p, skirt=False)
    # A thermometer case and a pencil standing in the breast pocket.
    for x, top, colour in ((-0.62, 3.5, (30, 28, 30)), (-0.5, 3.46, p["pencil"])):
        lay(shirt, lambda f, x=x, top=top: f.part == "Torso" and front(f) and (np.abs(f.x - x) < 0.022)
            & (f.y > 3.3) & (f.y < top), plain(colour, 0.02), Look(outline=0.5))
    mark(shirt, lambda f: f.part == "Torso" and front(f) and (seg3(f, (-0.74, 3.32, -0.5), (-0.4, 3.34, -0.5))[0]
         < 1.1 * PX), p["seam"], 0.9)
    town_trousers(pants, p, stripe=False)


def paint_banker(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    white_shirt(shirt, p)
    vest(shirt, plain(p["vest"], 0.02), p, v_start=3.35, gap=0.0, buttons=())
    for sx in (1, -1):  # double-breasted
        for y in (2.55, 2.85, 3.15):
            stud(shirt, (0.15 * sx, y, -0.5), 0.028, p["button"], p["seam"])
    watch_chain(shirt, (-0.15, 2.7), (0.15, 2.7), 0.13, p["chain"], links=16)
    stud(shirt, (0.0, 2.52, -0.5), 0.04, p["chain"], p["seam"])  # the fob seal
    cravat(shirt, p["tie"], p["pin"])
    trousers(pants, pinstripe(p["trousers"], p["stripe"], 0.09, 0.55), p, bottom=0.26)
    shoes(pants, plain(p["shoes"], 0.02), p)
    spats(pants, p["spats"], p)
    long_coat(shirt, pants, plain(p["coat"], 0.02), p, hem=1.0)


def paint_tailor(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    blouse(shirt, plain(p["blouse"], 0.025), p, collar=plain(p["collar"], 0.02), brooch=p["brooch"])
    long_skirt(shirt, pants, plain(p["skirt"], 0.03), p, band=plain(p["band"], 0.03))
    shoes(pants, plain(p["shoes"], 0.02), p, top=0.14)
    apron = plain(p["apron"], 0.03)
    look = Look(outline=0.55, stitch=p["apron_stitch"], stitch_inset=2)
    waist_apron(shirt, pants, apron, p, hem=1.05, look=look)
    scissors(pants, (0.5, 1.64), p["steel"])
    lay(pants, lambda f: f.part == "RightLeg" and front(f) and (f.x > 0.3) & (f.x < 0.72) & (f.y > 1.3) & (f.y < 1.6),
        dim(apron, 0.9), look)
    tape_measure(shirt, p["tape"], p)
    pincushion(shirt, p)


def paint_stable_master(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    fabric = pinstripe(p["shirt"], p["stripe"], 0.1, 0.5)
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.9), p)
    vest(shirt, leather(p["vest"], seed, 0.1), p)
    bandana(shirt, dotted(p["bandana"], p["bandana_dot"]), p)
    gauntlets(shirt, leather(p["gloves"], seed + 4, 0.08), p, top=2.5)
    trousers(pants, plain(p["trousers"], 0.04), p, bottom=0.9)
    belt(pants, p, cartridges=False)
    cowboy_boots(pants, leather(p["boots"], seed + 1), p)
    chaps(pants, leather(p["chaps"], seed + 2, 0.1), p)


def paint_hotel_clerk(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    white_shirt(shirt, p)
    vest(shirt, figured(p["vest"], p["figure"]), p, v_start=3.4, gap=0.0, buttons=(2.45, 2.7, 2.95, 3.2))
    cravat(shirt, p["tie"], p["pin"])
    long_coat(shirt, pants, leather(p["coat"], seed, 0.06), p, skirt=False)  # velvet: a soft sheen
    town_trousers(pants, p)
    # The hotel's keys on a ring at the right hip.
    mark(pants, lambda f: f.part == "RightLeg" and front(f) and (np.abs(dist3(f, (0.74, 1.88, -0.5)) - 0.05) < 0.012),
         p["keys"])
    for dx, length in ((-0.04, 0.2), (0.0, 0.24), (0.045, 0.18)):
        lay(pants, lambda f, dx=dx, length=length: f.part == "RightLeg" and front(f) and (np.abs(f.x - 0.74 - dx) < 0.014)
            & (f.y < 1.84) & (f.y > 1.84 - length), plain(p["keys"], 0.02), Look(outline=0.5))


def paint_assayer(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    fabric = pinstripe(p["shirt"], p["stripe"])
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.92), p)
    oversleeves(shirt, p["sleeves"])
    bow_tie(shirt, p["tie"])
    apron = plain(p["apron"], 0.05)  # canvas, scorched by the assay furnace
    apron_top(shirt, apron, p, seed)
    trousers(pants, plain(p["trousers"], 0.03), p, bottom=0.26)
    belt(pants, p, cartridges=False)
    shoes(pants, plain(p["shoes"], 0.02), p)
    apron_legs(pants, apron, p)


def paint_trapper(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    trousers(pants, plain(p["trousers"], 0.04), p, bottom=0.6)  # trade-wool leggings
    moccasins(pants, leather(p["moccasin"], seed + 1, 0.06), p, top=0.66)
    hide = leather(p["buckskin"], seed, 0.1)
    look = Look(outline=0.5, burn=0.08)
    hem = 1.55
    lay(shirt, full_top, hide, look)  # a buckskin hunting shirt to mid-thigh
    lay(pants, lambda f: is_part(f, *LEGS) and f.side in SIDES and f.y >= hem, hide, look)
    fringe = dim(plain(p["buckskin"]), 1.12)
    fringe_band(pants, p["fringe"], lambda f: is_part(f, *LEGS) and f.side in SIDES and (f.y >= hem - 0.11)
                & (f.y < hem + 0.01), across=False)
    fringe_band(shirt, p["fringe"], lambda f: is_part(f, *ARMS) and arm_outer(f) and (np.abs(f.z) < 0.1)
                & (f.y > HAND + 0.1) & (f.y < 3.9), across=True)
    lay(shirt, lambda f: f.part == "Torso" and f.side in SIDES and (f.y >= 3.42) & (f.y < 3.5), fringe, Look(outline=0.5))
    fringe_band(shirt, p["fringe"], lambda f: f.part == "Torso" and f.side in SIDES and (f.y >= 3.3) & (f.y < 3.42),
                across=False)
    for y in (3.62, 3.74, 3.86):  # the lacing at the neck
        mark(shirt, lambda f, y=y: f.part == "Torso" and front(f) and (np.abs(f.x) < 0.08) & (np.abs(f.y - y) < 0.012),
             p["lace"])
    mark(shirt, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x) < 0.6 * PX) & (f.y > 3.55), p["seam"], 0.8)
    lay(shirt, lambda f: f.part == "Torso" and f.side in SIDES and (f.y >= 2.22) & (f.y < 2.4),
        leather(p["belt"], seed + 5), Look(outline=0.5, stitch=p["belt_stitch"], stitch_inset=2))
    bandolier(shirt, {**p, "belt": p["strap"]}, width=0.08, rounds=False, flip=True)  # the powder horn's strap
    lay(pants, lambda f: f.part == "LeftLeg" and f.side == "left" and (np.abs(f.z + 0.1) < 0.08) & (f.y > 1.55)
        & (f.y < 2.0), leather(p["sheath"], seed + 6), Look(outline=0.45))  # the knife's sheath
    for y in (1.66, 1.74, 1.82):
        mark(pants, lambda f, y=y: f.part == "LeftLeg" and f.side == "left" and (np.abs(f.z + 0.1) < 0.06)
             & (np.abs(f.y - y) < 0.018), p["beads"])


def paint_fence(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    fabric = plain(p["shirt"], 0.05)
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.9), p)
    grime(shirt, seed)
    vest(shirt, stripes(p["vest"], p["vest_stripe"], 0.09, 0.03), p, v_start=3.4, gap=0.0,
         buttons=(2.45, 2.7, 2.95, 3.2))
    for a, b, sag, colour in (((0.0, 2.95), (-0.18, 2.76), 0.05, p["chain"]), ((0.0, 2.7), (0.18, 2.52), 0.05, p["silver"]),
                              ((0.0, 3.2), (0.17, 3.04), 0.04, p["chain"])):
        watch_chain(shirt, a, b, sag, colour, links=8)
    necktie(shirt, p["tie"], bottom=3.45)
    coat = check(p["coat"], p["coat_dark"], p["coat_line"], 0.6)
    trousers(pants, plain(p["trousers"], 0.05), p, bottom=0.26)
    knee_patches(pants, plain(p["patch"], 0.05), p)
    shoes(pants, leather(p["shoes"], seed + 1), p)
    long_coat(shirt, pants, coat, p, hem=1.3)
    spots = ((0.62, 2.55), (-0.62, 2.55), (-0.55, 3.3))
    coat_pockets(shirt, coat, spots)
    for (x, y), metal in zip(spots, (p["chain"], p["silver"], p["chain"])):  # stolen watches in every pocket
        pocket_watch(shirt, (x + 0.03, y + 0.09), metal)


def paint_stage_driver(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    fabric = check(p["shirt"], p["shirt_dark"], p["shirt_line"])
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.86), p)
    vest(shirt, leather(p["vest"], seed, 0.08), p)
    bandana(shirt, plain(p["bandana"], 0.03), p)
    trousers(pants, denim(p["trousers"]), p, bottom=0.9)
    belt(pants, p, cartridges=False)
    cowboy_boots(pants, leather(p["boots"], seed + 1), p)
    long_coat(shirt, pants, leather(p["coat"], seed + 3, 0.06), p)
    gauntlets(shirt, leather(p["gloves"], seed + 4, 0.08), p)
    grime(shirt, seed + 30, spots=((0.8, 2.5, -0.5), (-0.7, 2.4, -0.5), (0.0, 2.8, 0.5), (1.5, 3.3, -0.5)))
    for i, spot in enumerate(((0.75, 1.3, 0.5), (-0.75, 1.25, 0.5), (0.85, 1.5, -0.5))):  # road dust
        blotch(pants, spot, 0.22, 0.84, seed + 40 + i)


def paint_undertaker(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    white_shirt(shirt, p)
    vest(shirt, plain(p["vest"], 0.02), p, v_start=3.45, gap=0.0, buttons=(2.5, 2.74, 2.98, 3.22))
    cravat(shirt, p["tie"], p["pin"])
    trousers(pants, pinstripe(p["trousers"], p["stripe"], 0.1, 0.5), p, bottom=0.26)
    shoes(pants, plain(p["shoes"], 0.02), p)
    long_coat(shirt, pants, plain(p["coat"], 0.025), p, hem=0.72)
    gloves(shirt, p["gloves"])
    lay(shirt, lambda f: f.part == "LeftArm" and f.side in SIDES and (f.y >= 3.28) & (f.y < 3.46),
        plain(p["crepe"], 0.02), Look(outline=0.7))  # a mourning band of crepe


def paint_gravedigger(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    rolled_shirt(shirt, plain(p["shirt"], 0.05), p, roll=2.8)
    vest(shirt, plain(p["vest"], 0.05), p, gap=0.14)  # worn open
    trousers(pants, plain(p["trousers"], 0.05), p, bottom=0.42)
    lay(pants, lambda f: f.part == "Torso" and f.side in SIDES and (f.y >= BELT[0]) & (f.y < BELT[1]),
        plain(p["rope"], 0.08), Look(outline=0.5))  # a length of rope for a belt
    knee_patches(pants, plain(p["patch"], 0.05), p)
    work_boots(pants, leather(p["boots"], seed + 1), p)
    for i, spot in enumerate(((0.5, 1.05, -0.5), (-0.5, 1.1, -0.5), (0.4, 0.6, -0.5), (-0.55, 0.5, 0.5),
                              (0.6, 1.4, 0.5))):  # grave dirt
        blotch(pants, spot, 0.22, 0.72, seed + 10 + i)
    grime(shirt, seed + 20)


def paint_trooper(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    trousers(pants, plain(p["trousers"], 0.03), p, bottom=1.1)  # sky-blue kersey
    side_stripe(pants, p["trim"], width=0.09, bottom=1.1)
    cowboy_boots(pants, leather(p["boots"], seed + 1, 0.05), p, top=1.15)
    uniform_jacket(shirt, plain(p["jacket"], 0.03), p["trim"], p)
    bandana(shirt, plain(p["neckerchief"], 0.03), p)


def paint_officer(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    trousers(pants, plain(p["trousers"], 0.03), p, bottom=1.1)
    side_stripe(pants, p["trim"], width=0.09, bottom=1.1)
    cowboy_boots(pants, leather(p["boots"], seed + 1, 0.05), p, top=1.15)
    uniform_jacket(shirt, plain(p["jacket"], 0.025), p["jacket_trim"], p, buttons=7)
    shoulder_boards(shirt, p["trim"])
    sash(shirt, p["sash"])
    gauntlets(shirt, plain(p["gloves"], 0.02), p)


def paint_padre(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    robe(shirt, pants, plain(p["habit"], 0.04), p)
    cross_pendant(shirt, p)
    sandals(pants, p["sandal"])


def paint_vaquero(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    white_shirt(shirt, p)
    trousers(pants, plain(p["trousers"], 0.03), p, bottom=0.9)
    side_buttons(pants, p["silver"], y0=0.98, y1=1.95)
    cowboy_boots(pants, leather(p["boots"], seed + 1), p)
    bolero(shirt, plain(p["jacket"], 0.03), p["silver"])
    sash(shirt, p["sash"])
    bow_tie(shirt, p["tie"])


def paint_lumberjack(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    fabric = buffalo(p["shirt"], p["shirt_dark"])
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.9), p)
    suspenders(shirt, p["suspenders"], p, seed + 3)
    trousers(pants, tweed(p["trousers"], p["fleck"]), p, bottom=0.62, rise=WAIST)  # cut short above the boots
    wool_socks(pants, p["socks"], p["sock_stripe"], 0.4, 0.64)
    work_boots(pants, leather(p["boots"], seed + 1), p, top=0.48)


def paint_prospector(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    henley(shirt, plain(p["shirt"], 0.05), p)
    grime(shirt, seed)
    suspenders(shirt, p["suspenders"], p, seed + 3)
    trousers(pants, plain(p["trousers"], 0.05), p, bottom=0.8, rise=WAIST)
    knee_patches(pants, plain(p["patch"], 0.05), p)
    pouch(pants, "RightLeg", (0.74, 1.68), (0.22, 0.3), leather(p["pouch"], seed + 2), p["lace"])  # the gold poke
    work_boots(pants, leather(p["boots"], seed + 1), p, top=0.8)
    for i, spot in enumerate(((0.5, 1.0, -0.5), (-0.5, 0.9, -0.5), (0.4, 1.4, 0.5))):  # creek mud
        blotch(pants, spot, 0.22, 0.8, seed + 10 + i)


def paint_card_sharp(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    white_shirt(shirt, p)
    for y in np.arange(3.3, 3.86, 0.07):  # a ruffled shirt front
        for sx in (1, -1):
            mark(shirt, lambda f, y=y, sx=sx: f.part == "Torso" and front(f) and
                 (np.abs(np.hypot(f.x - 0.1 * sx, f.y - y) - 0.05) < 0.6 * PX) & (np.abs(f.x) > 0.05), p["seam"], 0.35)
    vest(shirt, figured(p["vest"], p["figure"]), p, v_start=3.3, gap=0.0, buttons=(2.45, 2.68, 2.91, 3.14))
    watch_chain(shirt, (0.0, 2.91), (0.17, 2.74), 0.05, p["chain"], links=8)
    string_tie(shirt, p["tie"], p["tie_tip"])
    town_trousers(pants, p)
    long_coat(shirt, pants, plain(p["coat"], 0.02), p, hem=1.12)
    card_in_cuff(shirt)
    lay(shirt, lambda f: f.part == "Torso" and front(f) and (np.abs(f.x + 0.58) < 0.07) & (f.y > 3.3) & (f.y < 3.44),
        plain((246, 244, 236), 0.01), Look(outline=0.5))  # an ace in the breast pocket
    mark(shirt, lambda f: f.part == "Torso" and front(f) and dist3(f, (-0.6, 3.39, -0.5)) < 0.02, (24, 22, 22))


def paint_piano_player(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    fabric = stripes(p["shirt"], p["stripe"], 0.09, 0.025)
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.94), p)
    sleeve_garters(shirt, p)
    vest(shirt, plain(p["vest"], 0.03), p)  # unbuttoned at the piano
    bow_tie(shirt, p["tie"])
    town_trousers(pants, p)


def paint_newsboy(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    fabric = plain(p["shirt"], 0.04)
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.9), p)
    cloth = tweed(p["knickers"], p["fleck"])
    knickers(pants, cloth, p["stockings"], p)
    shoes(pants, plain(p["shoes"], 0.02), p, top=0.2)
    jacket = tweed(p["jacket"], p["fleck"])
    long_coat(shirt, pants, jacket, p, skirt=False)  # a jacket handed down, too big for him
    lay(shirt, lambda f: f.part == "LeftArm" and f.side in SIDES and (np.abs(f.y - 2.95) < 0.13)
        & (np.abs(around(f) - 3.5) < 0.42), plain(p["patch"], 0.05),
        Look(outline=0.5, stitch=p["trouser_stitch"], stitch_inset=2))  # a patched elbow
    news_bag(shirt, pants, p)


def paint_photographer(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    blouse(shirt, plain(p["blouse"], 0.02), p, brooch=p["brooch"])
    long_skirt(shirt, pants, plain(p["skirt"], 0.03), p, band=plain(p["band"], 0.03))
    shoes(pants, plain(p["shoes"], 0.02), p, top=0.14)
    long_coat(shirt, pants, plain(p["jacket"], 0.03), p, skirt=False)  # a fitted walking jacket
    stained_hands(shirt)


def paint_rail_worker(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    rolled_shirt(shirt, plain(p["shirt"], 0.04), p, roll=2.72)
    hickory = pinstripe(p["overalls"], p["stripe"], 0.07, 0.75)  # railroad hickory stripe
    overalls_bib(shirt, hickory, p)
    bandana(shirt, plain(p["bandana"], 0.03), p)
    gloves(shirt, p["gloves"])
    trousers(pants, hickory, p, bottom=0.42, rise=WAIST)
    turn_ups(pants, dim(hickory, 1.1), 0.42)
    work_boots(pants, leather(p["boots"], seed + 1), p)
    grime(shirt, seed)
    for i, spot in enumerate(((0.5, 1.1, -0.5), (-0.4, 0.8, -0.5))):  # cinders
        blotch(pants, spot, 0.2, 0.82, seed + 10 + i)


def paint_wagon_master(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    fabric = check(p["shirt"], p["shirt_dark"], p["shirt_line"])
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.86), p)
    bandana(shirt, dotted(p["bandana"], p["bandana_dot"]), p)
    trousers(pants, denim(p["trousers"]), p, bottom=0.9)
    belt(pants, p, cartridges=False)
    cowboy_boots(pants, leather(p["boots"], seed + 1), p)
    long_coat(shirt, pants, corduroy(p["coat"]), p, skirt=False)
    fleece_collar(shirt, p["fleece"], seed + 5)
    gauntlets(shirt, leather(p["gloves"], seed + 4, 0.08), p)


def paint_cook(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    rolled_shirt(shirt, plain(p["shirt"], 0.04), p, roll=2.9)
    trousers(pants, plain(p["trousers"], 0.04), p, bottom=0.42)
    belt(pants, p, cartridges=False)
    work_boots(pants, leather(p["boots"], seed + 1), p)
    apron = plain(p["apron"], 0.04)  # sewn from flour sacks
    look = Look(outline=0.6, stitch=p["apron_stitch"], stitch_inset=2)
    apron_bib(shirt, apron, p, look)
    waist_apron(shirt, pants, apron, p, hem=0.6, look=look)
    bandana(shirt, plain(p["bandana"], 0.03), p)
    for i, spot in enumerate(((0.3, 2.7, -0.5), (-0.25, 3.2, -0.5), (0.45, 1.6, -0.5), (-0.5, 1.2, -0.5),
                              (0.2, 0.9, -0.5))):  # grease and coffee
        blotch(shirt if spot[1] >= 2 else pants, spot, 0.12, 0.8, seed + 10 + i)


def paint_gang_leader(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    fabric = plain(p["shirt"], 0.03)
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.9), p)
    vest(shirt, figured(p["vest"], GANG_RED), p, v_start=3.35, gap=0.0, buttons=(2.5, 2.75, 3.0, 3.24))
    string_tie(shirt, p["tie"], p["tie_tip"])
    sash(shirt, GANG_RED)
    trousers(pants, plain(p["trousers"], 0.03), p, bottom=0.9)
    belt(pants, p, cartridges=True)
    cowboy_boots(pants, leather(p["boots"], seed + 1), p)
    long_coat(shirt, pants, leather(p["coat"], seed + 3, 0.06), p, hem=0.9)
    coat_facing(shirt, pants, GANG_RED, hem=0.9)  # the coat lined in the gang's red
    bandolier(shirt, p)
    bandolier(shirt, p, flip=True)


def paint_rustler(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    fabric = plain(p["shirt"], 0.05)
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.9), p)
    grime(shirt, seed)
    bandana(shirt, plain(GANG_RED, 0.03), p)
    trousers(pants, denim(p["trousers"]), p, bottom=0.9)
    belt(pants, p, cartridges=False)
    cowboy_boots(pants, leather(p["boots"], seed + 1), p)
    running_iron(pants, p["iron"])
    jacket = plain(p["jacket"], 0.05)  # a duck-canvas brush jacket
    long_coat(shirt, pants, jacket, p, skirt=False)
    coat_pockets(shirt, jacket, ((0.6, 2.6), (-0.6, 2.6)))
    for i, spot in enumerate(((0.5, 1.2, -0.5), (-0.6, 1.4, 0.5))):
        blotch(pants, spot, 0.2, 0.84, seed + 10 + i)


def paint_claim_jumper(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    rolled_shirt(shirt, plain(p["shirt"], 0.05), p, roll=2.75)
    suspenders(shirt, p["suspenders"], p, seed + 3)
    bandana(shirt, plain(GANG_RED, 0.03), p)
    bandolier(shirt, p, rounds=False)  # the shotgun's sling
    grime(shirt, seed)
    trousers(pants, plain(p["trousers"], 0.05), p, bottom=0.42, rise=WAIST)
    knee_patches(pants, plain(p["patch"], 0.05), p)
    work_boots(pants, leather(p["boots"], seed + 1), p)
    for i, spot in enumerate(((0.5, 1.0, -0.5), (-0.5, 0.8, -0.5), (0.45, 1.5, 0.5))):
        blotch(pants, spot, 0.24, 0.78, seed + 10 + i)


def paint_train_robber(shirt: Canvas, pants: Canvas, p: dict, seed: int):
    fabric = plain(p["shirt"], 0.03)
    long_sleeve_shirt(shirt, fabric, dim(fabric, 0.9), p)
    vest(shirt, plain(p["vest"], 0.03), p, v_start=3.4, gap=0.0, buttons=(2.45, 2.7, 2.95, 3.2))
    trousers(pants, plain(p["trousers"], 0.04), p, bottom=0.9)
    belt(pants, p, cartridges=True)
    cowboy_boots(pants, leather(p["boots"], seed + 1), p)
    long_coat(shirt, pants, plain(p["coat"], 0.04), p, hem=0.95)  # a pale linen duster
    grime(shirt, seed + 30, spots=((0.8, 2.5, -0.5), (-0.7, 2.4, -0.5), (0.0, 2.8, 0.5)))
    for i, spot in enumerate(((0.75, 1.3, 0.5), (-0.75, 1.25, 0.5), (0.85, 1.4, -0.5))):
        blotch(pants, spot, 0.22, 0.84, seed + 40 + i)


PAINTERS = {"cowboy": paint_cowboy, "smith": paint_smith, "sheriff": paint_sheriff, "clerk": paint_clerk,
            "saddler": paint_saddler, "farmer": paint_farmer, "bartender": paint_bartender,
            "bandit": paint_bandit, "gunslinger": paint_gunslinger, "gangster": paint_gangster,
            "waitress": paint_waitress, "pioneer": paint_pioneer, "teacher": paint_teacher, "cowgirl": paint_cowgirl,
            "preacher": paint_preacher, "deputy": paint_deputy, "conductor": paint_conductor, "scout": paint_scout,
            "weaver": paint_weaver, "horse_breaker": paint_horse_breaker, "forge_smith": paint_forge_smith,
            "miner": paint_miner,
            "doctor": paint_doctor, "banker": paint_banker, "tailor": paint_tailor,
            "stable_master": paint_stable_master, "hotel_clerk": paint_hotel_clerk, "assayer": paint_assayer,
            "trapper": paint_trapper, "fence": paint_fence, "stage_driver": paint_stage_driver,
            "undertaker": paint_undertaker, "gravedigger": paint_gravedigger, "trooper": paint_trooper,
            "officer": paint_officer, "padre": paint_padre, "vaquero": paint_vaquero, "lumberjack": paint_lumberjack,
            "prospector": paint_prospector, "card_sharp": paint_card_sharp, "piano_player": paint_piano_player,
            "newsboy": paint_newsboy, "photographer": paint_photographer, "rail_worker": paint_rail_worker,
            "wagon_master": paint_wagon_master, "cook": paint_cook, "gang_leader": paint_gang_leader,
            "rustler": paint_rustler, "claim_jumper": paint_claim_jumper, "train_robber": paint_train_robber}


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
    names = sys.argv[1:] or list(OUTFITS)
    unknown = [n for n in names if n not in OUTFITS]
    if unknown:
        raise SystemExit(f"no outfit {', '.join(unknown)}")
    for name in names:
        shirt, pants = paint(name)
        shirt.save(OUT / f"{name}_shirt.png")
        pants.save(OUT / f"{name}_pants.png")
        print("wrote", name)


if __name__ == "__main__":
    main()
