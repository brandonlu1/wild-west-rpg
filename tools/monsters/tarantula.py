"""
Tarantula: the Desert Tarantula's meshes for Roblox, the Luau table that
places them, its burrow, and preview renders.

User, 2026-12-03: "lets build a desert tarantula monster that the player can
fight ... make it look like an actual tarantula based on pictures from the
web. It will have a special attack where it will hide in a burrow in the
ground and then pounce out at the player doing damage and clinging on to
them."

Built after photos of the Arizona blonde tarantula (Aphonopelma chalcodes):
a low smooth carapace dome with eight eyes set into its front in a tight
cluster, the jaws (chelicerae) as one block with black fangs folded under
it, a waist (pedicel) and a big oval abdomen with two finger spinnerets,
eight legs of three visible parts (femur; patella + tibia; metatarsus +
tarsus with a blunt padded foot) and two short leg-like pedipalps in front.
The head is kept simple on purpose (user, 2026-12-03: "make his head a
simpler shape").

Cheap to draw (user, 2026-12-03: least memory, best client fps; "skip the
fur ... add a few big fur things like we did for the wolves"): fur is a few
dozen big flat tufts with lighter tips, not strands; low-sided tubes; colours
in mesh vertex colours, no textures (the game leaves these parts white).
The leg pieces are drawn ten times each (eight legs, two palps): keep them
lean. About 13k triangles drawn per tarantula, 1.2k per burrow.

Rigid pieces, like the Giant Scorpion: the game places and poses every
piece by code (Client TarantulaRenderer: IK legs). One mesh per kind of
piece; legs of other lengths stretch it along its length.

  Carapace    the head shield (a smooth dome, a pale fringe of tufts)
  Eyes        the eight eyes (the game colours them; they glint in the burrow)
  Chelicerae  both jaws
  Sternum     the underside with the eight coxae
  Abdomen     the abdomen and spinnerets, pivoting at the waist
  Fang        one fang (used twice), pivoting at its base
  Femur, Tibia, Tarsus   the three leg parts (the pedipalps use them thinner)
  BurrowMound, BurrowSilk, BurrowHole   the burrow: sand ring, silk collar
              and trip lines, dark hole

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/tarantula.py -- <out> [render] [export] [viewer]

  render  idle (front34, side, front, top), threat, burrow peek, leap, cling
  export  <out>/Tarantula.glb + src/ReplicatedStorage/Shared/Tables/TarantulaMesh.luau
  viewer  <out>/tarantula_view.glb: the idle pose as one static glb (web page)

Roblox axes throughout (x right, y up, -z ahead, studs). Pieces that span a
joint run along z with the near joint at +chord/2 and the far one at
-chord/2; their back (dorsal) side is +y.
"""

import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import loftkit as lk  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
DO_RENDER = "render" in ARGS[1:]
DO_EXPORT = "export" in ARGS[1:]
DO_VIEWER = "viewer" in ARGS[1:]
QUICK = "quick" in ARGS[1:]
os.makedirs(OUT, exist_ok=True)
REPO = os.path.dirname(os.path.dirname(HERE))
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "TarantulaMesh.luau")

# ---------------------------------------------------------------- the skeleton
# Must match Shared/Monsters/Tarantula.luau (scale 1). Base frame: the ground
# under the root, -z ahead.
HIPS = [(0.62, 1.0, -2.05), (0.8, 1.0, -1.62), (0.82, 1.0, -1.18), (0.66, 1.0, -0.78)]  # right legs I..IV
# Leg lengths after the reference female (Hamilton et al. 2016, ZooKeys 560,
# A. chalcodes): leg IV longest, then I, II, III; femur (with trochanter),
# patella + tibia, metatarsus + tarsus. Feet drawn in so the knees peak
# above the carapace, as on the photos.
LEGS = [(1.95, 1.8, 1.75), (1.85, 1.7, 1.75), (1.75, 1.55, 1.85), (2.1, 2.0, 2.3)]  # femur, tibia, tarsus
FEET = [(2.75, 0, -4.9), (3.9, 0, -2.55), (4.0, 0, 0.35), (3.0, 0, 3.05)]
PALP_HIP = (0.34, 0.95, -2.45)
PALP = (0.85, 0.8, 0.75)
PALP_FOOT = (0.95, 0, -3.8)
PALP_THICK = 0.78
ANKLE = math.radians(65)  # the foot part comes down at this angle from level
PEDICEL = (0, 1.15, -0.42)  # the abdomen pivots here
FANG_BASE = (0.25, 0.86, -2.88)  # right fang pivot; the left mirrors x
FANG_LEN = 0.62
REF = LEGS[0]  # the leg meshes are made for leg I's lengths
GAME_SCALE = 0.75  # Tarantula.VARIANTS scale: everything above times this in game
# Clinging (Tarantula.CLING): feet in its base frame on the player, in studs
# (the player's size): legs I over the shoulders, II round the upper arms to
# the back, III round the ribs, IV round the waist.
CLING_FEET = [(0.8, -0.8, -2.1), (1.9, -1.2, -1.3), (1.15, -1.1, -0.5), (1.05, -0.95, 0.15)]
CLING_PALP = (0.35, 0.25, -2.1)

# ---------------------------------------------------------------- colours (sRGB 0..255, stored as is)
C = {
    "cara": (214, 178, 134),      # blonde-tan hair over the carapace
    "caraDark": (150, 116, 82),   # fovea and grooves
    "caraHair": (240, 216, 176),
    "eye": (24, 18, 18),
    "jaw": (56, 36, 30),
    "jawHair": (150, 92, 62),     # reddish setae on the chelicerae
    "fang": (22, 16, 14),
    "fangBase": (92, 44, 30),
    "sternum": (38, 30, 26),
    "leg": (44, 30, 24),          # the femora: near black
    "legHair": (168, 128, 92),    # their hair tips
    "shin": (192, 148, 108),      # patella, tibia, metatarsus: light brown
    "shinHair": (232, 200, 156),
    "foot": (100, 72, 54),        # the tarsi: darker
    "pad": (36, 26, 22),          # the foot's scopula
    "abd": (92, 54, 36),
    "abdHair": (196, 112, 62),    # long red-orange hair
    "bald": (58, 52, 48),         # the dark patch it flicks its hairs from
    "spin": (70, 52, 42),
    "sand": (214, 180, 128),
    "sandDeep": (150, 118, 82),
    "silk": (222, 214, 198),
    "hole": (22, 17, 14),
    "holeRim": (88, 66, 46),
}


