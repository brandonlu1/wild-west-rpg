"""
The Wolf and the Dire Wolf, v4: stylized and ANGRY (user, 2026-12-01: "what if
we build one smooth thing thats a little more cartoony? we dont need to make it
so detailed we can see all the fur spots, but at least give it some spikes or
something to show that its supposed to be fur. think of the style of beasts in
genshin impact, or pokemon in pokemon go. lets also make the wolves
expressions ANGRY instead of normal").

One smooth body (tools/monsters/sculptkit.py: overlapping forms fused into one
skin and smoothed), its fur told by a few dozen big clean curved spikes (a
spiky mane in rows, cheek tufts, hackles, a bib, elbow and thigh tufts, a
spiky tail), clean colour areas with soft gradients and lighter spike tips,
no fine detail. Angry: heavy brows slanting down to the nose, narrowed eyes
under them, a wrinkled snout, the lips drawn back off the gums and big fangs,
the ears pinned back.

Cheap in the game: the body is about 10,000 triangles with ONE 1024 colour
map (no normal or roughness maps); the jaw has a 512 map; teeth, eyes and
pupils are plain pieces the game colours by role (the eyes glow).

Contract with the game (Client CanineRenderer, Shared.Tables.CanineMesh):
the bones and each body's joints are READ from CanineMesh and kept (the gait
is tuned to them). Rigid pieces, all on the Head bone: Jaw ("paint") and
LowerTeeth swing on `hinge`; Teeth ("tooth"), Eyes ("eye": the iris, glows),
Pupils ("pupil").

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/wolf.py -- <out folder> [render] [export] [wolf] [dire] [head]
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
VOXEL = 0.022
os.makedirs(OUT, exist_ok=True)
REPO = os.path.dirname(os.path.dirname(HERE))
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "CanineMesh.luau")
FILES = {"wolf": "Canine.glb", "dire": "DireWolf.glb"}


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
# The head is drawn once, for the wolf (absolute studs); the dire wolf's is the
# same drawing moved onto its own stop joint and scaled (`head_scale`).
WOLF_STOP = Vector((0, 4.32, -3.6))

WOLF = {
    "head_scale": 1.0, "fang": 1.0, "spikes": 1.0, "claw": 0.13,
    "trunk": [
        ((0, 4.40, -3.00), 0.46, 0.40, 0.42),
        ((0, 4.24, -2.78), 0.70, 0.62, 0.68),       # the back of the head into the mane
        ((0, 3.94, -2.30), 0.84, 0.76, 0.90),       # the neck
        ((0, 3.46, -1.72), 0.94, 0.90, 1.14),       # the chest, deep
        ((0, 3.28, -1.22), 0.92, 0.90, 1.02),       # the withers
        ((0, 3.26, -0.42), 0.86, 0.82, 0.90),       # the ribs
        ((0, 3.40, 0.60), 0.72, 0.64, 0.62),        # the loin, tucked up
        ((0, 3.44, 1.45), 0.82, 0.62, 0.72),        # the haunches
        ((0, 3.52, 2.05), 0.58, 0.46, 0.52),
        ((0, 3.66, 2.40), 0.28, 0.26, 0.26),        # the root of the tail
    ],
    "tail": [
        ((0, 3.68, 2.30), 0.24, 0.24, 0.24),
        ((0, 3.30, 3.12), 0.36, 0.33, 0.36),
        ((0, 2.62, 3.92), 0.38, 0.34, 0.38),
        ((0, 2.10, 4.42), 0.26, 0.23, 0.26),
        ((0, 1.92, 4.62), 0.06, 0.06, 0.06),
    ],
    "front": [
        ((0.44, 3.25, -1.45), 0.50, 0.32, 0.32),    # inside the chest
        ((0.53, 2.72, -1.38), 0.47, 0.32, 0.32),    # the shoulder and upper arm
        ((0.56, 2.10, -1.28), 0.36, 0.28, 0.28),    # the elbow
        ((0.56, 1.30, -1.38), 0.28, 0.24, 0.24),    # the forearm
        ((0.56, 0.62, -1.50), 0.24, 0.22, 0.22),    # the wrist
        ((0.56, 0.30, -1.62), 0.25, 0.24, 0.24),
    ],
    "hind": [
        ((0.44, 3.30, 1.68), 0.56, 0.34, 0.34),     # inside the hips
        ((0.57, 2.86, 1.50), 0.64, 0.36, 0.36),     # the thigh
        ((0.60, 2.30, 1.22), 0.46, 0.31, 0.31),     # the stifle
        ((0.60, 1.66, 1.72), 0.33, 0.26, 0.26),     # the gaskin
        ((0.60, 1.05, 2.15), 0.25, 0.22, 0.22),     # the hock
        ((0.60, 0.55, 2.00), 0.23, 0.21, 0.21),
        ((0.60, 0.30, 1.92), 0.24, 0.23, 0.23),
    ],
    "paws": {"front": ((0.56, 0.16, -1.80), -2.00), "hind": ((0.60, 0.16, 1.76), 1.56)},   # centre, z of the toes
    "muscles": [   # centre (right side), radii: shoulder, upper arm, thigh, gaskin, chest
        ((0.60, 3.30, -1.55), (0.32, 0.56, 0.44)),
        ((0.58, 2.55, -1.32), (0.26, 0.44, 0.32)),
        ((0.62, 3.15, 1.60), (0.34, 0.64, 0.58)),
        ((0.60, 1.85, 1.66), (0.24, 0.38, 0.28)),
        ((0.30, 2.90, -1.95), (0.34, 0.46, 0.32)),
    ],
    "neck_z": -2.78,
    "pal": {
        # a tawny desert wolf (user, 2026-12-01: "make them a little brown tho since we will be in the desert")
        "back": (92, 64, 44), "side": (158, 118, 80), "light": (234, 216, 184), "muzzle": (130, 94, 64),
        "mask": (52, 36, 26), "tip": (198, 158, 114), "tip_light": (248, 236, 212), "ear_in": (220, 168, 150),
        "nose": (36, 28, 24), "lip": (44, 32, 28), "gum": (190, 70, 80), "tongue": (222, 104, 118), "mouth": (110, 40, 46),
        "claw": (58, 46, 38), "pad": (52, 40, 34), "tooth": (246, 244, 236), "iris": (255, 196, 40), "pupil": (14, 10, 10),
    },
}

DIRE = {
    "head_scale": 1.16, "fang": 1.4, "spikes": 1.3, "claw": 0.26,
    "trunk": [
        ((0, 4.36, -3.20), 0.54, 0.46, 0.48),
        ((0, 4.22, -2.95), 0.84, 0.70, 0.78),
        ((0, 4.08, -2.40), 0.98, 0.98, 1.04),       # a massive neck
        ((0, 3.80, -1.72), 1.06, 1.20, 1.32),       # the hump over the shoulders
        ((0, 3.58, -1.05), 1.00, 1.10, 1.14),
        ((0, 3.44, -0.32), 0.88, 0.82, 0.92),
        ((0, 3.40, 0.60), 0.70, 0.60, 0.58),        # a starved, tucked waist
        ((0, 3.36, 1.42), 0.82, 0.56, 0.70),        # hips, lower than the shoulders
        ((0, 3.42, 2.00), 0.58, 0.44, 0.52),
        ((0, 3.50, 2.34), 0.28, 0.26, 0.26),
    ],
    "tail": [
        ((0, 3.52, 2.25), 0.25, 0.25, 0.25),
        ((0, 3.04, 3.04), 0.38, 0.35, 0.38),
        ((0, 2.36, 3.74), 0.40, 0.36, 0.40),
        ((0, 1.78, 4.18), 0.27, 0.24, 0.27),
        ((0, 1.56, 4.38), 0.06, 0.06, 0.06),
    ],
    "front": [
        ((0.48, 3.45, -1.38), 0.54, 0.35, 0.35),
        ((0.59, 2.86, -1.30), 0.50, 0.33, 0.33),
        ((0.62, 2.20, -1.20), 0.40, 0.31, 0.31),
        ((0.62, 1.38, -1.32), 0.32, 0.27, 0.27),
        ((0.62, 0.66, -1.45), 0.28, 0.26, 0.26),
        ((0.62, 0.34, -1.56), 0.28, 0.27, 0.27),
    ],
    "hind": [
        ((0.46, 3.22, 1.60), 0.56, 0.35, 0.35),
        ((0.61, 2.80, 1.42), 0.62, 0.35, 0.35),
        ((0.64, 2.25, 1.06), 0.48, 0.32, 0.32),
        ((0.64, 1.64, 1.56), 0.35, 0.28, 0.28),
        ((0.64, 1.05, 2.00), 0.27, 0.24, 0.24),
        ((0.64, 0.58, 1.86), 0.25, 0.24, 0.24),
        ((0.64, 0.34, 1.78), 0.26, 0.25, 0.25),
    ],
    "paws": {"front": ((0.62, 0.18, -1.78), -2.02), "hind": ((0.64, 0.18, 1.70), 1.48)},
    "muscles": [
        ((0.66, 3.55, -1.50), (0.36, 0.64, 0.48)),
        ((0.62, 2.62, -1.25), (0.29, 0.48, 0.34)),
        ((0.64, 3.05, 1.50), (0.35, 0.62, 0.57)),
        ((0.64, 1.82, 1.52), (0.26, 0.40, 0.30)),
        ((0.32, 3.10, -1.95), (0.38, 0.52, 0.36)),
    ],
    "neck_z": -2.95,
    "pal": {
        # near-black dark brown, rust-red spike tips
        "back": (40, 28, 24), "side": (68, 48, 38), "light": (108, 82, 62), "muzzle": (54, 38, 30),
        "mask": (18, 12, 10), "tip": (172, 58, 36), "tip_light": (200, 82, 50), "ear_in": (112, 46, 40),
        "nose": (16, 12, 10), "lip": (26, 16, 14), "gum": (150, 30, 36), "tongue": (176, 48, 56), "mouth": (70, 16, 20),
        "claw": (226, 214, 186), "pad": (24, 22, 28), "tooth": (238, 228, 204), "iris": (255, 48, 30), "pupil": (10, 4, 4),
    },
}
BODIES = {"wolf": WOLF, "dire": DIRE}
HARD = ("tooth", "claw", "nose")


def chain(F, pts, r, squash=1.0, up=None, flow=None, n=12):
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
    """Places the wolf's head drawing on a body: p(x, y, z) is a point of the drawing, s its scale."""

    def __init__(self, joints, spec):
        self.stop = Vector(joints["stop"])
        self.s = spec["head_scale"]
        self.joints = joints

    def p(self, x, y, z):
        return self.stop + (Vector((x, y, z)) - WOLF_STOP) * self.s


