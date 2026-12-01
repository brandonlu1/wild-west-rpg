"""
The caravan wagon (user, 2026-12-01: "lets make a caravan asset. it will be
one of those 'wild west caravan' carts ... the caravan will be pulled by 2
horses"). A covered freight wagon of the Conestoga kind: a boat-shaped blue
bed whose ends rise, red running gear, a canvas bonnet on wooden bows, a
driver's bench, a water barrel and a toolbox, big spoked rear wheels and
smaller front ones.

The hitch end (the wagon side of the harness) is part of this asset:
  FrontGear   front axle, bolster, hounds and the tongue (pole) that runs
              forward between the two horses; it turns about the kingpin
  Doubletree  the evener bar on the tongue, just ahead of the front wheels
  Singletree  one per horse (the game clones it), hung from the doubletree
              ends; each horse's two traces run to its ends
  NeckYoke    across the tongue tip, hung from both horses' collars
The horse end (collar, hames, pad, breeching, blinker bridle) is
tools/caravan/horse.py's Harness.glb; the game draws the traces and reins.

Frames (Roblox axes: x right, y up, -z ahead; ground at y 0):
  wagon  the bed: origin on the ground under the middle of the bed
  gear   the front gear: origin on the ground under the kingpin, facing
         where the tongue points
  wheel  each wheel is built at the origin, axle along x
The team stands in the gear frame: horse origins at (+-TEAM_X, 0, TEAM_Z).

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/caravan/wagon.py -- <out folder> [render] [export]
  export writes <out folder>/Caravan.glb and src/ReplicatedStorage/Shared/Tables/CaravanMesh.luau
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
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "CaravanMesh.luau")


def to_blender(p):
    return Vector((-p[0], p[2], p[1]))


def to_roblox(v):
    return (-v[0], v[2], v[1])


# ---------------------------------------------------------------- layout (studs)
KINGPIN_Z = -3.9          # wagon frame
REAR_AXLE_Z = 3.9
REAR_R = 2.4              # rear wheel radius
FRONT_R = 1.9
WHEEL_X = 2.55            # wheel centre plane, either side
BED_BOTTOM = 3.05
BED_FLOOR = 3.25
BED_TOP = 5.25            # the side's top mid-bed; the ends rise
BED_RISE = 0.45
BED_HALF_FLOOR = 5.1      # floor length / 2
BED_HALF_TOP = 6.0        # top length / 2 (the ends lean out)
BED_X_FLOOR = 1.9
BED_X_TOP = 2.15
BONNET_TOP = 9.9
BENCH = Vector((0, 6.05, -5.35))     # the driver's hips (wagon frame)
TONGUE_TIP = Vector((0, 3.95, -9.4))  # gear frame
DOUBLETREE = Vector((0, 2.55, -2.35))
SINGLETREE_X = 1.55
SINGLETREE = Vector((SINGLETREE_X, 2.55, -2.5))  # right one; mirror x
SINGLETREE_HALF = 0.85
NECK_YOKE = Vector((0, 3.75, -8.95))
TEAM_X = 1.55
TEAM_Z = -6.6             # horse origins in the gear frame

BLUE = (58, 92, 142)
RED = (152, 54, 38)
CANVAS = (232, 224, 204)
WOOD = (142, 102, 62)
DARK_WOOD = (92, 64, 40)
IRON = (62, 60, 58)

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
world = bpy.data.worlds.new("Sky")
world.color = (0.55, 0.62, 0.72)
scene.world = world
PLAIN = bpy.data.materials.new("Plain")

PIECES = {}  # name -> {obj, frame}


def piece(name, frame, rgb, build):
    bm = bmesh.new()
    build(bm)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(obj)
    obj.data.materials.append(PLAIN)
    obj.color = (*(c / 255 for c in rgb), 1)
    PIECES[name] = {"obj": obj, "frame": frame}
    return obj


# ---------------------------------------------------------------- primitives (Roblox axes)
def quad_box(bm, corners):
    """A hexahedron from 8 corners: bottom 4 then top 4, both counter-clockwise from above."""
    v = [bm.verts.new(to_blender(Vector(c))) for c in corners]
    for f in ((0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)):
        bm.faces.new([v[i] for i in f])


def box(bm, centre, size, rot=Matrix.Identity(3)):
    c = Vector(centre)
    hx, hy, hz = size[0] / 2, size[1] / 2, size[2] / 2
    pts = []
    for y in (-hy, hy):
        for x, z in ((-hx, -hz), (hx, -hz), (hx, hz), (-hx, hz)):
            pts.append(c + rot @ Vector((x, y, z)))
    quad_box(bm, pts)


def beam(bm, a, b, w, h, up=(0, 1, 0)):
    """A square-ish timber from a to b, w across and h tall."""
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    u = Vector(up)
    side = d.cross(u).normalized()
    upv = side.cross(d).normalized()
    pts = []
    for y in (-h / 2, h / 2):
        for p, s in ((a, -1), (a, 1), (b, 1), (b, -1)):
            pts.append(p + side * (s * w / 2) + upv * y)
    quad_box(bm, pts)


def rod(bm, a, b, r, n=10):
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    ref = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
    u = d.cross(ref).normalized()
    w = d.cross(u).normalized()
    ra = [bm.verts.new(to_blender(a + (u * math.cos(2 * math.pi * k / n) + w * math.sin(2 * math.pi * k / n)) * r)) for k in range(n)]
    rb = [bm.verts.new(to_blender(b + (u * math.cos(2 * math.pi * k / n) + w * math.sin(2 * math.pi * k / n)) * r)) for k in range(n)]
    for k in range(n):
        bm.faces.new((ra[k], ra[(k + 1) % n], rb[(k + 1) % n], rb[k]))
    bm.faces.new(list(reversed(ra)))
    bm.faces.new(rb)


def tube_path(bm, pts, r, n=8):
    for a, b in zip(pts, pts[1:]):
        rod(bm, a, b, r, n)


def annulus(bm, centre, axis_x_radius_out, radius_in, half_width, n=40):
    """A ring about the x axis: outer and inner radius, half width along x."""
    c = Vector(centre)
    rings = []
    for k in range(n):
        th = 2 * math.pi * k / n
        dy, dz = math.cos(th), math.sin(th)
        rings.append([bm.verts.new(to_blender(c + Vector((x, dy * r, dz * r)))) for x, r in (
            (-half_width, axis_x_radius_out), (half_width, axis_x_radius_out), (half_width, radius_in), (-half_width, radius_in))])
    for k in range(n):
        a, b = rings[k], rings[(k + 1) % n]
        for i in range(4):
            bm.faces.new((a[i], a[(i + 1) % 4], b[(i + 1) % 4], b[i]))


def cylinder_x(bm, centre, r, half_width, n=16):
    rod(bm, Vector(centre) - Vector((half_width, 0, 0)), Vector(centre) + Vector((half_width, 0, 0)), r, n)


# ---------------------------------------------------------------- the bed (wagon frame)
def bed_side_top(z):
    """The bed side's top height at z: it rises toward both ends."""
    t = min(abs(z) / BED_HALF_TOP, 1.0)
    return BED_TOP + BED_RISE * t ** 2


