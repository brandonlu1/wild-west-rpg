"""
Cowboy gear worn over any player's own avatar (user, 2026-12-01: "i want them
to have their own avatar and then we put gear on them"; first pieces asked
for: cowboy hat, cowboy boots, gun holster).

Blueprint
  Style       chunky low-poly, flat colour zones (the game sets each piece's
              colour, so one mesh serves several items), clean smooth facets,
              no textures, matte (user, 2026-12-01: "make the boots, cowboy
              hat, and holsters matte").
  Hat         cattleman cowboy hat: oval crown with a centre crease and a
              front pinch, wide brim curled up at the sides and dipping a
              little at the front, a separate hat band.
  Boots       western boots in rigid pieces: a vamp with a narrow rounded
              toe on the foot, a sole with a block heel, a tall shaft on the
              lower leg with a scalloped top (dips front and back), a trim
              band and side pull tabs, and a spur (strap, shank, star rowel).
  Gun belt    a leather band round the hips with a row of brass cartridges in
              loops across the back, and a square buckle.
  Holster     (v2, user 2026-12-01: "more subtle", "should HUG the body",
              after a photo of a western holster on a belt loop) a slim flat
              leather sleeve on the front of the thigh near its outer edge,
              canted so the grip rises out of the top and the barrel tip
              shows below, with a back panel folding over the belt.
  Hero list   hat crease + curled brim, scalloped boot tops, spur rowel,
              cartridge row, buckle.

Every piece is built in the frame of the body part it rides on, against a
standard R15 body (the default HumanoidDescription, measured in Studio
2026-12-01). The game scales it to each avatar's own part (Shared.Avatar.Dress):
  head      Head, origin at the top of its box; scaled evenly by its width
  foot      LeftFoot / RightFoot, origin at the bottom of its box; x and z
            follow the foot, y the mean of the two (bundle feet can be tall)
  lowerLeg  LeftLowerLeg / RightLowerLeg, origin at the bottom of its box;
            scaled on every axis
  waist     LowerTorso, origin at its centre; x and z follow it, y their mean
  hip       the thigh holsters (GunProp), on the UpperLeg's top front-outer
            edge; never scaled (the pistol isn't). See HOLSTER_GUN below.

Roblox axes throughout: x right, y up, -z ahead.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/gear/gear.py -- <out folder> [render] [export]
  export writes art/gear/Gear.glb and src/ReplicatedStorage/Shared/Tables/GearMesh.luau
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
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "GearMesh.luau")
GLB = os.path.join(REPO, "art", "gear", "Gear.glb")


def to_blender(p):
    return Vector((-p[0], p[2], p[1]))


def to_roblox(v):
    return (-v[0], v[2], v[1])


# ---------------------------------------------------------------- the standard body (studs)
REF = {
    "head": (1.159, 1.182, 1.161),
    "foot": (1.009, 0.312, 1.001),
    "lowerLeg": (0.993, 1.301, 0.973),
    "waist": (1.991, 0.401, 1.004),
}
# Where each frame's origin sits on its part's box, as a share of the size
# from the centre (so (0, 0.5, 0) is the middle of the top face).
ANCHOR = {
    "head": (0, 0.5, 0),
    "foot": (0, -0.5, 0),
    "lowerLeg": (0, -0.5, 0),
    "waist": (0, 0, 0),
}
PART = {"head": "Head", "foot": "Foot", "lowerLeg": "LowerLeg", "waist": "LowerTorso"}
FIT = {"head": "even", "foot": "footprint", "lowerLeg": "box", "waist": "footprint"}

# The holster rides the front of the thigh, near its outer edge, like a
# western holster over the front pocket (user's reference photo 2026-12-01),
# so it hugs the leg and sits clear of the arm hanging at the side.
# "hip" frame: origin on the UpperLeg's top front-outer edge; x out from the
# front of the leg (ahead), y up, z along the leg's front toward its outer
# side for the right holster. HolsterLeft is HolsterRight mirrored in z (its
# frame keeps +z toward the body's right). The holstered revolver
# (GunProp.build, grip space) hangs barrel down, grip pointing out to the
# side, its grip's origin at HOLSTER_GUN.
HOLSTER_GUN = (0.15, 0.05, 0.0)
# The holster leans: its bottom swings out toward the leg's outer side by
# this much (about the hip frame's x axis), so the grip rises instead of
# sticking straight out sideways (the cant of a real western holster).
HOLSTER_CANT = 22
BARREL_TIP = 1.275

# Preview colours only; the game colours each piece from Tables.Looks.
FELT = (176, 138, 92)
BAND = (70, 44, 30)
LEATHER = (110, 64, 38)
SOLE = (52, 36, 28)
STEEL = (176, 180, 188)
BELT = (78, 50, 32)
BRASS = (214, 170, 90)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "BLENDER_WORKBENCH"
scene.render.resolution_x, scene.render.resolution_y = 1100, 1100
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
world.color = (0.30, 0.31, 0.33)
scene.world = world


def matte_material():
    """Fully rough, never metal. The base colour is clear (alpha 0), so in
    Roblox the SurfaceAppearance (AlphaMode Overlay) shows the part's own
    Color: the game still colours every piece, now without any shine."""
    mat = bpy.data.materials.new("Matte")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    clear = bpy.data.images.new("Clear", 4, 4, alpha=True)
    clear.pixels = [1.0, 1.0, 1.0, 0.0] * 16
    rough = bpy.data.images.new("Rough", 4, 4, alpha=False)
    rough.colorspace_settings.name = "Non-Color"
    rough.pixels = [1.0, 1.0, 0.0, 1.0] * 16  # G = roughness 1, B = metallic 0
    for img in (clear, rough):
        img.pack()
    tc = nt.nodes.new("ShaderNodeTexImage")
    tc.image = clear
    tr = nt.nodes.new("ShaderNodeTexImage")
    tr.image = rough
    split = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(tc.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tc.outputs["Alpha"], bsdf.inputs["Alpha"])
    nt.links.new(tr.outputs["Color"], split.inputs["Color"])
    nt.links.new(split.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(split.outputs["Blue"], bsdf.inputs["Metallic"])
    if hasattr(mat, "surface_render_method"):
        mat.surface_render_method = "BLENDED"
    return mat


PLAIN = matte_material()

PIECES = {}  # name -> {obj, frame, smooth}


def piece(name, frame, rgb, build, smooth=True):
    bm = bmesh.new()
    build(bm)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    uv = bm.loops.layers.uv.new("UV")  # the textures are flat, any UV will do
    for f in bm.faces:
        for loop in f.loops:
            loop[uv].uv = (0.5, 0.5)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(obj)
    obj.data.materials.append(PLAIN)
    obj.color = (*(c / 255 for c in rgb), 1)
    for poly in mesh.polygons:
        poly.use_smooth = smooth
    PIECES[name] = {"obj": obj, "frame": frame}
    return obj


# ---------------------------------------------------------------- primitives (Roblox axes)
def V(*p):
    return Vector(p)


def verts(bm, pts):
    return [bm.verts.new(to_blender(p)) for p in pts]


def loft(bm, rings, closed=True, cap_start=False, cap_end=False):
    """Quads between consecutive rings of equal length; optional fan caps."""
    vs = [verts(bm, r) for r in rings]
    n = len(rings[0])
    span = n if closed else n - 1
    for a, b in zip(vs, vs[1:]):
        for k in range(span):
            k2 = (k + 1) % n
            bm.faces.new((a[k], a[k2], b[k2], b[k]))
    for ring, on, centre_sign in ((vs[0], cap_start, 1), (vs[-1], cap_end, -1)):
        if on:
            c = sum((Vector(to_roblox(v.co)) for v in ring), Vector()) / len(ring)
            cv = bm.verts.new(to_blender(c))
            for k in range(n):
                bm.faces.new((ring[k], ring[(k + 1) % n], cv))
    return vs


def superellipse(rx, rz, a, n):
    c, s = math.cos(a), math.sin(a)
    return (rx * math.copysign(abs(c) ** (2 / n), c), rz * math.copysign(abs(s) ** (2 / n), s))


def rod(bm, a, b, r, n=10):
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    ref = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
    u = d.cross(ref).normalized()
    w = d.cross(u).normalized()
    ring = lambda c: [c + (u * math.cos(2 * math.pi * k / n) + w * math.sin(2 * math.pi * k / n)) * r for k in range(n)]
    loft(bm, [ring(a), ring(b)], cap_start=True, cap_end=True)


def tube_path(bm, pts, r, n=8):
    for a, b in zip(pts, pts[1:]):
        rod(bm, a, b, r, n)
    for p in pts[1:-1]:
        ball(bm, p, r, n)


def ball(bm, c, r, n=8):
    rings = []
    for i in range(1, n):
        phi = math.pi * i / n
        rings.append([Vector(c) + Vector((r * math.sin(phi) * math.cos(2 * math.pi * k / n), r * math.cos(phi),
                                           r * math.sin(phi) * math.sin(2 * math.pi * k / n))) for k in range(n)])
    vs = loft(bm, rings)
    top = bm.verts.new(to_blender(Vector(c) + Vector((0, r, 0))))
    bot = bm.verts.new(to_blender(Vector(c) - Vector((0, r, 0))))
    for k in range(n):
        bm.faces.new((vs[0][(k + 1) % n], vs[0][k], top))
        bm.faces.new((vs[-1][k], vs[-1][(k + 1) % n], bot))


def slab(bm, outline, x0, x1):
    """A flat shape: outline points (z, y) extruded along x from x0 to x1."""
    a = [V(x0, y, z) for z, y in outline]
    b = [V(x1, y, z) for z, y in outline]
    loft(bm, [a, b], cap_start=True, cap_end=True)


def lerp_table(table, x):
    if x <= table[0][0]:
        return table[0][1]
    for (x0, y0), (x1, y1) in zip(table, table[1:]):
        if x <= x1:
            return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
    return table[-1][1]


# ---------------------------------------------------------------- hat (head frame: origin = top of the head box)
N_HAT = 48
BRIM_Y = -0.40           # the brim sits a third of the way down the head
CROWN_H = 0.80           # crown height above the brim
CROWN_RX, CROWN_RZ = 0.64, 0.69
BRIM_RX, BRIM_RZ = 1.22, 1.36


def crown_radius(h, a):
    """The crown's outline at height h above the brim, angle a (z = sin a; front is -z)."""
    t = max(0.0, h / CROWN_H)
    rx = CROWN_RX - 0.08 * t ** 1.5
    rz = CROWN_RZ - 0.05 * t ** 1.5
    front = max(0.0, -math.sin(a))
    pinch = 1 - 0.24 * t ** 2 * front ** 2
    x, z = superellipse(rx, rz, a, 2.2)
    return x * pinch, z


