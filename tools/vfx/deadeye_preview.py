"""
Deadeye preview: the whole move rendered at 12 frames a second on a stand-in
figure, from a bystander and from the caster's own camera, so the user can
judge the look before it is tuned in game.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/vfx/deadeye_preview.py -- <out folder>

Everything matches the game (Shared/Tables/Brands.luau Deadeye and
BrandController/DeadeyeArt.luau LOOK, 2026-12-01): kneel and draw 0.5 s, the
charge 0.85 s (lines streaking into the muzzle, a small orb), the white flash
(0.1 s burst) and the beam's 0.7 s thinning to nothing, orange first, then
gold, then the cream core; then the rifle goes back over the shoulder and
the figure stands. Flat colours, no outlines (user: "i dont really like the
black borders"). The screen's brightness pop as it fires is added to the
first frame after the shot when the frames are converted (see the page).

The figure is a blocky stand-in posed by hand here, not the game's clip
(the real body animation is DeadeyeShot from tools/animations/make_clips.py).
"""

import bpy
import bmesh
import math
import os
import random
import sys
from mathutils import Euler, Matrix, Vector

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
os.makedirs(OUT, exist_ok=True)

FPS = 12
DRAW, CHARGE, BEAM, RECOVER = 0.5, 0.85, 0.7, 0.5  # Brands.luau Deadeye
FIRE_AT = DRAW + CHARGE
BEAM_END = FIRE_AT + BEAM
SNIPER_IN, SNIPER_OUT = 0.2, 2.35
TOTAL = DRAW + CHARGE + BEAM + RECOVER + 0.25  # a short rest before the loop

# DeadeyeArt LOOK
LINES = dict(everyFrom=0.05, everyTo=0.01, start=(4, 9), length=(2.2, 4.5), seconds=(0.3, 0.16),
             width=(0.2, 0.42), ahead=0.25, tones=("light", "mid", "light", "dark"))
ORB = dict(across=2.2, ahead=0.5, full=0.85, squeeze=0.75, throb=0.08, throbFrom=6, throbTo=18,
           layers={"dark": 1, "mid": 0.68, "light": 0.4})
BURST = dict(start=4, end=18, seconds=0.1)
WIDTHS = {"dark": 6.4, "mid": 4.2, "light": 2.2}
THIN = {"dark": (0.05, 0.55), "mid": (0.1, 0.8), "light": (0.15, 1.0)}
FAT, FAT_SECONDS, HAIRLINE = 1.2, 0.05, 0.08
REACH = 90


def lin(c):
    def ch(v):
        v /= 255
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return (ch(c[0]), ch(c[1]), ch(c[2]))


COLOURS = {
    "light": (255, 250, 232), "mid": (255, 196, 80), "dark": (255, 100, 16), "white": (255, 255, 255),
    "coat": (44, 86, 98), "pants": (52, 50, 62), "skin": (232, 192, 160), "hat": (70, 46, 32),
    "wood": (104, 66, 42), "steel": (52, 54, 62), "brass": (196, 158, 82), "ground": (118, 122, 98),
}

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "BLENDER_WORKBENCH"
scene.render.resolution_x, scene.render.resolution_y = 960, 540
scene.render.image_settings.file_format = "PNG"
scene.view_settings.view_transform = "Standard"
scene.display.render_aa = "8"
sh = scene.display.shading
sh.light, sh.color_type = "FLAT", "MATERIAL"
sh.show_object_outline = False  # no dark borders (user)
sh.show_shadows = False
sh.show_cavity = False
sh.show_specular_highlight = False
world = bpy.data.worlds.new("Sky")
world.color = lin((150, 200, 232))
scene.world = world

MAT = {}
for k, v in COLOURS.items():
    m = bpy.data.materials.new(k)
    m.diffuse_color = (*lin(v), 1.0)
    MAT[k] = m


def link(o):
    scene.collection.objects.link(o)
    return o


