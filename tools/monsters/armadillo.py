"""
The armadillo boss, "Ironsides": the Wild West RPG's third boss.

User, 2026-12-04: "a giant armadillo monster. it will have a really hard shell
... a rolling charge, and jump pound (in ball, like a cannon ball), maybe it
holds a cannon? ... a defensive curl"; "kinda wild west themed ... maybe a
cowboy hat and a cigar"; "holdin a cannon under its arm, maybe also standing
straight up when its not rolling". Then, on the cartoon pass: "this boss looks
SOOO cartoony compared to the monsters in the game... it doesn't even look
menacing", pointing at the design doc, the Wild West skills and the game's own
monsters.

So it follows them. The game's beasts (the Dire Wolf, wolf.py v4): one body of
overlapping forms fused and smoothed (sculptkit), an ANGRY face (heavy brows
slanting down to the snout, narrowed glowing eyes deep in their sockets, a
snarl), bone spikes, colour painted in soft areas with the creases shaded.
Old Rattlebarrel: plated armour, its weapon part of it, a battered hat. The
design doc's bosses: corrupted Weird West beasts, armour with weak points,
starsteel crystals bursting out of it (the Foreman, the Scorpion Queen, the
Glassback coyote), palette ink, ember, starsteel.

  threat  reared on its hind legs and hunched, the shell arched over its back
          in a hump, the head thrust forward low under the shell's spiked rim,
          the left forearm's sickle claws dug into the ground, the fort's
          cannon (too big to hold any other way) clamped under the right arm,
          cowboy boots its claws have burst through, a cannonball bandolier
          with two tin stars taken off lawmen, the spiked tail club behind
  ball    curled for rolling: only the shell, starsteel bursting from it (user,
          2026-12-04: "when he is rolling, it would only show the ball, no
          eyes, no cigar, no cannon")

The shell, after "make the shell look more monster like": every scute a
pointed osteoderm, tallest down the spine and worn pale at the tip, the bands'
back edges saw-toothed, curved bone horns breaking out of the hump between the
crystals.

Soft parts are the sculpt (Body, painted per point); armour, teeth, spikes,
hat, cigar, boots and gun are hard pieces with a colour per face, each piece
riding one bone in game; glowing pieces (starsteel, eyes, the cigar's ember,
the fuse's spark) are Neon in game.

`export` builds the game copy: Body thinned, skinned to the rig and its paint
baked to a map; Shell and Ball thinned and their face colours baked; the rest
as they are (face colours as vertex colours). Writes art/monsters/Armadillo.glb
and src/ReplicatedStorage/Shared/Tables/ArmadilloMesh.luau, plus the bakes and
previews of the game copy (armadillo_game_*.png) into <out folder>.

All positions are Roblox axes (x right, y up, -z ahead), studs, game size.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/armadillo.py -- <out folder> render [threat] [ball] [fast]
  blender.exe --background --factory-startup --python tools/monsters/armadillo.py -- <out folder> export
"""

import math
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bmesh  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import loftkit as lk  # noqa: E402
import sculptkit as sk  # noqa: E402
from sculptkit import Forms, Sculpt, Tube, log  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
FLAGS = ARGS[1:]
DO_RENDER = "render" in FLAGS
POSES = [p for p in ("threat", "ball") if p in FLAGS] or ["threat", "ball"]
FAST = "fast" in FLAGS                    # quick look: fewer samples, smaller frames
EXPORT = "export" in FLAGS                # the game copy: art/monsters/Armadillo.glb + Tables/ArmadilloMesh.luau
os.makedirs(OUT, exist_ok=True)

PAL = {
    # the armour: black iron and old bone, rust in its chips
    "shell": (46, 40, 38), "tile": (64, 56, 52), "groove": (24, 20, 20), "lip": (122, 102, 78),
    "under": (20, 16, 16), "scar": (148, 126, 98), "iron": (32, 30, 32), "rust": (112, 54, 30),
    "bone": (204, 190, 160), "vein": (62, 146, 174), "bone_worn": (150, 132, 104),
    # the hide (painted on the sculpt)
    "back": (50, 39, 33), "side": (84, 64, 51), "light": (124, 99, 76), "belly": (142, 116, 90),
    "dust": (150, 128, 100), "mask": (14, 10, 9), "lip_line": (22, 13, 11), "mouth": (46, 10, 14),
    "nose": (14, 10, 10), "claw": (214, 200, 168), "claw_root": (52, 42, 36), "tooth": (220, 206, 172),
    "ear_in": (78, 38, 32), "pupil": (8, 4, 4),
    # glow (Neon in game)
    "starsteel": (96, 206, 244), "starsteel_tip": (190, 240, 255), "eye": (255, 70, 34), "ember": (255, 96, 36),
    # what it wears and carries
    "hat": (28, 24, 22), "hat_top": (36, 31, 28), "hat_band": (16, 12, 11), "silver": (160, 162, 168),
    "cigar": (88, 52, 30), "cigar_band": (120, 28, 24), "ash": (146, 142, 136), "brass": (170, 132, 60),
    "bronze": (98, 78, 52), "bronze_dark": (70, 78, 62), "bore": (12, 10, 9), "rope": (120, 98, 70),   # weathered bronze, its rings gone green
    "boot": (42, 29, 23), "boot_trim": (24, 17, 13), "boot_dark": (18, 13, 10), "sole": (16, 12, 10), "torn": (12, 8, 7),
    "stitch": (112, 88, 64), "steel": (88, 90, 96),   # dark outlaw leather, gunmetal toes and studs
    "strap": (70, 46, 30), "strap_edge": (44, 28, 18),
    "ground": (176, 152, 118), "figure": (90, 110, 150),
}


def smooth01(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


def shade(colour, f):
    return tuple(min(max(int(c * f), 0), 255) for c in colour)


def mix(a, b, t):
    t = min(max(t, 0.0), 1.0)
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def jitter(key, amount):
    """A steady per-tile factor (same tile, same value every run)."""
    h = (key[0] * 73856093) ^ (key[1] * 19349663) ^ 0x5bd1e995
    return 1 + ((h % 1000) / 1000 * 2 - 1) * amount


def along_dir(d):
    """Columns whose local +z runs along d (for lathes built about z)."""
    d = Vector(d).normalized()
    ref = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
    x = ref.cross(d).normalized()
    y = d.cross(x).normalized()
    return Matrix((x, y, d)).transposed()


def frame4(m3, at):
    m = m3.to_4x4()
    m.translation = Vector(at)
    return m


def perpendicular(n):
    n = Vector(n).normalized()
    t = n.cross(Vector((0, 1, 0)) if abs(n.y) < 0.9 else Vector((1, 0, 0))).normalized()
    return t, n.cross(t).normalized()


# ---------------------------------------------------------------- hard pieces: one colour per face
class Build:
    """A bmesh with a colour per face corner; vertices given in Roblox axes."""

    def __init__(self):
        self.bm = bmesh.new()
        self.col = self.bm.loops.layers.float_color.new("Col")

    def nv(self):
        return len(self.bm.verts)

    def nf(self):
        return len(self.bm.faces)

    def v(self, p):
        return self.bm.verts.new(lk.to_blender(p))

    def face(self, verts, colour):
        try:
            f = self.bm.faces.new(verts)
        except ValueError:
            return None
        c = (colour[0] / 255, colour[1] / 255, colour[2] / 255, 1.0)
        for loop in f.loops:
            loop[self.col] = c
        return f

    def paint(self, since, colour):
        """Colour the faces made since face count `since` (by loftkit calls)."""
        self.bm.faces.ensure_lookup_table()
        fs = self.bm.faces
        c = (colour[0] / 255, colour[1] / 255, colour[2] / 255, 1.0)
        for i in range(since, len(fs)):
            for loop in fs[i].loops:
                loop[self.col] = c

    def move(self, since, m):
        """Carry the vertices made since `since` by the 4x4 `m`. (Never mix in
        bmesh ops that delete vertices: later vertices reuse their slots.)"""
        self.bm.verts.ensure_lookup_table()
        vs = self.bm.verts
        for i in range(since, len(vs)):
            vs[i].co = lk.to_blender(m @ Vector(lk.to_roblox(vs[i].co)))

    def finish(self, name, sharp=None):
        bm = self.bm
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        me = bpy.data.meshes.new(name)  # the glTF importer names the MeshPart after the mesh
        bm.to_mesh(me)
        bm.free()
        for p in me.polygons:
            p.use_smooth = True
        if sharp:
            me.set_sharp_from_angle(angle=math.radians(sharp))
        attr = me.color_attributes.get("Col")
        me.color_attributes.active_color = attr
        me.color_attributes.render_color_index = list(me.color_attributes).index(attr)
        obj = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(obj)
        return obj


def tube(B, points, radii, colour, n=12):
    f0 = B.nf()
    lk.path_loft(B.bm, [(Vector(p), r, r, r) for p, r in zip(points, radii)], n=n, rings_per_station=3)
    B.paint(f0, colour)


def ellipsoid(B, centre, radii, colour, m3=None, segs=16):
    """A UV ellipsoid made vertex by vertex (create_uvsphere frees vertices)."""
    m3 = m3 or Matrix.Identity(3)
    c = Vector(centre)
    rings = max(3, segs // 2)

    def at(lat, lon):
        p = Vector((math.cos(lat) * math.cos(lon) * radii[0], math.sin(lat) * radii[1],
                    math.cos(lat) * math.sin(lon) * radii[2]))
        return B.v(c + m3 @ p)

    top, bottom = at(math.pi / 2, 0), at(-math.pi / 2, 0)
    grid = [[at(math.pi / 2 - math.pi * i / rings, 2 * math.pi * k / segs) for k in range(segs)]
            for i in range(1, rings)]
    for k in range(segs):
        k1 = (k + 1) % segs
        B.face((top, grid[0][k1], grid[0][k]), colour)
        B.face((bottom, grid[-1][k], grid[-1][k1]), colour)
        for i in range(len(grid) - 1):
            B.face((grid[i][k], grid[i][k1], grid[i + 1][k1], grid[i + 1][k]), colour)


def torus(B, centre, m3, big, small, colour, n_big=28, n_small=8):
    """A ring about local z (m3's third column) through `centre`."""
    rings = []
    for i in range(n_big):
        a = 2 * math.pi * i / n_big
        ring = []
        for j in range(n_small):
            b = 2 * math.pi * j / n_small
            r = big + small * math.cos(b)
            ring.append(B.v(Vector(centre) + m3 @ Vector((r * math.cos(a), r * math.sin(a), small * math.sin(b)))))
        rings.append(ring)
    for i in range(n_big):
        a, b = rings[i], rings[(i + 1) % n_big]
        for j in range(n_small):
            B.face((a[j], a[(j + 1) % n_small], b[(j + 1) % n_small], b[j]), colour)


def lathe(B, profile, m4, colour, n=24):
    """A surface of revolution about local z: profile [(z, r, colour key or
    None)], closed where r is 0. Placed by the 4x4 `m4`."""
    v0 = B.nv()
    rings = []
    for z, r, _ in profile:
        if r < 1e-4:
            rings.append([B.v((0, 0, z))])
        else:
            rings.append([B.v((r * math.cos(2 * math.pi * k / n), r * math.sin(2 * math.pi * k / n), z)) for k in range(n)])
    for i in range(len(rings) - 1):
        a, b = rings[i], rings[i + 1]
        c = profile[i][2] or colour
        c = PAL[c] if isinstance(c, str) else c
        if len(a) == 1 and len(b) == 1:
            continue
        if len(a) == 1:
            for k in range(n):
                B.face((a[0], b[k], b[(k + 1) % n]), c)
        elif len(b) == 1:
            for k in range(n):
                B.face((a[k], a[(k + 1) % n], b[0]), c)
        else:
            for k in range(n):
                B.face((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]), c)
    B.move(v0, m4)


def box(B, m4, size, colour):
    v0 = B.nv()
    hx, hy, hz = size[0] / 2, size[1] / 2, size[2] / 2
    vs = [B.v((sx * hx, sy * hy, sz * hz)) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
    for q in ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)):
        B.face([vs[i] for i in q], colour)
    B.move(v0, m4)


def spike(B, base, direction, length, radius, colour, bend=(0, 0, 0), n=8):
    f0 = B.nf()
    lk.horn(B.bm, base, direction, length, radius, bend=bend, n=n)
    B.paint(f0, colour)


def slab(B, S, ref, u0, u1, nu, v0, v1, nv, outer, inner, colour, under=None, rim=None, periodic=False):
    """A plate over the surface S(u, v): its outside stands outer(u, v) off the
    surface along the outward normal (away from ref(u, v)), its inside
    inner(u, v). Faces take colour(u, v) at their centre."""
    under = under or PAL["under"]
    rim = rim or PAL["lip"]
    us = [u0 + (u1 - u0) * i / nu for i in range(nu + 1)]
    count = nv if periodic else nv + 1
    vs = [v0 + (v1 - v0) * j / nv for j in range(count)]
    eu = 1e-3 * max(abs(u1 - u0), 1e-3)
    ev = 1e-3 * max(abs(v1 - v0), 1e-3)

    def normal(u, v):
        n = (S(u + eu, v) - S(u - eu, v)).cross(S(u, v + ev) - S(u, v - ev))
        if n.length < 1e-12:
            n = (S(u + eu, v) - S(u - eu, v)).cross(S(u + eu, v + ev) - S(u + eu, v - ev))
        n.normalize()
        return -n if n.dot(S(u, v) - ref(u, v)) < 0 else n

    outs, ins = [], []
    for u in us:
        ro, ri = [], []
        for v in vs:
            p, n = S(u, v), normal(u, v)
            ro.append(B.v(p + n * outer(u, v)))
            ri.append(B.v(p + n * inner(u, v)))
        outs.append(ro)
        ins.append(ri)
    for i in range(nu):
        uc = (us[i] + us[i + 1]) / 2
        for j in range(nv):
            j1 = (j + 1) % count
            vc = v0 + (v1 - v0) * (j + 0.5) / nv
            B.face((outs[i][j], outs[i + 1][j], outs[i + 1][j1], outs[i][j1]), colour(uc, vc))
            B.face((ins[i][j1], ins[i + 1][j1], ins[i + 1][j], ins[i][j]), under)
    for i in range(nu):
        if not periodic:
            for j in (0, nv):
                B.face((outs[i][j], ins[i][j], ins[i + 1][j], outs[i + 1][j]), rim)
    for j in range(nv):
        j1 = (j + 1) % count
        for i in (0, nu):
            B.face((outs[i][j], outs[i][j1], ins[i][j1], ins[i][j]), rim)


def tile_at(a, b, la, lb, stagger, groove):
    """Distance in from the nearest edge of the scute at (a, b) (studs; below
    0 = in the groove) and which scute it is."""
    row = math.floor(a / la)
    off = 0.5 if stagger and row % 2 else 0.0
    bb = b / lb + off
    col = math.floor(bb)
    fa, fb = a / la - row, bb - col
    return min(min(fa, 1 - fa) * la, min(fb, 1 - fb) * lb) - groove / 2, (row, col)


def seg_dist(p, a, b):
    ab = b - a
    t = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.length_squared, 1e-9)))
    return (p - (a + ab * t)).length