def crown_top_y(x, z):
    crease = 0.17 * math.exp(-(x / 0.2) ** 2)
    front = 0.05 * max(0.0, -z / CROWN_RZ)
    return BRIM_Y + CROWN_H - crease - front


def hat(bm):
    angles = [2 * math.pi * k / N_HAT for k in range(N_HAT)]
    rings = []
    for h in (-0.03, 0.12, 0.3, 0.48, 0.64, 0.74):
        ring = []
        for a in angles:
            x, z = crown_radius(h, a)
            ring.append(V(x, BRIM_Y + min(h, crown_top_y(x, z) - BRIM_Y - 0.06), z))
        rings.append(ring)
    # Round over the rim of the crown, then the creased top, inward to a point.
    for u, drop in ((0.97, 0.025), (0.9, 0.0), (0.72, 0.0), (0.5, 0.0), (0.28, 0.0), (0.1, 0.0)):
        ring = []
        for a in angles:
            x, z = crown_radius(CROWN_H, a)
            x, z = x * u, z * u
            ring.append(V(x, crown_top_y(x, z) - drop + 0.03 * (1 - u * u), z))
        rings.append(ring)
    loft(bm, rings, cap_end=True)

    # The brim: top and bottom surfaces from inside the crown out to the curled edge.
    def brim_point(a, t, below):
        x0, z0 = superellipse(CROWN_RX * 0.9, CROWN_RZ * 0.9, a, 2.2)
        x1, z1 = superellipse(BRIM_RX, BRIM_RZ, a, 2.0)
        x, z = x0 + (x1 - x0) * t, z0 + (z1 - z0) * t
        side = math.cos(a) ** 2
        front = 0.10 if math.sin(a) < 0 else 0.05
        y = BRIM_Y + 0.32 * t ** 2.2 * side ** 1.5 - front * t * math.sin(a) ** 2
        return V(x, y - (0.055 if below else 0.0), z)

    ts = (0.0, 0.2, 0.4, 0.6, 0.78, 0.92, 1.0)
    top = [[brim_point(a, t, False) for a in angles] for t in ts]
    bottom = [[brim_point(a, t, True) for a in angles] for t in reversed(ts)]
    loft(bm, top + bottom + [top[0]])