def empty(name, parent=None, at=(0, 0, 0)):
    e = link(bpy.data.objects.new(name, None))
    e.parent = parent
    e.location = at
    return e


def box(name, size, at, mat, parent):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2])) + Vector(at)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(MAT[mat])
    o = link(bpy.data.objects.new(name, me))
    o.parent = parent
    return o


def tube_y(name, centre, radius, y0, y1, mat, parent, sides=10):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=sides, radius1=radius, radius2=radius, depth=abs(y1 - y0))
    rot = Matrix.Rotation(math.pi / 2, 4, "X")
    for v in bm.verts:
        v.co = rot @ v.co + Vector((centre[0], (y0 + y1) / 2, centre[2]))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(MAT[mat])
    o = link(bpy.data.objects.new(name, me))
    o.parent = parent
    return o


def dynamic(name, nverts, faces, mat):
    """A mesh whose vertices are rewritten every frame."""
    me = bpy.data.meshes.new(name)
    me.from_pydata([(0, 0, 0)] * nverts, [], faces)
    me.materials.append(MAT[mat])
    return link(bpy.data.objects.new(name, me))


def set_verts(o, pts):
    for i, p in enumerate(pts):
        o.data.vertices[i].co = p
    o.data.update()


# ---------------------------------------------------------------- figure
# Character faces -Y. Root empty at the middle of the body; 3.0 up standing.
root = empty("Root")
box("LowerTorso", (2, 1, 0.4), (0, 0, -0.8), "pants", root)
box("UpperTorso", (2, 1, 1.6), (0, 0, 0.2), "coat", root)
box("Head", (1.2, 1.2, 1.2), (0, 0, 1.65), "skin", root)
box("HatBrim", (2.2, 2.2, 0.12), (0, 0, 2.2), "hat", root)
box("HatCrown", (1.3, 1.3, 0.6), (0, 0, 2.5), "hat", root)
legs = {}
for side, x in (("R", 0.5), ("L", -0.5)):
    hip = empty(f"Hip{side}", root, (x, 0, -1.0))
    box(f"Thigh{side}", (0.85, 0.9, 1.0), (0, 0, -0.5), "pants", hip)
    knee = empty(f"Knee{side}", hip, (0, 0, -1.0))
    box(f"Shin{side}", (0.85, 0.9, 1.0), (0, 0, -0.5), "pants", knee)
    legs[side] = (hip, knee)
arms = {}
for side, x in (("R", 1.4), ("L", -1.4)):
    shoulder = empty(f"Shoulder{side}", root, (x, 0, 0.75))
    arm = box(f"Arm{side}", (0.75, 0.75, 1.0), (0, 0, -0.5), "coat", shoulder)  # unit length, stretched
    hand = box(f"Hand{side}", (0.6, 0.6, 0.6), (0, 0, -1.0), "skin", shoulder)
    arms[side] = (shoulder, arm, hand)

# The rifle in grip space: -Y the muzzle, +Z up (as in deadeye_beam.py).
rifle = empty("Rifle")
box("Stock", (0.26, 0.9, 0.42), (0, 0.75, 0.05), "wood", rifle)
box("Butt", (0.3, 0.16, 0.62), (0, 1.28, 0.02), "wood", rifle)
box("Grip", (0.2, 0.28, 0.5), (0, 0.1, -0.22), "wood", rifle)
box("Fore", (0.24, 0.9, 0.2), (0, -0.85, 0.12), "wood", rifle)
box("Receiver", (0.26, 0.8, 0.3), (0, -0.1, 0.22), "steel", rifle)
tube_y("Barrel", (0, 0, 0.24), 0.085, -0.5, -3.05, "steel", rifle)
tube_y("Scope", (0, 0, 0.56), 0.12, -0.15, -1.35, "steel", rifle)
box("Mag", (0.16, 0.22, 0.42), (0, -0.3, -0.12), "steel", rifle)
tube_y("Brake", (0, 0, 0.24), 0.14, -3.0, -3.28, "brass", rifle)
box("Ring1", (0.22, 0.08, 0.22), (0, -0.35, 0.42), "brass", rifle)
box("Ring2", (0.22, 0.08, 0.22), (0, -1.05, 0.42), "brass", rifle)
MUZZLE = Vector((0, -3.28, 0.24))
FORE = Vector((0, -1.3, 0.05))
rifle_parts = [o for o in scene.objects if o.parent == rifle]

