"""
Cliff kit: one formal style for every cliff on the map (user 2026-12-05: "it would make canyons,
cliffs, coastlines, etc. easier to build if we have a formalized style for cliffs and mountains").

The style is the approved RedMesa's: broad flat-faced columns of mixed widths standing along a
cliff line, caps seated on the columns, a solid mass behind them, a sandy apron of fallen rock in
front with fallen blocks dropped onto the real slope, talus at the foot. Every piece sits on or in
something by construction (tools/terrain/check_floating.py checks the exports).

cliff_run builds that along any line. Everything else is made from it:
  mesa_blocks       a closed line round a core (the mesas)
  wall / corner / end modules: short runs that chain along any path, so a canyon, a cliff edge
                    or a coastline is a row of modules sharing one set of textures
  peak_blocks       stacked closed runs (tiers) with a crown of spires (the mountains)

Plan coordinates are Roblox studs (x, z); heights are y up. Used by mountains.py.
"""
import math
import random

import bmesh
import bpy
import numpy as np
from mathutils import kdtree
from mathutils.bvhtree import BVHTree
from rocklib import SINK, TB, Block, lk, prism_planes
from rocklib import ellipsoid_planes as E

APRON_SHARE = 0.42  # share of a cliff's height buried in its slope of fallen rock
APRON_SLOPE_DEG = 34  # about the angle loose rock rests at
MIN_APRON_RUN = 8.0  # studs; less reach than this and no fallen blocks or talus
LEDGE_DIRECTIONS = 12  # directions a ledge is measured in round a cliff's foot
SAND_CELL = 6.0  # studs between the sand's height samples at a 100-stud cliff (times grain); smooth shading does the rest
SAND_BEHIND = 10.0  # studs the sand runs in under the cliff line (times grain), so it meets the columns with no gap
SAND_TOE = 3.0  # studs under its ground the sand runs out to, so the level cut leaves a clean edge
SAND_CURVE = 1.35  # the profile (1 - t) ** SAND_CURVE: steepest at the cliff, easing out at the toe, as scree lies
SAND_REACH = 1.1  # a slope's reach over the run of its height at the resting angle (the curve lengthens it)
SAND_FAN = 0.28  # a talus cone under a chute: extra height, as a share of the slope's
SAND_FAN_WIDTH = (12.0, 22.0)  # studs a cone spreads along the line, at a 100-stud cliff
SAND_FAN_EVERY = (28.0, 48.0)  # studs between chutes along the line, at a 100-stud cliff
SAND_LUMP = 0.5  # studs of soft unevenness (times grain), so it never reads as a machined surface
SAND_KEEP = 0.45  # share of the sand's triangles kept after decimating
SAND_SAMPLE = 2.0  # studs between the cliff line's samples when measuring from it
SAND_CUT_BELOW = 0.5  # studs under its ground the sand is cut (union() cuts again at its ground: not on one plane)
CAP_LIP = 3.0  # studs a cap stands proud of its column's top: a lip, never a shelf
COLUMN_SINK = 3.0  # studs a column's top sits under the cliff height (its centre is set this much low)
FALLEN_SHOWING = 0.2  # a fallen block's centre sits this x its size above the slope: about 60% of it shows
CORE_TOP = 0.92  # the mass behind the columns stops here (share of the height); top slabs are buried in it
LINE_SAMPLES = 720  # points a closed outline is sampled at