# ---------------------------------------------------------------- spikes: the fur
def spike_at(F, tube, t, u, length, r, lift, back, droop, squash=0.5, curl=0.12):
    """One big curved fur spike rooted on a tube at (t, u), swept along the body."""
    pt, n = tube.point(t, u), tube.normal(t, u)
    tan = tube.frame(t)[0]
    d = (tan * back + n * lift + Vector((0, -1, 0)) * droop).normalized()
    root = pt - n * (r * 0.35)
    F.spike(root, root + d * length, r, bend=n * (curl * length), n=12, samples=8, squash=squash * 1.25, up=n,
            power=1.25, tip_r=0.006)


def spike_row(F, tube, t, us, length, r, lift, back, droop, both=True, squash=0.5, jitter=0.0, seed=0):
    rng = np.random.default_rng(seed)
    for u in us:
        for sd in ((1, -1) if both and abs(u) > 1e-6 else (1,)):
            j = (rng.random() - 0.5) * jitter
            spike_at(F, tube, t + j * 0.02, u * sd, length * (1 + j), r, lift, back, droop, squash)


# ---------------------------------------------------------------- 1 the forms
def head_forms(F, H, spec):
    """The head: one smooth skull-and-muzzle, a big nose, brows slanting down in
    anger, a snarl (lips drawn up off the gums), cheek tufts, ears pinned back.
    Returns where the eyes, nose, lips and ears are."""
    s, p = H.s, H.p
    info = {"eyes": [], "lips": [], "gums": []}
    F.tag = "head"
    rows = [  # z, centre y, half width, top, bottom, power, narrow top, narrow bottom
        (-2.70, 4.44, 0.56, 0.46, 0.50, 2.2, 0.10, 0.25),
        (-2.98, 4.50, 0.66, 0.52, 0.54, 2.2, 0.15, 0.30),
        (-3.25, 4.50, 0.66, 0.48, 0.52, 2.3, 0.20, 0.35),
        (-3.50, 4.46, 0.52, 0.38, 0.46, 2.3, 0.25, 0.30),
        (-3.68, 4.40, 0.41, 0.29, 0.38, 2.4, 0.28, 0.20),
        (-3.90, 4.35, 0.34, 0.24, 0.32, 2.6, 0.30, 0.05),
        (-4.15, 4.30, 0.29, 0.21, 0.28, 2.7, 0.30, 0.00),
        (-4.38, 4.26, 0.25, 0.19, 0.245, 2.6, 0.25, 0.00),
        (-4.52, 4.245, 0.18, 0.15, 0.18, 2.3, 0.15, 0.00),
    ]
    head = Tube([(tuple(p(0, y, z)), hw * s, top * s, bot * s, pw, nt, nb) for z, y, hw, top, bot, pw, nt, nb in rows])
    F.tube(head, cols=40, step=0.04, reverse=True)
    info["head_tube"] = head

    tip = surface(F, p(0, 4.27, -4.3), (0, 0, -1))
    nose = tip + Vector((0, 0.03 * s, 0.04 * s))
    info["nose"] = nose
    F.tag = "nose"
    F.ball(nose, (0.17 * s, 0.125 * s, 0.13 * s), flow=(0, 0, 1))

    for sd in (1, -1):
        g = Vector((0.40 * sd, 0.08, -0.9)).normalized()
        hit = surface(F, p(0.33 * sd, 4.60, -3.47), g)
        a = g.cross(Vector((0, 1, 0))).normalized()          # toward the outer corner
        if a.x * sd < 0:
            a = -a
        v = a.cross(g).normalized()
        if v.y < 0:
            v = -v
        slant = math.radians(20)                              # the outer corner high: the lid falls toward the nose
        a, v = (a * math.cos(slant) + v * math.sin(slant)).normalized(), (v * math.cos(slant) - a * math.sin(slant)).normalized()
        info["eyes"].append((hit, g, a, v))
        # The brow: a heavy ridge slanting down to the nose, over the inner half of the eye.
        F.tag = "head"
        inner = hit - a * (0.15 * s) - v * (0.005 * s) + g * (0.09 * s)
        mid = hit - a * (0.02 * s) + v * (0.075 * s) + g * (0.085 * s)
        outer = hit + a * (0.16 * s) + v * (0.085 * s) - g * (0.01 * s)
        F.capsule(inner, mid, 0.085 * s, 0.075 * s, flow=(0, 0.3, 1), n=14)       # heavy over the nose, tapering out
        F.capsule(mid, outer, 0.075 * s, 0.035 * s, flow=(0, 0.3, 1), n=14)

    # The snarl: lips drawn up off the gums at the front.
    for sd in (1, -1):
        def q(x, y, z, sd=sd):
            return p(x * sd, y, z)
        F.tag = "lip"
        lip = [q(0.31, 4.03, -3.10), q(0.29, 4.07, -3.50), q(0.265, 4.16, -3.88), q(0.215, 4.21, -4.18),
               q(0.13, 4.18, -4.42), q(0.075, 4.15, -4.50)]
        chain(F, lip, 0.042 * s, flow=(0, 0, 1))
        F.tag = "gum"
        gum = [q(0.25, 4.08, -3.70), q(0.215, 4.11, -4.06), q(0.15, 4.11, -4.36), q(0.06, 4.10, -4.47)]
        chain(F, gum, 0.05 * s, flow=(0, 0, 1))
        info["lips"].append(lip)
        info["gums"].append(gum)

    # Cheek tufts swept back off the jaw.
    F.tag = "spike"
    k = spec["spikes"]
    spike_row(F, head, 0.12, (0.30, 0.37, 0.44), 0.48 * s * k, 0.12 * s, 0.35, -1.0, 0.35, seed=41, jitter=0.4)
    spike_row(F, head, 0.04, (0.27, 0.36, 0.45), 0.56 * s * k, 0.13 * s, 0.35, -1.0, 0.25, seed=42, jitter=0.4)

    # The ears: pinned back in anger.
    F.tag = "head"
    info["ears"] = []
    for sd in (1, -1):
        r0 = p(0.34 * sd, 4.80, -2.95)                                  # just under the skin of the crown
        t0 = r0 + Vector((0.16 * sd, 1.0, 0.5)).normalized() * (0.82 * s)   # up and back: pinned in anger
        F.spike(r0, t0, 0.34 * s, bend=Vector((0.02 * sd, 0.0, 0.05)) * s, n=16, samples=10, squash=0.3,
                up=Vector((0, 0, 1)), power=1.0, tip_r=0.02)
        info["ears"].append((r0, t0))
    return info


