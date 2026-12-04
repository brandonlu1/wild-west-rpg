"""Shotguns, round 3: frontier scatterguns, detailed and polished (gunkit3).

Long-gun grip space (tools/animations/weapons/longguns.py): the right hand at the
origin on the stock's wrist (Coachwhip: on its pistol grip), the butt 0.8 behind,
the sights about 0.22 above the hand, the forend from 0.55 to 1.25 ahead (the left
hand at 0.62), the loading gate or port on the right of the action.
"""
import math

from mathutils import Vector

import gunkit3 as kit
from guns_long3 import entry, messenger_gun
from guns_pistols3 import star_pts

OCT = math.cos(math.pi / 8)  # an octagon's flat-to-corner ratio


# Helpers built from the kit ----------------------------------------------------------

def fwd_loft(g, name, role, rows, n=18, per=3, **kw):
    """A part lofted toward the muzzle. Rows are (y, z top, z bottom, half width, squareness).
    (The kit's loft puts 'top' on the tangent x side, which is -Z for a part running +Y.)"""
    stations = []
    for y, top, bot, w, p in rows:
        c = (top + bot) / 2
        stations.append(((0, y, c), w, c - bot, top - c, p))
    kw.setdefault("bevel", 0.0)
    kw.setdefault("smooth", 50)
    return g.loft(name, role, stations, n=n, per=per, **kw)


def ring(g, name, role, y, r, z, w=0.03, lip=0.004, x=0.0, hole=0.0, seg=28):
    """A band round a barrel, chamfered both edges; `hole` leaves its middle open."""
    loop = [(hole, 0.0), (r - lip, 0.0), (r, lip), (r, w - lip), (r - lip, w), (hole, w)]
    if hole <= 0:
        loop = [(0.0, 0.0)] + loop[1:-1] + [(0.0, w)]
    return g.lathe(name, role, loop, (x, y, z), seg=seg, bevel=0)


def stacked_band(g, name, role, y, z_top, z_bot, w, length=0.04):
    """A band clamping a barrel over a magazine tube (or a side-by-side pair)."""
    rows = [(y, z_top, z_bot, w, 2.8), (y + length, z_top, z_bot, w, 2.8)]
    return fwd_loft(g, name, role, rows, n=28, per=1, bevel=0.004, segs=2, smooth=30)


def trigger(g, name, role, y, top, drop=0.075, t=0.024):
    g.outline(name, role, [(y, top + 0.01), (y + 0.006, top - drop * 0.5), (y - 0.008, top - drop),
                           (y - 0.024, top - drop + 0.006), (y - 0.016, top - drop * 0.5), (y - 0.018, top + 0.01)],
              t, bevel=0.004)


def strapped_grip(g, wood, strap, path, widths, back, front, strap_w=0.6):
    """A lofted pistol grip with metal straps down its back and front edges."""
    g.grip("Grip", wood, path, widths, back, front)
    pts = [Vector((0, y, z)) for y, z in path]
    for name, depths, sign in (("BackStrap", back, 1), ("FrontStrap", front, -1)):
        stations = []
        for i, p in enumerate(pts):
            a, b = pts[max(i - 1, 0)], pts[min(i + 1, len(pts) - 1)]
            up = (b - a).normalized().cross(Vector((1, 0, 0))).normalized()
            c = p + up * sign * (depths[i] - 0.006)
            stations.append(((c.x, c.y, c.z), widths[i] * strap_w, 0.016, 0.016, 2.6))
        g.loft(name, strap, stations, n=16, per=3, bevel=0.0, smooth=50)


def grip_cap(g, name, role, path, widths, back, front, length=0.022, dome=True):
    """A metal cap closing the end of a lofted grip (domed: a pommel)."""
    (y0, z0), (y1, z1) = path[-2], path[-1]
    d = Vector((0, y1 - y0, z1 - z0)).normalized()
    end = Vector((0, y1, z1))
    w, b, f = widths[-1] + 0.004, back[-1] + 0.004, front[-1] + 0.004
    stations = [(tuple(end - d * 0.006), w, b, f, 2.6), (tuple(end + d * length * 0.5), w, b, f, 2.6)]
    if dome:
        stations.append((tuple(end + d * length), w * 0.55, b * 0.55, f * 0.55, 2.2))
    g.loft(name, role, stations, n=24, per=2, bevel=0.003, segs=2, smooth=50)


def pistol_stock(g, name, role, wy, by, top, heel, toe, belly, grip, w_wrist=0.045, w_butt=0.07,
                 plate=None, plate_t=0.018, p=2.3):
    """A buttstock whose belly swells down toward a pistol grip and sweeps back up behind
    it. `grip` = (y, drop, front fall-off, back fall-off); the kit's stock() drops a
    symmetric knob. The raked grip itself is a separate loft (pistol_grip)."""
    grip_y, drop, front, back = grip
    stations = []
    for s in (0.0, 0.04, 0.08, 0.12, 0.16, 0.21, 0.27, 0.35, 0.46, 0.6, 0.75, 0.88, 1.0):
        y = wy + (by - wy) * s
        hi = top + (heel - top) * (s ** 0.8)
        lo = belly + (toe - belly) * (s ** 1.6)
        u = y - grip_y
        lo -= drop * math.exp(-(u / (front if u > 0 else back)) ** 2)
        c = (hi + lo) / 2
        w = w_wrist + (w_butt - w_wrist) * min(1.0, s * 1.4)
        stations.append(((0, y, c), w, hi - c, c - lo, p))
    obj = g.loft(name, role, stations, n=24, per=3, bevel=0.0, smooth=50)
    if plate:
        c, w, up, down = stations[-1][0], stations[-1][1], stations[-1][2], stations[-1][3]
        g.loft(name + "Plate", plate, [((0, by + 0.002, c[2]), w + 0.004, up + 0.004, down + 0.004, p),
                                       ((0, by - plate_t, c[2]), w + 0.004, up + 0.004, down + 0.004, p)],
               n=24, per=1, bevel=0.004, segs=2)
    return obj


def pistol_grip(g, name, role, path, w, back, front, cap=None):
    """A raked pistol grip lofted down from inside the wrist, with an optional grip cap."""
    n = len(path)
    widths, backs, fronts = [w] * n, [back] * n, [front] * n
    g.grip(name, role, path, widths, backs, fronts)
    if cap:
        grip_cap(g, name + "Cap", cap, path, widths, backs, fronts, length=0.014, dome=False)


def centre_points(ctrl, t0, t1, count, sub=8):
    """Points spaced evenly by arc length between fractions t0..t1 of a smoothed centre line."""
    line = [Vector(p) for p in kit.spline(ctrl, closed=False, sub=sub)]
    lengths = [(b - a).length for a, b in zip(line, line[1:])]
    total = sum(lengths)
    out = []
    for k in range(count):
        s = (t0 + (t1 - t0) * k / (count - 1)) * total
        acc = 0.0
        for i, seg_len in enumerate(lengths):
            if acc + seg_len >= s or i == len(lengths) - 1:
                u = min(max((s - acc) / seg_len, 0.0), 1.0) if seg_len > 0 else 0.0
                p = line[i].lerp(line[i + 1], u)
                out.append((p.x, p.y))
                break
            acc += seg_len
    return out


def leather_wrap(g, name, ctrl, t0, t1, r, turns=14):
    """Leather wound round part of a lever loop: a swept tube with a ridge per turn."""
    pts = centre_points(ctrl, t0, t1, turns * 2 + 1)
    radii = [r if k % 2 == 0 else r * 0.86 for k in range(len(pts))]
    g.sweep(name, "Leather", [(0, y, z) for y, z in pts], radii, seg=12)


def ridged_slide(g, name, role, y0, y1, r, z, grooves=11, depth=0.0065, squash=0.86):
    """A pump's wooden slide: a turned grip ringed with grooves, a little oval in section."""
    length = y1 - y0
    prof = [(0.0, 0.0), (r - 0.014, 0.0), (r - 0.002, 0.018), (r, 0.03)]
    start, end = 0.06, length - 0.06
    pitch = (end - start) / grooves
    for k in range(grooves):
        a = start + k * pitch
        gw = pitch * 0.42
        prof += [(r, a), (r - depth, a + gw * 0.3), (r - depth, a + gw * 0.7), (r, a + gw)]
    prof += [(r, length - 0.03), (r - 0.003, length - 0.015), (r - 0.016, length), (0.0, length)]
    bm = kit.bm_lathe(prof, (0, y0, z), seg=24)
    for v in bm.verts:
        v.co.z = z + (v.co.z - z) * squash
    return g.part(name, role, bm, bevel=0, smooth=30)


