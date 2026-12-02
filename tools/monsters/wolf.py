"""
The Wolf and the Dire Wolf, v3: sculpted monsters (user, 2026-12-01: "the
models look super rudimentary ... i want them to look like a single body,
blended together so it looks like its a real animal. i want the eyes and
faces to be pretty realistic both in face, and in detail. I want the wolves
to actually look like scary wolf monsters").

Made with tools/monsters/sculptkit.py (see there): anatomy as overlapping
forms, fused into ONE skin, then detailed on the dense skin (eye sockets and
lids, nostrils, snarl wrinkles, an angry furrowed brow, fur strands), painted
point by point, and (export) baked onto a game-weight copy as colour, normal
and roughness maps.

  Wolf   a snarling timber wolf: lips drawn back off the gums and fangs,
         wrinkled muzzle, heavy brows over amber eyes, raised hackles and a
         shaggy ruff, dark back grizzled pale, pale underside
  Dire   the second reference: black, a towering mane over hunched
         shoulders, the back falling to low hips, a heavy head carried low,
         blood on its muzzle, long fangs and claws, pale ghost eyes

Contract with the game (Client CanineRenderer, Shared.Tables.CanineMesh):
the bones and each body's joints are READ from CanineMesh and kept (the gait
is tuned to them). Rigid pieces: Jaw (on `hinge`, with the lower teeth, lips
and tongue in it). The eyes are part of the head.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/wolf.py -- <out folder> [render] [export] [wolf] [dire] [fine]
"""

import math
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402
from mathutils.bvhtree import BVHTree  # noqa: E402

import loftkit as lk  # noqa: E402
import sculptkit as sk  # noqa: E402
from sculptkit import Forms, Sculpt, Tube, log  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
FLAGS = ARGS[1:]
DO_RENDER = "render" in FLAGS
DO_EXPORT = "export" in FLAGS
ONLY = [b for b in ("wolf", "dire") if b in FLAGS] or ["wolf", "dire"]
VOXEL = 0.016 if "fine" in FLAGS else 0.019
os.makedirs(OUT, exist_ok=True)
REPO = os.path.dirname(os.path.dirname(HERE))
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "CanineMesh.luau")


# ---------------------------------------------------------------- the game's skeleton (read, not invented)
def read_table():
    text = open(TABLE, encoding="utf-8").read()
    i = text.index("\tbones = {")
    j = text.index("\n\t},", i)
    bones = []
    for name, a, b, parent in re.findall(r'\["([^"]+)"\] = \{ from = "([^"]+)", to = "([^"]+)", parent = ("[^"]+"|nil) \}', text[i:j]):
        bones.append((name, a, b, None if parent == "nil" else parent.strip('"')))
    bodies = {}
    for which in ("wolf", "dire"):
        i = text.index("\t" + which + " = {")
        j = text.index("\t\trigid = {", i)
        blk = text[i:j]
        hinge = tuple(float(x) for x in re.search(r"hinge = Vector3.new\(([^)]*)\)", blk).group(1).split(","))
        joints = {n: tuple(float(x) for x in v.split(",")) for n, v in re.findall(r'\["([^"]+)"\] = Vector3.new\(([^)]*)\)', blk)}
        bodies[which] = {"hinge": hinge, "joints": joints}
    return text, bones, bodies


TABLE_TEXT, BONES, GAME = read_table()


# ---------------------------------------------------------------- the two bodies
# The head is drawn once, for the wolf (absolute studs, scale 1); the dire wolf's
# is the same head moved onto its own stop joint and scaled (`head_scale`).
WOLF_STOP = Vector((0, 4.32, -3.6))

WOLF = {
    "head_scale": 1.0,
    "brow_anger": 1.0,
    "fang": 1.0,
    "snarl": 1.0,
    "trunk": [
        ((0, 4.40, -3.00), 0.42, 0.38, 0.40),
        ((0, 4.24, -2.78), 0.66, 0.58, 0.64),       # the back of the head into the ruff
        ((0, 3.94, -2.30), 0.80, 0.72, 0.86),       # the neck
        ((0, 3.46, -1.72), 0.90, 0.86, 1.12),       # the chest, deep
        ((0, 3.28, -1.22), 0.90, 0.88, 1.00),       # the withers
        ((0, 3.26, -0.42), 0.84, 0.80, 0.88),       # the ribs
        ((0, 3.40, 0.60), 0.70, 0.62, 0.60),        # the loin, tucked up
        ((0, 3.44, 1.45), 0.78, 0.60, 0.68),        # the croup
        ((0, 3.52, 2.05), 0.56, 0.44, 0.50),
        ((0, 3.66, 2.40), 0.26, 0.24, 0.24),        # the root of the tail
    ],
    "tail": [
        ((0, 3.68, 2.30), 0.20, 0.20, 0.20),
        ((0, 3.30, 3.12), 0.34, 0.31, 0.34),
        ((0, 2.62, 3.92), 0.36, 0.32, 0.36),
        ((0, 2.10, 4.42), 0.24, 0.21, 0.24),
        ((0, 1.92, 4.60), 0.05, 0.05, 0.05),
    ],
    "front": [
        ((0.44, 3.25, -1.45), 0.48, 0.30, 0.30),    # inside the chest
        ((0.52, 2.72, -1.38), 0.45, 0.30, 0.30),    # the shoulder and upper arm
        ((0.56, 2.10, -1.28), 0.34, 0.26, 0.26),    # the elbow
        ((0.56, 1.30, -1.38), 0.26, 0.21, 0.21),    # the forearm
        ((0.56, 0.62, -1.50), 0.21, 0.19, 0.19),    # the wrist
        ((0.56, 0.30, -1.62), 0.21, 0.20, 0.20),
    ],
    "hind": [
        ((0.44, 3.30, 1.68), 0.54, 0.32, 0.32),     # inside the hips
        ((0.56, 2.86, 1.50), 0.60, 0.33, 0.33),     # the thigh
        ((0.60, 2.30, 1.22), 0.44, 0.29, 0.29),     # the stifle
        ((0.60, 1.66, 1.72), 0.31, 0.24, 0.24),     # the gaskin
        ((0.60, 1.05, 2.15), 0.22, 0.19, 0.19),     # the hock
        ((0.60, 0.55, 2.00), 0.20, 0.18, 0.18),
        ((0.60, 0.30, 1.92), 0.20, 0.19, 0.19),
    ],
    "paws": {"front": ((0.56, 0.15, -1.80), -1.98), "hind": ((0.60, 0.15, 1.76), 1.58)},   # centre, z of the toes
    "muscles": [   # centre (right side), radii: shoulder, upper arm, thigh, gaskin, chest
        ((0.60, 3.30, -1.55), (0.30, 0.55, 0.42)),
        ((0.58, 2.55, -1.32), (0.24, 0.42, 0.30)),
        ((0.62, 3.15, 1.60), (0.32, 0.62, 0.56)),
        ((0.60, 1.85, 1.66), (0.22, 0.36, 0.26)),
        ((0.30, 2.90, -1.95), (0.32, 0.45, 0.30)),
    ],
    "ruff": 0.62, "hackles": 0.58, "coat": 0.30, "tail_fur": 0.50, "claw": 0.13,
    "neck_z": -2.78,
    "pal": {
        "back": (36, 32, 29), "grizzle": (168, 154, 132), "side": (108, 94, 78), "belly": (196, 184, 162),
        "leg": (154, 128, 96), "paw": (128, 110, 88), "tan": (156, 120, 82),
        "face_dark": (62, 55, 49), "face_pale": (200, 186, 160), "mask": (34, 30, 28), "ear_in": (150, 128, 112),
        "nose": (20, 19, 19), "lip": (24, 21, 21), "gum": (96, 44, 48), "gum_spot": (30, 22, 24), "mouth": (64, 26, 30),
        "tooth": (232, 224, 204), "tooth_root": (176, 150, 104), "tongue": (150, 62, 70),
        "iris": (212, 150, 46), "iris_rim": (96, 58, 20), "sclera": (70, 40, 30), "pupil": (6, 5, 5),
        "claw": (34, 30, 28), "pad": (30, 28, 28),
    },
}