def paw(F, centre, toe_z, sd, claw):
    c = Vector((centre[0] * sd, centre[1], centre[2]))
    F.tag = "fur"
    F.ball(c, (0.23, 0.16, 0.26), flow=(0, -1, 0))
    for k, dx in enumerate((-0.16, -0.055, 0.055, 0.16)):
        dz = 0.07 if k in (0, 3) else 0.0
        t = Vector((c.x + dx, 0.1, toe_z + dz))
        F.tag = "fur"
        F.ball(t, (0.08, 0.09, 0.11), flow=(0, 0, -1))
        F.tag = "claw"
        base = t + Vector((0, 0.03, -0.07))
        F.spike(base, base + Vector((dx * 0.2, -0.1 - claw * 0.3, -(0.08 + claw))), 0.04 + claw * 0.06,
                bend=Vector((0, 0.03 + claw * 0.15, 0)), n=10, samples=6, power=1.1, tip_r=0.005)
    F.tag = "pad"
    F.ball(c + Vector((0, -0.13, 0.05)), (0.15, 0.05, 0.13))


def body_forms(which, spec, joints):
    F = Forms()
    H = Head(joints, spec)
    info = head_forms(F, H, spec)
    F.tag = "fur"
    trunk = Tube(spec["trunk"])
    F.tube(trunk, cols=36, step=0.07)
    tail = Tube(spec["tail"])
    F.tube(tail, cols=24, step=0.06)
    legs = {}
    for key in ("front", "hind"):
        for sd in (1, -1):
            centre, toe_z = spec["paws"][key]
            last = spec[key][-1]
            st = [((s_[0][0] * sd, s_[0][1], s_[0][2]), *s_[1:]) for s_ in spec[key]]
            # run the leg on down into the middle of the paw, so they are one piece
            st.append(((centre[0] * sd, centre[1] + 0.04, centre[2] + 0.04 * (1 if toe_z < centre[2] else -1)), last[1] * 0.9,
                       last[2] * 0.9, last[3] * 0.9))
            leg = Tube(st, ref=(1, 0, 0))
            legs[(key, sd)] = leg
            F.tag = "fur"
            F.tube(leg, cols=24, step=0.07)
            centre, toe_z = spec["paws"][key]
            paw(F, centre, toe_z, sd, spec["claw"])
    for c, radii in spec["muscles"]:
        for sd in (1, -1):
            F.tag = "fur"
            F.ball(Vector((c[0] * sd, c[1], c[2])), radii, flow=(0, -0.4, 1))

    # The fur: big clean spikes in rows.
    F.tag = "spike"
    k = spec["spikes"]
    t_ = trunk
    spike_row(F, t_, 0.07, (0.03, 0.11, 0.19, 0.27, 0.35, 0.43), 0.72 * k, 0.17, 0.5, 1.0, 0.15, seed=1, jitter=0.5)
    spike_row(F, t_, 0.16, (0.07, 0.15, 0.23, 0.31, 0.39, 0.47), 0.86 * k, 0.19, 0.45, 1.0, 0.25, seed=2, jitter=0.5)
    spike_row(F, t_, 0.26, (0.0, 0.10, 0.20, 0.30, 0.40, 0.49), 0.74 * k, 0.18, 0.35, 1.0, 0.35, seed=3, jitter=0.5)
    for i, t in enumerate((0.34, 0.40, 0.46, 0.52, 0.58, 0.64)):          # hackles up the spine
        spike_at(F, t_, t, 0.0, (0.62 - 0.06 * i) * k, 0.15 - 0.008 * i, 0.85, 0.65, 0.0)
    spike_row(F, t_, 0.30, (0.47,), 0.58 * k, 0.15, 0.1, 0.45, 1.0, seed=4)                     # the bib
    spike_row(F, t_, 0.36, (0.45, 0.5), 0.5 * k, 0.13, 0.1, 0.4, 1.0, seed=5)
    spike_row(F, t_, 0.52, (0.46,), 0.42 * k, 0.12, 0.1, 0.6, 1.0, seed=6)                      # the belly
    spike_row(F, t_, 0.62, (0.46,), 0.36 * k, 0.11, 0.1, 0.7, 1.0, seed=7)
    for sd in (1, -1):                                                                       # elbows and breeches
        front, hind = legs[("front", sd)], legs[("hind", sd)]
        spike_at(F, front, 0.38, -0.25, 0.36 * k, 0.11, 0.25, 0.35, 1.0)
        spike_at(F, front, 0.48, -0.2, 0.3 * k, 0.1, 0.25, 0.35, 1.0)
        for t in (0.2, 0.3, 0.4):
            spike_at(F, hind, t, -0.25, 0.42 * k, 0.13, 0.3, 0.4, 1.0)
    for i, t in enumerate((0.15, 0.35, 0.55, 0.75)):                                         # the tail
        spike_row(F, tail, t, (0.0, 0.14, 0.28, 0.42), (0.5 + 0.08 * i) * k, 0.15, 0.4, 1.0, 0.1, seed=20 + i, jitter=0.4)
    for u in (0.0, 0.16, -0.16, 0.5):
        spike_at(F, tail, 0.97, u, 0.55 * k, 0.15, 0.15, 1.0, 0.05)
    return F, info