class Line:
    """A cliff line in plan, measured by arc length. front=+1 faces the left of the direction of
    travel as seen from above with z down the page: a counter-clockwise loop faces out, and a
    line running +x faces -z (RedCliff's front)."""

    def __init__(self, pts, closed, front=1):
        self.pts, self.closed, self.front = list(pts), closed, front
        seq = self.pts + ([self.pts[0]] if closed else [])
        self.seg = list(zip(seq, seq[1:]))
        self.cum = [0.0]
        for (x0, z0), (x1, z1) in self.seg:
            self.cum.append(self.cum[-1] + math.hypot(x1 - x0, z1 - z0))
        self.length = self.cum[-1]

    def at(self, s):
        """Point, outward normal and yaw (degrees, a block's +Z out of the cliff) at arc length s."""
        s = s % self.length if self.closed else min(max(s, 0.0), self.length)
        lo, hi = 0, len(self.seg) - 1
        while lo < hi:  # the segment holding s
            mid = (lo + hi + 1) // 2
            if self.cum[mid] <= s:
                lo = mid
            else:
                hi = mid - 1
        (x0, z0), (x1, z1) = self.seg[lo]
        span = max(1e-9, self.cum[lo + 1] - self.cum[lo])
        t = (s - self.cum[lo]) / span
        tx, tz = (x1 - x0) / span, (z1 - z0) / span
        nx, nz = self.front * tz, -self.front * tx
        return x0 + (x1 - x0) * t, z0 + (z1 - z0) * t, nx, nz, 90 - math.degrees(math.atan2(nz, nx))

    def walk(self, step_of, start=0.0):
        """Arc lengths along the line; step_of(k) gives each gap in studs."""
        s, k = start, 0
        while s < self.length or (not self.closed and s <= self.length):
            yield k, s
            s += step_of(k)
            k += 1


def cliff_run(line, height, seed, back=0.0, y0=0.0, apron=True, profile=None, min_depth=None, lean=0.04,
              apron_share=APRON_SHARE, room=None, grain=1.0):
    """Blocks for a cliff along `line`, standing on y0, `height` tall.
    back: depth of the mass behind the columns for an open run (a closed run brings its own core).
    profile(f): height factor at share f of the way along (default: a gentle swell and dip).
    min_depth(x, z, nx, nz): least column depth there, so a column's back meets a core.
    lean: how much columns narrow upward (mountains lean more than mesas).
    room(x, z, nx, nz): studs of ground in front of the cliff there, for an apron on a ledge.
    grain: size of the pieces (columns, slabs, rocks) as a share of a 100-stud cliff's, so a low cliff
    is not a tall one squashed (its columns would turn into stubby blocks)."""
    rnd = random.Random(seed)
    out = []
    swell = profile or (lambda f: 1 + 0.08 * math.sin(2 * math.pi * f * (1 if line.closed else 0.7) + seed))
    widths = []
    for k, s in line.walk(lambda k: widths[k] * 0.8):  # broad flat faces of mixed widths, Genshin-cliff style
        w = (rnd.uniform(16, 26) if rnd.random() < 0.7 else rnd.uniform(30, 46)) * grain
        widths.append(w)
        x, z, nx, nz, yaw = line.at(s)
        tall = k % 5 != 0
        h = height * swell(s / line.length) * (rnd.uniform(0.94, 1.06) if tall else rnd.uniform(0.7, 0.84))
        d = rnd.uniform(18, 30) * grain
        if min_depth:
            d = max(d, min_depth(x, z, nx, nz))
        cx, cz = x - nx * d, z - nz * d
        out.append(Block(prism_planes(w / 2, d, rnd.randint(4, 5), seed + k, flare=-lean, top=h / 2, bottom=-h / 2 - 6,
                                      top_tilt=(rnd.uniform(-0.08, 0.08), rnd.uniform(-0.05, 0.05))),
                         (cx, y0 + h / 2 - COLUMN_SINK, cz), (rnd.uniform(-1.5, 1.5), yaw + rnd.uniform(-6, 6), rnd.uniform(-1.5, 1.5))))
        if tall and rnd.random() < 0.5:  # a caprock cap on the column itself, so it can never hang over air
            inset = lean * h / 2  # a leaning column's top is this much smaller each side than its middle
            out.append(Block(E((max(4.0 * grain, w / 2 - inset) + CAP_LIP * grain, 2.6 * grain, max(4.0 * grain, d - inset) + CAP_LIP * grain), 12, seed + 2000 + k,
                               (0.94, 1.0), flat_top=0.85, flat_bottom=0.85, chips=2),
                             (cx, y0 + h - COLUMN_SINK + grain, cz), (0, yaw, 0)))  # straddles the column top
    if back > 0:  # the mass behind an open run, its top a little under the columns', slabs set into it
        core_h = height * CORE_TOP
        for k, s in line.walk(lambda k: 40.0 * grain):
            x, z, nx, nz, yaw = line.at(s)
            h = core_h * min(1.0, swell(s / line.length))
            out.append(Block(prism_planes(30 * grain, back / 2, 6, seed + 500 + k, flare=0.0, top=h / 2 + 3, bottom=-h / 2 - 6),
                             (x - nx * (back / 2 + 10), y0 + h / 2 - 3, z - nz * (back / 2 + 10)), (0, yaw, 0)))
            out.append(Block(E((rnd.uniform(18, 26) * grain, 3.5 * grain, back * 0.28), 16, seed + 3000 + k, (0.94, 1.0),
                               flat_top=0.85, flat_bottom=0.85, chips=3),
                             (x - nx * (back * 0.55 + 10), y0 + h + 0.5, z - nz * (back * 0.55 + 10)), (0, yaw + rnd.uniform(-10, 10), 0)))
    if apron:
        out += apron_blocks(line, height, seed, y0, apron_share, room, grain)
    return out


