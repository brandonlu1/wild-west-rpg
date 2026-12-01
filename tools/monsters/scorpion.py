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


def surface(keys, z0, z1, t, th):
    """The point on a loft's surface at `t` along it and angle `th` round it
    (0 = +x, pi/2 = the back), and the way out from there. Roblox axes."""
    keys = [{**DEFAULTS, **k} for k in keys]
    f = {name: catmull(keys, t, name) for name in DEFAULTS}
    e = 2 / max(f["p"], 1.2)
    c, sn = math.cos(th), math.sin(th)
    x = f["rx"] * spow(c, e)
    y = (f["top"] if sn > 0 else f["bot"]) * spow(sn, e)
    z = z0 + (z1 - z0) * t
    out = Vector((c, sn, 0)).normalized()
    return Vector((f["cx"] + x, f["cy"] + y, z)), out


def spike(bm, base, direction, length, radius, segs=6):
    """A cone from `base` (sunk a little into the surface) along `direction`. Roblox axes."""
    d = Vector(direction).normalized()
    start = Vector(base) - d * radius * 0.6
    bd = to_blender(d).normalized()
    rot = bd.to_track_quat("Z", "Y").to_matrix().to_4x4()
    centre = to_blender(start + d * (length / 2))
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=True, segments=segs, radius1=radius, radius2=0.0, depth=length,
                          matrix=Matrix.Translation(centre) @ rot)


def granule(bm, at, r, out=None):
    """A low bump, mostly sunk into the shell along `out`. Roblox axes."""
    centre = Vector(at) - (Vector(out).normalized() * r * 0.55 if out is not None else Vector((0, r * 0.55, 0)))
    ball(bm, tuple(centre), r, segs=6)


