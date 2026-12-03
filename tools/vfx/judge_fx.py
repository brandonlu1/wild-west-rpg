"""
The Judge fight's effect meshes, for Roblox: one glb, one MeshPart per
object (named after the object), flat-shaded, coloured by mesh vertex
colours (attribute "Col", sRGB, per face corner) like tools/vfx/boulder.py.

Tintable pieces are white and grey: the game sets Part.Color, which
multiplies, so white shows the tint and grey a darker band of it (two flat
tones, a hard edge between them: the vfx-anime-look rule).

  Wave    a shock wall: a ring 1 across its middle (radius 1), 1 tall, a
          torn crown along the top; grey below, white above. The game sizes
          it (2r, height, 2r) as it spreads. Tintable. Origin: the middle of
          its base.
  Disc    a warning disc, radius 1, 0.02 thick: a grey fill, a thin white
          ring at 0.8, a white rim. Tintable. Origin: the middle of its base.
  Crater  where he lands: broken plates of ground pushed up and out round a
          scorched middle; radius 1, the tallest plate 1 high. Sand tones.
          Origin: the middle of its base.
  Cracks  eight jagged cracks out from the middle with branches, radius 1,
          0.01 thick. Dark. Origin: the middle of its base.
  Shade   the hall's dead crowd as a rushing shade: a hunched figure in a
          wide hat and a long coat streaming back in tatters, clawed hands
          reaching ahead, two red eye slits. About 7 tall, facing -Z.
          Origin: between its feet.
  Note    a music note (a quaver), 1 tall, 0.18 thick, facing -Z. Tintable
          (white face, grey sides). Origin: the bottom of the note head.
  Gust    a crescent wind streak: a 110 degree slice of a ring of radius 1,
          1 tall at its middle, pointed at both ends; grey below, white
          above. Tintable. Origin: the ring's middle at mid height.
  Whirl   a whirlwind band: 1.25 turns spiralling up from radius 0.75 to 1,
          1 tall. Tintable. Origin: the middle of its base.

Shared.Tables.JudgeFxMesh (written by this script) has each piece's box:
its size and its middle from the origin (Roblox centres a MeshPart on its
box), so the game places and scales them exactly.

Authored in ROBLOX axes (studs, +Y up, -Z ahead), written into Blender as
(-X, Z, Y) (tools/monsters/loftkit.py), exported glTF +Y up.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/vfx/judge_fx.py -- <out.glb> [render]
"""

import math
import os
import random
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "monsters"))
import loftkit as lk  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
GLB = ARGS[0] if ARGS else os.path.join(os.getcwd(), "judge_fx.glb")
OUT = os.path.dirname(os.path.abspath(GLB))
DO_RENDER = "render" in ARGS[1:]
LUAU = os.path.join(HERE, "..", "..", "src", "ReplicatedStorage", "Shared", "Tables", "JudgeFxMesh.luau")
os.makedirs(OUT, exist_ok=True)

TONES = {
    "white": (255, 255, 255),
    "grey": (160, 160, 160),  # the darker band of a tint
    "sand": (222, 190, 140),
    "sandShade": (176, 144, 100),
    "crevice": (120, 80, 50),
    "scorch": (88, 64, 46),
    "crack": (52, 36, 28),
    "coat": (26, 22, 32),
    "coatEdge": (54, 46, 70),
    "hat": (16, 14, 20),
    "face": (40, 34, 48),
    "eye": (255, 52, 36),
}
TONE_NAMES = list(TONES)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
TB = lk.to_blender
TAU = 2 * math.pi


def R(v):
    return Vector(lk.to_roblox(v))


def rot(rx=0.0, ry=0.0, rz=0.0):
    """Roblox-space rotation, degrees, X then Y then Z (CFrame.Angles order)."""
    return (Matrix.Rotation(math.radians(rx), 4, "X") @ Matrix.Rotation(math.radians(ry), 4, "Y")
            @ Matrix.Rotation(math.radians(rz), 4, "Z"))


def at(x, y, z):
    return Matrix.Translation((x, y, z))


