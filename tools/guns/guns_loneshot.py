"""Lone Shot: a single-shot rolling-block pistol after the Remington Model 1871 Army (gunkit3).

Grip space as guns_pistols3: origin in the hand, +Y the muzzle, +Z up, the bore 0.32
above the hand. The outlines were measured off a side photo of a real 1871 Army at
about 0.134 stud to the inch, which keeps its long grip ending near z = -0.39.

The action: the breechblock and the hammer stand side by side in a slot between the
receiver's two side walls, each rocking on a big cross pin. The block's front face
closes the chamber behind the barrel ring; its ridged thumb spur (the rear sight
notched into its tip) rises right behind the ring, and the hammer's spur curls back
over the grip's hump.
"""
import math

import bmesh
from mathutils import Vector
from mathutils.geometry import tessellate_polygon

import gunkit3 as kit
from guns_pistols3 import slab, torus, washer

# Finer patterns for this gun's big flat receiver and long smooth grip: the stock
# CaseHard mottle and walnut grain are sized for smaller parts and read as camo
# blotches and stripes here.
# Muted too: the stock straw and violet patches turn tie-dye across a receiver this big.
kit.FINISHES["CaseHardFine"] = dict(kit.FINISHES["CaseHard"], mottle_scale=30.0,
                                    mottle=("343A48", "3C3850", "4A4436", "383E4A"))
kit.FINISHES["WalnutGripFine"] = dict(kit.FINISHES["WalnutGrip"], grain_scale=12.0)
kit.FINISHES["WalnutFine"] = dict(kit.FINISHES["Walnut"], grain_scale=11.0)

BORE_Z = 0.32
MUZZLE = 1.36
RING_FRONT = 0.457  # the receiver's front face, where the barrel screws in
BREECH = 0.297  # the barrel ring's rear face; the block closes against it
HALF_W = 0.064  # half the receiver's width
SLOT_HALF = 0.036  # half the slot between the side walls that holds block and hammer
SLOT_FLOOR = 0.12
SLOT_BACK = 0.02
BLOCK_PIN = (0.283, 0.202)
HAMMER_PIN = (0.125, 0.147)
BLOCK_ARC = 0.126  # the block's back is an arc round its pin; the hammer's nose clears it
FLOOR_SLOPE = 0.335  # the receiver's underside falls this much per stud toward the grip
ACTION = "Steel"  # block, hammer and trigger polished bright, as on the real gun
HAMMER_T = 0.054  # the hammer is slimmer than the block it locks
WALL_BACK = (SLOT_BACK, 0.167)  # where the side walls' top edge ends and the tang begins
TANG_END = (-0.098, 0.13)  # where the back of the tang's hump meets the walnut
CROWN = 0.026  # radius rounding the tang's top over: the hump is crowned, not a flat shelf
PIN_HEAD = 0.0068  # how far a cross pin's head stands off the face it sits on


def frame_floor(y):
    """Height of the receiver's underside at y."""
    return 0.187 - (RING_FRONT - y) * FLOOR_SLOPE


# The receiver's side profile: the barrel ring at the front, the side walls whose top
# edge falls diagonally from the ring to just behind the hammer, the tang rising over
# the grip into the hump and rounding down its blunt back, the tang's lower edge (where
# the walnut starts) curving forward to the underside, which slopes down to the grip.
FRAME = [(RING_FRONT, 0.187, "c"), (RING_FRONT, 0.366), (0.4545, 0.379), (0.446, 0.384, "c"), (0.312, 0.384, "c"),
         (0.302, 0.38), (BREECH, 0.37, "c"), (BREECH, 0.307, "c"), (*WALL_BACK, "c"), (-0.005, 0.168),
         (-0.03, 0.172), (-0.055, 0.177), (-0.072, 0.179), (-0.087, 0.176), (-0.096, 0.167), (-0.1, 0.154),
         (-0.1, 0.14), (*TANG_END, "c"), (-0.08, 0.125), (-0.05, 0.118), (-0.02, 0.11), (0.01, 0.098), (0.04, 0.083),
         (0.06, 0.068), (0.068, 0.058, "c")]