def horse_head(cy, cz, s):
    """A horse's head and neck in profile, facing the muzzle: ears, a long face, a
    rounded muzzle, the jowl, a maned neck. A raised relief outline."""
    shape = [(0.0, 0.62, "c"), (0.07, 0.44), (0.18, 0.38), (0.46, 0.2), (0.74, 0.03), (0.84, -0.06), (0.8, -0.16),
             (0.66, -0.17), (0.48, -0.1), (0.3, -0.16), (0.16, -0.1), (0.15, -0.24), (0.13, -0.5),
             (0.1, -0.7, "c"), (-0.4, -0.7, "c"), (-0.34, -0.42), (-0.26, -0.08), (-0.15, 0.24), (-0.07, 0.4),
             (-0.05, 0.5)]
    return [(cy + u * s, cz + v * s) + tuple(rest) for u, v, *rest in shape]


def side_hammers(g, role, z, pivot_y, nose, x, t=0.026, s=1.0, mirror=True):
    """Side-lock hammers (a pair when mirrored): a slim neck rising from the tumbler and
    curling forward onto the striker at `nose`, a spur sweeping back and up for the
    thumb. `s` scales the hammer about its tumbler."""
    py = pivot_y
    ny, nz = nose
    top = (py + 0.045 * s, z + 0.072 * s)
    neck = [(py, z - 0.05 * s), (py + 0.005 * s, z), (py + 0.018 * s, z + 0.045 * s), top,
            ((top[0] + ny - 0.025 * s) / 2, z + 0.08 * s), (ny - 0.025 * s, z + 0.07 * s), (ny, nz)]
    g.band("Hammer", role, neck, 0.03 * s, t, x=x, sub=3, bevel=0.004, mirror=mirror)
    spur = [top, (py + 0.025 * s, z + 0.095 * s), (py - 0.005 * s, z + 0.125 * s), (py - 0.03 * s, z + 0.142 * s)]
    g.band("HammerSpur", role, spur, 0.02 * s, t, x=x, sub=3, bevel=0.004, mirror=mirror)
    g.box("HammerPad", role, (x, py - 0.03 * s, z + 0.145 * s), (t + 0.008, 0.03 * s, 0.012 * s), rot=(-34, 0, 0),
          bevel=0.004, mirror=mirror)
    g.box("HammerNose", role, (x, ny - 0.004 * s, nz - 0.006 * s), (t, 0.024 * s, 0.02 * s), bevel=0.004,
          mirror=mirror)


def merged(g, name, role, bms, **kw):
    """Many small solids as one part (fewer objects in game, and the hero camera
    centres on part bounds, so a swarm of tiny parts would pull it off the gun)."""
    kw.setdefault("bevel", 0)
    return g.part(name, role, kit.bm_merge(*bms), **kw)


def both_sides(points):
    """A 3D polyline on the right side and its mirror on the left."""
    return [points, [(-x, y, z) for x, y, z in points]]


# Coachwhip -------------------------------------------------------------------------------

def coachwhip(g):
    """The sawed-off double: short side-by-side barrels with fences at the breech, a
    brass action with engraved lock plates, two engraved hammers, and a bird's-head
    stag grip with brass straps where the stock used to be."""
    z = 0.22
    bx, br = 0.046, 0.046
    breech, muzzle = 0.4, 1.16
    for side, x in (("R", bx), ("L", -bx)):
        g.barrel("Barrel" + side, "Blued", breech, muzzle, br, z, x=x, crown=0.008)
        # Fences: domed shoulders on the standing breech behind each barrel.
        g.lathe("Fence" + side, "Brass", [(0.0, 0.0), (0.05, 0.0), (0.049, -0.014), (0.04, -0.036), (0.022, -0.052),
                                         (0.0, -0.057)], (x, breech + 0.002, z), seg=22, bevel=0)
    g.box("Rib", "Blued", (0, (breech + muzzle) / 2 - 0.01, z + 0.04), (0.03, muzzle - breech - 0.04, 0.018), bevel=0.005)
    g.box("UnderRib", "Blued", (0, (breech + muzzle) / 2, z - 0.04), (0.03, muzzle - breech - 0.06, 0.018),
          bevel=0.005)
    g.sphere("Bead", "Brass", (0, muzzle - 0.05, z + 0.054), 0.01)
    stacked_band(g, "MuzzleBand", "Brass", muzzle - 0.075, z + 0.052, z - 0.052, 0.097, length=0.04)
    # Splinter forend under the barrels, a brass tip.
    fwd_loft(g, "Forend", "Walnut", [(breech + 0.04, z - 0.03, z - 0.105, 0.07, 2.4),
                                     (0.66, z - 0.03, z - 0.11, 0.068, 2.4),
                                     (0.82, z - 0.035, z - 0.09, 0.056, 2.4)])
    fwd_loft(g, "ForendTip", "Brass", [(0.82, z - 0.033, z - 0.093, 0.058, 2.4), (0.845, z - 0.035, z - 0.088, 0.052, 2.4)],
             n=18, per=1, bevel=0.003)
    # The action: a low top strap behind the fences, the bar forward under the barrels.
    g.outline("Action", "Brass", [
        (breech, z + 0.03, "c"), (breech, z - 0.02, "c"), (breech + 0.065, z - 0.03), (breech + 0.078, z - 0.085),
        (breech + 0.05, z - 0.135), (breech - 0.01, z - 0.148), (0.1, z - 0.148), (0.04, z - 0.13), (0.01, z - 0.08),
        (0.0, z - 0.02), (0.0, z + 0.03, "c")], 0.17, bevel=0.012, segs=3)
    g.outline("LockPlate", "GoldEngraved", [
        (0.372, z + 0.004), (0.378, z - 0.06), (0.34, z - 0.112), (0.14, z - 0.122), (0.04, z - 0.105),
        (0.012, z - 0.06), (0.03, z - 0.02), (0.12, z + 0.006), (0.3, z + 0.02)], 0.012, x=0.088, bevel=0.004,
        mirror=True)
    for i, (y, zz) in enumerate(((0.31, z - 0.075), (0.07, z - 0.07))):
        g.screw(f"LockScrew{i}", (0.095, y, zz), r=0.011, role="Blued", mirror=True)
    side_hammers(g, "NickelEngraved", z, pivot_y=0.235, nose=(breech - 0.06, z + 0.045), x=0.064)
    g.screw("Tumbler", (0.095, 0.235, z - 0.035), r=0.019, role="Blued", mirror=True)
    g.screw("HingePin", (0.087, breech + 0.045, z - 0.1), r=0.019, role="Blued", mirror=True)
    g.outline("TopLever", "Blued", [(0.31, z + 0.026), (0.31, z + 0.042), (0.14, z + 0.046), (0.05, z + 0.052),
                                    (0.02, z + 0.044, "c"), (0.04, z + 0.026, "c")], 0.03, bevel=0.005)
    # Bird's-head grip: stag panels between brass straps, curling back into a brass pommel.
    path = [(0.04, z - 0.03), (-0.008, z - 0.1), (-0.04, z - 0.19), (-0.066, z - 0.28), (-0.098, z - 0.355),
            (-0.15, z - 0.405), (-0.205, z - 0.418)]
    widths = [0.076, 0.058, 0.047, 0.045, 0.048, 0.05, 0.044]
    back = [0.075, 0.06, 0.05, 0.05, 0.052, 0.048, 0.036]
    front = [0.068, 0.056, 0.048, 0.05, 0.056, 0.052, 0.04]
    strapped_grip(g, "Stag", "Brass", path, widths, back, front, strap_w=0.55)
    grip_cap(g, "Pommel", "Brass", path, widths, back, front, length=0.03)
    g.screw("GripScrew", (0.047, path[3][0] + 0.004, path[3][1]), r=0.013, role="Brass", mirror=True)
    g.band("Guard", "Brass", [(0.29, z - 0.148), (0.22, z - 0.172), (0.16, z - 0.22), (0.09, z - 0.24),
                              (0.035, z - 0.225), (0.01, z - 0.19), (0.008, z - 0.15)], 0.022, 0.045, bevel=0.006, sub=3)
    for i, y in enumerate((0.185, 0.125)):
        trigger(g, f"Trigger{i}", "Blued", y, z - 0.148, drop=0.07)


