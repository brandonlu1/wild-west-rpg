"""
Dust Devil dome: the meshes for Roblox, the Luau table that moves them, and
preview renders.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/vfx/dust_devil_dome.py -- <out folder> [render] [export]

  render  renders the bystander and caster previews into <out folder>
  export  writes <out folder>/DustDevilDome.glb (every strand, named) and
          src/ReplicatedStorage/Shared/Tables/DustDevilDome.luau (where each
          strand sits and how it moves, in Roblox axes)

The glb is uploaded once as a Model asset (owner account); its id goes in
Shared/Tables/VfxArt.luau MODELS. Change a strand's shape and the glb must be
uploaded again; change only motion numbers and re-exporting the Luau table is
enough (the shapes and their order stay the same for the same seed).

Art rules (user, 2026-11-30):
  - flat colours, light cuts off instead of fading, everything keeps moving
  - every piece is ONE solid colour, picked from three tones (light / mid / dark),
    plus the ink outline

Every motion here is one Roblox can do to a MeshPart from code: turn it about
the dome's middle, move it, and scale it about its own centre (shrink to a
point = scale to 0, then hide). No mesh deforms. So what you see in these
renders is what the game can draw.

Timeline (matches Shared/Tables/Brands.luau Dust Devil): rise 0.3 s to 4.5 studs,
spin 2.2 s at 1.5 turns a second, then a one-frame flash and the break-apart.
Rendered at 12 frames a second ("on twos"), the anime frame rate.
"""

import bpy
import bmesh
import math
import os
import random
import sys
from mathutils import Matrix, Quaternion, Vector

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
DO_RENDER = "render" in ARGS[1:]
DO_EXPORT = "export" in ARGS[1:]
os.makedirs(OUT, exist_ok=True)
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "DustDevilDome.luau")

THICK = 0.04  # studs between a strand's two faces

FPS = 12
RISE, SPIN = 0.3, 2.2
END = RISE + SPIN  # 2.5: the Brand ends
FLASH = 1 / FPS  # one frame, all light tone
BREAK = 0.3  # the break-apart after the flash
TOTAL = END + FLASH + BREAK + 0.25  # a short empty beat before the loop restarts
HOVER, ROOT_STAND = 4.5, 3.0
TURNS = 1.5

DOME_R, DOME_H = 10.0, 11.0

# ---------------------------------------------------------------- colours
def lin(c):
    def ch(v):
        v /= 255
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return (ch(c[0]), ch(c[1]), ch(c[2]))

TONES = {
    "light": (250, 238, 214),  # cream
    "mid": (222, 190, 140),  # sand
    "dark": (176, 136, 92),  # shade
}
INK = (30, 22, 16)
OTHER = {  # not part of the effect: stand-in character, ground, sky
    "coat": (44, 86, 98), "pants": (52, 50, 62), "skin": (232, 192, 160),
    "hat": (70, 46, 32), "gun": (46, 46, 52), "ground": (118, 122, 98),
}
SKY = (150, 200, 232)

def material(name, rgb):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*lin(rgb), 1.0)
    return m

# ---------------------------------------------------------------- scene
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "BLENDER_WORKBENCH"
scene.render.resolution_x, scene.render.resolution_y = 960, 540
scene.render.image_settings.file_format = "PNG"
scene.view_settings.view_transform = "Standard"
scene.display.render_aa = "8"
sh = scene.display.shading
sh.light = "FLAT"
sh.color_type = "MATERIAL"
sh.show_object_outline = True
sh.object_outline_color = lin(INK)
sh.show_shadows = False
sh.show_cavity = False
sh.show_specular_highlight = False
world = bpy.data.worlds.new("Sky")
world.color = lin(SKY)
scene.world = world

MAT = {k: material(k, v) for k, v in {**TONES, **OTHER}.items()}

def link(obj):
    scene.collection.objects.link(obj)
    return obj

def mesh_object(name, verts, faces, mat):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], faces)
    me.update()
    me.materials.append(mat)
    return link(bpy.data.objects.new(name, me))

def box(name, size, at, mat, parent):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2])) + Vector(at)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    o = link(bpy.data.objects.new(name, me))
    o.parent = parent
    return o

