"""Rifles, round 3: the eight frontier rifles, detailed and polished (gunkit3).

Grip space as guns_long3: the right hand at the origin on the stock's wrist, the butt
0.8 behind it, the sights about 0.22 above it, something to hold from 0.55 to 1.25
ahead (the left hand at 0.62), the loading gate on the right of the receiver.
"""
import math

import bmesh
from mathutils import Matrix, Vector
from mathutils.geometry import tessellate_polygon

import gunkit3 as kit
from guns_long3 import entry, trailboss_repeater
from guns_pistols3 import star_pts


# Stocks -----------------------------------------------------------------------------

class StockLine:
    """A buttstock's profile, sampled so the stock, its buttplate, tangs, pistol-grip
    cap and cheek piece all follow the same wood.

    The comb runs from `top` at the wrist to `heel` at the butt and the belly from
    `belly` to `toe`, straight unless the powers bend them. `pistol` = (y, depth,
    front, back) drops a pistol grip under the wrist: steep in front (spread `front`),
    easing back into the belly (spread `back`). The cross-section rounds from an
    ellipse at the wrist (p 2.0) to a fuller oval at the butt."""

    def __init__(self, wy, by, top, heel, toe, belly, w_wrist, w_butt, pistol=None, p=(2.0, 2.35),
                 comb_pow=1.0, belly_pow=1.25):
        self.wy, self.by = wy, by
        self.top, self.heel, self.toe, self.belly = top, heel, toe, belly
        self.w_wrist, self.w_butt = w_wrist, w_butt
        self.pistol = pistol
        self.p = p
        self.comb_pow, self.belly_pow = comb_pow, belly_pow

    def p_at(self, s):
        return self.p[0] + (self.p[1] - self.p[0]) * s

    def at(self, s):
        """(y, centre z, half width, height above centre, depth below) at s, 0 wrist .. 1 butt.
        The centre runs straight from wrist to butt so the loft's rings stay upright (a
        centre that dips with the pistol grip tilts them and folds the wood)."""
        y = self.wy + (self.by - self.wy) * s
        hi = self.top + (self.heel - self.top) * (s ** self.comb_pow)
        lo = self.belly + (self.toe - self.belly) * (s ** self.belly_pow)
        if self.pistol is not None:
            py, depth, front, back = self.pistol
            d = (y - py) / (front if y > py else back)
            lo -= depth * math.exp(-d * d)
        c = (self.top + self.belly) / 2 + ((self.heel + self.toe) - (self.top + self.belly)) / 2 * s
        w = self.w_wrist + (self.w_butt - self.w_wrist) * min(1.0, s * 1.4)
        return y, c, w, hi - c, c - lo

    def s_at(self, y):
        return (y - self.wy) / (self.by - self.wy)

    def stations(self, s0=0.0, s1=1.0, count=12, grow=0.0):
        out = []
        for k in range(count):
            s = s0 + (s1 - s0) * k / (count - 1)
            y, c, w, up, down = self.at(s)
            out.append(((0, y, c), w + grow, up + grow, down + grow, self.p_at(s)))
        return out

    def edge(self, s, upper=True, offset=0.0):
        """(y, z) on the comb (upper) or the belly, pushed `offset` outward."""
        y, c, w, up, down = self.at(s)
        return (y, c + up + offset) if upper else (y, c - down - offset)


def stock_loft(g, name, role, line, count=10, per=2):
    return g.loft(name, role, line.stations(count=count), n=24, per=per, bevel=0.0, smooth=50)


def butt_ring(line, y, grow):
    """The butt's cross-section (as a loft station) moved to `y` and grown."""
    _, c, w, up, down = line.at(1.0)
    return ((0, y, c), w + grow, up + grow, down + grow, line.p_at(1.0))


def butt_plate(g, name, role, line, thick=0.018):
    """A flat buttplate on the stock's end; returns the plate's back face y."""
    by = line.by
    g.loft(name, role, [butt_ring(line, by + 0.002, 0.003), butt_ring(line, by - thick, 0.003)], n=24, per=1,
           bevel=0.004, segs=2)
    return by - thick


def crescent_plate(g, name, role, line, depth=0.07, mid=0.014, lift=0.0):
    """A crescent buttplate: horns at heel and toe, hollowed between them by a cylinder."""
    by = line.by
    plate = g.loft(name, role, [butt_ring(line, by + 0.002, 0.004), butt_ring(line, by - depth, 0.004)], n=24, per=1,
                   bevel=0.004, segs=2)
    _, c, w, up, down = line.at(1.0)
    h = (up + down) / 2 + 0.004
    sag = depth - mid
    radius = (h * h + sag * sag) / (2 * sag)
    yc = by - mid - radius
    g.cut(plate, kit.bm_cyl((-0.2, yc, c + lift), (0.2, yc, c + lift), radius, seg=128))
    return plate


def tang(g, name, role, line, s0, s1, upper=True, width=0.03, thick=0.008):
    """A metal tang strap inlet along the comb or the belly of the wrist: sunk so its
    edges meet the rounded wood."""
    pts = [line.edge(s0 + (s1 - s0) * k / 7, upper, thick / 2 - 0.0065) for k in range(8)]
    return g.part(name, role, kit.bm_band(pts, thick, width), bevel=0.003, segs=2)


def fore_loft(g, name, role, rows, n=20, per=3, **kw):
    """A part lofted forward (+Y) from rows of (y, centre z, half width, above, below, p).
    (A loft running +Y puts the kit's 'up' side below, so above/below swap here.)"""
    kw.setdefault("bevel", 0.0)
    kw.setdefault("smooth", 50)
    stations = [((0, y, zc), w, below, above, p) for y, zc, w, above, below, p in rows]
    return g.loft(name, role, stations, n=n, per=per, **kw)


# Outlines -------------------------------------------------------------------------------

