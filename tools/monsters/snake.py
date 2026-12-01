"""
Rattlesnakes: the meshes for Roblox, the Luau table that places them, and
preview renders (user, 2026-12-01: "lets make a rattle snake monster. it
will slither and will try to lunge and bite the player if they get too
close ... two variants, regular and boss snake").

Same pipeline and style as tools/monsters/scorpion.py (monster proportions,
no textures, the game colours each piece):

  Head           a broad diamond viper head, brow ridges over the eyes, the
                 upper jaw only; the anchor is the back of the head (the neck
                 joint), the snout runs toward -z
  Jaw / Mouth    the lower jaw and the pink inside of the mouth, hinged at
                 the back of the head (the game swings them open)
  Fangs          two long curved fangs under the snout (white)
  Eyes           glowing (Neon in the game)
  Tongue         forked; flicks out of the mouth
  Segment        one body segment at unit thickness: a thick rounded tube
                 with a back ridge and a flat belly; the game sizes each of
                 the 16 segments (thick in the middle, thin at the neck and
                 tail) and stretches it between two spine joints
  SegmentSpiked  the boss's: the same with two spikes on the back
  Rattle         five bulging rings on the tip of the tail
  Horns          the boss's horns over the eyes

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/snake.py -- <out folder> [render] [export]

  export  writes <out folder>/Snake.glb and src/ReplicatedStorage/Shared/Tables/SnakeMesh.luau
Uploaded as a Model asset; its id goes in Shared/Tables/MonsterArt.luau (snake).
"""

import bpy
import bmesh
import math
import os
import sys
from mathutils import Matrix, Vector

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
DO_RENDER = "render" in ARGS[1:]
DO_EXPORT = "export" in ARGS[1:]
os.makedirs(OUT, exist_ok=True)
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "SnakeMesh.luau")

SEGMENT_CHORD = 1.0
SEGMENT_OVER = 0.45
# Body radius per segment, neck to tail (scale 1): must match Shared/Monsters/Snake.luau.
RADIUS = [0.57, 0.65, 0.74, 0.84, 0.92, 0.95, 0.95, 0.92, 0.86, 0.78, 0.68, 0.57, 0.46, 0.36, 0.28, 0.22]
HEAD_SCALE = 1.3  # the head, jaw, fangs, eyes, tongue, horns and rattle are built at this size


def to_blender(p):
    return Vector((-p[0], p[2], p[1]))


def to_roblox(v):
    return (-v[0], v[2], v[1])


def spow(v, e):
    return math.copysign(abs(v) ** e, v)


def catmull(keys, t, field):
    ts = [k["t"] for k in keys]
    if t <= ts[0]:
        return keys[0][field]
    if t >= ts[-1]:
        return keys[-1][field]
    i = max(j for j in range(len(ts) - 1) if ts[j] <= t)
    p0 = keys[max(i - 1, 0)][field]
    p1 = keys[i][field]
    p2 = keys[i + 1][field]
    p3 = keys[min(i + 2, len(keys) - 1)][field]
    u = (t - ts[i]) / (ts[i + 1] - ts[i])
    return 0.5 * ((2 * p1) + (-p0 + p2) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u * u + (-p0 + 3 * p1 - 3 * p2 + p3) * u ** 3)


DEFAULTS = {"cx": 0.0, "cy": 0.0, "rx": 0.3, "top": 0.3, "bot": 0.3, "p": 2.0, "keel": 0.0, "keelAt": 0.35, "keelW": 0.1, "crest": 0.0}


def loft(bm, keys, z0, z1, samples=16, n=24):
    keys = [{**DEFAULTS, **k} for k in keys]
    rings = []
    for s in range(samples + 1):
        t = s / samples
        f = {name: catmull(keys, t, name) for name in DEFAULTS}
        z = z0 + (z1 - z0) * t
        e = 2 / max(f["p"], 1.2)
        ring = []
        for k in range(n):
            th = 2 * math.pi * k / n
            c, sn = math.cos(th), math.sin(th)
            x = f["rx"] * spow(c, e)
            y = (f["top"] if sn > 0 else f["bot"]) * spow(sn, e)
            if sn > 0:
                w = max(f["keelW"] * f["rx"], 1e-3)
                if f["keel"] > 0:
                    for side in (-1, 1):
                        d = (x - side * f["keelAt"] * f["rx"]) / w
                        y += f["keel"] * math.exp(-d * d)
                if f["crest"] > 0:
                    d = x / max(0.14 * f["rx"], 1e-3)
                    y += f["crest"] * math.exp(-d * d)
            ring.append(bm.verts.new(to_blender((f["cx"] + x, f["cy"] + y, z))))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    for ring, t, zc in ((rings[0], 0, z0), (rings[-1], 1, z1)):
        centre = bm.verts.new(to_blender((catmull(keys, t, "cx"), catmull(keys, t, "cy"), zc)))
        for k in range(n):
            bm.faces.new((ring[k], ring[(k + 1) % n], centre))


