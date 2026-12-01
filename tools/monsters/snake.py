"""
The rattlesnakes (user, 2026-12-01: "i want the rattle snakes to look more
like rattle snake monsters instead of caterpillars", then "it looks like the
rattle snakes have the same model. i wanted you to do a complete revamp of
the models for each of these monsters"). Two bodies, each ONE smooth
skinned mesh the game bends by its bones (Client SnakeRenderer), with rigid
pieces on the bones; skins painted over the kind's colour (Overlay).

  snake  (Rattlesnake)  a monster rattlesnake after the user's picture: a
         wide, flat, triangular viper head with horned brows on a narrow
         neck, a heavy body with a flat belly; dark diamonds with pale rims,
         side spots, an eye stripe, black and white tail bands, a rattle
  giant  (Giant Rattlesnake)  its own beast: a thick, keeled body armoured
         with overlapping back plates and side spikes; a big blocky head
         with a crown of four swept-back horns, a spiked frill, a jaw of
         jagged teeth and huge fangs; a huge spiked rattle; dark chevron
         bands with pale edges

Both lie straight, head at -z, spine joint k at z = k (CHORD 1), joint 0 =
the back of the head. Bones: Head (joint 0 to the snout), Seg1..Seg16.
UVs: u along the whole body (0 = nose), v around (belly 0, back 0.5).

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/snake.py -- <out folder> [render] [export]
  export writes <out>/Snake.glb, <out>/GiantSnake.glb and
  src/ReplicatedStorage/Shared/Tables/SnakeMesh.luau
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
FLAGS = ARGS[1:]
DO_RENDER = "render" in FLAGS
DO_EXPORT = "export" in FLAGS
ONLY = [b for b in ("snake", "giant") if b in FLAGS] or ["snake", "giant"]
os.makedirs(OUT, exist_ok=True)
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "SnakeMesh.luau")

N = 16  # body segments (Shared.Monsters.Snake.SEGMENTS)
Y = 1.0  # the spine's height in the rest pose


def to_blender(p):
    return Vector((-p[0], p[2], p[1]))


def to_roblox(v):
    return (-v[0], v[2], v[1])


# ---------------------------------------------------------------- geometry helpers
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


def shell(bm, centre, width, length, height, tilt=0.18, n=10, m=6):
    """An armour plate: the top of a flattened dome, its back edge lifted."""
    rows = []
    for j in range(m + 1):
        a = (j / m) * math.pi / 2  # 0 at the rim .. pi/2 at the crown
        row = []
        for k in range(n):
            th = 2 * math.pi * k / n
            x = math.cos(th) * width * math.cos(a)
            z = math.sin(th) * length * math.cos(a)
            y = height * math.sin(a) + max(z, 0) * tilt
            row.append(bm.verts.new(to_blender(Vector(centre) + Vector((x, y, z)))))
        rows.append(row)
    for ra, rb in zip(rows, rows[1:]):
        for k in range(n):
            bm.faces.new((ra[k], ra[(k + 1) % n], rb[(k + 1) % n], rb[k]))
    base = bm.verts.new(to_blender(Vector(centre) - Vector((0, height * 0.4, 0))))
    for k in range(n):
        bm.faces.new((rows[0][(k + 1) % n], rows[0][k], base))


def station(stations, t):
    t = max(0.0, min(len(stations) - 1.0, t))
    i = min(int(t), len(stations) - 2)
    f = t - i
    (ca, ra, ta, ba), (cb, rb, tb, bb) = stations[i], stations[i + 1]
    return Vector(ca).lerp(Vector(cb), f), ra + (rb - ra) * f, ta + (tb - ta) * f, ba + (bb - ba) * f


def surface(stations, t, theta, keel=0.0):
    c, rx, top, bot = station(stations, t)
    st = math.sin(theta)
    h = top if st > 0 else bot
    # a keel: the top pinched to a ridge
    x = rx * math.cos(theta) * (1 - keel * max(st, 0) ** 3)
    return c + Vector((x, h * st, 0))


# ---------------------------------------------------------------- the two bodies
SNAKE = {
    "file": "Snake.glb",
    "radius": [0.57, 0.65, 0.74, 0.84, 0.92, 0.95, 0.95, 0.92, 0.86, 0.78, 0.68, 0.57, 0.46, 0.36, 0.28, 0.22],
    "head": [
        ((0, Y + 0.02, -2.45), 0.08, 0.06, 0.05),
        ((0, Y + 0.03, -2.3), 0.24, 0.16, 0.12),
        ((0, Y + 0.04, -1.9), 0.44, 0.26, 0.18),
        ((0, Y + 0.05, -1.2), 0.7, 0.34, 0.25),
        ((0, Y + 0.05, -0.55), 0.88, 0.4, 0.3),
        ((0, Y + 0.02, -0.12), 0.68, 0.36, 0.32),
        ((0, Y, 0.4), 0.44, 0.38, 0.36),
    ],
    "shape": (1.12, 0.95, 0.78),  # body half width, top, belly per radius
    "keel": 0.0,
    "headLength": 2.45,
    "hinge": (0, 0.78, -0.3),
    "fangRoot": (0, 0.88, -1.95),
    "mouthTip": (0, Y - 0.06, -2.15),
    "pattern": "diamond",
}

GIANT = {
    "file": "GiantSnake.glb",
    "radius": [0.66, 0.78, 0.9, 1.0, 1.06, 1.1, 1.1, 1.06, 1.0, 0.92, 0.82, 0.7, 0.58, 0.47, 0.37, 0.29],
    "head": [
        ((0, Y + 0.0, -2.85), 0.14, 0.1, 0.08),
        ((0, Y + 0.02, -2.65), 0.42, 0.24, 0.16),
        ((0, Y + 0.06, -2.1), 0.66, 0.38, 0.26),
        ((0, Y + 0.08, -1.35), 0.92, 0.48, 0.32),
        ((0, Y + 0.08, -0.6), 1.08, 0.52, 0.38),
        ((0, Y + 0.04, -0.1), 0.86, 0.5, 0.42),
        ((0, Y, 0.45), 0.6, 0.5, 0.46),
    ],
    "shape": (1.05, 1.08, 0.74),
    "keel": 0.35,
    "headLength": 2.85,
    "hinge": (0, 0.68, -0.25),
    "fangRoot": (0, 0.8, -2.3),
    "mouthTip": (0, Y - 0.1, -2.55),
    "pattern": "chevron",
}

BODIES = {"snake": SNAKE, "giant": GIANT}


def stations_of(spec):
    st = list(spec["head"])
    w, top, bot = spec["shape"]
    for k in range(1, N + 1):
        r = spec["radius"][k - 1]
        st.append(((0, Y, float(k)), r * w, r * top, r * bot))
    st.append(((0, Y, N + 0.25), 0.12, 0.1, 0.09))
    return st


def build_body(scene, spec):
    stations = stations_of(spec)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    per = 4
    count = (len(stations) - 1) * per + 1
    ts = [k / per for k in range(count)]
    zs = [station(stations, t)[0].z for t in ts]
    total = zs[-1] - zs[0]
    us = [(z - zs[0]) / total for z in zs]
    n = 32
    head_count = (len(spec["head"]) - 1) * per
    rings = []
    for i, t in enumerate(ts):
        keel = spec["keel"] if i > head_count else 0.0
        rings.append([bm.verts.new(to_blender(surface(stations, t, -math.pi / 2 + 2 * math.pi * k / n, keel))) for k in range(n)])
    for i in range(count - 1):
        for k in range(n):
            f = bm.faces.new((rings[i][k], rings[i + 1][k], rings[i + 1][(k + 1) % n], rings[i][(k + 1) % n]))
            for loop, co in zip(f.loops, ((us[i], k / n), (us[i + 1], k / n), (us[i + 1], (k + 1) / n), (us[i], (k + 1) / n))):
                loop[uv].uv = co
    for ring, t, u, flip in ((rings[0], ts[0], us[0], True), (rings[-1], ts[-1], us[-1], False)):
        cap = bm.verts.new(to_blender(station(stations, t)[0]))
        for k in range(n):
            f = bm.faces.new((ring[(k + 1) % n], ring[k], cap) if flip else (ring[k], ring[(k + 1) % n], cap))
            for loop in f.loops:
                loop[uv].uv = (u, 0.5)
    # Heavy brow ridges over the eyes, part of the body.
    big = spec is GIANT
    for sgn in (1, -1):
        before = set(bm.faces)
        if big:
            ring_loft(bm, [((sgn * 0.4, Y + 0.48, -2.1), 0.06, 0.05), ((sgn * 0.62, Y + 0.6, -1.6), 0.2, 0.14), ((sgn * 0.74, Y + 0.6, -1.1), 0.16, 0.1), ((sgn * 0.72, Y + 0.52, -0.75), 0.05, 0.04)], n=10)
        else:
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
    scene.collection.objects.link(body)
    return body, total


# ---------------------------------------------------------------- the skins
def blur(a, r):
    out = a.copy()
    for _ in range(r):
        out = (out + np.roll(out, 1, 0) + np.roll(out, -1, 0) + np.roll(out, 1, 1) + np.roll(out, -1, 1)) / 5
    return out


def skin_images(spec, total, name):
    W, H = 2048, 512
    head_len = spec["headLength"]
    u = (np.arange(W) + 0.5) / W
    v = (np.arange(H) + 0.5) / H
    U, V = np.meshgrid(u, v)
    z = U * total - head_len  # rest z of each texel column
    back = np.abs(V - 0.5)  # 0 on the spine, 0.5 under the belly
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
    belly = np.clip((back - 0.3) / 0.06, 0, 1)
    over((0.93, 0.86, 0.7), belly * 0.85)
    plates = (np.mod(z * 3.2, 1.0) < 0.1) & (back > 0.33)
    over((0.45, 0.36, 0.26), plates * 0.35)
    if spec["pattern"] == "diamond":
        pitch = 1.25
        phase = np.mod(z, pitch) / pitch - 0.5
        diamond = np.abs(phase) * 2.0 / 0.8 + back / 0.2
        over((0.96, 0.9, 0.74), ((diamond < 1.15) & (diamond >= 0.9) & body) * 0.75)
        over((0.2, 0.13, 0.08), ((diamond < 0.9) & body) * 0.88)
        over((0.32, 0.22, 0.14), ((diamond < 0.45) & body) * 0.6)
        sphase = np.mod(z + pitch / 2, pitch) / pitch - 0.5
        sdist = np.sqrt((sphase / 0.16) ** 2 + ((back - 0.24) / 0.05) ** 2)
        over((0.24, 0.16, 0.1), ((sdist < 1) & body) * 0.75)
    else:
        # Chevron cross-bands, pointing to the head, pale edged, dark between.
        pitch = 1.6
        chevron = np.mod(z + back * 2.2, pitch) / pitch
        band = (chevron < 0.36) & (back < 0.34) & body
        edge = (((chevron >= 0.36) & (chevron < 0.43)) | (chevron > 0.95)) & (back < 0.34) & body
        over((0.08, 0.05, 0.04), band * 0.92)
        over((0.98, 0.78, 0.42), edge * 0.8)
        speckle = (np.mod(z * 9.1 + V * 37.0, 1.0) < 0.06) & (back < 0.3) & body
        over((0.12, 0.08, 0.06), speckle * 0.5)
    tail = z >= N - 2.2
    band = np.mod((z - (N - 2.2)) / 0.42, 2.0) < 1.0
    over((0.04, 0.04, 0.04), (tail & band & (back < 0.42)) * 0.92)
    over((0.92, 0.9, 0.84), (tail & ~band & (back < 0.42)) * 0.8)
    head = z < 0.2
    stripe = head & (np.abs(back - 0.27 + (z + head_len / 2) * 0.03) < 0.035) & (z > -head_len * 0.78)
    over((0.16, 0.1, 0.06), stripe * 0.9)
    over((0.94, 0.88, 0.72), (head & (np.abs(back - 0.33) < 0.02)) * 0.8)
    # Keeled scales over the top and sides: a staggered grid.
    rows = 64
    row = np.floor(V * rows)
    zz = z * (7.5 if spec["pattern"] == "diamond" else 5.5) + (np.mod(row, 2) * 0.5)
    cell_u = np.mod(zz, 1.0) - 0.5
    cell_v = np.mod(V * rows, 1.0) - 0.5
    scale_h = np.clip(1 - (cell_u / 0.55) ** 2 - (cell_v / 0.6) ** 2, 0, 1)
    over((0.1, 0.07, 0.05), ((scale_h < 0.12) & (back < 0.33)) * 0.3)
    over((1, 1, 1), np.clip(scale_h - 0.75, 0, 1) * 0.35 * (back < 0.33))

    height = blur(scale_h.astype(np.float32), 1)
    gy, gx = np.gradient(height)
    nrm = np.dstack((-gx * 3.0, -gy * 3.0, np.ones_like(height)))
    nrm /= np.linalg.norm(nrm, axis=2, keepdims=True)

    def image(img_name, pixels, colour):
        img = bpy.data.images.new(img_name, W, H, alpha=True)
        if not colour:
            img.colorspace_settings.name = "Non-Color"
        img.pixels.foreach_set(pixels.astype(np.float32).ravel())
        img.filepath_raw = os.path.join(tempfile.gettempdir(), img_name + ".png")
        img.file_format = "PNG"
        img.save()
        return img

    return image(name + "Skin", np.dstack((rgb, alpha)), True), image(name + "Scales", np.dstack(((nrm + 1) / 2, np.ones_like(height))), False)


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
def snake_rigid(spec):
    r = spec["radius"]

    def jaw(bm):
        ring_loft(bm, [((0, Y - 0.2, -0.3), 0.74, 0.13), ((0, Y - 0.22, -0.9), 0.62, 0.12), ((0, Y - 0.2, -1.6), 0.4, 0.1), ((0, Y - 0.16, -2.2), 0.16, 0.07)], n=18)

    def mouth(bm):
        ring_loft(bm, [((0, Y - 0.08, -0.4), 0.62, 0.03), ((0, Y - 0.09, -1.0), 0.52, 0.03), ((0, Y - 0.08, -1.6), 0.32, 0.03), ((0, Y - 0.06, -2.05), 0.1, 0.02)], n=14)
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

    def horns(bm):
        # little horned brows, like a sidewinder's
        for sgn in (-1, 1):
            cone(bm, (sgn * 0.5, Y + 0.42, -1.2), (sgn * 0.25, 1, 0.35), 0.32, 0.09, samples=5, n=7, bend=(0, 0, 0.08))

    def rattle(bm):
        z = N + 0.05
        for k in range(7):
            w = 0.24 * (1 - 0.07 * k)
            ring_loft(bm, [((0, Y, z), w * 0.55, w * 0.5), ((0, Y, z + 0.06), w * 1.05, w * 0.75), ((0, Y, z + 0.2), w * 1.0, w * 0.7), ((0, Y, z + 0.26), w * 0.5, w * 0.45)], n=12)
            z += 0.22

    return [
        ("Jaw", "Head", "jaw", jaw), ("Mouth", "Head", "mouth", mouth), ("Palate", "Head", "mouth", palate),
        ("Fangs", "Head", "fang", fangs), ("Eyes", "Head", "eye", eyes), ("Horns", "Head", "horn", horns),
        ("Tongue", "Head", "tongue", tongue), ("Rattle", "Seg" + str(N), "rattle", rattle),
    ]


def tongue(bm):
    ring_loft(bm, [((0, 0, 0), 0.06, 0.025), ((0, 0, -0.45), 0.05, 0.022)], n=8)
    for sgn in (-1, 1):
        cone(bm, (0, 0, -0.42), (sgn * 0.35, 0, -1), 0.3, 0.045, samples=3, n=6)


def giant_rigid(spec):
    r = spec["radius"]

    def jaw(bm):
        ring_loft(bm, [((0, Y - 0.32, -0.25), 0.92, 0.16), ((0, Y - 0.34, -1.0), 0.8, 0.15), ((0, Y - 0.3, -1.9), 0.55, 0.12), ((0, Y - 0.24, -2.6), 0.2, 0.08)], n=18)
        # jagged lower teeth along both edges
        for k in range(7):
            f = k / 6
            for sgn in (-1, 1):
                cone(bm, (sgn * (0.62 - 0.42 * f), Y - 0.2, -0.9 - 1.5 * f), (0, 1, -0.15), 0.16 + 0.06 * (k % 2), 0.045, samples=3, n=5)

    def mouth(bm):
        ring_loft(bm, [((0, Y - 0.2, -0.35), 0.8, 0.04), ((0, Y - 0.21, -1.1), 0.68, 0.04), ((0, Y - 0.19, -1.9), 0.42, 0.03), ((0, Y - 0.16, -2.45), 0.14, 0.02)], n=14)
        ring_loft(bm, [((0, Y - 0.15, -0.9), 0.13, 0.06), ((0, Y - 0.14, -1.9), 0.09, 0.05)], n=8)

    def palate(bm):
        ring_loft(bm, [((0, Y - 0.22, -0.4), 0.82, 0.03), ((0, Y - 0.21, -1.2), 0.68, 0.03), ((0, Y - 0.17, -2.0), 0.42, 0.03), ((0, Y - 0.12, -2.55), 0.14, 0.02)], n=14)

    def fangs(bm):
        for sgn in (-1, 1):
            cone(bm, (sgn * 0.3, Y - 0.2, -2.3), (0, -1, 0.3), 0.9, 0.1, samples=8, n=8, bend=(0, 0, 0.25))
            cone(bm, (sgn * 0.48, Y - 0.22, -1.85), (0, -1, 0.25), 0.4, 0.06, samples=4, n=6, bend=(0, 0, 0.08))
        for k in range(5):
            f = k / 4
            for sgn in (-1, 1):
                cone(bm, (sgn * (0.7 - 0.25 * f), Y - 0.24, -0.8 - 0.9 * f), (0, -1, 0.1), 0.15, 0.04, samples=3, n=5)

    def eyes(bm):
        for sgn in (-1, 1):
            ball(bm, (sgn * 0.74, Y + 0.32, -1.5), 0.14, segs=10, squash=(0.7, 1, 1.1))

    def horns(bm):
        # a crown: two great horns swept back, two lesser behind them
        for sgn in (-1, 1):
            cone(bm, (sgn * 0.62, Y + 0.55, -1.2), (sgn * 0.35, 0.65, 0.75), 1.5, 0.2, samples=9, n=9, bend=(sgn * 0.15, -0.25, 0.4))
            cone(bm, (sgn * 0.42, Y + 0.5, -0.55), (sgn * 0.25, 0.6, 0.85), 0.9, 0.13, samples=7, n=8, bend=(sgn * 0.08, -0.12, 0.25))
            cone(bm, (sgn * 0.3, Y + 0.48, -2.0), (sgn * 0.2, 1, 0.3), 0.3, 0.08, samples=4, n=6)

    def frill(bm):
        # a fan of spines behind the head, webbed
        for k in range(9):
            a = math.radians(-80 + 160 * k / 8)
            d = Vector((math.sin(a), math.cos(a) * 0.9, 0.55))
            length = 1.1 - 0.35 * abs(math.sin(a)) ** 2
            cone(bm, (math.sin(a) * 0.55, Y + 0.25 + math.cos(a) * 0.35, 0.05), d, length, 0.08, samples=5, n=6, bend=(0, 0, 0.2))
        for k in range(8):
            a0, a1 = math.radians(-80 + 160 * k / 8), math.radians(-80 + 160 * (k + 1) / 8)
            p0 = Vector((math.sin(a0) * 0.55, Y + 0.25 + math.cos(a0) * 0.35, 0.05))
            p1 = Vector((math.sin(a1) * 0.55, Y + 0.25 + math.cos(a1) * 0.35, 0.05))
            q0 = p0 + Vector((math.sin(a0), math.cos(a0) * 0.9, 0.55)).normalized() * 0.75
            q1 = p1 + Vector((math.sin(a1), math.cos(a1) * 0.9, 0.55)).normalized() * 0.75
            vs = [bm.verts.new(to_blender(p)) for p in (p0, p1, q1, q0)]
            bm.faces.new(vs)
            vs2 = [bm.verts.new(to_blender(p + Vector((0, 0, 0.03)))) for p in (p0, q0, q1, p1)]
            bm.faces.new(vs2)

    def rattle(bm):
        z = N + 0.05
        for k in range(10):
            w = 0.34 * (1 - 0.05 * k)
            ring_loft(bm, [((0, Y, z), w * 0.55, w * 0.5), ((0, Y, z + 0.08), w * 1.08, w * 0.78), ((0, Y, z + 0.24), w * 1.0, w * 0.72), ((0, Y, z + 0.3), w * 0.5, w * 0.45)], n=12)
            for sgn in (-1, 1):
                cone(bm, (sgn * w * 0.9, Y + w * 0.2, z + 0.15), (sgn, 0.4, 0.5), 0.18, 0.05, samples=3, n=5)
            z += 0.26

    def armour(k):
        def build(bm):
            rk = r[k - 1]
            top = Y + rk * GIANT["shape"][1]
            shell(bm, (0, top - rk * 0.18, k - 0.5), rk * 0.62, 0.62, rk * 0.32, tilt=0.22)
            cone(bm, (0, top + rk * 0.05, k - 0.35), (0, 1, 0.6), 0.3 + rk * 0.45, 0.08 + rk * 0.05, samples=5, n=7, bend=(0, -0.05, 0.12))
            for sgn in (-1, 1):
                cone(bm, (sgn * rk * GIANT["shape"][0] * 0.92, Y + rk * 0.1, k - 0.5), (sgn, 0.25, 0.35), 0.2 + rk * 0.25, 0.06 + rk * 0.03, samples=4, n=6)
        return build

    pieces = [
        ("Jaw", "Head", "jaw", jaw), ("Mouth", "Head", "mouth", mouth), ("Palate", "Head", "mouth", palate),
        ("Fangs", "Head", "fang", fangs), ("Eyes", "Head", "eye", eyes), ("Horns", "Head", "horn", horns),
        ("Frill", "Seg1", "horn", frill), ("Tongue", "Head", "tongue", tongue), ("Rattle", "Seg" + str(N), "rattle", rattle),
    ]
    for k in range(2, 15):
        pieces.append(("Armour" + str(k), "Seg" + str(k), "armour", armour(k)))
    return pieces


def weigh(body, rig, spec):
    """Each vertex to its three nearest bones, distance measured in each
    bone's own thickness (the body's radius there; the head's half width)."""
    co = np.array([v.co[:] for v in body.data.vertices])
    names = [b.name for b in rig.data.bones]
    weights = np.zeros((len(co), len(names)))
    for i, bone in enumerate(rig.data.bones):
        a = np.array(bone.head_local[:])
        b = np.array(bone.tail_local[:])
        ab = b - a
        t = np.clip(((co - a) @ ab) / max(ab @ ab, 1e-9), 0, 1)
        d = np.linalg.norm(co - (a + t[:, None] * ab), axis=1)
        reach = spec["head"][4][1] * 0.8 if bone.name == "Head" else spec["radius"][int(bone.name[3:]) - 1]
        weights[:, i] = 1 / ((d / reach) ** 4 + 1e-6)
    keep = np.argsort(-weights, axis=1)[:, :3]
    groups = {name: body.vertex_groups.get(name) or body.vertex_groups.new(name=name) for name in names}
    for v in range(len(co)):
        chosen = keep[v]
        w = weights[v, chosen]
        w = w / w.sum()
        for i, wi in zip(chosen, w):
            if wi > 0.01:
                groups[names[i]].add([v], float(wi), "REPLACE")