# The block and hammer as single side outlines; their spurs are slimmed by side cuts.
BLOCK = [(0.2955, 0.152, "c"), (0.2955, 0.352), (0.2935, 0.374), (0.2915, 0.394), (0.2885, 0.406), (0.282, 0.411),
         (0.274, 0.407), (0.27, 0.394), (0.265, 0.374), (0.257, 0.354), (0.248, 0.338)]
BLOCK += [(BLOCK_PIN[0] + BLOCK_ARC * math.cos(math.radians(a)), BLOCK_PIN[1] + BLOCK_ARC * math.sin(math.radians(a)))
          for a in (114, 126, 139, 152, 166, 180)]
BLOCK += [(0.162, 0.175), (0.176, 0.152, "c")]
BLOCK_SPUR_BACK = [(0.274, 0.407), (0.27, 0.394), (0.265, 0.374), (0.259, 0.358)]
HAMMER = [(0.153, 0.125, "c"), (0.153, 0.24), (0.155, 0.262), (0.152, 0.277), (0.143, 0.285), (0.125, 0.288),
          (0.106, 0.288), (0.091, 0.291), (0.079, 0.298), (0.068, 0.309), (0.058, 0.321), (0.048, 0.332),
          (0.038, 0.34), (0.028, 0.344), (0.02, 0.341), (0.019, 0.333), (0.026, 0.325), (0.035, 0.315),
          (0.043, 0.302), (0.049, 0.288), (0.051, 0.275), (0.046, 0.258), (0.039, 0.238), (0.033, 0.212),
          (0.029, 0.182), (0.03, 0.155), (0.036, 0.135), (0.045, 0.125, "c")]
HAMMER_SPUR_TOP = [(0.068, 0.309), (0.058, 0.321), (0.048, 0.332), (0.038, 0.34), (0.028, 0.344)]

# Trigger guard (a bent strip) and trigger, as (y, z).
GUARD_LINE = [(0.418, 0.162), (0.428, 0.12), (0.434, 0.075), (0.432, 0.035), (0.42, 0.0), (0.398, -0.027),
              (0.365, -0.045), (0.325, -0.052), (0.285, -0.048), (0.252, -0.033), (0.232, -0.008), (0.223, 0.03),
              (0.225, 0.07), (0.232, 0.101)]
TRIGGER = [(0.324, 0.12, "c"), (0.319, 0.09), (0.303, 0.067), (0.291, 0.042), (0.286, 0.014), (0.289, -0.009),
           (0.298, -0.024), (0.294, -0.032), (0.284, -0.029), (0.273, -0.01), (0.269, 0.017), (0.272, 0.048),
           (0.279, 0.077), (0.284, 0.12, "c")]
FRONT_SIGHT = [(1.218, 0.362, "c"), (1.3, 0.362, "c"), (1.296, 0.372), (1.288, 0.382), (1.282, 0.398),
               (1.272, 0.41), (1.258, 0.414), (1.243, 0.41), (1.234, 0.396), (1.228, 0.381), (1.222, 0.371)]

# The grip as horizontal slices, its top hidden in the tang, down to the butt:
# (z, front y, back y, half width, squareness). Its back runs straight on from the
# tang's hump, dips into a hollow for the web of the hand, then bows out to the heel;
# the front is hollowed for the fingers. Flat-sided under the tang (and narrower than
# it), rounder and fuller down to the flared butt.
GRIP = [(0.152, 0.004, -0.093, 0.05, 3.4), (0.13, 0.014, -0.0965, 0.053, 3.3), (0.1, 0.04, -0.093, 0.056, 3.1),
        (0.065, 0.064, -0.087, 0.059, 3.0), (0.03, 0.057, -0.089, 0.062, 2.8),
        (-0.01, 0.044, -0.098, 0.065, 2.7), (-0.06, 0.033, -0.118, 0.068, 2.6), (-0.12, 0.027, -0.152, 0.071, 2.5),
        (-0.19, 0.025, -0.184, 0.074, 2.4), (-0.26, 0.028, -0.211, 0.076, 2.4), (-0.32, 0.036, -0.232, 0.078, 2.5),
        (-0.362, 0.046, -0.245, 0.079, 2.6)]
