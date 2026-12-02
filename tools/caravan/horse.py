"""
The horse, its saddle and its draft harness, v3: rebuilt from scratch (user,
2026-12-01: "make the horses bigger so it makes sense for us to ride them ...
make it look like a real detailed realistic horse ... give it different
animations like neigh, front legs up, eating").

Built from photos (a quarter horse and a warmblood stood side-on, heads,
a rearing horse; Wikimedia Commons). What changed from v2:
  size      withers at 6.4 studs (was 5): a 5.5 stud R15 rider sits ON it
            instead of round it
  shape     sculpted tubes with real anatomy (high narrow withers, deep
            girth, round quarters, a tucked flank, muscled shoulder and
            gaskin, flat knees, hocks, fetlocks, sloping pasterns), no voxel
            remesh: the surface stays clean
  shading   the body carries mesh vertex colours that MULTIPLY the coat
            colour the game sets (every coat keeps working): darker muzzle
            and lower legs, shaded grooves between muscles, a darker back
  hair      mane, forelock and tail are locks of hair, not slabs
  jaw       the lower jaw is its own piece on a hinge, so it can neigh

Three assets, because the tack is shaped round the standing pose:
  Horse.glb    Body, Hair (skinned, one bone set), Hoof FR/FL/HR/HL, Eyes,
               Jaw (rigid, ride a bone; Jaw swings on `hinge`)
  Saddle.glb   Blanket, Saddle, Fenders (with stirrups and cinch), Bridle
  Harness.glb  Collar, Hames, BackPad, Breeching, BlinkerBridle

Roblox axes (x right, y up, -z ahead), ground at y 0, studs.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/caravan/horse.py -- <out folder> [render] [export]
  export writes Horse.glb, Saddle.glb, Harness.glb to <out folder> and
  src/ReplicatedStorage/Shared/Tables/HorseMesh.luau
"""

import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "monsters"))
import bmesh  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import loftkit as lk  # noqa: E402
import sculptkit as sk  # noqa: E402
from mathutils.kdtree import KDTree  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
DO_RENDER = "render" in ARGS[1:]
DO_EXPORT = "export" in ARGS[1:]
os.makedirs(OUT, exist_ok=True)
REPO = os.path.dirname(os.path.dirname(HERE))
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "HorseMesh.luau")
WHITE = (255, 255, 255)

# ---------------------------------------------------------------- the skeleton (joint points)
J = {
    "croup": (0, 5.8, 2.85),
    "loin": (0, 5.85, 1.1),
    "back": (0, 5.75, -0.45),
    "withers": (0, 6.0, -2.0),
    "neckMid": (0, 6.95, -3.6),
    "poll": (0, 8.0, -4.9),
    "nose": (0, 6.17, -6.89),
    "tailRoot": (0, 5.6, 3.9),
    "tail1": (0, 4.6, 4.4),
    "tail2": (0, 3.2, 4.6),
    "tailTip": (0, 1.7, 4.55),
}
SIDE = {  # right side; the left mirrors x
    "scapula": (0.72, 5.8, -1.95),   # top of the shoulder blade: the front leg swings here
    "elbow": (0.8, 3.4, -1.95),
    "knee": (0.78, 1.9, -2.1),       # the carpus
    "fetlock": (0.78, 0.72, -2.15),
    "toe": (0.78, 0.0, -2.5),        # front of the hoof, on the ground
    "hip": (0.8, 5.4, 2.45),
    "stifle": (0.9, 3.9, 1.8),
    "hock": (0.84, 2.35, 3.15),
    "hfetlock": (0.8, 0.72, 2.85),
    "htoe": (0.8, 0.0, 2.55),
}
for name, p in SIDE.items():
    J[name + ".R"] = p
    J[name + ".L"] = (-p[0], p[1], p[2])

BONES = [
    ("Hips", "croup", "loin", None),
    ("Spine", "loin", "back", "Hips"),
    ("Chest", "back", "withers", "Spine"),
    ("Neck1", "withers", "neckMid", "Chest"),
    ("Neck2", "neckMid", "poll", "Neck1"),
    ("Head", "poll", "nose", "Neck2"),
    ("Tail1", "tailRoot", "tail1", "Hips"),
    ("Tail2", "tail1", "tail2", "Tail1"),
    ("Tail3", "tail2", "tailTip", "Tail2"),
]
for s in (".R", ".L"):
    BONES += [
        ("FrontUpper" + s, "scapula" + s, "elbow" + s, "Chest"),
        ("FrontLower" + s, "elbow" + s, "knee" + s, "FrontUpper" + s),
        ("FrontCannon" + s, "knee" + s, "fetlock" + s, "FrontLower" + s),
        ("FrontHoof" + s, "fetlock" + s, "toe" + s, "FrontCannon" + s),
        ("HindUpper" + s, "hip" + s, "stifle" + s, "Hips"),
        ("HindLower" + s, "stifle" + s, "hock" + s, "HindUpper" + s),
        ("HindCannon" + s, "hock" + s, "hfetlock" + s, "HindLower" + s),
        ("HindHoof" + s, "hfetlock" + s, "htoe" + s, "HindCannon" + s),
    ]
REACH = {"Hips": 1.3, "Spine": 1.3, "Chest": 1.45, "Neck1": 0.95, "Neck2": 0.7, "Head": 0.6, "Tail1": 0.4, "Tail2": 0.4, "Tail3": 0.4,
         "FrontUpper": 0.72, "FrontLower": 0.4, "FrontCannon": 0.26, "FrontHoof": 0.24,
         "HindUpper": 0.85, "HindLower": 0.45, "HindCannon": 0.26, "HindHoof": 0.24}

POLL, NOSE = Vector(J["poll"]), Vector(J["nose"])
HEAD_LEN = (NOSE - POLL).length
HEAD_DIR = (NOSE - POLL) / HEAD_LEN
HEAD_UP = Vector((0, -HEAD_DIR.z, HEAD_DIR.y))      # the forehead side of the head
if HEAD_UP.y < 0:
    HEAD_UP = -HEAD_UP


def head_point(f, up=0.0, x=0.0):
    """A point on the head: f 0 the poll .. 1 the nose, `up` toward the forehead."""
    return POLL + HEAD_DIR * (HEAD_LEN * f) + HEAD_UP * up + Vector((x, 0, 0))


def head_f(c):
    return (Vector(c) - POLL).dot(HEAD_DIR) / HEAD_LEN


# ---------------------------------------------------------------- colours and noise
def shade(colour, f):
    return tuple(min(max(c * f, 0), 255) for c in colour)


def mix(a, b, w):
    return tuple(a[k] + (b[k] - a[k]) * w for k in range(3))


def noise(i, j, salt=0):
    h = (i * 73856093) ^ (j * 19349663) ^ (salt * 83492791) ^ 0x5bd1e995
    return ((h * 2654435761) & 0xFFFF) / 0xFFFF


def streak(t, u, salt=0, cell=0.04):
    col = int(math.floor(u + 0.5))
    row = int(math.floor(t / cell + noise(col, 7, salt)))
    return 0.65 * noise(col, row, salt + 1) + 0.35 * noise(col * 3 + 1, int(t / cell * 3), salt + 2)