class SandApron:
    """The slope of sand and scree in front of a cliff line, as ONE smooth heightfield (user
    2026-12-06: the ten-sided slope pieces "are rigid and don't look like sand piles"; things should
    look "pretty realistic"). Real scree is steepest against the cliff and eases out at its toe, so
    its height falls (1 - t) ** SAND_CURVE over its reach; it heaps into cones under the chutes; it
    is soft, with a little unevenness, and shaded smooth. Behind the line it holds its top height
    for SAND_BEHIND (in under the columns), then drops away; past an open line's ends it rounds
    off; past its reach it runs under the ground, where union()'s level cut trims it.

    Stands in for a Block in union(), tag() and fallen_on(): bm (Blender axes), ylo, yhi,
    depth(P); smooth tells tag() to shade it smooth in one tone."""
    smooth = True

    def __init__(self, line, top_of, reach_of, cap_of, seed, y0=0.0, grain=1.0):
        """top_of(s), reach_of(s): the slope's height and reach at arc length s, at the resting
        angle; cap_of(s): the most reach there is room for (a ledge's edge), or math.inf."""
        rnd = random.Random(seed)
        cell = max(3.0, SAND_CELL * grain)
        behind = max(5.0, SAND_BEHIND * grain)
        pts, normals, arcs = [], [], []
        arc = 0.0
        while arc <= line.length:
            x, z, nx, nz, _ = line.at(arc)
            pts.append((x, z))
            normals.append((nx, nz))
            arcs.append(arc)
            arc += SAND_SAMPLE
        P, N, A = np.array(pts), np.array(normals), np.array(arcs)
        T = np.stack((N[:, 1], -N[:, 0]), axis=1)  # along the line, either way: only its sign at the ends matters
        if len(P) > 1:
            T[0] = P[1] - P[0]
            T[-1] = P[-1] - P[-2]
            T[1:-1] = P[2:] - P[:-2]
            T /= np.linalg.norm(T, axis=1, keepdims=True)
        base_reach = np.array([reach_of(a) for a in A])
        base_top = np.array([top_of(a) for a in A])
        heap = np.ones(len(A))  # talus cones under the chutes
        chute = rnd.uniform(0.0, SAND_FAN_EVERY[1]) * grain
        while chute < line.length:
            width = rnd.uniform(*SAND_FAN_WIDTH) * grain
            gap = np.abs(A - chute)
            if line.closed:
                gap = np.minimum(gap, line.length - gap)
            heap += SAND_FAN * rnd.uniform(0.6, 1.0) * np.exp(-(gap / width) ** 2)
            chute += rnd.uniform(*SAND_FAN_EVERY) * grain
        caps = np.array([cap_of(a) for a in A])
        self.reach = np.minimum(base_reach * heap, caps)
        self.top = base_top * self.reach / np.maximum(base_reach, 1e-6)  # the same angle, cone or ledge
        self.arcs, self.line = A, line

        # the plan grid over everything the sand can reach
        margin = SAND_TOE + 2 * cell
        far = float(self.reach.max()) + margin
        x0, x1 = P[:, 0].min() - far, P[:, 0].max() + far
        z0, z1 = P[:, 1].min() - far, P[:, 1].max() + far
        nx, nz = int(math.ceil((x1 - x0) / cell)) + 1, int(math.ceil((z1 - z0) / cell)) + 1
        gx, gz = x0 + cell * np.arange(nx), z0 + cell * np.arange(nz)
        X, Z = np.meshgrid(gx, gz)  # [row along z, column along x]
        tree = kdtree.KDTree(len(P))
        for i, (px, pz) in enumerate(P):
            tree.insert((px, pz, 0.0), i)
        tree.balance()
        near = np.array([tree.find((x, z, 0.0))[1] for x, z in zip(X.ravel(), Z.ravel())]).reshape(X.shape)
        D = np.stack((X - P[near, 0], Z - P[near, 1]), axis=-1)
        r = (D * N[near]).sum(axis=-1)  # out in front of the line, negative behind it
        along = (D * T[near]).sum(axis=-1)
        beyond = np.zeros_like(r)
        if not line.closed:
            beyond = np.where(near == 0, np.maximum(0.0, -along), beyond)
            beyond = np.where(near == len(P) - 1, np.maximum(0.0, along), beyond)
        R = np.maximum(self.reach[near], 1e-3)
        t = np.sqrt(np.maximum(r, 0.0) ** 2 + beyond ** 2) / R
        y = np.where(t < 1, self.top[near] * np.clip(1 - t, 0, 1) ** SAND_CURVE, -np.minimum(SAND_TOE, (t - 1) * R))
        y = np.where(r < -behind, -SAND_TOE, y)  # far in behind the line: under the columns, out of the way
        rise = np.clip(y / np.maximum(self.top[near], 1e-3), 0, 1)  # unevenness where there is sand, none at the toe
        lump = sum(rnd.uniform(0.5, 1.0) * np.sin(X * fx + Z * fz + rnd.uniform(0, math.tau))
                   for fx, fz in ((rnd.uniform(-1, 1) / w, rnd.uniform(-1, 1) / w) for w in (6.0, 9.0, 14.0)))
        y = y + SAND_LUMP * grain * lump / 2.2 * rise
        self.grid = (x0, z0, cell, y + y0)
        self.ylo, self.yhi = y0 - SAND_TOE, float(y.max()) + y0

        # a closed solid: the heightfield on top, walls round it, a floor under the level cut
        floor = y0 - SAND_TOE - 2.0
        bm = bmesh.new()
        top = [[bm.verts.new(TB((gx[i], y[j, i] + y0, gz[j]))) for i in range(nx)] for j in range(nz)]
        for j in range(nz - 1):
            for i in range(nx - 1):
                bm.faces.new((top[j][i], top[j][i + 1], top[j + 1][i + 1], top[j + 1][i]))
        ring = ([top[0][i] for i in range(nx)] + [top[j][nx - 1] for j in range(1, nz)]
                + [top[nz - 1][i] for i in range(nx - 2, -1, -1)] + [top[j][0] for j in range(nz - 2, 0, -1)])
        low = [bm.verts.new((v.co.x, v.co.y, TB((0, floor, 0)).z)) for v in ring]
        for k in range(len(ring)):
            a, b = ring[k], ring[(k + 1) % len(ring)]
            bm.faces.new((a, b, low[(k + 1) % len(ring)], low[k]))
        bm.faces.new(low)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        self.bm = level_cut(thin_out(bm, SAND_KEEP), y0)

    def reach_at(self, s):
        """The sand's reach at arc length s (with its cones)."""
        return float(np.interp(s % self.line.length if self.line.closed else s, self.arcs, self.reach))

    def depth(self, P):
        """P (n x 3, Roblox axes): height above the sand there; far outside its grid, large."""
        x0, z0, cell, Y = self.grid
        fi, fj = (P[:, 0] - x0) / cell, (P[:, 2] - z0) / cell
        inside = (fi >= 0) & (fj >= 0) & (fi <= Y.shape[1] - 1) & (fj <= Y.shape[0] - 1)
        i0 = np.clip(fi.astype(int), 0, Y.shape[1] - 2)
        j0 = np.clip(fj.astype(int), 0, Y.shape[0] - 2)
        tx, tz = np.clip(fi - i0, 0, 1), np.clip(fj - j0, 0, 1)
        h = (Y[j0, i0] * (1 - tx) * (1 - tz) + Y[j0, i0 + 1] * tx * (1 - tz)
             + Y[j0 + 1, i0] * (1 - tx) * tz + Y[j0 + 1, i0 + 1] * tx * tz)
        return np.where(inside, P[:, 1] - h, 1e3)


