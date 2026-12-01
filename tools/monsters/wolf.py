"""
The Wolf and the Dire Wolf, rebuilt from scratch (user, 2026-12-01: "lets do
the wolf and dire wolf next", with reference images: a realistic heavy grey
wolf standing side-on, and a black, hunched, shaggy monster dire wolf).

No textures: everything is geometry coloured with mesh vertex colours, like
the v4 rattlesnake. A first try covered the body in a lattice of fur locks
and read as scales, so the coat is made in two layers instead:
  the skin   smooth sculpted tubes (one from the nose to the tail tip, one
             per leg) whose vertices are PAINTED: the coat's colours grade
             round the body and run in streaks along the fur
  the fur    long pointed tufts lying on the skin along the fur's flow
             (back, and down the sides), several rows deep, longer and
             lifted on the ruff, the mane, the belly and the tail

  Wolf   the first reference: broad head, thick neck ruff, deep chest,
         sturdy legs, big paws, a bushy hanging tail; grizzled coat (dark
         saddle, tan sides, cream legs, belly and muzzle, black tail tip)
  Dire   the second reference: a tall shaggy mane over hunched shoulders,
         the back falling away to the hips, a heavy head carried low, ears
         laid back, long clawed legs; black, bloody mouth, pale eyes

Contract with the game (Client CanineRenderer, Shared.Tables.CanineMesh):
the shared bones and each body's joints are READ from CanineMesh (the gait
is tuned to them) and kept. This script rewrites only the `rigid` list of
`wolf` and `dire` and marks them `painted`; the coyote is left alone.
Rigid pieces: Jaw and LowerTeeth swing on `hinge`; Teeth and Eyes ride Head.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/wolf.py -- <out folder> [render] [export] [wolf] [dire]
  export writes <out>/Canine.glb (the wolf), <out>/DireWolf.glb and updates
  src/ReplicatedStorage/Shared/Tables/CanineMesh.luau
"""

import math
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bmesh  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import loftkit as lk  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
FLAGS = ARGS[1:]
DO_RENDER = "render" in FLAGS
DO_EXPORT = "export" in FLAGS
ONLY = [b for b in ("wolf", "dire") if b in FLAGS] or ["wolf", "dire"]
os.makedirs(OUT, exist_ok=True)
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "CanineMesh.luau")
FILES = {"wolf": "Canine.glb", "dire": "DireWolf.glb"}
WHITE = (255, 255, 255)


# ---------------------------------------------------------------- the game's skeleton (read, not invented)
def read_table():
    text = open(TABLE, encoding="utf-8").read()
    i = text.index("\tbones = {")
    j = text.index("\n\t},", i)
    bones = []
    for name, a, b, parent in re.findall(r'\["([^"]+)"\] = \{ from = "([^"]+)", to = "([^"]+)", parent = ("[^"]+"|nil) \}', text[i:j]):
        bones.append((name, a, b, None if parent == "nil" else parent.strip('"')))
    bodies = {}
    for which in ("wolf", "dire"):
        i = text.index("\t" + which + " = {")
        j = text.index("\t\trigid = {", i)
        blk = text[i:j]
        hinge = tuple(float(x) for x in re.search(r"hinge = Vector3.new\(([^)]*)\)", blk).group(1).split(","))
        joints = {n: tuple(float(x) for x in v.split(",")) for n, v in re.findall(r'\["([^"]+)"\] = Vector3.new\(([^)]*)\)', blk)}
        bodies[which] = {"hinge": hinge, "joints": joints}
    return text, bones, bodies


TABLE_TEXT, BONES, GAME = read_table()


# ---------------------------------------------------------------- colours
def shade(colour, f):
    return tuple(min(max(c * f, 0), 255) for c in colour)


def mix(a, b, w):
    return tuple(a[k] + (b[k] - a[k]) * w for k in range(3))


def noise(i, j, salt=0):
    h = (i * 73856093) ^ (j * 19349663) ^ (salt * 83492791) ^ 0x5bd1e995
    return ((h * 2654435761) & 0xFFFF) / 0xFFFF


def ramp(stops, x):
    """Piecewise-linear colour ramp: stops [(x, rgb), ...]."""
    if x <= stops[0][0]:
        return stops[0][1]
    for (x0, c0), (x1, c1) in zip(stops, stops[1:]):
        if x <= x1:
            return mix(c0, c1, (x - x0) / max(x1 - x0, 1e-6))
    return stops[-1][1]


def zones(keys, s, x):
    """keys [(station index, ramp)]: the ramps blend along the body."""
    if s <= keys[0][0]:
        return ramp(keys[0][1], x)
    for (s0, r0), (s1, r1) in zip(keys, keys[1:]):
        if s <= s1:
            return mix(ramp(r0, x), ramp(r1, x), (s - s0) / max(s1 - s0, 1e-6))
    return ramp(keys[-1][1], x)


def streak(t, u, salt=0, cell=0.04):
    """0..1, constant in strokes that run along the tube (the fur's grain)."""
    col = int(math.floor(u + 0.5))
    row = int(math.floor(t / cell + noise(col, 7, salt)))
    return 0.65 * noise(col, row, salt + 1) + 0.35 * noise(col * 3 + 1, int(t / cell * 3), salt + 2)


