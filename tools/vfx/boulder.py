"""
The Giant Scorpion's boulder throw, for Roblox: one glb, one MeshPart per
object (named after the object). Faceted, flat-shaded, chunky.

  Boulder1   a sandstone boulder about 3 across: stacked strata (thick
             sandstone layers, thinner darker strata bands) with dark grooves
             between them and two vertical cracks. Origin: centre of mass.
  Boulder2   a flatter, wider slab-like boulder, three layers, one crack.
             Origin: centre of mass.
  Rock1..3   debris chunks, about 0.8, 0.6 and 0.45 across. Origin: centre
             of mass.
  SandMound  a low rough ring of sand about 4 across and 0.8 tall with a
             broken opening in the middle (about 2.5 across) for a boulder to
             push up through; radial cracks and a few clumps. Origin: centre
             of its base (y 0 on the ground). Open underneath and in the hole.

Colour is mesh vertex colours (attribute "Col", stored sRGB, per face corner,
so every facet is one flat colour), like the snake (tools/monsters/snake.py):
the game leaves these parts WHITE and the vertex colours show (a part Color
multiplies them). Tones: sandstone (200,150,95), strata (170,115,70),
crevices (120,80,50), sand (222,190,140), sand shadow (176,144,100) in the
mound's cracks and inside its opening.

Authored in ROBLOX axes (studs, +Y up, -Z ahead) and written into Blender as
(-X, Z, Y) (tools/monsters/loftkit.py), exported glTF +Y up.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/vfx/boulder.py -- <out.glb> [render]

  render  also writes <out folder>/boulder_all.png, boulder_closeup.png
          and boulder_emerge.png
"""

import math
import os
import random
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "monsters"))
import loftkit as lk  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
GLB = ARGS[0] if ARGS else os.path.join(os.getcwd(), "boulder.glb")
OUT = os.path.dirname(os.path.abspath(GLB))
DO_RENDER = "render" in ARGS[1:]
os.makedirs(OUT, exist_ok=True)

SANDSTONE = (200, 150, 95)
STRATA = (170, 115, 70)
CREVICE = (120, 80, 50)
SAND = (222, 190, 140)
SAND_SHADOW = (176, 144, 100)
TONES = [SANDSTONE, STRATA, CREVICE, SAND, SAND_SHADOW]
T_STONE, T_STRATA, T_CREVICE, T_SAND, T_SHADOW = range(5)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
TB = lk.to_blender


def R(v):
    return Vector(lk.to_roblox(v))


# ---------------------------------------------------------------- helpers
class Build:
    """A bmesh in Roblox axes with a per-face tone tag."""

    def __init__(self):
        self.bm = bmesh.new()
        self.tone = self.bm.faces.layers.int.new("tone")

    def v(self, p):
        return self.bm.verts.new(TB(p))

    def face(self, verts, tone):
        try:
            f = self.bm.faces.new(verts)
        except ValueError:
            return None
        f[self.tone] = tone
        return f

    def finish(self, name, origin="mass"):
        bm = self.bm
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        bmesh.ops.triangulate(bm, faces=bm.faces)  # tones carry over to the new triangles
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        if origin == "mass":
            c = centre_of_mass(bm)
            bmesh.ops.translate(bm, verts=bm.verts, vec=-c)
        me = bpy.data.meshes.new(name)  # the glTF importer names the MeshPart after the mesh
        bm.to_mesh(me)
        bm.free()
        for p in me.polygons:
            p.use_smooth = False
        o = bpy.data.objects.new(name, me)
        scene.collection.objects.link(o)
        paint(o)
        return o


def centre_of_mass(bm):
    """Volume centroid of a closed triangulated mesh (Blender axes)."""
    vol, acc = 0.0, Vector((0, 0, 0))
    for f in bm.faces:
        a, b, c = (l.vert.co for l in f.loops)
        v = a.dot(b.cross(c)) / 6
        vol += v
        acc += v * (a + b + c) / 4
    return acc / vol if abs(vol) > 1e-9 else Vector((0, 0, 0))