def hat_band(bm):
    angles = [2 * math.pi * k / N_HAT for k in range(N_HAT)]
    rings = []
    for h, out in ((0.0, 0.0), (0.0, 0.022), (0.15, 0.022), (0.15, 0.0)):
        ring = []
        for a in angles:
            x, z = crown_radius(h, a)
            d = Vector((x, 0, z)).normalized()
            ring.append(V(x + d.x * out, BRIM_Y + h, z + d.z * out))
        rings.append(ring)
    loft(bm, rings + [rings[0]])


# ---------------------------------------------------------------- boots (foot frame: origin = bottom of the foot box)
# The foot is 1 long (z -0.5 front to 0.5 back) and 0.31 tall; the boot reaches
# up past the ankle, where the shaft (lower leg) takes over.
VAMP_W = [(-0.86, 0.04), (-0.82, 0.17), (-0.74, 0.3), (-0.62, 0.43), (-0.5, 0.535), (-0.3, 0.56),
          (-0.1, 0.56), (0.1, 0.55), (0.3, 0.55), (0.5, 0.54), (0.56, 0.46), (0.6, 0.3), (0.615, 0.12)]
VAMP_TOP = [(-0.86, 0.1), (-0.82, 0.16), (-0.74, 0.22), (-0.62, 0.27), (-0.5, 0.31), (-0.3, 0.38),
            (-0.1, 0.5), (0.1, 0.66), (0.3, 0.7), (0.5, 0.68), (0.56, 0.64), (0.6, 0.58), (0.615, 0.5)]
