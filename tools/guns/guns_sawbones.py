"""Sawbones: a side-by-side coach gun sawed off into a pistol (gunkit3).

Grip space: origin in the hand, +Y toward the muzzle, +Z up, +X the gun's right;
1 unit = 1 stud, about 0.14 stud to the inch, the barrels a touch fatter so they
read in game. An original Wild West design: blued barrels joined by a top rib with
a brass bead and a lower rib, a case-hardened boxlock with fences, two hammers sunk
in pockets in its sides, a top lever, two triggers in one guard, a splinter forend
with an Anson push-rod release, and the stock cut down to a curved pistol grip.
"""
import math

import bmesh
import bpy
from mathutils import Vector
from mathutils.geometry import tessellate_polygon

import gunkit3 as kit
from guns_pistols3 import bm_slab, torus

# Layout (studs) -----------------------------------------------------------------------------
BORE_Z = 0.31
BARREL_X = 0.058          # each barrel's axis, either side of the centre line
BREECH_Y = 0.332          # the standing breech face the barrels close against
MUZZLE_Y = 1.1
BARREL_LEN = MUZZLE_Y - BREECH_Y
BORE_R = 0.0425           # 12 bore: thin walls so the muzzles read as two big holes
# Outer barrel profile, (radius, distance from the breech): chamber swell, forcing
# cone, a gentle taper, a chamfered crown.
BARREL_PROFILE = [(0.059, 0.0), (0.059, 0.1), (0.0555, 0.145), (0.0535, 0.36), (0.0522, BARREL_LEN - 0.006),
                  (0.0494, BARREL_LEN)]
# The ribs reach this far toward the bore line, still buried in the barrels at their
# edges; any deeper and they fill the seam between the muzzles with a flat web.
RIB_ROOT = 0.018

ACTION_HALF_W = 0.112
STRAP_Z = 0.35            # top strap, under the barrel tops so the fences stand up
BAR_TOP = 0.251           # the action flats under the barrels
HINGE = Vector((0.535, 0.2))
KNUCKLE_R = 0.045
# Where the cut-down stock meets the action: a straight face leaning back. The grip
# is lofted between two rails (its back and front lines) starting on this face.
JOINT_BACK = Vector((-0.028, 0.312))
JOINT_FRONT = Vector((0.085, 0.148))
JOINT_LIP = 0.006         # the wood sits this far inside the action's rear edges

HAMMER_PIVOT = Vector((0.205, 0.292))
HAMMER_X = 0.093          # hammer centre plane; its outer face sits just under the action side
HAMMER_T = 0.03


# Geometry helpers --------------------------------------------------------------------------------

def _dedupe(pts, eps=1e-5):
    out = []
    for p in pts:
        if not out or (Vector(p) - Vector(out[-1])).length > eps:
            out.append(p)
    if len(out) > 2 and (Vector(out[0]) - Vector(out[-1])).length <= eps:
        out.pop()
    return out


def _inward_offsets(pts):
    """Per-point miter vectors pointing into a closed (y, z) outline, scaled so an
    inset of d along them keeps both neighbouring edges d away."""
    n = len(pts)
    area = sum(pts[i][0] * pts[(i + 1) % n][1] - pts[(i + 1) % n][0] * pts[i][1] for i in range(n))
    sign = 1.0 if area > 0 else -1.0
    out = []
    for i in range(n):
        a, b, c = Vector(pts[i - 1]), Vector(pts[i]), Vector(pts[(i + 1) % n])
        e0, e1 = (b - a).normalized(), (c - b).normalized()
        n0, n1 = Vector((-e0.y, e0.x)) * sign, Vector((-e1.y, e1.x)) * sign
        m = n0 + n1
        m = m.normalized() if m.length > 1e-6 else n0
        out.append(m / max(m.dot(n0), 0.35))
    return out


