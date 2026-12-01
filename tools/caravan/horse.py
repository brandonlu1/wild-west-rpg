"""
The horse, its saddle and its draft harness (user, 2026-12-01: "make a horse
that will look kinda realistic, and will be able to be mounted by NPC's
players, and will have another asset to strap them to the caravan so they can
pull it").

Three assets come out of this one script, because the tack is shaped around
the horse's standing pose:

  Horse.glb    Body  ONE skinned mesh (anatomical lofts fused by a voxel
                     remesh: long head with deep jowls, arched neck, high
                     withers, deep barrel, round croup, slender legs with
                     knees, hocks and fetlocks), skinned to a 26-bone
                     armature by automatic weights
               Hair  a second skinned mesh on the same armature: mane,
                     forelock and tail (coloured apart from the coat)
               Hoof.FR/FL/HR/HL, Eyes   rigid, ride a bone
  Saddle.glb   riding tack (rigid, on the Chest / Head bones): blanket,
               western saddle (seat, horn, cantle, skirts), fenders and
               stirrups, bridle and bit
  Harness.glb  draft tack (rigid): collar and hames (Neck1), back pad and
               belly band (Chest), breeching (Hips), blinker bridle (Head);
               the wagon end of the hitch lives in tools/caravan/wagon.py

Roblox axes (x right, y up, -z ahead), scale 1, ground at y 0. Withers at
5 studs: a 1.6 m horse next to a 5.5 stud (1.75 m) R15 player.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/caravan/horse.py -- <out folder> [render] [export]
  export writes Horse.glb, Saddle.glb, Harness.glb to <out folder> and
  src/ReplicatedStorage/Shared/Tables/HorseMesh.luau
"""

import bpy
import bmesh
import math
import os
import sys
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
DO_RENDER = "render" in ARGS[1:]
DO_EXPORT = "export" in ARGS[1:]
os.makedirs(OUT, exist_ok=True)
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "HorseMesh.luau")


def to_blender(p):
    return Vector((-p[0], p[2], p[1]))


def to_roblox(v):
    return (-v[0], v[2], v[1])


# ---------------------------------------------------------------- the skeleton (joint points, Roblox axes)
J = {
    "croup": (0, 4.45, 2.2),
    "loin": (0, 4.5, 0.85),
    "back": (0, 4.42, -0.35),
    "withers": (0, 4.6, -1.5),
    "neckMid": (0, 5.45, -2.98),
    "poll": (0, 6.4, -4.05),
    "nose": (0, 5.0, -5.45),
    "tailRoot": (0, 4.3, 3.0),
    "tail1": (0, 3.55, 3.4),
    "tail2": (0, 2.5, 3.55),
    "tailTip": (0, 1.35, 3.5),
}
SIDE = {  # right side; the left mirrors x
    "scapula": (0.55, 4.45, -1.5),   # top of the shoulder blade: the front leg swings here
    "elbow": (0.62, 2.62, -1.5),
    "knee": (0.6, 1.45, -1.62),      # the carpus
    "fetlock": (0.6, 0.55, -1.66),
    "toe": (0.6, 0.0, -1.92),        # front of the hoof, on the ground
    "hip": (0.62, 4.15, 1.9),
    "stifle": (0.7, 3.0, 1.38),
    "hock": (0.64, 1.8, 2.42),
    "hfetlock": (0.62, 0.55, 2.2),
    "htoe": (0.62, 0.0, 1.96),
}
for name, p in SIDE.items():
    J[name + ".R"] = p
    J[name + ".L"] = (-p[0], p[1], p[2])

# Bones: name, head joint, tail joint, parent.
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


def jp(name):
    return Vector(J[name])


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
PLAIN = bpy.data.materials.new("Plain")

COAT = (122, 70, 38)      # a bay, for the renders; the game colours per horse
HAIR = (34, 26, 22)
HOOF = (52, 44, 38)
LEATHER = (98, 58, 32)
DARK_LEATHER = (60, 36, 22)
BLANKET = (150, 48, 40)
METAL = (150, 146, 138)
BRASS = (196, 156, 72)
COLLAR = (70, 42, 26)
WOOL = (196, 180, 150)


def activate(obj):
    for o in scene.objects:
        o.select_set(False)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def colour(obj, rgb):
    obj.color = (*(c / 255 for c in rgb), 1)