def thin_out(bm, keep):
    """The flat stretches merged and the rest decimated to `keep` of its triangles: sand is smooth,
    so few triangles and smooth shading read better than many."""
    me = bpy.data.meshes.new("sand_thin")
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new("sand_thin", me)
    bpy.context.scene.collection.objects.link(obj)
    flat = obj.modifiers.new("flat", "DECIMATE")
    flat.decimate_type, flat.angle_limit = "DISSOLVE", math.radians(0.5)
    fewer = obj.modifiers.new("fewer", "DECIMATE")
    fewer.decimate_type, fewer.ratio = "COLLAPSE", keep
    dg = bpy.context.evaluated_depsgraph_get()
    out = bmesh.new()
    out.from_mesh(obj.evaluated_get(dg).to_mesh())
    bpy.data.objects.remove(obj)
    bpy.data.meshes.remove(me)
    bmesh.ops.triangulate(out, faces=out.faces)
    bmesh.ops.recalc_face_normals(out, faces=out.faces)
    return out


def level_cut(bm, y0):
    """Everything under the sand's own ground (y0 - SINK) cut away and the cut closed. On the
    ground union() does the same; on a ledge nothing else would, and the slab under the toe
    reached past the ledge into the air (check_floating, 2026-12-06: RedPeak)."""
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    # a little under union()'s own cut, never on it: two cuts on one plane left open edges (2026-12-06)
    res = bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-6, plane_co=TB((0, y0 - SINK - SAND_CUT_BELOW, 0)),
                                 plane_no=TB((0, -1, 0)), clear_outer=True)
    edges = [e for e in res["geom_cut"] if isinstance(e, bmesh.types.BMEdge) and e.is_valid and e.is_boundary]
    if edges:
        try:
            bmesh.ops.edgeloop_fill(bm, edges=edges)
        except RuntimeError:
            bmesh.ops.holes_fill(bm, edges=edges, sides=0)
    left = [e for e in bm.edges if e.is_boundary]  # a cut in several loops can leave one open (GranitePeak, 2026-12-06)
    if left:
        bmesh.ops.holes_fill(bm, edges=left, sides=0)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def fallen_on(pieces, fallen, y0, height):
    """Big fallen blocks dropped onto the real slope (ray-cast onto the pieces before the union: a
    guessed slope either buried them or floated them); a block off every piece is left out."""
    trees = [BVHTree.FromBMesh(piece.bm) for piece in pieces]
    out = []
    for x, z, sz, block_seed, rot in fallen:
        hits = [tree.ray_cast(TB((x, y0 + height * 2, z)), TB((0, -1, 0))) for tree in trees]
        tops = [lk.to_roblox(hit[0])[1] for hit in hits if hit[0] is not None]
        if tops:
            out.append(Block(E((sz * 1.2, sz * 0.8, sz), 12, block_seed, (0.86, 1.0), jitter=0.3, chips=2),
                             (x, max(tops) + sz * FALLEN_SHOWING, z), rot))
    return out


