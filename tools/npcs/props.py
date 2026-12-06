"""NPC-only 3D pieces, in the player gear's style (tools/gear/gear.py: chunky
low poly, smooth facets, one flat colour per piece, matte): a bowler hat and a
smith's hammer for the gunsmith. Built in Roblox axes (x right, y up, -z
ahead, studs) like the gear, each in the frame of the part it rides:

  head   origin on top of the R6 head (its classic mesh tops out 0.6 above
         the head's centre); the bowler's brim sits at forehead height
  hang   origin where the hammer's head rests in its loop; the handle hangs
         down -y, the head runs along x
  body   the R6 body's own frame (feet on y = 0): the bar towel, on the torso

Each builder returns {piece name: object}; the caller places and colours them.
"""
import math

import bmesh
import bpy
from mathutils import Matrix, Vector

import loftkit as lk

SEGMENTS = 32
BOWLER_BRIM_Y = -0.36
BOWLER_SQUASH = (1.0, 1.08)  # the crown and brim run a little longer front to back
FLAT_BRIM_Y = -0.34
STRAW_BRIM_Y = -0.3
EYESHADE_Y = -0.33
# The classic head (content/avatar/heads/head.mesh): a cylinder of this radius,
# half as tall as wide each way from its centre, edges rounded on arcs of R/2.
CLASSIC_HEAD_R = 0.601212


def head_radius(yc):
    """The classic head's radius at height yc above its centre."""
    r = CLASSIC_HEAD_R
    d = abs(yc) - r / 2
    if d <= 0:
        return r
    return r / 2 + math.sqrt(max(0.0, (r / 2) ** 2 - d * d))


def lathe(bm, profile, segments=SEGMENTS, squash=(1.0, 1.0), lift=None, closed=False):
    """Spin (radius, y) points round the y axis. `squash` scales x and z (an
    oval); `lift(angle, radius)` adds height (a curled brim). A profile point
    on the axis (radius 0) closes that end with a fan. `closed` joins the last
    ring back to the first (a solid ring such as a brim)."""
    rings = []
    for r, y in profile:
        if r == 0:
            rings.append(bm.verts.new(lk.to_blender((0, y, 0))))
            continue
        ring = []
        for k in range(segments):
            a = 2 * math.pi * k / segments
            dy = lift(a, r) if lift else 0.0
            ring.append(bm.verts.new(lk.to_blender((r * math.cos(a) * squash[0], y + dy, r * math.sin(a) * squash[1]))))
        rings.append(ring)
    pairs = list(zip(rings, rings[1:])) + ([(rings[-1], rings[0])] if closed else [])
    for a, b in pairs:
        if isinstance(a, list) and isinstance(b, list):
            for k in range(segments):
                bm.faces.new((a[k], a[(k + 1) % segments], b[(k + 1) % segments], b[k]))
        else:
            ring, centre = (a, b) if isinstance(a, list) else (b, a)
            for k in range(segments):
                bm.faces.new((ring[k], ring[(k + 1) % segments], centre))


def box(bm, centre, size):
    m = bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=(size[0], size[2], size[1]), verts=m["verts"])
    bmesh.ops.translate(bm, vec=lk.to_blender(centre), verts=m["verts"])


def _across(axis):
    """Two unit vectors square to `axis` and to each other."""
    axis = Vector(axis).normalized()
    side = axis.cross(Vector((0, 1, 0)) if abs(axis.y) < 0.9 else Vector((1, 0, 0))).normalized()
    return side, axis.cross(side)


def cylinder(bm, a, b, r, segments=16):
    """A capped cylinder from point a to point b (Roblox axes)."""
    a, b = Vector(a), Vector(b)
    u, v = _across(b - a)
    rings = []
    for c in (a, b):
        rings.append([bm.verts.new(lk.to_blender(c + r * (math.cos(2 * math.pi * k / segments) * u +
                                                          math.sin(2 * math.pi * k / segments) * v)))
                      for k in range(segments)])
    ra, rb = rings
    for k in range(segments):
        bm.faces.new((ra[k], ra[(k + 1) % segments], rb[(k + 1) % segments], rb[k]))
    bm.faces.new(ra)
    bm.faces.new(list(reversed(rb)))


def tube(bm, path, half_x, half_d, segments=12):
    """A capped tube along a path (Roblox axes) whose cross-section is an oval:
    `half_x` across x, `half_d(t)` the other way (t = 0..1 along the path)."""
    rings = []
    for i, p in enumerate(path):
        p = Vector(p)
        ahead = Vector(path[min(i + 1, len(path) - 1)]) - Vector(path[max(i - 1, 0)])
        other = ahead.normalized().cross(Vector((1, 0, 0))).normalized()
        t = i / (len(path) - 1)
        rings.append([bm.verts.new(lk.to_blender(p + Vector((half_x * math.cos(2 * math.pi * k / segments), 0, 0)) +
                                                 other * half_d(t) * math.sin(2 * math.pi * k / segments)))
                      for k in range(segments)])
    for ra, rb in zip(rings, rings[1:]):
        for k in range(segments):
            bm.faces.new((ra[k], ra[(k + 1) % segments], rb[(k + 1) % segments], rb[k]))
    bm.faces.new(rings[0])
    bm.faces.new(list(reversed(rings[-1])))


# ---------------------------------------------------------------- bowler (head frame)
def _bowler_crown(bm):
    y = BOWLER_BRIM_Y
    lathe(bm, [(0.64, y), (0.655, y + 0.16), (0.645, y + 0.31), (0.6, y + 0.43), (0.52, y + 0.52),
               (0.4, y + 0.585), (0.24, y + 0.62), (0.0, y + 0.632)], squash=BOWLER_SQUASH)


def _brim_lift(a, r):
    t = min(1.0, max(0.0, (r - 0.66) / 0.22)) ** 1.6
    return 0.13 * math.cos(a) ** 2 * t - 0.025 * math.sin(a) ** 2 * t


def _bowler_brim(bm):
    y = BOWLER_BRIM_Y
    lathe(bm, [(0.62, y + 0.02), (0.74, y + 0.015), (0.83, y + 0.02), (0.872, y + 0.035), (0.888, y + 0.0),
               (0.872, y - 0.03), (0.8, y - 0.035), (0.66, y - 0.03), (0.62, y - 0.025)],
          squash=(1.0, 1.1), lift=_brim_lift, closed=True)


def _bowler_band(bm):
    y = BOWLER_BRIM_Y
    lathe(bm, [(0.648, y + 0.005), (0.664, y + 0.005), (0.664, y + 0.11), (0.652, y + 0.11)],
          squash=BOWLER_SQUASH, closed=True)
    box(bm, (-0.668, y + 0.06, 0.12), (0.03, 0.08, 0.1))  # the little bow on the left


def bowler():
    crown = bmesh.new()
    _bowler_crown(crown)
    _bowler_brim(crown)
    band = bmesh.new()
    _bowler_band(band)
    return {"Bowler": lk.finish("Bowler", crown), "BowlerBand": lk.finish("BowlerBand", band)}


# ---------------------------------------------------------------- hammer (hang frame)
HANDLE_LENGTH = 0.82


def hammer():
    handle = bmesh.new()
    lathe(handle, [(0.0, -HANDLE_LENGTH), (0.05, -HANDLE_LENGTH), (0.062, -HANDLE_LENGTH + 0.05),
                   (0.055, -0.6), (0.044, -0.3), (0.036, -0.08), (0.042, 0.04), (0.0, 0.04)],
          segments=12, squash=(0.72, 1.0))
    head = bmesh.new()
    box(head, (0.02, 0.0, 0.0), (0.24, 0.12, 0.11))         # the cheek round the eye
    cylinder(head, (0.13, 0, 0), (0.22, 0, 0), 0.068)        # the striking face
    cylinder(head, (-0.14, 0, 0), (-0.08, 0, 0), 0.045)      # the neck to the peen
    lk.ball(head, (-0.175, 0.0, 0.0), 0.06, segs=12)          # the ball peen
    return {"HammerHandle": lk.finish("HammerHandle", handle), "HammerHead": lk.finish("HammerHead", head, smooth=False)}