# ---------------------------------------------------------------- lofting
def loft_path(bm, stations, n=24, side=Vector((1, 0, 0))):
    """A closed tube through `stations` (Roblox axes), each (centre, half
    width, top, bottom): cross-sections square to the path, `side` across,
    `top` on the side of t x side (up for a path running backward, forward
    for a path running down)."""
    pts = [Vector(c) for c, _, _, _ in stations]
    rings = []
    for i, (c, rx, top, bot) in enumerate(stations):
        a = pts[max(i - 1, 0)]
        b = pts[min(i + 1, len(pts) - 1)]
        t = (b - a).normalized()
        sd = (side - t * side.dot(t)).normalized()
        up = t.cross(sd).normalized()
        ring = []
        for k in range(n):
            th = 2 * math.pi * k / n
            cth, sth = math.cos(th), math.sin(th)
            h = top if sth > 0 else bot
            ring.append(bm.verts.new(to_blender(Vector(c) + sd * (rx * cth) + up * (h * sth))))
        rings.append(ring)
    for ra, rb in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((ra[k], ra[(k + 1) % n], rb[(k + 1) % n], rb[k]))
    for ring, c in ((rings[0], pts[0]), (rings[-1], pts[-1])):
        cap = bm.verts.new(to_blender(c))
        for k in range(n):
            bm.faces.new((ring[k], ring[(k + 1) % n], cap))