ground = link(bpy.data.objects.new("Ground", bpy.data.meshes.new("Ground")))
ground.data.from_pydata([(-200, -260, 0), (200, -260, 0), (200, 140, 0), (-200, 140, 0)], [], [(0, 1, 2, 3)])
ground.data.materials.append(MAT["ground"])

# ---------------------------------------------------------------- effects
N = 32
DISC_FACES = [(0, 1 + i, 1 + (i + 1) % N) for i in range(N)]
orb = {tone: dynamic(f"Orb_{tone}", N + 1, DISC_FACES, tone) for tone in ("dark", "mid", "light")}
burst = dynamic("Burst", N + 1, DISC_FACES, "white")
bands = {tone: dynamic(f"Beam_{tone}", 4, [(0, 1, 2, 3)], tone) for tone in ("dark", "mid", "light")}
LINE_POOL = 48
line_objs = [dynamic(f"Line{i}", 3, [(0, 1, 2)], LINES["tones"][i % 4]) for i in range(LINE_POOL)]


def ease_out(u):
    u = max(0.0, min(1.0, u))
    return 1 - (1 - u) ** 3


def ease_in(u):
    u = max(0.0, min(1.0, u))
    return u * u


def lerp(a, b, u):
    return a + (b - a) * u


# The charge's lines, worked out once, the same way DeadeyeArt does.
rng = random.Random(7)
AIM = Vector((0, -1, 0))
line_events = []
t = 0.0
while t < CHARGE:
    k = t / CHARGE
    z = rng.uniform(-1, 1)
    a = rng.uniform(0, 2 * math.pi)
    r = math.sqrt(1 - z * z)
    d = (Vector((r * math.cos(a), r * math.sin(a), z)) + AIM * LINES["ahead"]).normalized()
    line_events.append(dict(
        born=t, dir=d, start=rng.uniform(*LINES["start"]), length=rng.uniform(*LINES["length"]),
        life=lerp(*LINES["seconds"], k) * rng.uniform(0.85, 1.15), width=lerp(*LINES["width"], k)))
    t += lerp(LINES["everyFrom"], LINES["everyTo"], ease_in(k))


def disc(o, centre, radius, right, up, toward):
    pts = [centre + toward]
    for i in range(N):
        a = 2 * math.pi * i / N
        pts.append(centre + toward + (right * math.cos(a) + up * math.sin(a)) * radius)
    set_verts(o, pts)


def shown(o, yes):
    o.hide_render = not yes


# ---------------------------------------------------------------- poses
def smooth(u):
    u = max(0.0, min(1.0, u))
    return u * u * (3 - 2 * u)


def kneel_amount(t):
    if t < 0.16:
        return smooth(t / 0.16)
    if t > 2.3:
        return 1 - smooth((t - 2.3) / 0.25)
    return 1.0