# ---------------------------------------------------------------- building
class Build:
    """A bmesh in Roblox axes with a per-face tone."""

    def __init__(self):
        self.bm = bmesh.new()
        self.tone = self.bm.faces.layers.int.new("tone")

    def v(self, p, M=None):
        q = Vector(p) if M is None else (M @ Vector(p))
        return self.bm.verts.new(TB(q))

    def face(self, verts, tone):
        try:
            f = self.bm.faces.new(verts)
        except ValueError:
            return None
        f[self.tone] = TONE_NAMES.index(tone)
        return f

    def finish(self, name):
        bm = self.bm
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        me = bpy.data.meshes.new(name)  # the glTF importer names the MeshPart after the mesh
        bm.to_mesh(me)
        bm.free()
        for p in me.polygons:
            p.use_smooth = False
        o = bpy.data.objects.new(name, me)
        scene.collection.objects.link(o)
        paint(o)
        return o


def paint(obj):
    me = obj.data
    tone = me.attributes["tone"]
    attr = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    cols = np.zeros((len(me.loops), 4), dtype=np.float32)
    for p in me.polygons:
        c = TONES[TONE_NAMES[tone.data[p.index].value]]
        for li in p.loop_indices:
            cols[li] = (c[0] / 255, c[1] / 255, c[2] / 255, 1.0)
    attr.data.foreach_set("color", cols.ravel())
    me.color_attributes.active_color = attr
    me.color_attributes.render_color_index = list(me.color_attributes).index(attr)
    me.attributes.remove(me.attributes["tone"])


def box(obj):
    pts = [R(v.co) for v in obj.data.vertices]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi


