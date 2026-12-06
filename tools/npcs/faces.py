"""Town NPC faces: R6 face decals (512x512, transparent), drawn in the game's
ink with faint grey shading like the Judge's faces. Placeholders until the
user draws their own (the Judge's faces are the user's pictures).

The picture covers the front of the classic head, square: its middle is the
middle of the head, its width the head's width (1.2 studs).

    python tools/npcs/faces.py      writes art/npcs/faces/<face>.png

Coordinates below are shares of the picture (0..1, y down). Drawn at 4x and
scaled down for clean edges. Needs Pillow.
"""
import math
from pathlib import Path

from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
OUT = HERE.parent.parent / "art" / "npcs" / "faces"
SIZE = 512
SUPER = 4

INK = (42, 33, 27, 255)  # #2A211B, the game's ink
SHADE = (42, 33, 27, 46)  # the faint grey shading
GLINT = (255, 252, 244, 255)
EYE_Y = 0.47
EYE_X = 0.17  # each eye's distance from the middle
MOUTH_Y = 0.7


class Pen:
    """Draws in picture shares on a supersampled RGBA canvas."""

    def __init__(self):
        n = SIZE * SUPER
        self.img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.img, "RGBA")

    def p(self, x, y):
        n = SIZE * SUPER
        return (x * n, y * n)

    def w(self, v):
        return max(1, int(v * SIZE * SUPER))

    def _paint(self, colour, corners, draw):
        """Run draw(d, shift) for one shape. ImageDraw on an RGBA image REPLACES pixels
        instead of blending, so a see-through colour (a lens, a shadow) would wipe out
        what is under it: those go on a small layer composited over the face instead."""
        if colour is None:
            return
        if len(colour) < 4 or colour[3] == 255:
            draw(self.d, lambda q: q)
            return
        n = SIZE * SUPER
        xs, ys = [q[0] for q in corners], [q[1] for q in corners]
        x0, y0 = max(0, int(min(xs)) - 2), max(0, int(min(ys)) - 2)
        x1, y1 = min(n, int(max(xs)) + 3), min(n, int(max(ys)) + 3)
        if x1 <= x0 or y1 <= y0:
            return
        layer = Image.new("RGBA", (x1 - x0, y1 - y0), (0, 0, 0, 0))
        draw(ImageDraw.Draw(layer, "RGBA"), lambda q: (q[0] - x0, q[1] - y0))
        self.img.alpha_composite(layer, (x0, y0))

    def poly(self, pts, fill, outline=None, width=0.0):
        px = [self.p(*q) for q in pts]
        self._paint(fill, px, lambda d, shift: d.polygon([shift(q) for q in px], fill=fill))
        if outline:
            self.line(pts + [pts[0]], outline, width)

    def line(self, pts, colour, width):
        px = [self.p(*q) for q in pts]
        r = self.w(width) / 2
        pad = [(x + dx, y + dy) for x, y in px for dx, dy in ((-r, -r), (r, r))]

        def draw(d, shift):
            d.line([shift(q) for q in px], fill=colour, width=self.w(width), joint="curve")
            for q in (px[0], px[-1]):  # round caps, on the same layer so a see-through line stays even
                cx, cy = shift(q)
                d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=colour)
        self._paint(colour, pad, draw)

    def ellipse(self, c, rx, ry, fill, outline=None, width=0.0):
        box = [self.p(c[0] - rx, c[1] - ry), self.p(c[0] + rx, c[1] + ry)]
        self._paint(fill, box, lambda d, shift: d.ellipse([shift(q) for q in box], fill=fill))
        if outline:
            self._paint(outline, box, lambda d, shift: d.ellipse([shift(q) for q in box], outline=outline,
                                                                 width=self.w(width)))

    def save(self, path):
        self.img.resize((SIZE, SIZE), Image.LANCZOS).save(path)


def curve(a, b, bend, n=16):
    """Points on a gentle arc from a to b, bowed `bend` (share of the picture) to the left of a->b."""
    (ax, ay), (bx, by) = a, b
    mx, my = (ax + bx) / 2, (ay + by) / 2
    dx, dy = bx - ax, by - ay
    length = math.hypot(dx, dy) or 1
    cx, cy = mx - dy / length * bend, my + dx / length * bend
    pts = []
    for i in range(n + 1):
        t = i / n
        pts.append(((1 - t) ** 2 * ax + 2 * (1 - t) * t * cx + t * t * bx,
                    (1 - t) ** 2 * ay + 2 * (1 - t) * t * cy + t * t * by))
    return pts


def mirror(pts):
    return [(1 - x, y) for x, y in pts]


def lens(cx, cy, rx, ry, top, bottom, n=24):
    """An almond eye: arcs over and under, `top` / `bottom` how full each lid is."""
    up = [(cx - rx + 2 * rx * i / n, cy - ry * top * math.sin(math.pi * i / n)) for i in range(n + 1)]
    down = [(cx + rx - 2 * rx * i / n, cy + ry * bottom * math.sin(math.pi * i / n)) for i in range(n + 1)]
    return up + down


def eyes(pen, squint=0.55, size=0.05, tilt=0.0, glint=True):
    for s in (-1, 1):
        cx = 0.5 + s * EYE_X
        pts = lens(cx, EYE_Y, size, size, squint, 0.45)
        pts = [(x, y + s * tilt * (x - cx)) for x, y in pts]
        pen.poly(pts, INK)
        if glint:
            pen.ellipse((cx - 0.012 * s + 0.01, EYE_Y - 0.012), 0.011, 0.011, GLINT)


def brows(pen, inner_y, outer_y, thick=0.032, inner=0.06, outer=0.25, bend=0.0, lift=(0.0, 0.0), colour=INK):
    """Both brows; `lift` raises the picture's left and right brow (share of the picture)."""
    for s, up in zip((-1, 1), lift):
        a = (0.5 + s * inner, inner_y - up)
        b = (0.5 + s * outer, outer_y - up * 1.3)
        top = curve(a, b, bend * s)
        bottom = [(x, y + thick * (0.55 + 0.45 * (1 - abs(x - 0.5 - s * inner) / (outer - inner))))
                  for x, y in reversed(top)]
        pen.poly(top + bottom, colour, INK if colour != INK else None, 0.005)


def stubble(pen, colour=(60, 46, 36, 70), seed=3):
    import random
    rnd = random.Random(seed)
    for _ in range(900):
        x, y = rnd.uniform(0.2, 0.8), rnd.uniform(0.6, 0.92)
        r = math.hypot((x - 0.5) / 0.32, (y - 0.68) / 0.27)
        if r < 1 and not (abs(x - 0.5) < 0.11 and abs(y - MOUTH_Y) < 0.03):
            pen.ellipse((x, y), 0.0032, 0.0032, colour)


def nose(pen):
    pen.line(curve((0.515, 0.55), (0.49, 0.6), -0.012), SHADE, 0.012)


# ---------------------------------------------------------------- the faces
def drover(pen):
    """A trail-worn cowhand: hard squint, brows down, horseshoe moustache, stubble."""
    stubble(pen)
    pen.ellipse((0.5 - EYE_X, EYE_Y + 0.045), 0.07, 0.02, SHADE)
    pen.ellipse((0.5 + EYE_X, EYE_Y + 0.045), 0.07, 0.02, SHADE)
    eyes(pen, squint=0.42, size=0.052, tilt=0.12)
    brows(pen, inner_y=0.41, outer_y=0.375, thick=0.036, bend=-0.01)
    nose(pen)
    stache = (78, 54, 36, 255)
    pts = [(0.4, 0.655), (0.45, 0.635), (0.5, 0.645), (0.55, 0.635), (0.6, 0.655),
           (0.615, 0.7), (0.62, 0.79), (0.59, 0.795), (0.575, 0.71), (0.5, 0.685),
           (0.425, 0.71), (0.41, 0.795), (0.38, 0.79), (0.385, 0.7)]
    pen.poly(pts, stache, INK, 0.008)
    pen.line([(0.47, 0.725), (0.53, 0.725)], INK, 0.009)
    pen.line(curve((0.34, 0.37), (0.36, 0.43), 0.004), (150, 96, 80, 140), 0.008)  # old scar through the brow