def smooth(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


def swell_at(p, bulges):
    """How far the surface is pushed out (+) or in (-) at p by a bulge list."""
    total = 0.0
    for bc, br, bh in bulges:
        for sx in ((1, -1) if bc[0] else (1,)):
            d2 = (p.x - bc[0] * sx) ** 2 + (p.y - bc[1]) ** 2 + (p.z - bc[2]) ** 2
            if d2 < 9 * br * br:
                total += bh * math.exp(-d2 / (br * br))
    return total


# ---------------------------------------------------------------- mesh building with colours
class Build:
    def __init__(self):
        self.bm = bmesh.new()
        self.col = self.bm.loops.layers.float_color.new("Col")
        self.painted = set()

    def v(self, p):
        return self.bm.verts.new(lk.to_blender(p))

    def count(self):
        return len(self.bm.verts)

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


def blob(B, centre, radii, colour=WHITE, segs=8, rings=5):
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


def rod(B, a, b, r, colour=WHITE, n=8):
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    ref = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
    u = d.cross(ref).normalized()
    w = d.cross(u).normalized()
    ring = [(u * math.cos(2 * math.pi * k / n) + w * math.sin(2 * math.pi * k / n)) * r for k in range(n)]
    va, vb = [B.v(a + o) for o in ring], [B.v(b + o) for o in ring]
    ca, cb = B.v(a), B.v(b)
    for k in range(n):
        k2 = (k + 1) % n
        B.poly((va[k], va[k2], vb[k2], vb[k]), colour, ring[k] + ring[k2])
        B.poly((va[k], va[k2], ca), colour, -d)
        B.poly((vb[k], vb[k2], cb), colour, d)


def box(B, centre, size, colour=WHITE):
    c = Vector(centre)
    h = [s / 2 for s in size]
    corners = {}
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                corners[(sx, sy, sz)] = B.v(c + Vector((sx * h[0], sy * h[1], sz * h[2])))
    for axis in range(3):
        for sign in (-1, 1):
            others = [a for a in range(3) if a != axis]
            quad = []
            for s1, s2 in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                key = [0, 0, 0]
                key[axis], key[others[0]], key[others[1]] = sign, s1, s2
                quad.append(corners[tuple(key)])
            want = Vector((0, 0, 0))
            want[axis] = sign
            B.poly(quad, colour, want)


def torus(B, centre, axis, radius, tube, colour=WHITE, n=16, m=6, squash=(1.0, 1.0)):
    a = Vector(axis).normalized()
    ref = Vector((0, 1, 0)) if abs(a.y) < 0.9 else Vector((1, 0, 0))
    u = a.cross(ref).normalized()
    w = a.cross(u).normalized()
    c0 = Vector(centre)
    rings, mids = [], []
    for i in range(n):
        th = 2 * math.pi * i / n
        c = c0 + u * (math.cos(th) * radius * squash[0]) + w * (math.sin(th) * radius * squash[1])
        out = (c - c0).normalized()
        mids.append(c)
        rings.append([c + out * (tube * math.cos(2 * math.pi * k / m)) + a * (tube * math.sin(2 * math.pi * k / m)) for k in range(m)])
    verts = [[B.v(p) for p in ring] for ring in rings]
    for i in range(n):
        i2 = (i + 1) % n
        for k in range(m):
            k2 = (k + 1) % m
            B.poly((verts[i][k], verts[i][k2], verts[i2][k2], verts[i2][k]), colour, rings[i][k] + rings[i2][k2] - mids[i] - mids[i2])


def ear(B, root, tip, width, depth, outer, edge, inner, across=(1, 0, 0)):
    """A cupped ear with a rounded point: `root` the middle of its base
    (inside the head), `tip` its point; the hollow faces forward."""
    root, tip = Vector(root), Vector(tip)
    axis = tip - root
    H = axis.length
    up = axis / H
    across = Vector(across)
    across = (across - up * across.dot(up)).normalized()
    back = up.cross(across)
    if back.z < 0:
        back = -back
    levels = [0.0, 0.18, 0.38, 0.58, 0.78, 0.93]
    xs = [-1.0, -0.5, 0.0, 0.5, 1.0]

    def pt(s, x, front):
        half = width / 2 * (1 - s ** 2.6) * (0.62 + 0.38 * math.sin(math.pi * min(s * 1.4 + 0.1, 1.0)))
        bulge = depth * (1 - x * x) * (1 - 0.5 * s)
        return root + up * (H * s) + across * (half * x) + back * (bulge * (0.2 if front else 1.0) - (0.02 if front else 0.0) * (1 - x * x))

    rows, cols = [], []
    for s in levels:
        rows.append([pt(s, x, False) for x in xs] + [pt(s, x, True) for x in (0.5, 0.0, -0.5)])
        dark = smooth((s - 0.6) / 0.4)
        cols.append([mix(outer, edge, dark) for x in xs] + [mix(inner, edge, dark * 0.6) for _ in range(3)])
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


# ---------------------------------------------------------------- tubes
class Tube:
    """A tube along a path of stations ((x, y, z), half width, top, bottom[, power[, narrow]]).
    `ref` is the direction a section's "side" is square to: (0, 1, 0) for the
    trunk, neck and head (top = up / crest / forehead), (1, 0, 0) for legs
    (top = outward, the half width runs fore and aft). `narrow` pinches the
    top half (withers, crest). `bulges` [((x, y, z), radius, height)] push the
    surface out (muscles) or in (grooves), mirrored across x."""

    def __init__(self, stations, J, ref=(0, 1, 0), bulges=()):
        self.J, self.ref, self.bulges = J, Vector(ref), bulges
        n = len(stations)
        self.n = n
        self.keys = []
        for i, s in enumerate(stations):
            self.keys.append({"t": i / (n - 1), "cx": s[0][0], "cy": s[0][1], "cz": s[0][2], "rx": s[1], "top": s[2],
                              "bot": s[3], "p": s[4] if len(s) > 4 else 2.2, "nar": s[5] if len(s) > 5 else 0.0,
                              "narb": s[6] if len(s) > 6 else 0.0})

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
        if s > 0:
            x *= 1 - self.f(t, "nar") * s * s
        else:
            x *= 1 - self.f(t, "narb") * s * s
        y = (self.f(t, "top") if s >= 0 else self.f(t, "bot")) * lk.spow(s, e)
        _, side, up = self.frame(t)
        centre = self.centre(t)
        p = centre + side * x + up * y
        if self.bulges:
            swell = swell_at(p, self.bulges)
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

    def t_where(self, value_of, target):
        """t where value_of(centre(t)) reaches target (value rising or falling along the tube)."""
        lo, hi = 0.0, 1.0
        rising = value_of(self.centre(1.0)) > value_of(self.centre(0.0))
        for _ in range(40):
            mid = (lo + hi) / 2
            if (value_of(self.centre(mid)) < target) == rising:
                lo = mid
            else:
                hi = mid
        return (lo + hi) / 2


def skin(B, tube, paint, step_of, caps=(None, None)):
    """The tube's smooth surface: shared vertices, each painted by paint(point, t, u)."""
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


def hug(B, tube, t0, t1, u0, u1, off, thick, nt=6, nu=12, colour=WHITE):
    """A sheet of leather (or cloth) lying on a tube: between t0..t1 along it
    and u0..u1 round it, `off` above the surface, `thick` through. A full
    turn (u1 - u0 = 2J) closes into a ring."""
    full = abs((u1 - u0) - 2 * tube.J) < 1e-6
    outer, inner = [], []
    for i in range(nt + 1):
        t = t0 + (t1 - t0) * i / nt
        ro, ri = [], []
        for j in range(nu + (0 if full else 1)):
            u = u0 + (u1 - u0) * j / nu
            p, n = tube.point(t, u), tube.normal(t, u)
            ro.append((p + n * (off + thick), n))
            ri.append((p + n * off, n))
        outer.append(ro)
        inner.append(ri)
    VO = [[B.v(p) for p, _ in row] for row in outer]
    VI = [[B.v(p) for p, _ in row] for row in inner]
    cols = len(VO[0])
    for i in range(nt):
        for j in range(cols if full else cols - 1):
            j2 = (j + 1) % cols
            n = outer[i][j][1]
            B.poly((VO[i][j], VO[i][j2], VO[i + 1][j2], VO[i + 1][j]), colour, n)
            B.poly((VI[i][j], VI[i][j2], VI[i + 1][j2], VI[i + 1][j]), colour, -n)
    tan = tube.frame((t0 + t1) / 2)[0]
    for j in range(cols if full else cols - 1):       # the two edges across the tube
        j2 = (j + 1) % cols
        B.poly((VO[0][j], VO[0][j2], VI[0][j2], VI[0][j]), colour, -tan)
        B.poly((VO[nt][j], VO[nt][j2], VI[nt][j2], VI[nt][j]), colour, tan)
    if not full:                                        # the two edges along it
        for i in range(nt):
            for j, sign in ((0, -1), (cols - 1, 1)):
                side = (outer[i][j][0] - outer[i][cols // 2][0]).normalized()
                B.poly((VO[i][j], VO[i + 1][j], VI[i + 1][j], VI[i][j]), colour, side)


def wrap(B, tube, t, off, radius, u0=None, u1=None, colour=WHITE, n=28, m=8):
    """A round roll wound round a tube at t (a collar): a torus that follows
    the tube's section, its centre line `off + radius` above the surface."""
    J = tube.J
    full = u0 is None
    u0, u1 = (-J, J) if full else (u0, u1)
    tan = tube.frame(t)[0]
    rings, mids = [], []
    for i in range(n + (0 if full else 1)):
        u = u0 + (u1 - u0) * i / n
        p, nrm = tube.point(t, u), tube.normal(t, u)
        c = p + nrm * (off + radius)
        mids.append(c)
        rings.append([c + nrm * (radius * math.cos(2 * math.pi * k / m)) + tan * (radius * math.sin(2 * math.pi * k / m)) for k in range(m)])
    verts = [[B.v(p) for p in ring] for ring in rings]
    count = len(rings)
    for i in range(count if full else count - 1):
        i2 = (i + 1) % count
        for k in range(m):
            k2 = (k + 1) % m
            B.poly((verts[i][k], verts[i][k2], verts[i2][k2], verts[i2][k]), colour, rings[i][k] + rings[i2][k2] - mids[i] - mids[i2])
    if not full:
        for i, sign in ((0, -1), (count - 1, 1)):
            cap = B.v(mids[i])
            for k in range(m):
                B.poly((verts[i][k], verts[i][(k + 1) % m], cap), colour, (mids[i] - mids[count // 2]))


def lock(B, pts, normals, across, width, thick, colours):
    """A lock of hair along `pts`: a tapering ridged ribbon, `width` across
    (along `across`), `thick` proud of the surface (along each normal)."""
    n = len(pts)
    rings = []
    for i, (p, nrm) in enumerate(zip(pts, normals)):
        s = i / (n - 1)
        w = width * (1 - s) ** 0.6 * 0.5 + 0.012
        a = across[i] if isinstance(across, list) else across
        rings.append((p - a * w, p + a * w, p + nrm * (thick * (1 - 0.6 * s) + 0.01)))
    verts = [[B.v(q) for q in ring] for ring in rings]
    for i in range(n - 1):
        c0, c1 = colours[i], colours[i + 1]
        nrm = normals[i]
        a = across[i] if isinstance(across, list) else across
        B.poly((verts[i][0], verts[i][2], verts[i + 1][2], verts[i + 1][0]), [c0, c0, c1, c1], nrm - a)
        B.poly((verts[i][2], verts[i][1], verts[i + 1][1], verts[i + 1][2]), [c0, c0, c1, c1], nrm + a)
        B.poly((verts[i][1], verts[i][0], verts[i + 1][0], verts[i + 1][1]), [c0, c0, c1, c1], -nrm)
    B.poly((verts[0][0], verts[0][1], verts[0][2]), colours[0], pts[0] - pts[1])
    B.poly((verts[-1][0], verts[-1][1], verts[-1][2]), colours[-1], pts[-1] - pts[-2])


def tufts(B, tube, gap, w, fur_of, paint, salt=0):
    """Hair lying along a tube (the tail): pointed tufts ring after ring.
    fur_of(point, t, u) -> (length, lift) or None."""
    J = tube.J
    t, ring = 0.0, 0
    end_tan = tube.frame(1.0)[0]
    while t < 1.0:
        speed = tube.speed(t)
        girth = tube.girth(t)
        colw = girth / (2 * J)
        n = max(int(girth / (w * 1.05)), 4)
        for k in range(n):
            r = [noise(ring, k, salt + q) for q in range(5)]
            u = ((k + 0.5 * (ring % 2) + (r[0] - 0.5) * 0.6) * 2 * J / n) % (2 * J) - J
            tt = min(max(t + (r[1] - 0.5) * 0.5 * gap / speed, 0.0), 1.0)
            c = tube.point(tt, u)
            f = fur_of(c, tt, u)
            if f is None:
                continue
            L, lift = f
            L *= 0.75 + 0.5 * r[2]
            dt = L / speed
            hw = 0.5 * w * (0.8 + 0.4 * r[4]) / colw
            nrm = tube.normal(tt, u)

            def along(s, h):
                te = tt + dt * s
                over = max(te - 1.0, 0.0)
                te = min(te, 1.0)
                p = tube.point(te, u) + tube.normal(te, u) * h
                return p + end_tan * (over * speed) if over > 0 else p

            bl = tube.point(tt, u - hw) - nrm * 0.015
            br = tube.point(tt, u + hw) - nrm * 0.015
            mid = along(0.4, lift * 0.45 + 0.12 * w)
            tip = along(1.0, lift)
            cb = paint(c, tt, u)
            ct = shade(cb, 0.86 + 0.2 * r[3])
            vbl, vbr, vm, vt = B.v(bl), B.v(br), B.v(mid), B.v(tip)
            B.poly((vbl, vm, vt), [cb, cb, ct], nrm + (bl - br).normalized() * 0.5)
            B.poly((vm, vbr, vt), [cb, cb, ct], nrm + (br - bl).normalized() * 0.5)
            B.poly((vbl, vbr, vm), [cb, cb, cb], nrm - tube.frame(tt)[0])
            B.poly((vbl, vt, vbr), [cb, ct, cb], -nrm)
        t += gap / speed
        ring += 1


# ---------------------------------------------------------------- the horse's shape
JT, JN, JH, JL = 18, 12, 12, 8          # half columns: trunk, neck, head, leg

TRUNK = Tube([
    ((0, 4.85, -2.95), 0.60, 0.70, 0.95),               # its front end, inside the root of the neck
    ((0, 5.00, -2.55), 0.95, 1.10, 1.45, 2.2, 0.35),
    ((0, 5.05, -2.10), 1.05, 1.30, 1.68, 2.2, 0.45),    # the withers (a high narrow ridge) and the deep girth
    ((0, 5.00, -1.10), 1.15, 1.20, 1.68, 2.3, 0.32),
    ((0, 4.98, -0.10), 1.22, 1.08, 1.60, 2.3, 0.18),    # the barrel
    ((0, 5.05, 0.95), 1.22, 1.03, 1.44, 2.3, 0.14),
    ((0, 5.15, 1.85), 1.18, 1.05, 1.22, 2.3, 0.12),     # the flank: the belly rises
    ((0, 5.15, 2.65), 1.20, 1.08, 1.20, 2.4, 0.10),     # the hindquarters
    ((0, 5.08, 3.25), 1.02, 0.98, 1.00, 2.3, 0.10),     # the croup falls to the tail
    ((0, 4.98, 3.62), 0.72, 0.80, 0.78),                # the rump: round, over the thighs
    ((0, 4.92, 3.84), 0.30, 0.38, 0.40),
], JT, bulges=[
    ((1.00, 5.15, -2.40), 0.70, 0.14),    # the shoulder blade
    ((1.10, 4.30, -1.85), 0.48, 0.11),    # the triceps, above the elbow
    ((0.00, 6.42, -1.95), 0.50, 0.06),    # the withers
    ((0.85, 5.80, 2.00), 0.35, 0.07),     # the point of the hip
    ((0.60, 5.95, 2.75), 0.50, 0.06),     # the croup muscles
    ((1.05, 5.00, 2.95), 0.85, 0.15),     # the quarters
    ((1.02, 4.25, 2.05), 0.42, 0.08),     # the stifle
    ((1.22, 5.00, 1.55), 0.40, -0.06),    # the hollow of the flank
    ((1.18, 4.45, -1.15), 0.32, -0.05),   # behind the elbow
    ((1.00, 5.35, -1.55), 0.30, -0.04),   # behind the shoulder blade
])
NECK = Tube([
    ((0, 4.75, -2.05), 1.00, 1.55, 0.95),               # its root, inside the shoulders
    ((0, 5.40, -2.72), 0.88, 1.32, 0.92, 2.2, 0.25),    # it runs down into the breast
    ((0, 6.10, -3.20), 0.68, 1.12, 0.92, 2.2, 0.36),
    ((0, 6.85, -3.68), 0.54, 0.92, 0.84, 2.2, 0.38),    # top = the crest (arched), bottom = the throat
    ((0, 7.45, -4.18), 0.46, 0.74, 0.70, 2.2, 0.32),
    ((0, 7.82, -4.66), 0.42, 0.58, 0.60, 2.2, 0.22),    # the throatlatch
    ((0, 8.00, -4.96), 0.37, 0.40, 0.46),               # the poll
], JN, bulges=[
    ((0.50, 6.40, -3.20), 0.60, 0.06),    # the muscle along the neck
    ((0.34, 4.35, -3.45), 0.42, 0.11),    # the breast muscles
    ((0.00, 4.05, -3.50), 0.20, -0.05),   # the groove between them
    ((0.66, 4.70, -3.20), 0.40, 0.08),    # the point of the shoulder
    ((0.30, 5.90, -3.85), 0.38, -0.04),   # the jugular groove
])


def head_stations(rows):
    return [(tuple(head_point(r[0], r[4])), r[1], r[2], r[3], r[5] if len(r) > 5 else 2.3, 0.0, r[6] if len(r) > 6 else 0.0) for r in rows]


# A horse's head is a wedge: a broad flat forehead, a deep flat jowl with a
# narrow underline, tapering to a squared muzzle with wide nostrils.
HEAD_ROWS = [  # f, half width, forehead side, jaw side, shift toward the forehead, power, pinch of the underside
    (0.00, 0.30, 0.27, 0.40, 0.0, 2.1, 0.15),
    (0.08, 0.45, 0.35, 0.66, 0.0, 2.1, 0.25),     # the ears sit here; a big round brow
    (0.20, 0.52, 0.37, 0.90, 0.0, 2.1, 0.32),     # the round jowl
    (0.32, 0.50, 0.35, 0.84, 0.0, 2.1, 0.32),     # the eyes
    (0.46, 0.42, 0.31, 0.66, 0.0, 2.2, 0.28),
    (0.60, 0.35, 0.28, 0.52, 0.0, 2.2, 0.20),     # the face narrows
    (0.74, 0.33, 0.27, 0.46, 0.0, 2.1, 0.10),
    (0.84, 0.36, 0.28, 0.42, 0.0, 2.0, 0.0),      # the soft round muzzle, lips and chin in one
    (0.93, 0.37, 0.26, 0.36, 0.0, 2.0, 0.0),      # the nostrils: the widest part of the muzzle
    (1.00, 0.24, 0.16, 0.20, 0.0, 1.9, 0.0),
]
JAW_ROWS = [  # the chin and lower lip
    (0.75, 0.22, 0.10, 0.07, -0.29, 2.2, 0.2),
    (0.80, 0.285, 0.13, 0.085, -0.31, 2.2, 0.2),
    (0.87, 0.305, 0.13, 0.09, -0.30, 2.2, 0.1),
    (0.94, 0.30, 0.11, 0.085, -0.27, 2.2, 0.0),
    (0.985, 0.17, 0.045, 0.04, -0.19, 2.0, 0.0),
]
HINGE = head_point(0.45, -0.45)          # where the chin swings

_plain_head = Tube(head_stations(HEAD_ROWS), JH)
EYE_T = _plain_head.t_where(head_f, 0.31)
EYE_U = 0.41 * JH
EYE = _plain_head.point(EYE_T, -EYE_U)   # -u is the horse's right (+x) on the head and neck
EYE_R = 0.115                            # simple dark eyes
NOSTRIL = _plain_head.point(_plain_head.t_where(head_f, 0.95), -0.34 * JH)
HEAD = Tube(head_stations(HEAD_ROWS), JH, bulges=[
    ((EYE.x - 0.04, EYE.y + 0.15, EYE.z + 0.04), 0.18, 0.06),      # the brow over the eye
    ((0.42, head_point(0.2, -0.5).y, head_point(0.2, -0.5).z), 0.36, 0.05),   # the cheek
    ((NOSTRIL.x, NOSTRIL.y, NOSTRIL.z), 0.14, 0.06),               # the nostril's rim
    ((NOSTRIL.x, NOSTRIL.y, NOSTRIL.z), 0.06, -0.07),              # and its opening
    ((0.0, head_point(0.6, 0.3).y, head_point(0.6, 0.3).z), 0.3, 0.02),
])
JAW = Tube(head_stations(JAW_ROWS), JL)


def chunky(stations, below=2.1, k=1.22):
    """Stylized legs: the lower leg thicker."""
    out = []
    for st in stations:
        c, rx, top, bot = st[0], st[1], st[2], st[3]
        f = 1 + (k - 1) * min(max((below - c[1]) / 0.6, 0.0), 1.0)
        out.append((c, rx * f, top * f, bot * f, *st[4:]))
    return out


def front_leg(s):
    return Tube(chunky([
        ((0.62 * s, 5.20, -2.05), 0.62, 0.36, 0.36),    # the shoulder, inside the body
        ((0.74 * s, 4.30, -2.05), 0.56, 0.40, 0.36),    # the upper arm
        ((0.80 * s, 3.40, -1.95), 0.48, 0.36, 0.32),    # the elbow
        ((0.79 * s, 2.70, -2.02), 0.36, 0.29, 0.27),    # the forearm
        ((0.78 * s, 1.95, -2.10), 0.30, 0.26, 0.25),    # the knee: flat and broad
        ((0.78 * s, 1.66, -2.12), 0.20, 0.19, 0.19),
        ((0.78 * s, 1.25, -2.13), 0.155, 0.15, 0.15),   # the cannon: slender
        ((0.78 * s, 0.78, -2.15), 0.225, 0.19, 0.19),   # the fetlock
        ((0.78 * s, 0.50, -2.27), 0.16, 0.16, 0.16),    # the pastern slopes forward
        ((0.78 * s, 0.36, -2.36), 0.21, 0.20, 0.20),    # the coronet, at the top of the hoof
        ((0.78 * s, 0.18, -2.42), 0.26, 0.24, 0.24),    # the hoof flares to the ground (one piece with the leg)
        ((0.78 * s, 0.02, -2.46), 0.28, 0.26, 0.26),
    ]), JL, ref=(1, 0, 0), bulges=[((0.88, 3.05, -1.82), 0.36, 0.05), ((0.78, 1.92, -2.24), 0.16, 0.04), ((0.78, 0.80, -1.99), 0.14, 0.04)])


def hind_leg(s):
    return Tube(chunky([
        ((0.64 * s, 5.10, 2.55), 0.98, 0.52, 0.52),     # inside the quarters
        ((0.80 * s, 4.40, 2.42), 0.98, 0.58, 0.52),     # the thigh: deep fore and aft
        ((0.88 * s, 3.85, 2.12), 0.74, 0.48, 0.42),     # the stifle
        ((0.88 * s, 3.20, 2.45), 0.56, 0.35, 0.31),     # the gaskin
        ((0.85 * s, 2.60, 2.95), 0.34, 0.25, 0.23),
        ((0.84 * s, 2.35, 3.15), 0.33, 0.23, 0.23),     # the hock
        ((0.82 * s, 1.90, 3.08), 0.21, 0.18, 0.18),
        ((0.81 * s, 1.30, 2.95), 0.165, 0.155, 0.155),  # the cannon
        ((0.80 * s, 0.78, 2.86), 0.225, 0.19, 0.19),    # the fetlock
        ((0.80 * s, 0.50, 2.74), 0.16, 0.16, 0.16),     # the pastern
        ((0.80 * s, 0.36, 2.66), 0.21, 0.20, 0.20),     # the coronet
        ((0.80 * s, 0.18, 2.62), 0.26, 0.24, 0.24),     # the hoof
        ((0.80 * s, 0.02, 2.60), 0.28, 0.26, 0.26),
    ]), JL, ref=(1, 0, 0), bulges=[((0.96, 3.35, 2.25), 0.40, 0.05), ((0.84, 2.48, 3.40), 0.16, 0.06), ((0.80, 0.80, 3.02), 0.14, 0.04)])


TAIL_STATIONS = [
    ((0, 5.62, 3.82), 0.17, 0.16, 0.17),
    ((0, 5.30, 4.20), 0.22, 0.20, 0.22),
    ((0, 4.75, 4.40), 0.26, 0.23, 0.26),
    ((0, 3.60, 4.58), 0.30, 0.26, 0.30),
    ((0, 2.60, 4.62), 0.26, 0.23, 0.26),
    ((0, 1.80, 4.56), 0.10, 0.09, 0.10),
]
TAIL = Tube([
    ((0, 5.62, 3.82), 0.15, 0.14, 0.15),
    ((0, 5.30, 4.20), 0.19, 0.17, 0.19),
    ((0, 4.60, 4.42), 0.25, 0.22, 0.25),
    ((0, 3.60, 4.58), 0.30, 0.26, 0.30),
    ((0, 2.60, 4.62), 0.26, 0.23, 0.26),
    ((0, 1.80, 4.56), 0.10, 0.09, 0.10),
], 6)


def tz(z):
    return TRUNK.t_where(lambda c: c.z, z)


def hf(f):
    return HEAD.t_where(head_f, f)


def back_y(z):
    return TRUNK.point(tz(z), 0).y


# ---------------------------------------------------------------- the coat: shading that multiplies the game's coat colour
def tone(v):
    v = min(max(v, 0), 255)
    return (v, v, v)


def paint_of(part, tube):
    def f(c, t, u):
        a = abs(u) / tube.J
        v = 236.0
        v *= 0.97 + 0.06 * streak(t, u, 1 if part == "trunk" else 2)
        if tube.bulges:
            sw = swell_at(c, tube.bulges)
            v *= 1 + (0.9 * sw if sw > 0 else 3.5 * sw)        # muscles catch the light; grooves are dark
        if part == "trunk":
            v *= 0.90 + 0.10 * smooth(a / 0.22)                 # a darker line down the back
            v *= 1 - 0.12 * smooth((a - 0.8) / 0.2)             # and under the belly
        elif part == "neck":
            v *= 0.90 + 0.10 * smooth(a / 0.2)
        elif part == "leg":
            v *= 0.60 + 0.40 * smooth((c.y - 0.9) / 2.0)        # darker toward the hoof
        elif part in ("head", "jaw"):
            hf_ = head_f(c)
            v *= 1 - 0.42 * smooth((hf_ - 0.7) / 0.22)          # a dark muzzle
            d = (Vector((abs(c.x), c.y, c.z)) - EYE).length
            v *= 1 - 0.5 * (1 - smooth((d - EYE_R) / 0.12))     # dark round the eyes
            dn = (Vector((abs(c.x), c.y, c.z)) - NOSTRIL).length
            v *= 1 - 0.7 * (1 - smooth(dn / 0.085))             # the nostrils
            if part == "jaw" and a < 0.22:
                v *= 0.4                                        # inside the mouth
            if part == "head" and a > 0.86 and hf_ > 0.78:
                v *= 0.4
        return tone(v)
    return f


def loft_into(F, tube, step, cols, reverse=False):
    """A tube of this file (bulges and all) added to a sculptkit Forms as a closed shape."""
    ts = tube.rows(lambda st: step)
    rings, flows = [], []
    for t in ts:
        rings.append([tube.point(t, -tube.J + 2 * tube.J * k / cols) for k in range(cols)])
        tan = tube.frame(t)[0]
        flows.append(tuple(-tan if reverse else tan))
    F._loft(rings, flows)


def lock(F, root, direction, length, r, normal, bend_out=0.12, droop=0.25):
    """One big flowing lock of mane or tail: a flat curved spike."""
    d = Vector(direction).normalized()
    n = Vector(normal).normalized()
    F.spike(root, root + d * length, r, bend=n * (bend_out * length) + Vector((0, -1, 0)) * (droop * length), n=12, samples=9,
            squash=0.45, up=n, power=1.2, tip_r=0.008)


def eye_frame(side):
    """An eye's centre, the head's normal there, where it looks (g), across it toward the
    back corner (a) and up (v). side 1 = the horse's right (+x)."""
    n = HEAD.normal(EYE_T, -EYE_U * side)
    e = Vector((EYE.x * side, EYE.y, EYE.z)) - n * (EYE_R * 1.05)
    g = (n + Vector((0, 0.1, -0.55))).normalized()                  # out and a little forward
    a = g.cross(Vector((0, 1, 0))).normalized()
    if a.z < 0:
        a = -a
    v = a.cross(g).normalized()
    if v.y < 0:
        v = -v
    return e, n, g, a, v


def build_body():
    """One smooth body: trunk, neck, head, legs and ears as overlapping forms, fused and smoothed.
    Returns the sculpt (its points keep what they were: trunk, neck, head, leg)."""
    F = sk.Forms()
    F.tag = "trunk"
    loft_into(F, TRUNK, 0.1, 40)
    F.tag = "neck"
    loft_into(F, NECK, 0.1, 32)
    for side in (1, -1):
        for make in (front_leg, hind_leg):
            F.tag = "leg"
            loft_into(F, make(side), 0.08, 20)
    F.tag = "head"
    loft_into(F, HEAD, 0.05, 32, reverse=True)
    for side in (1, -1):                     # the ears: leaf-shaped, cupped, up and a little forward
        root = head_point(0.06, 0.2, 0.22 * side)
        F.spike(root, root + Vector((0.14 * side, 0.86, -0.1)), 0.27, bend=Vector((0.04 * side, 0, 0.06)), n=16, samples=10,
                squash=0.42, up=Vector((0.6 * side, 0, -0.8)), power=0.85, tip_r=0.05)
    F.tag = "trunk"                          # the breast fills the front of the chest under the neck
    F.ball((0, 4.62, -2.62), (0.82, 0.74, 0.62), segs=24)
    for side in (1, -1):
        F.tag = "leg"
        F.ball((0.8 * side, 4.3, 2.0), (0.32, 0.72, 0.5), segs=20)        # the quads, over the stifle
        F.ball((0.74 * side, 4.4, 3.0), (0.34, 0.82, 0.44), segs=20)      # the hamstrings, behind the thigh
        F.tag = "head"
        F.ball(head_point(0.22, -0.42, 0.36 * side), (0.24, 0.5, 0.42), axes=((1, 0, 0), tuple(HEAD_UP), tuple(HEAD_DIR)),
               segs=20)                                                    # the big round jaw muscle
    F.tag = "neck"                           # fill the throat, so the head flows into the neck
    F.ball(head_point(0.12, -0.62), (0.36, 0.42, 0.42), axes=((1, 0, 0), tuple(HEAD_UP), tuple(HEAD_DIR)), segs=20)
    S = sk.Sculpt(F, "Body", 0.03)
    S.smooth(14, None, 0.5)
    # Details on the smooth skin.
    for side in (1, -1):
        e, n, g, a, v = eye_frame(side)
        if side < 0:
            continue
        S.dent(tuple(e + g * (EYE_R * 1.05)), (EYE_R * 1.3, EYE_R * 0.82, EYE_R * 1.15), tuple(-g),
               axes=(tuple(a), tuple(v), tuple(g)))                                     # the socket: the skin round it is the lids
        S.swell(tuple(e + v * (EYE_R * 1.15) + g * (EYE_R * 0.3)), 0, 0.05,
                radii=(EYE_R * 1.6, EYE_R * 0.5, EYE_R * 0.9), axes=(tuple(a), tuple(v), tuple(g)))   # the brow ridge
        S.groove(tuple(e + v * (EYE_R * 0.95) - a * (EYE_R * 1.0) + g * (EYE_R * 0.7)),
                 tuple(e + v * (EYE_R * 1.0) + a * (EYE_R * 1.1) + g * (EYE_R * 0.6)), 0.025, 0.02)       # the upper lid's crease
    S.dent(tuple(NOSTRIL + Vector((0.0, 0.0, -0.06))), (0.075, 0.11, 0.09), (0.2, 0.15, 1))           # big flared nostrils
    S.swell(tuple(NOSTRIL + Vector((0.03, 0.06, 0.02))), 0.1, 0.035)                                 # and their rims
    S.groove(tuple(head_point(0.79, -0.22, 0.27)), tuple(head_point(0.985, -0.14, 0.05)), 0.03, 0.04)  # the lip line
    S.groove(tuple(head_point(0.985, -0.14, -0.05)), tuple(head_point(0.985, -0.14, 0.05)), 0.03, 0.04, mirror=False)
    S.swell(tuple(head_point(0.9, -0.36)), 0.12, 0.04, mirror=False)                                  # the chin
    for side in (1, -1):
        if side < 0:
            continue
        root = head_point(0.06, 0.2, 0.22 * side)
        S.dent(tuple(root + Vector((0.12 * side, 0.42, -0.2))), (0.1, 0.28, 0.07), (0, 0, 1))         # the ears' hollows
    S.smooth(2, None, 0.4)

    # Shading that multiplies the game's coat colour: a lighter belly, darker
    # lower legs, a dark muzzle, darker round the eyes, creases.
    P = S.P
    N = S.blur(S.normals(), 6)
    N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-9
    up = N[:, 1]
    soft = lambda v, w: sk.smoothstep(v / w)  # noqa: E731
    v = np.full(len(P), 226.0)
    v += 24 * soft(-up - 0.25, 0.3)                        # the belly and underside
    v -= 14 * soft(up - 0.5, 0.3)                          # the back
    legs = S.is_tag("leg")
    v[legs] -= (70 * soft(1.9 - P[legs, 1], 0.9))          # the lower legs darker (the points)...
    v[legs] -= (70 * soft(0.38 - P[legs, 1], 0.12))         # ...and the hooves darkest
    head = S.is_tag("head")
    hf_ = (P - np.array(POLL)) @ np.array(HEAD_DIR) / HEAD_LEN
    v[head] -= (95 * soft(hf_[head] - 0.68, 0.15))         # the dark soft muzzle
    for sd in (1, -1):
        e_, n_, g_, a_, v_ = eye_frame(sd)
        d = (P - np.array(e_)) @ np.array([list(a_), list(v_), list(g_)]).T
        q = np.sqrt((d[:, 0] / (EYE_R * 1.35)) ** 2 + (d[:, 1] / (EYE_R * 0.85)) ** 2)
        v -= 110 * (1 - soft(q - 1.05, 0.25)) * (d[:, 2] > 0) * head                     # dark lids round the eye
    cav = S.cavity(wide=8)
    v *= 1 - 0.35 * np.clip(cav, 0, 1)
    v = S.blur(v, 2)
    S.colour = np.repeat(np.clip(v, 0, 255)[:, None], 3, axis=1)
    S.rough = np.full(len(P), 0.7)
    S.store_paint()
    return S


def build_hair():
    """The mane, forelock and tail as big chunky locks (stylized), fused into one smooth piece."""
    F = sk.Forms()
    F.tag = "hair"
    up = Vector((0, 1, 0))
    # The mane: tousled spiky tufts standing up and back along the crest, leaning
    # left and right, a few longer ones falling to the left.
    rng = np.random.default_rng(7)
    for k in range(24):
        t = 0.12 + 0.86 * k / 23
        crest, n = NECK.point(t, 0), NECK.normal(t, 0)
        back = -NECK.frame(t)[0]
        side = NECK.point(t, 0.3 * JN) - crest
        side = side.normalized() if side.length > 1e-6 else Vector((-1, 0, 0))
        lean = (rng.random() - 0.5) * 1.4
        length = (0.55 + 0.35 * rng.random()) * (0.75 + 0.25 * min(1.0, (1 - abs(t - 0.5) * 2) + 0.4))
        d = (n * 0.9 + back * 0.75 + side * lean).normalized()
        F.spike(crest - n * 0.06, crest + d * length, 0.17, bend=back * (0.15 * length) + n * (0.08 * length), n=10, samples=8,
                squash=0.5, up=back, power=1.2, tip_r=0.008)
        if k % 3 == 0:
            tip = NECK.point(max(t - 0.03, 0.0), 0.32 * JN) + NECK.normal(t, 0.32 * JN) * 0.12
            F.spike(crest + n * 0.03, tip, 0.18, bend=(n + side).normalized() * 0.15, n=10, samples=8, squash=0.45,
                    up=(n + side).normalized(), power=1.15, tip_r=0.01)
    # The forelock: spiky tufts between the ears, up and falling forward.
    for k, x in enumerate((-0.12, -0.04, 0.04, 0.12)):
        root = head_point(0.02, 0.3, x)
        d = HEAD_UP * 0.8 + HEAD_DIR * (0.6 + 0.2 * k % 2) + Vector((x * 2.5, 0, 0))
        F.spike(root, root + d.normalized() * (0.5 + 0.08 * (k % 2)), 0.13, bend=HEAD_UP * 0.08, n=10, samples=7, squash=0.5,
                up=HEAD_UP, power=1.2, tip_r=0.008)
    # The tail: a short dock, then a full fan of long flowing locks.
    dock = Tube([TAIL_STATIONS[0], TAIL_STATIONS[1], TAIL_STATIONS[2]], 6)
    loft_into(F, dock, 0.06, 16)
    base = dock.centre(0.7)
    for k in range(14):
        a = 2 * math.pi * k / 14
        out = Vector((math.cos(a), 0.0, math.sin(a) * 0.7))
        root = dock.centre(0.45 + 0.4 * ((k * 7) % 5) / 5) + out * 0.1
        length = 3.0 + 0.4 * math.sin(a * 2.7) - (0.35 if out.z < -0.3 else 0.0)
        d = (Vector((0, -1, 0.22)) + out * 0.32).normalized()
        F.spike(root, root + d * length, 0.27, bend=out * (0.22 * length) + Vector((0, 0, 0.2)), n=12, samples=10,
                squash=0.55, up=out, power=1.05, tip_r=0.02)
    S = sk.Sculpt(F, "Hair", 0.026)
    S.smooth(5, None, 0.4)
    v = 196 + 59 * np.clip(S.along, 0, 1) ** 1.3                # darker at the roots, lighter at the tips
    cav = S.cavity(wide=6)
    v *= 1 - 0.32 * np.clip(cav, 0, 1)
    S.colour = np.repeat(np.clip(S.blur(v, 1), 0, 255)[:, None], 3, axis=1)
    S.rough = np.full(len(S.P), 0.6)
    S.store_paint()
    return S


def game_copy(S, name, triangles):
    """A game-weight copy of a sculpt that keeps its painted shading (vertex colours)."""
    if S.obj.name == name:                      # the game finds "Body" / "Hair" by name: no ".001"
        S.obj.name = name + "_sculpt"
        S.obj.data.name = name + "_sculpt"
    low = S.obj.copy()
    low.data = S.obj.data.copy()
    low.name = name
    low.data.name = name
    bpy.context.scene.collection.objects.link(low)
    rough = low.data.color_attributes.get("Rough")
    if rough:
        low.data.color_attributes.remove(rough)
    for a in ("flow", "fur"):
        if low.data.attributes.get(a):
            low.data.attributes.remove(low.data.attributes[a])
    count = lk.decimate_to(low, triangles)
    attr = low.data.color_attributes.get("Col")
    # sculptkit keeps colours linear (for Blender's renders); Roblox shows a glb's
    # vertex colours as sRGB values as stored (measured with the rattlesnake), so store sRGB.
    arr = np.zeros(len(attr.data) * 4, dtype=np.float32)
    attr.data.foreach_get("color", arr)
    c = arr.reshape(-1, 4)
    lin = np.clip(c[:, :3], 0, 1)
    c[:, :3] = np.where(lin <= 0.0031308, lin * 12.92, 1.055 * lin ** (1 / 2.4) - 0.055)
    attr.data.foreach_set("color", arr)
    low.data.color_attributes.active_color = attr
    low.data.color_attributes.render_color_index = list(low.data.color_attributes).index(attr)
    S.obj.hide_render = True
    S.obj.hide_set(True)
    print(f"{name}: {count} triangles")
    return low


# ---------------------------------------------------------------- rigid pieces
PIECES = []          # (name, bone, set, object)


def piece(name, bone, group, build):
    B = Build()
    build(B)
    obj = B.finish(name)
    PIECES.append((name, bone, group, obj))
    return obj


def hoof(x, z_top, front):
    def build(B):
        z_ground = z_top - (0.07 if front else 0.07) * (1 if front else -1) * -1 if False else z_top + (-0.07 if front else -0.06)
        levels = [(0.0, 0.37, z_ground), (0.13, 0.34, z_ground + 0.02), (0.27, 0.295, z_top + (-0.02 if front else -0.02)), (0.40, 0.26, z_top)]
        n = 14
        rings = []
        for y, r, zc in levels:
            rings.append([Vector((x + r * 0.92 * math.cos(2 * math.pi * k / n), y, zc + r * 1.12 * math.sin(2 * math.pi * k / n))) for k in range(n)])
        verts = [[B.v(p) for p in ring] for ring in rings]
        for a in range(len(rings) - 1):
            ca = Vector((x, levels[a][0], levels[a][2]))
            for k in range(n):
                k2 = (k + 1) % n
                B.poly((verts[a][k], verts[a][k2], verts[a + 1][k2], verts[a + 1][k]), WHITE, rings[a][k] + rings[a][k2] - ca * 2)
        bottom = B.v((x, 0.0, levels[0][2]))
        top = B.v((x, levels[-1][0], levels[-1][2]))
        for k in range(n):
            k2 = (k + 1) % n
            B.poly((verts[0][k], verts[0][k2], bottom), WHITE, Vector((0, -1, 0)))
            B.poly((verts[-1][k], verts[-1][k2], top), WHITE, Vector((0, 1, 0)))
    return build


def eyes(B):
    for s in (1, -1):
        e = Vector((EYE.x * s, EYE.y, EYE.z))
        n = HEAD.normal(EYE_T, -EYE_U * s)
        lk.ball(B.bm, e - n * (EYE_R * 0.55), EYE_R * 1.2, segs=16)


def jaw(B):
    skin(B, JAW, paint_of("jaw", JAW), lambda s: 0.09, caps=(tone(100), tone(125)))


# --- riding tack
SEAT_Z = -0.6
SADDLE_TOP = back_y(SEAT_Z) + 0.2                     # the top of the seat's leather
SEAT = Vector((0, SADDLE_TOP + 0.5, SEAT_Z))          # where the rider's hips sit
TREAD_Y = SEAT.y - 1.98                               # the stirrup treads: where RideSit puts the ankles
_side_t = tz(SEAT_Z + 0.1)
TREAD_X = max(TRUNK.point(_side_t, u * 0.25).x for u in range(4 * JT)) + 0.26


def blanket(B):
    hug(B, TRUNK, tz(-1.7), tz(0.85), -0.6 * JT, 0.6 * JT, 0.02, 0.05, nt=8, nu=22)


def saddle(B):
    hug(B, TRUNK, tz(-1.45), tz(0.55), -0.5 * JT, 0.5 * JT, 0.07, 0.05, nt=8, nu=20)       # the skirts
    seat = Tube([
        ((0, back_y(-1.50) + 0.20, -1.50), 0.40, 0.32, 0.10),    # the swell
        ((0, back_y(-1.15) + 0.15, -1.15), 0.52, 0.22, 0.10),
        ((0, back_y(-0.60) + 0.10, -0.60), 0.60, 0.10, 0.10),    # the seat
        ((0, back_y(-0.05) + 0.16, -0.05), 0.60, 0.20, 0.10),
        ((0, back_y(0.30) + 0.30, 0.30), 0.54, 0.42, 0.12),      # the cantle
        ((0, back_y(0.44) + 0.34, 0.44), 0.40, 0.30, 0.10),
    ], 8)
    skin(B, seat, lambda c, t, u: WHITE, lambda s: 0.14, caps=(WHITE, WHITE))
    horn = Vector((0, back_y(-1.5) + 0.46, -1.53))
    rod(B, horn, horn + Vector((0, 0.42, -0.1)), 0.075)
    blob(B, horn + Vector((0, 0.46, -0.11)), (0.16, 0.055, 0.16))


def fenders(B):
    for s in (1, -1):
        hug(B, TRUNK, tz(-0.9), tz(-0.3), s * 0.36 * JT if s > 0 else s * 0.62 * JT, s * 0.62 * JT if s > 0 else s * 0.36 * JT,
            0.13, 0.04, nt=3, nu=6)                                                    # the fender, a leather flap
        ring_at = Vector((TREAD_X * s, TREAD_Y + 0.26, SEAT_Z + 0.1))
        top = TRUNK.point(tz(SEAT_Z + 0.1), s * 0.6 * JT)
        rod(B, top + Vector((0.16 * s, 0, 0)), ring_at + Vector((0, 0.24, 0)), 0.035)   # the stirrup leather
        torus(B, ring_at, (1, 0, 0), 0.24, 0.04, n=16, m=6, squash=(1.0, 1.15))
        box(B, (TREAD_X * s, TREAD_Y, SEAT_Z + 0.1), (0.18, 0.05, 0.42))
    hug(B, TRUNK, tz(-1.3), tz(-1.04), 0.5 * JT, 1.5 * JT, 0.02, 0.04, nt=2, nu=20)     # the cinch, under the belly


BIT_T = hf(0.84)
BIT = HEAD.point(BIT_T, -0.62 * JH) + HEAD.normal(BIT_T, -0.62 * JH) * 0.06


def headstall(B):
    hug(B, HEAD, hf(0.02), hf(0.06), -0.66 * JH, 0.66 * JH, 0.02, 0.03, nt=2, nu=14)    # the crown, behind the ears
    hug(B, HEAD, hf(0.12), hf(0.155), -0.42 * JH, 0.42 * JH, 0.02, 0.03, nt=2, nu=10)   # the browband
    hug(B, HEAD, hf(0.66), hf(0.70), -JH, JH, 0.02, 0.03, nt=2, nu=20)                  # the noseband
    for s in (1, -1):
        hug(B, HEAD, hf(0.04), hf(0.84), s * 0.5 * JH - 0.4, s * 0.5 * JH + 0.4, 0.02, 0.03, nt=12, nu=2)   # the cheek pieces
        torus(B, (BIT.x * s, BIT.y, BIT.z), (1, 0, 0), 0.11, 0.025, n=12, m=5)


def bridle(B):
    headstall(B)


# --- draft harness
COLLAR_T = 0.24
HAME_RING = NECK.point(COLLAR_T + 0.03, -0.55 * JN) + NECK.normal(COLLAR_T + 0.03, -0.55 * JN) * 0.42


def collar(B):
    wrap(B, NECK, COLLAR_T, 0.03, 0.2)


def hames(B):
    for s in (1, -1):
        wrap(B, NECK, COLLAR_T + 0.03, 0.34, 0.05, s * 0.12 * JN if s > 0 else s * 0.88 * JN, s * 0.88 * JN if s > 0 else s * 0.12 * JN, n=14, m=6)
        torus(B, (HAME_RING.x * s, HAME_RING.y, HAME_RING.z), (0, 0, 1), 0.1, 0.03, n=12, m=5)


def backpad(B):
    hug(B, TRUNK, tz(-1.05), tz(-0.72), -JT, JT, 0.02, 0.05, nt=2, nu=30)
    hug(B, TRUNK, tz(-1.2), tz(-0.57), -0.16 * JT, 0.16 * JT, 0.07, 0.06, nt=3, nu=6)   # the pad on the back


def breeching(B):
    for s in (1, -1):
        hug(B, TRUNK, tz(0.6), tz(3.86), s * 0.585 * JT - 0.5, s * 0.585 * JT + 0.5, 0.03, 0.04, nt=14, nu=2)   # round the quarters
    hug(B, TRUNK, tz(2.45), tz(2.7), -0.6 * JT, 0.6 * JT, 0.03, 0.04, nt=2, nu=16)                           # the hip strap
    end = TRUNK.point(tz(3.86), 0.585 * JT)
    rod(B, (-end.x - 0.03, end.y, end.z + 0.05), (end.x + 0.03, end.y, end.z + 0.05), 0.06)                   # behind the buttocks


def blinker_bridle(B):
    headstall(B)
    for s in (1, -1):
        e = Vector((EYE.x * s, EYE.y, EYE.z))
        n = HEAD.normal(EYE_T, -EYE_U * s)
        box(B, e + n * 0.2 + HEAD_DIR * 0.1, (0.05, 0.36, 0.36))


lk.reset_scene()
BODY_SCULPT = build_body()
HAIR_SCULPT = build_hair()
body = game_copy(BODY_SCULPT, "Body", 11000)
hair = game_copy(HAIR_SCULPT, "Hair", 4500)
rig = lk.armature("Rig", BONES, J)
for mesh in (body, hair):
    unweighted = lk.weigh_by_distance(mesh, rig, REACH)
    assert unweighted == 0, f"{mesh.name}: {unweighted} unweighted vertices"

# What each game vertex was (head, neck, ...): from the nearest sculpt point.
tree = KDTree(len(BODY_SCULPT.P))
for i, q in enumerate(BODY_SCULPT.P):
    tree.insert(q, i)
tree.balance()
names = BODY_SCULPT.tags
was = [names[BODY_SCULPT.tag[tree.find(Vector(lk.to_roblox(v.co)))[1]]] for v in body.data.vertices]

# The head (and the ears) move with the Head bone alone.
group = body.vertex_groups["Head"]
for v, w in zip(body.data.vertices, was):
    if w == "head":
        for ge in list(v.groups):
            if body.vertex_groups[ge.group].name != "Head":
                body.vertex_groups[ge.group].remove([v.index])
        group.add([v.index], 1.0, "REPLACE")

# The neck's root is buried in the shoulders: it stays with the chest, or it
# swings out through the breast when the neck drops to graze.
neck_root, neck_dir = NECK.centre(0.0), NECK.frame(0.1)[0]
chest = body.vertex_groups["Chest"]
for v, w in zip(body.data.vertices, was):
    if w != "neck":
        continue
    along = (Vector(lk.to_roblox(v.co)) - neck_root).dot(neck_dir)
    keep = min(max((along - 0.9) / 1.2, 0.0), 1.0)           # 0 = all chest, 1 = as weighted
    if keep >= 1.0:
        continue
    others = [(body.vertex_groups[ge.group], ge.weight) for ge in v.groups if body.vertex_groups[ge.group].name != "Chest"]
    own = sum(ge.weight for ge in v.groups if body.vertex_groups[ge.group].name == "Chest")
    for grp, wt in others:
        if keep <= 0.0:
            grp.remove([v.index])
        else:
            grp.add([v.index], wt * keep, "REPLACE")
    chest.add([v.index], own + (1 - own) * (1 - keep) if keep > 0.0 else 1.0, "REPLACE")

# Piece names must not repeat a bone name (the importer then moves the bone onto the piece).
# The eyes: one simple dark glossy piece each side, set in its lids (the game colours it dark glass).
EF = sk.Forms()
EF.tag = "eye"
for side in (1, -1):
    e, n, g, a, v = eye_frame(side)
    EF.ball(e, (EYE_R * 1.15, EYE_R * 0.95, EYE_R), axes=(tuple(a), tuple(v), tuple(g)), segs=20)
eyes_obj, _, _, _ = EF.finish("Eyes")
for poly in eyes_obj.data.polygons:
    poly.use_smooth = True
attr = eyes_obj.data.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
for d_ in attr.data:
    d_.color = (1, 1, 1, 1)
PIECES.append(("Eyes", "Head", "horse", eyes_obj))
piece("Blanket", "Chest", "saddle", blanket)
piece("Saddle", "Chest", "saddle", saddle)
piece("Fenders", "Chest", "saddle", fenders)
piece("Bridle", "Head", "saddle", bridle)
piece("Collar", "Neck1", "harness", collar)
piece("Hames", "Neck1", "harness", hames)
piece("BackPad", "Chest", "harness", backpad)
piece("Breeching", "Hips", "harness", breeching)
piece("BlinkerBridle", "Head", "harness", blinker_bridle)

SETS = {"horse": [body, hair, rig], "saddle": [], "harness": []}
for name, bone, group_name, obj in PIECES:
    SETS[group_name].append(obj)
print(f"body {lk.triangles(body)} triangles, hair {lk.triangles(hair)}; seat {tuple(round(x, 3) for x in SEAT)}, "
      f"stirrup treads x {TREAD_X:.3f} y {TREAD_Y:.3f}; bit {tuple(round(x, 3) for x in BIT)}")
for name, bone, group_name, obj in PIECES:
    ys = [lk.to_roblox(v.co)[1] for v in obj.data.vertices]
    print(f"  {group_name}/{name}: {lk.triangles(obj)} triangles, y {min(ys):.2f}..{max(ys):.2f}")
assert lk.triangles(body) < 20000 and lk.triangles(hair) < 20000


# ---------------------------------------------------------------- renders
COATS = {"bay": ((122, 68, 38), (34, 26, 22), (46, 40, 36)), "palomino": ((206, 160, 92), (238, 228, 204), (96, 82, 66))}
TACK = {"Blanket": (150, 48, 40), "Saddle": (98, 58, 32), "Fenders": (70, 42, 26), "Bridle": (60, 36, 22), "Collar": (70, 42, 26),
        "Hames": (196, 156, 72), "BackPad": (60, 36, 22), "Breeching": (60, 36, 22), "BlinkerBridle": (60, 36, 22)}


def tint(obj, rgb, stored):
    """Show a part as the game will: its stored vertex colours times the part colour."""
    attr = obj.data.color_attributes.get("Col")
    arr = stored[obj.name].copy().reshape(-1, 4)
    arr[:, :3] *= np.array(rgb, dtype=np.float32) / 255
    c = arr[:, :3]
    arr[:, :3] = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    attr.data.foreach_set("color", arr.reshape(-1))


def figure(B, hips, riding):
    """A blocky 5.5-stud R15 player: standing, or in the saddle with its feet in the stirrups."""
    hips = Vector(hips)
    skin_c, shirt, trousers = (236, 196, 150), (60, 96, 150), (70, 62, 54)
    box(B, hips + Vector((0, 1.0, 0)), (2.0, 2.0, 1.0), shirt)
    blob(B, hips + Vector((0, 2.65, 0)), (0.62, 0.62, 0.62), skin_c, segs=10, rings=6)
    for sd in (1, -1):
        if riding:
            knee = hips + Vector((1.15 * sd, -0.55, -0.35))
            foot = Vector((TREAD_X * sd, TREAD_Y + 0.3, SEAT_Z + 0.25))
            rod(B, hips + Vector((0.5 * sd, 0, 0)), knee, 0.45, trousers, n=4)
            rod(B, knee, foot, 0.42, trousers, n=4)
            box(B, foot + Vector((0, -0.15, -0.2)), (0.8, 0.3, 1.0), (40, 32, 28))
            rod(B, hips + Vector((1.25 * sd, 1.75, 0)), hips + Vector((0.5 * sd, 0.6, -0.95)), 0.36, shirt, n=4)
        else:
            box(B, hips + Vector((0.5 * sd, -1.0, 0)), (1.0, 2.0, 1.0), trousers)
            box(B, hips + Vector((1.5 * sd, 1.0, 0)), (1.0, 2.0, 1.0), shirt)


if DO_RENDER:
    scene = bpy.context.scene
    FB = Build()
    figure(FB, (0, SEAT.y, SEAT.z), True)
    rider = FB.finish("Rider")
    FB = Build()
    figure(FB, (-2.6, 2.0, -4.6), False)
    stander = FB.finish("Stander")
    scene.display.shading.color_type = "VERTEX"
    scene.display.shading.show_specular_highlight = False
    scene.view_settings.exposure = 0.9          # Workbench's studio light is dim; the game's sun is not
    floor = (214, 184, 138)
    ground = lk.ground(floor, size=160)
    ground.data.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    stored = {}
    for ob in scene.objects:
        attr = ob.data.color_attributes.get("Col") if ob.type == "MESH" else None
        if attr:
            arr = np.zeros(len(attr.data) * 4, dtype=np.float32)
            attr.data.foreach_get("color", arr)
            stored[ob.name] = arr
    stored["Ground"] = np.ones(len(ground.data.color_attributes["Col"].data) * 4, dtype=np.float32)
    tint(ground, floor, stored)
    parts = {name: obj for name, _, _, obj in PIECES}

    def dress(coat):
        c, h, f = COATS[coat]
        tint(body, c, stored)
        tint(hair, h, stored)
        tint(parts["Eyes"], (24, 18, 16), stored)
        for name, rgb in TACK.items():
            tint(parts[name], rgb, stored)

    def show(groups, people=()):
        for gname, objs in SETS.items():
            for o in objs:
                o.hide_render = (o is rig) or gname not in groups
        rider.hide_render = "rider" not in people
        stander.hide_render = "stander" not in people

    def shot(name, loc, look, lens=40):
        scene.camera = lk.camera(f"Cam_{name}", tuple(loc), tuple(look), lens)
        scene.render.filepath = os.path.join(OUT, f"horse_{name}.png")
        bpy.ops.render.render(write_still=True)

    mid = (0, 4.3, -1.0)
    dress("bay")
    show(("horse",))
    shot("bare_side", (-26, 5.0, -1.0), mid)
    shot("bare_front34", (-14, 7.5, -19), (0, 4.3, -1.4))
    shot("bare_back34", (15, 7.5, 18), (0, 4.2, -0.6))
    shot("bare_head", POLL + Vector((-6.5, 0.2, -3.6)), (POLL + NOSE) / 2 + Vector((0, 0.1, 0.5)), 50)
    shot("bare_front", (0, 5.5, -24), (0, 4.6, 0))
    show(("horse", "saddle"), ("rider", "stander"))
    shot("rider_side", (-28, 5.6, -1.4), (0, 4.8, -1.4))
    shot("rider_front34", (-15, 8.5, -20), (0, 5.0, -1.4))
    show(("horse", "saddle"))
    shot("saddle_side", (-26, 5.0, -1.0), mid)
    shot("saddle_front34", (-14, 7.5, -19), (0, 4.3, -1.4))
    shot("saddle_back34", (15, 8.5, 18), (0, 4.6, -0.6))
    show(("horse", "harness"))
    shot("harness_side", (-26, 5.0, -1.0), mid)
    shot("harness_front34", (-14, 7.5, -19), (0, 4.3, -1.4))
    dress("palomino")
    show(("horse",))
    shot("palomino_front34", (-14, 7.5, -19), (0, 4.3, -1.4))
    dress("bay")
    shot("face34", POLL + Vector((-3.6, 0.6, -4.4)), (POLL + NOSE) / 2 + Vector((0, 0.0, 0.2)), 50)
    shot("face", NOSE + Vector((-0.6, 0.9, -4.2)), (POLL + NOSE) / 2 + Vector((0, -0.1, 0.0)), 55)
    print("rendered")


# ---------------------------------------------------------------- export
def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(t):
    return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"


def export(objs, filename):
    for o in bpy.context.scene.objects:
        o.select_set(False)
    for o in objs:
        o.hide_render = False
        o.select_set(True)
    path = os.path.join(OUT, filename)
    kw = dict(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=False)
    try:
        bpy.ops.export_scene.gltf(export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True, **kw)
    except TypeError:
        bpy.ops.export_scene.gltf(**kw)
    print(f"exported {len(objs)} objects to {path}")


if DO_EXPORT:
    export(SETS["horse"], "Horse.glb")
    export(SETS["saddle"], "Saddle.glb")
    export(SETS["harness"], "Harness.glb")
    bone_rows = []
    for name, a, b, parent in BONES:
        parent_text = f'"{parent}"' if parent else "nil"
        bone_rows.append(f'\t\t["{name}"] = {{ from = "{a}", to = "{b}", parent = {parent_text} }},')
    joint_rows = [f'\t\t["{n}"] = {vec(p)},' for n, p in J.items()]
    rows = {"horse": [], "saddle": [], "harness": []}
    for name, bone, group_name, obj in PIECES:
        vs = [lk.to_roblox(v.co) for v in obj.data.vertices]
        centre = [(min(v[i] for v in vs) + max(v[i] for v in vs)) / 2 for i in range(3)]
        rows[group_name].append(f'\t\t["{name}"] = {{ bone = "{bone}", at = {vec(centre)} }},')
    text = f'''--!strict
--[[
	HorseMesh: the Blender horse and its tack (Roblox axes, studs, ground at
	y 0, -z ahead, withers at 6.4). GENERATED by tools/caravan/horse.py
	(export); don't edit by hand, change the script and export again.

	MountArt.horse holds `Body` and `Hair`, two skinned MeshParts on one bone
	set (each bone runs from joint `from` to joint `to`, +Y along it), and the
	rigid `horse` pieces. MountArt.saddle and MountArt.harness hold the tack:
	rigid pieces that ride a bone (`at` = each piece's box centre in the
	standing pose; the game keeps it where it was relative to its bone).
	Body and Jaw carry mesh vertex colours that multiply the coat colour the
	game gives them (shading: dark muzzle and lower legs, grooves, the back).
]]

local HorseMesh = {{
	seat = {vec(tuple(SEAT))}, -- the rider's hips, on the saddle
	stirrup = {vec((TREAD_X, TREAD_Y, SEAT_Z + 0.1))}, -- the right stirrup's tread (mirror x)
	hameRing = {vec((abs(HAME_RING.x), HAME_RING.y, HAME_RING.z))}, -- a trace leaves the hames here (right side; mirror x)
	bit = {vec((abs(BIT.x), BIT.y, BIT.z))}, -- the bit ring (right side; mirror x); reins start here
	hinge = {vec(tuple(HINGE))}, -- the Jaw piece swings here (about the horse's x axis) to open the mouth
	joints = {{
{chr(10).join(joint_rows)}
	}},
	bones = {{
{chr(10).join(bone_rows)}
	}},
	horse = {{
{chr(10).join(rows["horse"])}
	}},
	saddle = {{
{chr(10).join(rows["saddle"])}
	}},
	harness = {{
{chr(10).join(rows["harness"])}
	}},
}}

return HorseMesh
'''
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(text)
    print(f"wrote {TABLE}")


# ---------------------------------------------------------------- posed previews (after the export: these move things)
if DO_RENDER:
    AX = Vector(lk.to_blender((1, 0, 0)))        # the horse's right: a turn about it by +angle lifts the nose

    def bone_parent(obj, bone):
        world = obj.matrix_world.copy()
        obj.parent = rig
        obj.parent_type = "BONE"
        obj.parent_bone = bone
        bpy.context.view_layer.update()
        obj.matrix_world = world

    for name, bone, group_name, obj in PIECES:
        bone_parent(obj, bone)
    bpy.context.view_layer.update()

    def turn(name, degrees, about=None):
        pb = rig.pose.bones[name]
        pivot = Vector(lk.to_blender(about)) if about else (rig.matrix_world @ pb.matrix).translation.copy()
        R = Matrix.Translation(pivot) @ Matrix.Rotation(math.radians(degrees), 4, AX) @ Matrix.Translation(-pivot)
        pb.matrix = rig.matrix_world.inverted() @ R @ rig.matrix_world @ pb.matrix
        bpy.context.view_layer.update()
        return R

    def rest():
        for pb in rig.pose.bones:
            pb.matrix_basis = Matrix.Identity(4)
        bpy.context.view_layer.update()

    # Rearing, with a rider.
    rider_world = rider.matrix_world.copy()
    R = turn("Hips", 46, about=(0, 4.55, 2.6))
    rider.matrix_world = R @ rider_world
    for sd in (".R", ".L"):
        turn("HindUpper" + sd, -34)
        turn("HindLower" + sd, -8)
        turn("HindCannon" + sd, 4)
    turn("FrontUpper.R", 22)
    turn("FrontLower.R", 62)
    turn("FrontCannon.R", -118)
    turn("FrontUpper.L", 8)
    turn("FrontLower.L", 48)
    turn("FrontCannon.L", -96)
    turn("Neck1", -14)
    turn("Head", -10)
    turn("Tail1", 22)
    show(("horse", "saddle"), ("rider",))
    shot("pose_rear", (-30, 7.5, 1.0), (0, 6.6, 1.0))
    shot("pose_rear_front34", (-17, 9.5, -22), (0, 6.6, 0.6))
    rider.matrix_world = rider_world
    rest()
    # Grazing.
    turn("Neck1", -64)
    turn("Neck2", -40)
    turn("Head", 62)
    turn("FrontUpper.R", 8)
    turn("FrontUpper.L", -6)
    show(("horse",))
    shot("pose_graze", (-26, 5.0, -1.6), (0, 3.8, -1.6))
    rest()
    print("rendered poses")