def lerp(a, b, t):
    t = min(max(t, 0.0), 1.0)
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def rgba(c):
    return (c[0] / 255, c[1] / 255, c[2] / 255, 1.0)


# ---------------------------------------------------------------- mesh building with colours
class Build:
    """A bmesh with a colour layer; every primitive is painted as it is made
    (a colour, or a function of the Roblox-space point)."""

    def __init__(self):
        self.bm = bmesh.new()
        self.col = self.bm.loops.layers.float_color.new("Col")

    def add(self, make, paint):
        self.bm.faces.ensure_lookup_table()
        n0 = len(self.bm.faces)
        make(self.bm)
        self.bm.faces.ensure_lookup_table()
        for i in range(n0, len(self.bm.faces)):
            for loop in self.bm.faces[i].loops:
                c = paint(Vector(lk.to_roblox(loop.vert.co))) if callable(paint) else paint
                loop[self.col] = rgba(c)

    def loft(self, keys, z0, z1, paint, samples=16, n=24):
        self.add(lambda bm: lk.loft(bm, keys, z0, z1, samples=samples, n=n), paint)

    def tube(self, stations, paint, n=12, per=3):
        self.add(lambda bm: lk.path_loft(bm, stations, n=n, rings_per_station=per), paint)

    def tuft(self, base, direction, length, width, out, c0, c1, bend=0.0, squash=0.4, n=4, samples=3):
        """One big clean fur spike (the wolves' style, cheap): a flat, curved
        blade lying back along the body, `width` across and `width * squash`
        thick (the flat side facing `out`), curling away from the body by
        `bend` * length, base colour c0 shading to a lighter tip c1. Sink the
        base into the surface. n=4, samples=3 is 24 triangles."""
        base, d, out = Vector(base), Vector(direction).normalized(), Vector(out).normalized()
        ax = d.cross(out)
        ax = ax.normalized() if ax.length > 1e-6 else d.orthogonal().normalized()
        ay = ax.cross(d).normalized()
        tip = base + d * length
        curl = ay * (bend * length)

        def at(t):
            return base + (tip - base) * t + curl * (t * t)

        def make(bm):
            rings = []
            for s in range(samples):
                t = s / samples
                c, r = at(t), width * (1 - t ** 1.6)  # a lock: full most of the way, pinched at the tip
                rings.append([bm.verts.new(lk.to_blender(c + ax * (r * math.cos(2 * math.pi * k / n))
                                                         + ay * (r * squash * math.sin(2 * math.pi * k / n))))
                              for k in range(n)])
            end = bm.verts.new(lk.to_blender(at(1.0)))
            root = bm.verts.new(lk.to_blender(base - d * width * 0.5))
            for ra, rb in zip(rings, rings[1:]):
                for k in range(n):
                    bm.faces.new((ra[k], ra[(k + 1) % n], rb[(k + 1) % n], rb[k]))
            for k in range(n):
                bm.faces.new((rings[-1][k], rings[-1][(k + 1) % n], end))
                bm.faces.new((rings[0][(k + 1) % n], rings[0][k], root))

        def paint(p):
            u = (p - base).dot(d) / length
            return lerp(c0, c1, max(u, 0.0) ** 0.8)
        self.add(make, paint)

    def ball(self, centre, r, paint, segs=10):
        self.add(lambda bm: lk.ball(bm, centre, r, segs=segs), paint)

    def finish(self, name):
        bm = self.bm
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        me = bpy.data.meshes.new(name)  # the glTF importer names the MeshPart after the mesh
        bm.to_mesh(me)
        bm.free()
        for poly in me.polygons:
            poly.use_smooth = True
        attr = me.color_attributes.get("Col")
        if attr:
            me.color_attributes.active_color = attr
            me.color_attributes.render_color_index = list(me.color_attributes).index(attr)
        obj = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(obj)
        return obj


pieces = {}  # name -> {obj, kind, at (Roblox), chord}