def tris(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def slab(b, top, thick, tone_top, tone_side, tone_bottom=None):
    """A prism under a polygon `top` (Roblox points, counter-clockwise seen
    from above), `thick` deep."""
    up = [b.v(p) for p in top]
    dn = [b.v((p[0], p[1] - thick, p[2])) for p in top]
    n = len(top)
    b.face(list(reversed(up)) if _cw(top) else up, tone_top)
    b.face(dn if _cw(top) else list(reversed(dn)), tone_bottom or tone_side)
    for k in range(n):
        b.face((up[k], up[(k + 1) % n], dn[(k + 1) % n], dn[k]), tone_side)


def _cw(poly):
    s = 0.0
    for (x0, _, z0), (x1, _, z1) in zip(poly, poly[1:] + poly[:1]):
        s += (x1 - x0) * (z1 + z0)
    return s < 0


def cylinder(b, M, r0, r1, h, n, tone, tone_top=None, tone_bottom=None):
    """Along +Y from 0 to h, radius r0 -> r1, capped, placed by M."""
    lo = [b.v((r0 * math.sin(TAU * k / n), 0, -r0 * math.cos(TAU * k / n)), M) for k in range(n)]
    hi = [b.v((r1 * math.sin(TAU * k / n), h, -r1 * math.cos(TAU * k / n)), M) for k in range(n)]
    for k in range(n):
        b.face((lo[k], lo[(k + 1) % n], hi[(k + 1) % n], hi[k]), tone)
    b.face(hi, tone_top or tone)
    b.face(list(reversed(lo)), tone_bottom or tone)


def ellipsoid(b, M, rx, ry, rz, tone, n=12, m=8):
    rings = []
    for j in range(1, m):
        phi = math.pi * j / m
        y, s = math.cos(phi), math.sin(phi)
        rings.append([b.v((rx * s * math.sin(TAU * k / n), ry * y, -rz * s * math.cos(TAU * k / n)), M) for k in range(n)])
    top, bot = b.v((0, ry, 0), M), b.v((0, -ry, 0), M)
    for k in range(n):
        b.face((top, rings[0][(k + 1) % n], rings[0][k]), tone)
        b.face((bot, rings[-1][k], rings[-1][(k + 1) % n]), tone)
    for ra, rb in zip(rings, rings[1:]):
        for k in range(n):
            b.face((ra[k], ra[(k + 1) % n], rb[(k + 1) % n], rb[k]), tone)


def spike(b, base, direction, length, radius, tone, bend=(0, 0, 0), n=6, samples=5):
    """A tapering spike (arm, claw) from `base` along `direction`."""
    d = Vector(direction).normalized()
    ref = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
    u = d.cross(ref).normalized()
    w = d.cross(u).normalized()
    rings = []
    for s in range(samples + 1):
        t = s / samples
        c = Vector(base) + d * length * t + Vector(bend) * t * t
        r = radius * (1 - t) ** 0.8 + 0.006
        rings.append([b.v(c + (u * math.cos(TAU * k / n) + w * math.sin(TAU * k / n)) * r) for k in range(n)])
    for ra, rb in zip(rings, rings[1:]):
        for k in range(n):
            b.face((ra[k], ra[(k + 1) % n], rb[(k + 1) % n], rb[k]), tone)
    b.face(list(reversed(rings[0])), tone)
    tip = b.v(Vector(base) + d * length + Vector(bend))
    for k in range(n):
        b.face((rings[-1][k], rings[-1][(k + 1) % n], tip), tone)


# ---------------------------------------------------------------- the pieces
N = 64  # round pieces: a multiple of 4, so the box is exactly +-radius


def wave():
    b = Build()
    split = 0.45
    rng = random.Random(4)
    tops = [1.0 if k % 2 == 0 else 0.7 + 0.08 * rng.random() for k in range(N)]
    rows = []
    for r in (1.0, 0.955):
        ring = []
        for k in range(N):
            a = TAU * k / N
            x, z = r * math.sin(a), -r * math.cos(a)
            ring.append([b.v((x, 0, z)), b.v((x, split, z)), b.v((x, tops[k], z))])
        rows.append(ring)
    outer, inner = rows
    for k in range(N):
        j = (k + 1) % N
        b.face((outer[k][0], outer[j][0], outer[j][1], outer[k][1]), "grey")
        b.face((outer[k][1], outer[j][1], outer[j][2], outer[k][2]), "white")
        b.face((inner[j][0], inner[k][0], inner[k][1], inner[j][1]), "grey")
        b.face((inner[j][1], inner[k][1], inner[k][2], inner[j][2]), "white")
        b.face((outer[k][2], outer[j][2], inner[j][2], inner[k][2]), "white")
    return b.finish("Wave")


def disc():
    b = Build()
    bands = [(0.0, 0.78, "grey"), (0.78, 0.83, "white"), (0.83, 0.9, "grey"), (0.9, 1.0, "white")]
    h = 0.02
    centre = b.v((0, h, 0))
    rings = {}
    for r in sorted({x for band in bands for x in band[:2]} - {0.0}):
        rings[r] = [b.v((r * math.sin(TAU * k / N), h, -r * math.cos(TAU * k / N))) for k in range(N)]
    for r0, r1, tone in bands:
        for k in range(N):
            j = (k + 1) % N
            if r0 == 0.0:
                b.face((centre, rings[r1][j], rings[r1][k]), tone)
            else:
                b.face((rings[r0][k], rings[r0][j], rings[r1][j], rings[r1][k]), tone)
    low = [b.v((math.sin(TAU * k / N), 0, -math.cos(TAU * k / N))) for k in range(N)]
    for k in range(N):
        j = (k + 1) % N
        b.face((rings[1.0][k], rings[1.0][j], low[j], low[k]), "white")
    b.face(low, "grey")
    return b.finish("Disc")


def crater():
    b = Build()
    rng = random.Random(11)
    # The scorched middle: a flat disc to the full radius (sets the box).
    t = 0.008
    top = [(math.sin(TAU * k / N), t, -math.cos(TAU * k / N)) for k in range(N)]
    slab(b, top, t, "scorch", "scorch")
    # Plates of ground broken and pushed up and out: the inner edge low, the outer high.
    plates = 22
    tallest = rng.randrange(plates)
    for i in range(plates):
        a0 = TAU * (i + 0.06 + 0.05 * rng.random()) / plates
        a1 = TAU * (i + 0.94 - 0.05 * rng.random()) / plates
        ri = 0.5 + 0.12 * rng.random()
        ro = 0.9 + 0.07 * rng.random()
        h = 1.0 if i == tallest else 0.45 + 0.45 * rng.random()
        th = 0.07
        def p(r, a, y):
            return (r * math.sin(a), y, -r * math.cos(a))
        corners = [p(ri, a0, t), p(ri, a1, t), p(ro, a1, h - th), p(ro, a0, h - th),
                   p(ri, a0, t + th), p(ri, a1, t + th), p(ro, a1, h), p(ro, a0, h)]
        v = [b.v(c) for c in corners]
        b.face((v[4], v[7], v[6], v[5]), "sand")         # the top, tilted up and out
        b.face((v[0], v[1], v[2], v[3]), "crevice")      # under it
        b.face((v[3], v[2], v[6], v[7]), "sandShade")    # the broken outer edge
        b.face((v[1], v[0], v[4], v[5]), "crevice")      # the inner edge
        b.face((v[0], v[3], v[7], v[4]), "sandShade")
        b.face((v[2], v[1], v[5], v[6]), "sandShade")
    # Rubble in the middle.
    for i in range(9):
        a = rng.random() * TAU
        r = 0.18 + 0.28 * rng.random()
        s = 0.06 + 0.06 * rng.random()
        hgt = 0.08 + 0.2 * rng.random()
        cx, cz = r * math.sin(a), -r * math.cos(a)
        tw = rng.random() * TAU
        poly = [(cx + s * math.sin(tw + TAU * k / 5) * (0.7 + 0.5 * rng.random()), t + hgt,
                 cz - s * math.cos(tw + TAU * k / 5) * (0.7 + 0.5 * rng.random())) for k in range(5)]
        slab(b, poly, hgt, "sand", "sandShade")
    return b.finish("Crater")


def cracks():
    b = Build()
    rng = random.Random(23)
    th = 0.01

    def crack(a, r0, r1, w0, steps, wobble):
        """A jagged tapering crack from radius r0 to r1 along angle a; the tip exactly on it."""
        pts = []
        for s in range(steps + 1):
            u = s / steps
            r = r0 + (r1 - r0) * u
            off = 0.0 if s in (0, steps) else (rng.random() - 0.5) * 2 * wobble * (1 - u * 0.6)
            pts.append((r, a + off / max(r, 0.1)))
        left, right = [], []
        for s, (r, aa) in enumerate(pts):
            w = w0 * (1 - s / steps) ** 0.8
            c = Vector((r * math.sin(aa), th, -r * math.cos(aa)))
            if s < steps:
                r2, a2 = pts[s + 1]
                nxt = Vector((r2 * math.sin(a2), th, -r2 * math.cos(a2)))
            else:
                r2, a2 = pts[s - 1]
                nxt = c + (c - Vector((r2 * math.sin(a2), th, -r2 * math.cos(a2))))
            d = (nxt - c).normalized()
            side = Vector((-d.z, 0, d.x))
            left.append(c + side * w / 2)
            right.append(c - side * w / 2)
        for s in range(steps):
            quad = [tuple(right[s]), tuple(right[s + 1]), tuple(left[s + 1]), tuple(left[s])]
            slab(b, quad, th, "crack", "crack")
        return pts

    for k in range(8):
        a = TAU * k / 8 + (0.0 if k % 2 == 0 else (rng.random() - 0.5) * 0.3)
        main = crack(a, 0.1, 1.0, 0.05, 9, 0.06)
        for _ in range(2):
            s = rng.randrange(3, 7)
            r, aa = main[s]
            out = aa + (0.35 + 0.3 * rng.random()) * rng.choice((-1, 1))
            length = 0.18 + 0.2 * rng.random()
            end = min(0.93, r + length)
            crack(out, r, end, 0.03, 4, 0.03)
    return b.finish("Cracks")


def shade():
    b = Build()
    n = 20
    # The coat: shoulders to a torn hem, leaning into the rush; the back of
    # the hem streams out behind in tatters.
    rows = [(5.0, 1.0, 0.62, -0.55), (4.6, 1.05, 0.7, -0.45), (3.8, 0.82, 0.66, -0.15), (3.0, 0.95, 0.8, 0.15),
            (2.2, 1.15, 0.95, 0.45), (1.5, 1.35, 1.1, 0.75)]
    rings = []
    for y, rx, rz, cz in rows:
        rings.append([b.v((rx * math.sin(TAU * k / n), y, cz - rz * math.cos(TAU * k / n))) for k in range(n)])
    hem = []
    for k in range(n):
        a = TAU * k / n
        back = max(0.0, math.cos(a - math.pi))  # 1 straight behind
        long = 1.0 if k % 2 == 0 else 0.55
        y = 0.75 - 0.5 * long + 0.9 * back * long
        z = 1.05 - 1.4 * math.cos(a) + 2.4 * back * long
        hem.append(b.v((1.55 * math.sin(a) * (1 + 0.2 * back), max(0.0, y), z)))
    rings.append(hem)
    for i, (ra, rb) in enumerate(zip(rings, rings[1:])):
        for k in range(n):
            j = (k + 1) % n
            b.face((ra[k], ra[j], rb[j], rb[k]), "coatEdge" if i == len(rings) - 2 and k % 2 == 0 else "coat")
    b.face(list(reversed(rings[0])), "coat")
    # The head and the wide hat, tipped forward.
    head = at(0, 5.6, -0.8)
    ellipsoid(b, head, 0.55, 0.62, 0.55, "face")
    hat = at(0, 6.05, -0.85) @ rot(-12, 0, 0)
    cylinder(b, hat, 1.5, 1.45, 0.1, 24, "hat")
    cylinder(b, hat @ at(0, 0.1, 0), 0.66, 0.62, 0.5, 16, "hat")
    # Two red slits under the brim, slanted down toward the middle.
    for s in (1, -1):
        M = at(s * 0.23, 5.68, -1.33) @ rot(0, 0, s * 16)
        top = [(-0.15, 0.04, 0), (0.15, 0.04, 0), (0.15, 0.04, -0.05), (-0.15, 0.04, -0.05)]
        v = [b.v(p, M) for p in top] + [b.v((p[0], -0.04, p[2]), M) for p in top]
        for f in ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)):
            b.face([v[i] for i in f], "eye")
    # Arms reaching ahead, claws out.
    for s in (1, -1):
        shoulder = Vector((s * 0.9, 4.75, -0.5))
        reach = Vector((s * 0.3, -0.3, -1.0)).normalized()
        spike(b, shoulder, reach, 2.7, 0.3, "coat", bend=(0, -0.2, 0), n=8)
        hand = shoulder + reach * 2.55 + Vector((0, -0.2, 0))
        for c in (-1, 0, 1):
            spike(b, hand, (reach + Vector((s * 0.25 + c * 0.25, -0.15 * abs(c), 0))).normalized(), 0.7, 0.08, "face",
                  bend=(0, -0.12, 0), n=5, samples=3)
    return b.finish("Shade")