# ---------------------------------------------------------------- starsteel: crystals bursting out of it
def crystal(B, base, direction, length, radius, sides=6):
    """A six-sided crystal: a slightly tapering prism and a pointed tip."""
    d = Vector(direction).normalized()
    m3 = along_dir(d)
    shaft = length * 0.7
    angles = [2 * math.pi * k / sides + 0.3 for k in range(sides)]
    low = [B.v(Vector(base) + m3 @ Vector((radius * math.cos(a), radius * math.sin(a), 0))) for a in angles]
    high = [B.v(Vector(base) + m3 @ Vector((radius * 0.86 * math.cos(a), radius * 0.86 * math.sin(a), shaft))) for a in angles]
    tip = B.v(Vector(base) + d * length)
    root = B.v(Vector(base) - d * radius)
    for k in range(sides):
        k1 = (k + 1) % sides
        B.face((low[k], low[k1], high[k1], high[k]), PAL["starsteel"])
        B.face((high[k], high[k1], tip), PAL["starsteel_tip"])
        B.face((low[k1], low[k], root), PAL["starsteel"])


def crystal_cluster(B, centre, normal, size, seed, count=6):
    """A burst of crystals out of a surface at `centre`, the biggest straight out."""
    rng = random.Random(seed)
    n = Vector(normal).normalized()
    t1, t2 = perpendicular(n)
    for i in range(count):
        ang = rng.uniform(0, 2 * math.pi)
        out = t1 * math.cos(ang) + t2 * math.sin(ang)
        tilt = 0.08 if i == 0 else rng.uniform(0.35, 0.85)
        d = n * math.cos(tilt) + out * math.sin(tilt)
        length = size * (1.0 if i == 0 else rng.uniform(0.38, 0.72))
        base = Vector(centre) + out * (0 if i == 0 else rng.uniform(0.12, 0.3) * size) - n * (0.22 * size)
        crystal(B, base, d, length, length * rng.uniform(0.15, 0.2))


# ---------------------------------------------------------------- the shell
# Its outline along the body (torso space: as if lying flat): z, half width,
# height over its middle line, the middle line's height, the skirt's depth.
SHELL = [
    (-6.0, 3.6, 2.8, 5.0, 2.0),
    (-4.6, 4.5, 4.1, 4.95, 2.35),
    (-2.8, 5.1, 5.35, 4.9, 2.55),
    (-0.8, 5.35, 5.85, 4.85, 2.6),
    (1.2, 5.4, 6.0, 4.8, 2.6),
    (3.2, 5.25, 5.8, 4.75, 2.6),
    (5.0, 4.8, 5.0, 4.65, 2.5),
    (6.5, 3.9, 3.4, 4.5, 1.1),   # the skirt draws in round the rump (standing, it stays behind the legs)
    (7.4, 2.9, 2.2, 4.4, 0.45),
]
Z_FRONT, Z_BACK = SHELL[0][0], SHELL[-1][0]
SHELL_KEYS = [{"t": (s[0] - Z_FRONT) / (Z_BACK - Z_FRONT), "rx": s[1], "ry": s[2], "cy": s[3], "rb": s[4]} for s in SHELL]
PHI_MIN = -0.72           # the skirt's lower edge, radians below the side
SHELL_P = 2.3             # cross-section squareness (2 = ellipse)
THICK = 0.42
TUCK = 0.26               # studs of each band that slide under the plate in front
BAND_W = 0.72
BANDS = 6
SCAP_END = -1.6           # the shoulder shield's back edge
PELVIC_START = SCAP_END + BANDS * BAND_W
LIP_H, LIP_RISE, LIP_W = 0.18, 0.45, 0.14
SIDE_W = 0.17
GROOVE = 0.11
OSTEO = (0.1, 0.6)        # a scute's point: its height on the skirt, and how much more along the spine
SAW = 0.7                 # studs between the teeth on a plate's back edge
LIP_SAW = 0.38
STEP = 0.08

_prof_cache = {}


def shell_prof(z):
    v = _prof_cache.get(z)
    if v is None:
        t = (z - Z_FRONT) / (Z_BACK - Z_FRONT)
        v = tuple(lk.catmull(SHELL_KEYS, t, f) for f in ("rx", "ry", "cy", "rb"))
        _prof_cache[z] = v
    return v


class StandMap:
    """The shell as it lies on the body (torso space)."""

    def S(self, z, phi):
        rx, ry, cy, rb = shell_prof(z)
        e = 2 / SHELL_P
        c, s = math.cos(phi), math.sin(phi)
        return Vector((rx * lk.spow(c, e), cy + (ry if s > 0 else rb) * lk.spow(s, e), z))

    def ref(self, z, phi):
        return Vector((0, shell_prof(z)[2], z))

    def along(self, z):
        return z

    def across(self, z, phi):
        rx, ry, _, _ = shell_prof(z)
        return (phi - math.pi / 2) * (rx + ry) / 2


BALL_R = 5.6
BALL_C = Vector((0, BALL_R + 0.12, 0))
BALL_FRONT = math.radians(116)
BALL_SPAN = math.radians(290)
BALL_LAT = math.radians(74)


def ball_dir(alpha, lam):
    return Vector((math.sin(lam), math.cos(lam) * math.cos(alpha), -math.cos(lam) * math.sin(alpha)))


class BallMap:
    """The same shell curled into a ball (its spine a circle round x)."""

    def alpha(self, z):
        return BALL_FRONT - (z - Z_FRONT) / (Z_BACK - Z_FRONT) * BALL_SPAN

    def lam(self, phi):
        return (math.pi / 2 - phi) / (math.pi / 2 - PHI_MIN) * BALL_LAT

    def S(self, z, phi):
        return BALL_C + ball_dir(self.alpha(z), self.lam(phi)) * BALL_R

    def ref(self, z, phi):
        return BALL_C

    def along(self, z):
        return (z - Z_FRONT) / (Z_BACK - Z_FRONT) * BALL_SPAN * BALL_R

    def across(self, z, phi):
        return -self.lam(phi) * BALL_R


CANNONBALLS = [(-3.6, 2.45, 0.62), (5.0, 0.55, 0.55)]   # z, phi, ball radius: the fort's fire, still in it
CRYSTALS = [  # z, phi, size, seed: starsteel bursting through the shell (the weak points)
    (-3.4, 1.45, 4.6, 1), (-2.7, 2.4, 2.8, 2), (-1.8, 1.7, 3.6, 8), (-0.9, 0.7, 2.6, 3), (0.7, 1.8, 3.4, 4),
    (1.6, 1.4, 3.0, 9), (2.3, 1.05, 2.5, 5), (4.3, 1.95, 3.2, 6), (5.7, 1.25, 2.2, 7),
]
SCARS = [((1.6, 1.2), (3.9, 3.6)), ((1.4, 1.75), (3.7, 4.15)), ((1.2, 2.3), (3.3, 4.6))]  # claw scars, hip shield
DENTS_PER_SHIELD = 9


def dent_spots(seed, a_len, b_len):
    rng = np.random.default_rng(seed)
    return [(float(rng.uniform(0.5, a_len - 0.5)), float(rng.uniform(-b_len, b_len))) for _ in range(DENTS_PER_SHIELD)]


def surface_at(mp, z, phi):
    p = mp.S(z, phi)
    return p, (p - mp.ref(z, phi)).normalized()


def shell_piece(B, mp, z0, z1, kind, seed=0):
    """One plate: "front" (shoulder shield), "band" or "back" (hip shield).
    Bands and the hip shield start TUCK under the plate before. Black iron
    scutes, chipped and rusted, a bone rim; cannonball craters, bullet dents,
    claw scars, and burst holes with starsteel veins round each crystal."""
    vis0 = z0 if kind == "front" else z0 + TUCK
    a_vis = mp.along(vis0)
    la_band = mp.along(z1) - a_vis
    craters = [(Vector((mp.along(zc) - a_vis, mp.across(zc, pc))), r) for zc, pc, r in CANNONBALLS if z0 + 0.5 < zc < z1 - 0.5]
    bursts = [(Vector((mp.along(zc) - a_vis, mp.across(zc, pc))), size * 0.32) for zc, pc, size, _ in CRYSTALS
              if z0 - 0.2 < zc < z1 + 0.2]
    shield = kind in ("front", "back")
    half = abs(mp.across((vis0 + z1) / 2, PHI_MIN))
    dents = dent_spots(seed, mp.along(z1) - a_vis, half * 0.85) if shield else \
        dent_spots(seed, max(mp.along(z1) - a_vis, 1.2), half * 0.8)[:1]
    lb = 1.0 if shield else 0.82
    la = 1.05 * math.sqrt(mp.along(1.0) - mp.along(0.0)) if shield else la_band

    def feat(u, v):
        a = mp.along(u) - a_vis
        b = mp.across(u, v)
        to_back = mp.along(z1) - mp.along(u)
        to_side = abs(mp.across(u, PHI_MIN)) - abs(b)
        p2 = Vector((a, b))
        saw = 1 - 2 * abs((b / SAW) % 1.0 - 0.5)          # 0 .. 1 .. 0 across each tooth
        h = (LIP_H + LIP_SAW * saw) * smooth01((LIP_RISE - to_back) / LIP_RISE) + 0.1 * smooth01(1 - to_side / 0.4)
        if kind == "front":
            h += (0.14 + 0.3 * saw) * smooth01(1 - a / 0.5)
        if a < 0:
            return h, PAL["shell"]
        if to_back < LIP_W or to_side < SIDE_W or (kind == "front" and a < 0.16):
            return h, PAL["lip"]
        e, key = tile_at(a, b + lb / 2, la, lb, shield, GROOVE)
        colour = PAL["groove"]
        if e > 0:                                          # a pointed osteoderm, tallest down the spine
            c = min(e / (min(la, lb) / 2 - GROOVE / 2), 1.0)
            top = max(0.0, 1 - abs(b) / max(abs(mp.across(u, PHI_MIN)), 1e-3))
            chip = jitter(key, 0.35)                       # some worn down, some proud
            h += 0.07 * smooth01(e / 0.1) + chip * (OSTEO[0] + OSTEO[1] * top ** 1.5) * c ** 2.4
            if key[1] == 0:
                h += (0.3 if shield else 0.18) * c ** 2
            colour = shade(PAL["tile"], jitter((key[1], key[0]), 0.12))
            if jitter((key[0] + 7, key[1] + 3), 1.0) < 0.3:
                colour = mix(colour, PAL["rust"], 0.45)    # rusted scutes
            colour = mix(colour, PAL["bone_worn"], 0.65 * c ** 5 * (0.3 + 0.7 * top))     # tips worn pale
        for c, r in craters:
            d = (p2 - c).length
            if d < r * 1.55:
                h -= 0.2 * (1 - (d / (r * 1.55)) ** 2)
                if d < r * 1.2:
                    colour = PAL["groove"]
            if d < r * 2.6:
                for k in range(6):
                    ang = k * 1.05 + 0.4
                    tip = c + Vector((math.cos(ang), math.sin(ang))) * r * (2.0 + 0.6 * (k % 2))
                    if seg_dist(p2, c, tip) < 0.055:
                        colour, h = PAL["under"], h - 0.04
        for c, r in bursts:                                # torn open where the crystals came through
            d = (p2 - c).length
            if d < r:
                colour, h = PAL["under"], h - 0.25 * (1 - d / r)
            elif d < r * 3.2:
                for k in range(7):
                    ang = k * 0.9 + 0.2
                    tip = c + Vector((math.cos(ang), math.sin(ang))) * r * (2.2 + 0.9 * (k % 3) / 2)
                    if seg_dist(p2, c, tip) < 0.07:
                        colour, h = PAL["vein"], h - 0.03
        for da, db in dents:
            d = (p2 - Vector((da, db))).length
            if d < 0.09:
                colour, h = PAL["under"], h - 0.06
            elif d < 0.17:
                colour = PAL["lip"]
        if kind == "back":
            for sa, sb in SCARS:
                if seg_dist(p2, Vector(sa), Vector(sb)) < 0.075:
                    colour, h = PAL["scar"], h - 0.03
        return h, colour

    def inner(u, v):
        return -THICK + 0.6 * LIP_H * smooth01((LIP_RISE - (mp.along(z1) - mp.along(u))) / LIP_RISE)

    nu = max(4, int(math.ceil((mp.along(z1) - mp.along(z0)) / STEP)))
    nv = max(8, int(math.ceil(abs(mp.across((z0 + z1) / 2, PHI_MIN)) * 2 / STEP)))
    slab(B, mp.S, mp.ref, z0, z1, nu, PHI_MIN, math.pi - PHI_MIN, nv, lambda u, v: feat(u, v)[0], inner,
         lambda u, v: feat(u, v)[1])
    for zc, pc, r in CANNONBALLS:
        if z0 + 0.5 < zc < z1 - 0.5:
            p, n = surface_at(mp, zc, pc)
            ellipsoid(B, p + n * (r * 0.25), (r, r, r), PAL["iron"], segs=18)


def build_shell(B, mp, pick=None):
    """The plates into B, or each into pick(z) by its middle (torso-space z), so the shell can ride the spine's bones."""
    to = pick or (lambda z: B)
    shell_piece(to((Z_FRONT + SCAP_END) / 2), mp, Z_FRONT, SCAP_END, "front", seed=11)
    for k in range(BANDS):
        z0 = SCAP_END + k * BAND_W - TUCK
        shell_piece(to(z0 + (TUCK + BAND_W) / 2), mp, z0, z0 + TUCK + BAND_W, "band", seed=20 + k)
    shell_piece(to((PELVIC_START - TUCK + Z_BACK) / 2), mp, PELVIC_START - TUCK, Z_BACK, "back", seed=31)


def shell_spikes(B, mp):
    """A short collar of bone spikes round the front rim, over the neck."""
    for k in range(7):
        phi = 0.4 + (math.pi - 0.8) * k / 6
        p, n = surface_at(mp, Z_FRONT + 0.25, phi)
        d = (n * 0.75 + Vector((0, 0, -1))).normalized()
        spike(B, p + n * 0.15, d, 1.1 if k % 2 == 0 else 0.8, 0.3, PAL["bone"], bend=n * 0.25)


HORNS = [  # z, phi, length: curved bone horns breaking out of the hump between the crystals
    (-5.0, 1.15, 1.6), (-5.0, 2.0, 1.4), (-4.2, 0.55, 1.3), (-4.2, 2.6, 1.4), (-2.0, 0.95, 2.0), (-0.2, 2.35, 1.8),
    (0.2, 1.2, 2.3), (2.9, 1.95, 2.1), (3.6, 0.8, 1.6), (5.0, 0.7, 1.7), (6.3, 2.2, 1.3), (6.5, 1.0, 1.1),
]


def shell_horns(B, mp, pick=None):
    to = pick or (lambda z: B)
    for z, phi, length in HORNS:
        p, n = surface_at(mp, z, phi)
        d = (n * 0.8 + Vector((0, 0, 0.6))).normalized()        # swept back toward the tail
        spike(to(z), p - n * 0.1, d, length, length * 0.24, PAL["bone"], bend=Vector((0, 0, length * 0.35)) + n * (length * 0.1),
              n=10)


def shell_crystals(build_for, mp):
    """Each cluster into build_for(k), k counting CRYSTALS from 1: each is its own weak point."""
    for k, (z, phi, size, seed) in enumerate(CRYSTALS, 1):
        p, n = surface_at(mp, z, phi)
        crystal_cluster(build_for(k), p, n, size, seed)


