"""
Hailstorm: the gatling gun, for Roblox, and the Luau table that places it.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/vfx/hailstorm_gatling.py -- <out folder> [render] [export]

  render  a still of the gun, <out folder>/hailstorm_gatling.png
  export  <out folder>/Hailstorm.glb (every piece, named) and
          src/ReplicatedStorage/Shared/Tables/HailstormArtTable.luau

The glb is uploaded once as a Model asset (owner account); its id goes in
Shared/Tables/VfxArt.luau MODELS.hailstorm. ArtService loads it into
ReplicatedStorage.Art.hailstorm. BrandController.HailstormArt holds it in the
hands and spins the barrels; WeaponStand shows it on the stand.

Art rules (the user's): flat colours, NO dark outlines, no small particles.
The gun is a prop in plain tones (wood, steel, brass) like Deadeye's rifle.

Frames: grip space like the pistols and the rifle: the hand's
RightGripAttachment at the origin, -Z the muzzle, +Y up (Roblox). Roblox's
importer delivers Blender (x, y, z) as Roblox (-x, z, y) (measured on the
Dust Devil assets), so Roblox -Z (forward) is Blender -Y and Roblox +Y (up)
is Blender +Z; pieces are authored that way. The left hand holds the front
grip, 1.3 studs ahead of the right along the barrels (make_clips.py
hailstorm_shot puts it there).
"""

import bpy
import math
import os
import sys
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
DO_RENDER = "render" in ARGS[1:]
DO_EXPORT = "export" in ARGS[1:]
os.makedirs(OUT, exist_ok=True)
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "HailstormArtTable.luau")

TONES = {
    "wood": (104, 66, 42),
    "steel": (58, 60, 68),
    "dark": (38, 40, 46),
    "brass": (196, 158, 82),
}


def lin(c):
    def ch(v):
        v /= 255
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return (ch(c[0]), ch(c[1]), ch(c[2]))


bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
MAT = {}
for k, v in TONES.items():
    m = bpy.data.materials.new(k)
    m.diffuse_color = (*lin(v), 1.0)
    MAT[k] = m


class Mesh:
    """Collects vertices and faces, then becomes one object centred on its
    bounding box (Roblox centres a mesh on its box, so we do too)."""

    def __init__(self):
        self.v, self.f = [], []

    def box(self, centre, size):
        cx, cy, cz = centre
        sx, sy, sz = (s / 2 for s in size)
        p = [(cx + x * sx, cy + y * sy, cz + z * sz) for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]
        base = len(self.v)
        self.v += [Vector(q) for q in p]
        for a, b, c, d in ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)):
            self.f.append((base + a, base + b, base + c, base + d))

    def tube_y(self, centre, radius, y0, y1, sides=10):
        """A closed cylinder along Blender Y (Roblox Z), from y0 to y1."""
        cx, _, cz = centre
        ring = lambda y: [(cx + radius * math.cos(2 * math.pi * i / sides), y, cz + radius * math.sin(2 * math.pi * i / sides)) for i in range(sides)]
        base = len(self.v)
        for y in (y0, y1):
            self.v += [Vector(p) for p in ring(y)]
        for i in range(sides):
            j = (i + 1) % sides
            self.f.append((base + i, base + j, base + sides + j, base + sides + i))
        for y, flip in ((y0, False), (y1, True)):
            b = len(self.v)
            self.v.append(Vector((cx, y, cz)))
            self.v += [Vector(p) for p in ring(y)]
            for i in range(sides):
                a, c = b + 1 + i, b + 1 + (i + 1) % sides
                self.f.append((b, c, a) if flip else (b, a, c))

    def tube_x(self, centre, radius, x0, x1, sides=12):
        """A closed cylinder along Blender X (Roblox -X), from x0 to x1."""
        _, cy, cz = centre
        ring = lambda x: [(x, cy + radius * math.cos(2 * math.pi * i / sides), cz + radius * math.sin(2 * math.pi * i / sides)) for i in range(sides)]
        base = len(self.v)
        for x in (x0, x1):
            self.v += [Vector(p) for p in ring(x)]
        for i in range(sides):
            j = (i + 1) % sides
            self.f.append((base + i, base + j, base + sides + j, base + sides + i))
        for x, flip in ((x0, False), (x1, True)):
            b = len(self.v)
            self.v.append(Vector((x, cy, cz)))
            self.v += [Vector(p) for p in ring(x)]
            for i in range(sides):
                a, c = b + 1 + i, b + 1 + (i + 1) % sides
                self.f.append((b, c, a) if flip else (b, a, c))

    def build(self, name, tone):
        lo = Vector((min(v.x for v in self.v), min(v.y for v in self.v), min(v.z for v in self.v)))
        hi = Vector((max(v.x for v in self.v), max(v.y for v in self.v), max(v.z for v in self.v)))
        centre = (lo + hi) / 2
        me = bpy.data.meshes.new(name)
        me.from_pydata([tuple(v - centre) for v in self.v], [], self.f)
        me.update()
        me.materials.append(MAT[tone])
        o = bpy.data.objects.new(name, me)
        scene.collection.objects.link(o)
        o.location = centre
        o["centre"] = tuple(centre)
        o["size"] = tuple(hi - lo)
        o["tone"] = tone
        return o


pieces = []  # (object, kind)

# Blender axes, grip space: -Y the muzzle (Roblox -Z), +Z up (Roblox +Y),
# +X the gun's left (Roblox -X).
AXIS_Z = 0.32  # the barrels' axis, above the hand
BARREL_FROM, BARREL_TO = -0.45, -2.75  # along Blender Y
RING_R, BARREL_R = 0.19, 0.065  # six barrels on this circle, this thick

