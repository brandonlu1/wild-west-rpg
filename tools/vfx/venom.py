"""
Snake venom pieces for the rattlesnake's spit, for Roblox: one glb, one
MeshPart per object (named after the object). The game scales them.

  Blob    a glob of venom, about 1 stud wide: a soft lumpy droplet with two
          small bulges merged in and a short tapered tail. Long axis along Z,
          the round front toward -Z, the tail toward +Z (the game points -Z
          along the flight, so the tail trails). Origin: the centre of the
          round part.
  Drop    a small teardrop for flying droplets, about 0.38 long, same axes.
          Origin: the centre of its round part.
  Splash  the impact: a low pool with a lumpy rim and 10 uneven spikes that
          rise and curl outward, ending in droplet bulbs, a few droplets
          flung free. About 2 across, 0.9 tall. Origin: the centre of its base
          (y 0 on the ground).
  Splat   the puddle left behind: a flat lobed splat about 2 across and 0.08
          tall with small satellite drops, all one mesh. Origin: the centre of
          its base.

Colour is mesh vertex colours (attribute "Col", stored sRGB, per face
corner), like the snake (tools/monsters/snake.py): the game leaves these
parts WHITE (Color3 1,1,1) and the vertex colours show; any part Color
multiplies them.

Anime look (v2, user 2026-12-02: "more anime-like instead of cartoony 3D.
like genshin impact ... dont make it glossy, make it matte textured"): every
face takes ONE flat tone from a fixed light (LIGHT_DIR) with hard cut-offs,
so the bands are crisp: LIGHT (lit), MID, SHADOW, DEEP (undersides, the
sheet's inside). Gleams are painted shapes in PALE: a crescent and a dot on
the Blob, streaks on the Splat. Splash spikes end in points (no round bulbs)
with teardrops torn free; the Splat's edge is a spiky starburst. The game
outlines the venom (a Highlight) and draws it matte.

Authored in ROBLOX axes (studs, +Y up, -Z ahead) and written into Blender
as (-X, Z, Y) (tools/monsters/loftkit.py), exported glTF +Y up.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/vfx/venom.py -- <out.glb> [render]

  render  also writes <out folder>/venom_all.png and venom_closeup.png
"""

import math
import os
import random
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Vector

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "monsters"))
import loftkit as lk  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
GLB = ARGS[0] if ARGS else os.path.join(os.getcwd(), "venom.glb")
OUT = os.path.dirname(os.path.abspath(GLB))
DO_RENDER = "render" in ARGS[1:]
os.makedirs(OUT, exist_ok=True)

LIGHT = (196, 255, 96)
MID = (110, 214, 66)
SHADOW = (44, 140, 78)
DEEP = (26, 86, 60)
PALE = (244, 255, 214)
VENOM, DARK = MID, SHADOW  # (older names)
LIGHT_DIR = Vector((-0.4, 0.8, -0.45)).normalized()  # Roblox axes: up, a little left and toward the front


def cel(n, lit=0.42, mid=-0.12, deep=-0.62):
    """The flat tone a face takes from its normal: hard cut-offs."""
    d = n.normalized().dot(LIGHT_DIR)
    if d > lit:
        return LIGHT
    if d > mid:
        return MID
    if d > deep:
        return SHADOW
    return DEEP

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
TB = lk.to_blender


def R(v):
    """Blender vector -> Roblox Vector."""
    return Vector(lk.to_roblox(v))


# ---------------------------------------------------------------- helpers
def to_object(name, bm, smooth=True):
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)  # the glTF importer names the MeshPart after the mesh
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = smooth
    o = bpy.data.objects.new(name, me)
    scene.collection.objects.link(o)
    return o


