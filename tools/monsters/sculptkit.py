"""
sculptkit: a high-detail sculpt turned into a game model, all in Blender by
script (user, 2026-12-01: the tube-built animals "look super rudimentary ...
i want them to look like a single body, blended together so it looks like its
a real animal ... eyes and faces pretty realistic both in face, and in detail").

The method, the way a sculptor works:
  1 FORMS    anatomy as many overlapping closed shapes (lofted tubes, balls,
             capsules, spikes), each tagged with what it is (fur, skin, gum,
             nose, claw...) and which way its fur runs
  2 FUSE     a voxel remesh makes them ONE watertight skin; smoothing melts
             the joins, so limbs, neck and head flow into the body
  3 DETAIL   on that dense skin (hundreds of thousands of points): carved eye
             sockets, eyelids, nostrils, wrinkles, and fur strands as
             displacement along the fur's flow
  4 PAINT    every point gets a colour and a roughness from its tag, its
             place and its cavity (creases dark, edges light)
  5 BAKE     a game-weight copy (about 20,000 triangles) is unwrapped and the
             dense sculpt is baked onto it as colour, normal and roughness
             maps. Roblox turns a glb's textured material into a
             SurfaceAppearance on import (measured with the gear and the old
             canine fur), so nothing else is needed in the game

All positions are in Roblox axes (x right, y up, -z ahead), studs.
"""

import math
import os
import time

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

import loftkit as lk

T0 = time.time()


def log(text):
    print(f"[{time.time() - T0:6.1f}s] {text}", flush=True)