# Homestead Pump --------------------------------------------------------------------------

def homestead_pump(g):
    """The hammer pump: a flat-sided receiver with the hammer behind the bolt and the
    ejection port on the right, a ringed walnut slide on the magazine tube, and a
    pistol-grip stock."""
    z = 0.22
    zm = z - 0.088
    front = 0.48
    g.barrel("Barrel", "BluedWorn", front - 0.01, 2.3, 0.042, z, crown=0.01)
    g.sphere("Bead", "Brass", (0, 2.25, z + 0.046), 0.011)
    g.cyl("Magazine", "Blued", (0, front - 0.03, zm), (0, 1.98, zm), 0.03, seg=18, bevel=0.003)
    g.lathe("MagCap", "Blued", [(0.0, 0.0), (0.033, 0.0), (0.034, 0.008), (0.034, 0.04), (0.028, 0.05), (0.0, 0.052)],
            (0, 1.98, zm), seg=18, bevel=0)
    stacked_band(g, "MagBand", "Blued", 1.9, z + 0.049, zm - 0.036, 0.05, length=0.045)
    g.screw("MagBandScrew", (0.05, 1.922, (z + zm) / 2), r=0.009, mirror=True)
    # The slide and its steel sleeve; the action bar runs back into the receiver on the left.
    ridged_slide(g, "Slide", "Walnut", 0.56, 1.1, 0.06, zm)
    g.cyl("SlideSleeve", "Blued", (0, front - 0.02, zm), (0, 0.575, zm), 0.037, seg=18, bevel=0.003)
    g.box("ActionBar", "Blued", (-0.04, 0.5, zm + 0.008), (0.008, 0.16, 0.018), bevel=0.002)
    rcv = g.outline("Receiver", "BluedWorn", [
        (front, z + 0.046, "c"), (front, z - 0.15, "c"), (front - 0.03, z - 0.168), (0.17, z - 0.168),
        (0.13, z - 0.158, "c"), (0.03, z - 0.158, "c"), (0.0, z - 0.12), (-0.012, z - 0.04), (0.0, z + 0.02),
        (0.035, z + 0.044), (0.09, z + 0.046, "c")], 0.105, bevel=0.01, segs=3)
    # Ejection port on the right, the polished bolt showing through it.
    g.cut(rcv, kit.bm_box((0.06, 0.33, z + 0.012), (0.05, 0.2, 0.05)),
          kit.bm_box((0.0, 0.25, z - 0.16), (0.05, 0.16, 0.03)))
    g.box("Bolt", "Steel", (0.039, 0.33, z + 0.012), (0.012, 0.198, 0.048), bevel=0.003)
    g.box("Extractor", "Blued", (0.046, 0.41, z + 0.012), (0.006, 0.03, 0.012), bevel=0.001)
    g.box("BoltTop", "Steel", (0, 0.24, z + 0.048), (0.04, 0.3, 0.008), bevel=0.003)
    g.box("Carrier", "Steel", (0.0, 0.25, z - 0.154), (0.048, 0.156, 0.01), bevel=0.002)
    g.outline("Hammer", "CaseHard", [(0.07, z - 0.01), (0.06, z + 0.04), (0.035, z + 0.07), (-0.01, z + 0.09),
                                     (-0.038, z + 0.098, "c"), (-0.048, z + 0.082, "c"), (-0.012, z + 0.06),
                                     (0.01, z + 0.03), (0.02, z - 0.02)], 0.032, bevel=0.005)
    g.box("HammerPad", "CaseHard", (0, -0.03, z + 0.092), (0.04, 0.03, 0.012), rot=(-20, 0, 0), bevel=0.004)
    g.screw("TakedownScrew", (0.053, front - 0.05, z - 0.1), r=0.017, mirror=True)
    for i, (y, zz) in enumerate(((0.12, z - 0.12), (0.43, z - 0.02))):
        g.screw(f"Screw{i}", (0.053, y, zz), r=0.011, mirror=True)
    g.band("Guard", "Blued", [(0.3, z - 0.165), (0.24, z - 0.19), (0.17, z - 0.235), (0.09, z - 0.245),
                              (0.03, z - 0.22), (0.0, z - 0.18), (-0.01, z - 0.15)], 0.022, 0.042, bevel=0.006, sub=3)
    trigger(g, "Trigger", "Blued", 0.15, z - 0.165, drop=0.072)
    pistol_stock(g, "Stock", "Walnut", 0.02, -0.8, z + 0.022, z - 0.03, z - 0.39, z - 0.15, (-0.14, 0.07, 0.045, 0.1),
                 plate="Blued")
    pistol_grip(g, "PistolGrip", "Walnut", [(0.005, z - 0.07), (-0.035, z - 0.15), (-0.07, z - 0.235),
                                            (-0.095, z - 0.3)], 0.044, 0.058, 0.052, cap="Blued")


# Stampede --------------------------------------------------------------------------------

def stampede(g):
    """The lever shotgun: a tall case-hardened receiver whose rounded rolling block
    rises at the back with the hammer in it, a big nickel lever loop wrapped in
    leather, a magazine tube under a short barrel."""
    z = 0.22
    zm = z - 0.09
    front = 0.48
    g.barrel("Barrel", "Blued", front - 0.01, 1.8, 0.046, z, crown=0.01)
    g.sphere("Bead", "Brass", (0, 1.75, z + 0.05), 0.012)
    g.cyl("Magazine", "Blued", (0, front - 0.03, zm), (0, 1.58, zm), 0.034, seg=18, bevel=0.003)
    g.lathe("MagCap", "Blued", [(0.0, 0.0), (0.037, 0.0), (0.038, 0.01), (0.038, 0.034), (0.03, 0.046), (0.0, 0.048)],
            (0, 1.58, zm), seg=18, bevel=0)
    stacked_band(g, "MagBand", "Nickel", 1.5, z + 0.053, zm - 0.04, 0.054, length=0.045)
    fz_top, fz_bot = z - 0.02, zm - 0.06
    fwd_loft(g, "Forend", "Walnut", [(front + 0.02, fz_top, fz_bot, 0.058, 2.4), (0.9, fz_top, fz_bot - 0.004, 0.06, 2.4),
                                     (1.22, fz_top, fz_bot + 0.006, 0.056, 2.4)], n=18, per=2)
    fwd_loft(g, "ForendCap", "Nickel", [(1.22, fz_top + 0.002, fz_bot + 0.004, 0.059, 2.4),
                                       (1.26, fz_top + 0.002, fz_bot + 0.008, 0.056, 2.4)], n=18, per=1, bevel=0.004)
    # Receiver: flat sides, the top swelling into the rounded breech block at the back.
    g.outline("Receiver", "CaseHard", [
        (front, z + 0.052, "c"), (front, z - 0.15, "c"), (front - 0.03, z - 0.19), (front - 0.08, z - 0.2),
        (0.12, z - 0.2), (0.06, z - 0.18), (0.015, z - 0.13), (-0.008, z - 0.06), (0.0, z + 0.0), (0.03, z + 0.048),
        (0.09, z + 0.077), (0.18, z + 0.086), (0.3, z + 0.068), (0.4, z + 0.055)], 0.12, bevel=0.012, segs=3)
    g.outline("Gate", "Blued", [(0.4, z - 0.1), (0.4, z - 0.165), (0.26, z - 0.165), (0.235, z - 0.135),
                                (0.26, z - 0.1)], 0.01, x=0.062, bevel=0.003)
    # The rolling breech block showing along the top, the hammer spur out of its back.
    g.outline("Block", "Blued", [(0.4, z + 0.064), (0.3, z + 0.078), (0.18, z + 0.096), (0.09, z + 0.088),
                                 (0.03, z + 0.058), (0.004, z + 0.012), (0.03, z + 0.0), (0.1, z + 0.04),
                                 (0.2, z + 0.05), (0.4, z + 0.04)], 0.07, bevel=0.006)
    g.outline("Hammer", "CaseHard", [(0.07, z + 0.04), (0.06, z + 0.075), (0.02, z + 0.096), (-0.028, z + 0.104),
                                     (-0.04, z + 0.096, "c"), (-0.036, z + 0.082, "c"), (0.0, z + 0.07),
                                     (0.03, z + 0.04)], 0.03, bevel=0.005)
    g.screw("Pivot", (0.063, front - 0.045, z - 0.155), r=0.022, role="Blued", mirror=True)
    for i, (y, zz) in enumerate(((0.2, z + 0.02), (0.08, z - 0.1), (0.4, z - 0.04))):
        g.screw(f"Screw{i}", (0.063, y, zz), r=0.012, mirror=True)
    # Big-loop lever: room for a gloved hand, its grip wrapped in leather.
    lever = [(front - 0.04, z - 0.18), (0.32, z - 0.205), (0.16, z - 0.21), (0.1, z - 0.225), (0.075, z - 0.28),
             (0.066, z - 0.355), (0.02, z - 0.425), (-0.08, z - 0.458), (-0.18, z - 0.432), (-0.225, z - 0.36),
             (-0.205, z - 0.285), (-0.13, z - 0.228), (-0.04, z - 0.206)]
    g.band("Lever", "Nickel", lever, 0.028, 0.045, bevel=0.007)
    leather_wrap(g, "LeverWrap", lever, 0.39, 0.66, 0.031, turns=11)
    trigger(g, "Trigger", "Blued", 0.13, z - 0.2, drop=0.065)
    g.stock("Stock", "Walnut", 0.02, -0.8, z + 0.02, z - 0.03, z - 0.41, z - 0.2, w_wrist=0.046, w_butt=0.07,
            plate="Blued")