# ---------------------------------------------------------------- more hats (head frame)
def _ring_band(bm, y0, y1, r0, r1, squash):
    lathe(bm, [(r0, y0), (r1, y0), (r1, y1), (r0, y1)], squash=squash, closed=True)


def flat_hat():
    """A working man's hat: straight-sided flat crown, a stiff flat brim dipping a little front and back."""
    y = FLAT_BRIM_Y
    squash = (1.0, 1.1)
    crown = bmesh.new()
    lathe(crown, [(0.645, y), (0.64, y + 0.34), (0.625, y + 0.4), (0.58, y + 0.425), (0.0, y + 0.43)], squash=squash)

    def lift(a, r):
        t = min(1.0, max(0.0, (r - 0.64) / 0.35))
        return -0.04 * math.sin(a) ** 2 * t + 0.02 * math.cos(a) ** 2 * t
    lathe(crown, [(0.62, y + 0.02), (0.8, y + 0.02), (0.97, y + 0.015), (0.99, y), (0.97, y - 0.02),
                  (0.8, y - 0.025), (0.62, y - 0.025)], squash=(1.0, 1.06), lift=lift, closed=True)
    band = bmesh.new()
    _ring_band(band, y + 0.005, y + 0.1, 0.648, 0.66, squash)
    return {"FlatHat": lk.finish("FlatHat", crown), "FlatHatBand": lk.finish("FlatHatBand", band)}


def straw_hat():
    """A farmer's straw hat: a round crown and a wide brim that droops, a little uneven."""
    y = STRAW_BRIM_Y
    squash = (1.0, 1.06)
    crown = bmesh.new()
    lathe(crown, [(0.66, y), (0.67, y + 0.12), (0.65, y + 0.26), (0.58, y + 0.37), (0.44, y + 0.44),
                  (0.24, y + 0.47), (0.0, y + 0.48)], squash=squash)

    def lift(a, r):
        t = min(1.0, max(0.0, (r - 0.64) / 0.55))
        return 0.025 * math.sin(5 * a + 0.7) * t + 0.015 * math.sin(3 * a) * t

    lathe(crown, [(0.64, y + 0.02), (0.85, y + 0.0), (1.05, y - 0.05), (1.16, y - 0.1), (1.19, y - 0.12),
                  (1.16, y - 0.135), (1.04, y - 0.085), (0.85, y - 0.03), (0.64, y - 0.015)],
          squash=(1.0, 1.04), lift=lift, closed=True)
    band = bmesh.new()
    _ring_band(band, y + 0.005, y + 0.09, 0.665, 0.68, squash)
    return {"StrawHat": lk.finish("StrawHat", crown), "StrawHatBand": lk.finish("StrawHatBand", band)}


def eyeshade(n_a=16, n_r=5, inner=0.63, reach=0.33, drop=0.11, thick=0.022):
    """A clerk's eyeshade: a band round the head and a visor out over the eyes,
    widest in the middle and narrowing round the temples."""
    bm = bmesh.new()
    _ring_band(bm, EYESHADE_Y - 0.07, EYESHADE_Y + 0.01, 0.612, 0.632, (1.0, 1.0))
    a0, a1 = math.radians(-160), math.radians(-20)  # the front half (-z)
    top, bottom = [], []
    for i in range(n_a + 1):
        a = a0 + (a1 - a0) * i / n_a
        w = 0.15 + 0.85 * math.sin(math.pi * i / n_a) ** 0.6
        rt, rb = [], []
        for j in range(n_r + 1):
            t = j / n_r
            r, yy = inner + reach * w * t, EYESHADE_Y - drop * w * t
            rt.append(bm.verts.new(lk.to_blender((r * math.cos(a), yy, r * math.sin(a)))))
            rb.append(bm.verts.new(lk.to_blender((r * math.cos(a), yy - thick, r * math.sin(a)))))
        top.append(rt)
        bottom.append(rb)
    for i in range(n_a):
        for j in range(n_r):
            bm.faces.new((top[i][j], top[i + 1][j], top[i + 1][j + 1], top[i][j + 1]))
            bm.faces.new((bottom[i][j + 1], bottom[i + 1][j + 1], bottom[i + 1][j], bottom[i][j]))
        for j in (0, n_r):  # the inner and outer rims
            bm.faces.new((top[i][j], bottom[i][j], bottom[i + 1][j], top[i + 1][j]))
    for i in (0, n_a):  # the two ends
        for j in range(n_r):
            bm.faces.new((top[i][j], top[i][j + 1], bottom[i][j + 1], bottom[i][j]))
    return {"Eyeshade": lk.finish("Eyeshade", bm, smooth=False)}


# ---------------------------------------------------------------- hair (head frame)
HAIR_SKIN_GAP = 0.004  # the hairline ring sits this close to the skin
PART_DEPTH = 0.03
PART_WIDTH = 0.07  # radians either side of the parting line


def _hair_shell(bm, part=None, back=-0.62, front=-0.2, lift=0.035, top_lift=0.06, n_a=36, n_k=9,
                ridges=None, tips=None):
    """Short slicked hair: a shell over the top and back of the classic head. The
    hairline sits high at the front and low at the back; the first ring touches the
    skin so the hair grows out of the head instead of floating on it. `part` (an
    angle round the head, -pi/2 = the front) combs a parting from the hairline
    toward the crown, the hair lifted a little either side of it. `ridges(a, t, x, z)`
    raises the surface into clumps of hair (a = angle round the head, t = 0 at the
    hairline to 1 at the crown); `tips(a)` drops the hairline into points."""
    r_head = CLASSIC_HEAD_R
    rings = []
    for k in range(n_k + 1):
        t = k / n_k
        ring = []
        for i in range(n_a):
            a = 2 * math.pi * i / n_a
            front_w = max(0.0, -math.sin(a))
            hairline = back + (front - back) * front_w ** 1.3 - (tips(a) if tips else 0.0)
            y = hairline * (1 - t)
            off = HAIR_SKIN_GAP if k == 0 else lift + (top_lift - lift) * t
            if part is not None and k > 0:
                da = (a - part + math.pi) % (2 * math.pi) - math.pi
                fade = min(1.0, max(0.0, (0.9 - t) / 0.3))
                off += 0.015 * front_w * (1 - t)
                off = max(HAIR_SKIN_GAP, off - PART_DEPTH * math.exp(-(da / PART_WIDTH) ** 2) * fade)
            if ridges and k > 0:
                off += ridges(a, t, math.cos(a), math.sin(a))
            r = head_radius(y + r_head) + off
            ring.append(bm.verts.new(lk.to_blender((r * math.cos(a), y + 0.5 * top_lift * t, r * math.sin(a)))))
        rings.append(ring)
    rings.append([bm.verts.new(lk.to_blender((0.16 * math.cos(2 * math.pi * i / n_a), top_lift,
                                              0.16 * math.sin(2 * math.pi * i / n_a)))) for i in range(n_a)])
    for ra, rb in zip(rings, rings[1:]):
        for i in range(n_a):
            bm.faces.new((ra[i], ra[(i + 1) % n_a], rb[(i + 1) % n_a], rb[i]))
    centre = bm.verts.new(lk.to_blender((0, top_lift + 0.005, 0)))
    for i in range(n_a):
        bm.faces.new((rings[-1][i], rings[-1][(i + 1) % n_a], centre))


