"""
The snake boss, "Old Rattlebarrel": the Wild West RPG's first boss fight
(user, 2026-12-02: "a snake monster with a cowboy hat, and its tail will be a
machine gun barrel that it will spin ... have a forked tongue that it sticks
out and hisses and wiggles"). An original gunslinger rattlesnake: its own
colours, hat, gun and face, not a copy of any film's snake.

Built on the rattlesnake's shape code (tools/monsters/snake.py: the head's
section curves, the body's section, the jaw's outline), which this loads
without running snake.py's own build, so that file stays untouched. What is
different from the snakes:
  Skin    smooth and bold, not a lattice of separate scales: one surface of
          diamond-shaped cells (shared vertices, smooth shading), each cell
          one flat colour, so the diamonds have clean straight edges.
          Charcoal with bone-pale diamonds outlined in black; a pale belly
  Head    wider and flatter than the snakes', a hard flat top, big jowls;
          heavy brow ridges slanting down over the eyes (a permanent scowl);
          three pale claw scars on its left cheek; one gold fang; two little
          horns at the front of the snout (user, 2026-12-02)
  Mouth   part of the skin, not a separate jaw (user, 2026-12-02: "can you
          make hte mouth blend into the body instead of being a visibly
          disjointed piece?"): the lower jaw is the skin's underside under
          the head, on a Jaw bone at the hinge, its outside running on past
          the corner of the mouth into the throat and the belly. The skin is
          cut along the lip line only from the snout to the corner, and the
          mouth is lined (palate, inner lip, floor, the back of the mouth),
          so it stretches open instead of hinging apart
  Hat     a battered black cattleman: creased crown with a front pinch,
          brim curled up at the sides and dipping in front, a leather band
          with rattle trophies and silver conchos, a bullet hole. Placed by
          measuring: its brim clears the skin under it everywhere
  Gun     only the barrels (user, 2026-12-02: "the gun section should only
          be the barrel"): the tail ends in a round iron breech, then six
          blued barrels between brass rings. The barrel cluster is its own
          piece (`Barrels`) so the game can spin it about the gun's axis
  Tongue  long, red and forked, as a chain of rigid pieces (Tongue1,
          Tongue2, then the `Fork` piece twice, spread apart) so the game can
          flick it out and wiggle it. It leaves from the floor of the mouth
          (`tongueRoot`, on the jaw), not the roof
  Belts   three belts of brass cartridges wrapped round the raised body

Version 2 (2026-12-02, the user's notes on the first preview and a reference
picture used for pose and proportion only): longer (SEGMENTS 40, was 28) for
smoother bends; stands in a tall S like a real rearing snake, the body rising
from its coil, arching over and running forward into the head so the head
flows out of the neck (no right angle); the tail holds the barrel straight up
out of the coil like a rattlesnake's rattle, and swings it over its back to
fire; the raised tail curves instead of running stiff and straight.
Then longer again, SEGMENTS 52 (user, 2026-12-02: "lets maek the snake even
longer too please, this will give us more room to play with"): the head and
the neck's thickening are as before, the extra length is body and taper.

Contract with the game (Client SnakeBossRenderer): the body lies straight,
head at -z, spine joint k at (0, 1, k), joint 0 = the back of the head, like
the snakes. Bones Seg1 (root), Head, Jaw (Head's child, from `hinge` to the
chin: turned about `hinge` it opens the mouth), Seg2..Seg52. One skinned
`Body` painted with mesh vertex colours (the game leaves it white); rigid
pieces ride a bone. Pieces built in place: Fangs (built open, fold back
about `fangRoot`), Eyes (glow), Pupils, Hat (Head), Gun and Barrels (Seg52;
the gun points along +z from `gunAxis`, the barrels spin about that line,
bullets leave from `muzzle`). Pieces built at the origin pointing -z, their
pivot at the origin: Tongue1, Tongue2, Fork (`tongue` lengths).

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/snakeboss.py -- <out folder> [render] [export] [viewer]
  export writes <out>/SnakeBoss.glb and src/ReplicatedStorage/Shared/Tables/SnakeBossMesh.luau
"""

import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bmesh  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import loftkit as lk  # noqa: E402

REPO = os.path.dirname(os.path.dirname(HERE))
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "SnakeBossMesh.luau")

# ---------------------------------------------------------------- the rattlesnake's shape code
# snake.py builds both snakes when it runs; only its definitions are wanted
# here, so its source is run up to the build loop.
_SNAKE = os.path.join(HERE, "snake.py")
with open(_SNAKE, encoding="utf-8") as _fh:
    _src = _fh.read()
_cut = _src.index("\ntexts = []")
S = {"__file__": _SNAKE, "__name__": "snake_shapes", "__builtins__": __builtins__}
exec(compile(_src[:_cut], _SNAKE, "exec"), S)

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
FLAGS = ARGS[1:]
DO_RENDER = "render" in FLAGS
DO_EXPORT = "export" in FLAGS
DO_VIEWER = "viewer" in FLAGS   # with render: also SnakeBossRest.glb and SnakeBossFire.glb, both poses for a web 3D view
os.makedirs(OUT, exist_ok=True)

# Longer than the rattlesnakes (28) so it bends smoothly (user, 2026-12-02:
# "make the snake longer too please to allow for a more fluid movement"),
# then longer again for "more room to play with" (40, then 52), and again
# ("i say we make hte snake even longer": 64). snake.py's functions read N
# when they run, so this lengthens them too.
S["N"] = 64
N, Y, J, JA, JB = S["N"], S["Y"], S["J"], S["JA"], S["JB"]
BELLY, ZC = S["BELLY"], S["ZC"]
CHORD = 1.0     # studs between spine joints (Shared.Monsters.SnakeBoss.CHORD)
RAISE = 12      # tail joints that lift out of the coil to hold the gun (SnakeBoss.RAISE)
Build, shade, noise, smooth = S["Build"], S["shade"], S["noise"], S["smooth"]
tusk, shield = S["tusk"], S["shield"]
P, P_normal, Q, throat = S["P"], S["P_normal"], S["Q"], S["throat"]
num, vec = S["num"], S["vec"]

GAME_SCALE = 1.8   # Shared.Monsters.SnakeBoss scale (only for the preview's player figure)
HEAD_LEN = 3.0

# The boss's head: wider and flatter than the rattlesnakes', a hard flat top
# (the brow edge B almost as high as the top T), big jowls. Fields as in
# snake.py HEAD_KEYS: z, (yt top, xb/yb brow edge, xs/ys widest, xl/yl lip, sharp).
BOSS_HEAD = [
    (-2.95, (1.25, 0.38, 1.22, 0.48, 1.02, 0.44, 0.900, 0.8)),   # snout front: broad and blunt
    (-2.62, (1.35, 0.52, 1.32, 0.66, 1.04, 0.62, 0.900, 1.0)),   # nostril
    (-2.15, (1.45, 0.66, 1.42, 0.85, 1.06, 0.80, 0.905, 1.0)),   # pit
    (-1.72, (1.53, 0.80, 1.50, 1.01, 1.07, 0.96, 0.910, 1.0)),   # eye
    (-1.30, (1.59, 0.92, 1.55, 1.21, 1.06, 1.15, 0.895, 0.8)),   # behind the eye
    (-0.80, (1.63, 1.00, 1.57, 1.41, 1.04, 1.32, 0.845, 0.4)),   # jowl
    (-0.35, (1.63, 0.98, 1.54, 1.47, 1.00, 1.36, 0.775, 0.1)),   # jowl at its widest: the corner of the mouth
    (0.10, (1.57, 0.86, 1.47, 1.29, 0.98, 1.16, 0.755, 0.0)),
    (0.70, (1.46, 0.58, 1.36, 0.80, 0.99, 0.68, 0.750, 0.0)),    # the pinch
    (1.50, (1.42, 0.42, 1.30, 0.60, 1.00, 0.47, 0.750, 0.0)),    # neck
]
S["HEAD_KEYS"] = [dict(t=z, **dict(zip(S["HEAD_FIELDS"], v))) for z, v in BOSS_HEAD]
S["head_fields"].cache_clear()
S["head_curve"].cache_clear()
S["EYE"] = (-1.86, 6.1)
S["EYE_R"] = 0.22
S["EYE_SUNK"] = 0.07

BOSS = {"head": 1.0, "neck": 0.7, "peak": 1.12, "tip": 0.42, "giant": True}


PEAK_AT = 10   # segments behind the head to the thickest point (a quarter of the 40-segment body)


def boss_profile():
    """Each segment's radius: thickening fast behind the head, so the reared
    S is a heavy neck (the rattlesnakes' peak at 35% left it a thin stalk),
    the thickest PEAK_AT segments back, then a long taper to the gun. The
    neck is measured in segments, so a longer body keeps the same neck and
    tapers over more length (at 40 segments this is the version 2 body)."""
    out = []
    for k in range(1, N + 1):
        u = k - 0.5
        if u < PEAK_AT:
            r = BOSS["neck"] + (BOSS["peak"] - BOSS["neck"]) * math.sin(u / PEAK_AT * math.pi / 2) ** 1.2
        else:
            r = BOSS["peak"] + (BOSS["tip"] - BOSS["peak"]) * ((u - PEAK_AT) / (N - PEAK_AT)) ** 1.5
        out.append(round(r, 3))
    return out


BOSS["radius"] = boss_profile()
g = BOSS["head"]

PAL = {
    "base": (94, 88, 74), "flank": (108, 100, 84), "inner": (48, 43, 37), "line": (34, 30, 28), "rim": (214, 196, 150),
    "blotch": (52, 47, 40), "belly": (224, 210, 174), "head": (70, 64, 55), "cheek": (88, 82, 70), "lip": (214, 196, 154),
    "lip_head": (128, 120, 102),
    "stripe": (26, 23, 22), "stripe_edge": (200, 180, 138), "scar": (190, 150, 132),
    "palate": (112, 36, 46), "throat": (58, 18, 26), "floor": (128, 44, 54),
    "leather": (118, 74, 42), "leather_dark": (78, 47, 28), "brass": (206, 160, 70), "brass_dark": (150, 110, 44),
    "lead": (150, 140, 128), "iron": (58, 58, 62), "steel": (70, 76, 86), "bore": (18, 18, 20), "wood": (110, 74, 44),
    "plate": (70, 64, 56), "pit": (20, 16, 16), "brow": (56, 51, 44),
    "fang": (240, 234, 218), "gold": (232, 180, 60), "sheath": (140, 60, 70), "chin": (222, 208, 172),
    "tail_dark": (34, 30, 28), "tail_mid": (96, 86, 72),
    "felt": (46, 40, 36), "felt_wear": (70, 62, 54), "band": (140, 98, 56), "silver": (196, 196, 202),
    "rattle": (214, 196, 156), "rattle_dark": (160, 142, 110),
    "tongue": (184, 30, 44), "tongue_dark": (160, 24, 38),
    "horn": (212, 196, 154),
}

