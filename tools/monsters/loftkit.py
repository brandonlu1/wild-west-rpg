"""loftkit: the Wild West Giant Scorpion pipeline (scorpion.py) as a reusable
library for Blender build scripts, plus fuse and distance-skinning tools for
bodies that bend. The scorpion is the only quality reference.

Everything is authored in ROBLOX axes (x right, y up, -z ahead, studs) and
converted on the way into Blender. Measured in the Wild West project:
Blender (x, y, z) arrives in Roblox as (-x, z, y) with the glTF exporter
settings used here.

Use from a build script run headless:
  blender.exe --background --factory-startup --python build_thing.py -- <out> [render] [export]
with, at the top of build_thing.py:
  import sys; sys.path.insert(0, r"<folder holding loftkit.py>")
  import loftkit as lk
Copy loftkit.py into the game repo (e.g. tools/monsters/) so builds stay reproducible.
"""
import math
import os

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector


# ---------------------------------------------------------------- axes
def to_blender(p):
    """Roblox (x, y, z) -> Blender."""
    return Vector((-p[0], p[2], p[1]))


def to_roblox(v):
    return (-v[0], v[2], v[1])


# ---------------------------------------------------------------- straight lofts (rigid pieces, scorpion style)
def spow(v, e):
    return math.copysign(abs(v) ** e, v)


def catmull(keys, t, field):
    """Catmull-Rom through the keys' `field`, by their `t`."""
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
    return 0.5 * ((2 * p1) + (-p0 + p2) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u * u
                  + (-p0 + 3 * p1 - 3 * p2 + p3) * u ** 3)


DEFAULTS = {"cx": 0.0, "cy": 0.0, "rx": 0.3, "top": 0.3, "bot": 0.3, "p": 2.0,
            "keel": 0.0, "keelAt": 0.35, "keelW": 0.1, "crest": 0.0}


def _section(keys, t):
    return {name: catmull(keys, t, name) for name in DEFAULTS}


def _ring_point(f, th):
    e = 2 / max(f["p"], 1.2)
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
            d = x / max(0.12 * f["rx"], 1e-3)
            y += f["crest"] * math.exp(-d * d)
    return x, y


def loft(bm, keys, z0, z1, samples=16, n=24):
    """A closed tube along z from z0 (t = 0) to z1 (t = 1) through the keys.
    Key fields: t, cx, cy (centre), rx (half width), top / bot (half heights
    above / below), p (2 = ellipse, higher = squarer), keel (two ridges on the
    back at x = +-keelAt*rx, width keelW*rx), crest (a ridge down the middle).
    Convention for pieces that span a joint: near joint at +chord/2, far at
    -chord/2 (they may run past both); the back (dorsal) side is +y."""
    keys = [{**DEFAULTS, **k} for k in keys]
    rings = []
    for s in range(samples + 1):
        t = s / samples
        f = _section(keys, t)
        z = z0 + (z1 - z0) * t
        ring = []
        for k in range(n):
            x, y = _ring_point(f, 2 * math.pi * k / n)
            ring.append(bm.verts.new(to_blender((f["cx"] + x, f["cy"] + y, z))))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    for ring, t, zc in ((rings[0], 0, z0), (rings[-1], 1, z1)):
        centre = bm.verts.new(to_blender((catmull(keys, t, "cx"), catmull(keys, t, "cy"), zc)))
        for k in range(n):
            bm.faces.new((ring[k], ring[(k + 1) % n], centre))


def surface(keys, z0, z1, t, th):
    """Point on a straight loft at `t` along and angle `th` round it (0 = +x,
    pi/2 = the back) and the outward direction. Roblox axes."""
    keys = [{**DEFAULTS, **k} for k in keys]
    f = _section(keys, t)
    x, y = _ring_point(f, th)
    z = z0 + (z1 - z0) * t
    return Vector((f["cx"] + x, f["cy"] + y, z)), Vector((math.cos(th), math.sin(th), 0)).normalized()


