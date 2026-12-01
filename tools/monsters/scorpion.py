"""
Scorpions: the meshes for Roblox, the Luau table that places them, and
preview renders.

History (user, 2026-12-01): "make it more realistic, lets build it in
blender" (v1-v3: an anatomical scorpion, then chitin textures and spines),
then "i dont actually mean more realistic, i want the shape of the actual
model to change to something more scorpion monster like, right now it kinda
looks like a singular flat body ... less / no texture", with a kaiju
scorpion picture as the shape guide. This is v4: a bulky monster.

  Body     a tall domed head shield and a humped back of seven thick
           overlapping plates, a deep belly, a raised crest of scutes down
           the middle (the accent colour)
  Mouth    big chelicerae with hooked fangs
  Tail     fat, bulging segments with a crest, a huge venom bulb, a long
           hooked barb
  Pincers  enormous: thick arms, a wide flat palm and two long sickle
           fingers that curve in to meet
  Legs     jointed: thick thigh with a knee bulge, then shin, tarsus and a
           pointed hooked tip
  Mother   rows of thorns down her back (BackSpikes)

No textures: solid colours that the game sets per piece and per kind.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/scorpion.py -- <out folder> [render] [export]

  render  renders the assembled scorpion (the game's idle pose) from three cameras
  export  writes <out folder>/Scorpion.glb (one mesh per piece, named) and
          src/ReplicatedStorage/Shared/Tables/ScorpionMesh.luau

The glb is uploaded once as a Model asset (owner account); its id goes in
Shared/Tables/MonsterArt.luau (scorpion) and ArtService loads it into
ReplicatedStorage.Art.scorpion. Change a shape = upload again.

Pieces are built in ROBLOX axes (x right, y up, -z ahead) as lofts: rings of
a rounded cross-section along the length, converted to Blender on the way
in. Pieces that span a joint run along z with the near joint at +chord/2 and
the far joint at -chord/2 (they may run past both); the back (dorsal) side
is +y. The game stretches them in proportion when a joint distance changes.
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
TAIL_BASE = (0, 3.15, 5.3)
TAIL = [2.5, 2.3, 2.15, 2.0, 1.85, 1.7, 1.4, 1.15]
SHOULDER = (1.75, 2.55, -4.3)
ARM = (2.5, 2.3)
HIPS = [(2.0, 2.2, -3.4), (2.25, 2.2, -2.2), (2.25, 2.2, -1.0), (2.1, 2.2, 0.2)]
FEET = [(5.4, 0, -5.8), (6.2, 0, -3.0), (6.2, 0, -0.2), (5.5, 0, 2.9)]
LEG = (2.7, 3.2)
HAND_LEN, FINGER_LEN, FINGER_SPREAD = 3.2, 3.3, 0.62
CROUCH = -0.6  # Look lowers the body this much (renders do the same)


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


DEFAULTS = {"cx": 0.0, "cy": 0.0, "rx": 0.3, "top": 0.3, "bot": 0.3, "p": 2.0, "keel": 0.0, "keelAt": 0.35, "keelW": 0.1, "crest": 0.0}


def loft(bm, keys, z0, z1, samples=16, n=24):
    """A closed tube from z0 (t = 0) to z1 (t = 1) through the keys.
    Key fields: t, cx, cy (centre), rx (half width), top / bot (half heights
    above and below), p (2 = ellipse, higher = squarer), keel (ridges on the
    back at x = +-keelAt * rx), crest (a ridge down the middle of the back)."""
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
            if sn > 0:
                w = max(f["keelW"] * f["rx"], 1e-3)
                if f["keel"] > 0:
                    for side in (-1, 1):
                        d = (x - side * f["keelAt"] * f["rx"]) / w
                        y += f["keel"] * math.exp(-d * d)
                if f["crest"] > 0:
                    d = x / max(0.12 * f["rx"], 1e-3)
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
    return Vector((f["cx"] + x, f["cy"] + y, z)), Vector((c, sn, 0)).normalized()


def horn(bm, base, direction, length, radius, bend=(0, 0, 0), samples=8, n=8):
    """A tapering horn from `base` along `direction`, curving by `bend` (a
    vector added in proportion to t squared). Roblox axes."""
    d = Vector(direction).normalized()
    b = Vector(bend)
    rings = []
    ref = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
    u = d.cross(ref).normalized()
    w = d.cross(u).normalized()
    for s in range(samples + 1):
        t = s / samples
        centre = Vector(base) - d * radius * 0.5 + d * length * t + b * t * t
        r = radius * (1 - t) ** 0.9 + 0.004
        ring = []
        for k in range(n):
            a = 2 * math.pi * k / n
            ring.append(bm.verts.new(to_blender(centre + (u * math.cos(a) + w * math.sin(a)) * r)))
        rings.append(ring)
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


def centred(name, build):
    """A piece built by `build(bm)`, then moved so its bounding box is centred
    on the origin (Roblox centres a MeshPart on its box). Returns the object
    and where the box centre was (Blender axes)."""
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

PLAIN = bpy.data.materials.new("Shell")  # no textures: the game colours each piece

# Render colours per role (the mother's); in the game the part colour does this.
ROLE = {
    "shell": (78, 52, 44), "plate": (66, 44, 38), "limb": (92, 62, 50), "belly": (120, 84, 64),
    "tip": (34, 24, 22), "bulb": (96, 60, 46), "accent": (214, 84, 34), "eye": (255, 40, 20),
}

pieces = {}  # name -> {obj, kind, centre (Blender, before centring), chord}


def piece(name, kind, role, build, chord=None):
    obj, centre = centred(name, build)
    obj.data.materials.append(PLAIN)
    obj.color = (*(c / 255 for c in ROLE[role]), 1)
    pieces[name] = {"obj": obj, "kind": kind, "centre": centre, "chord": chord}
    return obj


# ---------------------------------------------------------------- body
PROSOMA_KEYS = [
    {"t": 0.0, "cy": 2.4, "rx": 1.2, "top": 0.35, "bot": 0.4, "p": 2.6},
    {"t": 0.12, "cy": 2.5, "rx": 1.6, "top": 0.72, "bot": 0.62, "p": 3.0, "keel": 0.1, "keelAt": 0.42, "keelW": 0.09},
    {"t": 0.42, "cy": 2.7, "rx": 1.98, "top": 1.2, "bot": 0.8, "p": 3.0, "keel": 0.14, "keelAt": 0.42, "keelW": 0.08},
    {"t": 0.76, "cy": 2.78, "rx": 2.2, "top": 1.38, "bot": 0.85, "p": 3.0, "keel": 0.12, "keelAt": 0.45, "keelW": 0.08},
    {"t": 1.0, "cy": 2.78, "rx": 2.12, "top": 1.15, "bot": 0.8, "p": 2.8},
]
PROSOMA_Z = (-5.0, 0.25)
TERGITE_WIDTHS = [2.25, 2.45, 2.55, 2.5, 2.35, 2.05, 1.6]
TERGITE_TOPS = [1.4, 1.55, 1.62, 1.55, 1.38, 1.15, 0.9]
TERGITE_ARCH = [0.12, 0.22, 0.28, 0.24, 0.14, 0.04, -0.02]


def tergite(i):
    rx, top = TERGITE_WIDTHS[i], TERGITE_TOPS[i]
    zf = 0.1 + i * 0.78
    zb = zf + 1.0 + (0.25 if i == 6 else 0)
    cy = 2.65 + TERGITE_ARCH[i]
    last = i == 6
    keys = [
        {"t": 0.0, "cy": cy - 0.12, "rx": rx * 0.93, "top": top * 0.8, "bot": 0.8, "p": 2.8},
        {"t": 0.18, "cy": cy - 0.03, "rx": rx * 0.98, "top": top * 0.95, "bot": 0.84, "p": 3.0, "keel": 0.08, "keelAt": 0.5},
        {"t": 0.7, "cy": cy, "rx": rx * (0.9 if last else 1.0), "top": top, "bot": 0.86, "p": 3.0, "keel": 0.1, "keelAt": 0.5},
        {"t": 0.9, "cy": cy + 0.05, "rx": rx * (0.72 if last else 1.03), "top": top * 1.05, "bot": 0.84, "p": 3.0, "keel": 0.08, "keelAt": 0.5},
        {"t": 1.0, "cy": cy + 0.02, "rx": rx * (0.6 if last else 0.99), "top": top * 0.88, "bot": 0.78, "p": 2.8},
    ]
    return keys, zf, zb


def prosoma(bm):
    loft(bm, PROSOMA_KEYS, *PROSOMA_Z, samples=24, n=32)
    # The eye mound, and brow ridges over the side eyes.
    loft(bm, [
        {"t": 0.0, "cy": 3.72, "rx": 0.05, "top": 0.03, "bot": 0.05},
        {"t": 0.3, "cy": 3.72, "rx": 0.42, "top": 0.26, "bot": 0.12},
        {"t": 0.7, "cy": 3.72, "rx": 0.44, "top": 0.26, "bot": 0.12},
        {"t": 1.0, "cy": 3.72, "rx": 0.05, "top": 0.03, "bot": 0.05},
    ], -3.9, -2.7, samples=8, n=16)
    for side in (-1, 1):
        loft(bm, [
            {"t": 0.0, "cx": side * 0.95, "cy": 2.95, "rx": 0.05, "top": 0.04, "bot": 0.04},
            {"t": 0.5, "cx": side * 1.05, "cy": 3.05, "rx": 0.16, "top": 0.14, "bot": 0.08},
            {"t": 1.0, "cx": side * 1.15, "cy": 2.95, "rx": 0.05, "top": 0.04, "bot": 0.04},
        ], -4.75, -3.7, samples=6, n=10)


def eyes(bm):
    for side in (-1, 1):
        ball(bm, (side * 0.2, 4.0, -3.3), 0.15)
        for dx, dy, dz in ((1.02, 3.0, -4.55), (1.14, 2.95, -4.35), (0.92, 3.04, -4.72)):
            ball(bm, (side * dx, dy, dz), 0.1, segs=8)


def chelicerae(bm):
    # Two thick jaws, each with a hooked fang curving down and in.
    for side in (-1, 1):
        keys = [
            {"t": 0.0, "cx": side * 0.48, "cy": 2.15, "rx": 0.4, "top": 0.36, "bot": 0.34, "p": 2.6},
            {"t": 0.5, "cx": side * 0.5, "cy": 2.1, "rx": 0.38, "top": 0.33, "bot": 0.32, "p": 2.6},
            {"t": 0.85, "cx": side * 0.46, "cy": 2.04, "rx": 0.28, "top": 0.24, "bot": 0.24},
            {"t": 1.0, "cx": side * 0.42, "cy": 2.0, "rx": 0.16, "top": 0.14, "bot": 0.14},
        ]
        loft(bm, keys, -4.8, -6.2, samples=10, n=16)
        horn(bm, (side * 0.42, 1.98, -6.1), (-side * 0.25, -0.5, -1), 0.75, 0.13, bend=(-side * 0.12, -0.35, 0.2))


def mesosoma(bm):
    for i in range(7):
        keys, zf, zb = tergite(i)
        loft(bm, keys, zf, zb, samples=10, n=32)


def crest(bm):
    # A raised scute down the middle of every plate and of the head shield:
    # the accent colour.
    for i in range(7):
        keys, zf, zb = tergite(i)
        a, _ = surface(keys, zf, zb, 0.05, math.pi / 2)
        m, _ = surface(keys, zf, zb, 0.6, math.pi / 2)
        b, _ = surface(keys, zf, zb, 0.98, math.pi / 2)
        w = 0.24 - 0.015 * i
        loft(bm, [
            {"t": 0.0, "cy": a.y - 0.1, "rx": w * 0.7, "top": 0.14, "bot": 0.1},
            {"t": 0.6, "cy": m.y - 0.02, "rx": w, "top": 0.26, "bot": 0.1},
            {"t": 1.0, "cy": b.y - 0.02, "rx": w * 0.8, "top": 0.2, "bot": 0.1},
        ], zf - 0.05, zb + 0.05, samples=8, n=14)
    z0, z1 = -2.5, 0.25
    keys = []
    for k in range(6):
        t = k / 5
        z = z0 + (z1 - z0) * t
        top_at, _ = surface(PROSOMA_KEYS, *PROSOMA_Z, (z - PROSOMA_Z[0]) / (PROSOMA_Z[1] - PROSOMA_Z[0]), math.pi / 2)
        keys.append({"t": t, "cy": top_at.y - 0.05, "rx": 0.1 + 0.14 * min(t * 3, 1), "top": 0.08 + 0.16 * min(t * 3, 1), "bot": 0.1})
    loft(bm, keys, z0, z1, samples=12, n=14)


def back_spikes(bm):
    # The mother's armour: a row of curved thorns down each side of her back.
    for i in range(6):
        keys, zf, zb = tergite(i)
        for side in (-1, 1):
            at, _ = surface(keys, zf, zb, 0.72, math.pi / 2 - side * 0.75)
            horn(bm, at, (side * 0.35, 1, 0.35), 0.8 - 0.06 * i, 0.16, bend=(0, -0.05, 0.35))
    for side in (-1, 1):
        at, _ = surface(PROSOMA_KEYS, *PROSOMA_Z, 0.82, math.pi / 2 - side * 0.6)
        horn(bm, at, (side * 0.5, 1, 0.25), 0.7, 0.15, bend=(0, -0.05, 0.3))


def belly(bm):
    loft(bm, [
        {"t": 0.0, "cy": 2.15, "rx": 1.2, "top": 0.4, "bot": 0.35, "p": 2.4},
        {"t": 0.15, "cy": 2.05, "rx": 1.75, "top": 0.45, "bot": 0.55, "p": 2.6},
        {"t": 0.5, "cy": 2.05, "rx": 1.95, "top": 0.45, "bot": 0.6, "p": 2.6},
        {"t": 0.85, "cy": 2.15, "rx": 1.6, "top": 0.45, "bot": 0.5, "p": 2.6},
        {"t": 1.0, "cy": 2.3, "rx": 0.9, "top": 0.4, "bot": 0.35, "p": 2.4},
    ], -4.4, 5.6, samples=18, n=24)  # (bottom near 1.45: deep, close to the ground)


piece("Prosoma", "body", "shell", prosoma)
piece("Eyes", "body", "eye", eyes)
piece("Chelicerae", "body", "plate", chelicerae)
piece("Mesosoma", "body", "plate", mesosoma)
piece("Crest", "body", "accent", crest)
piece("BackSpikes", "body", "tip", back_spikes)
piece("Belly", "body", "belly", belly)


# ---------------------------------------------------------------- tail
TAIL_WIDTH = [1.95, 1.85, 1.75, 1.65, 1.55, 1.48]
TAIL_OVER = 0.4


def tail_segment(i):
    chord = TAIL[i]
    w = TAIL_WIDTH[i]
    half = chord / 2 + TAIL_OVER / 2

    def build(bm):
        loft(bm, [
            {"t": 0.0, "rx": 0.5 * w / 2, "top": 0.48 * w / 2, "bot": 0.46 * w / 2, "p": 2.4},
            {"t": 0.1, "rx": 0.92 * w / 2, "top": 0.9 * w / 2, "bot": 0.84 * w / 2, "p": 2.8, "keel": 0.06 * w, "keelAt": 0.6, "crest": 0.08 * w},
            {"t": 0.4, "rx": 1.08 * w / 2, "top": 1.04 * w / 2, "bot": 0.95 * w / 2, "p": 2.8, "keel": 0.12 * w, "keelAt": 0.6, "crest": 0.16 * w},
            {"t": 0.82, "rx": 1.0 * w / 2, "top": 0.96 * w / 2, "bot": 0.9 * w / 2, "p": 2.8, "keel": 0.1 * w, "keelAt": 0.6, "crest": 0.12 * w},
            {"t": 0.94, "rx": 0.8 * w / 2, "top": 0.76 * w / 2, "bot": 0.72 * w / 2, "p": 2.6},
            {"t": 1.0, "rx": 0.55 * w / 2, "top": 0.52 * w / 2, "bot": 0.5 * w / 2, "p": 2.4},
        ], half, -half, samples=14, n=28)
    return build


for i in range(6):
    piece(f"Tail{i + 1}", "tail", "plate" if i % 2 else "shell", tail_segment(i), chord=TAIL[i])


def vesicle(bm):
    # The venom bulb: huge, swollen underneath, running past both joints.
    chord = TAIL[6]
    half = chord / 2 + 0.5
    loft(bm, [
        {"t": 0.0, "rx": 0.45, "top": 0.42, "bot": 0.45},
        {"t": 0.2, "rx": 0.95, "top": 0.8, "bot": 1.0, "cy": -0.08, "keel": 0.06, "keelAt": 0.4},
        {"t": 0.5, "rx": 1.08, "top": 0.86, "bot": 1.18, "cy": -0.16, "keel": 0.08, "keelAt": 0.4},
        {"t": 0.8, "rx": 0.8, "top": 0.62, "bot": 0.9, "cy": -0.22},
        {"t": 1.0, "rx": 0.26, "top": 0.22, "bot": 0.26, "cy": -0.28},
    ], half, -half, samples=18, n=30)


def aculeus(bm):
    # The barb: long, hooked hard down (the underside, -y). It starts inside
    # the bulb (0.75 before its joint) and ends exactly at the stinger's tip.
    chord = TAIL[7]
    loft(bm, [
        {"t": 0.0, "rx": 0.3, "top": 0.3, "bot": 0.3},
        {"t": 0.35, "rx": 0.22, "top": 0.22, "bot": 0.22, "cy": -0.04},
        {"t": 0.7, "rx": 0.11, "top": 0.11, "bot": 0.11, "cy": -0.3},
        {"t": 1.0, "rx": 0.005, "top": 0.005, "bot": 0.005, "cy": -0.8},
    ], chord / 2 + 0.75, -chord / 2, samples=18, n=16)


piece("Vesicle", "tail", "bulb", vesicle, chord=TAIL[6])
piece("Aculeus", "tail", "tip", aculeus, chord=TAIL[7])


# ---------------------------------------------------------------- legs and arms
def limb(z0, z1, keys, extras=None, n=20, samples=16):
    def build(bm):
        loft(bm, keys, z0, z1, samples=samples, n=n)
        if extras:
            extras(bm)
    return build


THIGH_Z = (LEG[0] / 2 + 0.25, -LEG[0] / 2 - 0.15)
THIGH_KEYS = [
    {"t": 0.0, "rx": 0.56, "top": 0.54, "bot": 0.5, "p": 2.8},
    {"t": 0.12, "rx": 0.5, "top": 0.48, "bot": 0.45, "p": 2.8, "keel": 0.07, "keelAt": 0.5},
    {"t": 0.55, "rx": 0.42, "top": 0.4, "bot": 0.37, "p": 2.8, "keel": 0.07, "keelAt": 0.5},
    {"t": 0.86, "rx": 0.5, "top": 0.5, "bot": 0.44, "p": 2.8},
    {"t": 1.0, "rx": 0.36, "top": 0.35, "bot": 0.32, "p": 2.6},
]


def thigh_spines(bm):
    for t in (0.35, 0.65):
        at, out = surface(THIGH_KEYS, *THIGH_Z, t, math.pi / 2)
        horn(bm, at, out + Vector((0, 0, -0.8)), 0.4, 0.07)


piece("Thigh", "limb", "limb", limb(*THIGH_Z, THIGH_KEYS, thigh_spines), chord=LEG[0])

# Shin, tarsus and the hooked tip, in one piece: pinched rings at the joints.
SHIN_Z = (LEG[1] / 2 + 0.15, -LEG[1] / 2)
piece("Shin", "limb", "limb", limb(*SHIN_Z, [
    {"t": 0.0, "rx": 0.4, "top": 0.4, "bot": 0.37, "p": 2.6},
    {"t": 0.08, "rx": 0.42, "top": 0.41, "bot": 0.38, "p": 2.6, "keel": 0.05, "keelAt": 0.5},
    {"t": 0.48, "rx": 0.32, "top": 0.31, "bot": 0.29, "p": 2.6, "keel": 0.05, "keelAt": 0.5},
    {"t": 0.53, "rx": 0.22, "top": 0.21, "bot": 0.21},
    {"t": 0.58, "rx": 0.28, "top": 0.27, "bot": 0.26},
    {"t": 0.8, "rx": 0.2, "top": 0.19, "bot": 0.18, "cy": -0.02},
    {"t": 0.85, "rx": 0.13, "top": 0.13, "bot": 0.13, "cy": -0.04},
    {"t": 0.89, "rx": 0.17, "top": 0.16, "bot": 0.16, "cy": -0.06},
    {"t": 1.0, "rx": 0.008, "top": 0.008, "bot": 0.008, "cy": -0.3},
], samples=30), chord=LEG[1])

UPPER_Z = (ARM[0] / 2 + 0.3, -ARM[0] / 2 - 0.25)
piece("ArmUpper", "limb", "limb", limb(*UPPER_Z, [
    {"t": 0.0, "rx": 0.62, "top": 0.55, "bot": 0.52, "p": 3.0},
    {"t": 0.5, "rx": 0.55, "top": 0.5, "bot": 0.48, "p": 3.0, "keel": 0.08, "keelAt": 0.5},
    {"t": 1.0, "rx": 0.62, "top": 0.55, "bot": 0.52, "p": 3.0},
]), chord=ARM[0])
FORE_Z = (ARM[1] / 2 + 0.25, -ARM[1] / 2 - 0.3)
piece("ArmFore", "limb", "shell", limb(*FORE_Z, [
    {"t": 0.0, "rx": 0.6, "top": 0.52, "bot": 0.5, "p": 3.0},
    {"t": 0.45, "rx": 0.72, "top": 0.6, "bot": 0.56, "p": 3.0, "keel": 0.09, "keelAt": 0.5},
    {"t": 0.85, "rx": 0.92, "top": 0.72, "bot": 0.68, "p": 3.0, "keel": 0.1, "keelAt": 0.5},
    {"t": 1.0, "rx": 0.75, "top": 0.6, "bot": 0.58, "p": 2.8},
]), chord=ARM[1])

# The palm: wide, flat and heavy, keeled on top.
piece("Hand", "hand", "limb", limb(HAND_LEN / 2, -HAND_LEN / 2, [
    {"t": 0.0, "rx": 0.62, "top": 0.55, "bot": 0.55, "p": 2.6},
    {"t": 0.2, "rx": 1.2, "top": 0.88, "bot": 0.82, "p": 2.6, "keel": 0.12, "keelAt": 0.5, "crest": 0.08},
    {"t": 0.52, "rx": 1.4, "top": 0.98, "bot": 0.9, "p": 2.6, "keel": 0.14, "keelAt": 0.5, "crest": 0.1},
    {"t": 0.85, "rx": 1.15, "top": 0.78, "bot": 0.72, "p": 2.6, "keel": 0.08, "keelAt": 0.5},
    {"t": 1.0, "rx": 0.95, "top": 0.6, "bot": 0.56, "p": 2.4},
], n=32, samples=18))


def finger(direction):
    # A sickle finger, sweeping toward `direction` (-1 = -x, +1 = +x) so the
    # pair curve in to meet, with blunt teeth along that side.
    keys = [
        {"t": 0.0, "rx": 0.58, "top": 0.44, "bot": 0.42, "cx": 0, "p": 2.6},
        {"t": 0.3, "rx": 0.46, "top": 0.36, "bot": 0.34, "cx": direction * 0.12, "p": 2.6},
        {"t": 0.6, "rx": 0.32, "top": 0.25, "bot": 0.24, "cx": direction * 0.42},
        {"t": 0.85, "rx": 0.16, "top": 0.13, "bot": 0.13, "cx": direction * 0.88},
        {"t": 1.0, "rx": 0.012, "top": 0.012, "bot": 0.012, "cx": direction * 1.3},
    ]

    def teeth(bm):
        th = 0.0 if direction > 0 else math.pi
        for t in (0.15, 0.3, 0.45, 0.6):
            at, _ = surface(keys, FINGER_LEN / 2, -FINGER_LEN / 2, t, th)
            horn(bm, at, (direction, 0, -0.3), 0.28 * (1 - 0.6 * t), 0.1, samples=3, n=6)

    return limb(FINGER_LEN / 2, -FINGER_LEN / 2, keys, teeth, n=20, samples=20)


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


def place(obj, mid, forward, up, centre_off=Vector((0, 0, 0))):
    """Put a piece (Roblox frame: -z along `forward`, +y toward `up`) with its
    joint axis at `mid`, its box `centre_off` (Roblox local) from there."""
    f = forward.normalized()
    u = (up - f * up.dot(f)).normalized()
    r = u.cross(-f)
    rb, ub, bb = (to_blender(r), to_blender(u), to_blender(-f))
    m = Matrix((
        (-rb.x, bb.x, ub.x),
        (-rb.y, bb.y, ub.y),
        (-rb.z, bb.z, ub.z),
    ))
    world_off = r * centre_off.x + u * centre_off.y + (-f) * centre_off.z
    obj.matrix_world = Matrix.Translation(to_blender(mid + world_off)) @ m.to_4x4()


def copy(name):
    o = pieces[name]["obj"].copy()
    bpy.context.scene.collection.objects.link(o)
    return o


def mirror(p):
    return v((-p.x, p.y, p.z))


def local_centre(name):
    return v(to_roblox(pieces[name]["centre"]))


def pose_idle():
    lift = v((0, CROUCH, 0))
    for name in ("Prosoma", "Eyes", "Chelicerae", "Mesosoma", "Crest", "BackSpikes", "Belly"):
        o = pieces[name]["obj"]
        o.location = to_blender(local_centre(name) + lift)
    pts, b0, c = solve_tail(-0.3, 7.4 - CROUCH)
    names = [f"Tail{i + 1}" for i in range(6)] + ["Vesicle", "Aculeus"]
    for i in range(8):
        a, b = pts[i] + lift, pts[i + 1] + lift
        ang = b0 + i * c
        dorsal = v((0, math.cos(ang), -math.sin(ang)))
        place(pieces[names[i]]["obj"], (a + b) / 2, b - a, dorsal, local_centre(names[i]))
    for hip, foot in zip(HIPS, FEET):
        for side in (1, -1):
            h = (v(hip) if side == 1 else mirror(v(hip))) + lift
            f = v(foot) if side == 1 else mirror(v(foot))
            pole = v((side, 2.2, 0))
            knee, end = ik2(h, f, LEG[0], LEG[1], pole)
            place(copy("Thigh"), (h + knee) / 2, knee - h, pole, local_centre("Thigh"))
            place(copy("Shin"), (knee + end) / 2, end - knee, pole, local_centre("Shin"))
    for side in (1, -1):
        sh_ = (v(SHOULDER) if side == 1 else mirror(v(SHOULDER))) + lift
        wrist_t = v((3.8 * side, 2.8, -6.4))
        aim = v((1.6 * side, 2.7, -9.0))
        elbow, wrist = ik2(sh_, wrist_t, ARM[0], ARM[1], v((side, 0.9, 0.5)))
        up = v((0, 1, 0))
        place(copy("ArmUpper"), (sh_ + elbow) / 2, elbow - sh_, up, local_centre("ArmUpper"))
        place(copy("ArmFore"), (elbow + wrist) / 2, wrist - elbow, up, local_centre("ArmFore"))
        d = (aim - wrist).normalized()
        place(copy("Hand"), wrist + d * (HAND_LEN / 2 - 0.2), d, up, local_centre("Hand"))
        tip = wrist + d * (HAND_LEN - 0.35)
        right = up.cross(-d).normalized()
        for off, name, open_ in ((FINGER_SPREAD, "FingerToMinusX" if side == 1 else "FingerToPlusX", -0.1),
                                 (-FINGER_SPREAD, "FingerToPlusX" if side == 1 else "FingerToMinusX", 0.35)):
            fd = (d * math.cos(open_) - right * side * math.sin(open_) * (1 if off < 0 else -1)).normalized()
            place(copy(name), tip + right * (side * off) + fd * (FINGER_LEN / 2 - 0.15), fd, up, local_centre(name))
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
    cams = {
        "front34": camera("Front34", to_blender((20, 12, -22)), to_blender((0, 3.2, -1)), 40),
        "side": camera("Side", to_blender((30, 5, 0)), to_blender((0, 4, -1)), 40),
        "front": camera("Front", to_blender((0, 6, -24)), to_blender((0, 3.5, -3)), 40),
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
        o.matrix_world = Matrix.Translation(pieces[name]["centre"]) if pieces[name]["kind"] == "body" else Matrix()
        o.select_set(True)
    glb = os.path.join(OUT, "Scorpion.glb")
    bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_yup=True, export_apply=True)
    tris = sum(sum(len(p.vertices) - 2 for p in pieces[n]["obj"].data.polygons) for n in names)
    print(f"exported {len(names)} pieces ({tris} triangles) to {glb}")

    rows = []
    for name in names:
        p = pieces[name]
        chord = f", chord = {num(p['chord'])}" if p["chord"] else ""
        rows.append(f'\t\t{name} = {{ kind = "{p["kind"]}", size = {vec(size_of(p["obj"]))}, at = {vec(to_roblox(p["centre"]))}{chord} }},')
    text = f'''--!strict
--[[
	ScorpionMesh: every piece of the Blender scorpion, at scale 1 (Roblox axes,
	studs). GENERATED by tools/monsters/scorpion.py (export); don't edit by
	hand, change the script and export again.

	The meshes are the Model asset MonsterArt.scorpion, one MeshPart per
	piece, named as here (ReplicatedStorage.Art.scorpion once ArtService has
	loaded it).

	kind   body    rides the body: `at` is its centre in the body's frame
	       tail    a tail segment, spanning two tail joints
	       limb    a leg or arm piece, spanning two joints
	       hand    a pincer's palm, on the wrist
	       finger  a pincer finger (FingerToMinusX sweeps toward -x, ToPlusX toward +x)
	size   its size at scale 1
	at     body pieces: the box centre in the body's frame; the rest: the box
	       centre from the middle of its joint axis (Roblox centres a MeshPart
	       on its box, and a piece can run further past one joint than the other)
	chord  pieces spanning joints: the joint distance they were made for; the
	       game stretches them in proportion when it differs
	Long pieces run along z: near joint +z, far joint -z, back (dorsal) side +y.
]]

export type Piece = {{ kind: string, size: Vector3, at: Vector3, chord: number? }}

local ScorpionMesh: {{ pieces: {{ [string]: Piece }}, handLength: number, fingerLength: number, fingerSpread: number }} = {{
	handLength = {num(HAND_LEN)},
	fingerLength = {num(FINGER_LEN)},
	fingerSpread = {num(FINGER_SPREAD)},
	pieces = {{
{chr(10).join(rows)}
	}},
}}

return ScorpionMesh
'''
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(text)
    print(f"wrote {TABLE}")