BUTT_ROUND = 0.028  # radius rounding the butt's bottom edge
BUTT_DOME = 0.003  # how far the butt's bottom bulges below that edge

# The short walnut forend under the barrel: (y, top z, bottom z, half width, squareness).
# Its top runs inside the barrel, so the wood wraps the barrel's lower half; the blunt
# nose rises into the barrel's underside.
FOREND = [(0.4585, 0.335, 0.181, 0.061, 2.6), (0.52, 0.335, 0.186, 0.0605, 2.6), (0.62, 0.335, 0.196, 0.0595, 2.6),
          (0.72, 0.335, 0.207, 0.0585, 2.6), (0.81, 0.335, 0.219, 0.0575, 2.6), (0.88, 0.335, 0.229, 0.0565, 2.6),
          (0.93, 0.335, 0.237, 0.0555, 2.6), (0.955, 0.335, 0.244, 0.054, 2.6), (0.968, 0.335, 0.251, 0.052, 2.6),
          (0.977, 0.335, 0.262, 0.046, 2.5), (0.983, 0.335, 0.278, 0.036, 2.3), (0.986, 0.33, 0.298, 0.02, 2.1)]


# Shapes -----------------------------------------------------------------------------------

def _cr_rows(rows, t):
    """Catmull-Rom through rows of numbers at t in 0..1."""
    n = len(rows) - 1
    x = min(max(t, 0.0), 1.0) * n
    i = min(int(x), n - 1)
    u = x - i
    p0, p1, p2, p3 = rows[max(i - 1, 0)], rows[i], rows[i + 1], rows[min(i + 2, n)]
    return tuple(0.5 * (2 * b + (-a + c) * u + (2 * a - 5 * b + 4 * c - d) * u * u + (-a + 3 * b - 3 * c + d) * u ** 3)
                 for a, b, c, d in zip(p0, p1, p2, p3))


def bm_slice_grip(rows, rounding, dome, n=28, per=3, narrow=0.14):
    """A grip stacked from horizontal slices, so its side profile follows the measured
    front and back lines exactly and the butt stays level. Each slice is a superellipse
    a little narrower toward the front (an egg, as hands want). The top is a flat cap
    (it hides inside the receiver); the butt's edge is rounded over with radius
    `rounding` and its bottom bulges `dome` lower in the middle."""
    bm = bmesh.new()

    def ring(z, yf, yb, w, p):
        e = 2 / p
        yc, d = (yf + yb) / 2, (yf - yb) / 2
        out = []
        for i in range(n):
            th = 2 * math.pi * i / n
            cs, sn = math.cos(th), math.sin(th)
            y = yc + d * math.copysign(abs(cs) ** e, cs)
            x = w * math.copysign(abs(sn) ** e, sn) * (1 - narrow * max(cs, 0.0))
            out.append(bm.verts.new((x, y, z)))
        return out

    count = (len(rows) - 1) * per
    rings = [ring(*_cr_rows(rows, k / count)) for k in range(count + 1)]
    z, yf, yb, w, p = rows[-1]
    for a in (22, 45, 66, 82):
        inset = rounding * (1 - math.cos(math.radians(a)))
        rings.append(ring(z - rounding * math.sin(math.radians(a)), yf - inset, yb + inset, w - inset, p))
    for ra, rb in zip(rings, rings[1:]):
        for i in range(n):
            bm.faces.new((ra[i], ra[(i + 1) % n], rb[(i + 1) % n], rb[i]))
    top = bm.faces.new(rings[0])
    bmesh.ops.triangulate(bm, faces=[top])
    apex = bm.verts.new((0.0, (yf + yb) / 2, z - rounding - dome))
    for i in range(n):
        bm.faces.new((rings[-1][i], rings[-1][(i + 1) % n], apex))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def bm_frame(ctrl, crown_from, crown_to, sub=3):
    """The receiver: its side outline extruded across X, with a bevel weight on the
    outline edges from crown_from round to crown_to (the tang's top and the back of its
    hump), fading in over the first 0.04 so the crown grows out of the side walls
    instead of starting at a step."""
    pts = kit.spline(ctrl, sub=sub)

    def nearest(p):
        return min(range(len(pts)), key=lambda i: (pts[i][0] - p[0]) ** 2 + (pts[i][1] - p[1]) ** 2)

    i0, i1 = nearest(crown_from), nearest(crown_to)
    bm = bmesh.new()
    weight = bm.edges.layers.float.new("bevel_weight_edge")
    right = [bm.verts.new((HALF_W, y, z)) for y, z in pts]
    left = [bm.verts.new((-HALF_W, y, z)) for y, z in pts]
    n = len(pts)
    for k in range(n):
        j = (k + 1) % n
        bm.faces.new((right[k], left[k], left[j], right[j]))
    for a, b, c in tessellate_polygon([[Vector((y, z, 0.0)) for y, z in pts]]):
        bm.faces.new((right[a], right[b], right[c]))
        bm.faces.new((left[c], left[b], left[a]))
    for k in range(i0, i1):
        y = (pts[k][0] + pts[k + 1][0]) / 2
        w = kit.smoothstep(crown_from[0], crown_from[0] - 0.04, y)
        for side in (right, left):
            bm.edges.get((side[k], side[k + 1]))[weight] = w
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def crown(obj, radius, segs=5):
    """Round the weighted edges over with `radius`; runs after the part's cuts and
    before the kit's own small bevel."""
    bev = obj.modifiers.new("Crown", "BEVEL")
    bev.limit_method = "WEIGHT"
    bev.width = radius
    bev.segments = segs
    bev.use_clamp_overlap = True
    return bev