def horn(bm, base, direction, length, radius, bend=(0, 0, 0), samples=8, n=8):
    """A tapering horn / spike / tooth / claw from `base` along `direction`,
    curving by `bend` (added in proportion to t squared). Sink the base a
    little into the surface; Roblox axes."""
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
        rings.append([bm.verts.new(to_blender(centre + (u * math.cos(2 * math.pi * k / n)
                                                        + w * math.sin(2 * math.pi * k / n)) * r))
                      for k in range(n)])
    for ra, rb in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((ra[k], ra[(k + 1) % n], rb[(k + 1) % n], rb[k]))
    cap = bm.verts.new(to_blender(Vector(base) - d * radius * 0.5))
    for k in range(n):
        bm.faces.new((rings[0][k], rings[0][(k + 1) % n], cap))


def ball(bm, centre, r, segs=10):
    m = bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=max(6, segs // 2), radius=r)
    bmesh.ops.translate(bm, verts=m["verts"], vec=to_blender(centre))


# ---------------------------------------------------------------- curved lofts (one-piece skinned bodies)
def _cr(points, t):
    """Catmull-Rom through a list of Vectors, t in 0..1 over the whole list."""
    n = len(points) - 1
    x = min(max(t, 0.0), 1.0) * n
    i = min(int(x), n - 1)
    u = x - i
    p0, p1 = points[max(i - 1, 0)], points[i]
    p2, p3 = points[i + 1], points[min(i + 2, n)]
    return 0.5 * ((2 * p1) + (-p0 + p2) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u * u
                  + (-p0 + 3 * p1 - 3 * p2 + p3) * u ** 3)


def station(stations, t):
    """stations: [(centre (Roblox xyz), half width, height above, depth below), ...]."""
    c = _cr([Vector(s[0]) for s in stations], t)
    rx = _cr([Vector((s[1], s[2], s[3])) for s in stations], t)
    return c, rx.x, rx.y, rx.z


def frame(stations, t):
    """Tangent, side and up at t (Roblox axes). Up stays near +y; for near-
    vertical runs (legs) it falls back to -z so the ring doesn't flip."""
    eps = 1e-3
    a, _, _, _ = station(stations, max(t - eps, 0))
    b, _, _, _ = station(stations, min(t + eps, 1))
    tan = (b - a).normalized()
    ref = Vector((0, 1, 0)) if abs(tan.y) < 0.85 else Vector((0, 0, -1))
    side = ref.cross(tan).normalized()
    up = tan.cross(side).normalized()
    return tan, side, up


def path_surface(stations, t, theta):
    """Point, outward normal and tangent on a curved loft (theta 90 = top)."""
    c, rx, top, bot = station(stations, t)
    tan, side, up = frame(stations, t)
    s, cth = math.sin(theta), math.cos(theta)
    h = top if s > 0 else bot
    p = c + side * (rx * cth) + up * (h * s)
    n = (side * (cth / max(rx, 1e-3)) + up * (s / max(h, 1e-3))).normalized()
    return p, n, tan


def path_loft(bm, stations, n=24, rings_per_station=3, caps=True):
    """A closed tube along a curved path of stations (Roblox axes). The ring
    frame is carried along the path (parallel transport) so it never flips
    where a limb zig-zags (hip > knee back > hock forward). Tubes end in flat
    caps: start a limb INSIDE the body (overlap at least one radius) so the
    voxel fuse joins them, or it leaves a seam / gap."""
    count = (len(stations) - 1) * rings_per_station
    rings = []
    side = None
    for s in range(count + 1):
        t = s / count
        c, rx, top, bot = station(stations, t)
        tan, side0, _ = frame(stations, t)
        if side is None:
            side = side0
        else:
            side = (side - tan * side.dot(tan))
            side = side.normalized() if side.length > 1e-6 else side0
        up = tan.cross(side).normalized()
        if up.y < 0 and s == 0:  # keep "top" pointing up on the first ring
            side, up = -side, -up
        ring = []
        for k in range(n):
            th = 2 * math.pi * k / n
            sn, cth = math.sin(th), math.cos(th)
            h = top if sn > 0 else bot
            ring.append(bm.verts.new(to_blender(c + side * (rx * cth) + up * (h * sn))))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    if caps:
        for ring, t in ((rings[0], 0), (rings[-1], 1)):
            c = bm.verts.new(to_blender(station(stations, t)[0]))
            for k in range(n):
                bm.faces.new((ring[k], ring[(k + 1) % n], c))


def mirror_x(stations):
    return [((-s[0][0], s[0][1], s[0][2]), *s[1:]) for s in stations]


# ---------------------------------------------------------------- objects
def finish(name, bm, smooth=True):
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)  # the glTF importer names the MeshPart after the mesh
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = smooth
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def centred(name, build):
    """Build with build(bm), then centre the piece on its bounding box (Roblox
    centres a MeshPart on its box). Returns (obj, box centre in Roblox axes):
    export that offset so the game can place the piece."""
    bm = bmesh.new()
    build(bm)
    xs = [v.co.x for v in bm.verts]; ys = [v.co.y for v in bm.verts]; zs = [v.co.z for v in bm.verts]
    mid = Vector(((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, (min(zs) + max(zs)) / 2))
    bmesh.ops.translate(bm, verts=bm.verts, vec=-mid)
    return finish(name, bm), to_roblox(mid)


def apply_mod(obj, mod):
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)