def jaw_forms(H, spec):
    """The lower jaw (a rigid piece on the hinge): chin, lower lip pulled down, gums, tongue."""
    s, p = H.s, H.p
    F = Forms()
    F.tag = "head"
    F.tube(Tube([
        (tuple(p(0, 3.98, -3.05)), 0.34 * s, 0.10 * s, 0.23 * s, 2.4),
        (tuple(p(0, 3.96, -3.45)), 0.27 * s, 0.08 * s, 0.20 * s, 2.5),
        (tuple(p(0, 3.97, -3.85)), 0.225 * s, 0.07 * s, 0.17 * s, 2.5),
        (tuple(p(0, 3.99, -4.20)), 0.195 * s, 0.06 * s, 0.14 * s, 2.4),
        (tuple(p(0, 4.00, -4.42)), 0.14 * s, 0.05 * s, 0.10 * s, 2.2),
        (tuple(p(0, 4.00, -4.50)), 0.05 * s, 0.03 * s, 0.04 * s),
    ]), cols=28, step=0.04, reverse=True)
    F.tag = "tongue"
    F.capsule(p(0, 4.04, -3.15), p(0, 4.05, -4.28), 0.14 * s, 0.115 * s, n=16, squash=0.38, up=Vector((0, 1, 0)))
    for sd in (1, -1):
        def q(x, y, z, sd=sd):
            return p(x * sd, y, z)
        F.tag = "lip"
        chain(F, [q(0.30, 4.01, -3.10), q(0.25, 4.0, -3.60), q(0.21, 3.99, -4.00), q(0.17, 3.99, -4.30), q(0.08, 4.0, -4.47)],
              0.038 * s, flow=(0, 0, 1))
        F.tag = "gum"
        chain(F, [q(0.22, 4.04, -3.6), q(0.18, 4.05, -4.02), q(0.14, 4.05, -4.30), q(0.06, 4.05, -4.44)],
              0.036 * s, flow=(0, 0, 1))
    return F


