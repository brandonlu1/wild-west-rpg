"""
The rattlesnakes (user, 2026-12-01: "i want the rattle snakes to look more
like rattle snake monsters instead of caterpillars", with a picture of a
real rattlesnake rearing up, jaws wide). ONE smooth skinned body the game
bends by its bones (Client SnakeRenderer), plus rigid pieces on the bones.
The game scales and tints it per kind (Shared/Monsters/Snake).

  Body     a wide, flat, triangular viper head on a narrow neck, a heavy body
           (flat belly) tapering to the tail; built lying straight, head at
           -z, spine joint k at z = k (CHORD 1), joint 0 = the back of the head
  Skin     painted over the part colour (SurfaceAppearance Overlay): dark
           blotches with pale edges down the back, spots on the sides, a dark
           stripe back from the eye, a cream belly, fine scale lines, and
           black and white bands before the rattle; a scale normal map.
           UVs: u along the whole body (0 = nose), v around (belly 0, back 0.5)
  Bones    Head (joint 0 to the snout), Seg1..Seg16 (joint k-1 to k)
  Rigid    Jaw + Mouth (swing open on the hinge), Palate, Fangs, Eyes, Tongue
           (on Head); Rattle (on Seg16); boss: Horns (Head), Spike3..Spike12

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/snake.py -- <out folder> [render] [export]
  export writes <out>/Snake.glb and src/ReplicatedStorage/Shared/Tables/SnakeMesh.luau
"""

import bpy
import bmesh
import math
import os
import sys
import tempfile
import numpy as np
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
DO_RENDER = "render" in ARGS[1:]
DO_EXPORT = "export" in ARGS[1:]
os.makedirs(OUT, exist_ok=True)
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "SnakeMesh.luau")

N = 16  # body segments (Shared.Monsters.Snake.SEGMENTS)
Y = 1.0  # the spine's height in the rest pose
RADIUS = [0.57, 0.65, 0.74, 0.84, 0.92, 0.95, 0.95, 0.92, 0.86, 0.78, 0.68, 0.57, 0.46, 0.36, 0.28, 0.22]
HEAD_LENGTH = 2.45
HINGE = (0, 0.78, -0.3)
FANG_ROOT = (0, 0.88, -1.95)  # the fangs fold back about this (x axis) while the mouth is shut


def to_blender(p):
    return Vector((-p[0], p[2], p[1]))


def to_roblox(v):
    return (-v[0], v[2], v[1])


# ---------------------------------------------------------------- the body loft: (centre, half width, above, below)
def body_stations():
    st = [
        ((0, Y + 0.02, -2.45), 0.08, 0.06, 0.05),
        ((0, Y + 0.03, -2.3), 0.24, 0.16, 0.12),
        ((0, Y + 0.04, -1.9), 0.44, 0.26, 0.18),
        ((0, Y + 0.05, -1.2), 0.7, 0.34, 0.25),
        ((0, Y + 0.05, -0.55), 0.88, 0.4, 0.3),   # the jaw corners: widest
        ((0, Y + 0.02, -0.12), 0.68, 0.36, 0.32),
        ((0, Y, 0.4), 0.44, 0.38, 0.36),          # the narrow neck
    ]
    for k in range(1, N + 1):
        r = RADIUS[k - 1]
        st.append(((0, Y, float(k)), r * 1.12, r * 0.95, r * 0.78))
    st.append(((0, Y, N + 0.25), 0.12, 0.1, 0.09))
    return st


STATIONS = body_stations()


def station(stations, t):
    t = max(0.0, min(len(stations) - 1.0, t))
    i = min(int(t), len(stations) - 2)
    f = t - i
    (ca, ra, ta, ba), (cb, rb, tb, bb) = stations[i], stations[i + 1]
    return Vector(ca).lerp(Vector(cb), f), ra + (rb - ra) * f, ta + (tb - ta) * f, ba + (bb - ba) * f


def surface(stations, t, theta):
    c, rx, top, bot = station(stations, t)
    st = math.sin(theta)
    h = top if st > 0 else bot
    return c + Vector((rx * math.cos(theta), h * st, 0))