def rifle_pose(t, root_pos):
    """Where the rifle's grip is and how it is turned (pitch, radians: - lifts the muzzle)."""
    aim_at = root_pos + Vector((0.42, -1.25, 0.95))
    back_at = root_pos + Vector((0.75, 0.45, 1.4))
    if t < 0.38:
        return back_at, -1.75  # on the back, muzzle up and a little back
    if t < 0.46:
        u = smooth((t - 0.38) / 0.08)
        return back_at.lerp(aim_at, u), lerp(-1.75, 0.0, u)
    if t < FIRE_AT:
        breath = 0.03 * math.sin((t - 0.46) * 7)
        tuck = smooth((t - (FIRE_AT - 0.12)) / 0.12) * 0.06
        return aim_at + Vector((0, tuck, breath - tuck)), 0.0
    if t < BEAM_END:
        f = t - FIRE_AT
        kick = ease_out(f / 0.04) if f < 0.04 else 1 - 0.6 * smooth((f - 0.04) / (BEAM - 0.04))
        shake = 0.04 * math.sin(f * 60)
        return aim_at + Vector((0, 0.25 * kick, 0.08 * kick + shake)), -0.12 * kick
    if t < 2.2:
        u = smooth((t - BEAM_END) / 0.15)
        return aim_at + Vector((0, 0, -0.35 * u)), 0.6 * u  # lowered
    u = smooth((t - 2.2) / 0.15)
    return (aim_at + Vector((0, 0, -0.35))).lerp(back_at, u), lerp(0.6, -1.75, u)


def point_arm(side, target):
    shoulder, arm, hand = arms[side]
    bpy.context.view_layer.update()
    origin = shoulder.matrix_world.translation
    to = target - origin
    length = max(to.length, 0.6)
    # The arm hangs along -Z: turn -Z onto `to`.
    q = Vector((0, 0, -1)).rotation_difference(to.normalized())
    shoulder.rotation_mode = "QUATERNION"
    shoulder.rotation_quaternion = q
    arm.scale = (1, 1, length)
    hand.location = (0, 0, -length + 1.0)


def hang_arm(side):
    shoulder, arm, hand = arms[side]
    shoulder.rotation_mode = "QUATERNION"
    shoulder.rotation_quaternion = Euler((0.15, 0, 0)).to_quaternion()
    arm.scale = (1, 1, 2.0)
    hand.location = (0, 0, -1.0)


def pose(t):
    u = kneel_amount(t)
    root.location = (0, 0, 3.0 - 0.85 * u)
    root.rotation_euler = (0, 0, 0)
    hipR, kneeR = legs["R"]
    hipL, kneeL = legs["L"]
    hipR.rotation_euler = (0, 0, 0)
    kneeR.rotation_euler = (math.radians(90) * u, 0, 0)  # shin back along the ground
    hipL.rotation_euler = (math.radians(-90) * u, 0, 0)  # thigh forward
    kneeL.rotation_euler = (math.radians(90) * u, 0, 0)  # shin down
    bpy.context.view_layer.update()

    grip, pitch = rifle_pose(t, root.location.copy())
    rifle.location = grip
    rifle.rotation_euler = (pitch, 0, 0)
    out = SNIPER_IN <= t < SNIPER_OUT
    for o in rifle_parts:
        shown(o, out)
    bpy.context.view_layer.update()
    point_arm("R", grip if t > 0.06 and t < 2.4 else root.location + Vector((1.6, 0, -1.2)))
    if 0.4 <= t < 2.2:
        point_arm("L", rifle.matrix_world @ FORE)
    else:
        hang_arm("L")
    bpy.context.view_layer.update()
    return rifle.matrix_world @ MUZZLE