def kid(pen):
    """A young hand: clean-shaven, a cocky half smile, freckles."""
    eyes(pen, squint=0.75, size=0.048)
    brows(pen, inner_y=0.385, outer_y=0.37, thick=0.026, bend=0.012)
    nose(pen)
    for x, y in ((0.36, 0.58), (0.39, 0.6), (0.34, 0.61), (0.64, 0.58), (0.61, 0.6), (0.66, 0.61)):
        pen.ellipse((x, y), 0.006, 0.006, (150, 90, 60, 120))
    pen.line(curve((0.44, 0.705), (0.57, 0.69), 0.02), INK, 0.011)
    pen.line(curve((0.57, 0.69), (0.59, 0.675), 0.0), INK, 0.009)


def grizzled(pen):
    """An old hand: one eye screwed shut, a short grey beard and moustache."""
    beard = (150, 140, 128, 255)
    pts = [(0.27, 0.6), (0.33, 0.66), (0.42, 0.64), (0.5, 0.65), (0.58, 0.64), (0.67, 0.66), (0.73, 0.6),
           (0.72, 0.76), (0.64, 0.86), (0.5, 0.9), (0.36, 0.86), (0.28, 0.76)]
    pen.poly(pts, beard, INK, 0.008)
    pen.poly([(0.43, 0.7), (0.57, 0.7), (0.55, 0.735), (0.45, 0.735)], (70, 40, 34, 255), INK, 0.006)
    for x in (0.36, 0.42, 0.58, 0.64):
        pen.line([(x, 0.76), (x + 0.005, 0.82)], (110, 102, 92, 255), 0.006)
    s = -1  # the open eye
    pen.poly(lens(0.5 + s * EYE_X, EYE_Y, 0.05, 0.05, 0.6, 0.45), INK)
    pen.ellipse((0.5 + s * EYE_X + 0.012, EYE_Y - 0.012), 0.011, 0.011, GLINT)
    pen.line(curve((0.5 + EYE_X - 0.05, EYE_Y + 0.005), (0.5 + EYE_X + 0.05, EYE_Y - 0.005), 0.012), INK, 0.014)
    brows(pen, inner_y=0.405, outer_y=0.385, thick=0.034, bend=-0.006)
    pen.line(curve((0.5 + EYE_X - 0.04, EYE_Y + 0.04), (0.5 + EYE_X + 0.05, EYE_Y + 0.03), -0.01), SHADE, 0.01)
    nose(pen)


def mutton_chops(pen, colour):
    """Sideburns down the cheeks, widening at the jaw, running into the moustache."""
    for s in (-1, 1):
        pts = [(0.5 + s * 0.3, 0.36), (0.5 + s * 0.325, 0.48), (0.5 + s * 0.325, 0.6), (0.5 + s * 0.29, 0.69),
               (0.5 + s * 0.21, 0.715), (0.5 + s * 0.13, 0.69), (0.5 + s * 0.06, 0.672), (0.5, 0.668),
               (0.5, 0.645), (0.5 + s * 0.07, 0.638), (0.5 + s * 0.16, 0.632), (0.5 + s * 0.235, 0.6),
               (0.5 + s * 0.258, 0.5), (0.5 + s * 0.262, 0.36)]
        pen.poly(pts, colour, None)
        pen.line(pts[:7], INK, 0.008)
        pen.line(pts[9:], INK, 0.008)
        pen.line([pts[-1], pts[0]], INK, 0.008)


def gunsmith(pen):
    """The gunsmith: round wire spectacles, mutton chops, one brow up, a dry smile."""
    mutton_chops(pen, (122, 104, 88, 255))
    pen.line(curve((0.45, 0.715), (0.56, 0.705), 0.012), INK, 0.01)
    eyes(pen, squint=0.6, size=0.032, glint=False)
    rim = (176, 138, 74, 255)
    for s in (-1, 1):
        c = (0.5 + s * EYE_X, EYE_Y)
        pen.ellipse(c, 0.085, 0.085, (220, 236, 240, 40), INK, 0.016)
        pen.ellipse(c, 0.08, 0.08, None, rim, 0.008)
        pen.line(curve((c[0] - 0.045, c[1] - 0.04), (c[0] + 0.01, c[1] - 0.065), -0.01), (255, 255, 255, 150), 0.01)
        pen.line([(0.5 + s * 0.255, EYE_Y - 0.01), (0.5 + s * 0.3, EYE_Y - 0.03)], INK, 0.012)
    pen.line(curve((0.5 - EYE_X + 0.085, EYE_Y - 0.01), (0.5 + EYE_X - 0.085, EYE_Y - 0.01), 0.02), INK, 0.012)
    brows(pen, inner_y=0.365, outer_y=0.355, thick=0.03, bend=0.008, lift=(0.0, 0.03))
    nose(pen)


def crows_feet(pen):
    for s in (-1, 1):
        x = 0.5 + s * (EYE_X + 0.075)
        for dy in (-0.012, 0.012):
            pen.line([(x, EYE_Y + dy), (x + s * 0.03, EYE_Y + dy * 2.2)], SHADE, 0.007)


def blush(pen, colour=(200, 90, 70, 60)):
    for s in (-1, 1):
        pen.ellipse((0.5 + s * 0.22, 0.6), 0.065, 0.035, colour)


def sheriff(pen):
    """The lawman: a level, steely squint, heavy brows, a thick chevron moustache."""
    stubble(pen, colour=(60, 46, 36, 45), seed=11)
    crows_feet(pen)
    eyes(pen, squint=0.38, size=0.05, tilt=0.05)
    brows(pen, inner_y=0.405, outer_y=0.39, thick=0.038, bend=-0.004)
    nose(pen)
    stache = (92, 76, 62, 255)
    pts = [(0.37, 0.668), (0.42, 0.64), (0.5, 0.632), (0.58, 0.64), (0.63, 0.668),
           (0.645, 0.708), (0.58, 0.7), (0.5, 0.705), (0.42, 0.7), (0.355, 0.708)]
    pen.poly(pts, stache, INK, 0.008)
    for x in (0.44, 0.5, 0.56):
        pen.line([(x, 0.65), (x, 0.69)], (70, 56, 46, 255), 0.005)
    pen.line([(0.465, 0.735), (0.535, 0.735)], INK, 0.009)


def clerk(pen):
    """The store clerk: neat brows, an attentive look, a pencil moustache, a polite smile."""
    eyes(pen, squint=0.7, size=0.044)
    brows(pen, inner_y=0.385, outer_y=0.375, thick=0.022, bend=0.01)
    nose(pen)
    for s in (-1, 1):
        pen.line([(0.5 + s * 0.012, 0.655), (0.5 + s * 0.085, 0.664)], (52, 36, 26, 255), 0.01)
    pen.line(curve((0.45, 0.705), (0.55, 0.705), 0.014), INK, 0.009)