def build_body():
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    per = 4
    count = (len(STATIONS) - 1) * per + 1
    ts = [k / per for k in range(count)]
    zs = [station(STATIONS, t)[0].z for t in ts]
    total = zs[-1] - zs[0]
    us = [(z - zs[0]) / total for z in zs]
    n = 28
    rings = [[bm.verts.new(to_blender(surface(STATIONS, t, -math.pi / 2 + 2 * math.pi * k / n))) for k in range(n)] for t in ts]
    for i in range(count - 1):
        for k in range(n):
            f = bm.faces.new((rings[i][k], rings[i + 1][k], rings[i + 1][(k + 1) % n], rings[i][(k + 1) % n]))
            for loop, co in zip(f.loops, ((us[i], k / n), (us[i + 1], k / n), (us[i + 1], (k + 1) / n), (us[i], (k + 1) / n))):
                loop[uv].uv = co
    for ring, t, u, flip in ((rings[0], ts[0], us[0], True), (rings[-1], ts[-1], us[-1], False)):
        cap = bm.verts.new(to_blender(station(STATIONS, t)[0]))
        for k in range(n):
            verts = (ring[(k + 1) % n], ring[k], cap) if flip else (ring[k], ring[(k + 1) % n], cap)
            f = bm.faces.new(verts)
            for loop in f.loops:
                loop[uv].uv = (u, 0.5)
    # Heavy brow ridges over the eyes, part of the body.
    for sgn in (1, -1):
        before = set(bm.faces)
        ring_loft(bm, [((sgn * 0.3, Y + 0.33, -1.7), 0.05, 0.04), ((sgn * 0.46, Y + 0.4, -1.3), 0.13, 0.09), ((sgn * 0.52, Y + 0.38, -0.95), 0.1, 0.07), ((sgn * 0.5, Y + 0.33, -0.7), 0.04, 0.03)], n=10)
        for f in set(bm.faces) - before:
            for loop in f.loops:
                loop[uv].uv = (0.07, 0.5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("Body")
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = True
    body = bpy.data.objects.new("Body", mesh)
    bpy.context.scene.collection.objects.link(body)
    return body, total


# ---------------------------------------------------------------- the skin texture
def blur(a, r):
    out = a.copy()
    for _ in range(r):
        out = (out + np.roll(out, 1, 0) + np.roll(out, -1, 0) + np.roll(out, 1, 1) + np.roll(out, -1, 1)) / 5
    return out


def skin_images(total):
    W, H = 2048, 512
    u = (np.arange(W) + 0.5) / W
    v = (np.arange(H) + 0.5) / H
    U, V = np.meshgrid(u, v)
    z = U * total - 2.45  # rest z of each texel column
    around = V  # 0 belly, 0.5 back
    back = np.abs(around - 0.5)  # 0 on the spine, 0.5 under the belly
    rgb = np.zeros((H, W, 3), np.float32)
    alpha = np.zeros((H, W), np.float32)

    def over(colour, a):
        nonlocal rgb, alpha
        a = np.clip(a, 0, 1)
        out_a = a + alpha * (1 - a)
        safe = np.maximum(out_a, 1e-6)
        rgb = (np.asarray(colour, np.float32)[None, None, :] * a[..., None] + rgb * (alpha * (1 - a))[..., None]) / safe[..., None]
        alpha = out_a

    body = (z > 0.2) & (z < N - 2.2)
    # Belly: cream, with the wide belly scales.
    belly = np.clip((back - 0.3) / 0.06, 0, 1)
    over((0.93, 0.86, 0.7), belly * 0.85)
    plates = (np.mod(z * 3.2, 1.0) < 0.1) & (back > 0.33)
    over((0.45, 0.36, 0.26), plates * 0.35)
    # Dorsal blotches: rounded diamonds every 1.25 studs, pale rimmed.
    pitch = 1.25
    phase = np.mod(z, pitch) / pitch - 0.5  # -0.5..0.5 within a blotch
    diamond = np.abs(phase) * 2.0 / 0.8 + back / 0.2
    rim = (diamond < 1.15) & (diamond >= 0.9)
    core = diamond < 0.9
    over((0.96, 0.9, 0.74), (rim & body) * 0.75)
    over((0.2, 0.13, 0.08), (core & body) * 0.88)
    inner = diamond < 0.45
    over((0.32, 0.22, 0.14), (inner & body) * 0.6)
    # Side spots between the blotches.
    sphase = np.mod(z + pitch / 2, pitch) / pitch - 0.5
    sdist = np.sqrt((sphase / 0.16) ** 2 + ((back - 0.24) / 0.05) ** 2)
    over((0.24, 0.16, 0.1), ((sdist < 1) & body) * 0.75)
    # Tail: black and white bands.
    tail = z >= N - 2.2
    band = np.mod((z - (N - 2.2)) / 0.42, 2.0) < 1.0
    over((0.04, 0.04, 0.04), (tail & band & (back < 0.42)) * 0.92)
    over((0.92, 0.9, 0.84), (tail & ~band & (back < 0.42)) * 0.8)
    # Head: a dark stripe back from the eye, a pale lip line.
    head = z < 0.2
    stripe = head & (np.abs(back - 0.27 + (z + 1.2) * 0.03) < 0.035) & (z > -1.9)
    over((0.16, 0.1, 0.06), stripe * 0.9)
    lip = head & (np.abs(back - 0.33) < 0.02)
    over((0.94, 0.88, 0.72), lip * 0.8)
    # Fine keeled scales over the top and sides: a staggered grid.
    rows = 64
    row = np.floor(V * rows)
    zz = z * 7.5 + (np.mod(row, 2) * 0.5)
    cell_u = np.mod(zz, 1.0) - 0.5
    cell_v = np.mod(V * rows, 1.0) - 0.5
    scale_h = np.clip(1 - (cell_u / 0.55) ** 2 - (cell_v / 0.6) ** 2, 0, 1)
    edges = (scale_h < 0.12) & (back < 0.33)
    over((0.1, 0.07, 0.05), edges * 0.3)
    over((1, 1, 1), np.clip(scale_h - 0.75, 0, 1) * 0.35 * (back < 0.33))

    height = blur(scale_h.astype(np.float32), 1)
    gy, gx = np.gradient(height)
    nrm = np.dstack((-gx * 3.0, -gy * 3.0, np.ones_like(height)))
    nrm /= np.linalg.norm(nrm, axis=2, keepdims=True)

    def image(name, pixels, colour):
        img = bpy.data.images.new(name, W, H, alpha=True)
        if not colour:
            img.colorspace_settings.name = "Non-Color"
        img.pixels.foreach_set(pixels.astype(np.float32).ravel())
        img.filepath_raw = os.path.join(tempfile.gettempdir(), name + ".png")
        img.file_format = "PNG"
        img.save()
        return img

    return image("SnakeSkin", np.dstack((rgb, alpha)), True), image("SnakeScales", np.dstack(((nrm + 1) / 2, np.ones_like(height))), False)


def skin_material(colour, normal):
    m = bpy.data.materials.new("Skin")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tc = nt.nodes.new("ShaderNodeTexImage")
    tc.image = colour
    tn = nt.nodes.new("ShaderNodeTexImage")
    tn.image = normal
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    nt.links.new(tc.outputs["Color"], bsdf.inputs["Base Color"])
    # Alpha stays in the image (opaque glTF -> SurfaceAppearance Overlay).
    bsdf.inputs["Roughness"].default_value = 0.6
    return m


# ---------------------------------------------------------------- rigid pieces
def ring_loft(bm, rings_def, n=16):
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


def cone(bm, base, direction, length, radius, samples=5, n=7, bend=(0, 0, 0)):
    d = Vector(direction).normalized()
    ref = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
    a = d.cross(ref).normalized()
    b = d.cross(a).normalized()
    rings = []
    for s in range(samples + 1):
        t = s / samples
        centre = Vector(base) + d * length * t + Vector(bend) * t * t
        r = radius * (1 - t) ** 0.85 + 0.004
        rings.append([bm.verts.new(to_blender(centre + (a * math.cos(2 * math.pi * k / n) + b * math.sin(2 * math.pi * k / n)) * r)) for k in range(n)])
    for ra, rb in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((ra[k], ra[(k + 1) % n], rb[(k + 1) % n], rb[k]))
    cap = bm.verts.new(to_blender(Vector(base) - d * radius * 0.3))
    for k in range(n):
        bm.faces.new((rings[0][k], rings[0][(k + 1) % n], cap))


def ball(bm, centre, r, segs=10, squash=(1, 1, 1)):
    m = bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=max(6, segs // 2), radius=r)
    for vtx in m["verts"]:
        p = to_roblox(vtx.co)
        vtx.co = to_blender((p[0] * squash[0], p[1] * squash[1], p[2] * squash[2]))
    bmesh.ops.translate(bm, verts=m["verts"], vec=to_blender(centre))


def jaw(bm):
    ring_loft(bm, [((0, Y - 0.2, -0.3), 0.74, 0.13), ((0, Y - 0.22, -0.9), 0.62, 0.12), ((0, Y - 0.2, -1.6), 0.4, 0.1), ((0, Y - 0.16, -2.2), 0.16, 0.07)], n=18)


def mouth(bm):
    ring_loft(bm, [((0, Y - 0.08, -0.4), 0.62, 0.03), ((0, Y - 0.09, -1.0), 0.52, 0.03), ((0, Y - 0.08, -1.6), 0.32, 0.03), ((0, Y - 0.06, -2.05), 0.1, 0.02)], n=14)
    # the tongue sheath
    ring_loft(bm, [((0, Y - 0.04, -0.8), 0.1, 0.05), ((0, Y - 0.03, -1.6), 0.07, 0.04)], n=8)


def palate(bm):
    ring_loft(bm, [((0, Y - 0.14, -0.45), 0.62, 0.03), ((0, Y - 0.13, -1.1), 0.5, 0.03), ((0, Y - 0.1, -1.75), 0.3, 0.03), ((0, Y - 0.06, -2.15), 0.1, 0.02)], n=14)


def fangs(bm):
    for sgn in (-1, 1):
        cone(bm, (sgn * 0.2, Y - 0.12, -1.95), (0, -1, 0.35), 0.62, 0.075, samples=7, n=8, bend=(0, 0, 0.18))
        cone(bm, (sgn * 0.34, Y - 0.14, -1.55), (0, -1, 0.3), 0.18, 0.035, samples=3, n=5)


def eyes(bm):
    for sgn in (-1, 1):
        ball(bm, (sgn * 0.52, Y + 0.24, -1.25), 0.12, segs=10, squash=(0.7, 1, 1))


def tongue(bm):
    ring_loft(bm, [((0, 0, 0), 0.06, 0.025), ((0, 0, -0.45), 0.05, 0.022)], n=8)
    for sgn in (-1, 1):
        cone(bm, (0, 0, -0.42), (sgn * 0.35, 0, -1), 0.3, 0.045, samples=3, n=6)


def rattle(bm):
    z = N + 0.05
    r = 0.24
    for k in range(7):
        w = r * (1 - 0.07 * k)
        ring_loft(bm, [((0, Y, z), w * 0.55, w * 0.5), ((0, Y, z + 0.06), w * 1.05, w * 0.75), ((0, Y, z + 0.2), w * 1.0, w * 0.7), ((0, Y, z + 0.26), w * 0.5, w * 0.45)], n=12)
        z += 0.22
    return z


def horns(bm):
    for sgn in (-1, 1):
        cone(bm, (sgn * 0.42, Y + 0.38, -1.0), (sgn * 0.35, 0.8, 0.6), 1.0, 0.16, samples=8, n=8, bend=(sgn * 0.1, -0.15, 0.35))
        cone(bm, (sgn * 0.3, Y + 0.38, -1.5), (sgn * 0.2, 1, 0.4), 0.35, 0.07, samples=4, n=6)


def spike(k):
    def build(bm):
        r = RADIUS[k - 1]
        cone(bm, (0, Y + r * 0.9, k - 0.5), (0, 1, 0.45), 0.35 + r * 0.55, 0.1 + r * 0.06, samples=5, n=7, bend=(0, -0.05, 0.12))
    return build


RIGID = [
    ("Jaw", "Head", "jaw", jaw),
    ("Mouth", "Head", "mouth", mouth),
    ("Palate", "Head", "mouth", palate),
    ("Fangs", "Head", "fang", fangs),
    ("Eyes", "Head", "eye", eyes),
    ("Tongue", "Head", "tongue", tongue),
    ("Rattle", "Seg" + str(N), "rattle", rattle),
    ("Horns", "Head", "horn", horns),
] + [("Spike" + str(k), "Seg" + str(k), "horn", spike(k)) for k in range(3, 13)]

PREVIEW = {"jaw": (0.85, 0.76, 0.6), "mouth": (0.75, 0.32, 0.38), "fang": (0.95, 0.93, 0.88), "eye": (1, 0.66, 0.16), "tongue": (0.2, 0.08, 0.1), "rattle": (0.72, 0.64, 0.48), "horn": (0.84, 0.78, 0.67)}


# ---------------------------------------------------------------- build
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.resolution_x, scene.render.resolution_y = 1280, 720
scene.view_settings.view_transform = "Standard"


def activate(obj):
    for o in scene.objects:
        o.select_set(False)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


body, TOTAL = build_body()
colour, normal = skin_images(TOTAL)
body.data.materials.append(skin_material(colour, normal))

JOINTS = {"snout": (0, Y, -HEAD_LENGTH)}
for k in range(N + 1):
    JOINTS["j" + str(k)] = (0, Y, float(k))
BONES = [("Head", "j0", "snout", None)] + [("Seg" + str(k), "j" + str(k - 1), "j" + str(k), None if k == 1 else "Seg" + str(k - 1)) for k in range(1, N + 1)]
BONES[0] = ("Head", "j0", "snout", "Seg1")

arm = bpy.data.armatures.new("Rig")
rig = bpy.data.objects.new("Rig", arm)
scene.collection.objects.link(rig)
activate(rig)
bpy.ops.object.mode_set(mode="EDIT")
made = {}
for name, a, b, parent in sorted(BONES, key=lambda r: r[3] is not None):
    eb = arm.edit_bones.new(name)
    eb.head = to_blender(JOINTS[a])
    eb.tail = to_blender(JOINTS[b])
    made[name] = eb
for name, a, b, parent in BONES:
    if parent:
        made[name].parent = made[parent]
bpy.ops.object.mode_set(mode="OBJECT")
for o in scene.objects:
    o.select_set(False)
body.select_set(True)
rig.select_set(True)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.parent_set(type="ARMATURE_AUTO")

rigid_objs = []
for name, bone, role, fn in RIGID:
    bm = bmesh.new()
    fn(bm)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(obj)
    obj.data.materials.append(bpy.data.materials.new(name + "Mat"))
    rigid_objs.append((name, bone, role, obj))
print(f"body {sum(len(p.vertices) - 2 for p in body.data.polygons)} triangles, {len(BONES)} bones, {len(rigid_objs)} rigid pieces")


def camera(name, loc, look_at, lens):
    cd = bpy.data.cameras.new(name)
    cd.lens = lens
    c = bpy.data.objects.new(name, cd)
    scene.collection.objects.link(c)
    c.location = loc
    c.rotation_mode = "QUATERNION"
    c.rotation_quaternion = (Vector(look_at) - Vector(loc)).to_track_quat("-Z", "Y")
    return c


if DO_EXPORT:
    for o in scene.objects:
        o.select_set(False)
    for o in [body, rig] + [r[3] for r in rigid_objs]:
        o.select_set(True)
    glb = os.path.join(OUT, "Snake.glb")
    bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_yup=True, export_apply=False)
    print(f"exported {glb}")

    def num(x):
        return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"

    def vec(t):
        return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"

    rows = []
    for name, bone, role, obj in rigid_objs:
        vs = [to_roblox(v.co) for v in obj.data.vertices]
        lo = [min(v[i] for v in vs) for i in range(3)]
        hi = [max(v[i] for v in vs) for i in range(3)]
        rows.append(f'\t\t{name} = {{ bone = "{bone}", role = "{role}", at = {vec([(lo[i] + hi[i]) / 2 for i in range(3)])}, size = {vec([hi[i] - lo[i] for i in range(3)])} }},')
    joint_rows = "\n".join(f'\t\t["{n}"] = {vec(p)},' for n, p in JOINTS.items())
    bone_rows = "\n".join(f'\t\t["{n}"] = {{ from = "{a}", to = "{b}", parent = {(chr(34) + p + chr(34)) if p else "nil"} }},' for n, a, b, p in BONES)
    text = f'''--!strict
--[[
	SnakeMesh: the Blender rattlesnake at scale 1, lying straight (Roblox
	axes, studs; head at -z, spine joint k at z = k, joint 0 = the back of
	the head). GENERATED by tools/monsters/snake.py (export); don't edit by
	hand, change the script and export again.

	The asset (MonsterArt.snake) holds `Body` (one skinned MeshPart; its Bone
	tree is on `RootPart`) and rigid MeshParts that ride a bone (`rigid`: bone,
	colour role, box centre and size in the rest pose). Jaw and Mouth swing on
	`hinge`; the tongue grows out along -z from where it is built (0, 0, 0).
	`radius`: each body segment's radius (for keeping the belly on the ground).
]]

local SnakeMesh = {{
	headLength = {num(HEAD_LENGTH)},
	hinge = {vec(HINGE)},
	fangRoot = {vec(FANG_ROOT)},
	mouthTip = {vec((0, Y - 0.06, -2.15))}, -- where the tongue comes out
	radius = {{ {", ".join(num(r) for r in RADIUS)} }},
	joints = {{
{joint_rows}
	}},
	bones = {{
{bone_rows}
	}},
	rigid = {{
{chr(10).join(rows)}
	}},
}}

return SnakeMesh
'''
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(text)
    print(f"wrote {TABLE}")

if DO_RENDER:
    scene.render.engine = "BLENDER_EEVEE"
    world = bpy.data.worlds.new("Sky")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.62, 0.72, 1)
    scene.world = world
    rig.hide_render = True
    # preview: the skin over a tan base, as Roblox's Overlay shows it
    nt = body.data.materials[0].node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tc = [n for n in nt.nodes if n.type == "TEX_IMAGE" and n.image.name.startswith("SnakeSkin")][0]
    for link in list(bsdf.inputs["Base Color"].links):
        nt.links.remove(link)
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.inputs["A"].default_value = (0.62, 0.48, 0.3, 1)
    nt.links.new(tc.outputs["Alpha"], mix.inputs["Factor"])
    nt.links.new(tc.outputs["Color"], mix.inputs["B"])
    nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
    for name, bone, role, obj in rigid_objs:
        mat = obj.data.materials[0]
        mat.use_nodes = True
        mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*PREVIEW[role], 1)
        if name == "Tongue":
            obj.location = to_blender((0, Y - 0.06, -2.15))
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.5
    sun.rotation_euler = (math.radians(50), 0, math.radians(35))
    scene.collection.objects.link(sun)
    views = {
        "top34": camera("Top34", to_blender((6, 7, -5)), to_blender((0, 1, 3)), 30),
        "head": camera("Head", to_blender((2.6, 2.2, -4.2)), to_blender((0, 1.0, -1.2)), 40),
        "side": camera("Side", to_blender((14, 3, 6.5)), to_blender((0, 1, 6.5)), 40),
    }
    for name, cam in views.items():
        scene.camera = cam
        scene.render.filepath = os.path.join(OUT, f"snake_{name}.png")
        bpy.ops.render.render(write_still=True)
    print("rendered")