def blob(bm, centre, radii, segs=16):
    m = bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=max(8, segs // 2), radius=1.0)
    for v in m["verts"]:
        x, y, z = to_roblox(v.co)
        v.co = to_blender(Vector(centre) + Vector((x * radii[0], y * radii[1], z * radii[2])))


# Separate lofts for the body, the neck and the head (fused by the remesh),
# so the sharp turn at the poll doesn't crumple the cross-sections.
# Each station: (centre, half width, top, bottom).
BODY = [
    ((0, 4.02, -2.62), 0.42, 0.42, 0.62),  # the breast
    ((0, 4.22, -2.3), 0.66, 0.6, 1.05),
    ((0, 4.38, -1.65), 0.84, 0.66, 1.48),  # the withers and the deep girth
    ((0, 4.36, -0.9), 0.95, 0.6, 1.6),
    ((0, 4.34, -0.1), 1.03, 0.56, 1.58),   # the barrel
    ((0, 4.38, 0.7), 1.01, 0.54, 1.42),
    ((0, 4.44, 1.35), 0.96, 0.55, 1.2),    # the flank; the belly rises
    ((0, 4.46, 1.95), 0.94, 0.56, 1.08),   # the hindquarters
    ((0, 4.36, 2.45), 0.8, 0.62, 1.0),     # the croup
    ((0, 4.2, 2.85), 0.58, 0.52, 0.84),    # the buttocks
    ((0, 4.1, 3.06), 0.28, 0.28, 0.38),
]
NECK = [  # from inside the shoulders up to the poll; top = the crest
    ((0, 4.3, -1.75), 0.66, 0.36, 1.0),
    ((0, 4.9, -2.4), 0.52, 0.44, 1.0),
    ((0, 5.5, -3.05), 0.4, 0.44, 0.72),
    ((0, 5.98, -3.62), 0.34, 0.36, 0.44),
    ((0, 6.28, -3.98), 0.31, 0.3, 0.36),
    ((0, 6.4, -4.12), 0.26, 0.2, 0.25),
]
POLL = Vector((0, 6.4, -4.05))
NOSE = Vector((0, 5.0, -5.45))
HEAD_UP = Vector((0, 0.7071, -0.7071))  # the forehead side of the head
# Head stations nose to poll: (fraction toward the poll, half width, forehead side, jaw side).
HEAD = [
    (0.0, 0.14, 0.1, 0.1),
    (0.04, 0.27, 0.2, 0.3),    # the soft muzzle and lips
    (0.15, 0.29, 0.22, 0.3),
    (0.32, 0.25, 0.22, 0.24),  # the narrow face
    (0.5, 0.29, 0.25, 0.3),
    (0.66, 0.37, 0.27, 0.5),   # the cheeks begin
    (0.8, 0.41, 0.29, 0.64),   # the jowls
    (0.92, 0.37, 0.29, 0.56),
    (1.0, 0.29, 0.24, 0.36),
]


def head_point(f, up=0.0, x=0.0):
    return NOSE + (POLL - NOSE) * f + HEAD_UP * up + Vector((x, 0, 0))


def lerp_table(rows, key, value_count, at):
    """Interpolate rows sorted by `key(row)`; returns the values at `at`."""
    rows = sorted(rows, key=key)
    if at <= key(rows[0]):
        return rows[0]
    for a, b in zip(rows, rows[1:]):
        if key(a) <= at <= key(b):
            t = (at - key(a)) / max(key(b) - key(a), 1e-6)
            return tuple(
                tuple(x + (y - x) * t for x, y in zip(va, vb)) if isinstance(va, tuple) else va + (vb - va) * t
                for va, vb in zip(a, b)
            )
    return rows[-1]


def body_section(z):
    """The barrel's cross-section at z: (centre y, half width, top, bottom)."""
    c, hw, top, bot = lerp_table(BODY, lambda r: r[0][2], 4, z)
    return c[1], hw, top, bot


def body_x(z, y, grow=0.04):
    """How far out the body's side is at height y and depth z."""
    cy, hw, top, bot = body_section(z)
    h = top if y > cy else bot
    q = 1 - ((y - cy) / h) ** 2
    return (hw * math.sqrt(max(q, 0.0))) + grow


def body_loop(z, grow=0.04, arc=(-90.0, 270.0), n=28):
    """Points round the barrel at depth z (degrees from the right side, 90 = top)."""
    cy, hw, top, bot = body_section(z)
    pts = []
    for k in range(n + 1):
        th = math.radians(arc[0] + (arc[1] - arc[0]) * k / n)
        h = top if math.sin(th) > 0 else bot
        pts.append(((hw + grow) * math.cos(th), cy + (h + grow) * math.sin(th), z))
    return pts


def head_section(f):
    _, hw, top, bot = lerp_table(HEAD, lambda r: r[0], 4, f)
    return hw, top, bot


def head_loop(f, grow=0.03, n=24):
    hw, top, bot = head_section(f)
    pts = []
    for k in range(n + 1):
        th = 2 * math.pi * k / n
        h = top if math.sin(th) > 0 else bot
        pts.append(tuple(head_point(f, (h + grow) * math.sin(th), (hw + grow) * math.cos(th))))
    return pts


def front_leg(x):
    return [
        ((x * 0.9, 3.5, -1.72), 0.24, 0.36, 0.36),   # the arm, inside the body
        ((x, 2.62, -1.58), 0.27, 0.34, 0.36),        # the elbow, forearm muscle
        ((x, 2.05, -1.62), 0.2, 0.24, 0.24),
        ((x, 1.48, -1.64), 0.17, 0.2, 0.2),          # the knee
        ((x, 1.0, -1.65), 0.12, 0.14, 0.15),         # the cannon, slender
        ((x, 0.56, -1.67), 0.15, 0.18, 0.19),        # the fetlock
        ((x, 0.34, -1.79), 0.13, 0.13, 0.13),        # the pastern
        ((x, 0.24, -1.86), 0.17, 0.16, 0.18),        # the coronet
    ]


def hind_leg(x):
    return [
        ((x * 0.95, 3.25, 1.95), 0.28, 0.55, 0.55),  # the lower thigh, inside the body
        ((x * 1.0, 2.7, 1.85), 0.3, 0.44, 0.42),     # the gaskin top
        ((x * 0.98, 2.25, 2.12), 0.21, 0.3, 0.26),
        ((x * 0.95, 1.8, 2.4), 0.16, 0.22, 0.2),     # the hock
        ((x * 0.95, 1.2, 2.27), 0.12, 0.14, 0.15),   # the cannon
        ((x * 0.95, 0.56, 2.2), 0.15, 0.18, 0.19),   # the fetlock
        ((x * 0.95, 0.34, 2.08), 0.13, 0.13, 0.13),
        ((x * 0.95, 0.24, 2.01), 0.17, 0.16, 0.18),
    ]


TRIANGLES = 12000


def build_body():
    bm = bmesh.new()
    loft_path(bm, BODY, n=28)
    # The neck runs up toward the head, where loft_path's `top` is the throat side: pass (crest, throat) swapped.
    loft_path(bm, [(c, hw, throat, crest) for c, hw, crest, throat in NECK], n=24)
    loft_path(bm, [(tuple(head_point(f)), hw, top, bot) for f, hw, top, bot in HEAD], n=24)
    blob(bm, (0, 4.86, -1.4), (0.26, 0.18, 0.55))  # the withers ridge
    blob(bm, (0, 3.9, -2.12), (0.56, 0.56, 0.5))  # the breast between the forelegs
    for s in (1, -1):
        loft_path(bm, front_leg(0.6 * s), n=18)
        loft_path(bm, hind_leg(0.66 * s), n=18)
        # Shoulder and haunch muscle under the coat.
        blob(bm, (s * 0.52, 3.95, -1.75), (0.34, 0.9, 0.55))
        blob(bm, (s * 0.55, 3.75, 2.0), (0.36, 0.95, 0.78))
        # The round cheek (jaw muscle).
        blob(bm, tuple(head_point(0.8, -0.22, s * 0.2)), (0.22, 0.4, 0.38))
        # Ears: upright, pointed, cupped forward.
        base = head_point(1.0, 0.18, s * 0.17)
        loft_path(bm, [
            (tuple(base), 0.13, 0.09, 0.09),
            (tuple(base + Vector((s * 0.04, 0.22, 0.0))), 0.11, 0.07, 0.07),
            (tuple(base + Vector((s * 0.07, 0.44, 0.04))), 0.02, 0.02, 0.02),
        ], n=10)
        # Nostrils flare at the sides of the muzzle.
        blob(bm, tuple(head_point(0.07, 0.08, s * 0.2)), (0.1, 0.1, 0.12), segs=10)
    mesh = bpy.data.meshes.new("Body")
    bm.to_mesh(mesh)
    bm.free()
    body = bpy.data.objects.new("Body", mesh)
    scene.collection.objects.link(body)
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
    colour(body, COAT)
    return body


def build_hair():
    """Mane (falls to the right of the crest), forelock and tail, fused."""
    bm = bmesh.new()
    # The mane: a ribbon along the crest, poll to withers, hanging right.
    crest = []
    for u in (1.0, 0.86, 0.7, 0.54, 0.38, 0.22, 0.1):
        c, hw, cr, th, up, along = neck_section(u)
        tip = c + up * (cr - 0.02) + Vector((0.1, 0, 0))
        k = 1 - abs(u - 0.55) / 0.45  # fullest mid-neck
        crest.append((tuple(tip), 0.08 + 0.05 * k, 0.1 + 0.18 * k, 0.08 + 0.16 * k))
    loft_path(bm, crest, n=12, side=Vector((1, 0.35, 0)).normalized())
    # The forelock between the ears, over the brow.
    loft_path(bm, [
        (tuple(head_point(1.0, 0.27)), 0.14, 0.06, 0.06),
        (tuple(head_point(0.9, 0.31)), 0.16, 0.07, 0.06),
        (tuple(head_point(0.8, 0.31)), 0.12, 0.05, 0.05),
        (tuple(head_point(0.72, 0.29)), 0.04, 0.03, 0.03),
    ], n=10)
    # The tail: a short dock under hair that falls to the hocks.
    loft_path(bm, [
        ((0, 4.28, 2.98), 0.16, 0.16, 0.16),
        ((0, 4.05, 3.32), 0.22, 0.22, 0.2),
        ((0, 3.55, 3.5), 0.27, 0.26, 0.24),
        ((0, 2.8, 3.62), 0.3, 0.26, 0.24),
        ((0, 2.0, 3.62), 0.28, 0.22, 0.2),
        ((0, 1.5, 3.55), 0.2, 0.14, 0.14),
        ((0, 1.25, 3.5), 0.05, 0.04, 0.04),
    ], n=14)
    mesh = bpy.data.meshes.new("Hair")
    bm.to_mesh(mesh)
    bm.free()
    hair = bpy.data.objects.new("Hair", mesh)
    scene.collection.objects.link(hair)
    remesh = hair.modifiers.new("Fuse", "REMESH")
    remesh.mode = "VOXEL"
    remesh.voxel_size = 0.035
    smooth = hair.modifiers.new("Smooth", "SMOOTH")
    smooth.factor = 0.5
    smooth.iterations = 4
    activate(hair)
    bpy.ops.object.modifier_apply(modifier="Fuse")
    bpy.ops.object.modifier_apply(modifier="Smooth")
    tris = sum(len(poly.vertices) - 2 for poly in hair.data.polygons)
    thin = hair.modifiers.new("Thin", "DECIMATE")
    thin.ratio = min(1.0, 3500 / max(tris, 1))
    bpy.ops.object.modifier_apply(modifier="Thin")
    for poly in hair.data.polygons:
        poly.use_smooth = True
    hair.data.materials.append(PLAIN)
    colour(hair, HAIR)
    return hair


def build_rig(meshes):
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
    for mesh in meshes:
        for o in scene.objects:
            o.select_set(False)
        mesh.select_set(True)
        rig.select_set(True)
        bpy.context.view_layer.objects.active = rig
        bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    return rig


# ---------------------------------------------------------------- rigid pieces
PIECES = {}  # name -> {obj, bone, set}


def piece(name, bone, rgb, build, group):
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
    colour(obj, rgb)
    PIECES[name] = {"obj": obj, "bone": bone, "set": group}
    return obj


def ring(bm, centre, axis, radius, tube, n=24, m=8, squash=(1.0, 1.0)):
    """A torus about `axis` (Roblox), squashed across its two in-plane axes."""
    a = Vector(axis).normalized()
    ref = Vector((0, 1, 0)) if abs(a.y) < 0.9 else Vector((1, 0, 0))
    u = a.cross(ref).normalized()
    w = a.cross(u).normalized()
    rings = []
    for i in range(n):
        th = 2 * math.pi * i / n
        c = Vector(centre) + (u * (math.cos(th) * radius * squash[0]) + w * (math.sin(th) * radius * squash[1]))
        out = (c - Vector(centre)).normalized()
        rings.append([bm.verts.new(to_blender(c + out * (tube * math.cos(2 * math.pi * k / m)) + a * (tube * math.sin(2 * math.pi * k / m)))) for k in range(m)])
    for i in range(n):
        ra, rb = rings[i], rings[(i + 1) % n]
        for k in range(m):
            bm.faces.new((ra[k], ra[(k + 1) % m], rb[(k + 1) % m], rb[k]))


def box(bm, centre, size, rot=None):
    m = bmesh.ops.create_cube(bm, size=1.0)
    for v in m["verts"]:
        x, y, z = to_roblox(v.co)
        p = Vector((x * size[0], y * size[1], z * size[2]))
        if rot:
            p = rot @ p
        v.co = to_blender(Vector(centre) + p)


def rod(bm, a, b, r, n=8):
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    ref = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
    u = d.cross(ref).normalized()
    w = d.cross(u).normalized()
    ra = [bm.verts.new(to_blender(a + (u * math.cos(2 * math.pi * k / n) + w * math.sin(2 * math.pi * k / n)) * r)) for k in range(n)]
    rb = [bm.verts.new(to_blender(b + (u * math.cos(2 * math.pi * k / n) + w * math.sin(2 * math.pi * k / n)) * r)) for k in range(n)]
    for k in range(n):
        bm.faces.new((ra[k], ra[(k + 1) % n], rb[(k + 1) % n], rb[k]))
    bm.faces.new(list(reversed(ra)))
    bm.faces.new(rb)


def strap(bm, pts, width, thick, normal_hint=(0, 0, 1)):
    """A flat leather strap along `pts`, `width` across (in the plane
    holding `normal_hint`... ) and `thick` through."""
    pts = [Vector(p) for p in pts]
    nh = Vector(normal_hint).normalized()
    rings = []
    for i, p in enumerate(pts):
        a = pts[max(i - 1, 0)]
        b = pts[min(i + 1, len(pts) - 1)]
        t = (b - a).normalized()
        across = (nh - t * nh.dot(t)).normalized()
        through = t.cross(across).normalized()
        corners = []
        for sa, st in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            corners.append(bm.verts.new(to_blender(p + across * (sa * width / 2) + through * (st * thick / 2))))
        rings.append(corners)
    for ra, rb in zip(rings, rings[1:]):
        for k in range(4):
            bm.faces.new((ra[k], ra[(k + 1) % 4], rb[(k + 1) % 4], rb[k]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])


def band(bm, centre, half_width, top, bottom, z_from, z_to, thick, n=28, lean=0.0, arc=(0.0, 360.0), closed=None):
    """A strap hugging an elliptical body section (Roblox): an arc of it
    (degrees from the right side, 90 = the top) between z_from and z_to;
    `lean` tips its bottom back (+z) or forward."""
    c = Vector(centre)
    full = closed if closed is not None else (arc[1] - arc[0] >= 359.9)
    count = n if full else n + 1
    outer, inner = [], []
    for k in range(count):
        th = math.radians(arc[0] + (arc[1] - arc[0]) * k / n)
        y = top if math.sin(th) > 0 else bottom
        p = Vector((math.cos(th) * half_width, math.sin(th) * y, 0))
        zz = lean * (-math.sin(th))
        outer.append([bm.verts.new(to_blender(c + Vector((p.x * (1 + thick), p.y * (1 + thick), z + zz)))) for z in (z_from, z_to)])
        inner.append([bm.verts.new(to_blender(c + Vector((p.x, p.y, z + zz)))) for z in (z_from, z_to)])
    segs = n if full else n
    for k in range(segs):
        k2 = (k + 1) % count
        o0, o1, i0, i1 = outer[k], outer[k2], inner[k], inner[k2]
        bm.faces.new((o0[0], o1[0], o1[1], o0[1]))
        bm.faces.new((i0[1], i1[1], i1[0], i0[0]))
        bm.faces.new((o0[0], i0[0], i1[0], o1[0]))
        bm.faces.new((o0[1], o1[1], i1[1], i0[1]))
    if not full:
        for end in (0, count - 1):
            o, i = outer[end], inner[end]
            bm.faces.new((o[0], o[1], i[1], i[0]))


def hoof(cx, cz, front):
    def build(bm):
        stations = []
        for y, r in ((0.0, 0.24), (0.1, 0.22), (0.2, 0.19), (0.28, 0.17)):
            stations.append(((cx, y, cz + (0.06 if front else 0.05) * (y / 0.28)), r, r * 1.05, r * 0.95))
        loft_path(bm, stations, n=16, side=Vector((1, 0, 0)))
    return build


def eyes(bm):
    for s in (-1, 1):
        blob(bm, tuple(head_point(0.74, 0.1, s * 0.31)), (0.06, 0.08, 0.09), segs=12)


# ---------------------------------------------------------------- riding tack (Saddle.glb)
SEAT = Vector((0, 5.55, -0.55))  # where the rider's hips sit (on the seat, scale 1)


def blanket(bm):
    # A wool pad draped over the back, square-cut, hanging just past the saddle skirts.
    band(bm, (0, 4.36, -0.6), 0.97, 0.58, 1.55, -1.0, 0.55, 0.05, n=32, arc=(-38.0, 218.0))


def saddle(bm):
    # The tree/seat: a dished pad on the back.
    loft_path(bm, [
        ((0, 5.08, -1.35), 0.42, 0.22, 0.08),  # the swell (front)
        ((0, 5.08, -1.05), 0.52, 0.16, 0.1),
        ((0, 5.0, -0.55), 0.55, 0.06, 0.1),    # the seat
        ((0, 5.08, -0.05), 0.55, 0.14, 0.1),
        ((0, 5.18, 0.18), 0.5, 0.32, 0.12),    # the cantle
        ((0, 5.25, 0.25), 0.4, 0.28, 0.1),
    ], n=20)
    # The horn.
    rod(bm, (0, 5.25, -1.38), (0, 5.62, -1.48), 0.07)
    blob(bm, (0, 5.66, -1.5), (0.14, 0.05, 0.14), segs=12)
    # The skirts: leather sheets either side of the seat, following the barrel.
    band(bm, (0, 4.37, -0.55), 1.0, 0.62, 1.55, -1.25, 0.25, 0.04, n=32, arc=(-12.0, 192.0))


def fenders(bm):
    # Fenders and stirrups hang from the saddle; the rider's feet go in the stirrups.
    for s in (-1, 1):
        # Short enough for an R15 rider's legs round a real-sized barrel: treads at y 3.57 (RideSit).
        strap(bm, [(s * 1.04, 4.9, -0.55), (s * 1.16, 4.35, -0.5), (s * 1.22, 4.02, -0.45)], 0.42, 0.05, normal_hint=(0, 0, 1))
        ring(bm, (s * 1.25, 3.79, -0.45), (1, 0, 0), 0.22, 0.04, n=16, m=6, squash=(1.0, 1.2))
        box(bm, (s * 1.25, 3.57, -0.45), (0.16, 0.05, 0.36))
    # The cinch under the belly.
    strap(bm, body_loop(-1.05, 0.03, n=32), 0.26, 0.03, normal_hint=(0, 0, 1))


def bridle(bm):
    # Headstall: crown over the poll, cheek straps down to the bit, browband
    # and noseband; all laid on the head's surface.
    for sd in (-1, 1):
        pts = []
        for f in (0.98, 0.85, 0.66, 0.45, 0.25, 0.13):
            hw, top, bot = head_section(f)
            pts.append(tuple(head_point(f, -0.02 if f > 0.5 else -0.08, sd * (hw + 0.03))))
        strap(bm, pts, 0.07, 0.03, normal_hint=(1, 0, 0))
    crown = [p for p in head_loop(0.98, 0.03) if p[1] > head_point(0.98).y - 0.05]
    strap(bm, sorted(crown, key=lambda p: p[0]), 0.08, 0.03, normal_hint=(0, -0.7, -0.7))
    brow = [p for p in head_loop(0.9, 0.04) if (Vector(p) - head_point(0.9)).dot(HEAD_UP) > 0.05]
    strap(bm, sorted(brow, key=lambda p: p[0]), 0.06, 0.03, normal_hint=(0, -0.7, -0.7))
    nose = head_loop(0.3, 0.03)
    strap(bm, nose, 0.08, 0.03, normal_hint=(0, -0.7, -0.7))
    # The bit, through the corners of the mouth, with a ring each side.
    rod(bm, tuple(head_point(0.1, -0.2, -0.33)), tuple(head_point(0.1, -0.2, 0.33)), 0.03)
    for sd in (-1, 1):
        ring(bm, tuple(head_point(0.1, -0.2, sd * 0.34)), (1, 0, 0), 0.08, 0.02, n=12, m=5)


# ---------------------------------------------------------------- draft harness (Harness.glb)
BIT = head_point(0.1, -0.2, 0.34)        # the bit ring (right)


def neck_section(u):
    """The neck at u (0 = its base station, 1 = the poll): centre, half
    width, crest, throat, and the directions across (x), toward the crest
    and along the neck (up toward the head)."""
    i = min(int(u * (len(NECK) - 1)), len(NECK) - 2)
    t = u * (len(NECK) - 1) - i
    (ca, wa, ra, ha), (cb, wb, rb, hb) = NECK[i], NECK[i + 1]
    centre = Vector(ca).lerp(Vector(cb), t)
    along = (Vector(cb) - Vector(ca)).normalized()
    crest_dir = -along.cross(Vector((1, 0, 0))).normalized()
    if crest_dir.y < 0:
        crest_dir = -crest_dir
    return centre, wa + (wb - wa) * t, ra + (rb - ra) * t, ha + (hb - ha) * t, crest_dir, along


COLLAR_U = 0.06
_cc, _cw, _cr, _ch, COLLAR_UP, COLLAR_ALONG = neck_section(COLLAR_U)
COLLAR_AT = _cc
COLLAR_FWD = COLLAR_ALONG


def collar_point(th, grow=0.0):
    """A point on the collar's centre line round the neck (th from the right side, 90 = crest)."""
    x = math.cos(th) * (_cw + 0.12 + grow)
    h = (_cr + 0.1 if math.sin(th) > 0 else _ch + 0.12) + grow
    return COLLAR_AT + Vector((x, 0, 0)) + COLLAR_UP * (math.sin(th) * h)


def collar(bm):
    # A stuffed leather collar round the base of the neck, on the shoulders.
    n, m = 30, 10
    rings = []
    for i in range(n):
        th = 2 * math.pi * i / n
        p = collar_point(th)
        out = (collar_point(th, 0.1) - p).normalized()
        tube = 0.2 if math.sin(th) < 0.5 else 0.13
        rings.append([bm.verts.new(to_blender(p + out * (tube * math.cos(2 * math.pi * k / m)) + COLLAR_FWD * (tube * 0.8 * math.sin(2 * math.pi * k / m)))) for k in range(m)])
    for i in range(n):
        ra, rb = rings[i], rings[(i + 1) % n]
        for k in range(m):
            bm.faces.new((ra[k], ra[(k + 1) % m], rb[(k + 1) % m], rb[k]))


def hames(bm):
    # Two curved bars along the front of the collar, with the trace rings
    # and a strap over the top.
    for sd in (-1, 1):
        pts = []
        for k in range(10):
            th = math.radians(-70 + k * 17.0) if sd > 0 else math.radians(250 - k * 17.0)
            pts.append((tuple(collar_point(th, 0.1) + COLLAR_FWD * 0.16), 0.045, 0.045, 0.045))
        loft_path(bm, pts, n=8)
        ring(bm, tuple(hame_ring(sd)), (0, 0, 1), 0.08, 0.025, n=12, m=5)
    top = collar_point(math.radians(90), 0.12) + COLLAR_FWD * 0.16
    rod(bm, tuple(top + Vector((-0.25, -0.12, 0))), tuple(top + Vector((0.25, -0.12, 0))), 0.03)


def hame_ring(sd):
    """Where a trace leaves the hames, on side sd (+1 right)."""
    p = collar_point(math.radians(-20 if sd > 0 else 200), 0.16) + COLLAR_FWD * 0.1
    return p


HAME_RING = hame_ring(1)  # where a trace leaves the hames (right; mirror x)


def backpad(bm):
    # The back pad on the withers and its belly band, with a trace carrier
    # hanging each side.
    cy, hw, top, bot = body_section(-0.95)
    loft_path(bm, [
        ((0, cy + top + 0.02, -1.25), 0.5, 0.1, 0.06),
        ((0, cy + top + 0.04, -0.95), 0.56, 0.12, 0.06),
        ((0, cy + top + 0.02, -0.65), 0.5, 0.1, 0.06),
    ], n=16)
    strap(bm, body_loop(-0.95, 0.03, n=32), 0.3, 0.03, normal_hint=(0, 0, 1))
    for sd in (-1, 1):
        strap(bm, [(sd * body_x(-0.95, yy, 0.06), yy, -0.95) for yy in (4.85, 4.6, 4.3, 4.15)], 0.12, 0.03, normal_hint=(0, 0, 1))


def breeching(bm):
    # A wide strap round the buttocks (it holds the wagon back downhill),
    # traced off the body at y 3.92; hip straps over the croup hold it up and
    # a back strap runs forward to the pad.
    y = 3.92
    side = [(body_x(z, y, 0.05), y, z) for z in (1.3, 1.6, 1.9, 2.2, 2.45, 2.65, 2.8, 2.92, 3.0)]
    back = (0.0, y, 3.12)
    pts = side + [back] + [(-x, yy, z) for x, yy, z in reversed(side)]
    strap(bm, pts, 0.32, 0.05, normal_hint=(0, 1, 0))
    for z in (1.45, 2.0):
        strap(bm, body_loop(z, 0.035, arc=(-12.0, 192.0), n=20), 0.1, 0.03, normal_hint=(0, 0, 1))
    _, top, _, _ = body_section(0.0)
    strap(bm, [(0, body_section(z)[0] + body_section(z)[2] + 0.03, z) for z in (-0.7, -0.1, 0.5, 1.1, 1.45, 2.0)], 0.1, 0.03, normal_hint=(1, 0, 0))


def blinker_bridle(bm):
    bridle(bm)
    # Blinkers: square leather cups beside the eyes.
    for s in (-1, 1):
        strap(bm, [tuple(head_point(0.82, 0.12, s * 0.46)), tuple(head_point(0.66, 0.12, s * 0.46))], 0.34, 0.04, normal_hint=(0, 1, 0))


body = build_body()
hair = build_hair()
rig = build_rig([body, hair])
# Piece names must not repeat a bone name (the importer then moves the bone onto the piece).
for name, bone, cx, cz, front in (("HoofFR", "FrontHoof.R", 0.6, -1.88, True), ("HoofFL", "FrontHoof.L", -0.6, -1.88, True), ("HoofHR", "HindHoof.R", 0.62, 2.03, False), ("HoofHL", "HindHoof.L", -0.62, 2.03, False)):
    piece(name, bone, HOOF, hoof(cx, cz, front), "horse")
piece("Eyes", "Head", (24, 18, 16), eyes, "horse")

piece("Blanket", "Chest", BLANKET, blanket, "saddle")
piece("Saddle", "Chest", LEATHER, saddle, "saddle")
piece("Fenders", "Chest", DARK_LEATHER, fenders, "saddle")
piece("Bridle", "Head", DARK_LEATHER, bridle, "saddle")

piece("Collar", "Neck1", COLLAR, collar, "harness")
piece("Hames", "Neck1", BRASS, hames, "harness")
piece("BackPad", "Chest", DARK_LEATHER, backpad, "harness")
piece("Breeching", "Hips", DARK_LEATHER, breeching, "harness")
piece("BlinkerBridle", "Head", DARK_LEATHER, blinker_bridle, "harness")

SETS = {"horse": [body, hair, rig], "saddle": [], "harness": []}
for name, item in PIECES.items():
    SETS[item["set"]].append(item["obj"])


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


def show(group_names):
    for gname, objs in SETS.items():
        for o in objs:
            if o is rig:
                o.hide_render = True
                continue
            o.hide_render = gname not in group_names


if DO_RENDER:
    ground = bpy.data.meshes.new("Ground")
    gbm = bmesh.new()
    bmesh.ops.create_grid(gbm, x_segments=1, y_segments=1, size=30)
    gbm.to_mesh(ground)
    g = bpy.data.objects.new("Ground", ground)
    colour(g, (222, 190, 140))
    scene.collection.objects.link(g)
    cams = {
        "side": camera("Side", to_blender((16, 3.6, -0.6)), to_blender((0, 3.4, -0.6)), 40),
        "front34": camera("Front34", to_blender((9, 6.5, -10)), to_blender((0, 3.6, -1.0)), 40),
        "back34": camera("Back34", to_blender((-8, 6.5, 10)), to_blender((0, 3.4, 0.5)), 40),
        "head": camera("Head", to_blender((3.5, 6.6, -8.0)), to_blender((0, 5.8, -4.8)), 45),
    }
    for label, groups in (("bare", ["horse"]), ("saddle", ["horse", "saddle"]), ("harness", ["horse", "harness"])):
        show(groups)
        for name, cam in cams.items():
            if label != "bare" and name == "back34" and label == "saddle":
                continue
            scene.camera = cam
            scene.render.filepath = os.path.join(OUT, f"horse_{label}_{name}.png")
            bpy.ops.render.render(write_still=True)
    print(f"rendered to {OUT}")


# ---------------------------------------------------------------- export
def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(t):
    return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"


def export(objs, filename):
    for o in scene.objects:
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    path = os.path.join(OUT, filename)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=False)
    print(f"exported {len(objs)} objects to {path}")