DIRE = {
    "head_scale": 1.16,
    "brow_anger": 1.35,
    "fang": 1.45,
    "snarl": 1.2,
    "trunk": [
        ((0, 4.36, -3.20), 0.50, 0.44, 0.46),
        ((0, 4.22, -2.95), 0.80, 0.66, 0.74),
        ((0, 4.08, -2.40), 0.94, 0.94, 1.00),       # a massive neck
        ((0, 3.80, -1.72), 1.02, 1.16, 1.30),       # the hump over the shoulders
        ((0, 3.58, -1.05), 0.98, 1.08, 1.12),
        ((0, 3.44, -0.32), 0.86, 0.80, 0.90),
        ((0, 3.40, 0.60), 0.68, 0.58, 0.56),        # a starved, tucked waist
        ((0, 3.36, 1.42), 0.80, 0.54, 0.68),        # hips, lower than the shoulders
        ((0, 3.42, 2.00), 0.56, 0.42, 0.50),
        ((0, 3.50, 2.34), 0.26, 0.24, 0.24),
    ],
    "tail": [
        ((0, 3.52, 2.25), 0.22, 0.22, 0.22),
        ((0, 3.04, 3.04), 0.27, 0.25, 0.27),
        ((0, 2.36, 3.74), 0.28, 0.25, 0.28),
        ((0, 1.78, 4.18), 0.19, 0.17, 0.19),
        ((0, 1.56, 4.38), 0.05, 0.05, 0.05),
    ],
    "front": [
        ((0.48, 3.45, -1.38), 0.52, 0.33, 0.33),
        ((0.58, 2.86, -1.30), 0.48, 0.31, 0.31),
        ((0.62, 2.20, -1.20), 0.38, 0.29, 0.29),
        ((0.62, 1.38, -1.32), 0.30, 0.25, 0.25),
        ((0.62, 0.66, -1.45), 0.25, 0.23, 0.23),
        ((0.62, 0.34, -1.56), 0.25, 0.24, 0.24),
    ],
    "hind": [
        ((0.46, 3.22, 1.60), 0.54, 0.33, 0.33),
        ((0.60, 2.80, 1.42), 0.58, 0.32, 0.32),
        ((0.64, 2.25, 1.06), 0.46, 0.30, 0.30),
        ((0.64, 1.64, 1.56), 0.33, 0.26, 0.26),
        ((0.64, 1.05, 2.00), 0.25, 0.22, 0.22),
        ((0.64, 0.58, 1.86), 0.23, 0.22, 0.22),
        ((0.64, 0.34, 1.78), 0.23, 0.22, 0.22),
    ],
    "paws": {"front": ((0.62, 0.17, -1.78), -2.00), "hind": ((0.64, 0.17, 1.70), 1.50)},
    "muscles": [
        ((0.66, 3.55, -1.50), (0.34, 0.62, 0.46)),
        ((0.62, 2.62, -1.25), (0.27, 0.46, 0.32)),
        ((0.64, 3.05, 1.50), (0.33, 0.60, 0.55)),
        ((0.64, 1.82, 1.52), (0.24, 0.38, 0.28)),
        ((0.32, 3.10, -1.95), (0.36, 0.50, 0.34)),
    ],
    "ruff": 0.95, "hackles": 0.95, "coat": 0.42, "tail_fur": 0.62, "claw": 0.26,
    "neck_z": -2.95,
    "pal": {
        "back": (14, 13, 15), "grizzle": (64, 62, 70), "side": (24, 23, 26), "belly": (34, 32, 36),
        "leg": (26, 25, 28), "paw": (20, 19, 21), "tan": (30, 28, 32),
        "face_dark": (16, 15, 17), "face_pale": (34, 32, 36), "mask": (8, 8, 9), "ear_in": (40, 30, 32),
        "nose": (8, 8, 8), "lip": (20, 10, 12), "gum": (128, 26, 32), "gum_spot": (40, 14, 18), "mouth": (84, 14, 20),
        "tooth": (226, 214, 186), "tooth_root": (150, 110, 70), "tongue": (140, 34, 42),
        "iris": (196, 220, 236), "iris_rim": (70, 90, 110), "sclera": (120, 24, 24), "pupil": (4, 4, 4),
        "claw": (200, 188, 160), "pad": (18, 17, 18),
        "blood": (100, 8, 12),
    },
}
BODIES = {"wolf": WOLF, "dire": DIRE}
HARD = ("tooth", "claw", "eye", "nose")


def V(*a):
    return Vector(a)


def mirror(p):
    return Vector((-p[0], p[1], p[2]))


def chain(F, pts, r, squash=1.0, up=None, flow=None, n=10):
    for a, b in zip(pts, pts[1:]):
        F.capsule(a, b, r, r, flow=flow, n=n, squash=squash, up=up)


def surface(F, target, direction, reach=1.6):
    """The outermost surface of the forms so far, along `direction` through `target`."""
    tree = BVHTree.FromBMesh(F.bm)
    d = Vector(direction).normalized()
    origin = Vector(target) + d * reach
    hit = tree.ray_cast(lk.to_blender(origin), lk.to_blender(-d))
    if hit[0] is None:
        return Vector(target)
    return Vector(lk.to_roblox(hit[0]))


class Head:
    """Places the wolf's head drawing on a body: p(x, y, z) is a point of the
    drawing, s the scale (radii and lengths)."""

    def __init__(self, joints, spec):
        self.stop = Vector(joints["stop"])
        self.s = spec["head_scale"]
        self.joints = joints

    def p(self, x, y, z):
        return self.stop + (Vector((x, y, z)) - WOLF_STOP) * self.s