def activate(obj):
    for o in bpy.context.scene.objects:
        o.select_set(False)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def smoothstep(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * (3 - 2 * x)


def srgb_to_linear(c):
    c = np.asarray(c, dtype=np.float64)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


_PERM = np.random.default_rng(1234).permutation(256)
_PERM = np.concatenate((_PERM, _PERM, _PERM))
_GRAD = np.array([[1, 1, 0], [-1, 1, 0], [1, -1, 0], [-1, -1, 0], [1, 0, 1], [-1, 0, 1], [1, 0, -1], [-1, 0, -1],
                  [0, 1, 1], [0, -1, 1], [0, 1, -1], [0, -1, -1]], dtype=np.float64)


def perlin(p, seed=0):
    """Gradient noise, about -1..1, for an (n, 3) array of points: smooth, no grid look."""
    p = np.asarray(p, dtype=np.float64) + np.array([seed * 17.31, seed * 7.77, seed * 3.13])
    i = np.floor(p).astype(np.int64)
    f = p - i
    i &= 255
    u = f * f * f * (f * (f * 6 - 15) + 10)
    x0, y0, z0 = i[:, 0], i[:, 1], i[:, 2]
    x1, y1, z1 = (x0 + 1) & 255, (y0 + 1) & 255, (z0 + 1) & 255
    fx, fy, fz = f[:, 0], f[:, 1], f[:, 2]

    def g(ix, iy, iz, dx, dy, dz):
        G = _GRAD[_PERM[_PERM[_PERM[ix] + iy] + iz] % 12]
        return G[:, 0] * dx + G[:, 1] * dy + G[:, 2] * dz

    n000 = g(x0, y0, z0, fx, fy, fz)
    n100 = g(x1, y0, z0, fx - 1, fy, fz)
    n010 = g(x0, y1, z0, fx, fy - 1, fz)
    n110 = g(x1, y1, z0, fx - 1, fy - 1, fz)
    n001 = g(x0, y0, z1, fx, fy, fz - 1)
    n101 = g(x1, y0, z1, fx - 1, fy, fz - 1)
    n011 = g(x0, y1, z1, fx, fy - 1, fz - 1)
    n111 = g(x1, y1, z1, fx - 1, fy - 1, fz - 1)
    ux, uy, uz = u[:, 0], u[:, 1], u[:, 2]
    nx00 = n000 + ux * (n100 - n000)
    nx10 = n010 + ux * (n110 - n010)
    nx01 = n001 + ux * (n101 - n001)
    nx11 = n011 + ux * (n111 - n011)
    nxy0 = nx00 + uy * (nx10 - nx00)
    nxy1 = nx01 + uy * (nx11 - nx01)
    return nxy0 + uz * (nxy1 - nxy0)


def vnoise(p, seed=0):
    """Smooth noise, 0..1, for an (n, 3) array of points (two octaves of gradient noise)."""
    p = np.asarray(p, dtype=np.float64)
    n = perlin(p, seed) * 0.7 + perlin(p * 2.03 + 11.7, seed + 1) * 0.3
    return np.clip(0.5 + 0.75 * n, 0.0, 1.0)


# ---------------------------------------------------------------- a tube with shaped sections
class Tube:
    """A tube along a path of stations ((x, y, z), half width, top, bottom[, power[, narrow top[, narrow bottom]]]).
    `ref` is the direction a section's "side" is square to: (0, 1, 0) for a
    trunk, neck or head (top = up), (1, 0, 0) for a leg (top = outward, the
    half width runs fore and aft)."""

    def __init__(self, stations, ref=(0, 1, 0)):
        self.ref = Vector(ref)
        n = len(stations)
        self.n = n
        self.keys = []
        for i, s in enumerate(stations):
            self.keys.append({"t": i / (n - 1), "cx": s[0][0], "cy": s[0][1], "cz": s[0][2], "rx": s[1], "top": s[2],
                              "bot": s[3], "p": s[4] if len(s) > 4 else 2.2, "nar": s[5] if len(s) > 5 else 0.0,
                              "narb": s[6] if len(s) > 6 else 0.0})

    def f(self, t, name):
        return lk.catmull(self.keys, min(max(t, 0.0), 1.0), name)

    def centre(self, t):
        return Vector((self.f(t, "cx"), self.f(t, "cy"), self.f(t, "cz")))

    def speed(self, t):
        a, b = max(t - 0.003, 0.0), min(t + 0.003, 1.0)
        return max((self.centre(b) - self.centre(a)).length / (b - a), 1e-6)

    def frame(self, t):
        a, b = self.centre(max(t - 0.004, 0.0)), self.centre(min(t + 0.004, 1.0))
        tan = (b - a).normalized()
        side = self.ref.cross(tan)
        side = side.normalized() if side.length > 1e-6 else Vector((1, 0, 0))
        return tan, side, tan.cross(side).normalized()

    def point(self, t, u, grow=0.0):
        """u: turns round the section, 0 = top, 0.5 = bottom, +-0.25 = the sides."""
        th = math.pi / 2 - u * 2 * math.pi
        e = 2 / max(self.f(t, "p"), 1.2)
        c, s = math.cos(th), math.sin(th)
        x = (self.f(t, "rx") + grow) * lk.spow(c, e)
        x *= 1 - (self.f(t, "nar") if s > 0 else self.f(t, "narb")) * s * s
        y = ((self.f(t, "top") if s >= 0 else self.f(t, "bot")) + grow) * lk.spow(s, e)
        _, side, up = self.frame(t)
        return self.centre(t) + side * x + up * y

    def normal(self, t, u):
        du = self.point(t, u + 0.004) - self.point(t, u - 0.004)
        dt = self.point(min(t + 0.003, 1.0), u) - self.point(max(t - 0.003, 0.0), u)
        n = du.cross(dt)
        if n.length < 1e-9:
            return Vector((0, 1, 0))
        n.normalize()
        return n if n.dot(self.point(t, u) - self.centre(t)) >= 0 else -n

    def rows(self, step):
        ts, t = [0.0], 0.0
        while t < 1.0:
            t = min(t + step / self.speed(t), 1.0)
            ts.append(t)
        if len(ts) > 3 and ts[-1] - ts[-2] < 0.4 * (ts[-2] - ts[-3]):
            del ts[-2]
        return ts


# ---------------------------------------------------------------- 1 forms
class Forms:
    """Closed shapes collected into one mesh. Set `tag` (what the next shapes
    are) before adding them; each shape carries the way its fur runs."""

    def __init__(self):
        self.bm = bmesh.new()
        self.tag_layer = self.bm.faces.layers.int.new("tag")
        self.flow_layers = [self.bm.faces.layers.float.new(n) for n in ("fx", "fy", "fz")]
        self.along_layer = self.bm.faces.layers.float.new("along")   # 0 at a spike's root .. 1 at its tip
        self.tags = []          # tag names, by id
        self.tag = "fur"

    def _tag_id(self):
        if self.tag not in self.tags:
            self.tags.append(self.tag)
        return self.tags.index(self.tag)

    def _face(self, verts, flow):
        try:
            f = self.bm.faces.new(verts)
        except ValueError:
            return
        f[self.tag_layer] = self._tag_id()
        for layer, value in zip(self.flow_layers, flow):
            f[layer] = value
        if len(flow) > 3:
            f[self.along_layer] = flow[3]

    def _loft(self, rings, flows):
        """rings: lists of points (same count); closed with a fan at each end."""
        n = len(rings[0])
        vs = [[self.bm.verts.new(lk.to_blender(p)) for p in ring] for ring in rings]
        for a in range(len(rings) - 1):
            for k in range(n):
                k2 = (k + 1) % n
                self._face((vs[a][k], vs[a][k2], vs[a + 1][k2], vs[a + 1][k]), flows[a])
        for end in (0, -1):
            centre = sum(rings[end], Vector()) / n
            c = self.bm.verts.new(lk.to_blender(centre))
            for k in range(n):
                self._face((vs[end][k], vs[end][(k + 1) % n], c), flows[end])

    def tube(self, tube, cols=28, step=0.1, flow=None, reverse=False):
        """flow: a fixed direction, or None for along the tube (reverse: toward its start)."""
        ts = tube.rows(step)
        rings, flows = [], []
        for t in ts:
            rings.append([tube.point(t, k / cols) for k in range(cols)])
            tan = tube.frame(t)[0]
            flows.append(tuple(flow) if flow is not None else tuple(-tan if reverse else tan))
        self._loft(rings, flows)

    def ball(self, centre, radii, axes=None, flow=(0, 0, 1), segs=20):
        c = Vector(centre)
        radii = (radii, radii, radii) if isinstance(radii, (int, float)) else radii
        ex, ey, ez = [Vector(a) for a in (axes or ((1, 0, 0), (0, 1, 0), (0, 0, 1)))]
        rows = max(segs // 2, 6)
        rings = []
        for a in range(1, rows):
            phi = math.pi * a / rows
            rings.append([c + ex * (radii[0] * math.sin(phi) * math.cos(2 * math.pi * k / segs)) + ey * (radii[1] * math.cos(phi))
                          + ez * (radii[2] * math.sin(phi) * math.sin(2 * math.pi * k / segs)) for k in range(segs)])
        vs = [[self.bm.verts.new(lk.to_blender(p)) for p in ring] for ring in rings]
        top = self.bm.verts.new(lk.to_blender(c + ey * radii[1]))
        bottom = self.bm.verts.new(lk.to_blender(c - ey * radii[1]))
        for k in range(segs):
            k2 = (k + 1) % segs
            self._face((top, vs[0][k], vs[0][k2]), flow)
            self._face((bottom, vs[-1][k], vs[-1][k2]), flow)
            for a in range(len(rings) - 1):
                self._face((vs[a][k], vs[a][k2], vs[a + 1][k2], vs[a + 1][k]), flow)

    def capsule(self, a, b, ra, rb=None, flow=None, n=14, squash=1.0, up=None):
        """A rounded rod from a to b, radius ra at a and rb at b. `squash`
        flattens it across `up` (a lip, a blade)."""
        a, b = Vector(a), Vector(b)
        rb = ra if rb is None else rb
        d = b - a
        length = d.length
        d = d / max(length, 1e-9)
        ref = Vector(up) if up is not None else (Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0)))
        ax = d.cross(ref).normalized()
        ay = ax.cross(d).normalized()
        rings = []
        lat = (-80, -55, -28, 0)
        for deg in lat:                                   # the round end at a
            r, off = ra * math.cos(math.radians(deg)), ra * math.sin(math.radians(deg))
            rings.append((a + d * off, r))
        for s in (0.33, 0.66):
            rings.append((a + d * (length * s), ra + (rb - ra) * s))
        for deg in reversed(lat):                         # the round end at b
            r, off = rb * math.cos(math.radians(deg)), -rb * math.sin(math.radians(deg))
            rings.append((b + d * off, r))
        fl = tuple(flow) if flow is not None else tuple(d)
        pts = [[c + ax * (r * math.cos(2 * math.pi * k / n)) + ay * (r * squash * math.sin(2 * math.pi * k / n)) for k in range(n)] for c, r in rings]
        self._loft(pts, [fl] * len(pts))

    def spike(self, base, tip, r, bend=(0, 0, 0), n=7, samples=6, squash=1.0, up=None, power=1.0, tip_r=0.012):
        """A tapering curved spike (a tuft of fur, a tooth, a claw): from base
        to tip, bowed by `bend` at its middle."""
        base, tip, bend = Vector(base), Vector(tip), Vector(bend)
        d = (tip - base).normalized()
        ref = Vector(up) if up is not None else (Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0)))
        ax = d.cross(ref).normalized()
        ay = ax.cross(d).normalized()
        pts, flows = [], []
        for s in range(samples + 1):
            t = s / samples
            c = base + (tip - base) * t + bend * (4 * t * (1 - t))
            rr = r * (1 - t) ** power + tip_r
            pts.append([c + ax * (rr * math.cos(2 * math.pi * k / n)) + ay * (rr * squash * math.sin(2 * math.pi * k / n)) for k in range(n)])
            flows.append((d.x, d.y, d.z, min(t + 0.5 / samples, 1.0)))
        self._loft(pts, flows)

    def finish(self, name):
        """-> (object, BVH tree of the shapes, per-face tag ids, per-face flow (+ along, the 4th column))."""
        bm = self.bm
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.faces.ensure_lookup_table()
        tags = np.array([f[self.tag_layer] for f in bm.faces], dtype=np.int32)
        flow = np.array([[f[layer] for layer in self.flow_layers] + [f[self.along_layer]] for f in bm.faces], dtype=np.float64)
        tree = BVHTree.FromBMesh(bm)
        me = bpy.data.meshes.new(name)
        bm.to_mesh(me)
        obj = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(obj)
        return obj, tree, tags, flow


