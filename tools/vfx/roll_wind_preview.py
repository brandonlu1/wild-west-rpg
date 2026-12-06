"""
Roll wind preview: renders a roll's wind as frames, the way the game plays it
(WindController.RollWind, Tables.SwingWind.ROLL), so a look can be judged on a
page instead of in a Studio playtest (user, 2026-12-06).

Styles (STYLES below; user, 2026-12-06: "show me ... different styles too"):
  anemo    soft textured bands after Genshin's Anemo: bright edge, fading body
  cel      hard two-tone anime cel bands, the tail torn into strands
  curl     toon curls: white lines ending in spirals
  lines    speed lines only, many and tight
  dust     desert dust: lumpy sand-coloured cloud, slower, left behind sooner
  trails   Roblox Trails: points orbiting the body on tilted axes leave
           ribbons along the roll's path (no mesh, the engine draws them)

Every band style wraps a drawn texture (tools/vfx/wind_band_texture.py) round
the UV'd Band meshes of swing_wind.py, on axes tilted off the tumble axis so
the wind reads in 3D from the camera behind the player. Each band snaps in at
`snap` of its size, grows eased while it turns `sweep` degrees, rides with
the body for `ride` seconds and is then left behind, and fades over the last
60% of its life (Tables.SwingWind.CUT).

Cameras: behind (the game's, behind and above the player) and side.
The body is a blocky stand-in that tumbles forward once round its hips from
0.09 s to 0.52 s and slides with the roll's push (30 studs a second, falling
away over 0.6 s), as Movement.Roll and the Shoulder Roll clip do.

Run headless from the repo root, after swing_wind.py and
wind_band_texture.py have run:
  blender.exe --background --factory-startup --python tools/vfx/roll_wind_preview.py -- tools/vfx/out/swing_wind.glb tools/vfx/out/roll_anim [style ...]
Writes <out>/<style>_<camera>_<frame>.png at 30 frames a second.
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
TEXTURES = os.path.join(HERE, "out", "windband")
os.makedirs(OUT, exist_ok=True)

FPS = 30
SECONDS = 1.0
SPEED, PUSH = 30.0, 0.6  # Config.Roll.speed, .duration
TUMBLE = (0.09, 0.52)  # the Shoulder Roll's turn, seconds
AIR_AT = 0.06  # Tables.SwingWind.ROLL.at
STAGGER = 0.03  # seconds between bands (Tables.SwingWind.ROLL.bands.every)
SNAP = 0.75  # share of its size a band appears at
CUT = 0.4  # Tables.SwingWind.CUT
HIP = 2.2  # studs: the root's height standing
TUCK = 1.3  # studs: the root's height tucked
TRAIL_SAMPLES = 240  # a trail's points a second (Roblox emits one a frame; denser reads smoother here)
C4 = Matrix(((-1, 0, 0, 0), (0, 0, 1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))  # Roblox <-> Blender axes

# Band styles: bands are (mesh, texture, tilt off the tumble axis towards the
# roll's way in degrees, radius range in studs); life range (s), sweep (deg),
# ride (s). The trails style: orbiters (orbit-axis tilt deg, radius studs,
# turns, phase deg, ribbon width studs), their lifetime (s) and when they emit.
STYLES = {
    "anemo": dict(bands=(
        ("Band3", "streak", 15, (1.9, 2.1)),
        ("Band1", "gust", 40, (3.4, 3.9)),
        ("Band2", "streak", -20, (3.0, 3.4)),
        ("Band1", "gust", -50, (3.6, 4.2)),
        ("Band3", "streak", 60, (3.2, 3.6)),
        ("Band1", "gust", 75, (3.8, 4.2)),
    ), life=(0.6, 0.75), sweep=300, ride=0.45),
    "cel": dict(bands=(
        ("Band2", "cel", 15, (2.0, 2.2)),
        ("Band1", "cel", 45, (3.4, 3.8)),
        ("Band1", "cel", -40, (3.6, 4.0)),
        ("Band2", "cel", 70, (3.2, 3.6)),
    ), life=(0.5, 0.6), sweep=320, ride=0.4),
    "curl": dict(bands=(
        ("Band1", "curl", 30, (2.8, 3.2)),
        ("Band2", "curl", -45, (3.2, 3.6)),
        ("Band1", "curl", 65, (3.6, 4.0)),
    ), life=(0.55, 0.7), sweep=280, ride=0.4),
    "lines": dict(bands=(
        ("Band3", "lines", 10, (1.8, 2.0)),
        ("Band1", "lines", 35, (2.6, 3.0)),
        ("Band2", "lines", -25, (2.4, 2.8)),
        ("Band1", "lines", -55, (3.0, 3.4)),
        ("Band3", "lines", 50, (2.2, 2.6)),
        ("Band2", "lines", 75, (3.2, 3.6)),
        ("Band1", "lines", -80, (3.4, 3.8)),
    ), life=(0.4, 0.5), sweep=340, ride=0.35),
    "dust": dict(bands=(
        ("Band1", "dust", 20, (2.6, 3.0)),
        ("Band2", "dust", -35, (3.0, 3.4)),
        ("Band1", "dust", 55, (3.4, 3.8)),
        ("Band2", "dust", -70, (3.2, 3.6)),
    ), life=(0.75, 0.9), sweep=200, ride=0.25),
    "trails": dict(trails=(
        (20, 2.2, 2.0, 0, 0.9),
        (-35, 2.6, 1.8, 120, 0.75),
        (60, 2.4, 2.2, 240, 0.7),
        (-70, 2.0, 2.0, 60, 0.6),
        (40, 3.0, 1.6, 180, 0.55),
        (-15, 1.8, 2.4, 300, 0.5),
    ), lifetime=0.3, emit=(AIR_AT, 0.55)),
}
CHOSEN = ARGS[2:] or list(STYLES)
for name in CHOSEN:
    assert name in STYLES, f"unknown style {name!r}; styles: {', '.join(STYLES)}"

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=GLB)
MESH = {o.name.split(".")[0]: o for o in scene.objects if o.type == "MESH"}
for o in MESH.values():
    o.hide_render = True


def blended(m):
    for attr, value in (("surface_render_method", "BLENDED"), ("blend_method", "BLEND")):
        try:
            setattr(m, attr, value)
        except (AttributeError, TypeError):
            pass


def material(name, colour, alpha):
    """A lit flat colour and a function that fades it (0..1)."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*[(c / 255) ** 2.2 for c in colour], 1)
    bsdf.inputs["Roughness"].default_value = 0.8
    bsdf.inputs["Alpha"].default_value = alpha
    blended(m)

    def set_fade(a):
        bsdf.inputs["Alpha"].default_value = alpha * a

    return m, set_fade