# ---------------------------------------------------------------- 1 the forms
def head_forms(F, H, spec):
    """The head: skull, cheeks, the snarling muzzle with its gums and upper
    teeth, the nose, the eyes in their lids under heavy brows, the ears.
    Returns what the detail and paint passes need to know."""
    s, p = H.s, H.p
    info = {"eyes": []}
    # Profile and sections of a grey wolf's head: a broad skull, the forehead
    # falling to the stop, a long muzzle, squarish and wider at the lips than
    # across the bridge, and a narrow underline.
    F.tag = "head"
    rows = [  # z, centre y, half width, top, bottom, power, narrow top, narrow bottom
        (-2.70, 4.42, 0.50, 0.42, 0.46, 2.2, 0.10, 0.25),
        (-2.95, 4.47, 0.60, 0.48, 0.52, 2.2, 0.15, 0.30),
        (-3.20, 4.48, 0.63, 0.47, 0.52, 2.3, 0.20, 0.35),
        (-3.42, 4.46, 0.56, 0.40, 0.47, 2.3, 0.25, 0.32),
        (-3.60, 4.41, 0.43, 0.30, 0.39, 2.4, 0.28, 0.20),
        (-3.80, 4.36, 0.34, 0.24, 0.33, 2.6, 0.30, 0.05),
        (-4.05, 4.31, 0.285, 0.21, 0.28, 2.7, 0.30, 0.0),
        (-4.30, 4.27, 0.245, 0.19, 0.245, 2.7, 0.28, 0.0),
        (-4.50, 4.245, 0.205, 0.17, 0.215, 2.6, 0.22, 0.0),
        (-4.62, 4.235, 0.15, 0.13, 0.155, 2.3, 0.15, 0.0),
    ]
    head = Tube([(tuple(p(0, y, z)), hw * s, top * s, bot * s, pw, nt, nb) for z, y, hw, top, bot, pw, nt, nb in rows])
    F.tube(head, cols=40, step=0.04, reverse=True)
    info["head_tube"] = head

    # The nose: on the end of the muzzle.
    tip = surface(F, p(0, 4.26, -4.4), (0, 0, -1))
    nose = tip + Vector((0, 0.02 * s, 0.035 * s))
    info["nose"] = nose
    F.tag = "nose"
    F.ball(nose, (0.15 * s, 0.115 * s, 0.11 * s), flow=(0, 0, 1))

    # The eyes, set in the skull under the brow, looking forward and a little out.
    for sd in (1, -1):
        g = Vector((0.40 * sd, 0.06, -0.9)).normalized()
        hit = surface(F, p(0.33 * sd, 4.60, -3.47), g)
        r = 0.08 * s
        e = hit - g * (r * 1.12)
        a = g.cross(Vector((0, 1, 0))).normalized()          # toward the outer corner
        if a.x * sd < 0:
            a = -a
        v = a.cross(g).normalized()
        if v.y < 0:
            v = -v
        slant = math.radians(13)                              # the outer corner higher
        a, v = (a * math.cos(slant) + v * math.sin(slant)).normalized(), (v * math.cos(slant) - a * math.sin(slant)).normalized()
        info["eyes"].append((e, g, a, v, r))

    # The snarl: the lips drawn up off the gums, the gums and the upper teeth bare.
    snarl = spec["snarl"]
    for sd in (1, -1):
        def q(x, y, z, sd=sd):
            return p(x * sd, y, z)
        F.tag = "lip"
        lift = 0.06 * snarl
        # The lip lies down at the corner and is drawn up over the fang: the snarl is in front.
        lip = [q(0.30, 4.02, -3.10), q(0.285, 4.05, -3.50), q(0.26, 4.11 + lift * 0.7, -3.88),
               q(0.21, 4.15 + lift, -4.20), q(0.13, 4.12 + lift * 0.7, -4.44), q(0.075, 4.10, -4.52)]
        chain(F, lip, 0.03 * s, flow=(0, 0, 1))
        F.tag = "gum"
        gum = [q(0.245, 4.06, -3.78), q(0.215, 4.085, -4.10), q(0.15, 4.085, -4.40), q(0.06, 4.075, -4.49)]
        chain(F, gum, 0.036 * s, flow=(0, 0, 1))
        info.setdefault("lips", []).append(lip)
        info.setdefault("gums", []).append(gum)

    # Fur on the head: a ruff swept back off the cheeks, short fur over the crown.
    # (the head tube runs back to front, so "back" is negative here)
    tuft_field(F, head, 90, (0.0, 0.30), (0.18, 0.44), 0.34 * s, 0.25, -1.0, 0.3, 0.055 * s, seed=41)

    # The ears: laid back a little, broad at the base.
    root, tip_ = Vector(H.joints["earBase.R"]), Vector(H.joints["earTip.R"])
    lean = Vector((0.04, -0.06, 0.16)) * s
    F.tag = "head"
    info["ears"] = []
    for sd in (1, -1):
        r0 = Vector((root.x * sd, root.y, root.z)) + Vector((0.04 * sd, 0.02, 0)) * s
        t0 = Vector((tip_.x * sd, tip_.y, tip_.z)) + Vector((lean.x * sd, lean.y, lean.z))
        F.spike(r0, t0, 0.25 * s, bend=Vector((0, 0, 0.05 * s)), n=12, samples=8, squash=0.34, up=Vector((0, 0, 1)),
                power=1.05, tip_r=0.02)
        info["ears"].append((r0, t0))
    return info


def tufts_on_ball(F, centre, radii, count, keep, length, flow, sd, r, seed):
    """Fur locks rooted on an ellipsoid where keep(direction) holds, swept along `flow` (x mirrored by sd)."""
    rng = np.random.default_rng(seed)
    c = Vector(centre)
    fl = Vector((flow[0] * (sd or 1), flow[1], flow[2])).normalized()
    made, tries = 0, 0
    while made < count and tries < count * 40:
        tries += 1
        d = Vector(rng.normal(0, 1, 3)).normalized()
        if not keep(d):
            continue
        pt = c + Vector((d.x * radii[0], d.y * radii[1], d.z * radii[2]))
        n = Vector((d.x / radii[0], d.y / radii[1], d.z / radii[2])).normalized()
        L = length * (0.65 + 0.7 * rng.random())
        go = (fl + n * 0.35 + Vector(rng.normal(0, 0.12, 3))).normalized()
        root = pt - n * 0.03
        F.spike(root, root + go * L, r * (0.8 + 0.4 * rng.random()), bend=n * (0.08 * L), n=7, samples=5, squash=0.5, up=n,
                power=1.1, tip_r=0.008)
        made += 1


def clump_field(F, tube, count, t_span, u_span, length, thick, width, lift, back, droop, seed, both=True):
    """Soft fur clumps on a tube: overlapping ellipsoids lying along the fur's flow,
    lifted a little at their tips. A fluffy coat rather than blades."""
    rng = np.random.default_rng(seed)
    down = Vector((0, -1, 0))

    def val(f, t, u):
        return f(t, u) if callable(f) else f

    tag = F.tag
    F.tag = "fur"
    for _ in range(count):
        t = t_span[0] + (t_span[1] - t_span[0]) * rng.random()
        u = u_span[0] + (u_span[1] - u_span[0]) * rng.random()
        if both and rng.random() < 0.5:
            u = -u
        pt, n = tube.point(t, u), tube.normal(t, u)
        tan = tube.frame(t)[0]
        L = val(length, t, u) * (0.7 + 0.6 * rng.random())
        if L < 0.04:
            continue
        d = tan * val(back, t, u) + n * val(lift, t, u) + down * val(droop, t, u)
        d = (d - n * d.dot(n) * 0.7).normalized()                    # lie mostly along the surface
        d = (d + Vector(rng.normal(0, 0.1, 3))).normalized()
        side = n.cross(d).normalized()
        nn = d.cross(side).normalized()
        if nn.dot(n) < 0:
            nn = -nn
        th = val(thick, t, u) * (0.8 + 0.4 * rng.random())
        centre = pt + d * (L * 0.42) + nn * (th * 0.35)
        F.ball(centre, (val(width, t, u) * (0.8 + 0.4 * rng.random()), th, L * 0.55),
               axes=(tuple(side), tuple(nn), tuple(d)), flow=tuple(d), segs=12)
    F.tag = tag