def teeth(H, spec, lower):
    """Upper or lower teeth, stylized: big curved fangs and a few smaller teeth."""
    s, p = H.s, H.p
    fang = spec["fang"]
    F = Forms()
    F.tag = "tooth"
    for sd in (1, -1):
        def q(x, y, z, sd=sd):
            return p(x * sd, y, z)
        if not lower:
            F.spike(q(0.185, 4.12, -4.18), q(0.175, 4.12 - 0.40 * fang, -4.24), 0.066 * s, bend=Vector((0, 0, 0.045 * s)),
                    n=14, samples=10, power=1.3, tip_r=0.004)
            for x, z in ((0.045, -4.46), (0.10, -4.43)):
                F.spike(q(x, 4.1, z), q(x * 1.04, 4.1 - 0.12, z - 0.015), 0.032 * s, n=10, samples=4, power=0.8, tip_r=0.01)
            for z, h, r in ((-3.95, 0.13, 0.05), (-3.66, 0.16, 0.06)):
                F.spike(q(0.235, 4.1, z), q(0.24, 4.1 - h, z - 0.02), r * s, n=10, samples=6, squash=0.5,
                        up=Vector((1, 0, 0)), power=0.95, tip_r=0.005)
        else:
            F.spike(q(0.145, 4.02, -4.32), q(0.155, 4.02 + 0.28 * fang, -4.37), 0.056 * s, bend=Vector((0, 0, 0.035 * s)),
                    n=14, samples=10, power=1.3, tip_r=0.004)
            for x, z in ((0.04, -4.44), (0.09, -4.41)):
                F.spike(q(x, 4.02, z), q(x, 4.12, z - 0.01), 0.026 * s, n=10, samples=4, power=0.8, tip_r=0.008)
    obj, _, _, _ = F.finish("LowerTeeth" if lower else "Teeth")
    for poly in obj.data.polygons:
        poly.use_smooth = True
    return obj


def eye_pieces(H, info):
    """Each eye: a glowing iris lens set in its socket (the game makes it glow) and a small dark pupil."""
    s = H.s
    iris, pupil = Forms(), Forms()
    for hit, g, a, v in info["eyes"]:
        iris.tag = "eye"
        iris.ball(hit - g * (0.028 * s), (0.104 * s, 0.062 * s, 0.036 * s), axes=(tuple(a), tuple(v), tuple(g)), segs=24)
        pupil.tag = "pupil"
        pupil.ball(hit + g * (0.004 * s), (0.026 * s, 0.036 * s, 0.012 * s), axes=(tuple(a), tuple(v), tuple(g)), segs=16)
    objs = []
    for F, name in ((iris, "Eyes"), (pupil, "Pupils")):
        obj, _, _, _ = F.finish(name)
        for poly in obj.data.polygons:
            poly.use_smooth = True
        objs.append(obj)
    return objs