def bed(bm):
    # The floor, the two sides (leaning out) and two ends (leaning out),
    # each a board 0.14 thick, painted.
    th = 0.14
    zf, zt = BED_HALF_FLOOR, BED_HALF_TOP
    xf, xt = BED_X_FLOOR, BED_X_TOP
    box(bm, (0, (BED_BOTTOM + BED_FLOOR) / 2, 0), (2 * xf + 0.1, BED_FLOOR - BED_BOTTOM, 2 * zf + 0.1))
    n = 12
    for s in (-1, 1):
        # The side is a strip of quads following the rising top line.
        for k in range(n):
            za = -zf + 2 * zf * k / n
            zb = -zf + 2 * zf * (k + 1) / n
            ta = -zt + 2 * zt * k / n
            tb = -zt + 2 * zt * (k + 1) / n
            inner = [(s * xf, BED_BOTTOM, za), (s * xf, BED_BOTTOM, zb), (s * xt, bed_side_top(tb), tb), (s * xt, bed_side_top(ta), ta)]
            outer = [(x + s * th, y, z) for x, y, z in inner]
            quad_box(bm, [inner[0], outer[0], outer[1], inner[1], inner[3], outer[3], outer[2], inner[2]])
    for e in (-1, 1):
        lo = [(-xf, BED_BOTTOM, e * zf), (xf, BED_BOTTOM, e * zf)]
        hi = [(xt, bed_side_top(zt), e * zt), (-xt, bed_side_top(zt), e * zt)]
        out = Vector((0, 0, e * th))
        quad_box(bm, [lo[0], lo[1], Vector(lo[1]) + out, Vector(lo[0]) + out, hi[1], hi[0], Vector(hi[0]) + out, Vector(hi[1]) + out])