def tuft_field(F, tube, count, t_span, u_span, length, lift, back, droop, r, seed, both=True, sink=0.05):
    """Fur clumps rooted on a tube: each a tapering curved spike that lies along
    the fur's flow. length/lift/back/droop: numbers, or functions of (t, u)."""
    rng = np.random.default_rng(seed)
    down = Vector((0, -1, 0))

    def val(f, t, u):
        return f(t, u) if callable(f) else f

    tag = F.tag
    F.tag = "tuft"
    for _ in range(count):
        t = t_span[0] + (t_span[1] - t_span[0]) * rng.random()
        u = u_span[0] + (u_span[1] - u_span[0]) * rng.random()
        if both and rng.random() < 0.5:
            u = -u
        pt, n = tube.point(t, u), tube.normal(t, u)
        tan = tube.frame(t)[0]
        L = val(length, t, u) * (0.7 + 0.6 * rng.random())
        if L < 0.04:
            continue
        d = tan * val(back, t, u) + n * val(lift, t, u) + down * val(droop, t, u)
        d = (d.normalized() + Vector(rng.normal(0, 0.12, 3))).normalized()
        root = pt - n * min(sink, 0.025)
        F.spike(root, root + d * L, r * (0.8 + 0.4 * rng.random()), bend=n * (0.1 * L) + down * (0.06 * L), n=7, samples=6,
                squash=0.5, up=n, power=1.5, tip_r=0.006)
    F.tag = tag


def paw(F, centre, toe_z, sd, claw, front):
    c = Vector((centre[0] * sd, centre[1], centre[2]))
    F.tag = "fur"
    F.ball(c, (0.2, 0.15, 0.24), flow=(0, -1, 0))
    ahead = -1 if toe_z < centre[2] else 1          # which way the toes point (always -z here)
    for k, dx in enumerate((-0.15, -0.052, 0.052, 0.15)):
        dz = 0.07 if k in (0, 3) else 0.0
        t = Vector((c.x + dx, 0.1, toe_z + dz * -ahead))
        F.tag = "fur"
        F.ball(t, (0.072, 0.085, 0.1), flow=(0, 0, ahead))
        F.tag = "pad"
        F.ball(t + Vector((0, -0.055, 0.01)), (0.06, 0.035, 0.07))
        F.tag = "claw"
        base = t + Vector((0, 0.02, 0.07 * ahead))
        F.spike(base, base + Vector((dx * 0.25, -0.09 - claw * 0.3, (0.07 + claw) * ahead)), 0.034 + claw * 0.06,
                bend=Vector((0, 0.03 + claw * 0.15, 0)), n=8, samples=5, power=1.1, tip_r=0.004)
    F.tag = "pad"
    F.ball(c + Vector((0, -0.12, 0.06 * -ahead)), (0.13, 0.05, 0.12))


def body_forms(which, spec, joints):
    F = Forms()
    H = Head(joints, spec)
    info = head_forms(F, H, spec)
    F.tag = "fur"
    trunk = Tube(spec["trunk"])
    F.tube(trunk, cols=36, step=0.08)
    tail = Tube(spec["tail"])
    F.tube(tail, cols=20, step=0.07)
    for key in ("front", "hind"):
        for sd in (1, -1):
            st = [((s_[0][0] * sd, s_[0][1], s_[0][2]), *s_[1:]) for s_ in spec[key]]
            leg = Tube(st, ref=(1, 0, 0))
            F.tag = "fur"
            F.tube(leg, cols=20, step=0.08)
            centre, toe_z = spec["paws"][key]
            paw(F, centre, toe_z, sd, spec["claw"], key == "front")
            # feathering down the back of the upper leg
            tuft_field(F, leg, 26, (0.08, 0.5), (0.34, 0.5), 0.2 * (spec["coat"] / 0.3), 0.15, 0.3, 1.0, 0.05,
                       seed=(7 if key == "front" else 9) + (1 if sd > 0 else 2) + (100 if which == "dire" else 0), both=False)
    for c, radii in spec["muscles"]:
        for sd in (1, -1):
            F.tag = "fur"
            F.ball(Vector((c[0] * sd, c[1], c[2])), radii, flow=(0, -0.4, 1))

    # Fur clumps: the ruff and mane, raised hackles down the back, a shaggy coat, the belly fringe, the tail.
    ruff, hackles, coat = spec["ruff"], spec["hackles"], spec["coat"]
    # The coat is the skin's own relief (combed locks) and the fur shader; spiky fur
    # only where a wolf's outline is ragged: mane, ruff, belly fringe, breeches, tail.
    tuft_field(F, trunk, 130, (0.04, 0.42), (0.0, 0.16), ruff * 0.8, 0.3, 1.0, 0.0, 0.065, seed=11)          # the mane
    tuft_field(F, trunk, 110, (0.02, 0.20), (0.18, 0.46), ruff * 0.7, 0.25, 1.0, 0.35, 0.065, seed=12)       # the ruff's edge
    tuft_field(F, trunk, 70, (0.22, 0.62), (0.0, 0.06),
               lambda t, u: hackles * 0.7 * (1.0 - 0.7 * (t - 0.22) / 0.4), 0.7, 0.75, 0.0, 0.06, seed=13)   # hackles along the spine
    tuft_field(F, trunk, 90, (0.24, 0.72), (0.42, 0.5), coat * 1.1, 0.1, 0.55, 1.0, 0.06, seed=15)          # the belly fringe
    tuft_field(F, trunk, 60, (0.78, 0.98), (0.25, 0.45), coat * 1.1, 0.15, 0.7, 0.8, 0.06, seed=14)         # the breeches
    tuft_field(F, tail, 150, (0.04, 1.0), (0.0, 0.5),
               lambda t, u: spec["tail_fur"] * 0.8 * (0.7 + 0.5 * math.sin(math.pi * min(t * 1.3, 1))), 0.2, 1.0, 0.1, 0.07, seed=16)
    return F, info


def jaw_forms(H, spec):
    """The lower jaw (a rigid piece on the hinge): chin, lower lips, gums, teeth, tongue."""
    s, p = H.s, H.p
    F = Forms()
    F.tag = "muzzle"
    F.tube(Tube([
        (tuple(p(0, 3.98, -3.05)), 0.33 * s, 0.10 * s, 0.22 * s, 2.4),
        (tuple(p(0, 3.96, -3.45)), 0.26 * s, 0.08 * s, 0.19 * s, 2.5),
        (tuple(p(0, 3.97, -3.85)), 0.215 * s, 0.07 * s, 0.16 * s, 2.5),
        (tuple(p(0, 3.99, -4.20)), 0.185 * s, 0.06 * s, 0.13 * s, 2.4),
        (tuple(p(0, 4.00, -4.42)), 0.13 * s, 0.05 * s, 0.09 * s, 2.2),
        (tuple(p(0, 4.00, -4.50)), 0.05 * s, 0.03 * s, 0.04 * s),
    ]), cols=24, step=0.05, reverse=True)
    F.tag = "tongue"
    F.capsule(p(0, 4.05, -3.15), p(0, 4.06, -4.28), 0.135 * s, 0.11 * s, n=14, squash=0.38, up=Vector((0, 1, 0)))
    fang = spec["fang"]
    for sd in (1, -1):
        def q(x, y, z, sd=sd):
            return p(x * sd, y, z)
        F.tag = "lip"
        chain(F, [q(0.30, 4.02, -3.10), q(0.245, 4.03, -3.60), q(0.205, 4.04, -4.00), q(0.165, 4.04, -4.30), q(0.08, 4.04, -4.47)],
              0.034 * s, flow=(0, 0, 1))
        F.tag = "gum"
        chain(F, [q(0.25, 4.05, -3.25), q(0.205, 4.06, -3.65), q(0.17, 4.07, -4.02), q(0.135, 4.07, -4.30), q(0.06, 4.07, -4.44)],
              0.036 * s, flow=(0, 0, 1))
    return F


