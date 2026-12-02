"""
The 2026-12-01 Legendaries' props, for Roblox, and the Luau table that
places them: Ghost Train's locomotive (with its tender) and Sheriff's Star.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/vfx/legendary_props.py -- <out folder> [render] [export]

  render  stills: <out>/ghost_train.png, <out>/sheriff_star.png
  export  <out>/GhostTrain.glb and <out>/SheriffStar.glb (every piece, named)
          and src/ReplicatedStorage/Shared/Tables/LegendaryArtTable.luau

Each glb is uploaded once as a Model asset (owner account); the ids go in
Shared/Tables/VfxArt.luau MODELS.ghostTrain and MODELS.sheriffStar, and
ArtService loads them into ReplicatedStorage.Art.<key>.

Art rules (the user's): flat colours, NO dark outlines, shape before detail
(the Giant Scorpion is the bar: a strong silhouette, oversized features).
The game colours every piece (BrandController GhostTrainArt, SheriffStarArt):
the train is a ghost, see-through teal with glowing trim; the star is gold
with glowing tips.

Pieces are authored in ROBLOX axes (studs, -Z ahead, +Y up, +X right) and
turned into Blender's on the way out: Roblox's importer delivers Blender
(x, y, z) as Roblox (-x, z, y) (measured on the Dust Devil assets), so a
Roblox point (X, Y, Z) is written as Blender (-X, Z, Y).

  Ghost Train: the cowcatcher's nose at z 0, the train running back along +Z
  to z 30 (Tables.Brands GhostTrain.trainLength), the rails at y 0, centred
  on x 0. Wheels are separate pieces so the game spins each about its axle
  (along X through its centre).
  Sheriff's Star: lying flat (thrown like a saw blade, spinning about Y),
  centred on the origin, 7 studs across its ball tips.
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
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "LegendaryArtTable.luau")

# Review colours only (the game sets its own per piece).
TONES = {
    "ghost": (54, 196, 170),
    "glow": (190, 255, 236),
    "dark": (22, 92, 88),
    "eye": (255, 250, 200),
    "gold": (246, 190, 64),
    "bright": (255, 236, 150),
    "bronze": (176, 112, 40),
    "core": (255, 255, 240),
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


def to_blender(p):
    return Vector((-p[0], p[2], p[1]))


class Mesh:
    """Vertices (Roblox axes) and faces; becomes one object centred on its
    bounding box (Roblox centres a MeshPart on its box, so we do too)."""

    def __init__(self):
        self.v, self.f = [], []

    def quad_ring(self, rings, closed=True, cap0=True, cap1=True):
        """Faces between consecutive rings of equal length (each a list of
        points), optionally capped with a fan at either end."""
        n = len(rings[0])
        base = len(self.v)
        for ring in rings:
            self.v += [Vector(p) for p in ring]
        for r in range(len(rings) - 1):
            for i in range(n if closed else n - 1):
                j = (i + 1) % n
                a, b = base + r * n + i, base + r * n + j
                c, d = base + (r + 1) * n + j, base + (r + 1) * n + i
                self.f.append((a, b, c, d))
        for ring_index, flip, on in ((0, True, cap0), (len(rings) - 1, False, cap1)):
            if not on:
                continue
            ring = rings[ring_index]
            centre = [sum(p[k] for p in ring) / n for k in range(3)]
            c = len(self.v)
            self.v.append(Vector(centre))
            for i in range(n):
                a = base + ring_index * n + i
                b = base + ring_index * n + (i + 1) % n
                self.f.append((c, b, a) if flip else (c, a, b))

    def box(self, centre, size):
        cx, cy, cz = centre
        sx, sy, sz = (s / 2 for s in size)
        bottom = [(cx - sx, cy - sy, cz - sz), (cx + sx, cy - sy, cz - sz), (cx + sx, cy - sy, cz + sz), (cx - sx, cy - sy, cz + sz)]
        top = [(x, cy + sy, z) for x, _, z in bottom]
        self.quad_ring([bottom, top])

    def wedge(self, base_centre, half_x, z0, z1, h0, h1, y0=0.0):
        """A box along Z whose height goes from h0 (at z0) to h1 (at z1)."""
        cx = base_centre
        bottom = [(cx - half_x, y0, z0), (cx + half_x, y0, z0), (cx + half_x, y0, z1), (cx - half_x, y0, z1)]
        top = [(cx - half_x, y0 + h0, z0), (cx + half_x, y0 + h0, z0), (cx + half_x, y0 + h1, z1), (cx - half_x, y0 + h1, z1)]
        self.quad_ring([bottom, top])

    def tube(self, axis, centre, radius, a0, a1, sides=16, r1=None, cap0=True, cap1=True):
        """A cylinder (or cone, ending at radius r1) along Roblox X, Y or Z
        through `centre`, from a0 to a1 on that axis."""
        r1 = radius if r1 is None else r1
        rings = []
        for a, r in ((a0, radius), (a1, r1)):
            ring = []
            for i in range(sides):
                t = 2 * math.pi * i / sides
                u, w = r * math.cos(t), r * math.sin(t)
                if axis == "x":
                    ring.append((a, centre[1] + u, centre[2] + w))
                elif axis == "y":
                    ring.append((centre[0] + u, a, centre[2] + w))
                else:
                    ring.append((centre[0] + u, centre[1] + w, a))
            rings.append(ring)
        self.quad_ring(rings, cap0=cap0, cap1=cap1)

    def sphere(self, centre, radius, rings=8, sides=12, squash=1.0):
        cx, cy, cz = centre
        lat = []
        for r in range(1, rings):
            phi = math.pi * r / rings
            y = cy + radius * math.cos(phi) * squash
            rr = radius * math.sin(phi)
            lat.append([(cx + rr * math.cos(2 * math.pi * i / sides), y, cz + rr * math.sin(2 * math.pi * i / sides)) for i in range(sides)])
        self.quad_ring(lat[::-1], cap0=True, cap1=True)

    def build(self, name, tone):
        lo = Vector((min(v.x for v in self.v), min(v.y for v in self.v), min(v.z for v in self.v)))
        hi = Vector((max(v.x for v in self.v), max(v.y for v in self.v), max(v.z for v in self.v)))
        centre = (lo + hi) / 2
        me = bpy.data.meshes.new(name)
        me.from_pydata([tuple(to_blender(v - centre)) for v in self.v], [], self.f)
        me.validate()
        me.update()
        me.materials.append(MAT[tone])
        o = bpy.data.objects.new(name, me)
        scene.collection.objects.link(o)
        o.location = to_blender(centre)
        o.color = (*lin(TONES[tone]), 1.0)
        o["centre"] = tuple(centre)  # Roblox axes
        o["size"] = tuple(hi - lo)
        o["tone"] = tone
        return o


# --- Ghost Train ---------------------------------------------------------------
# A big anime locomotive: low cowcatcher, fat boiler, flared stack, tall cab,
# huge driving wheels, and a ghost face on the smokebox door.
train = []  # (object, kind)

BOILER_Y, BOILER_R = 5.6, 2.7
body = Mesh()
body.tube("z", (0, BOILER_Y, 0), BOILER_R, 3.4, 14.5, sides=20)  # the boiler
body.tube("z", (0, BOILER_Y, 0), BOILER_R + 0.35, 1.6, 3.6, sides=20)  # the smokebox, a little fatter
body.box((0, 2.35, 15.0), (5.2, 1.7, 28.0))  # the frame under it all
body.box((0, 7.2, 17.8), (7.6, 8.4, 6.4))  # the cab
body.box((0, 5.2, 25.6), (7.0, 6.0, 8.6))  # the tender
body.box((0, 8.6, 25.6), (6.2, 0.9, 7.6))  # the tender's coal heap, stepped
body.box((0, 9.3, 26.0), (4.6, 0.8, 5.6))
train.append((body.build("trainBody", "ghost"), "body"))

trim = Mesh()
# the flared smokestack: narrow at the boiler, wide at the top, a lip
trim.tube("y", (0, 0, 4.6), 0.95, BOILER_Y + 1.8, BOILER_Y + 5.4, sides=16, r1=1.75)
trim.tube("y", (0, 0, 4.6), 1.95, BOILER_Y + 5.4, BOILER_Y + 6.0, sides=16)
trim.sphere((0, BOILER_Y + BOILER_R - 0.1, 9.4), 1.25, squash=0.9)  # the steam dome
trim.tube("y", (0, 0, 12.4), 0.45, BOILER_Y + 2.4, BOILER_Y + 3.6, sides=10, r1=0.6)  # the whistle
for z in (5.6, 8.0, 11.2, 14.0):
    trim.tube("z", (0, BOILER_Y, 0), BOILER_R + 0.12, z - 0.22, z + 0.22, sides=20)  # boiler bands
trim.tube("z", (0, BOILER_Y, 0), BOILER_R + 0.5, 1.35, 1.75, sides=20)  # the smokebox door's rim
trim.box((0, 11.75, 17.6), (8.6, 0.6, 7.8))  # the cab roof, overhanging
trim.box((-4.15, 3.35, 9.0), (0.5, 0.35, 12.0))  # running boards, both sides
trim.box((4.15, 3.35, 9.0), (0.5, 0.35, 12.0))
trim.box((0, 8.4, 29.95), (7.2, 0.5, 0.3))  # the tender's top edge at the back
train.append((trim.build("trainTrim", "glow"), "trim"))

catcher = Mesh()
# the cowcatcher: slatted bars raking back from a point at the rails
for i, x in enumerate((-2.4, -1.4, -0.45, 0.45, 1.4, 2.4)):
    reach = 3.4 - 0.25 * abs(x)
    catcher.box((x, 1.5, 1.9 - reach / 2 + 0.1), (0.35, 0.35, reach))
catcher.wedge(0.0, 2.9, -1.6, 2.2, 0.4, 3.2, y0=0.2)  # the raked plate behind the bars
catcher.box((0, 3.0, 1.6), (6.8, 0.6, 0.6))  # the buffer beam
train.append((catcher.build("trainCatcher", "dark"), "catcher"))

eyes = Mesh()
# the ghost face on the smokebox door: two slanted eyes and a grin
for side in (-1, 1):
    cx = side * 1.05
    eye = [(cx - 0.75 * side, BOILER_Y + 0.75, 1.3), (cx + 0.55 * side, BOILER_Y + 1.15, 1.3), (cx + 0.6 * side, BOILER_Y + 0.35, 1.3), (cx - 0.45 * side, BOILER_Y + 0.15, 1.3)]
    back = [(x, y, z + 0.35) for x, y, z in eye]
    if side < 0:
        eye, back = eye[::-1], back[::-1]
    eyes.quad_ring([eye, back])
grin = [(-1.4, BOILER_Y - 0.9, 1.3), (1.4, BOILER_Y - 0.9, 1.3), (0.9, BOILER_Y - 1.6, 1.3), (-0.9, BOILER_Y - 1.6, 1.3)]
eyes.quad_ring([grin, [(x, y, z + 0.35) for x, y, z in grin]])
train.append((eyes.build("trainEyes", "eye"), "eyes"))

lamp = Mesh()
lamp.tube("z", (0, BOILER_Y + BOILER_R + 0.9, 2.6), 0.75, 1.9, 3.2, sides=14)  # the headlamp up front
train.append((lamp.build("trainLamp", "eye"), "lamp"))

WHEELS = []
for z, r in ((6.2, 2.0), (10.6, 2.0), (15.0, 2.0), (22.8, 1.2), (28.4, 1.2)):
    for side in (-1, 1):
        WHEELS.append((side * 3.35, r, z, r))
for index, (x, y, z, r) in enumerate(WHEELS):
    w = Mesh()
    w.tube("x", (0, y, z), r, x - 0.3, x + 0.3, sides=18)  # the tyre and web
    w.tube("x", (0, y, z), r * 0.3, x - 0.45, x + 0.45, sides=10)  # the hub, proud
    # spokes: thin crossed bars through the hub, standing proud of the outer face so the spin reads
    out = x + (0.34 if x > 0 else -0.34)
    w.box((out, y, z), (0.14, 2 * r * 0.86, 0.32))
    w.box((out, y, z), (0.14, 0.32, 2 * r * 0.86))
    train.append((w.build(f"trainWheel{index + 1}", "dark"), "wheel"))

# a rod joining the big wheels on each side (it rides the wheels in the game)
for side in (-1, 1):
    rod = Mesh()
    rod.box((side * 3.85, 2.0, 10.6), (0.25, 0.45, 9.6))
    train.append((rod.build("trainRod" + ("Right" if side > 0 else "Left"), "glow"), "rod"))

NOSE = (0.0, 1.5, -1.6)  # the front of the cowcatcher (its raked plate)
STACK = (0.0, BOILER_Y + 6.0, 4.6)  # the top of the smokestack, where the ghost smoke pours out
WHISTLE = (0.0, BOILER_Y + 3.6, 12.4)
LAMP = (0.0, BOILER_Y + BOILER_R + 0.9, 1.9)


# --- Sheriff's Star ------------------------------------------------------------
# Six points with balls on the tips, faceted (each point a raised ridge), a
# raised ring round a domed core. Lying flat in XZ, thickness along Y.
star = []
POINTS, OUTER, INNER, THICK = 6, 2.95, 1.45, 0.55

blade = Mesh()
for k in range(POINTS):
    a = 2 * math.pi * k / POINTS
    l = a - math.pi / POINTS
    r = a + math.pi / POINTS
    tip = (OUTER * math.sin(a), 0, -OUTER * math.cos(a))
    left = (INNER * math.sin(l), 0, -INNER * math.cos(l))
    right = (INNER * math.sin(r), 0, -INNER * math.cos(r))
    ridge_top = (0.0, THICK / 2, 0.0)
    ridge_bot = (0.0, -THICK / 2, 0.0)
    base = len(blade.v)
    blade.v += [Vector(p) for p in (tip, left, right, ridge_top, ridge_bot)]
    # top facets: tip-left-centre and tip-centre-right; bottom the same, flipped
    blade.f += [(base + 0, base + 3, base + 1), (base + 0, base + 2, base + 3),
                (base + 0, base + 1, base + 4), (base + 0, base + 4, base + 2)]
star.append((blade.build("starBlade", "gold"), "blade"))

balls = Mesh()
for k in range(POINTS):
    a = 2 * math.pi * k / POINTS
    balls.sphere((OUTER * 1.08 * math.sin(a), 0, -OUTER * 1.08 * math.cos(a)), 0.42, rings=8, sides=12)
star.append((balls.build("starBalls", "bright"), "balls"))

ring = Mesh()
ring.tube("y", (0, 0, 0), 1.25, -0.42, 0.42, sides=24)
star.append((ring.build("starRing", "bronze"), "ring"))

core = Mesh()
core.sphere((0, 0, 0), 0.95, rings=8, sides=20, squash=0.62)
star.append((core.build("starCore", "core"), "core"))


# --- review renders and export -------------------------------------------------

def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(v):
    return f"Vector3.new({num(v[0])}, {num(v[1])}, {num(v[2])})"


def render(objects, name, eye, target, lens=40):
    for o in scene.objects:
        o.hide_render = o not in objects and o.type == "MESH"
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x, scene.render.resolution_y = 1200, 700
    scene.view_settings.view_transform = "Standard"
    sh = scene.display.shading
    sh.light, sh.color_type = "STUDIO", "OBJECT"
    sh.show_object_outline = False  # no ink outlines (user, 2026-12-01)
    world = bpy.data.worlds.get("Sky") or bpy.data.worlds.new("Sky")
    world.color = lin((150, 200, 232))
    scene.world = world
    cam = scene.objects.get("Cam")
    if cam is None:
        cd = bpy.data.cameras.new("Cam")
        cam = bpy.data.objects.new("Cam", cd)
        scene.collection.objects.link(cam)
    cam.data.lens = lens
    cam.location = to_blender(eye)
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = (to_blender(target) - cam.location).to_track_quat("-Z", "Z")
    scene.camera = cam
    scene.render.filepath = os.path.join(OUT, name)
    bpy.ops.render.render(write_still=True)
    print("rendered", scene.render.filepath)


if DO_RENDER:
    t = [o for o, _ in train]
    render(t, "ghost_train.png", (-26.0, 12.0, -16.0), (0.0, 5.0, 12.0))
    render(t, "ghost_train_front.png", (-9.0, 7.0, -20.0), (0.0, 5.5, 4.0))
    s = [o for o, _ in star]
    render(s, "sheriff_star.png", (-4.0, 6.5, -6.0), (0.0, 0.0, 0.0), lens=50)


def export(pieces, glb_name):
    for o in scene.objects:
        o.select_set(False)
    for o, _ in pieces:
        o.select_set(True)
    glb = os.path.join(OUT, glb_name)
    bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_yup=True, export_apply=True)
    print(f"exported {len(pieces)} pieces to {glb}")


def rows(pieces):
    out = []
    for o, kind in pieces:
        out.append("\t\t\t{ " + ", ".join([
            f'name = "{o.name}"', f'kind = "{kind}"', f'tone = "{o["tone"]}"',
            f"at = {vec(o['centre'])}", f"size = {vec(o['size'])}",
        ]) + " },")
    return "\n".join(out)


if DO_EXPORT:
    export(train, "GhostTrain.glb")
    export(star, "SheriffStar.glb")
    lua = f"""--!strict