# ---------------------------------------------------------------- 2 fuse, 3 detail, 4 paint
def hardness(S):
    w = np.ones(len(S.P))
    w[S.is_tag(*HARD)] = 0.1
    w[S.is_tag("lip", "gum")] = 0.4
    w[S.is_tag("spike")] = 0.22
    return w


def detail_head(S, H, info, spec):
    s, p = H.s, H.p
    nose = info["nose"]
    S.dent(nose + Vector((0.07 * s, -0.02 * s, -0.11 * s)), (0.04 * s, 0.03 * s, 0.07 * s), (0.35, 0.05, 1))       # nostrils
    S.groove((0, nose.y + 0.04 * s, nose.z - 0.12 * s), (0, nose.y - 0.12 * s, nose.z - 0.08 * s), 0.02 * s, 0.025 * s, mirror=False)
    # The eye sockets: an almond carved under each brow.
    for hit, g, a, v in info["eyes"]:
        if hit.x < 0:
            continue
        S.dent(tuple(hit), (0.11 * s, 0.056 * s, 0.05 * s), tuple(-g), axes=(tuple(a), tuple(v), tuple(g)))
    # The snarl: three deep folds across the snout, two up from the lip.
    for k in range(3):
        z = -3.72 - 0.11 * k
        S.groove(p(-0.24, 4.47 - 0.02 * k, z + 0.04), p(0.0, 4.52 - 0.02 * k, z - 0.03), 0.03 * s, 0.05 * s, mirror=False)
        S.groove(p(0.0, 4.52 - 0.02 * k, z - 0.03), p(0.24, 4.47 - 0.02 * k, z + 0.04), 0.03 * s, 0.05 * s, mirror=False)
    for k in range(2):
        S.groove(p(0.26, 4.26 + 0.05 * k, -3.98 + 0.08 * k), p(0.31, 4.44 + 0.04 * k, -3.68 + 0.07 * k), 0.028 * s, 0.04 * s)
    # A deep frown between the brows.
    S.groove(p(0, 4.78, -3.56), p(0, 4.62, -3.72), 0.03 * s, 0.045 * s, mirror=False)
    # Hollow the ears.
    for r0, t0 in info["ears"]:
        if r0.x < 0:
            continue
        axis = (t0 - r0).normalized()
        front = Vector((1, 0, 0)).cross(axis).normalized()
        if front.z > 0:
            front = -front
        S.dent(r0 + (t0 - r0) * 0.4 + front * (0.08 * s), (0.11 * s, 0.26 * s, 0.1 * s), tuple(-front),
               axes=((1, 0, 0), tuple(axis), tuple(front)))


def lerp(a, b, w):
    a = np.asarray(a, dtype=np.float64)
    b = np.asarray(b, dtype=np.float64)
    w = np.asarray(w, dtype=np.float64)
    if w.ndim == 1:
        w = w[:, None]
    return a + (b - a) * w


def paint(S, spec, info, H, jaw=False):
    """Clean colour areas with soft edges: a dark back, lighter sides, a pale
    underside, chest, legs and lower face, a dark mask and lid line round the
    eyes, lighter spike tips."""
    pal = {k: np.array(v, dtype=np.float64) for k, v in spec["pal"].items()}
    n = len(S.P)
    P = S.P
    x, y, z = P[:, 0], P[:, 1], P[:, 2]
    N = S.blur(S.normals(), 6)
    N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-9
    up = N[:, 1]
    soft = lambda v, w=0.12: sk.smoothstep(v / w)  # noqa: E731

    C = lerp(pal["side"], pal["back"], soft(up - 0.35, 0.18))
    under = soft(-up - 0.1, 0.18)
    chest = soft(-2.6 - (-z) * -1 + 0 * z, 1) * 0                                 # (kept simple: the underside covers it)
    C = lerp(C, pal["light"], np.clip(under + chest, 0, 1))
    legs = soft(2.0 - y, 0.4) * soft(np.abs(x) - 0.32, 0.1)
    C = lerp(C, lerp(pal["side"], pal["light"], soft(1.25 - y, 0.3)), legs)
    # Spikes: lighter toward their tips.
    sp = S.is_tag("spike")
    tipc = lerp(pal["tip"], pal["tip_light"], under)
    C[sp] = lerp(C[sp], tipc[sp], (np.clip(S.along[sp], 0, 1) ** 1.6) * 0.85)

    # The head.
    head = soft(spec["neck_z"] - z, 0.3) if not jaw else np.ones(n)
    eye_y = info["eyes"][0][0].y if info.get("eyes") else H.p(0, 4.58, 0).y
    low = soft(eye_y - 0.08 * H.s - y, 0.06)
    face = lerp(pal["back"], pal["muzzle"], soft(-3.62 - z, 0.12) if not jaw else np.ones(n))
    face = lerp(face, pal["light"], np.clip(low * soft(0.55 - up, 0.25), 0, 1))
    for hit, g, a, v in info.get("eyes", []):
        d = (P - np.array(hit)) @ np.array([list(a), list(v), list(g)]).T
        q = np.sqrt((d[:, 0] / (0.11 * H.s)) ** 2 + (d[:, 1] / (0.056 * H.s)) ** 2)
        near = d[:, 2] > -0.1 * H.s
        face = lerp(face, pal["mask"], (1 - soft(q - 1.45, 0.35)) * near)             # the dark mask
        top = (d[:, 1] > 0) * (1 - soft(q - 1.18, 0.12)) * near
        face = lerp(face, pal["lip"], top)                                             # the heavy upper lid line
    for r0, t0 in info.get("ears", []):
        axis = (t0 - r0).normalized()
        front = Vector((1, 0, 0)).cross(axis).normalized()
        if front.z > 0:
            front = -front
        mid = r0 + (t0 - r0) * 0.42
        inner = S.near_point(tuple(mid), 0.26 * H.s, mirror=False) * soft((N @ np.array(front)) - 0.2, 0.2)
        face = lerp(face, pal["ear_in"], inner)
    keep = sp & (head > 0)
    C_head = lerp(C, face, head)
    C_head[keep] = lerp(face[keep], C[keep], 0.6)          # cheek tufts: the face colour with light tips
    C = C_head

    if not jaw:                                            # inside the mouth
        inside = (y < H.p(0, 4.1, 0).y) & (np.abs(x) < 0.22 * H.s) & (z < H.p(0, 0, -3.25).z) & (head > 0.5)
        C[inside] = pal["mouth"]

    def put(tag, colour):
        m = S.is_tag(tag)
        C[m] = colour
    put("nose", pal["nose"])
    put("gum", pal["gum"])
    put("tongue", pal["tongue"])
    put("claw", pal["claw"])
    put("pad", pal["pad"])
    lipm = S.is_tag("lip")
    lipline = np.zeros(n)
    for line in info.get("lips", []):
        for a_, b_ in zip(line, line[1:]):
            lipline = np.maximum(lipline, S.near_line(tuple(a_), tuple(b_), 0.09 * H.s, mirror=False))
    C[lipm] = lerp(C[lipm], pal["lip"], lipline[lipm] if info.get("lips") else np.ones(lipm.sum()))
    C = S.blur(C, 2)                                       # soft, clean edges between the colour areas

    # Soft painted shading so the shapes read in flat light: darker underneath and in creases.
    C *= (0.8 + 0.2 * soft(up + 0.6, 0.8))[:, None]
    cav = S.cavity(wide=10)
    C *= (1 - 0.3 * np.clip(cav, 0, 1))[:, None]
    S.colour = np.clip(C, 0, 255)
    S.rough = np.full(n, 0.75)