SOLE_TOP = 0.05
ARCH = 0.0, 0.24  # z range of the raised waist of the sole
HEEL = 0.24, 0.6


def vamp(bm):
    rings = []
    m = 14
    for z, w in VAMP_W:
        top = lerp_table(VAMP_TOP, z)
        ring = []
        for k in range(m + 1):
            t = math.pi * k / m
            c, s = math.cos(t), math.sin(t)
            ring.append(V(w * math.copysign(abs(c) ** 0.7, c), SOLE_TOP + (top - SOLE_TOP) * abs(s) ** 0.55, z))
        rings.append(ring)
    loft(bm, rings, cap_start=True, cap_end=True)


def sole_outline(z0, z1, grow=0.03, n=10):
    left, right = [], []
    for i in range(n + 1):
        z = z0 + (z1 - z0) * i / n
        w = lerp_table(VAMP_W, z) + grow
        right.append((w, z))
        left.append((-w, z))
    return right + list(reversed(left))


def sole(bm):
    # Forefoot, toe to the arch.
    for (z0, z1), y0, y1 in (((-0.875, ARCH[0]), -0.03, SOLE_TOP), ((ARCH[0], ARCH[1]), 0.02, SOLE_TOP + 0.005)):
        pts = sole_outline(z0, z1)
        loft(bm, [[V(x, y0, z) for x, z in pts], [V(x, y1, z) for x, z in pts]], cap_start=True, cap_end=True)
    # The heel: a block under the back, its foot set a little forward.
    hb = [(-0.3, HEEL[0] + 0.03), (0.3, HEEL[0] + 0.03), (0.3, HEEL[1] - 0.03), (-0.3, HEEL[1] - 0.03)]
    ht = [(-0.38, HEEL[0]), (0.38, HEEL[0]), (0.37, HEEL[1] + 0.02), (-0.37, HEEL[1] + 0.02)]
    loft(bm, [[V(x, -0.03, z) for x, z in hb], [V(x, SOLE_TOP + 0.01, z) for x, z in ht]], cap_start=True, cap_end=True)


def spur(bm):
    # A strap round the back of the ankle, a shank out the back, a star rowel.
    c = Vector((0, 0.16, 0.14))
    pts = []
    for i in range(9):
        a = math.pi * i / 8
        pts.append(c + Vector((0.59 * math.cos(a), 0.0, 0.5 * math.sin(a))))
    tube_path(bm, pts, 0.03, 6)
    rod(bm, (0, 0.16, 0.63), (0, 0.2, 0.8), 0.032, 8)
    hub = Vector((0, 0.21, 0.86))
    star = []
    for k in range(16):
        a = 2 * math.pi * k / 16
        r = 0.14 if k % 2 == 0 else 0.05
        star.append((hub.z + r * math.cos(a), hub.y + r * math.sin(a)))
    slab(bm, star, -0.02, 0.02)
    rod(bm, (-0.05, hub.y, hub.z), (0.05, hub.y, hub.z), 0.03, 8)


# ---------------------------------------------------------------- shaft (lower leg frame: origin = bottom of the leg box)
SHAFT_TOP = 0.95


def shaft_top(a):
    s = math.sin(a)
    dip = 0.2 if s < 0 else 0.13  # front (-z) dips deeper than the back
    return SHAFT_TOP - dip * abs(s) ** 2.5


def shaft_xz(a, y, out=0.0):
    t = y / SHAFT_TOP
    return superellipse(0.55 + 0.025 * t + out, 0.54 + 0.025 * t + out, a, 6)


def shaft(bm):
    n = 48
    angles = [2 * math.pi * k / n for k in range(n)]
    outer = []
    for f in (0.0, 0.25, 0.5, 0.75, 0.92, 1.0):
        ring = []
        for a in angles:
            y = f * shaft_top(a)
            x, z = shaft_xz(a, y)
            ring.append(V(x, y, z))
        outer.append(ring)
    inner = []
    for f in (1.0, 0.0):
        ring = []
        for a in angles:
            y = f * shaft_top(a) - (0.0 if f == 0 else 0.01)
            x, z = shaft_xz(a, y, -0.05)
            ring.append(V(x, y, z))
        inner.append(ring)
    loft(bm, outer + inner + [outer[0]])