# ---------------------------------------------------------------- strand meshes
def strand(name, R, H, a0, span, e0, e1, W, tone, flat_z=None, n=28, arch=False):
    """A wind strand: a tapered comet-shaped ribbon lying on a dome (or flat on
    the ground when flat_z is set). Thick at its head (the end it travels
    towards), a point at both ends. Its origin is its own centre, so scaling
    it shrinks it to a point where it is, like a Roblox MeshPart."""
    pts = []
    for i in range(n + 1):
        u = i / n
        a = a0 + span * u
        if flat_z is None:
            # an arch climbs to e1 at its middle and comes back down: it bows
            # over the top of the dome, which is what makes the dome read
            e = e0 + (e1 - e0) * (math.sin(math.pi * u) if arch else u)
            p = Vector((R * math.cos(e) * math.cos(a), R * math.cos(e) * math.sin(a), H * math.sin(e)))
            nrm = Vector((p.x / R**2, p.y / R**2, p.z / H**2)).normalized()
        else:
            r = R * (1 + 0.12 * u)  # flat crescents curl outward a little
            p = Vector((r * math.cos(a), r * math.sin(a), flat_z))
            nrm = Vector((0, 0, 1))
        pts.append((u, p, nrm))
    front, back = [], []
    for i, (u, p, nrm) in enumerate(pts):
        a = pts[max(i - 1, 0)][1]
        b = pts[min(i + 1, n)][1]
        side = (b - a).cross(nrm).normalized()
        w = W * (math.sin(math.pi * u) ** 0.75) * (0.3 + 0.7 * u)
        front += [p + side * (w / 2), p - side * (w / 2)]
        back += [v - nrm * THICK for v in front[-2:]]
    # Two layers facing opposite ways, so the strand shows from both sides
    # whatever the importer does with back faces.
    verts = front + back
    lo = Vector((min(v.x for v in verts), min(v.y for v in verts), min(v.z for v in verts)))
    hi = Vector((max(v.x for v in verts), max(v.y for v in verts), max(v.z for v in verts)))
    centre = (lo + hi) / 2  # Roblox centres a mesh on its bounding box, so we do too
    verts = [v - centre for v in verts]
    m = len(front)
    faces = [(2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2) for i in range(n)]
    faces += [(m + 2 * i, m + 2 * i + 2, m + 2 * i + 3, m + 2 * i + 1) for i in range(n)]
    o = mesh_object(name, verts, faces, MAT[tone])
    o["size"] = tuple(hi - lo)
    return o, centre

def star(name, size, mat):
    """Four-point muzzle star, flat in XY, facing +Z."""
    verts, faces = [Vector((0, 0, 0))], []
    for k in range(8):
        a = k * math.pi / 4
        r = size if k % 2 == 0 else size * 0.28
        verts.append(Vector((r * math.cos(a), r * math.sin(a), 0)))
    for k in range(8):
        faces.append((0, 1 + k, 1 + (k + 1) % 8))
    return mesh_object(name, verts, faces, mat)

def diamond(name, length, width, mat):
    """A shot streak along +X, flat in XY."""
    verts = [Vector((0, 0, 0)), Vector((length * 0.75, width / 2, 0)), Vector((length, 0, 0)), Vector((length * 0.75, -width / 2, 0))]
    return mesh_object(name, verts, [(0, 1, 2, 3)], mat)

# ---------------------------------------------------------------- build the pieces
rnd = random.Random(11)
pieces = []  # every effect piece, with how it moves

def add(o, c0, **kw):
    d = dict(obj=o, c0=c0, tone=o.data.materials[0].name, **kw)
    pieces.append(d)
    return d

# Dome strands: dark spirals low, mid spirals in the middle, light arches
# bowing over the top (they give the dome its outline).
tiers = [("dark", 0.04, 0.5, 6, 1.2, False), ("mid", 0.4, 0.9, 6, 1.05, False), ("light", 0.5, 1.4, 6, 0.95, True)]
k = 0
for tone, e_lo, e_hi, count, width, arch in tiers:
    for j in range(count):
        a0 = (j / count) * 2 * math.pi + rnd.uniform(-0.3, 0.3)
        if arch:
            span = rnd.uniform(2.2, 2.8)
            e0, e1 = rnd.uniform(0.45, 0.65), rnd.uniform(1.25, 1.42)
        else:
            span = rnd.uniform(1.5, 2.3)
            e0 = rnd.uniform(e_lo, (e_lo + e_hi) / 2)
            e1 = min(e0 + rnd.uniform(0.25, 0.5), 1.35)
        o, c0 = strand(f"dome{k}", DOME_R * rnd.uniform(0.94, 1.04), DOME_H, a0, span, e0, e1,
                       width * rnd.uniform(0.85, 1.2), tone, arch=arch)
        add(o, c0, kind="dome", speed=rnd.uniform(0.75, 1.25), period=rnd.uniform(0.55, 0.85),
            off=rnd.random(), bob=rnd.uniform(0.15, 0.35), bobrate=rnd.uniform(5, 8), seed=k)
        k += 1