def sculpt_body(which, spec, joints):
    F, info = body_forms(which, spec, joints)
    H = Head(joints, spec)
    S = Sculpt(F, "Body", VOXEL)
    S.smooth(12, hardness(S), 0.5)
    log("smoothed")
    detail_head(S, H, info, spec)
    S.smooth(2, hardness(S) * 0.5, 0.5)
    log("head detailed")
    paint(S, spec, info, H)
    S.store_paint()
    log("painted")
    return S, info, H


def sculpt_jaw(spec, H, info):
    F = jaw_forms(H, spec)
    S = Sculpt(F, "Jaw", VOXEL * 0.8)
    S.smooth(8, hardness(S), 0.5)
    paint(S, spec, {"eyes": [], "nose": info["nose"]}, H, jaw=True)
    S.store_paint()
    log("jaw painted")
    return S


# ---------------------------------------------------------------- previews
def hinge_turn(hinge, degrees):
    h = lk.to_blender(hinge)
    return Matrix.Translation(h) @ Matrix.Rotation(math.radians(degrees), 4, "X") @ Matrix.Translation(-Vector(h))


def dress_pieces(spec, parts):
    pal = spec["pal"]
    mats = {"Teeth": sk.flat_material("Tooth", pal["tooth"], 0.35), "LowerTeeth": None,
            "Eyes": sk.flat_material("Iris", pal["iris"], 0.2, emission=2.0), "Pupils": sk.flat_material("Pupil", pal["pupil"], 0.2)}
    mats["LowerTeeth"] = mats["Teeth"]
    for name, obj in parts.items():
        obj.data.materials.clear()
        obj.data.materials.append(mats[name])


def shots(which, joints, hinge, jaw, lower, tag=""):
    stop = Vector(joints["stop"])
    o = os.path.join
    if "head" not in FLAGS:
        sk.shot(o(OUT, f"{which}{tag}_side.png"), (-15, 3.8, -0.6), (0, 2.6, -0.6), 40)
        sk.shot(o(OUT, f"{which}{tag}_front34.png"), (-8.5, 5.0, -10.5), (0, 2.9, -1.0), 40)
    sk.shot(o(OUT, f"{which}{tag}_face34.png"), stop + Vector((-2.4, 0.6, -2.9)), stop + Vector((0, 0.05, -0.15)), 55)
    sk.shot(o(OUT, f"{which}{tag}_face.png"), stop + Vector((-0.5, 0.45, -3.9)), stop + Vector((0, 0.05, -0.2)), 55)
    if not tag:
        for obj in (jaw, lower):
            obj.matrix_world = hinge_turn(hinge, 26)
        sk.shot(o(OUT, f"{which}_snarl.png"), stop + Vector((-2.7, 0.2, -2.0)), stop + Vector((0, -0.25, -0.3)), 50)
        for obj in (jaw, lower):
            obj.matrix_world = Matrix.Identity(4)


def render(which, spec, game, body, jaw, parts):
    mat = sk.toon_material()
    for obj in (body, jaw):
        obj.data.materials.clear()
        obj.data.materials.append(mat)
    dress_pieces(spec, parts)
    sk.studio(ground=(150, 128, 98) if which == "wolf" else (176, 172, 168), samples=40)
    shots(which, game["joints"], game["hinge"], jaw, parts["LowerTeeth"])


