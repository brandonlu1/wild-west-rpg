"""
Rattlesnakes, v4: rebuilt from scratch (user, 2026-12-01: "look at all the
images i gave you, and the requirements i want, and rebuild the rattlesnake
completely from scratch").

Requirements gathered from the user, in their words:
  "as good as the scorpion"; "longer, and less chode-like ... feel long and
  slither and be able to coil up"; "i still want it to be thick"; "redo the
  head and make it look smooth and connected to the body"; and three head
  references ("this is how i want the head to look"): a dorsal photo of a
  rattlesnake head, a taxidermy western diamondback with its mouth open, and
  a striking-snake drawing.

What the references share, and what this builds:
  Scales   the whole animal is SCALES. The skin is a lattice of real scale
           geometry, each scale its own raised, keeled facet with its own
           colour (mesh vertex colours, no textures), wide belly scutes
           underneath. The diamondback pattern is painted per scale, so the
           diamonds follow the scale rows like a real snake's.
  Head     a spade from above: big round jowls, a hard pinch to the neck, a
           short blunt snout. A flat top with a sharp canthal ridge running
           from the brow to the nostril; a big supraocular shield that hangs
           over a deep-set eye; a dark heat pit between eye and nostril; big
           rectangular lip scales along both jaws; snout plates; a dark band
           from the eye to the corner of the mouth.
  Mouth    the lower jaw is the lower half of the head (a wide pale spoon),
           not a tray under it: shut, the two halves make the head; open, the
           mouth is a wide pale-pink gape with long hooked fangs in fleshy
           sheaths at the front of the upper jaw and small teeth below.
  Body     one skin from the snout to the rattle (the head's section blends
           into the body's across the neck); long (28 segments) and thick;
           black and white tail rings; a lobed rattle.

Contract with the game (Client SnakeRenderer, unchanged): each body lies
straight, head at -z, spine joint k at (0, 1, k), joint 0 = the back of the
head. Bones: Seg1 (root), Head (joint 0 to the snout), Seg2..Seg28. One
skinned `Body`; rigid MeshParts built in place in the rest pose ride a bone;
Jaw swings on `hinge`; Fangs are built down (open) and fold back about
`fangRoot`; the Tongue is built at the origin along -z. Pieces with role
"paint" (and the Body, `painted = true`) carry their own colours: the game
leaves them white. The mouth's lining is cut out into its own pieces (user,
2026-12-03: "make the snakes shiny except the inside of the mouthes"):
`Palate` (the roof and the throat inside the head, on the Head bone) and
`Mouth` (the floor, swinging with the Jaw); the game draws those matte and
the rest shiny.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/snake.py -- <out folder> [render] [export] [snake] [giant]
  export writes <out>/Snake.glb, <out>/GiantSnake.glb and (with both)
  src/ReplicatedStorage/Shared/Tables/SnakeMesh.luau
"""

import math
import os
import sys
from functools import lru_cache

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bmesh  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import loftkit as lk  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
FLAGS = ARGS[1:]
DO_RENDER = "render" in FLAGS
DO_EXPORT = "export" in FLAGS
ONLY = [b for b in ("snake", "giant") if b in FLAGS] or ["snake", "giant"]
os.makedirs(OUT, exist_ok=True)
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "SnakeMesh.luau")

N = 28           # body segments (must equal Shared.Monsters.Snake.SEGMENTS)
Y = 1.0          # the spine's height in the rest pose
J, JA, JB = 14, 5, 9   # scale half-columns: top 0..JA (to the brow), cheek JA..JB (to the widest point), flank JB..J (to the lip / belly edge)
ASPECT = 1.45    # scale length / width
HEAD_LEN = 3.0   # at head factor 1
BELLY = 0.8      # Client SnakeRenderer: the spine sits this many radii above the ground
NECK = 3         # Shared.Monsters.Snake.NECK
HEAD_ONLY = -0.1  # x head factor: skin ahead of this z rides the Head bone alone (build)

SNAKE = {
    "file": "Snake.glb", "giant": False, "head": 0.765, "rattle": 1.0,   # head 1.0, then 0.85, then 0.765 (user 2026-12-01: smaller, then "make the head smaller again please. by 10%")
    "neck": 0.45, "peak": 0.88, "tip": 0.2,
    "pal": {
        "base": (176, 146, 104), "inner": (156, 124, 86), "mid": (122, 92, 64), "dark": (64, 46, 36),
        "rim": (234, 220, 186), "blotch": (126, 98, 70), "low": (198, 174, 136), "belly": (236, 226, 196),
        "tail_dark": (40, 34, 32), "tail_pale": (238, 234, 224), "stripe": (72, 52, 40), "stripe_edge": (230, 216, 182),
        "lip": (228, 214, 180), "head": (160, 130, 92), "plate": (184, 156, 114), "brow": (146, 116, 82),
        "pit": (28, 20, 18), "palate": (226, 164, 164), "throat": (150, 72, 84), "floor": (234, 194, 184),
        "fang": (244, 240, 228), "sheath": (226, 150, 152), "chin": (238, 228, 200),
    },
    "preview": {"eye": (255, 170, 40), "tongue": (50, 22, 28), "rattle": (190, 168, 124), "horn": (214, 200, 172)},
}
GIANT = {
    "file": "GiantSnake.glb", "giant": True, "head": 0.9, "rattle": 1.3,   # head 1.15, then 1.0, then 0.9 (2026-12-01)
    "neck": 0.52, "peak": 1.02, "tip": 0.24,
    "pal": {
        "base": (158, 90, 56), "inner": (132, 70, 44), "mid": (102, 52, 36), "dark": (44, 28, 24),
        "rim": (228, 188, 134), "blotch": (112, 60, 40), "low": (180, 118, 78), "belly": (226, 198, 158),
        "tail_dark": (34, 28, 28), "tail_pale": (232, 222, 204), "stripe": (52, 32, 26), "stripe_edge": (222, 178, 126),
        "lip": (216, 174, 126), "head": (142, 78, 50), "plate": (168, 100, 64), "brow": (126, 66, 42),
        "pit": (24, 16, 16), "palate": (216, 142, 142), "throat": (136, 52, 64), "floor": (228, 178, 168),
        "fang": (244, 240, 228), "sheath": (214, 130, 132), "chin": (228, 204, 168),
    },
    "preview": {"eye": (255, 40, 24), "tongue": (40, 16, 20), "rattle": (150, 130, 100), "horn": (214, 200, 172)},
}
BODIES = {"snake": SNAKE, "giant": GIANT}


def smooth(t):
    t = min(max(t, 0.0), 1.0)
    return t * t * (3 - 2 * t)


