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

from mathutils.bvhtree import BVHTree
from rocklib import TB, Block, lk, prism_planes
from rocklib import ellipsoid_planes as E

APRON_SHARE = 0.42  # share of a cliff's height buried in its slope of fallen rock
APRON_SLOPE_DEG = 34  # about the angle loose rock rests at
MIN_APRON_RUN = 8.0  # studs; less room than this and a ledge gets no slope
APRON_SINK = 6.0  # studs a slope piece reaches under the ground or ledge it stands on
APRON_TOP = 0.8  # a slope piece's top reaches this share of its run out from the cliff line
APRON_RISE = (0.9, 1.05)  # a slope piece's height over its run, as a share of the resting slope's
LEDGE_DIRECTIONS = 12  # directions a ledge is measured in round a scree cone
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


def slope_piece(top_x, top_z, h, seed, slope, at, yaw=0.0):
    """One piece of a slope of fallen rock: a ten-sided prism whose sides lean out at the resting
    slope, its top h - 2 above the ground at `at` and its foot APRON_SINK under it."""
    x, y0, z = at
    return Block(prism_planes(top_x, top_z, 10, seed, flare=-1.0 / slope, top=h / 2, bottom=-h / 2 - (APRON_SINK - 2)),
                 (x, y0 + h / 2 - 2, z), (0, yaw, 0))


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
    """The slope of fallen rock in front of a cliff: wide overlapping pieces, big fallen blocks on
    the slope, talus at the foot. room(x, z, dx, dz): studs of ledge from (x, z) along (dx, dz),
    for a cliff standing on a ledge (ledge_apron_blocks); none on open ground."""
    if room is not None:
        return ledge_apron_blocks(line, height, seed, y0, share, room, grain)
    rnd = random.Random(seed + 9000)
    apron_h = height * share
    slope = math.tan(math.radians(APRON_SLOPE_DEG))
    run = apron_h / slope
    pieces, fallen = [], []
    for k, s in line.walk(lambda k: rnd.uniform(40, 60) * grain):
        x, z, nx, nz, yaw = line.at(s)
        w = rnd.uniform(110, 150) * grain
        if not line.closed:  # an open run's apron stops at its ends, so modules butt together cleanly
            w = min(w, 2 * min(s, line.length - s) + 40 * grain)
        h = apron_h * rnd.uniform(*APRON_RISE)
        pieces.append(slope_piece(w / 2, run * APRON_TOP, h, seed + 600 + k, slope, (x, y0, z), yaw + rnd.uniform(-6, 6)))
        for j in range(rnd.randint(2, 3)):
            r = rnd.uniform(0.25, 0.75) * run
            fallen.append((x + nx * r + rnd.uniform(-10, 10) * grain, z + nz * r + rnd.uniform(-10, 10) * grain, rnd.uniform(7, 14) * grain,
                           seed + 700 + k * 4 + j, (rnd.uniform(-15, 15), rnd.uniform(0, 360), rnd.uniform(-15, 15))))
    out = pieces + fallen_on(pieces, fallen, y0, height)
    for k, s in line.walk(lambda k: rnd.uniform(9, 16) * grain):  # talus round the foot, half buried in the ground
        x, z, nx, nz, _ = line.at(s)
        sz = rnd.uniform(3, 10) * grain
        r = run * rnd.uniform(0.9, 1.25)
        out.append(Block(E((sz * 1.2, sz * 0.8, sz), 11, seed + 4000 + k, (0.86, 1.0), jitter=0.35, chips=2),
                         (x + nx * r, y0 + sz * 0.25, z + nz * r),
                         (rnd.uniform(-15, 15), rnd.uniform(0, 360), rnd.uniform(-15, 15))))
    return out


def ledge_apron_blocks(line, height, seed, y0, share, room, grain):
    """The scree on a ledge: round cones along the cliff foot, each sized so its foot (its widest
    part, APRON_SINK under the ledge) stays on the ledge in every direction; fallen blocks and
    talus only where they fit too. The open-ground pieces flared past a ledge and, laid straight
    along a curving one, stuck out at their ends: flat undersides in the air (user, 2026-12-06)."""
    rnd = random.Random(seed + 9000)
    slope = math.tan(math.radians(APRON_SLOPE_DEG))
    run = height * share / slope
    rings = [(math.cos(a), math.sin(a)) for a in (2 * math.pi * i / LEDGE_DIRECTIONS for i in range(LEDGE_DIRECTIONS))]

    def ledge_round(x, z):
        return min(room(x, z, dx, dz) for dx, dz in rings)

    # a cone of run `reach` spreads APRON_TOP * reach at its top, reach * rise more down to the
    # ledge, and APRON_SINK / slope more to its foot
    spread = APRON_TOP + APRON_RISE[1]
    pieces, fallen, talus = [], [], []
    for k, s in line.walk(lambda k: max(MIN_APRON_RUN, run * 0.5) * grain):
        x, z, nx, nz, _ = line.at(s)
        fits = ledge_round(x, z)
        reach = min(run, (fits - APRON_SINK / slope) / spread)
        if reach < MIN_APRON_RUN * grain:
            continue
        h = slope * reach * rnd.uniform(*APRON_RISE)
        pieces.append(slope_piece(reach * APRON_TOP, reach * APRON_TOP, h, seed + 600 + k, slope, (x, y0, z)))
        for j in range(rnd.randint(1, 2)):
            r, sz = rnd.uniform(0.25, 0.7) * reach, rnd.uniform(5, 10) * grain * min(1.0, reach / run + 0.3)
            if r + sz * 1.25 <= fits:  # the block's far side stays on the ledge
                fallen.append((x + nx * r, z + nz * r, sz, seed + 700 + k * 4 + j,
                               (rnd.uniform(-15, 15), rnd.uniform(0, 360), rnd.uniform(-15, 15))))
        sz, r = rnd.uniform(3, 7) * grain * min(1.0, reach / run + 0.3), reach * rnd.uniform(1.0, 1.4)
        if r + sz * 1.25 <= fits:
            talus.append(Block(E((sz * 1.2, sz * 0.8, sz), 11, seed + 4000 + k, (0.86, 1.0), jitter=0.35, chips=2),
                               (x + nx * r, y0 + sz * 0.25, z + nz * r),
                               (rnd.uniform(-15, 15), rnd.uniform(0, 360), rnd.uniform(-15, 15))))
    return pieces + fallen_on(pieces, fallen, y0, height) + talus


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