def horn(bm, base, direction, length, radius, bend=(0, 0, 0), samples=8, n=8):
    d = Vector(direction).normalized()
    b = Vector(bend)
    ref = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
    u = d.cross(ref).normalized()
    w = d.cross(u).normalized()
    rings = []
    for s in range(samples + 1):
        t = s / samples
        centre = Vector(base) - d * radius * 0.5 + d * length * t + b * t * t
        r = radius * (1 - t) ** 0.9 + 0.004
        rings.append([bm.verts.new(to_blender(centre + (u * math.cos(2 * math.pi * k / n) + w * math.sin(2 * math.pi * k / n)) * r)) for k in range(n)])
    for ra, rb in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((ra[k], ra[(k + 1) % n], rb[(k + 1) % n], rb[k]))
    cap = bm.verts.new(to_blender(Vector(base) - d * radius * 0.5))
    for k in range(n):
        bm.faces.new((rings[0][k], rings[0][(k + 1) % n], cap))


def ball(bm, centre, r, segs=10):
    m = bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=max(6, segs // 2), radius=r)
    bmesh.ops.translate(bm, verts=m["verts"], vec=to_blender(centre))


def finish(name, bm):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def centred(name, build, scale=1.0):
    bm = bmesh.new()
    build(bm)
    if scale != 1.0:
        bmesh.ops.scale(bm, vec=(scale, scale, scale), verts=bm.verts)
    lo = Vector((min(v.co.x for v in bm.verts), min(v.co.y for v in bm.verts), min(v.co.z for v in bm.verts)))
    hi = Vector((max(v.co.x for v in bm.verts), max(v.co.y for v in bm.verts), max(v.co.z for v in bm.verts)))
    bmesh.ops.translate(bm, verts=bm.verts, vec=-(lo + hi) / 2)
    return finish(name, bm), (lo + hi) / 2


# ---------------------------------------------------------------- scene
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "BLENDER_WORKBENCH"
scene.render.resolution_x, scene.render.resolution_y = 1280, 720
scene.render.image_settings.file_format = "PNG"
scene.view_settings.view_transform = "Standard"
scene.display.render_aa = "8"
sh = scene.display.shading
sh.light = "STUDIO"
sh.color_type = "OBJECT"
sh.show_shadows = True
sh.show_cavity = True
sh.cavity_type = "BOTH"
world = bpy.data.worlds.new("Sky")
world.color = (0.55, 0.62, 0.72)
scene.world = world
PLAIN = bpy.data.materials.new("Scales")

ROLE = {
    "head": (120, 94, 62), "jaw": (196, 172, 130), "mouth": (176, 70, 84), "fang": (240, 236, 224),
    "eye": (255, 160, 40), "tongue": (50, 22, 28), "body": (150, 118, 76), "band": (104, 78, 50),
    "rattle": (176, 156, 116), "horn": (214, 200, 172),
}

pieces = {}


def piece(name, kind, role, build, chord=None, scale=1.0):
    obj, centre = centred(name, build, scale)
    obj.data.materials.append(PLAIN)
    obj.color = (*(c / 255 for c in ROLE[role]), 1)
    pieces[name] = {"obj": obj, "kind": kind, "centre": centre, "chord": chord}
    return obj


# ---------------------------------------------------------------- head (anchor: the back of the head, snout toward -z)
HEAD_LEN = 1.9
HEAD_KEYS = [
    {"t": 0.0, "rx": 0.42, "top": 0.3, "bot": 0.16, "p": 2.6},
    {"t": 0.18, "rx": 0.66, "top": 0.36, "bot": 0.2, "p": 2.8},  # the wide jaw muscles: the viper's diamond
    {"t": 0.45, "rx": 0.6, "top": 0.36, "bot": 0.2, "p": 2.8, "keel": 0.08, "keelAt": 0.62, "keelW": 0.1},
    {"t": 0.8, "rx": 0.4, "top": 0.28, "bot": 0.16, "p": 2.6},
    {"t": 1.0, "rx": 0.2, "top": 0.16, "bot": 0.1, "p": 2.4, "cy": -0.04},
]


def head(bm):
    loft(bm, HEAD_KEYS, 0.0, -HEAD_LEN, samples=20, n=28)
    # Brow ridges over the eyes, and two nostril bumps.
    for side in (-1, 1):
        loft(bm, [
            {"t": 0.0, "cx": side * 0.36, "cy": 0.3, "rx": 0.05, "top": 0.03, "bot": 0.03},
            {"t": 0.5, "cx": side * 0.42, "cy": 0.38, "rx": 0.16, "top": 0.12, "bot": 0.06},
            {"t": 1.0, "cx": side * 0.38, "cy": 0.3, "rx": 0.05, "top": 0.03, "bot": 0.03},
        ], -0.45, -1.05, samples=6, n=10)
        ball(bm, (side * 0.12, 0.1, -HEAD_LEN + 0.12), 0.06, segs=6)


def jaw(bm):
    # Hinged at the anchor (the back of the head, a little low).
    loft(bm, [
        {"t": 0.0, "rx": 0.4, "top": 0.06, "bot": 0.14, "p": 2.6},
        {"t": 0.2, "rx": 0.55, "top": 0.07, "bot": 0.2, "p": 2.6},
        {"t": 0.6, "rx": 0.44, "top": 0.06, "bot": 0.16, "p": 2.4},
        {"t": 1.0, "rx": 0.16, "top": 0.04, "bot": 0.08, "p": 2.2},
    ], 0.0, -HEAD_LEN * 0.92, samples=14, n=20)


def mouth(bm):
    # The pink floor of the open mouth, on top of the jaw.
    loft(bm, [
        {"t": 0.0, "rx": 0.3, "top": 0.03, "bot": 0.02, "cy": 0.07},
        {"t": 0.3, "rx": 0.42, "top": 0.04, "bot": 0.02, "cy": 0.08},
        {"t": 1.0, "rx": 0.12, "top": 0.03, "bot": 0.02, "cy": 0.06},
    ], -0.1, -HEAD_LEN * 0.85, samples=10, n=14)


def fangs(bm):
    for side in (-1, 1):
        horn(bm, (side * 0.17, -0.08, -HEAD_LEN + 0.42), (0, -1, 0.15), 0.55, 0.06, bend=(0, 0, 0.18), samples=8, n=8)


def eyes(bm):
    for side in (-1, 1):
        ball(bm, (side * 0.58, 0.2, -0.72), 0.14, segs=10)


def tongue(bm):
    # Anchor: where it leaves the mouth; it runs toward -z and forks.
    loft(bm, [
        {"t": 0.0, "rx": 0.04, "top": 0.025, "bot": 0.025},
        {"t": 1.0, "rx": 0.035, "top": 0.02, "bot": 0.02},
    ], 0.0, -0.55, samples=4, n=8)
    for side in (-1, 1):
        horn(bm, (0, 0, -0.52), (side * 0.45, 0, -1), 0.4, 0.035, samples=4, n=6)


def horns(bm):
    # The boss's: a curved horn over each eye, and a short row down the skull.
    for side in (-1, 1):
        horn(bm, (side * 0.4, 0.42, -0.75), (side * 0.35, 0.8, 0.7), 1.0, 0.13, bend=(0, -0.15, 0.25), samples=10, n=10)
    for z in (-0.15, -0.4):
        horn(bm, (0, 0.38, z), (0, 1, 0.5), 0.35, 0.08, samples=5, n=8)


piece("Head", "head", "head", head, scale=HEAD_SCALE)
piece("Jaw", "jaw", "jaw", jaw, scale=HEAD_SCALE)
piece("Mouth", "jaw", "mouth", mouth, scale=HEAD_SCALE)
piece("Fangs", "head", "fang", fangs, scale=HEAD_SCALE)
piece("Eyes", "head", "eye", eyes, scale=HEAD_SCALE)
piece("Tongue", "tongue", "tongue", tongue, scale=HEAD_SCALE)
piece("Horns", "head", "horn", horns, scale=HEAD_SCALE)


# ---------------------------------------------------------------- body (unit thickness; anchor: the middle of the joint axis)
SEG_KEYS = [
    {"t": 0.0, "rx": 0.84, "top": 0.8, "bot": 0.62, "p": 2.4},
    {"t": 0.25, "rx": 1.0, "top": 0.95, "bot": 0.72, "p": 2.5, "crest": 0.1, "keel": 0.04, "keelAt": 0.55},
    {"t": 0.75, "rx": 1.0, "top": 0.95, "bot": 0.72, "p": 2.5, "crest": 0.1, "keel": 0.04, "keelAt": 0.55},
    {"t": 1.0, "rx": 0.84, "top": 0.8, "bot": 0.62, "p": 2.4},
]
HALF = SEGMENT_CHORD / 2 + SEGMENT_OVER / 2


def segment(bm):
    loft(bm, SEG_KEYS, HALF, -HALF, samples=10, n=24)


def segment_spiked(bm):
    loft(bm, SEG_KEYS, HALF, -HALF, samples=10, n=24)
    horn(bm, (0, 1.0, 0.1), (0, 1, 0.6), 0.75, 0.2, bend=(0, -0.05, 0.2), samples=6, n=8)


def rattle(bm):
    # Anchor: where it joins the tail tip; it runs toward -z.
    z = 0.0
    for i, r in enumerate((0.3, 0.28, 0.25, 0.22, 0.18)):
        length = 0.3
        loft(bm, [
            {"t": 0.0, "rx": r * 0.6, "top": r * 0.5, "bot": r * 0.5, "p": 2.4},
            {"t": 0.45, "rx": r, "top": r * 0.8, "bot": r * 0.8, "p": 2.4},
            {"t": 1.0, "rx": r * 0.55, "top": r * 0.45, "bot": r * 0.45, "p": 2.4},
        ], z, z - length, samples=6, n=16)
        z -= length * 0.85


piece("Segment", "segment", "body", segment, chord=SEGMENT_CHORD)
piece("SegmentSpiked", "segment", "band", segment_spiked, chord=SEGMENT_CHORD)
piece("Rattle", "rattle", "rattle", rattle, scale=HEAD_SCALE)


# ---------------------------------------------------------------- the alert pose (renders only)
def v(t):
    return Vector(t)


def place(obj, origin, forward, up, centre_off, scale=(1, 1, 1)):
    f = forward.normalized()
    u = (up - f * up.dot(f)).normalized()
    r = u.cross(-f)
    rb, ub, bb = to_blender(r), to_blender(u), to_blender(-f)
    m = Matrix(((-rb.x, bb.x, ub.x), (-rb.y, bb.y, ub.y), (-rb.z, bb.z, ub.z)))
    world_off = r * centre_off.x + u * centre_off.y + (-f) * centre_off.z
    # scale is in Roblox local axes (x, y, z); Blender local axes are (x, roblox z, roblox y).
    obj.matrix_world = Matrix.Translation(to_blender(origin + world_off)) @ m.to_4x4() @ Matrix.Diagonal((scale[0], scale[2], scale[1], 1))


def copy(name):
    o = pieces[name]["obj"].copy()
    o.color = pieces[name]["obj"].color
    bpy.context.scene.collection.objects.link(o)
    return o


def local_centre(name):
    return v(to_roblox(pieces[name]["centre"]))


def bezier(p0, p1, p2, p3, t):
    u = 1 - t
    return p0 * u ** 3 + p1 * 3 * u * u * t + p2 * 3 * u * t * t + p3 * t ** 3


def pose(boss=False):
    # Neck raised in an S, body lying in a wave behind, rattle up.
    root = v((0, RADIUS[3], 0))
    head_base = v((0, 2.2, -1.6))
    head_dir = v((0, -0.25, -1)).normalized()
    joints = [bezier(root, root + v((0, 1.6, -0.2)), head_base - head_dir * 1.2 + v((0, -0.4, 0)), head_base, t / 3) for t in (3, 2, 1, 0)]
    # joints[0] = head base ... joints[3] = root
    for k in range(4, 17):
        d = k - 3
        z = d * SEGMENT_CHORD * 0.92
        x = math.sin(d / 4.5 * 2 * math.pi) * 0.9
        y = RADIUS[k - 1] if k - 1 < len(RADIUS) else 0.16
        if k >= 14:
            y += (k - 13) * 0.35
        joints.append(v((x, y, z)))
    for k in range(1, 17):
        a, b = joints[k - 1], joints[k]
        name = "SegmentSpiked" if boss and 3 <= k <= 12 else "Segment"
        o = copy(name)
        r = RADIUS[k - 1]
        if not boss:
            o.color = (*(c / 255 for c in ROLE["band" if k % 2 == 0 else "body"]), 1)
        length = (b - a).length
        off = local_centre(name)
        place(o, (a + b) / 2, b - a, v((0, 1, 0)), v((off.x * r, off.y * r, off.z * length / SEGMENT_CHORD)), (r, r, length / SEGMENT_CHORD))
    tail_dir = (joints[16] - joints[15]).normalized()
    place(copy("Rattle"), joints[16], tail_dir, v((0, 1, 0)), local_centre("Rattle"))
    for name in ("Head", "Fangs", "Eyes") + (("Horns",) if boss else ()):
        place(copy(name), head_base, head_dir, v((0, 1, 0)), local_centre(name))
    hinge = head_base + v((0, -0.12 * HEAD_SCALE, 0))
    jaw_dir = (head_dir + v((0, -0.5, 0))).normalized()
    for name in ("Jaw", "Mouth"):
        place(copy(name), hinge, jaw_dir, v((0, 1, 0)), local_centre(name))
    for name in pieces:
        pieces[name]["obj"].hide_render = True
    ground = bpy.data.meshes.new("Ground")
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=30)
    bm.to_mesh(ground)
    g = bpy.data.objects.new("Ground", ground)
    g.color = (222 / 255, 190 / 255, 140 / 255, 1)
    scene.collection.objects.link(g)