# ---------------------------------------------------------------- the head (head space: -z ahead, origin at the back of the skull)
SKULL_Z = (0.9, -5.8)
SKULL_KEYS = [   # long, low and heavy: a deep jaw, a blunt armoured snout
    {"t": 0.00, "cy": 0.2, "rx": 1.7, "top": 1.5, "bot": 1.5, "p": 2.3},
    {"t": 0.13, "cy": 0.35, "rx": 2.3, "top": 1.75, "bot": 1.9, "p": 2.6},
    {"t": 0.31, "cy": 0.3, "rx": 2.15, "top": 1.55, "bot": 1.8, "p": 2.6},
    {"t": 0.49, "cy": 0.1, "rx": 1.7, "top": 1.2, "bot": 1.45, "p": 2.5},
    {"t": 0.65, "cy": -0.1, "rx": 1.35, "top": 0.95, "bot": 1.15, "p": 2.4},
    {"t": 0.8, "cy": -0.25, "rx": 1.15, "top": 0.8, "bot": 0.95, "p": 2.3},
    {"t": 0.92, "cy": -0.3, "rx": 1.0, "top": 0.72, "bot": 0.85, "p": 2.2},
    {"t": 1.00, "cy": -0.32, "rx": 0.82, "top": 0.6, "bot": 0.7, "p": 2.0},
]
SKULL_LEN = SKULL_Z[0] - SKULL_Z[1]
HEAD_ROWS = 14


def _skull_tube():
    keys = [{**lk.DEFAULTS, **k} for k in SKULL_KEYS]
    st = []
    for i in range(HEAD_ROWS + 1):
        t = i / HEAD_ROWS
        st.append(((0.0, lk.catmull(keys, t, "cy"), SKULL_Z[0] - SKULL_LEN * t), lk.catmull(keys, t, "rx"),
                   lk.catmull(keys, t, "top"), lk.catmull(keys, t, "bot"), lk.catmull(keys, t, "p")))
    return Tube(st)


HEAD = _skull_tube()
_U_SIGN = 1 if HEAD.point(0.5, 0.25).x > 0 else -1     # which way round the tube +x lies


def skull(t, th, off=0.0):
    """Head space: the skull's surface at t (0 back .. 1 snout) and angle th
    (0 = its right, pi/2 = the top), `off` studs out along the surface."""
    u = (_U_SIGN * (math.pi / 2 - th) / (2 * math.pi)) % 1.0
    return HEAD.point(t, u) + HEAD.normal(t, u) * off


def skull_axis(t):
    return HEAD.centre(t)


MOUTH_TH = 0.5           # the mouth line: this far below each side
MOUTH_T = (0.4, 0.97)


def mouth_line(side):
    th = -MOUTH_TH if side > 0 else math.pi + MOUTH_TH
    return [skull(MOUTH_T[0] + (MOUTH_T[1] - MOUTH_T[0]) * k / 7, th, -0.05) for k in range(8)]


EYE_T, EYE_TH = 0.33, 0.74
EYE_SLANT = math.radians(18)     # the eye's back corner high: the lids fall toward the snout


def eye_frame(side):
    """Head space: the eye's centre, its gaze (g), its long axis toward the
    back of the head (a, tipped up at the back) and its up (v)."""
    th = EYE_TH if side > 0 else math.pi - EYE_TH
    hit = skull(EYE_T, th, -0.12)
    g = Vector((0.6 * side, 0.02, -1.0)).normalized()
    a = Vector((0, 0, 1)) - g * g.z
    a.normalize()
    v = g.cross(a).normalized()
    if v.y < 0:
        v = -v
    a, v = (a * math.cos(EYE_SLANT) + v * math.sin(EYE_SLANT)).normalized(), (v * math.cos(EYE_SLANT) - a * math.sin(EYE_SLANT)).normalized()
    return hit, g, a, v


def ear_line(side):
    """Head space: an ear's root and tip, pinned back flat in anger."""
    th = math.pi / 2 - 0.72 if side > 0 else math.pi / 2 + 0.72
    root = skull(0.09, th, -0.35)
    return root, root + Vector((0.55 * side, 0.32, 1.0)).normalized() * 2.5


HEAD_SHIELD = (0.04, 0.82, 0.98, math.pi - 0.98)     # t and angle range of the plated cap on the skull
HEAD_SCAR = ((1.0, 0.7), (3.4, -0.4))


def head_shield(B, Hm):
    t0, t1, th0, th1 = HEAD_SHIELD

    def feat(t, th):
        a = (t - t0) * SKULL_LEN
        b = (th - math.pi / 2) * 1.8
        to_edge = min((t1 - t) * SKULL_LEN, (t - t0) * SKULL_LEN * 1.5, (th - th0) * 1.2, (th1 - th) * 1.2)
        h = 0.1 * smooth01(1 - to_edge / 0.35)
        if to_edge < 0.13:
            return h, PAL["lip"]
        e, key = tile_at(a, b + 0.3, 0.62, 0.6, True, 0.09)
        colour = PAL["groove"]
        if e > 0:
            h += 0.1 * jitter(key, 0.3) * smooth01(e / 0.1)
            colour = shade(PAL["tile"], jitter((key[1], key[0]), 0.12))
        if seg_dist(Vector((a, b)), Vector(HEAD_SCAR[0]), Vector(HEAD_SCAR[1])) < 0.07:
            colour, h = PAL["scar"], h - 0.03
        return h, colour

    slab(B, lambda t, th: Hm @ skull(t, th, 0.05), lambda t, th: Hm @ skull_axis(t), t0, t1, 64, th0, th1, 40,
         lambda u, v: feat(u, v)[0], lambda u, v: -0.24, lambda u, v: feat(u, v)[1])


def head_hard(B, glow, Hm, jaw=None):
    """Glowing slit eyes, teeth bared in a snarl, two tusks, bone spikes off the
    jowls. The lower teeth and the tusks (they grow from below the mouth line)
    go into `jaw` when given, so they open with it."""
    jaw = jaw or B
    r3 = Hm.to_3x3()
    for side in (-1, 1):
        hit, g, a, v = eye_frame(side)
        m3 = r3 @ Matrix((a, v, g)).transposed()
        ellipsoid(glow, Hm @ (hit - g * 0.04), (0.5, 0.2, 0.14), PAL["eye"], m3=m3, segs=18)
        ellipsoid(B, Hm @ (hit + g * 0.08), (0.06, 0.17, 0.05), PAL["pupil"], m3=m3, segs=10)
    for side in (-1, 1):
        line = mouth_line(side)
        for k, p in enumerate(line[1:-1]):
            down = r3 @ Vector((0.12 * side, -1.0, -0.12))
            up = r3 @ Vector((0.12 * side, 1.0, -0.12))
            length = 0.5 if k % 2 == 0 else 0.34
            spike(B, Hm @ (p + Vector((0, 0.16, 0))), down, length, 0.13, PAL["tooth"])
            spike(jaw, Hm @ (p - Vector((0, 0.16, 0)) + Vector((0, 0, -0.18))), up, length * 0.8, 0.12, PAL["tooth"])
        base = skull(0.84, -MOUTH_TH - 0.15 if side > 0 else math.pi + MOUTH_TH + 0.15, -0.15)
        spike(jaw, Hm @ base, r3 @ Vector((0.38 * side, 1.0, -0.28)), 2.0, 0.34, PAL["bone"],
              bend=r3 @ Vector((0.3 * side, 0, 0.05)), n=10)
        for k, (t, th) in enumerate(((0.16, 0.05), (0.26, -0.2), (0.12, -0.35))):
            th = th if side > 0 else math.pi - th
            spike(B, Hm @ skull(t, th, -0.1), r3 @ Vector((0.45 * side, -0.1 * k, 1.0)), 1.3 - 0.25 * k, 0.28,
                  PAL["bone"], bend=r3 @ Vector((0.2 * side, 0.1, 0)))


# ---------------------------------------------------------------- the hat: battered black felt, low over the eyes
HAT_AT = Vector((0, 2.35, -0.8))
HAT_PITCH = math.radians(-11)
HAT_ROLL = math.radians(5)
HAT_LIFT = 0.0                      # measured at start-up
CROWN = (1.15, 1.35)
CROWN_H = 1.55
CROWN_Y0 = -0.2
WALL = 0.62
BRIM = (2.6, 2.85)
BRIM_T = 0.1
HAT_CLEAR = 0.06
BRIM_HOLE_REACH = 0.72
BRIM_TEARS = ((math.radians(35), math.radians(10), 4), (math.radians(205), math.radians(14), 5),
              (math.radians(300), math.radians(8), 3))   # angle, half width, rows torn out of the brim's edge


def hat_local(lift=0.0):
    return (Matrix.Translation(HAT_AT + Vector((0, lift, 0))) @ Matrix.Rotation(HAT_PITCH, 4, "X")
            @ Matrix.Rotation(HAT_ROLL, 4, "Z"))


def hat_matrix(Hm):
    return Hm @ hat_local(HAT_LIFT)


def crown_point(s, th):
    rx, rz = CROWN
    if s <= WALL:
        q = s / WALL
        y0 = CROWN_Y0 - HAT_LIFT
        y = y0 + q * (CROWN_H - y0)
        f = 1 - 0.08 * q
    else:
        q = (s - WALL) / (1 - WALL)
        f = 0.92 * math.cos(q * math.pi / 2)
        y = CROWN_H + 0.16 * math.sin(q * math.pi / 2)
    x, z = f * rx * math.cos(th), -f * rz * math.sin(th)
    front = max(0.0, -z / rz)
    hgt = max(0.0, (y - 0.4) / (CROWN_H - 0.4))
    x *= 1 - 0.24 * front * hgt
    if s > WALL * 0.85:
        y -= 0.36 * math.exp(-(x / 0.32) ** 2) * smooth01((s - WALL * 0.85) / 0.2) * (1 - 0.3 * max(0.0, z / rz))
    y -= 0.22 * math.exp(-(((x - 0.55) / 0.35) ** 2 + ((z + 0.2) / 0.45) ** 2)) * hgt   # a dent in its side
    return Vector((x, y, z))


def brim_y(x, z):
    return 0.42 * (abs(x) / BRIM[0]) ** 3 - 0.22 * (z / BRIM[1]) ** 2


def skull_top(x, z):
    """Head space: the top of the head (with its plated cap) over (x, z), or None."""
    t = (SKULL_Z[0] - z) / SKULL_LEN
    if not 0 <= t <= 1:
        return None
    keys = [{**lk.DEFAULTS, **k} for k in SKULL_KEYS]
    rx, top, cy, p = (lk.catmull(keys, t, f) for f in ("rx", "top", "cy", "p"))
    if abs(x) >= rx:
        return None
    e = 2 / max(p, 1.2)
    c = (abs(x) / rx) ** (1 / e)
    s = math.sqrt(max(0.0, 1 - c * c))
    return cy + top * s ** e + 0.34


def measure_hat_lift():
    R = hat_local(0.0)
    need = 0.0
    for i in range(1, 15):
        r = i / 14
        for k in range(48):
            th = 2 * math.pi * k / 48
            rx = CROWN[0] * 0.9 + (BRIM[0] - CROWN[0] * 0.9) * r
            rz = CROWN[1] * 0.9 + (BRIM[1] - CROWN[1] * 0.9) * r
            x, z = rx * math.cos(th), -rz * math.sin(th)
            if (x / CROWN[0]) ** 2 + (z / CROWN[1]) ** 2 < 1.0:
                continue
            q = R @ Vector((x, brim_y(x, z) - BRIM_T, z))
            top = skull_top(q.x, q.z)
            if top is not None:
                need = max(need, top + HAT_CLEAR - q.y)
    return need


def ear_holes():
    """Where each ear passes through the brim (the hat's frame)."""
    Mi = hat_local(HAT_LIFT).inverted()
    holes = []
    for side in (-1, 1):
        root, tip = ear_line(side)
        best = None
        for i in range(60):
            p = Mi @ root.lerp(tip, i / 59)
            gap = abs(p.y - brim_y(p.x, p.z))
            if best is None or gap < best[0]:
                best = (gap, p)
        p = best[1]
        if best[0] < 0.3 and math.hypot(p.x / BRIM[0], p.z / BRIM[1]) < BRIM_HOLE_REACH:
            holes.append((p.x, p.z, 0.95, 0.6))
    return holes


def build_hat(B, Hm):
    """A battered black hat: creased and dented crown, a torn, drooping brim,
    a dark band with tarnished silver conchos, bullet holes."""
    holes = ear_holes()
    v0 = B.nv()
    n = 44
    ss = [i / 30 * 0.995 for i in range(31)]
    rings = [[B.v(crown_point(s, 2 * math.pi * k / n)) for k in range(n)] for s in ss]
    top = B.v(crown_point(1.0, 0.0))
    for i in range(len(rings) - 1):
        for k in range(n):
            c = PAL["hat"] if ss[i] < WALL else PAL["hat_top"]
            B.face((rings[i][k], rings[i][(k + 1) % n], rings[i + 1][(k + 1) % n], rings[i + 1][k]), c)
    for k in range(n):
        B.face((rings[-1][k], rings[-1][(k + 1) % n], top), PAL["hat_top"])
    nr = 14

    def brim_xz(i, k):
        r = i / nr
        th = 2 * math.pi * k / n
        rx = CROWN[0] * 0.9 + (BRIM[0] - CROWN[0] * 0.9) * r
        rz = CROWN[1] * 0.9 + (BRIM[1] - CROWN[1] * 0.9) * r
        return rx * math.cos(th), -rz * math.sin(th), r, th

    grid_t, grid_b = [], []
    for i in range(nr + 1):
        rt, rb = [], []
        for k in range(n):
            x, z, r, th = brim_xz(i, k)
            y = brim_y(x, z) + 0.05 * math.sin(3 * th + 0.7) * r - 0.12 * r * r * max(0.0, math.sin(th - 0.4))
            rt.append(B.v((x, y, z)))
            rb.append(B.v((x, y - BRIM_T, z)))
        grid_t.append(rt)
        grid_b.append(rb)

    def gone(i, k):
        x, z, _, th = brim_xz(i + 0.5, k + 0.5)
        for ang, w, rows in BRIM_TEARS:
            dth = abs((th - ang + math.pi) % (2 * math.pi) - math.pi)
            if dth < w and i >= nr - rows * (1 - dth / w):
                return True
        return any(((x - hx) / hrx) ** 2 + ((z - hz) / hrz) ** 2 < 1 for hx, hz, hrx, hrz in holes)

    for i in range(nr):
        for k in range(n):
            if gone(i, k):
                continue
            k1 = (k + 1) % n
            B.face((grid_t[i][k], grid_t[i][k1], grid_t[i + 1][k1], grid_t[i + 1][k]), PAL["hat"])
            B.face((grid_b[i][k1], grid_b[i][k], grid_b[i + 1][k], grid_b[i + 1][k1]), PAL["hat_top"])
            if i == nr - 1 or gone(i + 1, k):
                B.face((grid_t[i + 1][k], grid_t[i + 1][k1], grid_b[i + 1][k1], grid_b[i + 1][k]), PAL["hat_band"])
    for k in range(n):
        k1 = (k + 1) % n
        a0, a1 = crown_point(0.13, 2 * math.pi * k / n) * 1.04, crown_point(0.13, 2 * math.pi * k1 / n) * 1.04
        b0, b1 = crown_point(0.27, 2 * math.pi * k / n) * 1.04, crown_point(0.27, 2 * math.pi * k1 / n) * 1.04
        a0.y = a1.y = 0.06
        b0.y = b1.y = 0.4
        B.face([B.v(p) for p in (a0, a1, b1, b0)], PAL["hat_band"])
    for th in (math.radians(165), math.radians(195), math.radians(225)):
        p = crown_point(0.2, th) * 1.06
        p.y = 0.23
        ellipsoid(B, p, (0.13, 0.13, 0.05), PAL["silver"], m3=along_dir(Vector((p.x, 0, p.z))), segs=12)
    for s, th in ((0.42, math.radians(62)), (0.5, math.radians(118))):
        p = crown_point(s, th) * 1.005
        ellipsoid(B, p, (0.09, 0.09, 0.03), PAL["bore"], m3=along_dir(Vector((p.x, 0, p.z))), segs=10)
    B.move(v0, hat_matrix(Hm))