def saddler(pen):
    """The saddler: focused squint, brows knit, a moustache running into a short goatee."""
    crows_feet(pen)
    eyes(pen, squint=0.48, size=0.047, tilt=0.08)
    brows(pen, inner_y=0.42, outer_y=0.385, thick=0.032, bend=-0.008)
    nose(pen)
    beard = (70, 50, 36, 255)
    pts = [(0.41, 0.665), (0.46, 0.645), (0.5, 0.652), (0.54, 0.645), (0.59, 0.665), (0.585, 0.71),
           (0.56, 0.76), (0.535, 0.83), (0.5, 0.85), (0.465, 0.83), (0.44, 0.76), (0.415, 0.71)]
    pen.poly(pts, beard, INK, 0.008)
    pen.poly([(0.46, 0.715), (0.54, 0.715), (0.53, 0.738), (0.47, 0.738)], (64, 34, 30, 255), INK, 0.005)


def farmer(pen):
    """The farmer: open friendly eyes, sunburnt cheeks, a chin-curtain beard with no moustache."""
    blush(pen)
    eyes(pen, squint=0.8, size=0.046)
    brows(pen, inner_y=0.375, outer_y=0.385, thick=0.026, bend=0.016)
    nose(pen)
    beard = (150, 96, 56, 255)
    outer = [(0.2, 0.5), (0.22, 0.66), (0.3, 0.8), (0.4, 0.88), (0.5, 0.905), (0.6, 0.88), (0.7, 0.8),
             (0.78, 0.66), (0.8, 0.5)]
    inner = [(0.755, 0.5), (0.73, 0.64), (0.66, 0.75), (0.58, 0.8), (0.5, 0.815), (0.42, 0.8), (0.34, 0.75),
             (0.27, 0.64), (0.245, 0.5)]
    pen.poly(outer + inner, beard, None)
    pen.line(outer, INK, 0.008)
    pen.line(inner, INK, 0.008)
    pen.line(curve((0.42, 0.69), (0.58, 0.69), 0.03), INK, 0.011)


def bartender(pen):
    """The bartender: bright eyes, one brow cocked, a waxed handlebar moustache, a grin."""
    blush(pen, (200, 100, 80, 40))
    eyes(pen, squint=0.72, size=0.046)
    brows(pen, inner_y=0.38, outer_y=0.37, thick=0.026, bend=0.012, lift=(0.0, 0.025))
    nose(pen)
    stache = (48, 34, 26, 255)
    for s in (-1, 1):
        pts = [(0.5, 0.645), (0.5 + s * 0.06, 0.648), (0.5 + s * 0.13, 0.665), (0.5 + s * 0.175, 0.66),
               (0.5 + s * 0.2, 0.635), (0.5 + s * 0.197, 0.612), (0.5 + s * 0.185, 0.61),
               (0.5 + s * 0.183, 0.635), (0.5 + s * 0.165, 0.648), (0.5 + s * 0.12, 0.682),
               (0.5 + s * 0.06, 0.678), (0.5, 0.672)]
        pen.poly(pts, stache, INK, 0.007)
    pen.line(curve((0.44, 0.712), (0.56, 0.712), 0.022), INK, 0.01)


GANG_RED = (150, 40, 34, 255)  # outfits.GANG_RED: every outlaw wears it


def bandana_mask(pen):
    """The outlaw's mask: a bandana tied over the nose and mouth."""
    pts = [(0.16, 0.555), (0.32, 0.535), (0.5, 0.53), (0.68, 0.535), (0.84, 0.555), (0.83, 0.7), (0.72, 0.82),
           (0.6, 0.9), (0.5, 0.96), (0.4, 0.9), (0.28, 0.82), (0.17, 0.7)]
    pen.poly(pts, GANG_RED, INK, 0.009)
    for a, b, bend in (((0.5, 0.56), (0.5, 0.9), 0.0), ((0.36, 0.6), (0.44, 0.86), 0.01), ((0.64, 0.6), (0.56, 0.86), -0.01)):
        pen.line(curve(a, b, bend), (90, 20, 18, 120), 0.009)
    for x, y in ((0.3, 0.64), (0.7, 0.64), (0.42, 0.76), (0.58, 0.76), (0.5, 0.67)):
        pen.ellipse((x, y), 0.008, 0.008, (236, 222, 200, 200))


def bandit(pen):
    """A masked bandit: hard, angry eyes over the gang's red bandana."""
    eyes(pen, squint=0.4, size=0.05, tilt=0.14)
    brows(pen, inner_y=0.42, outer_y=0.37, thick=0.036, bend=-0.012)
    bandana_mask(pen)


def snarl(pen):
    pen.line([(0.43, 0.72), (0.48, 0.705), (0.53, 0.712), (0.58, 0.69)], INK, 0.011)
    pen.poly([(0.535, 0.708), (0.55, 0.703), (0.548, 0.72), (0.537, 0.722)], (236, 228, 210, 255))


def bandit_scar(pen):
    """The bandit who wears his bandana round his neck: a scar over one eye, stubble, a snarl."""
    stubble(pen, colour=(54, 42, 34, 75), seed=31)
    eyes(pen, squint=0.5, size=0.05, tilt=0.1)
    brows(pen, inner_y=0.415, outer_y=0.38, thick=0.034, bend=-0.01)
    pen.line([(0.36, 0.33), (0.4, 0.52)], (150, 90, 80, 170), 0.012)
    nose(pen)
    snarl(pen)


def bandit_patch(pen):
    """The bandit with the bandana on his arm: a patch over one eye, a hard squint, stubble."""
    stubble(pen, colour=(54, 42, 34, 75), seed=37)
    s = -1  # the open eye
    pen.poly(lens(0.5 + s * EYE_X, EYE_Y, 0.05, 0.05, 0.4, 0.45), INK)
    pen.line([(0.2, 0.33), (0.5 + EYE_X, EYE_Y), (0.84, 0.56)], INK, 0.013)
    pen.ellipse((0.5 + EYE_X, EYE_Y + 0.005), 0.07, 0.058, INK)
    brows(pen, inner_y=0.42, outer_y=0.375, thick=0.036, bend=-0.012)
    nose(pen)
    pen.line(curve((0.44, 0.72), (0.57, 0.71), -0.012), INK, 0.011)


def gunslinger(pen):
    """The gunslinger: cold, level eyes, a thin moustache, stubble, a scar on the cheek."""
    stubble(pen, colour=(50, 40, 34, 60), seed=23)
    eyes(pen, squint=0.34, size=0.05, tilt=0.06, glint=False)
    brows(pen, inner_y=0.41, outer_y=0.385, thick=0.03, bend=-0.004)
    nose(pen)
    for s in (-1, 1):
        pen.line([(0.5 + s * 0.015, 0.652), (0.5 + s * 0.1, 0.672), (0.5 + s * 0.12, 0.72)], (40, 30, 24, 255), 0.011)
    pen.line([(0.47, 0.725), (0.53, 0.722)], INK, 0.009)
    pen.line([(0.68, 0.52), (0.72, 0.62)], (150, 90, 80, 160), 0.01)


def gangster(pen):
    """The gangster: a sneer on one side, a goatee, a gold tooth."""
    eyes(pen, squint=0.55, size=0.046, tilt=0.06)
    brows(pen, inner_y=0.4, outer_y=0.37, thick=0.028, bend=-0.006, lift=(0.0, 0.02))
    nose(pen)
    pen.poly([(0.46, 0.78), (0.54, 0.78), (0.525, 0.85), (0.5, 0.87), (0.475, 0.85)], (48, 34, 26, 255), INK, 0.006)
    pen.line([(0.43, 0.71), (0.5, 0.716), (0.57, 0.7), (0.6, 0.68)], INK, 0.011)
    pen.poly([(0.535, 0.708), (0.555, 0.705), (0.553, 0.722), (0.537, 0.724)], (220, 176, 70, 255))