def piece(name, kind, build, chord=None, pivot=(0, 0, 0)):
    """Make a piece with build(B); centre it on its box (Roblox centres a
    MeshPart on its box). `at` = the box centre from `pivot` (for body
    pieces the base frame's origin; for joint pieces the joint axis middle)."""
    B = Build()
    build(B)
    bm = B.bm
    xs = [v.co.x for v in bm.verts]
    ys = [v.co.y for v in bm.verts]
    zs = [v.co.z for v in bm.verts]
    mid = Vector(((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, (min(zs) + max(zs)) / 2))
    bmesh.ops.translate(bm, verts=bm.verts, vec=-mid)
    obj = B.finish(name)
    at = Vector(lk.to_roblox(mid)) - Vector(pivot)
    pieces[name] = {"obj": obj, "kind": kind, "at": at, "chord": chord, "pivot": Vector(pivot)}
    return obj


# ---------------------------------------------------------------- the body
lk.reset_scene()

CARA_Z = (-2.5, -0.42)
# One smooth dome (user, 2026-12-03: "make his head a simpler shape"): the
# front rises gently to the eyes and the back slopes away, no separate eye
# mound and no painted grooves.
CARA_KEYS = [
    {"t": 0.0, "cy": 1.1, "rx": 0.36, "top": 0.16, "bot": 0.1, "p": 2.4},
    {"t": 0.08, "cy": 1.12, "rx": 0.64, "top": 0.38, "bot": 0.12, "p": 2.5},
    {"t": 0.24, "cy": 1.13, "rx": 0.84, "top": 0.46, "bot": 0.13, "p": 2.5},
    {"t": 0.5, "cy": 1.12, "rx": 0.94, "top": 0.36, "bot": 0.13, "p": 2.5},
    {"t": 0.76, "cy": 1.11, "rx": 0.88, "top": 0.27, "bot": 0.12, "p": 2.4},
    {"t": 0.93, "cy": 1.1, "rx": 0.62, "top": 0.18, "bot": 0.11, "p": 2.3},
    {"t": 1.0, "cy": 1.1, "rx": 0.3, "top": 0.08, "bot": 0.08, "p": 2.2},
]


def cara_paint(p):
    # Plain: a darker rim underneath, the front a shade lighter (thicker hair).
    if p.y < 1.06:
        return C["caraDark"]
    head = min(max((-(p.z) - 1.5) / 0.8, 0), 1)
    return lerp(C["cara"], C["caraHair"], 0.25 * head)


def carapace(B):
    # (user, 2026-12-03: least memory and best client fps; a few big fur
    # tufts like the wolves' instead of strand hair. The dome itself is bare.)
    B.loft(CARA_KEYS, *CARA_Z, cara_paint, samples=12, n=22)
    # A pale fringe: a few tufts along each side of the rim, swept back.
    z0, z1 = CARA_Z
    for t in (0.3, 0.48, 0.66, 0.84):
        for side in (-1, 1):
            at, out = lk.surface(CARA_KEYS, z0, z1, t, math.pi / 2 - side * (math.pi / 2 - 0.2))
            B.tuft(at - out * 0.03, Vector((out.x * 0.7, -0.15, 1)), 0.34, 0.07, out, C["cara"], C["caraHair"], bend=0.15)


EYES = [  # right side, set into the dome: (t along the carapace, angle off the top, radius); the left mirrors
    (0.13, 0.09, 0.085),  # the big front pair (these catch the light in the burrow)
    (0.085, 0.2, 0.05),
    (0.175, 0.22, 0.05),
    (0.13, 0.3, 0.04),
]  # (the dome's squared section spreads angles fast: these keep the cluster within about 0.3 of the middle)


def eyes(B):
    z0, z1 = CARA_Z
    for t, a, r in EYES:
        for side in (-1, 1):
            at, out = lk.surface(CARA_KEYS, z0, z1, t, math.pi / 2 - side * a)
            B.ball(tuple(at - out * r * 0.35), r, (255, 255, 255), segs=8 if r > 0.06 else 6)


def chelicerae(B):
    # Both jaws as one squared block with a dark seam down the middle, short
    # velvet hair (a simpler head: no pair of round balls).
    keys = [
        {"t": 0.0, "cy": 1.1, "rx": 0.46, "top": 0.26, "bot": 0.24, "p": 2.8},
        {"t": 0.4, "cy": 1.1, "rx": 0.5, "top": 0.27, "bot": 0.26, "p": 3.0},
        {"t": 0.8, "cy": 1.06, "rx": 0.45, "top": 0.23, "bot": 0.24, "p": 2.8},
        {"t": 1.0, "cy": 1.0, "rx": 0.32, "top": 0.12, "bot": 0.13, "p": 2.4},
    ]
    z0, z1 = -2.3, -3.1

    def paint(p):
        return lerp(C["jaw"], C["fang"], 0.8) if abs(p.x) < 0.04 else C["jaw"]

    B.loft(keys, z0, z1, paint, samples=8, n=24)


def sternum(B):
    B.loft([
        {"t": 0.0, "cy": 0.97, "rx": 0.3, "top": 0.1, "bot": 0.08},
        {"t": 0.2, "cy": 0.95, "rx": 0.55, "top": 0.12, "bot": 0.11, "p": 2.4},
        {"t": 0.6, "cy": 0.95, "rx": 0.6, "top": 0.12, "bot": 0.12, "p": 2.4},
        {"t": 1.0, "cy": 0.97, "rx": 0.3, "top": 0.1, "bot": 0.08},
    ], -2.35, -0.6, C["sternum"], samples=6, n=14)
    # The coxae: a thick stub out to every hip (and the pedipalps').
    for side in (-1, 1):
        for hip in HIPS + [PALP_HIP]:
            inner = Vector((side * 0.25, 0.97, hip[2] * 0.85 - 0.2))
            outer = Vector((side * hip[0], hip[1], hip[2]))
            r = 0.2 if hip is not PALP_HIP else 0.15
            B.tube([(tuple(inner), r * 0.9, r * 0.85, r * 0.85),
                    (tuple(inner.lerp(outer, 0.6)), r * 1.05, r, r),
                    (tuple(outer + (outer - inner).normalized() * 0.08), r * 0.95, r * 0.9, r * 0.9)],
                   C["leg"], n=8, per=1)
    # The waist, from under the carapace back into the abdomen.
    B.tube([((0, 1.08, -0.7), 0.22, 0.18, 0.18), ((0, 1.12, -0.4), 0.2, 0.17, 0.17),
            ((0, 1.15, -0.15), 0.22, 0.2, 0.2)], C["sternum"], n=8, per=1)


ABD_Z = (-0.55, 2.45)
ABD_KEYS = [
    {"t": 0.0, "cy": 1.16, "rx": 0.2, "top": 0.18, "bot": 0.18},
    {"t": 0.06, "cy": 1.2, "rx": 0.42, "top": 0.38, "bot": 0.32},
    {"t": 0.16, "cy": 1.32, "rx": 0.84, "top": 0.68, "bot": 0.56},
    {"t": 0.45, "cy": 1.42, "rx": 1.12, "top": 0.88, "bot": 0.72},
    {"t": 0.74, "cy": 1.42, "rx": 1.06, "top": 0.82, "bot": 0.68},
    {"t": 0.92, "cy": 1.38, "rx": 0.7, "top": 0.56, "bot": 0.46},
    {"t": 1.0, "cy": 1.34, "rx": 0.22, "top": 0.16, "bot": 0.15},
]


PATCH_R = 0.5  # the dark patch on top toward the rear


def abd_paint(p):
    # A bare darker patch on the back toward the rear (where it flicks hair from).
    rear = Vector((0, 2.15, 1.3))
    if p.y > 1.75 and (Vector((p.x * 0.9, p.y, p.z)) - rear).length < PATCH_R:
        return C["bald"]
    return C["abd"]


def abdomen(B):
    z0, z1 = ABD_Z
    B.loft(ABD_KEYS, z0, z1, abd_paint, samples=14, n=22)
    # Spinnerets: two fingers at the back.
    for side in (-1, 1):
        B.tube([((side * 0.1, 1.2, 2.2), 0.09, 0.08, 0.08), ((side * 0.2, 1.24, 2.6), 0.08, 0.075, 0.075),
                ((side * 0.27, 1.32, 2.85), 0.05, 0.05, 0.05)], C["spin"], n=5, per=1)
    # The fur: rows of big red-orange tufts swept back, longer on the sides
    # and toward the rear, none underneath; the dark patch on top (where it
    # flicks its itchy hairs from) stays bare.
    # A few broad locks lying close in overlapping rows (each row offset by
    # half a step), tips curling out: a shaggy coat, not quills.
    even = (-0.3, 0.45, 1.2, 1.94, 2.7, 3.45)
    odd = (0.08, 0.83, 1.57, 2.31, 3.06)
    rows = (  # (t along, angles round from +x (pi/2 = the top), length)
        (0.2, odd, 0.6), (0.4, even, 0.72), (0.6, odd, 0.8), (0.8, even, 0.8), (0.95, (0.6, 1.57, 2.54), 0.62),
    )
    patch = Vector((0, 2.15, 1.3))
    for r, (t, angles, length) in enumerate(rows):
        for i, th in enumerate(angles):
            at, out = lk.surface(ABD_KEYS, z0, z1, t, th)
            if at.y > 1.75 and (Vector((at.x * 0.9, at.y, at.z)) - patch).length < PATCH_R:
                continue
            L = length * (0.85 + 0.3 * (((r * 7 + i) * 0.618) % 1)) * (1 + 0.15 * abs(math.cos(th)))
            B.tuft(at - out * 0.06, out * 0.18 + Vector((0, 0.03, 1)), L, 0.3, out, C["abd"], C["abdHair"],
                   bend=0.35, squash=0.28, n=4, samples=3)


def fang(B):
    # Built pointing -z from its pivot at the origin, curving toward -y
    # (the game folds it back under the jaw, or swings it down to bite).
    keys = [
        {"t": 0.0, "rx": 0.11, "top": 0.1, "bot": 0.1},
        {"t": 0.3, "rx": 0.09, "top": 0.085, "bot": 0.085, "cy": -0.01},
        {"t": 0.7, "rx": 0.055, "top": 0.05, "bot": 0.05, "cy": -0.07},
        {"t": 1.0, "rx": 0.006, "top": 0.006, "bot": 0.006, "cy": -0.2},
    ]
    B.loft(keys, 0.08, -FANG_LEN, lambda p: lerp(C["fangBase"], C["fang"], (0.08 - p.z) / 0.3), samples=7, n=8)


piece("Carapace", "body", carapace)
piece("Eyes", "body", eyes)
piece("Chelicerae", "body", chelicerae)
piece("Sternum", "body", sternum)
piece("Abdomen", "abdomen", abdomen, pivot=PEDICEL)
piece("Fang", "fang", fang)


# ---------------------------------------------------------------- the legs
def leg_cuff(B, keys, z0, z1, t, length, base_c, tip_c, width=0.13):
    # Fur shown the stylized way (the wolves'): not hairs all over but a cuff
    # of a few broad overlapping locks round the end of the part, pointing
    # down the leg and flaring a little, over the joint (which also hides the
    # seam to the next piece). The rest of the leg stays smooth. These legs
    # are drawn ten times (eight legs, two palps): every triangle counts tenfold.
    for i, a in enumerate((-1.7, -0.85, 0.0, 0.85, 1.7)):
        at, out = lk.surface(keys, z0, z1, t, math.pi / 2 + a)
        L = length * (0.9 + 0.2 * ((i * 0.618) % 1))
        B.tuft(at - out * 0.05, out * 0.3 + Vector((0, 0, -1)), L, width, out, base_c, tip_c, bend=0.25, squash=0.3)


def thick(keys, k=1.15):
    """Leg keys made thicker: without strand hair the leg itself carries the bulk."""
    return [{**key, **{f: key[f] * k for f in ("rx", "top", "bot") if f in key}} for key in keys]


FEMUR_KEYS = thick([
    {"t": 0.0, "rx": 0.17, "top": 0.17, "bot": 0.17},
    {"t": 0.1, "rx": 0.21, "top": 0.22, "bot": 0.2, "p": 2.2},
    {"t": 0.5, "rx": 0.2, "top": 0.21, "bot": 0.19, "p": 2.2},
    {"t": 0.88, "rx": 0.19, "top": 0.2, "bot": 0.18, "p": 2.2},
    {"t": 1.0, "rx": 0.14, "top": 0.14, "bot": 0.13},
])


def femur(B):
    z0, z1 = REF[0] / 2 + 0.12, -REF[0] / 2 - 0.04
    B.loft(FEMUR_KEYS, z0, z1, C["leg"], samples=8, n=10)
    leg_cuff(B, FEMUR_KEYS, z0, z1, 0.8, 0.46, C["leg"], C["legHair"])


TIBIA_KEYS = thick([
    {"t": 0.0, "rx": 0.14, "top": 0.14, "bot": 0.13},
    {"t": 0.07, "rx": 0.195, "top": 0.205, "bot": 0.18},  # the patella (knee)
    {"t": 0.2, "rx": 0.17, "top": 0.18, "bot": 0.16},
    {"t": 0.26, "rx": 0.145, "top": 0.145, "bot": 0.135},  # patella / tibia joint
    {"t": 0.33, "rx": 0.175, "top": 0.18, "bot": 0.165, "p": 2.2},
    {"t": 0.88, "rx": 0.16, "top": 0.17, "bot": 0.15, "p": 2.2},
    {"t": 1.0, "rx": 0.12, "top": 0.12, "bot": 0.11},
])


def tibia_paint(p):
    # Light brown from the knee down (no stripes on A. chalcodes), a touch
    # darker where it meets the near-black femur.
    z0 = REF[1] / 2 + 0.06
    u = (z0 - p.z) / (REF[1] + 0.1)
    return lerp(lerp(C["leg"], C["shin"], 0.55), C["shin"], u / 0.12)


def tibia(B):
    z0, z1 = REF[1] / 2 + 0.06, -REF[1] / 2 - 0.04
    B.loft(TIBIA_KEYS, z0, z1, tibia_paint, samples=12, n=10)
    leg_cuff(B, TIBIA_KEYS, z0, z1, 0.8, 0.42, C["shin"], C["shinHair"])


TARSUS_KEYS = thick([
    {"t": 0.0, "rx": 0.12, "top": 0.12, "bot": 0.11},
    {"t": 0.08, "rx": 0.14, "top": 0.145, "bot": 0.13, "p": 2.2},
    {"t": 0.58, "rx": 0.125, "top": 0.125, "bot": 0.12, "p": 2.2, "cy": 0.0},
    {"t": 0.64, "rx": 0.1, "top": 0.1, "bot": 0.095, "cy": 0.01},  # metatarsus / tarsus
    {"t": 0.7, "rx": 0.125, "top": 0.12, "bot": 0.115, "cy": 0.02},
    {"t": 0.93, "rx": 0.14, "top": 0.11, "bot": 0.14, "p": 2.4, "cy": 0.07},  # the padded foot
    {"t": 1.0, "rx": 0.07, "top": 0.05, "bot": 0.07, "cy": 0.1},
])


def tarsus(B):
    z0, z1 = REF[2] / 2 + 0.06, -REF[2] / 2
    def paint(p):
        # Metatarsus light brown, the tarsus (the last third) darker, its pad dark.
        if p.z < z1 + 0.5 and p.y < -0.02:
            return C["pad"]
        u = (z0 - p.z) / (z0 - z1)
        return lerp(C["shin"], C["foot"], (u - 0.55) / 0.12)
    B.loft(TARSUS_KEYS, z0, z1, paint, samples=12, n=10)


piece("Femur", "limb", femur, chord=REF[0])
piece("Tibia", "limb", tibia, chord=REF[1])
piece("Tarsus", "limb", tarsus, chord=REF[2])


# ---------------------------------------------------------------- the burrow
def mound_height(r, a):
    """A low rim of dug sand, sloping out to the ground; heavier on the side
    it dumps its digging, a bit uneven all round."""
    wob = 1 + 0.18 * math.sin(3 * a + 0.4) + 0.1 * math.sin(7 * a + 1.3) + 0.06 * math.sin(13 * a)
    spoil = 1 + 0.4 * max(0.0, math.cos(a - 0.6)) ** 2
    k = min(max((r - 1.5) / 0.6, 0.0), 1.0)
    side = 1 + (spoil - 1) * k * k * (3 - 2 * k)
    if r <= 1.5:
        h = 0.05 + (r - 1.32) / 0.18 * 0.25
    elif r <= 1.75:
        h = 0.3 + 0.04 * math.sin((r - 1.5) / 0.25 * math.pi)
    else:
        h = 0.3 * max(0.0, 1 - (r - 1.75) / (1.15 * side)) ** 1.6
    return h * wob * side


def burrow_mound(B):
    rings = [1.32, 1.44, 1.6, 1.75, 2.0, 2.4, 2.9, 3.4]
    n = 24
    verts = []
    for r in rings:
        row = []
        for k in range(n):
            a = 2 * math.pi * k / n
            rr = r * (1 + 0.05 * math.sin(5 * a + r))
            row.append((rr * math.cos(a), mound_height(r, a), rr * math.sin(a)))
        verts.append(row)

    def make(bm):
        vs = [[bm.verts.new(lk.to_blender(p)) for p in row] for row in verts]
        bottom = [[bm.verts.new(lk.to_blender((p[0], -0.05, p[2]))) for p in row] for row in (verts[0], verts[-1])]
        for a, b in zip(vs, vs[1:]):
            for k in range(n):
                bm.faces.new((a[k], b[k], b[(k + 1) % n], a[(k + 1) % n]))
        for k in range(n):  # close the inner and outer edges down to a flat base
            bm.faces.new((bottom[0][k], vs[0][k], vs[0][(k + 1) % n], bottom[0][(k + 1) % n]))
            bm.faces.new((vs[-1][k], bottom[1][k], bottom[1][(k + 1) % n], vs[-1][(k + 1) % n]))
            bm.faces.new((bottom[0][(k + 1) % n], bottom[1][(k + 1) % n], bottom[1][k], bottom[0][k]))

    def paint(p):
        r = math.hypot(p.x, p.z)
        return lerp(C["sandDeep"], C["sand"], (r - 1.32) / 0.45)
    B.add(make, paint)


def burrow_silk(B):
    # A silk collar lining the rim, and a few trip lines out across the sand.
    n = 24
    def make(bm):
        rows = []
        for r, y, th in ((1.36, 0.07, 0.0), (1.47, 0.25, 0.0), (1.57, 0.31, 0.0)):
            rows.append([(r * math.cos(2 * math.pi * k / n), y + 0.03 * math.sin(5 * k), r * math.sin(2 * math.pi * k / n)) for k in range(n)])
        outer = [[bm.verts.new(lk.to_blender((p[0], p[1] + 0.03, p[2]))) for p in row] for row in rows]
        inner = [[bm.verts.new(lk.to_blender((p[0] * 0.985, p[1], p[2] * 0.985))) for p in row] for row in rows]
        for layer in (outer, inner):
            for a, b in zip(layer, layer[1:]):
                for k in range(n):
                    bm.faces.new((a[k], b[k], b[(k + 1) % n], a[(k + 1) % n]))
        for k in range(n):
            for i in (0, -1):
                bm.faces.new((outer[i][k], outer[i][(k + 1) % n], inner[i][(k + 1) % n], inner[i][k]))
    B.add(make, C["silk"])
    for k in range(4):
        a = 2 * math.pi * (k + 0.3 * math.sin(k * 2.1)) / 4 + 0.4
        d = Vector((math.cos(a), 0, math.sin(a)))
        reach = 1.5 + 1.1 * ((k * 0.618) % 1)
        stations = []
        for i in range(5):
            r = 1.58 + reach * i / 4
            stations.append((tuple(d * r + Vector((0, mound_height(r, a) + 0.025, 0))), 0.012 - 0.0015 * i, 0.008, 0.008))
        B.tube(stations, C["silk"], n=3, per=2)


def burrow_hole(B):
    # The dark hole the tarantula hides in: a dark disc just over the ground
    # inside the rim (everything under it is out of sight), shading up to
    # the rim.
    n = 24
    radii = [0.95, 1.22, 1.42]

    def ring(bm, r, y):
        return [bm.verts.new(lk.to_blender((r * math.cos(2 * math.pi * k / n), y, r * math.sin(2 * math.pi * k / n)))) for k in range(n)]

    def make(bm):
        top_c = bm.verts.new(lk.to_blender((0, 0.07, 0)))
        bot_c = bm.verts.new(lk.to_blender((0, 0.02, 0)))
        rows = [ring(bm, r, 0.07 + (0.012 if r > 1.2 else 0)) for r in radii]
        bottom = ring(bm, radii[-1], 0.02)
        for k in range(n):
            j = (k + 1) % n
            bm.faces.new((top_c, rows[0][j], rows[0][k]))
            for a, b in zip(rows, rows[1:]):
                bm.faces.new((a[k], a[j], b[j], b[k]))
            bm.faces.new((rows[-1][k], rows[-1][j], bottom[j], bottom[k]))
            bm.faces.new((bot_c, bottom[k], bottom[j]))
    B.add(make, lambda p: lerp(C["hole"], C["holeRim"], (math.hypot(p.x, p.z) - 1.0) / 0.42))


piece("BurrowMound", "burrow", burrow_mound)
piece("BurrowSilk", "burrow", burrow_silk)
piece("BurrowHole", "burrow", burrow_hole)


# ---------------------------------------------------------------- posing (renders; Client TarantulaRenderer does the same)
def V(t):
    return Vector(t)


def mirror(p):
    return Vector((-p[0], p[1], p[2]))


CM = Matrix(((-1, 0, 0, 0), (0, 0, 1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))  # Roblox <-> Blender (its own inverse)


def frame(origin, forward, up):
    """A Roblox-space frame (4x4) like CFrame.lookAt(origin, origin + forward, up)."""
    f = V(forward).normalized()
    u = V(up)
    u = (u - f * u.dot(f)).normalized()
    r = f.cross(u)  # Roblox right = look x up
    m = Matrix.Identity(4)
    for i in range(3):
        m[i][0], m[i][1], m[i][2], m[i][3] = r[i], u[i], -f[i], origin[i]
    return m


def put(obj, m, at, stretch=1.0, thick=1.0):
    """Place a piece: frame `m` (Roblox) at its joint axis middle / pivot,
    box centre `at` off it, stretched along its length."""
    s = Matrix.Diagonal((thick, thick, stretch, 1))
    obj.matrix_world = CM @ m @ s @ Matrix.Translation(at) @ CM
    obj.hide_render = False


copies = []


def copy(name):
    o = pieces[name]["obj"].copy()
    bpy.context.scene.collection.objects.link(o)
    copies.append(o)
    return o


def clear_copies():
    for o in copies:
        bpy.data.objects.remove(o)
    copies.clear()


def span(obj, name, a, b, up, thick=1.0):
    """A limb part from joint a to joint b: stretched to the distance, `thick`
    times its made width (the kind's scale, times the pedipalps' thinning)."""
    p = pieces[name]
    length = (b - a).length
    put(obj, frame((a + b) / 2, b - a, up), p["at"], length / p["chord"], thick)


def solve_leg(hip, foot, lengths, up, ankle=ANKLE):
    """Femur + tibia by two-bone IK to the ankle; the foot part comes down to
    the foot at `ankle` from level (the same as Tarantula.legPoints)."""
    l1, l2, l3 = lengths
    up = up.normalized()
    inward = hip - foot
    inward = inward - up * inward.dot(up)
    inward = inward.normalized() if inward.length > 1e-4 else V((0, 0, 1))
    want = foot + up * (l3 * math.sin(ankle)) + inward * (l3 * math.cos(ankle))
    out = (foot - hip)
    out = (out - up * out.dot(up)).normalized()
    knee, reached = lk.ik2(hip, want, l1, l2, up + out * 0.35)
    return knee, reached, reached + (foot - want)


def pose_leg(body, hip, foot, lengths, sc, thick=1.0, ankle=ANKLE):
    """body: the body frame (Roblox 4x4, scaled by sc); hip in body space
    (scale 1), foot in world."""
    up = (body.to_3x3() @ V((0, 1, 0))).normalized()
    h = body @ V(hip)
    knee, ank, f = solve_leg(h, foot, [L * sc for L in lengths], up, ankle)
    thick *= sc
    out = (f - h)
    out = (out - up * out.dot(up)).normalized()
    pole = up + out * 0.35
    span(copy("Femur"), "Femur", h, knee, pole, thick)
    span(copy("Tibia"), "Tibia", knee, ank, pole, thick)
    span(copy("Tarsus"), "Tarsus", ank, f, pole + out * 0.6, thick)


def pose(base, *, sc=1.0, lift=0.0, pitch=0.0, abd_pitch=0.0, fang=0.0, feet=None, palps=None, legs_up=None,
         legs_at=None, palps_at=None, body_only=False):
    """base: the base frame (ground under the root, unscaled); sc: the kind's
    scale. feet: world points per leg (right I..IV then left I..IV), default
    = rest. fang 0 folded, 1 out and down (biting). legs_up: {(side, leg):
    foot point in BODY space (scale 1)}; legs_at: the same in world space."""
    base = base @ Matrix.Scale(sc, 4)
    body = base @ Matrix.Translation(V((0, lift, 0)))
    pivot = V((0, 1.0, -1.4))
    body = body @ Matrix.Translation(pivot) @ Matrix.Rotation(-pitch, 4, "X") @ Matrix.Translation(-pivot)
    for name in ("Carapace", "Eyes", "Chelicerae", "Sternum"):
        put(copy(name), body, pieces[name]["at"])
    abd = body @ Matrix.Translation(V(PEDICEL)) @ Matrix.Rotation(abd_pitch, 4, "X")
    put(copy("Abdomen"), abd, pieces["Abdomen"]["at"])
    for side in (1, -1):
        b = V(FANG_BASE) if side == 1 else mirror(FANG_BASE)
        folded = V((-side * 0.25, 0.15, 1))  # back under the jaw, tips in
        biting = V((side * 0.05, -1, -0.45))
        d = folded.lerp(biting, fang).normalized()
        dw = body.to_3x3() @ d
        upw = body.to_3x3() @ V((0, -1, 0)).lerp(V((0, 0, -1)), fang)
        put(copy("Fang"), frame(body @ b, dw, upw) @ Matrix.Scale(sc, 4), pieces["Fang"]["at"])
    if body_only:
        return body
    i = 0
    for side in (1, -1):
        for k in range(4):
            hip = V(HIPS[k]) if side == 1 else mirror(HIPS[k])
            if legs_at and (side, k) in legs_at:
                foot = V(legs_at[(side, k)])
            elif legs_up and (side, k) in legs_up:
                foot = body @ V(legs_up[(side, k)])
            elif feet:
                foot = feet[i]
            else:
                rest = V(FEET[k]) if side == 1 else mirror(FEET[k])
                foot = base @ rest
            pose_leg(body, hip, foot, LEGS[k], sc)
            i += 1
        ph = V(PALP_HIP) if side == 1 else mirror(PALP_HIP)
        if palps_at:
            pf = V(palps_at) if side == 1 else mirror(palps_at)
        elif palps:
            pf = body @ (V(palps) if side == 1 else mirror(palps))
        else:
            pf = base @ (V(PALP_FOOT) if side == 1 else mirror(PALP_FOOT))
        pose_leg(body, ph, pf, PALP, sc, PALP_THICK, ankle=math.radians(35))
    return body


def hide_originals():
    for p in pieces.values():
        p["obj"].hide_render = True


def figure(base):
    """A player-sized stand-in (about 5.2 studs tall), for scale and the cling shot."""
    B = Build()
    grey = (120, 132, 150)
    parts = [((0, 3.0, 0), (2.0, 2.0, 1.0)), ((0, 4.6, 0), (1.2, 1.2, 1.2)), ((-0.5, 1.0, 0), (0.95, 2.0, 0.95)),
             ((0.5, 1.0, 0), (0.95, 2.0, 0.95)), ((-1.5, 3.0, 0), (0.95, 2.0, 0.95)), ((1.5, 3.0, 0), (0.95, 2.0, 0.95))]
    def make(bm):
        for c, s in parts:
            r = bmesh.ops.create_cube(bm, size=1)
            for v in r["verts"]:
                p = Vector(lk.to_roblox(v.co))
                v.co = lk.to_blender(base @ Vector((c[0] + p.x * s[0], c[1] + p.y * s[1], c[2] + p.z * s[2])))
    B.add(make, grey)
    o = B.finish("Figure")
    copies.append(o)
    return o


# ---------------------------------------------------------------- export for Roblox
def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(t):
    return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"


def size_of(obj):
    xs = [c.co.x for c in obj.data.vertices]
    ys = [c.co.y for c in obj.data.vertices]
    zs = [c.co.z for c in obj.data.vertices]
    return (max(xs) - min(xs), max(zs) - min(zs), max(ys) - min(ys))  # Roblox axes


def tris(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


if DO_EXPORT:
    objs = [p["obj"] for p in pieces.values()]
    for o in objs:
        o.matrix_world = Matrix()
    glb = os.path.join(OUT, "Tarantula.glb")
    for o in bpy.context.scene.objects:
        o.select_set(False)
    for o in objs:
        o.hide_render = False
        o.select_set(True)
    kw = dict(filepath=glb, export_format="GLB", use_selection=True, export_yup=True, export_apply=False)
    try:
        bpy.ops.export_scene.gltf(export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True, **kw)
    except TypeError:
        bpy.ops.export_scene.gltf(**kw)
    total = sum(tris(o) for o in objs)
    print(f"exported {len(objs)} pieces ({total} triangles) to {glb}")
    for name, p in pieces.items():
        print(f"  {name}: {tris(p['obj'])} tris")

    rows = []
    for name, p in pieces.items():
        chord = f", chord = {num(p['chord'])}" if p["chord"] else ""
        rows.append(f'\t\t{name} = {{ kind = "{p["kind"]}", size = {vec(size_of(p["obj"]))}, at = {vec(p["at"])}{chord} }},')
    text = f'''--!strict
--[[
	TarantulaMesh: every piece of the Blender tarantula and its burrow, at
	scale 1 (Roblox axes, studs). GENERATED by tools/monsters/tarantula.py
	(export); don't edit by hand, change the script and export again.

	The meshes are the Model asset MonsterArt.tarantula, one MeshPart per
	piece, named as here (ReplicatedStorage.Art.tarantula once ArtService
	has loaded it). They carry mesh vertex colours: the game leaves them
	white, except Eyes (no colours of their own: the game colours them).

	kind   body     rides the body: `at` is its box centre in the body's frame
	       abdomen  pivots at the waist (Tarantula.PEDICEL): `at` from there
	       fang     pivots at its base, pointing along its -z: `at` from there
	       limb     a leg part spanning two joints (Femur, Tibia, Tarsus);
	                the pedipalps use them thinner
	       burrow   the burrow, its centre on the ground: `at` from there
	size   its size at scale 1
	at     the box centre from its pivot or joint axis middle (Roblox centres
	       a MeshPart on its box)
	chord  limb parts: the joint distance they were made for; the game
	       stretches them in proportion for other legs
	Limb parts run along z: near joint +z, far joint -z, back (dorsal) side +y.
]]

export type Piece = {{ kind: string, size: Vector3, at: Vector3, chord: number? }}

local TarantulaMesh: {{ pieces: {{ [string]: Piece }} }} = {{
	pieces = {{
{chr(10).join(rows)}
	}},
}}

return TarantulaMesh
'''
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(text)
    print(f"wrote {TABLE}")


# ---------------------------------------------------------------- renders
def to_linear_all():
    """Show the stored (sRGB) colours as Roblox will: Blender treats the
    float colours as linear, so convert them for the previews."""
    for ob in bpy.context.scene.objects:
        if ob.type != "MESH":
            continue
        attr = ob.data.color_attributes.get("Col")
        if attr is None or ob.data.get("linear"):
            continue
        arr = np.zeros(len(attr.data) * 4, dtype=np.float32)
        attr.data.foreach_get("color", arr)
        c = arr.reshape(-1, 4)
        rgb = c[:, :3]
        c[:, :3] = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
        attr.data.foreach_set("color", arr)
        ob.data["linear"] = True


def set_eye_colour(rgb):
    attr = pieces["Eyes"]["obj"].data.color_attributes.get("Col")
    c = [((x / 255) / 12.92 if x / 255 <= 0.04045 else ((x / 255 + 0.055) / 1.055) ** 2.4) for x in rgb]
    for d in attr.data:
        d.color = (*c, 1)


def shoot(name, loc, look, lens=40):
    sc = bpy.context.scene
    sc.camera = lk.camera(f"Cam_{name}", loc, look, lens)
    sc.render.filepath = os.path.join(OUT, f"tarantula_{name}.png")
    bpy.ops.render.render(write_still=True)
    print("rendered", sc.render.filepath)


def ground_plane(colour=C["sand"], y=0.0):
    B = Build()
    def make(bm):
        for p in ((-60, y, -60), (60, y, -60), (60, y, 60), (-60, y, 60)):
            bm.verts.new(lk.to_blender(p))
        bm.verts.ensure_lookup_table()
        bm.faces.new(bm.verts[:4])
    B.add(make, colour)
    return B.finish("Ground")


if DO_RENDER or DO_VIEWER:
    scene = bpy.context.scene
    scene.render.resolution_x, scene.render.resolution_y = (960, 540) if QUICK else (1280, 720)
    scene.display.shading.color_type = "VERTEX"
    scene.view_settings.exposure = 0.7
    gp = ground_plane()
    to_linear_all()
    hide_originals()

if DO_VIEWER:
    pose(Matrix.Identity(4))
    dg = bpy.context.evaluated_depsgraph_get()
    mat = bpy.data.materials.new("Matte")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (1, 1, 1, 1)
        bsdf.inputs["Metallic"].default_value = 0.0
        bsdf.inputs["Roughness"].default_value = 0.7
    set_eye_colour((30, 22, 22))
    for o in copies:
        o.data = o.data.copy()
        o.data.materials.clear()
        o.data.materials.append(mat)
    for o in bpy.context.scene.objects:
        o.select_set(False)
    for o in copies:
        o.select_set(True)
    path = os.path.join(OUT, "tarantula_view.glb")
    kw = dict(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=True)
    try:
        bpy.ops.export_scene.gltf(export_vertex_color="ACTIVE", **kw)
    except TypeError:
        bpy.ops.export_scene.gltf(**kw)
    print("viewer glb", path)
    clear_copies()

if DO_RENDER:
    I = Matrix.Identity(4)
    set_eye_colour((26, 20, 20))
    # Idle: standing, palps down, fangs folded.
    pose(I)
    shoot("front34", (8.5, 6.0, -9.5), (0, 1.0, -0.6), 40)
    shoot("side", (13, 2.2, -0.4), (0, 1.1, -0.4), 40)
    shoot("front", (0, 2.6, -12), (0, 1.0, -1.2), 40)
    shoot("top", (0.01, 16, -0.6), (0, 0, -0.6), 40)
    shoot("head", (1.4, 3.6, -7.8), (0, 1.15, -2.2), 50)
    clear_copies()
    if not QUICK:
        # The threat pose: front raised, legs I and II up and spread, palps
        # up, fangs out.
        pose(I, lift=0.3, pitch=-0.7, abd_pitch=-0.55, fang=1.0,
             legs_up={(1, 0): (1.9, 2.4, -5.0), (-1, 0): (-1.9, 2.4, -5.0), (1, 1): (3.1, 1.9, -3.4), (-1, 1): (-3.1, 1.9, -3.4)},
             palps=(0.9, 1.5, -4.0))
        shoot("threat", (8.0, 4.2, -10.5), (0, 1.8, -1.2), 40)
        clear_copies()
        # The leap out of a burrow: all legs thrown forward and wide, fangs open.
        hole = copy("BurrowMound"); put(hole, Matrix.Translation(V((0, 0, 3))), pieces["BurrowMound"]["at"])
        silk = copy("BurrowSilk"); put(silk, Matrix.Translation(V((0, 0, 3))), pieces["BurrowSilk"]["at"])
        dark = copy("BurrowHole"); put(dark, Matrix.Translation(V((0, 0, 3))), pieces["BurrowHole"]["at"])
        base = Matrix.Translation(V((0, 2.4, -1.0))) @ Matrix.Rotation(0.35, 4, "X")
        body = base
        up_feet = {}
        for side in (1, -1):
            up_feet[(side, 0)] = (side * 2.1, 2.2, -4.2)
            up_feet[(side, 1)] = (side * 3.4, 1.4, -2.8)
            up_feet[(side, 2)] = (side * 3.6, 0.2, -0.4)
            up_feet[(side, 3)] = (side * 2.4, -0.4, 2.4)
        pose(base, fang=1.0, legs_up=up_feet, palps=(0.6, 1.6, -3.6), abd_pitch=0.15)
        shoot("leap", (9.5, 4.0, -10.0), (0, 1.8, -0.5), 38)
        clear_copies()
        # Lurking in the burrow (Shared Tarantula.LURK, Client RIM_FEET): nose
        # up in the hole, the top of its head and its glinting eyes at the rim,
        # front legs and palps out over it (user: "stick out slightly").
        set_eye_colour((255, 120, 40))
        for nm in ("BurrowMound", "BurrowSilk", "BurrowHole"):
            put(copy(nm), I, pieces[nm]["at"])
        gp.hide_render = True
        under = ground_plane(C["sand"], 0.0)
        copies.append(under)
        lurk = Matrix.Translation(V((0, -1.8, 0.25))) @ Matrix.Rotation(0.65, 4, "X")
        rim = {}
        for side in (1, -1):
            rim[(side, 0)] = (side * 1.4, 0.3, -2.3)
            rim[(side, 1)] = (side * 1.9, 0.12, -1.05)
            rim[(side, 2)] = (side * 1.45, -1.1, 0.35)
            rim[(side, 3)] = (side * 1.1, -1.9, 1.15)
        pose(lurk, legs_at=rim, palps_at=(0.5, 0.32, -2.05))
        # (everything under the hole's disc is out of sight in game: the
        # ground there is solid; here the ground plane hides it the same way)
        shoot("burrow", (5.5, 5.5, -7.5), (0, 0.4, 0), 36)
        clear_copies()
        gp.hide_render = False
        set_eye_colour((26, 20, 20))
        # Clinging to a player: on their chest, legs wrapped round them, fangs in.
        fig = figure(Matrix.Identity(4))
        cling = frame(V((0, 2.1, -0.5)), V((0, 1, 0)), V((0, 0, -1)))  # its belly on their chest, head up
        wrap = {}
        for side in (1, -1):
            for k, f in enumerate(CLING_FEET):
                wrap[(side, k)] = tuple(cling @ (V(f) if side == 1 else mirror(f)))
        palp_at = cling @ V(CLING_PALP)
        palp_right = tuple(palp_at)
        pose(cling, sc=GAME_SCALE, lift=-0.7, pitch=-0.25, abd_pitch=-0.5, fang=0.8, legs_at=wrap, palps_at=palp_right)
        shoot("cling", (6.5, 4.6, -8.0), (0, 2.8, 0), 40)
        shoot("cling_back", (-4.5, 4.6, 8.5), (0, 2.8, 0), 40)
        clear_copies()