# ---------------------------------------------------------------- cigar and cannon
CIGAR_T, CIGAR_TH = 0.44, -MOUTH_TH       # clenched in the right corner of the mouth
CIGAR_DIR = Vector((0.78, 0.12, -0.62)).normalized()
CIGAR_LEN, CIGAR_R = 2.5, 0.24


def cigar(B, glow, m):
    L, r = CIGAR_LEN, CIGAR_R
    lathe(B, [(0.0, 0.0, "cigar"), (0.0, r * 0.85, "cigar"), (0.9, r * 0.95, "cigar_band"), (1.1, r, "cigar"),
              (L - 0.5, r * 1.06, "ash"), (L - 0.14, r * 1.04, "ash"), (L - 0.14, 0.0, None)], m, PAL["cigar"], n=14)
    lathe(glow, [(L - 0.15, 0.0, "ember"), (L - 0.15, r, "ember"), (L - 0.02, r * 0.85, "ember"), (L + 0.04, 0.0, "ember")],
          m, PAL["ember"], n=14)


CANNON = [   # along the gun (local -z = the muzzle), origin at the trunnions
    (3.4, 0.0, None), (3.36, 0.17, None), (3.22, 0.31, None), (3.05, 0.35, None), (2.88, 0.3, None),
    (2.74, 0.17, "bronze_dark"), (2.62, 0.2, None), (2.52, 0.58, None), (2.44, 0.82, "bronze_dark"),
    (2.3, 0.97, "bronze_dark"), (2.02, 1.0, None), (1.96, 0.93, None), (0.62, 0.9, "bronze_dark"),
    (0.56, 0.98, "bronze_dark"), (0.36, 0.98, None), (0.3, 0.87, None), (-2.55, 0.72, None),
    (-2.85, 0.78, None), (-3.2, 0.87, "bronze_dark"), (-3.55, 0.93, "bronze_dark"), (-3.78, 0.91, "bronze_dark"),
    (-3.82, 0.56, "bore"), (-3.82, 0.48, "bore"), (-2.2, 0.48, "bore"), (-2.2, 0.0, None),
]
CANNON_SCALE = 2.0        # a fort gun: so big it can only be carried clamped under an arm (user, 2026-12-04)
CANNON_HOOPS = ((1.3, 0.91), (-1.0, 0.82), (-2.35, 0.73))     # local z, barrel radius there


def build_cannon(B, glow, m4):
    k = CANNON_SCALE
    m4 = m4 @ Matrix.Scale(k, 4)
    lathe(B, CANNON, m4, PAL["bronze"], n=32)
    for side in (-1, 1):
        tube(B, [m4 @ Vector((0.6 * side, 0, 0)), m4 @ Vector((1.32 * side, 0, 0))], [0.3 * k, 0.3 * k], PAL["bronze_dark"], n=14)
        tube(B, [m4 @ Vector((1.28 * side, 0, 0)), m4 @ Vector((1.42 * side, 0, 0))], [0.4 * k, 0.4 * k], PAL["bronze_dark"], n=14)
    r3 = m4.to_3x3().normalized()
    for z, r in CANNON_HOOPS:                              # riveted iron hoops the fort bound it with
        torus(B, m4 @ Vector((0, 0, z)), r3, r * k + 0.06, 0.1 * k, PAL["iron"], n_big=36, n_small=6)
        for i in range(10):
            a = 2 * math.pi * i / 10
            ellipsoid(B, m4 @ Vector((r * 1.12 * math.cos(a), r * 1.12 * math.sin(a), z)), (0.1 * k,) * 3, PAL["iron"], segs=8)
    for side in (-1, 1):                                   # the two lifting handles on top
        pts = [m4 @ Vector((0.32 * side, 0.85 + 0.38 * math.sin(math.pi * i / 6), 0.95 - 0.9 * i / 6)) for i in range(7)]
        tube(B, pts, [0.1 * k] * 7, PAL["bronze_dark"], n=8)
    vent = m4 @ Vector((0, 0.95, 2.05))
    up, back = r3 @ Vector((0, 1, 0)), r3 @ Vector((0, 0, 1))
    pts = [vent, vent + up * 0.5 + back * 0.1, vent + up * 0.85 + back * 0.4, vent + up * 0.95 + back * 0.8]
    tube(B, pts, [0.1, 0.1, 0.09, 0.08], PAL["rope"], n=6)
    ellipsoid(glow, pts[-1], (0.2, 0.2, 0.2), PAL["ember"], segs=10)


# ---------------------------------------------------------------- the body (sculptkit, as the wolves)
CORE_ROWS = [  # torso space: z, middle height, half width, top, bottom
    (-5.6, 4.9, 2.6, 2.4, 1.8), (-4.2, 4.7, 3.8, 3.4, 2.3), (-1.0, 4.6, 4.3, 4.0, 2.5),
    (2.8, 4.5, 4.2, 3.7, 2.4), (5.3, 4.4, 3.3, 2.6, 2.3), (7.4, 4.3, 2.3, 1.4, 1.7),
]
BELLY_LINE = 3.6           # torso space: below this the body is belly
BELLY_SCARS = [((-2.6, 2.3, -2.8), (1.8, 2.2, 0.6)), ((-1.4, 2.2, 0.8), (2.6, 2.3, 3.6)),
               ((2.2, 2.4, -3.6), (3.4, 2.8, -1.0)), ((-3.2, 2.6, 2.2), (-1.0, 2.2, 4.8))]
VOXEL = 0.07
HARDNESS = {"claw": 0.1, "nose": 0.3, "brow": 0.4, "ear": 0.35}
SCALES = {"limb": (0.55, 0.11), "neck": (0.5, 0.08), "head": (0.42, 0.06), "brow": (0.35, 0.05),
          "torso": (0.36, 0.05)}  # tag: cell size, relief (the belly's finer and flatter)


def cells(P, size, seed=0):
    """Worley cells: 0 on the crack between two cells .. 1 well inside one."""
    q = P / size
    base = np.floor(q).astype(np.int64)
    f1 = np.full(len(P), 1e9)
    f2 = np.full(len(P), 1e9)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for dz in (-1, 0, 1):
                c = base + np.array([dx, dy, dz])
                h = np.stack([((c[:, 0] * m1) ^ (c[:, 1] * m2) ^ (c[:, 2] * m3) ^ (seed * 2654435761)) % 1009 / 1009.0
                              for m1, m2, m3 in ((73856093, 19349663, 83492791), (93856093, 29349663, 53492791),
                                                 (23856093, 69349663, 13492791))], axis=1)
                d = np.linalg.norm(q - (c + h), axis=1)
                f2 = np.where(d < f1, f1, np.minimum(f2, d))
                f1 = np.minimum(f1, d)
    return sk.smoothstep(np.clip((f2 - f1) / 0.28, 0, 1))


def scale_hide(S):
    """Carve the hide into plates: each tag's cells raised, the cracks sunk.
    Returns the per-point cell value (for the paint)."""
    N = S.normals()
    inside = np.ones(len(S.P))
    for tag, (size, relief) in SCALES.items():
        m = S.is_tag(tag)
        if not m.any():
            continue
        c = cells(S.P[m], size, seed=len(tag))
        S.P[m] += N[m] * ((c - 0.6) * relief)[:, None]
        inside[m] = c
    S.push()
    return inside


def to_local(M, P):
    Mi = M.inverted()
    R = np.array(Mi.to_3x3())
    return P @ R.T + np.array(Mi.translation)


def seg_dist_np(P, a, b):
    a, b = np.array(a), np.array(b)
    ab = b - a
    t = np.clip(((P - a) @ ab) / max(ab @ ab, 1e-12), 0, 1)
    return np.linalg.norm(P - (a + t[:, None] * ab), axis=1)


def lerp(a, b, w):
    a = np.asarray(a, dtype=np.float64)
    b = np.asarray(b, dtype=np.float64)
    w = np.asarray(w, dtype=np.float64)
    return a + (b - a) * (w[:, None] if w.ndim == 1 else w)


def body_forms(pose):
    """Torso, neck and head as shaped tubes; jowls, a deep jaw, a heavy brow
    over each eye, ears pinned back, a leathery nose; limbs as muscled
    capsules, huge sickle claws; the tail's core."""
    F = Forms()
    T, Hm = pose["T"], pose["H"]
    F.tag = "torso"
    F.tube(Tube([(tuple(T @ Vector((0, cy, z))), rx, top, bot, 2.2) for z, cy, rx, top, bot in CORE_ROWS]), cols=44, step=0.25)
    F.tag = "neck"
    F.tube(Tube(pose["neck"]), cols=36, step=0.2)
    F.tag = "head"
    F.tube(Tube([(tuple(Hm @ Vector((k["cx"], k["cy"], k["cz"]))), k["rx"], k["top"], k["bot"], k["p"]) for k in HEAD.keys]),
           cols=48, step=0.1)
    for side in (-1, 1):
        F.ball(Hm @ Vector((1.7 * side, -0.65, -1.0)), (1.1, 1.05, 1.3))
    F.ball(Hm @ Vector((0, -1.05, -2.7)), (1.35, 1.0, 2.0))
    F.tag = "nose"
    F.ball(Hm @ Vector((0, 0.05, SKULL_Z[1] + 0.05)), (0.46, 0.3, 0.32))
    F.tag = "brow"
    for side in (-1, 1):
        hit, g, a, v = eye_frame(side)
        inner = hit - a * 0.7 + v * 0.26 + g * 0.18       # heavy over the snout end, tapering back and up
        mid = hit + a * 0.05 + v * 0.44 + g * 0.12
        outer = hit + a * 0.75 + v * 0.52
        F.capsule(Hm @ inner, Hm @ mid, 0.44, 0.4, n=14)
        F.capsule(Hm @ mid, Hm @ outer, 0.4, 0.2, n=14)
    F.tag = "ear"
    for side in (-1, 1):
        root, tip = ear_line(side)
        F.spike(Hm @ root, Hm @ tip, 0.62, bend=Hm.to_3x3() @ Vector((0.1 * side, 0.15, 0)), n=16, samples=10,
                squash=0.35, up=Hm.to_3x3() @ Vector((0, 1, 0)), power=1.0, tip_r=0.03)
    F.tag = "limb"
    for limb in pose["limbs"]:
        j = [Vector(p) for p in limb["joints"]]
        r = limb["radii"]
        F.ball(j[0], r[0] * 1.05)
        F.capsule(j[0], j[1], r[0], r[1], n=20)
        F.capsule(j[1], j[2], r[1], r[2], n=20)
        out = j[1] - (j[0] + j[2]) / 2
        out = out.normalized() if out.length > 1e-6 else Vector((1, 0, 0))
        F.ball(j[1].lerp(j[2], 0.3) + out * (r[1] * 0.25), r[1] * 0.95)      # the forearm's or calf's muscle
        if limb.get("boot"):                               # the boot is the foot
            continue
        F.capsule(j[2], j[3], r[2], r[3] * 0.8, n=18)
        d = Vector(limb["paw_dir"]).normalized()
        side, up = perpendicular(d)
        F.ball(j[3], (r[3], r[3] * 0.55, r[3] * 1.1), axes=(tuple(side), tuple(up if up.y > 0 else -up), tuple(d)))
    F.tag = "claw"
    for limb in pose["limbs"]:
        if limb.get("boot"):
            continue
        paw = Vector(limb["joints"][3])
        d = Vector(limb["paw_dir"]).normalized()
        across = Vector((0, 1, 0)).cross(d)
        across = across.normalized() if across.length > 1e-6 else Vector((1, 0, 0))
        curl = Vector(limb["curl"])
        claws = ((-0.6, 3.2, 0.42), (0.0, 3.7, 0.48), (0.6, 3.1, 0.42)) if limb["kind"] == "arm" else \
            ((-0.8, 1.4, 0.3), (-0.27, 1.65, 0.33), (0.27, 1.65, 0.33), (0.8, 1.4, 0.3))
        grip = limb.get("grip", 1.0)
        for off, length, rad in claws:
            length *= grip
            base = paw + d * (limb["radii"][3] * 0.65) + across * off
            tip = base + (d + curl * 0.35).normalized() * length
            F.spike(base, tip, rad, bend=curl * (length * 0.3 / grip), n=10, samples=10, squash=0.7, up=curl, power=1.0,
                    tip_r=0.02)
    F.tag = "tail"
    F.tube(Tube(pose["tail"]), cols=28, step=0.25)
    return F


def detail(S, pose):
    """Eye sockets under the brows, the snarl's folds up the snout's sides,
    the mouth cut deep, nostrils."""
    Hm = pose["H"]
    r3 = Hm.to_3x3()
    for side in (-1, 1):
        hit, g, a, v = eye_frame(side)
        S.dent(tuple(Hm @ hit), (0.7, 0.36, 0.34), tuple(-(r3 @ g)),
               axes=(tuple(r3 @ a), tuple(r3 @ v), tuple(r3 @ g)), mirror=False)
        for t in (0.55, 0.62, 0.69, 0.76):
            th0 = -0.42 if side > 0 else math.pi + 0.42
            th1 = 0.3 if side > 0 else math.pi - 0.3
            S.groove(tuple(Hm @ skull(t, th0)), tuple(Hm @ skull(t - 0.035, th1)), 0.09, 0.09, mirror=False)
        line = [Hm @ p for p in mouth_line(side)]
        for p0, p1 in zip(line, line[1:]):
            S.groove(tuple(p0), tuple(p1), 0.11, 0.18, mirror=False)
    nose = Hm @ Vector((0, 0.05, SKULL_Z[1] + 0.05))
    for side in (-1, 1):
        S.dent(tuple(nose + r3 @ Vector((0.17 * side, -0.04, -0.27))), (0.07, 0.1, 0.1), tuple(r3 @ Vector((0, 0, 1))),
               mirror=False)