def profile(spec):
    """Each segment's radius: neck -> peak at 35% of the length -> long taper."""
    out = []
    for k in range(1, N + 1):
        u = (k - 0.5) / N
        if u < 0.35:
            r = spec["neck"] + (spec["peak"] - spec["neck"]) * math.sin(u / 0.35 * math.pi / 2) ** 1.4
        else:
            r = spec["peak"] + (spec["tip"] - spec["peak"]) * ((u - 0.35) / 0.65) ** 1.6
        out.append(round(r, 3))
    return out


for _spec in BODIES.values():
    _spec["radius"] = profile(_spec)


def radius_at(spec, z):
    r = spec["radius"]
    keys = [{"t": -0.4, "r": r[0] * 0.92}, {"t": 0.5, "r": r[0]}]
    keys += [{"t": k - 0.5, "r": r[k - 1]} for k in range(2, N + 1)]
    keys += [{"t": N + 0.45, "r": r[-1] * 0.6}]
    return lk.catmull(keys, z, "r")


# ---------------------------------------------------------------- the head's shape (head factor 1, Roblox axes)
# Each station (z) is a half cross-section through four points: T the top
# centre, B the brow / canthal edge, S the widest point, L the lip. `sharp`
# is how hard the brow edge is (1 in front of the eye: the canthal ridge; 0
# over the round jowls).
HEAD_FIELDS = ("yt", "xb", "yb", "xs", "ys", "xl", "yl", "sharp")
HEAD_KEYS = [dict(t=z, **dict(zip(HEAD_FIELDS, v))) for z, v in [
    (-2.88, (1.27, 0.28, 1.22, 0.38, 1.03, 0.34, 0.905, 0.7)),   # snout front: blunt and tall
    (-2.60, (1.38, 0.40, 1.33, 0.55, 1.05, 0.51, 0.905, 1.0)),   # nostril
    (-2.15, (1.50, 0.52, 1.45, 0.70, 1.07, 0.66, 0.910, 1.0)),   # pit
    (-1.72, (1.60, 0.64, 1.54, 0.83, 1.08, 0.79, 0.915, 1.0)),   # eye
    (-1.30, (1.68, 0.76, 1.58, 1.02, 1.07, 0.96, 0.900, 0.45)),  # behind the eye
    (-0.80, (1.74, 0.84, 1.59, 1.19, 1.05, 1.10, 0.850, 0.1)),   # jowl
    (-0.35, (1.74, 0.84, 1.56, 1.24, 1.01, 1.13, 0.780, 0.0)),   # jowl at its widest: the corner of the mouth
    (0.10, (1.66, 0.72, 1.48, 1.08, 0.99, 0.97, 0.760, 0.0)),
    (0.65, (1.50, 0.50, 1.35, 0.68, 0.99, 0.58, 0.755, 0.0)),    # the pinch
    (1.50, (1.405, 0.36, 1.28, 0.52, 1.00, 0.40, 0.750, 0.0)),   # neck
]]
ZC = -0.35   # the corner of the mouth (the jaw's hinge)
EYE = (-1.72, 6.7)  # (z, u) on the cheek, under the brow shield
EYE_R, EYE_SUNK = 0.17, 0.065


@lru_cache(maxsize=None)
def head_fields(zh):
    f = {name: lk.catmull(HEAD_KEYS, zh, name) for name in HEAD_FIELDS}
    f["sharp"] = min(max(f["sharp"], 0.0), 1.0)
    return f


def _bez(p, t):
    u = 1 - t
    return p[0] * (u * u * u) + p[1] * (3 * u * u * t) + p[2] * (3 * u * t * t) + p[3] * (t * t * t)


def _lut(p, n=12):
    pts = [_bez(p, k / n) for k in range(n + 1)]
    cum = [0.0]
    for a, b in zip(pts, pts[1:]):
        cum.append(cum[-1] + (b - a).length)
    return cum


def _at_fraction(p, cum, s):
    """Point at arc-length fraction s along the Bezier."""
    target = s * cum[-1]
    n = len(cum) - 1
    for k in range(n):
        if cum[k + 1] >= target or k == n - 1:
            span = cum[k + 1] - cum[k]
            f = (target - cum[k]) / span if span > 1e-9 else 0.0
            return _bez(p, (k + min(max(f, 0.0), 1.0)) / n)
    return p[3]


@lru_cache(maxsize=None)
def head_curve(zh):
    f = head_fields(zh)
    T, B = Vector((0.0, f["yt"])), Vector((f["xb"], f["yb"]))
    S, L = Vector((f["xs"], f["ys"])), Vector((f["xl"], f["yl"]))
    sh = f["sharp"]
    through = (S - T).normalized()                 # the tangent of a smooth, round brow
    chord = (B - T).normalized()
    d_a = (through.lerp(chord, sh)).normalized()
    h_a = 0.36 * (B - T).length
    seg_a = (T, T + Vector((h_a * 1.1, 0.0)), B - d_a * h_a, B)   # the flat top
    steep = Vector(((S.x - B.x) * 0.55, S.y - B.y)).normalized()
    d_b = (through.lerp(steep, sh)).normalized()
    h_b = 0.36 * (S - B).length
    seg_b = (B, B + d_b * h_b, S + Vector((0.0, h_b)), S)         # the cheek
    h_c = 0.4 * (S - L).length
    seg_c = (S, S - Vector((0.0, h_c)), L + Vector(((S.x - L.x) * 0.6, (S.y - L.y) * 0.3)), L)  # in to the lip
    segs = (seg_a, seg_b, seg_c)
    return segs, tuple(tuple(_lut(s)) for s in segs)


def head_xy(zh, u):
    segs, luts = head_curve(round(zh, 4))
    if u <= JA:
        k, s = 0, u / JA
    elif u <= JB:
        k, s = 1, (u - JA) / (JB - JA)
    else:
        k, s = 2, (u - JB) / (J - JB)
    p = _at_fraction(segs[k], luts[k], min(max(s, 0.0), 1.0))
    return p.x, p.y


def body_xy(r, u):
    """The body's section on the same three stretches: top 90..52 degrees,
    then to the widest point (0), then down to the belly edge (-42)."""
    if u <= JA:
        phi = 90 - 38 * u / JA
    elif u <= JB:
        phi = 52 - 52 * (u - JA) / (JB - JA)
    else:
        phi = -42 * (u - JB) / (J - JB)
    phi = math.radians(phi)
    e = 2 / 2.4
    x = 1.15 * r * abs(math.cos(phi)) ** e
    s = math.sin(phi)
    y = Y + (0.9 * r * s ** e if s >= 0 else -0.78 * r * (-s) ** e)
    return x, y