# Thunderwheel ----------------------------------------------------------------------------

def thunderwheel(g):
    """The revolving shotgun: a big five-shot cylinder in a case-hardened revolver
    frame, a loading lever under the octagon breech, walnut forend and stock, brass
    furniture and a spur trigger guard."""
    z = 0.22
    rc, at = 0.125, 0.56
    zc = z - rc * at
    cy0, cy1 = 0.1, 0.4
    nose = 0.5
    strap_top = zc + rc + 0.032
    g.cyl("Breech", "Blued", (0, nose - 0.02, z), (0, 0.86, z), 0.056 / OCT, seg=8, roll=math.pi / 8, bevel=0.006)
    g.barrel("Barrel", "Blued", 0.84, 2.25, 0.05, z, taper=0.046, crown=0.01, seg=24)
    ring(g, "BreechRing", "Blued", 0.85, 0.06, z, w=0.025)
    g.outline("FrontSight", "Brass", [(2.15, z + 0.04, "c"), (2.21, z + 0.04, "c"), (2.21, z + 0.068),
                                      (2.18, z + 0.076)], 0.014, bevel=0.003)
    # The kit's cylinder bores the chambers; its sphere-ended flute cutters cost ~3k
    # triangles here, so plain flutes are cut instead to keep the gun in budget.
    drum = g.revolver_cylinder("Cylinder", "Blued", cy0, cy1, rc, zc, shots=5, chamber_at=at, chamber_r=0.26,
                               fluted=False)
    length = cy1 - cy0
    flutes = []
    for k in range(5):
        a = math.pi / 2 + 2 * math.pi * k / 5 + math.pi / 5
        fx, fz = math.cos(a) * rc * 1.04, zc + math.sin(a) * rc * 1.04
        flutes.append(kit.bm_cyl((fx, cy0 + length * 0.2, fz), (fx, cy1 - length * 0.14, fz), rc * 0.17, seg=10))
    g.cut(drum, *flutes)
    g.cyl("Arbor", "Steel", (0, cy1, zc), (0, nose + 0.02, zc), 0.02, seg=14, bevel=0.002)
    g.cyl("ArborHead", "Blued", (0, nose, zc), (0, nose + 0.025, zc), 0.026, seg=16, bevel=0.003)
    # The frame: a barrel lug over the upper chambers so the lower chamber mouths show,
    # both straps narrower than the drum. The opening under the lug is cut, not drawn
    # into the outline: a notch there left a stray sliver in the cap triangulation.
    frame = g.outline("Frame", "CaseHard", [
        (nose, z + 0.065, "c"), (nose, zc - 0.03, "c"), (nose - 0.02, zc - 0.06), (cy1 + 0.03, zc - rc - 0.01),
        (cy1 + 0.005, zc - rc - 0.035, "c"), (0.1, zc - rc - 0.035), (0.04, zc - rc - 0.025), (0.005, zc - rc + 0.02),
        (-0.018, zc - 0.02), (-0.012, zc + 0.08), (0.025, strap_top - 0.012), (0.09, strap_top, "c"),
        (nose - 0.04, strap_top - 0.004), (nose - 0.012, z + 0.074)], 0.18, sub=2, bevel=0.012, segs=2)
    open_top, open_bot = zc - 0.035, zc - rc - 0.003
    strap_cuts = [kit.bm_box((0, (cy1 + nose + 0.01) / 2, (open_top + open_bot) / 2),
                             (0.4, nose + 0.01 - cy1 + 0.006, open_top - open_bot))]
    for sx in (1, -1):
        strap_cuts.append(kit.bm_box((sx * 0.1, (cy0 + cy1) / 2, zc + rc + 0.03), (0.1, cy1 - cy0 + 0.006, 0.07)))
        strap_cuts.append(kit.bm_box((sx * 0.1, (cy0 + 0.44) / 2, zc - rc - 0.03), (0.1, 0.44 - cy0, 0.07)))
    g.cut(frame, kit.bm_box((0, (cy0 + cy1) / 2, zc), (0.4, cy1 - cy0 + 0.006, 2 * rc + 0.006)),
          kit.bm_box((0, 0.03, strap_top), (0.05, 0.13, 0.09)),
          kit.bm_box((0, 0.3, strap_top + 0.002), (0.014, 0.34, 0.014)), *strap_cuts)
    g.lathe("RecoilShield", "CaseHard", [(0.0, 0.0), (rc - 0.004, 0.0), (rc + 0.002, 0.006), (rc + 0.002, 0.02),
                                         (0.0, 0.02)], (0, cy0 - 0.02, zc), seg=30, bevel=0)
    g.outline("Gate", "CaseHard", [(0.07, zc + 0.07), (0.07, zc - 0.04), (0.05, zc - 0.062), (0.02, zc - 0.045),
                                   (0.02, zc + 0.06), (0.045, zc + 0.08)], 0.012, x=0.092, bevel=0.004)
    for i, (y, zz) in enumerate(((nose - 0.03, z + 0.02), (0.045, zc + 0.11), (0.05, zc - rc + 0.005))):
        g.screw(f"FrameScrew{i}", (0.092, y, zz), r=0.012, mirror=True)
    g.outline("Hammer", "CaseHard", [
        (0.1, zc + 0.08), (0.09, strap_top + 0.01), (0.06, strap_top + 0.036), (0.0, strap_top + 0.062),
        (-0.05, strap_top + 0.074, "c"), (-0.068, strap_top + 0.058, "c"), (-0.022, strap_top + 0.026),
        (0.0, strap_top - 0.02), (0.03, zc + 0.08)], 0.046, bevel=0.006)
    g.box("HammerPad", "CaseHard", (0, -0.045, strap_top + 0.064), (0.058, 0.04, 0.02), rot=(-25, 0, 0), bevel=0.007)
    # Loading lever: a steel bar hinged in the lug, lying along the forend's top under
    # the barrel, its tip hooked down over the forend cap with a knob for the thumb.
    lz = z - 0.074
    lever = [(nose - 0.03, lz), (0.8, lz), (1.17, lz), (1.215, lz - 0.008), (1.245, lz - 0.03)]
    g.band("LoadLever", "Steel", lever, 0.046, 0.03, bevel=0.005)
    g.sphere("LeverKnob", "Steel", (0, 1.25, lz - 0.042), 0.019, seg=(14, 8))
    g.screw("LeverPivot", (0.092, nose - 0.022, lz + 0.01), r=0.013)
    fwd_loft(g, "Forend", "Walnut", [(nose + 0.03, lz - 0.02, z - 0.165, 0.052, 2.4),
                                     (0.9, lz - 0.02, z - 0.172, 0.056, 2.4),
                                     (1.2, lz - 0.02, z - 0.16, 0.05, 2.4)])
    fwd_loft(g, "ForendCap", "Brass", [(1.2, lz - 0.018, z - 0.162, 0.052, 2.4), (1.23, lz - 0.02, z - 0.155, 0.047, 2.4)],
             n=18, per=1, bevel=0.004)
    # Brass guard with a spur for the second finger.
    fb = zc - rc - 0.035
    g.band("Guard", "Brass", [(0.34, fb), (0.28, fb - 0.03), (0.21, fb - 0.075), (0.13, fb - 0.09), (0.06, fb - 0.075),
                              (0.02, fb - 0.04), (0.0, fb)], 0.026, 0.045, bevel=0.006, sub=3)
    g.band("GuardSpur", "Brass", [(0.05, fb - 0.08), (0.025, fb - 0.12), (-0.015, fb - 0.155), (-0.04, fb - 0.162)],
           0.026, 0.04, bevel=0.006, sub=3)
    trigger(g, "Trigger", "Blued", 0.18, fb, drop=0.07)
    g.stock("Stock", "Walnut", 0.0, -0.8, strap_top - 0.04, z - 0.01, z - 0.4, fb + 0.01, w_wrist=0.05, w_butt=0.072,
            plate="Brass")