def bm_round_slab(pts, half_w, radius, steps=4, x=0.0):
    """A closed (y, z) outline made solid across X with flat side faces and a quarter
    round of `radius` (one value or one per point) on every edge round them: a
    machined or cast part instead of a flat cut-out."""
    pts = _dedupe(pts)
    n = len(pts)
    radii = list(radius) if isinstance(radius, (list, tuple)) else [radius] * n
    if max(radii) >= half_w:
        raise ValueError("edge radius must stay under the half width")
    offsets = _inward_offsets(pts)
    bm = bmesh.new()

    def loop(sign, th):
        verts = []
        for (y, z), o, r in zip(pts, offsets, radii):
            p = Vector((y, z)) + o * (r * (1 - math.sin(th)))
            verts.append(bm.verts.new((x + sign * (half_w - r * (1 - math.cos(th))), p.x, p.y)))
        return verts

    angles = [math.pi / 2 * k / steps for k in range(steps + 1)]
    loops = [loop(1, th) for th in angles] + [loop(-1, th) for th in reversed(angles)]
    for a, b in zip(loops, loops[1:]):
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    # Side faces triangulated: the exact Boolean misreads big concave n-gons.
    flat = [Vector((v.co.y, v.co.z, 0.0)) for v in loops[0]]
    for tri in tessellate_polygon([flat]):
        bm.faces.new([loops[0][k] for k in tri])
        bm.faces.new([loops[-1][k] for k in reversed(tri)])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def bake_cuts(obj, smooth=40):
    """Apply an object's Boolean cuts to its mesh and mark sharp edges on the result:
    left smooth, the rims of shallow cuts let the weighted normals tilt the big flat
    faces round them into streaks."""
    deps = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(deps))
    old = obj.data
    obj.modifiers.clear()
    obj.data = mesh
    bpy.data.meshes.remove(old)
    mesh.set_sharp_from_angle(angle=math.radians(smooth))
    return obj


def sharpen_flat_faces(objs, axis=0):
    """Mark sharp the border of each flat side face (normal along `axis`): its long
    sliver triangles then shade flat instead of picking up the rounds' tilt as streaks."""
    for obj in objs if isinstance(objs, list) else [objs]:
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        for edge in bm.edges:
            faces = edge.link_faces
            if len(faces) == 2 and (abs(faces[0].normal[axis]) > 0.9999) != (abs(faces[1].normal[axis]) > 0.9999):
                edge.smooth = False
        bm.to_mesh(obj.data)
        bm.free()
    return objs


def round_slab(g, name, role, ctrl, half_w, radius, x=0.0, sub=3, steps=4, mirror=False, bevel=0.002, **kw):
    """A spline outline (kit.spline control points) as a rounded slab part. `radius`
    may be a function of (y, z), for edges that soften toward the bottom."""
    pts = _dedupe(kit.spline(ctrl, sub=sub))
    radii = [radius(y, z) for y, z in pts] if callable(radius) else radius
    kw.setdefault("smooth", 40)
    return sharpen_flat_faces(g.part(name, role, bm_round_slab(pts, half_w, radii, steps, x), bevel=bevel,
                                     mirror=mirror, **kw))


def flat_on_top(bm):
    """Swap X and Z: a slab drawn in the (y, x) plane comes out lying flat."""
    for v in bm.verts:
        v.co.x, v.co.z = v.co.z, v.co.x
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def resample(ctrl, count, sub=8):
    """`count` points spaced evenly along a smoothed open (y, z) line."""
    line = [Vector(p) for p in kit.spline(ctrl, closed=False, sub=sub)]
    lengths = [(b - a).length for a, b in zip(line, line[1:])]
    total = sum(lengths)
    out = []
    for k in range(count):
        s, acc = total * k / (count - 1), 0.0
        for i, seg in enumerate(lengths):
            if acc + seg >= s or i == len(lengths) - 1:
                out.append(line[i].lerp(line[i + 1], min(max((s - acc) / seg, 0.0), 1.0) if seg > 0 else 0.0))
                break
            acc += seg
    return out


def ramp(keys, t):
    """Piecewise-linear value at fraction t from (fraction, value) keys."""
    for (t0, v0), (t1, v1) in zip(keys, keys[1:]):
        if t <= t1:
            return v0 + (v1 - v0) * (t - t0) / max(t1 - t0, 1e-6)
    return keys[-1][1]


def rail_frames(back, front, widths, squareness, count=34):
    """Sections for a part lofted between two side-view rails, its back line and its
    front line: each section spans the pair of points at the same fraction of their
    lengths, so the side silhouette is exactly the rails. Each is (centre, half axis
    from front to back, half width, superellipse exponent)."""
    frames = []
    for k, (b, f) in enumerate(zip(resample(back, count), resample(front, count))):
        t = k / (count - 1)
        c2, u2 = (b + f) / 2, (b - f) / 2
        frames.append((Vector((0, c2.x, c2.y)), Vector((0, u2.x, u2.y)), ramp(widths, t), 2 / ramp(squareness, t)))
    return frames