# The cartridge belts: slanting leather bands all the way round the body,
# each with a ring of brass cartridges standing across it. The first is the
# bandolier behind the neck; the other two wrap the tail below the gun,
# feeding it. On the scales (columns -J..J) a band's middle is at
# bz + slant * j; under the belly (s -1..1 between the belly's edges, s = 1
# at column J) at bz + slant * J * s, so it closes round under the body
# (user, 2026-12-02: "make hte bullet belts wrap entirely around the snakes
# body, right now they cover the top but not the bottom belly part").
# (z of the band's middle on the top line, slant in z per scale column, half width)
BELTS = [(4.4, 0.06, 0.5), (N - 8.6, -0.07, 0.42), (N - 5.4, 0.07, 0.4)]
BELT_EDGE = 0.12        # the dark edge along each side of a band
STRAP_PROUD = 0.035     # the leather strap under the belly stands this far off the skin
STRAP_SUNK = 0.03       # ... its sides go this far into it
STRAP_FLANK = 3         # columns up each flank the strap runs on over the band on the scales, sinking into it
TAIL_RINGS = N - 3.6    # dark rings from here to the gun
FANG_ROOT = S["FANG_ROOT"]
MOUTH_TIP = (0, 0.9, -2.97)       # the front of the mouth, between the lips (venom leaves here)
TONGUE_ROOT = (0, 0.81, -2.5)     # on the floor of the mouth, near the front: the tongue rides the jaw
TONGUE = {"Tongue1": 0.6, "Tongue2": 0.55, "Fork": 0.72}   # lengths (head factor 1)
GUN_AXIS = (0, Y, float(N))   # a point on the gun's axis; the gun points along +z
MUZZLE_Z = N + 4.2


def rgbf(c):
    return (c[0] / 255, c[1] / 255, c[2] / 255, 1.0)


def island(B, build, colour):
    """Run build(bm) and paint (and orient) the faces it made as one closed island."""
    before = set(B.bm.faces)
    build(B.bm)
    new = [f for f in B.bm.faces if f not in before]
    bmesh.ops.recalc_face_normals(B.bm, faces=new)
    c = rgbf(colour)
    for f in new:
        for loop in f.loops:
            loop[B.col] = c
        B.painted.add(f)
    return new


def belt_at(z, j):
    """The cartridge belt over the cell at z, column j: (distance from the
    belt's middle line, its half width), or None off every belt."""
    for bz, slant, w in BELTS:
        off = abs(z - (bz + slant * j))
        if off <= w:
            return off, w
    return None


def belly_normal(spec, z, s):
    """The skin's outward direction under the belly at z, s (-1..1): away
    from the middle of the body's section there, across the body."""
    p = under(spec, z, s)
    n = p - Vector((0, (P(spec, z, J).y + under(spec, z, 0.0).y) / 2, z))
    n.z = 0
    return n.normalized()


def belt_round(spec, bz, slant, u):
    """A belt's middle line once round the body: u 0..0.5 over the scales
    from column -J to J, 0.5..1 under the belly from s = 1 back to -1.
    (point on the skin, outward direction, how far a strap lifts it)."""
    if u <= 0.5:
        j = -J + 4 * J * u
        z = bz + slant * j
        lift = STRAP_PROUD * min(max((STRAP_FLANK - (J - abs(j))) / STRAP_FLANK, 0.0), 1.0)
        return P(spec, z, j), P_normal(spec, z, j), lift
    s = 1 - 4 * (u - 0.5)
    z = bz + slant * J * s
    return under(spec, z, s), belly_normal(spec, z, s), STRAP_PROUD


def belt_straps(B, spec):
    """Each belt under the belly: a leather strap with dark edges standing
    STRAP_PROUD off the skin, its sides sunk STRAP_SUNK into it, the band
    running on from the scales' slant. It runs STRAP_FLANK columns up each
    flank over the band painted on the scales, sinking into the skin as it
    goes, so the two read as one belt."""
    for c, (bz, slant, w) in enumerate(BELTS):
        stations = []   # (surface at z, outward direction, band middle, lift)
        for j in range(-(J - STRAP_FLANK), -J, -1):
            f = (STRAP_FLANK - (J - abs(j))) / STRAP_FLANK
            stations.append((lambda z, j=j: P(spec, z, j), P_normal(spec, bz + slant * j, j), bz + slant * j,
                             STRAP_PROUD * f - 0.012 * (1 - f)))
        for i in range(13):
            s = -1 + i / 6
            zc = bz + slant * J * s
            stations.append((lambda z, s=s: under(spec, z, s), belly_normal(spec, zc, s), zc, STRAP_PROUD))
        for j in range(J - 1, J - STRAP_FLANK - 1, -1):
            f = (STRAP_FLANK - (J - abs(j))) / STRAP_FLANK
            stations.append((lambda z, j=j: P(spec, z, j), P_normal(spec, bz + slant * j, j), bz + slant * j,
                             STRAP_PROUD * f - 0.012 * (1 - f)))
        rings = []
        for surf, n, zc, lift in stations:
            top = [B.v(surf(zc + dz) + n * lift) for dz in (-w, -w + BELT_EDGE, w - BELT_EDGE, w)]
            sunk = [B.v(surf(zc + dz) - n * STRAP_SUNK) for dz in (-w, w)]
            rings.append((top, sunk, n))
        for k, ((ta, sa, na), (tb, sb, nb)) in enumerate(zip(rings, rings[1:])):
            out = na + nb
            vary = 0.95 + 0.1 * noise(c * 50 + k, 77)
            for q in range(3):
                colour = PAL["leather"] if q == 1 else PAL["leather_dark"]
                B.poly((ta[q], ta[q + 1], tb[q + 1], tb[q]), shade(colour, vary), out)
            B.poly((sa[0], ta[0], tb[0], sb[0]), shade(PAL["leather_dark"], vary), Vector((0, 0, -1)))
            B.poly((ta[3], sa[1], sb[1], tb[3]), shade(PAL["leather_dark"], vary), Vector((0, 0, 1)))


CARTRIDGES = 16   # round each belt (the old row on the scales was 12, from column -11 to 11)


