"""
Swing wind: the 3D pieces a swing throws (user, 2026-12-05: build the swing
wind "like the battleground shells one or the frosted crescent", then "maybe
you use blender to build the effects?" after plain Roblox Trails looked
nothing like them). One glb for a Model asset, like the Judge's effects; the
game (Client TestKitController.SwingWind) colours, places and moves them.

  Ribbon1  Airflow Ribbons (user, 2026-12-06: "lets implement airflow ribbons
  Ribbon2  for the knife and roll"): long, thin, hard-edged white strokes that
  Ribbon3  wrap round an axis (their +Y) on the circle of radius 1, pointed head
           at -Z, trailing round towards +X, tapered at both ends and broken by
           a gap or two like a brush stroke that ran dry; each rises or falls a
           little as it goes, so a few laid together read as a spiral of air.
           The game lays them round the swing (its plane) or round a body (a
           spin, a roll) and turns them on the way the move went, fast, then
           slowing.
  Band1    wind bands: the roll's 3D wind (user, 2026-12-06: "i want the roll to
  Band2    have the wind around the player in like a 3D manner, look at how
  Band3    wind burst work in genshin"; the first, plain bands "looks not
           good"). Wide sheets wrapped round an axis (their +Y) on the circle
           of radius 1, from -Z round towards +X, spiralling a little,
           flaring as they trail and cupped like a vortex blade. Their look
           is a drawn texture (tools/vfx/wind_band_texture.py: a bright edge
           over a dark line, a body fading to clear, streaks, a torn tail),
           wrapped with u along the band (0 head, 1 tail) and v across it
           (the image's top row on the band's upper, leading edge). Thin
           closed shells, so both faces carry it.
  Wake     a roll's wake: five straight speed lines of uneven length lying flat
           (normal +Y), running from the origin back along +Z to z = 1.
  Mist     a flat SPIRAL of 18 streaks, radius 1 (normal +Y): air dragged
           round by a spin.
  Rays     26 STRAIGHT streaks running out from the middle along the ground,
           radius 1 (normal +Y): air squeezed out by a plunge.
  Crown    a landing's dust crown: 11 broad, overlapping dust tongues in a ring
           leaning out like a splash, lumpy notched edges, radius 1, about
           0.6 tall; light on top, darker beneath (tint it sand).
  Cone     a thrust's air: 8 straight streaks from the origin out along -Z to
           radius 0.42 at z = -1, with two torn rings round them.

Wind rules (Shared.Tables.SwingWind): air goes the way the thing that pushed
it went, and nothing turns unless the move turns. So the twisted piece
(Mist) and the Ribbons laid round a body are only for moves that turn (a
spin, a roll); straight ones (Rays, Cone, Wake, and Ribbons laid in the
swing's plane) for everything else.

Every piece is white (the game tints it), double-sided with a little
thickness. The Ribbons are two bands crossed along the line, one
flat and one upright, so they still read as lines when the swing's plane is
seen edge-on (a flat slash at camera height). Authored in ROBLOX axes (studs, +Y up, -Z
ahead), written into Blender through loftkit.to_blender, exported glTF +Y up.

Shared.Tables.SwingWindMesh (written by this script) holds each piece's box
(size and middle from its origin), so the game places and scales them exactly.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/vfx/swing_wind.py -- <out.glb> [render]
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
sys.path.insert(0, os.path.join(HERE, "..", "monsters"))
import loftkit as lk  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
GLB = ARGS[0] if ARGS else os.path.join(os.getcwd(), "swing_wind.glb")
OUT = os.path.dirname(os.path.abspath(GLB))
DO_RENDER = "render" in ARGS[1:]
LUAU = os.path.join(HERE, "..", "..", "src", "ReplicatedStorage", "Shared", "Tables", "SwingWindMesh.luau")
os.makedirs(OUT, exist_ok=True)

TAU = 2 * math.pi
SHEET = 0.012  # half thickness of a thin sheet (studs at size 1)
STEPS = 64  # samples along a stroke
UPRIGHT = 0.5  # a stroke's upright band, as a share of its flat width: any wider and it reads as a tube

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
TB = lk.to_blender


# ---------------------------------------------------------------- building
class Build:
    """A bmesh in Roblox axes. Every face is white unless given a shade (grey
    level 0..1), which a tint then multiplies like Part.Color does."""

    def __init__(self):
        self.bm = bmesh.new()
        self.shade = self.bm.faces.layers.float.new("shade")
        self.uv = self.bm.loops.layers.uv.new("UVMap")

    def v(self, p):
        return self.bm.verts.new(TB(Vector(p)))

    def quad(self, a, b, c, d, shade=1.0, uvs=None):
        """A face; `uvs` gives each corner's texture coordinate (Blender's
        UV space: v up)."""
        try:
            f = self.bm.faces.new((a, b, c, d))
        except ValueError:
            return
        f[self.shade] = shade
        if uvs:
            for loop, uv in zip(f.loops, uvs):
                loop[self.uv].uv = uv

    def finish(self, name):
        bm = self.bm
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-7)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        me = bpy.data.meshes.new(name)  # the glTF importer names the MeshPart after the mesh
        bm.to_mesh(me)
        bm.free()
        for p in me.polygons:
            p.use_smooth = False
        shade = me.attributes["shade"]
        cols = np.ones((len(me.loops), 4), dtype=np.float32)
        for poly in me.polygons:
            g = shade.data[poly.index].value
            for li in poly.loop_indices:
                cols[li, :3] = g
        me.attributes.remove(shade)
        attr = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        attr.data.foreach_set("color", cols.ravel())
        me.color_attributes.active_color = attr
        o = bpy.data.objects.new(name, me)
        scene.collection.objects.link(o)
        return o


def strip(b, left, right, normals, half, top=1.0, bottom=1.0, edge=None):
    """A thin closed band between two rails of points (Roblox axes), `half`
    thick either side along `normals`: top, bottom and both edges, shaded
    `top`, `bottom` and `edge` (default: top)."""
    edge = top if edge is None else edge
    top_l = [b.v(p + n * half) for p, n in zip(left, normals)]
    top_r = [b.v(p + n * half) for p, n in zip(right, normals)]
    bot_l = [b.v(p - n * half) for p, n in zip(left, normals)]
    bot_r = [b.v(p - n * half) for p, n in zip(right, normals)]
    for k in range(len(left) - 1):
        j = k + 1
        b.quad(top_l[k], top_r[k], top_r[j], top_l[j], top)
        b.quad(bot_l[j], bot_r[j], bot_r[k], bot_l[k], bottom)
        b.quad(top_l[j], bot_l[j], bot_l[k], top_l[k], edge)
        b.quad(top_r[k], bot_r[k], bot_r[j], top_r[j], edge)
    b.quad(top_l[0], bot_l[0], bot_r[0], top_r[0], edge)
    b.quad(top_r[-1], bot_r[-1], bot_l[-1], top_l[-1], edge)


def smooth(t):
    t = min(max(t, 0.0), 1.0)
    return t * t * (3 - 2 * t)


def arc_point(a, r):
    """On the crescent's circle: angle a from the head (-Z) round towards +X."""
    return Vector((math.sin(a) * r, 0.0, -math.cos(a) * r))