def P(spec, z, u):
    """The skin: the point at length z, lattice column u (0 = the middle of
    the back, +-J = the lip / belly edge). The head's section turns into the
    body's across the neck, so it is one surface from the snout to the rattle."""
    g = spec["head"]
    zh = z / g
    a = min(abs(u), J)
    w = 1 - smooth((zh + 0.1) / 1.5)
    x = y = 0.0
    if w > 0:
        hx, hy = head_xy(min(zh, 1.5), a)
        x, y = hx * g * w, (Y + (hy - Y) * g) * w
    if w < 1:
        bx, by = body_xy(radius_at(spec, max(z, -0.4)), a)
        x, y = x + bx * (1 - w), y + by * (1 - w)
    return Vector((x if u >= 0 else -x, y, z))


def P_normal(spec, z, u):
    lo, hi = max(u - 0.08, -J), min(u + 0.08, J)
    du = P(spec, z, hi) - P(spec, z, lo)
    dz = P(spec, z + 0.01, u) - P(spec, z - 0.01, u)
    n = du.cross(dz)
    if n.length < 1e-9:
        return Vector((0, 1, 0))
    n.normalize()
    out = P(spec, z, u) - Vector((0, Y + 0.1, z))
    return n if n.dot(out) >= 0 else -n


def throat(spec, z):
    """0 inside the mouth, 1 on the body: where the roof of the mouth has
    become the belly."""
    return smooth((z / spec["head"] + 0.45) / 1.0)


def Q(spec, z, v):
    """The underside between the two lips / belly edges (v -1..1): the roof
    of the mouth on the head, the belly on the body."""
    g = spec["head"]
    lip = P(spec, z, J)
    arch = 0.10 * g * smooth((z / g + 2.95) / 0.5)
    drop_body = (Y - 0.78 * radius_at(spec, max(z, -0.4))) - lip.y
    th = throat(spec, z)
    drop = arch * (1 - th) + drop_body * th
    return Vector((lip.x * v, lip.y + drop * (1 - abs(v) ** 2.2), z))


# ---------------------------------------------------------------- mesh building with colours
class Build:
    """A bmesh with a colour layer. Faces are made from their own vertices
    (islands), so each scale shades and colours on its own."""

    def __init__(self):
        self.bm = bmesh.new()
        self.col = self.bm.loops.layers.float_color.new("Col")
        self.painted = set()

    def v(self, p):
        return self.bm.verts.new(lk.to_blender(p))

    def poly(self, verts, colour, want):
        """A face through `verts` facing `want` (Roblox-space direction)."""
        vs = list(verts)
        nb = (vs[1].co - vs[0].co).cross(vs[-1].co - vs[0].co)
        if nb.dot(lk.to_blender(want)) < 0:
            vs.reverse()
        try:
            f = self.bm.faces.new(vs)
        except ValueError:
            return None
        c = (colour[0] / 255, colour[1] / 255, colour[2] / 255, 1.0)
        for loop in f.loops:
            loop[self.col] = c
        self.painted.add(f)
        return f

    def finish(self, name, default=(255, 255, 255)):
        bm = self.bm
        rest = [f for f in bm.faces if f not in self.painted]
        if rest:
            bmesh.ops.recalc_face_normals(bm, faces=rest)
            c = (default[0] / 255, default[1] / 255, default[2] / 255, 1.0)
            for f in rest:
                for loop in f.loops:
                    loop[self.col] = c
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


def shade(colour, f):
    return tuple(min(max(int(c * f), 0), 255) for c in colour)


def noise(i, j):
    """A steady pseudo-random 0..1 per scale."""
    h = (i * 73856093) ^ (j * 19349663) ^ 0x5bd1e995
    return ((h * 2654435761) & 0xFFFF) / 0xFFFF


def scales(B, grid, normals, colour_of, relief=0.3):
    """One raised, keeled scale per lattice diamond. grid[i][jj] are the
    lattice points (rows along, columns around); a scale sits on every point
    with i + j even and reaches to its four neighbours."""
    rows, cols = len(grid), len(grid[0])
    for i in range(rows):
        for jj in range(cols):
            if (i + jj) % 2:
                continue
            c = grid[i][jj]
            front = grid[i - 1][jj] if i > 0 else None
            back = grid[i + 1][jj] if i < rows - 1 else None
            left = grid[i][jj - 1] if jj > 0 else None
            right = grid[i][jj + 1] if jj < cols - 1 else None
            ring = []
            for p in (front, right, back, left):
                p = c if p is None else p
                if not ring or (p - ring[-1]).length > 1e-7:
                    ring.append(p)
            if len(ring) > 1 and (ring[0] - ring[-1]).length <= 1e-7:
                ring.pop()
            if len(ring) < 3:
                continue
            centre = Vector((0, 0, 0))
            for p in ring:
                centre += p
            centre /= len(ring)
            n = normals[i][jj]
            half = ((right if right is not None else c) - (left if left is not None else c)).length
            half *= 0.5 if (left is not None and right is not None) else 1.0
            keel = centre * 0.68 + (back if back is not None else c) * 0.32 + n * (relief * half)
            colour = colour_of(i, jj)
            vs = [B.v(p) for p in ring]
            vk = B.v(keel)
            for a in range(len(vs)):
                B.poly((vs[a], vs[(a + 1) % len(vs)], vk), colour, n)


def shield(B, surf, normal, zc, uc, dz, du, h, colour, n=10, power=3.0, hood=0.0, ulo=-J, uhi=J, skirt=0.03):
    """A big scale plate lying on a surface: a raised, slightly domed shield
    with a skirt down into the skin. `hood` pushes the edge away from the
    middle of the back outward (the brow's ledge over the eye)."""
    e = 2 / power

    def at(k, s):
        a = 2 * math.pi * k / n
        cz, cu = lk.spow(math.cos(a), e), lk.spow(math.sin(a), e)
        return zc + dz * cz * s, min(max(uc + du * cu * s, ulo), uhi), cu

    side = 1 if uc >= 0 else -1
    nc = normal(zc, uc)
    pc = surf(zc, uc)
    outer, rim, inner = [], [], []
    for k in range(n):
        z, u, cu = at(k, 1.0)
        p, nn = surf(z, u), normal(z, u)
        ledge = nn * (hood * max(0.0, cu * side))
        outer.append(B.v(p - nn * skirt + ledge * 0.5))
        rim.append(B.v(p + nn * (h * 0.6) + ledge))
        z, u, cu = at(k, 0.6)
        p, nn = surf(z, u), normal(z, u)
        inner.append(B.v(p + nn * h + nn * (hood * 0.35 * max(0.0, cu * side))))
    cv = B.v(pc + nc * (h * 1.06))
    for k in range(n):
        k2 = (k + 1) % n
        z, u, _ = at(k + 0.5, 1.0)
        radial = surf(z, u) - pc
        B.poly((outer[k], outer[k2], rim[k2], rim[k]), colour, radial)
        B.poly((rim[k], rim[k2], inner[k2], inner[k]), colour, nc)
        B.poly((inner[k], inner[k2], cv), colour, nc)