PREVIEW = {"armour": (0.3, 0.26, 0.24), "jaw": (0.85, 0.76, 0.6), "mouth": (0.75, 0.32, 0.38), "fang": (0.95, 0.93, 0.88), "eye": (1, 0.66, 0.16), "tongue": (0.2, 0.08, 0.1), "rattle": (0.72, 0.64, 0.48), "horn": (0.84, 0.78, 0.67)}
BASE = {"snake": (0.62, 0.48, 0.3), "giant": (0.5, 0.29, 0.17)}


# ---------------------------------------------------------------- build
def camera(scene, name, loc, look_at, lens):
    cd = bpy.data.cameras.new(name)
    cd.lens = lens
    c = bpy.data.objects.new(name, cd)
    scene.collection.objects.link(c)
    c.location = loc
    c.rotation_mode = "QUATERNION"
    c.rotation_quaternion = (Vector(look_at) - Vector(loc)).to_track_quat("-Z", "Y")
    return c


def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(t):
    return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"


def build(which):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.resolution_x, scene.render.resolution_y = 1280, 720
    scene.view_settings.view_transform = "Standard"
    spec = BODIES[which]

    def activate(obj):
        for o in scene.objects:
            o.select_set(False)
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj

    body, total = build_body(scene, spec)
    colour, normal = skin_images(spec, total, which.capitalize())
    body.data.materials.append(skin_material(colour, normal))

    joints = {"snout": (0, Y, -spec["headLength"])}
    for k in range(N + 1):
        joints["j" + str(k)] = (0, Y, float(k))
    bones = [("Seg1", "j0", "j1", None), ("Head", "j0", "snout", "Seg1")] + [("Seg" + str(k), "j" + str(k - 1), "j" + str(k), "Seg" + str(k - 1)) for k in range(2, N + 1)]

    arm = bpy.data.armatures.new("Rig")
    rig = bpy.data.objects.new("Rig", arm)
    scene.collection.objects.link(rig)
    activate(rig)
    bpy.ops.object.mode_set(mode="EDIT")
    made = {}
    for name, a, b, parent in bones:
        eb = arm.edit_bones.new(name)
        eb.head = to_blender(joints[a])
        eb.tail = to_blender(joints[b])
        if parent:
            eb.parent = made[parent]
        made[name] = eb
    bpy.ops.object.mode_set(mode="OBJECT")
    for o in scene.objects:
        o.select_set(False)
    body.select_set(True)
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    # Weighed by distance: bone heat left the giant's brows unweighted (they
    # would stay behind as it moved), 2026-12-01.
    bpy.ops.object.parent_set(type="ARMATURE_NAME")
    weigh(body, rig, spec)
    unweighted = sum(1 for v in body.data.vertices if sum(g.weight for g in v.groups) < 1e-6)

    pieces = snake_rigid(spec) if which == "snake" else giant_rigid(spec)
    rigid = []
    for name, bone, role, fn in pieces:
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
        rigid.append((name, bone, role, obj))
    print(f"{which}: body {sum(len(p.vertices) - 2 for p in body.data.polygons)} triangles, unweighted {unweighted}, {len(rigid)} rigid pieces")

    if DO_EXPORT:
        for o in scene.objects:
            o.select_set(False)
        for o in [body, rig] + [r[3] for r in rigid]:
            o.select_set(True)
        glb = os.path.join(OUT, spec["file"])
        bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_yup=True, export_apply=False)
        print(f"exported {glb}")

    if DO_RENDER:
        scene.render.engine = "BLENDER_EEVEE"
        world = bpy.data.worlds.new("Sky")
        world.use_nodes = True
        world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.62, 0.72, 1)
        scene.world = world
        rig.hide_render = True
        nt = body.data.materials[0].node_tree
        bsdf = nt.nodes["Principled BSDF"]
        tc = [nd for nd in nt.nodes if nd.type == "TEX_IMAGE" and nd.image.name.endswith("Skin")][0]
        for link in list(bsdf.inputs["Base Color"].links):
            nt.links.remove(link)
        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.inputs["A"].default_value = (*BASE[which], 1)
        nt.links.new(tc.outputs["Alpha"], mix.inputs["Factor"])
        nt.links.new(tc.outputs["Color"], mix.inputs["B"])
        nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
        for name, bone, role, obj in rigid:
            mat = obj.data.materials[0]
            mat.use_nodes = True
            mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*PREVIEW[role], 1)
            if name == "Tongue":
                obj.location = to_blender(spec["mouthTip"])
        sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
        sun.data.energy = 3.5
        sun.rotation_euler = (math.radians(50), 0, math.radians(35))
        scene.collection.objects.link(sun)
        views = {
            "top34": camera(scene, "Top34", to_blender((6, 7, -5)), to_blender((0, 1, 3)), 30),
            "head": camera(scene, "Head", to_blender((3.2, 2.6, -5.0)), to_blender((0, 1.1, -1.2)), 40),
        }
        for vname, cam in views.items():
            scene.camera = cam
            scene.render.filepath = os.path.join(OUT, f"{which}_{vname}.png")
            bpy.ops.render.render(write_still=True)
        print(f"rendered {which}")

    rows = []
    for name, bone, role, obj in rigid:
        vs = [to_roblox(v.co) for v in obj.data.vertices]
        lo = [min(p[i] for p in vs) for i in range(3)]
        hi = [max(p[i] for p in vs) for i in range(3)]
        rows.append(f'\t\t\t{name} = {{ bone = "{bone}", role = "{role}", at = {vec([(lo[i] + hi[i]) / 2 for i in range(3)])}, size = {vec([hi[i] - lo[i] for i in range(3)])} }},')
    return f'''	{which} = {{
		headLength = {num(spec["headLength"])},
		hinge = {vec(spec["hinge"])},
		fangRoot = {vec(spec["fangRoot"])}, -- the fangs fold back about this (x axis) while the mouth is shut
		mouthTip = {vec(spec["mouthTip"])}, -- where the tongue comes out
		radius = {{ {", ".join(num(x) for x in spec["radius"])} }},
		rigid = {{
{chr(10).join(rows)}
		}},
	}},''', bones