def rails(bm):
    # Top rails along both sides and both ends, and upright stakes.
    n = 12
    for s in (-1, 1):
        pts = [(s * (BED_X_TOP + 0.07), bed_side_top(z) + 0.06, z) for z in [(-BED_HALF_TOP + 2 * BED_HALF_TOP * k / n) for k in range(n + 1)]]
        for a, b in zip(pts, pts[1:]):
            beam(bm, a, b, 0.22, 0.14)
        for k in range(1, 8):
            zt = -BED_HALF_TOP + 2 * BED_HALF_TOP * k / 8
            zf = zt * BED_HALF_FLOOR / BED_HALF_TOP
            beam(bm, (s * (BED_X_FLOOR + 0.16), BED_BOTTOM - 0.05, zf), (s * (BED_X_TOP + 0.16), bed_side_top(zt), zt), 0.12, 0.16, up=(0, 0, 1))
    for e in (-1, 1):
        y = bed_side_top(BED_HALF_TOP) + 0.06
        beam(bm, (-BED_X_TOP, y, e * (BED_HALF_TOP + 0.08)), (BED_X_TOP, y, e * (BED_HALF_TOP + 0.08)), 0.18, 0.14)
    # The bolsters the bed rests on, over each axle.
    for z, y in ((KINGPIN_Z, FRONT_R + 0.55), (REAR_AXLE_Z, REAR_R + 0.35)):
        box(bm, (0, (y + BED_BOTTOM) / 2, z), (2 * BED_X_FLOOR + 0.6, BED_BOTTOM - y, 0.4))


BOW_ZS = [-5.5, -3.4, -1.15, 1.15, 3.4, 5.5]


def bow_curve(z, inset=0.0, n=16):
    """A bonnet bow at z: an arch from one side rail over to the other. The
    end bows lean out (z pushed further at the top)."""
    base_y = bed_side_top(z) + 0.1
    lean = 0.0 if abs(z) < 5 else math.copysign(0.9, z)
    pts = []
    for k in range(n + 1):
        a = math.pi * k / n
        x = math.cos(a) * (BED_X_TOP + 0.15 - inset)
        t = math.sin(a)
        y = base_y + (BONNET_TOP - base_y - inset) * (t ** 0.75)
        pts.append(Vector((x, y, z + lean * t)))
    return pts


def bows(bm):
    for z in BOW_ZS:
        tube_path(bm, bow_curve(z, inset=0.08), 0.06, n=6)


def canvas(bm):
    # The bonnet: a shell over the bows, sagging a little between them, open
    # at both ends with a rolled hem. Outer and inner skins so it reads from
    # inside too.
    stations = []
    zs = []
    for i in range(len(BOW_ZS) - 1):
        a, b = BOW_ZS[i], BOW_ZS[i + 1]
        for k in range(4):
            zs.append((a + (b - a) * k / 4, k / 4))
    zs.append((BOW_ZS[-1], 0.0))
    for z, f in zs:
        sag = 0.12 * math.sin(math.pi * f)
        curve = bow_curve(z)
        stations.append([p - Vector((p.x, p.y - bed_side_top(z), 0)).normalized() * sag if p.y > bed_side_top(z) + 0.3 else p for p in curve])
    th = 0.05
    outer = [[bm.verts.new(to_blender(p)) for p in row] for row in stations]
    inner = [[bm.verts.new(to_blender(p - (p - Vector((0, bed_side_top(p.z), p.z))).normalized() * th)) for p in row] for row in stations]
    n = len(stations[0])
    for i in range(len(stations) - 1):
        for k in range(n - 1):
            bm.faces.new((outer[i][k], outer[i][k + 1], outer[i + 1][k + 1], outer[i + 1][k]))
            bm.faces.new((inner[i + 1][k], inner[i + 1][k + 1], inner[i][k + 1], inner[i][k]))
    for i in (0, len(stations) - 1):
        for k in range(n - 1):
            bm.faces.new((outer[i][k], inner[i][k], inner[i][k + 1], outer[i][k + 1]))
    for k in (0, n - 1):
        for i in range(len(stations) - 1):
            bm.faces.new((outer[i][k], outer[i + 1][k], inner[i + 1][k], inner[i][k]))
    # Rolled hems at both openings.
    for z in (BOW_ZS[0], BOW_ZS[-1]):
        tube_path(bm, bow_curve(z, inset=-0.04), 0.09, n=6)


