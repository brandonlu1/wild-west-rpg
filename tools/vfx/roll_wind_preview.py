"""
Roll wind preview: renders the roll's wind as frames, the way the game plays
it (WindController.RollWind, Tables.SwingWind.ROLL), so a look can be judged
on a page instead of in a Studio playtest (user, 2026-12-06).

Two looks, from two cameras:
  ribbons  the first version: thin ribbons wrapped round the tumble axis
  bands    the 3D version after Genshin's Anemo skills: wide pale bands with a
           white edge, on axes tilted 30 to 55 degrees off the tumble axis,
           so from behind they read as rings round the body, not lines
  behind   the game's usual camera, behind and above the player
  side     side on

The body is a blocky stand-in (torso, head, legs) that tumbles forward once
round its hips from 0.09 s to 0.52 s and slides forward with the roll's push
(30 studs a second, falling away over 0.6 s), as Movement.Roll and the
Shoulder Roll clip do.

Run headless (from the repo root), after swing_wind.py has written the glb:
  blender.exe --background --factory-startup --python tools/vfx/roll_wind_preview.py -- tools/vfx/out/swing_wind.glb tools/vfx/out/roll_anim
Writes <out>/<look>_<camera>_<frame>.png at 30 frames a second.
"""

import math
import os
import random
import sys

import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "monsters"))
import loftkit as lk  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:]
GLB, OUT = os.path.abspath(ARGS[0]), os.path.abspath(ARGS[1])
os.makedirs(OUT, exist_ok=True)

FPS = 30
SECONDS = 1.0
SPEED, PUSH = 30.0, 0.6  # Config.Roll.speed, .duration
TUMBLE = (0.09, 0.52)  # the Shoulder Roll's turn, seconds
AIR_AT = 0.06  # Tables.SwingWind.ROLL.at
RIDE = 0.45  # seconds the wind rides with the body (Tables.SwingWind.ROLL.bands.ride)
CUT = 0.4  # Tables.SwingWind.CUT
HIP = 2.2  # studs: the root's height standing
TUCK = 1.3  # studs: the root's height tucked
C4 = Matrix(((-1, 0, 0, 0), (0, 0, 1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))  # Roblox <-> Blender axes

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=GLB)
MESH = {o.name.split(".")[0]: o for o in scene.objects if o.type == "MESH"}
for o in MESH.values():
    o.hide_render = True


def material(name, colour, alpha):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*[(c / 255) ** 2.2 for c in colour], 1)
    bsdf.inputs["Roughness"].default_value = 0.8
    bsdf.inputs["Alpha"].default_value = alpha
    for attr, value in (("surface_render_method", "BLENDED"), ("blend_method", "BLEND")):
        try:
            setattr(m, attr, value)
        except (AttributeError, TypeError):
            pass
    return m, bsdf


def clone(name, mat):
    src = MESH[name]
    c = src.copy()
    c.data = src.data.copy()
    c.data.materials.clear()
    c.data.materials.append(mat)
    c.hide_render = False
    scene.collection.objects.link(c)
    return c


def place(obj, m, k):
    """A Roblox frame m and scale k (number or Vector3) onto a Blender object."""
    kk = k if isinstance(k, Vector) else Vector((k, k, k))
    obj.matrix_world = C4 @ m @ Matrix.Diagonal((kk.x, kk.y, kk.z, 1.0)) @ C4


def block(name, size, colour):
    bpy.ops.mesh.primitive_cube_add(size=1)
    o = bpy.context.active_object
    o.name = name
    o.data.materials.append(material(name + "M", colour, 1.0)[0])
    o["size"] = size
    return o


# --- the world
try:
    scene.render.engine = "BLENDER_EEVEE"
except TypeError:
    scene.render.engine = "BLENDER_EEVEE_NEXT"
scene.render.resolution_x, scene.render.resolution_y = 640, 400
scene.view_settings.view_transform = "Standard"
world = bpy.data.worlds.new("Sky")
world.use_nodes = True
bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
bg.inputs["Color"].default_value = (0.42, 0.55, 0.72, 1)
scene.world = world
sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
sun.data.energy = 3.5
sun.rotation_euler = (math.radians(50), 0, math.radians(35))
scene.collection.objects.link(sun)
ground = block("Ground", (200, 0.2, 200), (214, 186, 140))
ground.matrix_world = C4 @ Matrix.Translation((0, -0.1, -10)) @ Matrix.Diagonal((200, 0.2, 200, 1)) @ C4

# The stand-in body, built round the hips (its origin), facing -Z.
BODY = [
    (block("Torso", (2, 2, 1), (52, 60, 78)), Vector((0, 1.1, 0))),
    (block("Head", (1.1, 1.1, 1.1), (200, 160, 120)), Vector((0, 2.7, 0))),
    (block("Legs", (1.8, 1.6, 0.9), (40, 44, 58)), Vector((0, -0.7, -0.3))),
]

PALE, WHITE = (190, 222, 255), (255, 255, 255)
UP = Vector((0, 1, 0))
DIR = Vector((0, 0, -1))  # the roll's way (Roblox -Z)
LEFT = UP.cross(DIR).normalized()  # a forward tumble turns positively about the body's left


def body_at(t):
    """The hips' place and the body's turn at time t."""
    a = min(t, PUSH)
    dist = SPEED * (a - a * a / (2 * PUSH))
    turn = min(max((t - TUMBLE[0]) / (TUMBLE[1] - TUMBLE[0]), 0), 1)
    height = HIP - (HIP - TUCK) * math.sin(math.pi * turn)
    hips = Vector((0, height, 0)) + DIR * dist
    return hips, turn * 2 * math.pi