def note():
    b = Build()
    th = 0.18

    def prism(poly2d):
        """An outline in the XY plane (x, y), extruded along Z, white faces, grey sides."""
        front = [b.v((x, y, -th / 2)) for x, y in poly2d]
        back = [b.v((x, y, th / 2)) for x, y in poly2d]
        n = len(poly2d)
        b.face(front, "white")
        b.face(list(reversed(back)), "white")
        for k in range(n):
            j = (k + 1) % n
            b.face((front[j], front[k], back[k], back[j]), "grey")

    # the head: a tilted oval
    head = []
    for k in range(20):
        a = TAU * k / 20
        x, y = 0.27 * math.cos(a), 0.19 * math.sin(a)
        c, s = math.cos(math.radians(25)), math.sin(math.radians(25))
        head.append((x * c - y * s - 0.12, x * s + y * c + 0.19))
    prism(list(reversed(head)) if False else head)
    prism([(0.08, 0.24), (0.15, 0.24), (0.15, 1.0), (0.08, 1.0)])  # the stem
    # the flag: a curved tapering tail off the top of the stem
    outer, inner = [], []
    for k in range(9):
        u = k / 8
        outer.append((0.15 + 0.32 * u, 1.0 - 0.48 * u * u - 0.08 * u))
        inner.append((0.15 + 0.26 * u, 0.82 - 0.4 * u * u - 0.02 * u))
    for k in range(8):
        prism([inner[k], inner[k + 1], outer[k + 1], outer[k]])
    return b.finish("Note")