def ball(bm, centre, r, segs=10):
    m = bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=max(6, segs // 2), radius=r)
    bmesh.ops.translate(bm, verts=m["verts"], vec=to_blender(centre))


TILE = 2.4  # studs the chitin texture covers before it repeats


def box_uv(bm):
    """UVs by box projection, at the same scale on every piece (the chitin
    texture tiles, so seams between projections hide in the pattern)."""
    bm.normal_update()
    uv = bm.loops.layers.uv.verify()
    for face in bm.faces:
        n = face.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        a, b = [(1, 2), (0, 2), (0, 1)][ax]
        for loop in face.loops:
            co = loop.vert.co
            loop[uv].uv = (co[a] / TILE, co[b] / TILE)


def finish(name, bm):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    box_uv(bm)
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
sh.color_type = "OBJECT"
sh.show_shadows = True
sh.show_cavity = True
sh.cavity_type = "BOTH"
sh.show_specular_highlight = True
world = bpy.data.worlds.new("Sky")
world.color = (0.55, 0.62, 0.72)
scene.world = world


import numpy as np

TEX = 512


def wrap_noise(rng, n, freqs, amps):
    """Tileable noise: sine waves with whole-number frequencies across the tile."""
    y, x = np.mgrid[0:n, 0:n] / n
    out = np.zeros((n, n))
    for (lo, hi), amp in zip(freqs, amps):
        for _ in range(8):
            fx, fy = rng.integers(-hi, hi + 1, 2)
            if abs(fx) < lo and abs(fy) < lo:
                continue
            out += amp * np.sin(2 * np.pi * (fx * x + fy * y) + rng.uniform(0, 2 * np.pi))
    return out / max(np.abs(out).max(), 1e-6)


def wrap_dots(rng, n, count, radius):
    """Tileable round dots (0 to 1), `radius` a share of the tile."""
    y, x = np.mgrid[0:n, 0:n] / n
    best = np.full((n, n), 9.0)
    for _ in range(count):
        px, py = rng.uniform(0, 1, 2)
        dx = np.abs(x - px)
        dx = np.minimum(dx, 1 - dx)
        dy = np.abs(y - py)
        dy = np.minimum(dy, 1 - dy)
        r = radius * rng.uniform(0.6, 1.3)
        best = np.minimum(best, np.sqrt(dx * dx + dy * dy) / r)
    return np.clip(1 - best, 0, 1)


def chitin_textures():
    """Overlay colour (grime and wear over the part's own colour, which the
    game sets per kind), normal and roughness maps for the shell. Tiles every
    TILE studs."""
    rng = np.random.default_rng(7)
    n = TEX
    broad = wrap_noise(rng, n, [(1, 3), (3, 7)], [1.0, 0.5])
    fine = wrap_noise(rng, n, [(10, 24), (24, 48)], [1.0, 0.6])
    pits = wrap_dots(rng, n, 70, 0.018) ** 1.5
    bumps = wrap_dots(rng, n, 45, 0.04) ** 0.8
    y, x = np.mgrid[0:n, 0:n] / n
    scratch = np.zeros((n, n))
    for _ in range(6):
        fx, fy = rng.integers(-3, 4, 2)
        if fx == 0 and fy == 0:
            continue
        wave = np.sin(2 * np.pi * (fx * x + fy * y) * 3 + rng.uniform(0, 6.28) + 0.6 * broad)
        mask = wrap_noise(rng, n, [(1, 2)], [1]) > 0.3
        scratch = np.maximum(scratch, np.clip((np.abs(wave) - 0.985) / 0.015, 0, 1) * mask)
    height = 0.35 * broad + 0.18 * fine + 0.9 * bumps - 1.1 * pits - 0.3 * scratch

    # Normal map (OpenGL: green up), from the height's slopes.
    strength = 9.0
    dx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * strength
    dy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * strength
    length = np.sqrt(dx * dx + dy * dy + 1)
    ones = np.ones_like(height)
    normal = np.dstack([0.5 - 0.5 * dx / length, 0.5 - 0.5 * dy / length, 0.5 + 0.5 / length, ones])

    # Roughness: glossy shell, dull in pits and scratches (glTF: green = roughness, blue = metal).
    rough = np.clip(0.3 + 0.12 * fine + 0.45 * pits + 0.3 * scratch - 0.12 * bumps, 0.12, 0.95)
    orm = np.dstack([ones, rough, 0 * ones, ones])

    # Overlay colour: dark grime in pits and blotches, pale wear on bumps and scratches.
    rgb = np.zeros((n, n, 3))
    alpha = np.zeros((n, n))
    for color, a in (
        ((0.04, 0.025, 0.02), 0.28 * np.clip(broad, 0, 1) + 0.12),
        ((0.03, 0.02, 0.015), 0.75 * pits),
        ((0.95, 0.85, 0.68), 0.22 * np.clip(bumps - 0.3, 0, 1)),
        ((0.9, 0.82, 0.7), 0.35 * scratch),
    ):
        a = np.clip(a, 0, 1)
        # Premultiplied "over", so the result is the colour and how much it covers.
        rgb = rgb * (1 - a[..., None]) + np.array(color) * a[..., None]
        alpha = alpha + (1 - alpha) * a
    straight = np.clip(rgb / np.maximum(alpha[..., None], 1e-4), 0, 1)
    color = np.dstack([straight, alpha])
    return color, normal, orm


def save_image(name, rgba, colorspace):
    img = bpy.data.images.new(name, TEX, TEX, alpha=True)
    img.colorspace_settings.name = colorspace
    img.pixels.foreach_set(rgba.astype(np.float32).ravel())
    img.filepath_raw = os.path.join(OUT, name + ".png")
    img.file_format = "PNG"
    img.save()
    return img


def chitin_material():
    color, normal, orm = chitin_textures()
    ci = save_image("chitin_color", color, "sRGB")
    ni = save_image("chitin_normal", normal, "Non-Color")
    ri = save_image("chitin_orm", orm, "Non-Color")
    m = bpy.data.materials.new("Chitin")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tc = nt.nodes.new("ShaderNodeTexImage")
    tc.image = ci
    nt.links.new(tc.outputs["Color"], bsdf.inputs["Base Color"])
    tn = nt.nodes.new("ShaderNodeTexImage")
    tn.image = ni
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    tr = nt.nodes.new("ShaderNodeTexImage")
    tr.image = ri
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(tr.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    return m


CHITIN = chitin_material()
EYE = bpy.data.materials.new("Eye")  # plain (no textures): the game makes the eyes glow

# Render colours per role (the mother's); in the game the part colour does this.
ROLE = {
    "shell": (102, 60, 34), "plate": (84, 48, 28), "limb": (150, 84, 42), "belly": (186, 128, 74),
    "tip": (30, 20, 18), "bulb": (170, 96, 46), "eye": (255, 40, 20),
}

pieces = {}  # name -> {obj, kind, mat, centre (blender, before centring)}


def piece(name, kind, mat, build):
    obj, centre = centred(name, build)
    obj.data.materials.append(EYE if mat == "eye" else CHITIN)
    obj.color = (*(c / 255 for c in ROLE[mat]), 1)
    pieces[name] = {"obj": obj, "kind": kind, "centre": centre}
    return obj


# ---------------------------------------------------------------- body pieces
import random

PROSOMA_KEYS = [
    {"t": 0.0, "cy": 2.25, "rx": 0.95, "top": 0.2, "bot": 0.28, "p": 3.0},
    {"t": 0.04, "cy": 2.28, "rx": 1.05, "top": 0.4, "bot": 0.38, "p": 3.4},
    {"t": 0.3, "cy": 2.38, "rx": 1.4, "top": 0.58, "bot": 0.46, "p": 3.6, "keel": 0.06, "keelAt": 0.08, "keelW": 0.06},
    {"t": 0.6, "cy": 2.43, "rx": 1.72, "top": 0.64, "bot": 0.5, "p": 3.6, "keel": 0.07, "keelAt": 0.06, "keelW": 0.05},
    {"t": 0.92, "cy": 2.45, "rx": 1.95, "top": 0.6, "bot": 0.5, "p": 3.6, "keel": 0.05, "keelAt": 0.05, "keelW": 0.05},
    {"t": 1.0, "cy": 2.45, "rx": 1.92, "top": 0.42, "bot": 0.45, "p": 3.4},
]
PROSOMA_Z = (-4.95, 0.1)
TERGITE_WIDTHS = [1.98, 2.12, 2.2, 2.16, 2.02, 1.72, 1.3]
TERGITE_TOPS = [0.5, 0.52, 0.53, 0.52, 0.5, 0.48, 0.46]


def tergite(i):
    rx, top = TERGITE_WIDTHS[i], TERGITE_TOPS[i]
    zf = 0.0 + i * 0.78
    zb = zf + 0.98 + (0.2 if i == 6 else 0)
    cy = 2.45 + 0.03 * i
    last = i == 6
    keys = [
        {"t": 0.0, "cy": cy - 0.08, "rx": rx * 0.96, "top": top * 0.7, "bot": 0.42, "p": 5.0, "keel": 0.03, "keelAt": 0.4},
        {"t": 0.15, "cy": cy - 0.02, "rx": rx * 0.99, "top": top * 0.92, "bot": 0.46, "p": 5.0, "keel": 0.05, "keelAt": 0.4},
        {"t": 0.75, "cy": cy, "rx": rx * (0.88 if last else 1.0), "top": top, "bot": 0.48, "p": 5.0, "keel": 0.06, "keelAt": 0.4},
        {"t": 0.92, "cy": cy + 0.03, "rx": rx * (0.68 if last else 1.0), "top": top * 1.02, "bot": 0.46, "p": 5.0, "keel": 0.04, "keelAt": 0.4},
        {"t": 1.0, "cy": cy + 0.01, "rx": rx * (0.55 if last else 0.98), "top": top * 0.86, "bot": 0.4, "p": 4.0},
    ]
    return keys, zf, zb


def prosoma(bm):
    # The head shield: narrow at the front, domed, square edged, a ridge down
    # the middle and rough with granules.
    loft(bm, PROSOMA_KEYS, *PROSOMA_Z, samples=24, n=32)
    # The eye mound in the middle.
    loft(bm, [
        {"t": 0.0, "cy": 3.0, "rx": 0.05, "top": 0.03, "bot": 0.05},
        {"t": 0.3, "cy": 2.95, "rx": 0.34, "top": 0.2, "bot": 0.1},
        {"t": 0.7, "cy": 2.95, "rx": 0.36, "top": 0.2, "bot": 0.1},
        {"t": 1.0, "cy": 3.0, "rx": 0.05, "top": 0.03, "bot": 0.05},
    ], -3.95, -2.85, samples=8, n=16)
    # Brow ridges over the eyes.
    for side in (-1, 1):
        loft(bm, [
            {"t": 0.0, "cx": side * 0.3, "cy": 3.0, "rx": 0.04, "top": 0.03, "bot": 0.03},
            {"t": 0.5, "cx": side * 0.34, "cy": 3.1, "rx": 0.08, "top": 0.09, "bot": 0.05},
            {"t": 1.0, "cx": side * 0.3, "cy": 3.0, "rx": 0.04, "top": 0.03, "bot": 0.03},
        ], -3.85, -3.0, samples=6, n=10)
    rng = random.Random(11)
    for _ in range(30):
        t = rng.uniform(0.08, 0.95)
        th = rng.uniform(0.25, math.pi - 0.25)
        at, out = surface(PROSOMA_KEYS, *PROSOMA_Z, t, th)
        if abs(at.x) < 0.5 and -4.0 < at.z < -2.8:
            continue  # leave the eye mound clear
        granule(bm, at, rng.uniform(0.05, 0.08), out)


def eyes(bm):
    for side in (-1, 1):
        ball(bm, (side * 0.16, 3.19, -3.42), 0.16)
        for dx, dy, dz in ((0.82, 2.7, -4.62), (0.92, 2.67, -4.48), (0.74, 2.72, -4.74)):
            ball(bm, (side * dx, dy, dz), 0.085, segs=8)


def chelicerae(bm):
    for side in (-1, 1):
        keys = [
            {"t": 0.0, "cx": side * 0.36, "cy": 2.12, "rx": 0.26, "top": 0.22, "bot": 0.2},
            {"t": 0.55, "cx": side * 0.36, "cy": 2.1, "rx": 0.24, "top": 0.2, "bot": 0.18},
            {"t": 0.85, "cx": side * 0.3, "cy": 2.06, "rx": 0.15, "top": 0.12, "bot": 0.1},
            {"t": 1.0, "cx": side * 0.24, "cy": 2.0, "rx": 0.03, "top": 0.03, "bot": 0.03},
        ]
        loft(bm, keys, -4.75, -5.75, samples=8, n=12)
        at, _ = surface(keys, -4.75, -5.75, 0.8, -math.pi / 2)
        spike(bm, at, (-side * 0.4, -1, -0.8), 0.22, 0.05)


def mesosoma(bm):
    # Seven back plates, each tucked under the one in front, with raised
    # ridges and a row of granules along each.
    rng = random.Random(12)
    for i in range(7):
        keys, zf, zb = tergite(i)
        loft(bm, keys, zf, zb, samples=8, n=32)
        for th in (math.pi / 2, math.pi / 2 - 0.62, math.pi / 2 + 0.62):
            for t in (0.35, 0.7):
                at, out = surface(keys, zf, zb, t, th)
                granule(bm, at, rng.uniform(0.06, 0.09), out)
        for side in (-1, 1):
            at, out = surface(keys, zf, zb, 0.6, math.pi / 2 - side * 1.25)
            granule(bm, at, 0.07, out)


def back_spikes(bm):
    # The mother's armour: a row of thorns down each side of her back.
    for i in range(6):
        keys, zf, zb = tergite(i)
        for side in (-1, 1):
            at, _ = surface(keys, zf, zb, 0.72, math.pi / 2 - side * 0.62)
            length = 0.55 - 0.04 * i
            spike(bm, at, (side * 0.3, 1, 0.55), length, 0.11, segs=7)
    for side in (-1, 1):
        at, _ = surface(PROSOMA_KEYS, *PROSOMA_Z, 0.85, math.pi / 2 - side * 0.5)
        spike(bm, at, (side * 0.45, 1, 0.3), 0.42, 0.1, segs=7)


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
piece("BackSpikes", "body", "tip", back_spikes)
piece("Belly", "body", "belly", belly)


# ---------------------------------------------------------------- tail
def tail_segment(i):
    length = TAIL[i] + OVER["tail"]
    w = TAIL_WIDTH[i]
    h = 0.9
    keys = [
        {"t": 0.0, "rx": 0.62 * w / 2, "top": 0.62 * w * h / 2, "bot": 0.62 * w * h / 2, "p": 2.4},
        {"t": 0.14, "rx": 0.96 * w / 2, "top": 0.95 * w * h / 2, "bot": 0.9 * w * h / 2, "p": 2.8, "keel": 0.06 * w, "keelAt": 0.55},
        {"t": 0.55, "rx": w / 2, "top": w * h / 2, "bot": 0.92 * w * h / 2, "p": 2.8, "keel": 0.11 * w, "keelAt": 0.55},
        {"t": 0.88, "rx": 0.97 * w / 2, "top": 0.97 * w * h / 2, "bot": 0.9 * w * h / 2, "p": 2.8, "keel": 0.09 * w, "keelAt": 0.55},
        {"t": 1.0, "rx": 0.8 * w / 2, "top": 0.8 * w * h / 2, "bot": 0.78 * w * h / 2, "p": 2.4},
    ]

    def build(bm):
        loft(bm, keys, length / 2, -length / 2, samples=14, n=28)
        # Saw teeth along both back ridges, raked toward the body.
        for side in (-1, 1):
            for t in (0.3, 0.52, 0.74):
                at, _ = surface(keys, length / 2, -length / 2, t, math.pi / 2 - side * 0.55)
                spike(bm, at + Vector((0, 0.06 * w, 0)), (side * 0.35, 1, 0.6), 0.3 * w, 0.09 * w)
        # Granules down the underside ridges.
        for side in (-1, 1):
            for t in (0.35, 0.65):
                at, out = surface(keys, length / 2, -length / 2, t, -math.pi / 2 - side * 0.5)
                granule(bm, at, 0.07 * w, out)
    return build


for i in range(6):
    piece(f"Tail{i + 1}", "tail", "plate" if i % 2 else "shell", tail_segment(i))


def vesicle(bm):
    # The venom bulb: swollen underneath, with the spur under the barb.
    w = TAIL_WIDTH[6]
    length = TAIL[6] * 1.1 + 0.1
    keys = [
        {"t": 0.0, "rx": 0.28 * w, "top": 0.26 * w, "bot": 0.28 * w},
        {"t": 0.3, "rx": 0.5 * w, "top": 0.42 * w, "bot": 0.56 * w, "cy": -0.04},
        {"t": 0.65, "rx": 0.44 * w, "top": 0.36 * w, "bot": 0.5 * w, "cy": -0.08},
        {"t": 1.0, "rx": 0.16 * w, "top": 0.14 * w, "bot": 0.16 * w, "cy": -0.12},
    ]
    loft(bm, keys, length / 2, -length / 2, samples=16, n=28)
    at, _ = surface(keys, length / 2, -length / 2, 0.78, -math.pi / 2)
    spike(bm, at, (0, -1, -0.7), 0.32, 0.09, segs=7)
    rng = random.Random(13)
    for _ in range(10):
        at, out = surface(keys, length / 2, -length / 2, rng.uniform(0.2, 0.7), rng.uniform(-math.pi * 0.9, -math.pi * 0.1))
        granule(bm, at, rng.uniform(0.05, 0.07), out)


def aculeus(bm):
    # The barb: long, thin and hooked down (the underside, -y).
    length = TAIL[7]
    loft(bm, [
        {"t": 0.0, "rx": 0.21, "top": 0.21, "bot": 0.21},
        {"t": 0.35, "rx": 0.14, "top": 0.14, "bot": 0.14, "cy": -0.05},
        {"t": 0.7, "rx": 0.065, "top": 0.065, "bot": 0.065, "cy": -0.22},
        {"t": 1.0, "rx": 0.004, "top": 0.004, "bot": 0.004, "cy": -0.55},
    ], length / 2, -length / 2, samples=16, n=16)


piece("Vesicle", "tail", "bulb", vesicle)
piece("Aculeus", "tail", "tip", aculeus)


# ---------------------------------------------------------------- legs and arms
def limb(length, keys, extras=None, n=18, samples=14):
    def build(bm):
        loft(bm, keys, length / 2, -length / 2, samples=samples, n=n)
        if extras:
            extras(bm, keys, length / 2, -length / 2)
    return build


def spines(rows, length, radius, lean=0.7):
    """Spines at (t, angle) spots, raked toward the far end (-z)."""
    def add(bm, keys, z0, z1):
        for t, th in rows:
            at, out = surface(keys, z0, z1, t, th)
            spike(bm, at, out + Vector((0, 0, -lean)), length, radius)
    return add


def rough(count, seed, size, lo=0.2, hi=math.pi - 0.2, then=None):
    """Granules scattered over the back and sides."""
    def add(bm, keys, z0, z1):
        rng = random.Random(seed)
        for _ in range(count):
            at, out = surface(keys, z0, z1, rng.uniform(0.08, 0.92), rng.uniform(lo, hi))
            granule(bm, at, rng.uniform(size * 0.8, size * 1.2), out)
        if then:
            then(bm, keys, z0, z1)
    return add


THIGH_LEN = LEG[0] + OVER["thigh"]
SHIN_LEN = LEG[1] + OVER["shin"]
piece("Thigh", "limb", "limb", limb(THIGH_LEN, [
    {"t": 0.0, "rx": 0.3, "top": 0.26, "bot": 0.26, "p": 2.6},
    {"t": 0.12, "rx": 0.27, "top": 0.24, "bot": 0.23, "p": 2.6},
    {"t": 0.55, "rx": 0.22, "top": 0.2, "bot": 0.19, "p": 2.6},
    {"t": 0.9, "rx": 0.25, "top": 0.23, "bot": 0.21, "p": 2.6},
    {"t": 1.0, "rx": 0.19, "top": 0.18, "bot": 0.18, "p": 2.4},
], spines([(0.28, math.pi / 2), (0.5, math.pi / 2 + 0.5), (0.72, math.pi / 2), (0.9, math.pi / 2 - 0.5)], 0.42, 0.07)))
piece("Shin", "limb", "limb", limb(SHIN_LEN, [
    {"t": 0.0, "rx": 0.22, "top": 0.21, "bot": 0.2, "p": 2.4},
    {"t": 0.3, "rx": 0.19, "top": 0.18, "bot": 0.17, "p": 2.4},
    {"t": 0.62, "rx": 0.15, "top": 0.14, "bot": 0.13},
    {"t": 0.85, "rx": 0.1, "top": 0.09, "bot": 0.09, "cy": -0.02},
    {"t": 0.94, "rx": 0.06, "top": 0.06, "bot": 0.06, "cy": -0.07},
    {"t": 1.0, "rx": 0.015, "top": 0.015, "bot": 0.015, "cy": -0.16},
], spines([(0.18, math.pi / 2), (0.36, math.pi / 2), (0.54, math.pi / 2), (0.84, -math.pi / 2 + 0.6), (0.84, -math.pi / 2 - 0.6)], 0.3, 0.05)))
UPPER_LEN = ARM[0] + OVER["upper"]
FORE_LEN = ARM[1] + OVER["fore"]
piece("ArmUpper", "limb", "limb", limb(UPPER_LEN, [
    {"t": 0.0, "rx": 0.36, "top": 0.28, "bot": 0.28, "p": 3.0},
    {"t": 0.5, "rx": 0.32, "top": 0.26, "bot": 0.25, "p": 3.0, "keel": 0.04, "keelAt": 0.5},
    {"t": 1.0, "rx": 0.35, "top": 0.28, "bot": 0.27, "p": 3.0},
], rough(10, 21, 0.07, then=spines([(0.4, 0.0), (0.4, math.pi), (0.75, 0.0), (0.75, math.pi)], 0.26, 0.06))))
piece("ArmFore", "limb", "shell", limb(FORE_LEN, [
    {"t": 0.0, "rx": 0.34, "top": 0.28, "bot": 0.27, "p": 3.0},
    {"t": 0.5, "rx": 0.37, "top": 0.3, "bot": 0.29, "p": 3.0, "keel": 0.05, "keelAt": 0.5},
    {"t": 0.85, "rx": 0.46, "top": 0.37, "bot": 0.35, "p": 3.0, "keel": 0.05, "keelAt": 0.5},
    {"t": 1.0, "rx": 0.4, "top": 0.32, "bot": 0.3, "p": 2.8},
], rough(12, 22, 0.075, then=spines([(0.3, 0.0), (0.3, math.pi), (0.62, 0.0), (0.62, math.pi)], 0.3, 0.07))))
piece("Hand", "hand", "limb", limb(HAND_LEN, [
    {"t": 0.0, "rx": 0.38, "top": 0.3, "bot": 0.3, "p": 2.6},
    {"t": 0.2, "rx": 0.6, "top": 0.4, "bot": 0.4, "p": 3.0, "keel": 0.07, "keelAt": 0.45},
    {"t": 0.6, "rx": 0.66, "top": 0.43, "bot": 0.42, "p": 3.0, "keel": 0.07, "keelAt": 0.45},
    {"t": 0.9, "rx": 0.52, "top": 0.34, "bot": 0.33, "p": 2.8},
    {"t": 1.0, "rx": 0.42, "top": 0.26, "bot": 0.26, "p": 2.6},
], rough(26, 23, 0.08, lo=-math.pi + 0.3, hi=math.pi - 0.3), n=28, samples=16))


def finger(direction):
    # A pincer finger, curving toward `direction` (-1 = -x, +1 = +x), with a
    # row of teeth on that side.
    keys = [
        {"t": 0.0, "rx": 0.26, "top": 0.22, "bot": 0.21, "cx": 0},
        {"t": 0.4, "rx": 0.2, "top": 0.17, "bot": 0.16, "cx": direction * 0.05},
        {"t": 0.75, "rx": 0.12, "top": 0.1, "bot": 0.1, "cx": direction * 0.14},
        {"t": 1.0, "rx": 0.015, "top": 0.015, "bot": 0.015, "cx": direction * 0.32},
    ]

    def teeth(bm, keys_, z0, z1):
        th = 0.0 if direction > 0 else math.pi
        t = 0.1
        while t < 0.86:
            at, _ = surface(keys_, z0, z1, t, th)
            spike(bm, at, (direction, 0, -0.45), 0.12 * (1 - 0.5 * t), 0.04, segs=5)
            t += 0.075

    return limb(FINGER_LEN, keys, teeth, n=16, samples=18)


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
    for name in ("Prosoma", "Eyes", "Chelicerae", "Mesosoma", "BackSpikes", "Belly"):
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
        # Body pieces: the box centre in the body's frame. The rest: the box
        # centre from the middle of the joint axis (spines on one side push it off).
        at = to_roblox(p["centre"])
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
	at     body pieces: the box centre in the body's frame; the rest: the box
	       centre from the middle of the joint axis (Roblox centres a MeshPart
	       on its box, and spines on one side push the box off the axis)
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