def forend_stations(rows):
    """Loft stations for a part running +Y (the kit's 'up' side then points down)."""
    out = []
    for y, top, bot, w, p in rows:
        zc = (top + bot) / 2
        out.append(((0, y, zc), w, zc - bot, top - zc, p))
    return out


def groove_cutters(edge, count, size=(0.07, 0.006, 0.0028), span=(0.12, 0.88)):
    """Thin boxes straddling an open edge line of (y, z), each turned square to the edge:
    cut from a part they leave fine ridges, as on a thumb spur."""
    pts = [Vector((0.0, y, z)) for y, z in edge]
    lengths = [0.0]
    for a, b in zip(pts, pts[1:]):
        lengths.append(lengths[-1] + (b - a).length)
    total = lengths[-1]
    cutters = []
    for k in range(count):
        s = total * (span[0] + (span[1] - span[0]) * k / max(count - 1, 1))
        i = max(j for j in range(len(lengths) - 1) if lengths[j] <= s)
        u = (s - lengths[i]) / (lengths[i + 1] - lengths[i])
        p = pts[i].lerp(pts[i + 1], u)
        tan = (pts[i + 1] - pts[i]).normalized()
        # Turn about X so the box's Z (the groove's width) runs along the edge and its Y
        # (the groove's depth) goes square into the part.
        angle = math.degrees(math.atan2(-tan.y, tan.z))
        cutters.append(kit.bm_box(tuple(p), size, rot=(angle, 0, 0)))
    return cutters


def side_trim(y0, y1, z0, keep):
    """Two boxes taking everything farther than `keep` from the centre plane, between
    y0 and y1 and above z0: slims a spur, leaving a shoulder where it starts."""
    return [kit.bm_box((sx * (keep + 0.05), (y0 + y1) / 2, z0 + 0.1), (0.1, y1 - y0, 0.2)) for sx in (1, -1)]