def _ribbon(b, path, th):
    """A thin standing band along `path` [(x, z, y, half), ...] (its middle
    line and half height), `th` thick: grey below the middle, white above,
    both sides, so it reads from anywhere."""
    def ring(r_in):
        rows = []
        for x, z, y, half, (nx, nz) in path:
            px, pz = x - nx * r_in, z - nz * r_in
            rows.append([b.v((px, y - half, pz)), b.v((px, y, pz)), b.v((px, y + half, pz))])
        return rows
    out, inn = ring(0.0), ring(th)
    for k in range(len(path) - 1):
        j = k + 1
        b.face((out[k][0], out[j][0], out[j][1], out[k][1]), "grey")
        b.face((out[k][1], out[j][1], out[j][2], out[k][2]), "white")
        b.face((inn[j][0], inn[k][0], inn[k][1], inn[j][1]), "grey")
        b.face((inn[j][1], inn[k][1], inn[k][2], inn[j][2]), "white")
        b.face((out[k][2], out[j][2], inn[j][2], inn[k][2]), "white")
        b.face((inn[k][0], inn[j][0], out[j][0], out[k][0]), "grey")


def gust():
    """A gust of wind (2026-12-03): a crescent streak, a 110 degree slice of
    a ring of radius 1, 1 tall at its middle and drawn to a point at both
    ends, the leading end (+angle) the sharper. Tintable. Origin: the ring's
    middle, at the streak's mid height; it spins about Y."""
    b = Build()
    n, span = 28, math.radians(110)
    path = []
    for k in range(n + 1):
        u = k / n
        a = -span / 2 + span * u
        half = max(0.004, 0.5 * math.sin(math.pi * u ** 0.75) ** 0.9)
        path.append((math.sin(a), -math.cos(a), 0.0, half, (math.sin(a), -math.cos(a))))
    _ribbon(b, path, 0.02)
    return b.finish("Gust")