def paint(obj):
    me = obj.data
    tone = me.attributes["tone"]
    attr = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    cols = np.zeros((len(me.loops), 4), dtype=np.float32)
    for p in me.polygons:
        c = TONES[tone.data[p.index].value]
        for li in p.loop_indices:
            cols[li] = (c[0] / 255, c[1] / 255, c[2] / 255, 1.0)
    attr.data.foreach_set("color", cols.ravel())
    me.color_attributes.active_color = attr
    me.color_attributes.render_color_index = list(me.color_attributes).index(attr)
    me.attributes.remove(me.attributes["tone"])  # keep the glb to positions, normals and colours


def tris(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def box(obj):
    pts = [R(v.co) for v in obj.data.vertices]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi


# ---------------------------------------------------------------- boulders
def boulder(name, seed, n, size, bands, grooves, cracks, cuts, tilt, corners=()):
    """A rounded chunky rock, `size` = (x, y, z) across, built as rings up Y
    and coloured in horizontal `bands` ((y0, y1, tone), y from -0.5 to 0.5 of
    the height). `grooves`: heights where a dark crevice line runs round.
    `cracks`: (vertex column, y0, y1, depth) vertical cracks. `cuts`: how many
    big flat planes slice the sides (chunky facets). `tilt`: (about x, about
    z) degrees. `corners`: columns pushed out."""
    rnd = random.Random(seed)
    sx, sy, sz = (v / 2 for v in size)
    cols = []
    for k in range(n):
        th = 2 * math.pi * (k + rnd.uniform(-0.3, 0.3)) / n
        cols.append((th, rnd.uniform(0.86, 1.08) + (0.14 if k in corners else 0)))

    def profile(y):  # how wide the rock is at height y (-0.5 .. 0.5)
        return max(0.15, 1 - (abs(2 * y) ** 2.2) * 0.5) ** 0.7

    # the ring heights: a mid ring per band, lips either side of each groove
    ys = []
    for y0, y1, _ in bands:
        ys += [y0, y0 + (y1 - y0) / 3, y0 + 2 * (y1 - y0) / 3]
    ys.append(bands[-1][1])
    for g in grooves:
        ys += [g - 0.035, g + 0.035]
    ys = sorted(set(round(y, 4) for y in ys + list(grooves)))

    def tone_at(y):
        for y0, y1, t in bands:
            if y0 - 1e-6 <= y <= y1 + 1e-6:
                return t
        return T_STONE

    b = Build()
    rings = []
    for y in ys:
        groove = any(abs(y - g) < 1e-4 for g in grooves)
        sc = profile(y) * (0.9 if groove else 1.0)
        pts = []
        for th, r in cols:
            j = r * sc * (1 + rnd.uniform(-0.04, 0.04))
            pts.append(Vector((sx * j * math.cos(th), sy * 2 * y + rnd.uniform(-0.03, 0.03), sz * j * math.sin(th))))
        rings.append((y, pts))
    # vertical cracks: pull columns in
    crack_faces = []
    for k, y0, y1, depth in cracks:
        for y, pts in rings:
            if y0 <= y <= y1:
                f = depth * math.sin(math.pi * (y - y0) / max(1e-6, y1 - y0)) ** 0.5
                pts[k].x *= 1 - f
                pts[k].z *= 1 - f
        crack_faces.append((k, y0, y1))
    # domed caps
    def dome(ring_pts, ytop, rise, steps, up):
        out = []
        for s in range(1, steps + 1):
            phi = (math.pi / 2) * s / (steps + 0.35)
            f = math.cos(phi)
            pts = [Vector((p.x * f + rnd.uniform(-0.05, 0.05), ytop + (1 if up else -1) * rise * math.sin(phi) + rnd.uniform(-0.04, 0.04), p.z * f + rnd.uniform(-0.05, 0.05))) for p in ring_pts]
            out.append(pts)
        return out

    tops = dome(rings[-1][1], sum(p.y for p in rings[-1][1]) / n, sy * 0.42, 3, True)
    bots = dome(rings[0][1], sum(p.y for p in rings[0][1]) / n, sy * 0.22, 2, False)
    all_rings = [p for p in bots[::-1]] + [pts for _, pts in rings] + tops
    ring_y = [-0.6] * len(bots) + [y for y, _ in rings] + [0.6] * len(tops)
    # big flat cuts: vertices past a plane slide onto it
    pts_all = [p for ring in all_rings for p in ring]
    for _ in range(cuts):
        az = rnd.uniform(0, 2 * math.pi)
        el = math.radians(rnd.uniform(-25, 45))
        nrm = Vector((math.cos(el) * math.cos(az), math.sin(el), math.cos(el) * math.sin(az)))
        far = max(p.dot(nrm) for p in pts_all)
        d = far * rnd.uniform(0.84, 0.91)
        for p in pts_all:
            over = p.dot(nrm) - d
            if over > 0:
                p -= nrm * over
    verts = [[b.v(tuple(p)) for p in ring] for ring in all_rings]
    caps_tone_top, caps_tone_bot = tone_at(0.5), T_STRATA
    for i in range(len(all_rings) - 1):
        ya, yb = ring_y[i], ring_y[i + 1]
        mid = (ya + yb) / 2
        if mid > 0.5:
            tone = caps_tone_top
        elif mid < -0.5:
            tone = caps_tone_bot
        elif any(min(ya, yb) - 1e-4 <= g <= max(ya, yb) + 1e-4 for g in grooves) and abs(ya - yb) < 0.05:
            tone = T_CREVICE
        else:
            tone = tone_at(mid)
        for k in range(n):
            k1 = (k + 1) % n
            t = tone
            for ck, y0, y1 in crack_faces:
                if (k == ck or k1 == ck) and y0 <= mid <= y1:
                    t = T_CREVICE
            b.face((verts[i][k], verts[i][k1], verts[i + 1][k1], verts[i + 1][k]), t)
    for ring, up, tone in ((verts[0], False, caps_tone_bot), (verts[-1], True, caps_tone_top)):
        c = Vector((0, 0, 0))
        for v in ring:
            c += R(v.co)
        c /= n
        c.y += (0.04 if up else -0.04)
        mv = b.v(tuple(c))
        for k in range(n):
            tri = (ring[k], ring[(k + 1) % n], mv)
            b.face(tri if up else tri[::-1], tone)
    m = Matrix.Rotation(math.radians(tilt[0]), 4, "X") @ Matrix.Rotation(math.radians(tilt[1]), 4, "Z")
    for v in b.bm.verts:
        v.co = TB(m @ R(v.co))
    return b.finish(name)


boulder1 = boulder(
    "Boulder1", 4, 18, (3.0, 2.0, 2.7),
    bands=[(-0.5, -0.22, T_STRATA), (-0.22, 0.02, T_STONE), (0.02, 0.14, T_STRATA), (0.14, 0.5, T_STONE)],
    grooves=(-0.22, 0.14),
    cracks=[(4, -0.4, 0.3, 0.2), (12, -0.15, 0.45, 0.16)],
    cuts=7, tilt=(6, -8), corners=(1, 8, 14),
)
boulder2 = boulder(
    "Boulder2", 9, 17, (3.4, 1.3, 2.6),
    bands=[(-0.5, -0.12, T_STRATA), (-0.12, 0.2, T_STONE), (0.2, 0.32, T_STRATA), (0.32, 0.5, T_STONE)],
    grooves=(-0.12, 0.2),
    cracks=[(7, -0.35, 0.4, 0.18)],
    cuts=6, tilt=(-5, 10), corners=(0, 5, 10, 14),
)


# ---------------------------------------------------------------- debris
def rock(name, seed, size):
    rnd = random.Random(seed)
    pts = []
    for _ in range(18):
        while True:
            p = Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-1, 1)))
            if p.length <= 1:
                break
        pts.append(Vector((p.x * 0.5, p.y * 0.36, p.z * 0.44)) * size)
    b = Build()
    vs = [b.v(tuple(p)) for p in pts]
    bmesh.ops.convex_hull(b.bm, input=vs)
    for v in [v for v in b.bm.verts if not v.link_faces]:
        b.bm.verts.remove(v)
    bmesh.ops.recalc_face_normals(b.bm, faces=b.bm.faces)
    b.bm.normal_update()
    for f in b.bm.faces:
        n, c = R(f.normal), R(f.calc_center_median())
        if n.y > 0.45:
            t = T_STONE
        elif n.y < -0.55:
            t = T_CREVICE
        else:
            t = T_STRATA if c.y < -0.04 * size else T_STONE
        f[b.tone] = t
    return b.finish(name)