--[[
	LegendaryArtTable: the pieces of the 2026-12-01 Legendaries' props, where
	each sits. GENERATED by tools/vfx/legendary_props.py (export); don't edit
	by hand, change the script and export again.

	Roblox axes, in studs. `at` is a piece's centre, `size` its full size.
	The meshes are the Model assets VfxArt.MODELS.ghostTrain and
	VfxArt.MODELS.sheriffStar, one MeshPart per piece, named as here.

	ghostTrain: the cowcatcher's nose at z -1.6 (`nose`), running back along +Z
	to z 30, the rails at y 0, centred on x 0; it travels toward -Z. Each
	"wheel" turns about its own centre along X; each "rod" rides the big
	wheels round. `stack` is the smokestack's top, `whistle` and `lamp`.
	sheriffStar: lying flat, centred on the origin, spun about Y.
]]

export type Piece = {{ name: string, kind: string, tone: string, at: Vector3, size: Vector3 }}

local LegendaryArtTable = {{
	ghostTrain = {{
		nose = {vec(NOSE)},
		stack = {vec(STACK)},
		whistle = {vec(WHISTLE)},
		lamp = {vec(LAMP)},
		length = 30,
		pieces = {{
{rows(train)}
		}} :: {{ Piece }},
	}},
	sheriffStar = {{
		radius = {num(OUTER * 1.08 + 0.42)}, -- to the outside of the ball tips
		pieces = {{
{rows(star)}
		}} :: {{ Piece }},
	}},
}}

return LegendaryArtTable
"""
    with open(TABLE, "w", newline="\n") as f:
        f.write(lua)
    print("wrote", TABLE)