def hair_cap(name="HairCap", **shape):
    bm = bmesh.new()
    _hair_shell(bm, **shape)
    return {name: lk.finish(name, bm)}


def hair_parted():
    """Slicked hair parted down the middle (the bartender): finer rings round the head so the parting reads."""
    return hair_cap("HairParted", part=-math.pi / 2, n_a=96)


# Long hair worn up: parted in the middle and swept down over the ears, so it frames
# the face instead of sitting on the head like a cap.
LONG_HAIR = {"part": -math.pi / 2, "back": -0.82, "front": -0.22, "lift": 0.06, "top_lift": 0.09, "n_a": 96}


def hair_bun():
    """Hair pinned up into a bun on the crown, high enough to show from the front."""
    bm = bmesh.new()
    _hair_shell(bm, **LONG_HAIR)
    lk.ball(bm, (0.0, 0.02, 0.4), 0.21, segs=14)
    return {"HairBun": lk.finish("HairBun", bm)}


BRAID_LINKS = 7


def hair_braid():
    """Hair in one long braid down the back, over the torso's back (head frame)."""
    bm = bmesh.new()
    _hair_shell(bm, **LONG_HAIR)
    for k in range(BRAID_LINKS):
        t = k / (BRAID_LINKS - 1)
        lk.ball(bm, (0.0, -0.52 - 1.0 * t, 0.63 - 0.02 * t), 0.095 - 0.035 * t, segs=10)
    return {"HairBraid": lk.finish("HairBraid", bm)}


def thick_sheet(bm, grid, thick):
    """A sheet through a grid of points (rows x columns, Roblox axes), given
    thickness along its own normal; closed all round."""
    n, m = len(grid), len(grid[0])
    pts = [[Vector(q) for q in row] for row in grid]

    def normal(i, j):
        du = pts[min(i + 1, n - 1)][j] - pts[max(i - 1, 0)][j]
        dv = pts[i][min(j + 1, m - 1)] - pts[i][max(j - 1, 0)]
        nn = du.cross(dv)
        return nn.normalized() if nn.length > 1e-9 else Vector((0, 1, 0))
    top = [[bm.verts.new(lk.to_blender(pts[i][j])) for j in range(m)] for i in range(n)]
    bottom = [[bm.verts.new(lk.to_blender(pts[i][j] - normal(i, j) * thick)) for j in range(m)] for i in range(n)]
    for i in range(n - 1):
        for j in range(m - 1):
            bm.faces.new((top[i][j], top[i + 1][j], top[i + 1][j + 1], top[i][j + 1]))
            bm.faces.new((bottom[i][j + 1], bottom[i + 1][j + 1], bottom[i + 1][j], bottom[i][j]))
        for j in (0, m - 1):
            bm.faces.new((top[i][j], bottom[i][j], bottom[i + 1][j], top[i + 1][j]))
    for j in range(m - 1):
        for i in (0, n - 1):
            bm.faces.new((top[i][j], top[i][j + 1], bottom[i][j + 1], bottom[i][j]))


def sunbonnet(rows=14, cols=4):
    """A pioneer's sunbonnet (head frame): a deep crown over the head, a stiff brim
    framing the face and reaching past it, a curtain over the back of the neck."""
    bm = bmesh.new()
    _hair_shell(bm, back=-0.95, front=-0.3, lift=0.07, top_lift=0.1)
    centre_y = -CLASSIC_HEAD_R  # the head's centre in the head frame
    brim = []
    for i in range(rows + 1):  # from the right cheek, over the top, to the left cheek
        phi = math.pi * i / rows
        row = []
        for j in range(cols + 1):
            t = j / cols
            reach = 0.67 + 0.14 * t
            row.append((reach * math.cos(phi), centre_y - 0.25 + (0.92 + 0.14 * t) * math.sin(phi), -0.25 - 0.72 * t))
        brim.append(row)
    thick_sheet(bm, brim, 0.03)
    curtain = []
    for i in range(rows + 1):  # round the back of the neck
        a = math.pi * i / rows
        row = []
        for j in range(cols + 1):
            t = j / cols
            r = 0.68 + 0.2 * t
            row.append((r * math.cos(a), -0.92 - 0.16 * t, r * math.sin(a) * 1.05))
        curtain.append(row)
    thick_sheet(bm, curtain, 0.03)
    return {"Sunbonnet": lk.finish("Sunbonnet", bm)}


# ---------------------------------------------------------------- bar towel (body frame)
def bar_towel():
    """A bar towel over the left shoulder: it rides the torso, front end hanging lower."""
    bm = bmesh.new()
    x = -0.74
    path = [(x, 3.22, -0.53), (x, 3.75, -0.535), (x, 3.97, -0.51), (x, 4.03, -0.38), (x, 4.035, 0.0),
            (x, 4.03, 0.38), (x, 3.97, 0.51), (x, 3.75, 0.535), (x, 3.42, 0.53)]
    tube(bm, path, 0.17, lambda t: 0.022)
    return {"BarTowel": lk.finish("BarTowel", bm)}


# ---------------------------------------------------------------- bandana mask (head frame)
MASK_OFFSET = 0.03  # how far the cloth stands off the head


def bandana_mask(n_a=48, n_k=8):
    """An outlaw's bandana tied over the nose and mouth, all the way round the head:
    the top edge runs just under the eyes and rises toward the knot at the back,
    the bottom edge hangs to a point over the chin, the cloth falls straight below
    the jaw, and a knot with two tails sits at the back."""
    bm = bmesh.new()
    r_head = CLASSIC_HEAD_R
    rings = []
    for k in range(n_k + 1):
        t = k / n_k
        ring = []
        for i in range(n_a):
            a = 2 * math.pi * i / n_a
            front, back = max(0.0, -math.sin(a)), max(0.0, math.sin(a))
            point = min(1.0, max(0.0, (front - 0.55) / 0.45))
            top, bottom = -0.04 + 0.1 * back, -0.33 - 0.3 * point  # heights above the head's centre
            yc = top + (bottom - top) * t
            r = max(head_radius(yc), r_head) + MASK_OFFSET + 0.03 * point * t
            ring.append(bm.verts.new(lk.to_blender((r * math.cos(a), yc - r_head, r * math.sin(a)))))
        rings.append(ring)
    for ra, rb in zip(rings, rings[1:]):
        for i in range(n_a):
            bm.faces.new((ra[i], ra[(i + 1) % n_a], rb[(i + 1) % n_a], rb[i]))
    knot_y, knot_z = -0.12 - r_head, r_head + MASK_OFFSET + 0.04
    lk.ball(bm, (0.0, knot_y, knot_z), 0.07, segs=10)
    for s in (-1, 1):
        for k in range(1, 4):
            lk.ball(bm, (s * (0.03 + 0.025 * k), knot_y - 0.07 * k, knot_z + 0.005 * k), 0.045 - 0.006 * k, segs=8)
    return {"BandanaMask": lk.finish("BandanaMask", bm)}


ARM_CENTRE = (-1.5, 3.0, 0.0)  # the R6 left arm (body frame)
ARM_BAND_Y = (3.36, 3.58)


