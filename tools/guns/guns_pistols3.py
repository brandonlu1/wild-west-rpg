"""Pistols, round 3: Wild West sidearms, detailed and polished (gunkit3).

Grip space: origin in the hand, +Y the muzzle, +Z up. The bore runs 0.32 above
the hand and the muzzle about 1.3 ahead, as the game's pistol prop does.
Proportions come from the real guns at about 0.145 studs to the inch, the barrel
and cylinder a touch fatter so they read in game.
"""
import math

import bmesh
from mathutils import Vector
from mathutils.geometry import tessellate_polygon

import gunkit3 as kit

RARITY_RANK = {"Common": 0, "Rare": 1, "Epic": 2, "Legendary": 3}
BORE_Z = 0.32

# The single-action plow handle: path down the grip, half widths, back and front depths.
PLOW_PATH = [(-0.025, 0.12), (-0.045, 0.0), (-0.07, -0.12), (-0.1, -0.23), (-0.13, -0.31), (-0.162, -0.352)]
PLOW_WIDTHS = [0.068, 0.072, 0.078, 0.082, 0.084, 0.08]
PLOW_BACK = [0.062, 0.066, 0.07, 0.074, 0.074, 0.066]
PLOW_FRONT = [0.06, 0.063, 0.067, 0.07, 0.07, 0.06]

# The single-action hammer (at rest, spur back), trigger and guard, as (y, z) outlines.
SA_HAMMER = [(0.06, 0.3), (0.05, 0.37), (0.02, 0.41), (-0.03, 0.445), (-0.085, 0.47, "c"), (-0.108, 0.452, "c"),
             (-0.07, 0.42), (-0.035, 0.38), (-0.02, 0.32), (0.0, 0.25), (0.04, 0.24)]
SA_TRIGGER = [(0.06, 0.06), (0.07, 0.01), (0.06, -0.04), (0.035, -0.075), (0.018, -0.068), (0.035, -0.03),
              (0.035, 0.06)]
SA_GUARD = [(0.14, 0.075, "c"), (0.14, 0.02), (0.12, -0.06), (0.07, -0.115), (0.01, -0.12), (-0.035, -0.08),
            (-0.045, -0.02), (-0.035, 0.065, "c")]
SA_GUARD_HOLE = [(0.112, 0.09), (0.112, 0.02), (0.095, -0.04), (0.06, -0.085), (0.012, -0.09), (-0.014, -0.06),
                 (-0.018, -0.01), (-0.01, 0.09)]
# The same guard as a centre line for band(): far fewer triangles than outline and hole.
SA_GUARD_LINE = [(0.126, 0.074), (0.126, 0.02), (0.108, -0.05), (0.066, -0.099), (0.011, -0.106), (-0.026, -0.072),
                 (-0.032, -0.015), (-0.023, 0.07)]


def entry(key, name, tier, rarity, theme, inspiration, signature, build):
    return {"key": key, "name": name, "cls": "Pistol", "tier": tier, "rarity": rarity,
            "rarity_rank": RARITY_RANK[rarity], "theme": theme, "inspiration": inspiration,
            "signature": signature, "build": build}


# Shared shapes ---------------------------------------------------------------------------

def star_pts(cy, cz, r_out, r_in, points=5, turn=0.0):
    out = []
    for k in range(points * 2):
        a = math.pi / 2 + turn + math.pi * k / points
        r = r_out if k % 2 == 0 else r_in
        out.append((cy + r * math.cos(a), cz + r * math.sin(a)))
    return out


def moved(pts, dy=0.0, dz=0.0, s=1.0):
    """An outline scaled by `s` about the origin, then shifted; sharp-corner marks kept."""
    return [(p[0] * s + dy, p[1] * s + dz) + tuple(p[2:]) for p in pts]