def lashes(pen):
    for s in (-1, 1):
        x = 0.5 + s * (EYE_X + 0.048)
        pen.line([(x, EYE_Y - 0.012), (x + s * 0.028, EYE_Y - 0.03)], INK, 0.009)
        pen.line([(x - s * 0.015, EYE_Y - 0.03), (x + s * 0.008, EYE_Y - 0.052)], INK, 0.008)


def lips(pen, colour=(176, 74, 70, 255), smile=0.016, width=0.065):
    pen.poly([(0.5 - width, 0.71), (0.5, 0.7 + smile * 0.3), (0.5 + width, 0.71), (0.5 + width * 0.5, 0.735),
              (0.5, 0.742), (0.5 - width * 0.5, 0.735)], colour, None)
    pen.line(curve((0.5 - width, 0.71), (0.5 + width, 0.71), smile), INK, 0.008)


def waitress(pen):
    """The waitress: bright, welcoming eyes, an easy smile."""
    blush(pen, (210, 110, 100, 50))
    eyes(pen, squint=0.75, size=0.047)
    lashes(pen)
    brows(pen, inner_y=0.38, outer_y=0.37, thick=0.018, bend=0.014)
    nose(pen)
    lips(pen, smile=0.022)


def pioneer(pen):
    """The pioneer: steady eyes, freckles from the trail, a determined half smile."""
    for x, y in ((0.36, 0.58), (0.39, 0.6), (0.34, 0.61), (0.64, 0.58), (0.61, 0.6), (0.66, 0.61), (0.5, 0.56)):
        pen.ellipse((x, y), 0.006, 0.006, (150, 90, 60, 120))
    eyes(pen, squint=0.62, size=0.047, tilt=0.04)
    lashes(pen)
    brows(pen, inner_y=0.39, outer_y=0.375, thick=0.02, bend=0.006)
    nose(pen)
    lips(pen, colour=(160, 84, 74, 255), smile=0.01, width=0.055)


def teacher(pen):
    """The schoolteacher: small round spectacles, one brow raised, a prim smile."""
    eyes(pen, squint=0.65, size=0.04, glint=False)
    lashes(pen)
    rim = (120, 100, 80, 255)
    for s in (-1, 1):
        pen.ellipse((0.5 + s * EYE_X, EYE_Y), 0.07, 0.065, (220, 236, 240, 40), rim, 0.01)
    pen.line(curve((0.5 - EYE_X + 0.07, EYE_Y - 0.01), (0.5 + EYE_X - 0.07, EYE_Y - 0.01), 0.015), rim, 0.01)
    brows(pen, inner_y=0.37, outer_y=0.36, thick=0.018, bend=0.01, lift=(0.03, 0.0))
    nose(pen)
    lips(pen, colour=(168, 86, 82, 255), smile=0.01, width=0.05)


def cowgirl(pen):
    """The rancher: a confident look, one brow cocked, a crooked smile."""
    blush(pen, (210, 110, 90, 45))
    eyes(pen, squint=0.6, size=0.048, tilt=0.06)
    lashes(pen)
    brows(pen, inner_y=0.39, outer_y=0.37, thick=0.02, bend=0.008, lift=(0.0, 0.02))
    nose(pen)
    lips(pen, colour=(170, 80, 72, 255), smile=0.02, width=0.06)


def preacher(pen):
    """The preacher: solemn, heavy-lidded eyes, long grey sideburns, a thin, patient mouth."""
    grey = (150, 144, 138, 255)
    for s in (-1, 1):
        pts = [(0.5 + s * 0.3, 0.36), (0.5 + s * 0.33, 0.5), (0.5 + s * 0.32, 0.64), (0.5 + s * 0.27, 0.7),
               (0.5 + s * 0.255, 0.6), (0.5 + s * 0.265, 0.36)]
        pen.poly(pts, grey, INK, 0.007)
    eyes(pen, squint=0.35, size=0.046, glint=False)
    for s in (-1, 1):
        pen.line(curve((0.5 + s * (EYE_X - 0.05), EYE_Y - 0.03), (0.5 + s * (EYE_X + 0.05), EYE_Y - 0.03), 0.0), INK, 0.012)
    brows(pen, inner_y=0.375, outer_y=0.39, thick=0.022, bend=0.01)
    nose(pen)
    pen.line([(0.45, 0.72), (0.55, 0.72)], INK, 0.009)


def deputy(pen):
    """The deputy: young and earnest, brows set, a short moustache."""
    stubble(pen, colour=(60, 46, 36, 35), seed=41)
    eyes(pen, squint=0.62, size=0.048, tilt=0.03)
    brows(pen, inner_y=0.4, outer_y=0.38, thick=0.03, bend=-0.004)
    nose(pen)
    pen.poly([(0.42, 0.66), (0.5, 0.648), (0.58, 0.66), (0.575, 0.684), (0.5, 0.676), (0.425, 0.684)],
             (84, 58, 40, 255), INK, 0.006)
    pen.line([(0.46, 0.725), (0.54, 0.725)], INK, 0.009)


def conductor(pen):
    """The conductor: kindly eyes, rosy cheeks, a big grey walrus moustache."""
    blush(pen, (200, 100, 80, 45))
    eyes(pen, squint=0.62, size=0.045)
    crows_feet(pen)
    brows(pen, inner_y=0.385, outer_y=0.37, thick=0.03, bend=0.01)
    nose(pen)
    pts = [(0.36, 0.67), (0.42, 0.635), (0.5, 0.63), (0.58, 0.635), (0.64, 0.67), (0.65, 0.73), (0.6, 0.72),
           (0.55, 0.745), (0.5, 0.735), (0.45, 0.745), (0.4, 0.72), (0.35, 0.73)]
    pen.poly(pts, (184, 178, 170, 255), INK, 0.008)


def scout(pen):
    """The scout: calm, watchful eyes and strong level brows."""
    eyes(pen, squint=0.5, size=0.048)
    brows(pen, inner_y=0.395, outer_y=0.39, thick=0.032, bend=-0.002)
    nose(pen)
    pen.line(curve((0.5, 0.52), (0.52, 0.6), -0.01), SHADE, 0.012)
    pen.line([(0.455, 0.715), (0.545, 0.715)], INK, 0.01)


def weaver(pen):
    """The weaver: warm eyes and a gentle smile."""
    blush(pen, (190, 100, 80, 35))
    eyes(pen, squint=0.66, size=0.047)
    lashes(pen)
    brows(pen, inner_y=0.385, outer_y=0.375, thick=0.02, bend=0.01)
    nose(pen)
    lips(pen, colour=(150, 76, 68, 255), smile=0.018, width=0.06)


def soot(pen, spots):
    for x, y, r in spots:
        pen.ellipse((x, y), r, r * 0.7, (40, 30, 26, 60))


def breaker(pen):
    """The horse breaker: sure, steady eyes and a quiet half smile."""
    eyes(pen, squint=0.55, size=0.048, tilt=0.03)
    brows(pen, inner_y=0.395, outer_y=0.385, thick=0.03, bend=0.002)
    nose(pen)
    pen.line(curve((0.45, 0.715), (0.56, 0.705), 0.012), INK, 0.01)


def forgeman(pen):
    """The forge smith: heavy brows, a full dark beard, soot on the cheeks."""
    soot(pen, ((0.3, 0.58, 0.05), (0.7, 0.5, 0.04)))
    eyes(pen, squint=0.48, size=0.047, tilt=0.05)
    brows(pen, inner_y=0.405, outer_y=0.38, thick=0.04, bend=-0.008)
    nose(pen)
    beard = (40, 30, 24, 255)
    pts = [(0.25, 0.55), (0.32, 0.64), (0.42, 0.635), (0.5, 0.645), (0.58, 0.635), (0.68, 0.64), (0.75, 0.55),
           (0.76, 0.72), (0.66, 0.86), (0.5, 0.93), (0.34, 0.86), (0.24, 0.72)]
    pen.poly(pts, beard, INK, 0.008)
    pen.poly([(0.44, 0.7), (0.56, 0.7), (0.545, 0.73), (0.455, 0.73)], (90, 44, 36, 255), INK, 0.005)