def arm_bandana(n=40, squareness=6.0):
    """A bandana knotted round the left upper arm (body frame): a cloth ring hugging
    the square R6 arm, the knot and two tails on its front outer corner."""
    bm = bmesh.new()
    cx, _, cz = ARM_CENTRE
    y0, y1 = ARM_BAND_Y

    def around(a, half):
        c, s = math.cos(a), math.sin(a)
        e = 2 / squareness
        return cx + half * math.copysign(abs(c) ** e, c), cz + half * math.copysign(abs(s) ** e, s)
    profile = [(0.535, y0), (0.545, (y0 + y1) / 2), (0.535, y1), (0.5, y1), (0.5, y0)]
    rings = []
    for half, y in profile:
        ring = []
        for i in range(n):
            x, z = around(2 * math.pi * i / n, half)
            ring.append(bm.verts.new(lk.to_blender((x, y, z))))
        rings.append(ring)
    for ra, rb in zip(rings, rings[1:] + rings[:1]):
        for i in range(n):
            bm.faces.new((ra[i], ra[(i + 1) % n], rb[(i + 1) % n], rb[i]))
    knot = (cx - 0.5, (y0 + y1) / 2, cz - 0.5)
    lk.ball(bm, knot, 0.075, segs=10)
    for s in (-1, 1):
        for k in range(1, 4):
            lk.ball(bm, (knot[0] - 0.02, knot[1] - 0.07 * k, knot[2] + s * (0.03 + 0.02 * k) - 0.02), 0.045 - 0.006 * k,
                    segs=8)
    return {"ArmBandana": lk.finish("ArmBandana", bm)}


# ---------------------------------------------------------------- frontier pieces
def bible():
    """A Bible held at the left hand, a gold cross on its cover (body frame, rides the left arm)."""
    cx, cy, cz = -1.5, 2.28, -0.56
    book = bmesh.new()
    box(book, (cx, cy, cz), (0.34, 0.44, 0.11))
    cross = bmesh.new()
    box(cross, (cx, cy + 0.04, cz - 0.06), (0.04, 0.2, 0.012))
    box(cross, (cx, cy + 0.08, cz - 0.06), (0.14, 0.04, 0.012))
    return {"Bible": lk.finish("Bible", book, smooth=False), "BibleCross": lk.finish("BibleCross", cross, smooth=False)}


SHOTGUN_BUTT = Vector((0.68, 2.12, 0.6))  # body frame: across the back, muzzle over the left shoulder
SHOTGUN_MUZZLE = Vector((-0.78, 4.4, 0.6))


def shotgun():
    """A double-barrel shotgun slung across the back (body frame, rides the torso)."""
    axis = (SHOTGUN_MUZZLE - SHOTGUN_BUTT).normalized()
    across = axis.cross(Vector((0, 0, 1))).normalized()  # in the plane of the back
    receiver = SHOTGUN_BUTT + axis * 0.75
    steel = bmesh.new()
    for s in (-1, 1):
        start = receiver + across * (s * 0.045)
        cylinder(steel, start, SHOTGUN_MUZZLE + across * (s * 0.045), 0.045, segments=10)
    box_along(steel, receiver - axis * 0.06, axis, across, (0.2, 0.2, 0.1))
    wood = bmesh.new()
    wrist = SHOTGUN_BUTT + axis * 0.4
    cylinder(wood, SHOTGUN_BUTT, wrist, 0.09, segments=10)
    cylinder(wood, wrist, receiver - axis * 0.12, 0.055, segments=10)
    return {"ShotgunWood": lk.finish("ShotgunWood", wood), "ShotgunSteel": lk.finish("ShotgunSteel", steel)}


def box_along(bm, centre, axis, across, size):
    """A box centred on `centre`, its length along `axis`, width along `across` (Roblox axes)."""
    depth = axis.cross(across).normalized()
    corners = []
    for a in (-1, 1):
        for b in (-1, 1):
            for c in (-1, 1):
                p = centre + axis * (a * size[0] / 2) + across * (b * size[1] / 2) + depth * (c * size[2] / 2)
                corners.append(bm.verts.new(lk.to_blender(p)))
    v = corners
    for f in ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)):
        bm.faces.new([v[i] for i in f])


def conductor_cap(y=-0.3):
    """A railway conductor's cap: a stiff flat-topped crown, a black band and visor, a brass badge."""
    squash = (1.0, 1.08)
    crown = bmesh.new()
    lathe(crown, [(0.64, y), (0.655, y + 0.2), (0.672, y + 0.27), (0.6, y + 0.288), (0.0, y + 0.292)], squash=squash)
    band = bmesh.new()
    _ring_band(band, y - 0.005, y + 0.08, 0.64, 0.66, squash)
    visor = []
    for i in range(13):
        a = math.radians(-150 + 120 * i / 12)
        w = 0.2 + 0.8 * math.sin(math.pi * i / 12)
        visor.append([((0.645 + 0.22 * w * t) * math.cos(a), y - 0.06 * w * t,
                       (0.645 + 0.22 * w * t) * math.sin(a) * squash[1]) for t in (0.0, 0.5, 1.0)])
    thick_sheet(band, visor, 0.025)
    badge = bmesh.new()
    box(badge, (0.0, y + 0.15, -0.66 * squash[1] - 0.012), (0.16, 0.09, 0.02))
    return {"ConductorCap": lk.finish("ConductorCap", crown), "CapBand": lk.finish("CapBand", band),
            "CapBadge": lk.finish("CapBadge", badge, smooth=False)}


def headband():
    """A cloth headband round the brow, knotted at the left side with two short tails (head frame)."""
    bm = bmesh.new()
    r = CLASSIC_HEAD_R
    y0, y1 = 0.2 - r, 0.32 - r  # heights above the head's centre, in the head frame
    lathe(bm, [(0.6, y0), (0.625, y0), (0.632, (y0 + y1) / 2), (0.625, y1), (0.6, y1)], segments=40, closed=True)
    knot = (-0.65, (y0 + y1) / 2, 0.12)
    lk.ball(bm, knot, 0.06, segs=10)
    for k in range(1, 4):
        lk.ball(bm, (knot[0] - 0.01, knot[1] - 0.06 * k, knot[2] + 0.03 * k), 0.04 - 0.005 * k, segs=8)
    return {"Headband": lk.finish("Headband", bm)}