def teeth(H, spec, lower):
    """Upper or lower teeth as one smooth piece: incisors, a long curved fang, the cheek teeth."""
    s, p = H.s, H.p
    fang = spec["fang"]
    F = Forms()
    F.tag = "tooth"
    for sd in (1, -1):
        def q(x, y, z, sd=sd):
            return p(x * sd, y, z)
        if not lower:
            F.spike(q(0.185, 4.10, -4.20), q(0.18, 4.10 - 0.42 * fang, -4.26), 0.052 * s, bend=Vector((0, 0, 0.04 * s)),
                    n=14, samples=10, power=1.35, tip_r=0.003)
            for x, z, h, r in ((0.045, -4.47, 0.12, 0.026), (0.105, -4.44, 0.13, 0.029)):
                F.spike(q(x, 4.09, z), q(x * 1.04, 4.09 - h, z - 0.015), r * s, n=10, samples=5, power=0.7, tip_r=0.009)
            for z, h, r in ((-4.00, 0.13, 0.044), (-3.78, 0.16, 0.048), (-3.56, 0.17, 0.052), (-3.34, 0.22, 0.064)):
                F.spike(q(0.235, 4.07, z), q(0.24, 4.07 - h, z - 0.02), r * s, n=10, samples=6, squash=0.45,
                        up=Vector((1, 0, 0)), power=0.95, tip_r=0.005)
        else:
            F.spike(q(0.14, 4.04, -4.32), q(0.15, 4.04 + 0.27 * fang, -4.37), 0.044 * s, bend=Vector((0, 0, 0.03 * s)),
                    n=14, samples=10, power=1.3, tip_r=0.003)
            for x, z in ((0.035, -4.45), (0.085, -4.42)):
                F.spike(q(x, 4.04, z), q(x, 4.14, z - 0.01), 0.022 * s, n=10, samples=4, power=0.7, tip_r=0.007)
            for z, h, r in ((-4.08, 0.09, 0.036), (-3.88, 0.11, 0.04), (-3.66, 0.12, 0.044), (-3.42, 0.16, 0.056)):
                F.spike(q(0.185, 4.04, z), q(0.19, 4.04 + h, z - 0.02), r * s, n=10, samples=6, squash=0.45,
                        up=Vector((1, 0, 0)), power=0.95, tip_r=0.005)
    obj, _, _, _ = F.finish("LowerTeeth" if lower else "Teeth")
    for poly in obj.data.polygons:
        poly.use_smooth = True
    return obj


def tooth_material(spec):
    pal = spec["pal"]
    m = bpy.data.materials.new("Tooth")
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*sk.srgb_to_linear(np.array(pal["tooth"]) / 255.0), 1)
    bsdf.inputs["Roughness"].default_value = 0.28
    if "Subsurface Weight" in bsdf.inputs:
        bsdf.inputs["Subsurface Weight"].default_value = 0.15
    return m


# ---------------------------------------------------------------- 3 detail, 4 paint
def hardness(S):
    w = np.ones(len(S.P))
    w[S.is_tag(*HARD)] = 0.1
    w[S.is_tag("lid", "lip", "gum")] = 0.45
    w[S.is_tag("tuft")] = 0.3
    return w


def detail_head(S, H, info, spec):
    s, p = H.s, H.p
    nose = info["nose"]
    # Nostrils: comma-shaped openings, and the groove down the middle of the nose.
    S.dent(nose + Vector((0.062 * s, -0.012 * s, -0.095 * s)), (0.034 * s, 0.026 * s, 0.07 * s), (0.35, 0.05, 1))
    S.groove((0, nose.y + 0.03 * s, nose.z - 0.11 * s), (0, nose.y - 0.11 * s, nose.z - 0.07 * s), 0.016 * s, 0.022 * s, mirror=False)
    # The snarl: folds across the bridge of the muzzle and up from the lip toward the eye.
    snarl = spec["snarl"]
    for k in range(5):
        z = -3.70 - 0.085 * k
        S.groove(p(-0.22, 4.49 - 0.018 * k, z + 0.03), p(0.0, 4.53 - 0.018 * k, z - 0.02), 0.022 * s, 0.055 * s * snarl, mirror=False)
        S.groove(p(0.0, 4.53 - 0.018 * k, z - 0.02), p(0.22, 4.49 - 0.018 * k, z + 0.03), 0.022 * s, 0.055 * s * snarl, mirror=False)
    for k in range(4):
        S.groove(p(0.25, 4.24 + 0.035 * k, -4.0 + 0.07 * k), p(0.30, 4.42 + 0.03 * k, -3.70 + 0.06 * k), 0.02 * s, 0.045 * s * snarl)
    # Whisker pads either side of the upper lip.
    S.swell(p(0.2, 4.2, -4.28), 0.11 * s, 0.03 * s)
    # The eye sockets: an almond opening carved into the skull down to the eyeball,
    # so the skin round it is the lids; a fold over the upper lid.
    for e, g, a, v, r in info["eyes"]:
        if e.x < 0:
            continue
        S.dent(tuple(e + g * (r * 1.1)), (0.098 * s, 0.042 * s, r * 1.25), tuple(-g), axes=(tuple(a), tuple(v), tuple(g)))
        S.groove(tuple(e + v * (0.075 * s) - a * (0.08 * s) + g * (0.04 * s)), tuple(e + v * (0.08 * s) + a * (0.09 * s) + g * (0.02 * s)),
                 0.014 * s, 0.012 * s)
    # The brow ridge over each eye, heavier at its inner end (a frown), the cheekbone, the jaw muscle.
    for e, g, a, v, r in info["eyes"]:
        if e.x < 0:
            continue
        S.swell(tuple(e + v * (0.12 * s) - a * (0.05 * s) + g * (0.0 * s)), 0, 0.045 * s * spec["brow_anger"],
                radii=(0.15 * s, 0.065 * s, 0.11 * s), axes=(tuple(a), tuple(v), tuple(g)))
    S.swell(p(0.44, 4.36, -3.30), 0, 0.05 * s, radii=(0.16 * s, 0.1 * s, 0.32 * s))
    S.swell(p(0.46, 4.12, -3.0), 0, 0.06 * s, radii=(0.2 * s, 0.22 * s, 0.28 * s))
    # The brow furrowed: deep lines between the eyes.
    anger = spec["brow_anger"]
    S.groove(p(0, 4.80, -3.55), p(0, 4.66, -3.70), 0.02 * s, 0.03 * s * anger, mirror=False)
    S.groove(p(0.07, 4.80, -3.56), p(0.045, 4.66, -3.70), 0.016 * s, 0.022 * s * anger)
    # Hollow the ears.
    for r0, t0 in info["ears"]:
        if r0.x < 0:
            continue
        axis = (t0 - r0)
        S.dent(r0 + axis * 0.42 + Vector((0, 0, -0.07 * s)), (0.1 * s, 0.24 * s, 0.09 * s), (0, 0.05, 1),
               axes=((1, 0, 0), tuple(axis.normalized()), tuple(Vector((1, 0, 0)).cross(axis.normalized()))))