def smooth(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


# ---------------------------------------------------------------- mesh building with colours
class Build:
    def __init__(self):
        self.bm = bmesh.new()
        self.col = self.bm.loops.layers.float_color.new("Col")
        self.painted = set()

    def v(self, p):
        return self.bm.verts.new(lk.to_blender(p))

    def poly(self, verts, colour, want):
        """colour: one rgb for the face, or a list of one rgb per vertex."""
        vs = list(verts)
        cs = list(colour) if isinstance(colour, list) else [colour] * len(vs)
        nb = (vs[1].co - vs[0].co).cross(vs[-1].co - vs[0].co)
        if nb.dot(Vector(lk.to_blender(want))) < 0:
            vs.reverse()
            cs.reverse()
        try:
            f = self.bm.faces.new(vs)
        except ValueError:
            return None
        for loop, c in zip(f.loops, cs):
            loop[self.col] = (c[0] / 255, c[1] / 255, c[2] / 255, 1.0)
        self.painted.add(f)
        return f

    def finish(self, name, default=WHITE):
        bm = self.bm
        rest = [f for f in bm.faces if f not in self.painted]
        if rest:
            bmesh.ops.recalc_face_normals(bm, faces=rest)
            c = (default[0] / 255, default[1] / 255, default[2] / 255, 1.0)
            for f in rest:
                for loop in f.loops:
                    loop[self.col] = c
        me = bpy.data.meshes.new(name)
        bm.to_mesh(me)
        bm.free()
        for poly in me.polygons:
            poly.use_smooth = True
        attr = me.color_attributes.get("Col")
        if attr:
            me.color_attributes.active_color = attr
            me.color_attributes.render_color_index = list(me.color_attributes).index(attr)
        obj = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(obj)
        return obj


def tusk(B, base, direction, length, radius, colour, bend=(0, 0, 0), samples=6, n=7, tip=0.004):
    """A curved cone (teeth, claws), smooth: shared vertices."""
    d = Vector(direction).normalized()
    b = Vector(bend)
    ref = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
    ax = d.cross(ref).normalized()
    ay = d.cross(ax).normalized()
    rings, centres = [], []
    for s in range(samples + 1):
        t = s / samples
        c = Vector(base) + d * (length * t) + b * (t * t)
        r = radius * (1 - t) ** 0.85 + tip
        centres.append(c)
        rings.append([c + (ax * math.cos(2 * math.pi * k / n) + ay * math.sin(2 * math.pi * k / n)) * r for k in range(n)])
    verts = [[B.v(p) for p in ring] for ring in rings]
    for s in range(samples):
        for k in range(n):
            k2 = (k + 1) % n
            mid = (rings[s][k] + rings[s][k2]) * 0.5 - centres[s]
            B.poly((verts[s][k], verts[s][k2], verts[s + 1][k2], verts[s + 1][k]), colour, mid)
    cap = B.v(Vector(base) - d * (radius * 0.3))
    for k in range(n):
        B.poly((verts[0][k], verts[0][(k + 1) % n], cap), colour, -d)


def blob(B, centre, radii, colour, segs=8, rings=5):
    """A smooth painted ellipsoid (nose pad, toes)."""
    c = Vector(centre)
    top, bottom = B.v(c + Vector((0, radii[1], 0))), B.v(c - Vector((0, radii[1], 0)))
    rows = []
    for a in range(1, rings):
        phi = math.pi * a / rings
        rows.append([c + Vector((radii[0] * math.sin(phi) * math.cos(2 * math.pi * k / segs), radii[1] * math.cos(phi),
                                 radii[2] * math.sin(phi) * math.sin(2 * math.pi * k / segs))) for k in range(segs)])
    verts = [[B.v(p) for p in row] for row in rows]
    for k in range(segs):
        k2 = (k + 1) % segs
        B.poly((top, verts[0][k], verts[0][k2]), colour, rows[0][k] - c)
        B.poly((bottom, verts[-1][k], verts[-1][k2]), colour, rows[-1][k] - c)
        for a in range(len(rows) - 1):
            B.poly((verts[a][k], verts[a][k2], verts[a + 1][k2], verts[a + 1][k]), colour, rows[a][k] + rows[a + 1][k2] - c * 2)


def ear(B, root, tip, width, depth, outer, edge, inner):
    """A cupped ear with a rounded point: `root` the middle of its base
    (inside the head), `tip` its point; the hollow faces away from `back`."""
    root, tip = Vector(root), Vector(tip)
    axis = tip - root
    H = axis.length
    up = axis / H
    across = Vector((1, 0, 0))
    across = (across - up * across.dot(up)).normalized()
    back = up.cross(across)
    if back.z < 0:
        back = -back
    levels = [0.0, 0.2, 0.42, 0.62, 0.8, 0.93]
    xs = [-1.0, -0.5, 0.0, 0.5, 1.0]

    def pt(s, x, front):
        half = width / 2 * (1 - s ** 2.3)
        bulge = depth * (1 - x * x) * (1 - 0.5 * s)
        return root + up * (H * s) + across * (half * x) + back * (bulge * (0.2 if front else 1.0) - (0.02 if front else 0.0) * (1 - x * x))

    rows, cols = [], []
    for s in levels:
        ring = [pt(s, x, False) for x in xs] + [pt(s, x, True) for x in (0.5, 0.0, -0.5)]
        dark = smooth((s - 0.55) / 0.4)
        ring_c = [mix(outer, edge, max(dark, abs(x) ** 3 * 0.7)) for x in xs] + [mix(inner, edge, dark * 0.8) for _ in range(3)]
        rows.append(ring)
        cols.append(ring_c)
    verts = [[B.v(p) for p in ring] for ring in rows]
    n = len(rows[0])
    for a in range(len(rows) - 1):
        for k in range(n):
            k2 = (k + 1) % n
            want = back if k < len(xs) - 1 else -back
            B.poly((verts[a][k], verts[a][k2], verts[a + 1][k2], verts[a + 1][k]), [cols[a][k], cols[a][k2], cols[a + 1][k2], cols[a + 1][k]], want)
    top = B.v(tip)
    for k in range(n):
        k2 = (k + 1) % n
        B.poly((verts[-1][k], verts[-1][k2], top), [cols[-1][k], cols[-1][k2], edge], back if k < len(xs) - 1 else -back)


# ---------------------------------------------------------------- tubes: the skin and the fur on it
class Tube:
    """A tube along a path of stations ((x, y, z), half width, top, bottom[, power]).
    `ref` is the direction a section's "side" is square to: (0, 1, 0) for the
    trunk (top = up, +u = the right side), (1, 0, 0) for legs (top = outward,
    the half width runs fore and aft). `bulges` [((x, y, z), radius, height)]
    swell the surface (mirrored across x): brows, shoulders, haunches."""

    def __init__(self, stations, J, ref=(0, 1, 0), bulges=()):
        self.J, self.ref, self.bulges = J, Vector(ref), bulges
        n = len(stations)
        self.n = n
        self.keys = []
        for i, s in enumerate(stations):
            self.keys.append({"t": i / (n - 1), "cx": s[0][0], "cy": s[0][1], "cz": s[0][2], "rx": s[1], "top": s[2],
                              "bot": s[3], "p": s[4] if len(s) > 4 else 2.2})

    def f(self, t, name):
        return lk.catmull(self.keys, min(max(t, 0.0), 1.0), name)

    def centre(self, t):
        return Vector((self.f(t, "cx"), self.f(t, "cy"), self.f(t, "cz")))

    def speed(self, t):
        a, b = max(t - 0.003, 0.0), min(t + 0.003, 1.0)
        return max((self.centre(b) - self.centre(a)).length / (b - a), 1e-6)

    def frame(self, t):
        a, b = self.centre(max(t - 0.004, 0.0)), self.centre(min(t + 0.004, 1.0))
        tan = (b - a).normalized()
        side = self.ref.cross(tan)
        side = side.normalized() if side.length > 1e-6 else Vector((1, 0, 0))
        return tan, side, tan.cross(side).normalized()

    def point(self, t, u):
        th = math.pi / 2 - (u / self.J) * math.pi
        e = 2 / max(self.f(t, "p"), 1.2)
        c, s = math.cos(th), math.sin(th)
        x = self.f(t, "rx") * lk.spow(c, e)
        y = (self.f(t, "top") if s >= 0 else self.f(t, "bot")) * lk.spow(s, e)
        _, side, up = self.frame(t)
        centre = self.centre(t)
        p = centre + side * x + up * y
        if self.bulges:
            swell = 0.0
            for bc, br, bh in self.bulges:
                for sx in ((1, -1) if bc[0] else (1,)):
                    d2 = (p.x - bc[0] * sx) ** 2 + (p.y - bc[1]) ** 2 + (p.z - bc[2]) ** 2
                    if d2 < 9 * br * br:
                        swell += bh * math.exp(-d2 / (br * br))
            if swell:
                out = p - centre
                if out.length > 1e-6:
                    p = p + out.normalized() * swell
        return p

    def normal(self, t, u):
        du = self.point(t, u + 0.1) - self.point(t, u - 0.1)
        dt = self.point(min(t + 0.003, 1.0), u) - self.point(max(t - 0.003, 0.0), u)
        n = du.cross(dt)
        if n.length < 1e-9:
            return Vector((0, 1, 0))
        n.normalize()
        return n if n.dot(self.point(t, u) - self.centre(t)) >= 0 else -n

    def girth(self, t):
        total, prev = 0.0, self.point(t, -self.J)
        for k in range(1, 2 * self.J + 1):
            cur = self.point(t, k - self.J)
            total += (cur - prev).length
            prev = cur
        return total

    def rows(self, step_of):
        ts, t = [0.0], 0.0
        while t < 1.0:
            t = min(t + step_of(t * (self.n - 1)) / self.speed(t), 1.0)
            ts.append(t)
        if len(ts) > 3 and ts[-1] - ts[-2] < 0.4 * (ts[-2] - ts[-3]):
            del ts[-2]
        return ts

    def t_at_z(self, z):
        lo, hi = 0.0, 1.0
        inc = self.centre(1.0).z > self.centre(0.0).z
        for _ in range(40):
            mid = (lo + hi) / 2
            if (self.centre(mid).z < z) == inc:
                lo = mid
            else:
                hi = mid
        return (lo + hi) / 2


def skin(B, tube, paint, step_of, caps=(None, None)):
    """The tube's smooth surface: shared vertices, each painted by
    paint(point, t, u). caps: a colour to close an end with, or None."""
    J = tube.J
    cols = 2 * J
    ts = tube.rows(step_of)
    P = [[tube.point(t, jj - J) for jj in range(cols)] for t in ts]
    V = [[B.v(p) for p in row] for row in P]
    C = [[paint(P[i][jj], ts[i], jj - J) for jj in range(cols)] for i in range(len(ts))]
    for i in range(len(ts) - 1):
        ca, cb = tube.centre(ts[i]), tube.centre(ts[i + 1])
        for jj in range(cols):
            j2 = (jj + 1) % cols
            want = (P[i][jj] - ca) + (P[i + 1][j2] - cb)
            B.poly((V[i][jj], V[i][j2], V[i + 1][j2], V[i + 1][jj]), [C[i][jj], C[i][j2], C[i + 1][j2], C[i + 1][jj]], want)
    for end, colour in zip((0, len(ts) - 1), caps):
        if colour is None:
            continue
        t = ts[end]
        tan = tube.frame(t)[0] * (-1 if end == 0 else 1)
        centre = B.v(tube.centre(t) + tan * (0.5 * min(tube.f(t, "rx"), tube.f(t, "top"))))
        for k in range(cols):
            k2 = (k + 1) % cols
            B.poly((V[end][k], V[end][k2], centre), [C[end][k], C[end][k2], colour], tan)


def tufts(B, tube, ring_of, fur_of, paint, tip_paint, salt=0):
    """Fur: pointed tufts lying on the tube along the fur's flow, ring after
    ring from front to back, each ring overlapping the next.
      ring_of(s) -> (gap between rings, tuft width)        s = station index
      fur_of(point, s, u) -> (length, lift, down) or None  down = how far the
                             fur turns down the sides (radians)
      paint(point, t, u) -> the colour at its root; tip_paint(point, t, u, r)"""
    J = tube.J
    t, ring, count = 0.0, 0, 0
    end_tan = tube.frame(1.0)[0]
    while t < 1.0:
        gap, w = ring_of(t * (tube.n - 1))
        speed = tube.speed(t)
        girth = tube.girth(t)
        colw = girth / (2 * J)
        n = max(int(girth / (w * 1.05)), 3)
        for k in range(n):
            r = [noise(ring, k, salt + q) for q in range(5)]
            u = ((k + 0.5 * (ring % 2) + (r[0] - 0.5) * 0.6) * 2 * J / n) % (2 * J) - J
            tt = min(max(t + (r[1] - 0.5) * 0.5 * gap / speed, 0.0), 1.0)
            c = tube.point(tt, u)
            f = fur_of(c, tt * (tube.n - 1), u)
            if f is None:
                continue
            L, lift, down = f
            L *= 0.75 + 0.5 * r[2]
            a = abs(u) / J
            ang = down * min(1.0, a * 5) * min(1.0, (1 - a) * 5) + (r[3] - 0.5) * 0.3
            dt = L * math.cos(ang) / speed
            du = (1 if u >= 0 else -1) * L * math.sin(ang) / colw
            hw = 0.5 * w * (0.8 + 0.4 * r[4]) / colw
            nrm = tube.normal(tt, u)

            def along(s, h):
                te = tt + dt * s
                over = max(te - 1.0, 0.0)
                te = min(te, 1.0)
                ue = u + du * s
                p = tube.point(te, ue) + tube.normal(te, ue) * h
                return p + end_tan * (over * speed) if over > 0 else p

            bl = tube.point(tt, u - hw) - nrm * 0.015
            br = tube.point(tt, u + hw) - nrm * 0.015
            mid = along(0.4, lift * 0.45 + 0.11 * w)
            tip = along(1.0, lift)
            cb = shade(paint(c, tt, u), 0.94)
            ct = tip_paint(c, tt, u, r[2])
            cm = mix(cb, ct, 0.45)
            vbl, vbr, vm, vt = B.v(bl), B.v(br), B.v(mid), B.v(tip)
            B.poly((vbl, vm, vt), [cb, cm, ct], nrm + (bl - br).normalized() * 0.5)
            B.poly((vm, vbr, vt), [cm, cb, ct], nrm + (br - bl).normalized() * 0.5)
            B.poly((vbl, vbr, vm), [cb, cb, cm], nrm - tube.frame(tt)[0])
            if lift > 0.055:
                B.poly((vbl, vt, vbr), [cb, ct, cb], -nrm)
            count += 1
        t += gap / speed
        ring += 1
    return count


# ---------------------------------------------------------------- the two bodies (Roblox axes, scale 1, ground y 0, head at -z)
def mirror(stations):
    return [((-s[0][0], s[0][1], s[0][2]), s[1], s[3], s[2], *s[4:]) for s in stations]


# Trunk stations by index: 0-3 the muzzle, 4 the brow, 5 the skull, 6 the back of the head, 7 the neck,
# 8 the chest, 9 the withers, 10 the ribs, 11 the loin, 12 the croup, 13 the rump, 14-18 the tail.
WOLF = {
    "trunk": [
        ((0, 4.22, -4.50), 0.18, 0.13, 0.15, 2.3),  # the end of the muzzle
        ((0, 4.22, -4.30), 0.245, 0.18, 0.20, 2.4),
        ((0, 4.23, -4.08), 0.295, 0.22, 0.24, 2.4), # the muzzle widens and deepens toward the face
        ((0, 4.25, -3.88), 0.37, 0.27, 0.27, 2.3),
        ((0, 4.30, -3.68), 0.57, 0.47, 0.36, 2.2),  # the stop: the brow rises steeply
        ((0, 4.34, -3.28), 0.71, 0.57, 0.62),       # a broad skull, deep cheeks
        ((0, 4.26, -2.84), 0.78, 0.62, 0.74),       # the cheeks run out into the ruff
        ((0, 3.94, -2.32), 0.80, 0.70, 0.82),
        ((0, 3.42, -1.72), 0.82, 0.86, 1.10),
        ((0, 3.25, -1.20), 0.84, 0.90, 1.00),
        ((0, 3.25, -0.40), 0.82, 0.84, 0.86),
        ((0, 3.42, 0.60), 0.72, 0.66, 0.60),
        ((0, 3.44, 1.45), 0.78, 0.60, 0.66),
        ((0, 3.52, 2.05), 0.56, 0.44, 0.50),
        ((0, 3.66, 2.40), 0.22, 0.20, 0.20),
        ((0, 3.28, 3.12), 0.26, 0.24, 0.26),
        ((0, 2.62, 3.90), 0.27, 0.25, 0.27),
        ((0, 2.10, 4.40), 0.20, 0.18, 0.20),
        ((0, 1.90, 4.60), 0.06, 0.05, 0.06),
    ],
    "bulges": [((0.26, 4.68, -3.66), 0.15, 0.075), ((0.57, 4.22, -3.40), 0.20, 0.06),
               ((0.74, 3.30, -1.45), 0.55, 0.09), ((0.70, 3.30, 1.55), 0.60, 0.09)],
    "front": [
        ((0.44, 3.25, -1.45), 0.48, 0.30, 0.30),    # inside the chest
        ((0.52, 2.72, -1.38), 0.45, 0.30, 0.30),    # shoulder and upper arm
        ((0.56, 2.10, -1.28), 0.35, 0.27, 0.27),    # elbow
        ((0.56, 1.30, -1.38), 0.28, 0.235, 0.235),  # forearm
        ((0.56, 0.58, -1.50), 0.245, 0.215, 0.215),  # wrist
        ((0.56, 0.30, -1.58), 0.25, 0.235, 0.235),
        ((0.56, 0.18, -1.82), 0.17, 0.31, 0.31),    # the paw (here the half width is its height)
        ((0.56, 0.14, -2.04), 0.11, 0.26, 0.26),
    ],
    "hind": [
        ((0.44, 3.30, 1.68), 0.54, 0.32, 0.32),     # inside the hips
        ((0.56, 2.86, 1.50), 0.60, 0.33, 0.33),     # thigh
        ((0.60, 2.30, 1.22), 0.44, 0.29, 0.29),     # stifle
        ((0.60, 1.66, 1.72), 0.31, 0.245, 0.245),   # gaskin
        ((0.60, 1.05, 2.15), 0.235, 0.205, 0.205),  # hock
        ((0.60, 0.55, 2.00), 0.215, 0.20, 0.20),
        ((0.60, 0.25, 1.86), 0.17, 0.30, 0.30),     # the paw
        ((0.60, 0.14, 1.62), 0.11, 0.25, 0.25),
    ],
    "ears": ((0.43, 4.66, -3.02), (0.56, 5.36, -2.98), 0.64, 0.16),   # root, tip, width, depth (right ear)
    "nose": ((0, 4.24, -4.53), (0.125, 0.105, 0.11)),
    "jaw": [((0, 3.90, -3.10), 0.38, 0.16, 0.15, 2.4), ((0, 3.91, -3.50), 0.32, 0.15, 0.14, 2.4), ((0, 3.93, -3.88), 0.26, 0.13, 0.12, 2.4),
            ((0, 3.96, -4.14), 0.20, 0.11, 0.09, 2.4), ((0, 3.99, -4.30), 0.13, 0.08, 0.06, 2.3), ((0, 4.01, -4.37), 0.05, 0.04, 0.03)],
    "eye": (-3.74, 0.27, 0.085),     # z, how far round from the top (0..1), radius
    "canine": (0.14, 4.12, -4.16, 0.17),
    "claws": 0.06,
    "pal": {
        "dark": (52, 44, 38), "grizzle": (108, 94, 78), "tan": (164, 134, 98), "tan2": (196, 166, 126),
        "cream": (226, 204, 168), "pale": (240, 226, 198), "rust": (170, 124, 84), "nose": (22, 19, 19), "lip": (30, 24, 24),
        "mouth": (120, 40, 46), "tongue": (196, 96, 104), "inner": (214, 196, 170), "claw": (40, 34, 30), "tip": (40, 35, 32),
    },
    "preview": {"eye": (255, 196, 40), "tooth": (240, 236, 224)},
}

DIRE = {
    "trunk": [
        ((0, 4.07, -4.90), 0.22, 0.16, 0.18, 2.3),
        ((0, 4.07, -4.68), 0.30, 0.21, 0.24, 2.4),
        ((0, 4.09, -4.44), 0.36, 0.26, 0.28, 2.4),
        ((0, 4.12, -4.22), 0.45, 0.32, 0.31, 2.3),
        ((0, 4.20, -4.02), 0.68, 0.56, 0.42, 2.2),
        ((0, 4.26, -3.56), 0.85, 0.66, 0.70),
        ((0, 4.22, -3.02), 0.92, 0.72, 0.82),
        ((0, 4.08, -2.40), 0.92, 0.92, 0.98),       # a massive neck
        ((0, 3.80, -1.72), 1.00, 1.16, 1.30),       # the hump over the shoulders
        ((0, 3.58, -1.05), 0.98, 1.10, 1.12),
        ((0, 3.44, -0.32), 0.88, 0.82, 0.90),
        ((0, 3.40, 0.60), 0.70, 0.60, 0.58),        # a starved, tucked waist
        ((0, 3.36, 1.42), 0.78, 0.54, 0.68),        # hips, lower than the shoulders
        ((0, 3.42, 2.00), 0.56, 0.42, 0.50),
        ((0, 3.50, 2.34), 0.24, 0.22, 0.22),
        ((0, 3.04, 3.04), 0.29, 0.27, 0.29),
        ((0, 2.36, 3.74), 0.31, 0.28, 0.31),
        ((0, 1.78, 4.18), 0.22, 0.20, 0.22),
        ((0, 1.56, 4.38), 0.06, 0.05, 0.06),
    ],
    "bulges": [((0.31, 4.68, -4.00), 0.17, 0.10), ((0.68, 4.14, -3.68), 0.22, 0.07),
               ((0.86, 3.50, -1.40), 0.60, 0.11), ((0.70, 3.20, 1.50), 0.60, 0.09)],
    "front": [
        ((0.48, 3.45, -1.38), 0.52, 0.33, 0.33),
        ((0.58, 2.86, -1.30), 0.48, 0.31, 0.31),
        ((0.62, 2.20, -1.20), 0.38, 0.29, 0.29),
        ((0.62, 1.38, -1.32), 0.31, 0.255, 0.255),
        ((0.62, 0.62, -1.45), 0.27, 0.24, 0.24),
        ((0.62, 0.34, -1.54), 0.275, 0.26, 0.26),
        ((0.62, 0.21, -1.78), 0.19, 0.35, 0.35),
        ((0.62, 0.16, -2.04), 0.12, 0.29, 0.29),
    ],
    "hind": [
        ((0.46, 3.22, 1.60), 0.54, 0.33, 0.33),
        ((0.60, 2.80, 1.42), 0.58, 0.32, 0.32),
        ((0.64, 2.25, 1.06), 0.46, 0.30, 0.30),
        ((0.64, 1.64, 1.56), 0.33, 0.265, 0.265),
        ((0.64, 1.05, 2.00), 0.255, 0.225, 0.225),
        ((0.64, 0.58, 1.86), 0.235, 0.22, 0.22),
        ((0.64, 0.28, 1.73), 0.19, 0.34, 0.34),
        ((0.64, 0.16, 1.46), 0.12, 0.28, 0.28),
    ],
    "ears": ((0.54, 4.66, -3.10), (0.80, 5.12, -2.56), 0.60, 0.15),   # laid back
    "nose": ((0, 4.09, -4.93), (0.15, 0.125, 0.12)),
    "jaw": [((0, 3.74, -3.26), 0.46, 0.18, 0.18, 2.4), ((0, 3.74, -3.72), 0.39, 0.17, 0.17, 2.4), ((0, 3.76, -4.18), 0.32, 0.15, 0.15, 2.4),
            ((0, 3.79, -4.48), 0.25, 0.13, 0.11, 2.4), ((0, 3.82, -4.68), 0.16, 0.09, 0.07, 2.3), ((0, 3.84, -4.76), 0.06, 0.04, 0.03)],
    "eye": (-4.07, 0.27, 0.09),
    "canine": (0.285, 3.98, -4.56, 0.36),          # fangs: outside the lower jaw, showing when the mouth is shut
    "claws": 0.22,
    "pal": {
        "dark": (18, 17, 21), "grizzle": (30, 29, 35), "tan": (40, 38, 46), "tan2": (52, 50, 60),
        "cream": (40, 38, 46), "pale": (48, 46, 55), "rust": (34, 32, 39), "nose": (9, 8, 10), "lip": (96, 14, 18),
        "mouth": (150, 22, 28), "tongue": (184, 48, 54), "inner": (22, 20, 24), "claw": (204, 194, 172), "tip": (70, 68, 82),
        "blood": (122, 16, 22),
    },
    "preview": {"eye": (214, 236, 255), "tooth": (240, 236, 224)},
}
BODIES = {"wolf": WOLF, "dire": DIRE}
JT = 18   # the trunk's half columns
JL = 6    # a leg's


class Coat:
    """How one body is painted and furred."""

    def __init__(self, which, spec, trunk):
        self.dire = which == "dire"
        self.spec = spec
        p = spec["pal"]
        self.p = p
        z, round_, radius = spec["eye"]
        self.eye_t = trunk.t_at_z(z)
        self.eye_u = round_ * JT
        self.eye = trunk.point(self.eye_t, self.eye_u)
        self.eye_r = radius
        muzzle = [(0, p["grizzle"]), (0.1, p["tan"]), (0.24, p["tan2"]), (0.36, p["cream"]), (0.5, p["pale"]), (0.76, p["pale"]),
                  (0.8, p["lip"]), (0.9, p["lip"]), (0.94, p["mouth"]), (1, p["mouth"])]
        front = [(x, c if c != p["mouth"] else p["lip"]) for x, c in muzzle]
        if self.dire:                                          # blood down the muzzle and the chin
            muzzle = [(0, p["grizzle"]), (0.3, p["tan"]), (0.46, p["blood"]), (0.78, p["blood"]), (0.84, p["lip"]), (0.94, p["mouth"]), (1, p["mouth"])]
            front = [(0, p["grizzle"]), (0.34, p["tan"]), (0.5, p["blood"]), (1, p["blood"])]
        brow = [(0, p["grizzle"]), (0.16, p["tan"]), (0.34, p["tan2"]), (0.48, p["cream"]), (0.7, p["pale"]), (1, p["pale"])]
        skull = [(0, p["dark"]), (0.12, p["grizzle"]), (0.3, p["tan"]), (0.44, p["tan2"]), (0.58, p["cream"]), (1, p["pale"])]
        neck = [(0, p["dark"]), (0.1, p["grizzle"]), (0.26, p["tan"]), (0.44, p["tan2"]), (0.66, p["cream"]), (1, p["pale"])]
        body = [(0, p["dark"]), (0.1, p["grizzle"]), (0.24, p["tan"]), (0.42, p["tan2"]), (0.68, p["cream"]), (1, p["pale"])]
        rump = [(0, p["dark"]), (0.12, p["grizzle"]), (0.3, p["tan"]), (0.55, p["tan2"]), (1, p["cream"])]
        tail = [(0, p["dark"]), (0.3, p["grizzle"]), (0.6, p["tan"]), (1, p["tan2"])]
        tip = [(0, p["tip"] if not self.dire else p["dark"]), (1, p["tip"] if not self.dire else p["dark"])]
        self.keys = [(0.4, front), (1.1, muzzle), (3.3, muzzle), (4.0, brow), (5.4, skull), (7, neck), (9, body), (12, rump), (14, tail), (16.6, tail), (17.4, tip)]
        self.legs = [(0.0, p["cream"]), (1.0, mix(p["cream"], p["tan2"], 0.45)), (2.3, p["tan2"]), (3.3, p["tan"])]

    # --- the trunk
    def trunk(self, c, t, u):
        p = self.p
        s = t * 18
        a = abs(u) / JT
        g = streak(t, u)
        soft = 0.05 if s < 4.2 else 0.15
        colour = shade(zones(self.keys, s, a + (g - 0.5) * soft), 0.9 + 0.2 * streak(t, u, 5, 0.02))
        if 3.2 < s < 6:                                        # the eyes: dark rims, a pale brow above (wolf)
            d = math.sqrt((abs(c.x) - self.eye.x) ** 2 + (c.y - self.eye.y) ** 2 + (c.z - self.eye.z) ** 2)
            if not self.dire:
                d2 = math.sqrt((abs(c.x) - self.eye.x + 0.03) ** 2 + (c.y - self.eye.y - 0.2) ** 2 + (c.z - self.eye.z - 0.1) ** 2)
                colour = mix(colour, p["cream"], 0.8 * (1 - smooth(d2 / 0.13)))
            colour = mix(colour, p["nose"], 1 - smooth((d - self.eye_r * 1.1) / 0.06))
        return colour

    def trunk_tip(self, c, t, u, r):
        p = self.p
        s = t * 18
        a = abs(u) / JT
        base = self.trunk(c, t, u)
        if self.dire:
            return mix(base, p["tip"], 0.5) if r > 0.7 else shade(base, 0.75)
        if s > 16.8:
            return p["tip"]
        if a < 0.26 or (s > 14 and a < 0.5):                   # dark-tipped hairs down the back and the top of the tail
            return mix(base, p["tip"], 0.42 + 0.5 * r)
        if a > 0.72:
            return mix(base, p["pale"], 0.6)
        return mix(base, p["grizzle"], 0.4) if r > 0.75 else mix(base, p["cream"], 0.35)

    def trunk_ring(self, s):
        if s < 3.9:
            return (0.2, 0.12)
        if s < 6.3:
            return (0.1, 0.11)
        if s < 8.8:
            return (0.13, 0.14) if not self.dire else (0.15, 0.17)
        if s < 14:
            return (0.15, 0.14) if not self.dire else (0.17, 0.17)
        return (0.11, 0.13)

    def trunk_fur(self, c, s, u):
        a = abs(u) / JT
        if s < 4.3:
            return None
        if s < 6.2:                                            # the head: short on top, cheek ruffs
            if a < 0.3:
                return (0.2, 0.012, 0.0) if s > 4.9 else None
            if a > 0.82 and s < 5.6:
                return None
            return (0.3 + 0.2 * smooth((s - 4.6) / 1.2), 0.05, 0.6)
        if s < 8.8:                                            # the ruff, or the dire wolf's mane
            if self.dire:
                return (0.95, 0.42, 0.0) if a < 0.3 else (0.75, 0.16, 0.7)
            return (0.55, 0.06, 0.2) if a < 0.3 else (0.62, 0.1, 0.75)
        if s < 14:
            if self.dire and a < 0.26:                         # the mane runs on down the back
                k = max(0.3, 1 - (s - 8.8) / 3.5)
                return (0.5 + 0.4 * k, 0.07 + 0.3 * k, 0.0)
            if a > 0.8:
                return (0.5, 0.09, 0.2) if not self.dire else (0.62, 0.14, 0.2)
            return (0.5, 0.035, 0.45) if not self.dire else (0.6, 0.07, 0.5)
        return (0.55, 0.1, 0.0) if not self.dire else (0.66, 0.15, 0.0)

    # --- the legs
    def leg(self, c, t, u):
        g = streak(t, u, 9, 0.06)
        colour = shade(ramp(self.legs, c.y + (g - 0.5) * 0.7), 0.92 + 0.16 * streak(t, u, 11, 0.03))
        return colour

    def leg_tip(self, c, t, u, r):
        base = self.leg(c, t, u)
        if self.dire:
            return mix(base, self.p["tip"], 0.35) if r > 0.7 else shade(base, 0.8)
        return mix(base, self.p["cream"], 0.5) if r > 0.4 else mix(base, self.p["grizzle"], 0.4)

    def leg_ring(self, s):
        return (0.17, 0.16) if not self.dire else (0.2, 0.17)

    def leg_fur(self, c, s, u):
        if c.y > 1.7:
            return (0.42, 0.04, 0.0) if not self.dire else (0.52, 0.08, 0.0)
        if c.y > 0.45:
            return (0.34, 0.035, 0.0) if self.dire else (0.26, 0.014, 0.0)
        return None

    # --- the jaw
    def jaw(self, c, t, u):
        p = self.p
        a = abs(u) / JL
        if a < 0.12:
            return p["tongue"]
        if a < 0.22:
            return p["mouth"]
        if a < 0.3:
            return p["lip"]
        if self.dire:
            return mix(p["blood"], p["grizzle"], smooth((a - 0.45) / 0.4))
        return shade(mix(p["pale"], p["cream"], smooth((a - 0.5) / 0.4) * 0.5), 0.94 + 0.1 * streak(t, u, 13))


def build_body(which, spec):
    p = spec["pal"]
    B = Build()
    trunk = Tube(spec["trunk"], JT, bulges=spec["bulges"])
    coat = Coat(which, spec, trunk)
    step = lambda s: 0.065 if s < 6.2 else 0.16  # noqa: E731
    skin(B, trunk, coat.trunk, step, caps=(p["nose"], p["tip"] if which == "wolf" else p["dark"]))
    count = tufts(B, trunk, coat.trunk_ring, coat.trunk_fur, coat.trunk, coat.trunk_tip, salt=1)
    blob(B, *spec["nose"], p["nose"])
    for key in ("front", "hind"):
        for side, stations in ((1, spec[key]), (-1, mirror(spec[key]))):
            tube = Tube(stations, JL, ref=(1, 0, 0))
            skin(B, tube, coat.leg, lambda s: 0.14, caps=(None, p["pale"]))
            count += tufts(B, tube, coat.leg_ring, coat.leg_fur, coat.leg, coat.leg_tip, salt=3 if key == "front" else 4)
            toe = Vector(stations[-1][0])
            half = stations[-1][2]
            for k, x in enumerate((-0.72, -0.25, 0.25, 0.72)):   # four toes, each with a claw
                ahead = 0.07 if k in (1, 2) else 0.0
                at = toe + Vector((x * half, -0.03, -0.02 - ahead))
                blob(B, at, (half * 0.3, 0.095, 0.15), coat.leg(at, 1.0, k), segs=6, rings=4)
                tusk(B, at + Vector((0, 0.01, -0.11)), (x * 0.15, -0.35, -1), spec["claws"] + 0.04, 0.03 + spec["claws"] * 0.12, p["claw"],
                     bend=(0, -spec["claws"] * 0.3, 0), samples=3, n=5)
    root, tip, width, depth = spec["ears"]
    for side in (1, -1):
        ear(B, (root[0] * side, root[1], root[2]), (tip[0] * side, tip[1], tip[2]), width, depth, p["rust"], p["dark"], p["inner"])
    # pupils, painted: a dark slit on each eyeball's face
    for side in (1, -1):
        e = Vector((coat.eye.x * side, coat.eye.y, coat.eye.z))
        n = trunk.normal(coat.eye_t, coat.eye_u * side)
        blob(B, e + n * (coat.eye_r * 0.3 - 0.012), (0.026, 0.026, 0.026), p["nose"], segs=6, rings=4)
    return B.finish("Body"), trunk, coat, count


def build_jaw(spec, coat):
    B = Build()
    skin(B, Tube(spec["jaw"], JL), coat.jaw, lambda s: 0.1, caps=(spec["pal"]["mouth"], spec["pal"]["lip"]))
    return B.finish("Jaw")


def build_teeth(spec, lower):
    """Teeth sit inside the other jaw while the mouth is shut and show when it opens."""
    B = Build()
    x, y, z, size = spec["canine"]
    jaw = spec["jaw"]
    if lower:
        top = jaw[2][0][1] + jaw[2][2]
        for side in (1, -1):
            edge = min(x, jaw[3][1] * 0.88)
            tusk(B, (edge * side, top - 0.03, jaw[3][0][2] + 0.04), (-0.12 * side, 1, -0.1), size * 0.55, 0.04, WHITE, samples=4, n=6)
            for k in range(4):                                # along the jaw's edge, leaning in
                zk = jaw[2][0][2] + 0.4 - k * 0.2
                wide = jaw[1][1] + (jaw[2][1] - jaw[1][1]) * min(max((jaw[1][0][2] - zk) / (jaw[1][0][2] - jaw[2][0][2]), 0), 1)
                tusk(B, (wide * 0.9 * side, top - 0.05, zk), (-0.06 * side, 1, 0), size * 0.24, 0.03, WHITE, samples=2, n=5)
        for k in (-1.5, -0.5, 0.5, 1.5):
            tusk(B, (k * 0.055, top - 0.03, jaw[4][0][2] + 0.05), (0, 1, 0), size * 0.28, 0.026, WHITE, samples=2, n=5)
    else:
        for side in (1, -1):
            tusk(B, (x * side, y, z), (0, -1, -0.1), size, 0.055, WHITE, bend=(0, 0, 0.05), samples=5, n=7)
            for k in range(4):
                tusk(B, (x * 1.1 * side, y, z + 0.24 + k * 0.2), (0, -1, 0), size * 0.42, 0.034, WHITE, samples=2, n=5)
        for k in (-1.5, -0.5, 0.5, 1.5):
            tusk(B, (k * 0.055, y, z - 0.15), (0, -1, 0), size * 0.3, 0.026, WHITE, samples=2, n=5)
    return B.finish("LowerTeeth" if lower else "Teeth")


def build_eyes(coat, trunk):
    B = Build()
    for side in (1, -1):
        e = Vector((coat.eye.x * side, coat.eye.y, coat.eye.z))
        n = trunk.normal(coat.eye_t, coat.eye_u * side)
        lk.ball(B.bm, e - n * (coat.eye_r * 0.7), coat.eye_r, segs=12)
    return B.finish("Eyes")


# ---------------------------------------------------------------- assembly
REACH = {"Hips": 0.8, "Spine": 0.85, "Chest": 0.95, "Neck": 0.72, "Head": 0.55, "Tail1": 0.36, "Tail2": 0.4, "Tail3": 0.3,
         "FrontUpper": 0.45, "FrontLower": 0.26, "FrontPaw": 0.2, "HindUpper": 0.5, "HindLower": 0.28, "Hock": 0.2, "HindPaw": 0.2}


def set_colours(obj, rgb):
    attr = obj.data.color_attributes.get("Col")
    c = (rgb[0] / 255, rgb[1] / 255, rgb[2] / 255, 1.0)
    for d in attr.data:
        d.color = c


def export(path, objects):
    for o in bpy.context.scene.objects:
        o.select_set(False)
    for o in objects:
        o.hide_render = False
        o.select_set(True)
    kw = dict(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=False)
    try:
        bpy.ops.export_scene.gltf(export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True, **kw)
    except TypeError:
        bpy.ops.export_scene.gltf(**kw)
    print(f"exported {len(objects)} objects to {path}")


def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(t):
    return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"


def build(which):
    spec = BODIES[which]
    game = GAME[which]
    lk.reset_scene()
    body, trunk, coat, count = build_body(which, spec)
    rig = lk.armature("Rig", BONES, game["joints"])
    scale = 1.12 if which == "dire" else 1.0
    unweighted = lk.weigh_by_distance(body, rig, {k: v * scale for k, v in REACH.items()})
    assert unweighted == 0, f"{which}: {unweighted} unweighted vertices"
    # The head's skin moves with the Head bone alone (the jaw, teeth and eyes ride it).
    head_z = game["joints"]["neckTop"][2] - 0.05
    head_group = body.vertex_groups["Head"]
    for v in body.data.vertices:
        if lk.to_roblox(v.co)[2] < head_z:
            for ge in list(v.groups):
                if body.vertex_groups[ge.group].name != "Head":
                    body.vertex_groups[ge.group].remove([v.index])
            head_group.add([v.index], 1.0, "REPLACE")

    rigid = [
        ("Jaw", "Head", "paint", build_jaw(spec, coat)),
        ("Teeth", "Head", "tooth", build_teeth(spec, False)),
        ("LowerTeeth", "Head", "tooth", build_teeth(spec, True)),
        ("Eyes", "Head", "eye", build_eyes(coat, trunk)),
    ]
    tris = lk.triangles(body)
    print(f"{which}: body {tris} triangles, {len(body.data.vertices)} vertices, {count} tufts, unweighted {unweighted}, jaw {lk.triangles(rigid[0][3])} triangles")
    assert tris < 20000, f"{which}: body has {tris} triangles (Roblox cap 20000)"

    if DO_EXPORT:
        export(os.path.join(OUT, FILES[which]), [body, rig] + [r[3] for r in rigid])
    rows = []
    for name, bone, role, obj in rigid:
        vs = [lk.to_roblox(v.co) for v in obj.data.vertices]
        at = [(min(p[i] for p in vs) + max(p[i] for p in vs)) / 2 for i in range(3)]
        rows.append(f'\t\t\t{name} = {{ bone = "{bone}", role = "{role}", at = {vec(at)} }},')
    if DO_RENDER:
        render(which, spec, game, rigid)
    return rows


def render(which, spec, game, rigid):
    scene = bpy.context.scene
    scene.display.shading.color_type = "VERTEX"
    scene.display.shading.show_specular_highlight = False     # the game's fur is matte
    parts = {name: obj for name, _, _, obj in rigid}
    for name, bone, role, obj in rigid:
        if role != "paint":
            set_colours(obj, spec["preview"].get(role, (200, 200, 200)))
    floor = (214, 184, 138) if which == "wolf" else (196, 186, 170)
    ground = lk.ground(floor, size=120)
    ground.data.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    set_colours(ground, floor)
    for ob in scene.objects:                # show the stored (sRGB) colours as Roblox will
        attr = ob.data.color_attributes.get("Col") if ob.type == "MESH" else None
        if attr:
            arr = np.zeros(len(attr.data) * 4, dtype=np.float32)
            attr.data.foreach_get("color", arr)
            rgb = arr.reshape(-1, 4)
            c = rgb[:, :3]
            rgb[:, :3] = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
            attr.data.foreach_set("color", arr)

    def shot(name, loc, look, lens=40):
        scene.camera = lk.camera(f"Cam_{name}", tuple(loc), tuple(look), lens)
        scene.render.filepath = os.path.join(OUT, f"{which}_{name}.png")
        bpy.ops.render.render(write_still=True)

    shot("side", (-17, 3.4, -0.2), (0, 2.9, -0.2))            # its left side, head to the left (like the references)
    shot("front34", (-9.5, 5.2, -13), (0, 2.9, -0.6))
    shot("front", (0, 3.8, -16), (0, 3.0, 0))
    shot("back34", (10, 5.5, 13), (0, 2.8, 0.2))
    head = Vector(game["joints"]["stop"])
    shot("head", head + Vector((-3.6, 0.5, -2.6)), head + Vector((0, -0.15, 0.1)), 45)
    shot("face", head + Vector((-1.2, 0.5, -4.6)), head + Vector((0, -0.1, 0.3)), 45)
    hinge = game["hinge"]
    m = (Matrix.Translation(lk.to_blender(hinge)) @ Matrix.Rotation(math.radians(28), 4, "X")
         @ Matrix.Translation(-Vector(lk.to_blender(hinge))))
    for name in ("Jaw", "LowerTeeth"):                       # the snarl: jaw open
        for v in parts[name].data.vertices:
            v.co = m @ v.co
    shot("snarl", head + Vector((-3.4, 0.2, -2.8)), head + Vector((0, -0.3, 0.0)), 45)
    print(f"rendered {which}")


results = {}
for which in ONLY:
    results[which] = build(which)

if DO_EXPORT and len(ONLY) == 2:
    text = TABLE_TEXT
    for which, rows in results.items():
        i = text.index("\t" + which + " = {")
        a = text.index("\t\trigid = {", i)
        b = text.index("\n\t\t},", a) + len("\n\t\t},")
        text = text[:a] + "\t\trigid = {\n" + "\n".join(rows) + "\n\t\t}," + text[b:]
        head = "\t" + which + " = {\n"
        if "painted = true" not in text[i:i + 200]:
            text = text[:i] + head + "\t\tpainted = true, -- Body and the \"paint\" pieces carry their own colours (mesh vertex colours): leave them white\n" + text[i + len(head):]
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(text)
    print(f"wrote {TABLE}")