def trim(bm):
    n = 48
    angles = [2 * math.pi * k / n for k in range(n)]
    rings = []
    for down, out in ((0.11, 0.0), (0.11, 0.022), (-0.01, 0.022), (-0.01, -0.06)):
        ring = []
        for a in angles:
            y = shaft_top(a) - down
            x, z = shaft_xz(a, y, out)
            ring.append(V(x, y, z))
        rings.append(ring)
    loft(bm, rings + [rings[0]])
    # Pull tabs on both sides, standing up from the top edge.
    for sx in (-1, 1):
        x = sx * (shaft_xz(0, SHAFT_TOP)[0] + 0.005)
        tab = []
        for k in range(9):
            a = math.pi * k / 8
            tab.append((0.09 * math.cos(a), SHAFT_TOP + 0.04 + 0.1 * math.sin(a)))
        tab = [(0.09, SHAFT_TOP - 0.1)] + tab + [(-0.09, SHAFT_TOP - 0.1)]
        slab(bm, tab, x - 0.025, x + 0.025)


# ---------------------------------------------------------------- gun belt (waist frame: LowerTorso centre)
BELT_RX, BELT_RZ = 1.04, 0.545
BELT_Y0, BELT_Y1 = -0.07, 0.19


def belt(bm):
    n = 56
    angles = [2 * math.pi * k / n for k in range(n)]

    def ring(y, out):
        return [V(*(lambda p: (p[0], y, p[1]))(superellipse(BELT_RX + out, BELT_RZ + out, a, 8))) for a in angles]

    loft(bm, [ring(BELT_Y0, -0.05), ring(BELT_Y0, 0.0), ring(BELT_Y1, 0.0), ring(BELT_Y1, -0.05), ring(BELT_Y0, -0.05)])
    # The cartridge loops: a band across the middle of the bullets on the back.
    z0 = BELT_RZ + 0.055
    band = [(BELT_Y0 + 0.08, -0.9), (BELT_Y0 + 0.08, 0.9), (BELT_Y0 + 0.2, 0.9), (BELT_Y0 + 0.2, -0.9)]
    loft(bm, [[V(x, y, z0) for y, x in band], [V(x, y, z0 + 0.025) for y, x in band]], cap_start=True, cap_end=True)


def cartridges(bm):
    z = BELT_RZ + 0.035
    xs = [-0.84 + 0.12 * i for i in range(15)]
    for x in xs:
        n = 8
        rings = []
        for y, r in ((BELT_Y0 + 0.04, 0.034), (BELT_Y1 + 0.07, 0.034), (BELT_Y1 + 0.1, 0.026), (BELT_Y1 + 0.12, 0.012)):
            rings.append([V(x + r * math.cos(2 * math.pi * k / n), y, z + r * math.sin(2 * math.pi * k / n)) for k in range(n)])
        loft(bm, rings, cap_start=True, cap_end=True)


def buckle(bm):
    z = -BELT_RZ - 0.015
    yc = (BELT_Y0 + BELT_Y1) / 2
    ow, oh, iw, ih = 0.2, 0.16, 0.12, 0.08
    for x0, x1, y0, y1 in ((-ow, ow, oh - 0.08, oh), (-ow, ow, -oh, -oh + 0.08),
                           (-ow, -iw, -ih, ih), (iw, ow, -ih, ih)):
        pts = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
        loft(bm, [[V(x, yc + y, z) for x, y in pts], [V(x, yc + y, z - 0.045) for x, y in pts]], cap_start=True, cap_end=True)
    rod(bm, (0, yc - ih, z - 0.02), (0, yc + ih, z - 0.02), 0.022, 6)  # the tongue


# ---------------------------------------------------------------- holster (hip frame)
# A slim leather sleeve flat against the side of the thigh, like a western
# holster on a belt loop: the cylinder and barrel go in, the grip stands out
# of the top pointing back, the barrel tip shows at the bottom. A back panel
# rises behind the grip and folds over the belt.
def gun_to_hip(p, sign=1):
    """A point in the revolver's grip space -> the holster's hip frame."""
    gx, gy, gz = HOLSTER_GUN
    return Vector((gx + sign * p[0], gy + p[2], -sign * p[1]))