# Punt Gun --------------------------------------------------------------------------------

def duck(g, name, y, base, s=1.0, role="Brass"):
    """A little brass duck riding the muzzle as the front sight."""
    bill = kit.bm_cyl((0, y + 0.032 * s, base + 0.038 * s), (0, y + 0.05 * s, base + 0.036 * s), 0.0065 * s,
                      0.004 * s, seg=10)
    # Flatten the bill: wide across, thin top to bottom.
    for v in bill.verts:
        v.co.x *= 1.4
        v.co.z = base + 0.037 * s + (v.co.z - (base + 0.037 * s)) * 0.55
    merged(g, name, role, [
        kit.bm_sphere((0, y, base + 0.016 * s), 0.03 * s, scale=(0.62, 1.0, 0.55), seg=(18, 10)),
        kit.bm_sphere((0, y + 0.024 * s, base + 0.04 * s), 0.0125 * s, seg=(14, 8)),
        kit.bm_cyl((0, y + 0.018 * s, base + 0.022 * s), (0, y + 0.023 * s, base + 0.036 * s), 0.008 * s, seg=10),
        bill,
        kit.bm_cyl((0, y - 0.024 * s, base + 0.02 * s), (0, y - 0.038 * s, base + 0.034 * s), 0.008 * s, 0.002 * s,
                   seg=10)])


def punt_gun(g):
    """The duck-boat cannon: an absurdly long, fat-bored iron barrel with brass bands,
    a swivel yoke on trunnions to ride a boat's pintle, a big percussion side-lock,
    a stubby walnut stock, and a brass duck for a front sight."""
    z = 0.22
    rb = 0.11
    r0, r1 = 0.098, 0.086
    y0, muzzle = 1.05, 4.05

    def barrel_r(y):
        return r0 + (r1 - r0) * (y - y0) / (muzzle - y0)

    g.cyl("Breech", "BluedEngraved", (0, 0.08, z), (0, y0, z), rb / OCT, (rb - 0.004) / OCT, seg=8, roll=math.pi / 8,
          bevel=0.01)
    g.barrel("Barrel", "Gunmetal", y0 - 0.02, muzzle, r0, z, bore=0.62, taper=r1, crown=0.016, seg=32)
    g.lathe("MuzzleRing", "Brass", [(r1 - 0.012, 0.0), (r1 + 0.008, 0.0), (r1 + 0.016, 0.014), (r1 + 0.016, 0.08),
                                    (r1 + 0.008, 0.1), (r1 - 0.012, 0.1)], (0, muzzle - 0.102, z), seg=32, bevel=0)
    ring(g, "BreechRing", "Brass", y0 - 0.03, rb + 0.012, z, w=0.06, lip=0.01, seg=32)
    for k, y in enumerate((2.0, 2.75, 3.4)):
        ring(g, f"Band{k}", "Brass", y, barrel_r(y) + 0.011, z, w=0.045, lip=0.006, seg=32)
    duck(g, "Duck", 3.8, z + barrel_r(3.8) - 0.004, s=1.6)
    top = z + rb
    g.outline("RearSight", "Brass", [(0.86, top - 0.005, "c"), (0.94, top - 0.005, "c"), (0.94, top + 0.03),
                                     (0.918, top + 0.032), (0.906, top + 0.018), (0.894, top + 0.018),
                                     (0.882, top + 0.032), (0.86, top + 0.03)], 0.06, sub=1, bevel=0.003)
    # The swivel yoke: trunnions in a brass collar, a forged fork, a pintle stem.
    yy = 1.65
    ring(g, "TrunnionCollar", "Brass", yy - 0.045, barrel_r(yy) + 0.012, z, w=0.09, lip=0.008, seg=32)
    g.cyl("Trunnion", "BlackIron", (-0.19, yy, z), (0.19, yy, z), 0.026, seg=16, bevel=0.003)
    arm = 0.165
    fork = [(arm, yy, z + 0.005), (arm, yy, z - 0.08), (arm - 0.028, yy, z - 0.142), (arm * 0.45, yy, z - 0.18),
            (0.0, yy, z - 0.188)]
    fork += [(-x, y, zz) for x, y, zz in reversed(fork[:-1])]
    g.sweep("Yoke", "BlackIron", fork, 0.022, seg=12)
    for side, x in (("R", arm), ("L", -arm)):
        g.lathe("YokeEye" + side, "BlackIron", [(0.0, -0.02), (0.04, -0.02), (0.044, -0.012), (0.044, 0.012),
                                                 (0.04, 0.02), (0.0, 0.02)], (x, yy, z), (1, 0, 0), seg=18, bevel=0)
    g.cyl("Pintle", "BlackIron", (0, yy, z - 0.18), (0, yy, z - 0.44), 0.026, seg=16, bevel=0.003)
    g.lathe("PintleCollar", "Brass", [(0.0, 0.0), (0.04, 0.0), (0.045, 0.006), (0.045, 0.016), (0.04, 0.022),
                                      (0.0, 0.022)], (0, yy, z - 0.26), (0, 0, 1), seg=20, bevel=0)
    g.sphere("PintleKnob", "BlackIron", (0, yy, z - 0.445), 0.032, seg=(16, 10))
    # Stock fore-part round the breech, flaring into a lock panel at the wrist, a brass nose.
    fwd_loft(g, "ForeStock", "Walnut", [(-0.24, z + 0.04, z - 0.12, 0.07, 2.4), (-0.08, z + 0.045, z - 0.15, 0.1, 2.4),
                                        (0.1, z + 0.04, z - 0.17, 0.122, 2.4), (0.4, z + 0.0, z - 0.17, 0.122, 2.4),
                                        (0.8, z - 0.03, z - 0.15, 0.112, 2.4), (1.3, z - 0.03, z - 0.14, 0.106, 2.4)])
    fwd_loft(g, "NoseCap", "Brass", [(1.3, z - 0.028, z - 0.142, 0.108, 2.4), (1.34, z - 0.03, z - 0.136, 0.102, 2.4)],
             n=18, per=1, bevel=0.004)
    g.box("Tang", "BluedEngraved", (0, -0.04, z + 0.058), (0.045, 0.24, 0.014), bevel=0.005)
    # The lock: an engraved plate, a bolster and nipple on the breech, a great side hammer.
    g.outline("LockPlate", "GoldEngraved", [
        (0.22, z - 0.03), (0.21, z - 0.1), (0.08, z - 0.118), (-0.05, z - 0.11), (-0.11, z - 0.092), (-0.135, z - 0.072),
        (-0.11, z - 0.054), (-0.03, z - 0.046), (0.15, z - 0.033)], 0.012, x=0.122, bevel=0.004)
    g.box("Bolster", "CaseHard", (0.125, 0.18, z + 0.015), (0.045, 0.07, 0.06), bevel=0.008)
    g.cyl("Nipple", "Steel", (0.128, 0.18, z + 0.04), (0.128, 0.18, z + 0.066), 0.013, 0.009, seg=12, bevel=0.002)
    side_hammers(g, "Steel", z, pivot_y=0.0, nose=(0.18, z + 0.075), x=0.134, t=0.032, s=1.35, mirror=False)
    g.screw("Tumbler", (0.128, 0.0, z - 0.062), r=0.024, role="CaseHard")
    for i, y in enumerate((0.17, -0.1)):
        g.screw(f"LockScrew{i}", (0.128, y, z - 0.085), r=0.013)
    g.band("Guard", "Brass", [(0.32, z - 0.17), (0.24, z - 0.19), (0.18, z - 0.24), (0.1, z - 0.26),
                              (0.035, z - 0.24), (0.0, z - 0.195), (-0.04, z - 0.155)], 0.026, 0.05, bevel=0.006, sub=3)
    trigger(g, "Trigger", "Blued", 0.15, z - 0.17, drop=0.075)
    g.stock("Stock", "Walnut", 0.02, -0.8, z + 0.06, z + 0.02, z - 0.44, z - 0.14, w_wrist=0.072, w_butt=0.09,
            plate="Brass")
    # A breeching ring under the butt: punt gunners roped it to the boat to take the kick.
    g.cyl("EyeBolt", "BlackIron", (0, -0.55, z - 0.27), (0, -0.55, z - 0.33), 0.011, seg=10, bevel=0)
    g.lathe("BreechingRing", "BlackIron", [(0.026, -0.007), (0.038, -0.007), (0.038, 0.007), (0.026, 0.007)],
            (0, -0.55, z - 0.365), (1, 0, 0), seg=20, bevel=0)