# ---------------------------------------------------------------- 2 fuse, 3 detail, 4 paint
class Sculpt:
    """The dense fused skin, as arrays: P points (Roblox axes), tag ids, flow."""

    def __init__(self, forms, name, voxel=0.03):
        pre, tree, face_tags, face_flow = forms.finish(name + "_forms")
        self.tags = list(forms.tags)
        obj = pre.copy()
        obj.data = pre.data.copy()
        obj.name = name
        obj.data.name = name
        bpy.context.scene.collection.objects.link(obj)
        activate(obj)
        m = obj.modifiers.new("Fuse", "REMESH")
        m.mode, m.voxel_size = "VOXEL", voxel
        bpy.ops.object.modifier_apply(modifier=m.name)
        bpy.data.objects.remove(pre, do_unlink=True)
        self.obj = obj
        self.voxel = voxel
        self.pull()
        n = len(self.P)
        log(f"{name}: fused into {n} points")
        # What each point is, and its fur's flow: from the nearest shape.
        tag = np.zeros(n, dtype=np.int32)
        flow = np.zeros((n, 4))
        for i in range(n):
            x, y, z = self.P[i]
            hit = tree.find_nearest((-x, z, y))
            if hit[2] is not None:
                tag[i] = face_tags[hit[2]]
                flow[i] = face_flow[hit[2]]
        self.tag = tag
        self.flow = flow[:, :3].copy()
        self.along = flow[:, 3].copy()           # how far along its spike each point is (0 off any spike)
        e = np.empty(len(obj.data.edges) * 2, dtype=np.int32)
        obj.data.edges.foreach_get("vertices", e)
        self.edges = e.reshape(-1, 2)
        self.degree = np.bincount(self.edges.ravel(), minlength=n).astype(np.float64)
        self.degree[self.degree == 0] = 1
        self.colour = np.full((n, 3), 128.0)
        self.rough = np.full(n, 0.85)

    # --- arrays <-> mesh
    def pull(self):
        me = self.obj.data
        a = np.empty(len(me.vertices) * 3, dtype=np.float32)
        me.vertices.foreach_get("co", a)
        b = a.reshape(-1, 3).astype(np.float64)
        self.P = np.stack((-b[:, 0], b[:, 2], b[:, 1]), axis=1)

    def push(self):
        me = self.obj.data
        b = np.stack((-self.P[:, 0], self.P[:, 2], self.P[:, 1]), axis=1).astype(np.float32)
        me.vertices.foreach_set("co", b.ravel())
        me.update()

    def normals(self):
        self.push()
        me = self.obj.data
        a = np.empty(len(me.vertices) * 3, dtype=np.float32)
        me.vertex_normals.foreach_get("vector", a)
        b = a.reshape(-1, 3).astype(np.float64)
        return np.stack((-b[:, 0], b[:, 2], b[:, 1]), axis=1)

    def is_tag(self, *names):
        ids = [self.tags.index(nm) for nm in names if nm in self.tags]
        return np.isin(self.tag, ids)

    def mean_of_neighbours(self, X):
        total = np.zeros_like(X)
        np.add.at(total, self.edges[:, 0], X[self.edges[:, 1]])
        np.add.at(total, self.edges[:, 1], X[self.edges[:, 0]])
        return total / (self.degree[:, None] if X.ndim == 2 else self.degree)

    def smooth(self, iterations, weight=None, factor=0.5):
        """Melt the joins. weight: 0..1 per point (hard things keep their shape)."""
        w = factor if weight is None else (factor * weight)[:, None]
        for _ in range(iterations):
            self.P += (self.mean_of_neighbours(self.P) - self.P) * w
        self.push()

    def blur(self, values, iterations):
        for _ in range(iterations):
            values = 0.5 * values + 0.5 * self.mean_of_neighbours(values)
        return values

    # --- carving and building up
    def _sides(self, centre, mirror):
        c = np.array(centre, dtype=np.float64)
        return [c] if not mirror or abs(c[0]) < 1e-6 else [c, c * np.array([-1.0, 1.0, 1.0])]

    @staticmethod
    def _mirror_axes(axes, flip):
        if axes is None:
            return np.eye(3)
        m = np.array([list(a) for a in axes], dtype=np.float64)
        if flip:
            m = m * np.array([-1.0, 1.0, 1.0])
        return m

    def ellipsoid_q(self, centre, radii, axes=None):
        """How far inside an ellipsoid each point is: < 1 inside. axes: the three directions of its radii."""
        m = self._mirror_axes(axes, False)
        local = (self.P - np.array(centre)) @ m.T
        return np.linalg.norm(local / np.array(radii), axis=1)

    def dent(self, centre, radii, direction, axes=None, mirror=True):
        """Press an ellipsoid into the skin along `direction` (a socket, a nostril)."""
        for k, c in enumerate(self._sides(centre, mirror)):
            flip = k == 1
            m = self._mirror_axes(axes, flip)
            d = np.array(direction, dtype=np.float64) * (np.array([-1.0, 1.0, 1.0]) if flip else 1.0)
            d /= np.linalg.norm(d)
            r = np.array(radii, dtype=np.float64)
            q = ((self.P - c) @ m.T) / r
            dq = (m @ d) / r
            inside = np.linalg.norm(q, axis=1) < 1.0
            if not inside.any():
                continue
            qi = q[inside]
            b = qi @ dq
            a = dq @ dq
            cc = (qi * qi).sum(axis=1) - 1.0
            t = (-b + np.sqrt(np.maximum(b * b - a * cc, 0.0))) / a
            self.P[inside] += d * t[:, None]
        self.push()

    def swell(self, centre, radius, height, mirror=True, along=None, radii=None, axes=None):
        """Raise (or sink, height < 0) a soft bump: along the normal, or along `along`."""
        N = self.normals() if along is None else None
        for k, c in enumerate(self._sides(centre, mirror)):
            flip = k == 1
            if radii is not None:
                m = self._mirror_axes(axes, flip)
                d2 = ((((self.P - c) @ m.T) / np.array(radii)) ** 2).sum(axis=1)
            else:
                d2 = ((self.P - c) ** 2).sum(axis=1) / (radius * radius)
            w = np.where(d2 < 9.0, np.exp(-d2), 0.0) * height
            if along is None:
                self.P += N * w[:, None]
            else:
                d = np.array(along, dtype=np.float64) * (np.array([-1.0, 1.0, 1.0]) if flip else 1.0)
                self.P += d * w[:, None]
        self.push()

    def groove(self, a, b, radius, depth, mirror=True):
        """A soft channel (depth > 0) or ridge (depth < 0) along the line a-b."""
        N = self.normals()
        for k, c in enumerate(self._sides(a, mirror)):
            flip = np.array([-1.0, 1.0, 1.0]) if k == 1 else 1.0
            a_, b_ = np.array(a) * flip, np.array(b) * flip
            ab = b_ - a_
            t = np.clip(((self.P - a_) @ ab) / (ab @ ab), 0, 1)
            d2 = ((self.P - (a_ + t[:, None] * ab)) ** 2).sum(axis=1) / (radius * radius)
            w = np.where(d2 < 9.0, np.exp(-d2), 0.0) * depth
            self.P -= N * w[:, None]
        self.push()

    def near_line(self, a, b, radius, mirror=True):
        """0..1: how close each point is to the line a-b (for paint)."""
        best = np.zeros(len(self.P))
        for k, c in enumerate(self._sides(a, mirror)):
            flip = np.array([-1.0, 1.0, 1.0]) if k == 1 else 1.0
            a_, b_ = np.array(a) * flip, np.array(b) * flip
            ab = b_ - a_
            t = np.clip(((self.P - a_) @ ab) / max(ab @ ab, 1e-12), 0, 1)
            d = np.linalg.norm(self.P - (a_ + t[:, None] * ab), axis=1)
            best = np.maximum(best, 1 - smoothstep(d / radius))
        return best

    def near_point(self, centre, radius, mirror=True):
        best = np.zeros(len(self.P))
        for c in self._sides(centre, mirror):
            best = np.maximum(best, 1 - smoothstep(np.linalg.norm(self.P - c, axis=1) / radius))
        return best

    def strands(self, freq, stretch=5.0, seed=0, sharp=1.5):
        """A strand pattern, 0..1 (ridges running along each point's fur flow)."""
        f = self.flow
        along = (self.P * f).sum(axis=1)
        p = (self.P - f * (along * (1 - 1 / stretch))[:, None]) * freq
        v = perlin(p, seed) + 0.35 * perlin(p * 2.1 + 5.3, seed + 3)
        return np.clip(1 - np.abs(v) * 1.6, 0, 1) ** sharp

    def fur(self, amount, freq=14.0, stretch=6.0, seed=1):
        """Fur as relief: strands along the flow, with broader locks under them.
        amount: per-point height in studs (0 where there is no fur)."""
        N = self.normals()
        fine = self.strands(freq, stretch, seed)
        locks = self.strands(freq * 0.3, stretch * 0.7, seed + 7, sharp=1.0)
        self.relief = 0.55 * fine + 0.45 * locks                     # kept for the paint
        self.P += N * ((self.relief - 0.5) * amount)[:, None]
        self.push()

    def cavity(self, wide=6):
        """-1..1 per point: + in creases, - on ridges and tips (fine and broad together)."""
        N = self.normals()
        lap = ((self.mean_of_neighbours(self.P) - self.P) * N).sum(axis=1) / self.voxel
        lap = self.blur(lap, 1)
        fine = np.clip(lap * 1.6, -1, 1)
        broad = np.clip(self.blur(lap, wide) * 7.0, -1, 1)
        return 0.45 * fine + 0.55 * broad

    def store_paint(self):
        """Write colour (0..255 sRGB per point) and roughness as attributes for the bake."""
        me = self.obj.data
        for name, values in (("Col", srgb_to_linear(np.clip(self.colour, 0, 255) / 255.0)),
                             ("Rough", np.repeat(np.clip(self.rough, 0, 1)[:, None], 3, axis=1))):
            attr = me.color_attributes.get(name) or me.color_attributes.new(name, "FLOAT_COLOR", "POINT")
            data = np.concatenate((values, np.ones((len(values), 1))), axis=1).astype(np.float32)
            attr.data.foreach_set("color", data.ravel())
        me.color_attributes.active_color = me.color_attributes["Col"]
        me.color_attributes.render_color_index = list(me.color_attributes).index(me.color_attributes["Col"])
        for poly in me.polygons:
            poly.use_smooth = True
        me.update()


    def store_flow(self, fur, blur=6):
        """The fur's flow (smoothed, lying in the surface) and how furry each point is,
        as attributes for fur_material."""
        N = self.normals()
        f = self.blur(self.flow.copy(), blur)
        f -= N * (f * N).sum(axis=1)[:, None]
        f /= np.linalg.norm(f, axis=1, keepdims=True) + 1e-9
        me = self.obj.data
        fb = np.stack((-f[:, 0], f[:, 2], f[:, 1]), axis=1).astype(np.float32)
        a = me.attributes.get("flow") or me.attributes.new("flow", "FLOAT_VECTOR", "POINT")
        a.data.foreach_set("vector", fb.ravel())
        m = me.attributes.get("fur") or me.attributes.new("fur", "FLOAT", "POINT")
        m.data.foreach_set("value", np.clip(self.blur(np.asarray(fur, dtype=np.float64), 2), 0, 1).astype(np.float32))
        me.update()