rocks = [rock("Rock1", 21, 0.97), rock("Rock2", 22, 0.8), rock("Rock3", 24, 0.7)]


# ---------------------------------------------------------------- sand mound
def sand_mound():
    rnd = random.Random(31)
    b = Build()
    seg = 56
    H = 0.8
    cracks = {3: 0.9, 13: 0.75, 22: 1.0, 33: 0.7, 44: 0.85}  # segment: reach (fraction of the slope)
    cols = []
    for k in range(seg):
        th = 2 * math.pi * k / seg
        r_in = 1.08 + (0.12 if k % 3 == 0 else 0.0) + rnd.uniform(-0.04, 0.07)  # broken, jagged crust
        r_crest = 1.32 + rnd.uniform(-0.04, 0.04)
        r_out = 2.0 * (1 + 0.04 * math.sin(3 * th + 1.1) + rnd.uniform(-0.03, 0.03))
        crest = H * (0.92 + 0.06 * math.sin(2 * th + 0.4)) + rnd.uniform(-0.03, 0.03)
        lip = crest * rnd.uniform(0.72, 0.86)
        prof = [
            (r_in - 0.16, 0.0),             # inside, at the ground
            (r_in - 0.08, lip * 0.7),       # the broken edge's underside
            (r_in, lip),                    # the lip
            (r_crest, crest),               # the crest
        ]
        for u in (0.22, 0.45, 0.68, 0.86):   # down the outside, a sand-pile curve
            prof.append((r_crest + (r_out - r_crest) * u, crest * (1 - u) ** 1.8 + rnd.uniform(-0.025, 0.025)))
        prof.append((r_out, 0.0))
        cols.append((th, prof))
    rows = len(cols[0][1])
    # cracks: lower a column down the slope
    for k, reach in cracks.items():
        th, prof = cols[k]
        for i in range(2, rows - 1):
            u = (i - 2) / (rows - 3)
            if u <= reach:
                r, y = prof[i]
                prof[i] = (r, y - 0.18 * (1 - u / reach * 0.7))
    verts = [[b.v((r * math.cos(th), y, r * math.sin(th))) for r, y in prof] for th, prof in cols]
    for k in range(seg):
        k1 = (k + 1) % seg
        for i in range(rows - 1):
            if i < 2:
                t = T_SHADOW  # the inside of the opening
            elif (k in cracks or k1 in cracks) and i < rows - 2:
                kk = k if k in cracks else k1
                u = (i - 2) / (rows - 3)
                t = T_SHADOW if u <= cracks[kk] * 0.85 else T_SAND
            else:
                t = T_SAND
            b.face((verts[k][i], verts[k1][i], verts[k1][i + 1], verts[k][i + 1]), t)
    # a few clumps of crust lying on the slope
    for th, r, s in ((0.6, 1.75, 0.2), (2.3, 1.85, 0.15), (3.9, 1.7, 0.22), (5.2, 1.9, 0.14)):
        cx, cz = r * math.cos(th), r * math.sin(th)
        u = (r - 1.32) / 0.68
        cy = 0.92 * H * max(0.0, 1 - u) ** 1.8
        pts = []
        for _ in range(9):
            pts.append((cx + rnd.uniform(-s, s), cy + rnd.uniform(-0.3 * s, 0.7 * s), cz + rnd.uniform(-s, s)))
        bm2 = Build()
        vs = [bm2.v(p) for p in pts]
        bmesh.ops.convex_hull(bm2.bm, input=vs)
        for v in [v for v in bm2.bm.verts if not v.link_faces]:
            bm2.bm.verts.remove(v)
        me = bpy.data.meshes.new("tmp")
        bm2.bm.to_mesh(me)
        bm2.bm.free()
        new = [b.bm.verts.new(v.co) for v in me.vertices]
        for p in me.polygons:
            b.face([new[i] for i in p.vertices], T_SAND)
        bpy.data.meshes.remove(me)
    return b.finish("SandMound", origin="base")