def apron_blocks(line, height, seed, y0=0.0, share=APRON_SHARE, room=None, grain=1.0):
    """The slope of sand and scree in front of a cliff: one SandApron, big fallen blocks on it,
    talus at its toe. room(x, z, dx, dz): studs of ledge from (x, z) along (dx, dz), for a cliff
    standing on a ledge (the peaks' tiers): the sand, its blocks and its talus all stay on it."""
    rnd = random.Random(seed + 9000)
    slope = math.tan(math.radians(APRON_SLOPE_DEG))
    top = height * share

    def top_of(s):
        return top * (1 + 0.08 * math.sin(2 * math.pi * s / (90 * grain) + seed) + 0.05 * math.sin(2 * math.pi * s / (37 * grain) + 2 * seed))

    def reach_of(s):
        return SAND_REACH * top_of(s) / slope

    rings = [(math.cos(a), math.sin(a)) for a in (2 * math.pi * i / LEDGE_DIRECTIONS for i in range(LEDGE_DIRECTIONS))]

    def room_round(s):  # studs of ledge round the cliff foot at s, the least of every direction
        if room is None:
            return math.inf
        x, z, _, _, _ = line.at(s)
        return min(room(x, z, dx, dz) for dx, dz in rings)

    def cap_of(s):  # the sand's toe (its reach plus the drop under the ledge) stays on the ledge
        fits = room_round(s)
        return math.inf if fits == math.inf else max(0.0, fits - SAND_TOE - 2.0)

    sand = SandApron(line, top_of, reach_of, cap_of, seed + 600, y0, grain)
    fallen, talus = [], []
    for k, s in line.walk(lambda k: rnd.uniform(40, 60) * grain):
        x, z, nx, nz, _ = line.at(s)
        reach, fits = sand.reach_at(s), room_round(s)
        if reach < MIN_APRON_RUN * grain:
            continue
        for j in range(rnd.randint(2, 3)):
            r, sz = rnd.uniform(0.25, 0.7) * reach, rnd.uniform(7, 14) * grain * min(1.0, reach / reach_of(s) + 0.3)
            if r + sz * 1.25 <= min(reach, fits):  # the block's far side stays on the sand
                fallen.append((x + nx * r, z + nz * r, sz, seed + 700 + k * 4 + j,
                               (rnd.uniform(-15, 15), rnd.uniform(0, 360), rnd.uniform(-15, 15))))
    for k, s in line.walk(lambda k: rnd.uniform(9, 16) * grain):  # talus round the toe, half buried
        x, z, nx, nz, _ = line.at(s)
        reach, fits = sand.reach_at(s), room_round(s)
        if reach < MIN_APRON_RUN * grain:
            continue
        sz = rnd.uniform(3, 9) * grain * min(1.0, reach / reach_of(s) + 0.3)
        r = reach * rnd.uniform(0.92, 1.2)
        if r + sz * 1.25 <= fits:
            talus.append(Block(E((sz * 1.2, sz * 0.8, sz), 11, seed + 4000 + k, (0.86, 1.0), jitter=0.35, chips=2),
                               (x + nx * r, y0 + sz * 0.25, z + nz * r),
                               (rnd.uniform(-15, 15), rnd.uniform(0, 360), rnd.uniform(-15, 15))))
    return [sand] + fallen_on([sand], fallen, y0, height) + talus