def paint(obj, rule, per_face=False):
    """Colours: rule(position, normal) -> rgb, both in Roblox axes, taken per
    vertex (soft one-face transitions on smooth pieces) or per face. Faces
    tagged in the int face attribute "pale" get PALE. Stored as sRGB 0..1 in
    a FLOAT_COLOR corner attribute "Col"."""
    me = obj.data
    attr = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    cols = np.zeros((len(me.loops), 4), dtype=np.float32)
    pale = me.attributes.get("pale")
    vcol = None if per_face else [rule(R(v.co), R(v.normal)) for v in me.vertices]
    for p in me.polygons:
        fc = PALE if (pale and pale.data[p.index].value) else (rule(R(p.center), R(p.normal)) if per_face else None)
        for li in p.loop_indices:
            c = fc or vcol[me.loops[li].vertex_index]
            cols[li] = (c[0] / 255, c[1] / 255, c[2] / 255, 1.0)
    attr.data.foreach_set("color", cols.ravel())
    me.color_attributes.active_color = attr
    me.color_attributes.render_color_index = list(me.color_attributes).index(attr)


def tris(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def box(obj):
    pts = [R(v.co) for v in obj.data.vertices]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi


def scale_mesh(obj, k):
    for v in obj.data.vertices:
        v.co = v.co * k


def gauss(p, c, a, w):
    return a * math.exp(-((p - Vector(c)).length_squared) / (w * w))


# ---------------------------------------------------------------- teardrop
def teardrop(name, radius, tail, around, front_rings, tail_rings, bend=(0, 0), lumps=()):
    """A round front (sphere of `radius` round the origin) toward -Z running
    into a tail that tapers to a point at z = `tail`; the tail drifts by
    `bend` (x, y) * t^2. `lumps`: (centre, amplitude, width) bumps pushed out
    along the normal (Roblox axes)."""
    bm = bmesh.new()
    rings = []
    for i in range(1, front_rings + 1):  # front pole .. equator
        a = (math.pi / 2) * i / front_rings
        rings.append((-radius * math.cos(a), radius * math.sin(a), 0.0))
    for i in range(1, tail_rings):  # equator .. near the tip
        t = i / tail_rings
        f = (1 - t) ** 1.3 * (1 + 1.3 * t)
        rings.append((tail * t, radius * f, t))
    grid = []
    for z, r, t in rings:
        bx, by = bend[0] * t * t, bend[1] * t * t
        grid.append([bm.verts.new(TB((bx + r * math.cos(2 * math.pi * k / around),
                                      by + r * math.sin(2 * math.pi * k / around), z)))
                     for k in range(around)])
    front = bm.verts.new(TB((0, 0, -radius)))
    tip = bm.verts.new(TB((bend[0], bend[1], tail)))
    for a, b in zip(grid, grid[1:]):
        for k in range(around):
            bm.faces.new((a[k], a[(k + 1) % around], b[(k + 1) % around], b[k]))
    for k in range(around):
        bm.faces.new((front, grid[0][(k + 1) % around], grid[0][k]))
        bm.faces.new((tip, grid[-1][k], grid[-1][(k + 1) % around]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if lumps:
        bm.normal_update()
        moves = []
        for v in bm.verts:
            p = R(v.co)
            d = sum(gauss(p, c, a, w) for c, a, w in lumps)
            moves.append((v, v.normal.copy() * d))
        for v, m in moves:
            v.co += m
    bmesh.ops.triangulate(bm, faces=bm.faces)
    return to_object(name, bm)


HIGHLIGHT = Vector((-0.38, 0.7, -0.6)).normalized()  # up, a little left, toward the front


def add_highlight(obj, direction, half_u, half_w, lift=0.006, rings=3, seg=18):
    """A crisp oval cel highlight: a thin patch laid on the surface where
    `direction` (from the origin) meets it, tagged "pale" (one island, same
    object). Roblox axes."""
    from mathutils.bvhtree import BVHTree
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    tree = BVHTree.FromBMesh(bm)
    d = Vector(direction).normalized()
    up = Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))
    u = d.cross(up).normalized()        # the long axis runs round the body
    w = d.cross(u).normalized()

    def on_surface(q):
        qb = TB(q)
        hit = tree.ray_cast(qb + TB(d) * 1.0, -TB(d), 3.0)
        loc, nrm = hit[0], hit[1]
        return loc + nrm * lift

    pale = bm.faces.layers.int.get("pale") or bm.faces.layers.int.new("pale")
    centre = Vector(lk.to_roblox(on_surface(d * 0.01)))
    mid = bm.verts.new(on_surface(centre))
    grid = []
    for i in range(1, rings + 1):
        k = i / rings
        grid.append([bm.verts.new(on_surface(centre + (u * half_u * math.cos(2 * math.pi * j / seg)
                                                        + w * half_w * math.sin(2 * math.pi * j / seg)) * k))
                     for j in range(seg)])
    new = []
    for j in range(seg):
        new.append(bm.faces.new((mid, grid[0][j], grid[0][(j + 1) % seg])))
    for a, b in zip(grid, grid[1:]):
        for j in range(seg):
            j1 = (j + 1) % seg
            new.append(bm.faces.new((a[j], b[j], b[j1], a[j1])))
    for f in new:
        f[pale] = 1
        f.normal_update()
        if f.normal.dot(TB(d)) < 0:
            f.normal_flip()
        f.smooth = True
    bmesh.ops.triangulate(bm, faces=new)
    bm.to_mesh(obj.data)
    bm.free()


def band_cut(obj, radius, levels):
    """Cut the mesh along planes across LIGHT_DIR (at level * radius from
    the origin), so per-face bands have clean curved edges instead of a
    sawtooth of whole triangles."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    no = TB(LIGHT_DIR)
    for lv in levels:
        geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
        bmesh.ops.bisect_plane(bm, geom=geom, plane_co=no * (lv * radius), plane_no=no)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()


def banded(c, radius, lit, mid, deep):
    """The tone by where a face sits across the light: the same cut levels."""
    d = c.dot(LIGHT_DIR) / radius
    if d > lit:
        return LIGHT
    if d > mid:
        return MID
    if d > deep:
        return SHADOW
    return DEEP


BLOB_BANDS = (0.38, -0.2, -0.66)


def blob_rule(c, n):
    return banded(c, 0.5, *BLOB_BANDS)


blob = teardrop("Blob", 0.45, 0.82, 32, 9, 13, bend=(0.08, 0.05), lumps=(
    ((0.36, 0.28, 0.1), 0.19, 0.21),     # the big bulge, up on the right, a little back
    ((-0.4, -0.2, 0.2), 0.14, 0.18),     # a smaller one low on the left
    ((0.4, -0.2, -0.05), 0.04, 0.3),     # a soft wobble low right
    ((-0.2, 0.3, 0.5), -0.03, 0.2),      # a soft dent behind
))
band_cut(blob, 0.5, BLOB_BANDS)
add_highlight(blob, HIGHLIGHT, 0.17, 0.038)  # a long thin crescent of a gleam
add_highlight(blob, Vector((-0.05, 0.45, -0.89)).normalized(), 0.045, 0.045, rings=2, seg=12)  # and a dot
paint(blob, blob_rule, per_face=True)

drop = teardrop("Drop", 0.11, 0.27, 12, 4, 6)
band_cut(drop, 0.12, (0.2, -0.35))
paint(drop, lambda c, n: banded(c, 0.12, 0.2, -0.35, -9), per_face=True)


# ---------------------------------------------------------------- Splash
def splash():
    """An impact seen mid-splash: the pool, a thin sheet flaring up and out
    with a scalloped top, jets torn out of the sheet's peaks curling outward
    with droplet bulbs, droplets flung free. It sprays further toward -Z
    (the way the blob was flying)."""
    rnd = random.Random(5)
    bm = bmesh.new()
    # the pool: a low, flat squashed disc
    m = bmesh.ops.create_uvsphere(bm, u_segments=32, v_segments=12, radius=1.0)
    for v in m["verts"]:
        p = R(v.co)
        v.co = TB((p.x * 0.56, 0.05 + p.y * 0.05, p.z * 0.56))
    # the jets' angles, uneven, and how much each faces the flight (-Z)
    jets = []
    n_jets = 9
    for k in range(n_jets):
        a = 2 * math.pi * (k + rnd.uniform(-0.3, 0.3)) / n_jets
        fwd = 0.5 * (1 - math.sin(a))
        jets.append((a, fwd))

    def top_height(th):
        h = 0.14 + 0.05 * math.sin(2 * th + 0.7)
        for a, fwd in jets:
            dth = (th - a + math.pi) % (2 * math.pi) - math.pi
            h += (0.1 + 0.08 * fwd) * math.exp(-(dth / 0.2) ** 2)
        return h

    def flare(th):
        return 0.16 + 0.14 * 0.5 * (1 - math.sin(th))

    # the sheet: a thin closed band, a profile swept round Y
    seg, prof = 96, 7
    R0 = 0.5
    rings = []
    for j in range(seg):
        th = 2 * math.pi * j / seg
        H, F = top_height(th), flare(th)
        outer, inner = [], []
        for i in range(prof + 1):
            s = i / prof
            r = R0 + F * s ** 1.7
            y = 0.02 + H * s
            t = 0.05 * (1 - s) + 0.028   # thickness, thinning toward the lip
            outer.append((r + t, y))
            inner.append((r - t, y + (0.012 if i == prof else 0)))
        loop = outer + inner[::-1]
        rings.append([bm.verts.new(TB((r * math.cos(th), y, r * math.sin(th)))) for r, y in loop])
    L = len(rings[0])
    for j in range(seg):
        A, B = rings[j], rings[(j + 1) % seg]
        for i in range(L):
            i1 = (i + 1) % L
            bm.faces.new((A[i], A[i1], B[i1], B[i]))
    # the jets: out of the sheet's peaks, leaning out and curling over
    for k, (a, fwd) in enumerate(jets):
        out = Vector((math.cos(a), 0, math.sin(a)))
        H, F = top_height(a), flare(a)
        base = Vector(((R0 + F) * math.cos(a), 0.02 + H - 0.05, (R0 + F) * math.sin(a)))
        lean = math.radians(rnd.uniform(16, 30) + 16 * fwd)
        d = out * math.sin(lean) + Vector((0, math.cos(lean), 0))
        length = rnd.uniform(0.3, 0.52) * (0.75 + 0.55 * fwd)
        rad = rnd.uniform(0.055, 0.075)
        bend = out * rnd.uniform(0.08, 0.18) * (0.7 + 0.6 * fwd) - Vector((0, rnd.uniform(0.0, 0.05), 0))
        lk.horn(bm, tuple(base), tuple(d), length, rad, bend=tuple(bend), samples=10, n=10)
        broken = k in (2, 6)
        # (anime: the spikes end in points, no round bulbs)
        if broken or k in (0, 4, 7):  # a droplet torn free beyond the tip
            free = base - d * rad * 0.5 + d * length * (1.2 if not broken else 1.08) + bend * 1.4 + Vector((0, 0.04, 0))
            lk.ball(bm, tuple(free), rad * rnd.uniform(0.7, 0.9), segs=12)
    # low droplets flung sideways, mostly forward
    for a, r, y, s in ((4.3, 1.02, 0.16, 0.05), (5.1, 0.98, 0.1, 0.042), (3.6, 0.95, 0.22, 0.038), (1.2, 0.9, 0.12, 0.035)):
        lk.ball(bm, (r * math.cos(a), y, r * math.sin(a)), s, segs=12)
    o = to_object("Splash", bm)
    lk.fuse(o, voxel=0.014, smooth=0.5, iterations=3)
    for v in o.data.vertices:  # to about 2 across and 0.9 tall
        p = R(v.co)
        v.co = TB((p.x * 0.84, p.y * 1.08, p.z * 0.84))
    lk.decimate_to(o, 3800)
    # sit the base on y 0 (origin: the centre of the base)
    lo, _ = box(o)
    for v in o.data.vertices:
        v.co = v.co - TB((0, lo.y, 0))
    return o


def splash_rule(c, n):
    # Two lit tones and one shadow, by height and facing: few, big shapes
    # (per-face normals on the fused splash made noisy dark flecks).
    if n.y < -0.3 or c.y < 0.05:
        return SHADOW
    if c.y > 0.3 and n.normalized().dot(LIGHT_DIR) > -0.1:
        return LIGHT
    return MID


splash_obj = splash()
paint(splash_obj, splash_rule, per_face=True)


# ---------------------------------------------------------------- Splat
def splat():
    rnd = random.Random(11)
    bm = bmesh.new()
    seg, rings, H = 220, 7, 0.08
    lobes = []
    n_lobes = 6
    for k in range(n_lobes):
        lobes.append((2 * math.pi * (k + rnd.uniform(-0.3, 0.3)) / n_lobes, rnd.uniform(0.14, 0.32), rnd.uniform(0.22, 0.38)))
    # anime: sharp spikes splashed out between the lobes (a starburst edge)
    n_spikes = 11
    spikes = [(2 * math.pi * (k + rnd.uniform(-0.25, 0.25)) / n_spikes, rnd.uniform(0.18, 0.42), rnd.uniform(0.045, 0.075)) for k in range(n_spikes)]

    def edge(th):
        r = 0.7 + 0.03 * math.sin(3 * th + 1.0) + 0.02 * math.sin(7 * th + 2.0)
        for a, amp, w in lobes:
            dth = (th - a + math.pi) % (2 * math.pi) - math.pi
            r += amp * math.exp(-(dth / w) ** 2)
        for a, amp, w in spikes:
            dth = abs((th - a + math.pi) % (2 * math.pi) - math.pi)
            r += amp * max(0.0, 1 - dth / w) ** 1.6  # pointed, not round
        return r

    centre_top = bm.verts.new(TB((0, H, 0)))
    centre_bot = bm.verts.new(TB((0, 0, 0)))
    grid = []
    for i in range(1, rings + 1):
        rho = i / rings
        h = H * max(0.0, 1 - rho ** 5) ** 0.5 if i < rings else 0.0
        row = []
        for k in range(seg):
            th = 2 * math.pi * k / seg
            r = edge(th) * rho
            row.append(bm.verts.new(TB((r * math.cos(th), h, r * math.sin(th)))))
        grid.append(row)
    for k in range(seg):
        k1 = (k + 1) % seg
        bm.faces.new((centre_top, grid[0][k1], grid[0][k]))
        bm.faces.new((centre_bot, grid[-1][k], grid[-1][k1]))
    for a, b in zip(grid, grid[1:]):
        for k in range(seg):
            k1 = (k + 1) % seg
            bm.faces.new((a[k], a[k1], b[k1], b[k]))
    # satellite drops: little flat domes off between and beyond the lobes
    for th, dist, r in ((0.55, 1.08, 0.11), (2.05, 1.12, 0.07), (3.3, 1.02, 0.09), (4.6, 1.15, 0.06), (5.5, 0.98, 0.08)):
        th += rnd.uniform(-0.1, 0.1)
        cx, cz = dist * math.cos(th), dist * math.sin(th)
        n = 14
        top = bm.verts.new(TB((cx, 0.05 * r / 0.11 + 0.012, cz)))
        bot = bm.verts.new(TB((cx, 0, cz)))
        ring1 = [bm.verts.new(TB((cx + 0.7 * r * math.cos(2 * math.pi * j / n), 0.035 * r / 0.11 + 0.008, cz + 0.7 * r * math.sin(2 * math.pi * j / n)))) for j in range(n)]
        ring2 = [bm.verts.new(TB((cx + r * math.cos(2 * math.pi * j / n), 0.0, cz + r * math.sin(2 * math.pi * j / n)))) for j in range(n)]
        for j in range(n):
            j1 = (j + 1) % n
            bm.faces.new((top, ring1[j1], ring1[j]))
            bm.faces.new((ring1[j], ring1[j1], ring2[j1], ring2[j]))
            bm.faces.new((bot, ring2[j], ring2[j1]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    return to_object("Splat", bm)


STREAKS = (  # painted gleams on the puddle: (centre x, z, half length, half width, angle)
    (-0.22, -0.18, 0.2, 0.04, 0.5),
    (0.06, -0.34, 0.07, 0.035, 0.5),
    (0.3, 0.22, 0.12, 0.03, -0.3),
)


def splat_rule(c, n):
    if n.y < 0.55:  # the rolled rim and the underside
        return SHADOW
    for x, z, hl, hw, a in STREAKS:
        dx, dz = c.x - x, c.z - z
        u = dx * math.cos(a) + dz * math.sin(a)
        v = -dx * math.sin(a) + dz * math.cos(a)
        if (u / hl) ** 2 + (v / hw) ** 2 < 1:
            return PALE
    r = math.hypot(c.x, c.z)
    if c.y > 0.05 and r < 0.5:  # the deep middle catches the light
        return LIGHT
    return MID


splat_obj = splat()
paint(splat_obj, splat_rule, per_face=True)

PIECES = [blob, drop, splash_obj, splat_obj]

# ---------------------------------------------------------------- report + export
ORIGINS = {"Blob": "centre of the round part", "Drop": "centre of the round part",
           "Splash": "centre of the base (y 0)", "Splat": "centre of the base (y 0)"}
print("REPORT name | tris | size (x y z, studs) | box centre from origin (Roblox x y z) | origin")
for o in PIECES:
    lo, hi = box(o)
    s, c = hi - lo, (hi + lo) / 2
    print(f"REPORT {o.name} | {tris(o)} | {s.x:.2f} {s.y:.2f} {s.z:.2f} | {c.x:.2f} {c.y:.2f} {c.z:.2f} | {ORIGINS[o.name]}")

for o in scene.objects:
    o.select_set(o in PIECES)
bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
                          export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True)
print("exported", GLB)


# ---------------------------------------------------------------- review renders
def linearise(o):
    attr = o.data.color_attributes.get("Col")
    arr = np.zeros(len(attr.data) * 4, dtype=np.float32)
    attr.data.foreach_get("color", arr)
    c = arr.reshape(-1, 4)
    rgb = c[:, :3]
    c[:, :3] = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
    attr.data.foreach_set("color", arr)


def shoot(name, eye, look, lens):
    cam = lk.camera("Cam_" + name, eye, look, lens)
    scene.camera = cam
    scene.render.filepath = os.path.join(OUT, name)
    bpy.ops.render.render(write_still=True)
    print("rendered", scene.render.filepath)


if DO_RENDER:
    for o in PIECES:
        linearise(o)
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x, scene.render.resolution_y = 1400, 700
    scene.view_settings.view_transform = "Standard"
    scene.display.render_aa = "8"
    sh = scene.display.shading
    sh.light, sh.color_type = "STUDIO", "VERTEX"
    sh.show_shadows = True
    sh.shadow_intensity = 0.35
    sh.show_object_outline = False
    scene.view_settings.exposure = 0.45
    world = bpy.data.worlds.new("Grey")
    world.color = (0.32, 0.33, 0.35)
    scene.world = world
    g = lk.ground((150, 150, 150), size=40)
    paint(g, lambda c, n: (120, 122, 126))
    linearise(g)
    # side by side (render only; the glb keeps every piece at its own origin)
    blob.location = TB((-3.0, 0.75, -0.6))
    drop.location = TB((-2.6, 0.6, 0.9))
    blob.rotation_euler[2] = drop.rotation_euler[2] = math.radians(-60)  # turned so the tails show
    splash_obj.location = TB((0.0, 0, 0))
    splat_obj.location = TB((2.8, 0, 0))
    shoot("venom_all.png", (-4.0, 3.6, -6.2), (0.0, 0.35, 0.0), 32)
    # close-up: blob and splash
    splat_obj.hide_render = drop.hide_render = True
    blob.location = TB((-1.7, 0.75, 0.2))
    shoot("venom_closeup.png", (-2.4, 2.0, -3.2), (-0.7, 0.45, 0.1), 38)
    # blob alone from the side, to judge the profile
    splash_obj.hide_render = True
    blob.location = TB((0, 0.75, 0))
    blob.rotation_euler[2] = 0
    shoot("venom_blob_side.png", (3.6, 1.3, 0.25), (0, 0.75, 0.25), 50)
    shoot("venom_blob_top.png", (0.01, 4.4, 0.25), (0, 0.75, 0.25), 50)