def lerp(a, b, w):
    a = np.asarray(a, dtype=np.float64)
    b = np.asarray(b, dtype=np.float64)
    w = np.asarray(w, dtype=np.float64)
    if w.ndim == 1:
        w = w[:, None]
    return a + (b - a) * w


def paint(S, spec, info, H, jaw=False):
    pal = {k: np.array(v, dtype=np.float64) for k, v in spec["pal"].items()}
    n = len(S.P)
    P = S.P
    x, y, z = P[:, 0], P[:, 1], P[:, 2]
    N = S.blur(S.normals(), 4)
    N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-9
    up = N[:, 1]
    rel = getattr(S, "relief", np.full(n, 0.5))
    locks = S.strands(4.0, 3.0, seed=31, sharp=1.0)
    mottle = sk.vnoise(P * 2.2, 77)

    # The coat: dark along the back, grizzled; paler down the sides; pale underneath.
    back = sk.smoothstep((up - 0.15) / 0.6)
    belly = sk.smoothstep((-up - 0.2) / 0.5)
    C = lerp(pal["side"], pal["back"], back)
    C = lerp(C, pal["belly"], belly)
    # Legs: the coat runs down onto them, warming to tan, cream below the knee and
    # on the inside; a dark stripe down the front of each foreleg.
    legs = sk.smoothstep((2.6 - y) / 0.7) * sk.smoothstep((np.abs(x) - 0.3) / 0.15)
    leg = lerp(C, pal["tan"] * 1.05, sk.smoothstep((2.5 - y) / 0.8))
    leg = lerp(leg, pal["leg"] * 1.15, sk.smoothstep((1.3 - y) / 0.6) * (0.55 + 0.45 * sk.vnoise(P * 3.0, 19)))
    inside = sk.smoothstep((-N[:, 0] * np.sign(x) - 0.2) / 0.5)
    leg = lerp(leg, pal["belly"], inside * 0.6)
    stripe = sk.smoothstep((-N[:, 2] - 0.55) / 0.25) * (z < -0.8) * sk.smoothstep((1.9 - y) / 0.3) * sk.smoothstep((y - 0.4) / 0.2)
    leg = lerp(leg, pal["side"] * 0.6, stripe * 0.8)
    leg = lerp(leg, pal["paw"], sk.smoothstep((0.45 - y) / 0.3))
    C = lerp(C, leg, legs)
    flank = sk.smoothstep((np.abs(up) - 0.0) / 0.5) * 0 + (1 - back) * (1 - belly)
    C = lerp(C, pal["tan"], flank * 0.35 * sk.vnoise(P * 0.9, 12))
    C *= (0.82 + 0.36 * mottle)[:, None]
    # Strands: dark roots, light tips; grizzled guard hairs on the back.
    C *= (0.84 + 0.32 * rel)[:, None]
    grizzle = sk.smoothstep((rel - 0.62) / 0.25) * (0.35 + 0.65 * back) * (0.6 + 0.4 * locks)
    C = lerp(C, pal["grizzle"], grizzle * 0.7)

    # The head: dark crown and bridge, pale cheeks and lips, a dark mask round the eyes.
    head = sk.smoothstep((spec["neck_z"] - z) / 0.35) if not jaw else np.ones(n)
    # A grey wolf's face: grey-brown crown and bridge, cream lips, cheeks and
    # throat, cream spots over the inner eyes, dark round the eyes and a dark
    # line back from each eye's outer corner, tan on the ears and the cheek ruff.
    eye_y = info["eyes"][0][0].y if info["eyes"] else H.p(0, 4.58, 0).y
    low = sk.smoothstep((eye_y - 0.06 * H.s - y) / (0.16 * H.s))                 # below the eye line
    side = sk.smoothstep((0.75 - up) / 0.6)
    top = np.clip(sk.smoothstep((up + 0.1) / 0.8) * (1 - 0.8 * low), 0, 1) * (0.85 + 0.3 * sk.vnoise(P * 3.0, 41))
    face = lerp(pal["face_pale"], pal["face_dark"], np.clip(top, 0, 1))
    face = lerp(face, pal["tan"], 0.45 * side * (1 - low) * sk.vnoise(P * 2.0, 43))
    bridge = sk.smoothstep((up - 0.45) / 0.35) * sk.smoothstep((H.p(0, 0, -3.5).z - z) / (0.2 * H.s))
    face = lerp(face, pal["face_dark"] * 1.45, np.clip(bridge * 0.85, 0, 1))
    whisk = sk.smoothstep((sk.perlin(P * np.array([40.0, 40.0, 14.0]) / H.s, 61) - 0.55) / 0.15)
    pad = S.near_point(tuple(H.p(0.2, 4.2, -4.28)), 0.12 * H.s)
    face = lerp(face, pal["mask"], whisk * pad * 0.8)
    for e, g, a, v, r in info["eyes"]:
        spot = np.array(e - a * (0.06 * H.s) + v * (0.17 * H.s) + g * (0.02 * H.s))
        face = lerp(face, pal["face_pale"], 0.8 * (1 - sk.smoothstep(np.linalg.norm(P - spot, axis=1) / (0.08 * H.s))))
        line = S.near_line(tuple(e + a * (0.12 * H.s)), tuple(e + a * (0.42 * H.s) - v * (0.05 * H.s)), 0.05 * H.s, mirror=False)
        face = lerp(face, pal["mask"], 0.75 * line)
    face *= (0.86 + 0.28 * rel)[:, None]
    for e, g, a, v, r in info["eyes"]:
        d = np.linalg.norm(P - np.array(e), axis=1)
        face = lerp(face, pal["mask"], 0.85 * (1 - sk.smoothstep((d - r * 1.0) / (0.2 * H.s))))
    for r0, t0 in info.get("ears", []):
        mid = r0 + (t0 - r0) * 0.45
        inner = S.near_point(tuple(mid), 0.22 * H.s, mirror=False) * sk.smoothstep((-N[:, 2] - 0.15) / 0.4)
        face = lerp(face, pal["ear_in"], inner)
        tipm = S.near_point(tuple(t0), 0.22 * H.s, mirror=False)
        face = lerp(face, pal["mask"], tipm * 0.7)
    C = lerp(C, face, head)
    if "blood" in pal:                                         # the dire wolf's bloody muzzle and chest
        nose = info.get("nose")
        smear = sk.smoothstep((z - (nose.z if nose is not None else -5)) / 0.2) * sk.smoothstep(((-3.95 if not jaw else -3.7) - z) / 0.5)
        smear *= sk.smoothstep((sk.vnoise(P * 5.0, 5) - 0.35) / 0.25) * sk.smoothstep((0.2 - up) / 0.6)
        C = lerp(C, pal["blood"] * (0.7 + 0.5 * mottle[:, None]), smear * 0.9)

    # The mouth, inside: the palate and the floor of the mouth.
    if not jaw:
        inside = (y < H.p(0, 4.08, 0).y) & (np.abs(x) < 0.22 * H.s) & (z < H.p(0, 0, -3.25).z) & (head > 0.5)
        C[inside] = pal["mouth"] * (0.7 + 0.4 * mottle[inside, None])

    # What each point is.
    def put(tag, colour, w=None):
        m = S.is_tag(tag)
        if w is not None:
            m = m & w
        C[m] = colour[m] if np.ndim(colour) == 2 else colour
    put("nose", pal["nose"] * (0.75 + 0.5 * sk.vnoise(P * 40.0, 3))[:, None])
    lipline = np.zeros(n)
    for line in info.get("lips", []):
        for a_, b_ in zip(line, line[1:]):
            lipline = np.maximum(lipline, S.near_line(tuple(a_), tuple(b_), 0.05 * H.s, mirror=False))
    gumline = np.zeros(n)
    for line in info.get("gums", []):
        for a_, b_ in zip(line, line[1:]):
            gumline = np.maximum(gumline, S.near_line(tuple(a_), tuple(b_), 0.055 * H.s, mirror=False))
    lipm = S.is_tag("lip")
    if info.get("lips"):
        C[lipm] = lerp(C[lipm], pal["lip"] * (0.9 + 0.2 * mottle[lipm, None]), lipline[lipm])
    else:
        C[lipm] = pal["lip"] * (0.9 + 0.2 * mottle[lipm, None])
    for e, g, a, v, r in info["eyes"]:
        d = (P - np.array(e)) @ np.array([list(a), list(v), list(g)]).T
        q = np.sqrt((d[:, 0] / (0.11 * H.s)) ** 2 + (d[:, 1] / (0.066 * H.s)) ** 2)
        C = lerp(C, pal["lip"], (1 - sk.smoothstep((q - 0.85) / 0.35)) * (d[:, 2] > -r * 0.2))
    gum = lerp(pal["gum"], pal["gum_spot"], sk.smoothstep((sk.vnoise(P * 12.0, 9) - 0.6) / 0.1))
    gm = S.is_tag("gum")
    if info.get("gums"):
        C[gm] = lerp(C[gm], gum[gm], gumline[gm])
    else:
        C[gm] = gum[gm]
    put("tongue", pal["tongue"] * (0.8 + 0.3 * sk.vnoise(P * 18.0, 4))[:, None])
    tooth = lerp(pal["tooth"], pal["tooth_root"], sk.smoothstep((sk.vnoise(P * 9.0, 8) - 0.45) / 0.4) * 0.6)
    put("tooth", tooth)
    put("lid", pal["lip"])
    claw = lerp(pal["claw"], pal["claw"] * 0.55, sk.vnoise(P * 30.0, 2))
    put("claw", claw)
    put("pad", pal["pad"])
    put("eye", pal["mask"] * 0.5)              # the socket, behind the eyeball piece
    # Soften the edges between parts (they follow the point grid).
    soft = ~S.is_tag("tooth")
    C[soft] = S.blur(C, 1)[soft]

    # Light and shade from the sculpt itself: creases dark, edges catch light.
    cav = S.cavity()
    hard = S.is_tag("tooth", "eye")
    k = np.where(hard, 0.25, 0.55)
    C *= (1 - k * np.clip(cav, 0, 1))[:, None]
    C *= (1 + 0.12 * np.clip(-cav, 0, 1))[:, None]

    R = np.full(n, 0.92)
    for tag, value in (("head", 0.9), ("muzzle", 0.86), ("nose", 0.42), ("lip", 0.55), ("gum", 0.42), ("tongue", 0.42),
                       ("tooth", 0.36), ("lid", 0.5), ("claw", 0.5), ("pad", 0.7), ("eye", 0.04)):
        R[S.is_tag(tag)] = value
    if not jaw:
        R[inside] = 0.35
    S.colour = np.clip(C, 0, 255)
    S.rough = R