def miner(pen):
    """The miner: tired eyes, a drooping moustache, mine dirt on the face."""
    soot(pen, ((0.28, 0.62, 0.06), (0.66, 0.36, 0.05), (0.72, 0.64, 0.04)))
    eyes(pen, squint=0.5, size=0.046)
    crows_feet(pen)
    brows(pen, inner_y=0.385, outer_y=0.395, thick=0.03, bend=0.004)
    nose(pen)
    pts = [(0.4, 0.665), (0.46, 0.645), (0.5, 0.652), (0.54, 0.645), (0.6, 0.665), (0.6, 0.72), (0.57, 0.725),
           (0.55, 0.685), (0.5, 0.678), (0.45, 0.685), (0.43, 0.725), (0.4, 0.72)]
    pen.poly(pts, (88, 64, 44, 255), INK, 0.007)


# ---------------------------------------------------------------- the trades batch (2026-12-05)
GREY_HAIR = (176, 170, 160, 255)
WHITE_HAIR = (230, 226, 218, 255)
DARK_HAIR = (36, 28, 24, 255)
DUST = (150, 120, 90, 60)


def closed_eye(pen, s, tilt=0.012):
    """One eye screwed shut: a curved lid line."""
    pen.line(curve((0.5 + s * EYE_X - 0.05, EYE_Y + 0.005), (0.5 + s * EYE_X + 0.05, EYE_Y - 0.005), tilt), INK, 0.014)


def one_eye(pen, s, squint=0.6, size=0.05, glint_dx=0.012):
    pen.poly(lens(0.5 + s * EYE_X, EYE_Y, size, size, squint, 0.45), INK)
    pen.ellipse((0.5 + s * EYE_X + glint_dx, EYE_Y - 0.012), 0.011, 0.011, GLINT)


def moustache(pen, colour, width=0.1, drop=0.0, top=0.64, thick=0.035):
    """A plain moustache under the nose; `drop` lets the ends hang down past the mouth."""
    pts = [(0.5 - width, top + 0.02), (0.5 - width * 0.5, top), (0.5, top + 0.005), (0.5 + width * 0.5, top),
           (0.5 + width, top + 0.02), (0.5 + width + 0.01, top + thick + drop), (0.5 + width - 0.02, top + thick + drop),
           (0.5 + width * 0.5, top + thick), (0.5, top + thick - 0.005), (0.5 - width * 0.5, top + thick),
           (0.5 - width + 0.02, top + thick + drop), (0.5 - width - 0.01, top + thick + drop)]
    pen.poly(pts, colour, INK, 0.007)


def full_beard(pen, colour, bottom=0.9, top=0.5, width=0.3):
    """A full beard from the cheekbones round the chin, the mouth showing as a gap."""
    pts = [(0.5 - width, top), (0.5 - width + 0.02, top + 0.15), (0.5 - width * 0.85, top + 0.28),
           (0.5 - width * 0.55, bottom - 0.04), (0.5, bottom), (0.5 + width * 0.55, bottom - 0.04),
           (0.5 + width * 0.85, top + 0.28), (0.5 + width - 0.02, top + 0.15), (0.5 + width, top),
           (0.5 + width * 0.7, top + 0.1), (0.5 + width * 0.35, 0.63), (0.5, 0.64), (0.5 - width * 0.35, 0.63),
           (0.5 - width * 0.7, top + 0.1)]
    pen.poly(pts, colour, INK, 0.008)


def hair_strokes(pen, colour, box, n=14, seed=5, length=0.04):
    """Short darker strokes over a beard, so it reads as hair."""
    import random
    rnd = random.Random(seed)
    (x0, y0), (x1, y1) = box
    for _ in range(n):
        x, y = rnd.uniform(x0, x1), rnd.uniform(y0, y1)
        pen.line([(x, y), (x + rnd.uniform(-0.01, 0.01), y + length)], colour, 0.006)


def doctor(pen):
    """The doctor: pince-nez on a cord, a level professional look, a neat moustache and pointed goatee."""
    eyes(pen, squint=0.6, size=0.04, glint=False)
    rim = (176, 138, 74, 255)
    for s in (-1, 1):
        c = (0.5 + s * EYE_X, EYE_Y)
        pen.ellipse(c, 0.07, 0.06, (220, 236, 240, 40), INK, 0.012)
        pen.ellipse(c, 0.066, 0.056, None, rim, 0.006)
    pen.line(curve((0.5 - EYE_X + 0.07, EYE_Y - 0.01), (0.5 + EYE_X - 0.07, EYE_Y - 0.01), 0.03), INK, 0.012)
    pen.line(curve((0.5 + EYE_X + 0.07, EYE_Y + 0.01), (0.8, 0.86), -0.05), (60, 50, 40, 200), 0.006)
    brows(pen, inner_y=0.375, outer_y=0.365, thick=0.024, bend=0.008)
    nose(pen)
    hair = (88, 66, 50, 255)
    moustache(pen, hair, width=0.08, thick=0.03)
    pen.poly([(0.46, 0.76), (0.54, 0.76), (0.53, 0.83), (0.5, 0.89), (0.47, 0.83)], hair, INK, 0.006)
    pen.line([(0.46, 0.722), (0.54, 0.722)], INK, 0.009)


def banker(pen):
    """The banker: well fed and pleased, a monocle in one eye, grey mutton chops into the moustache."""
    blush(pen, (200, 110, 90, 55))
    mutton_chops(pen, GREY_HAIR)
    pen.line(curve((0.43, 0.715), (0.57, 0.715), 0.02), INK, 0.01)
    pen.line(curve((0.38, 0.9), (0.62, 0.9), 0.03), SHADE, 0.014)  # the double chin
    one_eye(pen, -1, squint=0.55, size=0.045)
    one_eye(pen, 1, squint=0.75, size=0.048)
    c = (0.5 + EYE_X, EYE_Y)
    pen.ellipse(c, 0.078, 0.078, (220, 236, 240, 50), INK, 0.012)
    pen.ellipse(c, 0.072, 0.072, None, (214, 172, 92, 255), 0.008)
    pen.line(curve((c[0] + 0.07, c[1] + 0.03), (0.86, 0.8), -0.04), (214, 172, 92, 220), 0.006)
    brows(pen, inner_y=0.385, outer_y=0.375, thick=0.026, bend=0.01, lift=(0.0, 0.03), colour=GREY_HAIR)
    nose(pen)


def tailor(pen):
    """The tailor: half-moon reading glasses low on her nose, a pin held in her lips."""
    eyes(pen, squint=0.62, size=0.044)
    lashes(pen)
    brows(pen, inner_y=0.385, outer_y=0.37, thick=0.018, bend=0.012, lift=(0.0, 0.02))
    nose(pen)
    rim = (150, 120, 80, 255)
    for s in (-1, 1):  # half-moon lenses: only the bottom halves
        cx = 0.5 + s * EYE_X
        pts = [(cx - 0.075 + 0.15 * i / 16, EYE_Y + 0.03 + 0.065 * math.sin(math.pi * i / 16)) for i in range(17)]
        pen.poly(pts, (220, 236, 240, 50))
        pen.line(pts + [pts[0]], rim, 0.009)
    pen.line([(0.5 - EYE_X + 0.075, EYE_Y + 0.035), (0.5 + EYE_X - 0.075, EYE_Y + 0.035)], rim, 0.009)
    lips(pen, colour=(160, 70, 76, 255), smile=0.006, width=0.05)
    pen.line([(0.53, 0.718), (0.65, 0.7)], (200, 202, 208, 255), 0.007)
    pen.ellipse((0.655, 0.699), 0.011, 0.011, (40, 60, 140, 255))