def tusk(B, base, direction, length, radius, colour, bend=(0, 0, 0), samples=8, n=8, tip=0.004, colour_fn=None):
    """A tapering curved tooth: its own smooth island, coloured along its length."""
    d = Vector(direction).normalized()
    b = Vector(bend)
    ref = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
    ax = d.cross(ref).normalized()
    ay = d.cross(ax).normalized()
    rings = []
    for s in range(samples + 1):
        t = s / samples
        centre = Vector(base) + d * (length * t) + b * (t * t)
        r = radius * (1 - t) ** 0.85 + tip
        rings.append([(centre + (ax * math.cos(2 * math.pi * k / n) + ay * math.sin(2 * math.pi * k / n)) * r, centre)
                      for k in range(n)])
    verts = [[B.v(p) for p, _ in ring] for ring in rings]
    for s in range(samples):
        col = colour_fn((s + 0.5) / samples) if colour_fn else colour
        for k in range(n):
            k2 = (k + 1) % n
            mid = (rings[s][k][0] + rings[s][k2][0]) * 0.5 - rings[s][k][1]
            B.poly((verts[s][k], verts[s][k2], verts[s + 1][k2], verts[s + 1][k]), col, mid)
    cap = B.v(Vector(base) - d * (radius * 0.3))
    for k in range(n):
        B.poly((verts[0][k], verts[0][(k + 1) % n], cap), colour_fn(0.0) if colour_fn else colour, -d)


# ---------------------------------------------------------------- the skin
def row_stations(spec):
    """z of every scale row: each row is as long as its scales are wide, so
    scales keep their shape from the snout to the tail."""
    g = spec["head"]
    z = (-HEAD_LEN + 0.12) * g
    zs = [z]
    while z < N + 0.3:
        half = 0.0
        prev = P(spec, z, 0)
        for u in range(1, J + 1):
            cur = P(spec, z, u)
            half += (cur - prev).length
            prev = cur
        z += min(max(ASPECT * half / J, 0.085), 0.3)
        zs.append(z)
    return zs


def skin_colours(spec, zs):
    """colour(i, j) for the scale at row i, column j (-J..J)."""
    pal = spec["pal"]
    g = spec["head"]
    first = next(i for i, z in enumerate(zs) if z > 1.7 * g)   # where the pattern starts
    period = 14
    tail0 = N - 5.2

    def colour(i, j):
        z = zs[i]
        zh = z / g
        a = abs(j)
        vary = 0.94 + 0.12 * noise(i, j)
        if z > tail0:                                # the "coon tail": black and white rings
            ring = int((N + 0.3 - z) / 0.62)
            return shade(pal["tail_dark"] if ring % 2 == 0 else pal["tail_pale"], 0.97 + 0.06 * noise(i, j))
        if zh < 1.2:                                 # the head
            if zh < ZC + 0.25:
                if a >= J - 1 and zh > -2.9:
                    return shade(pal["lip"], vary)
                t = min(max((zh + 1.7) / 1.5, 0.0), 1.0)
                if -1.9 < zh:
                    centre = 6.8 + t * 5.4           # the band from the eye to the corner of the mouth
                    off = abs(a - centre)
                    if off <= 1.25:
                        return shade(pal["stripe"], vary)
                    if off <= 2.3 and a > 3:
                        return shade(pal["stripe_edge"], vary)
            if a <= JA and zh < 0.2:
                return shade(pal["head"], vary)
            return shade(pal["base"], vary)
        # the body: diamonds along the back, in lattice steps so their edges follow the scale rows
        k = round((i - first) / period)
        ic = first + k * period
        if (ic + 0) % 2:
            ic += 1
        m = abs(i - ic) + a
        if i >= first - 4:
            if m <= 2:
                return shade(pal["inner"], vary)
            if m <= 4:
                return shade(pal["mid"], vary)
            if m <= 6:
                return shade(pal["dark"], vary)
            if m <= 8:
                return shade(pal["rim"], vary)
        between = abs(abs(i - ic) - period / 2) <= 1.5
        if between and J - 4 <= a <= J - 2:
            return shade(pal["blotch"], vary)
        if a >= J - 1:
            return shade(pal["low"], vary)
        return shade(pal["base"], vary)

    return colour