# Inner funnel: tight steep strands round the legs, faster.
for j in range(4):
    o, c0 = strand(f"inner{j}", 3.3, 8.6, j * math.pi / 2, 2.4, 0.08, 1.2, 0.55, ["dark", "mid", "mid", "light"][j])
    add(o, c0, kind="inner", speed=2.1, period=rnd.uniform(0.45, 0.6), off=rnd.random(), bob=0.2, bobrate=7, seed=100 + j)

# Ground swirl: flat crescents on the ground, fastest.
for j in range(6):
    o, c0 = strand(f"ground{j}", rnd.uniform(4.0, 9.5), 0, j * math.pi / 3, rnd.uniform(1.4, 2.0), 0, 0,
                   rnd.uniform(0.7, 1.1), ["dark", "mid"][j % 2], flat_z=0.08)
    add(o, c0, kind="ground", speed=2.4, period=rnd.uniform(0.5, 0.7), off=rnd.random(), bob=0, bobrate=0, seed=200 + j)

# Lift-off shock ring: three flat light crescents, widening, then gone.
ring = []
for j in range(3):
    o, c0 = strand(f"ring{j}", 1.0, 0, j * 2 * math.pi / 3, 1.7, 0, 0, 0.35, "light", flat_z=0.1)
    ring.append(add(o, c0, kind="ring", seed=300 + j))

# No small particles (user, 2026-12-01: "get rid of the small particles"):
# the tumbling dust chunks and the break-apart shards were removed (they are
# in git history, commit 93703c3). The break is the strands alone whipping
# outward.

# Shots: a star and a streak per pistol, one frame each, pistols taking turns.
shot = {side: (star(f"star_{side}", 0.9, MAT["light"]), diamond(f"streak_{side}", 9, 0.35, MAT["light"])) for side in ("R", "L")}
for s, d in shot.values():
    pieces.append(dict(obj=s, tone="light", kind="shot"))
    pieces.append(dict(obj=d, tone="light", kind="shot"))

# Stand-in character (not part of the effect): blocky R15, arms out, a pistol in each hand.
root = link(bpy.data.objects.new("Root", None))
box("LowerTorso", (2, 1, 0.4), (0, 0, -0.8), MAT["pants"], root)
box("UpperTorso", (2, 1, 1.6), (0, 0, 0.2), MAT["coat"], root)
box("Head", (1.2, 1.2, 1.2), (0, 0, 1.65), MAT["skin"], root)
box("HatBrim", (2.2, 2.2, 0.12), (0, 0, 2.2), MAT["hat"], root)
box("HatCrown", (1.3, 1.3, 0.6), (0, 0, 2.5), MAT["hat"], root)
for sx in (1, -1):
    box(f"Arm{sx}", (2.0, 0.8, 0.8), (sx * 2.0, 0, 0.6), MAT["coat"], root)
    box(f"Hand{sx}", (0.6, 0.6, 0.6), (sx * 3.25, 0, 0.6), MAT["skin"], root)
    box(f"Gun{sx}", (0.3, 1.3, 0.45), (sx * 3.25, -0.7, 0.75), MAT["gun"], root)
    box(f"Leg{sx}", (0.85, 0.9, 1.9), (sx * 0.5, 0.25, -2.0), MAT["pants"], root)
MUZZLE = {"R": Vector((3.25, -1.45, 0.8)), "L": Vector((-3.25, -1.45, 0.8))}  # in the root's space; -Y is forward

ground = mesh_object("Ground", [(-90, -90, 0), (90, -90, 0), (90, 90, 0), (-90, 90, 0)], [(0, 1, 2, 3)], MAT["ground"])

# ---------------------------------------------------------------- motion
def clamp01(x):
    return max(0.0, min(1.0, x))

def ease_out(x):
    x = clamp01(x)
    return 1 - (1 - x) ** 3

def hash01(*xs):
    return random.Random(hash(xs) & 0xFFFFFFFF).random()