# ---------------------------------------------------------------- Native hair (head frame)
def ellipsoid(bm, centre, radii, rotation=None, segs=10):
    """An ellipsoid (Roblox axes): `radii` along x, y, z, then turned by `rotation`
    (a 3x3 matrix in Roblox axes)."""
    m = bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=max(6, segs // 2), radius=1.0)
    rot = rotation or Matrix.Identity(3)
    for v in m["verts"]:
        p = Vector((-v.co.x * radii[0], v.co.z * radii[1], v.co.y * radii[2]))  # Blender -> Roblox, scaled
        v.co = lk.to_blender(Vector(centre) + rot @ p)


def along(path, t):
    """The point and direction at share t of the way along a polyline."""
    pts = [Vector(p) for p in path]
    lengths = [(b - a).length for a, b in zip(pts, pts[1:])]
    target = t * sum(lengths)
    for (a, b), length in zip(zip(pts, pts[1:]), lengths):
        if target <= length or (a, b) == (pts[-2], pts[-1]):
            u = min(1.0, target / length) if length else 0.0
            return a.lerp(b, u), (b - a).normalized()
        target -= length


def braid(bm, path, width=0.08, links=16, tilt=0.5):
    """A three-strand braid along a path: pairs of lobes crossing left and right,
    each tilted along the braid, thinning toward the end."""
    for k in range(links):
        t = k / (links - 1)
        p, ahead = along(path, t)
        side = (Vector((1, 0, 0)) - ahead * ahead.x).normalized()
        facing = ahead.cross(side).normalized()
        s = 1 if k % 2 == 0 else -1
        w = width * (1 - 0.35 * t)
        long_axis = (ahead * math.cos(tilt) + side * (s * math.sin(tilt))).normalized()
        across = long_axis.cross(facing).normalized()
        rot = Matrix((across, long_axis, facing)).transposed()
        ellipsoid(bm, p + side * (s * w * 0.4), (w * 0.8, w * 1.55, w * 0.75), rot)  # long enough to overlap


SCOUT_CLUMPS = 22  # locks of hair round the head; n_a below is a multiple so each lock gets 6 columns
SCOUT_BRAID = [(0.6, -0.78, 0.05), (0.6, -1.0, -0.3), (0.58, -1.12, -0.58), (0.55, -1.75, -0.64)]


def scout_hair():
    """Long hair parted in the middle, falling in locks over the ears, worn in two
    braids hanging in front of the shoulders, wrapped in cloth top and bottom."""
    hair = bmesh.new()

    def lock(a):
        return (0.5 + 0.5 * math.cos(SCOUT_CLUMPS * a)) ** 2

    _hair_shell(hair, **{**LONG_HAIR, "n_a": SCOUT_CLUMPS * 6},
                ridges=lambda a, t, x, z: 0.02 * lock(a) * (1 - 0.6 * t),
                tips=lambda a: 0.05 * lock(a) ** 1.5 * max(0.0, 1 - 1.5 * max(0.0, -math.sin(a))))
    wraps = bmesh.new()
    for s in (-1, 1):
        path = [(s * x, y, z) for x, y, z in SCOUT_BRAID]
        braid(hair, path)
        end, ahead = along(path, 1.0)
        ellipsoid(hair, end + ahead * 0.05, (0.035, 0.07, 0.035))  # the tuft below the last wrap
        for t in (0.14, 0.88):
            p, ahead = along(path, t)
            cylinder(wraps, p - ahead * 0.05, p + ahead * 0.05, 0.068, segments=12)
    return {"ScoutHair": lk.finish("ScoutHair", hair), "BraidWraps": lk.finish("BraidWraps", wraps)}


WEAVER_COMB = 0.11  # studs between the combed-back ridges


def weaver_hair():
    """Hair combed back from a center part and gathered at the nape in the
    traditional Dine bun: folded in a figure eight, bound round the middle with yarn."""
    hair = bmesh.new()
    _hair_shell(hair, **{**LONG_HAIR, "n_a": 120, "back": -0.7},
                ridges=lambda a, t, x, z: 0.012 * (0.5 + 0.5 * math.cos(2 * math.pi * x * CLASSIC_HEAD_R / WEAVER_COMB))
                * (1 - 0.5 * t))
    for y in (-0.54, -0.83):
        ellipsoid(hair, (0.0, y, 0.68), (0.18, 0.12, 0.1), segs=14)
    yarn = bmesh.new()
    cylinder(yarn, (0.0, -0.735, 0.68), (0.0, -0.635, 0.68), 0.095, segments=16)
    return {"WeaverHair": lk.finish("WeaverHair", hair), "HairTie": lk.finish("HairTie", yarn)}


# ---------------------------------------------------------------- working men
def ring_tube(bm, centre, u, v, radius, tube, n=24, m=8):
    """A torus: a tube of radius `tube` round a circle in the plane of u and v (Roblox axes)."""
    c, u, v = Vector(centre), Vector(u).normalized(), Vector(v).normalized()
    w = u.cross(v).normalized()
    rings = []
    for i in range(n):
        a = 2 * math.pi * i / n
        out = u * math.cos(a) + v * math.sin(a)
        rings.append([bm.verts.new(lk.to_blender(c + out * radius + (out * math.cos(b) + w * math.sin(b)) * tube))
                      for b in (2 * math.pi * j / m for j in range(m))])
    for i in range(n):
        ra, rb = rings[i], rings[(i + 1) % n]
        for j in range(m):
            bm.faces.new((ra[j], ra[(j + 1) % m], rb[(j + 1) % m], rb[j]))


LARIAT_CENTRE = (-1.13, 1.5, -0.12)  # body frame: outside the left thigh, a little forward, clear of the hand


def lariat():
    """A coiled lariat hanging at the left hip, its coils bound at the top (rides the left leg)."""
    bm = bmesh.new()
    cx, cy, cz = LARIAT_CENTRE
    for dx, r in ((0.05, 0.33), (0.0, 0.36), (-0.05, 0.34), (-0.1, 0.37)):
        ring_tube(bm, (cx + dx, cy, cz), (0, 1, 0), (0, 0, 1), r, 0.036)
    cylinder(bm, (cx + 0.09, cy + 0.34, cz), (cx - 0.14, cy + 0.34, cz), 0.055, segments=10)
    return {"LariatCoil": lk.finish("LariatCoil", bm)}


def goggles(y=-0.29):
    """Smith's goggles pushed up on the forehead: a strap round the head, two lens cups (head frame)."""
    strap = bmesh.new()
    lathe(strap, [(0.605, y - 0.04), (0.632, y - 0.04), (0.632, y + 0.04), (0.605, y + 0.04)], segments=40, closed=True)
    glass = bmesh.new()
    for s in (-1, 1):
        cylinder(strap, (s * 0.17, y, -0.58), (s * 0.17, y, -0.7), 0.085, segments=14)
        cylinder(glass, (s * 0.17, y, -0.7), (s * 0.17, y, -0.712), 0.068, segments=14)
    box(strap, (0.0, y, -0.66), (0.12, 0.03, 0.03))
    return {"Goggles": lk.finish("Goggles", strap), "GogglesGlass": lk.finish("GogglesGlass", glass)}


def miner_candle():
    """A candle in a tin holder on the front of a miner's hat, as 1880s miners lit their way (head frame)."""
    holder = bmesh.new()
    box(holder, (0.0, -0.12, -0.72), (0.07, 0.14, 0.02))
    box(holder, (0.0, -0.08, -0.77), (0.03, 0.03, 0.1))
    candle = bmesh.new()
    cylinder(candle, (0.0, -0.08, -0.8), (0.0, 0.06, -0.8), 0.032, segments=12)
    flame = bmesh.new()
    ellipsoid(flame, (0.0, 0.11, -0.8), (0.025, 0.045, 0.025))
    return {"CandleHolder": lk.finish("CandleHolder", holder, smooth=False), "Candle": lk.finish("Candle", candle),
            "CandleFlame": lk.finish("CandleFlame", flame)}


PICK_BOTTOM = Vector((0.55, 2.15, 0.62))  # body frame: across the back, head over the left shoulder
PICK_TOP = Vector((-0.62, 4.05, 0.62))


def pickaxe():
    """A miner's pick slung across the back (rides the torso)."""
    axis = (PICK_TOP - PICK_BOTTOM).normalized()
    across = axis.cross(Vector((0, 0, 1))).normalized()
    wood = bmesh.new()
    cylinder(wood, PICK_BOTTOM, PICK_TOP, 0.042, segments=10)
    steel = bmesh.new()
    cylinder(steel, PICK_TOP - axis * 0.06, PICK_TOP + axis * 0.06, 0.065, segments=12)
    for s in (-1, 1):
        mid = PICK_TOP + across * (s * 0.24) - axis * 0.03
        tip = PICK_TOP + across * (s * 0.44) - axis * 0.1
        cylinder(steel, PICK_TOP, mid, 0.042, segments=8)
        cylinder(steel, mid, tip, 0.024, segments=8)
    return {"PickHandle": lk.finish("PickHandle", wood), "PickHead": lk.finish("PickHead", steel)}


# ---------------------------------------------------------------- shared shapes for the trades batch
def slab(bm, centre, u_axis, v_axis, pts, thick):
    """A flat plate: the outline `pts` ((u, v) pairs) laid out from `centre` along
    u_axis and v_axis (Roblox axes), `thick` through it along their cross product."""
    c, u, v = Vector(centre), Vector(u_axis).normalized(), Vector(v_axis).normalized()
    w = u.cross(v).normalized() * (thick / 2)
    near = [bm.verts.new(lk.to_blender(c + u * pu + v * pv - w)) for pu, pv in pts]
    far = [bm.verts.new(lk.to_blender(c + u * pu + v * pv + w)) for pu, pv in pts]
    n = len(pts)
    bm.faces.new(near)
    bm.faces.new(list(reversed(far)))
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((near[i], near[j], far[j], far[i]))


def turn_and_place(bm, rotation, offset):
    """Turn a piece built round the origin (rotation: a 3x3 Matrix in Roblox axes),
    then move it to `offset`."""
    off = Vector(offset)
    for vert in bm.verts:
        vert.co = lk.to_blender(rotation @ Vector(lk.to_roblox(vert.co)) + off)


def arc_band(bm, a0, a1, y0, y1, r0, r1, squash=(1.0, 1.0), n=24):
    """Part of a ring round the head, from angle a0 to a1 (radians, -pi/2 = the front)."""
    rings = []
    for r, y in ((r0, y0), (r1, y0), (r1, y1), (r0, y1)):
        rings.append([bm.verts.new(lk.to_blender((r * math.cos(a) * squash[0], y, r * math.sin(a) * squash[1])))
                      for a in (a0 + (a1 - a0) * i / n for i in range(n + 1))])
    for ra, rb in zip(rings, rings[1:] + rings[:1]):
        for i in range(n):
            bm.faces.new((ra[i], ra[i + 1], rb[i + 1], rb[i]))
    for end in (0, n):
        face = [ring[end] for ring in rings]
        bm.faces.new(face if end == 0 else list(reversed(face)))


def following_band(bm, line, h, r_in, r_out, n_a=96):
    """A band round the head whose bottom edge follows line(a) (head-frame heights),
    `h` tall, standing r_in..r_out off the skin."""
    rings = []
    for off, dy in ((r_in, 0.0), (r_out, 0.0), (r_out, h), (r_in, h)):
        ring = []
        for i in range(n_a):
            a = 2 * math.pi * i / n_a
            y = line(a) + dy
            r = head_radius(y + CLASSIC_HEAD_R) + off
            ring.append(bm.verts.new(lk.to_blender((r * math.cos(a), y, r * math.sin(a)))))
        rings.append(ring)
    for ra, rb in zip(rings, rings[1:] + rings[:1]):
        for i in range(n_a):
            bm.faces.new((ra[i], ra[(i + 1) % n_a], rb[(i + 1) % n_a], rb[i]))


def hairline(back, front):
    """The bottom edge of a cap, as _hair_shell draws it: low at the back, `front` over the brow."""
    return lambda a: back + (front - back) * max(0.0, -math.sin(a)) ** 1.3


def peak(bm, y, reach, drop, thick=0.025, squash=1.08, inner=0.645, spread=120):
    """A stiff cap peak out over the brow, widest in the middle (head frame)."""
    rows = []
    for i in range(13):
        a = math.radians(-90 - spread / 2 + spread * i / 12)
        w = 0.2 + 0.8 * math.sin(math.pi * i / 12)
        rows.append([((inner + reach * w * t) * math.cos(a), y - drop * w * t,
                      (inner + reach * w * t) * math.sin(a) * squash) for t in (0.0, 0.5, 1.0)])
    thick_sheet(bm, rows, thick)


# ---------------------------------------------------------------- hats for the trades batch (head frame)
TOP_HAT_Y = -0.34
TOP_HAT_HEIGHT = 0.92
TOP_HAT_SQUASH = (1.0, 1.1)


def _curled_brim(bm, y, inner, outer, curl, dip, squash):
    """A stiff brim from `inner` to `outer`, curled up `curl` at the sides and dipping
    `dip` front and back toward its edge."""
    def lift(a, r):
        t = min(1.0, max(0.0, (r - inner) / (outer - inner))) ** 1.6
        return curl * math.cos(a) ** 2 * t - dip * math.sin(a) ** 2 * t
    mid = inner + 0.6 * (outer - inner)
    lathe(bm, [(inner, y + 0.02), (mid, y + 0.015), (outer - 0.015, y + 0.02), (outer, y), (outer - 0.015, y - 0.025),
               (mid, y - 0.03), (inner, y - 0.025)], squash=squash, lift=lift, closed=True)


def top_hat():
    """A stovepipe top hat: a tall crown flaring a little to its flat top, a narrow
    brim curled up at the sides, a wide band."""
    y, h = TOP_HAT_Y, TOP_HAT_HEIGHT
    crown = bmesh.new()
    lathe(crown, [(0.645, y), (0.628, y + 0.3), (0.635, y + 0.6), (0.664, y + h - 0.03), (0.65, y + h),
                  (0.0, y + h + 0.004)], squash=TOP_HAT_SQUASH)
    _curled_brim(crown, y, 0.62, 0.86, 0.12, 0.02, TOP_HAT_SQUASH)
    band = bmesh.new()
    _ring_band(band, y + 0.005, y + 0.17, 0.646, 0.66, TOP_HAT_SQUASH)
    return {"TopHat": lk.finish("TopHat", crown), "TopHatBand": lk.finish("TopHatBand", band)}


def weeper():
    """An undertaker's mourning crepe: a black ribbon from the back of the top hat's
    band, over the brim and down between the shoulders, cut in a fishtail."""
    y = TOP_HAT_Y
    path = [(y + 0.12, 0.74), (y + 0.04, 0.97), (y - 0.12, 1.0), (-0.75, 0.9), (-1.05, 0.68), (-1.3, 0.6),
            (-1.85, 0.585)]
    half = 0.09
    rows = []
    for k, (py, pz) in enumerate(path):
        last = k == len(path) - 1
        rows.append([(x, py + (0.14 * (1 - abs(x) / half) if last else 0.0), pz) for x in (-half, 0.0, half)])
    bm = bmesh.new()
    thick_sheet(bm, rows, 0.015)
    return {"TopHatWeeper": lk.finish("TopHatWeeper", bm, smooth=False)}


def kepi(y=-0.3):
    """A cavalry forage cap: a stiff crown leaning forward to a small flat top, a
    leather peak and chin strap, crossed sabres on the front."""
    n, squash, lean = 48, 1.08, 0.13
    cloth = bmesh.new()
    rings = []
    for k in range(6):
        t = k / 5
        ring = []
        for i in range(n):
            a = 2 * math.pi * i / n
            h = 0.44 + 0.14 * (math.sin(a) + 1) / 2  # taller at the back, so the top tips forward
            r = 0.648 - 0.12 * t
            ring.append(cloth.verts.new(lk.to_blender((r * math.cos(a), y + h * t, r * math.sin(a) * squash - lean * t))))
        rings.append(ring)
    for ra, rb in zip(rings, rings[1:]):
        for i in range(n):
            cloth.faces.new((ra[i], ra[(i + 1) % n], rb[(i + 1) % n], rb[i]))
    top = cloth.verts.new(lk.to_blender((0.0, y + 0.51, -lean)))
    for i in range(n):
        cloth.faces.new((rings[-1][i], rings[-1][(i + 1) % n], top))
    leather = bmesh.new()
    peak(leather, y + 0.01, 0.2, 0.1, squash=squash)
    arc_band(leather, math.radians(-165), math.radians(-15), y + 0.03, y + 0.075, 0.66, 0.674, (1.0, squash))
    badge = bmesh.new()
    for s in (-1, 1):  # the strap's two buttons, then the crossed sabres
        lk.ball(badge, (0.674 * math.cos(math.radians(-90 + s * 75)), y + 0.052,
                        0.674 * math.sin(math.radians(-90 + s * 75)) * squash), 0.03, segs=8)
    front_z = -(0.648 - 0.06) * squash - lean * 0.5 - 0.012
    for s in (-1, 1):
        a = math.radians(90 + s * 42)
        box_along(badge, Vector((0.0, y + 0.24, front_z)), Vector((math.cos(a), math.sin(a), 0.0)), Vector((0, 0, 1)),
                  (0.3, 0.018, 0.026))
    return {"Kepi": lk.finish("Kepi", cloth), "KepiVisor": lk.finish("KepiVisor", leather),
            "KepiBadge": lk.finish("KepiBadge", badge, smooth=False)}


def sombrero(y=-0.32):
    """A vaquero's sombrero: a tall rounded crown, a broad flat brim rolled up at the
    edge, a braided band set with silver conchos and a cord round the roll."""
    hat = bmesh.new()
    lathe(hat, [(0.665, y), (0.64, y + 0.3), (0.58, y + 0.55), (0.47, y + 0.74), (0.3, y + 0.86), (0.0, y + 0.9)],
          segments=48)
    top = [(0.64, y + 0.02), (1.2, y + 0.005), (1.28, y + 0.03), (1.33, y + 0.09), (1.31, y + 0.13)]
    under = [(1.38, y + 0.13), (1.4, y + 0.075), (1.32, y - 0.015), (1.2, y - 0.035), (0.64, y - 0.02)]
    lathe(hat, top + under, segments=64, closed=True)
    trim = bmesh.new()
    _ring_band(trim, y + 0.01, y + 0.14, 0.668, 0.686, (1.0, 1.0))
    for i in range(10):
        a = 2 * math.pi * i / 10
        lk.ball(trim, (0.69 * math.cos(a), y + 0.075, 0.69 * math.sin(a)), 0.045, segs=8)
    ring_tube(trim, (0.0, y + 0.135, 0.0), (1, 0, 0), (0, 0, 1), 1.35, 0.026, n=72, m=6)
    return {"Sombrero": lk.finish("Sombrero", hat), "SombreroTrim": lk.finish("SombreroTrim", trim)}


FUR_CAP_EDGE = hairline(-0.55, -0.3)


def fur_cap():
    """A trapper's fur cap pulled down to the brows, its edge shaggy, a ringed tail
    hanging down the back on the left."""
    cap = bmesh.new()
    # Big clumps of fur all over, so the cap reads as pelt rather than cloth.
    _hair_shell(cap, back=-0.55, front=-0.3, lift=0.11, top_lift=0.19, n_a=96, n_k=12,
                ridges=lambda a, t, x, z: 0.05 * math.sin(7 * a + 9 * t) * math.cos(5 * a - 6 * t)
                + 0.03 * math.sin(17 * a + 13 * t) + 0.015 * math.cos(29 * a - 7 * t),
                tips=lambda a: 0.07 * abs(math.sin(13 * a)) * (0.6 + 0.4 * math.sin(5 * a)))
    tail, rings = bmesh.new(), bmesh.new()
    start, end = Vector((-0.3, -0.48, 0.66)), Vector((-0.44, -1.4, 0.7))
    steps = 9
    for k in range(steps):
        a, b = start.lerp(end, k / steps), start.lerp(end, (k + 1) / steps)
        r = 0.11 - 0.035 * k / steps
        cylinder(rings if k % 2 else tail, a, b, r, segments=12)
    lk.ball(rings, end, 0.075, segs=10)
    return {"FurCap": lk.finish("FurCap", cap), "FurTail": lk.finish("FurTail", tail),
            "FurTailRings": lk.finish("FurTailRings", rings)}


KNIT_EDGE = (-0.42, -0.27)


def knit_cap():
    """A lumberjack's knit cap: ribbed wool snug over the head, a turned-up cuff, a pompom."""
    cap = bmesh.new()
    _hair_shell(cap, back=KNIT_EDGE[0], front=KNIT_EDGE[1], lift=0.05, top_lift=0.15, n_a=96, n_k=10,
                ridges=lambda a, t, x, z: 0.009 * math.cos(48 * a) * (1 - t))
    lk.ball(cap, (0.0, 0.2, 0.03), 0.13, segs=12)
    cuff = bmesh.new()
    edge = hairline(*KNIT_EDGE)
    following_band(cuff, lambda a: edge(a) - 0.005, 0.15, 0.004, 0.085)
    return {"KnitCap": lk.finish("KnitCap", cap), "KnitCuff": lk.finish("KnitCuff", cuff)}


def newsboy_cap(y=-0.3):
    """A newsboy cap: a soft eight-panel crown full over the brow, a button on top,
    a short stiff peak under the overhang."""
    n, squash = 64, 1.06
    cap = bmesh.new()
    # (radius, height, shift ahead): the crown has to clear the top of the head, 0.3 above the band
    profile = [(0.648, 0.0, 0.0), (0.7, 0.12, -0.03), (0.75, 0.24, -0.07), (0.72, 0.33, -0.1), (0.56, 0.39, -0.08),
               (0.3, 0.415, -0.05)]
    rings = []
    for r, h, dz in profile:
        seams = min(1.0, h / 0.1)
        rings.append([cap.verts.new(lk.to_blender((
            r * (1 - 0.03 * seams * abs(math.cos(4 * a)) ** 8) * math.cos(a), y + h,
            r * (1 - 0.03 * seams * abs(math.cos(4 * a)) ** 8) * math.sin(a) * squash + dz)))
            for a in (2 * math.pi * i / n for i in range(n))])
    for ra, rb in zip(rings, rings[1:]):
        for i in range(n):
            cap.faces.new((ra[i], ra[(i + 1) % n], rb[(i + 1) % n], rb[i]))
    top = cap.verts.new(lk.to_blender((0.0, y + 0.422, -0.05)))
    for i in range(n):
        cap.faces.new((rings[-1][i], rings[-1][(i + 1) % n], top))
    lk.ball(cap, (0.0, y + 0.43, -0.05), 0.05, segs=10)
    peak(cap, y + 0.01, 0.2, 0.05, squash=squash, spread=110)
    return {"NewsCap": lk.finish("NewsCap", cap)}


# ---------------------------------------------------------------- held and slung tools (body frame)
BAG_AT = Vector((-1.5, 1.22, 0.0))  # hanging from the left hand by its handle
BAG_LENGTH = 1.04  # front to back, the way a bag hangs at the side


def doctor_bag():
    """A doctor's Gladstone bag hanging from the left hand: sides drawing in to a
    brass-framed top, a clasp, a leather handle up into the hand (rides the left arm)."""
    bag = bmesh.new()
    outline = [(-0.22, -0.34), (0.22, -0.34), (0.235, 0.0), (0.16, 0.26), (0.0, 0.32), (-0.16, 0.26), (-0.235, 0.0)]
    slab(bag, BAG_AT, (1, 0, 0), (0, 1, 0), outline, BAG_LENGTH)
    top = BAG_AT + Vector((0, 0.32, 0))
    tube(bag, [top + Vector((0, 0.52 * math.sin(math.pi * k / 10), 0.2 * math.cos(math.pi * k / 10)))
               for k in range(11)], 0.04, lambda t: 0.035, segments=8)
    frame = bmesh.new()
    half = BAG_LENGTH / 2 - 0.02
    for s in (-1, 1):
        cylinder(frame, BAG_AT + Vector((0.145 * s, 0.275, -half)), BAG_AT + Vector((0.145 * s, 0.275, half)), 0.024,
                 segments=8)
    box(frame, top + Vector((0.0, 0.01, 0.0)), (0.12, 0.07, 0.14))
    return {"DoctorBag": lk.finish("DoctorBag", bag, smooth=False), "BagFrame": lk.finish("BagFrame", frame)}


AXE_BOTTOM = Vector((-0.58, 2.1, 0.62))  # across the back, the head over the right shoulder
AXE_TOP = Vector((0.55, 4.2, 0.62))


def axe():
    """A felling axe slung across the back, the bit turned out past the right shoulder (rides the torso)."""
    axis = (AXE_TOP - AXE_BOTTOM).normalized()
    out = axis.cross(Vector((0, 0, 1))).normalized()  # in the plane of the back, away from the neck
    wood = bmesh.new()
    cylinder(wood, AXE_BOTTOM, AXE_TOP + axis * 0.05, 0.045, segments=10)
    cylinder(wood, AXE_BOTTOM - axis * 0.02, AXE_BOTTOM + axis * 0.12, 0.06, segments=10)  # the swell at the knob
    steel = bmesh.new()
    eye = AXE_TOP - axis * 0.06
    box_along(steel, eye - out * 0.05, axis, out, (0.15, 0.18, 0.1))  # the eye and the poll
    slab(steel, eye, out, axis, [(0.03, -0.07), (0.18, -0.055), (0.36, -0.17), (0.42, 0.0), (0.36, 0.16),
                                 (0.18, 0.055), (0.03, 0.07)], 0.05)
    return {"AxeHandle": lk.finish("AxeHandle", wood), "AxeHead": lk.finish("AxeHead", steel, smooth=False)}


SHOVEL_BOTTOM = Vector((0.66, 2.02, 0.64))  # across the back, the blade over the left shoulder
SHOVEL_TOP = Vector((-0.45, 3.86, 0.64))


def shovel():
    """A long-handled shovel slung across the back: D grip low on the right, the
    round-pointed blade up over the left shoulder (rides the torso)."""
    axis = (SHOVEL_TOP - SHOVEL_BOTTOM).normalized()
    across = axis.cross(Vector((0, 0, 1))).normalized()
    wood = bmesh.new()
    cylinder(wood, SHOVEL_BOTTOM, SHOVEL_TOP, 0.04, segments=10)
    grip = SHOVEL_BOTTOM - axis * 0.1
    ring_tube(wood, grip, axis, across, 0.1, 0.025, n=16, m=6)
    steel = bmesh.new()
    cylinder(steel, SHOVEL_TOP - axis * 0.14, SHOVEL_TOP + axis * 0.02, 0.055, segments=10)  # the socket
    slab(steel, SHOVEL_TOP, axis, across, [(0.0, -0.17), (0.25, -0.18), (0.36, -0.13), (0.45, 0.0), (0.36, 0.13),
                                           (0.25, 0.18), (0.0, 0.17)], 0.025)
    return {"ShovelHandle": lk.finish("ShovelHandle", wood), "ShovelBlade": lk.finish("ShovelBlade", steel, smooth=False)}


PAN_CENTRE = Vector((-1.5, 1.8, -0.74))  # held up by its rim in the left hand, the inside to the front
PAN_TURN = Matrix.Rotation(math.radians(-65), 3, "X")  # the pan's axis (+y) turned to the front and a little up


def gold_pan():
    """A prospector's gold pan held by the rim in the left hand, a few nuggets in it (rides the left arm)."""
    pan = bmesh.new()
    lathe(pan, [(0.0, 0.012), (0.2, 0.012), (0.42, 0.112), (0.445, 0.11), (0.435, 0.09), (0.2, -0.004), (0.0, -0.004)],
          segments=40)
    turn_and_place(pan, PAN_TURN, PAN_CENTRE)
    gold = bmesh.new()
    for x, z, r in ((0.05, 0.03, 0.035), (-0.07, 0.06, 0.025), (0.0, -0.08, 0.03), (0.11, -0.05, 0.02),
                    (-0.1, -0.04, 0.022), (0.06, 0.12, 0.02)):
        lk.ball(gold, (x, 0.02, z), r, segs=8)
    turn_and_place(gold, PAN_TURN, PAN_CENTRE)
    return {"GoldPan": lk.finish("GoldPan", pan), "PanGold": lk.finish("PanGold", gold)}


CAMERA_AT = Vector((1.5, 2.12, -0.66))  # the back of the camera, in front of the right hand


def camera():
    """A folding plate camera carried in the right hand: wooden back and front, black
    bellows between, a brass lens to the front (rides the right arm)."""
    wood, bellows, brass = bmesh.new(), bmesh.new(), bmesh.new()
    x, y, z = CAMERA_AT
    box(wood, (x, y, z), (0.42, 0.4, 0.16))  # about eight inches square, a whole-plate camera
    for k in range(4):
        side = 0.37 - 0.03 * k
        box(bellows, (x, y, z - 0.115 - 0.065 * k), (side, side, 0.066))
    box(wood, (x, y, z - 0.4), (0.32, 0.34, 0.05))
    cylinder(brass, (x, y, z - 0.42), (x, y, z - 0.54), 0.085, segments=14)
    cylinder(brass, (x, y, z - 0.54), (x, y, z - 0.565), 0.1, segments=14)
    for sx in (-1, 1):
        for sy in (-1, 1):
            box(brass, (x + 0.2 * sx, y + 0.19 * sy, z - 0.082), (0.04, 0.04, 0.012))
    return {"CameraWood": lk.finish("CameraWood", wood, smooth=False),
            "CameraBellows": lk.finish("CameraBellows", bellows, smooth=False),
            "CameraBrass": lk.finish("CameraBrass", brass)}


LADLE_GRIP = Vector((1.5, 1.9, -0.62))  # the handle's end, gripped in the right hand
LADLE_BOWL = Vector((1.5, 3.05, -0.84))
LADLE_R = 0.22  # a chuckwagon ladle, big enough to serve a whole crew


def ladle():
    """A cook's ladle held up in the right hand, its bowl at the top (rides the right arm)."""
    bm = bmesh.new()
    rim = LADLE_BOWL + Vector((0, 0.02, LADLE_R - 0.01))
    cylinder(bm, LADLE_GRIP, rim, 0.042, segments=8)
    ring_tube(bm, LADLE_GRIP - Vector((0, 0.07, 0)), (0, 1, 0), (0, 0, 1), 0.06, 0.022, n=12, m=6)  # the hanging hook
    bowl = bmesh.new()
    k = LADLE_R / 0.16
    lathe(bowl, [(0.0, -0.16 * k), (0.08 * k, -0.14 * k), (0.14 * k, -0.08 * k), (0.16 * k, 0.0), (0.145 * k, 0.0),
                 (0.125 * k, -0.07 * k), (0.07 * k, -0.122 * k), (0.0, -0.14 * k)], segments=20)
    turn_and_place(bowl, Matrix.Identity(3), LADLE_BOWL)
    return {"Ladle": lk.finish("Ladle", _merge(bm, bowl))}


def _merge(target, other):
    """Copy every face of `other` into `target` (both bmeshes); frees `other`."""
    mapping = {v: target.verts.new(v.co) for v in other.verts}
    for f in other.faces:
        target.faces.new([mapping[v] for v in f.verts])
    other.free()
    return target


BUILDERS = {"bowler": bowler, "hammer": hammer, "flat_hat": flat_hat, "straw_hat": straw_hat,
            "eyeshade": eyeshade, "hair": hair_cap, "hair_parted": hair_parted, "towel": bar_towel,
            "hair_bun": hair_bun, "hair_braid": hair_braid, "sunbonnet": sunbonnet, "mask": bandana_mask,
            "arm_bandana": arm_bandana, "bible": bible, "shotgun": shotgun, "conductor_cap": conductor_cap,
            "headband": headband, "scout_hair": scout_hair, "weaver_hair": weaver_hair, "lariat": lariat,
            "goggles": goggles, "miner_candle": miner_candle, "pickaxe": pickaxe,
            "top_hat": top_hat, "weeper": weeper, "kepi": kepi, "sombrero": sombrero, "fur_cap": fur_cap,
            "knit_cap": knit_cap, "newsboy_cap": newsboy_cap, "doctor_bag": doctor_bag, "axe": axe,
            "shovel": shovel, "gold_pan": gold_pan, "camera": camera, "ladle": ladle}


def build(set_name):
    """Fresh objects for one prop set, in their own frame."""
    objs = BUILDERS[set_name]()
    for o in objs.values():
        bpy.context.scene.collection.objects.unlink(o)
    return objs