def sculpt_body(which, spec, joints):
    F, info = body_forms(which, spec, joints)
    H = Head(joints, spec)
    S = Sculpt(F, "Body", VOXEL)
    w = hardness(S)
    S.smooth(5, w, 0.5)
    log("smoothed")
    detail_head(S, H, info, spec)
    log("head detailed")
    amount = np.zeros(len(S.P))
    amount[S.is_tag("fur", "tuft")] = 0.045 * (spec["coat"] / 0.3) ** 0.5
    front = sk.smoothstep((H.p(0, 0, -3.55).z - S.P[:, 2]) / (0.2 * H.s))
    amount[S.is_tag("head")] = (0.022 - 0.014 * front)[S.is_tag("head")]
    amount[S.is_tag("fur", "tuft")] *= 1.6
    S.fur(amount, freq=2.6, stretch=4.5, seed=3)           # locks; the fine strands are in the fur shader
    S.smooth(1, w * 0.3, 0.5)
    log("fur")
    paint(S, spec, info, H)
    S.store_paint()
    S.store_flow(fur_mask(S))
    log("painted")
    return S, info, H


def fur_mask(S):
    """How furry each point is, for the fur shader: full fur, short on the head, none on skin and hard parts."""
    m = np.zeros(len(S.P))
    m[S.is_tag("fur", "tuft")] = 1.0
    m[S.is_tag("head")] = 0.8
    m[S.is_tag("muzzle")] = 0.6
    return m


def eyeballs(spec, info):
    pal = spec["pal"]
    mat = sk.eye_material("Eye", pal["iris"], pal["iris_rim"], pal["pupil"], pal["sclera"], pupil_angle=0.17, iris_angle=0.8)
    objs = []
    for k, (e, g, a, v, r) in enumerate(info["eyes"]):
        objs.append(sk.eyeball(f"Eye{k}", e, g, r, mat))
    return objs


def sculpt_jaw(spec, H, info):
    F = jaw_forms(H, spec)
    S = Sculpt(F, "Jaw", VOXEL * 0.85)
    w = hardness(S)
    S.smooth(6, w, 0.5)
    amount = np.zeros(len(S.P))
    amount[S.is_tag("muzzle")] = 0.012
    S.fur(amount, freq=5.0, stretch=4.0, seed=4)
    paint(S, spec, {"eyes": [], "nose": info["nose"]}, H, jaw=True)
    S.store_paint()
    S.store_flow(fur_mask(S))
    log("jaw painted")
    return S


# ---------------------------------------------------------------- previews
def hinge_turn(hinge, degrees):
    h = lk.to_blender(hinge)
    return Matrix.Translation(h) @ Matrix.Rotation(math.radians(degrees), 4, "X") @ Matrix.Translation(-Vector(h))