def holster(sign):
    def build(bm):
        top = HOLSTER_GUN[1] - 0.2          # just under the hammer
        bottom = HOLSTER_GUN[1] - BARREL_TIP + 0.12  # the tip shows below
        n = 28

        def section(t, shrink=1.0, inset=0.0):
            y = top + (bottom - top) * t
            z_front = -0.46 + 0.05 * t
            z_back = -0.02 - 0.18 * t ** 0.8
            zc, hz = (z_front + z_back) / 2, (z_back - z_front) / 2 * shrink - inset
            x_out = (0.25 - 0.05 * t) * shrink - inset
            xc, hx = x_out * 0.35, x_out * 0.65
            ring = []
            for k in range(n):
                a = 2 * math.pi * k / n
                x, z = superellipse(hx, hz, a, 3.0)
                ring.append(V(max(xc + x, 0.012), y, sign * (zc + z)))
            return ring

        mouth_in = [p + Vector((0, -0.09, 0)) for p in section(0, inset=0.025)]
        rings = [mouth_in, section(0, inset=0.025), section(0)]
        for t in (0.12, 0.3, 0.5, 0.7, 0.86, 0.96):
            rings.append(section(t))
        rings.append(section(1.0, shrink=0.75))
        loft(bm, rings, cap_start=True, cap_end=True)

        # The back panel and the loop over the belt (flat against the body).
        def x(v):
            return v

        def mirror(outline):
            return [(sign * z, y) for z, y in outline]

        panel = [(-0.1, top - 0.15), (0.16, top - 0.15), (0.2, top), (0.2, 0.22), (-0.1, 0.22)]
        slab(bm, mirror(panel), x(0.0), x(0.035))
        flap = [(-0.1, -0.15), (0.2, -0.15), (0.2, 0.22), (-0.1, 0.22)]
        slab(bm, mirror(flap), x(0.05), x(0.085))
        bridge = [(-0.1, 0.19), (0.2, 0.19), (0.2, 0.235), (-0.1, 0.235)]
        slab(bm, mirror(bridge), x(0.0), x(0.085))

    return build


# ---------------------------------------------------------------- build
piece("Hat", "head", FELT, hat)
piece("HatBand", "head", BAND, hat_band)
piece("BootVamp", "foot", LEATHER, vamp)
piece("BootSole", "foot", SOLE, sole, smooth=False)
piece("Spur", "foot", STEEL, spur)
piece("BootShaft", "lowerLeg", LEATHER, shaft)
piece("BootTrim", "lowerLeg", BAND, trim)
piece("GunBelt", "waist", BELT, belt, smooth=False)
piece("Cartridges", "waist", BRASS, cartridges)
piece("Buckle", "waist", BRASS, buckle, smooth=False)
piece("HolsterRight", "hip", BELT, holster(1))
piece("HolsterLeft", "hip", BELT, holster(-1))


# ---------------------------------------------------------------- preview on a standard body (renders only)
BODY = {  # part centres, default R15 standing (Studio 2026-12-01)
    "Head": (0, 1.59, 0), "UpperTorso": (0, 0.2, 0), "LowerTorso": (0, -0.8, 0),
    "LeftUpperLeg": (-0.5, -1.42, 0), "RightUpperLeg": (0.5, -1.42, 0),
    "LeftLowerLeg": (-0.5, -2.2, 0), "RightLowerLeg": (0.5, -2.2, 0),
    "LeftFoot": (-0.5, -2.85, 0), "RightFoot": (0.5, -2.85, 0),
    "LeftUpperArm": (-1.5, 0.3, 0), "RightUpperArm": (1.5, 0.3, -0.0),
}
SIZES = {
    "Head": REF["head"], "UpperTorso": (1.943, 1.698, 1.004), "LowerTorso": REF["waist"],
    "LeftUpperLeg": (0.993, 1.363, 0.973), "RightUpperLeg": (0.993, 1.363, 0.973),
    "LeftLowerLeg": REF["lowerLeg"], "RightLowerLeg": REF["lowerLeg"],
    "LeftFoot": REF["foot"], "RightFoot": REF["foot"],
    "LeftUpperArm": (1.0, 2.0, 1.0), "RightUpperArm": (1.0, 2.0, 1.0),
}


def place(obj, pos):
    obj.matrix_world = Matrix.Translation(to_blender(Vector(pos)))


def copy_at(src, pos):
    o = src.copy()
    o.data = src.data
    scene.collection.objects.link(o)
    place(o, pos)
    return o


def frame_origin(frame, part):
    c, s, an = Vector(BODY[part]), Vector(SIZES[part]), ANCHOR[frame]
    return c + Vector((an[0] * s[0], an[1] * s[1], an[2] * s[2]))


def camera(name, loc, look_at, lens):
    cd = bpy.data.cameras.new(name)
    cd.lens = lens
    c = bpy.data.objects.new(name, cd)
    scene.collection.objects.link(c)
    c.location = to_blender(Vector(loc))
    c.rotation_mode = "QUATERNION"
    c.rotation_quaternion = (to_blender(Vector(look_at)) - to_blender(Vector(loc))).to_track_quat("-Z", "Y")
    return c