def build_skin(spec):
    pal = spec["pal"]
    g = spec["head"]
    zs = row_stations(spec)
    rows = len(zs)
    grid = [[P(spec, z, j) for j in range(-J, J + 1)] for z in zs]
    normals = [[P_normal(spec, z, j) for j in range(-J, J + 1)] for z in zs]
    B = Build()
    colour = skin_colours(spec, zs)
    scales(B, grid, normals, lambda i, jj: colour(i, jj - J))

    # The underside: the roof of the mouth, the throat, then belly scutes (one per two rows).
    # The lining inside the head (roof and throat up to HEAD_ONLY, where the
    # skin rides the Head bone alone) is its own piece, `Palate`, so the game
    # can draw it matte while the skin shines (user, 2026-12-03: "make the
    # snakes shiny except the inside of the mouthes").
    lining = Build()
    down = Vector((0, -1, 0))
    across = [-1.0, -0.6, -0.2, 0.2, 0.6, 1.0]
    tail0 = N - 5.2
    for i0 in range(0, rows - 1, 2):
        i1 = min(i0 + 2, rows - 1)
        z0, z1 = zs[i0], zs[i1]
        zm = (z0 + z1) / 2
        th = throat(spec, zm)
        if th < 0.08:
            col = pal["palate"]
        elif th < 0.55:
            col = pal["throat"]
        elif zm > tail0:
            col = shade(pal["tail_dark"] if int((N + 0.3 - zm) / 0.62) % 2 == 0 else pal["tail_pale"], 1.0)
        else:
            col = shade(pal["belly"], 0.96 + 0.08 * noise(i0, 99))
        into = lining if th < 0.55 and z1 < HEAD_ONLY * g else B
        bulge = 0.022 * th
        strips = [[into.v(Q(spec, z, v) + down * (bulge if k == 1 else 0.0)) for v in across]
                  for k, z in enumerate((z0, zm, z1))]
        for k in range(2):
            for a in range(len(across) - 1):
                into.poly((strips[k][a], strips[k][a + 1], strips[k + 1][a + 1], strips[k + 1][a]), col, down)
    assert lining.painted, "no mouth lining inside the head"

    # The snout's front: a small dome (the rostral).
    z0 = zs[0]
    loop = [grid[0][jj] for jj in range(2 * J + 1)] + [Q(spec, z0, v) for v in (0.6, 0.2, -0.2, -0.6)]
    mid_y = (grid[0][J].y + grid[0][2 * J].y) / 2
    centre = Vector((0, mid_y, z0))
    ring1 = [B.v(p) for p in loop]
    ring2 = [B.v(centre + (p - centre) * 0.5 + Vector((0, 0, -0.085 * g))) for p in loop]
    tipv = B.v(centre + Vector((0, 0, -0.12 * g)))
    ahead = Vector((0, 0, -1))
    for a in range(len(loop)):
        b = (a + 1) % len(loop)
        B.poly((ring1[a], ring1[b], ring2[b], ring2[a]), pal["plate"], ahead + (loop[a] - centre).normalized())
        B.poly((ring2[a], ring2[b], tipv), pal["plate"], ahead)
    # The tail's end (inside the rattle).
    z1 = zs[-1]
    loop = [grid[-1][jj] for jj in range(2 * J + 1)] + [Q(spec, z1, v) for v in (0.6, 0.2, -0.2, -0.6)]
    endv = B.v(Vector((0, Y, z1 + 0.05)))
    ring = [B.v(p) for p in loop]
    for a in range(len(loop)):
        B.poly((ring[a], ring[(a + 1) % len(loop)], endv), pal["tail_dark"], Vector((0, 0, 1)))

    # The head's plates (head units -> studs by g).
    def surf(z, u):
        return P(spec, z, u)

    def norm(z, u):
        return P_normal(spec, z, u)

    def plate(zh, u, dz, du, h, col, **kw):
        for side in ((1, -1) if u != 0 else (1,)):
            shield(B, surf, norm, zh * g, u * side, dz * g, du, h * g, col, **kw)

    plate(-1.74, 4.0, 0.4, 1.8, 0.055, pal["brow"], n=12, power=3.4, hood=0.13 * g)   # supraocular: the brow over the eye
    plate(-2.3, 3.9, 0.2, 1.45, 0.04, pal["plate"], n=8, hood=0.04 * g)                   # canthals, along the ridge
    plate(-2.66, 2.5, 0.19, 2.3, 0.04, pal["plate"], n=8, power=3.4)                      # internasals, on top of the snout
    plate(-2.64, 7.0, 0.17, 1.7, 0.035, pal["plate"], n=8, power=3.4)                     # nasals
    plate(-2.66, 6.7, 0.06, 0.55, 0.045, pal["pit"], n=6, power=2.0)                      # nostril
    plate(-2.2, 8.7, 0.1, 0.8, 0.012, pal["pit"], n=8, power=2.2)                         # the heat pit
    plate(-2.2, 8.7, 0.17, 1.35, 0.03, pal["plate"], n=8, power=2.4)                      # its rim (under it)
    count = 10
    for k in range(count):                                                                # upper lip scales
        zh = -2.74 + (k + 0.5) * (2.74 + ZC + 0.12) / count
        col = shade(pal["lip"], 0.95 + 0.1 * noise(k, 7))
        plate(zh, J - 1.25, 0.124, 1.2, 0.022, col, n=8, power=8.0, uhi=J - 0.02, ulo=-(J - 0.02))
    body = B.finish("Body")
    return body, zs, lining.finish("Palate")


# ---------------------------------------------------------------- the lower jaw (head factor 1)
JW = 6                       # scale half-columns: 0 the middle of the chin .. JW the lip
JAW_F, JAW_R = -2.86, 0.22   # the chin's tip, and its end tucked inside the throat
JAW_DEPTH = [{"t": -2.86, "d": 0.14}, {"t": -2.5, "d": 0.28}, {"t": -1.6, "d": 0.42}, {"t": -0.8, "d": 0.5},
             {"t": ZC, "d": 0.47}, {"t": -0.05, "d": 0.26}, {"t": 0.22, "d": 0.05}]


def jaw_fields(zh):
    f = head_fields(round(min(max(zh, -2.88), 1.5), 4))
    taper = 1 - 0.5 * smooth((zh - ZC) / (JAW_R - ZC))
    return f["xl"] * 0.965 * taper, f["yl"] - 0.012, lk.catmull(JAW_DEPTH, zh, "d")


def jaw_point(zh, w):
    """The jaw's outside, head units: w = 0 the middle underneath, +-JW the lip."""
    xj, yj, d = jaw_fields(zh)
    p = (Vector((0.0, yj - d)), Vector((0.62 * xj, yj - d)), Vector((xj * 1.04, yj - 0.62 * d)), Vector((xj, yj)))
    q = _bez(p, min(abs(w) / JW, 1.0))
    return Vector((q.x if w >= 0 else -q.x, q.y, zh))


def jaw_floor(zh, v):
    """The floor of the mouth between the jaw's two lips (v -1..1)."""
    xj, yj, d = jaw_fields(zh)
    return Vector((xj * 0.985 * v, yj - 0.012 - min(0.14, 0.6 * d) * (1 - v * v), zh))