def stableman(pen):
    """The stable master: weathered, grey stubble and brows, a short pipe in the corner of his mouth."""
    stubble(pen, colour=(120, 112, 104, 70), seed=51)
    crows_feet(pen)
    eyes(pen, squint=0.5, size=0.046, tilt=0.04)
    brows(pen, inner_y=0.4, outer_y=0.38, thick=0.04, bend=-0.006, colour=GREY_HAIR)
    nose(pen)
    moustache(pen, GREY_HAIR, width=0.09, thick=0.032)
    pen.line([(0.45, 0.722), (0.55, 0.722)], INK, 0.009)
    wood = (110, 70, 44, 255)
    pen.poly([(0.55, 0.715), (0.68, 0.745), (0.678, 0.76), (0.548, 0.73)], (40, 32, 28, 255), INK, 0.005)
    pen.poly([(0.67, 0.69), (0.74, 0.69), (0.735, 0.79), (0.675, 0.79)], wood, INK, 0.008)
    pen.ellipse((0.705, 0.69), 0.035, 0.01, (40, 30, 26, 255))


def hotelier(pen):
    """The hotel clerk: eager raised brows, a broad welcoming smile, short neat sideburns."""
    for s in (-1, 1):
        pen.poly([(0.5 + s * 0.295, 0.37), (0.5 + s * 0.3, 0.46), (0.5 + s * 0.282, 0.47), (0.5 + s * 0.278, 0.37)],
                 (78, 58, 42, 255))
    eyes(pen, squint=0.82, size=0.044)
    brows(pen, inner_y=0.355, outer_y=0.365, thick=0.022, bend=0.018)
    nose(pen)
    pen.poly(curve((0.41, 0.685), (0.59, 0.685), 0.06), (90, 40, 36, 255), INK, 0.01)
    pen.poly([(0.43, 0.69), (0.57, 0.69), (0.56, 0.705), (0.44, 0.705)], (246, 242, 232, 255))
    for s in (-1, 1):
        pen.line([(0.5 + s * 0.095, 0.675), (0.5 + s * 0.11, 0.7)], SHADE, 0.008)


def assayer(pen):
    """The assayer: a jeweller's loupe screwed into one eye, the other squeezed shut, a thin moustache."""
    closed_eye(pen, -1)
    c = (0.5 + EYE_X, EYE_Y)
    pen.ellipse(c, 0.085, 0.085, (44, 40, 38, 255), INK, 0.01)
    pen.ellipse(c, 0.06, 0.06, (200, 224, 232, 255), INK, 0.006)
    pen.poly(lens(c[0], c[1], 0.042, 0.042, 0.85, 0.7), INK)
    pen.ellipse((c[0] + 0.015, c[1] - 0.018), 0.012, 0.012, GLINT)
    brows(pen, inner_y=0.405, outer_y=0.4, thick=0.026, bend=-0.004, lift=(0.0, 0.035))
    nose(pen)
    for s in (-1, 1):
        pen.line([(0.5 + s * 0.012, 0.655), (0.5 + s * 0.09, 0.666)], (70, 52, 40, 255), 0.009)
    pen.line(curve((0.46, 0.72), (0.54, 0.72), -0.006), INK, 0.009)


def trapper(pen):
    """The trapper: a great bushy beard and moustache, sharp eyes under heavy brows."""
    beard = (104, 72, 48, 255)
    full_beard(pen, beard, bottom=0.98, top=0.46, width=0.34)
    hair_strokes(pen, (70, 46, 30, 255), ((0.24, 0.62), (0.76, 0.9)), n=40, seed=71)
    moustache(pen, beard, width=0.14, drop=0.06, top=0.63, thick=0.05)
    pen.ellipse((0.5, 0.73), 0.035, 0.012, (60, 34, 28, 255))
    eyes(pen, squint=0.55, size=0.045)
    brows(pen, inner_y=0.405, outer_y=0.38, thick=0.042, bend=-0.01)
    nose(pen)


def fence(pen):
    """The fence: eyes slid to one side, a thin curled moustache, a sly grin."""
    stubble(pen, colour=(54, 42, 34, 55), seed=61)
    for s in (-1, 1):
        one_eye(pen, s, squint=0.48, size=0.047, glint_dx=-0.028)
    brows(pen, inner_y=0.395, outer_y=0.375, thick=0.026, bend=0.004, lift=(0.03, 0.0))
    nose(pen)
    for s in (-1, 1):
        pen.line(curve((0.5 + s * 0.01, 0.655), (0.5 + s * 0.12, 0.65), 0.012 * s), (40, 30, 24, 255), 0.009)
        pen.line(curve((0.5 + s * 0.12, 0.65), (0.5 + s * 0.13, 0.625), -0.01 * s), (40, 30, 24, 255), 0.007)
    pen.line(curve((0.43, 0.7), (0.58, 0.72), 0.028), INK, 0.011)


def driver(pen):
    """The stage driver: squinting into the wind, road dust round the eyes, a big drooping moustache."""
    for s in (-1, 1):
        pen.ellipse((0.5 + s * EYE_X, EYE_Y + 0.01), 0.1, 0.07, DUST)
    crows_feet(pen)
    eyes(pen, squint=0.3, size=0.05, tilt=0.1)
    brows(pen, inner_y=0.41, outer_y=0.385, thick=0.036, bend=-0.008)
    nose(pen)
    moustache(pen, (120, 96, 72, 255), width=0.13, drop=0.09, thick=0.045)
    pen.line([(0.47, 0.73), (0.53, 0.73)], INK, 0.009)


def undertaker(pen):
    """The undertaker: gaunt, hollow cheeks, heavy lids, a long thin mouth turned down."""
    for s in (-1, 1):
        pen.line(curve((0.5 + s * 0.24, 0.6), (0.5 + s * 0.19, 0.7), 0.012 * s), SHADE, 0.022)
        pen.ellipse((0.5 + s * EYE_X, EYE_Y + 0.05), 0.06, 0.018, SHADE)
    eyes(pen, squint=0.32, size=0.042, glint=False)
    for s in (-1, 1):
        pen.line(curve((0.5 + s * (EYE_X - 0.05), EYE_Y - 0.028), (0.5 + s * (EYE_X + 0.05), EYE_Y - 0.022), 0.0),
                 INK, 0.01)
    brows(pen, inner_y=0.37, outer_y=0.4, thick=0.02, bend=0.004)
    pen.line([(0.505, 0.5), (0.49, 0.63)], SHADE, 0.012)
    pen.line(curve((0.43, 0.745), (0.57, 0.745), -0.018), INK, 0.009)


def gravedigger(pen):
    """The gravedigger: an old man's gap-toothed grin, grey stubble, one eye screwed up."""
    stubble(pen, colour=(120, 112, 104, 80), seed=81)
    one_eye(pen, -1, squint=0.6, size=0.047)
    closed_eye(pen, 1)
    brows(pen, inner_y=0.39, outer_y=0.37, thick=0.03, bend=0.004, lift=(0.02, 0.0), colour=GREY_HAIR)
    nose(pen)
    mouth = curve((0.4, 0.69), (0.6, 0.69), 0.055)
    pen.poly(mouth, (70, 34, 30, 255), INK, 0.01)
    for x in (0.445, 0.475, 0.535, 0.565):  # one front tooth gone
        pen.poly([(x - 0.013, 0.693), (x + 0.013, 0.693), (x + 0.012, 0.715), (x - 0.012, 0.715)], (232, 222, 196, 255))