def whirl():
    """A whirlwind band (2026-12-03): one and a quarter turns of a ribbon
    spiralling up from radius 0.75 at the base to 1 at the top, 1 tall, thin
    at both ends. Tintable. Origin: the middle of its base; it spins about Y."""
    b = Build()
    n, turns = 72, 1.25
    path = []
    for k in range(n + 1):
        u = k / n
        a = TAU * turns * u
        r = 0.75 + 0.25 * u
        half = max(0.004, 0.075 * math.sin(math.pi * u) ** 0.6)
        y = min(max(u, half), 1 - half)
        path.append((r * math.sin(a), -r * math.cos(a), y, half, (math.sin(a), -math.cos(a))))
    _ribbon(b, path, 0.015)
    return b.finish("Whirl")


PIECES = [wave(), disc(), crater(), cracks(), shade(), note(), gust(), whirl()]

# ---------------------------------------------------------------- the box table and the glb
rows = []
for o in PIECES:
    lo, hi = box(o)
    size, mid = hi - lo, (hi + lo) / 2
    rows.append((o.data.name, size, mid, tris(o)))
    print(f"{o.data.name}: size {tuple(round(c, 4) for c in size)} middle {tuple(round(c, 4) for c in mid)} {tris(o)} tris")

f3 = lambda v: ", ".join(f"{c:.4f}" for c in v)
lines = [
    "--!strict",
    "--[[",
    "\tJudgeFxMesh: the Judge fight's effect meshes (VfxArt.MODELS.judgeFx, loaded",
    "\tinto ReplicatedStorage.Art.judgeFx). GENERATED by tools/vfx/judge_fx.py: do",
    "\tnot edit by hand.",
    "",
    "\tsize    the mesh's box at the size it was made (studs)",
    "\tmiddle  that box's middle from the piece's origin (Roblox centres a",
    "\t        MeshPart on its box): place a piece at `origin * CFrame.new(middle * k)`",
    "\t        with Size = size * k (k a Vector3 for a stretch)",
    "]]",
    "",
    "export type Box = { size: Vector3, middle: Vector3 }",
    "",
    "local JudgeFxMesh: { [string]: Box } = {",
]
for name, size, mid, n in rows:
    lines.append(f"\t{name} = {{ size = Vector3.new({f3(size)}), middle = Vector3.new({f3(mid)}) }}, -- {n} tris")