# Dragonmouth -----------------------------------------------------------------------------

def flintlock(g, x, z, pan_y, plate="SilverEngraved", steel="SilverEngraved", iron="Steel"):
    """A flintlock on the right: plate, pan, frizzen, and a swan-neck cock at full cock
    holding its flint in a screwed jaw."""
    g.outline("LockPlate", plate, [
        (pan_y + 0.06, z - 0.02), (pan_y + 0.04, z - 0.075), (pan_y - 0.1, z - 0.088), (0.0, z - 0.078),
        (-0.08, z - 0.062), (-0.11, z - 0.046), (-0.08, z - 0.032), (0.0, z - 0.022), (pan_y - 0.1, z - 0.012)],
        0.01, x=x, bevel=0.003)
    g.box("Pan", iron, (x + 0.012, pan_y, z - 0.012), (0.028, 0.055, 0.016), bevel=0.004)
    g.box("PanCover", iron, (x + 0.012, pan_y - 0.005, z + 0.0), (0.03, 0.05, 0.008), bevel=0.002)
    fy = pan_y + 0.02
    g.outline("Frizzen", steel, [(fy + 0.004, z - 0.004, "c"), (fy + 0.014, z + 0.04), (fy + 0.01, z + 0.085),
                                 (fy - 0.004, z + 0.1, "c"), (fy - 0.014, z + 0.094, "c"), (fy - 0.006, z + 0.045),
                                 (fy - 0.016, z + 0.0, "c")], 0.024, x=x + 0.012, bevel=0.004)
    g.band("FrizzenSpring", iron, [(pan_y + 0.03, z - 0.03), (pan_y + 0.08, z - 0.036), (pan_y + 0.1, z - 0.05),
                                   (pan_y + 0.06, z - 0.062)], 0.012, 0.008, x=x + 0.006, bevel=0.002)
    py, pz = pan_y - 0.14, z - 0.05
    cx = x + 0.014
    # Swan neck: it leans back from the tumbler, then curls forward into the lower jaw.
    neck = [(0.022, -0.02), (-0.02, -0.022), (-0.03, 0.0), (-0.045, 0.03), (-0.058, 0.06), (-0.055, 0.085),
            (-0.035, 0.105), (-0.01, 0.112), (0.072, 0.112, "c"), (0.072, 0.098, "c"), (0.03, 0.094), (0.0, 0.085),
            (-0.022, 0.07), (-0.03, 0.05), (-0.022, 0.025), (0.0, 0.008), (0.025, -0.005)]
    g.outline("Cock", steel, [(py + u, pz + v) + tuple(rest) for u, v, *rest in neck], 0.018, x=cx, bevel=0.004)
    g.box("Flint", "Dark", (cx, py + 0.05, pz + 0.12), (0.016, 0.055, 0.016), rot=(-6, 0, 0), bevel=0.002)
    g.outline("CockJaw", steel, [(py - 0.005, pz + 0.128), (py + 0.07, pz + 0.128, "c"), (py + 0.07, pz + 0.142, "c"),
                                 (py - 0.005, pz + 0.144)], 0.018, x=cx, bevel=0.003)
    g.cyl("JawScrew", iron, (cx, py + 0.02, pz + 0.09), (cx, py + 0.02, pz + 0.15), 0.006, seg=10, bevel=0)
    g.cyl("JawScrewHead", iron, (cx, py + 0.02, pz + 0.144), (cx, py + 0.02, pz + 0.158), 0.012, seg=14, bevel=0.002)
    g.screw("Tumbler", (x + 0.006, py, pz), r=0.016, role=iron)
    for i, y in enumerate((pan_y - 0.02, -0.06)):
        g.screw(f"LockScrew{i}", (x + 0.006, y, z - 0.055), r=0.01, role=iron)