def paint(S, pose, hide):
    """Soft colour areas as the wolves: a dark back, warmer sides, lighter
    underneath; the paler, banded, scarred belly (the soft spot); pebbled,
    dusty limbs; a black mask round the eyes, dark lips, bone claws darkening
    to their roots; creases shaded, ridges caught."""
    P = S.P
    n = len(P)
    N = S.blur(S.normals(), 6)
    N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-9
    up = N[:, 1]

    def soft(v, w=0.12):
        return sk.smoothstep(v / w)

    C = lerp(PAL["side"], PAL["back"], soft(up - 0.3, 0.2))
    C = lerp(C, PAL["light"], soft(-up - 0.15, 0.25))

    torso = S.is_tag("torso")
    q = to_local(pose["T"], P)
    C = lerp(C, PAL["belly"], soft(BELLY_LINE + 0.3 - q[:, 1], 0.6) * torso)
    wrinkle = 0.5 + 0.5 * np.sin(q[:, 2] * 5.0 + 1.3 * np.sin(q[:, 0] * 1.7))    # loose skin folds
    C[torso] *= (0.86 + 0.14 * wrinkle[torso])[:, None]
    for a, b in BELLY_SCARS:
        w = S.near_line(tuple(pose["T"] @ Vector(a)), tuple(pose["T"] @ Vector(b)), 0.18, mirror=False)
        C = lerp(C, PAL["scar"], w * torso)

    limb = S.is_tag("limb")
    cells = np.floor(P * 2.3).astype(np.int64)
    h = ((cells[:, 0] * 73856093) ^ (cells[:, 1] * 19349663) ^ (cells[:, 2] * 83492791)) % 1000 / 1000.0
    C[limb] *= (0.86 + 0.24 * h[limb])[:, None]
    C = lerp(C, PAL["dust"], soft(1.7 - P[:, 1], 1.0) * 0.65 * (limb | S.is_tag("claw", "tail")))
    C[S.is_tag("tail")] = PAL["shell"]

    Hm = pose["H"]
    Q = to_local(Hm, P)
    face = S.is_tag("head", "brow", "ear", "nose", "neck")
    C = lerp(C, PAL["mask"], 0.25 * face * soft(Q[:, 1] - 0.2, 0.6))        # darker over the head
    for side in (-1, 1):
        hit, g, a, v = eye_frame(side)
        d = (Q - np.array(hit)) @ np.array([list(a), list(v), list(g)]).T
        r = np.sqrt((d[:, 0] / 0.9) ** 2 + (d[:, 1] / 0.55) ** 2)
        C = lerp(C, PAL["mask"], (1 - soft(r - 1.0, 0.5)) * (d[:, 2] > -0.5) * face)
    dm = np.full(n, 1e9)
    for side in (-1, 1):
        line = mouth_line(side)
        for p0, p1 in zip(line, line[1:]):
            dm = np.minimum(dm, seg_dist_np(Q, p0, p1))
    C = lerp(C, PAL["lip_line"], (1 - soft(dm - 0.22, 0.08)) * face)
    C = lerp(C, PAL["mouth"], (1 - soft(dm - 0.12, 0.05)) * face)
    ear = S.is_tag("ear")
    back = np.array(Hm.to_3x3() @ Vector((0, 0, 1)))
    C[ear] = lerp(C[ear], PAL["ear_in"], soft(-(N[ear] @ back) - 0.1, 0.3))
    C[S.is_tag("nose")] = PAL["nose"]
    claw = S.is_tag("claw")
    C[claw] = lerp(PAL["claw_root"], PAL["claw"], np.clip(S.along[claw], 0, 1) ** 0.7)

    C = S.blur(C, 2)
    C *= (0.62 + 0.38 * hide)[:, None]                         # the cracks between the plates
    C *= (0.76 + 0.24 * soft(up + 0.6, 0.8))[:, None]
    cav = S.cavity(wide=10)
    C *= (1 - 0.38 * np.clip(cav, 0, 1))[:, None]
    C *= (1 + 0.14 * np.clip(-cav, 0, 1))[:, None]
    S.colour = np.clip(C, 0, 255)
    S.rough = np.where(claw, 0.4, 0.82)


def sculpt_body(pose):
    F = body_forms(pose)
    S = Sculpt(F, "Body", VOXEL)
    w = np.ones(len(S.P))
    for tag, value in HARDNESS.items():
        w[S.is_tag(tag)] = value
    S.smooth(10, w, 0.5)
    detail(S, pose)
    S.smooth(2, w * 0.5, 0.5)
    hide = scale_hide(S)
    paint(S, pose, hide)
    S.store_paint()
    log("body sculpted and painted")
    return S.obj


# ---------------------------------------------------------------- limbs' and tail's hard parts
def limb_armour(B, limb):
    """Bone spikes down the outside of each forearm, one off each elbow and knee."""
    j = [Vector(p) for p in limb["joints"]]
    out = j[1] - (j[0] + j[2]) / 2
    out = out.normalized() if out.length > 1e-6 else Vector((1, 0, 0))
    r = limb["radii"][1]
    spike(B, j[1] + out * (r * 0.7), (out - (j[2] - j[1]).normalized() * 0.5).normalized(), 1.6, 0.36, PAL["bone"])
    if limb["kind"] == "arm":
        along = (j[2] - j[1]).normalized()
        side = Vector((limb["side"], 0, 0))
        side = (side - along * side.dot(along)).normalized()
        for f in (0.25, 0.5, 0.75):
            p = j[1].lerp(j[2], f)
            rr = r * (1 - 0.3 * f)
            spike(B, p + side * (rr * 0.8), (side * 0.75 - along * 0.6), 1.5 - 0.3 * f, 0.3, PAL["bone"], bend=-along * 0.2)


TAIL_RINGS = 10
TAIL_ARMOUR_FROM = 0.18    # the first stretch of tail stays inside the body


def tail_rings(build_for, stations):
    """Armour rings down the tail; each into build_for(k), k the tail bone
    (1 = the first span between stations) the ring sits on."""
    lk_st = [(Vector(s[0]), s[1], s[2], s[3]) for s in stations]
    spans = len(stations) - 1
    ts = [TAIL_ARMOUR_FROM + (0.97 - TAIL_ARMOUR_FROM) * k / TAIL_RINGS for k in range(TAIL_RINGS + 1)]
    length = sum((a[0] - b[0]).length for a, b in zip(lk_st, lk_st[1:]))

    def S(t, th):
        p, n, _ = lk.path_surface(lk_st, t, th)
        return p + n * 0.06

    def ref(t, th):
        return lk.station(lk_st, t)[0]

    for k in range(TAIL_RINGS):
        t0, t1 = ts[k] - 0.02, ts[k + 1]

        def feat(t, th, t0=t0, t1=t1, k=k):
            to_back = (t1 - t) * length
            h = 0.16 * smooth01((0.35 - to_back) / 0.35)
            if to_back < 0.11:
                return h, PAL["lip"]
            if (t - t0) * length < 0.2:
                return h, PAL["groove"]
            fb = (th / (2 * math.pi) * 14) % 1.0
            e = min(fb, 1 - fb) * 2 * math.pi * lk.station(lk_st, t)[1] / 14 - 0.05
            if e < 0:
                return h, PAL["groove"]
            return h + 0.1 * smooth01(e / 0.1), shade(PAL["tile"], jitter((k, int(th / (2 * math.pi) * 14)), 0.12))

        mid = lk.station(lk_st, (t0 + t1) / 2)[0]
        bone = 1 + min(range(spans), key=lambda i: seg_dist(mid, lk_st[i][0], lk_st[i + 1][0]))
        slab(build_for(bone), S, ref, t0, t1, 8, 0.0, 2 * math.pi, 56, lambda u, v: feat(u, v)[0], lambda u, v: -0.28,
             lambda u, v: feat(u, v)[1], periodic=True)


def tail_club(B, glow, stations):
    """The tail ends in a spiked bone club, starsteel growing out of it."""
    end = Vector(stations[-1][0])
    d = (end - Vector(stations[-2][0])).normalized()
    c = end + d * 1.2
    ellipsoid(B, c, (1.6, 1.5, 2.1), PAL["tile"], m3=along_dir(d), segs=24)
    t1, t2 = perpendicular(d)
    for k in range(8):
        ang = 2 * math.pi * k / 8
        out = t1 * math.cos(ang) + t2 * math.sin(ang)
        for f in (-0.6, 0.5):
            spike(B, c + d * (f * 1.6) + out * 1.35, (out + d * 0.25 * f).normalized(), 1.5 if f > 0 else 1.1, 0.36, PAL["bone"])
    spike(B, c + d * 1.8, d, 1.7, 0.42, PAL["bone"])
    crystal_cluster(glow, c + t2 * 1.2, t2, 1.4, 21, count=4)


# ---------------------------------------------------------------- what it wears: boots, spurs, a cannonball bandolier
def star(B, centre, normal, radius, colour, points=5, thick=0.1):
    """A tin star facing `normal`, a bullet hole through it."""
    n = Vector(normal).normalized()
    t1, t2 = perpendicular(n)
    ring_f, ring_b = [], []
    for k in range(points * 2):
        a = math.pi / 2 + math.pi * k / points
        r = radius if k % 2 == 0 else radius * 0.42
        p = Vector(centre) + (t1 * math.cos(a) + t2 * math.sin(a)) * r
        ring_f.append(B.v(p + n * thick / 2))
        ring_b.append(B.v(p - n * thick / 2))
    cf, cb = B.v(Vector(centre) + n * (thick / 2 + 0.04)), B.v(Vector(centre) - n * thick / 2)
    m = len(ring_f)
    for k in range(m):
        k1 = (k + 1) % m
        B.face((ring_f[k], ring_f[k1], cf), colour)
        B.face((ring_b[k1], ring_b[k], cb), colour)
        B.face((ring_f[k], ring_b[k], ring_b[k1], ring_f[k1]), colour)
    ellipsoid(B, Vector(centre) + t1 * (radius * 0.18) + n * (thick / 2 + 0.03), (0.08, 0.08, 0.03), PAL["bore"],
              m3=along_dir(n), segs=8)


def build_spur(B, heel, d):
    """A heavy spur on a boot's heel: strap, shank, a big jagged rowel."""
    across = Vector((0, 1, 0)).cross(d).normalized()
    torus(B, heel + d * 0.5 + Vector((0, 0.05, 0)), along_dir(Vector((0, 1, 0.25))), 1.05, 0.12, PAL["strap_edge"],
          n_big=28, n_small=6)
    start = heel - d * 0.45
    end = start - d * 0.75 + Vector((0, -0.08, 0))
    tube(B, [start, end], [0.12, 0.09], PAL["silver"], n=8)
    v0 = B.nv()
    pts_f, pts_b = [], []
    for k in range(20):
        r = 0.7 if k % 2 == 0 else 0.22
        a = 2 * math.pi * k / 20
        pts_f.append(B.v(Vector((r * math.cos(a), r * math.sin(a), 0.06))))
        pts_b.append(B.v(Vector((r * math.cos(a), r * math.sin(a), -0.06))))
    cf, cb = B.v(Vector((0, 0, 0.06))), B.v(Vector((0, 0, -0.06)))
    for k in range(20):
        k1 = (k + 1) % 20
        B.face((pts_f[k], pts_f[k1], cf), PAL["silver"])
        B.face((pts_b[k1], pts_b[k], cb), PAL["silver"])
        B.face((pts_f[k], pts_b[k], pts_b[k1], pts_f[k1]), PAL["silver"])
    B.move(v0, frame4(Matrix((d, Vector((0, 1, 0)), across)).transposed(), end - d * 0.42))


BOOT_HEEL = 0.75           # how high the stacked heel lifts the back of the boot


def build_boot(B, F, limb):
    """A dark leather outlaw boot on a hind foot (user, 2026-12-04: "make the
    boots look cooler ... spikey at the end instead of having his claws poke
    through ... dark leather"): a tall stitched shaft with pull straps and a
    ring of steel studs (into B, it rides the shin), a harness strap and buckle
    over the instep, a stacked heel, a steel toe cap ending in spikes, a spur
    (into F, it rides the foot)."""
    j = [Vector(p) for p in limb["joints"]]
    d = Vector(limb["paw_dir"])
    d.y = 0
    d.normalize()
    across = Vector((0, 1, 0)).cross(d).normalized()
    level = Matrix((across, Vector((0, 1, 0)), d)).transposed()
    ankle = j[2]
    top = j[1].lerp(j[2], 0.12)
    axis = (top - ankle).normalized()
    shaft = (top - ankle).length + 0.35
    rs, rt = limb["radii"][2] * 1.3, limb["radii"][1] * 1.12      # round the ankle, round the calf at the top
    base = ankle - axis * 0.35
    m = frame4(along_dir(axis), base)
    lathe(B, [(0.0, 0.0, "boot_dark"), (0.0, rs, "boot"), (shaft * 0.55, (rs + rt) / 2, "boot"), (shaft - 0.3, rt, "boot_trim"),
              (shaft, rt * 1.06, "boot_trim"), (shaft, rt * 0.85, "torn"), (shaft - 0.5, 0.0, None)], m, PAL["boot"], n=28)
    m3 = m.to_3x3()
    front = math.atan2(d.dot(m3.col[1]), d.dot(m3.col[0]))    # the shaft's front, round its axis
    for k, f in enumerate((0.3, 0.48, 0.66)):                 # stitched swirls up the front
        h = shaft * f
        r = (rs + (rt - rs) * min(h / (shaft * 0.55), 1.0)) * 1.03 if f < 0.55 else rt * 1.03
        pts = [base + m3 @ Vector((r * math.cos(front + a), r * math.sin(front + a), h + 0.2 * math.sin(3 * a + k)))
               for a in (-1.1 + 2.2 * i / 14 for i in range(15))]
        tube(B, pts, [0.05] * len(pts), PAL["stitch"], n=6)
    for s in (-1, 1):                                         # pull straps at the top
        ang = front + s * math.pi / 2
        out = m3 @ Vector((math.cos(ang), math.sin(ang), 0))
        torus(B, base + m3 @ Vector((rt * math.cos(ang), rt * math.sin(ang), shaft + 0.22)), along_dir(out), 0.3, 0.08,
              PAL["boot_trim"], n_big=16, n_small=6)
    for i in range(10):                                    # steel studs round the top of the shaft
        a = 2 * math.pi * i / 10
        out = m3 @ Vector((math.cos(a), math.sin(a), 0))
        spike(B, base + m3 @ Vector((rt * 1.05 * math.cos(a), rt * 1.05 * math.sin(a), shaft - 0.15)), out, 0.45, 0.13,
              PAL["steel"])
    heel = Vector((ankle.x, 0.0, ankle.z)) - d * 0.75
    f0 = F.nf()
    lk.path_loft(F.bm, [(heel + Vector((0, BOOT_HEEL + 0.62, 0)), 1.0, 0.68, 0.6),
                        (heel + d * 1.1 + Vector((0, BOOT_HEEL + 0.5, 0)), 1.1, 0.82, 0.58),
                        (heel + d * 2.5 + Vector((0, 0.72, 0)), 1.04, 0.56, 0.5), (heel + d * 3.6 + Vector((0, 0.5, 0)), 0.7, 0.4, 0.36),
                        (heel + d * 4.6 + Vector((0, 0.56, 0)), 0.18, 0.14, 0.14)], n=22, rings_per_station=4)
    F.paint(f0, PAL["boot"])
    f0 = F.nf()
    lk.path_loft(F.bm, [(heel + d * 2.0 + Vector((0, 0.36, 0)), 1.0, 0.08, 0.08), (heel + d * 2.6 + Vector((0, 0.2, 0)), 1.06, 0.08, 0.08),
                        (heel + d * 3.6 + Vector((0, 0.12, 0)), 0.74, 0.08, 0.08), (heel + d * 4.55 + Vector((0, 0.22, 0)), 0.2, 0.06, 0.06)],
                    n=16, rings_per_station=3)
    F.paint(f0, PAL["sole"])
    box(F, frame4(level, heel + d * 0.22 + Vector((0, BOOT_HEEL - 0.18, 0))), (1.25, 0.36, 1.05), PAL["boot_dark"])   # the stacked heel
    box(F, frame4(level, heel + d * 0.3 + Vector((0, (BOOT_HEEL - 0.36) / 2, 0))), (1.0, BOOT_HEEL - 0.36, 0.85), PAL["sole"])
    up = Vector((0, 1, 0))
    f0 = F.nf()                                            # the steel toe cap, over the last of the toe
    lk.path_loft(F.bm, [(heel + d * 3.3 + Vector((0, 0.55, 0)), 0.84, 0.48, 0.42), (heel + d * 4.0 + Vector((0, 0.5, 0)), 0.6, 0.36, 0.32),
                        (heel + d * 4.78 + Vector((0, 0.58, 0)), 0.16, 0.12, 0.12)], n=20, rings_per_station=4)
    F.paint(f0, PAL["steel"])
    tip = heel + d * 4.55 + Vector((0, 0.58, 0))
    spike(F, tip, d + up * 0.12, 1.45, 0.22, PAL["steel"])                         # spikes off the end of the toe
    for s in (-1, 1):
        spike(F, heel + d * 3.95 + across * (0.48 * s) + Vector((0, 0.5, 0)), d + across * (0.9 * s) + up * 0.15, 1.0, 0.18,
              PAL["steel"])
        spike(F, heel + d * 3.65 + across * (0.22 * s) + Vector((0, 0.86, 0)), d * 0.45 + up, 0.6, 0.15, PAL["steel"])
    outer = across if across.x * limb["side"] > 0 else -across
    strap = heel + d * 1.45 + Vector((0, BOOT_HEEL + 0.42, 0))    # a harness strap over the instep, buckled outside
    v0 = F.nv()
    torus(F, Vector((0, 0, 0)), Matrix.Identity(3), 1.0, 0.11, PAL["boot_trim"], n_big=32, n_small=6)
    F.move(v0, frame4(level, strap) @ Matrix.Diagonal((1.17, 0.86, 1.0, 1.0)))
    box(F, frame4(level, strap + outer * 1.2), (0.14, 0.55, 0.45), PAL["steel"])
    build_spur(F, heel + Vector((0, BOOT_HEEL + 0.55, 0)), d)