def textured(name, image_path):
    """A lit material showing a drawn texture with its alpha, and a function
    that fades it (0..1), as the game does with Transparency."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = 0.9
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(image_path, check_existing=True)
    fade = nt.nodes.new("ShaderNodeMath")
    fade.operation = "MULTIPLY"
    fade.inputs[1].default_value = 1.0
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tex.outputs["Alpha"], fade.inputs[0])
    nt.links.new(fade.outputs[0], bsdf.inputs["Alpha"])
    blended(m)

    def set_fade(a):
        fade.inputs[1].default_value = a

    return m, set_fade


def vertex_coloured(name):
    """A lit material taking colour and alpha from the mesh's "Col" attribute
    (a trail's colour and transparency over its age)."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = 0.9
    col = nt.nodes.new("ShaderNodeAttribute")
    col.attribute_name = "Col"
    nt.links.new(col.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(col.outputs["Alpha"], bsdf.inputs["Alpha"])
    blended(m)
    return m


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

WHITE = (255, 255, 255)
TRAIL_TAIL = (110, 180, 250)  # a trail's colour at the end of its life (white at its head)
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


def tilted(tilt):
    """The tumble axis leant `tilt` degrees towards the roll's way."""
    return (LEFT * math.cos(math.radians(tilt)) + DIR * math.sin(math.radians(tilt))).normalized()


def frame_about(axis):
    """A Roblox frame whose +Y is `axis` (unit)."""
    helper = UP if abs(axis.dot(UP)) < 0.9 else DIR
    z = axis.cross(helper).normalized()
    x = axis.cross(z)
    m = Matrix.Identity(4)
    for i in range(3):
        m[i][0], m[i][1], m[i][2] = x[i], axis[i], z[i]
    return m


def make_bands(style, spec, rng):
    pieces = []
    for i, (mesh, texture, tilt, radius) in enumerate(spec["bands"]):
        m, fade = textured(f"{style}{i}", os.path.join(TEXTURES, f"{texture}.png"))
        pieces.append(dict(kind="band", obj=clone(mesh, m), fade=fade, axis=tilted(tilt),
                           spin=rng.uniform(0, 2 * math.pi), along=rng.uniform(-0.3, 0.3), r=rng.uniform(*radius),
                           start=AIR_AT + STAGGER * i, life=rng.uniform(*spec["life"]),
                           sweep=math.radians(spec["sweep"]), ride=spec["ride"]))
    return pieces


def make_trails(style, spec):
    pieces = []
    mat = vertex_coloured(style + "Trail")
    for i, (tilt, radius, turns, phase, width) in enumerate(spec["trails"]):
        me = bpy.data.meshes.new(f"{style}Trail{i}")
        obj = bpy.data.objects.new(me.name, me)
        obj.data.materials.append(mat)
        scene.collection.objects.link(obj)
        axis = tilted(tilt)
        f = frame_about(axis)
        pieces.append(dict(kind="trail", obj=obj, axis=axis, e1=f.col[0].xyz, e2=f.col[2].xyz, r=radius,
                           turns=turns, phase=math.radians(phase), width=width,
                           lifetime=spec["lifetime"], emit=spec["emit"]))
    return pieces


def make_look(style):
    """The pieces of one style (dicts of object, fade and motion), plus the
    roll's wake of speed lines on the ground."""
    spec = STYLES[style]
    rng = random.Random(11)
    pieces = make_bands(style, spec, rng) if "bands" in spec else make_trails(style, spec)
    wake_m, wake_fade = material("wake" + style, WHITE, 0.9)
    pieces.append(dict(kind="wake", obj=clone("Wake", wake_m), fade=wake_fade, start=AIR_AT, life=0.45))
    return pieces


def orbiter_at(p, tau):
    """Where an orbiting trail point is at time tau: it rides the hips and
    turns about its tilted axis, fast first and slowing (ease out)."""
    t0, t1 = p["emit"]
    s = min(max((tau - t0) / (t1 - t0), 0), 1)
    a = p["phase"] + p["turns"] * 2 * math.pi * (1 - (1 - s) ** 2)
    hips, _ = body_at(tau)
    return hips + (p["e1"] * math.cos(a) + p["e2"] * math.sin(a)) * p["r"]


def draw_trail(p, t):
    """Rebuilds a trail's ribbon at time t, as a Roblox Trail would draw it:
    points emitted over the last `lifetime`, between two attachments set
    `width` apart along the orbit axis; it fades and thins with age."""
    me = p["obj"].data
    me.clear_geometry()
    t0, t1 = p["emit"]
    newest, oldest = min(t, t1), max(t0, t - p["lifetime"])
    if newest <= oldest:
        p["obj"].hide_render = True
        return
    p["obj"].hide_render = False
    n = max(2, int((newest - oldest) * TRAIL_SAMPLES))
    verts, cols = [], []
    for i in range(n):
        tau = newest - (newest - oldest) * i / (n - 1)
        age = min(1.0, (t - tau) / p["lifetime"])  # rounding can pass 1, and a fractional power of a negative is complex
        centre = orbiter_at(p, tau)
        half = p["axis"] * p["width"] * 0.5 * (1 - 0.6 * age)
        colour = [WHITE[c] + (TRAIL_TAIL[c] - WHITE[c]) * age for c in range(3)]
        alpha = 0.95 * (1 - age) ** 1.2
        for side in (1, -1):
            verts.append(lk.to_blender(centre + half * side))
            cols.append((*[(c / 255) ** 2.2 for c in colour], alpha))
    faces = [(2 * i, 2 * i + 2, 2 * i + 3, 2 * i + 1) for i in range(n - 1)]
    me.from_pydata(verts, [], faces)
    attr = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    attr.data.foreach_set("color", [x for c in cols for x in c])
    me.update()


def pose(pieces, t):
    hips, turn = body_at(t)
    for part, offset in BODY:
        m = Matrix.Translation(hips) @ Matrix.Rotation(turn, 4, LEFT) @ Matrix.Translation(offset)
        s = part["size"]
        part.matrix_world = C4 @ m @ Matrix.Diagonal((s[0], s[1], s[2], 1.0)) @ C4
    for p in pieces:
        if p["kind"] == "trail":
            draw_trail(p, t)
            continue
        live = t - p["start"]
        f = live / p["life"]
        if live < 0 or f >= 1:
            p["obj"].hide_render = True
            continue
        p["obj"].hide_render = False
        eased = 1 - (1 - f) ** 3
        cut = (f - CUT) / (1 - CUT) if f > CUT else 0
        p["fade"](1 - cut)
        if p["kind"] == "wake":
            k = Vector((2, 1, 1.5)).lerp(Vector((2.6, 1, 6)), eased)
            place(p["obj"], Matrix.Translation((0, 0.05, 0)), k)
            continue
        centre, _ = body_at(min(t, p["start"] + p["ride"]))  # rides with the body, then is left behind
        m = Matrix.Translation(centre + p["axis"] * p["along"]) @ frame_about(p["axis"]) @ Matrix.Rotation(p["spin"] + p["sweep"] * eased, 4, "Y")
        place(p["obj"], m, p["r"] * (SNAP + (1 - SNAP) * eased))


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


for style in CHOSEN:
    pieces = make_look(style)
    for cam_name, (offset, look_at) in CAMERAS.items():
        cam = lk.camera("Cam" + cam_name, (0, 5, 10), (0, 1, 0), lens=30)
        scene.camera = cam
        for f in range(int(SECONDS * FPS)):
            hips, _ = body_at(f / FPS)
            flat = Vector((hips.x, HIP, hips.z))
            aim(cam, flat + offset, flat + look_at)
            pose(pieces, f / FPS)
            scene.render.filepath = os.path.join(OUT, f"{style}_{cam_name}_{f:03d}.png")
            bpy.ops.render.render(write_still=True)
    for p in pieces:
        p["obj"].hide_render = True
    print("rendered", style, flush=True)
print("done", OUT)
