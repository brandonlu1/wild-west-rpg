"""The Judge's face textures, one flat front picture per expression (user,
2026-12-02: "i think we can draw on the face tho"; picked: drawn faces, a
calm smile by default with a big grin swapped in for big moments).

Each picture covers the box TEX in head space (Roblox axes: x right, y up
from the bottom of the head, studs at R6 size). tools/monsters/judge.py
projects that box straight from the front onto the custom head's UVs, so a
point (x, y) here lands on the head at (x, y); faces of the head turned away
from the front all map to SKIN_CORNER, a plain skin pixel. In game the
expression is a swap of the head MeshPart's TextureID.

Style: flat colours with hard edges (cel), like the game's anime look. Calm
= the book's serene face (heavy lids, small closed smile). Grin = the
painted reference the user gave: dark sockets, small pale eyes with red
irises, a wide grin of big yellowed teeth.

Run with normal Python + Pillow (Blender's Python has no Pillow):
  python tools/monsters/judge_face.py [outdir]   (default art/monsters/judge)
Writes face_calm.png and face_grin.png (1024 px).
"""
import math
import os
import sys

TEX = {"x0": -0.85, "x1": 0.85, "y0": -0.05, "y1": 1.65, "size": 1024}
SKIN_CORNER = (0.004, 0.996)  # UV of a plain skin spot (top-left of the picture)
EXPRESSIONS = ("calm", "grin")

COL = {
    "skin": (238, 234, 229),
    "s1": (212, 204, 206),      # soft cel shadow
    "s2": (158, 144, 154),      # creases
    "deep": (96, 82, 96),       # grin eye sockets
    "line": (52, 42, 48),
    "white": (244, 241, 233),
    "iris": (188, 72, 78),
    "irisCalm": (128, 124, 134),
    "pupil": (20, 16, 18),
    "mouth": (62, 24, 30),
    "teeth": (230, 214, 168),
}
SS = 4  # drawn this many times bigger, then shrunk: smooth edges, still hard


def _bez(pts, n=28):
    """Points along a quadratic (3 points) or cubic (4 points) Bezier."""
    out = []
    for i in range(n + 1):
        t = i / n
        if len(pts) == 3:
            (a, b, c) = pts
            out.append(((1 - t) ** 2 * a[0] + 2 * (1 - t) * t * b[0] + t * t * c[0],
                        (1 - t) ** 2 * a[1] + 2 * (1 - t) * t * b[1] + t * t * c[1]))
        else:
            (a, b, c, d) = pts
            u = 1 - t
            out.append((u ** 3 * a[0] + 3 * u * u * t * b[0] + 3 * u * t * t * c[0] + t ** 3 * d[0],
                        u ** 3 * a[1] + 3 * u * u * t * b[1] + 3 * u * t * t * c[1] + t ** 3 * d[1]))
    return out


def _mirror(pts):
    return [(-x, y) for x, y in pts]