# ---------------------------------------------------------------- closed shapes
def outline(hx, hz, seed, lobes=1.0):
    """A boxy, lobed outline (territory.luau's mesa shape with bays), counter-clockwise."""
    pts = []
    for i in range(LINE_SAMPLES):
        a = 2 * math.pi * i / LINE_SAMPLES
        c, s = math.cos(a), math.sin(a)
        r = (abs(c) ** 3 + abs(s) ** 3) ** (-1 / 3) * (1 + lobes * (0.16 * math.sin(2 * a + seed) + 0.11 * math.sin(5 * a + 3 * seed)
                                                                 + 0.05 * math.sin(9 * a + 2 * seed)))
        pts.append((r * hx * c, r * hz * s))
    return pts


def core_reach(core_x, core_z):
    """min_depth for a closed run round an elliptic core: each column's back meets the core."""
    def depth(x, z, nx, nz):
        out_dir = math.atan2(z, x)
        to_core = math.hypot(x, z) - 1 / math.sqrt((math.cos(out_dir) / core_x) ** 2 + (math.sin(out_dir) / core_z) ** 2)
        return (to_core + 6) / 2
    return depth


def mesa_blocks(hx, hz, height, seed):
    """A red rock mesa: a closed cliff run round a solid core, caprock slabs across the top set into
    it, a remnant butte, the apron. hx, hz: half footprint of the cliff line."""
    rnd = random.Random(seed + 77)
    core_x, core_z = hx * 0.92, hz * 0.92
    core_top = height * CORE_TOP
    line = Line(outline(hx, hz, seed), closed=True)
    out = cliff_run(line, height, seed, min_depth=core_reach(core_x, core_z),
                    profile=lambda f: 1 + 0.1 * math.sin(2 * math.pi * f + seed))
    out.append(Block(prism_planes(core_x, core_z, 16, seed + 500, flare=0.0, top=core_top / 2 + 3, bottom=-core_top / 2 - 6),
                     (0, core_top / 2 - 3, 0)))
    bx, bz, _, _, _ = line.at(rnd.uniform(0, line.length))
    bh = height * 0.2
    out.append(Block(prism_planes(hx * 0.3, hz * 0.26, 7, seed + 800, flare=-0.06, top=bh / 2 + 6, bottom=-bh / 2 - 6),
                     (bx * 0.4, core_top + bh / 2 - 6, bz * 0.4), (0, rnd.uniform(0, 360), 0)))
    for gx in range(int(-core_x), int(core_x) + 1, 75):  # caprock slabs across the top, only over the core
        for gz in range(int(-core_z), int(core_z) + 1, 60):
            if (gx / core_x) ** 2 + (gz / core_z) ** 2 > 0.75:
                continue
            out.append(Block(E((rnd.uniform(36, 48), 4, rnd.uniform(28, 36)), 16, seed + 3000 + gx * 7 + gz, (0.94, 1.0),
                               flat_top=0.85, flat_bottom=0.85, chips=3),
                             (gx + rnd.uniform(-12, 12), core_top + 0.5, gz + rnd.uniform(-10, 10)), (0, rnd.uniform(0, 360), 0)))
    return out


