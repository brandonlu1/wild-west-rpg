"""
Giant Scorpion: the meshes for Roblox, the Luau table that places them, and
preview renders (user, 2026-12-01: "can we make it more realistic, lets build
it in blender instead of roblox").

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/scorpion.py -- <out folder> [render] [export]

  render  renders the assembled scorpion (idle pose) from three cameras
  export  writes <out folder>/Scorpion.glb (one mesh per piece, named) and
          src/ReplicatedStorage/Shared/Tables/ScorpionMesh.luau (each piece's
          size, and where the body pieces sit, in Roblox axes)

The glb is uploaded once as a Model asset (owner account); its id goes in
Shared/Tables/VfxArt.luau MODELS.scorpion and ArtService loads it into
ReplicatedStorage.Art.scorpion. Change a shape = upload again.

A scorpion is rigid shell pieces joined at the joints, so every piece is its
own mesh and the game poses them by code (Client ScorpionRenderer.Look), the
same as the block version: body pieces ride the body; tail segments, leg and
arm pieces are stretched between joints; pincers ride the wrists. Nothing
deforms. Sizes are at scale 1; variants scale every piece evenly.

Pieces are built in ROBLOX axes (x right, y up, -z ahead) as lofts: rings of
a rounded cross-section along the length, and converted to Blender on the
way in. Long pieces run along z with their near joint at +z and their far
joint at -z, back (dorsal) side +y, as Look places them.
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
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "ScorpionMesh.luau")

# The skeleton: must match Shared/Monsters/Scorpion.luau (scale 1).
TAIL_BASE = (0, 2.85, 5.3)
TAIL = [2.5, 2.3, 2.15, 2.0, 1.85, 1.7, 1.4, 1.15]
TAIL_WIDTH = [1.35, 1.25, 1.15, 1.05, 0.95, 0.88, 1.15, 0.45]
SHOULDER = (1.45, 2.35, -4.1)
ARM = (2.5, 2.3)
HIPS = [(1.7, 2.05, -3.3), (1.9, 2.05, -2.2), (1.9, 2.05, -1.1), (1.75, 2.05, 0.0)]
FEET = [(4.6, 0, -5.5), (5.4, 0, -3.0), (5.4, 0, -0.4), (4.7, 0, 2.5)]
LEG = (2.7, 3.2)
# How far each stretched piece runs past its joints (Look adds the same).
OVER = {"thigh": 0.25, "shin": 0.1, "upper": 0.3, "fore": 0.3, "tail": 0.35}
HAND_LEN, FINGER_LEN = 1.9, 1.8


def to_blender(p):
    """Roblox (x, y, z) -> Blender. The inverse of what the importer delivers,
    Blender (x, y, z) -> Roblox (-x, z, y) (measured for the Dust Devil dome)."""
    return Vector((-p[0], p[2], p[1]))


def to_roblox(v):
    return (-v[0], v[2], v[1])


# ---------------------------------------------------------------- lofting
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
    return 0.5 * ((2 * p1) + (-p0 + p2) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u * u + (-p0 + 3 * p1 - 3 * p2 + p3) * u ** 3)


DEFAULTS = {"cx": 0.0, "cy": 0.0, "rx": 0.3, "top": 0.3, "bot": 0.3, "p": 2.0, "keel": 0.0, "keelAt": 0.35, "keelW": 0.1, "teeth": 0.0}


def loft(bm, keys, z0, z1, samples=16, n=24):
    """A closed tube from z0 (t = 0) to z1 (t = 1) through the keys.
    Key fields: t, cx, cy (centre), rx (half width), top / bot (half heights
    above and below), p (2 = ellipse, higher = squarer), keel (ridge height
    on the back at x = +-keelAt * rx), teeth (bumps along the inner edge, for
    pincer fingers)."""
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
            h = f["top"] if sn > 0 else f["bot"]
            y = h * spow(sn, e)
            if f["keel"] > 0 and sn > 0:
                for side in (-1, 1):
                    d = (x - side * f["keelAt"] * f["rx"]) / max(f["keelW"] * f["rx"], 1e-3)
                    y += f["keel"] * math.exp(-d * d)
            if f["teeth"] != 0 and abs(sn) < 0.5 and c * f["teeth"] > 0:
                y += 0.0
                x += math.copysign(0.035, f["teeth"]) * max(0.0, math.sin(t * math.pi * 9)) * (1 - t)
            ring.append(bm.verts.new(to_blender((f["cx"] + x, f["cy"] + y, z))))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    for ring, key in ((rings[0], keys[0]), (rings[-1], keys[-1])):
        zc = z0 if ring is rings[0] else z1
        centre = bm.verts.new(to_blender((catmull(keys, 0 if ring is rings[0] else 1, "cx"), catmull(keys, 0 if ring is rings[0] else 1, "cy"), zc)))
        for k in range(n):
            bm.faces.new((ring[k], ring[(k + 1) % n], centre))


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


def centred(name, build):
    """A piece built by `build(bm)`, then moved so its bounding box is centred
    on the origin (Roblox centres a MeshPart on its box)."""
    bm = bmesh.new()
    build(bm)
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
sh.color_type = "MATERIAL"
sh.show_shadows = True
sh.show_cavity = True
sh.cavity_type = "BOTH"
sh.show_specular_highlight = True
world = bpy.data.worlds.new("Sky")
world.color = (0.55, 0.62, 0.72)
scene.world = world


def material(name, rgb):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*(c / 255 for c in rgb), 1)
    m.roughness = 0.35
    return m


# The mother's colours (the game sets colours per variant; these are for the renders).
MAT = {
    "shell": material("shell", (74, 42, 30)),
    "plate": material("plate", (58, 32, 24)),
    "limb": material("limb", (150, 84, 42)),
    "belly": material("belly", (178, 120, 70)),
    "tip": material("tip", (30, 20, 18)),
    "bulb": material("bulb", (170, 96, 46)),
    "eye": material("eye", (8, 8, 10)),
}

pieces = {}  # name -> {obj, kind, mat, centre (blender, before centring)}


def piece(name, kind, mat, build):
    obj, centre = centred(name, build)
    obj.data.materials.append(MAT[mat])
    pieces[name] = {"obj": obj, "kind": kind, "centre": centre}
    return obj


# ---------------------------------------------------------------- body pieces
def prosoma(bm):
    # The head shield: narrow at the front, domed, square edged.
    loft(bm, [
        {"t": 0.0, "cy": 2.25, "rx": 0.95, "top": 0.2, "bot": 0.28, "p": 3.0},
        {"t": 0.04, "cy": 2.28, "rx": 1.05, "top": 0.4, "bot": 0.38, "p": 3.4},
        {"t": 0.3, "cy": 2.38, "rx": 1.4, "top": 0.58, "bot": 0.46, "p": 3.6},
        {"t": 0.6, "cy": 2.43, "rx": 1.72, "top": 0.64, "bot": 0.5, "p": 3.6},
        {"t": 0.92, "cy": 2.45, "rx": 1.95, "top": 0.6, "bot": 0.5, "p": 3.6},
        {"t": 1.0, "cy": 2.45, "rx": 1.92, "top": 0.42, "bot": 0.45, "p": 3.4},
    ], -4.95, 0.1, samples=20, n=28)
    # The eye mound in the middle.
    loft(bm, [
        {"t": 0.0, "cy": 3.0, "rx": 0.05, "top": 0.03, "bot": 0.05},
        {"t": 0.3, "cy": 2.95, "rx": 0.34, "top": 0.18, "bot": 0.1},
        {"t": 0.7, "cy": 2.95, "rx": 0.36, "top": 0.18, "bot": 0.1},
        {"t": 1.0, "cy": 3.0, "rx": 0.05, "top": 0.03, "bot": 0.05},
    ], -3.95, -2.85, samples=8, n=16)


def eyes(bm):
    for side in (-1, 1):
        ball(bm, (side * 0.15, 3.15, -3.42), 0.1)
        for dx, dy, dz in ((0.82, 2.7, -4.62), (0.92, 2.67, -4.48), (0.74, 2.72, -4.74)):
            ball(bm, (side * dx, dy, dz), 0.06, segs=8)


def chelicerae(bm):
    for side in (-1, 1):
        loft(bm, [
            {"t": 0.0, "cx": side * 0.36, "cy": 2.12, "rx": 0.26, "top": 0.22, "bot": 0.2},
            {"t": 0.55, "cx": side * 0.36, "cy": 2.1, "rx": 0.24, "top": 0.2, "bot": 0.18},
            {"t": 0.85, "cx": side * 0.3, "cy": 2.06, "rx": 0.15, "top": 0.12, "bot": 0.1},
            {"t": 1.0, "cx": side * 0.24, "cy": 2.0, "rx": 0.03, "top": 0.03, "bot": 0.03},
        ], -4.75, -5.75, samples=8, n=12)


def mesosoma(bm):
    # Seven back plates, each tucked under the one in front, with a raised rim
    # and three faint ridges.
    widths = [1.98, 2.12, 2.2, 2.16, 2.02, 1.72, 1.3]
    tops = [0.5, 0.52, 0.53, 0.52, 0.5, 0.48, 0.46]
    for i, (rx, top) in enumerate(zip(widths, tops)):
        zf = 0.0 + i * 0.78
        zb = zf + 0.98 + (0.2 if i == 6 else 0)
        cy = 2.45 + 0.03 * i
        last = i == 6
        keys = [
            {"t": 0.0, "cy": cy - 0.08, "rx": rx * 0.96, "top": top * 0.7, "bot": 0.42, "p": 5.0, "keel": 0.03, "keelAt": 0.4},
            {"t": 0.15, "cy": cy - 0.02, "rx": rx * 0.99, "top": top * 0.92, "bot": 0.46, "p": 5.0, "keel": 0.035, "keelAt": 0.4},
            {"t": 0.75, "cy": cy, "rx": rx * (0.88 if last else 1.0), "top": top, "bot": 0.48, "p": 5.0, "keel": 0.04, "keelAt": 0.4},
            {"t": 0.92, "cy": cy + 0.03, "rx": rx * (0.68 if last else 1.0), "top": top * 1.02, "bot": 0.46, "p": 5.0, "keel": 0.03, "keelAt": 0.4},
            {"t": 1.0, "cy": cy + 0.01, "rx": rx * (0.55 if last else 0.98), "top": top * 0.86, "bot": 0.4, "p": 4.0},
        ]
        loft(bm, keys, zf, zb, samples=8, n=28)


def belly(bm):
    loft(bm, [
        {"t": 0.0, "cy": 2.1, "rx": 0.9, "top": 0.3, "bot": 0.22, "p": 2.4},
        {"t": 0.15, "cy": 2.05, "rx": 1.45, "top": 0.35, "bot": 0.36, "p": 2.6},
        {"t": 0.5, "cy": 2.05, "rx": 1.65, "top": 0.35, "bot": 0.38, "p": 2.6},
        {"t": 0.85, "cy": 2.1, "rx": 1.3, "top": 0.35, "bot": 0.34, "p": 2.6},
        {"t": 1.0, "cy": 2.2, "rx": 0.7, "top": 0.3, "bot": 0.25, "p": 2.4},
    ], -4.0, 5.1, samples=16, n=24)


piece("Prosoma", "body", "shell", prosoma)
piece("Eyes", "body", "eye", eyes)
piece("Chelicerae", "body", "plate", chelicerae)
piece("Mesosoma", "body", "plate", mesosoma)
piece("Belly", "body", "belly", belly)


# ---------------------------------------------------------------- tail
def tail_segment(i):
    length = TAIL[i] + OVER["tail"]
    w = TAIL_WIDTH[i]

    def build(bm):
        h = 0.9
        loft(bm, [
            {"t": 0.0, "rx": 0.62 * w / 2, "top": 0.62 * w * h / 2, "bot": 0.62 * w * h / 2, "p": 2.4},
            {"t": 0.14, "rx": 0.96 * w / 2, "top": 0.95 * w * h / 2, "bot": 0.9 * w * h / 2, "p": 2.6, "keel": 0.05 * w, "keelAt": 0.55},
            {"t": 0.55, "rx": w / 2, "top": w * h / 2, "bot": 0.92 * w * h / 2, "p": 2.6, "keel": 0.1 * w, "keelAt": 0.55},
            {"t": 0.88, "rx": 0.97 * w / 2, "top": 0.97 * w * h / 2, "bot": 0.9 * w * h / 2, "p": 2.6, "keel": 0.07 * w, "keelAt": 0.55},
            {"t": 1.0, "rx": 0.8 * w / 2, "top": 0.8 * w * h / 2, "bot": 0.78 * w * h / 2, "p": 2.4},
        ], length / 2, -length / 2, samples=12, n=24)
    return build


for i in range(6):
    piece(f"Tail{i + 1}", "tail", "plate" if i % 2 else "shell", tail_segment(i))


def vesicle(bm):
    # The venom bulb: swollen underneath.
    w = TAIL_WIDTH[6]
    length = TAIL[6] * 1.1 + 0.1
    loft(bm, [
        {"t": 0.0, "rx": 0.28 * w, "top": 0.26 * w, "bot": 0.28 * w},
        {"t": 0.3, "rx": 0.5 * w, "top": 0.42 * w, "bot": 0.56 * w, "cy": -0.04},
        {"t": 0.65, "rx": 0.44 * w, "top": 0.36 * w, "bot": 0.5 * w, "cy": -0.08},
        {"t": 1.0, "rx": 0.16 * w, "top": 0.14 * w, "bot": 0.16 * w, "cy": -0.12},
    ], length / 2, -length / 2, samples=14, n=24)


def aculeus(bm):
    # The barb: a hook curving down (the underside, -y).
    length = TAIL[7]
    loft(bm, [
        {"t": 0.0, "rx": 0.22, "top": 0.22, "bot": 0.22},
        {"t": 0.4, "rx": 0.16, "top": 0.16, "bot": 0.16, "cy": -0.06},
        {"t": 0.75, "rx": 0.09, "top": 0.09, "bot": 0.09, "cy": -0.22},
        {"t": 1.0, "rx": 0.01, "top": 0.01, "bot": 0.01, "cy": -0.45},
    ], length / 2, -length / 2, samples=12, n=16)


piece("Vesicle", "tail", "bulb", vesicle)
piece("Aculeus", "tail", "tip", aculeus)


# ---------------------------------------------------------------- legs and arms
def limb(length, keys, n=18, samples=14):
    def build(bm):
        loft(bm, keys, length / 2, -length / 2, samples=samples, n=n)
    return build


THIGH_LEN = LEG[0] + OVER["thigh"]
SHIN_LEN = LEG[1] + OVER["shin"]
piece("Thigh", "limb", "limb", limb(THIGH_LEN, [
    {"t": 0.0, "rx": 0.3, "top": 0.26, "bot": 0.26, "p": 2.6},
    {"t": 0.12, "rx": 0.27, "top": 0.24, "bot": 0.23, "p": 2.6},
    {"t": 0.55, "rx": 0.22, "top": 0.2, "bot": 0.19, "p": 2.6},
    {"t": 0.9, "rx": 0.24, "top": 0.22, "bot": 0.21, "p": 2.6},
    {"t": 1.0, "rx": 0.19, "top": 0.18, "bot": 0.18, "p": 2.4},
]))
piece("Shin", "limb", "limb", limb(SHIN_LEN, [
    {"t": 0.0, "rx": 0.22, "top": 0.21, "bot": 0.2, "p": 2.4},
    {"t": 0.3, "rx": 0.19, "top": 0.18, "bot": 0.17, "p": 2.4},
    {"t": 0.62, "rx": 0.15, "top": 0.14, "bot": 0.13},
    {"t": 0.85, "rx": 0.1, "top": 0.09, "bot": 0.09, "cy": -0.02},
    {"t": 0.94, "rx": 0.06, "top": 0.06, "bot": 0.06, "cy": -0.07},
    {"t": 1.0, "rx": 0.015, "top": 0.015, "bot": 0.015, "cy": -0.16},
]))
UPPER_LEN = ARM[0] + OVER["upper"]
FORE_LEN = ARM[1] + OVER["fore"]
piece("ArmUpper", "limb", "limb", limb(UPPER_LEN, [
    {"t": 0.0, "rx": 0.36, "top": 0.28, "bot": 0.28, "p": 3.0},
    {"t": 0.5, "rx": 0.32, "top": 0.26, "bot": 0.25, "p": 3.0, "keel": 0.03, "keelAt": 0.5},
    {"t": 1.0, "rx": 0.35, "top": 0.28, "bot": 0.27, "p": 3.0},
]))
piece("ArmFore", "limb", "shell", limb(FORE_LEN, [
    {"t": 0.0, "rx": 0.34, "top": 0.28, "bot": 0.27, "p": 3.0},
    {"t": 0.5, "rx": 0.37, "top": 0.3, "bot": 0.29, "p": 3.0, "keel": 0.04, "keelAt": 0.5},
    {"t": 0.85, "rx": 0.46, "top": 0.37, "bot": 0.35, "p": 3.0, "keel": 0.04, "keelAt": 0.5},
    {"t": 1.0, "rx": 0.4, "top": 0.32, "bot": 0.3, "p": 2.8},
]))
piece("Hand", "hand", "limb", limb(HAND_LEN, [
    {"t": 0.0, "rx": 0.38, "top": 0.3, "bot": 0.3, "p": 2.6},
    {"t": 0.2, "rx": 0.6, "top": 0.4, "bot": 0.4, "p": 3.0, "keel": 0.05, "keelAt": 0.45},
    {"t": 0.6, "rx": 0.66, "top": 0.43, "bot": 0.42, "p": 3.0, "keel": 0.05, "keelAt": 0.45},
    {"t": 0.9, "rx": 0.52, "top": 0.34, "bot": 0.33, "p": 2.8},
    {"t": 1.0, "rx": 0.42, "top": 0.26, "bot": 0.26, "p": 2.6},
], n=24, samples=14))


def finger(direction):
    # A pincer finger, curving toward `direction` (-1 = -x, +1 = +x), toothed on that side.
    return limb(FINGER_LEN, [
        {"t": 0.0, "rx": 0.26, "top": 0.22, "bot": 0.21, "cx": 0, "teeth": direction},
        {"t": 0.4, "rx": 0.2, "top": 0.17, "bot": 0.16, "cx": direction * 0.05, "teeth": direction},
        {"t": 0.75, "rx": 0.12, "top": 0.1, "bot": 0.1, "cx": direction * 0.14, "teeth": direction},
        {"t": 1.0, "rx": 0.015, "top": 0.015, "bot": 0.015, "cx": direction * 0.32, "teeth": direction},
    ], n=16, samples=16)


piece("FingerToMinusX", "finger", "tip", finger(-1))
piece("FingerToPlusX", "finger", "tip", finger(1))


# ---------------------------------------------------------------- the idle pose (renders only)
def v(t):
    return Vector(t)


def ik2(a, target, l1, l2, pole):
    off = target - a
    dist = max(min(off.length, l1 + l2 - 1e-3), abs(l1 - l2) + 1e-3)
    d = off.normalized()
    along = (l1 * l1 - l2 * l2 + dist * dist) / (2 * dist)
    out = math.sqrt(max(0.0, l1 * l1 - along * along))
    side = pole - d * pole.dot(d)
    return a + d * along + side.normalized() * out, a + d * dist


def solve_tail(tz, ty):
    best = None
    for i in range(300):
        for j in range(130):
            b0, c = -0.6 + i * 0.012, -0.1 + j * 0.0056
            h = vv = 0.0
            for k, L in enumerate(TAIL):
                a = b0 + k * c
                h += math.cos(a) * L
                vv += math.sin(a) * L
            e = (h - (tz - TAIL_BASE[2])) ** 2 + (vv - (ty - TAIL_BASE[1])) ** 2
            if best is None or e < best[0]:
                best = (e, b0, c)
    _, b0, c = best
    pts, h, vv = [v(TAIL_BASE)], 0.0, 0.0
    for k, L in enumerate(TAIL):
        a = b0 + k * c
        h += math.cos(a) * L
        vv += math.sin(a) * L
        pts.append(v((0, TAIL_BASE[1] + vv, TAIL_BASE[2] + h)))
    return pts, b0, c


def place(obj, mid, forward, up):
    """Put a piece (Roblox frame: -z along `forward`, +y toward `up`) at `mid`."""
    f = forward.normalized()
    u = (up - f * up.dot(f)).normalized()
    r = u.cross(-f)  # right = up x back
    rb, ub, bb = (to_blender(r), to_blender(u), to_blender(-f))
    # Mesh local axes in Blender: roblox x -> -bx, roblox y -> bz, roblox z -> by.
    m = Matrix((
        (-rb.x, bb.x, ub.x),
        (-rb.y, bb.y, ub.y),
        (-rb.z, bb.z, ub.z),
    ))
    obj.matrix_world = Matrix.Translation(to_blender(mid)) @ m.to_4x4()


def copy(name):
    src = pieces[name]["obj"]
    o = src.copy()
    bpy.context.scene.collection.objects.link(o)
    return o


def mirror(p):
    return v((-p.x, p.y, p.z))


def pose_idle():
    for name in ("Prosoma", "Eyes", "Chelicerae", "Mesosoma", "Belly"):
        o = pieces[name]["obj"]
        o.location = pieces[name]["centre"]
    pts, b0, c = solve_tail(0.4, 6.9)
    for i in range(8):
        a, b = pts[i], pts[i + 1]
        ang = b0 + i * c
        dorsal = v((0, math.cos(ang), -math.sin(ang)))
        name = f"Tail{i + 1}" if i < 6 else ("Vesicle" if i == 6 else "Aculeus")
        o = pieces[name]["obj"]
        place(o, (a + b) / 2, b - a, dorsal)
    for i, (hip, foot) in enumerate(zip(HIPS, FEET)):
        for side in (1, -1):
            h = v(hip) if side == 1 else mirror(v(hip))
            f = v(foot) if side == 1 else mirror(v(foot))
            pole = v((side, 1.5, 0))
            knee, end = ik2(h, f, LEG[0], LEG[1], pole)
            place(copy("Thigh"), (h + knee) / 2, knee - h, pole)
            place(copy("Shin"), (knee + end) / 2, end - knee, pole)
    for side in (1, -1):
        sh_ = v(SHOULDER) if side == 1 else mirror(v(SHOULDER))
        wrist_t = v((2.2 * side, 2.2, -7.9))
        aim = v((2.45 * side, 2.25, -9.2))
        elbow, wrist = ik2(sh_, wrist_t, ARM[0], ARM[1], v((side, 0.9, 0.5)))
        up = v((0, 1, 0))
        place(copy("ArmUpper"), (sh_ + elbow) / 2, elbow - sh_, up)
        place(copy("ArmFore"), (elbow + wrist) / 2, wrist - elbow, up)
        d = (aim - wrist).normalized()
        hand_mid = wrist + d * (HAND_LEN / 2 - 0.15)
        place(copy("Hand"), hand_mid, d, up)
        tip = wrist + d * (HAND_LEN - 0.2)
        right = up.cross(-d).normalized()
        for which, off, name in (("outer", 0.28, "FingerToMinusX" if side == 1 else "FingerToPlusX"),
                                 ("inner", -0.28, "FingerToPlusX" if side == 1 else "FingerToMinusX")):
            base = tip + right * (side * off)
            place(copy(name), base + d * (FINGER_LEN / 2 - 0.1), d, up)
    for name in ("Thigh", "Shin", "ArmUpper", "ArmFore", "Hand", "FingerToMinusX", "FingerToPlusX"):
        pieces[name]["obj"].hide_render = True
    ground = bpy.data.meshes.new("Ground")
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=40)
    bm.to_mesh(ground)
    g = bpy.data.objects.new("Ground", ground)
    g.data.materials.append(material("sand", (222, 190, 140)))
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
    pose_idle()
    # Roblox ahead (-z) is Blender -y; the right side (+x) is Blender -x.
    cams = {
        "front34": camera("Front34", to_blender((20, 12, -22)), to_blender((0, 3.2, -1)), 40),
        "side": camera("Side", to_blender((30, 5, 0)), to_blender((0, 4, -1)), 40),
        "top": camera("Top", to_blender((0, 26, 2)), to_blender((0, 0, 0.5)), 40),
    }
    for name, cam in cams.items():
        scene.camera = cam
        scene.render.filepath = os.path.join(OUT, f"scorpion_{name}.png")
        bpy.ops.render.render(write_still=True)
    print(f"rendered {len(cams)} views to {OUT}")


# ---------------------------------------------------------------- export for Roblox
def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(t):
    return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"


def size_of(obj):
    xs = [c.co.x for c in obj.data.vertices]
    ys = [c.co.y for c in obj.data.vertices]
    zs = [c.co.z for c in obj.data.vertices]
    b = (max(xs) - min(xs), max(ys) - min(ys), max(zs) - min(zs))
    return (b[0], b[2], b[1])  # Roblox axes (sizes are positive)


if DO_EXPORT:
    for o in list(scene.objects):
        o.select_set(False)
    names = list(pieces)
    for name in names:
        o = pieces[name]["obj"]
        o.hide_render = False
        # Body pieces sit where they belong; the rest at the origin, unturned.
        o.matrix_world = Matrix.Translation(pieces[name]["centre"]) if pieces[name]["kind"] == "body" else Matrix()
        o.select_set(True)
    glb = os.path.join(OUT, "Scorpion.glb")
    bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_yup=True, export_apply=True)
    tris = sum(sum(len(p.vertices) - 2 for p in pieces[n]["obj"].data.polygons) for n in names)
    print(f"exported {len(names)} pieces ({tris} triangles) to {glb}")

    rows = []
    for name in names:
        p = pieces[name]
        at = to_roblox(p["centre"]) if p["kind"] == "body" else (0, 0, 0)
        rows.append(f'\t\t{name} = {{ kind = "{p["kind"]}", size = {vec(size_of(p["obj"]))}, at = {vec(at)} }},')
    text = f'''--!strict
--[[
	ScorpionMesh: every piece of the Blender scorpion, at scale 1 (Roblox axes,
	studs). GENERATED by tools/monsters/scorpion.py (export); don't edit by
	hand, change the script and export again.

	The meshes are the Model asset VfxArt.MODELS.scorpion, one MeshPart per
	piece, named as here (ReplicatedStorage.Art.scorpion once ArtService has
	loaded it).

	kind   body    rides the body: `at` is its centre in the body's frame
	       tail    a tail segment, stretched between two tail joints
	       limb    a leg or arm piece, stretched between two joints
	       hand    a pincer's palm, on the wrist
	       finger  a pincer finger (FingerToMinusX curves toward -x, ToPlusX toward +x)
	size   its size at scale 1; stretched pieces keep x and y and take their
	       length along z from the joints
	Long pieces run along z: near joint +z, far joint -z, back (dorsal) side +y.
]]

export type Piece = {{ kind: string, size: Vector3, at: Vector3 }}

local ScorpionMesh: {{ pieces: {{ [string]: Piece }}, handLength: number, fingerLength: number }} = {{
	handLength = {num(HAND_LEN)},
	fingerLength = {num(FINGER_LEN)},
	pieces = {{
{chr(10).join(rows)}
	}},
}}

return ScorpionMesh
'''
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(text)
    print(f"wrote {TABLE}")