mound = sand_mound()

PIECES = [boulder1, boulder2] + rocks + [mound]

# ---------------------------------------------------------------- report + export
ORIGINS = {"SandMound": "centre of the base (y 0)"}
print("REPORT name | tris | size (x y z, studs) | box centre from origin (Roblox x y z) | origin")
for o in PIECES:
    lo, hi = box(o)
    s, c = hi - lo, (hi + lo) / 2
    print(f"REPORT {o.name} | {tris(o)} | {s.x:.2f} {s.y:.2f} {s.z:.2f} | {c.x:.2f} {c.y:.2f} {c.z:.2f} | {ORIGINS.get(o.name, 'centre of mass')}")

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
    scene.camera = lk.camera("Cam_" + name, eye, look, lens)
    scene.render.filepath = os.path.join(OUT, name)
    bpy.ops.render.render(write_still=True)
    print("rendered", scene.render.filepath)


def place(o, at, yaw=0.0):
    o.location = TB(at)
    o.rotation_euler[2] = math.radians(yaw)


if DO_RENDER:
    for o in PIECES:
        linearise(o)
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x, scene.render.resolution_y = 1400, 700
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.exposure = 0.35
    scene.display.render_aa = "8"
    sh = scene.display.shading
    sh.light, sh.color_type = "STUDIO", "VERTEX"
    sh.show_shadows = True
    sh.shadow_intensity = 0.35
    sh.show_object_outline = False
    world = bpy.data.worlds.new("Grey")
    world.color = (0.32, 0.33, 0.35)
    scene.world = world
    gb = bmesh.new()
    bmesh.ops.create_grid(gb, x_segments=1, y_segments=1, size=60)
    gm = bpy.data.meshes.new("Ground")
    gb.to_mesh(gm)
    gb.free()
    g = bpy.data.objects.new("Ground", gm)
    scene.collection.objects.link(g)
    ga = gm.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    for d in ga.data:
        d.color = (0.19, 0.2, 0.21, 1)

    def rest(o):  # sit a centre-of-mass piece on the ground
        lo, _ = box(o)
        return -lo.y

    place(boulder1, (-4.2, rest(boulder1), 0))
    place(boulder2, (-0.6, rest(boulder2), 0.4), 20)
    place(rocks[0], (1.9, rest(rocks[0]), -1.2), 30)
    place(rocks[1], (2.7, rest(rocks[1]), -1.0), 70)
    place(rocks[2], (3.3, rest(rocks[2]), -1.5))
    place(mound, (5.2, 0, 1.0))
    shoot("boulder_all.png", (-3.5, 7.0, -11.5), (0.6, 0.6, 0.3), 34)
    for o in rocks + [mound]:
        o.hide_render = True
    place(boulder1, (-1.9, rest(boulder1), 0))
    place(boulder2, (1.9, rest(boulder2), 0), 20)
    shoot("boulder_closeup.png", (-2.2, 3.6, -6.8), (0, 1.0, 0), 38)
    # a boulder half out of the mound, debris around it
    boulder2.hide_render = True
    mound.hide_render = False
    for o in rocks:
        o.hide_render = False
    place(mound, (0, 0, 0))
    place(boulder1, (0, 0.9, 0))
    place(rocks[0], (-1.4, 0.95, -1.5), 30)
    place(rocks[1], (1.9, 0.25, -1.1), 70)
    place(rocks[2], (0.6, 1.9, -1.0))
    shoot("boulder_emerge.png", (-3.2, 4.2, -6.8), (0, 0.7, 0), 38)