def life_scale(p, t):
    """Each strand lives a short cycle: snaps in, rides, shrinks to a point,
    then comes back somewhere else round the dome. Never fades."""
    c = t / p["period"] + p["off"]
    cyc, n = c % 1, int(c)
    if cyc < 0.15:
        s = ease_out(cyc / 0.15)
    elif cyc > 0.86:
        s = 1 - (cyc - 0.86) / 0.14
    else:
        s = 1.0
    return s, hash01(p["seed"], n) * 2 * math.pi

def place(o, pos, rot_z=0.0, scale=1.0, quat=None):
    if scale <= 0.02:
        o.hide_render = True
        return
    o.hide_render = False
    o.location = pos
    if quat is not None:
        o.rotation_mode = "QUATERNION"
        o.rotation_quaternion = quat
    else:
        o.rotation_mode = "XYZ"
        o.rotation_euler = (0, 0, rot_z)
    o.scale = (scale, scale, scale)

def character(t):
    if t < RISE:
        h = ROOT_STAND + HOVER * ease_out(t / RISE)
        yaw = -0.4 * ease_out(t / RISE)  # a small wind-up
    elif t < END:
        h = ROOT_STAND + HOVER + 0.15 * math.sin((t - RISE) * 6)
        yaw = -0.4 + 2 * math.pi * TURNS * (t - RISE)
    else:
        u = clamp01((t - END) / 0.35)
        h = ROOT_STAND + HOVER * (1 - u * u)
        yaw = -0.4 + 2 * math.pi * TURNS * (SPIN + 0.15 * ease_out(u))
    root.location = (0, 0, h)
    root.rotation_euler = (0, 0, yaw)

def set_tone(p, tone):
    p["obj"].data.materials[0] = MAT[tone]

def frame(t, cam):
    character(t)
    bpy.context.view_layer.update()
    flash = END <= t < END + FLASH
    tb = t - END - FLASH  # seconds into the break
    grow = 0.15 + 0.85 * ease_out(t / RISE)  # the dome sweeps up as the character lifts

    for p in pieces:
        set_tone(p, "light" if flash else p["tone"])
        o, kind = p["obj"], p["kind"]
        if kind in ("dome", "inner", "ground"):
            s, jump = life_scale(p, t)
            turn = jump + 2 * math.pi * p["speed"] * t
            c = Matrix.Rotation(turn, 3, "Z") @ p["c0"]
            z = p["bob"] * math.sin(t * p["bobrate"] + p["seed"])
            if tb >= 0:  # break: fly outward and up, faster, shrinking to a point
                u = clamp01((tb - (p["seed"] % 5) * 0.015) / 0.22)
                c = Vector((c.x * (1 + 0.9 * u), c.y * (1 + 0.9 * u), c.z + 2.5 * u))
                turn += 2.0 * u
                s *= 1 - u
            place(o, c * grow + Vector((0, 0, z)), turn, s * grow)
        elif kind == "ring":
            u = t / 0.24
            r = 1.5 + 6.5 * ease_out(u)  # 3 to 16 studs across, then gone
            turn = p["seed"] * 2.09 + 2 * math.pi * 1.5 * t
            c = Matrix.Rotation(turn, 3, "Z") @ p["c0"]
            place(o, Vector((c.x * r, c.y * r, c.z)), turn, r if u < 1 else 0)  # widens; stays on the ground
        elif kind == "shot":
            o.hide_render = True

    # Shots: one pistol a frame while spinning.
    if RISE <= t < END:
        side = "R" if int(round(t * FPS)) % 2 == 0 else "L"
        st, sk = shot[side]
        m = root.matrix_world
        tip = m @ MUZZLE[side]
        fwd = (m.to_3x3() @ Vector((0, -1, -0.22))).normalized()
        to_cam = (cam.location - tip).normalized()
        place(st, tip, quat=to_cam.to_track_quat("Z", "Y"))
        st.rotation_quaternion = st.rotation_quaternion @ Quaternion((0, 0, 1), t * 9)
        zc = (to_cam - fwd * to_cam.dot(fwd)).normalized()
        basis = Matrix((fwd, zc.cross(fwd), zc)).transposed()
        place(sk, tip + fwd * 1.2, quat=basis.to_quaternion())

# ---------------------------------------------------------------- cameras
def camera(name, loc, look_at, lens):
    cd = bpy.data.cameras.new(name)
    cd.lens = lens
    c = link(bpy.data.objects.new(name, cd))
    c.location = loc
    c.rotation_mode = "QUATERNION"
    c.rotation_quaternion = (Vector(look_at) - Vector(loc)).to_track_quat("-Z", "Y")
    return c