def build_jaw(spec):
    pal = spec["pal"]
    g = spec["head"]

    def H(p):
        return Vector((p.x * g, Y + (p.y - Y) * g, p.z * g))

    def surf(z, w):
        return H(jaw_point(z / g, w))

    def norm(z, w):
        lo, hi = max(w - 0.08, -JW), min(w + 0.08, JW)
        dw = surf(z, hi) - surf(z, lo)
        dz = surf(z + 0.01, w) - surf(z - 0.01, w)
        n = dw.cross(dz)
        if n.length < 1e-9:
            return Vector((0, -1, 0))
        n.normalize()
        xj, yj, d = jaw_fields(z / g)
        out = surf(z, w) - H(Vector((0, yj - d * 0.35, z / g)))
        return n if n.dot(out) >= 0 else -n

    zs = []
    z = JAW_F + 0.1
    while z < JAW_R - 0.04:
        zs.append(z)
        z += 0.17
    zs.append(JAW_R - 0.04)
    grid = [[surf(zz * g, w) for w in range(-JW, JW + 1)] for zz in zs]
    normals = [[norm(zz * g, w) for w in range(-JW, JW + 1)] for zz in zs]
    B = Build()
    floor = Build()   # the floor of the mouth: its own piece, `Mouth` (hinged with the Jaw), drawn matte

    def colour(i, jj):
        a = abs(jj - JW)
        vary = 0.95 + 0.1 * noise(i + 40, jj)
        if zs[i] > ZC + 0.05:
            return shade(pal["belly"], vary)
        if a >= JW - 1:
            return shade(pal["lip"], vary)
        return shade(pal["chin"], vary)

    scales(B, grid, normals, colour, relief=0.24)
    up = Vector((0, 1, 0))
    across = [-1.0, -0.5, 0.0, 0.5, 1.0]
    for i in range(len(zs) - 1):                       # the floor of the mouth
        a_row = [floor.v(H(jaw_floor(zs[i], v))) for v in across]
        b_row = [floor.v(H(jaw_floor(zs[i + 1], v))) for v in across]
        col = pal["floor"] if zs[i] < ZC - 0.02 else pal["throat"]
        for a in range(len(across) - 1):
            floor.poly((a_row[a], a_row[a + 1], b_row[a + 1], b_row[a]), col, up)
    for end, zz, push in ((0, zs[0], -0.09), (-1, zs[-1], 0.03)):   # the chin's tip and the rear end
        loop = list(grid[end]) + [H(jaw_floor(zz, v)) for v in (0.5, 0.0, -0.5)]
        xj, yj, d = jaw_fields(zz)
        centre = H(Vector((0, yj - d * 0.45, zz + push)))
        ring = [B.v(p) for p in loop]
        cv = B.v(centre)
        for a in range(len(loop)):
            B.poly((ring[a], ring[(a + 1) % len(loop)], cv), pal["chin"], Vector((0, 0, -1 if end == 0 else 1)))
    count = 9
    for k in range(count):                              # lower lip scales
        zh = -2.7 + (k + 0.5) * (2.7 + ZC + 0.1) / count
        col = shade(pal["lip"], 0.95 + 0.1 * noise(k, 11))
        for side in (1, -1):
            shield(B, surf, norm, zh * g, (JW - 0.95) * side, 0.13 * g, 0.9, 0.02 * g, col, n=8, power=8.0,
                   ulo=-(JW - 0.02), uhi=JW - 0.02)
    for side in (1, -1):                                # a row of small teeth inside each lip
        for zh in (-2.5, -2.2, -1.9, -1.6, -1.3, -1.0):
            xj, yj, _ = jaw_fields(zh)
            base = H(Vector((side * xj * 0.9, yj - 0.035, zh)))
            tusk(B, base, (-0.3 * side, 1, 0.25), 0.11 * g, 0.026 * g, pal["fang"], samples=2, n=5)
    return B.finish("Jaw"), floor.finish("Mouth")


# ---------------------------------------------------------------- small rigid pieces
def build_fangs(spec):
    """Two long hooked fangs at the front of the upper jaw, each in a fleshy
    sheath (built down: the open position)."""
    pal = spec["pal"]
    g = spec["head"]
    B = Build()
    for side in (1, -1):
        root = Vector((0.26 * side * g, Y + (FANG_ROOT[1] - Y) * g, FANG_ROOT[2] * g))
        tusk(B, root + Vector((0, 0.06 * g, 0)), (0, -1, -0.25), 0.4 * g, 0.125 * g, pal["sheath"], samples=4, n=10,
             tip=0.05 * g)
        tusk(B, root + Vector((0, -0.1 * g, -0.03 * g)), (0, -1, -0.28), 0.95 * g, 0.075 * g, pal["fang"],
             bend=(0, 0.07 * g, 0.4 * g), samples=10, n=8)
    return B.finish("Fangs")


def build_eyes(spec):
    g = spec["head"]
    B = Build()
    for side in (1, -1):
        p, n = P(spec, EYE[0] * g, EYE[1] * side), P_normal(spec, EYE[0] * g, EYE[1] * side)
        lk.ball(B.bm, p - n * (EYE_SUNK * g), EYE_R * g, segs=14)
    return B.finish("Eyes")


def build_pupils(spec):
    """A vertical slit lying on each eyeball (a patch of the ball's own surface)."""
    g = spec["head"]
    B = Build()
    for side in (1, -1):
        p, n = P(spec, EYE[0] * g, EYE[1] * side), P_normal(spec, EYE[0] * g, EYE[1] * side)
        centre = p - n * (EYE_SUNK * g)
        across = Vector((0, 1, 0)).cross(n).normalized()
        upv = n.cross(across).normalized()
        r = (EYE_R + 0.007) * g
        mid = B.v(centre + n * (r + 0.004 * g))
        ring = []
        for k in range(12):
            a = 2 * math.pi * k / 12
            d = (n + upv * (0.72 * math.sin(a)) + across * (0.2 * math.cos(a))).normalized()
            ring.append(B.v(centre + d * r))
        for k in range(12):
            B.poly((ring[k], ring[(k + 1) % 12], mid), (255, 255, 255), n)
    return B.finish("Pupils")


def build_tongue(spec):
    g = spec["head"]
    B = Build()
    lk.loft(B.bm, [{"t": 0, "rx": 0.055 * g, "top": 0.028 * g, "bot": 0.028 * g},
                   {"t": 1, "rx": 0.045 * g, "top": 0.024 * g, "bot": 0.024 * g}], 0.0, -0.5 * g, samples=4, n=8)
    for side in (1, -1):
        lk.horn(B.bm, (0.025 * side * g, 0, -0.48 * g), (0.36 * side, 0, -1), 0.3 * g, 0.028 * g, samples=4, n=6)
    return B.finish("Tongue")


def build_rattle(spec):
    s0 = spec["rattle"]
    B = Build()
    z = N - 0.05
    for i in range(8):
        s = s0 * (1 - 0.055 * i)
        length = 0.3 * s
        lk.loft(B.bm, [
            {"t": 0.0, "rx": 0.2 * s, "top": 0.14 * s, "bot": 0.14 * s, "cy": Y},
            {"t": 0.3, "rx": 0.38 * s, "top": 0.25 * s, "bot": 0.23 * s, "cy": Y, "p": 2.6},
            {"t": 0.7, "rx": 0.36 * s, "top": 0.23 * s, "bot": 0.21 * s, "cy": Y, "p": 2.6},
            {"t": 1.0, "rx": 0.16 * s, "top": 0.1 * s, "bot": 0.1 * s, "cy": Y},
        ], z, z + length, samples=10, n=20)
        z += length * 0.7
    return B.finish("Rattle")


FANG_ROOT = (0, 0.955, -2.5)    # the fangs fold back about this
MOUTH_TIP = (0, 0.9, -2.93)     # where the tongue comes out


def hinge_of(spec):
    g = spec["head"]
    return (0, Y + (head_fields(ZC)["yl"] - 0.012 - Y) * g, ZC * g)


def in_head(spec, p):
    g = spec["head"]
    return (p[0] * g, Y + (p[1] - Y) * g, p[2] * g)


# ---------------------------------------------------------------- assembly
def set_colours(obj, rgb):
    attr = obj.data.color_attributes.get("Col")
    c = (rgb[0] / 255, rgb[1] / 255, rgb[2] / 255, 1.0)
    for d in attr.data:
        d.color = c