CORE_TUBE = Tube([((0.0, cy, z), rx, top, bot, 2.2) for z, cy, rx, top, bot in CORE_ROWS])
_CORE_U_SIGN = 1 if CORE_TUBE.point(0.5, 0.25).x > 0 else -1


def core_at(z, th, off=0.0):
    """Torso space: a point on the soft body round z (th: 0 = its right,
    -pi/2 = the belly) and its outward normal."""
    lo, hi = 0.0, 1.0
    for _ in range(30):                                    # the tube's t whose centre is at z
        mid = (lo + hi) / 2
        lo, hi = (mid, hi) if CORE_TUBE.centre(mid).z < z else (lo, mid)
    t = (lo + hi) / 2
    u = (_CORE_U_SIGN * (math.pi / 2 - th) / (2 * math.pi)) % 1.0
    n = CORE_TUBE.normal(t, u)
    return CORE_TUBE.point(t, u) + n * off, n


def ribbon(B, pts, across, width, thick, colour, edge):
    """A strap through pts [(point, outward)], across[i] its width."""
    rows = [[B.v(p - a * width / 2), B.v(p + a * width / 2), B.v(p + n * thick + a * width / 2), B.v(p + n * thick - a * width / 2)]
            for (p, n), a in zip(pts, across)]
    for a, b in zip(rows, rows[1:]):
        B.face((a[3], a[2], b[2], b[3]), colour)
        B.face((a[0], b[0], b[1], a[1]), edge)
        B.face((a[1], b[1], b[2], a[2]), edge)
        B.face((a[0], a[3], b[3], b[0]), edge)
    for r in (rows[0], rows[-1]):
        B.face(r, edge)


BANDOLIER = (-4.0, 3.4)        # torso z it runs between: left shoulder to right hip
BANDOLIER_W, BANDOLIER_T = 1.15, 0.2


def build_bandolier(B):
    """Torso space. A heavy strap across the chest carrying cannonballs in
    leather cups, two tin stars pinned on it, taken off lawmen."""
    n_pts = 36
    pts = [core_at(BANDOLIER[0] + (BANDOLIER[1] - BANDOLIER[0]) * i / n_pts,
                   -math.pi + 0.75 + (math.pi - 1.5) * i / n_pts, 0.3) for i in range(n_pts + 1)]
    across = []
    for i, (p, n) in enumerate(pts):
        tan = pts[min(i + 1, n_pts)][0] - pts[max(i - 1, 0)][0]
        across.append(n.cross(tan).normalized())
    ribbon(B, pts, across, BANDOLIER_W, BANDOLIER_T, PAL["strap"], PAL["strap_edge"])
    for i in range(7, n_pts - 4, 5):
        p, n = pts[i]
        ellipsoid(B, p + n * (BANDOLIER_T + 0.36), (0.5, 0.5, 0.5), PAL["iron"], segs=14)
        torus(B, p + n * (BANDOLIER_T + 0.12), along_dir(n), 0.44, 0.13, PAL["strap_edge"], n_big=18, n_small=6)
    for i in (4, 10):
        p, n = pts[i]
        star(B, p + n * (BANDOLIER_T + 0.06) + across[i] * 0.05, n, 0.55, PAL["silver"])


# ---------------------------------------------------------------- the threat pose
UPRIGHT = math.radians(50)        # the torso reared up from lying flat: hunched, leaning in
HIP = Vector((0, 4.5, 4.6))       # torso space: the hip line
HIP_AT = Vector((0, 6.0, 2.0))    # where the hips stand
CHEST_AT = Vector((0, 4.4, -3.6))  # torso space: the shoulders, where the spine ends
SPINE_BONES = ("Hips", "Spine", "Chest")   # the torso, hips to shoulders in three equal spans, so it bends
SHELL_PIECES = {"Hips": "ShellRear", "Spine": "ShellMid", "Chest": "ShellFront"}   # the shell rides them


def spine_bone(z):
    """The spine bone over torso-space z (+z toward the tail)."""
    u = (HIP.z - z) / (HIP.z - CHEST_AT.z)
    return SPINE_BONES[0] if u < 1 / 3 else SPINE_BONES[1] if u < 2 / 3 else SPINE_BONES[2]


def threat_pose():
    T = Matrix.Translation(HIP_AT) @ Matrix.Rotation(UPRIGHT, 4, "X") @ Matrix.Translation(-HIP)
    exit_ = T @ Vector((0, 5.2, -5.6))
    J = exit_ + Vector((0, -1.4, -2.3))          # the head thrust forward and down out from under the shell
    Hm = (Matrix.Translation(J) @ Matrix.Rotation(math.radians(-9), 4, "Y") @ Matrix.Rotation(math.radians(-10), 4, "X")
          @ Matrix.Rotation(math.radians(4), 4, "Z"))
    neck = [(tuple(T @ Vector((0, 5.0, -3.4))), 2.5, 2.4, 2.4), (tuple(exit_), 2.35, 2.25, 2.3),
            (tuple(Hm @ Vector((0, 0.1, 1.4))), 2.2, 2.0, 2.1), (tuple(Hm @ Vector((0, 0.1, 0.2))), 2.05, 1.85, 1.95)]
    sl, sr = T @ Vector((-3.0, 4.4, -3.6)), T @ Vector((3.0, 4.4, -3.6))
    cannon = (Matrix.Translation((7.4, 9.2, -4.6)) @ Matrix.Rotation(math.radians(6), 4, "Y")   # against the right flank
              @ Matrix.Rotation(math.radians(-6), 4, "X"))
    limbs = [
        {"kind": "arm", "side": -1, "radii": (1.6, 1.25, 0.92, 1.25),  # planted: the sickle claws dug in
         "joints": [sl, Vector((-6.0, 7.8, -4.4)), Vector((-5.4, 3.0, -7.0)), Vector((-5.2, 1.9, -8.4))],
         "paw_dir": (0.08, -0.25, -1), "curl": (0, -1, 0)},
        {"kind": "arm", "side": 1, "radii": (1.6, 1.25, 0.92, 1.25),   # over the barrel, the claws hooked under it
         "joints": [sr, Vector((9.0, 12.1, -1.8)), Vector((10.0, 8.9, -5.6)), Vector((9.0, 7.3, -6.8))],
         "paw_dir": (-0.8, -0.4, -0.45), "curl": (0, 1, 0), "grip": 0.75},
    ]
    for side in (-1, 1):
        limbs.append({"kind": "leg", "side": side, "radii": (2.15, 1.55, 1.05, 1.35),
                      "joints": [T @ Vector((3.2 * side, 4.5, 4.6)), Vector((4.4 * side, 3.4, -0.6)),
                                 Vector((4.2 * side, 1.35, 1.3)), Vector((4.3 * side, 0.7, -0.4))],
                      "paw_dir": (0.1 * side, -0.25, -1), "curl": (0, -1, 0), "boot": True})
    tail = [(tuple(T @ Vector((0, 4.25, 6.0))), 2.0, 2.0, 2.0, 2.0), ((0, 3.4, 4.8), 1.7, 1.7, 1.7, 2.0),   # out behind the legs
            ((0, 2.2, 6.8), 1.3, 1.3, 1.3, 2.0), ((0, 1.5, 9.2), 1.0, 1.0, 1.0, 2.0),
            ((0, 1.4, 11.4), 0.8, 0.8, 0.8, 2.0), ((0, 1.7, 13.0), 0.65, 0.65, 0.65, 2.0)]
    return {"name": "threat", "T": T, "H": Hm, "neck": neck, "limbs": limbs, "tail": tail, "cannon": cannon}


# ---------------------------------------------------------------- pieces: each one MeshPart in game, riding one bone
KIND_SHARP = {"armour": 50, "dress": 50, "cannon": 40, "glow": 30, "eye": 30, "ember": 30}
GLOWING = ("glow", "eye", "ember")     # Neon in game, coloured by role: they ship without colours


def side_tag(limb):
    return "L" if limb["side"] < 0 else "R"    # the beast faces -z, so its left is -x


class Pieces:
    """Named Builds, each one MeshPart in game riding one bone (None: not on
    the rig, the ball). kind: how it is coloured (KIND_SHARP)."""

    def __init__(self):
        self.builds, self.spec = {}, {}

    def __call__(self, name, bone, kind):
        if name not in self.builds:
            self.builds[name] = Build()
            self.spec[name] = (bone, kind)
        if self.spec[name] != (bone, kind):
            raise ValueError(f"piece {name} is {self.spec[name]}, asked for as {(bone, kind)}")
        return self.builds[name]

    def finish(self):
        objs = []
        for name, B in self.builds.items():
            bone, kind = self.spec[name]
            o = B.finish(name, sharp=KIND_SHARP[kind])
            o["bone"], o["kind"] = bone or "", kind
            objs.append(o)
        return objs


def build_threat(pose):
    """The standing beast: [the sculpted Body] + its pieces. Sets
    pose["shell_plates"]: each shell piece's first vertices that are the
    plates alone (the shell's hitbox leaves out the horns and spikes)."""
    P = Pieces()
    mp = StandMap()
    T, Hm = pose["T"], pose["H"]

    def shell_for(z):
        bone = spine_bone(z)
        return P(SHELL_PIECES[bone], bone, "armour")

    for bone in SPINE_BONES:
        P(SHELL_PIECES[bone], bone, "armour")   # made in spine order, so they list that way
    build_shell(None, mp, shell_for)
    plates = {name: P(name, bone, "armour").nv() for bone, name in SHELL_PIECES.items()}
    shell_spikes(shell_for(Z_FRONT), mp)
    shell_horns(None, mp, shell_for)
    for bone, name in SHELL_PIECES.items():
        P(name, bone, "armour").move(0, T)
    crystal_bone = {k: spine_bone(z) for k, (z, _, _, _) in enumerate(CRYSTALS, 1)}
    shell_crystals(lambda k: P(f"Crystal{k}", crystal_bone[k], "glow"), mp)
    for k in range(1, len(CRYSTALS) + 1):
        P(f"Crystal{k}", crystal_bone[k], "glow").move(0, T)
    plate = P("HeadPlate", "Head", "armour")
    head_shield(plate, Hm)
    head_hard(plate, P("Eyes", "Head", "eye"), Hm, jaw=P("JawPlate", "Jaw", "armour"))
    for limb in pose["limbs"]:
        s = side_tag(limb)
        if limb["kind"] == "arm":
            limb_armour(P(f"ArmSpikes{s}", f"Forearm{s}", "armour"), limb)
        else:
            limb_armour(P(f"KneeSpike{s}", f"Shin{s}", "armour"), limb)
            build_boot(P(f"BootShaft{s}", f"Shin{s}", "dress"), P(f"Boot{s}", f"Foot{s}", "dress"), limb)
    tail_rings(lambda k: P(f"TailArmour{k}", f"Tail{k}", "armour"), pose["tail"])
    last = f"Tail{len(pose['tail']) - 1}"
    tail_club(P("TailClub", last, "armour"), P("TailCrystals", last, "glow"), pose["tail"])
    band = P("Bandolier", "Chest", "dress")
    build_bandolier(band)
    band.move(0, T)
    build_hat(P("Hat", "Head", "dress"), Hm)
    corner = skull(CIGAR_T, CIGAR_TH)
    cigar(P("Cigar", "Head", "dress"), P("Ember", "Head", "ember"),
          Hm @ frame4(along_dir(CIGAR_DIR), corner - Vector((0.6, 0, 0))))
    build_cannon(P("Cannon", "Chest", "cannon"), P("Spark", "Chest", "ember"), pose["cannon"])
    pose["shell_plates"] = plates
    return [sculpt_body(pose)] + P.finish()