cams = {
    "bystander": camera("Bystander", (25, -24, 10), (0, 0, 4.5), 30),
    "caster": camera("Caster", (1.8, 11.5, 10.5), (0, 0, 7.6), 24),  # over the shoulder, 10-ish studs back
}

if DO_RENDER:
    frames = int(round(TOTAL * FPS))
    for name, cam in cams.items():
        scene.camera = cam
        for i in range(frames):
            t = i / FPS
            frame(t, cam)
            scene.render.filepath = os.path.join(OUT, f"{name}_{i:03d}.png")
            bpy.ops.render.render(write_still=True)
    print(f"rendered {frames} frames x {len(cams)} cameras to {OUT}")

# ---------------------------------------------------------------- export for Roblox
def rbx(v):
    """Blender (x, y, z), Z up, to Roblox (x, y, z), Y up, as the meshes really
    arrive: the glTF exporter writes (x, z, -y) and Roblox's importer then
    turns the scene half a turn, glTF (x, y, z) -> (-x, y, -z). Measured on
    the uploaded asset 2026-12-01 (each strand's place matched to 0.05 studs,
    sizes exact, no part rotated). A proper rotation, so turning about
    Blender's +Z is the same angle about Roblox's +Y."""
    return (-v[0], v[2], v[1])

def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"

def vec(v):
    return f"Vector3.new({num(v[0])}, {num(v[1])}, {num(v[2])})"

if DO_EXPORT:
    strands = [p for p in pieces if p["kind"] in ("dome", "inner", "ground", "ring")]
    for o in scene.objects:
        o.select_set(False)
    for p in strands:
        o = p["obj"]
        o.hide_render = False
        o.location, o.rotation_euler, o.scale = p["c0"], (0, 0, 0), (1, 1, 1)
        o.select_set(True)
    glb = os.path.join(OUT, "DustDevilDome.glb")
    bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_yup=True, export_apply=True)
    tris = sum(len(p["obj"].data.polygons) * 2 for p in strands)
    print(f"exported {len(strands)} strands ({tris} triangles) to {glb}")

    rows = []
    for p in strands:
        size = p["obj"]["size"]
        fields = [
            f'name = "{p["obj"].name}"',
            f'kind = "{p["kind"]}"',
            f'tone = "{p["tone"]}"',
            f"at = {vec(rbx(p['c0']))}",
            f"size = {vec((size[0], size[2], size[1]))}",
            f"seed = {p['seed']}",
        ]
        if p["kind"] != "ring":
            fields += [f"speed = {num(p['speed'])}", f"period = {num(p['period'])}", f"off = {num(p['off'])}",
                       f"bob = {num(p['bob'])}", f"bobRate = {num(p['bobrate'])}"]
        rows.append("\t\t{ " + ", ".join(fields) + " },")
    lua = f"""--!strict
--[[
	DustDevilDome: every wind strand of the Dust Devil dome, where it sits and
	how it moves. GENERATED by tools/vfx/dust_devil_dome.py (export); don't
	edit by hand, change the script and export again.

	Roblox axes, in studs. `at` is the strand's centre with the dome's middle
	on the ground at the origin; `size` is its full size (a MeshPart's Size
	at scale 1). The meshes are the Model asset VfxArt.MODELS.dustDevilDome,
	one MeshPart per strand, named as here.

	kind    dome (the dome's wall), inner (the funnel round the legs),
	        ground (flat crescents on the ground), ring (the lift-off ring)
	tone    light, mid or dark: the strand's one flat colour
	speed   turns a second round the dome's middle
	period  seconds per life: it snaps in, rides, shrinks to a point, and
	        comes back somewhere else round the dome
	off     where in its first life it starts (0 to 1)
	bob     studs it bobs up and down, bobRate radians a second
]]

export type Piece = {{
	name: string,
	kind: string,
	tone: string,
	at: Vector3,
	size: Vector3,
	seed: number,
	speed: number?,
	period: number?,
	off: number?,
	bob: number?,
	bobRate: number?,
}}

local DustDevilDome: {{ radius: number, height: number, pieces: {{ Piece }} }} = {{
	radius = {num(DOME_R)},
	height = {num(DOME_H)},
	pieces = {{
{chr(10).join(rows)}
	}},
}}

return DustDevilDome
"""
    with open(TABLE, "w", newline="\n") as f:
        f.write(lua)
    print(f"wrote {TABLE}")