class Canvas:
    def __init__(self):
        from PIL import Image, ImageDraw
        self.S = TEX["size"] * SS
        self.img = Image.new("RGB", (self.S, self.S), COL["skin"])
        self.d = ImageDraw.Draw(self.img)

    def P(self, x, y):
        u = (x - TEX["x0"]) / (TEX["x1"] - TEX["x0"])
        v = (y - TEX["y0"]) / (TEX["y1"] - TEX["y0"])
        return (u * self.S, (1 - v) * self.S)

    def poly(self, pts, c):
        self.d.polygon([self.P(*p) for p in pts], fill=COL[c])

    def ell(self, cx, cy, rx, ry, c, rot=0.0, n=56):
        r = math.radians(rot)
        pts = []
        for k in range(n):
            a = 2 * math.pi * k / n
            x, y = rx * math.cos(a), ry * math.sin(a)
            pts.append((cx + x * math.cos(r) - y * math.sin(r), cy + x * math.sin(r) + y * math.cos(r)))
        self.poly(pts, c)

    def stroke(self, pts, w, c, taper=True):
        """A brush line of half width w (head units) along pts, tapered at both ends."""
        left, right = [], []
        n = len(pts)
        for i, (x, y) in enumerate(pts):
            ax, ay = pts[max(i - 1, 0)]
            bx, by = pts[min(i + 1, n - 1)]
            tx, ty = bx - ax, by - ay
            L = math.hypot(tx, ty) or 1
            nx, ny = -ty / L, tx / L
            t = i / (n - 1)
            ww = w * (math.sin(math.pi * t) ** 0.55 if taper else 1)
            left.append((x + nx * ww, y + ny * ww))
            right.append((x - nx * ww, y - ny * ww))
        self.poly(left + right[::-1], c)

    def both(self, fn, *args, **kw):
        """Draw a left/right pair: fn gets side s = 1 (his right, +x) and -1."""
        for s in (1, -1):
            fn(s, *args, **kw)

    def save(self, path):
        from PIL import Image
        self.img.resize((TEX["size"], TEX["size"]), Image.LANCZOS).save(path)


# ---------------------------------------------------------------- shared parts
def jaw(c, strong=False):
    """Shadow under the jowls and chin, and the jowl crease above it."""
    crease = _bez([(-0.84, 0.38), (-0.46, 0.04), (0.46, 0.04), (0.84, 0.38)], 40)
    c.poly(crease + [(0.86, -0.06), (-0.86, -0.06)], "s1")
    c.stroke(crease, 0.011 if strong else 0.008, "s2")


def nose(c, strong=False):
    c.poly(_bez([(-0.07, 0.5), (0, 0.475), (0.07, 0.5)]) + _bez([(0.07, 0.5), (0, 0.455), (-0.07, 0.5)]), "s1")
    c.both(lambda s: c.ell(s * 0.052, 0.513, 0.025, 0.013, "line", rot=-s * 22))
    if strong:
        c.both(lambda s: c.stroke(_bez([(s * 0.1, 0.58), (s * 0.115, 0.535), (s * 0.085, 0.505)]), 0.006, "s2"))


# ---------------------------------------------------------------- expressions
def calm(c):
    """The book's serene face: heavy lids, a small closed smile."""
    jaw(c)
    # eye sockets
    c.both(lambda s: c.ell(s * 0.25, 0.79, 0.16, 0.085, "s1"))
    c.both(lambda s: c.ell(s * 0.155, 0.75, 0.06, 0.05, "s1"))

    def eye(s):
        x, y = s * 0.25, 0.765
        top = _bez([(x - 0.09, y), (x, y + 0.036), (x + 0.09, y)])
        low = _bez([(x + 0.09, y), (x, y - 0.022), (x - 0.09, y)])
        c.poly(top + low, "white")
        c.ell(x + s * 0.004, y - 0.004, 0.03, 0.03, "irisCalm")
        c.ell(x + s * 0.004, y - 0.004, 0.011, 0.011, "pupil")
        # the heavy upper lid covers the top of the eye
        lid = _bez([(x - 0.095, y), (x, y + 0.02), (x + 0.095, y)])
        c.poly(lid + _bez([(x + 0.095, y), (x, y + 0.07), (x - 0.095, y)]), "s1")
        c.stroke(lid, 0.011, "line")
        c.stroke(_bez([(x - 0.07, y - 0.008), (x, y - 0.024), (x + 0.07, y - 0.008)]), 0.004, "s2")
        c.stroke(_bez([(x - 0.08, y + 0.045), (x, y + 0.07), (x + 0.085, y + 0.042)]), 0.004, "s2")  # lid crease
    c.both(eye)
    nose(c)
    # creases from the nose wings down past the mouth
    c.both(lambda s: c.stroke(_bez([(s * 0.125, 0.55), (s * 0.245, 0.47), (s * 0.255, 0.33)]), 0.008, "s2"))
    # a small closed smile, its corners tucked up
    c.stroke(_bez([(-0.18, 0.396), (0, 0.352), (0.18, 0.396)]), 0.011, "line")
    c.both(lambda s: c.stroke(_bez([(s * 0.165, 0.39), (s * 0.19, 0.398), (s * 0.205, 0.414)]), 0.006, "line"))
    c.poly(_bez([(-0.11, 0.345), (0, 0.332), (0.11, 0.345)]) + _bez([(0.11, 0.345), (0, 0.305), (-0.11, 0.345)]), "s1")
    c.stroke(_bez([(-0.09, 0.285), (0, 0.262), (0.09, 0.285)]), 0.006, "s2")  # above the chin