def render(which, spec, joints, hinge, body, jaw, parts):
    mat = sk.fur_material()
    for obj in (body, jaw):
        obj.data.materials.clear()
        obj.data.materials.append(mat)
    upper, lower = parts["Teeth"], parts["LowerTeeth"]
    sk.studio(ground=(150, 128, 98) if which == "wolf" else (176, 172, 168), samples=48)
    stop = Vector(joints["stop"])
    o = os.path.join
    if "head" not in FLAGS:
        sk.shot(o(OUT, f"{which}_side.png"), (-15, 3.8, -0.6), (0, 2.6, -0.6), 40)
        sk.shot(o(OUT, f"{which}_front34.png"), (-8.5, 5.0, -10.5), (0, 2.9, -1.0), 40)
    sk.shot(o(OUT, f"{which}_head.png"), stop + Vector((-2.9, 0.45, -1.9)), stop + Vector((0, -0.05, -0.15)), 50)
    sk.shot(o(OUT, f"{which}_face.png"), stop + Vector((-0.55, 0.35, -3.6)), stop + Vector((0, 0.05, -0.2)), 55)
    sk.shot(o(OUT, f"{which}_face34.png"), stop + Vector((-2.2, 0.6, -2.6)), stop + Vector((0, 0.05, -0.1)), 55)
    jaw.matrix_world = hinge_turn(hinge, 30)
    lower.matrix_world = hinge_turn(hinge, 30)
    sk.shot(o(OUT, f"{which}_snarl.png"), stop + Vector((-2.6, 0.15, -1.9)), stop + Vector((0, -0.25, -0.3)), 50)
    jaw.matrix_world = Matrix.Identity(4)
    lower.matrix_world = Matrix.Identity(4)


# ---------------------------------------------------------------- 5 the game model
FILES = {"wolf": "Canine.glb", "dire": "DireWolf.glb"}
REACH = {"Hips": 0.8, "Spine": 0.85, "Chest": 0.95, "Neck": 0.72, "Head": 0.55, "Tail1": 0.36, "Tail2": 0.4, "Tail3": 0.3,
         "FrontUpper": 0.45, "FrontLower": 0.26, "FrontPaw": 0.2, "HindUpper": 0.5, "HindLower": 0.28, "Hock": 0.2, "HindPaw": 0.2}


def eyes_piece(eyes):
    """Both eyeballs as one piece, their iris shader baked to a small texture."""
    for o in bpy.context.scene.objects:
        o.select_set(False)
    for o in eyes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = eyes[0]
    bpy.ops.object.join()
    eye = eyes[0]
    eye.name = "Eyes"
    eye.data.name = "Eyes"
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    mat = eye.data.materials[0]
    high = eye.copy()
    high.data = eye.data.copy()
    bpy.context.scene.collection.objects.link(high)
    sk.bake(high, eye, 256, OUT, "Eyes", extrusion=0.01, material=mat)
    bpy.data.objects.remove(high, do_unlink=True)
    return eye


def game_model(which, spec, game, S, J, parts):
    """Bake the sculpt onto a game-weight copy, skin it to the game's skeleton, export."""
    joints = game["joints"]
    body = sk.lowpoly(S.obj, "Body", 19000)
    face_z = joints["skull"][2] + 0.4

    def boost(pt):                      # the face gets three times the texture of the flank
        return 1.9 if pt[2] < face_z else 1.0

    sk.unwrap(body, boost)
    sk.bake(S.obj, body, 2048, OUT, f"{which}_Body", extrusion=0.06)
    jaw = sk.lowpoly(J.obj, "Jaw", 3000)
    sk.unwrap(jaw)
    sk.bake(J.obj, jaw, 512, OUT, f"{which}_Jaw", extrusion=0.04)
    for o in (S.obj, J.obj):
        o.hide_render = True
        o.hide_set(True)

    rig = lk.armature("Rig", BONES, joints)
    scale = 1.12 if which == "dire" else 1.0
    unweighted = lk.weigh_by_distance(body, rig, {k: v * scale for k, v in REACH.items()})
    assert unweighted == 0, f"{which}: {unweighted} unweighted vertices"
    # The head moves with the Head bone alone (the jaw rides it too).
    head_z = joints["neckTop"][2] - 0.05
    group = body.vertex_groups["Head"]
    for v in body.data.vertices:
        if lk.to_roblox(v.co)[2] < head_z:
            for ge in list(v.groups):
                if body.vertex_groups[ge.group].name != "Head":
                    body.vertex_groups[ge.group].remove([v.index])
            group.add([v.index], 1.0, "REPLACE")
    eye = eyes_piece(parts["Eyes"])
    upper, lower = parts["Teeth"], parts["LowerTeeth"]
    for t in (upper, lower):
        t.data.materials.clear()                     # the game colours teeth by role
    log(f"{which}: body {lk.triangles(body)} triangles, jaw {lk.triangles(jaw)}, eyes {lk.triangles(eye)}, "
        f"teeth {lk.triangles(upper)} + {lk.triangles(lower)}")
    assert lk.triangles(body) < 20000
    pieces = [("Jaw", jaw, "paint"), ("Teeth", upper, "tooth"), ("LowerTeeth", lower, "tooth"), ("Eyes", eye, "eye")]
    if DO_RENDER:                                       # what the game will get: the baked copy
        tm = tooth_material(spec)
        for t in (upper, lower):
            t.data.materials.append(tm)
        stop = Vector(joints["stop"])
        sk.shot(os.path.join(OUT, f"{which}_game_side.png"), (-15, 3.8, -0.6), (0, 2.6, -0.6), 40)
        sk.shot(os.path.join(OUT, f"{which}_game_head.png"), stop + Vector((-2.2, 0.6, -2.6)), stop + Vector((0, 0.05, -0.1)), 55)
        for t in (upper, lower):
            t.data.materials.clear()
    lk.export_glb(os.path.join(OUT, FILES[which]), [body, rig] + [obj for _, obj, _ in pieces], apply_modifiers=False)
    rows = []
    for name, obj, role in pieces:
        vs = [lk.to_roblox(v.co) for v in obj.data.vertices]
        at = [(min(q[i] for q in vs) + max(q[i] for q in vs)) / 2 for i in range(3)]
        rows.append(f'\t\t\t{name} = {{ bone = "Head", role = "{role}", at = {vec(at)} }},')
    return "\n".join(rows)


def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(t):
    return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"


def write_table(rows):
    text = TABLE_TEXT
    for which, row in rows.items():
        i = text.index("\t" + which + " = {")
        a = text.index("\t\trigid = {", i)
        b = text.index("\n\t\t},", a) + len("\n\t\t},")
        text = text[:a] + "\t\trigid = {\n" + row + "\n\t\t}," + text[b:]
        head = "\t" + which + " = {\n"
        if "painted = true" not in text[i:i + 300]:
            text = text[:i] + head + "\t\tpainted = true, -- Body and Jaw carry their own textures (sculpt baked to colour, normal and roughness maps): leave them white\n" + text[i + len(head):]
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(text)
    log(f"wrote {TABLE}")


def build(which):
    spec = BODIES[which]
    game = GAME[which]
    lk.reset_scene()
    S, info, H = sculpt_body(which, spec, game["joints"])
    J = sculpt_jaw(spec, H, info)
    log(f"{which}: body {len(S.P)} points, jaw {len(J.P)} points")
    tm = tooth_material(spec)
    parts = {"Eyes": eyeballs(spec, info), "Teeth": teeth(H, spec, False), "LowerTeeth": teeth(H, spec, True)}
    for name in ("Teeth", "LowerTeeth"):
        parts[name].data.materials.append(tm)
    if DO_RENDER:
        render(which, spec, game["joints"], game["hinge"], S.obj, J.obj, parts)
    if DO_EXPORT:
        return game_model(which, spec, game, S, J, parts)
    return None


ROWS = {}
for which in ONLY:
    ROWS[which] = build(which)
if DO_EXPORT and len(ONLY) == 2:
    write_table(ROWS)