def effects(t, cam):
    muzzle = pose(t)
    spot = muzzle + AIM * ORB["ahead"]
    cam_pos = cam.matrix_world.translation
    to_cam = (cam_pos - spot).normalized()
    right = to_cam.cross(Vector((0, 0, 1))).normalized()
    up = right.cross(to_cam).normalized()

    c = t - DRAW
    charging = 0 <= c < CHARGE
    f = t - FIRE_AT
    firing = 0 <= f < BEAM

    # lines
    used = 0
    for ev in line_events:
        lt = (c - ev["born"]) / ev["life"]
        if not charging or lt < 0 or lt >= 1 or used >= LINE_POOL:
            continue
        o = line_objs[used]
        used += 1
        head_out = ev["start"] * (1 - ease_in(lt))
        tail_out = head_out + ev["length"] * (1 - 0.5 * lt)
        head = spot + ev["dir"] * head_out
        tail = spot + ev["dir"] * tail_out
        width = ev["width"] * (1 + 0.6 * (c / CHARGE))
        side = (tail - head).cross(cam_pos - head).normalized()
        set_verts(o, [head + side * width / 2, head - side * width / 2, tail])
        shown(o, True)
    for o in line_objs[used:]:
        shown(o, False)

    # orb (charge) or the beam's round end (firing)
    k = f / BEAM if firing else 1.0
    fat = FAT if 0 <= f < FAT_SECONDS else 1.0
    band_w = {}
    for tone in ("dark", "mid", "light"):
        a, b = THIN[tone]
        p = max(0.0, min(1.0, (k - a) / (b - a)))
        w = WIDTHS[tone] * fat * (1 - p) ** 1.5
        if tone == "light":
            w = max(w, HAIRLINE * (1 - p * p))
        band_w[tone] = w if firing and w > 0.01 else 0.0
    lift = {"dark": 0.0, "mid": 0.05, "light": 0.1}
    if charging:
        u = c / CHARGE
        grow = ease_out(u / ORB["full"])
        squeeze = 1 - (1 - ORB["squeeze"]) * ease_out((u - ORB["full"]) / (1 - ORB["full"])) if u > ORB["full"] else 1
        phase = 2 * math.pi * (ORB["throbFrom"] * c + (ORB["throbTo"] - ORB["throbFrom"]) * c * c / (2 * CHARGE))
        across = ORB["across"] * grow * squeeze * (1 + ORB["throb"] * math.sin(phase))
        for tone, o in orb.items():
            disc(o, spot, across * ORB["layers"][tone] / 2, right, up, to_cam * lift[tone])
            shown(o, across > 0.02)
    elif firing:
        for tone, o in orb.items():
            disc(o, spot, band_w[tone] / 2, right, up, to_cam * lift[tone])
            shown(o, band_w[tone] > 0)
    else:
        for o in orb.values():
            shown(o, False)

    # burst
    if 0 <= f < BURST["seconds"]:
        size = BURST["start"] + (BURST["end"] - BURST["start"]) * ease_out(f / BURST["seconds"])
        disc(burst, spot, size / 2, right, up, to_cam * 0.2)
        shown(burst, True)
    else:
        shown(burst, False)

    # beam bands, facing the camera
    end = spot + AIM * REACH
    for tone, o in bands.items():
        w = band_w[tone]
        if w <= 0:
            shown(o, False)
            continue
        mid = (spot + end) / 2
        side = AIM.cross(cam_pos - mid).normalized()
        off = (cam_pos - mid).normalized() * lift[tone]
        set_verts(o, [spot + side * w / 2 + off, end + side * w / 2 + off, end - side * w / 2 + off, spot - side * w / 2 + off])
        shown(o, True)


# ---------------------------------------------------------------- cameras
def camera(name, loc, look_at, lens):
    cd = bpy.data.cameras.new(name)
    cd.lens = lens
    cd.clip_end = 500
    c = link(bpy.data.objects.new(name, cd))
    c.location = loc
    c.rotation_mode = "QUATERNION"
    c.rotation_quaternion = (Vector(look_at) - Vector(loc)).to_track_quat("-Z", "Y")
    return c


cams = {
    # side-on, close enough that the charge lines read; the beam runs off the left side
    "bystander": camera("Bystander", (21, -9, 5.5), (0, -11, 2.8), 24),
    "caster": camera("Caster", (1.2, 16, 7.0), (0.4, -20, 2.6), 26),  # 16 studs behind, looking down the beam
}

frames = int(round(TOTAL * FPS))
for name, cam in cams.items():
    scene.camera = cam
    for i in range(frames):
        t = i / FPS
        effects(t, cam)
        scene.render.filepath = os.path.join(OUT, f"{name}_{i:03d}.png")
        bpy.ops.render.render(write_still=True)
print(f"rendered {frames} frames x {len(cams)} cameras to {OUT}; fire frame index {math.ceil(FIRE_AT * FPS)}")
