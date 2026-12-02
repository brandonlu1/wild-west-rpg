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

Contract with the game (Client SnakeBossRenderer): the body lies straight,
head at -z, spine joint k at (0, 1, k), joint 0 = the back of the head, like
the snakes. Bones Seg1 (root), Head, Seg2..Seg40. One skinned `Body` painted
with mesh vertex colours (the game leaves it white); rigid pieces ride a
bone. Pieces built in place: Jaw (swings on `hinge`), Fangs (built open, fold
back about `fangRoot`), Eyes (glow), Pupils, Hat (Head), Gun and Barrels
(Seg40; the gun points along +z from `gunAxis`, the barrels spin about that
line, bullets leave from `muzzle`). Pieces built at the origin pointing -z,
their pivot at the origin: Tongue1, Tongue2, Fork (`tongue` lengths).

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/snakeboss.py -- <out folder> [render] [export]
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
# "make the snake longer too please to allow for a more fluid movement").
# snake.py's functions read N when they run, so this lengthens them too.
S["N"] = 40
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


def boss_profile():
    """Each segment's radius: thickening fast behind the head, so the reared
    S is a heavy neck (the rattlesnakes' peak at 35% left it a thin stalk),
    the thickest a quarter of the way back, then a long taper to the gun."""
    out = []
    for k in range(1, N + 1):
        u = (k - 0.5) / N
        if u < 0.25:
            r = BOSS["neck"] + (BOSS["peak"] - BOSS["neck"]) * math.sin(u / 0.25 * math.pi / 2) ** 1.2
        else:
            r = BOSS["peak"] + (BOSS["tip"] - BOSS["peak"]) * ((u - 0.25) / 0.75) ** 1.5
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

# The cartridge belts: slanting leather bands round the body, each with a
# row of brass cartridges standing across it. The first is the bandolier
# behind the neck; the other two wrap the tail below the gun, feeding it.
# (z of the band's middle on the top line, slant in z per scale column, half width)
BELTS = [(4.4, 0.06, 0.5), (N - 8.6, -0.07, 0.42), (N - 5.4, 0.07, 0.4)]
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


# ---------------------------------------------------------------- the skin
def rows(spec):
    """z of every row of cells, as long as the cells are wide; an even count
    (an odd last index) so the belly's last strip ends on the last row."""
    z = (-HEAD_LEN + 0.12) * g
    zs = [z]
    while z < N + 0.3:
        half = 0.0
        prev = P(spec, z, 0)
        for u in range(1, J + 1):
            cur = P(spec, z, u)
            half += (cur - prev).length
            prev = cur
        z += min(max(1.2 * half / J, 0.085), 0.13 if z < 1.5 * g else 0.22)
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
            return shade(PAL["leather_dark"] if off > w - 0.12 else PAL["leather"], vary)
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

    # The underside: the roof of the mouth, the throat, then the belly. Its
    # strips run between odd rows, whose edge points are the skin's own.
    down = Vector((0, -1, 0))
    across = [-0.6, -0.2, 0.2, 0.6]
    belly_rows = {}
    for i in range(1, R, 2):
        belly_rows[i] = [vert(i, 0)] + [B.v(Q(spec, zs[i], v)) for v in across] + [vert(i, 2 * J)]
    odd = sorted(belly_rows)
    for i0, i1 in zip(odd, odd[1:]):
        zm = (zs[i0] + zs[i1]) / 2
        th = throat(spec, zm)
        if th < 0.08:
            col = PAL["palate"]
        elif th < 0.55:
            col = PAL["throat"]
        elif zm > TAIL_RINGS:
            col = PAL["tail_dark"] if int((N + 0.3 - zm) / 0.5) % 2 == 0 else PAL["tail_mid"]
        elif belt_at(zm, 0):
            col = PAL["leather"]
        else:
            col = shade(PAL["belly"], 0.96 + 0.08 * noise(i0, 99))
        a_row, b_row = belly_rows[i0], belly_rows[i1]
        for k in range(len(a_row) - 1):
            B.poly((a_row[k], a_row[k + 1], b_row[k + 1], b_row[k]), col, down)

    # The snout's front: a blunt dome.
    loop = [vert(0, jj) for jj in range(1, cols, 2)] + list(reversed(belly_rows[1]))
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
    loop = [vert(L, jj) for jj in range(0, cols, 2)] + list(reversed(belly_rows[L][1:-1]))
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

    # The belts' cartridges: brass cases with lead noses, packed side by side
    # round the top and flanks, standing across the band (along the body).
    for bz, slant, _ in BELTS:
        for j in range(-11, 12, 2):
            z = bz + slant * j
            p, n = P(spec, z, j), P_normal(spec, z, j)
            lean = Vector((0, 0, 1)) - n * n.z
            lean = lean.normalized() if lean.length > 1e-4 else Vector((0, 0, 1))
            base = p + n * 0.06 - lean * 0.3
            tip = base + lean * 0.46
            cyl(B, base, tip, 0.088, 0.088, PAL["brass"], n=8)
            island(B, lambda bm, t=tip, d=lean: lk.horn(bm, t + d * 0.025, d, 0.18, 0.085, samples=3, n=8),
                   PAL["lead"])

    body = B.finish("Body")
    return body, zs