if DO_RENDER:
    for part, size in SIZES.items():
        bm = bmesh.new()
        if part == "Head":
            bmesh.ops.create_cone(bm, cap_ends=True, segments=24, radius1=0.5, radius2=0.5, depth=1.0)
        else:
            bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=Vector((size[0], size[2], size[1])) * 0.98, verts=bm.verts)
        me = bpy.data.meshes.new(part)
        bm.to_mesh(me)
        bm.free()
        o = bpy.data.objects.new(part, me)
        o.color = (0.86, 0.75, 0.62, 1) if part in ("Head",) or "Arm" in part else (0.45, 0.52, 0.66, 1)
        scene.collection.objects.link(o)
        place(o, BODY[part])
    g = bpy.data.objects.new("Ground", bpy.data.meshes.new("Ground"))
    gbm = bmesh.new()
    bmesh.ops.create_grid(gbm, x_segments=12, y_segments=12, size=6)
    gbm.to_mesh(g.data)
    gbm.free()
    g.color = (0.45, 0.45, 0.45, 1)
    g.location = (0, 0, -3.0)
    scene.collection.objects.link(g)

    place(PIECES["Hat"]["obj"], frame_origin("head", "Head"))
    place(PIECES["HatBand"]["obj"], frame_origin("head", "Head"))
    for name in ("BootVamp", "BootSole", "Spur"):
        place(PIECES[name]["obj"], frame_origin("foot", "RightFoot"))
        copy_at(PIECES[name]["obj"], frame_origin("foot", "LeftFoot"))
    for name in ("BootShaft", "BootTrim"):
        place(PIECES[name]["obj"], frame_origin("lowerLeg", "RightLowerLeg"))
        copy_at(PIECES[name]["obj"], frame_origin("lowerLeg", "LeftLowerLeg"))
    for name in ("GunBelt", "Cartridges", "Buckle"):
        place(PIECES[name]["obj"], frame_origin("waist", "LowerTorso"))
    # Holsters on the thighs, each with a stand-in revolver (GunProp.build's blocks).
    TO_B = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0)))  # Roblox <-> Blender axes (its own inverse)
    HIP_AXES = Matrix(((0, 0, 1), (0, 1, 0), (-1, 0, 0)))  # columns: hip x, y, z in body space

    def hip_matrix(side_sign):
        leg = "RightUpperLeg" if side_sign > 0 else "LeftUpperLeg"
        c, s3 = Vector(BODY[leg]), Vector(SIZES[leg])
        origin = c + Vector((side_sign * s3[0] / 2, s3[1] / 2, -s3[2] / 2))
        cant = Matrix.Rotation(math.radians(-side_sign * HOLSTER_CANT), 3, "X")
        m = (TO_B @ HIP_AXES @ cant @ TO_B).to_4x4()
        return Matrix.Translation(to_blender(origin)) @ m

    GUN_BLOCKS = [  # (size, centre, x rotation degrees), grip space
        ((0.2, 0.62, 0.28), (0, -0.14, 0.1), -18),
        ((0.28, 0.34, 0.5), (0, 0.26, -0.1), 0),
        ((0.14, 0.14, 0.95), (0, 0.33, -0.8), 0),
        ((0.08, 0.16, 0.1), (0, 0.48, 0.17), 0),
    ]
    for side_sign, name in ((1, "HolsterRight"), (-1, "HolsterLeft")):
        hm = hip_matrix(side_sign)
        PIECES[name]["obj"].matrix_world = hm
        gbm = bmesh.new()
        for size, centre, rot in GUN_BLOCKS:
            r = Matrix.Rotation(math.radians(rot), 3, "X")
            pts = []
            for yy in (-size[1] / 2, size[1] / 2):
                for xx, zz in ((-size[0] / 2, -size[2] / 2), (size[0] / 2, -size[2] / 2), (size[0] / 2, size[2] / 2), (-size[0] / 2, size[2] / 2)):
                    q = Vector(centre) + r @ Vector((xx, yy, zz))
                    pts.append(to_blender(gun_to_hip(q, side_sign)))
            v = [gbm.verts.new(pt) for pt in pts]
            for f in ((0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)):
                gbm.faces.new([v[i] for i in f])
        bmesh.ops.recalc_face_normals(gbm, faces=gbm.faces)
        gm = bpy.data.meshes.new("Gun")
        gbm.to_mesh(gm)
        gbm.free()
        go = bpy.data.objects.new("Gun", gm)
        go.color = (0.55, 0.56, 0.6, 1)
        scene.collection.objects.link(go)
        go.matrix_world = hm

    cams = {
        "front34": camera("Front34", (5.5, 1.5, -8.5), (0.2, -0.6, 0), 40),
        "back34": camera("Back34", (-5.5, 1.0, 8.0), (0, -0.8, 0), 40),
        "side": camera("Side", (6.5, -2.0, -0.3), (0, -2.5, -0.1), 40),
        "hat": camera("Hat", (2.6, 2.9, -3.0), (0, 1.6, 0), 40),
        "boots": camera("Boots", (2.4, -1.4, -3.2), (0, -2.6, 0), 40),
        "holster": camera("Holster", (2.6, -0.4, -3.4), (0.6, -1.25, -0.4), 40),
        "holster_side": camera("HolsterSide", (4.2, -0.9, -0.9), (0.8, -1.25, -0.4), 40),
    }
    for name, cam in cams.items():
        scene.camera = cam
        scene.render.filepath = os.path.join(OUT, f"gear_{name}.png")
        bpy.ops.render.render(write_still=True)
    print(f"rendered to {OUT}")


