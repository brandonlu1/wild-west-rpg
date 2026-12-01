"""
Deadeye, wind version: a preview of Deadeye's effects redone in Dust Devil's
look (user, 2026-12-01: "lets redo deadeye it doesn't look anime-like at
all. i like dust devil but dead eye doesn't fit the same theme as dust
devil").

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/vfx/deadeye_wind.py -- <out folder>

Dust Devil's language (tools/vfx/dust_devil_dome.py, DustDevilArt): comet
bands along arcs of circles (pointed at both ends, thick at the head), flat
fill in three tones (cream / sand / shade), no outlines, every piece always
moving with a short life (snaps in, rides, shrinks to a point), one
all-cream flash frame, a break where the pieces whip out and shrink away.

Every piece here is a mesh built once and then only turned, moved and
scaled, so the game can do the same to MeshParts. Bands around the shot line
are arcs of a unit circle about Blender's Y axis (the aim), their width along
it; their size is set by scaling (radius on X and Z, width on Y).

Timings are the game's (Brands.luau Deadeye): kneel and draw 0.5 s, charge
0.85 s, the shot 0.7 s, stand 0.5 s.
  Charge  crescents around the barrel's line orbit ahead of the muzzle and
          close in on it like a funnel pointing into the muzzle, faster and
          tighter as it builds; sand crescents on the ground swirl in toward
          the kneeling shooter.
  Fire    one all-cream flash frame, then the shot is a sideways tornado: a
          drill of crescent bands corkscrewing along the shot line, riding
          out and spinning; a collar of crescents flares at the muzzle;
          ground crescents blow outward from the shooter.
  End     the bands thin and shrink to points, nearest first, whipping
          outward as they go.

The figure is a blocky stand-in posed by hand, not the game's clip.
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
TOTAL = DRAW + CHARGE + BEAM + RECOVER + 0.25
REACH = 90
HIT_RADIUS = 3.0  # Brands width 6
THICK = 0.04


def lin(c):
    def ch(v):
        v /= 255
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return (ch(c[0]), ch(c[1]), ch(c[2]))


COLOURS = {
    # Dust Devil's three tones
    "light": (250, 238, 214), "mid": (222, 190, 140), "dark": (176, 136, 92),
    "coat": (44, 86, 98), "pants": (52, 50, 62), "skin": (232, 192, 160), "hat": (70, 46, 32),
    "wood": (104, 66, 42), "steel": (52, 54, 62), "brass": (196, 158, 82), "ground": (118, 122, 98),
}
TONES = ("light", "mid", "dark")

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


def mesh_object(name, verts, faces, tone):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], faces)
    me.update()
    me.materials.append(MAT[tone])
    return link(bpy.data.objects.new(name, me))


# ---------------------------------------------------------------- comet bands
def comet(name, span, tone, axial=True, n=28, lean=0.0):
    """A comet band along an arc of the unit circle, pointed at both ends,
    thick at its head (the end it turns toward), two faces.
    axial: the circle is about Blender's Y axis (the shot line) and the band's
    width runs along Y; the object is scaled (radius, width, radius).
    Otherwise the circle lies flat in XY (a ground crescent), width
    radial, scaled (radius, radius, 1). `lean` tips an axial band's width
    out of the circle's plane like a funnel's wall."""
    front, back = [], []
    for i in range(n + 1):
        u = i / n
        a = span * u
        w = (math.sin(math.pi * u) ** 0.75) * (0.3 + 0.7 * u)  # width share, 1 at most
        if axial:
            out = Vector((math.cos(a), 0, math.sin(a)))
            p = out
            side = Vector((0, 1, 0)) * math.cos(lean) + out * math.sin(lean)
            nrm = out
        else:
            out = Vector((math.cos(a), math.sin(a), 0))
            p = out
            side = out * 0.35  # radial width, as a share of the radius
            nrm = Vector((0, 0, 1))
        front += [p + side * (w / 2), p - side * (w / 2)]
        back += [v - nrm * THICK for v in front[-2:]]
    m = len(front)
    faces = [(2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2) for i in range(n)]
    faces += [(m + 2 * i, m + 2 * i + 2, m + 2 * i + 3, m + 2 * i + 1) for i in range(n)]
    return mesh_object(name, front + back, faces, tone)


# ---------------------------------------------------------------- figure (as deadeye_preview.py)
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
    arm = box(f"Arm{side}", (0.75, 0.75, 1.0), (0, 0, -0.5), "coat", shoulder)
    hand = box(f"Hand{side}", (0.6, 0.6, 0.6), (0, 0, -1.0), "skin", shoulder)
    arms[side] = (shoulder, arm, hand)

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


def smooth(u):
    u = max(0.0, min(1.0, u))
    return u * u * (3 - 2 * u)


def ease_out(u):
    u = max(0.0, min(1.0, u))
    return 1 - (1 - u) ** 3


def ease_in(u):
    u = max(0.0, min(1.0, u))
    return u * u


def lerp(a, b, u):
    return a + (b - a) * u


def kneel_amount(t):
    if t < 0.16:
        return smooth(t / 0.16)
    if t > 2.3:
        return 1 - smooth((t - 2.3) / 0.25)
    return 1.0


def rifle_pose(t, root_pos):
    aim_at = root_pos + Vector((0.42, -1.25, 0.95))
    back_at = root_pos + Vector((0.75, 0.45, 1.4))
    if t < 0.38:
        return back_at, -1.75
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
        return aim_at + Vector((0, 0, -0.35 * u)), 0.6 * u
    u = smooth((t - 2.2) / 0.15)
    return (aim_at + Vector((0, 0, -0.35))).lerp(back_at, u), lerp(0.6, -1.75, u)


def point_arm(side, target):
    shoulder, arm, hand = arms[side]
    bpy.context.view_layer.update()
    to = target - shoulder.matrix_world.translation
    length = max(to.length, 0.6)
    shoulder.rotation_mode = "QUATERNION"
    shoulder.rotation_quaternion = Vector((0, 0, -1)).rotation_difference(to.normalized())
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
    hipR, kneeR = legs["R"]
    hipL, kneeL = legs["L"]
    kneeR.rotation_euler = (math.radians(90) * u, 0, 0)
    hipL.rotation_euler = (math.radians(-90) * u, 0, 0)
    kneeL.rotation_euler = (math.radians(90) * u, 0, 0)
    bpy.context.view_layer.update()
    grip, pitch = rifle_pose(t, root.location.copy())
    rifle.location = grip
    rifle.rotation_euler = (pitch, 0, 0)
    for o in rifle_parts:
        o.hide_render = not (SNIPER_IN <= t < SNIPER_OUT)
    bpy.context.view_layer.update()
    point_arm("R", grip if 0.06 < t < 2.4 else root.location + Vector((1.6, 0, -1.2)))
    if 0.4 <= t < 2.2:
        point_arm("L", rifle.matrix_world @ FORE)
    else:
        hang_arm("L")
    bpy.context.view_layer.update()
    return rifle.matrix_world @ MUZZLE


# ---------------------------------------------------------------- wind pieces
rnd = random.Random(5)
AIM = Vector((0, -1, 0))
pieces = []  # every effect piece: dict(obj, tone, kind, ...)


def add(o, kind, **kw):
    d = dict(obj=o, tone=o.data.materials[0].name, kind=kind, **kw)
    pieces.append(d)
    return d


# Charge funnel: crescents round the shot line, born far out and wide, closing
# in on the muzzle and narrowing, spinning faster, one after another.
FUNNEL_SPAN = (2.4, 3.6)
funnel = []
t = 0.0
k = 0
while t < CHARGE - 0.1:
    u = t / CHARGE
    o = comet(f"funnel{k}", rnd.uniform(*FUNNEL_SPAN), TONES[k % 3], lean=0.5)
    funnel.append(add(o, "funnel", born=t, life=lerp(0.42, 0.24, u), far=rnd.uniform(4.5, 7.0),
                      wide=rnd.uniform(2.2, 3.2), width=lerp(0.45, 0.8, u), turn0=rnd.uniform(0, 2 * math.pi),
                      spin=lerp(1.2, 3.0, u) * (1 if k % 2 == 0 else 1.15)))
    t += lerp(0.07, 0.025, u * u)
    k += 1

# Ground crescents: swirling in during the charge, blown out at the shot.
ground_in, ground_out = [], []
for j in range(6):
    o = comet(f"groundIn{j}", rnd.uniform(1.6, 2.4), ("mid", "dark")[j % 2], axial=False)
    ground_in.append(add(o, "groundIn", born=j * CHARGE / 6 * 0.9, life=0.45, start=rnd.uniform(6, 9),
                         turn0=rnd.uniform(0, 2 * math.pi), spin=-2.2))
for j in range(7):
    o = comet(f"groundOut{j}", rnd.uniform(1.4, 2.2), ("mid", "dark", "light")[j % 3], axial=False)
    ground_out.append(add(o, "groundOut", delay=j * 0.025, life=0.45, start=1.5, end=rnd.uniform(9, 13),
                          turn0=j * 2 * math.pi / 7 + rnd.uniform(-0.3, 0.3), spin=1.6))

# The shot: a drill of crescent bands along the line, riding out and spinning.
DRILL = 26
drill = []
for j in range(DRILL):
    o = comet(f"drill{j}", rnd.uniform(3.0, 4.2), TONES[j % 3], lean=0.35)
    drill.append(add(o, "drill", slot=j, radius=rnd.uniform(2.3, 3.2), width=rnd.uniform(1.6, 2.4),
                     turn0=rnd.uniform(0, 2 * math.pi), spin=rnd.uniform(3.5, 5.0)))
# The collar at the muzzle: crescents flaring out round the barrel.
collar = []
for j in range(5):
    o = comet(f"collar{j}", rnd.uniform(2.6, 3.4), TONES[(j + 1) % 3], lean=-0.9)
    collar.append(add(o, "collar", turn0=j * 2 * math.pi / 5, spin=2.5 * (1 if j % 2 else -1), big=rnd.uniform(3.2, 4.4)))

for p in pieces:
    p["obj"].rotation_mode = "XYZ"


def place_axial(p, centre, turn, radius, width):
    """A band round the shot line: centred on it at `centre`, turned about it."""
    o = p["obj"]
    if radius <= 0.03 or width <= 0.01:
        o.hide_render = True
        return
    o.hide_render = False
    o.location = centre
    o.rotation_euler = (0, turn, 0)  # about Blender Y, the aim
    o.scale = (radius, width, radius)


def place_flat(p, centre, turn, radius):
    o = p["obj"]
    if radius <= 0.03:
        o.hide_render = True
        return
    o.hide_render = False
    o.location = centre
    o.rotation_euler = (0, 0, turn)
    o.scale = (radius, radius, 1)


def life_scale(age, life):
    """Dust Devil's life: snaps in, rides, shrinks to a point."""
    c = age / life
    if c < 0 or c >= 1:
        return 0.0
    if c < 0.15:
        return ease_out(c / 0.15)
    if c > 0.8:
        return 1 - (c - 0.8) / 0.2
    return 1.0