def camera(name, loc, look_at, lens):
    cd = bpy.data.cameras.new(name)
    cd.lens = lens
    c = bpy.data.objects.new(name, cd)
    scene.collection.objects.link(c)
    c.location = loc
    c.rotation_mode = "QUATERNION"
    c.rotation_quaternion = (Vector(look_at) - Vector(loc)).to_track_quat("-Z", "Y")
    return c


if DO_RENDER:
    pose(boss="boss" in ARGS[1:])
    cams = {
        "front34": camera("Front34", to_blender((9, 6, -10)), to_blender((0, 1.4, 1)), 40),
        "side": camera("Side", to_blender((18, 4, 4)), to_blender((0, 1.2, 4)), 40),
        "face": camera("Face", to_blender((2.5, 3, -6)), to_blender((0, 2.0, -2)), 40),
    }
    for name, cam in cams.items():
        scene.camera = cam
        scene.render.filepath = os.path.join(OUT, f"snake_{name}.png")
        bpy.ops.render.render(write_still=True)
    print(f"rendered {len(cams)} views to {OUT}")


# ---------------------------------------------------------------- export
def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(t):
    return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"


def size_of(obj):
    xs = [c.co.x for c in obj.data.vertices]
    ys = [c.co.y for c in obj.data.vertices]
    zs = [c.co.z for c in obj.data.vertices]
    return (max(xs) - min(xs), max(zs) - min(zs), max(ys) - min(ys))