# ---------------------------------------------------------------- export
def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(t):
    return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"


tris = 0
for name, item in PIECES.items():
    me = item["obj"].data
    t = sum(len(p.vertices) - 2 for p in me.polygons)
    tris += t
    print(f"{name:14s} {t:6d} tris")
print(f"total {tris} tris")

if DO_EXPORT:
    for o in scene.objects:
        o.select_set(False)
        o.matrix_world = Matrix.Identity(4) if o.name in PIECES else o.matrix_world
    for item in PIECES.values():
        item["obj"].select_set(True)
    os.makedirs(os.path.dirname(GLB), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", use_selection=True, export_yup=True, export_apply=False)
    print(f"exported {len(PIECES)} pieces to {GLB}")
    rows = []
    for name, item in PIECES.items():
        vs = [to_roblox(v.co) for v in item["obj"].data.vertices]
        lo = [min(v[i] for v in vs) for i in range(3)]
        hi = [max(v[i] for v in vs) for i in range(3)]
        centre = [(lo[i] + hi[i]) / 2 for i in range(3)]
        size = [hi[i] - lo[i] for i in range(3)]
        rows.append(f'\t\t{name} = {{ frame = "{item["frame"]}", at = {vec(centre)}, size = {vec(size)} }},')
    frames = []
    for f in ("head", "foot", "lowerLeg", "waist"):
        frames.append(f'\t\t{f} = {{ part = "{PART[f]}", fit = "{FIT[f]}", ref = {vec(REF[f])}, anchor = {vec(ANCHOR[f])} }},')
    text = f'''--!strict
--[[
	GearMesh: the worn gear pieces (tools/gear/gear.py), studs, Roblox axes
	(-z ahead). GENERATED by the export; don't edit by hand, change the script
	and export again.

	Each piece is built in the frame of the body part it rides on, against a
	standard R15 body; Shared.Avatar.Dress scales it to each avatar's part.
	frames[name]:
	  part    the body part ("Foot" and "LowerLeg" mean the Left and Right ones)
	  fit     even = scaled evenly by the part's width (x and z, the larger);
	          footprint = x and z follow the part, y their mean;
	          box = every axis follows the part
	  ref     the standard part's size
	  anchor  the frame's origin on the part's box, as a share of its size
	          from the centre ((0, 0.5, 0) = the middle of the top face)
	The "hip" frame belongs to the thigh holsters (see `holster` below), never
	scaled. pieces[name].at / .size: each MeshPart's box centre in its frame,
	and its size (Roblox centres MeshParts on their box).
]]

export type Frame = {{ part: string, fit: string, ref: Vector3, anchor: Vector3 }}
export type Piece = {{ frame: string, at: Vector3, size: Vector3 }}

local GearMesh = {{
	frames = {{
{chr(10).join(frames)}
	}} :: {{ [string]: Frame }},
	pieces = {{
{chr(10).join(rows)}
	}} :: {{ [string]: Piece }},
	-- The thigh holsters (GunProp): pieces HolsterRight / HolsterLeft are in
	-- the "hip" frame, on the UpperLeg's top front-outer edge: x ahead (out of
	-- the front of the leg), y up, z toward the body's right. The frame then
	-- leans by `cant` degrees about its x axis (the bottom swings out to the
	-- leg's outer side). The holstered revolver's grip origin sits at `gun`
	-- (right side; x and y the same on the left, z mirrored), barrel down.
	holster = {{
		gun = {vec(HOLSTER_GUN)},
		cant = {num(HOLSTER_CANT)},
	}},
}}

return GearMesh
'''
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(text)
    print(f"wrote {TABLE}")