def trooper(pen):
    """The cavalry trooper: steady level eyes and a neat moustache."""
    eyes(pen, squint=0.55, size=0.047)
    brows(pen, inner_y=0.395, outer_y=0.385, thick=0.032, bend=-0.002)
    nose(pen)
    moustache(pen, DARK_HAIR, width=0.085, thick=0.028)
    pen.line([(0.465, 0.722), (0.535, 0.722)], INK, 0.009)


def officer(pen):
    """The cavalry officer: a stern stare, a waxed moustache and a pointed imperial."""
    hair = (150, 110, 72, 255)
    eyes(pen, squint=0.45, size=0.047, tilt=0.06)
    brows(pen, inner_y=0.405, outer_y=0.38, thick=0.034, bend=-0.008)
    nose(pen)
    for s in (-1, 1):
        pts = [(0.5, 0.648), (0.5 + s * 0.07, 0.65), (0.5 + s * 0.15, 0.662), (0.5 + s * 0.2, 0.64), (0.5 + s * 0.215, 0.61),
               (0.5 + s * 0.2, 0.63), (0.5 + s * 0.15, 0.675), (0.5 + s * 0.07, 0.676), (0.5, 0.672)]
        pen.poly(pts, hair, INK, 0.006)
    pen.poly([(0.48, 0.76), (0.52, 0.76), (0.505, 0.85), (0.495, 0.85)], hair, INK, 0.005)
    pen.line([(0.46, 0.722), (0.54, 0.722)], INK, 0.009)


def padre(pen):
    """The padre: kind, crinkled eyes, soft grey brows, a gentle smile."""
    blush(pen, (200, 110, 90, 35))
    crows_feet(pen)
    eyes(pen, squint=0.62, size=0.044)
    brows(pen, inner_y=0.38, outer_y=0.385, thick=0.026, bend=0.014, colour=GREY_HAIR)
    nose(pen)
    pen.line(curve((0.44, 0.705), (0.56, 0.705), 0.024), INK, 0.01)


def vaquero(pen):
    """The vaquero: a confident look and a thick black moustache drooping past the mouth."""
    stubble(pen, colour=(54, 42, 34, 40), seed=91)
    eyes(pen, squint=0.55, size=0.048, tilt=0.05)
    brows(pen, inner_y=0.4, outer_y=0.38, thick=0.034, bend=-0.004)
    nose(pen)
    moustache(pen, DARK_HAIR, width=0.12, drop=0.08, thick=0.042)
    pen.line([(0.47, 0.728), (0.53, 0.728)], INK, 0.009)


def lumberjack(pen):
    """The lumberjack: a big ginger beard, rosy cheeks, a hearty grin."""
    blush(pen, (210, 100, 80, 60))
    beard = (178, 96, 46, 255)
    full_beard(pen, beard, bottom=0.94, top=0.48, width=0.32)
    hair_strokes(pen, (130, 66, 30, 255), ((0.26, 0.62), (0.74, 0.88)), n=34, seed=101)
    pen.poly(curve((0.42, 0.68), (0.58, 0.68), 0.05), (80, 36, 30, 255), INK, 0.009)
    pen.poly([(0.44, 0.683), (0.56, 0.683), (0.55, 0.698), (0.45, 0.698)], (244, 238, 224, 255))
    moustache(pen, beard, width=0.12, top=0.635, thick=0.04)
    crows_feet(pen)
    eyes(pen, squint=0.5, size=0.046)
    brows(pen, inner_y=0.385, outer_y=0.37, thick=0.034, bend=0.01, colour=beard)
    nose(pen)


def prospector(pen):
    """The old prospector: a long white beard, wild brows, one eye wide with gold fever."""
    full_beard(pen, WHITE_HAIR, bottom=1.0, top=0.5, width=0.31)
    hair_strokes(pen, (190, 184, 174, 255), ((0.25, 0.62), (0.75, 0.95)), n=40, seed=111, length=0.05)
    moustache(pen, WHITE_HAIR, width=0.13, drop=0.05, top=0.635, thick=0.045)
    one_eye(pen, -1, squint=0.55, size=0.045)
    one_eye(pen, 1, squint=0.95, size=0.06)
    brows(pen, inner_y=0.4, outer_y=0.36, thick=0.04, bend=0.01, lift=(0.0, 0.03), colour=WHITE_HAIR)
    for s, x in ((-1, 0.27), (1, 0.73)):  # stray hairs off the brows
        pen.line([(x, 0.36), (x + s * 0.04, 0.33)], INK, 0.006)
    nose(pen)


def cardsharp(pen):
    """The card sharp: a knowing smirk, one brow raised, a pencil moustache and a tuft under the lip."""
    eyes(pen, squint=0.5, size=0.046, tilt=0.03)
    brows(pen, inner_y=0.39, outer_y=0.37, thick=0.024, bend=0.006, lift=(0.0, 0.035))
    nose(pen)
    for s in (-1, 1):
        pen.line([(0.5 + s * 0.012, 0.656), (0.5 + s * 0.095, 0.662)], DARK_HAIR, 0.009)
    pen.line(curve((0.45, 0.722), (0.58, 0.705), 0.02), INK, 0.01)
    pen.poly([(0.49, 0.755), (0.51, 0.755), (0.505, 0.79), (0.495, 0.79)], DARK_HAIR)


def pianist(pen):
    """The piano player: round spectacles, a cheerful grin, a small brush moustache."""
    eyes(pen, squint=0.7, size=0.038, glint=False)
    wire = (176, 138, 74, 255)
    for s in (-1, 1):
        pen.ellipse((0.5 + s * EYE_X, EYE_Y), 0.068, 0.068, (220, 236, 240, 40), INK, 0.011)
        pen.ellipse((0.5 + s * EYE_X, EYE_Y), 0.064, 0.064, None, wire, 0.006)
    pen.line(curve((0.5 - EYE_X + 0.068, EYE_Y - 0.01), (0.5 + EYE_X - 0.068, EYE_Y - 0.01), 0.02), INK, 0.01)
    brows(pen, inner_y=0.36, outer_y=0.36, thick=0.024, bend=0.016)
    nose(pen)
    moustache(pen, (80, 56, 40, 255), width=0.05, thick=0.026)
    pen.line(curve((0.42, 0.7), (0.58, 0.7), 0.035), INK, 0.011)


def newsboy(pen):
    """The newsboy: freckles, brows up, mouth wide open calling the headlines."""
    for x, y in ((0.35, 0.58), (0.38, 0.6), (0.33, 0.61), (0.65, 0.58), (0.62, 0.6), (0.67, 0.61), (0.36, 0.55),
                 (0.64, 0.55)):
        pen.ellipse((x, y), 0.006, 0.006, (150, 90, 60, 130))
    eyes(pen, squint=0.85, size=0.048)
    brows(pen, inner_y=0.35, outer_y=0.36, thick=0.024, bend=0.016)
    nose(pen)
    pen.ellipse((0.5, 0.73), 0.055, 0.045, (80, 34, 32, 255), INK, 0.01)
    pen.ellipse((0.5, 0.755), 0.032, 0.016, (200, 100, 96, 255))


def photographer(pen):
    """The photographer: an appraising look, one eye narrowed as if sighting a picture, a small smile."""
    one_eye(pen, -1, squint=0.68, size=0.045)
    one_eye(pen, 1, squint=0.34, size=0.045)
    lashes(pen)
    brows(pen, inner_y=0.38, outer_y=0.37, thick=0.018, bend=0.01, lift=(0.015, -0.01))
    nose(pen)
    lips(pen, colour=(164, 82, 76, 255), smile=0.014, width=0.052)