def effects(t):
    muzzle = pose(t)
    flash = FIRE_AT <= t < FIRE_AT + 1 / FPS
    for p in pieces:
        p["obj"].data.materials[0] = MAT["light" if flash else p["tone"]]
    c = t - DRAW
    f = t - FIRE_AT
    feet = Vector((0, 0, 0.06))

    # charge funnel
    for p in funnel:
        age = c - p["born"]
        s = life_scale(age, p["life"]) if 0 <= c < CHARGE else 0.0
        if s <= 0:
            p["obj"].hide_render = True
            continue
        u = ease_in(age / p["life"])
        along = lerp(p["far"], 0.4, u)  # rushing in
        radius = lerp(p["wide"], 0.35, u) * s
        turn = p["turn0"] + 2 * math.pi * p["spin"] * age * (1 + u)
        place_axial(p, muzzle + AIM * along, turn, radius, p["width"] * s)

    # ground crescents in (charge) and out (shot)
    for p in ground_in:
        age = c - p["born"]
        s = life_scale(age, p["life"]) if 0 <= c < CHARGE else 0.0
        if s <= 0:
            p["obj"].hide_render = True
            continue
        u = ease_in(age / p["life"])
        place_flat(p, feet, p["turn0"] + 2 * math.pi * p["spin"] * age, lerp(p["start"], 1.5, u) * s)
    for p in ground_out:
        age = f - p["delay"]
        s = life_scale(age, p["life"]) if f >= 0 else 0.0
        if s <= 0:
            p["obj"].hide_render = True
            continue
        u = ease_out(age / p["life"])
        place_flat(p, feet, p["turn0"] + 2 * math.pi * p["spin"] * age, lerp(p["start"], p["end"], u) * s)

    # the drill: each band rides out along the line from the muzzle, spinning;
    # bands wrap back to the muzzle so the tornado keeps pouring out. From
    # 55% of the shot they shrink to points, nearest first, whipping outward.
    speed = 150.0
    spacing = REACH / DRILL
    for p in drill:
        if not (0 <= f < BEAM):
            p["obj"].hide_render = True
            continue
        along = (p["slot"] * spacing + speed * f) % REACH
        grow = ease_out(f / 0.08)  # the funnel bursts open
        k = f / BEAM
        end = max(0.0, min(1.0, (k - 0.55 - 0.3 * along / REACH) / 0.25))
        radius = p["radius"] * grow * (1 + 1.5 * end) * (1 - end)  # whips out as it shrinks
        width = p["width"] * grow * (1 - end)
        turn = p["turn0"] + 2 * math.pi * p["spin"] * f
        place_axial(p, muzzle + AIM * (along + 0.6), turn, radius, width)

    # the collar
    for p in collar:
        if not (0 <= f < BEAM):
            p["obj"].hide_render = True
            continue
        open_ = ease_out(f / 0.1)
        end = max(0.0, min(1.0, (f / BEAM - 0.5) / 0.3))
        radius = p["big"] * open_ * (1 - end)
        place_axial(p, muzzle + AIM * 0.3, p["turn0"] + 2 * math.pi * p["spin"] * f, radius, 1.2 * (1 - end))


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
    "bystander": camera("Bystander", (21, -9, 5.5), (0, -11, 2.8), 24),
    "caster": camera("Caster", (1.2, 16, 7.0), (0.4, -20, 2.6), 26),
}

frames = int(round(TOTAL * FPS))
for name, cam in cams.items():
    scene.camera = cam
    for i in range(frames):
        effects(i / FPS)
        scene.render.filepath = os.path.join(OUT, f"{name}_{i:03d}.png")
        bpy.ops.render.render(write_still=True)
print(f"rendered {frames} frames x {len(cams)} cameras to {OUT}; {len(pieces)} pieces ({len(funnel)} funnel)")