def fuse(obj, voxel=0.04, smooth=0.6, iterations=6):
    """Voxel-remesh overlapping lofts into one watertight skin, then smooth.
    Smaller voxel keeps finer detail (spikes, teeth) but costs triangles."""
    m = obj.modifiers.new("Fuse", "REMESH")
    m.mode, m.voxel_size = "VOXEL", voxel
    apply_mod(obj, m)
    if iterations:
        m = obj.modifiers.new("Smooth", "SMOOTH")
        m.factor, m.iterations = smooth, iterations
        apply_mod(obj, m)


def decimate_to(obj, triangles):
    tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    if tris > triangles:
        m = obj.modifiers.new("Thin", "DECIMATE")
        m.ratio = triangles / tris
        apply_mod(obj, m)
    clean(obj)
    for p in obj.data.polygons:
        p.use_smooth = True
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def clean(obj):
    """Remove degenerate / loose geometry left by remesh + decimate (the glTF
    exporter warns "Mesh is not valid" otherwise), then triangulate n-gons
    (Roblox: no n-gons) and fix normals."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-5)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.validate(clean_customdata=False)


def triangles(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


# ---------------------------------------------------------------- skinning
def armature(name, bones, joints):
    """bones: [(bone name, head joint, tail joint, parent or None)], joints:
    {joint: Roblox xyz}. Returns the armature object (rest pose)."""
    arm = bpy.data.armatures.new(name)
    rig = bpy.data.objects.new(name, arm)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    made = {}
    for bname, a, b, parent in bones:
        eb = arm.edit_bones.new(bname)
        eb.head = to_blender(joints[a])
        eb.tail = to_blender(joints[b])
        if parent:
            eb.parent = made[parent]
        made[bname] = eb
    bpy.ops.object.mode_set(mode="OBJECT")
    return rig


def weigh_by_distance(body, rig, reach, skip=("Root", "HumanoidRootNode"), max_influences=4, chains=None, chain_power=12):
    """Skin `body` to `rig` by distance to each bone segment. Blender's bone
    heat fails on voxel-fused bodies (leaves every vertex unweighted), so
    this replaces it. `reach`: {bone name: studs of
    body thickness around it}; thicker bones pull further. Roblox: max 4
    influences per vertex, none on the root.
    `chains`: lists of bone names in order (a limb: upper, lower, paw). A
    vertex keeps the share the whole limb pulls it by, but that share is split
    along the limb by plain distance to the power `chain_power`, ignoring
    reach: the skin changes bone in a narrow band right at each joint, so the
    limb bends AT the elbow / knee / hock instead of like a hose, and a thick
    upper bone no longer drags the top of the next one (user 2026-12-01,
    wolves: "give them joints ... make them move at their joints")."""
    body.parent = rig
    mod = body.modifiers.new("Rig", "ARMATURE")
    mod.object = rig
    co = np.array([v.co[:] for v in body.data.vertices])
    bones = [b for b in rig.data.bones if b.name not in skip]
    names = [b.name for b in bones]
    w = np.zeros((len(co), len(bones)))
    dist = np.zeros((len(co), len(bones)))
    for i, bone in enumerate(bones):
        a = np.array(bone.head_local[:]); b = np.array(bone.tail_local[:])
        ab = b - a
        t = np.clip(((co - a) @ ab) / max(ab @ ab, 1e-9), 0, 1)
        d = np.linalg.norm(co - (a + t[:, None] * ab), axis=1)
        dist[:, i] = d
        r = reach.get(bone.name, reach.get(bone.name.split(".")[0], 0.5))
        w[:, i] = 1 / ((d / r) ** 4 + 1e-6)
    for chain in chains or ():
        idx = [names.index(nm) for nm in chain if nm in names]
        if len(idx) < 2:
            continue
        share = w[:, idx].sum(axis=1)
        split = 1 / (np.maximum(dist[:, idx], 1e-4) ** chain_power)
        split /= split.sum(axis=1, keepdims=True)
        w[:, idx] = split * share[:, None]
    keep = np.argsort(-w, axis=1)[:, :max_influences]
    groups = {nm: body.vertex_groups.get(nm) or body.vertex_groups.new(name=nm) for nm in names}
    for v in range(len(co)):
        chosen = keep[v]
        ww = w[v, chosen] / w[v, chosen].sum()
        for i, wi in zip(chosen, ww):
            if wi > 0.01:
                groups[names[i]].add([v], float(wi), "REPLACE")
    unweighted = sum(1 for v in body.data.vertices if not v.groups)
    print(f"weights: {len(co)} verts, {unweighted} unweighted, {len(names)} bones")
    return unweighted


# R15 bone order (Roblox character spec): Root > HumanoidRootNode > LowerTorso > UpperTorso > ...
R15_BONES = [
    ("LowerTorso", "hips", "waist", None),
    ("UpperTorso", "waist", "neck", "LowerTorso"),
    ("Head", "neck", "headTop", "UpperTorso"),
    ("LeftUpperArm", "lShoulder", "lElbow", "UpperTorso"),
    ("LeftLowerArm", "lElbow", "lWrist", "LeftUpperArm"),
    ("LeftHand", "lWrist", "lHandTip", "LeftLowerArm"),
    ("RightUpperArm", "rShoulder", "rElbow", "UpperTorso"),
    ("RightLowerArm", "rElbow", "rWrist", "RightUpperArm"),
    ("RightHand", "rWrist", "rHandTip", "RightLowerArm"),
    ("LeftUpperLeg", "lHip", "lKnee", "LowerTorso"),
    ("LeftLowerLeg", "lKnee", "lAnkle", "LeftUpperLeg"),
    ("LeftFoot", "lAnkle", "lToe", "LeftLowerLeg"),
    ("RightUpperLeg", "rHip", "rKnee", "LowerTorso"),
    ("RightLowerLeg", "rKnee", "rAnkle", "RightUpperLeg"),
    ("RightFoot", "rAnkle", "rToe", "RightLowerLeg"),
]


def r15_armature(joints, name="Rig"):
    """An R15-named armature (Root > HumanoidRootNode > LowerTorso ...).
    `joints` needs: hips, waist, neck, headTop, l/r Shoulder Elbow Wrist
    HandTip, l/r Hip Knee Ankle Toe, in Roblox axes. A character faces -z,
    so its RIGHT side is +x and its LEFT side is -x (lShoulder has x < 0).
    Root and HumanoidRootNode are added at the origin; Roblox's avatar spec
    puts LowerTorso and Root at 0,0,0 for Marketplace bodies, which an
    in-game NPC does not have to follow."""
    j = dict(joints)
    j["root"] = (0, 0, 0)
    j["rootTip"] = (0, 0.5, 0)
    bones = [("Root", "root", "rootTip", None),
             ("HumanoidRootNode", "root", "rootTip", "Root")]
    bones += [(b, h, t, p or "HumanoidRootNode") for b, h, t, p in R15_BONES]
    return armature(name, bones, j)


# ---------------------------------------------------------------- scene, renders, export
def reset_scene(sky=(0.55, 0.62, 0.72)):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.render.resolution_x, sc.render.resolution_y = 1280, 720
    sc.render.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "Standard"
    sc.display.render_aa = "8"
    sh = sc.display.shading
    sh.light = "STUDIO"
    sh.color_type = "OBJECT"  # obj.color = the colour the game will give the part
    sh.show_shadows = True
    sh.show_cavity = True
    sh.cavity_type = "BOTH"
    sh.show_specular_highlight = True
    world = bpy.data.worlds.new("Sky")
    world.color = sky
    sc.world = world
    return sc


def rgb(r, g, b):
    return (r / 255, g / 255, b / 255, 1)


def ground(colour=(222, 190, 140), size=60):
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=size)
    me = bpy.data.meshes.new("Ground")
    bm.to_mesh(me); bm.free()
    g = bpy.data.objects.new("Ground", me)
    g.color = rgb(*colour)
    bpy.context.scene.collection.objects.link(g)
    return g


def camera(name, loc, look_at, lens=40):
    """loc / look_at in Roblox axes."""
    cd = bpy.data.cameras.new(name)
    cd.lens = lens
    c = bpy.data.objects.new(name, cd)
    bpy.context.scene.collection.objects.link(c)
    c.location = to_blender(loc)
    c.rotation_mode = "QUATERNION"
    c.rotation_quaternion = (to_blender(look_at) - to_blender(loc)).to_track_quat("-Z", "Y")
    return c


def render_views(out, prefix, height, length, width=None):
    """Front 3/4, side and front renders scaled to a creature `height` tall
    and `length` long (studs), standing on y = 0 facing -z."""
    width = width or length * 0.6
    span = max(height, length, width)
    mid = (0, height * 0.45, 0)
    views = {
        "front34": ((span * 1.7, span * 0.95, -span * 1.9), mid),
        "side": ((span * 2.6, height * 0.5, 0), mid),
        "front": ((0, height * 0.7, -span * 2.4), mid),
    }
    sc = bpy.context.scene
    paths = []
    for name, (loc, look) in views.items():
        sc.camera = camera(f"Cam_{name}", loc, look)
        sc.render.filepath = os.path.join(out, f"{prefix}_{name}.png")
        bpy.ops.render.render(write_still=True)
        paths.append(sc.render.filepath)
    return paths


def place(obj, mid, forward, up, centre_off=(0, 0, 0)):
    """Pose a piece built along z (near joint +z): its -z along `forward`, +y
    toward `up`, joint axis midpoint at `mid`, box centre `centre_off` from
    there (piece-local Roblox axes). For preview renders of rigid pieces."""
    f = Vector(forward).normalized()
    u = Vector(up)
    u = (u - f * u.dot(f)).normalized()
    r = u.cross(-f)
    rb, ub, bb = to_blender(r), to_blender(u), to_blender(-f)
    m = Matrix(((-rb.x, bb.x, ub.x), (-rb.y, bb.y, ub.y), (-rb.z, bb.z, ub.z)))
    co = Vector(centre_off)
    world_off = r * co.x + u * co.y + (-f) * co.z
    obj.matrix_world = Matrix.Translation(to_blender(Vector(mid) + world_off)) @ m.to_4x4()


def ik2(a, target, l1, l2, pole):
    """Two-bone IK: returns (middle joint, end) for a chain from `a`."""
    a, target, pole = Vector(a), Vector(target), Vector(pole)
    off = target - a
    dist = max(min(off.length, l1 + l2 - 1e-3), abs(l1 - l2) + 1e-3)
    d = off.normalized()
    along = (l1 * l1 - l2 * l2 + dist * dist) / (2 * dist)
    out = math.sqrt(max(0.0, l1 * l1 - along * along))
    side = pole - d * pole.dot(d)
    return a + d * along + side.normalized() * out, a + d * dist


def export_glb(path, objects, apply_modifiers=True):
    """glTF binary, +Y up (what the Roblox importer / Open Cloud expect).
    Rigid pieces: apply_modifiers True. Skinned: pass the body and its rig,
    apply_modifiers False (keeps the armature)."""
    for o in bpy.context.scene.objects:
        o.select_set(False)
    for o in objects:
        o.hide_render = False
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True,
                              export_yup=True, export_apply=apply_modifiers)
    print(f"exported {len(objects)} objects to {path}")