# ---------------------------------------------------------------- 5 the game model
REACH = {"Hips": 0.8, "Spine": 0.85, "Chest": 0.95, "Neck": 0.72, "Head": 0.55, "Tail1": 0.4, "Tail2": 0.45, "Tail3": 0.35,
         "FrontUpper": 0.45, "FrontLower": 0.28, "FrontPaw": 0.22, "HindUpper": 0.5, "HindLower": 0.3, "Hock": 0.22, "HindPaw": 0.22}


def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(t):
    return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"


def game_model(which, spec, game, S, J, parts):
    """A game-weight copy of the sculpt with its colours baked to one map, skinned to the game's skeleton, exported."""
    joints = game["joints"]
    body = sk.lowpoly(S.obj, "Body", 10000)
    face_z = joints["skull"][2] + 0.4
    sk.unwrap(body, lambda pt: 1.8 if pt[2] < face_z else 1.0)
    sk.bake(S.obj, body, 1024, OUT, f"{which}_Body", extrusion=0.06, material=sk.toon_material(), colour_only=True)
    jaw = sk.lowpoly(J.obj, "Jaw", 1500)
    sk.unwrap(jaw)
    sk.bake(J.obj, jaw, 512, OUT, f"{which}_Jaw", extrusion=0.04, material=sk.toon_material(), colour_only=True)
    for o in (S.obj, J.obj):
        o.hide_render = True
        o.hide_set(True)

    rig = lk.armature("Rig", BONES, joints)
    scale = 1.12 if which == "dire" else 1.0
    limbs = [[f"{b}.{x}" for b in ("FrontUpper", "FrontLower", "FrontPaw")] for x in "LR"] +             [[f"{b}.{x}" for b in ("HindUpper", "HindLower", "Hock", "HindPaw")] for x in "LR"]
    unweighted = lk.weigh_by_distance(body, rig, {k: v * scale for k, v in REACH.items()}, chains=limbs)
    assert unweighted == 0, f"{which}: {unweighted} unweighted vertices"
    head_z = joints["neckTop"][2] - 0.05
    group = body.vertex_groups["Head"]
    for v in body.data.vertices:
        if lk.to_roblox(v.co)[2] < head_z:
            for ge in list(v.groups):
                if body.vertex_groups[ge.group].name != "Head":
                    body.vertex_groups[ge.group].remove([v.index])
            group.add([v.index], 1.0, "REPLACE")
    pieces = [("Jaw", jaw, "paint"), ("Teeth", parts["Teeth"], "tooth"), ("LowerTeeth", parts["LowerTeeth"], "tooth"),
              ("Eyes", parts["Eyes"], "eye"), ("Pupils", parts["Pupils"], "pupil")]
    total = lk.triangles(body) + sum(lk.triangles(o) for _, o, _ in pieces)
    log(f"{which}: body {lk.triangles(body)} triangles, " + ", ".join(f"{nm} {lk.triangles(o)}" for nm, o, _ in pieces) + f"; total {total}")
    if DO_RENDER:                                       # what the game gets: the baked copy
        shots(which, joints, game["hinge"], jaw, parts["LowerTeeth"], tag="_game")
    for _, o, role in pieces:
        if role in ("tooth", "eye", "pupil"):
            o.data.materials.clear()                     # the game colours these by role
    lk.export_glb(os.path.join(OUT, FILES[which]), [body, rig] + [o for _, o, _ in pieces], apply_modifiers=False)
    rows = []
    for name, obj, role in pieces:
        vs = [lk.to_roblox(v.co) for v in obj.data.vertices]
        at = [(min(q[i] for q in vs) + max(q[i] for q in vs)) / 2 for i in range(3)]
        rows.append(f'\t\t\t{name} = {{ bone = "Head", role = "{role}", at = {vec(at)} }},')
    return "\n".join(rows)


def write_table(rows):
    text = TABLE_TEXT
    for which, row in rows.items():
        i = text.index("\t" + which + " = {")
        a = text.index("\t\trigid = {", i)
        b = text.index("\n\t\t},", a) + len("\n\t\t},")
        text = text[:a] + "\t\trigid = {\n" + row + "\n\t\t}," + text[b:]
        head = "\t" + which + " = {\n"
        if "painted = true" not in text[i:i + 300]:
            text = text[:i] + head + "\t\tpainted = true, -- Body and Jaw carry their own colour maps: leave them white\n" + text[i + len(head):]
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(text)
    log(f"wrote {TABLE}")


def build(which):
    spec = BODIES[which]
    game = GAME[which]
    lk.reset_scene()
    S, info, H = sculpt_body(which, spec, game["joints"])
    J = sculpt_jaw(spec, H, info)
    eyes, pupils = eye_pieces(H, info)
    parts = {"Teeth": teeth(H, spec, False), "LowerTeeth": teeth(H, spec, True), "Eyes": eyes, "Pupils": pupils}
    log(f"{which}: body {len(S.P)} points, jaw {len(J.P)} points")
    if DO_RENDER:
        render(which, spec, game, S.obj, J.obj, parts)
    if DO_EXPORT:
        return game_model(which, spec, game, S, J, parts)
    return None


ROWS = {}
for which in ONLY:
    ROWS[which] = build(which)
if DO_EXPORT and len(ONLY) == 2:
    write_table(ROWS)