def brush(name, span, width, head, tail, curl):
    """A clean tapered wind stroke round the circle of radius 1 in the XZ
    plane: a pointed head at -Z swelling to `width` (share of the radius) over
    `head` of the stroke, then thinning to a fine tail `span` round towards
    +X; the line drifts out (`curl` > 0) or in as it goes. Two bands cross
    along it, one flat and one upright, so it reads as a line from any side."""
    b = Build()
    up = Vector((0, 1, 0))
    flat_l, flat_r, flat_n, up_l, up_r, up_n = [], [], [], [], [], []
    for k in range(STEPS + 1):
        u = k / STEPS
        a = span * u
        out = arc_point(a, 1.0)
        centre = out * (1 + curl * u * u)
        w = max(width * smooth(u / head) * (1 - u) ** tail, 0.002)
        flat_l.append(centre + out * w / 2)
        flat_r.append(centre - out * w / 2)
        flat_n.append(up)
        up_l.append(centre + up * w * UPRIGHT / 2)
        up_r.append(centre - up * w * UPRIGHT / 2)
        up_n.append(out)
    strip(b, flat_l, flat_r, flat_n, SHEET)
    strip(b, up_l, up_r, up_n, SHEET)
    return b.finish(name)


GAP_TAPER = 0.05  # share of a ribbon's length its ends taper over at a gap