def export(path, objects):
    for o in bpy.context.scene.objects:
        o.select_set(False)
    for o in objects:
        o.hide_render = False
        o.select_set(True)
    kw = dict(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=False)
    try:
        bpy.ops.export_scene.gltf(export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True, **kw)
    except TypeError:
        bpy.ops.export_scene.gltf(**kw)
    print(f"exported {len(objects)} objects to {path}")


def build(which):
    spec = BODIES[which]
    g = spec["head"]
    lk.reset_scene()
    body, zs, palate = build_skin(spec)
    jaw, mouth = build_jaw(spec)

    joints = {"snout": in_head(spec, (0, Y, -HEAD_LEN))}
    for k in range(N + 1):
        joints[f"j{k}"] = (0, Y, float(k))
    bones = [("Seg1", "j0", "j1", None), ("Head", "j0", "snout", "Seg1")]
    bones += [(f"Seg{k}", f"j{k - 1}", f"j{k}", f"Seg{k - 1}") for k in range(2, N + 1)]
    rig = lk.armature("Rig", bones, joints)
    reach = {f"Seg{k}": spec["radius"][k - 1] * 1.2 for k in range(1, N + 1)}
    reach["Head"] = 1.2 * g
    unweighted = lk.weigh_by_distance(body, rig, reach)
    assert unweighted == 0, f"{which}: {unweighted} unweighted vertices"
    # The head's skin moves with the Head bone alone (the eyes, jaw and fangs
    # ride that bone); the neck bends behind it.
    head_group = body.vertex_groups["Head"]
    for v in body.data.vertices:
        if lk.to_roblox(v.co)[2] < HEAD_ONLY * g:
            for ge in list(v.groups):
                if body.vertex_groups[ge.group].name != "Head":
                    body.vertex_groups[ge.group].remove([v.index])
            head_group.add([v.index], 1.0, "REPLACE")

    rigid = [  # (name, bone, role, object)
        ("Jaw", "Head", "paint", jaw),
        ("Mouth", "Head", "paint", mouth),     # the floor of the mouth: swings with the Jaw (Client HINGED)
        ("Palate", "Head", "paint", palate),   # the roof of the mouth and the throat inside the head
        ("Fangs", "Head", "paint", build_fangs(spec)),
        ("Eyes", "Head", "eye", build_eyes(spec)),
        ("Pupils", "Head", "tongue", build_pupils(spec)),
        ("Tongue", "Head", "tongue", build_tongue(spec)),
        ("Rattle", f"Seg{N}", "rattle", build_rattle(spec)),
    ]
    if spec["giant"]:   # the boss: a low bone spike on every other diamond
        for k in range(5, N - 5, 2):
            B = Build()
            p = P(spec, k - 0.5, 0)
            r = spec["radius"][k - 1]
            lk.horn(B.bm, p + Vector((0, 0.02, 0)), (0, 1, 0.6), 0.5 * r + 0.12, 0.12 * r + 0.035, bend=(0, -0.05, 0.16),
                    samples=6, n=8)
            rigid.append((f"Spike{k}", f"Seg{k}", "horn", B.finish(f"Spike{k}")))
    tris = lk.triangles(body)
    print(f"{which}: body {tris} triangles, {len(body.data.vertices)} vertices, rows {len(zs)}, unweighted {unweighted}, "
          f"{len(rigid)} rigid pieces, jaw {lk.triangles(rigid[0][3])} triangles")
    assert tris < 20000, f"{which}: body has {tris} triangles (Roblox cap 20000)"
    for name, _, _, obj in rigid:
        assert lk.triangles(obj) < 20000, name

    if DO_EXPORT:
        export(os.path.join(OUT, spec["file"]), [body, rig] + [r[3] for r in rigid])

    rows = []
    for name, bone, role, obj in rigid:
        vs = [lk.to_roblox(v.co) for v in obj.data.vertices]
        lo = [min(p[i] for p in vs) for i in range(3)]
        hi = [max(p[i] for p in vs) for i in range(3)]
        rows.append(f'\t\t\t{name} = {{ bone = "{bone}", role = "{role}", at = {vec([(lo[i] + hi[i]) / 2 for i in range(3)])}, size = {vec([hi[i] - lo[i] for i in range(3)])} }},')
    text = f'''	{which} = {{
		painted = true, -- Body and the "paint" pieces carry their own colours (mesh vertex colours): leave them white
		headLength = {num(HEAD_LEN * g)},
		hinge = {vec(hinge_of(spec))},
		fangRoot = {vec(in_head(spec, FANG_ROOT))}, -- the fangs fold back about this (x axis) while the mouth is shut
		mouthTip = {vec(in_head(spec, MOUTH_TIP))}, -- where the tongue comes out
		radius = {{ {", ".join(num(x) for x in spec["radius"])} }},
		rigid = {{
{chr(10).join(rows)}
		}},
	}},'''

    if DO_RENDER:
        render(which, spec, body, rig, rigid)
    return text, bones


# ---------------------------------------------------------------- previews
def coil_path(radius, count, chord=1.0):
    """The defensive coil: `count` joint positions (Roblox axes, base frame,
    ground level) along a flat spiral round the neck's base, each `chord`
    apart along the curve. Mirrors Client SnakeRenderer coilPoints (same
    numbers), so the preview is the game's coil."""
    pitch = 2.6 * max(radius) + 0.12
    r0 = 1.3
    pts, theta, walked, target = [], 0.0, 0.0, chord
    while len(pts) < count:
        r = r0 + pitch * theta / (2 * math.pi)
        dtheta = 0.02
        walked += math.sqrt(r * r + (pitch / (2 * math.pi)) ** 2) * dtheta
        theta += dtheta
        if walked >= target:
            r = r0 + pitch * theta / (2 * math.pi)
            pts.append((r * math.sin(theta), 0.0, r * math.cos(theta)))
            target += chord
    return pts


def rotate_x(obj, pivot, angle):
    """Rotate an object's mesh about the across-the-head axis through
    `pivot` (Roblox point), in the rest pose. Positive drops the front."""
    m = Matrix.Translation(lk.to_blender(pivot)) @ Matrix.Rotation(angle, 4, "X") @ Matrix.Translation(-lk.to_blender(pivot))
    for v in obj.data.vertices:
        v.co = m @ v.co