# ---------------------------------------------------------------- the lower jaw (smooth)
def build_jaw(spec):
    jaw_point, jaw_floor, jaw_fields = S["jaw_point"], S["jaw_floor"], S["jaw_fields"]
    JW, JAW_F, JAW_R = S["JW"], S["JAW_F"], S["JAW_R"]

    def H(p):
        return Vector((p.x * g, Y + (p.y - Y) * g, p.z * g))

    zs = []
    z = JAW_F + 0.08
    while z < JAW_R - 0.04:
        zs.append(z)
        z += 0.15
    zs.append(JAW_R - 0.04)
    B = Build()
    grid = [[B.v(H(jaw_point(zz, w))) for w in range(-JW, JW + 1)] for zz in zs]
    floor = [[B.v(H(jaw_floor(zz, v))) for v in (-1.0, -0.5, 0.0, 0.5, 1.0)] for zz in zs]
    for i in range(len(zs) - 1):
        xj, yj, d = jaw_fields(zs[i])
        mid = H(Vector((0, yj - d * 0.35, zs[i])))
        for w in range(2 * JW):
            a = abs(w + 0.5 - JW)
            if zs[i] > ZC + 0.05:
                col = PAL["belly"]
            elif a >= JW - 1:
                col = PAL["lip"]
            elif a >= JW - 3.5:
                col = PAL["cheek"]
            else:
                col = PAL["chin"]
            q = (grid[i][w], grid[i][w + 1], grid[i + 1][w + 1], grid[i + 1][w])
            out = Vector(lk.to_roblox(grid[i][w].co)) - mid
            B.poly(q, shade(col, 0.96 + 0.08 * noise(i + 40, w)), out)
        for k in range(4):                     # the floor of the mouth
            col = PAL["floor"] if zs[i] < ZC - 0.02 else PAL["throat"]
            B.poly((floor[i][k], floor[i][k + 1], floor[i + 1][k + 1], floor[i + 1][k]), col, Vector((0, 1, 0)))
        for w, k in ((0, 0), (2 * JW, 4)):     # the inner lip, from the lip to the floor
            B.poly((grid[i][w], grid[i + 1][w], floor[i + 1][k], floor[i][k]), PAL["lip"], Vector((0, 1, 0)))
    for end, push in ((0, -0.09), (-1, 0.03)):   # the chin's tip and the rear end
        zz = zs[end]
        loop = list(grid[end]) + [floor[end][k] for k in (4, 3, 2, 1, 0)]
        xj, yj, d = jaw_fields(zz)
        cv = B.v(H(Vector((0, yj - d * 0.45, zz + push))))
        for a in range(len(loop)):
            B.poly((loop[a], loop[(a + 1) % len(loop)], cv), PAL["chin"], Vector((0, 0, -1 if end == 0 else 1)))
    for side in (1, -1):                       # a row of small teeth inside each lip
        for zh in (-2.55, -2.25, -1.95, -1.65, -1.35, -1.05):
            xj, yj, _ = jaw_fields(zh)
            base = H(Vector((side * xj * 0.9, yj - 0.035, zh)))
            tusk(B, base, (-0.3 * side, 1, 0.25), 0.13 * g, 0.03 * g, PAL["fang"], samples=2, n=5)
    return B.finish("Jaw")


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
    body, zs = build_skin(BOSS)
    joints = {"snout": in_head((0, Y, -HEAD_LEN))}
    for k in range(N + 1):
        joints[f"j{k}"] = (0, Y, float(k))
    bones = [("Seg1", "j0", "j1", None), ("Head", "j0", "snout", "Seg1")]
    bones += [(f"Seg{k}", f"j{k - 1}", f"j{k}", f"Seg{k - 1}") for k in range(2, N + 1)]
    rig = lk.armature("Rig", bones, joints)
    reach = {f"Seg{k}": BOSS["radius"][k - 1] * 1.2 for k in range(1, N + 1)}
    reach["Head"] = 1.3 * g
    unweighted = lk.weigh_by_distance(body, rig, reach)
    assert unweighted == 0, f"{unweighted} unweighted vertices"
    head_group = body.vertex_groups["Head"]
    for v in body.data.vertices:
        if lk.to_roblox(v.co)[2] < -0.1 * g:
            for ge in list(v.groups):
                if body.vertex_groups[ge.group].name != "Head":
                    body.vertex_groups[ge.group].remove([v.index])
            head_group.add([v.index], 1.0, "REPLACE")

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
        ("Jaw", "Head", "paint", build_jaw(BOSS), False),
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
	Pieces built in place (rest pose): Jaw swings on `hinge`; Fangs are
	built open and fold back about `fangRoot`; Hat; Gun (the collar the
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
UP = Vector((0, 1, 0))
COIL_TURN = 5.13      # radians the coil's spiral is turned about the vertical (Look COIL_TURN)
NECK_REARED = 8.0     # studs of body in the neck's S when it rears out of the coil (Look poses' `neck`)
NECK_LOW = 3.0        # ... while it slithers
START_UP = (0, 1, 0.3)    # the neck sets off from the coil straight up, leaning back a little
REST_TAIL = 5.0       # studs of tail that curl up out of the coil to hold the gun upright
REST_GUN = (2.6, 3.4)     # the gun's back that far on along the coil and that high above where the tail leaves it
FIRE_OUT = (0.2, 1, 0.35)  # the firing tail sets off up out of the coil leaning back, to arc over in one C
GUN_HOLD = (3.4, 7.0, 2.8)    # the gun's back while it fires (Shared SnakeBoss.GUN_HOLD / SCALE)
GUN_AIM = (-0.14, -0.22, -1)  # its aim in the preview: ahead and down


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
    """The coil, root first: the flat spiral round the neck's base (Client
    coilPoints), turned COIL_TURN about the vertical."""
    turn = Matrix.Rotation(COIL_TURN, 3, "Y")
    return [Vector((0, 0, 0))] + [turn @ Vector(p) for p in S["coil_path"](BOSS["radius"], N + 4)]


def trail_ground():
    """Slithering: an S lying behind the root."""
    pts, z = [], 0.0
    while z <= N + 6:
        pts.append(Vector((1.1 * math.sin(z / 9.0 * 2 * math.pi), 0, z)))
        z += 0.25
    return pts


def lay_spine(head, neck, start, ground, tail=None):
    """Joints 0..N (scale 1, base frame), and the last joint of the neck and
    the last joint on the ground. head = (at, dir): joint 0 (the back of the
    head) and where the head looks. The neck is a curve `neck` studs long
    from the root up to joint 0, setting off along `start` and arriving
    along the head's line, so the head runs on from the neck with no corner.
    Behind it the body lies along `ground` (from the root back), each joint
    lifted so its belly is on the ground. tail = (length, out, hold, aim,
    bend): the last `length` studs rise from where they leave the ground as
    a curve setting off along `out` (None: on along the ground, tipped up a
    little) to the gun's back `hold`, its last bone along `aim`; `bend` is
    the start handle's share against the end's (lower: the curve turns
    sooner and rounder near the gun). hold = ("up", ahead, rise) stands the
    gun straight up, `rise` above where the tail left the ground and `ahead`
    on along it."""
    radius = BOSS["radius"]

    def lift(p, k):
        return p + UP * (radius[min(max(k, 1), N) - 1] * BELLY)

    at, look = Vector(head[0]), Vector(head[1]).normalized()
    total = N * CHORD
    p0 = lift(path_at(ground, 0.0), int(round(neck / CHORD)))
    curve = lay_curve(p0, start, at, look, neck)
    joints = {}
    for k in range(N + 1):
        s = k * CHORD
        joints[k] = curve_at(curve, 1 - s / neck) if s <= neck else lift(path_at(ground, s - neck), k)
    k_root, k_base = int(neck / CHORD), N
    if tail:
        length, out, hold, aim, bend = tail
        d0 = total - length - neck
        base = lift(path_at(ground, d0), N - int(round(length)))
        along = path_at(ground, d0 + 0.5) - path_at(ground, d0)
        along = Vector((along.x, 0, along.z)).normalized()
        if out is None:
            out = (along + UP * 0.25).normalized()
        if hold[0] == "up":
            hold, aim = base + along * hold[1] + UP * hold[2], UP
        hold, aim = Vector(hold), Vector(aim).normalized()
        tail_curve = lay_curve(base, out, hold - aim * CHORD, aim, length - CHORD, a_scale=bend)
        for k in range(N + 1):
            s = k * CHORD
            if s > total - length:
                joints[k] = hold.copy() if k == N else curve_at(tail_curve, (s - (total - length)) / (length - CHORD))
        k_base = int((total - length) / CHORD)
    return joints, k_root, k_base


def seg_axes(joints, k_root, k_base):
    """Each body bone's x axis (Roblox axes; Seg k runs from joint k-1 to
    joint k), chosen so the body never rolls over suddenly. Bones on the
    ground keep their back up. Off the ground a bone takes its neighbour's
    x turned the least way onto its own line: down the neck from the head
    (upright there), up the tail from where it leaves the ground. Where a
    raised bone lies flat and back-up is the same way round as that, it
    eases into back-up. (Back-up alone flips a bone over as it passes
    straight down: the lower half of the neck's S would twist.)"""
    ys = {k: (joints[k] - joints[k - 1]).normalized() for k in range(1, N + 1)}

    def flat(y):
        x = y.cross(UP)
        return x.normalized() if x.length > 1e-4 else None

    def carry(x, y):
        x = x - y * x.dot(y)
        x = x.normalized() if x.length > 1e-6 else (flat(y) or Vector((1, 0, 0)))
        f = flat(y)
        if f is not None:
            w = min(max((0.97 - abs(y.dot(UP))) / 0.4, 0.0), 1.0) * smooth(f.dot(x) / 0.5)
            if w > 0:
                x = x * (1 - w) + f * w
                x = (x - y * x.dot(y)).normalized()
        return x

    xs = {1: flat(ys[1]) or Vector((1, 0, 0))}
    neck_end = min(k_root + 1, k_base)   # the bone across the neck's root counts as neck (Client Look bodyAxes)
    for k in range(2, neck_end + 1):
        xs[k] = carry(xs[k - 1], ys[k])
    for k in range(max(neck_end + 1, 2), k_base + 1):
        xs[k] = flat(ys[k]) or carry(xs[k - 1], ys[k])
    for k in range(k_base + 1, N + 1):
        xs[k] = carry(xs[k - 1], ys[k])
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
        """Open the jaw to `jaw` radians and fold the fangs back by a share
        `fangs` of the way (both are posed by turning their meshes)."""
        rotate_x(parts["Jaw"], hinge, jaw - state["jaw"])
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

    pieces = [body] + list(parts.values()) + [fork2, fig]
    coil = coil_ground()
    fig.location = lk.to_blender((-6.5, 0, -9.0))

    # 1. At rest in its coil: reared up in a tall S, the gun standing straight
    #    up out of the coil like a rattlesnake's raised rattle, mouth shut,
    #    the tongue flicking out from under the snout.
    rest = ((0, 5.0, -2.6), (0, -0.28, -1))
    mouth(0.0, 1.0)
    joints = pose(lay_spine(rest, NECK_REARED, START_UP, coil, (REST_TAIL, None, ("up",) + REST_GUN, None, 1.0)),
                  rest[1])
    tongue(1.0, 0.7, 0.08)
    print("rest: gun back at", tuple(round(c, 2) for c in joints[N]), "head at", rest[0])
    shot("hero", (15, 9, -19), (0.5, 4.2, 0), 30)
    shot("hero_side", (25, 5.5, -1), (0, 4.4, -0.5), 32)
    shot("hero_back", (-14, 12, 18), (0.5, 4.6, -0.5), 30)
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
    joints = pose(lay_spine(fire, NECK_REARED, START_UP, coil, (RAISE, FIRE_OUT, GUN_HOLD, GUN_AIM, 0.6)), fire[1])
    tongue(1.0, 0.6, 0.0)
    print("fire: gun back at", tuple(round(c, 2) for c in joints[N]))
    shot("fire", (15, 9.5, -19), (0.5, 4.4, 0), 30)
    shot("fire_side", (25, 6, 1.5), (0, 4.6, 0.5), 32)
    shot("fire_back", (-14, 12, 18), (0.5, 4.8, -0.5), 30)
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

    # 3. Slithering, mouth shut, tongue in.
    mouth(0.0, 1.0)
    calm = ((0, 1.25, -2.7), (0, -0.12, -1))
    pose(lay_spine(calm, NECK_LOW, (0, 0.35, -1), trail_ground()), calm[1])
    tongue(0.0)
    shot("slither", (27, 18, -11), (0, 0.8, 15), 30)
    shot("slither_top", (30, 50, 17), (0, 0, 17), 26)
    print("rendered")


body, rig, rigid, bones = build()
if DO_EXPORT:
    S["export"](os.path.join(OUT, "SnakeBoss.glb"), [body, rig] + [r[3] for r in rigid])
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(table_text(rigid, bones))
    print(f"wrote {TABLE}")
if DO_RENDER:
    render(body, rig, rigid)