def bm_extrude_solid(pts, t, x=0.0):
    """A closed outline (y, z) extruded across X. Both caps share one tessellation of
    the outline, so deep notches (hammer spurs, horns) never get bridged on one side
    the way a separate ear-clip per cap can."""
    bm = bmesh.new()
    right = [bm.verts.new((x + t / 2, y, z)) for y, z in pts]
    left = [bm.verts.new((x - t / 2, y, z)) for y, z in pts]
    n = len(pts)
    for k in range(n):
        j = (k + 1) % n
        bm.faces.new((right[k], left[k], left[j], right[j]))
    for a, b, c in tessellate_polygon([[Vector((0.0, y, z)) for y, z in pts]]):
        bm.faces.new((right[a], right[b], right[c]))
        bm.faces.new((left[c], left[b], left[a]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def outline(g, name, role, ctrl, t, x=0.0, sub=3, mirror=False, **kw):
    """The kit's outline() on bm_extrude_solid: a spline outline extruded across X."""
    return g.part(name, role, bm_extrude_solid(kit.spline(ctrl, sub=sub), t, x), mirror=mirror, **kw)


# Small parts ----------------------------------------------------------------------------

def torus(g, name, role, c, axis, r, tube, seg=20, mirror=False):
    loop = [(r + tube * math.cos(2 * math.pi * k / 8), tube * math.sin(2 * math.pi * k / 8)) for k in range(8)]
    return g.part(name, role, kit.bm_lathe(loop, Vector(c), axis, seg=seg), bevel=0, mirror=mirror)


def swivel(g, name, y, z, role="Blued", x=0.0):
    """A sling swivel: a stud with a ring hanging under it."""
    g.cyl(name + "Stud", role, (x, y, z + 0.012), (x, y, z - 0.014), 0.009, seg=12, bevel=0.002)
    torus(g, name, role, (x, y, z - 0.036), (1, 0, 0), 0.02, 0.0045, seg=12)


def screw_top(g, name, c, r=0.011, role="Blued"):
    """A domed screw head on a top face, with its slot."""
    x, y, z = c
    g.part(name, role, kit.bm_lathe([(0.0, 0.0), (r, 0.0), (r, 0.003), (r * 0.7, 0.007), (0.0, 0.008)],
                                    (x, y, z), (0, 0, 1), seg=14), bevel=0)
    g.box(name + "Slot", "Dark", (x, y, z + 0.007), (r * 1.6, 0.005, 0.003), bevel=0)


def loading_gate(g, name, role, y0, y1, zc, h, x):
    """A loading gate on the receiver's right: a plate rounded at its front edge, a dark
    seam round it, the spring screw at its back."""
    def shape(grow):
        r = h / 2 + grow
        return [(y0 - grow, zc + r, "c"), (y0 - grow, zc - r, "c"), (y1 - r * 0.7, zc - r), (y1 + grow, zc),
                (y1 - r * 0.7, zc + r)]
    outline(g, name + "Seam", "Dark", shape(0.004), 0.004, x=x - 0.001, bevel=0)
    outline(g, name, role, shape(0.0), 0.006, x=x + 0.002, bevel=0.002, segs=1)
    g.screw(name + "Screw", (x + 0.004, y0 + 0.018, zc), r=0.008)


def bm_plate_xz(pts, t, y):
    """An outline of (x, z) points extruded `t` along Y at `y` (leaves standing across the barrel)."""
    bm = bm_extrude_solid(pts, t)
    for v in bm.verts:
        v.co = Vector((v.co.y, y + v.co.x, v.co.z))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def front_blade(g, name, y, top, role="Blued", h=0.034):
    g.box(name + "Base", role, (0, y, top + 0.004), (0.024, 0.05, 0.01), bevel=0.003)
    outline(g, name, role, [(y - 0.022, top + 0.006, "c"), (y + 0.022, top + 0.006, "c"), (y + 0.016, top + h),
                           (y - 0.006, top + h - 0.004)], 0.01, bevel=0.002)


def buckhorn(g, name, y, top, role="Blued"):
    """A buckhorn rear sight: a notched leaf with horns on a flat spring, a stepped elevator."""
    g.box(name + "Spring", role, (0, y + 0.02, top + 0.003), (0.026, 0.11, 0.008), bevel=0.002)
    leaf = [(-0.034, top + 0.004, "c"), (0.034, top + 0.004, "c"), (0.036, top + 0.03), (0.031, top + 0.046, "c"),
            (0.02, top + 0.034), (0.008, top + 0.026), (0.0, top + 0.017), (-0.008, top + 0.026),
            (-0.02, top + 0.034), (-0.031, top + 0.046, "c"), (-0.036, top + 0.03)]
    g.part(name, role, bm_plate_xz(kit.spline(leaf, sub=3), 0.007, y - 0.03), bevel=0.0015, segs=1)
    outline(g, name + "Elevator", role, [(y, top + 0.007, "c"), (y + 0.045, top + 0.007, "c"), (y + 0.045, top + 0.012, "c"),
                                        (y + 0.03, top + 0.012, "c"), (y + 0.03, top + 0.017, "c"),
                                        (y + 0.015, top + 0.017, "c"), (y + 0.015, top + 0.022, "c"),
                                        (y, top + 0.022, "c")], 0.03, sub=1, bevel=0.0015)


def ladder_sight(g, name, y, top, role="Blued"):
    """A folding ladder sight lying down: base, hinge cheeks, slotted leaf and slider."""
    g.box(name + "Base", role, (0, y + 0.05, top + 0.005), (0.036, 0.11, 0.01), bevel=0.003)
    g.box(name + "Cheek", role, (0.016, y + 0.012, top + 0.018), (0.006, 0.03, 0.022), bevel=0.002, mirror=True)
    g.cyl(name + "Hinge", role, (-0.021, y + 0.012, top + 0.022), (0.021, y + 0.012, top + 0.022), 0.005, seg=10, bevel=0)
    leaf = g.box(name + "Leaf", role, (0, y + 0.08, top + 0.016), (0.03, 0.14, 0.006), bevel=0.0015)
    g.cut(leaf, kit.bm_box((0, y + 0.085, top + 0.016), (0.012, 0.1, 0.02)))
    g.box(name + "Slider", role, (0, y + 0.11, top + 0.019), (0.038, 0.016, 0.01), bevel=0.002)


def rounded_rect(y0, y1, z0, z1, r, seg=4):
    """A rounded rectangle outline in (y, z)."""
    pts = []
    for cy, cz, a0 in ((y1 - r, z1 - r, 0.0), (y0 + r, z1 - r, 0.5), (y0 + r, z0 + r, 1.0), (y1 - r, z0 + r, 1.5)):
        for k in range(seg + 1):
            a = math.pi * (a0 + 0.5 * k / seg)
            pts.append((cy + r * math.cos(a), cz + r * math.sin(a)))
    return pts


def round_bottom_cutters(half, z_side, z_low, y0, y1, seg=8):
    """Cutters (right, left) that round an action's lower edges: below z_side its
    section narrows along a quarter ellipse to the centre line at z_low."""
    cutters = []
    for side in (1, -1):
        arc = [(side * half * math.cos(math.pi / 2 * k / seg), z_side - (z_side - z_low) * math.sin(math.pi / 2 * k / seg))
               for k in range(seg + 1)]
        pts = arc + [(0.0, z_low - 0.2), (side * (half + 0.1), z_low - 0.2), (side * (half + 0.1), z_side)]
        cutters.append(bm_plate_xz(pts if side > 0 else list(reversed(pts)), y1 - y0, (y0 + y1) / 2))
    return cutters


def stadium(p0, p1, hw, seg=8):
    """A slot outline in (y, z) from p0 to p1, `hw` half wide, round ends."""
    a, b = Vector(p0), Vector(p1)
    d = (b - a).normalized()
    n = Vector((-d.y, d.x))
    pts = []
    for end, start in ((b, -math.pi / 2), (a, math.pi / 2)):
        for k in range(seg + 1):
            t = start + math.pi * k / seg
            pts.append(end + (d * math.cos(t) + n * math.sin(t)) * hw)
    return [(p.x, p.y) for p in pts]


def bm_helix_fin(length, turns, r_in, r_out, thick, steps_per_turn=20):
    """An Archimedes-screw flight along +Z from 0 to `length`."""
    bm = bmesh.new()
    steps = max(2, int(turns * steps_per_turn))
    rows = []
    for k in range(steps + 1):
        t = k / steps
        a = 2 * math.pi * turns * t
        zc = length * t
        ca, sa = math.cos(a), math.sin(a)
        rows.append([bm.verts.new((r * ca, r * sa, zc + dz)) for r in (r_in, r_out) for dz in (-thick / 2, thick / 2)])
    for a_, b_ in zip(rows, rows[1:]):
        bm.faces.new((a_[0], a_[2], b_[2], b_[0]))
        bm.faces.new((a_[1], b_[1], b_[3], a_[3]))
        bm.faces.new((a_[2], a_[3], b_[3], b_[2]))
        bm.faces.new((a_[0], b_[0], b_[1], a_[1]))
    for row in (rows[0], rows[-1]):
        bm.faces.new((row[0], row[1], row[3], row[2]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def tilted_barrel(g, name, role, a, b, r0, r1, crown=0.012, bore=0.55, seg=24):
    """A round barrel from a to b (any direction), real bore and crowned muzzle."""
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    length = (b - a).length
    loop = [(0.0, 0.0), (r0, 0.0), (r1, length - crown), (r1 - crown * 0.6, length), (0.0, length)]
    obj = g.part(name, role, kit.bm_lathe(loop, a, d, seg=seg), bevel=0.004, segs=2)
    g.cut(obj, kit.bm_cyl(b - d * 0.35, b + d * 0.05, r1 * bore, seg=16))
    g.cyl(name + "Bore", "Bore", b - d * 0.34, b - d * 0.3, r1 * bore, seg=12, bevel=0)
    if g.tip is None or b.y > g.tip[0]:
        g.tip = (b.y, b.z)
    return obj


def hex_barrel(g, name, role, y0, y1, a0, a1, z, crown=0.01):
    """A hexagonal barrel (flats top and bottom) tapering from apothem a0 to a1, with
    a hexagonal Whitworth bore."""
    k = 1 / math.cos(math.pi / 6)
    r0, r1 = a0 * k, a1 * k
    length = y1 - y0
    loop = [(0.0, 0.0), (r0, 0.0), (r1, length - crown), (r1 - crown * 0.8, length), (0.0, length)]
    obj = g.part(name, role, kit.bm_lathe(loop, (0, y0, z), (0, 1, 0), seg=6), bevel=0.005, segs=2, smooth=20)
    bore = a1 * 0.5
    g.cut(obj, kit.bm_lathe([(0.0, 0.0), (bore, 0.0), (bore, 0.4), (0.0, 0.4)], (0, y1 - 0.35, z), (0, 1, 0), seg=6,
                            roll=math.pi / 6))
    g.part(name + "Bore", "Bore", kit.bm_lathe([(0.0, 0.0), (bore, 0.0), (bore, 0.03), (0.0, 0.03)], (0, y1 - 0.33, z),
                                               (0, 1, 0), seg=6, roll=math.pi / 6), bevel=0)
    if g.tip is None or y1 > g.tip[0]:
        g.tip = (y1, z)
    return obj


def rifle_cylinder(g, name, role, y0, y1, r, cz, shots=6, chamber_at=0.62, chamber_r=0.2):
    """A fluted revolving-rifle cylinder with chambers bored in its face: the kit's
    revolver_cylinder look at about a third of the triangles."""
    length = y1 - y0
    ch = 0.012
    body = g.lathe(name, role, [(0.0, 0.0), (r - ch, 0.0), (r, ch), (r, length - ch), (r - ch * 0.7, length),
                                (0.0, length)], (0, y0, cz), seg=24, bevel=0.003, segs=1)
    fr = r * 0.2
    f0, f1 = y0 + length * 0.18, y1 - length * 0.12
    flute = [(0.0, 0.0), (fr * 0.7, fr * 0.3), (fr, fr), (fr, f1 - f0 - fr), (fr * 0.7, f1 - f0 - fr * 0.3),
             (0.0, f1 - f0)]
    cutters = []
    chambers = []
    for k in range(shots):
        a = math.pi / 2 + 2 * math.pi * k / shots
        chambers.append((math.cos(a) * r * chamber_at, cz + math.sin(a) * r * chamber_at))
        fa = a + math.pi / shots
        cutters.append(kit.bm_lathe(flute, (math.cos(fa) * r * 1.04, f0, cz + math.sin(fa) * r * 1.04), (0, 1, 0), seg=8))
    cutters += [kit.bm_cyl((cx, y1 - 0.06, cc), (cx, y1 + 0.02, cc), r * chamber_r, seg=10) for cx, cc in chambers]
    g.cut(body, *cutters)
    for k, (cx, cc) in enumerate(chambers):
        g.cyl(f"{name}Ch{k}", "Bore", (cx, y1 - 0.055, cc), (cx, y1 - 0.045, cc), r * chamber_r, seg=10, bevel=0)
    return body


def side_plaque(g, name, role, line, y, dz, r, stretch=1.45, side=1):
    """A thin oval escutcheon set into the stock's side (+1 right, -1 left) at `y`, `dz`
    above its centre."""
    _, c, w, _, _ = line.at(line.s_at(y))
    bm = kit.bm_lathe([(0.0, 0.0), (r, 0.0), (r, 0.003), (r - 0.004, 0.005), (0.0, 0.005)], (0, 0, 0),
                      (side, 0, 0), seg=24)
    bmesh.ops.scale(bm, vec=(1, stretch, 1), verts=bm.verts)
    bmesh.ops.translate(bm, vec=(side * (w - 0.002), y, c + dz), verts=bm.verts)
    return g.part(name, role, bm, bevel=0)


# Brassback: the Henry ------------------------------------------------------------------

def brassback(g):
    """The Henry: brass frame, no forend, the slotted magazine tube under the barrel with
    its follower, a rotating sleeve at the muzzle, brass crescent butt, saddle ring."""
    z = 0.22
    muzzle = 2.42
    g.barrel("Barrel", "Blued", 0.5, muzzle, 0.042, z, sides=8)
    top = z + 0.042
    front_blade(g, "FrontSight", muzzle - 0.05, top)
    ladder_sight(g, "RearSight", 0.7, top)
    # The magazine is forged with the barrel; a web joins them.
    mz, mr = z - 0.082, 0.037
    mag_end = 2.13
    g.box("Web", "Blued", (0, (0.5 + 2.37) / 2, z - 0.05), (0.028, 1.87, 0.03), bevel=0.003)
    mag = g.cyl("Magazine", "Blued", (0, 0.5, mz), (0, mag_end, mz), mr, seg=24, bevel=0.002)
    slot_deg = 14
    out = Vector((math.cos(math.radians(-slot_deg)), 0, math.sin(math.radians(-slot_deg))))
    axis = Vector((0, 0, mz))
    g.cut(mag, kit.bm_box(axis + out * mr + Vector((0, 1.3, 0)), (0.04, 1.44, 0.02), rot=(0, slot_deg, 0)))
    # Through the slot: the cartridges behind the follower, the dark spring ahead of it.
    follow = 1.78
    cartridge = 0.105
    profile = [(0.0, 0.0)]
    for k in range(int((follow - 0.53) / cartridge)):
        d = cartridge * k
        profile += [(0.024, d), (0.024, d + 0.006), (0.021, d + 0.007), (0.021, d + 0.072), (0.009, d + 0.102)]
    profile.append((0.0, profile[-1][1]))
    g.lathe("Cartridges", "Brass", profile, (0, 0.52, mz), seg=8, bevel=0)
    g.cyl("MagSpring", "Bore", (0, follow, mz), (0, mag_end - 0.02, mz), mr - 0.011, seg=12, bevel=0)
    fy = Vector((0, follow, 0))
    g.box("FollowerLug", "Steel", axis + out * (mr - 0.006) + fy, (0.026, 0.03, 0.01), rot=(0, slot_deg, 0), bevel=0.002)
    g.cyl("Follower", "Steel", axis + out * (mr - 0.002) + fy, axis + out * (mr + 0.012) + fy, 0.013, seg=14,
          bevel=0.003)
    sleeve = g.lathe("MagSleeve", "Blued", [(0.0, 0.0), (mr + 0.003, 0.0), (mr + 0.003, 0.15), (mr + 0.008, 0.158),
                                            (mr + 0.008, 0.2), (mr + 0.003, 0.208), (mr + 0.003, 0.235),
                                            (mr - 0.006, 0.25), (0.0, 0.25)], (0, mag_end, mz), seg=24, bevel=0)
    g.cut(sleeve, *[kit.bm_cyl((math.cos(a) * (mr + 0.009), mag_end + 0.15, mz + math.sin(a) * (mr + 0.009)),
                               (math.cos(a) * (mr + 0.009), mag_end + 0.21, mz + math.sin(a) * (mr + 0.009)), 0.0035,
                               seg=6) for a in (2 * math.pi * k / 16 for k in range(16))])
    # Brass frame: flat sides, the bolt riding in its top, the hammer behind it.
    frame = outline(g, "Frame", "Brass", [
        (0.5, top + 0.004, "c"), (0.5, mz - 0.03, "c"), (0.488, z - 0.16), (0.455, z - 0.193), (0.41, z - 0.206),
        (0.15, z - 0.206), (0.075, z - 0.196), (0.03, z - 0.165), (0.003, z - 0.115), (-0.004, z - 0.03),
        (0.025, z + 0.018), (0.1, z + 0.034), (0.2, z + 0.04), (0.44, top + 0.004, "c")], 0.108, bevel=0.012, segs=3)
    g.cut(frame, kit.bm_box((0, 0.275, top + 0.012), (0.044, 0.29, 0.05)))
    g.box("Bolt", "Blued", (0, 0.27, top - 0.009), (0.04, 0.27, 0.024), bevel=0.004)
    outline(g, "Hammer", "CaseHard", [(0.125, z + 0.0), (0.122, z + 0.055), (0.1, z + 0.085), (0.055, z + 0.11),
                                     (0.0, z + 0.128, "c"), (-0.022, z + 0.115, "c"), (0.03, z + 0.08),
                                     (0.06, z + 0.045), (0.07, z + 0.0)], 0.04, bevel=0.005)
    loading_gate(g, "Gate", "Brass", 0.26, 0.42, z - 0.11, 0.05, 0.055)
    for i, (y, zz) in enumerate(((0.095, z - 0.01), (0.45, z - 0.165), (0.1, z - 0.16))):
        g.screw(f"Screw{i}", (0.054, y, zz), r=0.012, mirror=True)
    g.box("RingBar", "Blued", (-0.057, 0.2, z - 0.07), (0.008, 0.08, 0.012), bevel=0.002)
    torus(g, "SaddleRing", "Blued", (-0.062, 0.2, z - 0.07), (1, 0, 0), 0.034, 0.005)
    g.band("Lever", "Blued", [(0.46, z - 0.205), (0.33, z - 0.218), (0.17, z - 0.224), (0.105, z - 0.248),
                              (0.08, z - 0.3), (0.035, z - 0.338), (-0.045, z - 0.352), (-0.12, z - 0.337),
                              (-0.15, z - 0.292), (-0.13, z - 0.245), (-0.085, z - 0.2), (-0.04, z - 0.178)],
           0.026, 0.045, sub=3, bevel=0.007)
    outline(g, "Trigger", "Blued", [(0.055, z - 0.2), (0.06, z - 0.24), (0.045, z - 0.28), (0.028, z - 0.275),
                                   (0.036, z - 0.24), (0.034, z - 0.2)], 0.022, bevel=0.004)
    line = StockLine(0.02, -0.765, z + 0.004, z - 0.045, z - 0.395, z - 0.158, 0.042, 0.064)
    stock_loft(g, "Stock", "Walnut", line)
    crescent_plate(g, "ButtPlate", "Brass", line, depth=0.065, mid=0.014, lift=0.02)
    tang(g, "ButtTang", "Brass", line, 0.84, 1.0, upper=True, width=0.028)
    tang(g, "UpperTang", "Brass", line, 0.0, 0.2, upper=True)
    tang(g, "LowerTang", "Brass", line, 0.0, 0.22, upper=False)
    screw_top(g, "TangScrew", (0, *line.edge(0.12, True, 0.001)))


# Plainsbreaker: the rolling-block buffalo rifle ------------------------------------------

def plainsbreaker(g):
    """The rolling block: a heavy tapered octagon barrel, the rolling breech block and
    hammer on their big pins, a long brass tube scope on two mounts, plain walnut."""
    z = 0.2
    y0, muzzle = 0.42, 3.0
    r0, r1 = 0.05, 0.043
    g.barrel("Barrel", "BluedWorn", y0, muzzle, r0, z, sides=8, taper=r1)

    def barrel_top(y):
        return z + r0 + (r1 - r0) * (y - y0) / (muzzle - y0)

    # Globe front sight: a hooded post on a dovetail base.
    gy = muzzle - 0.09
    gt = barrel_top(gy)
    g.box("GlobeBase", "Blued", (0, gy, gt + 0.004), (0.032, 0.06, 0.01), bevel=0.003)
    g.box("GlobeNeck", "Blued", (0, gy, gt + 0.012), (0.012, 0.03, 0.012), bevel=0.002)
    g.lathe("Globe", "Blued", [(0.014, 0.0), (0.019, 0.0), (0.019, 0.05), (0.014, 0.05)], (0, gy - 0.025, gt + 0.034),
            seg=18, bevel=0)
    g.box("GlobePost", "Blued", (0, gy, gt + 0.026), (0.003, 0.004, 0.016), bevel=0)
    g.sphere("GlobeBead", "Brass", (0, gy, gt + 0.035), 0.0045)
    rcv = outline(g, "Receiver", "CaseHard", [
        (0.42, z + 0.05, "c"), (0.448, z + 0.035), (0.462, z - 0.02), (0.452, z - 0.085), (0.415, z - 0.135),
        (0.35, z - 0.163), (0.14, z - 0.165), (0.075, z - 0.15), (0.03, z - 0.118), (0.002, z - 0.075),
        (-0.006, z - 0.005), (0.03, z + 0.02), (0.09, z + 0.01), (0.15, z - 0.005), (0.2, z + 0.015),
        (0.235, z + 0.045), (0.27, z + 0.05, "c")], 0.12, bevel=0.012, segs=3)
    g.cut(rcv, kit.bm_box((0, 0.25, z + 0.07), (0.064, 0.32, 0.09)))
    # The rolling breech block with its serrated thumb spur, and the hammer that locks it.
    block = outline(g, "BreechBlock", "CaseHard", [
        (0.405, z + 0.04), (0.39, z + 0.056), (0.34, z + 0.064), (0.29, z + 0.066), (0.255, z + 0.074),
        (0.235, z + 0.092, "c"), (0.214, z + 0.088, "c"), (0.216, z + 0.055), (0.22, z + 0.0), (0.25, z - 0.06),
        (0.3, z - 0.1), (0.36, z - 0.1), (0.4, z - 0.06)], 0.058, bevel=0.006)
    g.cut(block, *[kit.bm_box((0, 0.238 - 0.007 * k, z + 0.09 - 0.006 * k), (0.07, 0.0035, 0.012), rot=(40, 0, 0))
                   for k in range(3)])
    outline(g, "Hammer", "CaseHard", [
        (0.208, z + 0.04), (0.195, z + 0.062), (0.165, z + 0.08), (0.12, z + 0.092), (0.08, z + 0.1, "c"),
        (0.066, z + 0.086, "c"), (0.105, z + 0.072), (0.13, z + 0.045), (0.135, z + 0.0), (0.125, z - 0.06),
        (0.15, z - 0.12), (0.2, z - 0.1), (0.215, z - 0.02)], 0.05, bevel=0.006)
    for name, (y, zz, r) in (("BlockPin", (0.31, z - 0.075, 0.03)), ("HammerPin", (0.15, z - 0.09, 0.027))):
        g.lathe(name, "Blued", [(0.0, 0.0), (r, 0.0), (r, 0.005), (r - 0.004, 0.009), (0.0, 0.009)], (0.058, y, zz),
                (1, 0, 0), seg=24, bevel=0, mirror=True)
        g.screw(name + "Screw", (0.066, y, zz), r=0.011, mirror=True)
    g.screw("TriggerPin", (0.06, 0.09, z - 0.135), r=0.009, mirror=True)
    g.band("Guard", "Blued", [(0.17, z - 0.162), (0.155, z - 0.215), (0.11, z - 0.262), (0.04, z - 0.278),
                              (-0.02, z - 0.258), (-0.055, z - 0.215), (-0.07, z - 0.17)], 0.02, 0.04, bevel=0.006)
    outline(g, "Trigger", "Blued", [(0.1, z - 0.16), (0.105, z - 0.2), (0.09, z - 0.24), (0.072, z - 0.236),
                                   (0.08, z - 0.2), (0.078, z - 0.16)], 0.022, bevel=0.004)
    # A short forend with a schnabel tip.
    fore_loft(g, "Forend", "Walnut", [(0.45, z - 0.035, 0.058, 0.035, 0.068, 2.4),
                                      (0.9, z - 0.035, 0.056, 0.035, 0.066, 2.4),
                                      (1.19, z - 0.033, 0.052, 0.033, 0.056, 2.4),
                                      (1.245, z - 0.036, 0.05, 0.03, 0.07, 2.3),
                                      (1.275, z - 0.038, 0.034, 0.02, 0.05, 2.1)])
    g.screw("ForendScrew", (0.056, 0.85, z - 0.05), r=0.01, role="Blued")
    # The long brass scope: eyepiece over the wrist, two mounts on the barrel.
    sz, sr = z + 0.132, 0.02
    s_front = 1.92
    g.cyl("ScopeTube", "Brass", (0, -0.08, sz), (0, s_front, sz), sr, seg=20, bevel=0)
    for k, y in enumerate((0.25, 1.1)):
        g.lathe(f"ScopeRidge{k}", "Brass", [(sr, 0.0), (sr + 0.004, 0.003), (sr + 0.004, 0.012), (sr, 0.015)],
                (0, y, sz), seg=20, bevel=0)
    eye = g.lathe("Eyepiece", "Brass", [(0.0, 0.0), (0.022, 0.0), (0.026, 0.006), (0.026, 0.06), (0.022, 0.085),
                                        (sr, 0.11), (0.0, 0.11)], (0, -0.19, sz), seg=20, bevel=0)
    g.cut(eye, kit.bm_cyl((0, -0.2, sz), (0, -0.184, sz), 0.017, seg=18))
    g.cyl("EyeLens", "Glass", (0, -0.186, sz), (0, -0.184, sz), 0.017, seg=18, bevel=0)
    obj = g.lathe("Objective", "Brass", [(0.0, 0.0), (sr, 0.0), (sr + 0.002, 0.03), (0.03, 0.12), (0.031, 0.17),
                                         (0.029, 0.18), (0.0, 0.18)], (0, s_front - 0.02, sz), seg=24, bevel=0)
    g.cut(obj, kit.bm_cyl((0, s_front + 0.14, sz), (0, s_front + 0.17, sz), 0.024, seg=20))
    g.cyl("Lens", "Glass", (0, s_front + 0.143, sz), (0, s_front + 0.146, sz), 0.024, seg=20, bevel=0)
    for k, my in enumerate((0.55, 1.6)):
        bt = barrel_top(my)
        g.box(f"MountBase{k}", "Blued", (0, my, bt + 0.006), (0.046, 0.07, 0.014), bevel=0.003)
        g.box(f"MountPost{k}", "Blued", (0, my, (bt + sz) / 2), (0.026, 0.04, sz - bt - 0.012), bevel=0.004)
        g.lathe(f"MountRing{k}", "Blued", [(sr, 0.0), (sr + 0.011, 0.0), (sr + 0.011, 0.04), (sr, 0.04)],
                (0, my - 0.02, sz), seg=20, bevel=0)
        screw_top(g, f"RingScrew{k}", (0, my, sz + sr + 0.009), r=0.008)
    for side in (1, -1):
        g.cyl(f"Windage{side}", "Blued", (side * 0.026, 0.55, sz - 0.01), (side * 0.05, 0.55, sz - 0.01), 0.0055, seg=10,
              bevel=0)
        g.cyl(f"WindageKnob{side}", "Blued", (side * 0.044, 0.55, sz - 0.01), (side * 0.056, 0.55, sz - 0.01), 0.013,
              seg=14, bevel=0.002)
    line = StockLine(0.02, -0.8, z + 0.018, z - 0.035, z - 0.385, z - 0.155, 0.043, 0.066)
    stock_loft(g, "Stock", "Walnut", line)
    butt_plate(g, "ButtPlate", "CaseHard", line)
    tang(g, "UpperTang", "CaseHard", line, 0.0, 0.18, upper=True)
    tang(g, "LowerTang", "Blued", line, 0.0, 0.16, upper=False)
    screw_top(g, "TangScrew", (0, *line.edge(0.11, True, 0.001)))


# Spiral Repeater: the Evans ------------------------------------------------------------

def spiral_repeater(g):
    """The Evans: a lever rifle whose buttstock holds an Archimedes-screw magazine, seen
    through a brass-framed window cut in the wood; a brass end cap with a crank."""
    z = 0.22
    muzzle = 2.34
    g.barrel("Barrel", "Blued", 0.52, muzzle, 0.04, z, sides=8)
    top = z + 0.04
    front_blade(g, "FrontSight", muzzle - 0.06, top)
    buckhorn(g, "RearSight", 0.88, top)
    rcv = outline(g, "Receiver", "CaseHard", [
        (0.53, top + 0.006, "c"), (0.53, z - 0.075, "c"), (0.515, z - 0.13), (0.47, z - 0.18), (0.39, z - 0.212),
        (0.17, z - 0.218), (0.09, z - 0.212), (0.03, z - 0.196), (0.002, z - 0.16), (-0.01, z - 0.09),
        (-0.008, z - 0.01), (0.03, z + 0.03), (0.13, top + 0.006, "c")], 0.112, bevel=0.012, segs=3)
    g.cut(rcv, kit.bm_box((0, 0.31, top + 0.02), (0.05, 0.3, 0.04)))
    g.box("DustCover", "Blued", (0, 0.31, top + 0.004), (0.05, 0.29, 0.012), bevel=0.004)
    g.cyl("CoverButton", "Blued", (0, 0.18, top + 0.008), (0, 0.18, top + 0.022), 0.012, seg=14, bevel=0.002)
    outline(g, "Hammer", "CaseHard", [(0.07, z - 0.02), (0.065, z + 0.04), (0.04, z + 0.075), (-0.012, z + 0.095, "c"),
                                     (-0.032, z + 0.084, "c"), (0.008, z + 0.054), (0.03, z + 0.01), (0.03, z - 0.03)],
              0.04, bevel=0.005)
    loading_gate(g, "Gate", "CaseHard", 0.3, 0.46, z - 0.115, 0.05, 0.056)
    for i, (y, zz) in enumerate(((0.12, z - 0.06), (0.47, z - 0.175), (0.08, z - 0.17), (0.22, z - 0.18))):
        g.screw(f"Screw{i}", (0.056, y, zz), r=0.012, mirror=True)
    g.band("Lever", "Blued", [(0.46, z - 0.212), (0.33, z - 0.225), (0.18, z - 0.232), (0.11, z - 0.258),
                              (0.085, z - 0.31), (0.04, z - 0.345), (-0.06, z - 0.355), (-0.16, z - 0.34),
                              (-0.21, z - 0.3), (-0.2, z - 0.262), (-0.13, z - 0.215), (-0.06, z - 0.185)],
           0.026, 0.045, sub=3, bevel=0.007)
    outline(g, "Trigger", "Blued", [(0.06, z - 0.21), (0.065, z - 0.25), (0.05, z - 0.29), (0.033, z - 0.285),
                                   (0.041, z - 0.25), (0.039, z - 0.21)], 0.022, bevel=0.004)
    fore_loft(g, "Forend", "Walnut", [(0.53, z - 0.03, 0.05, 0.03, 0.075, 2.3), (0.95, z - 0.03, 0.049, 0.03, 0.072, 2.3),
                                      (1.3, z - 0.028, 0.046, 0.028, 0.062, 2.3)])
    fore_loft(g, "ForendCap", "Blued", [(1.3, z - 0.028, 0.048, 0.03, 0.064, 2.3), (1.34, z - 0.028, 0.046, 0.028, 0.06, 2.3)],
              n=20, per=1, bevel=0.004)
    swivel(g, "FrontSwivel", 1.12, z - 0.1)
    # The stock and the spiral magazine running through it, seen through a brass-framed window.
    line = StockLine(0.0, -0.78, z + 0.01, z - 0.04, z - 0.4, z - 0.165, 0.05, 0.068)
    stock = stock_loft(g, "Stock", "Walnut", line)
    a = Vector((0, 0.02, z - 0.088))
    b = Vector((0, line.by + 0.004, z - 0.215))
    length = (b - a).length
    d = (b - a).normalized()
    tube = g.part("MagTube", "Blued", kit.bm_lathe([(0.033, 0.0), (0.039, 0.0), (0.039, length), (0.033, length)],
                                                   a, d, seg=20), bevel=0.0015, segs=1)
    p0, p1 = a + d * (length * 0.24), a + d * (length * 0.74)
    hw = 0.03
    window = stadium((p0.y, p0.z), (p1.y, p1.z), hw)
    g.cut(stock, bm_extrude_solid(window, 0.3))
    g.cut(tube, bm_extrude_solid(window, 0.3))
    bezel = bm_extrude_solid(stadium((p0.y, p0.z), (p1.y, p1.z), hw + 0.009), 0.004)
    for v in bezel.verts:
        v.co.x += line.at(line.s_at(v.co.y))[2] - 0.0012
    for part in g.part("Bezel", "Brass", bezel, bevel=0.0015, segs=1, mirror=True):
        g.cut(part, bm_extrude_solid(window, 0.3))
    fin = bm_helix_fin(length - 0.02, (length - 0.02) / 0.085, 0.009, 0.0315, 0.009, steps_per_turn=16)
    bmesh.ops.transform(fin, matrix=Matrix.Translation(a + d * 0.01) @ kit.axis_turn(d), verts=fin.verts)
    g.part("Spiral", "Brass", fin, bevel=0, smooth=50)
    g.cyl("SpiralCore", "Steel", a, b, 0.0095, seg=12, bevel=0)
    back = butt_plate(g, "ButtPlate", "CaseHard", line, thick=0.016)
    cap_at = Vector((0, back, b.z))
    g.lathe("EndCap", "Brass", [(0.0, 0.0), (0.046, 0.0), (0.046, 0.008), (0.04, 0.018), (0.022, 0.026), (0.0, 0.028)],
            cap_at, (0, -1, 0), seg=28, bevel=0)
    g.cyl("CrankHub", "Brass", cap_at + Vector((0, -0.024, 0)), cap_at + Vector((0, -0.038, 0)), 0.013, seg=14,
          bevel=0.002)
    g.box("CrankArm", "Brass", cap_at + Vector((0, -0.034, -0.03)), (0.016, 0.008, 0.068), bevel=0.003)
    g.cyl("CrankKnob", "Brass", cap_at + Vector((0, -0.036, -0.058)), cap_at + Vector((0, -0.06, -0.058)), 0.009,
          seg=12, bevel=0.002)
    tang(g, "UpperTang", "CaseHard", line, 0.0, 0.17, upper=True)
    tang(g, "LowerTang", "CaseHard", line, 0.0, 0.18, upper=False)
    swivel(g, "RearSwivel", line.edge(0.8, False)[0], line.edge(0.8, False)[1])


# Wheel Rifle: the Colt revolving rifle ----------------------------------------------------

def wheel_rifle(g):
    """The Colt 1855: a six-shot cylinder in a solid revolver frame on a long gun, the
    Root side hammer on the right, a loading lever under the barrel, brass furniture."""
    z = 0.22
    muzzle = 2.3
    nose = 0.44
    cr = 0.1
    cz = z - 0.062
    cy0, cy1 = 0.11, 0.35
    g.barrel("Barrel", "Blued", nose - 0.01, muzzle, 0.04, z, seg=24)
    g.cyl("BarrelFlats", "Blued", (0, nose - 0.01, z), (0, 0.66, z), 0.045 / math.cos(math.pi / 8), seg=8,
          roll=math.pi / 8, bevel=0.005)
    buckhorn(g, "RearSight", 0.8, z + 0.04)
    front_blade(g, "FrontSight", muzzle - 0.05, z + 0.04)
    rifle_cylinder(g, "Cylinder", "Blued", cy0, cy1, cr, cz, shots=6, chamber_at=0.62, chamber_r=0.2)
    g.cyl("Arbor", "Blued", (0, cy1, cz), (0, nose + 0.012, cz), 0.016, seg=14, bevel=0.002)
    g.cyl("ArborHead", "Blued", (0, nose + 0.004, cz), (0, nose + 0.026, cz), 0.022, seg=16, bevel=0.003)
    frame = outline(g, "Frame", "CaseHard", [
        (nose - 0.02, z + 0.058, "c"), (nose + 0.01, z + 0.04), (nose + 0.014, z - 0.04), (nose, z - 0.11),
        (nose - 0.035, z - 0.165), (nose - 0.09, z - 0.188), (0.12, z - 0.19), (0.07, z - 0.18), (0.03, z - 0.15),
        (0.004, z - 0.1), (-0.006, z - 0.02), (0.02, z + 0.035), (0.07, z + 0.058, "c")], 0.13, bevel=0.01, segs=2)
    g.cut(frame, bm_extrude_solid(rounded_rect(cy0 - 0.004, cy1 + 0.004, cz - cr - 0.004, cz + cr + 0.004, 0.035), 0.3),
          kit.bm_box((0, 0.25, z + 0.062), (0.012, 0.36, 0.012)))
    # The Root side hammer, outside the frame on the right.
    hx = 0.077
    hammer = outline(g, "Hammer", "CaseHard", [
        (0.1, z + 0.02), (0.104, z - 0.005), (0.09, z - 0.04), (0.07, z - 0.066), (0.04, z - 0.07), (0.022, z - 0.05),
        (0.02, z - 0.01), (0.0, z + 0.05), (-0.03, z + 0.1, "c"), (-0.012, z + 0.114, "c"), (0.025, z + 0.08),
        (0.06, z + 0.048), (0.085, z + 0.036)], 0.018, x=hx, bevel=0.004)
    # Grooves across the thumb spur's top edge.
    g.cut(hammer, *[kit.bm_box((hx, -0.012 + 0.037 * t, z + 0.114 - 0.034 * t), (0.04, 0.003, 0.008), rot=(-42.5, 0, 0))
                    for t in (0.2, 0.42, 0.64)])
    g.screw("HammerScrew", (hx + 0.009, 0.055, z - 0.035), r=0.013)
    for i, (y, zz) in enumerate(((0.405, z - 0.13), (0.06, z - 0.15), (0.42, z + 0.01))):
        g.screw(f"Screw{i}", (0.064, y, zz), r=0.012, mirror=True)
    # Loading lever under the barrel's flats, latched at its front.
    outline(g, "LoadLever", "Blued", [(nose + 0.012, z - 0.047), (0.56, z - 0.047), (0.578, z - 0.06),
                                     (0.565, z - 0.08), (0.5, z - 0.085), (nose + 0.012, z - 0.078)], 0.026, bevel=0.004)
    g.box("LeverCatch", "Blued", (0, 0.57, z - 0.045), (0.016, 0.02, 0.012), bevel=0.002)
    g.screw("LeverScrew", (0.013, nose + 0.035, z - 0.064), r=0.009)
    fore_loft(g, "Forend", "Walnut", [(0.59, z - 0.03, 0.05, 0.032, 0.07, 2.3), (1.0, z - 0.03, 0.049, 0.032, 0.068, 2.3),
                                      (1.3, z - 0.028, 0.046, 0.03, 0.06, 2.3)], per=2)
    fore_loft(g, "ForendCap", "Brass", [(1.3, z - 0.028, 0.048, 0.032, 0.062, 2.3),
                                        (1.34, z - 0.028, 0.046, 0.03, 0.058, 2.3)], n=20, per=1, bevel=0.004)
    fore_loft(g, "Band", "Brass", [(1.12, z - 0.012, 0.053, 0.056, 0.078, 2.6), (1.16, z - 0.012, 0.053, 0.056, 0.078, 2.6)],
              n=24, per=1, bevel=0.004)
    swivel(g, "FrontSwivel", 1.14, z - 0.09, role="Brass")
    g.band("Guard", "Brass", [(0.21, z - 0.188), (0.19, z - 0.235), (0.14, z - 0.28), (0.07, z - 0.296),
                              (0.01, z - 0.276), (-0.025, z - 0.235), (-0.04, z - 0.195), (-0.08, z - 0.18)],
           0.022, 0.044, sub=3, bevel=0.006)
    outline(g, "Trigger", "Blued", [(0.13, z - 0.19), (0.135, z - 0.23), (0.12, z - 0.265), (0.103, z - 0.26),
                                   (0.111, z - 0.23), (0.109, z - 0.19)], 0.022, bevel=0.004)
    line = StockLine(0.0, -0.765, z + 0.012, z - 0.04, z - 0.39, z - 0.165, 0.044, 0.066)
    stock_loft(g, "Stock", "Walnut", line)
    crescent_plate(g, "ButtPlate", "Brass", line, depth=0.05, mid=0.014)
    tang(g, "UpperTang", "CaseHard", line, 0.0, 0.17, upper=True)
    tang(g, "LowerTang", "Brass", line, 0.0, 0.2, upper=False)
    swivel(g, "RearSwivel", line.edge(0.8, False)[0], line.edge(0.8, False)[1], role="Brass")


# Bull Hunter: the big-game double rifle ----------------------------------------------------

BULL_HALF = [(0.0, 0.36), (0.2, 0.4), (0.5, 0.46), (0.78, 0.62), (0.96, 0.92, "c"), (0.8, 0.56), (0.56, 0.3),
             (0.3, 0.2), (0.3, 0.02), (0.22, -0.3), (0.13, -0.62), (0.0, -0.7)]


def bull_head_pts(cy, cz, s):
    """A bull's skull seen from the front, horns swept up: an outline in (y, z)."""
    right = [(cy + p[0] * s, cz + p[1] * s) + tuple(p[2:]) for p in BULL_HALF]
    left = [(cy - p[0] * s, cz + p[1] * s) + tuple(p[2:]) for p in reversed(BULL_HALF[1:-1])]
    return right + left


def bull_hunter(g):
    """The big-game double: two massive barrels with a quarter rib and express sights,
    a round-bodied engraved action inlaid in gold, a walnut pistol-grip stock with a
    cheek piece and a leather recoil pad."""
    z = 0.19
    breech, knuckle, muzzle = 0.27, 0.45, 2.25
    for side, sx in (("R", 1), ("L", -1)):
        tilted_barrel(g, "Barrel" + side, "Blued", (sx * 0.054, breech, z), (sx * 0.046, muzzle, z), 0.054, 0.045)
        g.lathe("ChamberLine" + side, "Gold", [(0.0538, 0.0), (0.0556, 0.0), (0.0556, 0.006), (0.0538, 0.006)],
                (sx * 0.054, breech + 0.035, z), seg=24, bevel=0)
    outline(g, "TopRib", "Blued", [(breech + 0.01, z + 0.062, "c"), (muzzle - 0.01, z + 0.052, "c"),
                                  (muzzle - 0.01, z + 0.02, "c"), (breech + 0.01, z + 0.02, "c")], 0.028, bevel=0.004)
    outline(g, "UnderRib", "Blued", [(breech + 0.01, z - 0.02, "c"), (muzzle - 0.01, z - 0.02, "c"),
                                    (muzzle - 0.01, z - 0.05, "c"), (breech + 0.01, z - 0.06, "c")], 0.028, bevel=0.004)
    # Quarter rib with express sights: a standing V and two folding leaves.
    outline(g, "QuarterRib", "Blued", [(breech + 0.005, z + 0.078, "c"), (0.74, z + 0.075, "c"), (0.78, z + 0.062),
                                      (0.78, z + 0.03, "c"), (breech + 0.005, z + 0.03, "c")], 0.05, bevel=0.005)
    leaf = g.box("SightLeaf", "Blued", (0, 0.5, z + 0.094), (0.05, 0.008, 0.034), bevel=0.002)
    g.cut(leaf, kit.bm_box((0, 0.5, z + 0.111), (0.017, 0.03, 0.017), rot=(0, 45, 0)))
    g.box("SightLine", "Gold", (0, 0.4955, z + 0.09), (0.003, 0.002, 0.016), bevel=0)
    g.cyl("LeafHinge", "Blued", (-0.026, 0.54, z + 0.083), (0.026, 0.54, z + 0.083), 0.006, seg=10, bevel=0)
    for k in range(2):
        g.box(f"FoldLeaf{k}", "Blued", (0, 0.568 + 0.012 * k, z + 0.081 + 0.005 * k), (0.046 - 0.006 * k, 0.05, 0.005),
              bevel=0.0015)
    outline(g, "FrontRamp", "Blued", [(muzzle - 0.14, z + 0.053, "c"), (muzzle - 0.06, z + 0.07),
                                     (muzzle - 0.02, z + 0.07, "c"), (muzzle - 0.02, z + 0.05, "c")], 0.022, bevel=0.003)
    g.sphere("FrontBead", "Gold", (0, muzzle - 0.035, z + 0.08), 0.01)
    # The round-bodied action: flat engraved sides, its belly rounded off underneath, the
    # bar running forward under the barrels to the knuckle, fences round their breeches.
    act_half = 0.105
    act = outline(g, "Action", "SilverEngraved", [
        (knuckle - 0.01, z - 0.016, "c"), (knuckle + 0.005, z - 0.045), (knuckle - 0.002, z - 0.08),
        (knuckle - 0.03, z - 0.1), (0.35, z - 0.107), (0.26, z - 0.118), (0.16, z - 0.135), (0.08, z - 0.14),
        (0.03, z - 0.128), (0.0, z - 0.095), (-0.015, z - 0.04), (-0.008, z + 0.02), (0.06, z + 0.03),
        (0.17, z + 0.04), (breech - 0.03, z + 0.048), (breech, z + 0.05, "c"), (breech, z - 0.016, "c")],
        2 * act_half, bevel=0.016, segs=3)
    g.cut(act, *round_bottom_cutters(act_half + 0.001, z - 0.08, z - 0.165, -0.05, knuckle + 0.05))
    for side, sx in (("R", 1), ("L", -1)):
        g.lathe("Fence" + side, "SilverEngraved", [(0.0, 0.0), (0.03, 0.004), (0.047, 0.016), (0.056, 0.034),
                                                    (0.058, 0.05), (0.0, 0.05)], (sx * 0.054, breech - 0.05, z),
                seg=20, bevel=0)
    g.box("TopLever", "SilverEngraved", (0.022, 0.085, z + 0.038), (0.026, 0.12, 0.01), rot=(4, 0, 12), bevel=0.004)
    g.cyl("TopLeverPin", "Gold", (0, 0.135, z + 0.038), (0, 0.135, z + 0.049), 0.012, seg=14, bevel=0.002)
    # Gold inlay: a border round each side panel and a bull's skull in it.
    g.band("GoldLine", "Gold", [(0.03, z + 0.018), (0.008, z - 0.01), (0.01, z - 0.055), (0.05, z - 0.073),
                                (0.26, z - 0.072), (0.4, z - 0.068), (knuckle - 0.022, z - 0.05),
                                (knuckle - 0.025, z - 0.025)], 0.004, 0.004, x=act_half, mirror=True, bevel=0)
    bull_s = 0.064
    bull_y, bull_z = 0.2, z - 0.026
    bull = g.part("Bull", "Gold", bm_extrude_solid(kit.spline(bull_head_pts(bull_y, bull_z, bull_s), sub=3), 0.004, act_half),
                  bevel=0, mirror=True)
    for part, sx in zip(bull, (1, -1)):
        g.cut(part, *[kit.bm_cyl((sx * 0.09, bull_y + ey * 0.14 * bull_s, bull_z), (sx * 0.12, bull_y + ey * 0.14 * bull_s,
                                                                                   bull_z), 0.06 * bull_s, seg=8)
                      for ey in (1, -1)])
    # Forend with an ebony tip and its push-rod catch; two triggers in a long-tang guard.
    fore_loft(g, "Forend", "Walnut", [(knuckle, z - 0.045, 0.094, 0.045, 0.07, 2.6), (0.75, z - 0.045, 0.092, 0.045, 0.07, 2.6),
                                        (1.05, z - 0.042, 0.082, 0.042, 0.058, 2.5),
                                        (1.1, z - 0.04, 0.074, 0.04, 0.05, 2.4)], per=2)
    fore_loft(g, "ForendTip", "Ebony", [(1.1, z - 0.04, 0.075, 0.04, 0.051, 2.4), (1.14, z - 0.04, 0.07, 0.036, 0.046, 2.4),
                                        (1.16, z - 0.042, 0.05, 0.025, 0.032, 2.2)], per=2)
    g.cyl("PushRod", "Blued", (0, 1.14, z - 0.075), (0, 1.17, z - 0.075), 0.009, seg=12, bevel=0.002)
    for i, y in enumerate((0.15, 0.09)):
        outline(g, f"Trigger{i}", "BluedEngraved", [(y, z - 0.125), (y + 0.006, z - 0.165), (y - 0.008, z - 0.2),
                                                   (y - 0.024, z - 0.195), (y - 0.016, z - 0.165), (y - 0.018, z - 0.125)],
                  0.024, bevel=0.004)
    line = StockLine(0.0, -0.74, z + 0.026, z - 0.02, z - 0.34, z - 0.115, 0.044, 0.067,
                     pistol=(-0.115, 0.125, 0.05, 0.14))
    guard = [(0.24, z - 0.115), (0.19, z - 0.14), (0.15, z - 0.21), (0.08, z - 0.237), (0.01, z - 0.225),
             (-0.02, z - 0.19)]
    guard += [line.edge(line.s_at(y), False, 0.002) for y in (-0.045, -0.07, -0.088)]
    g.band("Guard", "BluedEngraved", guard, 0.02, 0.05, bevel=0.006)
    stock = g.loft("Stock", "Walnut", line.stations(count=30), n=24, per=1, bevel=0.0, smooth=50)
    # Pistol-grip cap: a skin of the grip's bottom, sliced flat.
    gs = line.s_at(line.pistol[0])
    y, c, w, up, down = line.at(gs)
    low = c - down
    cap = g.loft("GripCap", "BluedEngraved", line.stations(gs - 0.12, gs + 0.12, 9, 0.003), n=24, per=1, bevel=0.002)
    g.cut(cap, kit.bm_box((0, y, low + 0.511), (0.3, 0.4, 1.0)), kit.bm_box((0, y, low - 0.5), (0.3, 0.4, 1.0)))
    g.cut(stock, kit.bm_box((0, y, low - 0.496), (0.3, 0.4, 1.0)))
    # Cheek piece on the left of the comb, recoil pad on the butt.
    cy_, cc, cw, cup, cdown = line.at(0.55)
    g.sphere("CheekPiece", "Walnut", (-(cw - 0.014), cy_, cc + cup * 0.3), 1.0, scale=(0.03, 0.2, cup * 0.5),
             seg=(24, 12))
    by = line.by
    g.loft("PadSpacer", "Dark", [butt_ring(line, by + 0.001, 0.003), butt_ring(line, by - 0.006, 0.003)], n=24, per=1,
           bevel=0.0)
    g.loft("RecoilPad", "Leather", [butt_ring(line, by - 0.006, 0.003), butt_ring(line, by - 0.05, 0.003)], n=24, per=1,
           bevel=0.012, segs=3)
    tang(g, "TopTang", "SilverEngraved", line, 0.0, 0.14, upper=True, width=0.034)
    sy, sz_ = line.edge(line.s_at(-0.045), True, 0.004)
    g.box("Safety", "Gold", (0, sy, sz_), (0.016, 0.03, 0.008), bevel=0.003)
    swivel(g, "RearSwivel", line.edge(0.82, False)[0], line.edge(0.82, False)[1])
    g.box("SwivelLug", "Blued", (0, 1.6, z - 0.062), (0.016, 0.04, 0.012), bevel=0.003)
    torus(g, "FrontSwivel", "Blued", (0, 1.6, z - 0.088), (1, 0, 0), 0.02, 0.0045, seg=16)


# Long Sermon: the Whitworth sharpshooter --------------------------------------------------

def long_sermon(g):
    """The Whitworth: a long hexagonal barrel with a hexagonal bore, a full-length
    telescope on the LEFT side, a percussion side lock, ebony and engraved silver."""
    z = 0.2
    breech, muzzle = 0.26, 3.15
    a0, a1 = 0.04, 0.033
    hex_barrel(g, "Barrel", "Blued", breech, muzzle, a0, a1, z)

    def barrel_top(y):
        return z + a0 + (a1 - a0) * (y - breech) / (muzzle - breech)

    front_blade(g, "FrontSight", muzzle - 0.06, barrel_top(muzzle - 0.06), role="Silver")
    ladder_sight(g, "RearSight", 0.6, barrel_top(0.6))
    # Full-length ebony stock: the wrist, the lock panel, then the forend to near the muzzle.
    line = StockLine(0.02, -0.78, z - 0.005, z - 0.05, z - 0.4, z - 0.15, 0.043, 0.064)
    stock_loft(g, "Stock", "Ebony", line)
    nose = 2.8
    fore = fore_loft(g, "Forestock", "Ebony", [
        (-0.04, z - 0.078, 0.042, 0.072, 0.072, 2.1), (0.03, z - 0.078, 0.045, 0.074, 0.074, 2.2),
        (0.14, z - 0.07, 0.052, 0.07, 0.07, 2.4), (0.3, z - 0.06, 0.052, 0.06, 0.068, 2.4),
        (0.45, z - 0.04, 0.05, 0.04, 0.058, 2.4), (1.4, z - 0.037, 0.05, 0.037, 0.058, 2.4),
        (nose, z - 0.033, 0.046, 0.033, 0.054, 2.4)], per=3)
    rod_z = z - 0.088
    g.cut(fore, kit.bm_cyl((0, 0.5, rod_z), (0, nose + 0.1, rod_z), 0.0125, seg=14))
    fore_loft(g, "NoseCap", "SilverEngraved", [(nose - 0.004, z - 0.033, 0.0485, 0.035, 0.0565, 2.4),
                                               (nose + 0.04, z - 0.033, 0.047, 0.034, 0.054, 2.4)], n=20, per=1,
              bevel=0.004)
    g.cyl("Ramrod", "Steel", (0, 0.5, rod_z), (0, nose + 0.05, rod_z), 0.0105, seg=12, bevel=0)
    g.lathe("RamrodHead", "Silver", [(0.0, 0.0), (0.0105, 0.0), (0.016, 0.03), (0.016, 0.05), (0.012, 0.058), (0.0, 0.06)],
            (0, nose + 0.04, rod_z), seg=16, bevel=0)
    for k, y in enumerate((1.05, 1.95, 2.6)):
        g.lathe(f"RodPipe{k}", "Silver", [(0.0105, 0.0), (0.016, 0.004), (0.016, 0.046), (0.0105, 0.05)],
                (0, y, rod_z), seg=14, bevel=0)
    for k, y in enumerate((1.5, 2.3)):
        bt, fb = barrel_top(y), z - 0.037 - 0.058
        cc, half = (bt + fb) / 2, (bt - fb) / 2 + 0.004
        fore_loft(g, f"Band{k}", "SilverEngraved", [(y, cc, 0.055, half, half, 2.8), (y + 0.04, cc, 0.055, half, half, 2.8)],
                  n=24, per=1, bevel=0.004)
    # Breech: tang, bolster and nipple; the lock plate and a goose-neck hammer on the right.
    tang(g, "BreechTang", "Blued", line, 0.0, 0.17, upper=True, width=0.03)
    g.cyl("Bolster", "Blued", (0.03, 0.255, z - 0.004), (0.064, 0.255, z - 0.004), 0.016, seg=16, bevel=0.003)
    g.cyl("Nipple", "Steel", (0.058, 0.255, z + 0.008), (0.058, 0.255, z + 0.03), 0.0075, 0.0055, seg=10, bevel=0)
    outline(g, "LockPlate", "SilverEngraved", [
        (0.31, z - 0.035), (0.295, z - 0.008), (0.2, z - 0.006), (0.06, z - 0.012), (-0.03, z - 0.03),
        (-0.075, z - 0.05, "c"), (-0.03, z - 0.07), (0.06, z - 0.088), (0.2, z - 0.085), (0.295, z - 0.07),
        (0.315, z - 0.052)], 0.01, x=0.053, bevel=0.003)
    outline(g, "SidePlate", "SilverEngraved", [
        (0.26, z - 0.045), (0.2, z - 0.025), (0.05, z - 0.03), (-0.06, z - 0.05, "c"), (0.05, z - 0.075),
        (0.2, z - 0.075)], 0.008, x=-0.052, bevel=0.003)
    for i, y in enumerate((0.21, 0.0)):
        g.screw(f"LockScrew{i}", (-0.057, y, z - 0.05), r=0.01, role="Silver", side=-1)
    # Goose-neck hammer: tumbler boss low on the plate, the neck rising to a cupped
    # nose over the nipple, the spur sweeping back.
    outline(g, "Hammer", "SilverEngraved", [
        (0.272, z + 0.055, "c"), (0.272, z + 0.03, "c"), (0.245, z + 0.028), (0.232, z + 0.022), (0.222, z + 0.008),
        (0.212, z - 0.012), (0.203, z - 0.03), (0.19, z - 0.052), (0.172, z - 0.058), (0.155, z - 0.05),
        (0.146, z - 0.03), (0.142, z - 0.01), (0.13, z + 0.02), (0.112, z + 0.05, "c"), (0.106, z + 0.064, "c"),
        (0.128, z + 0.052), (0.15, z + 0.028), (0.165, z + 0.012), (0.178, z + 0.008), (0.19, z + 0.02),
        (0.2, z + 0.04), (0.215, z + 0.056), (0.24, z + 0.064)], 0.016, x=0.062, bevel=0.004)
    g.screw("Tumbler", (0.071, 0.175, z - 0.03), r=0.011, role="Silver")
    g.screw("MainScrew", (0.059, 0.29, z - 0.055), r=0.009, role="Silver")
    g.screw("TailScrew", (0.059, 0.0, z - 0.05), r=0.009, role="Silver")
    guard = [(0.25, z - 0.13), (0.2, z - 0.152), (0.16, z - 0.205), (0.1, z - 0.232), (0.04, z - 0.222), (0.0, z - 0.185)]
    guard += [line.edge(line.s_at(y), False, 0.004) for y in (-0.03, -0.09, -0.15)]
    g.band("Guard", "SilverEngraved", guard, 0.02, 0.04, bevel=0.005)
    g.sweep("GuardScroll", "SilverEngraved", kit.spiral((-0.03, z - 0.205), 0.004, 0.024, 1.2, 0.0, start=math.pi * 0.25),
            0.006, seg=8)
    outline(g, "Trigger", "Silver", [(0.13, z - 0.14), (0.135, z - 0.18), (0.12, z - 0.215), (0.103, z - 0.21),
                                    (0.111, z - 0.18), (0.109, z - 0.14)], 0.02, bevel=0.004)
    crescent_plate(g, "ButtPlate", "SilverEngraved", line, depth=0.04, mid=0.014)
    side_plaque(g, "Escutcheon", "SilverEngraved", line, -0.44, 0.01, 0.034)
    # The telescope on the left, its eye over the wrist: a bracket on the stock behind,
    # a clamp on the barrel ahead.
    sx, sz, sr = -0.082, z + 0.046, 0.0185
    s0, s1 = -0.08, 1.32
    g.cyl("ScopeTube", "Blued", (sx, s0, sz), (sx, s1, sz), sr, seg=20, bevel=0)
    eye = g.lathe("Eyepiece", "Silver", [(0.0, 0.0), (0.02, 0.0), (0.024, 0.006), (0.024, 0.07), (0.02, 0.09),
                                         (sr, 0.11), (0.0, 0.11)], (sx, s0 - 0.1, sz), seg=20, bevel=0)
    g.cut(eye, kit.bm_cyl((sx, s0 - 0.11, sz), (sx, s0 - 0.094, sz), 0.015, seg=18))
    g.cyl("EyeLens", "Glass", (sx, s0 - 0.096, sz), (sx, s0 - 0.094, sz), 0.015, seg=18, bevel=0)
    obj = g.lathe("Objective", "Silver", [(0.0, 0.0), (sr, 0.0), (sr + 0.002, 0.02), (0.026, 0.08), (0.027, 0.12),
                                          (0.025, 0.13), (0.0, 0.13)], (sx, s1 - 0.01, sz), seg=24, bevel=0)
    g.cut(obj, kit.bm_cyl((sx, s1 + 0.1, sz), (sx, s1 + 0.13, sz), 0.02, seg=20))
    g.cyl("Lens", "Glass", (sx, s1 + 0.103, sz), (sx, s1 + 0.106, sz), 0.02, seg=20, bevel=0)
    for k, y in enumerate((0.02, 0.95)):
        g.lathe(f"ScopeRing{k}", "Silver", [(sr, 0.0), (sr + 0.008, 0.0), (sr + 0.008, 0.04), (sr, 0.04)],
                (sx, y - 0.02, sz), seg=20, bevel=0)
    side_plaque(g, "RearBracket", "SilverEngraved", line, -0.06, -0.01, 0.026, stretch=1.3, side=-1)
    g.sweep("RearStrut", "Silver", [(-0.048, -0.055, z - 0.09), (-0.058, -0.03, z - 0.035), (-0.07, 0.0, z + 0.005),
                                    (-0.076, 0.015, z + 0.024)], 0.007, seg=10)
    g.cyl("ElevScrew", "Silver", (sx, 0.02, sz + sr), (sx, 0.02, sz + 0.044), 0.005, seg=10, bevel=0)
    g.cyl("ElevKnob", "Silver", (sx, 0.02, sz + 0.036), (sx, 0.02, sz + 0.05), 0.012, seg=14, bevel=0.002)
    g.box("FrontClamp", "SilverEngraved", (-0.052, 0.95, z + 0.026), (0.044, 0.05, 0.022), bevel=0.003)
    screw_top(g, "ClampScrew", (-0.058, 0.95, z + 0.037), r=0.008, role="Silver")


# Stormcaller: the legend ----------------------------------------------------------------

def stormcaller(g):
    """A lever rifle made legend: a big-loop lever for spin-cocking, an etched barrel
    with a starsteel line down each side, a short starsteel-edged blade under the muzzle,
    an engraved gold receiver with a starsteel star, black walnut and gold."""
    z = 0.22
    muzzle = 2.45
    g.barrel("Barrel", "BluedEngraved", 0.5, muzzle, 0.042, z, sides=8)
    top = z + 0.042
    g.box("StarLine", "GlowStar", (0.0428, 1.47, z), (0.003, 1.7, 0.008), bevel=0, mirror=True)
    front_blade(g, "FrontSight", muzzle - 0.06, top, role="Gold")
    buckhorn(g, "RearSight", 0.92, top, role="BluedEngraved")
    mz, mr = z - 0.08, 0.03
    g.cyl("Magazine", "Blued", (0, 0.5, mz), (0, 2.19, mz), mr, seg=18, bevel=0.003)
    fz = (top + mz - 0.04) / 2
    fore_loft(g, "Forend", "Ebony", [(0.53, fz, 0.054, 0.06, 0.055, 2.3), (0.9, fz, 0.056, 0.062, 0.055, 2.3),
                                     (1.25, fz, 0.054, 0.058, 0.052, 2.3)], n=18, per=2)
    fore_loft(g, "ForendCap", "Gold", [(1.25, fz, 0.058, 0.062, 0.056, 2.3), (1.29, fz, 0.056, 0.06, 0.054, 2.3)],
              n=18, per=1, bevel=0.004)
    # Front band round barrel and magazine; it carries the blade.
    bc = (top + mz - mr) / 2
    half = (top - mz + mr) / 2 + 0.006
    fore_loft(g, "FrontBand", "Gold", [(2.17, bc - 0.01, 0.05, half, half + 0.02, 2.6),
                                       (2.23, bc - 0.01, 0.05, half, half + 0.02, 2.6)], n=24, per=1, bevel=0.005)
    zb = mz - mr - 0.006
    outline(g, "Blade", "Steel", [(2.16, zb, "c"), (2.5, zb), (2.58, zb - 0.008), (2.66, zb - 0.03, "c"),
                                 (2.58, zb - 0.046), (2.4, zb - 0.052), (2.22, zb - 0.05), (2.16, zb - 0.042, "c")],
              0.012, bevel=0.003)
    g.band("BladeEdge", "GlowStar", [(2.23, zb - 0.0495), (2.4, zb - 0.0515), (2.58, zb - 0.0455), (2.655, zb - 0.031)],
           0.005, 0.0135, bevel=0)
    # Engraved gold receiver with a side plate and a starsteel star.
    outline(g, "Receiver", "GoldEngraved", [
        (0.53, z + 0.047, "c"), (0.53, z - 0.15, "c"), (0.515, z - 0.185), (0.48, z - 0.205), (0.16, z - 0.207),
        (0.085, z - 0.197), (0.035, z - 0.165), (0.005, z - 0.11), (-0.005, z - 0.03), (0.03, z + 0.017),
        (0.13, z + 0.035), (0.46, z + 0.047, "c")], 0.11, bevel=0.012, segs=3)
    outline(g, "SidePlate", "GoldEngraved", [(0.3, z + 0.012), (0.3, z - 0.16), (0.1, z - 0.165), (0.045, z - 0.12),
                                            (0.035, z - 0.04), (0.08, z + 0.005)], 0.004, x=0.056, bevel=0.0015,
              mirror=True)
    g.lathe("Medallion", "Blued", [(0.0, 0.0), (0.028, 0.0), (0.028, 0.003), (0.025, 0.005), (0.0, 0.005)],
            (0.057, 0.17, z - 0.075), (1, 0, 0), seg=24, bevel=0, mirror=True)
    g.part("Star", "GlowStar", bm_extrude_solid(star_pts(0.17, z - 0.075, 0.022, 0.009), 0.004, 0.0615), bevel=0,
           mirror=True)
    loading_gate(g, "Gate", "GoldEngraved", 0.33, 0.49, z - 0.115, 0.05, 0.056)
    for i, (y, zz) in enumerate(((0.06, z - 0.03), (0.45, z - 0.175), (0.27, z - 0.15))):
        g.screw(f"Screw{i}", (0.058, y, zz), r=0.011, mirror=True)
    g.box("RingBar", "Gold", (-0.057, 0.2, z - 0.07), (0.008, 0.08, 0.012), bevel=0.002)
    torus(g, "SaddleRing", "Gold", (-0.062, 0.2, z - 0.07), (1, 0, 0), 0.034, 0.005)
    outline(g, "Hammer", "BluedEngraved", [(0.06, z - 0.02), (0.055, z + 0.04), (0.03, z + 0.07), (-0.02, z + 0.09, "c"),
                                          (-0.038, z + 0.08, "c"), (0.0, z + 0.05), (0.02, z + 0.01), (0.02, z - 0.03)],
              0.04, bevel=0.005)
    # The big loop: room for the whole hand to spin the rifle round it.
    g.band("Lever", "BluedEngraved", [(0.46, z - 0.205), (0.32, z - 0.218), (0.17, z - 0.226), (0.115, z - 0.255),
                                      (0.1, z - 0.32), (0.075, z - 0.39), (0.01, z - 0.44), (-0.08, z - 0.45),
                                      (-0.16, z - 0.42), (-0.205, z - 0.35), (-0.195, z - 0.28), (-0.15, z - 0.225),
                                      (-0.09, z - 0.19)], 0.03, 0.046, sub=3, bevel=0.008)
    outline(g, "Trigger", "Gold", [(0.07, z - 0.2), (0.075, z - 0.24), (0.06, z - 0.28), (0.045, z - 0.275),
                                  (0.05, z - 0.24), (0.05, z - 0.2)], 0.024, bevel=0.004)
    line = StockLine(0.02, -0.765, z + 0.004, z - 0.045, z - 0.4, z - 0.16, 0.043, 0.065)
    stock_loft(g, "Stock", "Ebony", line)
    crescent_plate(g, "ButtPlate", "Gold", line, depth=0.06, mid=0.014)
    tang(g, "UpperTang", "GoldEngraved", line, 0.0, 0.2, upper=True)
    tang(g, "LowerTang", "GoldEngraved", line, 0.0, 0.2, upper=False)


GUNS = [
    entry("TrailbossRepeater", "Trailboss Repeater", "Rifle", 1, "Common", "Frontier",
          "The 1873 lever repeater: RDR2's Lancaster, Rooster Cogburn's spin-cock",
          "Lever Rush: four quick shots", trailboss_repeater),
    entry("Brassback", "Brassback", "Rifle", 1, "Rare", "Frontier brass",
          "The Henry 1860: RDR2's Litchfield, the rifle you load on Sunday and shoot all week",
          "Sunday Load: empties the whole sixteen-round tube in one sweeping volley", brassback),
    entry("Plainsbreaker", "Plainsbreaker", "Rifle", 2, "Common", "Buffalo hunter",
          "The rolling-block buffalo rifle: RDR2's Rolling Block, Quigley Down Under",
          "Long Shot: a braced, scoped shot that pierces every enemy in a line", plainsbreaker),
    entry("SpiralRepeater", "Spiral Repeater", "Rifle", 2, "Rare", "Frontier oddity",
          "The Evans repeater (RDR2) and its Archimedes-screw magazine in the stock",
          "Crank the Spiral: winds the magazine and fires a long unbroken string of shots", spiral_repeater),
    entry("WheelRifle", "Wheel Rifle", "Rifle", 3, "Rare", "Frontier oddity",
          "The Colt 1855 revolving rifle: a revolver's cylinder on a long gun",
          "Chain Fire: all six chambers go off at once in a wide spray", wheel_rifle),
    entry("BullHunter", "Bull Hunter", "Rifle", 3, "Epic", "Big game",
          "The big-bore double rifle: RDR2's Elephant Rifle, Hunt's Nitro Express",
          "Right and Left: both barrels at once, a huge hit that knocks the target flat", bull_hunter),
    entry("LongSermon", "Long Sermon", "Rifle", 4, "Epic", "Sharpshooter",
          "The Whitworth rifle: hexagonal bore, side-mounted Davidson telescope",
          "The Sermon: a slow, steady aimed shot that never misses and crits at any range", long_sermon),
    entry("Stormcaller", "Stormcaller", "Rifle", 4, "Legendary", "Starsteel legend",
          "Rooster Cogburn's big-loop spin-cock rifle, the Dark Tower's gunslingers",
          "Storm Spin: spin-cocks through the magazine, each shot trailing starsteel lightning", stormcaller),
]