def frame_about(axis):
    """A Roblox frame whose +Y is `axis` (unit)."""
    helper = UP if abs(axis.dot(UP)) < 0.9 else DIR
    z = axis.cross(helper).normalized()
    x = axis.cross(z)
    m = Matrix.Identity(4)
    for i in range(3):
        m[i][0], m[i][1], m[i][2] = x[i], axis[i], z[i]
    return m


# The bands: (mesh, tilt off the tumble axis towards the roll's way in
# degrees, radius range in studs). The first is the tight bright ring round
# the body (Kazuha's), the rest the wide bands crossing in front and behind.
BANDS = (
    ("Band3", 15, (1.4, 1.6)),
    ("Band1", 40, (2.6, 3.0)),
    ("Band2", -35, (2.4, 2.8)),
    ("Band1", -60, (3.0, 3.4)),
    ("Band3", 55, (2.8, 3.2)),
)
SHEET_BLUE = (150, 205, 255)
SHEET_ALPHA = 0.6


def make_look(look):
    """The pieces of one look: dicts with object, material bsdf, base alpha
    and their motion (axis frame, offset along it, radius, start, life, sweep)."""
    rng = random.Random(11)
    pieces = []
    if look == "ribbons":
        for i, name in enumerate(("Ribbon1", "Ribbon2", "Ribbon3")):
            m, bsdf = material(f"rib{i}", PALE if i % 2 else WHITE, 0.9)
            pieces.append(dict(obj=clone(name, m), bsdf=bsdf, alpha=0.9, axis=LEFT,
                               spin=rng.uniform(0, 6.28), along=rng.uniform(-0.7, 0.7), r=rng.uniform(1.5, 2.1),
                               start=AIR_AT + 0.04 * i, life=rng.uniform(0.4, 0.55), sweep=math.radians(220), snap=0.75))
    else:
        for i, (name, tilt, radius) in enumerate(BANDS):
            axis = (LEFT * math.cos(math.radians(tilt)) + DIR * math.sin(math.radians(tilt))).normalized()
            spin, along = rng.uniform(0, 6.28), rng.uniform(-0.3, 0.3)
            r, life = rng.uniform(*radius), rng.uniform(0.6, 0.75)
            sheet_m, sheet_b = material(f"band{i}", SHEET_BLUE, SHEET_ALPHA)
            edge_m, edge_b = material(f"edge{i}", WHITE, 1.0)
            for obj, bsdf, alpha in ((clone(name, sheet_m), sheet_b, SHEET_ALPHA), (clone(name + "Edge", edge_m), edge_b, 1.0)):
                pieces.append(dict(obj=obj, bsdf=bsdf, alpha=alpha, axis=axis, spin=spin, along=along, r=r,
                                   start=AIR_AT + 0.03 * i, life=life, sweep=math.radians(300), snap=0.75))
    wake_m, wake_b = material("wake" + look, WHITE, 0.9)
    pieces.append(dict(obj=clone("Wake", wake_m), bsdf=wake_b, alpha=0.9, wake=True, start=AIR_AT, life=0.45))
    return pieces


def pose(pieces, t, ride_end):
    hips, turn = body_at(t)
    for part, offset in BODY:
        m = Matrix.Translation(hips) @ Matrix.Rotation(turn, 4, LEFT) @ Matrix.Translation(offset)
        s = part["size"]
        part.matrix_world = C4 @ m @ Matrix.Diagonal((s[0], s[1], s[2], 1.0)) @ C4
    for p in pieces:
        live = t - p["start"]
        f = live / p["life"]
        if live < 0 or f >= 1:
            p["obj"].hide_render = True
            continue
        p["obj"].hide_render = False
        eased = 1 - (1 - f) ** 3
        cut = (f - CUT) / (1 - CUT) if f > CUT else 0
        p["bsdf"].inputs["Alpha"].default_value = p["alpha"] * (1 - cut)
        if p.get("wake"):
            k = Vector((2, 1, 1.5)).lerp(Vector((2.6, 1, 6)), eased)
            place(p["obj"], Matrix.Translation((0, 0.05, 0)), k)
            continue
        centre, _ = body_at(min(t, p["start"] + ride_end))  # rides with the body, then is left behind
        m = Matrix.Translation(centre + p["axis"] * p["along"]) @ frame_about(p["axis"]) @ Matrix.Rotation(p["spin"] + p["sweep"] * eased, 4, "Y")
        place(p["obj"], m, p["r"] * (p["snap"] + (1 - p["snap"]) * eased))


# Cameras follow the body, like the game's: offsets from the hips (on the
# ground plane), and where they look, from the hips.
CAMERAS = {
    "behind": (Vector((2.5, 5.0, 10.5)), Vector((0, -0.5, -3))),
    "side": (Vector((12, 1.5, -1)), Vector((0, -0.5, -1))),
}


def aim(cam, at_from, at_to):
    cam.location = lk.to_blender(at_from)
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = (lk.to_blender(at_to) - lk.to_blender(at_from)).to_track_quat("-Z", "Y")


for look in ("ribbons", "bands"):
    pieces = make_look(look)
    for cam_name, (offset, look_at) in CAMERAS.items():
        cam = lk.camera("Cam" + cam_name, (0, 5, 10), (0, 1, 0), lens=30)
        scene.camera = cam
        for f in range(int(SECONDS * FPS)):
            hips, _ = body_at(f / FPS)
            flat = Vector((hips.x, HIP, hips.z))
            aim(cam, flat + offset, flat + look_at)
            pose(pieces, f / FPS, RIDE)
            scene.render.filepath = os.path.join(OUT, f"{look}_{cam_name}_{f:03d}.png")
            bpy.ops.render.render(write_still=True)
    for p in pieces:
        p["obj"].hide_render = True
print("done", OUT)