def bm_slab(pts, t, x=0.0):
    """A closed outline (y, z) extruded across X, like kit.bm_extrude, but its caps are
    filled by tessellate_polygon: kit.bm_extrude's ear clipping fills some concave
    outlines (an L-shaped frizzen, a lug) out to their hull, and those stray triangles
    also break Booleans and leave slivers."""
    bm = bmesh.new()
    right = [bm.verts.new((x + t / 2, y, z)) for y, z in pts]
    left = [bm.verts.new((x - t / 2, y, z)) for y, z in pts]
    n = len(pts)
    for k in range(n):
        j = (k + 1) % n
        bm.faces.new((right[k], left[k], left[j], right[j]))
    for a, b, c in tessellate_polygon([[Vector((y, z, 0.0)) for y, z in pts]]):
        bm.faces.new((right[a], right[b], right[c]))
        bm.faces.new((left[c], left[b], left[a]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def slab(g, name, role, ctrl, t, x=0.0, sub=3, mirror=False, **kw):
    """g.outline() built on bm_slab: a spline outline extruded across X."""
    return g.part(name, role, bm_slab(kit.spline(ctrl, sub=sub), t, x), mirror=mirror, **kw)


def hole(pts, t=0.4, sub=5):
    """A cutter that punches a smooth outline right through a part across X."""
    return bm_slab(kit.spline(pts, sub=sub), t)


def torus(g, name, role, c, axis, R, rt, seg=18, tube=6):
    """A round wire ring (lanyard rings, loops) with a real hole."""
    loop = [(R + rt * math.cos(2 * math.pi * k / tube), rt * math.sin(2 * math.pi * k / tube)) for k in range(tube)]
    return g.lathe(name, role, loop, c, axis, seg=seg, bevel=0)


def washer(g, name, role, c, axis, r_in, r_out, t, seg=24):
    """A flat ring `t` thick with a real hole (a solid disc when r_in is 0), edges softly rounded."""
    e = min(0.004, t / 4, (r_out - r_in) / 4)
    loop = [(r_in, -t / 2 + e), (r_in + e, -t / 2), (r_out - e, -t / 2), (r_out, -t / 2 + e), (r_out, t / 2 - e),
            (r_out - e, t / 2), (r_in + e, t / 2), (r_in, t / 2 - e)]
    return g.lathe(name, role, loop, c, axis, seg=seg, bevel=0)


def frame_station(y, top, bottom, w, p):
    """A loft station for a frame running toward -Y (so its 'up' is +Z): y, the top
    and bottom heights, the half width and squareness."""
    c = (top + bottom) / 2
    return ((0, y, c), w, top - c, c - bottom, p)


def light_scroll(g, name, role, c, r1, turns, x, start=0.0, flip=1, thick=0.0045):
    """A raised engraved scroll on both side faces, lighter than the kit's (fewer steps)."""
    pts = kit.spiral(c, 0.004, r1, turns, x, start, steps=18, flip=flip)
    return g.sweep(name, role, pts, thick, seg=5, mirror=True)


def angled_barrel(g, name, role, start, direction, profile, bore_r, seg=18):
    """A turned barrel along any direction. `profile` is (radius, distance) from the
    breech to the muzzle; the bore is cut and plugged dark like kit barrels. No bevel:
    the profile carries its own chamfers."""
    d = kit.Vector(direction).normalized()
    s = kit.Vector(start)
    length = profile[-1][1]
    obj = g.lathe(name, role, [(0.0, 0.0)] + list(profile) + [(0.0, length)], tuple(s), tuple(d), seg=seg,
                  bevel=0)
    end = s + d * length
    g.cut(obj, kit.bm_cyl(tuple(end - d * 0.3), tuple(end + d * 0.05), bore_r, seg=seg))
    g.cyl(name + "Bore", "Bore", tuple(end - d * 0.29), tuple(end - d * 0.26), bore_r, seg=12, bevel=0)
    return obj


def strapped_grip(g, wood, strap, path, widths, back, front, straps=("BackStrap", "FrontStrap")):
    """A lofted wood grip down `path` with metal straps along the named edges."""
    g.grip("Grip", wood, path, widths, back, front)
    pts = [kit.Vector((0, y, z)) for y, z in path]
    for name, depths, sign in (("BackStrap", back, 1), ("FrontStrap", front, -1)):
        if name not in straps:
            continue
        stations = []
        for i, p in enumerate(pts):
            a, b = pts[max(i - 1, 0)], pts[min(i + 1, len(pts) - 1)]
            tan = (b - a).normalized()
            up = tan.cross(kit.Vector((1, 0, 0))).normalized()
            c = p + up * sign * (depths[i] - 0.006)
            stations.append(((c.x, c.y, c.z), widths[i] * 0.62, 0.016, 0.016, 2.6))
        g.loft(name, strap, stations, n=16, per=3, bevel=0.0, smooth=50)
    return path


def plow_grip(g, wood, strap, path=None):
    """The single-action plow-handle grip: a lofted wood grip with a metal back strap
    and front strap along its edges. Returns the path."""
    # The grip's top runs up inside the frame so frame and grip read as one piece.
    return strapped_grip(g, wood, strap, path or PLOW_PATH, PLOW_WIDTHS, PLOW_BACK, PLOW_FRONT)


def butt_cap(g, name, role, path, widths, back, front, length=0.018, dome=False):
    """A metal cap continuing a lofted grip past its last section (domed for bird's heads)."""
    end, prev = kit.Vector((0, *path[-1])), kit.Vector((0, *path[-2]))
    tan = (end - prev).normalized()
    w, b, f = widths[-1] + 0.004, back[-1] + 0.004, front[-1] + 0.004
    steps = [(-0.004, 1.0), (length, 1.0)] if not dome else [(-0.004, 1.0), (length * 0.45, 0.93),
                                                             (length * 0.8, 0.7), (length, 0.3)]
    stations = []
    for d, k in steps:
        c = end + tan * d
        stations.append(((c.x, c.y, c.z), w * k, b * k, f * k, 2.6))
    return g.loft(name, role, stations, n=24, per=2 if dome else 1, bevel=0.004, segs=2)


def sa_hammer(g, role, dy=0.0, dz=0.0, s=1.0, t=0.058):
    """The single-action hammer: stout, mostly in its slot, a checkered thumb pad on the spur."""
    slab(g, "Hammer", role, moved(SA_HAMMER, dy, dz, s), t, bevel=0.007)
    g.box("HammerPad", role, (0, -0.075 * s + dy, 0.458 * s + dz), (t + 0.017, 0.05 * s, 0.024 * s), rot=(-28, 0, 0),
          bevel=0.008, segs=2)


def sa_trigger(g, role, dy=0.0, dz=0.0, s=1.0):
    return slab(g, "Trigger", role, moved(SA_TRIGGER, dy, dz, s), 0.03, bevel=0.005)


def band_guard(g, role, dy=0.0, dz=0.0, w=0.028, t=0.07):
    """The single-action guard bent from a strip: the same shape at a fraction of the cost."""
    return g.band("Guard", role, moved(SA_GUARD_LINE, dy, dz), w, t, bevel=0.008)


def nipples(g, name, y_face, cyl_z, ring_r, shots, role="Steel", cap=None):
    """Percussion nipples standing back from a cylinder's rear face (copper caps on top if `cap`)."""
    for k in range(shots):
        a = math.pi / 2 + 2 * math.pi * k / shots
        x, z = math.cos(a) * ring_r, cyl_z + math.sin(a) * ring_r
        g.lathe(f"{name}{k}", role, [(0.0, 0.0), (0.012, 0.0), (0.008, 0.008), (0.0065, 0.016), (0.0, 0.016)],
                (x, y_face, z), (0, -1, 0), seg=6, bevel=0)
        if cap:
            g.lathe(f"{name}Cap{k}", cap, [(0.0, 0.008), (0.0085, 0.008), (0.0085, 0.02), (0.0, 0.021)],
                    (x, y_face, z), (0, -1, 0), seg=8, bevel=0)


def cylinder_stops(g, body, y, cyl_r, cyl_z, shots, offset=0.0, size=(0.022, 0.03, 0.016)):
    """Cut the bolt-stop notches round a cylinder's rear."""
    cutters = []
    for k in range(shots):
        a = math.pi / 2 + 2 * math.pi * k / shots + offset
        cutters.append(kit.bm_box((math.cos(a) * cyl_r, y, cyl_z + math.sin(a) * cyl_r), size,
                                  rot=(0, -math.degrees(a), 0)))
    g.cut(body, *cutters)


def light_cylinder(g, name, role, y0, y1, r, z, shots=6, chamber_at=0.63, chamber_r=0.21, flute_r=0.2,
                   fluted=True, seg=None):
    """A revolver cylinder like kit.revolver_cylinder at about half the triangles: lower
    poly chambers and flute capsules (still round-ended) and a one-segment bevel."""
    length = y1 - y0
    ch = min(0.02, length * 0.08)
    body = g.lathe(name, role, [(0.0, 0.0), (r - ch, 0.0), (r, ch), (r, length - ch), (r - ch * 0.7, length),
                                (0.0, length)], (0, y0, z), seg=seg or shots * 4, bevel=0.003, segs=1)
    cutters = []
    for k in range(shots):
        a = math.pi / 2 + 2 * math.pi * k / shots
        cx, cz = math.cos(a) * r * chamber_at, z + math.sin(a) * r * chamber_at
        cutters.append(kit.bm_cyl((cx, y1 - 0.06, cz), (cx, y1 + 0.02, cz), r * chamber_r, seg=12))
        if not fluted:
            continue
        fa = a + math.pi / shots
        fx, fz = math.cos(fa) * r * 1.04, z + math.sin(fa) * r * 1.04
        ya, yb = y0 + length * 0.18, y1 - length * 0.12
        cutters.append(kit.bm_cyl((fx, ya, fz), (fx, yb, fz), r * flute_r, seg=8, roll=fa))
        for yy in (ya, yb):
            cutters.append(kit.bm_sphere((fx, yy, fz), r * flute_r, seg=(8, 6)))
    g.cut(body, *cutters)
    for k in range(shots):
        a = math.pi / 2 + 2 * math.pi * k / shots
        cx, cz = math.cos(a) * r * chamber_at, z + math.sin(a) * r * chamber_at
        g.cyl(f"{name}Ch{k}", "Bore", (cx, y1 - 0.055, cz), (cx, y1 - 0.045, cz), r * chamber_r, seg=10, bevel=0)
    return body


def single_action(g, muzzle=1.28, frame="CaseHard", barrel="Blued", cylinder="Blued", grip="WalnutChecker",
                  strap="Blued", hammer="CaseHard", guard="Blued", trigger="Blued", chamber_glow=None,
                  grip_screw=True):
    """The single-action army layout every frontier revolver here starts from."""
    z = BORE_Z
    cyl_r, cyl_z = 0.122, BORE_Z - 0.077
    # The cylinder sits right in front of the hammer, as on the real gun; the frame
    # nose ends just ahead of it.
    cy0, cy1 = 0.1, 0.33
    nose = 0.415
    g.barrel("Barrel", barrel, nose - 0.01, muzzle, 0.058, z)
    g.outline("FrontSight", barrel, [(muzzle - 0.09, z + 0.05, "c"), (muzzle - 0.025, z + 0.05, "c"),
                                     (muzzle - 0.025, z + 0.08), (muzzle - 0.055, z + 0.09)], 0.02, bevel=0.003)
    # Ejector housing under the barrel's right side, its rod head and screw.
    ej_x, ej_z, ej_end = 0.04, z - 0.066, min(1.0, muzzle - 0.25)
    g.cyl("Ejector", barrel, (ej_x, nose + 0.01, ej_z), (ej_x, ej_end, ej_z), 0.024, seg=16, bevel=0.003)
    g.cyl("EjectorTip", barrel, (ej_x, ej_end, ej_z), (ej_x, ej_end + 0.03, ej_z), 0.018, 0.014, seg=14, bevel=0.002)
    g.lathe("EjectorHead", barrel, [(0.0, 0.0), (0.022, 0.0), (0.024, 0.006), (0.024, 0.015), (0.018, 0.02),
                                    (0.0, 0.02)], (ej_x + 0.02, ej_end - 0.07, ej_z), (1, 0, 0), seg=16, bevel=0)
    g.screw("EjectorScrew", (ej_x + 0.025, nose + 0.05, ej_z), r=0.011, role=barrel)
    g.revolver_cylinder("Cylinder", cylinder, cy0, cy1, cyl_r, cyl_z, shots=6, chamber_at=0.63, glow=chamber_glow)
    g.cyl("BasePin", barrel, (0, cy1, cyl_z), (0, nose + 0.04, cyl_z), 0.016, seg=14, bevel=0.002)
    g.cyl("BasePinHead", barrel, (0, nose + 0.03, cyl_z), (0, nose + 0.055, cyl_z), 0.022, seg=16, bevel=0.003)
    # The frame: a short rounded nose round the barrel's breech, a thin top strap
    # level with the cylinder, a narrow recoil shield behind it, then down into the
    # grip. The cylinder window, hammer slot and sight groove are cut out.
    body = g.outline("Frame", frame, [
        (nose - 0.015, 0.402), (nose, 0.385), (nose, 0.26), (nose - 0.025, 0.2), (nose - 0.07, 0.14),
        (nose - 0.12, 0.095), (0.15, 0.085), (0.09, 0.075), (0.05, 0.06), (0.0, 0.055), (-0.045, 0.08),
        (-0.06, 0.15), (-0.05, 0.24), (-0.025, 0.31), (0.015, 0.36), (0.05, 0.39), (0.09, 0.402, "c")],
        0.15, bevel=0.014, segs=3)
    g.cut(body,
          kit.bm_box((0, (cy0 + cy1) / 2, cyl_z), (0.3, cy1 - cy0 + 0.004, 2 * cyl_r + 0.004)),
          kit.bm_box((0, 0.0, 0.36), (0.064, 0.1, 0.2)),
          kit.bm_box((0, 0.24, 0.404), (0.013, 0.3, 0.014)))
    g.outline("Gate", frame, [(0.085, 0.3), (0.085, 0.18), (0.06, 0.16), (0.035, 0.18), (0.035, 0.29),
                              (0.06, 0.31)], 0.012, x=0.078, bevel=0.004)
    for i, (y, zz) in enumerate(((nose - 0.035, 0.2), (0.0, 0.24), (0.06, 0.1))):
        g.screw(f"FrameScrew{i}", (0.076, y, zz), role=strap, mirror=True)
    # Built with the kit's outline() as first rendered, so these two guns stay unchanged.
    g.outline("Hammer", hammer, SA_HAMMER, 0.058, bevel=0.007)
    g.box("HammerPad", hammer, (0, -0.075, 0.458), (0.075, 0.05, 0.024), rot=(-28, 0, 0), bevel=0.008, segs=2)
    g.outline("Trigger", trigger, SA_TRIGGER, 0.03, bevel=0.005)
    ring = g.outline("Guard", guard, SA_GUARD, 0.07, bevel=0.008)
    g.cut(ring, kit.bm_extrude(kit.spline(SA_GUARD_HOLE), 0.2))
    path = plow_grip(g, grip, strap)
    if grip_screw:
        g.screw("GripScrew", (0.077, path[2][0] - 0.005, path[2][1]), r=0.014, role=strap, mirror=True)
    return path


# The guns ---------------------------------------------------------------------------------

def peacekeeper(g):
    """The classic single-action: case-hardened frame, blued barrel and cylinder,
    checkered walnut grip."""
    single_action(g)


def lawmans_breaktop(g):
    """Rare: the nickel top-break. Barrel, top strap and cylinder swing down on a hinge
    at the frame's front bottom; a stirrup latch in front of the hammer holds the strap
    shut. Ribbed barrel with no ejector housing, ivory grips, a lightly engraved frame."""
    z = BORE_Z
    muzzle = 1.32
    cyl_r, cy0, cy1 = 0.12, 0.11, 0.32
    cyl_z = z - 0.63 * cyl_r
    hinge = (0.385, 0.1)
    g.barrel("Barrel", "Nickel", 0.42, muzzle, 0.054, z)
    g.box("Rib", "Nickel", (0, (0.44 + muzzle - 0.012) / 2, z + 0.06), (0.028, muzzle - 0.012 - 0.44, 0.024),
          bevel=0.006, segs=2)
    slab(g, "FrontSight", "Nickel", [(muzzle - 0.1, z + 0.068, "c"), (muzzle - 0.025, z + 0.068, "c"),
                                     (muzzle - 0.035, z + 0.09), (muzzle - 0.065, z + 0.1),
                                     (muzzle - 0.09, z + 0.085)], 0.014, bevel=0.003)
    # The barrel assembly: a breech block ahead of the cylinder dropping to the hinge,
    # an under-lug that tapers into the barrel, and the top strap back to the latch.
    slab(g, "Breech", "Nickel", [
        (cy1 + 0.003, 0.404, "c"), (0.41, 0.404), (0.44, 0.393), (0.455, 0.37), (0.462, 0.335), (0.468, 0.29),
        (0.46, 0.22), (0.44, 0.16), (0.425, 0.118), (0.405, 0.08), (0.375, 0.068), (0.35, 0.085), (0.338, 0.125, "c"),
        (cy1 + 0.003, 0.125, "c")], 0.11, bevel=0.012, segs=3)
    slab(g, "UnderLug", "Nickel", [(0.44, 0.33, "c"), (0.52, 0.31), (0.62, 0.293), (0.72, 0.278, "c"),
                                   (0.72, 0.27, "c"), (0.62, 0.262), (0.54, 0.24), (0.48, 0.2), (0.44, 0.17, "c")],
         0.084, bevel=0.01)
    slab(g, "TopStrap", "Nickel", [(0.34, 0.404, "c"), (0.075, 0.404), (0.055, 0.398), (0.047, 0.386),
                                   (0.055, 0.372), (0.075, 0.369, "c"), (0.34, 0.369, "c")], 0.086, bevel=0.008)
    g.cyl("Hinge", "Nickel", (-0.062, hinge[0], hinge[1]), (0.062, hinge[0], hinge[1]), 0.027, seg=18, bevel=0.004)
    g.screw("HingeScrew", (0.062, hinge[0], hinge[1]), r=0.014, mirror=True)
    light_cylinder(g, "Cylinder", "Nickel", cy0, cy1, cyl_r, cyl_z)
    # The frame: bottom strap under the cylinder from the hinge, recoil shield, and a
    # humped back above the grip. Light engraving.
    body = slab(g, "Frame", "NickelEngraved", [
        (0.36, 0.122), (0.35, 0.088), (0.3, 0.072), (0.2, 0.07), (0.13, 0.068), (0.06, 0.055), (0.0, 0.05),
        (-0.048, 0.075), (-0.07, 0.16), (-0.066, 0.25), (-0.048, 0.33), (-0.02, 0.38), (0.015, 0.4),
        (0.05, 0.4), (0.07, 0.372, "c"), (cy0 - 0.003, 0.372, "c"), (cy0 - 0.003, 0.12, "c"), (0.34, 0.12, "c")],
        0.14, bevel=0.014, segs=3)
    g.cut(body, kit.bm_box((0, -0.03, 0.36), (0.062, 0.1, 0.2)))
    # The stirrup latch straddles the strap's tail; the rear sight is a notch in it.
    latch = slab(g, "Latch", "CaseHard", [
        (0.036, 0.37, "c"), (0.088, 0.37, "c"), (0.088, 0.41), (0.076, 0.42), (0.046, 0.421), (0.026, 0.43),
        (0.012, 0.426), (0.016, 0.412), (0.032, 0.402)], 0.104, bevel=0.006)
    g.cut(latch, kit.bm_box((0, 0.06, 0.425), (0.012, 0.08, 0.016)))
    g.screw("LatchScrew", (0.052, 0.062, 0.39), r=0.009, role="Blued", mirror=True)
    for i, (y, zz) in enumerate(((-0.012, 0.25), (0.05, 0.1), (0.31, 0.095))):
        g.screw(f"FrameScrew{i}", (0.071, y, zz), r=0.014, mirror=True)
    sa_hammer(g, "CaseHard", dy=-0.03)
    sa_trigger(g, "CaseHard")
    band_guard(g, "Nickel")
    path = [(-0.022, 0.13), (-0.045, 0.01), (-0.075, -0.11), (-0.11, -0.215), (-0.148, -0.295), (-0.186, -0.338)]
    strapped_grip(g, "Ivory", "Nickel", path, PLOW_WIDTHS, PLOW_BACK, PLOW_FRONT)
    g.screw("GripScrew", (0.077, path[2][0] - 0.005, path[2][1]), r=0.013, role="Nickel", mirror=True)
    butt = path[-1]
    g.cyl("LanyardStud", "Nickel", (0, butt[0] + 0.01, butt[1] - 0.04), (0, butt[0] + 0.008, butt[1] - 0.06),
          0.01, seg=10, bevel=0)
    torus(g, "Lanyard", "Nickel", (0, butt[0] + 0.006, butt[1] - 0.088), (1, 0, 0), 0.026, 0.0055)


def brasslever(g):
    """Rare: the lever-action pistol. A brass frame with a round nose and engraved
    scrolls, a long round barrel over a slotted magazine tube, a ring lever behind the
    trigger, a hammer at the back, a walnut grip with a brass back strap and butt cap."""
    z = BORE_Z
    muzzle = 1.45
    mz = z - 0.088
    tube_end = muzzle - 0.1
    g.barrel("Barrel", "Blued", 0.42, muzzle, 0.05, z)
    slab(g, "FrontSight", "Nickel", [(muzzle - 0.08, z + 0.045, "c"), (muzzle - 0.03, z + 0.045, "c"),
                                     (muzzle - 0.035, z + 0.07), (muzzle - 0.06, z + 0.076)], 0.014, bevel=0.003)
    # The magazine: a tube under the barrel, its follower riding a slot on the right,
    # and the turning collar at the front that opens it for loading.
    tube = g.cyl("Magazine", "Blued", (0, 0.42, mz), (0, tube_end, mz), 0.036, seg=20, bevel=0.003)
    g.cut(tube, kit.bm_box((0.036, (0.52 + tube_end - 0.1) / 2, mz), (0.024, tube_end - 0.1 - 0.52, 0.012)))
    g.cyl("FollowerStem", "Brass", (0.02, 1.1, mz), (0.05, 1.1, mz), 0.008, seg=10, bevel=0)
    g.sphere("FollowerKnob", "Brass", (0.052, 1.1, mz), 0.014, seg=(12, 8))
    g.lathe("Collar", "Brass", [(0.0, 0.0), (0.04, 0.0), (0.042, 0.006), (0.042, 0.014), (0.039, 0.018),
                                (0.042, 0.022), (0.042, 0.03), (0.039, 0.034), (0.042, 0.038), (0.042, 0.046),
                                (0.04, 0.052), (0.0, 0.052)], (0, tube_end - 0.052, mz), seg=20, bevel=0)
    g.lathe("MagCap", "Blued", [(0.0, 0.0), (0.034, 0.0), (0.032, 0.012), (0.022, 0.022), (0.0, 0.025)],
            (0, tube_end, mz), seg=18, bevel=0)
    slab(g, "MagHanger", "Blued", [(0.82, z - 0.03, "c"), (0.88, z - 0.03, "c"), (0.88, mz - 0.006),
                                   (0.85, mz - 0.04), (0.82, mz - 0.006)], 0.04, bevel=0.006)
    # The brass frame, lofted so its flanks round over like a casting: a rounded nose
    # round the barrel and magazine breech, a lug below it for the lever pivot, a flat
    # top, and a tail that rounds down over the grip behind the hammer.
    body = g.loft("Frame", "Brass", [frame_station(*st) for st in (
        (0.492, 0.34, 0.19, 0.03, 3.0), (0.48, 0.37, 0.14, 0.055, 3.6), (0.455, 0.384, 0.112, 0.062, 4.0),
        (0.41, 0.386, 0.104, 0.062, 4.0), (0.36, 0.386, 0.12, 0.062, 4.0), (0.3, 0.386, 0.136, 0.062, 4.0),
        (0.12, 0.386, 0.136, 0.062, 4.0), (0.02, 0.386, 0.132, 0.062, 4.0), (-0.035, 0.374, 0.13, 0.06, 4.0),
        (-0.07, 0.34, 0.135, 0.057, 3.6), (-0.095, 0.28, 0.15, 0.05, 3.2), (-0.11, 0.22, 0.17, 0.03, 3.0))],
        n=22, per=2, bevel=0.006, smooth=40)
    g.cut(body, kit.bm_box((0, -0.025, 0.38), (0.056, 0.11, 0.12)))
    for i, (y, zz) in enumerate(((0.0, 0.31), (0.06, 0.18), (0.39, 0.3))):
        g.screw(f"FrameScrew{i}", (0.062, y, zz), r=0.013, mirror=True)
    slab(g, "RearSight", "Blued", [(0.05, 0.38, "c"), (0.11, 0.38, "c"), (0.11, 0.398), (0.095, 0.405),
                                   (0.065, 0.405), (0.05, 0.396)], 0.03, bevel=0.003)
    sa_hammer(g, "CaseHard", dy=-0.03, dz=-0.012)
    # The lever: pivots in the frame's front lug, runs back under the frame as the
    # trigger guard, and ends in a ring for the second finger.
    g.band("Lever", "Blued", [(0.4, 0.118), (0.32, 0.118), (0.262, 0.112), (0.232, 0.082), (0.212, 0.035),
                              (0.185, -0.005), (0.145, -0.026), (0.1, -0.03), (0.075, -0.022)],
           0.024, 0.044, bevel=0.007)
    washer(g, "LeverRing", "Blued", (0, 0.036, -0.032), (1, 0, 0), 0.03, 0.051, 0.044)
    g.screw("LeverPin", (0.024, 0.4, 0.118), r=0.012, role="Brass", mirror=True)
    slab(g, "Trigger", "Blued", [(0.17, 0.136), (0.175, 0.09), (0.162, 0.045), (0.138, 0.018), (0.122, 0.026),
                                 (0.14, 0.062), (0.145, 0.136)], 0.026, bevel=0.004)
    path = [(-0.03, 0.19), (-0.06, 0.03), (-0.09, -0.09), (-0.125, -0.2), (-0.16, -0.29), (-0.188, -0.335)]
    widths = [0.056, 0.06, 0.064, 0.068, 0.073, 0.073]
    back = [0.06, 0.062, 0.066, 0.07, 0.074, 0.072]
    front = [0.058, 0.06, 0.063, 0.066, 0.07, 0.068]
    strapped_grip(g, "WalnutGrip", "Brass", path, widths, back, front, straps=("BackStrap",))
    butt_cap(g, "ButtCap", "Brass", path, widths, back, front, length=0.016)


def duckfoot(g):
    """Rare and fun: a box-lock flintlock with four short barrels splayed from one wide
    breech like a duck's foot. Brass action and furniture, steel barrels with turned
    rings, the cock and frizzen on top, a bird's-head walnut grip with a domed cap."""
    z = BORE_Z
    breech_y = 0.47
    profile = [(0.044, 0.0), (0.044, 0.11), (0.048, 0.115), (0.048, 0.135), (0.04, 0.145), (0.036, 0.55),
               (0.041, 0.59), (0.046, 0.605), (0.046, 0.625), (0.043, 0.645)]
    for k, deg in enumerate((-21.0, -7.0, 7.0, 21.0)):
        a = math.radians(deg)
        angled_barrel(g, f"Barrel{k}", "Steel", ((k - 1.5) * 0.088, breech_y - 0.07, z), (math.sin(a), math.cos(a), 0),
                      profile, 0.026)
    # The wide breech that holds the four barrels, tapering back into the box-lock.
    g.loft("Breech", "Brass", [frame_station(*st) for st in (
        (breech_y + 0.016, z + 0.056, z - 0.056, 0.188, 3.2), (breech_y - 0.02, z + 0.06, z - 0.06, 0.192, 3.4),
        (breech_y - 0.09, z + 0.062, z - 0.062, 0.15, 3.4), (breech_y - 0.15, z + 0.064, z - 0.064, 0.1, 3.4),
        (breech_y - 0.2, z + 0.066, z - 0.066, 0.068, 3.4))], n=28, per=2, bevel=0.006, smooth=40)
    # The box-lock action, lofted so its brass flanks round over into the top.
    body = g.loft("Action", "Brass", [frame_station(*st) for st in (
        (0.335, 0.405, 0.262, 0.056, 4.0), (0.32, 0.414, 0.25, 0.062, 4.0), (0.25, 0.414, 0.198, 0.062, 4.0),
        (0.15, 0.414, 0.15, 0.062, 4.0), (0.05, 0.416, 0.138, 0.062, 4.0), (-0.01, 0.41, 0.15, 0.062, 4.0),
        (-0.04, 0.39, 0.17, 0.06, 3.6), (-0.06, 0.35, 0.2, 0.054, 3.2), (-0.072, 0.3, 0.23, 0.036, 3.0))],
        n=24, per=2, bevel=0.006, smooth=40)
    g.cut(body, kit.bm_box((0, 0.05, 0.44), (0.044, 0.11, 0.06)))
    for i, (y, zz) in enumerate(((0.25, 0.3), (0.06, 0.25), (0.04, 0.18))):
        g.screw(f"ActionScrew{i}", (0.062, y, zz), r=0.013, role="Steel", mirror=True)
    # The pan under the frizzen, the frizzen with its cover and face, its spring ahead.
    g.box("Pan", "Steel", (0, 0.26, 0.418), (0.06, 0.08, 0.016), bevel=0.004)
    slab(g, "Frizzen", "CaseHard", [
        (0.305, 0.418, "c"), (0.305, 0.434, "c"), (0.238, 0.438, "c"), (0.233, 0.5), (0.238, 0.566, "c"),
        (0.222, 0.576, "c"), (0.21, 0.5), (0.206, 0.44), (0.212, 0.418, "c")], 0.05, bevel=0.005)
    g.screw("FrizzenPin", (0.025, 0.29, 0.426), r=0.009, role="Steel", mirror=True)
    g.band("FrizzenSpring", "CaseHard", [(0.31, 0.426), (0.37, 0.41), (0.398, 0.402), (0.408, 0.395),
                                         (0.398, 0.389), (0.37, 0.393), (0.31, 0.402)], 0.009, 0.03, bevel=0)
    # The cock, drawn back: a boss on its hub, a tail behind, a swan neck curling up
    # and forward into the lower jaw, the flint clamped by the upper jaw and its screw.
    washer(g, "CockHub", "Steel", (0, 0.05, 0.414), (1, 0, 0), 0.0, 0.03, 0.044, seg=20)
    slab(g, "CockTail", "Steel", [(0.06, 0.398), (0.0, 0.404), (-0.026, 0.418), (-0.022, 0.43), (0.02, 0.426),
                                  (0.06, 0.43)], 0.03, bevel=0.005)
    g.band("Cock", "Steel", [(0.07, 0.414), (0.062, 0.445), (0.04, 0.468), (0.028, 0.492), (0.04, 0.51),
                             (0.072, 0.516), (0.126, 0.516)], 0.028, 0.032, bevel=0.006)
    slab(g, "Flint", "Dark", [(0.078, 0.528, "c"), (0.158, 0.528, "c"), (0.168, 0.539, "c"), (0.078, 0.552, "c")],
         0.03, sub=1, bevel=0.002)
    g.box("UpperJaw", "Steel", (0, 0.092, 0.56), (0.032, 0.066, 0.016), bevel=0.005)
    g.cyl("JawScrew", "Steel", (0, 0.082, 0.505), (0, 0.082, 0.588), 0.008, seg=10, bevel=0)
    g.lathe("JawScrewHead", "Steel", [(0.0, 0.0), (0.017, 0.0), (0.017, 0.008), (0.012, 0.014), (0.0, 0.015)],
            (0, 0.082, 0.585), (0, 0, 1), seg=14, bevel=0)
    g.box("JawScrewSlot", "Dark", (0, 0.082, 0.6), (0.03, 0.005, 0.004), bevel=0)
    g.box("Safety", "Steel", (0, -0.012, 0.414), (0.022, 0.04, 0.014), bevel=0.004)
    # Trigger and a brass guard with finials along the action and the grip.
    slab(g, "Trigger", "CaseHard", [(0.125, 0.145), (0.13, 0.105), (0.117, 0.065), (0.1, 0.048), (0.088, 0.058),
                                    (0.103, 0.095), (0.105, 0.145)], 0.026, bevel=0.004)
    g.band("Guard", "Brass", [(0.3, 0.2), (0.22, 0.156), (0.2, 0.1), (0.17, 0.05), (0.12, 0.022), (0.06, 0.022),
                              (0.022, 0.05), (0.004, 0.1), (-0.004, 0.14), (-0.03, 0.06)], 0.02, 0.046, bevel=0.006)
    path = [(-0.02, 0.27), (-0.035, 0.12), (-0.058, 0.0), (-0.09, -0.1), (-0.14, -0.18), (-0.205, -0.225)]
    widths = [0.056, 0.057, 0.06, 0.064, 0.068, 0.066]
    back = [0.06, 0.06, 0.062, 0.066, 0.074, 0.074]
    front = [0.056, 0.056, 0.058, 0.062, 0.066, 0.066]
    g.grip("Grip", "WalnutGrip", path, widths, back, front)
    butt_cap(g, "Pommel", "Brass", path, widths, back, front, length=0.055, dome=True)


def big_iron(g):
    """Epic: the huge open-top horse pistol. No top strap; an octagon-to-round barrel
    held by a gold wedge through its lug; a loading lever under the barrel working a
    rammer in front of the cylinder; a long cylinder with a gold engraved band and
    percussion nipples; square-back brass guard, brass straps, walnut grip, gold accents."""
    z = BORE_Z
    muzzle = 1.5
    cyl_r, cy0, cy1 = 0.142, 0.075, 0.44
    cyl_z = z - 0.62 * cyl_r
    oct_end, oct_r = 0.8, 0.067
    g.cyl("BarrelOct", "Blued", (0, cy1 + 0.004, z), (0, oct_end, z), oct_r / math.cos(math.pi / 8), seg=8,
          roll=math.pi / 8, bevel=0.006)
    g.lathe("BarrelCollar", "Blued", [(0.0, 0.0), (0.068, 0.0), (0.068, 0.012), (0.062, 0.03), (0.0, 0.03)],
            (0, oct_end, z), seg=28, bevel=0)
    g.barrel("Barrel", "Blued", oct_end + 0.02, muzzle, 0.06, z, taper=0.058)
    slab(g, "FrontSight", "Gold", [(muzzle - 0.09, z + 0.05, "c"), (muzzle - 0.03, z + 0.05, "c"),
                                   (muzzle - 0.035, z + 0.082), (muzzle - 0.065, z + 0.09)], 0.02, bevel=0.003)
    # The barrel lug: carries the rammer and the lever hinge, butts onto the frame.
    # The rammer's slot is drawn into the outline: a Boolean through both flat sides of
    # this outline comes back empty from the exact solver.
    slab(g, "Lug", "Blued", [(cy1 + 0.004, 0.33, "c"), (cy1 + 0.004, 0.152, "c"), (0.47, 0.152, "c"),
                             (0.47, 0.178, "c"), (0.565, 0.178, "c"), (0.565, 0.16), (0.6, 0.17), (0.68, 0.21),
                             (0.76, 0.25), (oct_end, 0.262, "c"), (oct_end, 0.33, "c")], 0.104, bevel=0.01, segs=2)
    g.cyl("Rammer", "CaseHard", (0, 0.462, 0.153), (0, 0.57, 0.153), 0.017, seg=14, bevel=0.002)
    g.lathe("RammerHead", "CaseHard", [(0.0, 0.0), (0.019, 0.0), (0.019, 0.012), (0.0, 0.012)], (0, 0.452, 0.153),
            seg=14, bevel=0)
    g.box("Wedge", "Gold", (0.004, 0.478, 0.262), (0.13, 0.026, 0.022), bevel=0.004)
    g.screw("WedgeScrew", (0.052, 0.478, 0.2), r=0.012, role="Gold")
    # The loading lever along the lug and under the barrel, latched near the muzzle.
    g.band("Lever", "CaseHard", [(0.565, 0.148), (0.62, 0.158), (0.68, 0.19), (0.76, 0.232), (0.86, 0.245),
                                 (1.0, 0.246), (1.22, 0.246), (1.3, 0.244)], 0.028, 0.05, bevel=0.007)
    g.sphere("LeverKnob", "CaseHard", (0, 1.31, 0.24), 0.02, scale=(1.2, 1.3, 1.0))
    g.box("LeverCatch", "Blued", (0, 1.345, 0.256), (0.03, 0.05, 0.02), bevel=0.005)
    g.screw("LeverPin", (0.026, 0.57, 0.15), r=0.012, role="Gold", mirror=True)
    # The long unfluted cylinder, a gold engraved band round its middle, stop notches,
    # nipples at the back (one capped in the capping groove of the shield).
    body = light_cylinder(g, "Cylinder", "Blued", cy0, cy1, cyl_r, cyl_z, shots=6, chamber_at=0.62, fluted=False,
                          seg=30)
    cylinder_stops(g, body, cy0 + 0.04, cyl_r, cyl_z, 6)
    band0, band1 = cy0 + 0.085, cy1 - 0.08
    g.lathe("CylinderBand", "GoldEngraved", [(0.139, 0.0), (0.1445, 0.0), (0.1462, 0.004),
                                             (0.1462, band1 - band0 - 0.004), (0.1445, band1 - band0),
                                             (0.139, band1 - band0)], (0, band0, cyl_z), seg=36, bevel=0)
    nipples(g, "Nipple", cy0, cyl_z, 0.62 * cyl_r, 6, cap="Copper")
    g.cyl("Arbor", "Blued", (0, cy0 - 0.02, cyl_z), (0, cy1 + 0.01, cyl_z), 0.018, seg=12, bevel=0)
    # The frame: open top, a tall recoil shield over the grip, and a bottom strap under
    # the cylinder. Two pieces, so the slot and groove cuts land on a convex outline
    # (cutting the concave whole leaves a sliver across the cylinder window).
    shield = cy0 - 0.02
    body = slab(g, "Frame", "CaseHard", [
        (shield, 0.378, "c"), (shield, 0.06, "c"), (0.05, 0.03), (0.0, 0.026), (-0.05, 0.052), (-0.078, 0.14),
        (-0.075, 0.25), (-0.052, 0.32), (-0.014, 0.37), (0.02, 0.39), (0.045, 0.386, "c")], 0.16, bevel=0.014,
        segs=2)
    slab(g, "BottomStrap", "CaseHard", [
        (shield - 0.01, 0.085, "c"), (cy1 + 0.004, 0.083, "c"), (cy1 + 0.004, 0.152, "c"), (0.47, 0.152),
        (0.484, 0.11), (0.47, 0.07), (0.4, 0.054), (0.2, 0.05), (0.12, 0.045), (shield - 0.01, 0.036, "c")],
        0.156, bevel=0.012, segs=2)
    a = math.pi / 6
    g.cut(body, kit.bm_box((0, -0.005, 0.36), (0.07, 0.13, 0.2)),
          kit.bm_cyl((math.cos(a) * 0.62 * cyl_r, shield - 0.035, cyl_z + math.sin(a) * 0.62 * cyl_r),
                     (math.cos(a) * 0.62 * cyl_r, shield + 0.01, cyl_z + math.sin(a) * 0.62 * cyl_r), 0.03, seg=16))
    for i, (y, zz) in enumerate(((-0.02, 0.24), (0.03, 0.1))):
        g.screw(f"FrameScrew{i}", (0.081, y, zz), r=0.013, role="Gold", mirror=True)
    g.screw("StrapScrew", (0.079, 0.4, 0.068), r=0.012, role="Gold", mirror=True)
    for k, (c, r1, turns, start, flip) in enumerate((((-0.025, 0.16), 0.04, 1.4, 0.0, 1),
                                                       ((0.2, 0.067), 0.014, 1.1, math.pi, -1))):
        light_scroll(g, f"Scroll{k}", "Gold", c, r1, turns, 0.081, start=start, flip=flip)
    sa_hammer(g, "CaseHard", dy=-0.005, dz=0.0, s=1.06, t=0.064)
    sa_trigger(g, "Gold", 0.01, -0.01, 1.05)
    # The square-back guard: a sharp corner at the back where it meets the front strap.
    ring = slab(g, "Guard", "Brass", [
        (0.17, 0.06, "c"), (0.17, 0.0), (0.15, -0.065), (0.1, -0.112), (0.04, -0.13, "c"), (-0.025, -0.13, "c"),
        (-0.025, 0.04, "c")], 0.074, bevel=0.008)
    g.cut(ring, hole([(0.142, 0.08), (0.142, 0.0), (0.124, -0.052), (0.085, -0.09), (0.035, -0.103, "c"),
                      (0.005, -0.103, "c"), (0.005, 0.08, "c")], t=0.2))
    path = [(-0.03, 0.12), (-0.055, 0.0), (-0.085, -0.13), (-0.12, -0.25), (-0.155, -0.34), (-0.192, -0.39)]
    widths = [0.072, 0.077, 0.083, 0.088, 0.09, 0.086]
    back = [0.066, 0.07, 0.075, 0.08, 0.08, 0.072]
    front = [0.064, 0.067, 0.072, 0.076, 0.076, 0.066]
    strapped_grip(g, "WalnutGrip", "Brass", path, widths, back, front)
    g.screw("GripScrew", (0.087, path[2][0] - 0.005, path[2][1]), r=0.014, role="Gold", mirror=True)


def broomhandle(g):
    """Rare: the broomhandle machine pistol. A box magazine ahead of the trigger, a
    slim barrel off a thick chamber, a tangent rear sight, the bolt with its cocking
    ears, a ring hammer, a round grooved grip with a stock slot and lanyard loop."""
    z = BORE_Z
    muzzle = 1.28
    g.lathe("Chamber", "Blued", [(0.0, 0.0), (0.052, 0.0), (0.052, 0.15), (0.046, 0.17), (0.04, 0.19), (0.0, 0.19)],
            (0, 0.43, z), seg=28, bevel=0)
    g.barrel("Barrel", "Blued", 0.6, muzzle, 0.037, z, taper=0.034)
    slab(g, "FrontSight", "Blued", [(muzzle - 0.1, z + 0.03, "c"), (muzzle - 0.025, z + 0.03, "c"),
                                    (muzzle - 0.025, z + 0.042), (muzzle - 0.05, z + 0.066),
                                    (muzzle - 0.062, z + 0.066), (muzzle - 0.085, z + 0.042)], 0.016, bevel=0.003)
    # Tangent rear sight: a base on the chamber, a leaf hinged at its front, a slider.
    slab(g, "SightBase", "Blued", [(0.45, z + 0.045, "c"), (0.6, z + 0.045, "c"), (0.6, z + 0.058),
                                   (0.58, z + 0.066), (0.47, z + 0.066), (0.45, z + 0.06)], 0.05, bevel=0.004)
    leaf = slab(g, "SightLeaf", "Blued", [(0.585, z + 0.062, "c"), (0.585, z + 0.074), (0.46, z + 0.082, "c"),
                                          (0.455, z + 0.1, "c"), (0.44, z + 0.1, "c"), (0.44, z + 0.072, "c")],
                0.034, sub=1, bevel=0.003)
    g.cut(leaf, kit.bm_box((0, 0.447, z + 0.1), (0.008, 0.03, 0.02), rot=(0, 45, 0)))
    g.box("SightSlider", "Copper", (0, 0.53, z + 0.082), (0.044, 0.028, 0.016), bevel=0.004)
    # The upper receiver (barrel extension) with the bolt riding in its open top.
    upper = slab(g, "Upper", "Blued", [(-0.11, 0.388), (0.45, 0.388, "c"), (0.45, 0.27, "c"), (-0.1, 0.27, "c"),
                                       (-0.12, 0.3), (-0.125, 0.355)], 0.086, bevel=0.008)
    g.cut(upper, kit.bm_box((0, -0.01, 0.39), (0.052, 0.24, 0.07)),
          *[kit.bm_box((sx * 0.043, 0.17, 0.33), (0.008, 0.5, 0.05)) for sx in (1, -1)])
    g.cyl("Bolt", "Steel", (0, -0.13, 0.345), (0, 0.11, 0.345), 0.026, seg=16, bevel=0.003)
    ears = slab(g, "BoltEars", "Steel", [(-0.125, 0.33, "c"), (-0.06, 0.33, "c"), (-0.068, 0.385), (-0.085, 0.402),
                                         (-0.112, 0.404), (-0.125, 0.39)], 0.07, bevel=0.004)
    g.cut(ears, *[kit.bm_box((0, -0.115 + 0.014 * k, 0.405), (0.2, 0.005, 0.03)) for k in range(3)])
    # The frame: a trigger housing and the magazine well ahead of it, deep milled
    # panels on the sides. Two convex pieces, because a Boolean on one concave side
    # face leaves a sliver across the gap between them.
    frame = slab(g, "Frame", "BluedWorn", [
        (0.262, 0.28, "c"), (0.262, 0.148, "c"), (0.2, 0.15), (0.05, 0.15), (0.0, 0.158), (-0.045, 0.18),
        (-0.08, 0.22), (-0.098, 0.28, "c")], 0.1, bevel=0.008)
    well = slab(g, "MagWell", "BluedWorn", [
        (0.262, 0.28, "c"), (0.555, 0.28, "c"), (0.56, 0.02), (0.55, -0.04, "c"), (0.272, -0.04, "c"), (0.262, 0.0)],
        0.1, bevel=0.008)
    g.cut(frame, *[kit.bm_box((sx * 0.05, 0.12, 0.215), (0.018, 0.18, 0.07)) for sx in (1, -1)])
    g.cut(well, *[kit.bm_box((sx * 0.05, 0.41, 0.115), (0.018, 0.24, 0.21)) for sx in (1, -1)])
    slab(g, "FloorPlate", "Blued", [(0.268, -0.036, "c"), (0.556, -0.036, "c"), (0.562, -0.05), (0.552, -0.064),
                                    (0.27, -0.064), (0.262, -0.05)], 0.104, bevel=0.005)
    g.box("PlateCatch", "Dark", (0, 0.31, -0.064), (0.05, 0.02, 0.006), bevel=0)
    for i, (y, zz) in enumerate(((0.025, 0.3), (0.32, 0.3))):
        g.screw(f"Pin{i}", (0.035, y, zz), r=0.01, role="Steel", mirror=True)
    # The ring hammer behind the bolt (its loop a real hole).
    slab(g, "HammerStem", "Blued", [(-0.105, 0.27), (-0.11, 0.31), (-0.14, 0.36), (-0.165, 0.36), (-0.15, 0.31),
                                    (-0.13, 0.27)], 0.03, bevel=0.004)
    washer(g, "HammerRing", "Blued", (0, -0.165, 0.395), (1, 0, 0), 0.02, 0.04, 0.03, seg=20)
    slab(g, "Trigger", "Copper", [(0.14, 0.15), (0.145, 0.1), (0.13, 0.05), (0.108, 0.03), (0.096, 0.04),
                                  (0.112, 0.08), (0.118, 0.15)], 0.026, bevel=0.004)
    g.band("Guard", "Blued", [(0.236, 0.16), (0.232, 0.075), (0.205, 0.02), (0.148, -0.01), (0.072, -0.01),
                              (0.028, 0.03), (0.01, 0.085), (0.005, 0.165)], 0.024, 0.06, bevel=0.007)
    # The broomhandle: a round grip turned with grooves round it, a steel ferrule and
    # cap with the shoulder-stock slot, and a lanyard loop.
    top, length = kit.Vector((0, -0.02, 0.2)), 0.5
    axis = kit.Vector((0, -0.07, -0.47)).normalized()
    loop = [(0.0, 0.0), (0.056, 0.0)]
    grooves, g0, pitch = 15, 0.07, 0.025
    for k in range(grooves):
        d = g0 + k * pitch
        r = 0.06 + 0.008 * math.sin(math.pi * min(d / (length * 0.85), 1.0))
        loop += [(r, d - 0.008), (r - 0.006, d), (r, d + 0.008)]
    loop += [(0.066, length - 0.03), (0.066, length), (0.0, length)]
    bm = kit.bm_lathe(loop, tuple(top), tuple(axis), seg=18)
    for v in bm.verts:
        v.co.x *= 0.86
    g.part("Grip", "WalnutGrip", bm, bevel=0, smooth=50)
    g.lathe("GripFerrule", "Blued", [(0.0, 0.0), (0.062, 0.0), (0.062, 0.03), (0.058, 0.045), (0.0, 0.045)],
            tuple(top - axis * 0.01), tuple(axis), seg=20, bevel=0)
    bottom = top + axis * length
    cap = g.lathe("ButtCap", "Blued", [(0.0, 0.0), (0.069, 0.0), (0.069, 0.028), (0.062, 0.036), (0.0, 0.036)],
                  tuple(bottom - axis * 0.004), tuple(axis), seg=20, bevel=0)
    fwd = kit.Vector((0, -axis.z, axis.y))
    g.cut(cap, kit.bm_box(tuple(bottom + axis * 0.012 - fwd * 0.07), (0.03, 0.05, 0.03)))
    loop_c = bottom + axis * 0.06 - fwd * 0.01
    g.cyl("LanyardStud", "Blued", tuple(bottom + axis * 0.03), tuple(loop_c - axis * 0.012), 0.009, seg=10, bevel=0)
    torus(g, "Lanyard", "Blued", tuple(loop_c + axis * 0.012), (1, 0, 0), 0.024, 0.0055)


def grapeshot(g):
    """Epic: the nine-shot revolver whose cylinder turns round a fat shot barrel. An
    octagon top barrel, the shot barrel under it joined by a gold muzzle band, a
    loading lever on the right, a gold selector on the hammer nose, spur guard,
    engraved blued frame, silver cylinder, checkered walnut grip and a lanyard ring."""
    z = BORE_Z
    muzzle = 1.32
    shot_end = 0.94
    cyl_r, cy0, cy1 = 0.145, 0.1, 0.36
    ring_r = 0.68 * cyl_r
    cyl_z = z - ring_r
    g.barrel("Barrel", "BluedEngraved", cy1 + 0.004, muzzle, 0.047, z, sides=8, bore=0.55)
    g.barrel("ShotBarrel", "BluedEngraved", cy1 + 0.004, shot_end, 0.054, cyl_z, bore=0.76)
    g.lathe("ShotMuzzle", "Gold", [(0.052, 0.0), (0.06, 0.0), (0.06, 0.026), (0.052, 0.026)],
            (0, shot_end - 0.028, cyl_z), seg=24, bevel=0)
    g.lathe("TopBand", "Gold", [(0.05, 0.0), (0.056, 0.0), (0.056, 0.026), (0.05, 0.026)],
            (0, shot_end - 0.028, z), seg=20, bevel=0)
    g.box("BandWeb", "Gold", (0, shot_end - 0.015, (z + cyl_z) / 2), (0.05, 0.026, 0.06), bevel=0.004)
    g.lathe("MuzzleBand", "Gold", [(0.05, 0.0), (0.056, 0.0), (0.056, 0.022), (0.05, 0.022)],
            (0, muzzle - 0.05, z), seg=20, bevel=0)
    slab(g, "FrontSight", "Gold", [(muzzle - 0.1, z + 0.04, "c"), (muzzle - 0.06, z + 0.04, "c"),
                                   (muzzle - 0.065, z + 0.07), (muzzle - 0.085, z + 0.076)], 0.016, bevel=0.003)
    # The barrel lug: a compact block round both breeches, sitting on the frame's nose.
    slab(g, "Lug", "BluedEngraved", [(cy1 + 0.002, 0.334, "c"), (cy1 + 0.002, 0.128, "c"), (0.41, 0.124),
                                     (0.448, 0.14), (0.472, 0.18), (0.48, 0.22), (0.48, 0.334, "c")], 0.118,
         bevel=0.012, segs=2)
    # The loading lever on the right, hinged at the lug, latched at the gold band.
    lever_x = 0.074
    g.band("Lever", "CaseHard", [(0.455, 0.262), (0.6, 0.268), (0.75, 0.27), (shot_end - 0.04, 0.268)],
           0.026, 0.022, x=lever_x, bevel=0.005)
    g.sphere("LeverKnob", "CaseHard", (lever_x, shot_end - 0.038, 0.268), 0.017, scale=(0.9, 1.3, 1.0), seg=(12, 8))
    g.screw("LeverPin", (lever_x + 0.011, 0.455, 0.262), r=0.012, role="Gold")
    g.box("LeverCatch", "Gold", (0.058, shot_end - 0.015, 0.27), (0.03, 0.026, 0.02), bevel=0.004)
    # The fat nine-shot cylinder, unfluted, silver engraved, nipples behind it.
    body = light_cylinder(g, "Cylinder", "SilverEngraved", cy0, cy1, cyl_r, cyl_z, shots=9, chamber_at=0.68,
                          chamber_r=0.16, fluted=False)
    cylinder_stops(g, body, cy0 + 0.035, cyl_r, cyl_z, 9, offset=math.pi / 9, size=(0.02, 0.026, 0.014))
    nipples(g, "Nipple", cy0, cyl_z, ring_r, 9, cap="Copper")
    g.cyl("ShotNipple", "Steel", (0, cy0 - 0.012, cyl_z), (0, cy0, cyl_z), 0.03, seg=16, bevel=0)
    shield = cy0 - 0.022
    frame = slab(g, "Frame", "BluedEngraved", [
        (0.375, 0.128), (0.388, 0.09), (0.38, 0.045), (0.35, 0.026), (0.2, 0.024), (0.12, 0.03), (0.05, 0.03),
        (0.0, 0.03), (-0.048, 0.06), (-0.072, 0.15), (-0.067, 0.25), (-0.042, 0.32), (-0.006, 0.37), (0.03, 0.39),
        (0.06, 0.386, "c"), (shield, 0.374, "c"), (shield, 0.07, "c"), (cy1 + 0.004, 0.07, "c"),
        (cy1 + 0.004, 0.128, "c")], 0.15, bevel=0.014, segs=2)
    g.cut(frame, kit.bm_box((0, -0.01, 0.36), (0.064, 0.11, 0.2)))
    for i, (y, zz) in enumerate(((-0.018, 0.24), (0.04, 0.1), (0.3, 0.05))):
        g.screw(f"FrameScrew{i}", (0.076, y, zz), r=0.013, role="Gold", mirror=True)
    sa_hammer(g, "CaseHard", dy=-0.01, dz=0.004)
    # The selector: a gold nose on the hammer that flips to fire the shot barrel.
    slab(g, "Selector", "Gold", [(0.022, 0.392), (0.05, 0.4), (0.062, 0.388), (0.052, 0.37), (0.03, 0.372)],
         0.04, bevel=0.004)
    g.screw("SelectorPin", (0.021, 0.038, 0.385), r=0.008, role="Gold", mirror=True)
    sa_trigger(g, "Gold")
    # The guard, with a finger spur hanging from its back that curls forward.
    band_guard(g, "SilverEngraved")
    g.band("GuardSpur", "SilverEngraved", [(0.004, -0.1), (-0.008, -0.135), (-0.004, -0.17), (0.016, -0.192),
                                           (0.044, -0.192), (0.056, -0.178)], 0.026, 0.06, sub=3, bevel=0.007)
    path = [(-0.024, 0.12), (-0.046, 0.0), (-0.074, -0.12), (-0.108, -0.225), (-0.146, -0.3), (-0.186, -0.342)]
    strapped_grip(g, "WalnutChecker", "SilverEngraved", path, PLOW_WIDTHS, PLOW_BACK, PLOW_FRONT)
    g.screw("GripScrew", (0.077, path[2][0] - 0.005, path[2][1]), r=0.013, role="Gold", mirror=True)
    butt = path[-1]
    g.cyl("LanyardStud", "Gold", (0, butt[0] + 0.01, butt[1] - 0.04), (0, butt[0] + 0.008, butt[1] - 0.062),
          0.011, seg=10, bevel=0)
    torus(g, "Lanyard", "Gold", (0, butt[0] + 0.006, butt[1] - 0.09), (1, 0, 0), 0.028, 0.006)


def gunslingers_oath(g):
    """Legendary: a long-barreled engraved silver single-action. Starsteel glows in
    the chambers and down a rib on the barrel; sandalwood grip with a gold star."""
    muzzle = 1.5
    path = single_action(g, muzzle=muzzle, frame="SilverEngraved", barrel="BluedEngraved",
                         cylinder="SilverEngraved", grip="Sandalwood", strap="Gold", hammer="SilverEngraved",
                         guard="Gold", trigger="Gold", chamber_glow="GlowStar", grip_screw=False)
    z = BORE_Z
    # A ventilated rib along the barrel top with a starsteel line set into it.
    g.box("Rib", "SilverEngraved", (0, (0.5 + muzzle - 0.1) / 2, z + 0.066), (0.03, muzzle - 0.6, 0.022),
          bevel=0.005, segs=2)
    g.box("RibGlow", "GlowStar", (0, (0.5 + muzzle - 0.1) / 2, z + 0.0775), (0.008, muzzle - 0.64, 0.004), bevel=0)
    for k, y in enumerate((0.5, muzzle - 0.06)):
        g.lathe(f"Band{k}", "Gold", [(0.06, 0.0), (0.066, 0.006), (0.066, 0.034), (0.06, 0.04), (0.056, 0.04),
                                     (0.056, 0.0)], (0, y, z), seg=28, bevel=0)
    # Raised gold scrolls on the frame, both sides.
    for k, (c, r1, turns, start, flip) in enumerate((((-0.012, 0.165), 0.036, 1.4, 0.0, 1),
                                                       ((0.372, 0.2), 0.028, 1.3, math.pi, -1))):
        g.scroll(f"Scroll{k}", "Gold", c, 0.004, r1, turns, 0.079, start=start, flip=flip, mirror=True)
    # Gold star set into each grip panel, and a lanyard ring at the butt.
    mid = path[2]
    g.part("GripStar", "Gold", kit.bm_extrude(star_pts(mid[0] - 0.01, mid[1] + 0.02, 0.045, 0.019), 0.01, 0.082),
           bevel=0.002, segs=1, mirror=True)
    butt = path[-1]
    g.lathe("Lanyard", "Gold", [(0.024, -0.006), (0.032, -0.006), (0.032, 0.006), (0.024, 0.006)],
            (0, butt[0] + 0.03, butt[1] - 0.045), (1, 0, 0), seg=20, bevel=0)


GUNS = [
    entry("Peacekeeper", "Peacekeeper", 1, "Common", "Frontier",
          "The single-action army revolver: RDR2's Cattleman, every cowboy film",
          "Fan the Hammer: empty the cylinder in one burst", peacekeeper),
    entry("LawmansBreaktop", "Lawman's Breaktop", 1, "Rare", "Lawman",
          "The Schofield top-break: RDR2's Schofield, Calloway's and Otis Miller's revolvers",
          "Snap Reload: break it open and drop in all six at once", lawmans_breaktop),
    entry("Brasslever", "Brasslever", 2, "Rare", "Frontier oddity",
          "The Volcanic lever-action pistol (RDR2's Volcanic)",
          "Lever Rush: work the ring lever for a fast string of shots", brasslever),
    entry("Duckfoot", "Duckfoot", 2, "Rare", "Frontier oddity (fun)",
          "The duck's-foot pistol: four barrels fired at once in a fan",
          "Fan Fire: four balls at once in a wide spread", duckfoot),
    entry("BigIron", "Big Iron", 3, "Epic", "Outlaw legend",
          "The Walker and Dragoon horse pistols, True Grit's Rooster Cogburn, the song",
          "Big Iron: a slow, heavy shot that knocks the target down", big_iron),
    entry("Broomhandle", "Broomhandle", 3, "Rare", "Frontier oddity",
          "The Mauser C96 broomhandle (RDR2's Mauser)",
          "Stripper Clip: ten quick shots, all ten reloaded at once", broomhandle),
    entry("Grapeshot", "Grapeshot", 4, "Epic", "Outlaw legend",
          "The LeMat grapeshot revolver (RDR2, Hunt: Showdown)",
          "Flip the Nose: the next shot fires the shot barrel, a close blast", grapeshot),
    entry("GunslingersOath", "Gunslinger's Oath", 4, "Legendary", "Starsteel legend",
          "The Dark Tower's sandalwood revolvers, Trigun's silver gun, RDR2's engraved one-offs",
          "Last Light: six shots that each find a different target", gunslingers_oath),
]