# The body: receiver round the back of the barrels, the shroud ahead of it,
# the crank housing at the back and the ammo box on the left.
body = Mesh()
body.box((0.0, 0.05, AXIS_Z), (0.62, 0.9, 0.62))  # receiver
body.tube_y((0.0, 0, AXIS_Z), 0.3, -0.35, -0.75, sides=16)  # front of the receiver, round
body.box((0.0, 0.62, AXIS_Z + 0.02), (0.34, 0.26, 0.34))  # crank housing at the back
body.box((0.46, -0.05, AXIS_Z - 0.12), (0.36, 0.56, 0.46))  # ammo box on the left
add_body = body.build("gatlingBody", "steel")
pieces.append((add_body, "body"))

# The barrels: six tubes round the axis, one piece (it spins in the game).
barrels = Mesh()
for i in range(6):
    a = 2 * math.pi * i / 6
    barrels.tube_y((RING_R * math.cos(a), 0, AXIS_Z + RING_R * math.sin(a)), BARREL_R, BARREL_FROM, BARREL_TO, sides=8)
barrels.tube_y((0.0, 0, AXIS_Z), 0.05, BARREL_FROM, BARREL_TO + 0.05, sides=8)  # the spindle
pieces.append((barrels.build("gatlingBarrels", "dark"), "barrels"))

# Brass: the clamp rings and the muzzle ring (round, so they don't need to spin).
brass = Mesh()
for y, r, half in ((-1.15, RING_R + BARREL_R + 0.05, 0.07), (-2.0, RING_R + BARREL_R + 0.05, 0.07), (BARREL_TO + 0.06, RING_R + BARREL_R + 0.04, 0.06)):
    brass.tube_y((0.0, 0, AXIS_Z), r, y + half, y - half, sides=16)
brass.tube_x((0.0, 0.66, AXIS_Z + 0.02), 0.08, -0.28, 0.28, sides=10)  # the crank's axle across the back
pieces.append((brass.build("gatlingBrass", "brass"), "brass"))

# Wood: the rear grip (the right hand, at the origin) and the front grip under
# the barrels (the left hand, 1.3 ahead along the barrels).
wood = Mesh()
wood.box((0.0, 0.02, -0.12), (0.2, 0.26, 0.5))  # rear grip
wood.box((0.0, -1.32, AXIS_Z - 0.38), (0.18, 0.22, 0.44))  # front grip
pieces.append((wood.build("gatlingWood", "wood"), "wood"))

MUZZLE = (0.0, BARREL_TO - 0.05, AXIS_Z)  # Blender, grip space
AXIS = (0.0, 0.0, AXIS_Z)  # a point on the barrels' axis


def rbx(v):
    return (-v[0], v[2], v[1])


def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(v):
    return f"Vector3.new({num(v[0])}, {num(v[1])}, {num(v[2])})"


if DO_RENDER:
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x, scene.render.resolution_y = 1200, 700
    scene.view_settings.view_transform = "Standard"
    sh = scene.display.shading
    sh.light, sh.color_type = "STUDIO", "MATERIAL"
    sh.show_object_outline = False  # no ink outlines (user, 2026-12-01)
    world = bpy.data.worlds.new("Sky")
    world.color = lin((150, 200, 232))
    scene.world = world
    cd = bpy.data.cameras.new("Cam")
    cd.lens = 50
    cam = bpy.data.objects.new("Cam", cd)
    scene.collection.objects.link(cam)
    cam.location = (-4.5, -1.0, 2.4)
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = (Vector((0, -1.1, 0.2)) - cam.location).to_track_quat("-Z", "Z")
    scene.camera = cam
    scene.render.filepath = os.path.join(OUT, "hailstorm_gatling.png")
    bpy.ops.render.render(write_still=True)
    print("rendered", scene.render.filepath)

if DO_EXPORT:
    for o in scene.objects:
        o.select_set(False)
    for o, _ in pieces:
        o.select_set(True)
    glb = os.path.join(OUT, "Hailstorm.glb")
    bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_yup=True, export_apply=True)
    print(f"exported {len(pieces)} pieces to {glb}")

    rows = []
    for o, kind in pieces:
        size = o["size"]
        rows.append("\t\t{ " + ", ".join([
            f'name = "{o.name}"', f'kind = "{kind}"', f'tone = "{o["tone"]}"',
            f"at = {vec(rbx(o['centre']))}", f"size = {vec((size[0], size[2], size[1]))}",
        ]) + " },")
    lua = f"""--!strict
--[[
	HailstormArtTable: the pieces of the Hailstorm gatling gun, where each
	sits. GENERATED by tools/vfx/hailstorm_gatling.py (export); don't edit by
	hand, change the script and export again.

	Roblox axes, in studs, grip space (the hand's RightGripAttachment at the
	origin, -Z the muzzle, +Y up). `at` is a piece's centre, `size` its full
	size. The meshes are the Model asset VfxArt.MODELS.hailstorm, one
	MeshPart per piece, named as here. The "barrels" piece spins about the
	barrels' axis: the line through `axis` along Z.
]]

export type Piece = {{ name: string, kind: string, tone: string, at: Vector3, size: Vector3 }}

local HailstormArtTable: {{ pieces: {{ Piece }}, muzzle: Vector3, axis: Vector3 }} = {{
	muzzle = {vec(rbx(MUZZLE))}, -- the middle of the barrels' front end
	axis = {vec(rbx(AXIS))}, -- a point on the barrels' axis
	pieces = {{
{chr(10).join(rows)}
	}},
}}

return HailstormArtTable
"""
    with open(TABLE, "w", newline="\n") as f:
        f.write(lua)
    print("wrote", TABLE)