def dragonmouth(g):
    """The dragon blunderbuss: an engraved octagon breech, a turned brass barrel that
    swells into a cast dragon's head with open fanged jaws round the bore, horns and
    cheek spines swept back, a flintlock, a full walnut stock with brass furniture."""
    z = 0.22
    g.cyl("Breech", "GoldEngraved", (0, 0.36, z), (0, 0.7, z), 0.05 / OCT, 0.046 / OCT, seg=8, roll=math.pi / 8,
          bevel=0.006)
    # Turned barrel: baluster rings, then the swell of the dragon's neck.
    prof = [(0.0, 0.0), (0.052, 0.0), (0.054, 0.012), (0.054, 0.03), (0.046, 0.04), (0.042, 0.06), (0.04, 0.38),
            (0.046, 0.39), (0.048, 0.405), (0.046, 0.42), (0.04, 0.43), (0.041, 0.6), (0.046, 0.7), (0.054, 0.78),
            (0.06, 0.84), (0.0, 0.84)]
    g.lathe("Barrel", "Brass", prof, (0, 0.68, z), seg=28, bevel=0, smooth=40)
    for k, y in enumerate((1.36, 1.42)):
        r = 0.046 + (y - 1.38) * 0.1
        ring(g, f"Scale{k}", "Brass", y, r + 0.008, z, w=0.022, lip=0.006)
    # Head: skull and snout over the bore, a lower jaw dropped open beneath, a dark maw.
    upper = [(1.5, z + 0.06, z - 0.05, 0.059, 2.2), (1.58, z + 0.084, z - 0.034, 0.066, 2.3),
             (1.67, z + 0.096, z - 0.004, 0.07, 2.4), (1.76, z + 0.09, z + 0.018, 0.058, 2.4),
             (1.86, z + 0.09, z + 0.034, 0.048, 2.4), (1.95, z + 0.09, z + 0.044, 0.038, 2.2)]
    fwd_loft(g, "Skull", "Brass", upper, n=20, per=3)
    lower = [(1.56, z + 0.005, z - 0.065, 0.055, 2.2), (1.66, z - 0.018, z - 0.072, 0.054, 2.3),
             (1.76, z - 0.039, z - 0.08, 0.046, 2.3), (1.85, z - 0.055, z - 0.088, 0.038, 2.3),
             (1.92, z - 0.064, z - 0.091, 0.03, 2.2)]
    fwd_loft(g, "Jaw", "Brass", lower, n=18, per=3)
    fwd_loft(g, "Maw", "Dark", [(1.56, z + 0.03, z - 0.03, 0.04, 2.2), (1.7, z + 0.035, z - 0.045, 0.04, 2.2),
                                (1.8, z + 0.04, z - 0.06, 0.036, 2.2), (1.875, z + 0.045, z - 0.066, 0.031, 2.2)],
             n=16, per=2)
    g.cyl("MawBore", "Bore", (0, 1.87, z - 0.008), (0, 1.879, z - 0.008), 0.026, seg=18, bevel=0)
    ring(g, "MawLip", "Brass", 1.868, 0.031, z - 0.008, w=0.012, lip=0.003, hole=0.025, seg=20)
    # Teeth: fangs at the front, smaller teeth behind, set along both jaws.
    teeth = []
    for y, ln in ((1.74, 0.018), (1.8, 0.02), (1.86, 0.022), (1.925, 0.036)):
        wu = 0.058 + (0.038 - 0.058) * (y - 1.76) / 0.19
        zu = z + 0.018 + (0.044 - 0.018) * (y - 1.76) / 0.19
        for side in (1, -1):
            x = side * wu * 0.68
            teeth.append(kit.bm_cyl((x, y, zu + 0.006), (x * 0.96, y + 0.004, zu - ln), 0.0085 if ln > 0.03 else 0.0065,
                                    0.0015, seg=6))
    for y, ln in ((1.72, 0.016), (1.79, 0.018), (1.85, 0.02), (1.9, 0.03)):
        wl = 0.054 + (0.03 - 0.054) * (y - 1.66) / 0.26
        zl = z - 0.018 + (-0.064 + 0.018) * (y - 1.66) / 0.26
        for side in (1, -1):
            x = side * wl * 0.66
            teeth.append(kit.bm_cyl((x, y, zl - 0.006), (x * 0.96, y + 0.004, zl + ln), 0.008 if ln > 0.025 else 0.006,
                                    0.0015, seg=6))
    merged(g, "Teeth", "Ivory", teeth, smooth=40)
    # Brows over ember eyes; horns and cheek spines swept back along the barrel.
    brow = [(0.042, 1.63, z + 0.1), (0.062, 1.68, z + 0.094), (0.064, 1.72, z + 0.078), (0.054, 1.76, z + 0.062)]
    merged(g, "Brows", "Brass", [kit.bm_sweep(p, [0.013, 0.016, 0.012, 0.005], seg=10) for p in both_sides(brow)])
    merged(g, "Eyes", "GlowEmber", [kit.bm_sphere((sx * 0.058, 1.7, z + 0.064), 0.0105, seg=(12, 8)) for sx in (1, -1)])
    horn = [(0.04, 1.62, z + 0.088), (0.05, 1.56, z + 0.116), (0.06, 1.49, z + 0.134), (0.066, 1.42, z + 0.138),
            (0.066, 1.36, z + 0.13), (0.062, 1.31, z + 0.114)]
    merged(g, "Horns", "Brass", [kit.bm_sweep(p, [0.029, 0.026, 0.021, 0.015, 0.009, 0.002], seg=12)
                                 for p in both_sides(horn)])
    spines = []
    for path, r in (([(0.058, 1.6, z + 0.0), (0.082, 1.54, z + 0.012), (0.094, 1.47, z + 0.026)], 0.013),
                    ([(0.052, 1.6, z - 0.04), (0.074, 1.55, z - 0.05), (0.084, 1.49, z - 0.058)], 0.011)):
        spines += [kit.bm_sweep(p, [r, r * 0.6, 0.0015], seg=8) for p in both_sides(path)]
    merged(g, "Spines", "Brass", spines)
    merged(g, "Nostrils", "Brass", [kit.bm_sphere((sx * 0.018, 1.93, z + 0.088), 0.012, seg=(12, 8)) for sx in (1, -1)])
    merged(g, "NostrilHoles", "Bore", [kit.bm_sphere((sx * 0.021, 1.94, z + 0.092), 0.006, seg=(8, 6))
                                       for sx in (1, -1)])
    crest = []
    for y, h, base in ((1.3, 0.026, z + 0.04), (1.39, 0.032, z + 0.043), (1.48, 0.034, z + 0.052),
                       (1.57, 0.03, z + 0.078)):
        crest.append(kit.bm_extrude(kit.spline([(y + 0.05, base, "c"), (y - 0.03, base + h), (y - 0.04, base + h - 0.008),
                                                (y - 0.01, base, "c")], sub=3), 0.01))
    merged(g, "Crest", "Brass", crest, bevel=0.002, segs=1)
    # A ridge down the skull from the crest to the snout gives the cast head a hard brow line.
    g.sweep("Ridge", "Brass", [(0, 1.6, z + 0.09), (0, 1.67, z + 0.1), (0, 1.76, z + 0.094), (0, 1.86, z + 0.094),
                               (0, 1.93, z + 0.09)], [0.012, 0.012, 0.009, 0.007, 0.004], seg=8)
    # Full stock: the fore-part carries barrel and lock, a brass nose cap, ramrod in its pipes.
    fwd_loft(g, "ForeStock", "Walnut", [(-0.08, z + 0.02, z - 0.13, 0.046, 2.4), (0.06, z + 0.01, z - 0.14, 0.058, 2.4),
                                        (0.34, z + 0.0, z - 0.13, 0.056, 2.4), (0.6, z + 0.0, z - 0.085, 0.045, 2.4),
                                        (1.0, z + 0.0, z - 0.075, 0.04, 2.4), (1.24, z + 0.0, z - 0.072, 0.038, 2.4)])
    fwd_loft(g, "NoseCap", "Brass", [(1.24, z + 0.002, z - 0.074, 0.04, 2.4), (1.275, z + 0.0, z - 0.07, 0.036, 2.4)],
             n=18, per=1, bevel=0.003)
    g.cyl("Ramrod", "Ebony", (0, 0.5, z - 0.07), (0, 1.42, z - 0.07), 0.01, seg=10, bevel=0)
    g.lathe("RamrodTip", "Brass", [(0.0, 0.0), (0.012, 0.0), (0.013, 0.03), (0.01, 0.04), (0.0, 0.042)],
            (0, 1.4, z - 0.07), seg=12, bevel=0)
    for k, y in enumerate((1.1, 1.3)):
        ring(g, f"Pipe{k}", "Brass", y, 0.016, z - 0.07, w=0.03, lip=0.004, seg=14)
    g.band("Tang", "GoldEngraved", [(-0.14, z + 0.022), (0.06, z + 0.015), (0.37, z + 0.008)], 0.014, 0.036,
           bevel=0.004)
    flintlock(g, 0.054, z, 0.33)
    g.band("Guard", "Brass", [(0.46, z - 0.125), (0.34, z - 0.135), (0.25, z - 0.16), (0.18, z - 0.205),
                              (0.1, z - 0.22), (0.035, z - 0.2), (0.0, z - 0.165), (-0.08, z - 0.145)],
           0.024, 0.04, bevel=0.006, sub=3)
    trigger(g, "Trigger", "Brass", 0.16, z - 0.135, drop=0.07)
    g.stock("Stock", "Walnut", 0.02, -0.8, z + 0.02, z - 0.03, z - 0.41, z - 0.13, w_wrist=0.044, w_butt=0.066,
            plate="Brass")


# Four Horsemen ---------------------------------------------------------------------------

