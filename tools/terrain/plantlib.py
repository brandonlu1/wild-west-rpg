"""
Shared kit for the painted plants and trees (tools/terrain/plants.py,
tools/terrain/trees.py): the palette, the Mesh builder with its paint
attributes and buried-face culling, and the shapes (ribbed tubes, leaf
clumps, twigs and blades, blossoms). Built on rocklib, so importing it reads
the same command line as the script that imports it.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rocklib import *  # noqa: E402,F401,F403
from mathutils import noise as mnoise  # noqa: E402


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