def dogbone_pts(a, b, r_end, r_waist, r_mid, steps=10):
    """A pin-retaining plate's outline: round lobes on two pins, waisted between them,
    swelling again round a middle screw."""
    pa, pb = Vector(a), Vector(b)
    axis = (pb - pa).normalized()
    nrm = Vector((-axis.y, axis.x))
    length = (pb - pa).length

    def radius(t):
        end = r_end if t < 0.25 or t > 0.75 else r_mid
        return r_waist + (end - r_waist) * (0.5 + 0.5 * math.cos(4 * math.pi * t))

    out = []
    for k in range(steps + 1):  # round the far lobe
        th = -math.pi / 2 + math.pi * k / steps
        out.append(pb + (axis * math.cos(th) + nrm * math.sin(th)) * r_end)
    for k in range(1, 2 * steps):  # along the upper edge, back toward a
        t = 1 - k / (2 * steps)
        out.append(pa + axis * length * t + nrm * radius(t))
    for k in range(steps + 1):  # round the near lobe
        th = math.pi / 2 + math.pi * k / steps
        out.append(pa + (axis * math.cos(th) + nrm * math.sin(th)) * r_end)
    for k in range(1, 2 * steps):  # along the lower edge, out toward b
        t = k / (2 * steps)
        out.append(pa + axis * length * t - nrm * radius(t))
    return [(p.x, p.y) for p in out]


def pin_head(g, name, role, yz, r, x, side, gap=True):
    """A cross pin's polished head standing on a side face at x (side +1 right, -1
    left); with `gap`, a dark ring round it where it passes into the receiver."""
    g.lathe(name, role, [(0.0, 0.0), (r, 0.0), (r, 0.0025), (r - 0.0032, 0.006), (0.0, PIN_HEAD)],
            (x, yz[0], yz[1]), (side, 0, 0), seg=24, bevel=0)
    if gap:
        washer(g, name + "Gap", "Dark", (x + side * 0.0006, yz[0], yz[1]), (1, 0, 0), r - 0.001, r + 0.0035, 0.0012,
               seg=24)


# The gun -----------------------------------------------------------------------------------