if DO_EXPORT:
    export(SETS["horse"], "Horse.glb")
    export(SETS["saddle"], "Saddle.glb")
    export(SETS["harness"], "Harness.glb")
    tris = sum(len(p.vertices) - 2 for p in body.data.polygons)
    htris = sum(len(p.vertices) - 2 for p in hair.data.polygons)
    print(f"body {tris} triangles, hair {htris}")

    bone_rows = []
    for name, a, b, parent in BONES:
        parent_text = f'"{parent}"' if parent else "nil"
        bone_rows.append(f'\t\t["{name}"] = {{ from = "{a}", to = "{b}", parent = {parent_text} }},')
    joint_rows = [f'\t\t["{n}"] = {vec(p)},' for n, p in J.items()]
    rows = {"horse": [], "saddle": [], "harness": []}
    for name, item in PIECES.items():
        vs = [to_roblox(v.co) for v in item["obj"].data.vertices]
        lo = [min(v[i] for v in vs) for i in range(3)]
        hi = [max(v[i] for v in vs) for i in range(3)]
        centre = [(lo[i] + hi[i]) / 2 for i in range(3)]
        rows[item["set"]].append(f'\t\t["{name}"] = {{ bone = "{item["bone"]}", at = {vec(centre)} }},')
    text = f'''--!strict
--[[
	HorseMesh: the Blender horse and its tack, at scale 1 (Roblox axes, studs,
	ground at y 0, -z ahead, withers at 5). GENERATED by
	tools/caravan/horse.py (export); don't edit by hand, change the script and
	export again.

	MountArt.horse holds `Body` and `Hair`, two skinned MeshParts on one bone
	set (each bone runs from joint `from` to joint `to`, +Y along it), and the
	rigid `horse` pieces. MountArt.saddle and MountArt.harness hold the tack:
	rigid pieces that ride a bone (`at` = each piece's box centre in the
	standing pose; the game keeps it where it was relative to its bone).
]]

local HorseMesh = {{
	seat = {vec(tuple(SEAT))}, -- the rider's hips, on the saddle
	hameRing = {vec(tuple(HAME_RING))}, -- a trace leaves the hames here (right side; mirror x)
	bit = {vec(tuple(BIT))}, -- the bit ring (right side; mirror x); reins start here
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