def bench(bm):
    # The driver's bench across the front, on two irons, and a footboard below.
    seat_y = BENCH.y - 0.2
    box(bm, (0, seat_y, BENCH.z), (3.6, 0.16, 1.0))
    box(bm, (0, seat_y + 0.55, BENCH.z + 0.48), (3.6, 0.6, 0.12))
    box(bm, (0, BED_TOP - 0.55, BENCH.z - 1.05), (3.4, 0.12, 1.1), rot=Matrix.Rotation(math.radians(-20), 3, "X"))


def bench_irons(bm):
    for s in (-1, 1):
        tube_path(bm, [(s * 1.6, BENCH.y - 0.3, BENCH.z), (s * 1.75, bed_side_top(BENCH.z) - 0.2, BENCH.z + 0.6)], 0.05, n=6)
        tube_path(bm, [(s * 1.6, BED_TOP - 0.55, BENCH.z - 1.5), (s * 1.9, BED_TOP - 0.9, -BED_HALF_FLOOR - 0.2)], 0.05, n=6)


def rear_gear(bm):
    # Rear axle and its iron skein, the reach (the long pole tying the axles
    # together under the bed) and the rear hounds.
    y = REAR_R
    beam(bm, (-WHEEL_X + 0.25, y, REAR_AXLE_Z), (WHEEL_X - 0.25, y, REAR_AXLE_Z), 0.34, 0.34)
    beam(bm, (0, y + 0.1, REAR_AXLE_Z + 1.6), (0, FRONT_R + 0.3, KINGPIN_Z + 0.2), 0.24, 0.22)
    for s in (-1, 1):
        beam(bm, (s * 1.3, y, REAR_AXLE_Z - 0.1), (0, y + 0.05, REAR_AXLE_Z - 2.6), 0.16, 0.16)
    # The brake: a beam ahead of the rear wheels with shoes, and its lever up the side.
    beam(bm, (-WHEEL_X - 0.1, y + 0.2, REAR_AXLE_Z - REAR_R - 0.15), (WHEEL_X + 0.1, y + 0.2, REAR_AXLE_Z - REAR_R - 0.15), 0.18, 0.18)


def brake_shoes(bm):
    for s in (-1, 1):
        box(bm, (s * WHEEL_X, REAR_R + 0.2, REAR_AXLE_Z - REAR_R - 0.05), (0.26, 0.5, 0.18))
    beam(bm, (WHEEL_X + 0.15, REAR_R + 0.2, REAR_AXLE_Z - REAR_R - 0.15), (BED_X_TOP + 0.25, BED_TOP + 0.9, REAR_AXLE_Z - REAR_R - 1.4), 0.08, 0.08)


def barrel(bm):
    # A water barrel strapped to the left side.
    c = Vector((-(BED_X_TOP + 0.62), 4.15, 0.8))
    n = 18
    rings = []
    for k, (dy, r) in enumerate(((-0.75, 0.4), (-0.4, 0.47), (0, 0.5), (0.4, 0.47), (0.75, 0.4))):
        rings.append([bm.verts.new(to_blender(c + Vector((math.cos(2 * math.pi * i / n) * r, dy, math.sin(2 * math.pi * i / n) * r)))) for i in range(n)])
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    for ringv in (rings[0], rings[-1]):
        cap = bm.verts.new(to_blender(c + Vector((0, (ringv[0].co.z - to_blender(c).z), 0))))
        for i in range(n):
            bm.faces.new((ringv[i], ringv[(i + 1) % n], cap))