def render(which, spec, body, rig, rigid):
    """Previews laid the way Client SnakeRenderer lays the snake: slithering,
    coiled, and the head close up, shut and striking."""
    scene = bpy.context.scene
    scene.display.shading.color_type = "VERTEX"
    g = spec["head"]
    radius = spec["radius"]
    parts = {name: obj for name, _, _, obj in rigid}
    for name, bone, role, obj in rigid:
        if role != "paint":
            set_colours(obj, spec["preview"].get(role, (200, 200, 200)))
        if name == "Tongue":
            obj.hide_render = True
            continue
        saved = obj.matrix_world.copy()
        obj.parent = rig
        obj.parent_type = "BONE"
        obj.parent_bone = bone
        bpy.context.view_layer.update()
        obj.matrix_world = saved
    ground = lk.ground((214, 184, 138), size=120)
    ground.data.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    set_colours(ground, (214, 184, 138))
    for ob in scene.objects:                # show the stored (sRGB) colours as Roblox will
        attr = ob.data.color_attributes.get("Col") if ob.type == "MESH" else None
        if attr:
            arr = np.zeros(len(attr.data) * 4, dtype=np.float32)
            attr.data.foreach_get("color", arr)
            rgb = arr.reshape(-1, 4)
            c = rgb[:, :3]
            rgb[:, :3] = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
            attr.data.foreach_set("color", arr)
    calm = ((0, 1.0, -2.7), (0, -0.12, -1))
    alert = ((0, 3.4, -1.2), (0, -0.35, -1))

    def lift(p, k):
        return Vector(p) + Vector((0, radius[min(max(k, 1), N) - 1] * BELLY, 0))

    def neck(joints, head):
        at, d = Vector(head[0]), Vector(head[1]).normalized()
        p0 = joints[NECK]
        rise = min(max(at.y * 0.7, 0.2), 2.6)
        p1 = p0 + Vector((0, rise, 0)) + Vector((0, 0, -0.2))
        p2 = at - d * 1.0 - Vector((0, 0.2, 0))
        for k in range(NECK):
            t = 1 - k / NECK
            u = 1 - t
            joints[k] = p0 * u ** 3 + p1 * 3 * u * u * t + p2 * 3 * u * t * t + at * t ** 3
        return d

    def slither():
        joints = {}
        for k in range(NECK, N + 1):
            z = (k - NECK) * 1.0
            joints[k] = lift((0.9 * math.sin(z / 4.5 * 2 * math.pi), 0, z), k)
        return joints, neck(joints, calm)

    def coiled():
        joints = {NECK: lift((0, 0, 0), NECK)}
        for k, p in enumerate(coil_path(radius, N - NECK), start=NECK + 1):
            joints[k] = lift(p, k)
        return joints, neck(joints, alert)

    def pose(joints, head_dir):
        pb = rig.pose.bones
        up = Vector((0, 0, 1))
        for name in ["Seg1", "Head"] + [f"Seg{k}" for k in range(2, N + 1)]:
            if name == "Head":
                a, d = joints[0], head_dir
            else:
                k = int(name[3:])
                a, d = joints[k - 1], (joints[k] - joints[k - 1])
            y_axis = lk.to_blender(d).normalized()
            x_axis = y_axis.cross(up)
            x_axis = x_axis.normalized() if x_axis.length > 1e-6 else Vector((1, 0, 0))
            z_axis = x_axis.cross(y_axis)
            m = Matrix((x_axis, y_axis, z_axis)).transposed().to_4x4()
            m.translation = lk.to_blender(a)
            pb[name].matrix = m
            bpy.context.view_layer.update()
        return joints[0], Vector(head_dir).normalized()

    def shot(name, loc, look, lens=40):
        scene.camera = lk.camera(f"Cam_{name}", tuple(loc), tuple(look), lens)
        scene.render.filepath = os.path.join(OUT, f"{which}_{name}.png")
        bpy.ops.render.render(write_still=True)

    def head_shots(tag, at, d):
        """Close-ups round the head: at = the back of the head, d = where it looks."""
        side = Vector((0, 1, 0)).cross(d).normalized()        # the snake's right is -side
        mid = at + d * (1.5 * g)
        shot(f"{tag}_side", mid - side * (6.2 * g) + Vector((0, 0.5 * g, 0)), mid)
        shot(f"{tag}_34", mid - side * (3.8 * g) + d * (4.4 * g) + Vector((0, 1.7 * g, 0)), mid - Vector((0, 0.2 * g, 0)))
        shot(f"{tag}_top", mid + Vector((0.01, 7.2 * g, 0)) - d * 0.3, mid - d * 0.3)
        shot(f"{tag}_front", mid + d * (6.0 * g) + Vector((0, 0.9 * g, 0)), mid)

    fold = 1.3
    hinge, fang_root = hinge_of(spec), in_head(spec, FANG_ROOT)
    rotate_x(parts["Fangs"], fang_root, fold)              # mouth shut: fangs folded back
    s = 1.0 if which == "snake" else 1.2
    at, d = pose(*slither())
    shot("slither", (17 * s, 12 * s, -10 * s), (0, 0.8, 11), 35)
    head_shots("shut", at, d)
    at, d = pose(*coiled())
    shot("coil", (11 * s, 9 * s, -11 * s), (0, 1.6, 0), 35)
    rotate_x(parts["Fangs"], fang_root, -fold)             # striking: jaw open, fangs down
    rotate_x(parts["Jaw"], hinge, math.radians(52))
    rotate_x(parts["Mouth"], hinge, math.radians(52))
    head_shots("open", at, d)
    print(f"rendered {which}")


def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(t):
    return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"


texts = []
bone_list = None
for which in ONLY:
    text, bone_list = build(which)
    texts.append(text)

if DO_EXPORT and len(ONLY) == 2:
    bone_rows = "\n".join(f'\t\t["{n}"] = {{ from = "{a}", to = "{b}", parent = {(chr(34) + p + chr(34)) if p else "nil"} }},'
                          for n, a, b, p in bone_list)
    out = f'''--!strict
--[[
	SnakeMesh: the two Blender snake bodies at scale 1, lying straight
	(Roblox axes, studs; head at -z, spine joint k at z = k, joint 0 = the
	back of the head). GENERATED by tools/monsters/snake.py (export); don't
	edit by hand, change the script and export again.

	  snake  MonsterArt.snake       (Rattlesnake)
	  giant  MonsterArt.giantsnake  (Giant Rattlesnake)
	Each asset holds `Body` (one skinned MeshPart; its Bone tree is on
	`RootPart`) and rigid MeshParts that ride a bone (`rigid`: bone, colour
	role, box centre and size in the rest pose). The Jaw and the Mouth (the
	floor of the mouth) swing on `hinge`; the Palate (the roof of the mouth)
	rides the head; the game draws those two matte, the rest shiny. The
	tongue grows out along -z from `mouthTip` (it is built at the
	origin). `radius`: each body segment's radius (keeps the belly on the
	ground). v4: the skin is scale geometry coloured per scale with mesh
	vertex colours (`painted`); Body and the pieces with role "paint" must
	stay white, the other roles take the kind's colours.
]]

local SnakeMesh = {{
	bones = {{
{bone_rows}
	}},
{chr(10).join(texts)}
}}

return SnakeMesh
'''
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(out)
    print(f"wrote {TABLE}")
