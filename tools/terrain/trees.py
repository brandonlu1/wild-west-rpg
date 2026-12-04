"""
Two Wild West trees, painted like the plants and rocks (tools/terrain/plants.py,
rocks.py): soft gradients, light on the tops, painted bark, leaf-SPIKE clumps
(the plants' lesson: smooth balls read as rocks, leaf spikes read as leaves),
smooth shading, one colour map each.

User 2026-12-03: "lets also make two tree variants of trees we would see in
the wild west". 2026-12-04, for the rebuilt map's pine country and the
Dead Man's Zone ("the mountains actually look like mountains close up"):
PonderosaPine and DeadSnag.

  JoshuaTree   about 12 studs tall, 9 across: a shaggy trunk, crooked
               branches that bend up at their elbows, and a spiky rosette
               of stiff blue-green leaves on every tip; the dead leaves hang
               down the branches as a straw skirt. The open desert's tree.
  Cottonwood   about 21 studs tall, 19 across: a thick grey furrowed trunk
               with roots gripping the ground, five big limbs, and a broad
               crown of leaf clumps, darker underneath. The tree of creeks,
               water holes and town streets, and the only real shade.
  PonderosaPine about 26 studs tall: a straight trunk in cinnamon plated
               bark, bare low down, then nine star-rimmed tiers of foliage
               (drooping skirts with pointed rims and needle tufts) narrowing
               to a spike; each tier shades as one soft cone.
  DeadSnag     about 12 studs tall: a weathered grey trunk, leaning, with
               crooked bare limbs; the malpais and Boot Hill's tree.

Origin on the ground at the foot; the foot goes SINK below it like the rocks.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/terrain/trees.py -- art/plants/Trees.glb [render] [only=A,B]
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from plantlib import *  # noqa: E402,F401,F403

ONLY = next((a[5:].split(",") for a in ARGS[1:] if a.startswith("only=")), None)

# ---------------------------------------------------------------- palette (sRGB 0..255)
# Joshua v2 (user 2026-12-03: "make the joshua tree not plastic looking"): dusty olive
# leaves instead of blue-teal, grey-brown bark painted as overlapping scales.
JOSHUA = dict(deep=(72, 82, 44), mid=(128, 138, 70), light=(182, 182, 100), tip=(222, 212, 148))
JOSHUA_BARK = dict(dark=(52, 43, 36), mid=(110, 95, 76), light=(166, 148, 116))
SHAG_C = dict(dark=(70, 57, 43), light=(184, 160, 110))
COTTON = dict(deep=(58, 82, 54), mid=(100, 126, 72), light=(154, 166, 96), top=(194, 192, 124))
COTTON_BARK = dict(dark=(76, 68, 62), mid=(128, 118, 104), light=(182, 172, 152))
PINE = dict(deep=(34, 58, 40), mid=(58, 92, 56), light=(98, 128, 72), top=(140, 156, 92))
PINE_BARK = dict(dark=(58, 36, 26), mid=(142, 86, 52), light=(188, 124, 80))  # ponderosa: cinnamon plates, dark furrows
SNAG_BARK = dict(dark=(72, 68, 64), mid=(142, 136, 126), light=(198, 192, 178))  # sun-bleached dead wood
BARKS = {"joshua": JOSHUA_BARK, "cottonwood": COTTON_BARK, "pine": PINE_BARK, "snag": SNAG_BARK}

SHAG = 5.0  # part id: the Joshua tree's hanging dead leaves


class TreeMesh(Mesh):
    """A Mesh that remembers which leaf clump each vertex belongs to, so the
    clump can be shaded as one soft cloud: every vertex in it gets the normal
    of the clump's ellipsoid (the anime-tree trick), while its leaves still
    give it a leafy outline. Without it each tilted leaf catches the sun on
    its own and the crown is covered in pale triangles (seen 2026-12-03)."""

    def __init__(self):
        super().__init__()
        self.lay["clump"] = self.bm.verts.layers.float.new("clump")
        self.clumps = []  # (centre, half), Roblox axes
        self.current = 0

    def vert(self, co, **a):
        v = super().vert(co, **a)
        v[self.lay["clump"]] = self.current
        return v

    def finish(self, name):
        obj = super().finish(name)
        me = obj.data
        ids = me.attributes["clump"].data
        normals = []
        for i, v in enumerate(me.vertices):
            k = int(round(ids[i].value))
            if k <= 0:
                normals.append(tuple(v.normal))
                continue
            c, h = self.clumps[k - 1]
            p = Vector((-v.co.x, v.co.z, v.co.y)) - c  # Blender -> Roblox axes, from the clump's centre
            n = Vector((p.x / h.x ** 2, p.y / h.y ** 2, p.z / h.z ** 2)).normalized()
            normals.append((-n.x, n.z, n.y))
        me.normals_split_custom_set_from_vertices(normals)
        return obj


def wedge(m, base, tip, side, face_n, width, thick, part, tone, t0=0.0, t1=1.0):
    """One closed 4-triangle leaf wedge from base to tip (t t0 -> t1)."""
    mid = base + (tip - base) * 0.45
    vs = [m.vert(base + side * (width / 2), part=part, t=t0, tone=tone),
          m.vert(base - side * (width / 2), part=part, t=t0, tone=tone),
          m.vert(tip, part=part, t=t1, tone=tone),
          m.vert(mid + face_n * thick, part=part, t=(t0 + t1) / 2, tone=tone)]
    m.part([m.face((vs[0], vs[3], vs[2])), m.face((vs[3], vs[1], vs[2])), m.face((vs[1], vs[0], vs[2])),
            m.face((vs[0], vs[1], vs[3]))], None)


def along(path, f):
    """The point and direction a fraction f along a polyline."""
    L = [0.0]
    for a, b in zip(path, path[1:]):
        L.append(L[-1] + (b - a).length)
    want = f * L[-1]
    for i in range(len(path) - 1):
        if L[i + 1] >= want or i == len(path) - 2:
            u = (want - L[i]) / max(L[i + 1] - L[i], 1e-9)
            return path[i] + (path[i + 1] - path[i]) * min(max(u, 0.0), 1.0), (path[i + 1] - path[i]).normalized()
    return path[-1], (path[-1] - path[-2]).normalized()


def skirt(m, path, f0, f1, rings, per_ring, radius, length, rnd):
    """Dead leaves hanging down a branch from f0 to f1 along it: rings of
    wedges pointing down and a little out, hugging the bark."""
    for i in range(rings):
        f = f0 + (f1 - f0) * (i + 0.5) / rings
        c, d = along(path, f)
        a = d.orthogonal().normalized()
        b = d.cross(a)
        for k in range(per_ring):
            th = 2 * math.pi * (k + 0.5 * (i % 2)) / per_ring + rnd.uniform(-0.2, 0.2)
            out = (a * math.cos(th) + b * math.sin(th)).normalized()
            base = c + out * radius
            down = (Vector((0, -1, 0)) + out * rnd.uniform(0.25, 0.5)).normalized()
            ln = length * rnd.uniform(0.8, 1.15)
            side = out.cross(down).normalized()
            wedge(m, base, base + down * ln, side, out, 0.24, 0.05, SHAG, rnd.random())


def broadleaf(m, centre, half, seed, leaves=50, leaf=(0.8, 0.7, 0.1), tone=0.0):
    """A broadleaf clump: a lumpy core covered in short, broad leaves that lie
    along its surface like shingles, pointing out and down with their tips
    lifted, so the outline is a leafy serrated edge, not a ball of spikes."""
    c, h = Vector(centre), Vector(half)
    if isinstance(m, TreeMesh):
        m.clumps.append((c, h))
        m.current = len(m.clumps)
    blob(m, centre, half, seed, lumps=0.1, subdiv=1, part=LEAF, tone=tone)
    rnd = random.Random(seed)
    ln, wd, th = leaf
    golden = math.pi * (3 - math.sqrt(5))
    down = Vector((0, -1, 0))
    for k in range(leaves):
        y = 1 - 1.45 * (k + 0.5) / leaves  # the top and sides; the underside stays the core
        r = math.sqrt(max(0.0, 1 - y * y))
        a = golden * k + rnd.uniform(-0.3, 0.3)
        d = Vector((math.cos(a) * r, y, math.sin(a) * r)).normalized()
        base = c + Vector((d.x * h.x, d.y * h.y, d.z * h.z)) * 0.93
        n = Vector((d.x / h.x, d.y / h.y, d.z / h.z)).normalized()  # the ellipsoid's surface normal there
        flat = Vector((d.x, 0, d.z))
        want = (flat.normalized() * 0.8 if flat.length > 1e-3 else Vector((1, 0, 0))) + down * 0.6
        tang = want - n * want.dot(n)
        tang = tang.normalized() if tang.length > 1e-3 else n.orthogonal().normalized()
        out = (tang + n * rnd.uniform(0.35, 0.6)).normalized()
        size = rnd.uniform(0.8, 1.2)
        side = out.cross(n).normalized()
        under = 0.5 + 0.5 * d.y  # the core's own t there (blob), so the leaf matches what it lies on
        wedge(m, base, base + out * (ln * size), side, n, wd * size, th, LEAF, tone, under, min(1.0, under + 0.08))
    if isinstance(m, TreeMesh):
        m.current = 0


def branch(m, pts, r0, r1, sides=7, tone=0.0, step=0.4):
    path = thin(spline(pts, step), 8.0, 1.2)
    stalk(m, path, r0, r1, sides=sides, part=STEM, tone=tone, t0=0.0, t1=1.0)
    return path


# ---------------------------------------------------------------- the trees
def joshua_tree():
    m = Mesh()
    rnd = random.Random(23)
    V = Vector
    fork = V((0.25, 4.8, 0.1))
    trunk = branch(m, [V((0, -SINK, 0)), V((0.1, 2.4, 0.05)), fork + V((0, 0.4, 0))], 0.62, 0.46, sides=8, tone=0.1)
    for k in range(4):  # roots spreading into the sand
        th = 2 * math.pi * k / 4 + 0.5
        out = V((math.cos(th), 0, math.sin(th)))
        stalk(m, [out * 0.2 + V((0, 0.5, 0)), out * 0.75 + V((0, 0.05, 0)), out * 1.15 + V((0, -SINK, 0))],
              0.3, 0.12, sides=6, part=STEM, tone=0.2)
    # (points, root radius, tip radius); later ones start on earlier ones
    limbs = [
        ([fork, V((-1.3, 5.5, -0.2)), V((-2.4, 6.6, -0.5)), V((-2.8, 8.3, -0.6))], 0.42, 0.3),
        ([V((-2.4, 6.6, -0.5)), V((-3.5, 7.1, -1.2)), V((-4.3, 8.3, -1.5))], 0.3, 0.24),
        ([fork, V((1.2, 5.8, 0.4)), V((1.9, 7.3, 0.7)), V((1.9, 9.2, 0.8)), V((1.6, 10.5, 0.7))], 0.42, 0.28),
        ([V((1.9, 7.3, 0.7)), V((3.2, 7.8, 1.1)), V((4.1, 9.0, 1.3))], 0.3, 0.24),
        ([V((1.9, 9.2, 0.8)), V((2.9, 9.7, 0.3)), V((3.4, 10.8, 0.1))], 0.27, 0.22),
        ([fork, V((0.4, 6.2, -1.2)), V((0.6, 7.6, -2.2)), V((0.3, 9.3, -2.6))], 0.4, 0.28),
        ([V((0.6, 7.6, -2.2)), V((1.7, 8.1, -3.0)), V((2.2, 9.1, -3.5))], 0.28, 0.22),
    ]
    for i, (pts, r0, r1) in enumerate(limbs):
        path = branch(m, pts, r0, r1, tone=i / len(limbs))
        tip, d = along(path, 1.0)
        # the rosette: a small core with long stiff leaves all round, leaning up
        leafy(m, tip + d * 0.1, (0.34, 0.36, 0.34), 200 + i, leaves=38, leaf=(1.0, 0.16, 0.05), core_subdiv=1,
              tone=rnd.random())
        skirt(m, path, 0.45, 0.97, 4, 9, r1 * 1.05, 0.75, rnd)
    skirt(m, trunk, 0.62, 0.95, 2, 11, 0.5, 0.8, rnd)
    return m.finish("JoshuaTree")


def cottonwood():
    m = TreeMesh()
    rnd = random.Random(31)
    V = Vector
    fork = V((0.6, 7.4, 0.3))
    # the trunk runs on up into the leader limb, so the fork has no collar
    branch(m, [V((0, -SINK, 0)), V((0.15, 2.6, 0.08)), V((0.45, 5.6, 0.2)), fork, V((0.55, 10.0, 0.3))], 1.25, 0.66,
           sides=10, tone=0.1, step=0.6)
    for k in range(5):  # roots gripping the ground
        th = 2 * math.pi * k / 5 + 0.2 + rnd.uniform(-0.2, 0.2)
        out = V((math.cos(th), 0, math.sin(th)))
        stalk(m, [out * 0.5 + V((0, 1.2, 0)), out * 1.4 + V((0, 0.25, 0)), out * 2.4 + V((0, -SINK, 0))],
              0.62, 0.2, sides=7, part=STEM, tone=0.2)
    limbs = [
        ([fork, V((-2.5, 9.5, -0.5)), V((-5.4, 11.8, -1.0)), V((-7.2, 13.2, -1.4))], 0.72, 0.34),
        ([fork, V((2.6, 9.8, 0.8)), V((5.4, 12.4, 1.5)), V((7.0, 14.0, 2.0))], 0.72, 0.34),
        ([fork, V((0.3, 10.4, -2.2)), V((-0.3, 13.4, -4.6)), V((-0.7, 15.0, -6.0))], 0.66, 0.32),
        ([fork, V((1.0, 10.8, 2.4)), V((1.4, 14.2, 4.6)), V((1.6, 16.2, 5.6))], 0.66, 0.32),
        ([fork, V((0.5, 11.5, 0.3)), V((-0.4, 15.5, 0.0)), V((-0.7, 18.2, -0.4))], 0.7, 0.3),
        # second order, off the big limbs
        ([V((-5.4, 11.8, -1.0)), V((-5.6, 14.0, 1.2)), V((-5.2, 15.6, 2.6))], 0.36, 0.2),
        ([V((5.4, 12.4, 1.5)), V((5.8, 14.6, -0.8)), V((5.2, 16.0, -2.4))], 0.36, 0.2),
        ([V((-0.3, 13.4, -4.6)), V((3.0, 15.2, -4.4)), V((4.4, 16.4, -4.0))], 0.32, 0.18),
        ([V((1.4, 14.2, 4.6)), V((-2.2, 15.6, 4.4)), V((-3.6, 16.8, 4.0))], 0.32, 0.18),
    ]
    for i, (pts, r0, r1) in enumerate(limbs):
        branch(m, pts, r0, r1, sides=8 if i < 5 else 6, tone=i / len(limbs), step=0.5)
    # the crown: leaf clumps round the limb ends, a broad uneven dome, bigger and lower at the rim
    clumps = [
        ((-7.4, 13.8, -1.4), 2.6), ((7.2, 14.6, 2.0), 2.6), ((-0.8, 15.6, -6.2), 2.5), ((1.6, 16.8, 5.8), 2.5),
        ((-0.7, 18.8, -0.4), 2.7), ((-5.2, 16.2, 2.8), 2.4), ((5.2, 16.6, -2.6), 2.4), ((4.6, 17.0, -4.2), 2.2),
        ((-3.8, 17.4, 4.2), 2.2), ((-4.4, 12.6, -3.6), 2.2), ((4.0, 12.8, 4.4), 2.2), ((2.6, 13.4, -5.2), 2.1),
        ((-3.0, 13.0, 5.6), 2.1), ((2.4, 19.0, 2.2), 2.1), ((-2.6, 19.2, -2.8), 2.0), ((0.6, 15.4, 0.8), 2.6),
        ((6.8, 12.0, -1.2), 2.0), ((-6.6, 12.2, 1.4), 2.0),
    ]
    clumps += [((-2.4, 15.2, -2.0), 3.0), ((2.8, 15.6, 2.0), 3.0), ((-2.8, 16.4, 2.4), 2.6), ((3.0, 16.0, -1.8), 2.6)]
    for i, (c, r) in enumerate(clumps):
        c = V(c) + V((rnd.uniform(-0.3, 0.3), rnd.uniform(-0.2, 0.2), rnd.uniform(-0.3, 0.3)))
        broadleaf(m, c, (r * 1.3, r * 0.82, r * 1.3), 300 + i, leaves=44, leaf=(0.95, 0.85, 0.1), tone=rnd.random())
    return m.finish("Cottonwood")


def star_tier(m, centre, reach, droop, spikes, rnd, tone, thick=1.4):
    """One tier of the pine's foliage: a closed, drooping skirt whose rim is a
    star of points (long spikes, short notches) with needle tufts on every
    point and a few blades standing off its top. Full like a Genshin conifer,
    pointed instead of cloud-like (user 2026-12-04: the clumps read as "a
    collection of blobs"). t runs from the trunk (0) to the points (1)."""
    V = Vector
    n = spikes * 2
    rings = (0.2, 0.58, 1.0)
    phase = rnd.uniform(0, 2 * math.pi)
    rim = [reach * (rnd.uniform(0.92, 1.08) if j % 2 == 0 else rnd.uniform(0.6, 0.72)) for j in range(n)]
    dirs = [V((math.cos(phase + 2 * math.pi * j / n), 0, math.sin(phase + 2 * math.pi * j / n))) for j in range(n)]

    def point(k, j):
        r = rim[j] if k == len(rings) - 1 else reach * rings[k] * 0.9
        drop = droop * min(1.0, r / reach) ** 1.5
        if k == len(rings) - 1 and j % 2 == 0:
            drop -= 0.2 * droop  # the points turn up a little
        return centre + dirs[j] * r + V((0, -drop, 0))

    def t_of(k, j):
        return (0.15, 0.5, 1.0 if j % 2 == 0 else 0.82)[k]

    top = [[m.vert(point(k, j), part=LEAF, t=t_of(k, j), tone=tone) for j in range(n)] for k in range(len(rings))]
    bot = []
    for k in range(len(rings)):
        under = 0.12 if k == len(rings) - 1 else thick * (1.0 - 0.6 * rings[k])
        bot.append([m.vert(point(k, j) + V((0, -under, 0)), part=LEAF, t=t_of(k, j) * 0.8, tone=tone) for j in range(n)])
    hub_top = m.vert(centre + V((0, 0.25, 0)), part=LEAF, t=0.0, tone=tone)
    hub_bot = m.vert(centre + V((0, -thick, 0)), part=LEAF, t=0.0, tone=tone)
    faces = []
    for j in range(n):
        jn = (j + 1) % n
        faces.append(m.face((hub_top, top[0][jn], top[0][j])))
        faces.append(m.face((hub_bot, bot[0][j], bot[0][jn])))
        for k in range(len(rings) - 1):
            faces.append(m.face((top[k][j], top[k][jn], top[k + 1][jn], top[k + 1][j])))
            faces.append(m.face((bot[k][j], bot[k + 1][j], bot[k + 1][jn], bot[k][jn])))
        last = len(rings) - 1
        faces.append(m.face((top[last][j], top[last][jn], bot[last][jn], bot[last][j])))
    m.part(faces, None)

    for j in range(0, n, 2):  # needle tufts on the points
        tip = point(len(rings) - 1, j)
        side = dirs[j].cross(V((0, 1, 0))).normalized()
        for spread in (-0.45, 0.0, 0.45):
            way = (dirs[j] + side * spread + V((0, -0.2, 0))).normalized()
            wedge(m, tip - dirs[j] * 0.5, tip + way * reach * 0.2, way.cross(V((0, 1, 0))).normalized(),
                  V((0, 1, 0)), 0.42, 0.1, LEAF, tone, 0.75, 1.0)
        mid = point(1, j)  # a blade standing off the top
        way = (dirs[j] + V((0, 0.8, 0))).normalized()
        wedge(m, mid, mid + way * reach * 0.24, side, way.cross(side).normalized(), 0.4, 0.1, LEAF, tone, 0.45, 0.9)
        # needles hanging under the rim fill the gap to the tier below
        hang = point(len(rings) - 1, j) - dirs[j] * reach * 0.25 + V((0, -0.3, 0))
        way = (dirs[j] * 0.45 + V((0, -1.0, 0))).normalized()
        wedge(m, hang, hang + way * droop * 0.6, side, dirs[j], 0.55, 0.12, LEAF, tone, 0.3, 0.75)


def ponderosa_pine():
    m = TreeMesh()
    rnd = random.Random(41)
    V = Vector
    top = V((0.3, 25.5, 0.2))
    branch(m, [V((0, -SINK, 0)), V((0.08, 6.0, 0.04)), V((0.2, 14.0, 0.12)), top], 0.95, 0.14, sides=8, tone=0.1, step=0.8)
    for k in range(4):  # the root flare
        th = 2 * math.pi * k / 4 + 0.3
        out = V((math.cos(th), 0, math.sin(th)))
        stalk(m, [out * 0.4 + V((0, 0.9, 0)), out * 1.1 + V((0, 0.15, 0)), out * 1.7 + V((0, -SINK, 0))],
              0.45, 0.15, sides=6, part=STEM, tone=0.2)
    # v4 (2026-12-04, "genshin impact style but not ... cloud like"): nine
    # star-rimmed tiers narrowing to a spike. Each tier shades as one soft cone
    # (a TreeMesh clump: smooth anime light) while its rim stays a ring of points.
    tiers = [(7.2, 7.0, 3.4, 13), (9.3, 6.3, 3.2, 12), (11.3, 5.6, 3.0, 12), (13.2, 4.9, 2.8, 11), (15.0, 4.2, 2.6, 10),
             (16.8, 3.5, 2.3, 9), (18.5, 2.8, 2.0, 8), (20.2, 2.1, 1.7, 7), (21.8, 1.4, 1.4, 6)]
    for w, (y, reach, droop, spikes) in enumerate(tiers):
        f = w / (len(tiers) - 1)
        centre = V((0.1 + 0.2 * f, y, 0.08))
        m.clumps.append((centre + V((0, -droop * 0.5, 0)), V((reach, droop + 0.8, reach))))
        m.current = len(m.clumps)
        star_tier(m, centre, reach, droop, spikes, rnd, rnd.uniform(0.2, 0.8))
        m.current = 0
    # the leader: a last small tier and one upright spike
    m.clumps.append((top + V((0, -1.2, 0)), V((1.0, 1.6, 1.0))))
    m.current = len(m.clumps)
    star_tier(m, top + V((0, -1.6, 0)), 0.9, 0.9, 5, rnd, 0.5, thick=0.6)
    wedge(m, top + V((0, -1.6, 0)), top + V((0, 1.2, 0)), V((1, 0, 0)), V((0, 0, 1)), 0.55, 0.3, LEAF, 0.5, 0.5, 1.0)
    m.current = 0
    return m.finish("PonderosaPine")


def dead_snag():
    m = Mesh()
    rnd = random.Random(51)
    V = Vector
    branch(m, [V((0, -SINK, 0)), V((0.3, 4.0, 0.1)), V((0.9, 8.5, 0.4)), V((1.3, 11.8, 0.5))], 0.72, 0.2, sides=7, tone=0.1, step=0.6)
    for k in range(3):
        th = 2 * math.pi * k / 3 + 0.8
        out = V((math.cos(th), 0, math.sin(th)))
        stalk(m, [out * 0.3 + V((0, 0.7, 0)), out * 0.9 + V((0, 0.1, 0)), out * 1.5 + V((0, -SINK, 0))],
              0.34, 0.1, sides=5, part=STEM, tone=0.2)
    limbs = [
        ([V((0.4, 5.0, 0.15)), V((-1.4, 6.2, -0.3)), V((-2.2, 7.9, -0.8)), V((-3.4, 8.6, -1.0))], 0.26, 0.06),
        ([V((0.7, 6.8, 0.3)), V((2.2, 7.6, 1.0)), V((2.8, 9.6, 1.4))], 0.24, 0.06),
        ([V((1.0, 9.0, 0.4)), V((0.2, 10.4, -1.4)), V((-0.6, 11.0, -2.4))], 0.18, 0.05),
        ([V((1.1, 10.0, 0.45)), V((2.6, 11.2, -0.2)), V((3.4, 12.6, -0.4))], 0.16, 0.05),
        ([V((0.2, 3.2, 0.06)), V((1.4, 3.8, -1.0)), V((2.0, 3.4, -1.9))], 0.18, 0.05),  # a low stub, broken off
    ]
    for i, (pts, r0, r1) in enumerate(limbs):
        branch(m, pts, r0, r1, sides=5, tone=rnd.random(), step=0.5)
    return m.finish("DeadSnag")


# ---------------------------------------------------------------- paint
def tree_material(name, kind):
    """kind: 'joshua' | 'cottonwood' | 'pine' | 'snag' (bare: bark only)."""
    m = bpy.data.materials.new(name + "_paint")
    g = Graph(m)
    bsdf = g.nodes["Principled BSDF"]
    tc = g.node("ShaderNodeTexCoord")
    pos, nrm = tc.outputs["Object"], tc.outputs["Normal"]
    _, _, z = g.split(pos)
    _, _, nz = g.split(nrm)
    part = g.attr("part")
    t = g.attr("t")
    tone = g.attr("tone")

    def is_part(v):
        n = g.node("ShaderNodeMath", operation="COMPARE")
        g.feed(part, n.inputs[0])
        n.inputs[1].default_value = v
        n.inputs[2].default_value = 0.4
        return n.outputs[0]

    ao = g.node("ShaderNodeAmbientOcclusion", samples=16, only_local=True)
    ao.inputs["Distance"].default_value = 1.2
    cavity = g.ss(0.95, 0.45, ao.outputs["AO"])
    up = g.ss(0.2, 0.95, nz)
    under = g.ss(0.0, -0.7, nz)

    # bark: plates split by long vertical furrows (noise stretched up the trunk)
    B = BARKS[kind]
    if kind == "joshua":
        # overlapping scales (old leaf bases), each its own tone, lit at the top and
        # shadowed where the scale above overlaps it; dark gaps between; fine fibres
        cell = (1 / 0.34, 1 / 0.34, 1 / 0.46)
        vp = g.vec("MULTIPLY", pos, cell)
        edges = g.node("ShaderNodeTexVoronoi", feature="DISTANCE_TO_EDGE", voronoi_dimensions="3D")
        g.feed(vp, edges.inputs["Vector"])
        edges.inputs["Scale"].default_value = 1.0
        cells = g.node("ShaderNodeTexVoronoi", feature="F1", voronoi_dimensions="3D")
        g.feed(vp, cells.inputs["Vector"])
        cells.inputs["Scale"].default_value = 1.0
        gap = g.ss(0.12, 0.02, edges.outputs["Distance"])
        _, _, cz = g.split(cells.outputs["Position"])
        _, _, vz = g.split(vp)
        lift = g.ss(-0.45, 0.4, g.math("SUBTRACT", vz, cz))  # 0 at a scale's foot, 1 at its top
        rnd_c, _, _ = g.split(cells.outputs["Color"])
        fibre = g.noise(g.vec("MULTIPLY", pos, (14.0, 14.0, 1.1)), 1.0, 2.0, 0.6)
        bark = g.lerp(rgb(B["mid"]), rgb(B["light"]), g.math("MULTIPLY", lift, 0.75))
        bark = g.vec("SCALE", bark, scale=g.math("ADD", 0.84, g.math("MULTIPLY", rnd_c, 0.3)))
        bark = g.vec("SCALE", bark, scale=g.math("ADD", 0.9, g.math("MULTIPLY", fibre, 0.2)))
        bark = g.lerp(bark, rgb(B["light"]), g.math("MULTIPLY", up, 0.35))
        bark = g.lerp(bark, rgb(B["dark"]), g.math("MULTIPLY", gap, 0.9))
        bark = g.lerp(bark, rgb(B["dark"]), g.math("MULTIPLY", under, 0.45))
        bark_height = g.math("ADD", g.math("MULTIPLY", g.math("SUBTRACT", 1.0, gap), g.math("ADD", 0.5, g.math("MULTIPLY", lift, 0.5))),
                             g.math("MULTIPLY", fibre, 0.15))
    else:
        stretched = g.vec("MULTIPLY", pos, (2.4, 2.4, 0.28))
        furrow = g.ss(0.5, 0.62, g.noise(stretched, 1.6, 3.0))
        bark = g.lerp(rgb(B["mid"]), rgb(B["light"]), g.math("MULTIPLY", g.ss(0.42, 0.62, g.noise(pos, 2.2, 2.0)), 0.7))
        bark = g.lerp(bark, rgb(B["light"]), g.math("MULTIPLY", up, 0.5))
        bark = g.lerp(bark, rgb(B["dark"]), g.math("MULTIPLY", furrow, 0.85))
        bark = g.lerp(bark, rgb(B["dark"]), g.math("MULTIPLY", under, 0.4))
        bark_height = g.math("SUBTRACT", 1.0, furrow)
    bark = g.lerp(bark, rgb(SAND), g.ss(0.3, -0.3, z))  # sand dusting the foot

    if kind == "joshua":
        L = JOSHUA
        leaf = g.lerp(rgb(L["deep"]), rgb(L["mid"]), g.ss(0.0, 0.5, t))
        leaf = g.lerp(leaf, rgb(L["light"]), g.math("MULTIPLY", g.ss(0.45, 0.9, t), g.math("ADD", 0.45, g.math("MULTIPLY", up, 0.5))))
        leaf = g.lerp(leaf, rgb(L["tip"]), g.ss(0.88, 1.0, t))
        # a few darker leaves in each rosette, so it isn't one smooth colour
        leaf = g.vec("SCALE", leaf, scale=g.math("ADD", 0.86, g.math("MULTIPLY", tone, 0.2)))
        # dead leaves: straw tips, dark bases, fibrous stripes down their length
        straw = g.noise(g.vec("MULTIPLY", pos, (34.0, 34.0, 2.5)), 1.0, 2.0, 0.5)
        shag = g.lerp(rgb(SHAG_C["dark"]), rgb(SHAG_C["light"]), g.math("ADD", g.math("MULTIPLY", t, 0.7),
                                                                        g.math("MULTIPLY", tone, 0.2)))
        shag = g.vec("SCALE", shag, scale=g.math("ADD", 0.82, g.math("MULTIPLY", straw, 0.36)))
        col = g.lerp(bark, leaf, is_part(LEAF))
        col = g.lerp(col, shag, is_part(SHAG))
        surface = g.lerp(bark_height, g.math("MULTIPLY", straw, 0.6), is_part(SHAG))
        surface = g.lerp(surface, g.math("MULTIPLY", g.noise(g.vec("SCALE", pos, scale=24.0), 1.0, 1.0), 0.3), is_part(LEAF))
    else:
        L = PINE if kind == "pine" else COTTON
        leaf = g.lerp(rgb(L["deep"]), rgb(L["mid"]), g.ss(0.0, 0.55, t))
        leaf = g.lerp(leaf, rgb(L["light"]), g.math("MULTIPLY", g.ss(0.4, 1.0, t), g.math("ADD", 0.3, g.math("MULTIPLY", up, 0.7))))
        leaf = g.lerp(leaf, rgb(L["top"]), g.math("MULTIPLY", g.ss(0.55, 0.95, nz), g.ss(0.5, 1.0, t)))
        # the crown's shade: darker underneath and low in the crown
        leaf = g.lerp(leaf, rgb(L["deep"]), g.math("MULTIPLY", under, 0.55))
        leaf = g.lerp(leaf, rgb(L["deep"]), g.math("MULTIPLY", g.ss(15.0, 11.0, z), 0.35))
        mot = g.math("SUBTRACT", g.noise(pos, 0.35, 2.0), 0.5)
        leaf = g.vec("SCALE", leaf, scale=g.math("ADD", 0.95, g.math("ADD", g.math("MULTIPLY", mot, 0.16),
                                                                       g.math("MULTIPLY", tone, 0.08))))
        col = g.lerp(bark, leaf, is_part(LEAF))
        surface = g.lerp(bark_height, (0.5, 0.5, 0.5), is_part(LEAF))
    dark = g.lerp(rgb(B["dark"]), rgb(L["deep"]), is_part(LEAF))  # crevices: bark-dark, or leaf-deep in a clump
    col = g.lerp(col, dark, g.math("MULTIPLY", cavity, 0.55))
    gam = g.node("ShaderNodeGamma")
    g.feed(col, gam.inputs["Color"])
    gam.inputs["Gamma"].default_value = 2.2
    g.feed(gam.outputs["Color"], bsdf.inputs["Base Color"])
    # the bump the normal map carries (v2): scales, fibres, straw; so the game draws
    # the tree matte through a SurfaceAppearance instead of shiny SmoothPlastic
    bump = g.node("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 1.0
    bump.inputs["Distance"].default_value = 0.035
    g.feed(surface, bump.inputs["Height"])
    g.feed(bump.outputs["Normal"], bsdf.inputs["Normal"])
    bsdf.inputs["Roughness"].default_value = 0.9
    return m


TREES = (
    # name, builder, paint, map size
    ("JoshuaTree", joshua_tree, "joshua", 1024),
    ("Cottonwood", cottonwood, "cottonwood", 1024),
    ("PonderosaPine", ponderosa_pine, "pine", 1024),
    ("DeadSnag", dead_snag, "snag", 512),
)

STATS, OBJ = {}, {}
for name, build, kind, size in TREES:
    if ONLY and name not in ONLY:
        continue
    obj = build()
    paint = tree_material(name, kind)
    sk.unwrap(obj, margin=0.01)
    bake(obj, paint, size=size, normal=True)
    co = np.array([v.co[:] for v in obj.data.vertices])
    P = np.stack((-co[:, 0], co[:, 2], co[:, 1]), axis=1)
    lo, hi = P.min(axis=0), P.max(axis=0)
    STATS[name] = {"size": [round(float(x), 3) for x in hi - lo], "boxCentreAboveGround": round(float((lo[1] + hi[1]) / 2), 3),
                   "sink": SINK, "triangles": lk.triangles(obj), "mapSize": size, "maps": [f"{name}_Color.png", f"{name}_Normal.png"]}
    print(name, STATS[name])
    OBJ[name] = obj

if not ONLY:
    for o in scene.objects:
        o.select_set(o.name in OBJ and OBJ[o.name] is o)
    bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=True, export_image_format="AUTO")
    print("exported", GLB)
    with open(os.path.join(OUT, "trees.json"), "w") as fh:
        json.dump(STATS, fh, indent=2)


# ================================================================ previews
ROOT = os.path.dirname(os.path.dirname(HERE))


def import_glb(path, names):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    got = {}
    for o in [o for o in bpy.data.objects if o not in before]:
        base = o.name.split(".")[0]
        if o.type == "MESH" and base in names and base not in got:
            o.parent = None
            o.hide_render = True
            got[base] = o
        else:
            bpy.data.objects.remove(o)
    return got


def copy(o, at, yaw=0.0, scale=1.0):
    c = o.copy()
    scene.collection.objects.link(c)
    c.location = TB(at)
    c.rotation_euler = (0, 0, math.radians(yaw))
    c.scale = (scale,) * 3
    c.hide_render = False
    return c


if DO_RENDER:
    dm = stage()
    for o in OBJ.values():
        o.hide_render = True
    shown = []
    have = dict(OBJ)
    if not ONLY:
        have.update(import_glb(os.path.join(ROOT, "art", "plants", "Plants.glb"),
                               {"Saguaro", "SageBush", "DryBrush", "GrassTuft", "BarrelCactus"}))
        have.update(import_glb(os.path.join(ROOT, "art", "rocks", "Rocks.glb"), {"Boulder", "Spire"}))

    def show(name, at, yaw=0.0, scale=1.0):
        if name in have:
            shown.append(copy(have[name], at, yaw, scale))

    def clear():
        for o in shown:
            bpy.data.objects.remove(o)
        shown.clear()

    # the line-up: the player stand-in, a saguaro for scale, the two trees
    dm.location = TB((-1.5, 0, -2.0))
    show("Saguaro", (-7.5, 0, 0), 15)
    show("JoshuaTree", (3.5, 0, 0), 20)
    show("Cottonwood", (19.0, 0, 2.0), 10)
    show("PonderosaPine", (33.0, 0, 4.0), 0)
    show("DeadSnag", (-17.0, 0, 3.0), 30)
    shoot("trees_lineup", (6.0, 11.0, -50.0), (6.0, 9.5, 0), 32, (1800, 900))
    clear()

    if "JoshuaTree" in OBJ:
        dm.location = TB((-3.0, 0, -2.5))
        show("JoshuaTree", (0, 0, 0), 20)
        shoot("trees_Joshua", (2.0, 7.5, -17.0), (0.0, 6.6, 0), 36, (1200, 1100))
        shoot("trees_Joshua_top", (4.0, 13.5, -7.5), (0.6, 9.2, -0.5), 40, (1300, 900))
        clear()
    if "Cottonwood" in OBJ:
        dm.location = TB((-3.5, 0, -3.0))
        show("Cottonwood", (0, 0, 0), 10)
        shoot("trees_Cottonwood", (3.0, 10.0, -34.0), (0.0, 10.5, 0), 34, (1300, 1100))
        shoot("trees_Cottonwood_under", (-2.0, 4.5, -11.0), (0.5, 9.0, 0), 30, (1300, 900))
        clear()
    if "PonderosaPine" in OBJ:
        dm.location = TB((-4.0, 0, -3.0))
        show("PonderosaPine", (0, 0, 0), 0)
        shoot("trees_Pine", (3.0, 12.0, -42.0), (0.0, 12.5, 0), 34, (1100, 1300))
        clear()
    if "DeadSnag" in OBJ:
        dm.location = TB((-3.0, 0, -2.5))
        show("DeadSnag", (0, 0, 0), 0)
        shoot("trees_Snag", (2.0, 7.0, -24.0), (0.0, 6.5, 0), 34, (1100, 1100))
        clear()

    # in the desert with the rocks and plants already in the game
    if not ONLY:
        dm.location = TB((-6.5, 0, 5.0))
        for name, at, yaw, sc in (("JoshuaTree", (-9, 0, 16), 40, 1.0), ("JoshuaTree", (16, 0, 30), 200, 1.2),
                                  ("Cottonwood", (4, 0, 34), 0, 1.0), ("Saguaro", (-20, 0, 30), 0, 1.0),
                                  ("SageBush", (-3, 0, 9), 0, 1.0), ("DryBrush", (6, 0, 11), 30, 1.0),
                                  ("GrassTuft", (1.2, 0, 4.0), 0, 1.0), ("GrassTuft", (9.0, 0, 26.0), 60, 1.2),
                                  ("GrassTuft", (0.0, 0, 28.0), 0, 1.1), ("SageBush", (8.0, 0, 30.0), 90, 1.1),
                                  ("BarrelCactus", (-5.5, 0, 12.0), 10, 1.0)):
            show(name, at, yaw, sc)
        if "Boulder" in have:
            shown.append(copy(have["Boulder"], (-14, 0, 20), 30, 1.0))
        shoot("trees_scene", (0, 6.0, -12), (0, 7.0, 18), 28, (1800, 900))
    print("tree previews done")