def barrel_hoops(bm):
    c = Vector((-(BED_X_TOP + 0.62), 4.15, 0.8))
    for dy, r in ((-0.55, 0.45), (0.55, 0.45)):
        n = 18
        pts = [c + Vector((math.cos(2 * math.pi * i / n) * (r + 0.02), dy, math.sin(2 * math.pi * i / n) * (r + 0.02))) for i in range(n + 1)]
        tube_path(bm, pts, 0.03, n=5)
    # The barrel's iron bracket to the bed.
    beam(bm, c + Vector((0.3, -0.85, 0)), Vector((-BED_X_TOP - 0.1, 3.3, 0.8)), 0.1, 0.1)


def toolbox(bm):
    # A toolbox on the right side, under the rail.
    box(bm, (BED_X_TOP + 0.45, 4.2, -1.3), (0.7, 0.8, 1.6))
    box(bm, (BED_X_TOP + 0.47, 4.66, -1.3), (0.78, 0.12, 1.7))


# ---------------------------------------------------------------- the front gear (gear frame)
def front_gear(bm):
    y = FRONT_R
    beam(bm, (-WHEEL_X + 0.25, y, 0), (WHEEL_X - 0.25, y, 0), 0.32, 0.32)
    box(bm, (0, FRONT_R + 0.32, 0), (2 * BED_X_FLOOR + 0.4, 0.32, 0.38))  # the sand board / bolster
    rod(bm, (0, y - 0.2, 0), (0, FRONT_R + 0.65, 0), 0.07)  # the kingpin
    # The hounds: a V from the axle ends forward to the tongue.
    for s in (-1, 1):
        beam(bm, (s * 1.2, y, 0.3), (0, 2.3, -2.6), 0.14, 0.16)
        beam(bm, (s * 0.6, y, 0.6), (s * 0.5, y + 0.05, 1.3), 0.14, 0.14)  # back to the reach
    # The tongue: up to the neck yoke between the horses.
    beam(bm, (0, 2.25, -1.2), tuple(TONGUE_TIP), 0.26, 0.26)
    rod(bm, TONGUE_TIP + Vector((0, 0, 0.05)), TONGUE_TIP + Vector((0, 0, -0.3)), 0.16)  # its iron cap


def doubletree(bm):
    beam(bm, DOUBLETREE + Vector((-SINGLETREE_X - 0.05, 0, 0)), DOUBLETREE + Vector((SINGLETREE_X + 0.05, 0, 0)), 0.2, 0.2)
    rod(bm, DOUBLETREE + Vector((0, -0.25, 0)), DOUBLETREE + Vector((0, 0.25, 0)), 0.06)


def singletree(bm):
    # One singletree, built about its own pivot at the origin (the game hangs
    # one from each doubletree end and swings it); hooks at both ends.
    beam(bm, (-SINGLETREE_HALF, 0, 0), (SINGLETREE_HALF, 0, 0), 0.14, 0.14)
    for s in (-1, 1):
        rod(bm, (s * SINGLETREE_HALF, 0, 0), (s * (SINGLETREE_HALF + 0.1), 0.0, -0.18), 0.04, n=6)
    rod(bm, (0, 0, 0), (0, 0, 0.18), 0.05, n=6)


def neck_yoke(bm):
    beam(bm, NECK_YOKE + Vector((-1.35, 0, 0)), NECK_YOKE + Vector((1.35, 0, 0)), 0.16, 0.16)
    for s in (-1, 1):
        rod(bm, NECK_YOKE + Vector((s * 1.35, 0, 0)), NECK_YOKE + Vector((s * 1.4, 0.35, -0.1)), 0.04, n=6)
    rod(bm, NECK_YOKE + Vector((0, -0.2, 0)), NECK_YOKE + Vector((0, 0.22, 0)), 0.05, n=6)


# ---------------------------------------------------------------- wheels (wheel frame: centre at origin, axle along x)
def wheel(radius, spokes, hub_r):
    def build(bm):
        felloe_out = radius - 0.12
        felloe_in = radius - 0.34
        annulus(bm, (0, 0, 0), felloe_out, felloe_in, 0.14, n=48)
        cylinder_x(bm, (0, 0, 0), hub_r, 0.32, n=16)
        cylinder_x(bm, (0, 0, 0), hub_r * 0.75, 0.42, n=12)
        for k in range(spokes):
            a = 2 * math.pi * (k + 0.5) / spokes
            d = Vector((0, math.cos(a), math.sin(a)))
            # Spokes dish outward a little (they meet the felloe further out than the hub).
            rod(bm, d * (hub_r * 0.9) + Vector((-0.06, 0, 0)), d * (felloe_in + 0.04) + Vector((0.02, 0, 0)), 0.055, n=6)
    return build