# ---------------------------------------------------------------- the ball
def build_ball():
    """Curled for rolling: the shell wraps round into a ball, starsteel and
    horns bursting out of it; the head shield and tail plug the gap. Nothing
    else shows: no eyes, no cigar, no cannon."""
    parts = Pieces()
    hard = parts("Ball", None, "armour")
    mp = BallMap()
    build_shell(hard, mp)
    shell_horns(hard, mp)
    shell_crystals(lambda k: parts(f"BallCrystal{k}", None, "glow"), mp)
    ellipsoid(hard, BALL_C, (BALL_R - 0.35,) * 3, PAL["back"], segs=40)
    gap0 = BALL_FRONT + math.radians(2)
    gap1 = BALL_FRONT + (2 * math.pi - BALL_SPAN) + math.radians(2)
    head_end = gap0 + (gap1 - gap0) * 0.52

    def S(a, lam):
        return BALL_C + ball_dir(a, lam) * (BALL_R + 0.02)

    def ref(a, lam):
        return BALL_C

    def head_feat(a, lam):
        aa, bb = (a - gap0) * BALL_R, lam * BALL_R
        edge = min((a - gap0) * BALL_R, (head_end - a) * BALL_R, (BALL_LAT - abs(lam)) * BALL_R)
        h = 0.08 * smooth01(1 - edge / 0.35)
        if edge < 0.14:
            return h, PAL["lip"]
        e, key = tile_at(aa, bb + 0.25, 0.55, 0.5, True, 0.09)
        if e < 0:
            return h, PAL["groove"]
        return h + 0.09 * smooth01(e / 0.1), shade(PAL["tile"], jitter(key, 0.1))

    slab(hard, S, ref, gap0 - 0.03, head_end, 30, -BALL_LAT, BALL_LAT, 70, lambda u, v: head_feat(u, v)[0],
         lambda u, v: -0.3, lambda u, v: head_feat(u, v)[1])

    def tail_feat(a, lam):
        aa = (a - head_end) * BALL_R
        ring = (aa / 0.75) % 1.0
        h = 0.12 * smooth01((ring - 0.6) / 0.4)
        if ring > 0.86:
            return h, PAL["lip"]
        if ring < 0.12:
            return h, PAL["groove"]
        return h, shade(PAL["tile"], jitter((int(aa / 0.75), int(lam * 9)), 0.1))

    slab(hard, S, ref, head_end - 0.02, gap1 + 0.05, 34, -BALL_LAT, BALL_LAT, 70, lambda u, v: tail_feat(u, v)[0],
         lambda u, v: -0.3, lambda u, v: tail_feat(u, v)[1])
    for side in (-1, 1):
        def P(lam, psi, side=side):
            return BALL_C + Vector((side * math.sin(lam), math.cos(lam) * math.cos(psi), math.cos(lam) * math.sin(psi))) * (BALL_R + 0.03)

        def cap_feat(lam, psi):
            a = (math.pi / 2 - lam) * BALL_R
            to_rim = (math.pi / 2 - BALL_LAT + 0.05 - (math.pi / 2 - lam)) * BALL_R
            h = 0.1 * smooth01(1 - to_rim / 0.4)
            if to_rim < 0.16:
                return h, PAL["lip"]
            ring = int(a / 0.75)
            fa = (a / 0.75) % 1.0
            spokes = 6 + 4 * ring
            fb = (psi / (2 * math.pi) * spokes + 0.5 * (ring % 2)) % 1.0
            e = min(min(fa, 1 - fa) * 0.75, min(fb, 1 - fb) * 2 * math.pi * max(a, 0.3) / spokes) - 0.05
            if e < 0:
                return h, PAL["groove"]
            return h + 0.1 * (1 - (1 - min(e / 0.25, 1.0)) ** 2), shade(PAL["tile"], jitter((ring, int(fb * 100)), 0.1))

        slab(hard, P, ref, math.pi / 2 - 0.02, BALL_LAT - 0.05, 26, 0.0, 2 * math.pi, 90, lambda u, v: cap_feat(u, v)[0],
             lambda u, v: -0.3, lambda u, v: cap_feat(u, v)[1], periodic=True)
        spike(hard, BALL_C + Vector((side * (BALL_R - 0.2), 0, 0)), (side, 0, 0), 1.4, 0.5, PAL["bone"])
    return parts.finish()


# ---------------------------------------------------------------- review renders (Cycles, as the wolves)
def figure():
    """A player-sized stand-in (about 5.2 studs tall) for scale."""
    B = Build()
    c = PAL["figure"]
    for x, y, size in ((-0.5, 1.0, (0.95, 2.0, 0.95)), (0.5, 1.0, (0.95, 2.0, 0.95)), (0, 3.0, (2.0, 2.0, 1.0)),
                       (-1.5, 3.0, (0.95, 2.0, 0.95)), (1.5, 3.0, (0.95, 2.0, 0.95))):
        box(B, frame4(Matrix.Identity(3), (x, y, 0)), size, c)
    ellipsoid(B, (0, 4.6, 0), (0.62, 0.6, 0.62), c, segs=14)
    return B.finish("Figure", sharp=40)


def face_material(name, roughness, metallic=0.0, emission=0.0):
    """The pieces' per-face colour (`Col`), as the game will colour them."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    a = nt.nodes.new("ShaderNodeAttribute")
    a.attribute_name = "Col"
    nt.links.new(a.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if emission:
        nt.links.new(a.outputs["Color"], bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = emission
    return m


def piece_materials():
    """Per kind: the face colours (`Col`) as the game will show them."""
    glow = face_material("Starsteel", 0.2, emission=1.6)
    return {"armour": face_material("Armour", 0.55, 0.15), "dress": face_material("Dress", 0.7),
            "cannon": face_material("CannonBronze", 0.38, 0.6), "glow": glow, "eye": glow, "ember": glow}


def to_linear(objs):
    """The pieces store sRGB; Blender renders linear."""
    for ob in objs:
        attr = ob.data.color_attributes.get("Col")
        arr = np.zeros(len(attr.data) * 4, dtype=np.float32)
        attr.data.foreach_get("color", arr)
        rgb = arr.reshape(-1, 4)
        c = rgb[:, :3]
        rgb[:, :3] = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
        attr.data.foreach_set("color", arr)


def render(sets, poses):
    sk.studio(ground=PAL["ground"], samples=12 if FAST else 40, size=(960, 540) if FAST else (1280, 720))
    mats = piece_materials()
    body_mat = sk.vertex_material()
    fig = figure()
    pieces = [fig]
    fig.data.materials.append(face_material("Figure", 0.6))
    for objs in sets.values():
        for o in objs:
            o.data.materials.clear()
            if "kind" in o:
                o.data.materials.append(mats[o["kind"]])
                pieces.append(o)
            else:
                o.data.materials.append(body_mat)
    to_linear(pieces)
    fig.hide_render = True

    def show(name):
        for key, objs in sets.items():
            for o in objs:
                o.hide_render = key != name

    def shot(name, loc, look, lens=35):
        sk.shot(os.path.join(OUT, f"armadillo_{name}.png"), tuple(loc), tuple(look), lens)

    if "threat" in sets:
        show("threat")
        Hm = poses["threat"]["H"]
        shot("threat_hero", (23, 9, -31), (0, 8.5, -3), 30)
        shot("threat_low", (13, 2.0, -25), (0, 9.5, -4), 28)
        shot("threat_front", (1.5, 8, -42), (0, 8.5, -3), 32)
        shot("threat_side", (40, 9, -3), (0, 8, 0.5), 32)
        shot("threat_back", (-24, 15, 30), (0, 7, 2), 30)
        head = Hm @ Vector((0, 0.3, -2.6))
        r = Hm.to_3x3()
        shot("face_34", head + r @ Vector((5.5, 1.4, -7.5)), head, 40)
        shot("face_front", head + r @ Vector((0.5, 0.9, -10.0)), head, 40)
        shot("face_side", head + r @ Vector((10.0, 0.6, -1.0)), head, 40)
        shot("boots", (11, 2.6, -10), (4.2, 1.0, -1.2), 35)
        shot("cannon_arm", (19, 12, -16), (7.5, 9.5, -5.0), 35)
        fig.hide_render = False
        fig.location = lk.to_blender((-10.0, 0, -11.0))
        shot("scale", (16, 9, -42), (-3, 8.5, -4), 30)
        fig.hide_render = True
    if "ball" in sets:
        show("ball")
        shot("ball_34", (14, 8, -16), (0, 5.6, 0), 32)
        shot("ball_front", (3, 3.2, -20), (0, 4.8, 0), 32)
        shot("ball_side", (24, 6.5, 0.5), (0, 5.8, 0), 32)
    print("rendered")


# ---------------------------------------------------------------- the game copy: rig, bakes, the glb and its Luau table
REPO = os.path.normpath(os.path.join(HERE, "..", ".."))
GLB = os.path.join(REPO, "art", "monsters", "Armadillo.glb")
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "ArmadilloMesh.luau")
MAX_TRIS = 20000             # Roblox: per mesh
STAND_BUDGET = 90000         # every standing mesh together
BODY_TRIS = 16000
BAKED_TRIS = 18000           # the ball: thinned, its face colours baked to a map
SHELL_TRIS = 6000            # each of the shell's three pieces, the same: together the old single shell's budget
TEX = 1024
BODY_CAGE, HARD_CAGE = 0.06, 0.12    # bake ray reach: thinning a spiky hard piece moves its surface further
FACE_TEXELS = 1.6            # the face gets this much more of the body's map
PAW_REACH = 2.0              # an arm's Paw bone runs on past the wrist toward the claw tips
LIMB_BONES = {"arm": ("UpperArm", "Forearm", "Paw"), "leg": ("Thigh", "Shin", "Foot")}
REACH = {"Hips": 4.3, "Spine": 4.3, "Chest": 4.5, "Neck": 2.3, "Head": 2.2, "Jaw": 1.2, "UpperArm": 1.7, "Forearm": 1.3,
         "Paw": 1.2, "Thigh": 2.1, "Shin": 1.5, "Foot": 1.2}
TAIL_REACH = (2.0, 1.7, 1.3, 1.0, 0.8)
HEAD_BOX = ((-3.2, 3.2), (-3.6, 3.6), (-6.8, -0.3))    # head space: skin in here is all Head, so the face never smears
THIN_TO = {"HeadPlate": 6500, "JawPlate": 2500, "TailArmour": 3000}   # painted pieces thinned (face colours kept) to fit STAND_BUDGET
CRYSTAL_HIT = 0.5            # a cluster's hit radius, per unit of its size
PREVIEW = dict(samples=16, size=(960, 540))
JAW_PREVIEW_OPEN = math.radians(30)   # the jaw opened this far in the preview (its sign checked by eye)


def jaw_hinge(Hm):
    """Where the jaw turns: the mouth line's back corners, between them."""
    return Hm @ ((mouth_line(-1)[0] + mouth_line(1)[0]) / 2)


def jaw_chin(Hm):
    return Hm @ skull(MOUTH_T[1], -math.pi / 2)


def mouth_heights():
    """Head space: the mouth line's (z, y) from the hinge forward, both sides between them."""
    return [(float(p.z), float(p.y)) for p in ((a + b) / 2 for a, b in zip(mouth_line(-1), mouth_line(1)))]


def rig_bones(pose):
    """[(name, head, tail, parent)], Roblox axes, parents first. The torso is
    Hips, Spine and Chest in three equal spans, so it can bend; the jaw turns
    on the Head."""
    T, Hm = pose["T"], pose["H"]
    J = Hm.to_translation()
    hips, chest = HIP_AT.copy(), T @ CHEST_AT
    a, b = hips.lerp(chest, 1 / 3), hips.lerp(chest, 2 / 3)
    bones = [("Hips", hips, a, None), ("Spine", a, b, "Hips"), ("Chest", b, chest, "Spine"),
             ("Neck", T @ Vector((0, 5.0, -3.4)), J, "Chest"),
             ("Head", J, Hm @ Vector((0, 0, -5.0)), "Neck"),
             ("Jaw", jaw_hinge(Hm), jaw_chin(Hm), "Head")]
    for limb in pose["limbs"]:
        s = side_tag(limb)
        j = [Vector(p) for p in limb["joints"]]
        upper, lower, end = (f"{b}{s}" for b in LIMB_BONES[limb["kind"]])
        tip = j[3] + Vector(limb["paw_dir"]).normalized() * PAW_REACH if limb["kind"] == "arm" else j[3]
        root = "Chest" if limb["kind"] == "arm" else "Hips"
        bones += [(upper, j[0], j[1], root), (lower, j[1], j[2], upper), (end, j[2], tip, lower)]
    centres = [Vector(s[0]) for s in pose["tail"]]
    for k in range(1, len(centres)):
        bones.append((f"Tail{k}", centres[k - 1], centres[k], "Hips" if k == 1 else f"Tail{k - 1}"))
    return bones


def bone_reach(name):
    if name.startswith("Tail"):
        return TAIL_REACH[int(name[4:]) - 1]
    return REACH[name] if name in REACH else REACH[name[:-1]]


def build_rig(bones):
    joints, rows = {}, []
    for name, head, tail, parent in bones:
        joints[name + ">head"], joints[name + ">tail"] = tuple(head), tuple(tail)
        rows.append((name, name + ">head", name + ">tail", parent))
    return lk.armature("Rig", rows, joints)


def skin(body, rig, bones, pose):
    names = [b[0] for b in bones]
    chains = [[f"{b}{s}" for b in LIMB_BONES[kind]] for kind in LIMB_BONES for s in "LR"]
    chains.append([n for n in names if n.startswith("Tail")])
    chains.append([*SPINE_BONES, "Neck", "Head"])
    unweighted = lk.weigh_by_distance(body, rig, {n: bone_reach(n) for n in names}, chains=chains)
    if unweighted:
        raise RuntimeError(f"Body: {unweighted} unweighted vertices")
    # The face is the Head's alone, so it never smears; of it, the lower
    # jaw (below the mouth line, ahead of the hinge) is the Jaw's.
    to_head = pose["H"].inverted()
    hinge_z = float((to_head @ jaw_hinge(pose["H"])).z)
    line = mouth_heights()

    def below_mouth(p):
        if p.z > hinge_z:
            return False
        for (z0, y0), (z1, y1) in zip(line, line[1:]):
            if z1 <= p.z <= z0:
                return p.y < y0 + (y1 - y0) * (p.z - z0) / (z1 - z0)
        return p.y < line[-1][1]

    head = body.vertex_groups["Head"]
    jaw = body.vertex_groups.get("Jaw") or body.vertex_groups.new(name="Jaw")
    held = lower = 0
    for v in body.data.vertices:
        p = to_head @ Vector(lk.to_roblox(v.co))
        if all(lo <= c <= hi for c, (lo, hi) in zip(p, HEAD_BOX)):
            owner = jaw if below_mouth(p) else head
            for g in list(v.groups):
                if g.group != owner.index:
                    body.vertex_groups[g.group].remove([v.index])
            owner.add([v.index], 1.0, "REPLACE")
            held += 1
            lower += owner is jaw
    log(f"Body: {held} face vertices held to Head alone, {lower} of them the lower jaw's (Jaw)")


def dominant_bones(body):
    names = {g.index: g.name for g in body.vertex_groups}
    return [names[max(v.groups, key=lambda e: e.weight).group] for v in body.data.vertices]


def points_of(obj, first=None):
    vs = obj.data.vertices
    n = len(vs) if first is None else first
    return np.array([lk.to_roblox(vs[i].co) for i in range(n)])


def bake_hard(high, name, tris=BAKED_TRIS):
    """A face-coloured piece thinned to `tris`, its colours baked to a map."""
    to_linear([high])                                    # Col is stored sRGB; the bake reads it as linear
    low = sk.lowpoly(high, name, tris)
    sk.unwrap(low)
    sk.bake(high, low, TEX, OUT, f"Armadillo_{name}", extrusion=HARD_CAGE, material=sk.toon_material(f"{name}Toon"),
            colour_only=True)
    low["baked"] = True
    high.hide_render = True
    high.hide_set(True)
    return low