def ribbon(name, span, width, head, tail, curl, rise, gaps):
    """An airflow ribbon: like brush() but rising `rise` (studs at size 1)
    along its length, so it spirals, and broken at each (start, end) in
    `gaps` (shares of its length), every piece pointed at both ends."""
    b = Build()
    up = Vector((0, 1, 0))
    cuts = [0.0] + [x for g in gaps for x in g] + [1.0]
    for s0, s1 in zip(cuts[0::2], cuts[1::2]):
        n = max(8, int(STEPS * (s1 - s0) * 2))
        flat_l, flat_r, flat_n, up_l, up_r, up_n = [], [], [], [], [], []
        for k in range(n + 1):
            u = s0 + (s1 - s0) * k / n
            out = arc_point(span * u, 1.0)
            centre = out * (1 + curl * u * u) + up * (rise * u)
            w = width * smooth(u / head) ** 0.6 * max(1 - u, 0) ** tail
            if s0 > 0:
                w *= smooth((u - s0) / GAP_TAPER)
            if s1 < 1:
                w *= smooth((s1 - u) / GAP_TAPER)
            w = max(w, 0.002)
            flat_l.append(centre + out * w / 2)
            flat_r.append(centre - out * w / 2)
            flat_n.append(up)
            up_l.append(centre + up * w * UPRIGHT / 2)
            up_r.append(centre - up * w * UPRIGHT / 2)
            up_n.append(out)
        strip(b, flat_l, flat_r, flat_n, SHEET)
        strip(b, up_l, up_r, up_n, SHEET)
    return b.finish(name)


def ribbons():
    return [
        ribbon("Ribbon1", math.radians(300), 0.05, 0.08, 1.0, 0.0, 0.25, [(0.42, 0.48)]),  # a long rising spiral, one break
        ribbon("Ribbon2", math.radians(220), 0.035, 0.1, 1.3, -0.08, -0.15, [(0.3, 0.34), (0.62, 0.7)]),  # thin, falling, twice broken
        ribbon("Ribbon3", math.radians(160), 0.065, 0.12, 0.9, 0.1, 0.1, []),  # a short fat whip flaring out
    ]


BAND_ROWS = 4  # rows of quads across a band


def band(name, span, width, rise, flare, cup):
    """A wind band round +Y: its middle runs round the circle of radius 1
    from -Z towards +X over `span`, rising `rise`, its radius growing by
    `flare` towards the tail; `width` (along Y) narrows a little towards the
    tail; the lower edge sits `cup` further in. A thin closed shell with the
    texture's u along it and v across it on both faces."""
    b = Build()
    up = Vector((0, 1, 0))
    n = STEPS
    outer, inner = [], []  # [k][j] verts of the two faces
    for k in range(n + 1):
        u = k / n
        out = arc_point(span * u, 1.0)
        r = 1 + flare * u
        y = rise * u
        w = width * (1 - 0.45 * u)
        row_o, row_i = [], []
        for j in range(BAND_ROWS + 1):
            t = j / BAND_ROWS  # 0 the upper (leading) edge, 1 the lower
            p = out * r * (1 - cup * t) + up * (y + w / 2 - w * t)
            row_o.append(b.v(p + out * SHEET))
            row_i.append(b.v(p - out * SHEET))
        outer.append(row_o)
        inner.append(row_i)
    for k in range(n):
        u0, u1 = k / n, (k + 1) / n
        for j in range(BAND_ROWS):
            v0, v1 = 1 - j / BAND_ROWS, 1 - (j + 1) / BAND_ROWS  # Blender UVs: the top row of the image is v = 1
            b.quad(outer[k][j], outer[k + 1][j], outer[k + 1][j + 1], outer[k][j + 1], uvs=((u0, v0), (u1, v0), (u1, v1), (u0, v1)))
            b.quad(inner[k][j + 1], inner[k + 1][j + 1], inner[k + 1][j], inner[k][j], uvs=((u0, v1), (u1, v1), (u1, v0), (u0, v0)))
        # The two long edges close the shell.
        b.quad(inner[k][0], inner[k + 1][0], outer[k + 1][0], outer[k][0], uvs=((u0, 1), (u1, 1), (u1, 1), (u0, 1)))
        last = BAND_ROWS
        b.quad(outer[k][last], outer[k + 1][last], inner[k + 1][last], inner[k][last], uvs=((u0, 0), (u1, 0), (u1, 0), (u0, 0)))
    for k in (0, n):  # and the two ends
        for j in range(BAND_ROWS):
            b.quad(outer[k][j], outer[k][j + 1], inner[k][j + 1], inner[k][j], uvs=((k / n, 1),) * 4)
    return b.finish(name)