def tire(radius):
    def build(bm):
        annulus(bm, (0, 0, 0), radius, radius - 0.12, 0.15, n=48)
    return build


piece("Bed", "wagon", BLUE, bed)
piece("Rails", "wagon", WOOD, rails)
piece("Bows", "wagon", DARK_WOOD, bows)
piece("Canvas", "wagon", CANVAS, canvas)
piece("Bench", "wagon", WOOD, bench)
piece("BenchIrons", "wagon", IRON, bench_irons)
piece("RearGear", "wagon", RED, rear_gear)
piece("BrakeShoes", "wagon", IRON, brake_shoes)
piece("Barrel", "wagon", WOOD, barrel)
piece("BarrelHoops", "wagon", IRON, barrel_hoops)
piece("Toolbox", "wagon", DARK_WOOD, toolbox)
piece("FrontGear", "gear", RED, front_gear)
piece("Doubletree", "gear", WOOD, doubletree)
piece("NeckYoke", "gear", WOOD, neck_yoke)
piece("Singletree", "singletree", WOOD, singletree)
piece("WheelFront", "wheel", RED, wheel(FRONT_R, 12, 0.3))
piece("WheelRear", "wheel", RED, wheel(REAR_R, 14, 0.36))
piece("TireFront", "wheel", IRON, tire(FRONT_R))
piece("TireRear", "wheel", IRON, tire(REAR_R))

for name, item in PIECES.items():
    for poly in item["obj"].data.polygons:
        poly.use_smooth = name == "Canvas"


# ---------------------------------------------------------------- preview layout (renders only)
def place(obj, cf_pos, yaw=0.0):
    """Move a built piece (Roblox frame) for the preview render."""
    m = Matrix.Translation(to_blender(Vector(cf_pos))) @ Matrix.Rotation(-yaw, 4, "Z")
    obj.matrix_world = m


def camera(name, loc, look_at, lens):
    cd = bpy.data.cameras.new(name)
    cd.lens = lens
    c = bpy.data.objects.new(name, cd)
    scene.collection.objects.link(c)
    c.location = loc
    c.rotation_mode = "QUATERNION"
    c.rotation_quaternion = (Vector(look_at) - Vector(loc)).to_track_quat("-Z", "Y")
    return c


def copy_at(src, pos):
    o = src.copy()
    o.data = src.data
    scene.collection.objects.link(o)
    place(o, pos)
    return o


if DO_RENDER:
    ground = bpy.data.meshes.new("Ground")
    gbm = bmesh.new()
    bmesh.ops.create_grid(gbm, x_segments=1, y_segments=1, size=40)
    gbm.to_mesh(ground)
    g = bpy.data.objects.new("Ground", ground)
    g.color = (222 / 255, 190 / 255, 140 / 255, 1)
    scene.collection.objects.link(g)
    gear_origin = (0, 0, KINGPIN_Z)
    for name in ("FrontGear", "Doubletree", "NeckYoke"):
        place(PIECES[name]["obj"], gear_origin)
    place(PIECES["Singletree"]["obj"], (SINGLETREE.x, SINGLETREE.y, KINGPIN_Z + SINGLETREE.z))
    copy_at(PIECES["Singletree"]["obj"], (-SINGLETREE.x, SINGLETREE.y, KINGPIN_Z + SINGLETREE.z))
    for wname, tname, r, z in (("WheelFront", "TireFront", FRONT_R, KINGPIN_Z), ("WheelRear", "TireRear", REAR_R, REAR_AXLE_Z)):
        place(PIECES[wname]["obj"], (WHEEL_X, r, z))
        place(PIECES[tname]["obj"], (WHEEL_X, r, z))
        copy_at(PIECES[wname]["obj"], (-WHEEL_X, r, z))
        copy_at(PIECES[tname]["obj"], (-WHEEL_X, r, z))
    if "team" in ARGS[1:]:
        # Hitch two horses (with their harness) from the exported glbs, to check the spacing.
        art = os.path.join(REPO, "art", "caravan")
        for sx in (-1, 1):
            for fname in ("Horse.glb", "Harness.glb"):
                before = set(scene.objects)
                bpy.ops.import_scene.gltf(filepath=os.path.join(art, fname))
                new = [o for o in scene.objects if o not in before]
                holder = bpy.data.objects.new("Team", None)
                scene.collection.objects.link(holder)
                for o in new:
                    if o.parent is None:
                        o.parent = holder
                    if o.type == "MESH":
                        o.color = (122 / 255, 70 / 255, 38 / 255, 1) if o.name.startswith("Body") else (52 / 255, 40 / 255, 30 / 255, 1)
                holder.location = to_blender(Vector((sx * TEAM_X, 0, KINGPIN_Z + TEAM_Z)))
    cams = {
        "front34": camera("Front34", to_blender((16, 10, -26)), to_blender((0, 4.0, -6)), 35),
        "side": camera("Side", to_blender((34, 6, -5)), to_blender((0, 4.5, -5)), 35),
        "back34": camera("Back34", to_blender((-12, 9, 18)), to_blender((0, 4.5, 0)), 35),
    }
    for name, cam in cams.items():
        scene.camera = cam
        scene.render.filepath = os.path.join(OUT, f"wagon_{name}.png")
        bpy.ops.render.render(write_still=True)
    print(f"rendered to {OUT}")