def grin(c):
    """The painted reference: dark sockets, small pale eyes, a huge toothy grin."""
    jaw(c, strong=True)
    c.both(lambda s: c.ell(s * 0.25, 0.79, 0.195, 0.118, "deep"))
    c.both(lambda s: c.ell(s * 0.14, 0.735, 0.085, 0.075, "deep"))
    c.both(lambda s: c.ell(s * 0.33, 0.7, 0.09, 0.05, "deep", rot=-s * 20))

    def eye(s):
        x, y = s * 0.25, 0.778
        c.ell(x, y, 0.082, 0.06, "white")
        c.ell(x - s * 0.006, y - 0.006, 0.031, 0.031, "iris")
        c.ell(x - s * 0.006, y - 0.006, 0.01, 0.01, "pupil")
        c.stroke(_bez([(x - 0.088, y + 0.004), (x, y + 0.068), (x + 0.088, y + 0.004)]), 0.01, "line")
    c.both(eye)
    nose(c, strong=True)
    # cheeks bunched up round the grin
    c.both(lambda s: c.stroke(_bez([(s * 0.12, 0.565), (s * 0.46, 0.56), (s * 0.43, 0.28)]), 0.013, "s2"))
    c.both(lambda s: c.stroke(_bez([(s * 0.3, 0.64), (s * 0.4, 0.6), (s * 0.47, 0.62)]), 0.006, "s2"))
    # the grin
    top = _bez([(-0.38, 0.47), (-0.2, 0.405), (0.2, 0.405), (0.38, 0.47)], 60)
    bot = _bez([(-0.38, 0.47), (-0.22, 0.215), (0.22, 0.215), (0.38, 0.47)], 60)
    c.poly(top + bot[::-1], "mouth")

    def teeth(edge, other, count, depth, down):
        n = len(edge) - 1
        for i in range(count):
            t0 = 0.05 + i * (0.9 / count)
            t1 = t0 + 0.9 / count * 0.93
            i0, i1 = int(t0 * n), int(t1 * n)
            gap = min(abs(edge[i0][1] - other[i0][1]), abs(edge[i1][1] - other[i1][1]))
            mid = 1 - abs((t0 + t1) - 1)
            h = min(depth * (0.55 + 0.45 * mid), gap * 0.48)
            sgn = -1 if down else 1
            a, b = edge[i0], edge[i1]
            c.poly([(a[0], a[1] - sgn * 0.01), (b[0], b[1] - sgn * 0.01),
                    (b[0] - 0.004, b[1] + sgn * h), (a[0] + 0.004, a[1] + sgn * h)], "teeth")
    teeth(top, bot, 10, 0.075, True)
    teeth(bot, top, 8, 0.05, False)
    c.stroke(top, 0.008, "line", taper=False)
    c.stroke(bot, 0.008, "line", taper=False)
    c.stroke(_bez([(-0.12, 0.19), (0, 0.165), (0.12, 0.19)]), 0.007, "s2")  # under the grin


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "..", "art", "monsters", "judge")
    os.makedirs(out, exist_ok=True)
    for name, fn in (("calm", calm), ("grin", grin)):
        c = Canvas()
        fn(c)
        path = os.path.join(out, f"face_{name}.png")
        c.save(path)
        print("drew", os.path.abspath(path))


if __name__ == "__main__":
    main()