def four_horsemen(g):
    """Legendary: four blackened barrels in a cluster that turns on a gold axis, gold
    bands, a ratchet at the breech, horsemen riding in gold across the action (two on
    each side), starsteel burning down each bore, an ebony stock with a gold star."""
    zc = 0.18
    off, rb = 0.044, 0.04
    muzzle = 2.1
    cluster_r = off * math.sqrt(2) + rb
    for k, (sx, sz) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
        x, zz = sx * off, zc + sz * off
        g.barrel(f"Barrel{k}", "BlackIron", 0.53, muzzle, rb, zz, x=x, bore=0.62, crown=0.01, seg=18)
    # Starsteel lines each bore, so it burns when seen from any angle at the muzzle.
    merged(g, "BoreGlow", "GlowStar", [kit.bm_cyl((sx * off, muzzle - 0.3, zc + sz * off),
                                                  (sx * off, muzzle - 0.016, zc + sz * off), rb * 0.62 - 0.002, seg=16)
                                       for sx, sz in ((1, 1), (-1, 1), (-1, -1), (1, -1))])
    g.cyl("Axis", "Gold", (0, 0.5, zc), (0, muzzle, zc), 0.02, seg=14, bevel=0)
    g.lathe("AxisFinial", "Gold", [(0.0, 0.0), (0.027, 0.0), (0.031, 0.012), (0.022, 0.03), (0.01, 0.046), (0.0, 0.05)],
            (0, muzzle - 0.01, zc), seg=16, bevel=0)
    for k, (y, w) in enumerate(((0.56, 0.05), (1.02, 0.03), (2.0, 0.045))):
        ring(g, f"Band{k}", "GoldEngraved", y, cluster_r + 0.006, zc, w=w, lip=0.005, hole=cluster_r - 0.012, seg=24)
    # Ratchet the cluster turns on, behind it the recoil shield.
    ratchet = g.lathe("Ratchet", "Gold", [(0.0, 0.0), (0.094, 0.0), (0.094, 0.028), (0.0, 0.028)], (0, 0.5, zc), seg=32,
                      bevel=0)
    g.cut(ratchet, *[kit.bm_box((math.cos(a) * 0.1, 0.514, zc + math.sin(a) * 0.1), (0.03, 0.04, 0.03),
                                rot=(0, -math.degrees(a) + 45, 0)) for a in (2 * math.pi * i / 8 for i in range(8))])
    g.lathe("Shield", "BlackIron", [(0.0, 0.0), (0.104, 0.0), (0.11, 0.008), (0.11, 0.05), (0.0, 0.05)], (0, 0.45, zc),
            seg=32, bevel=0)
    frame = g.outline("Frame", "BlackIron", [
        (0.47, zc + 0.09, "c"), (0.47, zc - 0.1, "c"), (0.43, zc - 0.128), (0.13, zc - 0.135), (0.07, zc - 0.12),
        (0.02, zc - 0.07), (0.0, zc + 0.0), (0.02, zc + 0.06), (0.07, zc + 0.095), (0.14, zc + 0.105, "c"),
        (0.43, zc + 0.1)], 0.15, bevel=0.012, segs=3)
    g.cut(frame, kit.bm_box((0, 0.07, zc + 0.11), (0.05, 0.13, 0.06)),
          kit.bm_box((0, 0.3, zc + 0.106), (0.012, 0.3, 0.012)))
    # Horsemen riding toward the muzzle inside a gold border: two a side, four in all.
    riders = [kit.bm_extrude(kit.spline(horse_head(y, zc - 0.004, 0.1), sub=2), 0.006, 0.077) for y in (0.14, 0.29)]
    merged(g, "Horsemen", "GoldEngraved", riders, bevel=0.0015, segs=1, mirror=True)
    border = [(0.08, zc - 0.082), (0.42, zc - 0.082), (0.44, zc - 0.06), (0.44, zc + 0.058), (0.42, zc + 0.078),
              (0.08, zc + 0.078), (0.06, zc + 0.058), (0.06, zc - 0.06)]
    line = kit.spline(border, closed=True, sub=3)
    g.sweep("Border", "Gold", [(0.077, y, zz) for y, zz in line + line[:1]], 0.0035, seg=5, mirror=True)
    g.band("Hammer", "GoldEngraved", [(0.105, zc + 0.05), (0.108, zc + 0.115), (0.09, zc + 0.148), (0.05, zc + 0.168),
                                      (0.0, zc + 0.178), (-0.035, zc + 0.182)], 0.03, 0.03, bevel=0.005)
    g.box("HammerPad", "GoldEngraved", (0, -0.035, zc + 0.183), (0.04, 0.03, 0.014), rot=(-4, 0, 0), bevel=0.004)
    g.outline("TurnLatch", "Gold", [(0.44, zc - 0.07), (0.48, zc - 0.13), (0.505, zc - 0.16), (0.49, zc - 0.172),
                                    (0.455, zc - 0.135), (0.415, zc - 0.075)], 0.012, x=0.08, sub=2, bevel=0.003)
    for i, (y, zz) in enumerate(((0.45, zc - 0.1), (0.035, zc + 0.02))):
        g.screw(f"Screw{i}", (0.077, y, zz), r=0.011, role="Gold", mirror=True)
    # A fixed arm under the turning cluster carries the forend and the front bearing.
    g.box("Arm", "BlackIron", (0, 0.9, zc - cluster_r - 0.014), (0.04, 0.9, 0.026), bevel=0.004)
    ring(g, "Bearing", "Gold", 1.33, cluster_r + 0.012, zc, w=0.05, lip=0.006, hole=cluster_r - 0.004, seg=28)
    g.sphere("Bead", "Gold", (0, 1.355, zc + cluster_r + 0.018), 0.011)
    g.outline("RearSight", "Gold", [(0.36, zc + 0.104, "c"), (0.42, zc + 0.104, "c"), (0.42, zc + 0.128),
                                    (0.404, zc + 0.13), (0.396, zc + 0.118), (0.384, zc + 0.118), (0.376, zc + 0.13),
                                    (0.36, zc + 0.128)], 0.045, sub=1, bevel=0.003)
    fwd_loft(g, "Forend", "Ebony", [(0.47, zc - 0.11, zc - 0.2, 0.056, 2.4), (0.8, zc - 0.112, zc - 0.21, 0.06, 2.4),
                                    (1.25, zc - 0.115, zc - 0.19, 0.054, 2.4)])
    fwd_loft(g, "ForendCap", "Gold", [(1.25, zc - 0.113, zc - 0.192, 0.056, 2.4), (1.28, zc - 0.115, zc - 0.186, 0.05, 2.4)],
             n=18, per=1, bevel=0.003)
    g.band("Guard", "Gold", [(0.34, zc - 0.135), (0.27, zc - 0.16), (0.2, zc - 0.205), (0.12, zc - 0.22),
                             (0.05, zc - 0.2), (0.015, zc - 0.16), (0.0, zc - 0.12)], 0.022, 0.045, bevel=0.006, sub=3)
    trigger(g, "Trigger", "Gold", 0.17, zc - 0.135, drop=0.07)
    g.stock("Stock", "Ebony", 0.02, -0.8, zc + 0.09, zc + 0.04, zc - 0.37, zc - 0.115, w_wrist=0.048, w_butt=0.07,
            plate="Gold")
    g.part("StockStar", "Gold", kit.bm_extrude(star_pts(-0.45, zc - 0.078, 0.042, 0.017), 0.008, 0.064),
           bevel=0.002, segs=1, mirror=True)


GUNS = [
    entry("MessengerGun", "Messenger Gun", "Shotgun", 1, "Common", "Frontier",
          "The Wells Fargo coach gun: RDR2's double-barrel",
          "Both Barrels: a close blast that knocks enemies back", messenger_gun),
    entry("Coachwhip", "Coachwhip", "Shotgun", 1, "Rare", "Outlaw",
          "RDR2's sawed-off shotgun",
          "Whirlwind: spin on the spot and fire both barrels round you", coachwhip),
    entry("HomesteadPump", "Homestead Pump", "Shotgun", 2, "Common", "Frontier",
          "The 1897 trench pump: RDR2's pump-action",
          "Slam Fire: hold the trigger and work the slide for four fast blasts", homestead_pump),
    entry("Stampede", "Stampede", "Shotgun", 2, "Rare", "Frontier",
          "The 1887 lever shotgun",
          "Spin Cock: twirl the big loop and fire three blasts on the move", stampede),
    entry("Thunderwheel", "Thunderwheel", "Shotgun", 3, "Rare", "Frontier oddity",
          "The Colt revolving shotgun",
          "Thunder Roll: empty all five chambers in one rolling barrage", thunderwheel),
    entry("PuntGun", "Punt Gun", "Shotgun", 3, "Epic", "Fun",
          "The punt gun, a duck boat's cannon",
          "Duck Season: one enormous blast that skids you backward", punt_gun),
    entry("Dragonmouth", "Dragonmouth", "Shotgun", 4, "Epic", "Old World",
          "The 17th-century dragon blunderbusses",
          "Dragon's Breath: a cone of burning shot that sets enemies alight", dragonmouth),
    entry("FourHorsemen", "Four Horsemen", "Shotgun", 4, "Legendary", "Starsteel legend",
          "Hunt: Showdown's oddities; the four riders",
          "Ride Out: spin the cluster and loose all four barrels in one starsteel volley", four_horsemen),
]