# TODO: the game still runs asset v7 (plain Band1..3 + Band1..3Edge); upload this textured build only
# together with RollWind spawning textured bands, once the user picks a style (artifact 5xhhyMeHi7qtW1S8y4tjzU).
def bands():
    return [
        band("Band1", math.radians(240), 0.95, 0.35, 0.08, 0.12),  # broad, rising (the gust texture)
        band("Band2", math.radians(190), 0.70, -0.25, -0.05, 0.18),  # shorter, falling, deeper cup (streak)
        band("Band3", math.radians(300), 0.50, 0.15, 0.12, 0.08),  # long and thinner, flaring out (streak)
    ]


def wake():
    """Straight speed lines flat on the ground, running back along +Z."""
    rng = random.Random(83)
    b = Build()
    up = Vector((0, 1, 0))
    for i in range(5):
        x = -0.32 + 0.16 * i + rng.uniform(-0.04, 0.04)
        z0 = rng.uniform(0.0, 0.15)
        z1 = rng.uniform(0.6, 1.0)
        width = rng.uniform(0.025, 0.05)
        left, right, normals = [], [], []
        for k in range(STEPS // 2 + 1):
            u = k / (STEPS // 2)
            z = z0 + (z1 - z0) * u
            w = max(width * math.sin(math.pi * u) ** 0.6, 0.002)
            left.append(Vector((x - w / 2, 0.0, z)))
            right.append(Vector((x + w / 2, 0.0, z)))
            normals.append(up)
        strip(b, left, right, normals, SHEET)
    return b.finish("Wake")


def mist():
    rng = random.Random(17)
    b = Build()
    count = 18
    up = Vector((0, 1, 0))
    for i in range(count):
        a0 = i / count * TAU + rng.uniform(-0.1, 0.1)
        sweep = rng.uniform(math.radians(45), math.radians(95))
        r0, r1 = rng.uniform(0.3, 0.6), rng.uniform(0.85, 1.0)
        width = rng.uniform(0.01, 0.035)
        n = 24
        left, right, normals = [], [], []
        for k in range(n + 1):
            u = k / n
            r = r0 + (r1 - r0) * u
            a = a0 + sweep * u
            p = arc_point(a, r) + Vector((0, 0.01, 0))
            radial = arc_point(a, 1.0)
            w = width * math.sin(math.pi * u) ** 0.7
            left.append(p + radial * w / 2)
            right.append(p - radial * w / 2)
            normals.append(up)
        strip(b, left, right, normals, SHEET)
    return b.finish("Mist")


def cone():
    rng = random.Random(23)
    b = Build()
    count = 8
    for i in range(count):
        a0 = i / count * TAU + rng.uniform(-0.15, 0.15)
        twist = math.radians(rng.uniform(-3, 3))  # straight: a thrust does not twist the air
        width = rng.uniform(0.02, 0.045)
        n = 20
        pts, normals = [], []
        for k in range(n + 1):
            u = k / n
            r = 0.06 + 0.36 * u ** 0.8
            a = a0 + twist * u
            pts.append(Vector((math.cos(a) * r, math.sin(a) * r, -u)))
            normals.append(Vector((math.cos(a), math.sin(a), 0)))
        left, right = [], []
        for k in range(n + 1):
            u = k / n
            ahead = pts[min(k + 1, n)] - pts[max(k - 1, 0)]
            side = ahead.cross(normals[k]).normalized()
            w = width * math.sin(math.pi * min(1.0, u * 1.3)) ** 0.6 * (1 - u) ** 0.3 + 0.004
            left.append(pts[k] + side * w / 2)
            right.append(pts[k] - side * w / 2)
        strip(b, left, right, normals, SHEET)
    # Two torn rings round the streaks, across the punch.
    for z, r in ((-0.35, 0.24), (-0.75, 0.36)):
        start = rng.uniform(0, TAU)
        for k in range(3):
            torn_ring(b, z, r, start + k * TAU / 3, math.radians(rng.uniform(80, 105)), 0.05)
    return b.finish("Cone")


def torn_ring(b, z, r, a0, span, width, n=20):
    """One piece of a ring across -Z at depth z: a band tapering to points."""
    normal = Vector((0, 0, 1))
    left, right, normals = [], [], []
    for k in range(n + 1):
        u = k / n
        a = a0 + span * u
        w = width * math.sin(math.pi * u) ** 0.6 + 0.002
        out = Vector((math.cos(a), math.sin(a), 0))
        left.append(out * r + Vector((0, 0, z)))
        right.append(out * (r - w) + Vector((0, 0, z)))
        normals.append(normal)
    strip(b, left, right, normals, SHEET)


def rays():
    rng = random.Random(83)
    b = Build()
    count = 26
    up = Vector((0, 1, 0))
    for i in range(count):
        a = i / count * TAU + rng.uniform(-0.08, 0.08)
        r0, r1 = rng.uniform(0.12, 0.4), rng.uniform(0.7, 1.0)
        width = rng.uniform(0.012, 0.04)
        across = Vector((math.cos(a), 0, math.sin(a)))  # along the circle at angle a
        n = 16
        left, right, normals = [], [], []
        for k in range(n + 1):
            u = k / n
            p = arc_point(a, r0 + (r1 - r0) * u) + Vector((0, 0.01, 0))
            w = width * math.sin(math.pi * u) ** 0.7
            left.append(p + across * w / 2)
            right.append(p - across * w / 2)
            normals.append(up)
        strip(b, left, right, normals, SHEET)
    return b.finish("Rays")


def petal(b, rng, a_mid, half, r0, r1, h, nu=8, nv=8):
    """One broad dust tongue: a curved sheet rising from radius r0 on the
    ground out to r1 and up to h, leaning out like a splash and curling over;
    `half` radians either side of a_mid at its base, a little narrower out;
    its far edge lumpy and notched (3 to 4 lumps). Two-sided: light on top,
    darker beneath."""
    up = Vector((0, 1, 0))
    lumps = rng.choice((3, 4))
    phase = rng.uniform(0, math.pi)
    reach = [0.72 + 0.28 * abs(math.cos(math.pi * (j / nv - 0.5) * lumps + phase)) for j in range(nv + 1)]

    def point(u, j):
        v = j / nv * 2 - 1
        uu = u * reach[j] * (1 - 0.25 * abs(v) ** 2)  # the sides fall short: a rounded tongue
        a = a_mid + v * half * (1 - 0.25 * uu)
        y = h * (1 - (1 - uu) ** 2) - 0.2 * h * uu ** 4  # rises, then curls over
        return arc_point(a, r0 + (r1 - r0) * uu) + up * y

    grid = [[point(i / nu, j) for j in range(nv + 1)] for i in range(nu + 1)]
    normals = []
    for i in range(nu + 1):
        row = []
        for j in range(nv + 1):
            du = grid[min(i + 1, nu)][j] - grid[max(i - 1, 0)][j]
            dv = grid[i][min(j + 1, nv)] - grid[i][max(j - 1, 0)]
            n = du.cross(dv)
            n = n.normalized() if n.length > 1e-9 else up
            row.append(n if n.y >= 0 else -n)
        normals.append(row)
    half_t = SHEET * 1.5
    top = [[b.v(grid[i][j] + normals[i][j] * half_t) for j in range(nv + 1)] for i in range(nu + 1)]
    bot = [[b.v(grid[i][j] - normals[i][j] * half_t) for j in range(nv + 1)] for i in range(nu + 1)]
    for i in range(nu):
        for j in range(nv):
            b.quad(top[i][j], top[i][j + 1], top[i + 1][j + 1], top[i + 1][j], 1.0)
            b.quad(bot[i + 1][j], bot[i + 1][j + 1], bot[i][j + 1], bot[i][j], 0.6)


def crown():
    """A landing's dust crown (after CGHOW's stylized dust impact): 11 broad,
    overlapping dust tongues in a ring, rising from radius about 0.4 on the
    ground out to about 1 and up to 0.6, leaning out like a splash and curling
    over, their far edges lumpy and notched. Light on top, darker beneath.
    Origin: the middle, on the ground."""
    rng = random.Random(97)
    b = Build()
    count = 11
    for i in range(count):
        a_mid = i / count * TAU + rng.uniform(-0.1, 0.1)
        half = TAU / count / 2 * rng.uniform(1.15, 1.4)  # wider than its share: neighbours overlap
        petal(b, rng, a_mid, half, rng.uniform(0.32, 0.45), rng.uniform(0.85, 1.05), rng.uniform(0.32, 0.62))
    return b.finish("Crown")


PIECES = [*ribbons(), *bands(), wake(), mist(), cone(), rays(), crown()]


# ---------------------------------------------------------------- the box table and the glb
def box(obj):
    pts = [Vector(lk.to_roblox(v.co)) for v in obj.data.vertices]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi


def tris(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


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
    "\tSwingWindMesh: the swing wind's meshes (VfxArt.MODELS.swingWind, loaded into",
    "\tReplicatedStorage.Art.swingWind). GENERATED by tools/vfx/swing_wind.py: do",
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
    "local SwingWindMesh: { [string]: Box } = {",
]
for name, size, mid, n in rows:
    lines.append(f"\t{name} = {{ size = Vector3.new({f3(size)}), middle = Vector3.new({f3(mid)}) }}, -- {n} tris")
lines += ["}", "", "return SwingWindMesh", ""]
with open(LUAU, "w", encoding="utf-8", newline="\n") as fh:
    fh.write("\n".join(lines))
print("wrote", os.path.abspath(LUAU))

lk.export_glb(GLB, PIECES)


# ---------------------------------------------------------------- review renders
def emissive(name, colour, strength, alpha):
    """A glowing see-through material, roughly a Roblox Neon part at
    Transparency 1 - alpha."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs["Color"].default_value = (*[(c / 255) ** 2.2 for c in colour], 1)
    em.inputs["Strength"].default_value = strength
    tr = nt.nodes.new("ShaderNodeBsdfTransparent")
    mix = nt.nodes.new("ShaderNodeMixShader")
    mix.inputs["Fac"].default_value = alpha
    nt.links.new(tr.outputs[0], mix.inputs[1])
    nt.links.new(em.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs["Surface"])
    return m


def solid(name, colour):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*[(c / 255) ** 2.2 for c in colour], 1)
    bsdf.inputs["Roughness"].default_value = 0.9
    return m


def copy(o, name, where, scale, rot=(0.0, 0.0, 0.0), material=None):
    """A render copy of a piece at `where` (Roblox), Roblox (x, y, z) scale
    and rotation (degrees, X then Y then Z)."""
    c = o.copy()
    c.data = o.data
    c.name = name
    c.hide_render = False  # the source pieces are hidden from the renders
    scene.collection.objects.link(c)
    c.location = TB(Vector(where))
    c.scale = (scale[0], scale[2], scale[1])
    c.rotation_mode = "XYZ"
    # Roblox X turns about -X in Blender, Roblox Y about Blender Z, Roblox Z about Blender Y.
    c.rotation_euler = (-math.radians(rot[0]), math.radians(rot[2]), math.radians(rot[1]))
    if material:
        c.data = o.data.copy()
        c.data.materials.clear()
        c.data.materials.append(material)
    return c


def block(name, size, where, material):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    scene.collection.objects.link(o)
    o.location = TB(Vector(where))
    o.scale = (size[0], size[2], size[1])
    me.materials.append(material)
    return o


if DO_RENDER:
    for o in PIECES:
        o.hide_render = True
    try:
        scene.render.engine = "BLENDER_EEVEE"
    except TypeError:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.render.resolution_x, scene.render.resolution_y = 1280, 720
    scene.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.new("Sky")
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = (0.42, 0.55, 0.72, 1)
    bg.inputs["Strength"].default_value = 1.0
    scene.world = world
    sun_data = bpy.data.lights.new("Sun", "SUN")
    sun_data.energy = 3.5
    sun = bpy.data.objects.new("Sun", sun_data)
    sun.rotation_euler = (math.radians(50), 0, math.radians(35))
    scene.collection.objects.link(sun)

    sand = solid("Sand", (214, 186, 140))
    cloth = solid("Cloth", (52, 60, 78))
    skin = solid("Skin", (200, 160, 120))
    # The wind lines are SmoothPlastic in game (lit, no glow): plain lit materials here.
    white = solid("White", (245, 248, 255))
    pale = solid("Pale", (190, 222, 255))
    strokes = emissive("Strokes", (240, 246, 255), 3.5, 0.45)
    mist_m = emissive("Mist", (235, 244, 255), 3.0, 0.35)

    ground = block("Ground", (200, 0.2, 200), (0, -0.1, 0), sand)
    # A blocky stand-in for the R15 character, facing -Z.
    block("LegL", (0.9, 2, 0.9), (-0.5, 1, 0), cloth)
    block("LegR", (0.9, 2, 0.9), (0.5, 1, 0), cloth)
    block("Torso", (2, 2, 1), (0, 3, 0), cloth)
    block("Head", (1.1, 1.1, 1.1), (0, 4.6, 0), skin)
    block("ArmL", (0.9, 2, 0.9), (-1.5, 3, 0), cloth)
    block("ArmR", (0.9, 0.9, 2), (1.5, 3.6, -1), cloth)

    P = {o.data.name: o for o in PIECES}
    C4 = Matrix(((-1, 0, 0, 0), (0, 0, 1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))  # Roblox <-> Blender axes (its own inverse)

    def shot(path, cam_from, cam_at):
        scene.camera = lk.camera("Cam", cam_from, cam_at, lens=32)
        scene.render.filepath = os.path.join(OUT, path)
        bpy.ops.render.render(write_still=True)
        print("rendered", scene.render.filepath)

    def put(o, name, m, k, material):
        """A render copy of a piece at Roblox frame `m`, scaled k."""
        c = o.copy()
        c.data = o.data.copy()
        c.data.materials.clear()
        c.data.materials.append(material)
        c.name = name
        c.hide_render = False
        scene.collection.objects.link(c)
        c.matrix_world = C4 @ m @ Matrix.Diagonal((k, k, k, 1.0)) @ C4
        return c

    def swing_frame(centre, tip, way):
        """As SwingWind.luau's swingFrame: -Z at the tip, the swing going -X."""
        r = tip - centre
        normal = r.cross(way).normalized()
        flat = r - normal * r.dot(normal)
        back = -flat.normalized()
        x = normal.cross(back)
        m = Matrix.Identity(4)
        for i in range(3):
            m[i][0], m[i][1], m[i][2], m[i][3] = x[i], normal[i], back[i], centre[i]
        return m, flat.length

    def slash(frame, reach, seed, count):
        """Roughly the wind lines round the game's cut (SwingWind.luau `slash`,
        Tables.SwingWind HITS.cut), further out or in, lagging back and fanned
        up or down off the plane. The drawn slash itself is not rendered here."""
        rng = random.Random(seed)
        radius = max(reach * 1.6, 4.5)
        made = []
        for i in range(count):
            name = rng.choice(("Ribbon1", "Ribbon2", "Ribbon3"))
            lift = rng.uniform(-0.12, 0.12) * radius
            lag = math.radians(rng.uniform(0, 30))
            fan = math.radians(rng.uniform(-20, 20))
            m = frame @ Matrix.Translation((0, lift, 0)) @ Matrix.Rotation(-lag, 4, "Y") @ Matrix.Rotation(fan, 4, "Z")
            made.append(put(P[name], f"Line{i}", m, radius * rng.uniform(0.85, 1.2), pale if i % 3 == 0 else white))
        return made

    chest = Vector((0, 3.4, 0))
    game_camera = ((3, 7, 13), (0, 3.5, -2))  # behind and above the right shoulder, like Roblox's

    # 1. A diagonal cut, down from the right, in front of the swinger.
    frame, reach = swing_frame(chest, chest + Vector((1.8, 0.9, -2.0)), Vector((-1, -0.6, -0.2)))
    made = slash(frame, reach, 5, 7)
    shot("swing_slash.png", *game_camera)
    for o in made:
        o.hide_render = True

    # 2. A flat spin at chest height (the plane nearly edge-on to the camera)
    #    with the Mist swirl on the ground.
    frame, reach = swing_frame(chest, chest + Vector((2.5, 0, -0.5)), Vector((0, 0, -1)))
    made = slash(frame, reach, 9, 9)
    made.append(copy(P["Mist"], "Swirl", (0, 0.05, 0), (7, 1, 7), (0, 0, 0), mist_m))
    shot("swing_spin.png", *game_camera)
    for o in made:
        o.hide_render = True

    # 3. A roll: ribbons wrapped round the body's tumble axis (across the
    #    roll, at the hips), turning the way it tumbles, and the wake behind.
    rng = random.Random(21)
    axis_frame = Matrix.Translation((0, 1.6, -2)) @ Matrix.Rotation(math.radians(90), 4, "Z")
    made = []
    for i in range(3):
        name = ("Ribbon1", "Ribbon2", "Ribbon3")[i]
        m = axis_frame @ Matrix.Translation((0, rng.uniform(-0.6, 0.6), 0)) @ Matrix.Rotation(math.radians(rng.uniform(0, 360)), 4, "Y")
        made.append(put(P[name], f"Wrap{i}", m, rng.uniform(1.8, 2.4), white if i != 1 else pale))
    made.append(put(P["Wake"], "Wake", Matrix.Translation((0, 0.02, 0)), 6.0, white))
    shot("swing_roll.png", (-9, 4.5, -7), (0, 1.4, -2))
    for o in made:
        o.hide_render = True

    # 3. A punch: the cone of air off the right fist, straight ahead.
    made = [
        copy(P["Cone"], "Punch", (1.5, 3.6, -2), (2.2, 2.2, 4.5), (0, 0, 0), strokes),
        copy(P["Cone"], "Punch2", (1.5, 3.6, -2.6), (1.6, 1.6, 3.4), (0, 0, 35), mist_m),
    ]
    shot("swing_punch.png", (8, 5.5, -9), (1, 3.4, -3.5))
    for o in made:
        o.hide_render = True

    # 4. A landing: the dust crown round the feet, tinted sand by its shade
    #    (the vertex greys times the sand colour, as Part.Color does in game).
    crown_o = P["Crown"]
    dust = bpy.data.materials.new("Dust")
    dust.use_nodes = True
    nt = dust.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    attr = nt.nodes.new("ShaderNodeVertexColor")
    attr.layer_name = "Col"
    mul = nt.nodes.new("ShaderNodeMix")
    mul.data_type = "RGBA"
    mul.blend_type = "MULTIPLY"
    mul.inputs["Factor"].default_value = 1.0
    mul.inputs[6].default_value = (*[(c / 255) ** 2.2 for c in (222, 196, 152)], 1)
    nt.links.new(attr.outputs["Color"], mul.inputs[7])
    nt.links.new(mul.outputs[2], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 1.0
    copy(crown_o, "Landing", (0, 0, -1), (5, 3, 5), (0, 0, 0), dust)
    shot("swing_landing.png", (9, 7, -13), (0, 1, -1))
