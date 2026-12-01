"""
Deadeye: the energy beam's pieces and the sniper rifle, for Roblox, and the
Luau table that places them.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/vfx/deadeye_beam.py -- <out folder> [render] [export]

  render  a still of every piece laid out, <out folder>/deadeye_pieces.png
  export  <out folder>/Deadeye.glb (every piece, named) and
          src/ReplicatedStorage/Shared/Tables/DeadeyeArtTable.luau

The glb is uploaded once as a Model asset (owner account); its id goes in
Shared/Tables/VfxArt.luau MODELS.deadeye. ArtService loads it into
ReplicatedStorage.Art.deadeye. BrandController.DeadeyeArt moves the pieces.

Art rules (the user's): flat colours, every piece one solid tone of three
(light, mid, dark), NO dark outlines (user, 2026-12-01: "i dont really like
the black borders"), light cuts off instead of fading, everything keeps
moving, no small particles.

Frames. Beam pieces are built in the beam's own frame: the muzzle at the
origin, the beam running along Roblox -Z, Roblox +Y up. Pieces that stretch
with the beam (core, spirals) are one stud long, from the muzzle to one stud
out: the game sets Size.Z to the beam's length. The rifle is built in grip
space like the pistols (GunProp): the hand's RightGripAttachment at the
origin, -Z the muzzle, +Y up.

Axes: Roblox's importer delivers Blender (x, y, z) as Roblox (-x, z, y)
(measured on the Dust Devil assets, 2026-12-01). So Roblox -Z (forward) is
Blender -Y and Roblox +Y (up) is Blender +Z; pieces are authored that way.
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
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "DeadeyeArtTable.luau")

THICK = 0.05  # studs between the two faces of a flat piece

# The beam's three tones (the shots' Brass palette) and the rifle's.
TONES = {
    "light": (255, 250, 232),  # white-hot cream
    "mid": (255, 196, 80),  # gold
    "dark": (255, 100, 16),  # hot orange
    "wood": (104, 66, 42),
    "steel": (52, 54, 62),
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

    def quad_strip(self, rows, closed=False):
        """rows: lists of points of equal length; faces between neighbours."""
        base = len(self.v)
        n = len(rows[0])
        for row in rows:
            self.v += [Vector(p) for p in row]
        for r in range(len(rows) - 1):
            for i in range(n if closed else n - 1):
                j = (i + 1) % n
                a, b = base + r * n + i, base + r * n + j
                c, d = base + (r + 1) * n + j, base + (r + 1) * n + i
                self.f.append((a, b, c, d))

    def flat(self, outline, normal):
        """A flat polygon (convex fan from its centre), both faces."""
        centre = sum((Vector(p) for p in outline), Vector()) / len(outline)
        nrm = Vector(normal).normalized()
        for side in (1, -1):
            base = len(self.v)
            shift = nrm * (THICK / 2) * side
            self.v.append(centre + shift)
            self.v += [Vector(p) + shift for p in outline]
            n = len(outline)
            for i in range(n):
                a, b = base + 1 + i, base + 1 + (i + 1) % n
                self.f.append((base, a, b) if side == 1 else (base, b, a))

    def ring_flat(self, inner, outer, normal):
        """A flat band between two closed outlines of equal length, both faces."""
        nrm = Vector(normal).normalized()
        for side in (1, -1):
            shift = nrm * (THICK / 2) * side
            rows = [[Vector(p) + shift for p in outer], [Vector(p) + shift for p in inner]]
            if side == -1:
                rows.reverse()
            self.quad_strip(rows, closed=True)

    def box(self, centre, size):
        cx, cy, cz = centre
        sx, sy, sz = (s / 2 for s in size)
        p = [(cx + x * sx, cy + y * sy, cz + z * sz) for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]
        base = len(self.v)
        self.v += [Vector(q) for q in p]
        for a, b, c, d in ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)):
            self.f.append((base + a, base + b, base + c, base + d))

    def tube_y(self, centre, radius, y0, y1, sides=10):
        """A closed cylinder along Blender Y."""
        cx, _, cz = centre
        ring = lambda y: [(cx + radius * math.cos(2 * math.pi * i / sides), y, cz + radius * math.sin(2 * math.pi * i / sides)) for i in range(sides)]
        self.quad_strip([ring(y0), ring(y1)], closed=True)
        for y, flip in ((y0, False), (y1, True)):
            base = len(self.v)
            self.v.append(Vector((cx, y, cz)))
            self.v += [Vector(p) for p in ring(y)]
            for i in range(sides):
                a, b = base + 1 + i, base + 1 + (i + 1) % sides
                self.f.append((base, b, a) if flip else (base, a, b))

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


pieces = []  # (object, kind, extra fields for the table)


def add(o, kind, **extra):
    pieces.append((o, kind, extra))


# ---------------------------------------------------------------- beam
# Blender -Y is forward (Roblox -Z); the muzzle at the origin.

# Core: a light cylinder, radius 1.2, one stud long (stretched to the beam's length).
m = Mesh()
m.tube_y((0, 0, 0), 1.2, 0.0, -1.0, sides=20)
add(m.build("core", "light"), "core")

# Spirals: two gold bands wound round the core, 12 turns over a 90-stud beam,
# built one stud long (so as squashed: the game stretches them).
TURNS, BEAM_LEN = 12, 90.0
for k in range(2):
    m = Mesh()
    steps = TURNS * 24
    rows_out, rows_in = [], []
    r, w = 1.75, 0.55
    left, right = [], []
    for i in range(steps + 1):
        u = i / steps
        a = 2 * math.pi * TURNS * u + k * math.pi
        y = -u  # along the unit length
        out = Vector((math.cos(a), 0, math.sin(a)))
        p = out * r + Vector((0, y, 0))
        # the band's width runs along the beam (in the stretched beam, w studs)
        left.append(p + Vector((0, w / BEAM_LEN / 2, 0)))
        right.append(p - Vector((0, w / BEAM_LEN / 2, 0)))
    # two faces: outer and inner, a hair apart radially
    for side in (1, -1):
        sh = lambda pts: [Vector((q.x * (1 + side * 0.01), q.y, q.z * (1 + side * 0.01))) for q in pts]
        rows = [sh(left), sh(right)] if side == 1 else [sh(right), sh(left)]
        base = len(m.v)
        n = len(left)
        for row in rows:
            m.v += row
        for i in range(n - 1):
            m.f.append((base + i, base + i + 1, base + n + i + 1, base + n + i))
    add(m.build(f"spiral{k}", "mid"), "spiral", seed=k)

# Shock ring: a flat jagged band facing forward, ridden along the beam.
def jagged(r_in, r_out, spikes, depth, n=None):
    n = n or spikes * 2
    inner, outer = [], []
    for i in range(n):
        a = 2 * math.pi * i / n
        spike = (i % 2 == 0)
        ro = r_out + (depth if spike else 0)
        inner.append((r_in * math.cos(a), 0, r_in * math.sin(a)))
        outer.append((ro * math.cos(a), 0, ro * math.sin(a)))
    return inner, outer

inner, outer = jagged(2.1, 2.7, 12, 0.6)
m = Mesh()
m.ring_flat(inner, outer, (0, -1, 0))
add(m.build("ring", "dark"), "ring")

# Charge sigil at the muzzle: a dark spiked ring and a gold inner ring.
inner, outer = jagged(1.6, 2.1, 8, 1.0)
m = Mesh()
m.ring_flat(inner, outer, (0, -1, 0))
add(m.build("sigil", "dark"), "sigil")
n = 32
inner = [(0.9 * math.cos(2 * math.pi * i / n), 0, 0.9 * math.sin(2 * math.pi * i / n)) for i in range(n)]
outer = [(1.25 * math.cos(2 * math.pi * i / n), 0, 1.25 * math.sin(2 * math.pi * i / n)) for i in range(n)]
m = Mesh()
m.ring_flat(inner, outer, (0, -1, 0))
add(m.build("sigilInner", "mid"), "sigilInner")

# Muzzle flare while the beam runs: a light six-point star over a bigger dark one.
def star(r_out, r_in, points, y=0.0, twist=0.0):
    pts = []
    for i in range(points * 2):
        a = math.pi * i / points + twist
        r = r_out if i % 2 == 0 else r_in
        pts.append((r * math.cos(a), y, r * math.sin(a)))
    return pts

m = Mesh()
m.flat(star(3.6, 1.3, 6), (0, -1, 0))
add(m.build("flare", "light"), "flare")
m = Mesh()
m.flat(star(4.8, 1.8, 6, twist=math.pi / 6), (0, -1, 0))
add(m.build("flareBack", "dark"), "flareBack")

# ---------------------------------------------------------------- rifle
# Grip space, Blender axes: -Y the muzzle, +Z up (Roblox -Z, +Y).
wood, steel, brass = Mesh(), Mesh(), Mesh()
# stock: from the receiver back to the butt, and the pistol grip below
wood.box((0, 0.75, 0.05), (0.26, 0.9, 0.42))  # stock body
wood.box((0, 1.28, 0.02), (0.3, 0.16, 0.62))  # butt plate block
wood.box((0, 0.1, -0.22), (0.2, 0.28, 0.5))  # pistol grip
wood.box((0, -0.85, 0.12), (0.24, 0.9, 0.2))  # fore-end under the barrel
# steel: receiver, barrel, scope, magazine, bolt
steel.box((0, -0.1, 0.22), (0.26, 0.8, 0.3))  # receiver
steel.tube_y((0, 0, 0.24), 0.085, -0.5, -3.05, sides=10)  # barrel
steel.tube_y((0, 0, 0.56), 0.12, -0.15, -1.35, sides=10)  # scope tube
steel.tube_y((0, 0, 0.56), 0.17, -1.2, -1.45, sides=10)  # scope bell (objective)
steel.box((0, -0.3, -0.12), (0.16, 0.22, 0.42))  # magazine
steel.box((-0.2, 0.1, 0.28), (0.18, 0.06, 0.06))  # bolt handle, on the right (Blender -X is Roblox +X)
# brass: muzzle brake, scope rings, trigger guard
brass.tube_y((0, 0, 0.24), 0.14, -3.0, -3.28, sides=10)  # muzzle brake
brass.box((0, -0.35, 0.42), (0.22, 0.08, 0.22))  # scope ring
brass.box((0, -1.05, 0.42), (0.22, 0.08, 0.22))  # scope ring
brass.box((0, 0.22, -0.02), (0.06, 0.2, 0.06))  # trigger guard
add(wood.build("rifleWood", "wood"), "rifle")
add(steel.build("rifleSteel", "steel"), "rifle")
add(brass.build("rifleBrass", "brass"), "rifle")
MUZZLE = (0.0, -3.28, 0.24)  # Blender, grip space


def rbx(v):
    return (-v[0], v[2], v[1])


def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(v):
    return f"Vector3.new({num(v[0])}, {num(v[1])}, {num(v[2])})"


if DO_RENDER:
    # Lay the pieces out side by side and take one flat-shaded still.
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x, scene.render.resolution_y = 1600, 700
    scene.view_settings.view_transform = "Standard"
    sh = scene.display.shading
    sh.light, sh.color_type = "FLAT", "MATERIAL"
    sh.show_object_outline = False  # no ink outlines (user, 2026-12-01: "i dont really like the black borders")
    world = bpy.data.worlds.new("Sky")
    world.color = lin((150, 200, 232))
    scene.world = world
    x = 0.0
    for o, kind, _ in pieces:
        size = o["size"]
        if kind in ("core", "spiral"):
            o.scale = (1, 12, 1)  # stretched a little so they read
        o.location = Vector((x + size[0] / 2, 0, 0))
        x += max(size[0], 1.0) + 1.5
    cd = bpy.data.cameras.new("Cam")
    cd.type = "ORTHO"
    cd.ortho_scale = x + 2
    cam = bpy.data.objects.new("Cam", cd)
    scene.collection.objects.link(cam)
    cam.location = (x / 2, 30, 6)
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = (Vector((x / 2, 0, 0)) - cam.location).to_track_quat("-Z", "Z")
    scene.camera = cam
    scene.render.filepath = os.path.join(OUT, "deadeye_pieces.png")
    bpy.ops.render.render(write_still=True)
    print("rendered", scene.render.filepath)

if DO_EXPORT:
    for o in scene.objects:
        o.select_set(False)
    for o, kind, _ in pieces:
        o.scale = (1, 1, 1)
        o.location = Vector(o["centre"])  # back at its own place (render lays them out)
        o.select_set(True)
    glb = os.path.join(OUT, "Deadeye.glb")
    bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_yup=True, export_apply=True)
    print(f"exported {len(pieces)} pieces to {glb}")

    rows = []
    for o, kind, extra in pieces:
        size = o["size"]
        fields = [f'name = "{o.name}"', f'kind = "{kind}"', f'tone = "{o["tone"]}"',
                  f"at = {vec(rbx(o['centre']))}", f"size = {vec((size[0], size[2], size[1]))}"]
        for k, v in extra.items():
            fields.append(f"{k} = {v}")
        rows.append("\t\t{ " + ", ".join(fields) + " },")
    lua = f"""--!strict
--[[
	DeadeyeArtTable: the pieces of the Deadeye beam and the sniper rifle, where
	each sits. GENERATED by tools/vfx/deadeye_beam.py (export); don't edit by
	hand, change the script and export again.

	Roblox axes, in studs. Beam pieces are in the beam's frame (the muzzle at
	the origin, the beam along -Z, +Y up); `core` and `spiral` are one stud
	long and are stretched to the beam's length. Rifle pieces are in grip
	space (the hand's RightGripAttachment at the origin, -Z the muzzle, +Y
	up). `at` is a piece's centre, `size` its full size. The meshes are the
	Model asset VfxArt.MODELS.deadeye, one MeshPart per piece, named as here.
]]

export type Piece = {{ name: string, kind: string, tone: string, at: Vector3, size: Vector3, seed: number? }}

local DeadeyeArtTable: {{ pieces: {{ Piece }}, muzzle: Vector3 }} = {{
	-- the rifle's muzzle in grip space
	muzzle = {vec(rbx(MUZZLE))},
	pieces = {{
{chr(10).join(rows)}
	}},
}}

return DeadeyeArtTable
"""
    with open(TABLE, "w", newline="\n") as f:
        f.write(lua)
    print("wrote", TABLE)
