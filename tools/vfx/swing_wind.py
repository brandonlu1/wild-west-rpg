"""
Swing wind: the 3D pieces a swing throws (user, 2026-12-05: build the swing
wind "like the battleground shells one or the frosted crescent", then "maybe
you use blender to build the effects?" after plain Roblox Trails looked
nothing like them). One glb for a Model asset, like the Judge's effects; the
game (Client TestKitController.SwingWind) colours, places and moves them.

  Arc      Frosted Crescent blade: a torn crescent in the XZ plane (normal +Y),
           outer edge on radius 1, head at -Z, trailing round towards +X over
           170 degrees; thick head, long thin tail, two thin streaks inside.
           The game lays it in the swing's plane with -Z at the blade's tip
           and the swing going -X.
  ArcGlow  the halo round Arc: the same crescent a little wider, smooth and
           thicker so it encloses the blade (white Neon core inside a
           see-through icy shell, like Deadeye's nested layers).
  Strands  the Frosted Crescent's wisps: five thin parallel crescent lines on
           Arc's circle (radius 1 down to 0.74), each shorter than the one
           outside it, so a crescent reads as streaks, not a solid blade.
  Shell    a dome of 20 thin wind strokes SPIRALLING up a hemisphere of radius
           1 (origin at the middle of its base): only for blows that spin.
  ShellB   the same, twisting the other way, other strokes.
  Burst    Battleground Shells for a plunge: a dome of 24 STRAIGHT strokes
           running from the ground out and up along the hemisphere's
           meridians (no twist: a stab squeezes air out, it does not turn it).
  Veil     a faint smooth dome skin under the strokes, radius 0.97 (not
           used in game: on bright sand it bloomed into a white blob).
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
it went, and nothing turns unless the move turns. So twisted pieces (Shell,
ShellB, Mist) are only for spins; straight ones (Burst, Rays, Cone, Arc and
Strands laid in the swing's plane) for everything else.

Every piece is white (the game tints it), double-sided with a little
thickness so it reads edge-on. Authored in ROBLOX axes (studs, +Y up, -Z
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
from mathutils import Vector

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
ARC_SPAN = math.radians(170)
ARC_HEAD = 0.13  # the blade's width at its head, as a share of the radius
STEPS = 64  # samples along a crescent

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

    def v(self, p):
        return self.bm.verts.new(TB(Vector(p)))

    def quad(self, a, b, c, d, shade=1.0):
        try:
            f = self.bm.faces.new((a, b, c, d))
        except ValueError:
            return
        f[self.shade] = shade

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


def crescent(b, r_out, width, span, head_taper, tail_power, tear, half, seed, start=0.0):
    """A crescent band: outer edge on `r_out`, `width` (share of the radius)
    at the head, tapering to a point at the tail; the head sharpened over
    `head_taper` of the span; `tear` jags the inner edge along the flow."""
    rng = random.Random(seed)
    jag = [rng.uniform(-1, 1) for _ in range(STEPS + 1)]
    left, right, normals = [], [], []
    up = Vector((0, 1, 0))
    for k in range(STEPS + 1):
        u = k / STEPS
        a = start + span * u
        w = width * smooth(u / head_taper) * (1 - u) ** tail_power
        w *= 1 + tear * jag[k] * (0.4 + 0.6 * u)
        w = max(w, 0.002)
        left.append(arc_point(a, r_out))
        right.append(arc_point(a, r_out - w))
        normals.append(up)
    strip(b, left, right, normals, half)


def arc():
    b = Build()
    crescent(b, 1.0, ARC_HEAD, ARC_SPAN, 0.07, 1.0, 0.22, SHEET, seed=3)
    # Two thin streaks inside: the speed lines that make it read fast.
    crescent(b, 0.8, 0.035, ARC_SPAN * 0.62, 0.1, 1.0, 0.1, SHEET, seed=5, start=math.radians(10))
    crescent(b, 0.68, 0.02, ARC_SPAN * 0.4, 0.12, 1.0, 0.1, SHEET, seed=7, start=math.radians(22))
    return b.finish("Arc")


def arc_glow():
    b = Build()
    crescent(b, 1.04, ARC_HEAD + 0.09, ARC_SPAN * 1.04, 0.05, 0.6, 0.0, SHEET * 4, seed=11, start=-math.radians(3))
    return b.finish("ArcGlow")


def sphere_point(lon, lat, r):
    """lon round Y from -Z towards +X, lat up from the ground (radians)."""
    c = math.cos(lat)
    return Vector((math.sin(lon) * c * r, math.sin(lat) * r, -math.cos(lon) * c * r))


def stroke_on_sphere(b, lon0, twist, lat0, lat1, width, r, n=28):
    """A tapered wind stroke lying on the sphere, spiralling from (lon0, lat0)
    to (lon0 + twist, lat1)."""
    pts, normals = [], []
    for k in range(n + 1):
        u = k / n
        lat = lat0 + (lat1 - lat0) * smooth(u)
        lon = lon0 + twist * u
        p = sphere_point(lon, lat, r)
        pts.append(p)
        normals.append(p.normalized())
    left, right = [], []
    for k in range(n + 1):
        u = k / n
        ahead = pts[min(k + 1, n)] - pts[max(k - 1, 0)]
        side = ahead.cross(normals[k]).normalized()
        w = width * math.sin(math.pi * u) ** 0.7
        left.append(pts[k] + side * w / 2)
        right.append(pts[k] - side * w / 2)
    strip(b, left, right, normals, SHEET)


def shell(name, seed, turn):
    rng = random.Random(seed)
    b = Build()
    count = 20
    for i in range(count):
        lon0 = i / count * TAU + rng.uniform(-0.12, 0.12)
        twist = turn * rng.uniform(math.radians(55), math.radians(120))
        lat0 = math.radians(rng.uniform(2, 22))
        lat1 = math.radians(rng.uniform(38, 82))
        width = rng.uniform(0.012, 0.04)
        stroke_on_sphere(b, lon0, twist, lat0, lat1, width, rng.uniform(0.94, 1.03))
    return b.finish(name)


def veil():
    b = Build()
    rows, cols = 10, 48
    lat_top = math.radians(72)
    grid = []
    for i in range(rows + 1):
        lat = lat_top * i / rows
        grid.append([sphere_point(j / cols * TAU, lat, 0.97) for j in range(cols + 1)])
    for i in range(rows):
        for j in range(cols):
            p00, p01, p10, p11 = grid[i][j], grid[i][j + 1], grid[i + 1][j], grid[i + 1][j + 1]
            ns = [p.normalized() for p in (p00, p01, p10, p11)]
            v = [b.v(p + n * SHEET) for p, n in zip((p00, p01, p11, p10), (ns[0], ns[1], ns[3], ns[2]))]
            w = [b.v(p - n * SHEET) for p, n in zip((p00, p01, p11, p10), (ns[0], ns[1], ns[3], ns[2]))]
            b.quad(*v)
            b.quad(*reversed(w))
    return b.finish("Veil")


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


def strands():
    b = Build()
    lines = (  # radius, head width, share of the span, start (degrees)
        (1.0, 0.028, 1.0, 0),
        (0.95, 0.02, 0.86, 4),
        (0.89, 0.016, 0.72, 9),
        (0.82, 0.013, 0.56, 15),
        (0.74, 0.011, 0.4, 22),
    )
    for k, (r, w, share, start) in enumerate(lines):
        crescent(b, r, w, ARC_SPAN * share, 0.12, 0.9, 0.0, SHEET, seed=60 + k, start=math.radians(start))
    return b.finish("Strands")


def burst():
    rng = random.Random(71)
    b = Build()
    count = 24
    for i in range(count):
        lon = i / count * TAU + rng.uniform(-0.1, 0.1)
        lat0 = math.radians(rng.uniform(2, 8))
        lat1 = math.radians(rng.uniform(35, 75))
        width = rng.uniform(0.015, 0.045)
        stroke_on_sphere(b, lon, 0.0, lat0, lat1, width, rng.uniform(0.92, 1.04))
    return b.finish("Burst")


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


PIECES = [arc(), arc_glow(), shell("Shell", 31, 1), shell("ShellB", 47, -1), veil(), mist(), cone(), strands(), burst(), rays(), crown()]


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
    core = emissive("Core", (255, 255, 255), 6.0, 0.95)
    halo = emissive("Halo", (150, 205, 255), 3.0, 0.42)
    strokes = emissive("Strokes", (240, 246, 255), 3.5, 0.45)
    skin_veil = emissive("Veil", (235, 244, 255), 2.0, 0.14)
    mist_m = emissive("Mist", (235, 244, 255), 3.0, 0.35)

    ground = block("Ground", (200, 0.2, 200), (0, -0.1, 0), sand)
    # A blocky stand-in for the R15 character, facing -Z.
    block("LegL", (0.9, 2, 0.9), (-0.5, 1, 0), cloth)
    block("LegR", (0.9, 2, 0.9), (0.5, 1, 0), cloth)
    block("Torso", (2, 2, 1), (0, 3, 0), cloth)
    block("Head", (1.1, 1.1, 1.1), (0, 4.6, 0), skin)
    block("ArmL", (0.9, 2, 0.9), (-1.5, 3, 0), cloth)
    block("ArmR", (0.9, 0.9, 2), (1.5, 3.6, -1), cloth)

    arc_o, glow_o, shell_o, shellb_o, veil_o, mist_o, cone_o = PIECES[:7]

    def shot(path, cam_from, cam_at):
        scene.camera = lk.camera("Cam", cam_from, cam_at, lens=32)
        scene.render.filepath = os.path.join(OUT, path)
        bpy.ops.render.render(write_still=True)
        print("rendered", scene.render.filepath)

    # 1. A slash: two crescents laid in a tilted swing plane round the chest
    #    (the second further out, the echo), as the game lays them.
    made = [
        copy(arc_o, "SlashArc", (0, 3.4, 0), (3.2, 1, 3.2), (14, 40, 0), core),
        copy(glow_o, "SlashGlow", (0, 3.4, 0), (3.2, 1, 3.2), (14, 40, 0), halo),
        copy(arc_o, "EchoArc", (0, 3.3, 0), (4.1, 1, 4.1), (14, 25, 0), core),
        copy(glow_o, "EchoGlow", (0, 3.3, 0), (4.1, 1, 4.1), (14, 25, 0), halo),
    ]
    shot("swing_slash.png", (7, 6.5, -11), (0, 3, -1))
    for o in made:
        o.hide_render = True

    # 2. A heavy blow: two counter-twisting stroke domes over the veil, the
    #    mist swirl on the ground.
    made = [
        copy(shell_o, "DomeA", (0, 0, -3), (7, 4, 7), (0, 0, 0), strokes),
        copy(shellb_o, "DomeB", (0, 0, -3), (6.2, 3.4, 6.2), (0, 40, 0), strokes),
        copy(veil_o, "DomeVeil", (0, 0, -3), (6.6, 3.7, 6.6), (0, 0, 0), skin_veil),
        copy(mist_o, "Swirl", (0, 0.05, -3), (11, 1, 11), (0, 0, 0), mist_m),
    ]
    shot("swing_heavy.png", (10, 9, -20), (0, 2, -3))
    for o in made:
        o.hide_render = True

    # 3. A punch: the cone of air off the right fist, straight ahead.
    made = [
        copy(cone_o, "Punch", (1.5, 3.6, -2), (2.2, 2.2, 4.5), (0, 0, 0), strokes),
        copy(cone_o, "Punch2", (1.5, 3.6, -2.6), (1.6, 1.6, 3.4), (0, 0, 35), mist_m),
    ]
    shot("swing_punch.png", (8, 5.5, -9), (1, 3.4, -3.5))
    for o in made:
        o.hide_render = True

    # 4. A landing: the dust crown round the feet, tinted sand by its shade
    #    (the vertex greys times the sand colour, as Part.Color does in game).
    crown_o = PIECES[10]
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