texts = []
bone_list = None
for which in ONLY:
    text, bone_list = build(which)
    texts.append(text)

if DO_EXPORT and len(ONLY) == 2:
    bone_rows = "\n".join(f'\t\t["{n}"] = {{ from = "{a}", to = "{b}", parent = {(chr(34) + p + chr(34)) if p else "nil"} }},' for n, a, b, p in bone_list)
    out = f'''--!strict
--[[
	SnakeMesh: the two Blender snake bodies at scale 1, lying straight
	(Roblox axes, studs; head at -z, spine joint k at z = k, joint 0 = the
	back of the head). GENERATED by tools/monsters/snake.py (export); don't
	edit by hand, change the script and export again.

	  snake  MonsterArt.snake       (Rattlesnake)
	  giant  MonsterArt.giantsnake  (Giant Rattlesnake)
	Each asset holds `Body` (one skinned MeshPart; its Bone tree is on
	`RootPart`) and rigid MeshParts that ride a bone (`rigid`: bone, colour
	role, box centre and size in the rest pose). Jaw and Mouth swing on
	`hinge`; the tongue grows out along -z from `mouthTip` (it is built at
	the origin). `radius`: each body segment's radius (keeps the belly on
	the ground).
]]

local SnakeMesh = {{
	bones = {{
{bone_rows}
	}},
{chr(10).join(texts)}
}}

return SnakeMesh
'''
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(out)
    print(f"wrote {TABLE}")