def lone_shot(g):
    """Common: the Remington Model 1871 Army rolling-block pistol. A long round blued
    barrel screwed into a compact case-hardened receiver; the breechblock and hammer
    side by side on their big cross pins; a short walnut forend; the trigger well
    forward in its round guard; the long hump-backed walnut grip."""
    z = BORE_Z
    # Barrel: tapered round, a crowned .50 bore, the blade front sight near the muzzle.
    g.barrel("Barrel", "Blued", RING_FRONT - 0.006, MUZZLE, 0.054, z, bore=0.6, taper=0.051, seg=32)
    slab(g, "FrontSight", "Blued", FRONT_SIGHT, 0.016, bevel=0.003)

    # Receiver: one solid, the slot between its side walls and the ring's top chamfers cut away.
    frame = g.part("Frame", "CaseHardFine", bm_frame(FRAME, WALL_BACK, TANG_END), bevel=0.007, segs=3)
    slot_len = BREECH - 0.0005 - SLOT_BACK
    chamfer = 0.024  # half the cutter's side: takes 0.034 off each top corner of the ring
    g.cut(frame,
          kit.bm_box((0, SLOT_BACK + slot_len / 2, SLOT_FLOOR + 0.15), (2 * SLOT_HALF, slot_len, 0.3)),
          *[kit.bm_box((sx * HALF_W, (BREECH + RING_FRONT) / 2 + 0.01, 0.384), (2 * chamfer, 0.2, 2 * chamfer),
                       rot=(0, 45, 0)) for sx in (1, -1)])
    crown(frame, CROWN)

    # The breechblock: its back an arc round its pin; the thumb spur slimmed, ridged on
    # its back, the rear sight notched into its tip.
    block = slab(g, "Block", ACTION, BLOCK, 2 * SLOT_HALF - 0.002, bevel=0.006, segs=3)
    g.cut(block, *side_trim(0.24, 0.31, 0.356, 0.019),
          kit.bm_box((0, 0.282, 0.4125), (0.011, 0.06, 0.011), rot=(0, 45, 0)),
          *groove_cutters(BLOCK_SPUR_BACK, 5))

    # The hammer at rest behind the block, its spur slimmed and curling back over the hump.
    hammer = slab(g, "Hammer", ACTION, HAMMER, HAMMER_T, bevel=0.008, segs=3)
    g.cut(hammer, *side_trim(-0.05, 0.1, 0.298, 0.022), *groove_cutters(HAMMER_SPUR_TOP, 6))

    # The two cross pins: plain polished heads on the right; on the left a retaining
    # plate links them, held by a screw between.
    plate_t = 0.0035
    for name, pin, r in (("BlockPin", BLOCK_PIN, 0.025), ("HammerPin", HAMMER_PIN, 0.023)):
        pin_head(g, name + "R", "Steel", pin, r, HALF_W - 0.0005, 1)
        pin_head(g, name + "L", "Steel", pin, r, -HALF_W - plate_t + 0.0005, -1, gap=False)
    plate = dogbone_pts(HAMMER_PIN, BLOCK_PIN, 0.031, 0.015, 0.02)
    g.part("PinPlate", "CaseHardFine", kit.bm_extrude(plate, plate_t, -HALF_W - plate_t / 2 + 0.0002), bevel=0.0012,
           segs=1)
    mid = ((BLOCK_PIN[0] + HAMMER_PIN[0]) / 2, (BLOCK_PIN[1] + HAMMER_PIN[1]) / 2)
    g.screw("PlateScrew", (-HALF_W - 0.003, mid[0], mid[1]), r=0.012, role="Blued", side=-1)
    g.screw("FrontScrew", (HALF_W - 0.0005, 0.4, 0.207), r=0.014, role="Blued", mirror=True)
    g.screw("LowerScrew", (HALF_W - 0.0005, 0.172, 0.118), r=0.013, role="Blued", mirror=True)

    # Trigger plate under the receiver, the guard bent from a strip, the trigger.
    # The plate runs on into the grip, narrow enough that its end stays inside the wood.
    plate_line = [(y, frame_floor(y) - 0.0075) for y in (0.449, 0.35, 0.25, 0.15, 0.05)]
    g.band("TriggerPlate", "Blued", plate_line, 0.017, 0.06, sub=1, bevel=0.004)
    g.band("Guard", "Blued", GUARD_LINE, 0.017, 0.038, bevel=0.006)
    slab(g, "Trigger", ACTION, TRIGGER, 0.024, bevel=0.005)

    # Forend: walnut wrapping the barrel's underside, held by a screw through escutcheons.
    g.loft("Forend", "WalnutFine", forend_stations(FOREND), n=26, per=3, bevel=0.0, smooth=50)
    fy, fz = 0.78, 0.252
    for sx in (1, -1):
        washer(g, f"ForendEsc{'R' if sx > 0 else 'L'}", "Blued", (sx * 0.0565, fy, fz), (1, 0, 0), 0.0, 0.017, 0.004,
               seg=20)
    g.screw("ForendScrew", (0.0585, fy, fz), r=0.011, role="Steel", mirror=True)

    # The grip: walnut, its top inlet under the tang's hump, flaring to a broad butt
    # with a lanyard ring.
    g.part("Grip", "WalnutGripFine", bm_slice_grip(GRIP, BUTT_ROUND, BUTT_DOME), bevel=0, smooth=60)
    butt_y, butt_z = -0.1, GRIP[-1][0] - BUTT_ROUND - BUTT_DOME  # the domed butt's lowest point
    washer(g, "LanyardPlate", "Blued", (0, butt_y, butt_z), (0, 0, 1), 0.0, 0.016, 0.004, seg=20)
    g.cyl("LanyardStud", "Blued", (0, butt_y, butt_z), (0, butt_y, butt_z - 0.024), 0.0085, seg=12, bevel=0.002)
    torus(g, "LanyardRing", "Blued", (0, butt_y, butt_z - 0.044), (1, 0, 0), 0.022, 0.0048)


GUNS = [dict(key="LoneShot", name="Lone Shot", cls="Pistol", rarity="Common",
             look="Rolling-block single shot: long blued barrel, case-hardened action, hump-backed walnut grip",
             build=lone_shot)]