# ---------------------------------------------------------------- export
def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(t):
    return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"


if DO_EXPORT:
    for o in scene.objects:
        o.select_set(False)
    for item in PIECES.values():
        item["obj"].select_set(True)
    glb = os.path.join(OUT, "Caravan.glb")
    bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_yup=True, export_apply=False)
    print(f"exported {len(PIECES)} pieces to {glb}")
    rows = []
    for name, item in PIECES.items():
        vs = [to_roblox(v.co) for v in item["obj"].data.vertices]
        lo = [min(v[i] for v in vs) for i in range(3)]
        hi = [max(v[i] for v in vs) for i in range(3)]
        centre = [(lo[i] + hi[i]) / 2 for i in range(3)]
        rows.append(f'\t\t{name} = {{ frame = "{item["frame"]}", at = {vec(centre)} }},')
    text = f'''--!strict
--[[
	CaravanMesh: the covered wagon (tools/caravan/wagon.py), studs, Roblox
	axes (-z ahead), ground at y 0. GENERATED by the export; don't edit by
	hand, change the script and export again.

	Frames: `wagon` = the bed (origin on the ground under its middle);
	`gear` = the front gear, turning about the kingpin (origin on the ground
	under it); `singletree` = one singletree about its pivot; `wheel` = a
	wheel about its hub, axle along x. `pieces[name].at` is each MeshPart's
	box centre in its frame (Roblox centres MeshParts on their box).
]]

local CaravanMesh = {{
	kingpin = {vec((0, 0, KINGPIN_Z))}, -- the gear frame's origin, in the wagon frame
	rearAxle = {vec((0, REAR_R, REAR_AXLE_Z))}, -- wagon frame
	frontAxleY = {num(FRONT_R)}, -- gear frame
	wheelX = {num(WHEEL_X)},
	frontRadius = {num(FRONT_R)},
	rearRadius = {num(REAR_R)},
	bedFloor = {num(BED_FLOOR)},
	bedTop = {num(BED_TOP)},
	bedHalfLength = {num(BED_HALF_TOP)},
	bedHalfWidth = {num(BED_X_TOP)},
	bonnetTop = {num(BONNET_TOP)},
	bench = {vec(tuple(BENCH))}, -- the driver's hips, wagon frame
	doubletree = {vec(tuple(DOUBLETREE))}, -- gear frame
	singletree = {vec(tuple(SINGLETREE))}, -- the right one's pivot, gear frame (mirror x)
	singletreeHalf = {num(SINGLETREE_HALF)}, -- pivot to a trace hook
	neckYoke = {vec(tuple(NECK_YOKE))}, -- gear frame
	tongueTip = {vec(tuple(TONGUE_TIP))}, -- gear frame
	teamX = {num(TEAM_X)}, -- each horse's origin, gear frame: (+-teamX, 0, teamZ)
	teamZ = {num(TEAM_Z)},
	pieces = {{
{chr(10).join(rows)}
	}},
}}

return CaravanMesh
'''
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(text)
    print(f"wrote {TABLE}")
