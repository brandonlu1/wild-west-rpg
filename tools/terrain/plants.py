"""
Desert plants for the Wild West RPG, painted to sit with the rocks
(tools/terrain/rocks.py): soft gradients, light caught on ridges and tops,
painted details instead of geometry, smooth shading.

User 2026-12-03: "lets build the cactus next ... Lets also do... shrubs? like
little desert shrubs."

  Saguaro        about 15 studs tall: a ribbed column, two arms and a bud,
                 cream blossoms on the tips. The landmark cactus.
  SaguaroYoung   about 7 studs: one ribbed column, no arms yet.
  BarrelCactus   about 2.7 studs: a squat ribbed barrel, a crown of coral
                 flowers, a pup at its side.
  SageBush       about 4 x 2.6 studs: soft grey-green leaf clumps, a few
                 lilac specks.
  DryBrush       about 5 x 3 studs: a dome of bare twigs with sparse olive
                 tufts. Big enough for a rattlesnake to hide in.
  GrassTuft      about 2.5 x 1.8 studs: golden blades fanning out.

Every plant is one mesh with one baked colour map (no normal map: the shape
and smooth shading carry the light). Spines, leaf strokes and flower specks
are painted, not modelled. Parts overlap inside one mesh instead of being
booleaned together; faces buried inside another part are deleted. Origin on
the ground at the foot; the foot goes SINK below the ground like the rocks.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/terrain/plants.py -- <out.glb> [render] [only=A,B]
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rocklib import *  # noqa: E402,F401,F403
from mathutils import noise as mnoise  # noqa: E402

ONLY = next((a[5:].split(",") for a in ARGS[1:] if a.startswith("only=")), None)

# ---------------------------------------------------------------- palette (sRGB 0..255)
# dusty greens, so they sit with the terracotta rocks instead of shouting over them
CACTUS = dict(deep=(46, 82, 66), mid=(84, 124, 84), light=(146, 174, 112), top=(178, 194, 130),
              spine=(236, 226, 192), cork=(128, 116, 80))
BARREL = dict(deep=(60, 92, 58), mid=(108, 138, 76), light=(168, 184, 106), top=(194, 202, 130),
              spine=(210, 112, 90), cork=(132, 118, 78))
PETAL = (250, 246, 230)       # saguaro blossom
CORAL = (240, 116, 84)        # barrel cactus flower
POLLEN = (248, 200, 70)
SAGE = dict(deep=(64, 84, 58), mid=(116, 138, 90), light=(180, 194, 134), speck=(244, 206, 84))
TWIG = dict(dark=(86, 66, 54), light=(172, 146, 116), bleach=(206, 188, 160))
OLIVE = dict(deep=(84, 98, 56), light=(152, 160, 90))
GRASS = dict(low=(128, 104, 54), mid=(208, 172, 88), tip=(244, 222, 156))

# part ids (a POINT attribute the paint reads)
BODY, PETALS, CENTRE, LEAF, STEM = 0.0, 1.0, 2.0, 3.0, 4.0
LAYERS = ("rib", "along", "part", "t", "tone")


class Mesh:
    """One plant's mesh, built in Roblox axes, with the paint attributes as
    vertex layers. Parts are added one by one; each keeps an inside(p) test so
    faces buried in another part can be deleted."""

    def __init__(self):
        self.bm = bmesh.new()
        self.lay = {k: self.bm.verts.layers.float.new(k) for k in LAYERS}
        self.parts = []  # (faces, inside)

    def vert(self, co, **a):
        v = self.bm.verts.new(co)
        for k, val in a.items():
            v[self.lay[k]] = val
        return v

    def face(self, vs):
        try:
            return self.bm.faces.new(vs)
        except ValueError:
            return None

    def part(self, faces, inside=None):
        faces = [f for f in faces if f is not None]
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)
        self.parts.append((faces, inside))

    def cull(self):
        """Delete faces whose corners are all inside some other part."""
        gone = []
        for i, (faces, _) in enumerate(self.parts):
            others = [ins for j, (_, ins) in enumerate(self.parts) if j != i and ins is not None]
            if not others:
                continue
            for f in faces:
                if f.is_valid and any(all(ins(Vector(v.co)) for v in f.verts) for ins in others):
                    gone.append(f)
        bmesh.ops.delete(self.bm, geom=gone, context="FACES")
        bmesh.ops.delete(self.bm, geom=[v for v in self.bm.verts if not v.link_faces], context="VERTS")
        return len(gone)

    def finish(self, name):
        n = self.cull()
        bmesh.ops.triangulate(self.bm, faces=self.bm.faces)
        bmesh.ops.transform(self.bm, matrix=M_R2B, verts=self.bm.verts)
        obj = mesh_object(name, self.bm)
        self.bm.free()
        for p in obj.data.polygons:
            p.use_smooth = True
        sk.log(f"{name}: {lk.triangles(obj)} triangles ({n} buried faces dropped)")
        return obj


# ---------------------------------------------------------------- shapes
def spline(points, step):
    """Catmull-Rom through points (Roblox axes), resampled every ~step studs."""
    P = [Vector(p) for p in points]
    P = [P[0] * 2 - P[1]] + P + [P[-1] * 2 - P[-2]]
    dense = []
    for i in range(1, len(P) - 2):
        p0, p1, p2, p3 = P[i - 1], P[i], P[i + 1], P[i + 2]
        for k in range(24):
            t = k / 24
            dense.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                                + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    dense.append(P[-2])
    out, run = [dense[0]], 0.0
    for a, b in zip(dense, dense[1:]):
        run += (b - a).length
        if run >= step:
            out.append(b)
            run = 0.0
    if (out[-1] - dense[-1]).length > step * 0.3:
        out.append(dense[-1])
    else:
        out[-1] = dense[-1]
    return out


def thin(path, max_turn=7.0, max_gap=1.4):
    """Drop rings on straight runs: keep one where the path turns or every max_gap studs."""
    keep = [path[0]]
    last_dir = (path[1] - path[0]).normalized()
    for i in range(1, len(path) - 1):
        d = (path[i + 1] - path[i]).normalized()
        turn = math.degrees(last_dir.angle(d, 0.0))
        if turn > max_turn or (path[i] - keep[-1]).length >= max_gap:
            keep.append(path[i])
            last_dir = d
    keep.append(path[-1])
    return keep


def frames(path, hint=None):
    """Parallel-transported (tangent, normal, binormal) along the path; the
    first normal leans toward `hint` if given."""
    T = [(path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized() for i in range(len(path))]
    up = Vector(hint) if hint is not None else (Vector((0, 0, 1)) if abs(T[0].z) < 0.9 else Vector((1, 0, 0)))
    N = [(up - T[0] * up.dot(T[0])).normalized()]
    for i in range(1, len(path)):
        n = N[-1] - T[i] * N[-1].dot(T[i])
        N.append(n.normalized())
    return [(t, n, t.cross(n)) for t, n in zip(T, N)]


def ribbed(m, path, radius, ribs, groove, dome=0.85, per_rib=3, twist=0.0, part=BODY):
    """A ribbed tube along `path` (closed: flat cap at the start, a dome at the
    end). radius(f) for f in 0..1 along. Returns (tip, tip direction, radius at tip)."""
    F = frames(path)
    count = ribs * per_rib
    L = [0.0]
    for a, b in zip(path, path[1:]):
        L.append(L[-1] + (b - a).length)
    total = L[-1]

    def ring(c, t, n, b, r, along, rot):
        vs = []
        for k in range(count):
            th = 2 * math.pi * k / count + rot
            crest = 0.5 + 0.5 * math.cos(ribs * (th - rot))
            rr = r * (1 - groove * (1 - crest) ** 1.6)
            vs.append(m.vert(c + (n * math.cos(th) + b * math.sin(th)) * rr, rib=crest, along=along, part=part))
        return vs

    faces, rings = [], []
    for i, (c, (t, n, b)) in enumerate(zip(path, F)):
        f = L[i] / total
        rings.append(ring(c, t, n, b, radius(f), L[i], twist * f))
    t, n, b = F[-1]
    r_end = radius(1.0)
    K = 4
    for k in range(1, K + 1):
        ph = (math.pi / 2) * k / (K + 1)
        c = path[-1] + t * (r_end * dome * math.sin(ph))
        rings.append(ring(c, t, n, b, r_end * math.cos(ph), total + r_end * dome * math.sin(ph), twist))
    tip = path[-1] + t * (r_end * dome)
    apex = m.vert(tip, rib=0.5, along=total + r_end * dome, part=part)
    for r0, r1 in zip(rings, rings[1:]):
        for k in range(count):
            faces.append(m.face((r0[k], r0[(k + 1) % count], r1[(k + 1) % count], r1[k])))
    for k in range(count):
        faces.append(m.face((rings[-1][k], rings[-1][(k + 1) % count], apex)))
    base = m.vert(path[0] - F[0][0] * 0.001, rib=0.5, along=0.0, part=part)
    for k in range(count):
        faces.append(m.face((rings[0][(k + 1) % count], rings[0][k], base)))

    seg = list(zip(path, path[1:], L, L[1:]))

    def inside(p):
        if (p - tip).length < r_end * dome * 0.8:
            return True
        best = None
        for a, b2, la, lb in seg:
            ab = b2 - a
            u = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.length_squared, 1e-9)))
            d = (p - (a + ab * u)).length
            if best is None or d < best[0]:
                best = (d, (la + (lb - la) * u) / total, u, a, b2)
        d, f, u, a, b2 = best
        if (u <= 0.0 and a is path[0]) or (u >= 1.0 and b2 is path[-1]):
            return False
        return d < radius(f) * (1 - groove) * 0.92

    m.part(faces, inside)
    return tip, t, r_end


def blob(m, centre, half, seed, lumps=0.12, subdiv=2, part=LEAF, tone=0.0):
    """A lumpy ellipsoid (Roblox axes) for leaf clumps."""
    tmp = bmesh.new()
    bmesh.ops.create_icosphere(tmp, subdivisions=subdiv, radius=1.0)
    c, h = Vector(centre), Vector(half)
    off = Vector((seed * 1.7, seed * 2.9, seed * 0.6))
    vmap = {}
    for v in tmp.verts:
        d = v.co.normalized()
        k = 1 + lumps * mnoise.noise(d * 1.6 + off) + lumps * 0.5 * mnoise.noise(d * 3.4 + off * 1.3)
        p = c + Vector((d.x * h.x, d.y * h.y, d.z * h.z)) * k
        vmap[v] = m.vert(p, part=part, tone=tone, t=0.5 + 0.5 * d.y)
    faces = [m.face([vmap[v] for v in f.verts]) for f in tmp.faces]
    tmp.free()

    def inside(p):
        q = p - c
        return (q.x / h.x) ** 2 + (q.y / h.y) ** 2 + (q.z / h.z) ** 2 < (1 - lumps) ** 2 * 0.85

    m.part(faces, inside)


def leafy(m, centre, half, seed, leaves=22, leaf=(0.36, 0.22, 0.06), core_subdiv=2, tone=0.0):
    """A leaf clump: a small core with leaf-shaped spikes standing out of it
    (the Genshin way to give foliage an edge without fur or alpha cards).
    leaf = (length, width, thickness). Each leaf is a closed 4-triangle
    wedge, t = 0 at its base and 1 at the tip."""
    blob(m, centre, tuple(x * 0.86 for x in half), seed, lumps=0.1, subdiv=core_subdiv, part=LEAF, tone=tone)
    rnd = random.Random(seed)
    c, h = Vector(centre), Vector(half)
    ln, wd, th = leaf
    golden = math.pi * (3 - math.sqrt(5))
    up = Vector((0, 1, 0))
    for k in range(leaves):
        y = 1 - 1.55 * (k + 0.5) / leaves  # from the top down to a little below the middle
        r = math.sqrt(max(0.0, 1 - y * y))
        a = golden * k + rnd.uniform(-0.3, 0.3)
        d = Vector((math.cos(a) * r, y, math.sin(a) * r)).normalized()
        base = c + Vector((d.x * h.x, d.y * h.y, d.z * h.z)) * 0.78
        out = (d + up * 0.35 + Vector((rnd.uniform(-0.2, 0.2), 0, rnd.uniform(-0.2, 0.2)))).normalized()
        size = rnd.uniform(0.8, 1.2)
        tip = base + out * (ln * size + 0.22 * max(h.x, h.y))
        side = out.cross(up)
        side = side.normalized() if side.length > 1e-3 else Vector((1, 0, 0))
        side = (side + Vector((rnd.uniform(-0.3, 0.3),) * 3)).normalized()
        face_n = side.cross(out).normalized()
        mid = base + (tip - base) * 0.45
        vs = [m.vert(base + side * (wd * size / 2), part=LEAF, t=0.0, tone=tone),
              m.vert(base - side * (wd * size / 2), part=LEAF, t=0.0, tone=tone),
              m.vert(tip, part=LEAF, t=1.0, tone=tone),
              m.vert(mid + face_n * (th * size), part=LEAF, t=0.5, tone=tone)]
        m.part([m.face((vs[0], vs[3], vs[2])), m.face((vs[3], vs[1], vs[2])), m.face((vs[1], vs[0], vs[2])),
                m.face((vs[0], vs[1], vs[3]))], None)


def stalk(m, path, r0, r1, sides=3, part=STEM, tone=0.0, cap=True, hint=None, t0=0.0, t1=1.0):
    """A thin tapered prism along path (twigs, grass blades); `r` may be a
    (width, thickness) pair for flat blades, the width along `hint`."""
    F = frames(path, hint)
    L = [0.0]
    for a, b in zip(path, path[1:]):
        L.append(L[-1] + (b - a).length)
    rings = []
    for i, (c, (t, n, b)) in enumerate(zip(path, F)):
        f = L[i] / max(L[-1], 1e-6)
        r = r0 + (r1 - r0) * f if not isinstance(r0, tuple) else tuple(a0 + (a1 - a0) * f for a0, a1 in zip(r0, r1))
        rw, rt = (r, r) if not isinstance(r, tuple) else r
        rings.append([m.vert(c + n * (rw * math.cos(2 * math.pi * k / sides)) + b * (rt * math.sin(2 * math.pi * k / sides)),
                             part=part, t=t0 + (t1 - t0) * f, tone=tone) for k in range(sides)])
    faces = []
    for r0_, r1_ in zip(rings, rings[1:]):
        for k in range(sides):
            faces.append(m.face((r0_[k], r0_[(k + 1) % sides], r1_[(k + 1) % sides], r1_[k])))
    if cap:
        tip = m.vert(path[-1] + F[-1][0] * 0.02, part=part, t=t1, tone=tone)
        for k in range(sides):
            faces.append(m.face((rings[-1][k], rings[-1][(k + 1) % sides], tip)))
    faces.append(m.face(list(reversed(rings[0]))))
    m.part(faces, None)


def flower(m, at, normal, size, petals, colour_part=PETALS, seed=0):
    """A small blossom: a pollen boss and a ring of petals, facing `normal`."""
    rnd = random.Random(seed)
    n = Vector(normal).normalized()
    a = n.orthogonal().normalized()
    b = n.cross(a)
    tmp = bmesh.new()
    bmesh.ops.create_icosphere(tmp, subdivisions=1, radius=1.0)
    vmap = {v: m.vert(Vector(at) + n * (0.35 * size) + (a * v.co.x + b * v.co.y) * (0.36 * size)
                      + n * (v.co.z * 0.22 * size), part=CENTRE) for v in tmp.verts}
    centre = [m.face([vmap[v] for v in f.verts]) for f in tmp.faces]
    tmp.free()
    m.part(centre, None)
    for k in range(petals):
        th = 2 * math.pi * k / petals + rnd.uniform(-0.15, 0.15)
        out = a * math.cos(th) + b * math.sin(th)
        side = n.cross(out)
        base = Vector(at) + n * (0.25 * size)
        tip = base + out * size + n * (0.42 * size)
        mid = base + out * (0.55 * size) + n * (0.22 * size)
        w = 0.36 * size
        vs = [m.vert(base, part=colour_part, t=0.0), m.vert(mid + side * w, part=colour_part, t=0.5),
              m.vert(tip, part=colour_part, t=1.0), m.vert(mid - side * w, part=colour_part, t=0.5),
              m.vert(mid + n * 0.06 * size, part=colour_part, t=0.5)]
        fs = [m.face((vs[0], vs[1], vs[4])), m.face((vs[1], vs[2], vs[4])), m.face((vs[2], vs[3], vs[4])),
              m.face((vs[3], vs[0], vs[4])), m.face((vs[0], vs[3], vs[2], vs[1]))]
        m.part(fs, None)


# ---------------------------------------------------------------- the plants
def saguaro():
    m = Mesh()
    lean = Vector((0.25, 0, 0.12))
    trunk = thin(spline([(0, -SINK, 0), (0, 4, 0), Vector((0, 9, 0)) + lean * 0.4, Vector((0, 13.4, 0)) + lean], 0.5))
    tip, tdir, tr = ribbed(m, trunk, lambda f: 1.28 + 0.1 * math.sin(math.pi * min(1, f * 1.6)) - 0.12 * f, 12, 0.15,
                           dome=0.8, twist=0.12)
    arms = (
        # control points (Roblox axes), radius at the root and the tip
        ([(0.3, 5.4, 0.1), (1.6, 5.2, 0.25), (2.55, 5.65, 0.35), (2.95, 6.7, 0.4), (3.05, 8.2, 0.42), (3.0, 10.4, 0.4)],
         0.86, 0.8),
        ([(-0.3, 7.4, -0.15), (-1.55, 7.15, -0.55), (-2.35, 7.7, -0.8), (-2.65, 8.8, -0.9), (-2.7, 10.4, -0.92),
          (-2.6, 12.0, -0.9)], 0.78, 0.72),
        ([(0.1, 9.7, -0.3), (0.55, 9.65, -1.35), (0.75, 10.3, -1.95), (0.8, 11.0, -2.1)], 0.5, 0.48),
    )
    tips = [(tip, tdir, tr)]
    for pts, r0, r1 in arms:
        path = thin(spline(pts, 0.35), 6.0, 1.2)
        tips.append(ribbed(m, path, lambda f, a=r0, b=r1: a + (b - a) * f, 10, 0.15, dome=0.85, twist=0.1))
    rnd = random.Random(5)
    for i, (tp, td, r) in enumerate(tips[:3]):
        for k in range(3 if i == 0 else 2):
            a = td.orthogonal().normalized()
            th = 2 * math.pi * k / (3 if i == 0 else 2) + rnd.uniform(0, 1)
            side = (a * math.cos(th) + td.cross(a) * math.sin(th))
            at = tp - td * (r * 0.28) + side * (r * 0.7)
            flower(m, at, (td * 1.0 + side * 0.65), 0.46, 5, PETALS, seed=10 * i + k)
    return m.finish("Saguaro")


def saguaro_young():
    m = Mesh()
    path = thin(spline([(0, -SINK, 0), (0, 3, 0), (0.18, 6.3, 0.1)], 0.5))
    ribbed(m, path, lambda f: 0.98 + 0.06 * math.sin(math.pi * f) - 0.08 * f, 12, 0.15, dome=0.9, twist=0.15)
    return m.finish("SaguaroYoung")


def barrel_cactus():
    m = Mesh()
    path = thin(spline([(0, -SINK, 0), (0, 0.8, 0), (0, 1.75, 0)], 0.3), 5.0, 0.6)
    tip, td, r = ribbed(m, path, lambda f: 1.02 + 0.2 * math.sin(math.pi * min(1, f * 1.25)), 16, 0.13, dome=0.5,
                        twist=0.25)
    pup = thin(spline([(1.05, -SINK, 0.55), (1.2, 0.2, 0.65), (1.28, 0.6, 0.7)], 0.25), 5.0, 0.5)
    ribbed(m, pup, lambda f: 0.5 + 0.06 * math.sin(math.pi * f), 12, 0.13, dome=0.6, twist=0.2)
    for k in range(6):
        th = 2 * math.pi * k / 6 + 0.3
        side = Vector((math.cos(th), 0, math.sin(th)))
        at = tip - td * 0.12 + side * 0.6
        flower(m, at, td + side * 0.5, 0.26, 6, PETALS, seed=40 + k)
    return m.finish("BarrelCactus")


def sage_bush():
    """A low dome of leafy clumps with a few yellow daisies standing above it
    on short stalks (a desert shrub in bloom), stems showing at the foot."""
    m = Mesh()
    rnd = random.Random(61)
    spots = [((0, 1.0, 0), 0.85)]
    for k in range(6):
        th = 2 * math.pi * k / 6 + rnd.uniform(-0.2, 0.2)
        rr = rnd.uniform(1.15, 1.4)
        spots.append(((math.cos(th) * rr, rnd.uniform(0.5, 0.65), math.sin(th) * rr * 0.9), rnd.uniform(0.6, 0.72)))
    for k in range(3):
        th = 2 * math.pi * k / 3 + 0.5
        spots.append(((math.cos(th) * 0.6, rnd.uniform(1.35, 1.5), math.sin(th) * 0.55), rnd.uniform(0.52, 0.6)))
    for i, (c, r) in enumerate(spots):
        leafy(m, c, (r * 0.92, r * 0.74, r * 0.92), 60 + i, leaves=28, core_subdiv=1, tone=rnd.random())
    for k in range(6):
        th = 2 * math.pi * k / 6 + 0.4
        out = Vector((math.cos(th), 0, math.sin(th)))
        stalk(m, [Vector((0, -SINK, 0)) + out * 0.15, Vector((0, 0.15, 0)) + out * 0.9, Vector((0, 0.4, 0)) + out * 1.4],
              0.08, 0.045, part=STEM, tone=k / 6)
    for k in range(6):
        th = 2 * math.pi * k / 6 + rnd.uniform(-0.3, 0.3)
        rr = rnd.uniform(0.4, 1.3)
        foot = Vector((math.cos(th) * rr, 1.0, math.sin(th) * rr * 0.9))
        top = foot + Vector((math.cos(th) * 0.25, rnd.uniform(1.15, 1.45), math.sin(th) * 0.25))
        stalk(m, [foot, (foot + top) / 2 + Vector((0.05, 0, 0)), top], 0.035, 0.025, part=STEM, cap=False)
        flower(m, top - Vector((0, 0.05, 0)), Vector((math.cos(th) * 0.4, 1, math.sin(th) * 0.4)), 0.24, 7, PETALS,
               seed=70 + k)
    return m.finish("SageBush")


def dry_brush():
    """A low, wide, dense tangle of bare twigs on a woody body that shows above
    the sand (user 2026-12-03: "a body that shows above the ground"; the
    design's rattlesnakes hide in brush): a stubby trunk with roots flaring
    into the sand, four gnarled limbs reaching out low, and the twigs
    (three levels of branching, a few small olive tufts) growing out of those.
    Low enough to step over, thick enough to hide a snake."""
    m = Mesh()
    rnd = random.Random(77)

    def twig(start, direction, length, r0, depth, tone):
        pts = [Vector(start)]
        d = Vector(direction).normalized()
        segs = 3 if depth == 0 else 2
        for s_ in range(segs):
            d = (d + Vector((rnd.uniform(-0.3, 0.3), rnd.uniform(-0.08, 0.12), rnd.uniform(-0.3, 0.3)))).normalized()
            pts.append(pts[-1] + d * (length / segs))
        stalk(m, pts, r0, r0 * 0.4, sides=3, part=STEM, tone=tone, t0=0.3 if depth == 0 else 0.5)
        if depth < 2:
            for k in range(3 if depth == 0 else 2):
                at = rnd.uniform(0.35, 0.85)
                i = min(int(at * segs), segs - 1)
                base = pts[i] + (pts[i + 1] - pts[i]) * (at * segs - i)
                side = Vector((rnd.uniform(-1, 1), rnd.uniform(0.1, 0.7), rnd.uniform(-1, 1)))
                twig(base, (d + side * 0.9).normalized(), length * rnd.uniform(0.45, 0.65), r0 * 0.6, depth + 1, tone)
        elif rnd.random() < 0.5:
            leafy(m, pts[-1], (0.17, 0.13, 0.17), rnd.randint(0, 999), leaves=6, leaf=(0.2, 0.13, 0.04), core_subdiv=1,
                  tone=rnd.random())

    # the body: a short thick trunk, leaning a little, roots into the sand
    fork = Vector((0.08, 0.52, -0.03))
    stalk(m, [Vector((0, -SINK, 0)), Vector((0.03, 0.12, 0.02)), Vector((0.06, 0.34, -0.01)), fork], 0.3, 0.23,
          sides=6, part=STEM, tone=0.3, t0=0.0, t1=0.25)
    for k in range(5):
        th = 2 * math.pi * k / 5 + 0.3 + rnd.uniform(-0.25, 0.25)
        out = Vector((math.cos(th), 0, math.sin(th)))
        stalk(m, [Vector((0, 0.16, 0)) + out * 0.08, out * 0.45 + Vector((0, 0.02, 0)), out * 0.78 + Vector((0, -SINK, 0))],
              0.15, 0.07, sides=5, part=STEM, tone=0.2, t0=0.0, t1=0.15)
    # four gnarled limbs reaching out low from the top of the trunk; the twigs grow from them
    limbs = []
    for k in range(4):
        th = 2 * math.pi * k / 4 + 0.4 + rnd.uniform(-0.2, 0.2)
        out = Vector((math.cos(th), 0, math.sin(th)))
        end = fork + out * rnd.uniform(0.55, 0.7) + Vector((0, rnd.uniform(0.12, 0.24), 0))
        mid = (fork + end) / 2 + Vector((0, 0.1, 0)) + out.cross(Vector((0, 1, 0))) * rnd.uniform(-0.1, 0.1)
        stalk(m, [fork + Vector((0, -0.08, 0)), mid, end], 0.18, 0.11, sides=5, part=STEM, tone=k / 4, t0=0.2, t1=0.35)
        limbs.append((end, th))
    # low, wide twigs: a dense cover a snake can sit under
    for k in range(11):
        end, lth = limbs[k % 4]
        th = lth + (k // 4 - 1) * 0.6 + rnd.uniform(-0.2, 0.2)
        tilt = rnd.uniform(1.7, 3.0)
        start = end + Vector((rnd.uniform(-0.05, 0.05), rnd.uniform(-0.05, 0.0), rnd.uniform(-0.05, 0.05)))
        twig(start, Vector((math.cos(th) * tilt, 1.0, math.sin(th) * tilt)), rnd.uniform(1.9, 2.4), 0.09, 0, k / 11)
    return m.finish("DryBrush")


def grass_tuft():
    m = Mesh()
    rnd = random.Random(91)
    for k in range(18):
        th = 2 * math.pi * k / 18 + rnd.uniform(-0.2, 0.2)
        out = Vector((math.cos(th), 0, math.sin(th)))
        lean = rnd.uniform(0.25, 0.75)
        h = rnd.uniform(1.1, 1.9)
        base = out * rnd.uniform(0.05, 0.3) + Vector((0, -SINK, 0))
        pts = [base + out * (lean * h * (s / 4) ** 1.7) + Vector((0, h * (s / 4) - 0.25 * (s / 4) ** 2 * lean * h, 0))
               for s in range(5)]
        stalk(m, pts, (0.09, 0.025), (0.015, 0.01), sides=3, part=STEM, tone=rnd.random(),
              hint=Vector((-math.sin(th), 0, math.cos(th))))
    return m.finish("GrassTuft")


# ---------------------------------------------------------------- paint
def plant_material(name, kind):
    """kind: 'cactus' | 'barrel' | 'sage' | 'brush' | 'grass'."""
    m = bpy.data.materials.new(name + "_paint")
    g = Graph(m)
    bsdf = g.nodes["Principled BSDF"]
    tc = g.node("ShaderNodeTexCoord")
    pos, nrm = tc.outputs["Object"], tc.outputs["Normal"]
    _, _, z = g.split(pos)
    _, _, nz = g.split(nrm)
    part = g.attr("part")

    def is_part(v):
        n = g.node("ShaderNodeMath", operation="COMPARE")
        g.feed(part, n.inputs[0])
        n.inputs[1].default_value = v
        n.inputs[2].default_value = 0.4
        return n.outputs[0]

    ao = g.node("ShaderNodeAmbientOcclusion", samples=16, only_local=True)
    ao.inputs["Distance"].default_value = 0.9
    cavity = g.ss(0.95, 0.45, ao.outputs["AO"])
    up = g.ss(0.2, 0.95, nz)

    if kind in ("cactus", "barrel"):
        P = CACTUS if kind == "cactus" else BARREL
        rib = g.attr("rib")
        along = g.attr("along")
        col = g.lerp(rgb(P["deep"]), rgb(P["mid"]), g.ss(0.0, 0.6, rib))
        col = g.lerp(col, rgb(P["light"]), g.ss(0.72, 1.0, rib))
        col = g.lerp(col, rgb(P["top"]), g.math("MULTIPLY", up, 0.75))
        # soft painted mottling, then the corky foot and the sand dust
        mot = g.math("SUBTRACT", g.noise(pos, 0.9, 2.0), 0.5)
        col = g.vec("SCALE", col, scale=g.math("ADD", 1.0, g.math("MULTIPLY", mot, 0.18)))
        col = g.lerp(col, rgb(P["cork"]), g.ss(0.9, 0.1, z))
        col = g.lerp(col, rgb(SAND), g.ss(0.25, -0.25, z))
        # spines: light dots along every crest
        step = 1.9 if kind == "cactus" else 4.2
        fr = g.math("FRACT", g.math("MULTIPLY", along, step))
        dot = g.math("MULTIPLY", g.ss(0.17, 0.06, g.math("ABSOLUTE", g.math("SUBTRACT", fr, 0.5))), g.ss(0.9, 0.985, rib))
        col = g.lerp(col, rgb(P["spine"]), g.math("MULTIPLY", dot, 0.95))
        col = g.lerp(col, rgb(P["deep"]), g.math("MULTIPLY", cavity, 0.7))
        bloom = rgb(PETAL) if kind == "cactus" else rgb(CORAL)
        t = g.attr("t")
        petal = g.lerp(g.vec("SCALE", bloom, scale=0.82), bloom, g.ss(0.0, 0.8, t))
        col = g.lerp(col, petal, is_part(PETALS))
        col = g.lerp(col, rgb(POLLEN), is_part(CENTRE))
    elif kind == "sage":
        t = g.attr("t")
        tone = g.attr("tone")
        col = g.lerp(rgb(SAGE["deep"]), rgb(SAGE["mid"]), g.ss(0.0, 0.6, t))
        col = g.lerp(col, rgb(SAGE["light"]), g.math("MULTIPLY", g.ss(0.4, 1.0, t), g.math("ADD", 0.35, g.math("MULTIPLY", up, 0.6))))
        mot = g.math("SUBTRACT", g.noise(pos, 1.3, 2.0), 0.5)
        col = g.vec("SCALE", col, scale=g.math("ADD", 0.94, g.math("ADD", g.math("MULTIPLY", mot, 0.14),
                                                                   g.math("MULTIPLY", tone, 0.1))))
        col = g.lerp(col, rgb(SAGE["deep"]), g.math("MULTIPLY", cavity, 0.7))
        twig = g.lerp(rgb(TWIG["dark"]), rgb(TWIG["light"]), t)
        col = g.lerp(col, twig, is_part(STEM))
        petal = g.lerp(g.vec("SCALE", rgb(SAGE["speck"]), scale=0.85), rgb(SAGE["speck"]), g.ss(0.0, 0.8, t))
        col = g.lerp(col, petal, is_part(PETALS))
        col = g.lerp(col, rgb((196, 120, 52)), is_part(CENTRE))
    elif kind == "brush":
        t = g.attr("t")
        twig = g.lerp(rgb(TWIG["dark"]), rgb(TWIG["light"]), g.ss(0.0, 1.0, t))
        twig = g.lerp(twig, rgb(TWIG["bleach"]), g.math("MULTIPLY", up, 0.6))
        twig = g.lerp(twig, rgb(TWIG["dark"]), g.ss(0.4, -0.2, z))
        leaf = g.lerp(rgb(OLIVE["deep"]), rgb(OLIVE["light"]), g.math("ADD", g.math("MULTIPLY", t, 0.6),
                                                                    g.math("MULTIPLY", g.attr("tone"), 0.3)))
        col = g.lerp(twig, leaf, is_part(LEAF))
        col = g.lerp(col, rgb(TWIG["dark"]), g.math("MULTIPLY", cavity, 0.5))
    else:  # grass
        t = g.attr("t")
        col = g.lerp(rgb(GRASS["low"]), rgb(GRASS["mid"]), g.ss(0.0, 0.45, t))
        col = g.lerp(col, rgb(GRASS["tip"]), g.ss(0.5, 1.0, t))
        col = g.vec("SCALE", col, scale=g.math("ADD", 0.9, g.math("MULTIPLY", g.attr("tone"), 0.2)))
    gam = g.node("ShaderNodeGamma")
    g.feed(col, gam.inputs["Color"])
    gam.inputs["Gamma"].default_value = 2.2
    g.feed(gam.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.85
    return m


PLANTS = (
    # name, builder, paint, map size
    ("Saguaro", saguaro, "cactus", 1024),
    ("SaguaroYoung", saguaro_young, "cactus", 512),
    ("BarrelCactus", barrel_cactus, "barrel", 512),
    ("SageBush", sage_bush, "sage", 512),
    ("DryBrush", dry_brush, "brush", 256),
    ("GrassTuft", grass_tuft, "grass", 128),
)

STATS, OBJ = {}, {}
for name, build, kind, size in PLANTS:
    if ONLY and name not in ONLY:
        continue
    obj = build()
    paint = plant_material(name, kind)
    sk.unwrap(obj, margin=0.01)
    bake(obj, paint, size=size, normal=False)
    co = np.array([v.co[:] for v in obj.data.vertices])
    P = np.stack((-co[:, 0], co[:, 2], co[:, 1]), axis=1)
    lo, hi = P.min(axis=0), P.max(axis=0)
    STATS[name] = {"size": [round(float(x), 3) for x in hi - lo], "boxCentreAboveGround": round(float((lo[1] + hi[1]) / 2), 3),
                   "sink": SINK, "triangles": lk.triangles(obj), "mapSize": size, "maps": [f"{name}_Color.png"]}
    print(name, STATS[name])
    OBJ[name] = obj

if not ONLY:
    for o in scene.objects:
        o.select_set(o.name in OBJ and OBJ[o.name] is o)
    bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=True, export_image_format="AUTO")
    print("exported", GLB)
    with open(os.path.join(OUT, "plants.json"), "w") as fh:
        json.dump(STATS, fh, indent=2)


# ================================================================ previews
ROCKS_GLB = os.path.join(os.path.dirname(os.path.dirname(HERE)), "art", "rocks", "Rocks.glb")


def import_rocks(names):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=ROCKS_GLB)
    got = {}
    for o in [o for o in bpy.data.objects if o not in before]:
        base = o.name.split(".")[0]
        if o.type == "MESH" and base in names and base not in got:
            o.parent = None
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

    def show(name, at, yaw=0.0, scale=1.0):
        if name in OBJ:
            shown.append(copy(OBJ[name], at, yaw, scale))

    def clear():
        for o in shown:
            bpy.data.objects.remove(o)
        shown.clear()

    # the line-up with the player stand-in
    dm.location = TB((-5.2, 0, -1.5))
    for name, x in (("Saguaro", -10.5), ("SaguaroYoung", -2.5), ("BarrelCactus", 1.8), ("SageBush", 6.2),
                    ("DryBrush", 12.0), ("GrassTuft", 16.6)):
        show(name, (x, 0, 0), 15)
    shoot("plants_lineup", (3.0, 9.0, -36.0), (3.0, 5.5, 0), 34, (1800, 760))
    clear()

    # close-ups
    if "Saguaro" in OBJ:
        dm.location = TB((4.2, 0, -1.0))
        show("Saguaro", (0, 0, 0), 15)
        shoot("plants_Saguaro", (5.0, 7.5, -19.0), (0.6, 7.0, 0), 40, (1000, 1200))
        shoot("plants_Saguaro_top", (3.5, 15.5, -6.5), (0.4, 12.6, 0), 45, (1200, 900))
        clear()
    dm.location = TB((-3.5, 0, 1.5))
    show("BarrelCactus", (0, 0, 0), 30)
    show("SageBush", (4.2, 0, 1.2), 0)
    show("GrassTuft", (1.6, 0, -1.6), 0)
    show("SaguaroYoung", (-1.4, 0, 3.2), 0)
    shoot("plants_small", (3.0, 4.4, -9.0), (1.2, 1.3, 0.6), 40, (1500, 900))
    clear()
    dm.location = TB((-3.6, 0, 0.5))
    show("DryBrush", (0, 0, 0), 0)
    show("GrassTuft", (2.8, 0, -1.4), 60)
    shoot("plants_DryBrush", (3.4, 2.4, -10.8), (0.2, 1.0, 0), 38, (1500, 900))
    clear()

    # a desert corner with the rocks already in the game
    if not ONLY:
        rocks = import_rocks({"Boulder", "Spire"})
        for o in rocks.values():
            o.hide_render = True
        dm.location = TB((0.6, 0, 5.5))
        for name, at, yaw, sc in (("Saguaro", (9, 0, 14), 40, 1.0), ("Saguaro", (-16, 0, 26), 200, 1.15),
                                  ("SaguaroYoung", (-5, 0, 9), 0, 1.0), ("BarrelCactus", (3.5, 0, 2.5), 10, 1.0),
                                  ("BarrelCactus", (-8.5, 0, 4.0), 80, 0.8), ("SageBush", (-3.5, 0, 3.5), 0, 1.0),
                                  ("SageBush", (13, 0, 8), 120, 1.2), ("DryBrush", (6, 0, 6), 30, 1.0),
                                  ("GrassTuft", (1.2, 0, 1.0), 0, 1.0), ("GrassTuft", (-1.8, 0, 6.5), 90, 1.2),
                                  ("GrassTuft", (8.5, 0, 2.0), 30, 0.9), ("GrassTuft", (-10.5, 0, 9.0), 0, 1.1)):
            show(name, at, yaw, sc)
        shown.append(copy(rocks["Boulder"], (-11, 0, 14), 30, 1.0))
        shown.append(copy(rocks["Spire"], (17, 0, 24), -20, 1.3))
        shoot("plants_scene", (0, 5.5, -14), (0, 4.2, 10), 30, (1800, 900))
    print("plant previews done")