def bake_body(high, pose):
    low = sk.lowpoly(high, "Body", BODY_TRIS)
    to_head = pose["H"].inverted()
    face = ((HEAD_BOX[0][0], HEAD_BOX[0][1]), (HEAD_BOX[1][0], HEAD_BOX[1][1]), (HEAD_BOX[2][0], HEAD_BOX[2][1] + 1.5))

    def boost(pt):
        p = to_head @ Vector(pt)
        return FACE_TEXELS if all(lo <= c <= hi for c, (lo, hi) in zip(p, face)) else 1.0

    sk.unwrap(low, boost)
    sk.bake(high, low, TEX, OUT, "Armadillo_Body", extrusion=BODY_CAGE, material=sk.toon_material(), colour_only=True)
    high.hide_render = True
    high.hide_set(True)
    return low


def frame_back(back, up=Vector((0, 1, 0))):
    """Rotation, columns right, up, back (a Roblox CFrame's), its back along `back`."""
    b = Vector(back).normalized()
    r = Vector(up).cross(b)
    r = (r if r.length > 1e-6 else Vector((1, 0, 0)).cross(b)).normalized()
    return Matrix((r, b.cross(r).normalized(), b)).transposed()


def frame_up(up, back=Vector((0, 0, 1))):
    """Rotation, columns right, up, back, its up along `up`."""
    u = Vector(up).normalized()
    r = u.cross(Vector(back)).normalized()
    return Matrix((r, u, r.cross(u).normalized())).transposed()


def box_round(points, R):
    """The box round points (N x 3) with the axes of R: (centre, R, size)."""
    local = points @ np.array(R)
    lo, hi = local.min(axis=0), local.max(axis=0)
    return R @ Vector(tuple(map(float, (lo + hi) / 2))), R, Vector(tuple(map(float, hi - lo)))


def hitboxes(pose, body, by_name, shell_highs):
    """`shell_highs`: the shell's three pieces as built (before thinning), by name."""
    T, Hm = pose["T"], pose["H"]
    P = points_of(body)
    owner = np.array(dominant_bones(body))

    def skin_of(*bones):
        return P[np.isin(owner, list(bones))]

    def with_pieces(pts, *names):
        return np.concatenate([pts] + [points_of(by_name[n]) for n in names])

    torso_local = (P - np.array(T.translation)) @ np.array(T.to_3x3())
    belly = P[np.isin(owner, SPINE_BONES) & (torso_local[:, 1] < BELLY_LINE)]
    plates = np.concatenate([points_of(high, pose["shell_plates"][name]) for name, high in shell_highs.items()])
    boxes = {"Shell": box_round(plates, T.to_3x3()),
             "Belly": box_round(belly, T.to_3x3()),
             "Head": box_round(with_pieces(skin_of("Head", "Jaw"), "HeadPlate", "JawPlate"), Hm.to_3x3())}
    for limb in pose["limbs"]:
        s = side_tag(limb)
        j = [Vector(p) for p in limb["joints"]]
        bones = [f"{b}{s}" for b in LIMB_BONES[limb["kind"]]]
        if limb["kind"] == "arm":
            boxes[f"Arm{s}"] = box_round(with_pieces(skin_of(*bones), f"ArmSpikes{s}"), frame_up(j[0] - j[2]))
        else:
            boxes[f"Leg{s}"] = box_round(with_pieces(skin_of(*bones), f"KneeSpike{s}", f"BootShaft{s}", f"Boot{s}"),
                                         frame_up(j[0] - j[2]))
    spans = len(pose["tail"]) - 1
    rings = [n for n in by_name if n.startswith("TailArmour")]     # the first span's armour is inside the body
    tail = with_pieces(skin_of(*(f"Tail{k}" for k in range(1, spans + 1))), "TailClub", "TailCrystals", *rings)
    boxes["Tail"] = box_round(tail, frame_back(Vector(pose["tail"][-1][0]) - Vector(pose["tail"][0][0])))
    return boxes


def crystal_rows(pose):
    stand, ball = StandMap(), BallMap()
    rows = []
    for k, (z, phi, size, _) in enumerate(CRYSTALS, 1):
        p, n = surface_at(stand, z, phi)
        q, m = surface_at(ball, z, phi)
        rows.append({"piece": f"Crystal{k}", "ballPiece": f"BallCrystal{k}", "stand": pose["T"] @ (p + n * (size * 0.3)),
                     "ball": q + m * (size * 0.3), "radius": size * CRYSTAL_HIT})
    return rows


def thin(objs):
    for o in objs:
        cap = THIN_TO.get(o.name.rstrip("0123456789"))
        if cap and lk.triangles(o) > cap:
            before = lk.triangles(o)
            log(f"{o.name}: thinned {before} -> {lk.decimate_to(o, cap)} triangles")


def strip_colours(objs):
    """Glowing pieces ship plain: the game makes them Neon in their role's colour."""
    for o in objs:
        for attr in list(o.data.color_attributes):
            o.data.color_attributes.remove(attr)
        o.data.materials.clear()


def export_glb(path, objects):
    """Skinned body + rig, rigid pieces with face colours as vertex colours (no material), baked pieces with their map."""
    for o in bpy.context.scene.objects:
        o.select_set(False)
    for o in objects:
        o.hide_set(False)
        o.hide_render = False
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=False,
                              export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True)
    log(f"exported {len(objects)} objects to {path} ({os.path.getsize(path) / 1e6:.2f} MB)")


def num(x):
    s = f"{x:.3f}".rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


def vec(p):
    return f"Vector3.new({num(p[0])}, {num(p[1])}, {num(p[2])})"


def cframe(centre, R):
    return "CFrame.new(" + ", ".join(num(x) for x in (*centre, *R[0], *R[1], *R[2])) + ")"


def aabb(obj):
    P = points_of(obj)
    lo, hi = P.min(axis=0), P.max(axis=0)
    return (lo + hi) / 2, hi - lo


def role_of(obj):
    return obj["kind"] if obj["kind"] in GLOWING else "paint"


TABLE_HEAD = """--!strict
--[[
	ArmadilloMesh: Ironsides, the armadillo boss, as built in Blender: the
	standing (threat) pose at game size (Roblox axes, studs, feet on y = 0,
	facing -z, its left at -x). GENERATED by tools/monsters/armadillo.py
	(export); don't edit by hand, change the script and export again.

	MonsterArt.armadillo holds `Body` (one skinned MeshPart with a baked
	colour map; its Bones as the snake boss's) and rigid MeshParts built in
	place that each ride one bone (`rigid`: bone, role, box centre and size).
	Roles: "paint" pieces carry their own colours (vertex colours, or a baked
	map on Shell and Ball): leave them white; "glow" is starsteel, Neon;
	"eye" and "ember" glow ember. `bones`: each bone's joints and parent,
	`boneOrder` parents first.
	`ball`: the rolled-up pieces (no bone), shown alone while it rolls,
	centred on `ballCentre`, `ballRadius` round. `crystals`: the starsteel
	weak points, each a standing piece and its ball twin, hit spheres at
	`stand` / `ball` of `radius`. The cannon (on Chest) fires from `muzzle`
	along `cannonAxis`. `mouth`: the front of the mouth, between the jaws.
	The torso bends on three bones, Hips, Spine and Chest, and the shell
	rides them in three pieces (ShellRear, ShellMid, ShellFront); the lower
	jaw (skin, JawPlate: lower teeth, tusks) turns on Jaw, about `jawHinge`,
	toward `chin`.
	`hitboxes`: boxes in model space, standing pose. `height`: the top of
	the standing model.
]]

local ArmadilloMesh = {
"""


def write_table(pose, bones, body, stand, ball, boxes):
    by_name = {o.name: o for o in stand + ball}
    L = ["\tbones = {"]
    for name, head, tail, parent in bones:
        par = f'"{parent}"' if parent else "nil"
        L.append(f'\t\t{name} = {{ head = {vec(head)}, tail = {vec(tail)}, parent = {par} }},')
    L.append("\t},")
    L.append("\tboneOrder = { " + ", ".join(f'"{b[0]}"' for b in bones) + " },")
    L.append("\trigid = {")
    for o in stand:
        if o is body:
            continue
        at, size = aabb(o)
        L.append(f'\t\t{o.name} = {{ bone = "{o["bone"]}", role = "{role_of(o)}", at = {vec(at)}, size = {vec(size)} }},')
    L.append("\t},")
    L.append("\tball = {")
    for o in ball:
        at, size = aabb(o)
        L.append(f'\t\t{o.name} = {{ role = "{role_of(o)}", at = {vec(at)}, size = {vec(size)} }},')
    L.append("\t},")
    L.append(f"\tballCentre = {vec(BALL_C)},")
    L.append(f"\tballRadius = {num(BALL_R)},")
    L.append("\tcrystals = {")
    for c in crystal_rows(pose):
        L.append(f'\t\t{{ piece = "{c["piece"]}", ballPiece = "{c["ballPiece"]}", stand = {vec(c["stand"])}, '
                 f'ball = {vec(c["ball"])}, radius = {num(c["radius"])} }},')
    L.append("\t},")
    gun = pose["cannon"] @ Matrix.Scale(CANNON_SCALE, 4)
    L.append(f"\tmuzzle = {vec(gun @ Vector((0, 0, min(z for z, _, _ in CANNON))))},")
    L.append(f"\tcannonAxis = {vec((pose['cannon'].to_3x3() @ Vector((0, 0, -1))).normalized())},")
    Hm = pose["H"]
    L.append(f"\tmouth = {vec((Hm @ mouth_line(-1)[-1] + Hm @ mouth_line(1)[-1]) / 2)},")
    L.append(f"\tjawHinge = {vec(jaw_hinge(Hm))},")
    L.append(f"\tchin = {vec(jaw_chin(Hm))},")
    L.append("\thitboxes = {")
    for name, (centre, R, size) in boxes.items():
        L.append(f"\t\t{name} = {{ cframe = {cframe(centre, R)}, size = {vec(size)} }},")
    L.append("\t},")
    L.append(f"\theight = {num(max(points_of(o)[:, 1].max() for o in stand))},")
    text = TABLE_HEAD + "\n".join(L) + "\n}\n\nreturn ArmadilloMesh\n"
    with open(TABLE, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    log(f"wrote {TABLE}")


def report(stand, ball):
    rows = [(o.name, o.get("bone", "(skinned)") or "-", o.get("kind", "body"), lk.triangles(o)) for o in stand + ball]
    for name, bone, kind, tris in rows:
        print(f"  {name:<14} {bone:<10} {kind:<7} {tris:>6}")
    over = [r for r in rows if r[3] >= MAX_TRIS]
    standing = sum(lk.triangles(o) for o in stand)
    print(f"  standing total {standing}, ball total {sum(lk.triangles(o) for o in ball)}")
    if over:
        raise RuntimeError(f"meshes over {MAX_TRIS} triangles: {over}")
    if standing > STAND_BUDGET:
        raise RuntimeError(f"standing model is {standing} triangles, over {STAND_BUDGET}")


def game_previews(pose, stand, ball, rig):
    """What the game gets: the baked and thinned copy, glowing pieces flat Neon; then posed through the rig."""
    sk.studio(ground=PAL["ground"], **PREVIEW)
    mats = piece_materials()
    neon = {"glow": sk.flat_material("NeonStarsteel", PAL["starsteel"], 0.2, emission=2.0),
            "eye": sk.flat_material("NeonEye", PAL["eye"], 0.2, emission=2.0),
            "ember": sk.flat_material("NeonEmber", PAL["ember"], 0.2, emission=2.0)}
    painted = []
    for o in stand + ball:
        kind = o.get("kind")
        if kind in GLOWING:
            o.data.materials.append(neon[kind])
        elif kind and not o.get("baked"):
            o.data.materials.append(mats[kind])
            painted.append(o)
    to_linear(painted)

    def show(objs):
        for o in stand + ball:
            o.hide_render = o not in objs

    def shot(name, loc, look, lens=32):
        sk.shot(os.path.join(OUT, f"armadillo_game_{name}.png"), tuple(loc), tuple(look), lens)

    show(stand)
    shot("hero", (23, 9, -31), (0, 8.5, -3), 30)
    shot("back", (-24, 15, 30), (0, 7, 2), 30)
    head = pose["H"] @ Vector((0, 0.3, -2.6))
    shot("face", head + pose["H"].to_3x3() @ Vector((5.5, 1.4, -7.5)), head, 40)
    show(ball)
    shot("ball", (14, 8, -16), (0, 5.6, 0), 32)
    show(stand)
    bpy.context.view_layer.update()
    for o in stand:
        if o.get("bone"):
            world = o.matrix_world.copy()
            o.parent, o.parent_type, o.parent_bone = rig, "BONE", o["bone"]
            bpy.context.view_layer.update()
            o.matrix_world = world
    def pose_bones(angles):
        for pb in rig.pose.bones:
            pb.rotation_mode = "XYZ"
            pb.rotation_euler = angles.get(pb.name, (0, 0, 0))
        bpy.context.view_layer.update()

    bend = math.radians(15)
    spine = {name: (bend, bend, 0) for name in SPINE_BONES}     # each spine bone bent and twisted
    pose_bones(spine)
    shot("spine", (23, 9, -31), (0, 8.5, -3), 30)
    shot("spine_back", (-24, 15, 30), (0, 7, 2), 30)
    pose_bones({"Jaw": (JAW_PREVIEW_OPEN, 0, 0)})
    shot("jaw", head + pose["H"].to_3x3() @ Vector((5.5, 1.4, -7.5)), head, 40)
    pose_bones({**spine, "Jaw": (JAW_PREVIEW_OPEN, 0, 0), "Head": (0.2, 0, 0), "ForearmL": (-0.6, 0, 0),
                **{f"Tail{k}": (0, 0, 0.18) for k in range(1, len(pose["tail"]))}})
    shot("posed", (23, 9, -31), (0, 8.5, -3), 30)


def game_export(pose, stand, ball):
    high_body, pieces = stand[0], stand[1:]
    shell_highs = {o.name: o for o in pieces if o.name in SHELL_PIECES.values()}
    ball_high = next(o for o in ball if o.name == "Ball")
    body = bake_body(high_body, pose)
    # (baking renames each built piece "<name>_sculpt": the baked copies are found by object, not name)
    baked = {high.as_pointer(): bake_hard(high, name, SHELL_TRIS) for name, high in shell_highs.items()}
    stand = [body] + [baked.get(o.as_pointer(), o) for o in pieces]
    ball = [bake_hard(ball_high, "Ball") if o is ball_high else o for o in ball]
    bones = rig_bones(pose)
    rig = build_rig(bones)
    skin(body, rig, bones, pose)
    thin(stand)
    report(stand, ball)
    boxes = hitboxes(pose, body, {o.name: o for o in stand}, shell_highs)
    strip_colours([o for o in stand + ball if o.get("kind") in GLOWING])
    export_glb(GLB, [body, rig] + stand[1:] + ball)
    write_table(pose, bones, body, stand, ball, boxes)
    game_previews(pose, stand, ball, rig)


def main():
    global HAT_LIFT
    HAT_LIFT = measure_hat_lift()
    print(f"hat lifted {HAT_LIFT:.3f} so the brim clears the head")
    lk.reset_scene()
    if EXPORT:
        pose = threat_pose()
        game_export(pose, build_threat(pose), build_ball())
        return
    sets, poses = {}, {}
    if "threat" in POSES:
        poses["threat"] = threat_pose()
        sets["threat"] = build_threat(poses["threat"])
    if "ball" in POSES:
        sets["ball"] = build_ball()
    for key, objs in sets.items():
        print(key, {o.name: sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs})
    if DO_RENDER:
        render(sets, poses)


main()