def ledge_room(cx, cz, a, b, margin=4.0):
    """room() for a ledge on an elliptic core (centre cx, cz, radii a, b): how far a ray from the
    cliff foot runs outward before it leaves the core, less a margin."""
    def room(x, z, nx, nz):
        px, pz = x - cx, z - cz
        qa = (nx / a) ** 2 + (nz / b) ** 2
        qb = 2 * (px * nx / a ** 2 + pz * nz / b ** 2)
        qc = (px / a) ** 2 + (pz / b) ** 2 - 1
        if qc >= 0:
            return 0.0  # the foot is already past the core's edge
        t = (-qb + math.sqrt(qb * qb - 4 * qa * qc)) / (2 * qa)
        return max(0.0, t - margin)
    return room


UPPER_APRON_SHARE = 0.22  # a peak's upper tiers get a short scree slope, so it never reaches past the cliff below
PEAK_LEAN = 0.12


def peak_blocks(hx, hz, height, seed):
    """A mountain: three stacked closed cliff runs, each off-centre from the one below and standing
    in its core, leaning in, with a short scree slope down to the ledge underneath (a v1 of concentric
    drums read as a castle); a crown of leaning spires seated in the top core; the apron round the foot."""
    rnd = random.Random(seed + 55)
    out = []
    y, cx, cz = 0.0, 0.0, 0.0
    below = None  # the core of the tier below: centre x, z and radii; a tier's slope stays on it
    for tier, (scale, share) in enumerate(((1.0, 0.38), (0.62, 0.34), (0.34, 0.28))):
        th = height * share
        tx, tz = hx * scale, hz * scale
        if tier:  # step the tier off-centre, staying well inside the core below
            cx += rnd.uniform(-0.1, 0.1) * hx
            cz += rnd.uniform(-0.1, 0.1) * hz
        core_x, core_z = tx * 0.9, tz * 0.9
        pts = [(x + cx, z + cz) for x, z in outline(tx, tz, seed + tier * 13, lobes=1.2)]
        line = Line(pts, closed=True)
        reach = core_reach(core_x, core_z)
        out += cliff_run(line, th * 1.08, seed + tier * 100, y0=y, lean=PEAK_LEAN,
                         apron_share=APRON_SHARE if tier == 0 else UPPER_APRON_SHARE,
                         room=None if below is None else ledge_room(*below),
                         min_depth=lambda x, z, nx, nz, r=reach, ox=cx, oz=cz: r(x - ox, z - oz, nx, nz),
                         profile=lambda f, t=tier: 1 + 0.12 * math.sin(2 * math.pi * f * 2 + seed + t))
        core_h = th * CORE_TOP
        out.append(Block(prism_planes(core_x, core_z, 14, seed + 500 + tier, flare=0.0, top=core_h / 2 + 3, bottom=-core_h / 2 - 8),
                         (cx, y + core_h / 2 - 3, cz)))
        below = (cx, cz, core_x, core_z)
        y += core_h  # the next tier stands in this tier's core
    for k in range(rnd.randint(3, 4)):  # the crown: leaning spires, their feet in the top core
        a = 2 * math.pi * k / 4 + rnd.uniform(-0.4, 0.4)
        r = rnd.uniform(0.05, 0.2) * hx * 0.34
        h = height * rnd.uniform(0.16, 0.26)
        out.append(Block(prism_planes(rnd.uniform(8, 13), rnd.uniform(7, 11), 5, seed + 900 + k, flare=-0.3, top=h / 2,
                                      bottom=-h / 2 - 10, top_tilt=(rnd.uniform(-0.4, 0.4), rnd.uniform(-0.4, 0.4))),
                         (cx + r * math.cos(a), y + h / 2 - 4, cz + r * math.sin(a)), (rnd.uniform(-6, 6), rnd.uniform(0, 360), rnd.uniform(-6, 6))))
    return out