lines += ["}", "", "return JudgeFxMesh", ""]
with open(LUAU, "w", encoding="utf-8", newline="\n") as fh:
    fh.write("\n".join(lines))
print("wrote", os.path.abspath(LUAU))

lk.export_glb(GLB, PIECES)


# ---------------------------------------------------------------- review renders
def linearise(o):
    attr = o.data.color_attributes.get("Col")
    arr = np.zeros(len(attr.data) * 4, dtype=np.float32)
    attr.data.foreach_get("color", arr)
    c = arr.reshape(-1, 4)
    rgb = c[:, :3]
    c[:, :3] = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
    attr.data.foreach_set("color", arr)


def tint(o, colour):
    """Renders only: multiply the vertex colours like Part.Color does."""
    attr = o.data.color_attributes.get("Col")
    arr = np.zeros(len(attr.data) * 4, dtype=np.float32)
    attr.data.foreach_get("color", arr)
    c = arr.reshape(-1, 4)
    c[:, 0] *= colour[0] / 255
    c[:, 1] *= colour[1] / 255
    c[:, 2] *= colour[2] / 255
    attr.data.foreach_set("color", arr)


if DO_RENDER:
    wave_o, disc_o, crater_o, cracks_o, shade_o, note_o, gust_o, whirl_o = PIECES
    tint(wave_o, (255, 120, 60))
    tint(disc_o, (255, 72, 48))
    tint(note_o, (255, 120, 60))
    tint(gust_o, (236, 232, 220))
    tint(whirl_o, (236, 232, 220))
    for o in PIECES:
        linearise(o)
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x, scene.render.resolution_y = 1600, 900
    scene.view_settings.view_transform = "Standard"
    scene.display.render_aa = "8"
    sh = scene.display.shading
    sh.light, sh.color_type = "STUDIO", "VERTEX"
    sh.show_shadows = True
    sh.shadow_intensity = 0.3
    world = bpy.data.worlds.new("Sand")
    world.color = (0.55, 0.45, 0.32)
    scene.world = world
    gb = bmesh.new()
    bmesh.ops.create_grid(gb, x_segments=1, y_segments=1, size=80)
    gm = bpy.data.meshes.new("Ground")
    gb.to_mesh(gm)
    gb.free()
    g = bpy.data.objects.new("Ground", gm)
    scene.collection.objects.link(g)
    ga = gm.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    for d in ga.data:
        d.color = (0.62, 0.48, 0.3, 1)

    def place(o, where, scale):
        o.location = TB(where)
        o.scale = (scale[0], scale[2], scale[1])  # Roblox (x, y, z) scale -> Blender (x, z, y) axes

    place(crater_o, (-14, 0, 0), (9, 2.2, 9))
    place(cracks_o, (-14, 0.02, 0), (16, 1, 16))
    place(wave_o, (8, 0, 2), (10, 2.4, 10))
    place(disc_o, (8, 0.01, 2), (6, 1, 6))
    place(shade_o, (-2, 0, -8), (1, 1, 1))
    place(note_o, (3, 3, -10), (2.5, 2.5, 2.5))
    place(gust_o, (-6, 2, -14), (5, 1.6, 5))
    place(whirl_o, (18, 0, -6), (4, 9, 4))
    scene.camera = lk.camera("Cam", (-2, 26, -40), (-2, 1, 0), lens=30)
    scene.render.filepath = os.path.join(OUT, "judge_fx_all.png")
    bpy.ops.render.render(write_still=True)
    print("rendered", scene.render.filepath)
    for o in (crater_o, cracks_o, wave_o, disc_o):
        o.hide_render = True
    place(shade_o, (0, 0, 0), (1, 1, 1))
    place(note_o, (2.6, 3.2, -1), (1.5, 1.5, 1.5))
    scene.camera = lk.camera("CamShade", (-7, 5, -9), (0, 3.4, 0), lens=40)
    scene.render.filepath = os.path.join(OUT, "judge_fx_shade.png")
    scene.render.resolution_x, scene.render.resolution_y = 900, 900
    bpy.ops.render.render(write_still=True)
    print("rendered", scene.render.filepath)
