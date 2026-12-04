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

    def poly(self, pts, fill, outline=None, width=0.0):
        self.d.polygon([self.p(*q) for q in pts], fill=fill)
        if outline:
            self.line(pts + [pts[0]], outline, width)

    def line(self, pts, colour, width):
        self.d.line([self.p(*q) for q in pts], fill=colour, width=self.w(width), joint="curve")
        r = width / 2
        for q in (pts[0], pts[-1]):  # round caps
            self.ellipse(q, r, r, colour)

    def ellipse(self, c, rx, ry, fill, outline=None, width=0.0):
        box = [self.p(c[0] - rx, c[1] - ry), self.p(c[0] + rx, c[1] + ry)]
        self.d.ellipse(box, fill=fill, outline=outline, width=self.w(width) if outline else 0)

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


def brows(pen, inner_y, outer_y, thick=0.032, inner=0.06, outer=0.25, bend=0.0, lift=(0.0, 0.0)):
    """Both brows; `lift` raises the picture's left and right brow (share of the picture)."""
    for s, up in zip((-1, 1), lift):
        a = (0.5 + s * inner, inner_y - up)
        b = (0.5 + s * outer, outer_y - up * 1.3)
        top = curve(a, b, bend * s)
        bottom = [(x, y + thick * (0.55 + 0.45 * (1 - abs(x - 0.5 - s * inner) / (outer - inner))))
                  for x, y in reversed(top)]
        pen.poly(top + bottom, INK)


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


def gunsmith(pen):
    """The gunsmith: round wire spectacles, mutton chops, one brow up, a dry smile."""
    chops = (122, 104, 88, 255)
    for s in (-1, 1):  # sideburns down the cheeks, widening at the jaw, into the moustache
        pts = [(0.5 + s * 0.3, 0.36), (0.5 + s * 0.325, 0.48), (0.5 + s * 0.325, 0.6), (0.5 + s * 0.29, 0.69),
               (0.5 + s * 0.21, 0.715), (0.5 + s * 0.13, 0.69), (0.5 + s * 0.06, 0.672), (0.5, 0.668),
               (0.5, 0.645), (0.5 + s * 0.07, 0.638), (0.5 + s * 0.16, 0.632), (0.5 + s * 0.235, 0.6),
               (0.5 + s * 0.258, 0.5), (0.5 + s * 0.262, 0.36)]
        pen.poly(pts, chops, None)
        pen.line(pts[:7], INK, 0.008)
        pen.line(pts[9:], INK, 0.008)
        pen.line([pts[-1], pts[0]], INK, 0.008)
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


FACES = {"drover": drover, "kid": kid, "grizzled": grizzled, "gunsmith": gunsmith, "sheriff": sheriff,
         "clerk": clerk, "saddler": saddler, "farmer": farmer, "bartender": bartender,
         "bandit": bandit, "bandit_scar": bandit_scar, "bandit_patch": bandit_patch, "gunslinger": gunslinger,
         "gangster": gangster,
         "waitress": waitress, "pioneer": pioneer, "teacher": teacher, "cowgirl": cowgirl,
         "preacher": preacher, "deputy": deputy, "conductor": conductor, "scout": scout, "weaver": weaver,
         "breaker": breaker, "forgeman": forgeman, "miner": miner}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, draw in FACES.items():
        pen = Pen()
        draw(pen)
        pen.save(OUT / f"{name}.png")
        print("wrote", name)


if __name__ == "__main__":
    main()