# ---------------------------------------------------------------- modules
MODULE_HEIGHT = 100.0  # studs: the tall pieces; placement can still scale a piece a little
CLIFF_HEIGHTS = {"": 100.0, "Mid": 65.0, "Low": 35.0}  # piece name suffix -> cliff height (user: "different height cliffs")
WALL_LENGTH = 96.0  # a wall module's cliff line; neighbours overlap a little so seams hide
CORNER_RADIUS = 48.0
BACK_SHARE = 0.56  # depth of the mass behind a module's columns, as a share of its height


def grain_of(height):
    """Piece size for a cliff of this height: a low cliff's columns and rocks are smaller, not squat."""
    return max(0.5, height / MODULE_HEIGHT)


def wall_blocks(seed, height=MODULE_HEIGHT):
    """A straight run of cliff facing -Z, its line from x = -48 to 48 on z = 0."""
    line = Line([(-WALL_LENGTH / 2, 0), (WALL_LENGTH / 2, 0)], closed=False)
    return cliff_run(line, height, seed, back=height * BACK_SHARE, profile=lambda f: 1.0, grain=grain_of(height))


def corner_blocks(seed, outside, height=MODULE_HEIGHT):
    """A 90-degree turn. outside: the cliff wraps round a promontory (faces away from the turn's
    centre); otherwise it lines a bay (faces into it). The arc runs from (0, -R) to (R, 0)."""
    pts = [(CORNER_RADIUS * math.cos(a), CORNER_RADIUS * math.sin(a))
           for a in (math.radians(-90 + 90 * i / 24) for i in range(25))]
    line = Line(pts, closed=False, front=1 if outside else -1)
    return cliff_run(line, height, seed, back=height * BACK_SHARE, profile=lambda f: 1.0, grain=grain_of(height))


def end_blocks(seed, falls_toward_plus_x, height=MODULE_HEIGHT):
    """A cliff that dies away: a wall whose columns fall to a third of the height at one end. Two
    mirrored pieces (Roblox meshes cannot be mirrored), so a chain can taper at both ends."""
    line = Line([(-WALL_LENGTH / 2, 0), (WALL_LENGTH / 2, 0)], closed=False)

    def falling(f):
        f = f if falls_toward_plus_x else 1.0 - f
        return 1.0 - 0.65 * max(0.0, f - 0.2) / 0.8
    return cliff_run(line, height, seed, back=height * BACK_SHARE, profile=falling, grain=grain_of(height))


STONE_FACES = 40  # planes per beach stone: rounded, still low poly (the fallen blocks use 12)


def beach_stones(seed, count=7, spread=9.0):
    """A cluster of water-worn stones half sunk in sand, for a beach's waterline: one about knee
    high, the rest smaller; rounder and greyer than the cliff's fallen blocks, which they must not
    read as (the ground stays plain terrain sand)."""
    rnd = random.Random(seed)
    out = []
    for k in range(count):
        sz = rnd.uniform(0.8, 2.0) if k else rnd.uniform(2.6, 3.2)
        a, r = rnd.uniform(0, 2 * math.pi), rnd.uniform(0, spread) * (0.3 if k == 0 else 1.0)
        out.append(Block(E((sz * 1.3, sz * 0.65, sz), STONE_FACES, seed + k, (0.97, 1.0), jitter=0.05, chips=0),
                         (r * math.cos(a), sz * 0.2, r * math.sin(a)),  # about two thirds of each stone shows
                         (rnd.uniform(-8, 8), rnd.uniform(0, 360), rnd.uniform(-8, 8))))
    return out