def fur_material(name="Fur", freq=55.0, stretch=9.0, bump=0.7):
    """The sculpt's surface: its painted colour and roughness, with fine fur strands
    combed along the `flow` attribute where `fur` is 1 (dark roots, light tips,
    and a bump so the strands catch light). Used for previews and for the bake."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    N, L = nt.nodes, nt.links
    bsdf = N["Principled BSDF"]

    def attr(nm):
        a = N.new("ShaderNodeAttribute")
        a.attribute_name = nm
        return a

    def vmath(op, a, b=None, scale=None):
        v = N.new("ShaderNodeVectorMath")
        v.operation = op
        L.new(a, v.inputs[0])
        if b is not None:
            L.new(b, v.inputs[1])
        if scale is not None:
            v.inputs["Scale"].default_value = scale
        return v

    def math(op, a, b=None, value=None, value0=None):
        v = N.new("ShaderNodeMath")
        v.operation = op
        if value0 is not None:
            v.inputs[0].default_value = value0
            L.new(a, v.inputs[1])
        else:
            L.new(a, v.inputs[0])
            if b is not None:
                L.new(b, v.inputs[1])
            elif value is not None:
                v.inputs[1].default_value = value
        return v

    col, flow, fur, rough = attr("Col"), attr("flow"), attr("fur"), attr("Rough")
    tc = N.new("ShaderNodeTexCoord")
    P = tc.outputs["Object"]
    along = vmath("DOT_PRODUCT", P, flow.outputs["Vector"])
    fa = N.new("ShaderNodeVectorMath")
    fa.operation = "SCALE"
    L.new(flow.outputs["Vector"], fa.inputs[0])
    L.new(along.outputs["Value"], fa.inputs["Scale"])
    perp = vmath("SUBTRACT", P, fa.outputs["Vector"])

    def strands(f, st, detail):
        a = vmath("SCALE", perp.outputs["Vector"], scale=f)
        b = vmath("SCALE", fa.outputs["Vector"], scale=f / st)
        c = vmath("ADD", a.outputs["Vector"], b.outputs["Vector"])
        nz = N.new("ShaderNodeTexNoise")
        nz.noise_dimensions = "3D"
        nz.inputs["Scale"].default_value = 1.0
        nz.inputs["Detail"].default_value = detail
        nz.inputs["Roughness"].default_value = 0.55
        L.new(c.outputs["Vector"], nz.inputs["Vector"])
        r = math("SUBTRACT", nz.outputs["Fac"], value=0.5)
        r = math("ABSOLUTE", r.outputs[0])
        r = math("MULTIPLY", r.outputs[0], value=2.0)
        r = math("SUBTRACT", r.outputs[0], value0=1.0)          # 1 - |2n - 1|: a ridge along each strand
        return math("POWER", r.outputs[0], value=2.0)

    fine = strands(freq, stretch, 4.0)
    locks = strands(freq / 5.0, stretch * 0.6, 2.0)
    h = math("MULTIPLY", fine.outputs[0], value=0.65)
    h2 = math("MULTIPLY", locks.outputs[0], value=0.35)
    height = math("ADD", h.outputs[0], h2.outputs[0])
    # colour: col * (1 + fur * (0.85 * h - 0.45))
    k = math("MULTIPLY", height.outputs[0], value=1.15)
    k = math("SUBTRACT", k.outputs[0], value=0.55)
    k = math("MULTIPLY", k.outputs[0], fur.outputs["Fac"])
    k = math("ADD", k.outputs[0], value=1.0)
    shaded = N.new("ShaderNodeVectorMath")
    shaded.operation = "SCALE"
    L.new(col.outputs["Color"], shaded.inputs[0])
    L.new(k.outputs[0], shaded.inputs["Scale"])
    L.new(shaded.outputs["Vector"], bsdf.inputs["Base Color"])
    hb = math("MULTIPLY", height.outputs[0], fur.outputs["Fac"])
    bp = N.new("ShaderNodeBump")
    bp.inputs["Strength"].default_value = bump
    bp.inputs["Distance"].default_value = 0.006
    L.new(hb.outputs[0], bp.inputs["Height"])
    L.new(bp.outputs["Normal"], bsdf.inputs["Normal"])
    L.new(rough.outputs["Fac"], bsdf.inputs["Roughness"])
    return m


def eye_material(name, iris, rim, pupil, sclera, pupil_angle=0.2, iris_angle=0.62):
    """A wet eyeball looking along the object's +Z (Blender): pupil, a streaked iris
    darkening to its rim, and the white (or bloodshot) beyond."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    N, L = nt.nodes, nt.links
    bsdf = N["Principled BSDF"]
    tc = N.new("ShaderNodeTexCoord")
    nrm = N.new("ShaderNodeVectorMath")
    nrm.operation = "NORMALIZE"
    L.new(tc.outputs["Object"], nrm.inputs[0])
    sep = N.new("ShaderNodeSeparateXYZ")
    L.new(nrm.outputs["Vector"], sep.inputs[0])
    nz = N.new("ShaderNodeTexNoise")                 # radial streaks
    nz.inputs["Scale"].default_value = 14.0
    nz.inputs["Detail"].default_value = 6.0
    L.new(nrm.outputs["Vector"], nz.inputs["Vector"])
    ramp = N.new("ShaderNodeValToRGB")
    L.new(sep.outputs["Z"], ramp.inputs["Fac"])
    els = ramp.color_ramp.elements

    def lin(c):
        return (*srgb_to_linear(np.array(c) / 255.0), 1.0)

    els[0].position = 0.0
    els[0].color = lin(sclera)
    els[1].position = 1.0
    els[1].color = lin(pupil)
    for pos, c in ((math.cos(iris_angle + 0.05), sclera), (math.cos(iris_angle), rim), (math.cos(iris_angle - 0.12), iris),
                   (math.cos(pupil_angle + 0.04), tuple(min(255, x * 1.15) for x in iris)), (math.cos(pupil_angle), pupil)):
        e = els.new(pos)
        e.color = lin(c)
    shade = N.new("ShaderNodeVectorMath")
    shade.operation = "SCALE"
    L.new(ramp.outputs["Color"], shade.inputs[0])
    k = N.new("ShaderNodeMath")
    k.operation = "MULTIPLY_ADD"
    L.new(nz.outputs["Fac"], k.inputs[0])
    k.inputs[1].default_value = 0.7
    k.inputs[2].default_value = 0.65
    L.new(k.outputs[0], shade.inputs["Scale"])
    L.new(shade.outputs["Vector"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.04
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = 1.0
        bsdf.inputs["Coat Roughness"].default_value = 0.02
    return m


def eyeball(name, centre, gaze, r, material):
    """A UV sphere at `centre` (Roblox axes) looking along `gaze`, radius r."""
    bm = bmesh.new()
    bm.loops.layers.uv.new("UVMap")                 # create_uvsphere fills it only if it exists
    bmesh.ops.create_uvsphere(bm, u_segments=28, v_segments=16, radius=r, calc_uvs=True)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for poly in me.polygons:
        poly.use_smooth = True
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    g = Vector(lk.to_blender(gaze)).normalized()
    obj.rotation_mode = "QUATERNION"
    obj.rotation_quaternion = g.to_track_quat("Z", "Y")
    obj.location = lk.to_blender(centre)
    me.materials.append(material)
    return obj


# ---------------------------------------------------------------- 5 the game-weight copy and its maps
def lowpoly(high, name, triangles):
    # The game finds pieces by name ("Body", "Jaw"): the sculpt must not hold the name,
    # or the copy becomes "Body.001" (the glTF importer names MeshParts after the mesh).
    if high.name == name:
        high.name = name + "_sculpt"
        high.data.name = name + "_sculpt"
    low = high.copy()
    low.data = high.data.copy()
    low.name = name
    low.data.name = name
    bpy.context.scene.collection.objects.link(low)
    for attr in list(low.data.color_attributes):       # the game copy carries textures, not vertex colours
        low.data.color_attributes.remove(attr)
    count = lk.decimate_to(low, triangles)
    log(f"{name}: {count} triangles")
    return low


def unwrap(low, boost=None, margin=0.003):
    """UVs for the game copy. boost(point) -> how much more texture a face
    there deserves (a face needs more than a flank)."""
    activate(low)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=margin, area_weight=0.0, correct_aspect=True)
    bpy.ops.object.mode_set(mode="OBJECT")
    if boost is not None:
        bm = bmesh.new()
        bm.from_mesh(low.data)
        uv = bm.loops.layers.uv.verify()
        bm.faces.ensure_lookup_table()
        seen = set()
        for start in bm.faces:
            if start.index in seen:
                continue
            island, stack = [], [start]
            seen.add(start.index)
            while stack:
                f = stack.pop()
                island.append(f)
                for loop in f.loops:
                    for other in loop.edge.link_loops:
                        g = other.face
                        if g.index in seen:
                            continue
                        # the same edge with the same UVs on both sides: one island
                        a0, a1 = loop[uv].uv, loop.link_loop_next[uv].uv
                        b0, b1 = other[uv].uv, other.link_loop_next[uv].uv
                        if (a0 - b1).length < 1e-5 and (a1 - b0).length < 1e-5:
                            seen.add(g.index)
                            stack.append(g)
            area = sum(f.calc_area() for f in island) or 1e-9
            k = sum(boost(lk.to_roblox(f.calc_center_median())) * f.calc_area() for f in island) / area
            if abs(k - 1) > 1e-3:
                loops = [loop for f in island for loop in f.loops]
                centre = sum((loop[uv].uv for loop in loops), Vector((0, 0))) / len(loops)
                for loop in loops:
                    loop[uv].uv = centre + (loop[uv].uv - centre) * k
        bm.to_mesh(low.data)
        bm.free()
    activate(low)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(margin=margin)
    bpy.ops.object.mode_set(mode="OBJECT")


def toon_material(name="Toon", roughness=0.75):
    """A stylized surface: the sculpt's painted colour (the `Col` attribute), matte, no fine detail."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    a = nt.nodes.new("ShaderNodeAttribute")
    a.attribute_name = "Col"
    nt.links.new(a.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = roughness
    return m


def flat_material(name, rgb, roughness=0.5, emission=0.0):
    """One colour (sRGB 0..255), for previews of pieces the game colours by role."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    c = (*srgb_to_linear(np.array(rgb) / 255.0), 1.0)
    bsdf.inputs["Base Color"].default_value = c
    bsdf.inputs["Roughness"].default_value = roughness
    if emission > 0:
        bsdf.inputs["Emission Color"].default_value = c
        bsdf.inputs["Emission Strength"].default_value = emission
    return m


def bake(high, low, size, out, name, extrusion=0.08, material=None, colour_only=False):
    """Bake the sculpt's colour, surface detail (normal) and roughness onto the
    game copy, from `material` on the sculpt (fur_material by default). Returns
    the material now on `low`."""
    scene = bpy.context.scene
    engine = scene.render.engine
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 4
    scene.render.bake.margin = max(4, size // 128)
    hm = material or fur_material(name + "_sculpt")
    high.data.materials.clear()
    high.data.materials.append(hm)

    lm = bpy.data.materials.new(name)
    lm.use_nodes = True
    lt = lm.node_tree
    bsdf = lt.nodes["Principled BSDF"]
    low.data.materials.clear()
    low.data.materials.append(lm)

    def image(suffix, colour):
        img = bpy.data.images.new(f"{name}_{suffix}", size, size, alpha=False)
        if not colour:
            img.colorspace_settings.name = "Non-Color"
        img.filepath_raw = os.path.join(out, f"{name}_{suffix}.png")
        img.file_format = "PNG"
        node = lt.nodes.new("ShaderNodeTexImage")
        node.image = img
        return img, node

    col, col_node = image("Color", True)
    if colour_only:
        nrm = rgh = nrm_node = rgh_node = None
    else:
        nrm, nrm_node = image("Normal", False)
        rgh, rgh_node = image("Roughness", False)

    def run(kind, node, img, **kw):
        for n in lt.nodes:
            n.select = False
        node.select = True
        lt.nodes.active = node
        for o in scene.objects:
            o.select_set(False)
        high.select_set(True)
        low.select_set(True)
        bpy.context.view_layer.objects.active = low
        bpy.ops.object.bake(type=kind, use_selected_to_active=True, cage_extrusion=extrusion, max_ray_distance=extrusion * 2.5,
                            normal_space="TANGENT", margin=scene.render.bake.margin, **kw)
        img.save()
        log(f"{name}: baked {kind.lower()} -> {os.path.basename(img.filepath_raw)}")

    run("DIFFUSE", col_node, col, pass_filter={"COLOR"})
    lt.links.new(col_node.outputs["Color"], bsdf.inputs["Base Color"])
    if colour_only:
        bsdf.inputs["Roughness"].default_value = 0.75
    else:
        run("NORMAL", nrm_node, nrm)
        run("ROUGHNESS", rgh_node, rgh)
        nmap = lt.nodes.new("ShaderNodeNormalMap")
        sep = lt.nodes.new("ShaderNodeSeparateColor")
        lt.links.new(nrm_node.outputs["Color"], nmap.inputs["Color"])
        lt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
        lt.links.new(rgh_node.outputs["Color"], sep.inputs["Color"])
        lt.links.new(sep.outputs["Red"], bsdf.inputs["Roughness"])
    bsdf.inputs["Metallic"].default_value = 0.0
    scene.render.engine = engine
    return lm


def image_material(name, pixels, out, roughness=0.5):
    """A material from a colour image made in numpy (h, w, 3 floats 0..1, sRGB)."""
    h, w = pixels.shape[:2]
    img = bpy.data.images.new(name + "_Color", w, h, alpha=False)
    rgba = np.concatenate((srgb_to_linear(pixels), np.ones((h, w, 1))), axis=2).astype(np.float32)
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = os.path.join(out, name + "_Color.png")
    img.file_format = "PNG"
    img.save()
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    node = m.node_tree.nodes.new("ShaderNodeTexImage")
    node.image = img
    bsdf = m.node_tree.nodes["Principled BSDF"]
    m.node_tree.links.new(node.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = roughness
    return m


# ---------------------------------------------------------------- previews
def vertex_material(name="SculptPreview"):
    """For previews of the dense sculpt itself: its painted colour and roughness."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    col = nt.nodes.new("ShaderNodeAttribute")
    col.attribute_name = "Col"
    rough = nt.nodes.new("ShaderNodeAttribute")
    rough.attribute_name = "Rough"
    nt.links.new(col.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(rough.outputs["Fac"], bsdf.inputs["Roughness"])
    return m


def studio(ground=(150, 128, 98), sky=(0.62, 0.70, 0.82), sun=3.2, samples=40, size=(1280, 720)):
    """A Cycles scene to judge a model in: a low sun, a soft sky, a ground to stand on."""
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.render.resolution_x, scene.render.resolution_y = size
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "Standard"
    world = scene.world or bpy.data.worlds.new("Sky")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (*sky, 1)
    bg.inputs[1].default_value = 1.0
    light = bpy.data.lights.new("Sun", "SUN")
    light.energy = sun
    light.angle = math.radians(3)
    lamp = bpy.data.objects.new("Sun", light)
    scene.collection.objects.link(lamp)
    lamp.rotation_euler = (math.radians(52), math.radians(8), math.radians(-38))
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=120)
    me = bpy.data.meshes.new("Ground")
    bm.to_mesh(me)
    bm.free()
    g = bpy.data.objects.new("Ground", me)
    gm = bpy.data.materials.new("Ground")
    gm.use_nodes = True
    gm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*srgb_to_linear(np.array(ground) / 255.0), 1)
    gm.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.95
    me.materials.append(gm)
    scene.collection.objects.link(g)
    return g


def shot(path, loc, look, lens=45):
    scene = bpy.context.scene
    scene.camera = lk.camera("Cam", tuple(loc), tuple(look), lens)
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    log(f"rendered {os.path.basename(path)}")