def railman(pen):
    """The rail worker: strong level brows, a short boxed beard, a steady look."""
    beard = (40, 32, 28, 255)
    full_beard(pen, beard, bottom=0.86, top=0.5, width=0.27)
    moustache(pen, beard, width=0.1, top=0.636, thick=0.036)
    pen.line([(0.46, 0.725), (0.54, 0.725)], (120, 70, 60, 255), 0.01)
    eyes(pen, squint=0.55, size=0.047)
    brows(pen, inner_y=0.395, outer_y=0.39, thick=0.04, bend=-0.002)
    nose(pen)


def wagonmaster(pen):
    """The wagon master: a hard, far-seeing squint, deep crow's feet, a grey chevron moustache, stubble."""
    stubble(pen, colour=(120, 112, 104, 70), seed=121)
    crows_feet(pen)
    for s in (-1, 1):
        pen.line([(0.5 + s * (EYE_X + 0.07), EYE_Y + 0.04), (0.5 + s * (EYE_X + 0.11), EYE_Y + 0.07)], SHADE, 0.007)
    eyes(pen, squint=0.36, size=0.05, tilt=0.04)
    brows(pen, inner_y=0.405, outer_y=0.39, thick=0.04, bend=-0.006, colour=GREY_HAIR)
    nose(pen)
    moustache(pen, GREY_HAIR, width=0.12, thick=0.045)
    pen.line([(0.465, 0.73), (0.535, 0.73)], INK, 0.009)


def cook(pen):
    """The chuckwagon cook: a cranky scowl, a red nose, bushy grey brows and moustache."""
    stubble(pen, colour=(120, 112, 104, 70), seed=131)
    pen.ellipse((0.5, 0.585), 0.05, 0.035, (200, 90, 80, 110))
    eyes(pen, squint=0.4, size=0.046, tilt=0.12)
    brows(pen, inner_y=0.42, outer_y=0.365, thick=0.042, bend=-0.012, colour=GREY_HAIR)
    nose(pen)
    moustache(pen, GREY_HAIR, width=0.14, drop=0.03, thick=0.05)
    pen.line(curve((0.45, 0.745), (0.55, 0.745), -0.016), INK, 0.01)


def boss(pen):
    """The gang leader: cold heavy-lidded eyes, a scar from brow to jaw, a black Van Dyke, a sneer."""
    eyes(pen, squint=0.34, size=0.05, tilt=0.1, glint=False)
    for s in (-1, 1):
        pen.line(curve((0.5 + s * (EYE_X - 0.055), EYE_Y - 0.022), (0.5 + s * (EYE_X + 0.055), EYE_Y - 0.03), 0.0),
                 INK, 0.012)
    brows(pen, inner_y=0.415, outer_y=0.37, thick=0.036, bend=-0.012)
    nose(pen)
    for s in (-1, 1):
        pts = [(0.5, 0.645), (0.5 + s * 0.08, 0.648), (0.5 + s * 0.13, 0.67), (0.5 + s * 0.12, 0.685),
               (0.5 + s * 0.07, 0.672), (0.5, 0.668)]
        pen.poly(pts, DARK_HAIR, INK, 0.006)
    pen.poly([(0.455, 0.76), (0.545, 0.76), (0.53, 0.86), (0.5, 0.92), (0.47, 0.86)], DARK_HAIR, INK, 0.006)
    pen.line([(0.44, 0.72), (0.5, 0.726), (0.56, 0.712), (0.59, 0.695)], INK, 0.011)
    scar = (176, 100, 90, 200)
    pen.line([(0.6, 0.32), (0.66, 0.5), (0.7, 0.7)], scar, 0.014)
    for t in (0.25, 0.5, 0.75):
        x, y = 0.6 + 0.1 * t, 0.32 + 0.38 * t
        pen.line([(x - 0.018, y + 0.006), (x + 0.018, y - 0.006)], scar, 0.006)


def rustler(pen):
    """The rustler: young and cocky, a chipped-tooth grin, stubble, a nick on the chin."""
    stubble(pen, colour=(54, 42, 34, 60), seed=141)
    eyes(pen, squint=0.5, size=0.047, tilt=0.08)
    brows(pen, inner_y=0.4, outer_y=0.37, thick=0.028, bend=-0.006, lift=(0.0, 0.025))
    nose(pen)
    pen.poly(curve((0.43, 0.7), (0.58, 0.69), 0.04), (80, 36, 30, 255), INK, 0.009)
    pen.poly([(0.46, 0.703), (0.5, 0.703), (0.5, 0.716), (0.46, 0.716)], (240, 232, 214, 255))
    pen.poly([(0.51, 0.703), (0.55, 0.701), (0.55, 0.709), (0.53, 0.714), (0.51, 0.714)], (240, 232, 214, 255))
    pen.line([(0.55, 0.84), (0.58, 0.86)], (150, 90, 80, 170), 0.009)


def jumper(pen):
    """The claim jumper: a snarl under a scraggly moustache, a broken nose, dirt on the cheeks."""
    soot(pen, ((0.3, 0.6, 0.05), (0.72, 0.4, 0.04)))
    stubble(pen, colour=(54, 42, 34, 70), seed=151)
    eyes(pen, squint=0.42, size=0.048, tilt=0.14)
    brows(pen, inner_y=0.425, outer_y=0.37, thick=0.036, bend=-0.012)
    pen.line([(0.51, 0.5), (0.53, 0.55), (0.49, 0.6)], SHADE, 0.014)  # broken and set crooked
    for s in (-1, 1):
        for k in range(4):
            x = 0.5 + s * (0.02 + 0.025 * k)
            pen.line([(x, 0.65), (x + s * 0.01, 0.69 + 0.005 * k)], (70, 52, 38, 255), 0.008)
    snarl(pen)


def robber(pen):
    """The train robber: narrowed eyes over the gang's red bandana, a scar through one brow."""
    eyes(pen, squint=0.35, size=0.05, tilt=0.1, glint=False)
    brows(pen, inner_y=0.415, outer_y=0.375, thick=0.034, bend=-0.01)
    pen.line([(0.64, 0.33), (0.68, 0.43)], (150, 90, 80, 170), 0.012)
    bandana_mask(pen)


FACES = {"drover": drover, "kid": kid, "grizzled": grizzled, "gunsmith": gunsmith, "sheriff": sheriff,
         "clerk": clerk, "saddler": saddler, "farmer": farmer, "bartender": bartender,
         "bandit": bandit, "bandit_scar": bandit_scar, "bandit_patch": bandit_patch, "gunslinger": gunslinger,
         "gangster": gangster,
         "waitress": waitress, "pioneer": pioneer, "teacher": teacher, "cowgirl": cowgirl,
         "preacher": preacher, "deputy": deputy, "conductor": conductor, "scout": scout, "weaver": weaver,
         "breaker": breaker, "forgeman": forgeman, "miner": miner,
         "doctor": doctor, "banker": banker, "tailor": tailor, "stableman": stableman, "hotelier": hotelier,
         "assayer": assayer, "trapper": trapper, "fence": fence, "driver": driver, "undertaker": undertaker,
         "gravedigger": gravedigger, "trooper": trooper, "officer": officer, "padre": padre, "vaquero": vaquero,
         "lumberjack": lumberjack, "prospector": prospector, "cardsharp": cardsharp, "pianist": pianist,
         "newsboy": newsboy, "photographer": photographer, "railman": railman, "wagonmaster": wagonmaster,
         "cook": cook, "boss": boss, "rustler": rustler, "jumper": jumper, "robber": robber}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, draw in FACES.items():
        pen = Pen()
        draw(pen)
        pen.save(OUT / f"{name}.png")
        print("wrote", name)


if __name__ == "__main__":
    main()
