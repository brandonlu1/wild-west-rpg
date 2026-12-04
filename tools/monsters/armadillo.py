"""
The armadillo boss, "Ironsides": the Wild West RPG's third boss (user,
2026-12-04: "a giant armadillo monster. it will have a really hard shell and
will have a set of moves ... a rolling charge, and jump pound (in ball, like a
cannon ball), maybe it holds a cannon? and it will also have a defensive
curl"; then "use the snakes and the other monsters as a guide for the level of
detail and realism ... kinda wild west themed, so we can also dress him up a
little, maybe a cowboy hat and a cigar"). An original outlaw armadillo that
walked off with Fort Ransom's field gun: its own colours, hat, cigar and gun.
Then (user, 2026-12-04, on the first renders): "make it look kinda rustic and
coo llooking too, not goofy. make it have a sort of "gangster gunslinger"
facial expression, a bit cartoony rather than super realistic ... holdin a
cannon under its arm, maybe also standing straight up when its not rolling".

Design pass: review renders of the two looks the fight needs, built straight
from their poses (no rig yet; the rig, skin and export come after the user's
yes on the look):
  stand   up on its hind legs like a gunslinger, the shell on its back, the
          cannon tucked under its right arm, the left paw by its gun belt
  ball    curled up: the bands wrap round, the head shield and tail plug the
          gap, two squinting eyes and the cigar's ember peeking out (Rolling
          Thunder, Cannonball, Iron Curl)

The look follows Old Rattlebarrel (snakeboss.py): solid colours per face, no
textures, detail from form, cartoon proportions. Rustic: weathered browns,
dusty leather, a battered hat, dust on its feet. The face is an outlaw's:
eyes narrowed under heavy lids (the right squinting harder), low brows, a
one-sided smirk round the cigar with a gold tooth. The shell is the point of
the fight, so it is built as real plates: a shoulder shield, six bands that
shingle over each other, a hip shield, each tiled with raised scutes, edged
with a pale rim, and dented where the fort shot at it (two cannonballs still
stuck in it). The soft parts (face, throat, belly) are paler so players read
"shoot here".

All positions are Roblox axes (x right, y up, -z ahead), studs, at game size,
ground at y = 0.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/armadillo.py -- <out folder> render [stand] [ball]
(no pose names = both)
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
from mathutils.kdtree import KDTree  # noqa: E402

import loftkit as lk  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
FLAGS = ARGS[1:]
DO_RENDER = "render" in FLAGS
POSES = [p for p in ("stand", "ball") if p in FLAGS] or ["stand", "ball"]
os.makedirs(OUT, exist_ok=True)

PAL = {                           # rustic: weathered, dusty, sun-bleached
    "shell": (96, 84, 72),
    "tile": (124, 108, 92),
    "groove": (68, 58, 50),
    "lip": (172, 152, 120),       # the bone-pale rim round every plate
    "under": (40, 34, 30),        # inside of a plate
    "skin": (134, 106, 88),       # face, neck, arms: dusty leather
    "chin": (172, 142, 114),
    "leg": (118, 94, 78),
    "dust": (182, 158, 124),      # trail dust on its feet
    "belly": (208, 178, 140),     # the soft spot: paler so it reads as "shoot here"
    "fold": (182, 152, 118),
    "ear_in": (110, 80, 66),
    "nose": (42, 32, 30),
    "mouth": (48, 26, 24),
    "claw": (222, 206, 172),
    "eye": (246, 170, 40),
    "pupil": (14, 10, 10),
    "glint": (255, 250, 236),
    "gold": (238, 186, 62),
    "scar": (200, 182, 150),
    "iron": (44, 42, 44),
    "hat": (70, 50, 36),          # a battered dark felt
    "hat_top": (60, 42, 30),
    "hat_band": (30, 22, 18),
    "brass": (204, 162, 74),
    "silver": (196, 198, 204),
    "lead": (92, 92, 98),
    "cigar": (104, 60, 34),
    "cigar_band": (150, 34, 28),
    "ash": (164, 160, 154),
    "ember": (255, 112, 28),
    "bandana": (150, 44, 32),     # faded rust red
    "dot": (214, 196, 162),
    "bronze": (160, 118, 60),
    "bronze_dark": (104, 76, 40),
    "bore": (22, 18, 16),
    "leather": (100, 64, 40),
    "leather_dark": (66, 42, 26),
    "rope": (170, 144, 100),
    "figure": (90, 110, 150),
    "ground": (214, 184, 138),
}


def smooth01(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


def mix(a, b, t):
    t = min(max(t, 0.0), 1.0)
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def shade(colour, f):
    return tuple(min(max(int(c * f), 0), 255) for c in colour)


def jitter(key, amount):
    """A steady per-tile brightness factor (same tile, same shade every run)."""
    h = (key[0] * 73856093) ^ (key[1] * 19349663) ^ 0x5bd1e995
    return 1 + ((h % 1000) / 1000 * 2 - 1) * amount


def basis(forward, up=(0, 1, 0)):
    """A 3x3 whose columns are (right, up, back) for a piece that faces
    `forward` (its local -z), its local +y toward `up`."""
    f = Vector(forward).normalized()
    u = Vector(up)
    u = (u - f * u.dot(f))
    if u.length < 1e-6:
        u = Vector((0, 0, 1)) - f * f.z
    u.normalize()
    r = u.cross(-f).normalized()
    return Matrix((r, u, -f)).transposed()


def along_dir(d):
    """A 3x3 whose local +z runs along d (for lathes built about z)."""
    d = Vector(d).normalized()
    ref = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
    x = ref.cross(d).normalized()
    y = d.cross(x).normalized()
    return Matrix((x, y, d)).transposed()


def frame4(m3, at):
    m = m3.to_4x4()
    m.translation = Vector(at)
    return m


# ---------------------------------------------------------------- mesh building
class Build:
    """A bmesh with one colour per face corner (faces painted whole, so
    tiles keep crisp edges). Vertices are given in Roblox axes."""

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
        """Colour the faces made since face count `since` (by loftkit calls):
        `colour` is an rgb or a function of the face centre (Roblox axes,
        before any move)."""
        self.bm.faces.ensure_lookup_table()
        fs = self.bm.faces
        for i in range(since, len(fs)):
            f = fs[i]
            c = colour(Vector(lk.to_roblox(f.calc_center_median()))) if callable(colour) else colour
            cc = (c[0] / 255, c[1] / 255, c[2] / 255, 1.0)
            for loop in f.loops:
                loop[self.col] = cc

    def move(self, since, m):
        """Carry the vertices made since `since` by the 4x4 `m` (Roblox axes)."""
        self.bm.verts.ensure_lookup_table()
        vs = self.bm.verts
        for i in range(since, len(vs)):
            vs[i].co = lk.to_blender(m @ Vector(lk.to_roblox(vs[i].co)))

    def finish(self, name, sharp=None, fix_normals=True):
        bm = self.bm
        if fix_normals:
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


def tube(B, points, radii, colour, n=12, caps=True):
    """A round tube through `points` (Roblox), radius per point."""
    f0 = B.nf()
    lk.path_loft(B.bm, [(Vector(p), r, r, r) for p, r in zip(points, radii)], n=n,
                 rings_per_station=3, caps=caps)
    B.paint(f0, colour)


def ellipsoid(B, centre, radii, colour, m3=None, segs=16):
    """A UV ellipsoid made vertex by vertex. (bmesh.ops.create_uvsphere frees
    vertices as it merges the poles; later vertices then reuse those slots,
    which breaks the "vertices made since" bookkeeping move() relies on.)"""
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


def torus(B, centre, m3, big, small, colour, n_big=28, n_small=8, squash=1.0):
    """A ring about local z (m3's third column) through `centre`."""
    rings = []
    for i in range(n_big):
        a = 2 * math.pi * i / n_big
        ring = []
        for j in range(n_small):
            b = 2 * math.pi * j / n_small
            r = big + small * math.cos(b)
            p = Vector((r * math.cos(a), r * math.sin(a), small * squash * math.sin(b)))
            ring.append(B.v(Vector(centre) + m3 @ p))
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
            rings.append([B.v((r * math.cos(2 * math.pi * k / n), r * math.sin(2 * math.pi * k / n), z))
                          for k in range(n)])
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


def box(B, m4, size, colour, top=None):
    """A box of `size` about the origin of the 4x4 `m4`."""
    v0 = B.nv()
    hx, hy, hz = size[0] / 2, size[1] / 2, size[2] / 2
    vs = [B.v((sx * hx, sy * hy, sz * hz)) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
    quads = [((0, 1, 3, 2), colour), ((4, 6, 7, 5), colour), ((0, 4, 5, 1), colour),
             ((2, 3, 7, 6), top or colour), ((0, 2, 6, 4), colour), ((1, 5, 7, 3), colour)]
    for q, c in quads:
        B.face([vs[i] for i in q], c)
    B.move(v0, m4)


def spike(B, base, direction, length, radius, colour, bend=(0, 0, 0), n=8):
    f0 = B.nf()
    lk.horn(B.bm, base, direction, length, radius, bend=bend, n=n)
    B.paint(f0, colour)


def slab(B, S, ref, u0, u1, nu, v0, v1, nv, outer, inner, colour, under=None, rim=None, periodic=False):
    """A plate over the surface S(u, v) (Roblox point): its outside stands
    outer(u, v) off the surface along the outward normal (away from ref(u, v)),
    its inside inner(u, v). Faces take colour(u, v) at their centre."""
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
        p = S(u, v)
        return -n if n.dot(p - ref(u, v)) < 0 else n

    outs, ins = [], []
    for u in us:
        ro, ri = [], []
        for v in vs:
            p = S(u, v)
            n = normal(u, v)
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
    0 = in the groove between scutes) and which scute it is."""
    row = math.floor(a / la)
    off = 0.5 if stagger and row % 2 else 0.0
    bb = b / lb + off
    col = math.floor(bb)
    fa, fb = a / la - row, bb - col
    e = min(min(fa, 1 - fa) * la, min(fb, 1 - fb) * lb)
    return e - groove / 2, (row, col)


def seg_dist(p, a, b):
    ab = b - a
    t = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.length_squared, 1e-9)))
    return (p - (a + ab * t)).length


# ---------------------------------------------------------------- the shell
# Its outline along the body (torso space = the standing pose): z, half
# width, height over its middle line, the middle line's height, and how far
# the skirt runs down below it.
SHELL = [
    (-6.0, 3.6, 2.8, 5.0, 2.0),
    (-4.6, 4.5, 4.1, 4.95, 2.35),
    (-2.8, 5.1, 4.9, 4.9, 2.55),
    (-0.8, 5.35, 5.3, 4.85, 2.6),
    (1.2, 5.4, 5.45, 4.8, 2.6),
    (3.2, 5.25, 5.3, 4.75, 2.6),
    (5.0, 4.8, 4.6, 4.65, 2.5),
    (6.5, 3.9, 3.4, 4.5, 1.5),   # the skirt draws in round the rump, so standing it sits behind the legs
    (7.4, 2.9, 2.2, 4.4, 0.9),
]
Z_FRONT, Z_BACK = SHELL[0][0], SHELL[-1][0]
SHELL_KEYS = [{"t": (s[0] - Z_FRONT) / (Z_BACK - Z_FRONT), "rx": s[1], "ry": s[2], "cy": s[3], "rb": s[4]}
              for s in SHELL]
PHI_MIN = -0.72           # the skirt's lower edge, radians below the side
SHELL_P = 2.3             # cross-section squareness (2 = ellipse)
THICK = 0.42
TUCK = 0.26               # studs of each band that slide under the plate in front
BAND_W = 0.72             # visible width of a band
BANDS = 6
SCAP_END = -1.6           # the shoulder shield's back edge
PELVIC_START = SCAP_END + BANDS * BAND_W
LIP_H, LIP_RISE, LIP_W = 0.18, 0.45, 0.14
SIDE_W = 0.17
TILE_H, TILE_BEVEL, GROOVE = 0.13, 0.14, 0.1
STEP = 0.08               # studs between grid lines on a plate

_prof_cache = {}


def shell_prof(z):
    v = _prof_cache.get(z)
    if v is None:
        t = (z - Z_FRONT) / (Z_BACK - Z_FRONT)
        v = tuple(lk.catmull(SHELL_KEYS, t, f) for f in ("rx", "ry", "cy", "rb"))
        _prof_cache[z] = v
    return v


class StandMap:
    """The shell as it lies on the standing body."""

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
BALL_FRONT = math.radians(116)    # where the shoulder shield's front edge lies round the ball (0 = top, 90 = front)
BALL_SPAN = math.radians(290)     # how far round the shell reaches; the head and tail fill the rest
BALL_LAT = math.radians(74)       # the skirt's edge, up the ball's side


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


# Where the fort's fire left its marks (z, phi on the shell).
CANNONBALLS = [(-3.8, 2.25, 0.62), (5.0, 0.82, 0.55)]   # z, phi, ball radius
SCARS = [  # claw scars on the hip shield, as (a, b) studs from its front edge and spine
    ((1.6, 1.2), (3.9, 3.6)), ((1.4, 1.75), (3.7, 4.15)), ((1.2, 2.3), (3.3, 4.6)),
]
DENTS_PER_SHIELD = 9


def dent_spots(seed, a_len, b_len):
    rng = np.random.default_rng(seed)
    return [(float(rng.uniform(0.5, a_len - 0.5)), float(rng.uniform(-b_len, b_len))) for _ in range(DENTS_PER_SHIELD)]


def shell_piece(B, mp, z0, z1, kind, seed=0):
    """One plate: kind "front" (shoulder shield), "band" or "back" (hip
    shield). Bands and the hip shield start TUCK under the plate before."""
    vis0 = z0 if kind == "front" else z0 + TUCK
    a_vis = mp.along(vis0)
    la_band = mp.along(z1) - a_vis
    craters = []
    for (zc, pc, r) in CANNONBALLS:
        if z0 + 0.5 < zc < z1 - 0.5:
            craters.append((Vector((mp.along(zc) - a_vis, mp.across(zc, pc))), r))
    shield = kind in ("front", "back")
    half = mp.across((vis0 + z1) / 2, PHI_MIN)
    dents = dent_spots(seed, mp.along(z1) - a_vis, abs(half) * 0.85) if shield else \
        dent_spots(seed, max(mp.along(z1) - a_vis, 1.2), abs(half) * 0.8)[:1]
    lb = 1.0 if shield else 0.82
    la = 1.05 * math.sqrt(mp.along(1.0) - mp.along(0.0)) if shield else la_band

    def feat(u, v):
        a = mp.along(u) - a_vis
        b = mp.across(u, v)
        to_back = mp.along(z1) - mp.along(u)
        to_side = abs(mp.across(u, PHI_MIN)) - abs(b)
        p2 = Vector((a, b))
        h = LIP_H * smooth01((LIP_RISE - to_back) / LIP_RISE)
        h += 0.1 * smooth01(1 - to_side / 0.4)
        if kind == "front":
            h += 0.14 * smooth01(1 - a / 0.4)
        if a < 0:                      # under the plate in front: plain
            return h, PAL["shell"]
        if to_back < LIP_W or to_side < SIDE_W or (kind == "front" and a < 0.16):
            return h, PAL["lip"]
        e, key = tile_at(a, b + lb / 2, la, lb, shield, GROOVE)
        sun = 0.86 + 0.2 * max(0.0, 1 - abs(b) / max(abs(mp.across(u, PHI_MIN)), 1e-3)) ** 0.7
        colour = shade(PAL["groove"], sun)
        if e > 0:
            h += TILE_H * (1 - (1 - min(e / 0.34, 1.0)) ** 2)     # domed, not flat-topped
            crest = key[1] == 0
            if crest:                  # the row down the spine stands proud: knobs along its back
                h += (0.2 if shield else 0.12) * smooth01(e / 0.3)
            colour = shade(PAL["tile"], jitter(key, 0.07) * (1.08 if crest else 1.0) * sun)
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
                        colour = PAL["under"]
                        h -= 0.04
        for (da, db) in dents:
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

    def outer(u, v):
        return feat(u, v)[0]

    def inner(u, v):
        return -THICK + 0.6 * LIP_H * smooth01((LIP_RISE - (mp.along(z1) - mp.along(u))) / LIP_RISE)

    def colour(u, v):
        return feat(u, v)[1]

    nu = max(4, int(math.ceil((mp.along(z1) - mp.along(z0)) / STEP)))
    width = abs(mp.across((z0 + z1) / 2, PHI_MIN)) * 2
    nv = max(8, int(math.ceil(width / STEP)))
    slab(B, mp.S, mp.ref, z0, z1, nu, PHI_MIN, math.pi - PHI_MIN, nv, outer, inner, colour)
    for (zc, pc, r) in CANNONBALLS:
        if z0 + 0.5 < zc < z1 - 0.5:
            p = mp.S(zc, pc)
            n = (p - mp.ref(zc, pc)).normalized()
            ellipsoid(B, p + n * (r * 0.25), (r, r, r), PAL["iron"], segs=18)


def build_shell(B, mp):
    shell_piece(B, mp, Z_FRONT, SCAP_END, "front", seed=11)
    for k in range(BANDS):
        z0 = SCAP_END + k * BAND_W - TUCK
        shell_piece(B, mp, z0, z0 + TUCK + BAND_W, "band", seed=20 + k)
    shell_piece(B, mp, PELVIC_START - TUCK, Z_BACK, "back", seed=31)


def collar_spikes(B, mp):
    """Blunt bone spikes round the front rim (a collar round the neck) and
    along the hip shield's back rim."""
    for k in range(7):
        phi = 0.35 + (math.pi - 0.7) * k / 6
        p = mp.S(Z_FRONT + 0.25, phi)
        n = (p - mp.ref(Z_FRONT, phi)).normalized()
        d = (n * 0.55 + Vector((0, 0, -1))).normalized()
        spike(B, p + n * 0.15, d, 0.75 if k % 2 == 0 else 0.6, 0.24, PAL["lip"], bend=n * 0.12)
    for k in range(5):
        phi = 0.55 + (math.pi - 1.1) * k / 4
        p = mp.S(Z_BACK - 0.25, phi)
        n = (p - mp.ref(Z_BACK, phi)).normalized()
        d = (n * 0.6 + Vector((0, 0, 1))).normalized()
        spike(B, p + n * 0.15, d, 0.6, 0.22, PAL["lip"], bend=n * 0.1)


# ---------------------------------------------------------------- the soft body
CORE_Z = (-5.4, 7.6)     # standing, the lower belly rounds down between the legs, in front of the hip shield
CORE_KEYS = [
    {"t": 0.0, "cy": 4.9, "rx": 2.6, "top": 2.4, "bot": 1.8},
    {"t": 0.15, "cy": 4.7, "rx": 3.8, "top": 3.4, "bot": 2.3},
    {"t": 0.45, "cy": 4.6, "rx": 4.3, "top": 4.0, "bot": 2.5},
    {"t": 0.72, "cy": 4.5, "rx": 4.2, "top": 3.7, "bot": 2.4},
    {"t": 0.88, "cy": 4.4, "rx": 3.4, "top": 2.6, "bot": 2.75},
    {"t": 1.0, "cy": 4.2, "rx": 2.5, "top": 1.5, "bot": 2.3},
]
BELLY_LINE = 3.6          # torso space: below this the body is belly
BELLY_BAND = 1.25         # studs per band across the belly (cartoon belly plates)
SKULL_Z = (0.8, -5.0)     # head space: the skull from the back of the head to the snout
SKULL_KEYS = [
    {"t": 0.00, "cy": 0.2, "rx": 1.5, "top": 1.4, "bot": 1.35, "p": 2.2},
    {"t": 0.10, "cy": 0.3, "rx": 2.25, "top": 1.95, "bot": 1.75, "p": 2.5},
    {"t": 0.30, "cy": 0.25, "rx": 2.1, "top": 1.75, "bot": 1.6, "p": 2.5},
    {"t": 0.52, "cy": 0.02, "rx": 1.6, "top": 1.3, "bot": 1.25, "p": 2.4},
    {"t": 0.74, "cy": -0.2, "rx": 1.22, "top": 1.0, "bot": 0.98, "p": 2.3},
    {"t": 0.9, "cy": -0.28, "rx": 0.92, "top": 0.8, "bot": 0.78, "p": 2.2},
    {"t": 0.97, "cy": -0.3, "rx": 0.78, "top": 0.66, "bot": 0.64, "p": 2.1},
    {"t": 1.00, "cy": -0.3, "rx": 0.52, "top": 0.44, "bot": 0.42, "p": 2.0},
]
SKULL_LEN = SKULL_Z[0] - SKULL_Z[1]
VOXEL = 0.085
COLOUR_BLUR = 4           # passes that soften the borders between body colours (the voxel skin makes them ragged)


def skull(t, th, off=0.0):
    p, d = lk.surface(SKULL_KEYS, SKULL_Z[0], SKULL_Z[1], t, th)
    return p + d * off


def skull_axis(t):
    return Vector((0, lk.catmull([{**lk.DEFAULTS, **k} for k in SKULL_KEYS], t, "cy"), SKULL_Z[0] - SKULL_LEN * t))


def mouth_line(side):
    """A one-sided smirk: on the cigar side (+x) the corner hooks up into the
    cheek; on the other it is short and turned down."""
    if side > 0:
        return [skull(t, th) for t, th in ((0.47, -0.08), (0.53, -0.24), (0.61, -0.36), (0.71, -0.42),
                                           (0.81, -0.44), (0.9, -0.45))]
    return [skull(t, th) for t, th in ((0.6, math.pi + 0.58), (0.68, math.pi + 0.5), (0.78, math.pi + 0.46),
                                       (0.88, math.pi + 0.45))]


EYE_T, EYE_TH, EYE_R = 0.4, 0.66, 0.52


def eye_spot(side):
    th = EYE_TH if side > 0 else math.pi - EYE_TH
    p, d = lk.surface(SKULL_KEYS, SKULL_Z[0], SKULL_Z[1], EYE_T, th)
    return p - d * 0.22, Vector((d.x * 0.55, d.y * 0.5, -1.0)).normalized()


def soft_body(pose):
    """Torso, neck, head and legs as overlapping forms, fused into one skin
    and coloured by what each part of it is."""
    B = Build()
    tags = []

    def tag(v0, name):
        tags.extend([name] * (B.nv() - v0))

    T, Hm = pose["T"], pose["H"]
    v0 = B.nv()
    lk.loft(B.bm, CORE_KEYS, CORE_Z[0], CORE_Z[1], samples=24, n=32)
    B.move(v0, T)
    tag(v0, "torso")
    v0 = B.nv()
    lk.path_loft(B.bm, pose["neck"], n=24, rings_per_station=4)
    tag(v0, "neck")
    v0 = B.nv()
    lk.loft(B.bm, SKULL_KEYS, SKULL_Z[0], SKULL_Z[1], samples=28, n=28)
    for side in (-1, 1):   # heavy jowls
        ellipsoid(B, (1.5 * side, -0.55, -1.2), (0.9, 0.9, 1.0), PAL["skin"], segs=14)
    ellipsoid(B, (0, -0.85, -3.0), (0.95, 0.85, 1.3), PAL["skin"], segs=14)    # a strong chin
    ellipsoid(B, (1.32, -0.05, -2.2), (0.55, 0.5, 0.7), PAL["skin"], segs=12)  # the cheek pushed up by the smirk
    B.move(v0, Hm)
    tag(v0, "head")
    for leg in pose["legs"]:
        v0 = B.nv()
        lk.path_loft(B.bm, leg["stations"], n=20, rings_per_station=4)
        tag(v0, "leg")
    if pose.get("tail"):
        v0 = B.nv()
        lk.path_loft(B.bm, pose["tail"], n=20, rings_per_station=4)
        tag(v0, "tail")
    body = B.finish("Body")
    src = [v.co.copy() for v in body.data.vertices]
    kd = KDTree(len(src))
    for i, co in enumerate(src):
        kd.insert(co, i)
    kd.balance()
    lk.fuse(body, voxel=VOXEL, smooth=0.55, iterations=5)

    Ti, Hi, Ni = T.inverted(), Hm.inverted(), pose["N"].inverted()
    mouths = [[Hm @ p for p in mouth_line(s)] for s in (-1, 1)]
    eyes = [Hm @ eye_spot(s)[0] for s in (-1, 1)]
    me = body.data
    cols = np.zeros((len(me.vertices), 4), dtype=np.float32)
    details = {}
    moves = {}
    for v in me.vertices:
        p = Vector(lk.to_roblox(v.co))
        _, i, _ = kd.find(v.co)
        t = tags[i]
        c = PAL["skin"]
        if t == "torso":
            q = Ti @ p
            band = shade(PAL["belly"], 1.0 if int(math.floor(q.z / BELLY_BAND)) % 2 else 0.94)
            c = mix(PAL["skin"], band, smooth01((BELLY_LINE + 0.3 - q.y) / 0.6))
            if (q.z / BELLY_BAND) % 1.0 < 0.07 and q.y < BELLY_LINE - 0.5:
                details[v.index] = PAL["fold"]
        elif t == "neck":         # the throat, its front
            q = Ni @ p
            c = mix(PAL["skin"], PAL["chin"], smooth01((-0.6 - q.y) / 0.6))
        elif t == "head":
            q = Hi @ p
            depth = None
            for line in mouths:
                for a, b in zip(line, line[1:]):
                    d = seg_dist(p, a, b)
                    depth = d if depth is None else min(depth, d)
            if q.z < -1.2:
                c = mix(PAL["skin"], PAL["chin"], smooth01((-0.55 - q.y) / 0.45))
            if depth < 0.085:
                details[v.index] = PAL["mouth"]
                moves[v.index] = -0.07
            for e in eyes:
                d = (p - e).length
                if d < 0.75:
                    moves[v.index] = moves.get(v.index, 0) - 0.14 * (1 - d / 0.75)
        elif t == "leg":     # small pebbly scales
            cell = (int(math.floor(p.x * 2.4)), int(math.floor(p.y * 2.4 + p.z * 1.3)))
            c = mix(shade(PAL["leg"], jitter(cell, 0.09)), PAL["dust"], 0.75 * smooth01((1.9 - p.y) / 1.7))
        elif t == "tail":
            c = PAL["shell"]
        cols[v.index, :3] = (c[0] / 255, c[1] / 255, c[2] / 255)
        cols[v.index, 3] = 1.0
    edges = np.zeros(len(me.edges) * 2, dtype=np.int64)
    me.edges.foreach_get("vertices", edges)
    e0, e1 = edges[0::2], edges[1::2]
    count = np.zeros(len(me.vertices))
    np.add.at(count, e0, 1)
    np.add.at(count, e1, 1)
    count = np.maximum(count, 1)[:, None]
    for _ in range(COLOUR_BLUR):
        acc = np.zeros((len(me.vertices), 3))
        np.add.at(acc, e0, cols[e1, :3])
        np.add.at(acc, e1, cols[e0, :3])
        cols[:, :3] = 0.5 * cols[:, :3] + 0.5 * acc / count
    for i, c in details.items():
        cols[i, :3] = (c[0] / 255, c[1] / 255, c[2] / 255)
    for i, d in moves.items():
        v = me.vertices[i]
        v.co = v.co + v.normal * d
    for a in list(me.color_attributes):
        me.color_attributes.remove(a)
    attr = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    attr.data.foreach_set("color", cols.ravel())
    me.color_attributes.active_color = attr
    me.color_attributes.render_color_index = 0
    for p in me.polygons:
        p.use_smooth = True
    return body


# ---------------------------------------------------------------- the head's hard parts
HEAD_SHIELD = (0.05, 0.82, 0.92, math.pi - 0.92)  # t and angle range on the skull (narrow: the eyes sit below its edges)
HEAD_SCAR = ((1.2, 0.9), (3.3, -0.2))           # (a, b) studs on the head shield: across its left side


def head_shield(B, Hm):
    t0, t1, th0, th1 = HEAD_SHIELD

    def S(t, th):
        return Hm @ skull(t, th, 0.05)

    def ref(t, th):
        return Hm @ skull_axis(t)

    def feat(t, th):
        a = (t - t0) * SKULL_LEN
        b = (th - math.pi / 2) * 1.75
        to_edge = min((t1 - t) * SKULL_LEN, (t - t0) * SKULL_LEN * 1.5, (th - th0) * 1.2, (th1 - th) * 1.2)
        h = 0.09 * smooth01(1 - to_edge / 0.35)
        if to_edge < 0.13:
            return h, PAL["lip"]
        e, key = tile_at(a, b + 0.3, 0.62, 0.6, True, 0.09)
        colour = PAL["groove"]
        if e > 0:
            h += 0.09 * smooth01(e / 0.1)
            colour = shade(PAL["tile"], jitter(key, 0.07))
        if seg_dist(Vector((a, b)), Vector(HEAD_SCAR[0]), Vector(HEAD_SCAR[1])) < 0.07:
            colour, h = PAL["scar"], h - 0.03
        return h, colour

    slab(B, S, ref, t0, t1, 64, th0, th1, 40, lambda u, v: feat(u, v)[0], lambda u, v: -0.22,
         lambda u, v: feat(u, v)[1])
    for side in (-1, 1):        # heavy brows sloping down toward the snout; the right one lower (the squinting eye)
        eye, _ = eye_spot(side)
        th = EYE_TH + 0.3 if side > 0 else math.pi - EYE_TH - 0.3
        centre = skull(EYE_T - 0.01, th, 0.16) + Vector((0, BROW_LIFT[side], 0))
        run = Vector((-0.32 * side, -0.58, -1.0))               # back-high to front-low, closing in over the snout
        out = (centre - skull_axis(EYE_T)).normalized()
        m3 = Hm.to_3x3().normalized() @ basis(run, out)
        ellipsoid(B, Hm @ centre, (0.46, 0.24, 1.1), PAL["shell"], m3=m3, segs=18)


BROW_LIFT = {-1: 0.12, 1: -0.06}     # the left brow a touch up, the right down: the cool, sizing-you-up look
SQUINT = {-1: 0.48, 1: 0.6}           # how much of each eye the upper lid hides


def eyes(B, Hm, look=(0, 0, 0)):
    """Gunslinger's eyes: amber, narrowed under a heavy armoured upper lid
    that slants down toward the snout, the right one squinting harder; round
    pupils with a glint (cartoon, not reptile)."""
    r3 = Hm.to_3x3()
    for side in (-1, 1):
        at, gaze = eye_spot(side)
        gaze = (gaze + Vector(look)).normalized()
        ellipsoid(B, Hm @ at, (EYE_R, EYE_R, EYE_R), PAL["eye"], segs=18)
        cover = SQUINT[side]
        p = at + (gaze + Vector((0, -cover * 0.85, 0))).normalized() * (EYE_R * 0.92)
        ellipsoid(B, Hm @ p, (0.16, 0.17, 0.07), PAL["pupil"], m3=r3 @ basis(gaze), segs=12)
        ellipsoid(B, Hm @ (p + gaze * 0.05 + Vector((0.05 * side, 0.07, 0))), (0.05, 0.05, 0.03), PAL["glint"],
                  m3=r3 @ basis(gaze), segs=8)
        out = Vector((side, 0.15, -0.35)).normalized()
        lid = basis(out, (0.0, 1.0, 0.55))
        ellipsoid(B, Hm @ (at + Vector((0, EYE_R * (1.72 - 2 * cover), 0)) + out * 0.07),
                  (EYE_R * 1.25, EYE_R * 0.72, EYE_R * 1.12), PAL["tile"], m3=r3 @ lid, segs=16)


EAR_KEYS = [
    {"t": 0.0, "rx": 0.6, "top": 0.34, "bot": 0.34},
    {"t": 0.25, "rx": 0.9, "top": 0.26, "bot": 0.08},
    {"t": 0.6, "rx": 0.8, "top": 0.2, "bot": 0.06},
    {"t": 0.9, "rx": 0.36, "top": 0.12, "bot": 0.05},
    {"t": 1.0, "rx": 0.06, "top": 0.05, "bot": 0.03},
]
EAR_LEN = 3.0


def ear_frame(side, lean=0.0):
    base = skull(0.07, 1.0 if side > 0 else math.pi - 1.0, -0.25)
    d = Vector((0.6 * side, 1.0, 0.45 + lean)).normalized()
    back = Vector((-0.45 * side, 0, 1))
    back = (back - d * back.dot(d)).normalized()
    x = back.cross(d).normalized()
    return frame4(Matrix((x, back, d)).transposed(), base)


def ears(B, Hm, lean=0.0):
    for side in (-1, 1):
        v0, f0 = B.nv(), B.nf()
        lk.loft(B.bm, EAR_KEYS, 0.0, EAR_LEN, samples=12, n=18)
        B.paint(f0, lambda c: PAL["ear_in"] if c.y < -0.01 and c.z > 0.3 else PAL["skin"])
        B.move(v0, Hm @ ear_frame(side, lean))


def nose(B, Hm):
    tip = Vector((0, 0.02, SKULL_Z[1] + 0.08))      # on the top-front of the snout's tip
    ellipsoid(B, Hm @ tip, (0.56, 0.36, 0.34), PAL["nose"], segs=18)
    for side in (-1, 1):
        ellipsoid(B, Hm @ (tip + Vector((0.2 * side, -0.06, -0.28))), (0.08, 0.1, 0.05), PAL["pupil"], segs=10)


def lip_line(B, Hm):
    """The mouth drawn as a clean dark line (the painted groove on the voxel
    skin alone came out ragged): the smirk hooking up on the cigar side."""
    for side in (-1, 1):
        pts = [Hm @ p for p in mouth_line(side)]
        tube(B, pts, [0.06 * HEAD_SCALE] * len(pts), PAL["mouth"], n=8)


def gold_tooth(B, Hm):
    """One gold tooth showing in the smirk, just ahead of the cigar."""
    p = skull(0.6, -0.33, -0.02)
    ellipsoid(B, Hm @ p, (0.13, 0.19, 0.12), PAL["gold"], m3=Hm.to_3x3(), segs=10)


# ---------------------------------------------------------------- dress: hat, cigar, bandana, spurs
HAT_AT = Vector((0, 2.3, -0.75))    # head space: the crown's base centre, on the cranium
HAT_PITCH = math.radians(-11)       # tipped low over the eyes
HAT_ROLL = math.radians(7)          # and cocked to one side
HAT_LIFT = 0.0                      # measured at start-up (measure_hat_lift)
CROWN = (1.22, 1.46)                # half sizes of the crown at its base
CROWN_H = 1.8
CROWN_Y0 = -0.2
WALL = 0.62
BRIM = (2.95, 3.2)
BRIM_T = 0.1
HAT_CLEAR = 0.06
BRIM_HOLE_REACH = 0.72              # an ear crossing the brim further out (as a share of its radius) gets no hole


def hat_local(lift=0.0):
    return (Matrix.Translation(HAT_AT + Vector((0, lift, 0))) @ Matrix.Rotation(HAT_PITCH, 4, "X")
            @ Matrix.Rotation(HAT_ROLL, 4, "Z"))


def hat_matrix(Hm):
    return Hm @ hat_local(HAT_LIFT)


def crown_point(s, th):
    rx, rz = CROWN
    if s <= WALL:
        q = s / WALL
        y0 = CROWN_Y0 - HAT_LIFT          # however far the hat was lifted, the crown still sits on the head
        y = y0 + q * (CROWN_H - y0)
        f = 1 - 0.08 * q
    else:
        q = (s - WALL) / (1 - WALL)
        f = 0.92 * math.cos(q * math.pi / 2)
        y = CROWN_H + 0.16 * math.sin(q * math.pi / 2)
    x, z = f * rx * math.cos(th), -f * rz * math.sin(th)
    front = max(0.0, -z / rz)
    hgt = max(0.0, (y - 0.4) / (CROWN_H - 0.4))
    x *= 1 - 0.24 * front * hgt                       # pinched in at the front
    if s > WALL * 0.85:                               # the cattleman's crease down the top
        y -= 0.36 * math.exp(-(x / 0.32) ** 2) * smooth01((s - WALL * 0.85) / 0.2) * (1 - 0.3 * max(0.0, z / rz))
    return Vector((x, y, z))


def brim_y(x, z):
    curl = 0.55 * (abs(x) / BRIM[0]) ** 3             # rolled up at the sides
    dip = 0.16 * (z / BRIM[1]) ** 2                   # down in front and behind
    return curl - dip


def skull_top(x, z):
    """Head space: the top of the head (its shield and scutes included)
    over (x, z), or None off the head."""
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
    return cy + top * s ** e + 0.3


def measure_hat_lift():
    """How far the hat must rise for the brim's underside to clear the head
    by HAT_CLEAR everywhere outside the crown."""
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


def build_hat(B, Hm, ear_holes):
    M = hat_matrix(Hm)
    v0 = B.nv()
    n = 44
    rings = []
    ss = [i / 30 * 0.995 for i in range(31)]
    for s in ss:
        rings.append([B.v(crown_point(s, 2 * math.pi * k / n)) for k in range(n)])
    top = B.v(crown_point(1.0, 0.0))
    for i in range(len(rings) - 1):
        for k in range(n):
            c = PAL["hat"] if ss[i] < WALL else PAL["hat_top"]
            B.face((rings[i][k], rings[i][(k + 1) % n], rings[i + 1][(k + 1) % n], rings[i + 1][k]), c)
    for k in range(n):
        B.face((rings[-1][k], rings[-1][(k + 1) % n], top), PAL["hat_top"])
    # the brim, with holes for the ears
    nr = 14
    grid_t, grid_b = [], []
    for i in range(nr + 1):
        r = i / nr
        rt, rb = [], []
        for k in range(n):
            th = 2 * math.pi * k / n
            rx = CROWN[0] * 0.9 + (BRIM[0] - CROWN[0] * 0.9) * r
            rz = CROWN[1] * 0.9 + (BRIM[1] - CROWN[1] * 0.9) * r
            x, z = rx * math.cos(th), -rz * math.sin(th)
            y = brim_y(x, z) + 0.03 * math.sin(3 * th + 0.7) * r
            rt.append(B.v((x, y, z)))
            rb.append(B.v((x, y - BRIM_T, z)))
        grid_t.append(rt)
        grid_b.append(rb)

    def in_hole(i, k):
        r = (i + 0.5) / nr
        th = 2 * math.pi * (k + 0.5) / n
        rx = CROWN[0] * 0.9 + (BRIM[0] - CROWN[0] * 0.9) * r
        rz = CROWN[1] * 0.9 + (BRIM[1] - CROWN[1] * 0.9) * r
        x, z = rx * math.cos(th), -rz * math.sin(th)
        return any(((x - hx) / hrx) ** 2 + ((z - hz) / hrz) ** 2 < 1 for hx, hz, hrx, hrz in ear_holes)

    for i in range(nr):
        for k in range(n):
            if in_hole(i, k):
                continue
            k1 = (k + 1) % n
            B.face((grid_t[i][k], grid_t[i][k1], grid_t[i + 1][k1], grid_t[i + 1][k]), PAL["hat"])
            B.face((grid_b[i][k1], grid_b[i][k], grid_b[i + 1][k], grid_b[i + 1][k1]), PAL["hat_top"])
    for k in range(n):
        k1 = (k + 1) % n
        B.face((grid_t[nr][k], grid_t[nr][k1], grid_b[nr][k1], grid_b[nr][k]), PAL["hat_band"])
    # hat band, conchos, a bullet hole
    for k in range(n):
        k1 = (k + 1) % n
        a0, a1 = crown_point(0.13, 2 * math.pi * k / n) * 1.04, crown_point(0.13, 2 * math.pi * k1 / n) * 1.04
        b0, b1 = crown_point(0.27, 2 * math.pi * k / n) * 1.04, crown_point(0.27, 2 * math.pi * k1 / n) * 1.04
        a0.y = a1.y = 0.06
        b0.y = b1.y = 0.44
        va = [B.v(p) for p in (a0, a1, b1, b0)]
        B.face(va, PAL["hat_band"])
        vi = [B.v(Vector((p.x * 0.97, p.y, p.z * 0.97))) for p in (a0, a1, b1, b0)]
        B.face(vi, PAL["hat_band"])
        B.face((va[0], va[1], vi[1], vi[0]), PAL["hat_band"])
        B.face((va[3], va[2], vi[2], vi[3]), PAL["hat_band"])
    for th in (math.radians(165), math.radians(195), math.radians(225)):
        p = crown_point(0.2, th) * 1.06
        p.y = 0.25
        nrm = Vector((p.x, 0, p.z)).normalized()
        ellipsoid(B, p, (0.15, 0.15, 0.05), PAL["silver"], m3=along_dir(nrm), segs=12)
    p = crown_point(0.42, math.radians(62)) * 1.005
    nrm = Vector((p.x, 0, p.z)).normalized()
    ellipsoid(B, p, (0.1, 0.1, 0.03), PAL["bore"], m3=along_dir(nrm), segs=10)
    for hx, hz, hrx, hrz in ear_holes:      # stitched leather round each ear hole
        y = brim_y(hx, hz) - BRIM_T / 2
        v1 = B.nv()
        torus(B, Vector((0, 0, 0)), Matrix.Identity(3), 1.0, 0.07, PAL["hat_band"], n_big=20, n_small=6)
        B.move(v1, Matrix.Translation((hx, y, hz)) @ Matrix.Diagonal((hrx, 1, hrz, 1))
               @ Matrix.Rotation(math.pi / 2, 4, "X"))
    B.move(v0, M)


def ear_holes(Hm, lean=0.0):
    """Where each ear passes through the brim, in the hat's frame."""
    Mi = hat_matrix(Hm).inverted()
    holes = []
    for side in (-1, 1):
        E = Hm @ ear_frame(side, lean)
        best = None
        for i in range(60):
            s = i / 59 * EAR_LEN
            p = Mi @ (E @ Vector((0, 0, s)))
            gap = abs(p.y - brim_y(p.x, p.z))
            if best is None or gap < best[0]:
                best = (gap, p)
        p = best[1]
        if math.hypot(p.x / BRIM[0], p.z / BRIM[1]) < BRIM_HOLE_REACH:     # past that the ear clears the brim's edge
            holes.append((p.x, p.z, 0.9, 0.55))
    return holes


CIGAR_T, CIGAR_TH = 0.5, -0.4       # the mouth corner on the skull (its right side)
CIGAR_DIR = Vector((0.72, 0.2, -0.66)).normalized()
CIGAR_LEN = 2.7
CIGAR_R = 0.26


def cigar(B, glow, m):
    """A fat cigar along local +z from the origin: a red band with gold
    edges, grey ash, a glowing tip (its own piece: Neon in game)."""
    L, r = CIGAR_LEN, CIGAR_R
    prof = [(0.0, 0.0, "cigar"), (0.0, r * 0.85, "cigar"), (0.95, r * 0.95, "cigar_band"), (1.2, r, "cigar"),
            (L - 0.5, r * 1.08, "ash"), (L - 0.14, r * 1.06, "ash"), (L - 0.14, 0.0, None)]
    lathe(B, prof, m, PAL["cigar"], n=16)
    for z in (0.95, 1.2):
        torus(B, m @ Vector((0, 0, z)), m.to_3x3(), r * 1.0, 0.03, PAL["brass"], n_big=16, n_small=4)
    lathe(glow, [(L - 0.15, 0.0, "ember"), (L - 0.15, r * 1.02, "ember"), (L - 0.02, r * 0.85, "ember"),
                 (L + 0.04, 0.0, "ember")], m, PAL["ember"], n=16)


def build_cigar(B, Hm, glow):
    corner = skull(CIGAR_T, CIGAR_TH)
    start = corner - Vector((0.5, 0, 0))
    m = Hm @ frame4(along_dir(CIGAR_DIR), start)
    cigar(B, glow, m)
    return Hm @ (start + CIGAR_DIR * (CIGAR_LEN + 0.05))


def build_bandana(B, Hm):
    """A faded rust neckerchief, dotted, knotted behind, the point hanging
    down the front. Hm: the neck's frame (+z down the neck, +y its back)."""
    z = 1.25
    ring_r = 2.02
    m = Hm @ Matrix.Translation((0, 0.1, z))
    v0 = B.nv()
    torus(B, Vector((0, 0, 0)), Matrix.Identity(3), ring_r, 0.13, PAL["bandana"], n_big=40, n_small=8, squash=3.4)
    B.move(v0, m)

    def S(t, s):
        psi = s * 1.2
        topp = Vector((ring_r * math.sin(psi), -ring_r * math.cos(psi) + 0.25, z - 0.25))
        tip = Vector((0, -ring_r - 2.5, z - 0.9))
        p = topp.lerp(tip, t)
        bulge = Vector((math.sin(psi), -math.cos(psi), 0)) * (0.35 * math.sin(math.pi * t))
        return Hm @ (p + bulge)

    def ref(t, s):
        return Hm @ Vector((0, -0.8, z + 0.8))

    def colour(t, s):
        p = Vector((s * 3.4, t * 3.4))
        for i in range(-4, 5):
            for j in range(0, 5):
                if (p - Vector((i * 0.85 + (0.42 if j % 2 else 0), j * 0.85 + 0.4))).length < 0.15:
                    return PAL["dot"]
        return PAL["bandana"]

    slab(B, S, ref, 0.0, 0.96, 14, -1.0, 1.0, 20, lambda u, v: 0.04, lambda u, v: -0.04, colour,
         under=PAL["bandana"], rim=PAL["bandana"])
    knot = Hm @ Vector((0, ring_r + 0.1, z + 0.1))
    ellipsoid(B, knot, (0.4, 0.3, 0.32), PAL["bandana"], segs=12)
    for side in (-1, 1):
        tube(B, [knot, Hm @ Vector((0.45 * side, ring_r + 0.25, z + 0.75)), Hm @ Vector((0.6 * side, ring_r - 0.1, z + 1.2))],
             [0.16, 0.12, 0.06], PAL["bandana"], n=8)


def build_spur(B, hock, shin_dir, back):
    """A strap round the hock, a shank out the back, a spiked rowel."""
    shin = Vector(shin_dir).normalized()
    torus(B, hock, along_dir(shin), 1.02, 0.1, PAL["leather"], n_big=24, n_small=6)
    back = (Vector(back) - shin * Vector(back).dot(shin)).normalized()
    start = hock + back * 0.95
    end = start + back * 0.6
    tube(B, [start, end], [0.08, 0.06], PAL["silver"], n=8)
    side = back.cross(shin).normalized()
    v0 = B.nv()
    pts_f, pts_b = [], []
    for k in range(16):
        r = 0.42 if k % 2 == 0 else 0.14
        a = 2 * math.pi * k / 16
        pts_f.append(B.v(Vector((r * math.cos(a), r * math.sin(a), 0.04))))
        pts_b.append(B.v(Vector((r * math.cos(a), r * math.sin(a), -0.04))))
    cf, cb = B.v(Vector((0, 0, 0.04))), B.v(Vector((0, 0, -0.04)))
    for k in range(16):
        k1 = (k + 1) % 16
        B.face((pts_f[k], pts_f[k1], cf), PAL["silver"])
        B.face((pts_b[k1], pts_b[k], cb), PAL["silver"])
        B.face((pts_f[k], pts_b[k], pts_b[k1], pts_f[k1]), PAL["silver"])
    B.move(v0, frame4(Matrix((back, shin, side)).transposed(), end + back * 0.3))


# ---------------------------------------------------------------- legs, claws, tail
def leg_stations(kind, j):
    """Shoulder/hip, elbow/knee, a bulge for the forearm or shin, wrist/hock, paw."""
    j = [Vector(p) for p in j]
    if kind == "arm":
        r = ((1.6, 1.6, 1.6), (1.25, 1.2, 1.2), (1.22, 1.18, 1.18), (0.92, 0.88, 0.88), (1.18, 0.5, 0.44))
    else:
        r = ((2.2, 2.2, 2.2), (1.75, 1.7, 1.7), (1.45, 1.4, 1.4), (1.12, 1.08, 1.08), (1.38, 0.56, 0.48))
    pts = [j[0], j[1], j[1].lerp(j[2], 0.42), j[2], j[3]]
    return [(p, *rr) for p, rr in zip(pts, r)]


def build_claws(B, leg):
    kind, j, paw_dir, curl = leg["kind"], leg["joints"], Vector(leg["paw_dir"]).normalized(), leg["curl"]
    grip = leg.get("grip", 1.0)        # under 1: shorter claws, hooked harder (holding something)
    paw = Vector(j[3])
    side = Vector((0, 1, 0)).cross(paw_dir)
    side = side.normalized() if side.length > 1e-6 else Vector((1, 0, 0))
    if kind == "arm":
        claws = [(-0.5, 2.0, 0.32), (0.0, 2.5, 0.37), (0.5, 2.05, 0.32)]
        reach = 0.95
    else:
        claws = [(-0.78, 1.1, 0.25), (-0.26, 1.3, 0.28), (0.26, 1.3, 0.28), (0.78, 1.1, 0.25)]
        reach = 0.95
    for off, length, rad in claws:
        base = paw + paw_dir * reach + side * off + Vector((0, 0.05, 0))
        length *= grip
        hook = 0.38 / grip
        spike(B, base, paw_dir + Vector(curl) * 0.25, length, rad, PAL["claw"], bend=Vector(curl) * length * hook)


def build_joint_caps(B, leg):
    """Armour caps over the elbows and knees."""
    j = [Vector(p) for p in leg["joints"]]
    mid = j[1]
    out = (mid - (j[0] + j[2]) / 2)
    out = out.normalized() if out.length > 1e-6 else Vector((1, 0, 0))
    r = 0.85 if leg["kind"] == "arm" else 1.1
    ellipsoid(B, mid + out * (r * 1.0), (r * 0.85, r * 0.85, r * 0.3), PAL["tile"], m3=along_dir(out), segs=16)


TAIL_RINGS = 10


def tail_rings(B, stations):
    ts = [0.1 + (0.985 - 0.1) * k / TAIL_RINGS for k in range(TAIL_RINGS + 1)]
    length = sum((Vector(a[0]) - Vector(b[0])).length for a, b in zip(stations, stations[1:]))

    def S(t, th):
        p, n, _ = lk.path_surface(stations, t, th)
        return p + n * 0.06

    def ref(t, th):
        return lk.station(stations, t)[0]

    for k in range(TAIL_RINGS):
        t0, t1 = ts[k] - 0.022, ts[k + 1]
        cols = 14

        def feat(t, th, t0=t0, t1=t1):
            to_back = (t1 - t) * length
            h = 0.14 * smooth01((0.35 - to_back) / 0.35)
            if to_back < 0.11:
                return h, PAL["lip"]
            if (t - t0) * length < 0.2:
                return h, PAL["groove"]
            fb = (th / (2 * math.pi) * cols) % 1.0
            r = lk.station(stations, t)[1]
            e = min(fb, 1 - fb) * 2 * math.pi * r / cols - 0.05
            if e < 0:
                return h, PAL["groove"]
            return h + 0.08 * smooth01(e / 0.1), shade(PAL["tile"], jitter((k, int(th / (2 * math.pi) * cols)), 0.07))

        slab(B, S, ref, t0, t1, 8, 0.0, 2 * math.pi, 56, lambda u, v: feat(u, v)[0],
             lambda u, v: -0.28, lambda u, v: feat(u, v)[1], periodic=True)
    tip, _, _, _ = lk.station(stations, 1.0)
    tan = lk.frame(stations, 0.999)[0]
    spike(B, Vector(tip) - tan * 0.3, tan, 1.0, 0.36, PAL["lip"])


# ---------------------------------------------------------------- the cannon
# Profile along the gun (local -z = the muzzle), origin at the trunnions.
CANNON = [
    (3.4, 0.0, None), (3.36, 0.17, None), (3.22, 0.31, None), (3.05, 0.35, None), (2.88, 0.3, None),
    (2.74, 0.17, "bronze_dark"), (2.62, 0.2, None), (2.52, 0.58, None), (2.44, 0.82, "bronze_dark"),
    (2.3, 0.97, "bronze_dark"), (2.02, 1.0, None), (1.96, 0.93, None), (0.62, 0.9, "bronze_dark"),
    (0.56, 0.98, "bronze_dark"), (0.36, 0.98, None), (0.3, 0.87, None), (-2.55, 0.72, None),
    (-2.85, 0.78, None), (-3.2, 0.87, "bronze_dark"), (-3.55, 0.93, "bronze_dark"), (-3.78, 0.91, "bronze_dark"),
    (-3.82, 0.56, "bore"), (-3.82, 0.48, "bore"), (-2.2, 0.48, "bore"), (-2.2, 0.0, None),
]
CANNON_SCALE = 1.15
TRUNNION = 0.0


def build_cannon(B, glow, m4):
    m4 = m4 @ Matrix.Scale(CANNON_SCALE, 4)
    lathe(B, CANNON, m4, PAL["bronze"], n=28)
    for side in (-1, 1):
        tube(B, [m4 @ Vector((0.6 * side, 0, TRUNNION)), m4 @ Vector((1.32 * side, 0, TRUNNION))], [0.3, 0.3],
             PAL["bronze_dark"], n=14)
        tube(B, [m4 @ Vector((1.28 * side, 0, TRUNNION)), m4 @ Vector((1.42 * side, 0, TRUNNION))], [0.4, 0.4],
             PAL["bronze_dark"], n=14)
    for side in (-1, 1):   # the two handles on top
        pts = [m4 @ Vector((0.32 * side, 0.85 + 0.38 * math.sin(math.pi * i / 6), 0.95 - 0.9 * i / 6)) for i in range(7)]
        tube(B, pts, [0.1] * 7, PAL["bronze_dark"], n=8)
    vent = m4 @ Vector((0, 0.95, 2.05))
    ellipsoid(B, vent, (0.12, 0.04, 0.12), PAL["bore"], m3=m4.to_3x3(), segs=10)
    up = m4.to_3x3() @ Vector((0, 1, 0))
    back = m4.to_3x3() @ Vector((0, 0, 1))
    fuse_pts = [vent, vent + up * 0.3 + back * 0.05, vent + up * 0.5 + back * 0.25, vent + up * 0.55 + back * 0.45]
    tube(B, fuse_pts, [0.05, 0.05, 0.045, 0.04], PAL["rope"], n=6)
    ellipsoid(glow, fuse_pts[-1], (0.11, 0.11, 0.11), PAL["ember"], segs=10)


# ---------------------------------------------------------------- the gun belt and bandolier
BELT_Z = 3.5          # torso z of the gun belt (round the hips once it stands)
BELT_W, BELT_T = 0.95, 0.16
STRAP_W, STRAP_T = 0.8, 0.13
CARTRIDGE = [(0.0, 0.0, "brass"), (0.0, 0.15, "brass"), (0.58, 0.15, "brass"), (0.6, 0.12, "lead"),
             (0.76, 0.1, "lead"), (0.9, 0.0, None)]


def core_at(z, th, off=0.0):
    """Torso space: a point on the soft body round z (angle th, 0 = its right,
    -pi/2 = the belly) and its outward direction."""
    p, d = lk.surface(CORE_KEYS, CORE_Z[0], CORE_Z[1], (z - CORE_Z[0]) / (CORE_Z[1] - CORE_Z[0]), th)
    return p + d * off, d


def ribbon(B, pts, across, width, thick, colour, edge, closed):
    """A strap through pts [(point, outward)], `across` its width (a vector
    or one per point), standing `thick` off the surface."""
    rows = []
    for i, (p, n) in enumerate(pts):
        a = across[i] if isinstance(across, list) else across
        rows.append([B.v(p - a * width / 2), B.v(p + a * width / 2),
                     B.v(p + n * thick + a * width / 2), B.v(p + n * thick - a * width / 2)])
    count = len(rows) if closed else len(rows) - 1
    for i in range(count):
        a, b = rows[i], rows[(i + 1) % len(rows)]
        B.face((a[3], a[2], b[2], b[3]), colour)
        B.face((a[0], b[0], b[1], a[1]), edge)
        B.face((a[1], b[1], b[2], a[2]), edge)
        B.face((a[0], a[3], b[3], b[0]), edge)
    if not closed:
        for r in (rows[0], rows[-1]):
            B.face(r, edge)


def cartridge(B, base, axis):
    lathe(B, CARTRIDGE, frame4(along_dir(axis), base), PAL["brass"], n=10)


def build_gun_belt(B):
    """Torso space. A leather gun belt round the hips: over the shell behind,
    under the belly in front, a big brass buckle, cartridges in loops either
    side of it, a pouch on the left hip."""
    mp = StandMap()
    loop = []
    for i in range(49):
        phi = math.pi - PHI_MIN - (math.pi - 2 * PHI_MIN) * i / 48
        q = mp.S(BELT_Z, phi)
        n = (q - mp.ref(BELT_Z, phi)).normalized()
        loop.append((q + n * (TILE_H + 0.3), n))
    for i in range(1, 40):
        th = -0.75 - (math.pi - 1.5) * i / 40
        loop.append(core_at(BELT_Z, th, 0.1))
    ribbon(B, loop, Vector((0, 0, 1)), BELT_W, BELT_T, PAL["leather"], PAL["leather_dark"], True)
    c, d = core_at(BELT_Z, -math.pi / 2, 0.1 + BELT_T)
    m3 = Matrix((Vector((1, 0, 0)), d, Vector((0, 0, 1)))).transposed()
    box(B, frame4(m3, c + d * 0.06), (1.7, 0.14, 1.3), PAL["brass"])
    box(B, frame4(m3, c + d * 0.12), (1.05, 0.12, 0.72), PAL["leather_dark"])
    box(B, frame4(m3, c + d * 0.17), (0.14, 0.12, 0.84), PAL["brass"])
    for th in [-0.95 - 0.13 * k for k in range(4)] + [-math.pi + 0.95 + 0.13 * k for k in range(4)]:
        q, d = core_at(BELT_Z, th, 0.1 + BELT_T + 0.12)
        cartridge(B, q + Vector((0, 0, 0.45)), Vector((0, 0, -1)))
    q, d = core_at(BELT_Z + 0.75, -math.pi + 0.75, 0.55)
    side = Vector((0, 0, 1)).cross(d).normalized()
    m3 = Matrix((side, Vector((0, 0, -1)), d)).transposed()
    ellipsoid(B, q, (0.7, 0.85, 0.45), PAL["leather"], m3=m3, segs=18)
    ellipsoid(B, q + Vector((0, 0, -0.42)) + d * 0.1, (0.74, 0.4, 0.42), PAL["leather_dark"], m3=m3, segs=18)
    ellipsoid(B, q + Vector((0, 0, -0.2)) + d * 0.48, (0.1, 0.1, 0.05), PAL["brass"], m3=m3, segs=8)


def build_bandolier(B):
    """Torso space. A bandolier from the left shoulder down across the belly
    to the right hip, cartridges laid across it."""
    pts, n = [], 40
    for i in range(n + 1):
        f = i / n
        pts.append(core_at(-3.2 + 6.4 * f, -math.pi + 0.85 + (math.pi - 1.7) * f, 0.14))
    across = []
    for i, (q, d) in enumerate(pts):
        tan = pts[min(i + 1, n)][0] - pts[max(i - 1, 0)][0]
        across.append(d.cross(tan).normalized())
    ribbon(B, pts, across, STRAP_W, STRAP_T, PAL["leather"], PAL["leather_dark"], False)
    for i in range(4, n - 3, 3):
        q, d = pts[i]
        a = across[i]
        cartridge(B, q + d * (STRAP_T + 0.12) - a * 0.45, a)


def figure(at):
    """A player-sized stand-in (about 5.2 studs tall) for scale."""
    B = Build()
    c = PAL["figure"]
    x, z = at[0], at[2]
    box(B, frame4(Matrix.Identity(3), (x - 0.5, 1.0, z)), (0.95, 2.0, 0.95), c)
    box(B, frame4(Matrix.Identity(3), (x + 0.5, 1.0, z)), (0.95, 2.0, 0.95), c)
    box(B, frame4(Matrix.Identity(3), (x, 3.0, z)), (2.0, 2.0, 1.0), c)
    box(B, frame4(Matrix.Identity(3), (x - 1.5, 3.0, z)), (0.95, 2.0, 0.95), c)
    box(B, frame4(Matrix.Identity(3), (x + 1.5, 3.0, z)), (0.95, 2.0, 0.95), c)
    ellipsoid(B, (x, 4.6, z), (0.62, 0.6, 0.62), c, segs=14)
    return B.finish("Figure", sharp=40)


# ---------------------------------------------------------------- the upright pose
UPRIGHT = math.radians(84)          # the torso tipped up from lying flat: standing, a touch forward
HEAD_SCALE = 1.22                   # cartoon proportions: a big head on the body so the face reads
HIP = Vector((0, 4.5, 4.6))         # torso space: the hip line
HIP_HEIGHT = 5.4


def neck_frame(top, bottom):
    """Origin at `top`; +z down the neck to `bottom`, +y toward its back."""
    along = (bottom - top).normalized()
    up = Vector((0, 1, 0))
    up = (up - along * up.dot(along)).normalized()
    return frame4(Matrix((up.cross(along), up, along)).transposed(), top)


def stand_pose():
    """Standing up like a gunslinger: the shell on its back, the cannon
    tucked under its right arm (the barrel clamped between arm and chest, the
    paw under it), the left paw resting by its gun belt, the tail behind it on
    the ground."""
    T = Matrix.Translation((0, HIP_HEIGHT, 0)) @ Matrix.Rotation(UPRIGHT, 4, "X") @ Matrix.Translation(-HIP)
    exit_ = T @ Vector((0, 5.2, -5.6))
    J = exit_ + Vector((0, 1.0, -1.1))
    Hm = (Matrix.Translation(J) @ Matrix.Rotation(math.radians(-6), 4, "Y") @ Matrix.Rotation(math.radians(-10), 4, "X")
          @ Matrix.Rotation(math.radians(3), 4, "Z") @ Matrix.Scale(HEAD_SCALE, 4))
    neck = [(T @ Vector((0, 5.0, -3.6)), 2.3, 2.2, 2.2), (exit_, 2.15, 2.05, 2.1),
            (Hm @ Vector((0, 0.1, 1.1)), 2.05, 1.85, 1.9), (Hm @ Vector((0, 0.1, -0.3)), 1.9, 1.7, 1.7)]
    cannon = (Matrix.Translation((3.0, 10.1, -5.6)) @ Matrix.Rotation(math.radians(5), 4, "Y")
              @ Matrix.Rotation(math.radians(-8), 4, "X"))
    legs = []
    for side in (-1, 1):
        s = T @ Vector((3.0 * side, 4.6, -3.4))
        if side > 0:      # the gun arm: over the breech, along the barrel, the paw under it
            j = [s, Vector((5.2, 11.3, -2.2)), Vector((4.7, 9.5, -5.2)), Vector((4.1, 9.15, -6.2))]
            legs.append({"kind": "arm", "side": side, "joints": j, "stations": leg_stations("arm", j),
                         "paw_dir": (-0.8, 0.3, -0.5), "curl": (0, 1.0, 0), "grip": 0.7})
        else:             # the free arm: elbow out, the paw hooked in the bandolier
            j = [s, Vector((-5.0, 11.0, -1.8)), Vector((-3.1, 11.0, -3.6)), Vector((-2.3, 11.3, -4.1))]
            legs.append({"kind": "arm", "side": side, "joints": j, "stations": leg_stations("arm", j),
                         "paw_dir": (0.45, -0.55, -0.55), "curl": (0, -1.0, 0.4), "grip": 0.6})
        hip = T @ Vector((3.2 * side, 4.5, 4.6))
        j = [hip, Vector((3.95 * side, 3.1, -1.3)), Vector((3.95 * side, 1.25, 0.5)), Vector((4.15 * side, 0.52, -0.9))]
        legs.append({"kind": "leg", "side": side, "joints": j, "stations": leg_stations("leg", j),
                     "paw_dir": (0.08 * side, -0.2, -1), "curl": (0, -1, 0)})
    tail = [(T @ Vector((0, 4.25, 6.0)), 1.95, 1.95, 1.95), (T @ Vector((0, 4.05, 7.3)), 1.6, 1.6, 1.6),
            (Vector((0, 1.35, 2.2)), 1.15, 1.15, 1.15), (Vector((0, 0.78, 4.5)), 0.8, 0.8, 0.8),
            (Vector((0, 0.5, 6.6)), 0.48, 0.48, 0.48), (Vector((0, 0.38, 8.0)), 0.24, 0.24, 0.24)]
    return {"name": "stand", "T": T, "H": Hm, "N": neck_frame(J, exit_), "neck": neck, "legs": legs,
            "tail": tail, "cannon": cannon}


# ---------------------------------------------------------------- building a pose
def build_pose(pose):
    objs = []
    hard = Build()       # shell, head shield, claws: all the hard parts
    glow = Build()       # the ember and the fuse spark (Neon in game)
    dress = Build()      # hat, cigar, bandana, gun belt, bandolier, spurs
    mp = StandMap()
    T, Hm = pose["T"], pose["H"]
    v0 = hard.nv()
    build_shell(hard, mp)
    collar_spikes(hard, mp)
    hard.move(v0, T)
    v0 = dress.nv()
    build_gun_belt(dress)
    build_bandolier(dress)
    dress.move(v0, T)
    head_shield(hard, Hm)
    eyes(hard, Hm)
    ears(hard, Hm)
    nose(hard, Hm)
    gold_tooth(dress, Hm)
    lip_line(dress, Hm)
    for leg in pose["legs"]:
        build_claws(hard, leg)
        build_joint_caps(hard, leg)
        if leg["kind"] == "leg":
            j = [Vector(p) for p in leg["joints"]]
            build_spur(dress, j[2], j[1] - j[2], Vector((0, 0, 1)))
    tail_rings(hard, pose["tail"])
    build_hat(dress, Hm, ear_holes(Hm))
    ember_at = build_cigar(dress, Hm, glow)
    build_bandana(dress, pose["N"])
    cannon = Build()
    build_cannon(cannon, glow, pose["cannon"])
    objs.append(soft_body(pose))
    objs.append(hard.finish("Armour", sharp=50))
    objs.append(dress.finish("Dress", sharp=50))
    objs.append(cannon.finish("Cannon", sharp=40))
    objs.append(glow.finish("Glow"))
    pose["ember"] = ember_at
    return objs


def build_ball():
    """Curled up: the shell wraps round into a ball; the head shield and the
    tail plug the gap at its front-bottom, the eyes and the cigar peek out."""
    hard, glow, dress = Build(), Build(), Build()
    mp = BallMap()
    build_shell(hard, mp)
    ellipsoid(hard, BALL_C, (BALL_R - 0.35,) * 3, PAL["leg"], segs=40)    # the tucked-in body, seen at the ball's sides
    gap0 = BALL_FRONT + math.radians(2)
    gap1 = BALL_FRONT + (2 * math.pi - BALL_SPAN) + math.radians(2)
    head_end = gap0 + (gap1 - gap0) * 0.52

    def S(a, lam):
        return BALL_C + ball_dir(a, lam) * (BALL_R + 0.02)

    def ref(a, lam):
        return BALL_C

    def head_feat(a, lam):
        aa = (a - gap0) * BALL_R
        bb = lam * BALL_R
        edge = min((a - gap0) * BALL_R, (head_end - a) * BALL_R, (BALL_LAT - abs(lam)) * BALL_R)
        h = 0.08 * smooth01(1 - edge / 0.35)
        if edge < 0.14:
            return h, PAL["lip"]
        e, key = tile_at(aa, bb + 0.25, 0.55, 0.5, True, 0.09)
        if e < 0:
            return h, PAL["groove"]
        return h + 0.09 * smooth01(e / 0.1), shade(PAL["tile"], jitter(key, 0.07))

    slab(hard, S, ref, gap0 - 0.03, head_end, 30, -BALL_LAT, BALL_LAT, 70,
         lambda u, v: head_feat(u, v)[0], lambda u, v: -0.3, lambda u, v: head_feat(u, v)[1])
    lam_t = BALL_LAT

    def tail_feat(a, lam):
        aa = (a - head_end) * BALL_R
        ring = (aa / 0.75) % 1.0
        h = 0.12 * smooth01((ring - 0.6) / 0.4)
        if ring > 0.86:
            return h, PAL["lip"]
        if ring < 0.12:
            return h, PAL["groove"]
        return h, shade(PAL["tile"], jitter((int(aa / 0.75), int(lam * 9)), 0.07))

    slab(hard, S, ref, head_end - 0.02, gap1 + 0.05, 34, -lam_t, lam_t, 70,
         lambda u, v: tail_feat(u, v)[0], lambda u, v: -0.3, lambda u, v: tail_feat(u, v)[1])
    for side in (-1, 1):
        def P(lam, psi, side=side):
            return BALL_C + Vector((side * math.sin(lam), math.cos(lam) * math.cos(psi),
                                    math.cos(lam) * math.sin(psi))) * (BALL_R + 0.03)

        def cap_feat(lam, psi):
            a = (math.pi / 2 - lam) * BALL_R             # studs from the pole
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
            return h + 0.1 * (1 - (1 - min(e / 0.25, 1.0)) ** 2), shade(PAL["tile"], jitter((ring, int(fb * 100)), 0.07))

        slab(hard, P, ref, math.pi / 2 - 0.02, BALL_LAT - 0.05, 26, 0.0, 2 * math.pi, 90,
             lambda u, v: cap_feat(u, v)[0], lambda u, v: -0.3, lambda u, v: cap_feat(u, v)[1], periodic=True)
        ellipsoid(hard, BALL_C + Vector((side * (BALL_R + 0.05), 0, 0)), (0.32, 0.62, 0.62), PAL["lip"], segs=18)
    eye_a = gap0 + math.radians(5)
    for side in (-1, 1):
        at = BALL_C + ball_dir(eye_a, side * math.radians(13)) * (BALL_R + 0.12)
        out = ball_dir(eye_a, side * math.radians(13))
        ellipsoid(hard, at, (0.34, 0.34, 0.34), PAL["eye"], segs=14)
        ellipsoid(hard, at + out * 0.3, (0.12, 0.13, 0.06), PAL["pupil"], m3=basis(out), segs=10)
        up = ball_dir(eye_a - 0.25, side * math.radians(13)) - out
        ellipsoid(hard, at + up.normalized() * 0.2 + out * 0.08, (0.45, 0.24, 0.42), PAL["tile"], m3=basis(out), segs=12)
    # the cigar pokes out of the gap, its ember lit
    cig_a = gap0 + math.radians(12)
    start = BALL_C + ball_dir(cig_a, math.radians(18)) * (BALL_R - 0.6)
    d = (ball_dir(cig_a, math.radians(18)) + Vector((0.55, 0.35, -0.2))).normalized()
    cigar(dress, glow, frame4(along_dir(d), start))
    return [hard.finish("Armour", sharp=50), dress.finish("Dress", sharp=50), glow.finish("Glow")]


# ---------------------------------------------------------------- review renders
def to_linear_colours():
    for ob in bpy.context.scene.objects:
        attr = ob.data.color_attributes.get("Col") if ob.type == "MESH" else None
        if attr:
            arr = np.zeros(len(attr.data) * 4, dtype=np.float32)
            attr.data.foreach_get("color", arr)
            rgb = arr.reshape(-1, 4)
            c = rgb[:, :3]
            rgb[:, :3] = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
            attr.data.foreach_set("color", arr)


def render(sets, poses):
    scene = bpy.context.scene
    scene.display.shading.color_type = "VERTEX"
    G = Build()
    quad = [G.v(Vector(p)) for p in ((-2000, 0, -2000), (-2000, 0, 2000), (2000, 0, 2000), (2000, 0, -2000))]
    G.face(quad, PAL["ground"])
    G.finish("Ground", fix_normals=False)
    fig = figure((0, 0, 0))
    fig.hide_render = True
    to_linear_colours()

    def show(name):
        for key, objs in sets.items():
            for o in objs:
                o.hide_render = key != name

    def shot(name, loc, look, lens=35):
        scene.camera = lk.camera(f"Cam_{name}", tuple(loc), tuple(look), lens)
        scene.render.filepath = os.path.join(OUT, f"armadillo_{name}.png")
        bpy.ops.render.render(write_still=True)

    if "stand" in sets:
        show("stand")
        Hm = poses["stand"]["H"]
        shot("stand_hero", (21, 10, -33), (0, 10.2, -1.5), 30)
        shot("stand_low", (13, 2.5, -26), (0, 11.5, -2), 28)
        shot("stand_side", (41, 11, -2), (0, 10.0, 0.5), 32)
        shot("stand_front", (2, 10.5, -44), (0, 10.5, -2), 32)
        shot("stand_back", (-22, 14, 31), (0, 9.5, 0.5), 30)
        head = Hm @ Vector((0, 0.6, -2.4))
        r = Hm.to_3x3()
        shot("head_34", head + r @ Vector((4.6, 1.6, -6.6)), head, 38)
        shot("head_side", head + r @ Vector((8.6, 0.6, -0.4)), head, 38)
        shot("head_left", head + r @ Vector((-8.6, 0.6, -0.4)), head, 38)
        shot("head_front", head + r @ Vector((0.6, 1.2, -8.8)), head + r @ Vector((0, -0.1, 0)), 38)
        shot("hat", head + r @ Vector((6.5, 7.5, -4.5)), head + r @ Vector((0, 2.2, 0.6)), 34)
        fig.hide_render = False
        fig.location = lk.to_blender((-8.0, 0, -9.0))
        shot("scale", (16, 9, -40), (-2.5, 9.5, -3), 30)
        fig.location = (0, 0, 0)
        fig.hide_render = True
    if "ball" in sets:
        show("ball")
        shot("ball_34", (13, 7.5, -15), (0, 5.4, 0), 32)
        shot("ball_side", (23, 6, 0.5), (0, 5.6, 0), 32)
        shot("ball_front", (3, 2.8, -19), (0, 4.6, 0), 32)
    print("rendered")


def main():
    global HAT_LIFT
    HAT_LIFT = measure_hat_lift()
    print(f"hat lifted {HAT_LIFT:.3f} so the brim clears the head")
    lk.reset_scene()
    sets, poses = {}, {}
    if "stand" in POSES:
        poses["stand"] = stand_pose()
        sets["stand"] = build_pose(poses["stand"])
    if "ball" in POSES:
        sets["ball"] = build_ball()
    for key, objs in sets.items():
        tris = {o.name: sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs}
        print(key, tris)
    if DO_RENDER:
        render(sets, poses)


main()