def section_point(frame, th):
    """The point at parameter th round a rail section (th 0 is the gun's right side)."""
    c, u, w, e = frame
    cs, sn = math.cos(th), math.sin(th)
    return c + Vector((w * math.copysign(abs(cs) ** e, cs), 0, 0)) + u * math.copysign(abs(sn) ** e, sn)


def section_normal(frame, th):
    """The outward normal of a rail section at th, in the section's plane."""
    c, u = frame[0], frame[1]
    tangent = section_point(frame, th + 1e-3) - section_point(frame, th - 1e-3)
    nrm = tangent.cross(Vector((1, 0, 0)).cross(u)).normalized()
    return nrm if nrm.dot(section_point(frame, th) - c) > 0 else -nrm


def bm_skin_panel(frames, k0, k1, half_angles, offset, depth, centre_th=0.0, cols=7):
    """An inlaid panel on a rail-lofted surface: sections k0..k1, each spanning
    centre_th +- its half angle, standing `offset` proud and sunk `depth` below."""
    bm = bmesh.new()
    outer, inner = [], []
    for k, half in zip(range(k0, k1 + 1), half_angles):
        orow, irow = [], []
        for j in range(cols + 1):
            th = centre_th - half + 2 * half * j / cols
            p, nrm = section_point(frames[k], th), section_normal(frames[k], th)
            orow.append(bm.verts.new(p + nrm * offset))
            irow.append(bm.verts.new(p - nrm * depth))
        outer.append(orow)
        inner.append(irow)
    rows = len(outer)
    for k in range(rows - 1):
        for j in range(cols):
            bm.faces.new((outer[k][j], outer[k][j + 1], outer[k + 1][j + 1], outer[k + 1][j]))
            bm.faces.new((inner[k][j], inner[k + 1][j], inner[k + 1][j + 1], inner[k][j + 1]))
    rim = ([(k, 0) for k in range(rows)] + [(rows - 1, j) for j in range(1, cols + 1)]
           + [(k, cols) for k in range(rows - 2, -1, -1)] + [(0, j) for j in range(cols - 1, 0, -1)])
    for (ka, ja), (kb, jb) in zip(rim, rim[1:] + rim[:1]):
        bm.faces.new((outer[ka][ja], outer[kb][jb], inner[kb][jb], inner[ka][ja]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def loft_rings(stations, n=24, per=3, side=Vector((1, 0, 0))):
    """The rings of kit.bm_loft (same stations, same Catmull-Rom path), returned so a
    loft can be capped and continued by hand."""
    centres = [Vector(s[0]) for s in stations]
    dims = [Vector((s[1], s[2], s[3])) for s in stations]
    pows = [Vector((s[4], 0, 0)) for s in stations]
    count = (len(stations) - 1) * per
    rings, frames = [], []
    for k in range(count + 1):
        t = k / count
        c = kit._cr(centres, t)
        tan = (kit._cr(centres, min(t + 1e-3, 1)) - kit._cr(centres, max(t - 1e-3, 0))).normalized()
        sd = (side - tan * side.dot(tan)).normalized()
        up = tan.cross(sd).normalized()
        w, top, bot = kit._cr(dims, t)
        e = 2 / max(kit._cr(pows, t).x, 1.2)
        ring = []
        for i in range(n):
            th = 2 * math.pi * i / n
            cs, sn = math.cos(th), math.sin(th)
            ring.append(c + sd * (w * math.copysign(abs(cs) ** e, cs))
                        + up * ((top if sn > 0 else bot) * math.copysign(abs(sn) ** e, sn)))
        rings.append(ring)
        frames.append((c, tan, up))
    return rings, frames


def bm_tube(rings, caps=(True, True)):
    """A solid through rings of equal size, its open ends capped flat."""
    bm = bmesh.new()
    verts = [[bm.verts.new(p) for p in ring] for ring in rings]
    n = len(rings[0])
    for a, b in zip(verts, verts[1:]):
        for i in range(n):
            bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    for ring, cap in zip((verts[0], verts[-1]), caps):
        if cap:
            face = bm.faces.new(ring)
            bmesh.ops.triangulate(bm, faces=[face], quad_method="BEAUTY", ngon_method="EAR_CLIP")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def scaled_ring(ring, centre, k, shift):
    return [centre + (p - centre) * k + shift for p in ring]


def bm_groove(path, w, x_face, depth, side=1):
    """A cutter for an engraved line: a square-section ring along a closed (y, z) path,
    sunk `depth` into the side face at x_face."""
    pts = [Vector(p) for p in _dedupe(path)]
    n = len(pts)
    bm = bmesh.new()
    rows = []
    for k in range(n):
        tan = (pts[(k + 1) % n] - pts[k - 1]).normalized()
        nrm = Vector((-tan.y, tan.x))
        o, i = pts[k] + nrm * (w / 2), pts[k] - nrm * (w / 2)
        xa, xb = side * (x_face + 0.01), side * (x_face - depth)
        rows.append((bm.verts.new((xa, o.x, o.y)), bm.verts.new((xa, i.x, i.y)),
                     bm.verts.new((xb, o.x, o.y)), bm.verts.new((xb, i.x, i.y))))
    for k in range(n):
        a, c = rows[k], rows[(k + 1) % n]
        bm.faces.new((a[0], c[0], c[1], a[1]))
        bm.faces.new((a[3], c[3], c[2], a[2]))
        bm.faces.new((a[2], c[2], c[0], a[0]))
        bm.faces.new((a[1], c[1], c[3], a[3]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def flush_screw(g, name, c, r, role="Blued", slot_deg=None, mirror=False):
    """A screw or pin head sunk in a right side face (x = c's x), domed a hair proud.
    A slot is cut across it at `slot_deg` (None: a plain pin)."""
    x, y, z = c
    head = kit.bm_lathe([(0.0, -0.004), (r, -0.004), (r, 0.0006), (r * 0.8, 0.0019), (0.0, 0.0025)],
                        (x, y, z), (1, 0, 0), seg=16)
    made = g.part(name, role, head, bevel=0, mirror=mirror)
    if slot_deg is None:
        return made
    for obj, sx in zip(made if isinstance(made, list) else [made], (1, -1)):
        g.cut(obj, kit.bm_box((sx * (x + 0.002), y, z), (0.004, r * 2.4, r * 0.3), rot=(slot_deg, 0, 0)))
    return made


def barrel_radius(d):
    """The outer barrel radius `d` ahead of the breech."""
    prof = BARREL_PROFILE
    for (r0, d0), (r1, d1) in zip(prof, prof[1:]):
        if d <= d1:
            return r0 + (r1 - r0) * (d - d0) / max(d1 - d0, 1e-6)
    return prof[-1][0]


def action_radius(y, z):
    """Edge round on the action: a crowned top strap and a rounded belly, as a forged
    action is filed up."""
    return 0.026 + 0.004 * kit.smoothstep(0.3, 0.2, z)


# The parts ----------------------------------------------------------------------------------------

def barrels(g):
    """Two barrels with real bores, a top rib with a brass bead, a lower rib."""
    loop = [(0.0, 0.0)] + BARREL_PROFILE + [(BORE_R + 0.0015, BARREL_LEN), (BORE_R, BARREL_LEN - 0.002),
                                            (BORE_R, BARREL_LEN - 0.26), (0.0, BARREL_LEN - 0.26)]
    for side, x in (("R", BARREL_X), ("L", -BARREL_X)):
        g.lathe("Barrel" + side, "Blued", loop, (x, BREECH_Y, BORE_Z), seg=32, bevel=0)
        # A dark liner just inside the bore and a plug behind it: the bores read black.
        g.lathe("BoreLiner" + side, "Bore", [(BORE_R - 0.0012, 0.0), (BORE_R - 0.0003, 0.0), (BORE_R - 0.0003, 0.24),
                                             (BORE_R - 0.0012, 0.24)], (x, MUZZLE_Y - 0.243, BORE_Z), seg=24, bevel=0)
        g.cyl("BorePlug" + side, "Bore", (x, MUZZLE_Y - 0.25, BORE_Z), (x, MUZZLE_Y - 0.06, BORE_Z), BORE_R - 0.001,
              seg=16, bevel=0)
    g.tip = (MUZZLE_Y, BORE_Z)
    # The top rib sits in the valley and stands a hair above the barrels, tapering with
    # them; both ribs stop short of the crowns.
    stops = [0.0, 0.1, 0.145, 0.36, BARREL_LEN - 0.008]
    top = [(BREECH_Y + d, BORE_Z + barrel_radius(d) + 0.003, "c") for d in stops]
    rib = [(BREECH_Y, BORE_Z + RIB_ROOT, "c")] + top + [(BREECH_Y + stops[-1], BORE_Z + RIB_ROOT, "c")]
    g.part("TopRib", "BluedWorn", bm_slab(kit.spline(rib, sub=1), 0.026), bevel=0.003, segs=2)
    bead_y = MUZZLE_Y - 0.028
    bead_z = BORE_Z + barrel_radius(BARREL_LEN - 0.028) + 0.003
    g.cyl("BeadBase", "Brass", (0, bead_y, bead_z - 0.002), (0, bead_y, bead_z + 0.004), 0.0065, seg=12, bevel=0)
    g.sphere("Bead", "Brass", (0, bead_y, bead_z + 0.0095), 0.008, seg=(14, 8))
    low_y = 0.84  # starts inside the forend tip
    low = [(low_y, BORE_Z - RIB_ROOT, "c"), (low_y, BORE_Z - barrel_radius(low_y - BREECH_Y) + 0.007, "c"),
           (MUZZLE_Y - 0.008, BORE_Z - barrel_radius(BARREL_LEN - 0.008) + 0.007, "c"),
           (MUZZLE_Y - 0.008, BORE_Z - RIB_ROOT, "c")]
    g.part("LowerRib", "Blued", bm_slab(kit.spline(low, sub=1), 0.028), bevel=0.003, segs=2)


def action_outline():
    """The boxlock's side profile, clockwise from the top of the breech face: the bar
    and knuckle under the barrels, the belly over the triggers, the face the stock
    meets, the top strap rounding over into it."""
    hy, hz = HINGE
    knuckle = [(hy + KNUCKLE_R * math.cos(math.radians(a)), hz + KNUCKLE_R * math.sin(math.radians(a)), "c")
               for a in range(80, -61, -14)]
    return ([(BREECH_Y, STRAP_Z, "c"), (BREECH_Y, BAR_TOP, "c"), (hy - 0.02, BAR_TOP, "c")] + knuckle
            + [(0.46, 0.158), (0.38, 0.153), (0.3, 0.146), (0.22, 0.14), (0.15, 0.137), (0.11, 0.14),
               (JOINT_FRONT.x, JOINT_FRONT.y, "c"), (JOINT_BACK.x, JOINT_BACK.y, "c"), (-0.01, 0.333),
               (0.015, 0.345), (0.045, STRAP_Z, "c")])


# The hammer's side outline about its pivot: lobe, neck front, head and nose, the
# spur's top running back to the curl, the curl, the spur's underside, the neck rear.
HAMMER_LOCAL = [(-0.022, -0.012), (-0.006, -0.025), (0.013, -0.023), (0.025, -0.009), (0.03, 0.012), (0.036, 0.03),
                (0.046, 0.045), (0.062, 0.052), (0.088, 0.05, "c"), (0.1, 0.066, "c"), (0.098, 0.084), (0.08, 0.096),
                (0.055, 0.102), (0.03, 0.108), (0.005, 0.116), (-0.02, 0.126), (-0.038, 0.136), (-0.048, 0.146),
                (-0.054, 0.16), (-0.056, 0.174), (-0.066, 0.175), (-0.071, 0.158), (-0.068, 0.138), (-0.06, 0.122),
                (-0.042, 0.11), (-0.02, 0.1), (0.0, 0.092), (0.016, 0.084), (0.03, 0.076), (0.022, 0.06), (0.01, 0.042),
                (-0.004, 0.026), (-0.016, 0.014), (-0.025, 0.002)]
# Grooves filed across the curl the thumb pulls on: (y, z) about the pivot, the edge's angle.
HAMMER_SERRATIONS = [(-0.043, 0.141, -55), (-0.05, 0.152, -67), (-0.055, 0.164, -82)]


def hammer_outline():
    """The right hammer at rest on its striker, in grip space: a lobe round the
    tumbler, a neck leaning forward to the head, a spur running back off the head
    and curling up at its end under the thumb."""
    return [(HAMMER_PIVOT.x + p[0], HAMMER_PIVOT.y + p[1]) + tuple(p[2:]) for p in HAMMER_LOCAL]


def hammer_pocket():
    """The recess in the action side the hammer's lobe and neck swing in."""
    local = [(-0.031, -0.008), (-0.024, -0.026), (0.002, -0.032), (0.025, -0.021), (0.033, 0.002), (0.04, 0.025),
             (0.052, 0.044), (0.072, 0.055), (0.1, 0.054), (0.118, 0.06), (0.13, 0.1, "c"), (0.0, 0.1, "c"),
             (-0.005, 0.045), (-0.022, 0.02)]
    return kit.spline([(HAMMER_PIVOT.x + p[0], HAMMER_PIVOT.y + p[1]) + tuple(p[2:]) for p in local], sub=2)


SIDEPLATE_LINE = [(0.296, 0.2), (0.299, 0.26), (0.293, 0.312), (0.265, 0.318), (0.1, 0.318), (0.045, 0.31),
                  (0.045, 0.27), (0.09, 0.212), (0.13, 0.18), (0.17, 0.177), (0.24, 0.18), (0.282, 0.186)]


def action(g):
    """The case-hardened boxlock: bar and knuckle, the body with its fences, the
    hammer pockets, a side-plate line, the trigger slot, hinge pin and screws."""
    # No bevel pass: the rounds are modelled, and the groove is too shallow to bevel cleanly.
    body = round_slab(g, "Action", "CaseHardFine", action_outline(), ACTION_HALF_W, action_radius, steps=3, bevel=0)
    pocket = bm_slab(hammer_pocket(), 0.08, x=HAMMER_X - HAMMER_T / 2 - 0.003 + 0.04)
    line = kit.spline(SIDEPLATE_LINE, sub=2)
    g.cut(body, pocket, kit.bm_mirror(pocket), bm_groove(line, 0.004, ACTION_HALF_W, 0.0025),
          bm_groove(line, 0.004, ACTION_HALF_W, 0.0025, side=-1), kit.bm_box((0, 0.148, 0.135), (0.032, 0.11, 0.03)))
    sharpen_flat_faces(bake_cuts(body))
    # Fences: domed shoulders behind each barrel, carrying the strikers.
    fence = [(0.0, 0.0), (0.057, 0.0), (0.057, 0.006), (0.053, 0.022), (0.043, 0.038), (0.026, 0.05), (0.0, 0.056)]
    for side, x in (("R", BARREL_X), ("L", -BARREL_X)):
        g.lathe("Fence" + side, "CaseHardFine", fence, (x, BREECH_Y, BORE_Z), (0, -1, 0), seg=28, bevel=0)
    striker_dir = Vector((0, -0.5, 0.866))
    for side, sx in (("R", 1), ("L", -1)):
        base = Vector((sx * HAMMER_X, 0.3, 0.343))
        g.cyl("Striker" + side, "Steel", base - striker_dir * 0.012, base + striker_dir * 0.006, 0.0065, seg=12,
              bevel=0)
    hy, hz = HINGE
    flush_screw(g, "HingePin", (ACTION_HALF_W, hy, hz), 0.02, slot_deg=30, mirror=True)
    for i, (y, z) in enumerate(((0.135, 0.195), (0.245, 0.205))):
        flush_screw(g, f"Pin{i}", (ACTION_HALF_W, y, z), 0.008, role="Steel", mirror=True)
    flush_screw(g, "PlateScrew", (ACTION_HALF_W, 0.07, 0.27), 0.012, slot_deg=-50, mirror=True)


def hammers(g):
    """Two case-hardened hammers in their pockets, serrated curls, tumbler screws."""
    pts = _dedupe(kit.spline(hammer_outline(), sub=2))
    for side, sx in (("R", 1), ("L", -1)):
        bm = bm_round_slab(pts, HAMMER_T / 2, 0.0045, steps=3, x=HAMMER_X)
        hammer = sharpen_flat_faces(g.part("Hammer" + side, "CaseHardFine", bm if sx > 0 else kit.bm_mirror(bm),
                                           bevel=0.002, smooth=40))
        if sx < 0:
            bm.free()
        g.cut(hammer, *[kit.bm_box((sx * HAMMER_X, HAMMER_PIVOT.x + y, HAMMER_PIVOT.y + z), (0.05, 0.0028, 0.012),
                                   rot=(deg, 0, 0)) for y, z, deg in HAMMER_SERRATIONS])
    flush_screw(g, "HammerScrew", (HAMMER_X + HAMMER_T / 2, HAMMER_PIVOT.x, HAMMER_PIVOT.y), 0.012, slot_deg=10,
                mirror=True)


def top_lever(g):
    """The opening lever on the top strap: a round spindle head behind the fences, the
    arm back along the strap, the thumbpiece swept out to the right."""
    plan = [(0.0, 0.284), (0.016, 0.277), (0.022, 0.262), (0.016, 0.246), (0.015, 0.16), (0.02, 0.11), (0.036, 0.085),
            (0.058, 0.07), (0.066, 0.057, "c"), (0.05, 0.05, "c"), (0.02, 0.058), (-0.014, 0.08), (-0.015, 0.16),
            (-0.016, 0.246), (-0.022, 0.262), (-0.016, 0.277)]
    pts = _dedupe(kit.spline([(y, x) + tuple(rest) for x, y, *rest in plan], sub=2))
    lever = flat_on_top(bm_round_slab(pts, 0.007, 0.0045, steps=3, x=STRAP_Z + 0.005))
    sharpen_flat_faces(g.part("TopLever", "CaseHardFine", lever, bevel=0.002, smooth=40), axis=2)
    flush_top = kit.bm_lathe([(0.0, 0.0), (0.012, 0.0), (0.012, 0.0006), (0.0095, 0.0019), (0.0, 0.0025)],
                             (0, 0.262, STRAP_Z + 0.012), (0, 0, 1), seg=16)
    spindle = g.part("LeverSpindle", "Steel", flush_top, bevel=0)
    g.cut(spindle, kit.bm_box((0, 0.262, STRAP_Z + 0.0145), (0.03, 0.0035, 0.004), rot=(0, 0, 40)))


def triggers(g):
    """Two triggers out of a slot in the trigger plate (front fires the right barrel),
    one long guard whose rear end runs into the grip."""
    rear =[(0.122, 0.15, "c"), (0.124, 0.12), (0.119, 0.092), (0.108, 0.067), (0.09, 0.051), (0.078, 0.055),
            (0.09, 0.074), (0.1, 0.097), (0.103, 0.122), (0.102, 0.15, "c")]
    front = [(y + 0.06, z + (0.008 if z < 0.14 else 0.0)) + tuple(rest) for y, z, *rest in rear]
    for name, ctrl in (("TriggerRear", rear), ("TriggerFront", front)):
        round_slab(g, name, "Blued", ctrl, 0.011, 0.0045, sub=2, steps=2, smooth=50)
    guard = [(0.29, 0.14), (0.25, 0.138), (0.222, 0.116), (0.196, 0.07), (0.164, 0.03), (0.118, 0.008),
             (0.068, 0.009), (0.04, 0.03), (0.028, 0.062), (0.026, 0.09)]
    g.band("Guard", "Blued", guard, 0.021, 0.048, sub=3, bevel=0.0075, segs=2)


def forend(g):
    """The splinter forend: a case-hardened iron cupping the knuckle, the walnut
    under the barrels, a steel tip with the Anson push-rod button."""
    hy, hz = HINGE
    r = KNUCKLE_R + 0.002
    arc = [(hy + r * math.cos(math.radians(a)), hz + r * math.sin(math.radians(a)), "c") for a in range(-60, 76, 15)]
    iron = [(0.612, 0.258, "c"), (0.602, 0.158, "c")] + arc + [(hy + r * math.cos(math.radians(75)), 0.258, "c")]
    round_slab(g, "ForendIron", "CaseHardFine", iron, 0.086, 0.01, sub=1)
    rows = [(0.598, 0.27, 0.166, 0.074, 3.8), (0.64, 0.27, 0.165, 0.075, 3.8), (0.74, 0.27, 0.169, 0.072, 3.6),
            (0.81, 0.27, 0.18, 0.066, 3.4), (0.84, 0.27, 0.189, 0.06, 3.2)]
    stations = [((0, y, (top + bot) / 2), w, (top + bot) / 2 - bot, top - (top + bot) / 2, p)
                for y, top, bot, w, p in rows]
    rings, frames = loft_rings(stations, n=28, per=2)
    g.part("Forend", "Walnut", bm_tube(rings), bevel=0, smooth=50)
    c, tan, _ = frames[-1]
    tip = [scaled_ring(rings[-1], c, 1.0, -tan * 0.004), scaled_ring(rings[-1], c, 1.0, tan * 0.012),
           scaled_ring(rings[-1], c, 0.9, tan * 0.017)]
    g.part("ForendTip", "Blued", bm_tube(tip), bevel=0, smooth=40)
    g.cyl("AnsonButton", "Steel", (0, 0.853, 0.214), (0, 0.862, 0.214), 0.0075, seg=14, bevel=0)


# The cut-down stock, drawn as its back line and front line in side view.
GRIP_BACK = [(-0.028, 0.312), (-0.053, 0.282), (-0.073, 0.235), (-0.088, 0.17), (-0.099, 0.095), (-0.107, 0.02),
             (-0.117, -0.06), (-0.13, -0.14), (-0.145, -0.19), (-0.161, -0.225), (-0.17, -0.24)]
GRIP_FRONT = [(0.085, 0.148), (0.058, 0.125), (0.04, 0.085), (0.03, 0.03), (0.024, -0.03), (0.016, -0.1),
              (0.004, -0.16), (-0.014, -0.22), (-0.035, -0.266), (-0.045, -0.278)]
GRIP_WIDTHS = [(0.0, 0.086), (0.1, 0.074), (0.22, 0.066), (0.4, 0.067), (0.6, 0.071), (0.85, 0.072), (1.0, 0.07)]
GRIP_SQUARENESS = [(0.0, 4.5), (0.1, 3.5), (0.25, 2.7), (1.0, 2.6)]
GRIP_SIDES = 24
# The checkered panel on each side: the section fractions it spans and its widest half angle.
CHECKER_SPAN = (0.3, 0.8)
CHECKER_HALF_ANGLE = math.radians(58)


def grip(g):
    """The stock sawed off behind the action and shaped into a curved pistol grip:
    flush with the action at its head, slim at the neck, a palm swell, checkered
    panels, a steel cap across the butt."""
    along = (JOINT_BACK - JOINT_FRONT).normalized()
    back = [tuple(JOINT_BACK - along * JOINT_LIP)] + GRIP_BACK[1:]
    front = [tuple(JOINT_FRONT + along * JOINT_LIP)] + GRIP_FRONT[1:]
    frames = rail_frames(back, front, GRIP_WIDTHS, GRIP_SQUARENESS, count=30)
    rings = [[section_point(f, 2 * math.pi * i / GRIP_SIDES) for i in range(GRIP_SIDES)] for f in frames]
    # One more ring just inside the action, so the wood's end face is hidden in it.
    into_action = Vector((0, along.y, -along.x)) * 0.008
    rings.insert(0, [p + into_action for p in rings[0]])
    g.part("Grip", "WalnutGrip", bm_tube(rings), bevel=0, smooth=50)
    # Checkered panels, pointed toward both ends, inlaid a hair proud on each side.
    k0, k1 = (round(t * (len(frames) - 1)) for t in CHECKER_SPAN)
    halves = [CHECKER_HALF_ANGLE * (0.3 + 0.7 * math.sin(math.pi * (k - k0) / (k1 - k0)) ** 0.6)
              for k in range(k0, k1 + 1)]
    for side, th in (("R", 0.0), ("L", math.pi)):
        g.part("Checker" + side, "WalnutChecker", bm_skin_panel(frames, k0, k1, halves, 0.0012, 0.004, th), bevel=0,
               smooth=50)
    # The grip cap: a steel disc with a chamfered rim across the butt.
    c, u = frames[-1][0], frames[-1][1]
    out = Vector((0, u.z, -u.y)).normalized()
    if out.dot(c - frames[-4][0]) < 0:
        out = -out
    last = rings[-1]
    cap = [scaled_ring(last, c, 1.03, -out * 0.006), scaled_ring(last, c, 1.03, out * 0.008),
           scaled_ring(last, c, 0.95, out * 0.012), scaled_ring(last, c, 0.78, out * 0.0145)]
    g.part("ButtCap", "Blued", bm_tube(cap), bevel=0, smooth=40)
    # A lanyard swivel at the heel of the cap: a stud, its eye, a ring linked through it.
    back_dir = u.normalized()
    base = c + back_dir * 0.032 + out * 0.012
    g.cyl("LanyardStud", "Blued", tuple(base - out * 0.006), tuple(base + out * 0.007), 0.0055, seg=12, bevel=0)
    eye = base + out * 0.0135
    torus(g, "LanyardEye", "Blued", tuple(eye), tuple(back_dir), 0.0075, 0.0026, seg=14, tube=6)
    torus(g, "LanyardRing", "Blued", tuple(eye + out * 0.02), (1, 0, 0), 0.02, 0.0032, seg=24, tube=6)


def sawbones(g):
    """Common: the plain working gun, blued barrels, case colours, oiled walnut."""
    barrels(g)
    action(g)
    hammers(g)
    top_lever(g)
    triggers(g)
    forend(g)
    grip(g)


GUNS = [dict(key="Sawbones", name="Sawbones", cls="Pistol", rarity="Common",
             look="A coach gun sawed off into a pistol: two short barrels, two hammers, a cut-down walnut grip",
             build=sawbones)]