def belt_cartridges(B, spec):
    """The belts' cartridges: brass cases with lead noses side by side all
    round each belt, standing across the band (along the body), evenly
    spaced and in pairs either side of the top line."""
    steps = 240
    for bz, slant, _ in BELTS:
        line = [belt_round(spec, bz, slant, i / steps) for i in range(steps + 1)]
        cum = [0.0]
        for a, b in zip(line, line[1:]):
            cum.append(cum[-1] + (b[0] - a[0]).length)
        total, top = cum[-1], cum[steps // 4]   # a quarter of the way round is the top line
        gap = total / CARTRIDGES
        i = 0
        for c in sorted(((top + (c + 0.5) * gap) % total) for c in range(CARTRIDGES)):
            while i < steps - 1 and cum[i + 1] < c:
                i += 1
            f = (c - cum[i]) / max(cum[i + 1] - cum[i], 1e-9)
            p = line[i][0].lerp(line[i + 1][0], f)
            n = line[i][1].lerp(line[i + 1][1], f).normalized()
            lift = line[i][2] + (line[i + 1][2] - line[i][2]) * f
            lean = Vector((0, 0, 1)) - n * n.z
            lean = lean.normalized() if lean.length > 1e-4 else Vector((0, 0, 1))
            base = p + n * (0.06 + max(lift, 0.0)) - lean * 0.3
            tip = base + lean * 0.46
            cyl(B, base, tip, 0.088, 0.088, PAL["brass"], n=6, caps=(True, False))
            island(B, lambda bm, t=tip, d=lean: lk.horn(bm, t + d * 0.025, d, 0.18, 0.085, samples=2, n=6),
                   PAL["lead"])


def mix(a, b, t):
    t = min(max(t, 0.0), 1.0)
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def cyl(B, a, b, ra, rb, colour, n=16, caps=(True, True), cap_colour=None):
    """A straight tube from a to b (Roblox points), radius ra at a and rb at b."""
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    ref = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
    ax = d.cross(ref).normalized()
    ay = d.cross(ax).normalized()
    ring_a, ring_b = [], []
    dirs = []
    for k in range(n):
        t = 2 * math.pi * k / n
        o = ax * math.cos(t) + ay * math.sin(t)
        dirs.append(o)
        ring_a.append(B.v(a + o * ra))
        ring_b.append(B.v(b + o * rb))
    for k in range(n):
        k2 = (k + 1) % n
        B.poly((ring_a[k], ring_a[k2], ring_b[k2], ring_b[k]), colour, dirs[k] + dirs[k2])
    for ring, centre, out, on in ((ring_a, a, -d, caps[0]), (ring_b, b, d, caps[1])):
        if on:
            cv = B.v(centre)
            for k in range(n):
                B.poly((ring[k], ring[(k + 1) % n], cv), cap_colour or colour, out)


# ---------------------------------------------------------------- the mouth
# The lower jaw is the skin's underside under the head (see build_skin), on
# the Jaw bone. Head units (the boss's head factor g is 1).
LIP_GAP = Vector((0, -0.006, 0))     # the lower lip sits a hair under the upper: the mouth's line
JAW_ACROSS = (-0.9, -0.72, -0.48, -0.2, 0.2, 0.48, 0.72, 0.9)   # the underside's points between its edges
PALATE_ACROSS = (-0.66, -0.33, 0.0, 0.33, 0.66)
FLOOR_ACROSS = (-1.0, -0.5, 0.0, 0.5, 1.0)
Z_MERGE = 1.0                       # the jaw's outside has become the belly here
JAW_HOLD = (ZC - 0.15, ZC + 0.65)   # the Jaw bone lets go of the jaw's outside between these, so the throat stretches
JAW_DEPTH = [{"t": -2.86, "d": 0.14}, {"t": -2.5, "d": 0.28}, {"t": -1.6, "d": 0.42}, {"t": -0.8, "d": 0.5},
             {"t": ZC, "d": 0.47}]    # how far the jaw's underside hangs below the lip line
JAW_TIP = JAW_DEPTH[0]["t"]


def jaw_depth(zh):
    return lk.catmull(JAW_DEPTH, min(max(zh, JAW_TIP), ZC), "d")


def jaw_out(z, s, edge, d):
    """The jaw's outside at z: from the lip (s = +-1, at `edge`) bulging out
    a little, then round under the chin to the middle (s = 0), d below."""
    xe, ye = edge.x, edge.y
    p = (Vector((0.0, ye - d)), Vector((0.62 * xe, ye - d)), Vector((xe * 1.04, ye - 0.62 * d)), Vector((xe, ye)))
    q = S["_bez"](p, min(abs(s), 1.0))
    return Vector((q.x if s >= 0 else -q.x, q.y, z))


def under(spec, z, s):
    """The skin's underside between its two edges (s -1..1, 0 the middle):
    the lower jaw's outside under the head, turning into the belly between
    the corner of the mouth and Z_MERGE; then the belly (Q)."""
    zh = z / g
    if zh >= Z_MERGE:
        return Q(spec, z, s)
    edge = P(spec, z, J)
    jaw = jaw_out(z, s, edge, jaw_depth(zh) * g)
    if zh <= ZC:
        return jaw
    drop = (Y - 0.78 * S["radius_at"](spec, max(z, -0.4))) - edge.y
    belly = Vector((edge.x * s, edge.y + drop * (1 - abs(s) ** 2.2), z))
    return jaw.lerp(belly, smooth((zh - ZC) / (Z_MERGE - ZC)))


def palate_at(spec, z, v):
    """The roof of the mouth between the upper lips (v -1..1), arched a little."""
    lip = P(spec, z, J)
    arch = 0.10 * g * smooth((z / g + 2.95) / 0.5)
    return Vector((lip.x * v, lip.y + arch * (1 - abs(v) ** 2.2), z))


def floor_at(spec, z, v):
    """The floor of the mouth between the lower lips (v -1..1): just inside
    them, dipping in the middle, hardly at the front (where the tongue slips
    out between the shut lips)."""
    lip = P(spec, z, J) + LIP_GAP
    zh = z / g
    dip = min(0.14, 0.6 * jaw_depth(zh)) * g * smooth((zh - JAW_TIP) / 0.5)
    return Vector((lip.x * 0.97 * v, lip.y - 0.02 * g - dip * (1 - v * v), z))


def under_colour(z, s, i, k):
    """The underside's colour at z, s from its middle (0) to its edge (1):
    under the head the lower lip's band (as the upper lip's) and dark sides
    round a pale chin, turning into the belly behind the corner of the
    mouth; the tail's rings. (The belts under the belly are straps of their
    own over the skin: build_skin.)"""
    zh = z / g
    if z > TAIL_RINGS:
        return PAL["tail_dark"] if int((N + 0.3 - z) / 0.5) % 2 == 0 else PAL["tail_mid"]
    if zh < Z_MERGE:
        vary = 0.96 + 0.08 * noise(i, 99 + k)
        sides = 0.45 + 0.6 * smooth((zh - ZC) / (Z_MERGE - ZC))
        if s >= 0.82 and zh < ZC + 0.25:
            return shade(PAL["lip_head"], vary)
        if s >= sides:
            return shade(PAL["cheek"], vary)
        return shade(PAL["chin"] if zh < ZC else PAL["belly"], vary)
    return shade(PAL["belly"], 0.96 + 0.08 * noise(i, 99))


def hold_jaw(body, shares):
    """Give the Jaw bone its share of each lower-jaw point ({vertex index:
    share}); the bones already holding it make room (at most 4 a point)."""
    if body.vertex_groups.get("Jaw") is None:
        body.vertex_groups.new(name="Jaw")
    names = {vg.index: vg.name for vg in body.vertex_groups}
    for idx, w in shares.items():
        v = body.data.vertices[idx]
        held = [(names[ge.group], ge.weight) for ge in v.groups if names[ge.group] != "Jaw"]
        for nm, _ in held:
            body.vertex_groups[nm].remove([idx])
        total = sum(wt for _, wt in held) or 1.0
        share = sorted([(nm, wt / total * (1 - w)) for nm, wt in held] + [("Jaw", w)], key=lambda x: -x[1])[:4]
        total = sum(wt for _, wt in share)
        for nm, wt in share:
            if wt / total > 0.01:
                body.vertex_groups[nm].add([idx], wt / total, "REPLACE")


# ---------------------------------------------------------------- the skin
# How long the rows of cells are: ROW_LENGTH times as long as a cell is
# wide, on the body at least ROW_MIN and at most ROW_MAX. 64 segments and
# the belts all round only fit under Roblox's 20,000 triangles a mesh with
# cells a little longer than they were at 52 segments (1.2, 0.085, 0.22):
# most rows are in the thin tail, where ROW_MIN stretches them. The head's
# rows are as they were (1.2, 0.085 to 0.13).
ROW_LENGTH = 1.3
ROW_MIN = 0.15
ROW_MAX = 0.27


def rows(spec):
    """z of every row of cells (ROW_LENGTH etc.); an even count (an odd last
    index) so the belly's last strip ends on the last row."""
    z = (-HEAD_LEN + 0.12) * g
    zs = [z]
    while z < N + 0.3:
        half = 0.0
        prev = P(spec, z, 0)
        for u in range(1, J + 1):
            cur = P(spec, z, u)
            half += (cur - prev).length
            prev = cur
        head = z < 1.5 * g
        z += min(max((1.2 if head else ROW_LENGTH) * half / J, 0.085 if head else ROW_MIN), 0.13 if head else ROW_MAX)
        zs.append(z)
    if len(zs) % 2:
        zs.append(zs[-1] + 0.1)
    return zs


def skin_colours(zs):
    """colour(i, j) for the cell centred on row i, column j (-J..J)."""
    first = next(i for i, z in enumerate(zs) if z > 6.4)   # the first diamond, behind the bandolier
    period = 14

    def colour(i, j):
        z = zs[i]
        zh = z / g
        a = abs(j)
        vary = 0.95 + 0.1 * noise(i, j)
        # the cartridge belts
        belt = belt_at(z, j)
        if belt:
            off, w = belt
            return shade(PAL["leather_dark"] if off > w - BELT_EDGE else PAL["leather"], vary)
        if z > TAIL_RINGS:                           # dark rings into the gun
            ring = int((N + 0.3 - z) / 0.5)
            return shade(PAL["tail_dark"] if ring % 2 == 0 else PAL["tail_mid"], vary)
        if zh < 1.2:                                 # the head: plain, with a pale lip line
            if zh < ZC + 0.25 and a >= J - 1 and zh > -2.95:
                return shade(PAL["lip_head"], vary)
            return shade(PAL["head"] if a <= JB else PAL["cheek"], vary)
        # the body: a chain of diamonds down the back (lattice steps, so their
        # edges are the cells' own straight diagonals), dark blotches low on
        # the flanks between them
        k = round((i - first) / period)
        ic = first + k * period
        if ic % 2:
            ic += 1
        m = abs(i - ic) + a
        if i >= first - 6:
            if m <= 2:
                return shade(PAL["inner"], vary)
            if m <= 3:
                return shade(PAL["line"], vary)
            if m <= 5:
                return shade(PAL["rim"], vary)
            if m <= 6:
                return shade(PAL["line"], vary)
            if abs(abs(i - ic) - period / 2) + abs(a - (J - 5)) <= 3:
                return shade(PAL["blotch"], vary)
        if a >= J - 2:
            return shade(PAL["flank"], vary)
        return shade(PAL["base"], vary)

    return colour


def build_skin(spec):
    zs = rows(spec)
    R = len(zs)
    cols = 2 * J + 1
    grid = [[P(spec, z, j) for j in range(-J, J + 1)] for z in zs]
    normals = [[P_normal(spec, z, j) for j in range(-J, J + 1)] for z in zs]
    B = Build()
    V = {}

    def vert(i, jj):
        key = (i, jj)
        if key not in V:
            V[key] = B.v(grid[i][jj])
        return V[key]

    colour = skin_colours(zs)
    # cells: one diamond round every lattice point with i + jj even, through
    # its four neighbours (shared, so the skin is one smooth surface)
    for i in range(R):
        for jj in range(cols):
            if (i + jj) % 2:
                continue
            ring = [(i + di, jj + dj) for di, dj in ((-1, 0), (0, 1), (1, 0), (0, -1))
                    if 0 <= i + di < R and 0 <= jj + dj < cols]
            if len(ring) < 3:
                continue
            B.poly([vert(a, b) for a, b in ring], colour(i, jj - J), normals[i][jj])

    # The underside, between the two lip / belly edges, on the odd rows
    # (whose edge points are the lattice's own). Under the head it is the
    # lower jaw's outside, round under the chin and on past the corner of
    # the mouth into the throat and the belly, one skin with the rest
    # (user, 2026-12-02: "can you make hte mouth blend into the body instead
    # of being a visibly disjointed piece?"). From the snout to the corner of
    # the mouth its edges are the lower lip, points of its own a hair under
    # the upper lip's, so the mouth opens there. `jaw_w`: the share of each
    # point the Jaw bone carries.
    jaw_w = {}

    def jaw_v(p, w=1.0):
        v = B.v(p)
        if w > 0.005:
            jaw_w[v] = w
        return v

    down, up, ahead = Vector((0, -1, 0)), Vector((0, 1, 0)), Vector((0, 0, -1))
    odd = list(range(1, R, 2))
    mouth_rows = [i for i in odd if zs[i] < ZC * g]
    lower, outer = {}, {}
    for i in odd:
        z = zs[i]
        hold = 1.0 - smooth((z / g - JAW_HOLD[0]) / (JAW_HOLD[1] - JAW_HOLD[0]))
        if z < ZC * g:
            lower[i] = (jaw_v(grid[i][0] + LIP_GAP), jaw_v(grid[i][2 * J] + LIP_GAP))
            ends = lower[i]
        else:
            ends = (vert(i, 0), vert(i, 2 * J))
        outer[i] = [ends[0]] + [jaw_v(under(spec, z, s), hold) for s in JAW_ACROSS] + [ends[1]]
    s_row = [-1.0] + list(JAW_ACROSS) + [1.0]
    for i0, i1 in zip(odd, odd[1:]):
        zm = (zs[i0] + zs[i1]) / 2
        a_row, b_row = outer[i0], outer[i1]
        centre = Vector((0, (P(spec, zm, J).y + under(spec, zm, 0.0).y) / 2, zm))
        for k in range(len(a_row) - 1):
            quad = (a_row[k], a_row[k + 1], b_row[k + 1], b_row[k])
            mid = sum((Vector(lk.to_roblox(v.co)) for v in quad), Vector()) / 4
            B.poly(quad, under_colour(zm, abs(s_row[k] + s_row[k + 1]) / 2, i0, k), mid - centre)

    # The mouth's lining: the palate on the upper lip (it stays with the
    # head), the inner lip and the floor on the lower (with the jaw), and
    # the back of the mouth between them at its corner, which stretches as
    # the jaw drops; webs close the corners.
    pal = {i: [vert(i, 0)] + [B.v(palate_at(spec, zs[i], v)) for v in PALATE_ACROSS] + [vert(i, 2 * J)]
           for i in mouth_rows}
    flo = {i: [jaw_v(floor_at(spec, zs[i], v)) for v in FLOOR_ACROSS] for i in mouth_rows}
    for i0, i1 in zip(mouth_rows, mouth_rows[1:]):
        for k in range(len(pal[i0]) - 1):
            B.poly((pal[i0][k], pal[i0][k + 1], pal[i1][k + 1], pal[i1][k]), PAL["palate"], down)
        for k in range(len(flo[i0]) - 1):
            B.poly((flo[i0][k], flo[i0][k + 1], flo[i1][k + 1], flo[i1][k]), PAL["floor"], up)
        for side, k in ((0, 0), (1, len(flo[i0]) - 1)):
            B.poly((lower[i0][side], lower[i1][side], flo[i1][k], flo[i0][k]), PAL["lip"], up)
    last = mouth_rows[-1]
    corner = odd[odd.index(last) + 1]
    top, bottom = pal[last], [lower[last][0]] + flo[last] + [lower[last][1]]
    for k in range(len(top) - 1):
        B.poly((bottom[k + 1], bottom[k], top[k], top[k + 1]), PAL["throat"], ahead)
    for side, jj in ((0, 0), (1, 2 * J)):
        B.poly((vert(corner, jj), lower[last][side], vert(last, jj)), PAL["lip_head"], Vector((2 * side - 1, 0, 0)))

    # The chin's front, and a row of small teeth inside each lower lip.
    first = mouth_rows[0]
    z1 = zs[first]
    loop = outer[first] + list(reversed(flo[first]))
    chin = jaw_v(Vector((0, P(spec, z1, J).y - 0.45 * jaw_depth(z1 / g) * g, z1 - 0.09 * g)))
    for a in range(len(loop)):
        B.poly((loop[a], loop[(a + 1) % len(loop)], chin), PAL["chin"], ahead)
    for side in (1, -1):
        for zh in (-2.55, -2.25, -1.95, -1.65, -1.35, -1.05):
            lip = P(spec, zh * g, J)
            n0 = len(B.bm.verts)
            tusk(B, Vector((side * lip.x * 0.87, lip.y - 0.047 * g, zh * g)), (-0.3 * side, 1, 0.25), 0.13 * g,
                 0.03 * g, PAL["fang"], samples=2, n=5)
            B.bm.verts.ensure_lookup_table()
            for idx in range(n0, len(B.bm.verts)):
                jaw_w[B.bm.verts[idx]] = 1.0

    # The snout's front: a blunt dome.
    loop = [vert(0, jj) for jj in range(1, cols, 2)] + list(reversed(pal[first]))
    pts = [Vector(lk.to_roblox(v.co)) for v in loop]
    centre = sum(pts, Vector()) / len(pts)
    ring2 = [B.v(centre + (p - centre) * 0.55 + Vector((0, 0, -0.08 * g))) for p in pts]
    tipv = B.v(centre + Vector((0, 0, -0.12 * g)))
    ahead = Vector((0, 0, -1))
    for a in range(len(loop)):
        b = (a + 1) % len(loop)
        B.poly((loop[a], loop[b], ring2[b], ring2[a]), PAL["plate"], ahead + (pts[a] - centre).normalized())
        B.poly((ring2[a], ring2[b], tipv), PAL["plate"], ahead)
    # The tail's end (inside the gun's cuff).
    L = R - 1
    loop = [vert(L, jj) for jj in range(0, cols, 2)] + list(reversed(outer[L][1:-1]))
    endv = B.v(Vector((0, Y, zs[L] + 0.05)))
    for a in range(len(loop)):
        B.poly((loop[a], loop[(a + 1) % len(loop)], endv), PAL["tail_dark"], Vector((0, 0, 1)))

    # The head's plates.
    def surf(z, u):
        return P(spec, z, u)

    def norm(z, u):
        return P_normal(spec, z, u)

    def plate(zh, u, dz, du, h, col, **kw):
        for side in ((1, -1) if u != 0 else (1,)):
            shield(B, surf, norm, zh * g, u * side, dz * g, du, h * g, col, **kw)

    plate(-2.68, 6.4, 0.07, 0.6, 0.02, PAL["pit"], n=8, power=2.0)                  # nostrils
    plate(-2.3, 8.6, 0.1, 0.8, 0.01, PAL["pit"], n=8, power=2.2)                    # heat pits

    # Three claw scars across its left eye (thin pale welts; the snake's left is -x).
    for k in (-1, 0, 1):
        stations = []
        for s_ in range(6):
            t = s_ / 5
            z = (-1.42 - 0.62 * t + 0.24 * k) * g
            u = -(4.2 + 4.6 * t)
            p, n = P(spec, z, u), P_normal(spec, z, u)
            w = math.sin(math.pi * (0.08 + 0.84 * t))
            stations.append((tuple(p + n * 0.012 * g), (0.012 + 0.03 * w) * g, (0.008 + 0.018 * w) * g, 0.02 * g))
        island(B, lambda bm, st=stations: lk.path_loft(bm, st, n=8, rings_per_station=2), PAL["scar"])

    # The brows: heavy ridges along the brow edge that slant down over the
    # front of each eye, so it always scowls.
    for side in (1, -1):
        stations = []
        for k in range(7):
            t = k / 6
            z = (-1.15 - 1.15 * t) * g
            u = side * (4.5 + 1.6 * t)
            p, n = P(spec, z, u), P_normal(spec, z, u)
            bulge = math.sin(math.pi * t ** 1.9)    # thickest over the front of the eye
            c = p + n * ((0.01 + 0.04 * bulge) * g) + Vector((side * 0.02 * bulge * g, 0, 0))
            stations.append((tuple(c), (0.04 + 0.12 * bulge) * g, (0.025 + 0.07 * bulge) * g, 0.1 * g))
        island(B, lambda bm, st=stations: lk.path_loft(bm, st, n=14, rings_per_station=3), PAL["brow"])

    # The snout's two little horns (user, 2026-12-02: "little horn protrusions
    # at the front of its snout"): short, thick at the root, curving up a
    # little, the skin's colour at the root and pale bone at the tip.
    for side in (1, -1):
        z = -2.8 * g
        u = side * 2.3
        p, n = P(spec, z, u), P_normal(spec, z, u)
        d = (n * 0.8 + Vector((0.2 * side, 0, -0.6))).normalized()
        tusk(B, p - n * (0.035 * g), d, 0.36 * g, 0.095 * g, PAL["horn"], bend=(0, 0.06 * g, 0), samples=6, n=10,
             tip=0.01 * g, colour_fn=lambda t: mix(PAL["head"], PAL["horn"], smooth((t - 0.1) * 1.7)))

    # The belts: straps under the belly, cartridges all the way round.
    belt_straps(B, spec)
    belt_cartridges(B, spec)

    B.bm.verts.index_update()
    shares = {v.index: w for v, w in jaw_w.items()}
    body = B.finish("Body")
    return body, zs, shares


def build_fangs(spec):
    """Two long hooked fangs in fleshy sheaths (built down: open). The right
    one is capped in gold."""
    B = Build()
    for side in (1, -1):
        root = Vector((0.3 * side * g, Y + (FANG_ROOT[1] - Y) * g, FANG_ROOT[2] * g))
        tusk(B, root + Vector((0, 0.06 * g, 0)), (0, -1, -0.25), 0.42 * g, 0.14 * g, PAL["sheath"], samples=4, n=10,
             tip=0.05 * g)
        colour = PAL["gold"] if side > 0 else PAL["fang"]
        tusk(B, root + Vector((0, -0.1 * g, -0.03 * g)), (0, -1, -0.28), 1.12 * g, 0.09 * g, colour,
             bend=(0, 0.08 * g, 0.45 * g), samples=10, n=8)
    return B.finish("Fangs")


# ---------------------------------------------------------------- the tongue (built at the origin along -z)
def build_tongue_piece(name, length, r0, r1, colour):
    B = Build()
    # starts a little behind its pivot, inside the piece before it, so the
    # joint never opens when the chain bends
    lk.loft(B.bm, [{"t": 0, "rx": r0 * 0.9, "top": r0 * 0.5, "bot": r0 * 0.5},
                   {"t": 0.15, "rx": r0, "top": r0 * 0.55, "bot": r0 * 0.55},
                   {"t": 1, "rx": r1, "top": r1 * 0.55, "bot": r1 * 0.55}], r0 * 1.1, -length, samples=5, n=10)
    return B.finish(name, default=colour)


def build_fork():
    B = Build()
    lk.horn(B.bm, (0, 0, 0.03 * g), (0, 0, -1), TONGUE["Fork"] * g, 0.032 * g, samples=6, n=8)
    return B.finish("Fork", default=PAL["tongue_dark"])


# ---------------------------------------------------------------- the hat (built in place on the head)
HAT_CROWN = (0.74, 0.86)   # the crown's half sizes at its base (head factor 1)
HAT_CLEAR = 0.06           # the brim's least gap over the skin (brows and horns included)


def hat_frame(lift=0.0):
    """Where the hat sits (Roblox axes): on the flat top behind the eyes,
    tipped forward a little and cocked a little to its left, raised by
    `lift` (hat_lift measures how much the brim needs to clear the skin)."""
    z0 = -0.8 * g
    top = S["head_fields"](round(z0 / g, 4))["yt"]
    y0 = Y + (top - Y) * g - 0.07 * g + lift
    return (Matrix.Translation(Vector((0, y0, z0))) @ Matrix.Rotation(math.radians(-3), 4, "X")
            @ Matrix.Rotation(math.radians(6), 4, "Z"))


def hat_lift(body, hat):
    """How far the hat must rise so no part of it outside the crown's base
    is inside, or closer than HAT_CLEAR above, the skin under it: a ray down
    onto the body (its brows and horns too) from above every hat vertex. The
    crown is left out: it sits on the head on purpose (its hidden plug goes
    into the head)."""
    from mathutils.bvhtree import BVHTree
    verts = [Vector(lk.to_roblox(v.co)) for v in body.data.vertices]
    tree = BVHTree.FromPolygons(verts, [tuple(p.vertices) for p in body.data.polygons])
    inv = hat_frame().inverted()
    crx, crz = HAT_CROWN[0] * g + 0.06, HAT_CROWN[1] * g + 0.06
    need, worst = 0.0, None
    for v in hat.data.vertices:
        p = Vector(lk.to_roblox(v.co))
        q = inv @ p
        if (q.x / crx) ** 2 + (q.z / crz) ** 2 <= 1.0:
            continue
        hit = tree.ray_cast(Vector((p.x, p.y + 6.0, p.z)), Vector((0, -1, 0)))
        if hit[0] is not None and hit[0].y + HAT_CLEAR - p.y > need:
            need, worst = hit[0].y + HAT_CLEAR - p.y, p
    return need, worst


def build_hat(lift=0.0):
    M = 48
    Hc = 0.94 * g                              # crown height (at the back; the front slopes lower)
    crx, crz = HAT_CROWN[0] * g, HAT_CROWN[1] * g   # crown at its base (half sizes)
    trx, trz = 0.54 * g, 0.66 * g              # crown at its top: a strong taper
    brx, brz = 1.62 * g, 1.72 * g              # brim
    th = 0.055 * g                             # brim thickness
    plug = 0.34 * g                            # the crown goes on down into the head, hidden: never a gap under it
    F = hat_frame(lift)
    B = Build()

    def angle(k):
        return 2 * math.pi * k / M

    def crease(x, z):                          # the dent down the middle of the top, front to back,
        slope = 0.1 * g * min(max(-z / trz, 0.0), 1.0)   # and the top slopes down toward the front
        return 0.3 * g * math.exp(-(x / (0.27 * g)) ** 2) * (1 - min(1.0, (abs(z) / (trz * 1.05)) ** 3)) + slope

    def pinch(a, h):                           # the front pinch: a deep dent either side of the front, high up
        da = min(abs(a - 0.55), abs(a - (2 * math.pi - 0.55)))
        return 0.2 * g * math.exp(-(da / 0.36) ** 2) * smooth((h / Hc - 0.25) / 0.6)

    def brim_h(a, f):                          # f: 0 at the crown, 1 at the edge
        sx, sz = math.sin(a), -math.cos(a)
        curl = 0.4 * g * (f ** 2.2) * (sx * sx) ** 1.2
        dip = -0.08 * g * (f ** 1.5) * (sz * sz) * (1.0 if sz < 0 else 0.6)
        return curl + dip

    def pt(a, rx, rz, h, inward=0.0):
        sx, sz = math.sin(a), -math.cos(a)
        return Vector((sx * (rx - inward), h, sz * (rz - inward)))

    def top_h(a, f):                           # the crown's top at fraction f of the way out
        sx, sz = math.sin(a), -math.cos(a)
        x, z = sx * trx * f, sz * trz * f
        return Hc - crease(x, z) - 0.05 * g * f ** 4

    def side_r(a, h):                          # the crown's half size at height h (sloping front: lower there)
        f = (Hc - h) / Hc
        return trx + (crx - trx) * f, trz + (crz - trz) * f

    profile = []                               # (ring of points, colour of the faces between it and the next ring)
    for f in (0.3, 0.6, 0.85, 1.0):            # the top, out from the middle
        profile.append(([pt(angle(k), trx * f, trz * f, top_h(angle(k), f), pinch(angle(k), Hc) * f)
                         for k in range(M)], PAL["felt"]))
    for drop in (0.06, 0.16):                  # its rounded edge
        ring = []
        for k in range(M):
            a = angle(k)
            hh = top_h(a, 1.0) - drop * g
            rx, rz = side_r(a, hh + 0.02 * g)
            ring.append(pt(a, rx, rz, hh, pinch(a, hh)))
        profile.append((ring, PAL["felt"]))
    for h in (0.6, 0.42, 0.27):                # down the crown
        ring = []
        for k in range(M):
            a = angle(k)
            hh = min(h * Hc, top_h(a, 1.0) - 0.24 * g)
            rx, rz = side_r(a, hh)
            ring.append(pt(a, rx, rz, hh, pinch(a, hh)))
        profile.append((ring, PAL["felt"]))
    band = 0.032 * g                           # the hat band stands proud of the felt
    profile.append(([pt(angle(k), crx + band, crz + band, 0.23 * Hc) for k in range(M)], PAL["band"]))
    profile.append(([pt(angle(k), crx + band, crz + band, 0.03 * Hc) for k in range(M)], PAL["felt"]))
    for f in (0.0, 0.2, 0.45, 0.7, 0.88, 1.0):  # the brim's top
        profile.append(([pt(angle(k), crx + (brx - crx) * f, crz + (brz - crz) * f, brim_h(angle(k), f) + th / 2)
                         for k in range(M)], PAL["felt"] if f < 1.0 else PAL["felt_wear"]))
    profile.append(([pt(angle(k), brx + th * 0.55, brz + th * 0.55, brim_h(angle(k), 1.0)) for k in range(M)],
                    PAL["felt_wear"]))         # the rolled edge
    for f in (1.0, 0.7, 0.4, 0.0):             # the brim's underside
        profile.append(([pt(angle(k), crx + (brx - crx) * f, crz + (brz - crz) * f, brim_h(angle(k), f) - th / 2)
                         for k in range(M)], PAL["felt"]))
    profile.append(([pt(angle(k), crx * 0.94, crz * 0.94, -th / 2) for k in range(M)], PAL["felt"]))
    profile.append(([pt(angle(k), crx * 0.9, crz * 0.9, -plug) for k in range(M)], PAL["felt"]))

    def W(p):
        return (F @ p.to_4d()).to_3d()

    shell_before = set(B.bm.faces)
    top = B.v(W(Vector((0, Hc - crease(0, 0) - 0.02 * g, 0))))
    rings = [[B.v(W(p)) for p in ring] for ring, _ in profile]
    centre_out = W(Vector((0, Hc * 0.5, 0)))
    for k in range(M):
        k2 = (k + 1) % M
        B.poly((top, rings[0][k], rings[0][k2]), PAL["felt"], W(Vector((0, Hc + 1, 0))) - centre_out)
    for r in range(len(rings) - 1):
        colour = profile[r][1]
        for k in range(M):
            k2 = (k + 1) % M
            quad = (rings[r][k], rings[r][k2], rings[r + 1][k2], rings[r + 1][k])
            mid = sum((Vector(lk.to_roblox(v.co)) for v in quad), Vector()) / 4
            B.poly(quad, colour, mid - centre_out)
    bottom = B.v(W(Vector((0, -plug, 0))))
    last = rings[-1]
    for k in range(M):
        B.poly((last[k], last[(k + 1) % M], bottom), PAL["felt"], W(Vector((0, -1, 0))) - W(Vector((0, 0, 0))))
    # the shell is closed: let Blender turn every face outward (under the curled brim
    # a hand-picked "outward" is ambiguous)
    bmesh.ops.recalc_face_normals(B.bm, faces=[f for f in B.bm.faces if f not in shell_before])

    # rattle trophies tucked in the band on its left, three of them fanned up
    # and back along the crown like feathers
    for n_r, (ang, lean) in enumerate(((-1.95, 0.0), (-2.25, 0.3), (-1.65, -0.3))):
        p0 = pt(ang, crx + band + 0.02 * g, crz + band + 0.02 * g, 0.12 * Hc)
        sx, sz = math.sin(ang), -math.cos(ang)
        up = Vector((sx * 0.3, 0.8, sz * 0.3 + 0.55 + lean)).normalized()
        for b_k in range(4):
            r = (0.085 - 0.012 * b_k) * g
            c = p0 + up * (0.08 + 0.13 * b_k) * g
            colour = PAL["rattle"] if b_k % 2 == 0 else PAL["rattle_dark"]
            island(B, lambda bm, cc=W(c), rr=r: lk.ball(bm, cc, rr, segs=10), colour)
    # silver conchos round the band
    for ang in (0.0, 1.2, -1.2, 2.5, -2.6):
        if -2.4 < ang < -1.5:
            continue
        a = ang % (2 * math.pi)
        p = pt(a, crx + band, crz + band, 0.13 * Hc)
        out = Vector((math.sin(a), 0, -math.cos(a)))
        cyl(B, W(p - out * 0.01), W(p + out * 0.03 * g), 0.075 * g, 0.06 * g, PAL["silver"], n=12)
    # a bullet hole through the crown, high on its right
    for a, hh in ((1.35, 0.5),):
        f = (Hc - hh * Hc) / Hc
        rx, rz = trx + (crx - trx) * f, trz + (crz - trz) * f
        p = pt(a, rx, rz, hh * Hc, pinch(a, hh * Hc))
        out = Vector((math.sin(a), 0.1, -math.cos(a))).normalized()
        cyl(B, W(p - out * 0.02), W(p + out * 0.012), 0.07 * g, 0.068 * g, PAL["felt_wear"], n=10,
            cap_colour=PAL["felt_wear"])
        cyl(B, W(p - out * 0.02), W(p + out * 0.016), 0.04 * g, 0.04 * g, PAL["bore"], n=8)
    return B.finish("Hat")


# ---------------------------------------------------------------- the gatling (built in place on the tail)
def axis_pt(z, x=0.0, y=0.0):
    return Vector((GUN_AXIS[0] + x, GUN_AXIS[1] + y, z))


def build_gun():
    """Only the collar the tail ends in (user, 2026-12-02: "the gun section
    should only be the barrel"): iron bands round a leather wrap, closed by
    a round iron breech the barrels turn against. No receiver, magazine or
    crank."""
    B = Build()
    cyl(B, axis_pt(N - 1.05), axis_pt(N - 0.75), 0.6, 0.6, PAL["iron"], n=20)
    cyl(B, axis_pt(N - 0.8), axis_pt(N - 0.05), 0.57, 0.58, PAL["leather"], n=20)
    for z in (N - 0.55, N - 0.3):
        cyl(B, axis_pt(z), axis_pt(z + 0.07), 0.595, 0.595, PAL["leather_dark"], n=20)
    cyl(B, axis_pt(N - 0.1), axis_pt(N + 0.22), 0.62, 0.55, PAL["iron"], n=20)
    return B.finish("Gun")


def build_barrels():
    """Six blued barrels round an iron rod, held by three brass rings. They
    start right at the breech and spin as one about the gun's axis."""
    B = Build()
    z0 = N + 0.22
    for k in range(6):
        a = 2 * math.pi * k / 6
        x, y = 0.28 * math.cos(a), 0.28 * math.sin(a)
        cyl(B, axis_pt(z0 + 0.05, x, y), axis_pt(MUZZLE_Z, x, y), 0.095, 0.085, PAL["steel"], n=10,
            cap_colour=PAL["bore"])
    cyl(B, axis_pt(z0), axis_pt(MUZZLE_Z - 0.2), 0.1, 0.1, PAL["iron"], n=10)
    for a, b, r in ((z0, z0 + 0.22, 0.47), (N + 2.3, N + 2.42, 0.41), (MUZZLE_Z - 0.36, MUZZLE_Z - 0.2, 0.43)):
        cyl(B, axis_pt(a), axis_pt(b), r, r, PAL["brass"], n=24)
    return B.finish("Barrels")


# ---------------------------------------------------------------- assembly
def hinge_of():
    return S["hinge_of"](BOSS)


def in_head(p):
    return (p[0] * g, Y + (p[1] - Y) * g, p[2] * g)


def build():
    lk.reset_scene()
    body, zs, jaw_shares = build_skin(BOSS)
    hinge = hinge_of()
    joints = {"snout": in_head((0, Y, -HEAD_LEN)), "hinge": hinge, "chin": (0, hinge[1], JAW_TIP * g)}
    for k in range(N + 1):
        joints[f"j{k}"] = (0, Y, float(k))
    # The Jaw: Head's child from the hinge to the chin; turned about the
    # hinge it opens the mouth (the lower jaw is part of Body).
    bones = [("Seg1", "j0", "j1", None), ("Head", "j0", "snout", "Seg1"), ("Jaw", "hinge", "chin", "Head")]
    bones += [(f"Seg{k}", f"j{k - 1}", f"j{k}", f"Seg{k - 1}") for k in range(2, N + 1)]
    rig = lk.armature("Rig", bones, joints)
    reach = {f"Seg{k}": BOSS["radius"][k - 1] * 1.2 for k in range(1, N + 1)}
    reach["Head"] = 1.3 * g
    unweighted = lk.weigh_by_distance(body, rig, reach, skip=("Root", "HumanoidRootNode", "Jaw"))
    assert unweighted == 0, f"{unweighted} unweighted vertices"
    head_group = body.vertex_groups["Head"]
    for v in body.data.vertices:
        if lk.to_roblox(v.co)[2] < -0.1 * g:
            for ge in list(v.groups):
                if body.vertex_groups[ge.group].name != "Head":
                    body.vertex_groups[ge.group].remove([v.index])
            head_group.add([v.index], 1.0, "REPLACE")
    hold_jaw(body, jaw_shares)
    print(f"jaw: {len(jaw_shares)} points on the Jaw bone, {sum(1 for w in jaw_shares.values() if w > 0.99)} fully")
    tz = TONGUE_ROOT[2] * g
    print(f"mouth: at the tongue's root (z {tz}) lip {P(BOSS, tz, J).y:.3f}, floor {floor_at(BOSS, tz, 0).y:.3f}, "
          f"palate {palate_at(BOSS, tz, 0).y:.3f}; root {in_head(TONGUE_ROOT)[1]:.3f}")

    # The hat: built once where it would sit, measured against the skin,
    # then built again raised just enough that the brim clears it.
    trial = build_hat()
    lift, worst = hat_lift(body, trial)
    mesh = trial.data
    bpy.data.objects.remove(trial)
    bpy.data.meshes.remove(mesh)
    hat = build_hat(lift)
    check, _ = hat_lift(body, hat)
    print(f"hat: raised {lift:.3f} (tightest at {tuple(round(c, 2) for c in worst) if worst else None}); "
          f"after: {check:.4f} short")

    rigid = [  # (name, bone, role, object, built at the origin?)
        ("Fangs", "Head", "paint", build_fangs(BOSS), False),
        ("Eyes", "Head", "eye", S["build_eyes"](BOSS), False),
        ("Pupils", "Head", "pupil", S["build_pupils"](BOSS), False),
        ("Hat", "Head", "paint", hat, False),
        ("Gun", f"Seg{N}", "paint", build_gun(), False),
        ("Barrels", f"Seg{N}", "paint", build_barrels(), False),
        ("Tongue1", "Head", "paint", build_tongue_piece("Tongue1", TONGUE["Tongue1"] * g, 0.085 * g, 0.072 * g,
                                                        PAL["tongue"]), True),
        ("Tongue2", "Head", "paint", build_tongue_piece("Tongue2", TONGUE["Tongue2"] * g, 0.072 * g, 0.06 * g,
                                                        PAL["tongue"]), True),
        ("Fork", "Head", "paint", build_fork(), True),
    ]
    tris = lk.triangles(body)
    print(f"boss: body {tris} triangles, {len(body.data.vertices)} vertices, rows {len(zs)}; "
          + ", ".join(f"{r[0]} {lk.triangles(r[3])}" for r in rigid))
    assert tris < 20000, f"body has {tris} triangles (Roblox cap 20000)"
    for r in rigid:
        assert lk.triangles(r[3]) < 20000, r[0]
    return body, rig, rigid, bones


def table_text(rigid, bones):
    rows_ = []
    for name, bone, role, obj, origin in rigid:
        vs = [lk.to_roblox(v.co) for v in obj.data.vertices]
        lo = [min(p[i] for p in vs) for i in range(3)]
        hi = [max(p[i] for p in vs) for i in range(3)]
        extra = ", pivot = true" if origin else ""
        rows_.append(f'\t\t{name} = {{ bone = "{bone}", role = "{role}", at = {vec([(lo[i] + hi[i]) / 2 for i in range(3)])}, '
                     f'size = {vec([hi[i] - lo[i] for i in range(3)])}{extra} }},')
    bone_rows = "\n".join(f'\t\t["{n}"] = {{ from = "{a}", to = "{b}", parent = {(chr(34) + p + chr(34)) if p else "nil"} }},'
                          for n, a, b, p in bones)
    return f'''--!strict
--[[
	SnakeBossMesh: the snake boss's Blender body at scale 1, lying straight
	(Roblox axes, studs; head at -z, spine joint k at z = k, joint 0 = the
	back of the head). GENERATED by tools/monsters/snakeboss.py (export);
	don't edit by hand, change the script and export again.

	MonsterArt.snakeboss holds `Body` (one skinned MeshPart, painted with
	mesh vertex colours: leave it white; its Bone tree is on `RootPart`) and
	rigid MeshParts that ride a bone (`rigid`: bone, colour role, box centre
	and size). Role "paint" pieces carry their own colours (leave them
	white); "eye" glows in the kind's eye colour; "pupil" is black.
	The lower jaw is part of Body, on the Jaw bone (Head's child, from
	`hinge` to the chin): turn it about `hinge` to open the mouth, and the
	skin of the throat stretches after it. Pieces built in place (rest
	pose): Fangs are built open and fold back about `fangRoot`; Hat; Gun (the collar the
	tail ends in) and Barrels point along +z from `gunAxis` (the Barrels
	spin about that line; bullets leave from `muzzle`). Pieces with
	`pivot = true` were built at the origin pointing -z with their pivot at
	the origin: the tongue's chain leaves the floor of the mouth at
	`tongueRoot`, a point on the jaw (turn it about `hinge` with the jaw),
	Tongue1, then Tongue2, then the Fork twice, spread apart; `tongue` =
	each piece's length. `mouthTip`: the front of the mouth between the
	lips (venom leaves here).
	`radius`: each body segment's radius (keeps the belly on the ground).
]]

local SnakeBossMesh = {{
	bones = {{
{bone_rows}
	}},
	painted = true,
	headLength = {num(HEAD_LEN * g)},
	hinge = {vec(hinge_of())},
	fangRoot = {vec(in_head(FANG_ROOT))},
	mouthTip = {vec(in_head(MOUTH_TIP))},
	tongueRoot = {vec(in_head(TONGUE_ROOT))},
	tongue ={{ Tongue1 = {num(TONGUE["Tongue1"] * g)}, Tongue2 = {num(TONGUE["Tongue2"] * g)}, Fork = {num(TONGUE["Fork"] * g)} }},
	gunAxis = {vec(GUN_AXIS)},
	muzzle = {vec((GUN_AXIS[0], GUN_AXIS[1], MUZZLE_Z + 0.05))},
	radius = {{ {", ".join(num(x) for x in BOSS["radius"])} }},
	rigid = {{
{chr(10).join(rows_)}
	}},
}}

return SnakeBossMesh
'''


# ---------------------------------------------------------------- previews
CM = Matrix(((-1, 0, 0, 0), (0, 0, 1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))


def rb(m):
    """A Roblox-axes transform as a Blender one."""
    return CM @ m @ CM.inverted()


def set_colours(obj, rgb):
    attr = obj.data.color_attributes.get("Col")
    c = rgbf(rgb)
    for d in attr.data:
        d.color = c


def figure():
    """A player-sized stand-in (about 5.2 studs tall in game) for scale."""
    B = Build()
    h = 5.2 / GAME_SCALE
    cyl(B, Vector((0, 0, 0)), Vector((0, h * 0.78, 0)), 0.32 * h / 2.9, 0.36 * h / 2.9, (90, 110, 150), n=12)
    lk.ball(B.bm, (0, h * 0.88, 0), 0.3 * h / 2.9, segs=12)
    return B.finish("Figure", default=(90, 110, 150))


def export_viewer(path, objects):
    """The pose on screen as one static glb, for a web 3D view (the preview
    page): each piece baked as posed (armature applied), its colours as they
    are now (render() has made them linear, which glTF expects), one matte
    material (glTF's default material is fully metallic: it read as chrome)."""
    dg = bpy.context.evaluated_depsgraph_get()
    mat = bpy.data.materials.new("Matte")
    try:
        mat.use_nodes = True
    except Exception:
        pass
    bsdf = mat.node_tree.nodes.get("Principled BSDF") if mat.node_tree else None
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (1, 1, 1, 1)
        bsdf.inputs["Metallic"].default_value = 0.0
        bsdf.inputs["Roughness"].default_value = 0.6
    copies = []
    for ob in objects:
        me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
        attr = me.color_attributes.get("Col")
        if attr:
            me.color_attributes.active_color = attr
        me.materials.clear()
        me.materials.append(mat)
        cp = bpy.data.objects.new(ob.name + "_pose", me)
        cp.matrix_world = ob.matrix_world.copy()
        bpy.context.scene.collection.objects.link(cp)
        copies.append(cp)
    for o in bpy.context.scene.objects:
        o.select_set(False)
    for o in copies:
        o.select_set(True)
    kw = dict(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=False)
    try:
        bpy.ops.export_scene.gltf(export_vertex_color="ACTIVE", **kw)
    except TypeError:
        bpy.ops.export_scene.gltf(**kw)
    for o in copies:
        bpy.data.objects.remove(o)
    print(f"viewer: {len(objects)} pieces to {path}")


# ---------------------------------------------------------------- laying the spine (Client SnakeBossRenderer.Look does the same)
# No sharp bends anywhere (user, 2026-12-02: "round out whereever the snake
# body curves in sharp angles. for example, the neck area going from up to
# the ground is really sharp. a real snake would DIE if they did that. same
# with hte tail and gun popinting parts"): the neck and the raised tail
# leave the ground along the body's own line, tipped up a little, the coil
# starts on its inner ring instead of at a corner in the middle, and relax
# rounds whatever still bends more than MAX_BEND at a joint.
UP = Vector((0, 1, 0))
COIL_R0 = 2.0         # the coil's inner ring: the spiral starts this far from the root, where the neck leaves the ground (Look COIL_R0)
COIL_TURN = math.radians(148)   # the spiral turned about the vertical (Look COIL_TURN): the neck leaves the inner ring
#                                 heading back and to the right and rises in one curve over to the head, the firing tail
#                                 leaves the coil behind the root and the resting tail behind it on the right
NECK_REARED = 8.0     # studs of body in the neck when it rears out of the coil (Look poses' `neck`)
NECK_LOW = 3.0        # ... while it slithers
NECK_RISE = 0.36      # the neck leaves the ground along the body's line tipped up this much a stud (20 degrees; Look NECK_RISE)
REST_TAIL = 5.0       # studs of tail that curl up out of the coil to hold the gun upright
REST_GUN = (2.6, 3.4)     # the gun's back that far on along the coil and that high above where the tail leaves it
REST_RISE = 0.25      # the resting tail leaves the coil tipped up this much a stud (Look TAILS.rest.outRise)
FIRE_RISE = 0.47      # the firing tail, 25 degrees (Look TAILS.aim.outRise): it rises behind the root and arcs over
GUN_HOLD = (5.0, 7.0, 6.0)    # the gun's back while it fires (Shared SnakeBoss.GUN_HOLD / SCALE); was (3.4, 7.0, 2.8), where the barrels ran into the neck aimed at a player's shins
GUN_AIM = (-0.14, -0.22, -1)  # its aim in the preview: ahead and down
MAX_BEND = math.radians(30)   # most a joint bends between its two bones (Look MAX_BEND)
RELAX_PASSES = 24     # Look RELAX_PASSES
LIFT_RAMP = 3.0       # studs of body on the ground either side of where it leaves it that may lift (Look LIFT_RAMP)


def bez(p0, p1, p2, p3, t):
    u = 1 - t
    return p0 * (u * u * u) + p1 * (3 * u * u * t) + p2 * (3 * u * t * t) + p3 * (t * t * t)


def lay_curve(a, a_dir, b, b_dir, length, a_scale=1.0, steps=48):
    """A cubic from a, setting off along a_dir, to b, arriving along b_dir,
    `length` long when it can be: its handles grow until it is (a target
    out of reach leaves it straighter, and longer). (points, running lengths)."""
    a, b = Vector(a), Vector(b)
    a_dir, b_dir = Vector(a_dir).normalized(), Vector(b_dir).normalized()
    reach = max((b - a).length, 1e-3)

    def sample(h, n):
        p1, p2 = a + a_dir * (h * a_scale), b - b_dir * h
        pts = [bez(a, p1, p2, b, i / n) for i in range(n + 1)]
        cum = [0.0]
        for p, q in zip(pts, pts[1:]):
            cum.append(cum[-1] + (q - p).length)
        return pts, cum

    low, high = reach * 0.3, max(length, reach) * 1.5
    if sample(low, 16)[1][-1] < length:
        for _ in range(14):
            mid = (low + high) / 2
            if sample(mid, 16)[1][-1] < length:
                low = mid
            else:
                high = mid
    return sample(low, steps)


def curve_at(curve, f):
    """The point a share f (0..1) of the way along a laid curve."""
    pts, cum = curve
    target = cum[-1] * min(max(f, 0.0), 1.0)
    for i in range(1, len(cum)):
        if cum[i] >= target:
            seg = cum[i] - cum[i - 1]
            return pts[i - 1].lerp(pts[i], (target - cum[i - 1]) / seg if seg > 1e-9 else 0.0)
    return pts[-1].copy()


def path_at(path, d):
    """The point d studs along a polyline (on past its end along its last step)."""
    for i in range(1, len(path)):
        step = (path[i] - path[i - 1]).length
        if d <= step:
            return path[i - 1].lerp(path[i], d / step if step > 1e-9 else 0.0)
        d -= step
    return path[-1] + (path[-1] - path[-2]).normalized() * d


def coil_ground():
    """The coil from its inner end, where the neck leaves the ground, out: a
    flat spiral round the root, a point every CHORD along it (Client Look
    coilPoints, the same numbers), turned COIL_TURN about the vertical. It
    starts on its inner ring, so the body runs on round that ring into the
    neck (it used to start at the root in the middle of the coil and met the
    spiral at a right angle)."""
    pitch = 2.6 * max(BOSS["radius"]) + 0.12
    turn = Matrix.Rotation(COIL_TURN, 3, "Y")
    pts = [Vector((0.0, 0.0, COIL_R0))]
    theta, walked, target = 0.0, 0.0, CHORD
    while len(pts) < N + 6:
        r = COIL_R0 + pitch * theta / (2 * math.pi)
        dtheta = 0.02
        walked += math.sqrt(r * r + (pitch / (2 * math.pi)) ** 2) * dtheta
        theta += dtheta
        if walked >= target:
            r = COIL_R0 + pitch * theta / (2 * math.pi)
            pts.append(Vector((r * math.sin(theta), 0.0, r * math.cos(theta))))
            target += CHORD
    return [turn @ p for p in pts]


def trail_ground():
    """Slithering: an S lying behind the root."""
    pts, z = [], 0.0
    while z <= N + 6:
        pts.append(Vector((1.1 * math.sin(z / 9.0 * 2 * math.pi), 0, z)))
        z += 0.25
    return pts


def relax(joints, free, floor, head_dir):
    """Round every bend sharper than MAX_BEND: passes over the spine (position
    based, as cloth and rope solvers do) push a joint toward the line of its
    two neighbours while it bends more than MAX_BEND (the head's line counts
    as a bone ahead of joint 0, so the head runs on from the neck), put each
    bone back to its length and keep every joint above `floor` (its lift).
    `free` (0 pinned .. 1 free) says how far each joint may move: the back
    of the head, the gun's two joints and the body lying on the ground are
    pinned, the neck and the raised tail free, and a little ground either
    side of where the body leaves it eases between, so it can lift into the
    curve. (Client Look relax.)"""
    c = CHORD
    h_most = 2 / 3 * c * math.sin(MAX_BEND / 2)   # a joint's distance from its triangle's middle at MAX_BEND
    pts = [joints[0] + head_dir * c] + [joints[k].copy() for k in range(N + 1)]
    raw = [p.copy() for p in pts]
    w = [0.0] + list(free)
    low = [0.0] + list(floor)
    m = len(pts)
    for it in range(RELAX_PASSES):
        for i in (range(1, m - 1) if it % 2 == 0 else range(m - 2, 0, -1)):
            wa, wb, wd = w[i - 1], w[i], w[i + 1]
            total = wa + 2 * wb + wd
            if total < 1e-9:
                continue
            off = pts[i] - (pts[i - 1] + pts[i] + pts[i + 1]) / 3
            h = off.length
            if h > h_most:
                corr = off * (1 - h_most / h)
                pts[i - 1] = pts[i - 1] + corr * (2 * wa / total)
                pts[i + 1] = pts[i + 1] + corr * (2 * wd / total)
                pts[i] = pts[i] - corr * (4 * wb / total)
        for i in (range(1, m) if it % 2 == 0 else range(m - 1, 0, -1)):
            wa, wb = w[i - 1], w[i]
            if wa + wb < 1e-9:
                continue
            v = pts[i] - pts[i - 1]
            length = v.length
            if length < 1e-9:
                continue
            corr = v * ((length - c) / length / (wa + wb))
            pts[i - 1] = pts[i - 1] + corr * wa
            pts[i] = pts[i] - corr * wb
        for i in range(m):
            if w[i] < 1:
                pts[i] = raw[i] + (pts[i] - raw[i]) * w[i]
            if w[i] > 0 and pts[i].y < low[i]:
                pts[i] = Vector((pts[i].x, low[i], pts[i].z))
    return {k: pts[k + 1] for k in range(N + 1)}


def worst_bend(joints, head_dir):
    """The sharpest bend between neighbouring bones, the head's line counted
    as a bone ahead of joint 0: (degrees, joint)."""
    prev, worst = Vector(head_dir).normalized(), (0.0, 0)
    for k in range(1, N + 1):
        d = (joints[k - 1] - joints[k]).normalized()
        worst = max(worst, (math.degrees(prev.angle(d, 0.0)), k - 1))
        prev = d
    return round(worst[0], 1), worst[1]


def lay_spine(head, neck, ground, tail=None):
    """Joints 0..N (scale 1, base frame), and the last joint of the neck and
    the last joint on the ground. head = (at, dir): joint 0 (the back of the
    head) and where the head looks. Behind the neck the body lies along
    `ground` (from where the neck leaves it back), each joint lifted so its
    belly is on the ground. The neck is a curve `neck` studs long from there
    up to joint 0: it sets off along the body's own line tipped up by
    NECK_RISE, so it lifts off the ground in a curve instead of a corner, and
    arrives along the head's line, so the head runs on from it. tail =
    (length, rise, hold, aim, bend): the last `length` studs rise from where
    they leave the ground as a curve setting off on along the ground tipped
    up by `rise` (a stud), to the gun's back `hold`, its last bone along
    `aim`; `bend` is the start handle's share against the end's (lower: the
    curve turns sooner and rounder near the gun). hold = ("up", ahead, rise)
    stands the gun straight up, `rise` above where the tail left the ground
    and `ahead` on along it. Last, relax rounds any joint still bending more
    than MAX_BEND."""
    radius = BOSS["radius"]

    def lift(p, k):
        return p + UP * (radius[min(max(k, 1), N) - 1] * BELLY)

    def flat(v):
        return Vector((v.x, 0, v.z)).normalized()

    at, look = Vector(head[0]), Vector(head[1]).normalized()
    total = N * CHORD
    p0 = lift(path_at(ground, 0.0), int(round(neck / CHORD)))
    back = flat(path_at(ground, 0.0) - path_at(ground, 0.5))   # the body's line where the neck leaves the ground, headward
    curve = lay_curve(p0, back + UP * NECK_RISE, at, look, neck)
    joints, free = {}, [0.0] * (N + 1)
    for k in range(N + 1):
        s = k * CHORD
        joints[k] = curve_at(curve, 1 - s / neck) if s <= neck else lift(path_at(ground, s - neck), k)
        if k > 0:
            free[k] = 1.0 if s <= neck else 1 - smooth((s - neck) / LIFT_RAMP)
    k_root, k_base = int(neck / CHORD), N
    if tail:
        length, rise, hold, aim, bend = tail
        start = total - length
        d0 = start - neck
        base = lift(path_at(ground, d0), N - int(round(length)))
        along = flat(path_at(ground, d0 + 0.5) - path_at(ground, d0))
        if hold[0] == "up":
            hold, aim = base + along * hold[1] + UP * hold[2], UP
        hold, aim = Vector(hold), Vector(aim).normalized()
        tail_curve = lay_curve(base, along + UP * rise, hold - aim * CHORD, aim, length - CHORD, a_scale=bend)
        for k in range(N + 1):
            s = k * CHORD
            if s > start:
                joints[k] = hold.copy() if k == N else curve_at(tail_curve, (s - start) / (length - CHORD))
                free[k] = 0.0 if k >= N - 1 else 1.0
            else:
                free[k] = max(free[k], 1 - smooth((start - s) / LIFT_RAMP))
        k_base = int(start / CHORD)
    floor = [radius[min(max(k, 1), N) - 1] * BELLY for k in range(N + 1)]
    return relax(joints, free, floor, look), k_root, k_base


ROLL_STEP = math.radians(30)   # most a bone's roll differs from the bone before's (Client Look ROLL_STEP)


def seg_axes(joints, k_root, k_base):
    """Each body bone's x axis (Roblox axes; Seg k runs from joint k-1 to
    joint k), chosen so the body never rolls over suddenly. Bones on the
    ground keep their back up. Off the ground a bone takes its neighbour's
    x turned the least way onto its own line: down the neck from the head
    (upright there), up the tail from where it leaves the ground. Where a
    raised bone lies flat and back-up is the same way round as that, it
    eases into back-up. (Back-up alone flips a bone over as it passes
    straight down: the lower half of the neck's S would twist.) No bone's
    roll differs from the one before's by more than ROLL_STEP, so a twist
    runs out over a few bones instead of pinching at one joint (as Client
    Look bodyAxes)."""
    ys = {k: (joints[k] - joints[k - 1]).normalized() for k in range(1, N + 1)}

    def flat(y):
        x = y.cross(UP)
        return x.normalized() if x.length > 1e-4 else None

    def roll_toward(x, y, toward, most):
        angle = math.atan2(x.cross(toward).dot(y), x.dot(toward))
        turn = min(max(angle, -most), most)
        return (x * math.cos(turn) + y.cross(x) * math.sin(turn)).normalized()

    def carry(x, y):
        x = x - y * x.dot(y)
        return x.normalized() if x.length > 1e-6 else (flat(y) or Vector((1, 0, 0)))

    def carry_side(x, y):
        x = carry(x, y)
        f = flat(y)
        if f is not None:
            w = min(max((0.97 - abs(y.dot(UP))) / 0.4, 0.0), 1.0) * smooth(f.dot(x) / 0.5)
            if w > 0:
                x = roll_toward(x, y, f, w * ROLL_STEP)
        return x

    xs = {1: flat(ys[1]) or Vector((1, 0, 0))}
    neck_end = min(k_root + 1, k_base)   # the bone across the neck's root counts as neck (Client Look bodyAxes)
    for k in range(2, neck_end + 1):
        xs[k] = carry_side(xs[k - 1], ys[k])
    for k in range(max(neck_end + 1, 2), k_base + 1):
        f = flat(ys[k])
        carried = carry(xs[k - 1], ys[k])
        xs[k] = roll_toward(carried, ys[k], f, ROLL_STEP) if f is not None else carried
    for k in range(k_base + 1, N + 1):
        xs[k] = carry_side(xs[k - 1], ys[k])
    return xs


def render(body, rig, rigid):
    scene = bpy.context.scene
    scene.display.shading.color_type = "VERTEX"
    parts = {r[0]: r[3] for r in rigid}
    set_colours(parts["Eyes"], (255, 176, 40))
    set_colours(parts["Pupils"], (14, 10, 10))
    for name, bone, role, obj, origin in rigid:
        if origin:
            continue
        saved = obj.matrix_world.copy()
        obj.parent = rig
        obj.parent_type = "BONE"
        obj.parent_bone = bone
        bpy.context.view_layer.update()
        obj.matrix_world = saved
    fork2 = parts["Fork"].copy()
    fork2.data = parts["Fork"].data
    scene.collection.objects.link(fork2)
    G = Build()
    quad = [G.v(Vector(p)) for p in ((-90, 0, -90), (90, 0, -90), (90, 0, 90), (-90, 0, 90))]
    G.poly(quad, (214, 184, 138), Vector((0, 1, 0)))
    ground = G.finish("Ground")
    ground.location.z -= 0.01
    fig = figure()
    fig.hide_render = True
    for ob in scene.objects:                   # show the stored (sRGB) colours as Roblox will
        attr = ob.data.color_attributes.get("Col") if ob.type == "MESH" else None
        if attr:
            arr = np.zeros(len(attr.data) * 4, dtype=np.float32)
            attr.data.foreach_get("color", arr)
            rgb = arr.reshape(-1, 4)
            c = rgb[:, :3]
            rgb[:, :3] = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
            attr.data.foreach_set("color", arr)

    def pose(laid, head_dir):
        joints, k_root, k_base = laid
        xs = seg_axes(joints, k_root, k_base)
        pb = rig.pose.bones
        for name in ["Seg1", "Head"] + [f"Seg{k}" for k in range(2, N + 1)]:
            if name == "Head":
                a, d = joints[0], Vector(head_dir).normalized()
                x = d.cross(UP).normalized()
            else:
                k = int(name[3:])
                a, d = joints[k - 1], (joints[k] - joints[k - 1]).normalized()
                x = xs[k]
            y_axis = lk.to_blender(d).normalized()
            x_axis = lk.to_blender(x).normalized()
            z_axis = x_axis.cross(y_axis)
            m = Matrix((x_axis, y_axis, z_axis)).transposed().to_4x4()
            m.translation = lk.to_blender(a)
            pb[name].matrix = m
            bpy.context.view_layer.update()
        return joints

    rotate_x = S["rotate_x"]
    hinge, fang_root = Vector(hinge_of()), in_head(FANG_ROOT)
    fold = 1.3
    state = {"jaw": 0.0, "fangs": 0.0}

    def mouth(jaw, fangs):
        """Open the jaw to `jaw` radians (the Jaw bone turns about the hinge
        and the skin of the throat stretches after it) and fold the fangs
        back by a share `fangs` of the way (their mesh turns)."""
        D = rig.pose.bones["Head"].matrix @ rig.data.bones["Head"].matrix_local.inverted()
        turn = Matrix.Translation(hinge) @ Matrix.Rotation(-jaw, 4, "X") @ Matrix.Translation(-hinge)
        rig.pose.bones["Jaw"].matrix = D @ rb(turn) @ rig.data.bones["Jaw"].matrix_local
        bpy.context.view_layer.update()
        rotate_x(parts["Fangs"], fang_root, fold * (fangs - state["fangs"]))
        state["jaw"], state["fangs"] = jaw, fangs

    def tongue(out, wiggle=0.0, flick=0.0):
        """Lay the tongue's chain from the floor of the mouth (0 = in, 1 =
        fully out). It rides the jaw: turned about the hinge with it."""
        D = rig.pose.bones["Head"].matrix @ rig.data.bones["Head"].matrix_local.inverted()
        show = out > 0.05
        for nm in ("Tongue1", "Tongue2", "Fork"):
            parts[nm].hide_render = not show
        fork2.hide_render = not show
        if not show:
            return
        jaw = Matrix.Translation(hinge) @ Matrix.Rotation(-state["jaw"], 4, "X") @ Matrix.Translation(-hinge)
        F0 = (jaw @ Matrix.Translation(Vector(in_head(TONGUE_ROOT))) @ Matrix.Rotation(0.1 + flick, 4, "X")
              @ Matrix.Rotation(0.25 * wiggle, 4, "Y") @ Matrix.Scale(out, 4))
        F1 = (F0 @ Matrix.Translation(Vector((0, 0, -TONGUE["Tongue1"] * g))) @ Matrix.Rotation(-0.5 * wiggle, 4, "Y")
              @ Matrix.Rotation(-0.12 - flick, 4, "X"))
        F2 = F1 @ Matrix.Translation(Vector((0, 0, -TONGUE["Tongue2"] * g))) @ Matrix.Rotation(0.4 * wiggle, 4, "Y")
        parts["Tongue1"].matrix_world = D @ rb(F0)
        parts["Tongue2"].matrix_world = D @ rb(F1)
        parts["Fork"].matrix_world = D @ rb(F2 @ Matrix.Rotation(0.5, 4, "Y") @ Matrix.Rotation(0.1, 4, "X"))
        fork2.matrix_world = D @ rb(F2 @ Matrix.Rotation(-0.5, 4, "Y") @ Matrix.Rotation(-0.05, 4, "X"))

    def shot(name, loc, look, lens=40):
        scene.camera = lk.camera(f"Cam_{name}", tuple(loc), tuple(look), lens)
        scene.render.filepath = os.path.join(OUT, f"boss_{name}.png")
        bpy.ops.render.render(write_still=True)

    def heads_up(at, d):
        at, dd = Vector(at), Vector(d).normalized()
        return at + dd * (1.5 * g), Vector((0, 1, 0)).cross(dd).normalized(), dd

    def belly_shot(name, laid, z, dist, sidestep):
        """A close look at the body at z (studs behind the back of the head)
        from its belly side, the ground hidden: shows a belt closing round
        under the body."""
        joints, k_root, k_base = laid
        xs = seg_axes(joints, k_root, k_base)
        k = min(max(int(z) + 1, 1), N)
        at = joints[k - 1].lerp(joints[k], z - (k - 1))
        belly = (joints[k] - joints[k - 1]).normalized().cross(xs[k]).normalized()
        ground.hide_render = True
        shot(name, at + belly * dist + xs[k] * sidestep, at, 40)
        ground.hide_render = False

    pieces = [body] + list(parts.values()) + [fork2, fig]
    coil = coil_ground()

    # 0. The belts from below, the body straight as built (its bind pose),
    #    the ground hidden: each closes round under the belly.
    ground.hide_render = True
    for name, z, back in (("belts_under", BELTS[0][0], 1.0), ("belts_under_tail", (BELTS[1][0] + BELTS[2][0]) / 2, 1.5)):
        at = under(BOSS, z, 0.0)
        shot(name, at + Vector((2.4, -3.4, -1.6)) * back, at + Vector((0, 0.3, 0)), 40)
    ground.hide_render = False

    def boxes(name, laid):
        """Measures for Shared SnakeBoss.HITBOXES: boxes round the body on the
        ground and round the neck (size, middle; game studs, root space: the
        root stands ROOT_Y 1.8 above the ground)."""
        joints, k_root, k_base = laid

        def box(ks):
            lo, hi = [1e9] * 3, [-1e9] * 3
            for k in ks:
                r = BOSS["radius"][max(k, 1) - 1]
                for a in range(3):
                    lo[a] = min(lo[a], joints[k][a] - r)
                    hi[a] = max(hi[a], joints[k][a] + r)
            size = tuple(round((hi[a] - lo[a]) * GAME_SCALE, 1) for a in range(3))
            mid = tuple(round((hi[a] + lo[a]) / 2 * GAME_SCALE - (1.8 if a == 1 else 0), 2) for a in range(3))
            return size, mid

        print(f"{name} boxes (size, middle): on the ground {box(range(k_root + 1, k_base + 1))}, "
              f"neck {box(range(0, k_root + 2))}, raised tail {box(range(k_base, N + 1))}")
    fig.location = lk.to_blender((-6.5, 0, -9.0))

    # 1. At rest in its coil: reared up in a tall S, the gun standing straight
    #    up out of the coil like a rattlesnake's raised rattle, mouth shut,
    #    the tongue flicking out from under the snout.
    rest = ((0, 5.0, -2.6), (0, -0.28, -1))
    mouth(0.0, 1.0)
    laid = lay_spine(rest, NECK_REARED, coil, (REST_TAIL, REST_RISE, ("up",) + REST_GUN, None, 1.0))
    joints = pose(laid, rest[1])
    tongue(1.0, 0.7, 0.08)
    print("rest: gun back at", tuple(round(c, 2) for c in joints[N]), "head at", rest[0],
          "worst bend", worst_bend(joints, rest[1]))
    boxes("rest", laid)
    shot("hero", (15, 9, -19), (0.5, 4.2, 0), 30)
    shot("hero_side", (25, 5.5, -1), (0, 4.4, -0.5), 32)
    shot("hero_back", (-16, 13, 21), (0.5, 4.2, 0), 30)
    fig.hide_render = False
    shot("scale", (17, 10, -27), (-1.5, 3.8, -2), 28)
    fig.hide_render = True
    if DO_VIEWER:
        export_viewer(os.path.join(OUT, "SnakeBossRest.glb"), pieces)
    mid, side, dd = heads_up(*rest)
    shot("rest_head", mid - side * 6.8 + dd * 1.0 + Vector((0, 0.6, 0)), mid, 40)

    # 2. Firing: the tail swings the gun over its back and aims past the
    #    head, the tail in a long curve; jaws open, tongue out off the floor
    #    of the mouth.
    fire = ((0, 4.6, -3.0), (0, -0.32, -1))
    mouth(math.radians(18), 0.45)
    laid = lay_spine(fire, NECK_REARED, coil, (RAISE, FIRE_RISE, GUN_HOLD, GUN_AIM, 0.6))
    joints = pose(laid, fire[1])
    tongue(1.0, 0.6, 0.0)
    print("fire: gun back at", tuple(round(c, 2) for c in joints[N]), "worst bend", worst_bend(joints, fire[1]))
    boxes("fire", laid)
    shot("fire", (15, 9.5, -19), (0.5, 4.4, 0), 30)
    shot("fire_side", (25, 6, 1.5), (0, 4.6, 0.5), 32)
    shot("fire_back", (-16, 13, 21), (0.5, 4.4, 0), 30)
    belly_shot("belt_tail", laid, (BELTS[1][0] + BELTS[2][0]) / 2, 9.0, 2.5)
    gun_cam = Vector(GUN_HOLD) + Vector((4.4, 1.6, -3.8))
    shot("gun", gun_cam, Vector(GUN_HOLD) + Vector((-0.4, -0.6, -2.0)), 38)
    if DO_VIEWER:
        export_viewer(os.path.join(OUT, "SnakeBossFire.glb"), pieces)
    mid, side, dd = heads_up(*fire)
    shot("head_34", mid - side * 3.8 + dd * 4.8 + Vector((0, 1.4, 0)), mid - Vector((0, 0.2, 0)), 40)
    shot("head_side", mid - side * 6.6 + Vector((0, 0.4, 0)), mid, 40)
    shot("head_left", mid + side * 6.6 + Vector((0, 0.4, 0)), mid, 40)
    shot("head_front", mid + dd * 6.6 + Vector((0, 0.8, 0)), mid, 40)
    shot("hat", mid - side * 2.8 + dd * 2.0 + Vector((0, 4.4, 0)), mid + Vector((0, 0.6, 0.4)), 40)
    # Wide open, as for the venom spit's snap (the game's widest, 1.3
    # radians), and the hold after it (0.8): the jaw turns on its bone and
    # the throat's skin stretches after it.
    mouth(1.3, 0.0)
    tongue(0.0)
    shot("gape_side", mid - side * 6.6 + Vector((0, 0.4, 0)), mid, 40)
    shot("gape_34", mid - side * 3.8 + dd * 4.8 + Vector((0, 1.4, 0)), mid - Vector((0, 0.2, 0)), 40)
    shot("gape_under", mid - side * 4.2 + dd * 3.0 + Vector((0, -2.6, 0)), mid - Vector((0, 0.8, 0)), 40)
    mouth(0.8, 0.0)
    tongue(0.9, 0.5, 0.0)
    shot("open_34", mid - side * 3.8 + dd * 4.8 + Vector((0, 1.4, 0)), mid - Vector((0, 0.2, 0)), 40)

    # 3. Slithering, mouth shut, tongue in.
    mouth(0.0, 1.0)
    calm = ((0, 1.25, -2.7), (0, -0.12, -1))
    joints = pose(lay_spine(calm, NECK_LOW, trail_ground()), calm[1])
    print("slither: worst bend", worst_bend(joints, calm[1]))
    tongue(0.0)
    shot("slither", (27, 18, -11), (0, 0.8, 15), 30)
    shot("slither_top", (39, 65, 31), (0, 0, 31), 26)
    print("rendered")


body, rig, rigid, bones = build()
if DO_EXPORT:
    S["export"](os.path.join(OUT, "SnakeBoss.glb"), [body, rig] + [r[3] for r in rigid])
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(table_text(rigid, bones))
    print(f"wrote {TABLE}")
if DO_RENDER:
    render(body, rig, rigid)
