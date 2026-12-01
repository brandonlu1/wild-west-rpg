"""
Coyotes and wolves: the realistic wolf (user, 2026-12-01: "redo the wolf
models ... make a more realistic blender model"). One smooth, skinned body
with an armature (the game moves its bones by code), plus rigid pieces that
ride a bone. The game scales and colours it per kind (Coyote, Wolf, Dire
Wolf; Shared/Monsters/Canine.luau). No textures.

  Body        ONE mesh: Blender's Skin modifier thickens an anatomical wolf
              skeleton (deep chest, tucked waist, neck ruff, long skull and
              muzzle, upright ears, bushy tail, dog legs) and Subdivision
              smooths it; skinned to the armature by automatic weights
  Armature    Hips (root), Spine, Chest, Neck, Head, Tail1-3, and per side
              FrontUpper, FrontLower, FrontPaw, HindUpper, HindLower, Hock,
              HindPaw (".R" / ".L")
  Jaw, Fangs, Eyes   rigid, on the Head bone (the jaw swings open)
  BackSpikes  rigid, on the Chest bone (the Dire Wolf's)

Measured in Studio (2026-12-01, probe): a skinned .glb arrives as a MeshPart
with nested Bone instances (bone +Y = head to tail, as in Blender);
Bone.WorldCFrame / Transform are writable from code and the mesh bends.
Changing MeshPart.Size scales the mesh but not the bones' offsets, so the
game places every bone itself.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/canine.py -- <out folder> [render] [export]
  export writes <out folder>/Canine.glb and src/ReplicatedStorage/Shared/Tables/CanineMesh.luau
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
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "CanineMesh.luau")


def to_blender(p):
    return Vector((-p[0], p[2], p[1]))


def to_roblox(v):
    return (-v[0], v[2], v[1])


# ---------------------------------------------------------------- the skeleton (Roblox axes, scale 1, ground at y 0, -z ahead)
# name: (position, (skin radius across, skin radius up/down))
J = {
    "nose": ((0, 4.12, -4.6), (0.11, 0.11)),
    "muzzle": ((0, 4.2, -4.05), (0.21, 0.2)),
    "stop": ((0, 4.32, -3.6), (0.32, 0.32)),
    "skull": ((0, 4.4, -3.2), (0.44, 0.42)),
    "neckTop": ((0, 4.3, -2.82), (0.55, 0.6)),
    "neckMid": ((0, 3.85, -2.3), (0.72, 0.85)),
    "withers": ((0, 3.4, -1.6), (0.72, 1.1)),
    "ribs": ((0, 3.38, -0.55), (0.7, 0.98)),
    "loin": ((0, 3.62, 0.6), (0.52, 0.6)),
    "croup": ((0, 3.68, 1.6), (0.62, 0.68)),
    "tailRoot": ((0, 3.78, 2.28), (0.3, 0.3)),
    "tail1": ((0, 3.35, 3.2), (0.42, 0.42)),
    "tail2": ((0, 2.65, 4.0), (0.48, 0.48)),
    "tailTip": ((0, 1.95, 4.62), (0.1, 0.1)),
}
SIDE = {  # right side; the left mirrors x
    "earBase": ((0.27, 4.72, -3.22), (0.2, 0.1)),
    "earTip": ((0.34, 5.32, -3.1), (0.03, 0.03)),
    "shoulder": ((0.5, 3.45, -1.5), (0.36, 0.5)),
    "elbow": ((0.55, 2.1, -1.3), (0.22, 0.22)),
    "wrist": ((0.55, 0.55, -1.5), (0.12, 0.12)),
    "paw": ((0.55, 0.18, -1.72), (0.17, 0.14)),
    "toe": ((0.55, 0.11, -1.95), (0.13, 0.08)),
    "hip": ((0.55, 3.5, 1.7), (0.44, 0.62)),
    "knee": ((0.6, 2.3, 1.2), (0.24, 0.24)),
    "hock": ((0.6, 1.05, 2.15), (0.12, 0.12)),
    "hpaw": ((0.6, 0.18, 1.85), (0.17, 0.14)),
    "htoe": ((0.6, 0.11, 1.62), (0.13, 0.08)),
}
for name, (p, r) in SIDE.items():
    J[name + ".R"] = (p, r)
    J[name + ".L"] = ((-p[0], p[1], p[2]), r)

EDGES = [
    ("nose", "muzzle"), ("muzzle", "stop"), ("stop", "skull"), ("skull", "neckTop"), ("neckTop", "neckMid"),
    ("neckMid", "withers"), ("withers", "ribs"), ("ribs", "loin"), ("loin", "croup"), ("croup", "tailRoot"),
    ("tailRoot", "tail1"), ("tail1", "tail2"), ("tail2", "tailTip"),
]
for s in (".R", ".L"):
    EDGES += [
        ("skull", "earBase" + s), ("earBase" + s, "earTip" + s),
        ("withers", "shoulder" + s), ("shoulder" + s, "elbow" + s), ("elbow" + s, "wrist" + s), ("wrist" + s, "paw" + s), ("paw" + s, "toe" + s),
        ("croup", "hip" + s), ("hip" + s, "knee" + s), ("knee" + s, "hock" + s), ("hock" + s, "hpaw" + s), ("hpaw" + s, "htoe" + s),
    ]

# Bones: name, head joint, tail joint, parent.
BONES = [
    ("Hips", "croup", "loin", None),
    ("Spine", "loin", "ribs", "Hips"),
    ("Chest", "ribs", "withers", "Spine"),
    ("Neck", "withers", "neckTop", "Chest"),
    ("Head", "neckTop", "nose", "Neck"),
    ("Tail1", "tailRoot", "tail1", "Hips"),
    ("Tail2", "tail1", "tail2", "Tail1"),
    ("Tail3", "tail2", "tailTip", "Tail2"),
]
for s in (".R", ".L"):
    BONES += [
        ("FrontUpper" + s, "shoulder" + s, "elbow" + s, "Chest"),
        ("FrontLower" + s, "elbow" + s, "wrist" + s, "FrontUpper" + s),
        ("FrontPaw" + s, "wrist" + s, "toe" + s, "FrontLower" + s),
        ("HindUpper" + s, "hip" + s, "knee" + s, "Hips"),
        ("HindLower" + s, "knee" + s, "hock" + s, "HindUpper" + s),
        ("Hock" + s, "hock" + s, "hpaw" + s, "HindLower" + s),
        ("HindPaw" + s, "hpaw" + s, "htoe" + s, "Hock" + s),
    ]


def jp(name):
    return Vector(J[name][0])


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
PLAIN = bpy.data.materials.new("Fur")


def activate(obj):
    for o in scene.objects:
        o.select_set(False)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


# ---------------------------------------------------------------- the body: skin modifier on the skeleton
def loft_path(bm, stations, n=24):
    """A closed tube through `stations` (Roblox axes): each is
    (centre, rx, top, bot) with its cross-section square to the path, the
    sides level (or facing ahead, for a near-vertical stretch)."""
    pts = [Vector(c) for c, _, _, _ in stations]
    rings = []
    for i, (c, rx, top, bot) in enumerate(stations):
        a = pts[max(i - 1, 0)]
        b = pts[min(i + 1, len(pts) - 1)]
        t = (b - a).normalized()
        hint = Vector((0, 1, 0)) if abs(t.y) < 0.8 else Vector((0, 0, -1))
        side = hint.cross(t).normalized()
        up = t.cross(side).normalized()
        if up.y < 0 and abs(t.y) < 0.8:
            side, up = -side, -up
        ring = []
        for k in range(n):
            th = 2 * math.pi * k / n
            cth, sth = math.cos(th), math.sin(th)
            h = top if sth > 0 else bot
            ring.append(bm.verts.new(to_blender(Vector(c) + side * (rx * cth) + up * (h * sth))))
        rings.append(ring)
    for ra, rb in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((ra[k], ra[(k + 1) % n], rb[(k + 1) % n], rb[k]))
    for ring, c in ((rings[0], pts[0]), (rings[-1], pts[-1])):
        cap = bm.verts.new(to_blender(c))
        for k in range(n):
            bm.faces.new((ring[k], ring[(k + 1) % n], cap))


# The spine, nose to rump: (centre, half width, height above, depth below).
SPINE = [
    ((0, 4.12, -4.62), 0.08, 0.06, 0.06),
    ((0, 4.15, -4.48), 0.19, 0.15, 0.14),
    ((0, 4.2, -4.05), 0.25, 0.21, 0.2),
    ((0, 4.32, -3.6), 0.35, 0.3, 0.23),
    ((0, 4.4, -3.2), 0.47, 0.38, 0.32),   # the skull, wide at the cheeks
    ((0, 4.33, -2.85), 0.49, 0.42, 0.44),
    ((0, 4.05, -2.45), 0.56, 0.5, 0.62),  # the throat
    ((0, 3.75, -2.0), 0.68, 0.62, 0.86),  # the ruff
    ((0, 3.38, -1.35), 0.7, 0.88, 1.08),  # the chest, deep
    ((0, 3.38, -0.45), 0.68, 0.84, 0.95),
    ((0, 3.6, 0.6), 0.5, 0.52, 0.45),     # the waist, tucked
    ((0, 3.62, 1.45), 0.62, 0.56, 0.62),  # the croup
    ((0, 3.6, 2.15), 0.5, 0.45, 0.55),
    ((0, 3.62, 2.5), 0.24, 0.22, 0.24),
]
TAIL_PATH = [
    ((0, 3.62, 2.35), 0.2, 0.2, 0.2),
    ((0, 3.3, 3.2), 0.38, 0.4, 0.36),
    ((0, 2.7, 3.95), 0.46, 0.46, 0.44),   # the brush
    ((0, 2.15, 4.45), 0.3, 0.3, 0.28),
    ((0, 1.9, 4.65), 0.06, 0.06, 0.06),
]


def leg_paths(s):
    x = 0.55 * s
    front = [
        ((x * 0.85, 3.55, -1.45), 0.34, 0.42, 0.42),
        ((x * 0.95, 2.9, -1.4), 0.28, 0.3, 0.3),
        ((x, 2.1, -1.3), 0.19, 0.19, 0.19),    # the elbow
        ((x, 1.2, -1.42), 0.15, 0.15, 0.15),
        ((x, 0.55, -1.5), 0.12, 0.12, 0.12),  # the wrist
        ((x, 0.2, -1.66), 0.18, 0.11, 0.1),
        ((x, 0.13, -1.95), 0.15, 0.08, 0.06),
    ]
    hind = [
        ((x * 0.85, 3.5, 1.75), 0.42, 0.5, 0.5),
        ((x * 1.05, 2.9, 1.5), 0.36, 0.36, 0.36),  # the thigh muscle
        ((x * 1.1, 2.3, 1.22), 0.2, 0.2, 0.2),     # the knee
        ((x * 1.1, 1.65, 1.7), 0.15, 0.15, 0.15),
        ((x * 1.1, 1.05, 2.15), 0.13, 0.13, 0.13),  # the hock
        ((x * 1.1, 0.5, 2.0), 0.12, 0.12, 0.12),
        ((x * 1.1, 0.2, 1.82), 0.18, 0.11, 0.1),
        ((x * 1.1, 0.13, 1.58), 0.15, 0.08, 0.06),
    ]
    return front, hind


def build_body():
    bm = bmesh.new()
    loft_path(bm, SPINE, n=28)
    loft_path(bm, TAIL_PATH, n=20)
    for side in (1, -1):
        for path in leg_paths(side):
            loft_path(bm, path, n=18)
        # An upright, pointed ear.
        loft_path(bm, [
            ((side * 0.28, 4.62, -3.0), 0.18, 0.1, 0.1),
            ((side * 0.31, 4.95, -2.94), 0.12, 0.07, 0.07),
            ((side * 0.34, 5.3, -2.88), 0.02, 0.02, 0.02),
        ], n=10)
    mesh = bpy.data.meshes.new("Body")
    bm.to_mesh(mesh)
    bm.free()
    body = bpy.data.objects.new("Body", mesh)
    scene.collection.objects.link(body)
    # Fuse the parts into one watertight surface, smooth it, then thin it out.
    remesh = body.modifiers.new("Fuse", "REMESH")
    remesh.mode = "VOXEL"
    remesh.voxel_size = 0.045
    smooth = body.modifiers.new("Smooth", "SMOOTH")
    smooth.factor = 0.6
    smooth.iterations = 6
    activate(body)
    bpy.ops.object.modifier_apply(modifier="Fuse")
    bpy.ops.object.modifier_apply(modifier="Smooth")
    tris = sum(len(poly.vertices) - 2 for poly in body.data.polygons)
    thin = body.modifiers.new("Thin", "DECIMATE")
    thin.ratio = min(1.0, TRIANGLES / max(tris, 1))
    bpy.ops.object.modifier_apply(modifier="Thin")
    for poly in body.data.polygons:
        poly.use_smooth = True
    body.data.materials.append(PLAIN)
    body.color = (122 / 255, 120 / 255, 118 / 255, 1)
    return body


TRIANGLES = 9000


def build_rig(body):
    arm_data = bpy.data.armatures.new("Rig")
    rig = bpy.data.objects.new("Rig", arm_data)
    scene.collection.objects.link(rig)
    activate(rig)
    bpy.ops.object.mode_set(mode="EDIT")
    made = {}
    for name, a, b, parent in BONES:
        bone = arm_data.edit_bones.new(name)
        bone.head = to_blender(jp(a))
        bone.tail = to_blender(jp(b))
        if parent:
            bone.parent = made[parent]
        made[name] = bone
    bpy.ops.object.mode_set(mode="OBJECT")
    for o in scene.objects:
        o.select_set(False)
    body.select_set(True)
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    return rig


# ---------------------------------------------------------------- rigid pieces (built in place, in Roblox axes)
def spow(v, e):
    return math.copysign(abs(v) ** e, v)


def loft(bm, rings_def, n=18):
    """rings_def: list of (centre (roblox), rx, ry). A tube through them along their order."""
    rings = []
    for centre, rx, ry in rings_def:
        c = Vector(centre)
        rings.append([bm.verts.new(to_blender(c + Vector((rx * math.cos(2 * math.pi * k / n), ry * math.sin(2 * math.pi * k / n), 0)))) for k in range(n)])
    for a, b in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    for ring, (centre, _, _) in ((rings[0], rings_def[0]), (rings[-1], rings_def[-1])):
        cap = bm.verts.new(to_blender(Vector(centre)))
        for k in range(n):
            bm.faces.new((ring[k], ring[(k + 1) % n], cap))


def horn(bm, base, direction, length, radius, bend=(0, 0, 0), samples=6, n=8):
    d = Vector(direction).normalized()
    ref = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
    u = d.cross(ref).normalized()
    w = d.cross(u).normalized()
    rings = []
    for s in range(samples + 1):
        t = s / samples
        centre = Vector(base) - d * radius * 0.5 + d * length * t + Vector(bend) * t * t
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


RIGID = {}  # name -> {obj, bone, colour role}
HINGE = Vector((0, 4.14, -3.0))  # where the jaw swings (Roblox axes)


def rigid(name, bone, role, build):
    bm = bmesh.new()
    build(bm)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(obj)
    obj.data.materials.append(PLAIN)
    RIGID[name] = {"obj": obj, "bone": bone, "role": role}
    return obj


def jaw(bm):
    # The lower jaw, from the hinge to under the nose, a little open-shaped.
    loft(bm, [
        ((0, 4.12, -3.05), 0.33, 0.16),
        ((0, 4.03, -3.55), 0.29, 0.14),
        ((0, 3.98, -4.05), 0.21, 0.11),
        ((0, 3.99, -4.45), 0.09, 0.06),
    ], n=16)
    for side in (-1, 1):
        horn(bm, (side * 0.13, 4.04, -4.28), (0, 1, -0.1), 0.2, 0.05, n=6)


def fangs(bm):
    for side in (-1, 1):
        horn(bm, (side * 0.15, 4.1, -4.35), (0, -1, -0.12), 0.3, 0.06, bend=(0, 0, 0.05), n=6)


def eyes(bm):
    for side in (-1, 1):
        ball(bm, (side * 0.3, 4.5, -3.47), 0.07, segs=8)


def spikes(bm):
    for k, (z, y) in enumerate([(-1.9, 4.45), (-1.3, 4.45), (-0.7, 4.35), (-0.1, 4.3), (0.5, 4.2), (1.1, 4.3)]):
        horn(bm, (0, y - 0.08, z), (0, 1, 0.5), 0.85 - abs(k - 1.5) * 0.08, 0.15, bend=(0, -0.05, 0.25), n=8)


body = build_body()
rig = build_rig(body)
rigid("Jaw", "Head", "pale", jaw)
rigid("Fangs", "Head", "tooth", fangs)
rigid("Eyes", "Head", "eye", eyes)
rigid("BackSpikes", "Chest", "bone", spikes)
ROLE = {"pale": (196, 192, 184), "tooth": (240, 236, 224), "eye": (255, 214, 60), "bone": (214, 200, 172)}
for item in RIGID.values():
    item["obj"].color = (*(c / 255 for c in ROLE[item["role"]]), 1)


# ---------------------------------------------------------------- renders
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
    ground = bpy.data.meshes.new("Ground")
    gbm = bmesh.new()
    bmesh.ops.create_grid(gbm, x_segments=1, y_segments=1, size=20)
    gbm.to_mesh(ground)
    g = bpy.data.objects.new("Ground", ground)
    g.color = (222 / 255, 190 / 255, 140 / 255, 1)
    scene.collection.objects.link(g)
    rig.hide_render = True
    cams = {
        "front34": camera("Front34", to_blender((7, 5.5, -8)), to_blender((0, 2.8, -0.5)), 40),
        "side": camera("Side", to_blender((13, 3.2, -0.2)), to_blender((0, 2.7, -0.2)), 40),
        "face": camera("Face", to_blender((2.0, 4.8, -7.5)), to_blender((0, 4.3, -3.8)), 40),
    }
    for name, cam in cams.items():
        scene.camera = cam
        scene.render.filepath = os.path.join(OUT, f"wolf_{name}.png")
        bpy.ops.render.render(write_still=True)
    print(f"rendered {len(cams)} views to {OUT}")


# ---------------------------------------------------------------- export
def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(t):
    return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"


if DO_EXPORT:
    for o in scene.objects:
        o.select_set(False)
    for o in [body, rig] + [r["obj"] for r in RIGID.values()]:
        o.select_set(True)
    glb = os.path.join(OUT, "Canine.glb")
    bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_yup=True, export_apply=False)
    tris = sum(len(p.vertices) - 2 for p in body.data.polygons)
    print(f"exported the body ({tris} triangles), {len(BONES)} bones and {len(RIGID)} rigid pieces to {glb}")

    bone_rows = []
    for name, a, b, parent in BONES:
        bone_rows.append(f'\t\t["{name}"] = {{ from = "{a}", to = "{b}", parent = {("\"" + parent + "\"") if parent else "nil"} }},')
    joint_rows = [f'\t\t["{n}"] = {vec(p)},' for n, (p, _) in J.items()]
    rigid_rows = []
    for name, item in RIGID.items():
        vs = [to_roblox(v.co) for v in item["obj"].data.vertices]
        lo = [min(v[i] for v in vs) for i in range(3)]
        hi = [max(v[i] for v in vs) for i in range(3)]
        centre = [(lo[i] + hi[i]) / 2 for i in range(3)]
        rigid_rows.append(f'\t\t{name} = {{ bone = "{item["bone"]}", at = {vec(centre)} }},')
    text = f'''--!strict
--[[
	CanineMesh: the Blender wolf, at scale 1 (Roblox axes, studs, ground at
	y 0, -z ahead). GENERATED by tools/monsters/canine.py (export); don't
	edit by hand, change the script and export again.

	The asset (MonsterArt.canine) holds `Body`, one skinned MeshPart with a
	Bone per entry in `bones` (each bone runs from joint `from` to joint `to`,
	+Y along it), and rigid MeshParts that ride a bone (`rigid`: each one's
	box centre in the standing pose; the game keeps it where it was relative
	to its bone). `joints` are the skeleton's points in the standing pose.
]]

local CanineMesh = {{
	hinge = {vec(tuple(HINGE))}, -- where the jaw swings
	joints = {{
{chr(10).join(joint_rows)}
	}},
	bones = {{
{chr(10).join(bone_rows)}
	}},
	rigid = {{
{chr(10).join(rigid_rows)}
	}},
}}

return CanineMesh
'''
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(text)
    print(f"wrote {TABLE}")