if DO_EXPORT:
    for o in list(scene.objects):
        o.select_set(False)
    names = list(pieces)
    for name in names:
        o = pieces[name]["obj"]
        o.matrix_world = Matrix()
        o.select_set(True)
    glb = os.path.join(OUT, "Snake.glb")
    bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_yup=True, export_apply=True)
    tris = sum(sum(len(p.vertices) - 2 for p in pieces[n]["obj"].data.polygons) for n in names)
    print(f"exported {len(names)} pieces ({tris} triangles) to {glb}")
    rows = []
    for name in names:
        p = pieces[name]
        chord = f", chord = {num(p['chord'])}" if p["chord"] else ""
        rows.append(f'\t\t{name} = {{ kind = "{p["kind"]}", size = {vec(size_of(p["obj"]))}, at = {vec(to_roblox(p["centre"]))}{chord} }},')
    radius = ", ".join(num(r) for r in RADIUS)
    text = f'''--!strict
--[[
	SnakeMesh: every piece of the Blender rattlesnake, at scale 1 (Roblox
	axes, studs). GENERATED by tools/monsters/snake.py (export); don't edit
	by hand, change the script and export again.

	The meshes are the Model asset MonsterArt.snake (ReplicatedStorage.Art.snake
	once ArtService has loaded it), one MeshPart per piece, named as here.

	kind     head     rides the head: `at` is its box centre from the back of
	                  the head (the neck joint), in the head's frame (-z = snout)
	         jaw      rides the lower jaw: `at` from the hinge
	         tongue   `at` from where it leaves the mouth
	         segment  a body segment at unit thickness, spanning two spine
	                  joints `chord` apart (the game scales x and y by the
	                  segment's radius and stretches z in proportion)
	         rattle   `at` from where it joins the tail tip
	headLength  the head, back to snout tip; radius: each segment's radius, neck to tail
]]

export type Piece = {{ kind: string, size: Vector3, at: Vector3, chord: number? }}

local SnakeMesh: {{ pieces: {{ [string]: Piece }}, headLength: number, radius: {{ number }} }} = {{
	headLength = {num(HEAD_LEN * HEAD_SCALE)},
	radius = {{ {radius} }},
	pieces = {{
{chr(10).join(rows)}
	}},
}}

return SnakeMesh
'''
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(text)
    print(f"wrote {TABLE}")
