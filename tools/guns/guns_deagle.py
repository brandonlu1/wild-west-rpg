"""Badlands .50: a Desert Eagle-style .50 semi-auto hand cannon (gunkit3).

Built from side photos of the Mark XIX at 0.14 studs to the inch (10.75 in long,
6.25 in tall, 6 in barrel). What makes the silhouette: a slab-sided slide whose
rear block carries leaning serrations, an ambidextrous safety and the rear sight,
and whose long lower rails run forward under a fixed polygonal barrel; the barrel's
rail top sits a step below the slide top and runs to a tall squared muzzle with the
bore near its top; the frame's dust cover runs under it all almost to the muzzle;
a spur hammer over a short flat beavertail; a big squared trigger guard with a finger
hook; a long wrap-around rubber grip over a thin magazine baseplate.

One builder makes both guns; the finishes are its arguments.

Grip space: origin in the hand, +Y the muzzle, +Z up, +X the gun's right. The
slide's rear sits at y = -0.124 and the beavertail ends at y = -0.196, so at real
proportions the muzzle lands at y = 1.224.
"""
import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.geometry import tessellate_polygon

import gunkit3 as kit
import guns_pistols3 as p3

kit.FINISHES.update({
    "MatteBlack": dict(color="1F2024", metal=0.7, rough=0.42),
    "MatteBlackFrame": dict(color="1B1C20", metal=0.6, rough=0.48),
    "BrushedSteel": dict(color="8E939B", metal=1.0, rough=0.34),
    "Rubber": dict(color="0D0E10", metal=0.0, rough=0.85),
    # Polished, a touch less mirror-like than the kit's Gold so the flats keep their shape.
    "DeagleGold": dict(color="E0AE44", metal=1.0, rough=0.2),
    # Satin black for the gold gun's controls: a mirror black reads as a hole on a dark stage.
    "GunBlack": dict(color="1C1D22", metal=0.85, rough=0.3),
    "Etch": dict(color="8A8F98", metal=1.0, rough=0.35),
})

MARK_FONT = os.path.join(os.environ.get("WINDIR", "C:/Windows"), "Fonts", "bahnschrift.ttf")

# The profile, in studs (side view: y along the gun, z up).
BORE_Z = 0.36
SLIDE_TOP = 0.442
RAIL_TOP = 0.422        # the barrel's rail: a step below the slide top
SLIDE_W = 0.077         # half widths across X
FRAME_W = 0.071
SLIDE_REAR = -0.124     # the slide's bottom rear corner
SLIDE_BASE = 0.276      # slide bottom = frame top
SLIDE_FRONT = 0.365     # front face of the slide's rear block
RAILS_TOP = 0.34        # top of the slide's lower rails, either side of the barrel
RAILS_END = 1.068
MUZZLE = 1.224
DUST_END = 1.134        # front of the frame's dust cover
DUST_BASE = 0.184
REAR_LEAN = 0.5         # the slide's rear face and serrations lean forward this much per unit up
BORE_R = 0.036
TANG_END = -0.196       # the beavertail stops just behind the hammer spur (y -0.166)


def slide_rear(z):
    """y of the slide's leaning rear face at height z."""
    return SLIDE_REAR + REAR_LEAN * (z - SLIDE_BASE)


def front_strap(z):
    """y of the metal front strap (15 degrees) at height z, below the guard."""
    return 0.252 + 0.268 * z


def _interp(pts, x):
    """Linear interpolation through (x, value) pairs sorted by x."""
    if x <= pts[0][0]:
        return pts[0][1]
    for (x0, v0), (x1, v1) in zip(pts, pts[1:]):
        if x <= x1:
            return v0 + (v1 - v0) * (x - x0) / (x1 - x0)
    return pts[-1][1]


# The rubber's back edge rises diagonally to the frame under the beavertail, then
# runs down the back strap at 22 degrees; its front edge stops short of the front strap.
RUBBER_BACK_TOP = [(0.09, -0.083), (0.11, -0.078), (0.14, -0.068), (0.18, -0.053), (0.215, -0.041)]
RUBBER_WIDTH = [(-0.285, 0.085), (-0.1, 0.088), (0.1, 0.085), (0.215, 0.082)]
BACK_RUBBER_T = 0.012   # rubber thickness over the metal back strap


def rubber_back(z):
    return _interp(RUBBER_BACK_TOP, z) if z >= 0.09 else -0.083 + 0.4 * (z - 0.09)


def rubber_front(z):
    return front_strap(z) - 0.035 if z <= 0 else 0.217 + 0.04 * z


# Mesh helpers --------------------------------------------------------------------------

def bm_prism(section, y0, y1):
    """A closed (x, z) cross-section extruded along Y from y0 to y1."""
    bm = bmesh.new()
    back = [bm.verts.new((x, y0, z)) for x, z in section]
    front = [bm.verts.new((x, y1, z)) for x, z in section]
    n = len(section)
    for k in range(n):
        j = (k + 1) % n
        bm.faces.new((back[k], back[j], front[j], front[k]))
    for a, b, c in tessellate_polygon([[Vector((x, z, 0.0)) for x, z in section]]):
        bm.faces.new((back[a], back[b], back[c]))
        bm.faces.new((front[c], front[b], front[a]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(0.5), verts=bm.verts, edges=bm.edges)
    return bm


def bm_flat_slab(pts, t, x=0.0):
    """p3.bm_slab with each flat cap merged back into one n-gon: Boolean cuts through a
    triangle-fan cap split every fan triangle they cross, which tripled the triangles."""
    bm = p3.bm_slab(pts, t, x)
    bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(0.5), verts=bm.verts, edges=bm.edges)
    return bm


def slab(g, name, role, ctrl, t, x=0.0, sub=3, mirror=False, **kw):
    """A spline outline (y, z) extruded `t` across X at x, flat caps kept as n-gons."""
    return g.part(name, role, bm_flat_slab(kit.spline(ctrl, sub=sub), t, x), mirror=mirror, **kw)


def capsule_pts(p0, p1, r0, r1, seg=6):
    """A (y, z) outline round the segment p0-p1: radius r0 at p0, r1 at p1 (a slot or a teardrop)."""
    a, b = Vector(p0), Vector(p1)
    d = (b - a).normalized()
    n = Vector((-d.y, d.x))
    pts = [tuple(b + (n * math.cos(math.pi * k / seg) + d * math.sin(math.pi * k / seg)) * r1)
           for k in range(seg + 1)]
    pts += [tuple(a - (n * math.cos(math.pi * k / seg) + d * math.sin(math.pi * k / seg)) * r0)
            for k in range(seg + 1)]
    return pts


def bm_groove(p0, p1, w, x, depth, outward=0.02, seg=2):
    """A round-ended groove cutter `w` wide from p0 to p1 on the side face at x (sign = side)."""
    side = math.copysign(1.0, x)
    inner, outer = abs(x) - depth, abs(x) + outward
    return p3.bm_slab(capsule_pts(p0, p1, w / 2, w / 2, seg), outer - inner, side * (inner + outer) / 2)


def bm_grip_rings(rings, n=32):
    """A grip from horizontal superellipse rings (z, back_y, front_y, half_width, p), top to bottom."""
    bm = bmesh.new()
    loops = []
    for z, yb, yf, w, p in rings:
        yc, d, e = (yb + yf) / 2, (yf - yb) / 2, 2 / p
        ring = []
        for i in range(n):
            c, s = math.cos(2 * math.pi * i / n), math.sin(2 * math.pi * i / n)
            ring.append(bm.verts.new((w * math.copysign(abs(c) ** e, c), yc + d * math.copysign(abs(s) ** e, s), z)))
        loops.append(ring)
    for a, b in zip(loops, loops[1:]):
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    for ring in (loops[0], loops[-1]):
        face = bm.faces.new(ring)
        bmesh.ops.triangulate(bm, faces=[face], quad_method="BEAUTY", ngon_method="EAR_CLIP")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def pebble(mat):
    """Stipple a rubber material: fine Voronoi bumps, as on a moulded grip, and a weak
    sheen (a full-strength one reads grey under the studio softboxes)."""
    if mat.get("pebbled"):
        return
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.15
    coords = nt.nodes.new("ShaderNodeTexCoord")
    cells = nt.nodes.new("ShaderNodeTexVoronoi")
    cells.inputs["Scale"].default_value = 210.0
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.55
    bump.inputs["Distance"].default_value = 0.0015
    nt.links.new(coords.outputs["Object"], cells.inputs["Vector"])
    nt.links.new(cells.outputs["Distance"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    mat["pebbled"] = True


def marking(g, name, role, text, centre, size, x):
    """Flat lettering on both side faces at |x|, centred on (y, z), each side reading
    toward its own right (the left side is not mirror-writing): a roll mark."""
    y, z = centre
    for side, sign in (("R", 1), ("L", -1)):
        curve = bpy.data.curves.new("Mark", "FONT")
        curve.body = text
        curve.size = size
        curve.resolution_u = 2
        curve.align_x = "CENTER"
        curve.align_y = "CENTER"
        if os.path.exists(MARK_FONT):
            curve.font = bpy.data.fonts.load(MARK_FONT, check_existing=True)
        obj = bpy.data.objects.new("Mark", curve)
        bpy.context.scene.collection.objects.link(obj)
        ev = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
        bm = bmesh.new()
        bm.from_mesh(ev.to_mesh())
        ev.to_mesh_clear()
        bpy.data.objects.remove(obj)
        bpy.data.curves.remove(curve)
        turn = Matrix(((0, 0, sign, 0), (sign, 0, 0, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
        bmesh.ops.transform(bm, matrix=Matrix.Translation((sign * x, y, z)) @ turn, verts=bm.verts)
        g.part(name + side, role, bm, bevel=0, smooth=0)


# The gun ---------------------------------------------------------------------------------

def build_slide(g, role, sights):
    """The slide: rear block with leaning serrations and the rear sight, long lower
    rails forward under the barrel, a fillet where the block's front face meets them."""
    outline = [
        (SLIDE_REAR, SLIDE_BASE, "c"), (slide_rear(0.404), 0.404, "c"), (-0.047, 0.43), (-0.028, SLIDE_TOP, "c"),
        (SLIDE_FRONT, SLIDE_TOP, "c"), (SLIDE_FRONT, 0.392, "c"), (0.371, 0.36), (0.387, 0.345),
        (0.412, RAILS_TOP, "c"), (RAILS_END - 0.016, RAILS_TOP, "c"), (RAILS_END - 0.004, 0.334),
        (RAILS_END, 0.322, "c"), (RAILS_END, 0.292, "c"), (RAILS_END - 0.005, 0.281),
        (RAILS_END - 0.016, SLIDE_BASE, "c")]
    body = slab(g, "Slide", role, outline, 2 * SLIDE_W, bevel=0.0035, segs=1)
    cutters = []
    for sx in (1, -1):
        # The top edges are chamfered at 45 degrees along the rear block.
        cutters.append(kit.bm_box((sx * SLIDE_W, 0.16, SLIDE_TOP), (0.024, 0.48, 0.024), rot=(0, 45, 0)))
        for k in range(13):
            off = 0.03 + 0.03 * k
            p0 = (slide_rear(0.293) + off, 0.293)
            p1 = (slide_rear(0.41) + off, 0.41)
            cutters.append(bm_groove(p0, p1, 0.011, sx * SLIDE_W, 0.0055))
    g.cut(body, *cutters)
    # Low combat rear sight in its dovetail, a square notch in its top.
    rear = slab(g, "RearSight", sights, [
        (-0.012, SLIDE_TOP - 0.004, "c"), (0.054, SLIDE_TOP - 0.004, "c"), (0.054, 0.449), (0.044, 0.461),
        (0.0, 0.464), (-0.012, 0.459)], 0.07, bevel=0.003)
    g.cut(rear, kit.bm_box((0, 0.02, 0.464), (0.017, 0.2, 0.024)))


def build_safety(g, accent, pins):
    """The ambidextrous safety at the slide's rear: a lever plate pivoting on a domed
    screw, a raised serrated paddle at its front leaning with the serrations."""
    x0 = SLIDE_W
    plate = [(0.008, 0.414), (0.05, 0.408), (0.092, 0.4), (0.116, 0.399), (0.13, 0.386), (0.127, 0.362),
             (0.104, 0.351), (0.06, 0.354), (0.02, 0.356), (-0.014, 0.362), (-0.023, 0.385), (-0.014, 0.407)]
    slab(g, "SafetyPlate", accent, plate, 0.0075, x=x0 + 0.003, sub=2, bevel=0.002, mirror=True)
    tip, top = Vector((0.072, 0.342)), Vector((0.116, 0.414))
    proud = 0.014  # how far the paddle stands off the slide
    paddle = slab(g, "SafetyPaddle", accent, capsule_pts(tip, top, 0.0105, 0.0145, seg=6), proud,
                  x=x0 + proud / 2, sub=1, bevel=0.003, mirror=True)
    axis = (top - tip).normalized()
    across = math.degrees(math.atan2(-axis.x, axis.y))
    for part, sx in zip(paddle, (1, -1)):
        grooves = []
        for k in range(5):
            c = tip + axis * (0.03 + 0.011 * k)
            grooves.append(kit.bm_box((sx * (x0 + proud + 0.0025), c.x, c.y), (0.01, 0.05, 0.0035),
                                      rot=(across, 0, 0)))
        g.cut(part, *grooves)
    g.screw("SafetyPivot", (x0 + 0.0065, 0.008, 0.384), r=0.013, role=pins, mirror=True)


def build_barrel(g, role, sights, pins):
    """The fixed polygonal barrel: a rail top, two facets either side down to the slide
    rails, a round shank exposed where its top is scooped out ahead of the slide, a
    slotted rail, a chamfered nose, a crowned bore; the muzzle block below it reaches
    down to the frame, pinned through its lower lug."""
    half = [(0.031, RAIL_TOP), (0.031, 0.409), (0.037, 0.405), (0.057, 0.378), (0.0705, 0.35), (0.0705, 0.33)]
    section = [(-x, z) for x, z in reversed(half)] + half
    block = g.part("Barrel", role, bm_prism(section, SLIDE_FRONT - 0.005, MUZZLE), bevel=0.003, segs=2)
    cutters = [
        # The scoop: the rail and facets start in a concave sweep ahead of the slide.
        kit.bm_cyl((-0.2, 0.4, 0.55), (0.2, 0.4, 0.55), 0.207, seg=48),
        kit.bm_box((0, 0.33, 0.47), (0.3, 0.14, 0.254)),
        # Nose chamfer, steeper than 45 like the real barrel's.
        p3.bm_slab([(1.198, 0.45), (1.26, 0.45), (1.26, 0.37), (MUZZLE + 0.002, 0.381)], 0.3),
        kit.bm_cyl((0, MUZZLE - 0.3, BORE_Z), (0, MUZZLE + 0.05, BORE_Z), BORE_R, seg=28),
        kit.bm_cyl((0, MUZZLE - 0.008, BORE_Z), (0, MUZZLE + 0.002, BORE_Z), BORE_R, BORE_R + 0.011, seg=28),
    ]
    for k in range(9):
        cutters.append(kit.bm_box((0, 0.63 + 0.054 * k, RAIL_TOP + 0.004), (0.1, 0.013, 0.024)))
    g.cut(block, *cutters)
    g.cyl("BarrelBore", "Bore", (0, MUZZLE - 0.29, BORE_Z), (0, MUZZLE - 0.26, BORE_Z), BORE_R, seg=20, bevel=0)
    g.lathe("BarrelShank", role, [(0.0, 0.0), (0.058, 0.0), (0.058, 0.3), (0.0, 0.3)], (0, 0.3, BORE_Z), seg=36,
            bevel=0)
    # The muzzle block: the barrel's front, full width, down past the slide rails to the frame.
    lug = slab(g, "MuzzleBlock", role, [
        (RAILS_END - 0.002, RAILS_TOP, "c"), (MUZZLE, RAILS_TOP, "c"), (MUZZLE - 0.002, 0.31), (MUZZLE - 0.01, 0.27),
        (MUZZLE - 0.022, 0.23), (MUZZLE - 0.034, 0.203), (MUZZLE - 0.049, 0.188), (MUZZLE - 0.069, DUST_BASE, "c"),
        (DUST_END, DUST_BASE, "c"), (DUST_END, SLIDE_BASE, "c"), (RAILS_END - 0.002, SLIDE_BASE, "c")],
        2 * SLIDE_W, bevel=0.003, segs=2)
    pin = (1.158, 0.256)
    g.cut(lug, *[kit.bm_cyl((sx * 0.06, *pin), (sx * 0.09, *pin), 0.0115, seg=18) for sx in (1, -1)])
    g.cyl("CrossPin", pins, (-SLIDE_W + 0.002, *pin), (SLIDE_W - 0.002, *pin), 0.0105, seg=18, bevel=0.001)
    slab(g, "FrontSight", sights, [
        (1.112, RAIL_TOP - 0.004, "c"), (1.168, RAIL_TOP - 0.004, "c"), (1.166, 0.432), (1.156, 0.441),
        (1.134, 0.442), (1.118, 0.433)], 0.022, bevel=0.003)


def build_frame(g, role):
    """The frame: dust cover under the barrel, trigger housing, grip frame with a metal
    front strap, the beavertail tang, and the squared trigger guard with its hook."""
    slab(g, "Frame", role, [
        (SLIDE_REAR, SLIDE_BASE, "c"), (DUST_END, SLIDE_BASE, "c"), (DUST_END, DUST_BASE, "c"),
        (0.61, DUST_BASE, "c"), (0.578, 0.178), (0.55, 0.166), (0.528, 0.155, "c"), (0.302, 0.155, "c"),
        (0.29, 0.147), (0.285, 0.125), (0.285, 0.09), (0.29, 0.066), (0.302, 0.054, "c"), (0.28, 0.034),
        (0.262, 0.016), (front_strap(0.0), 0.0, "c"), (front_strap(-0.3), -0.3, "c"), (0.155, -0.306, "c"),
        (-0.225, -0.306, "c"), (rubber_back(-0.3) + BACK_RUBBER_T, -0.3, "c"),
        (rubber_back(0.085) + BACK_RUBBER_T, 0.085), (-0.077, 0.101),
        (-0.087, 0.117), (-0.101, 0.129), (-0.118, 0.137), (-0.131, 0.17), (-0.134, 0.23), (-0.131, 0.262),
        (-0.127, 0.272)], 2 * FRAME_W, bevel=0.004, segs=2)
    guard = slab(g, "Guard", role, sub=2, ctrl=[
        (0.25, 0.2, "c"), (0.612, 0.2, "c"), (0.606, 0.183), (0.578, 0.176), (0.548, 0.16), (0.53, 0.132),
        (0.522, 0.1), (0.52, 0.06), (0.524, 0.04), (0.531, 0.027), (0.529, 0.017), (0.515, 0.011),
        (0.48, 0.014, "c"), (0.3, 0.014, "c"), (0.275, 0.006), (0.25, -0.02, "c")], t=0.064, bevel=0.005, segs=2)
    g.cut(guard, p3.hole([(0.3, 0.2, "c"), (0.494, 0.2, "c"), (0.494, 0.068), (0.488, 0.057), (0.474, 0.052),
                          (0.32, 0.052), (0.302, 0.06), (0.292, 0.08, "c"), (0.292, 0.2, "c")], t=0.2, sub=3))
    # The beavertail: a short flat-topped tang ending just past the hammer's spur, flat
    # sides, its squared end chamfered top and bottom; slotted where the hammer drops in.
    tang = slab(g, "Beavertail", role, [
        (-0.085, 0.262, "c"), (TANG_END + 0.072, 0.268, "c"), (TANG_END + 0.008, 0.25, "c"), (TANG_END, 0.242, "c"),
        (TANG_END, 0.174, "c"), (TANG_END + 0.008, 0.164, "c"), (-0.16, 0.152), (-0.13, 0.144), (-0.11, 0.134),
        (-0.085, 0.128, "c")], 0.114, bevel=0.006, segs=1)
    g.cut(tang, kit.bm_box((0, -0.133, 0.2675), (0.054, 0.078, 0.065)))
    # The flared foot of the magazine well under the rubber.
    slab(g, "GripFoot", role, [
        (rubber_back(-0.283) - 0.003, -0.283, "c"), (front_strap(-0.283) + 0.002, -0.283, "c"),
        (front_strap(-0.3) - 0.001, -0.3), (0.163, -0.316), (0.148, -0.322, "c"), (-0.222, -0.322, "c"),
        (-0.233, -0.314), (-0.237, -0.297)], 0.17, bevel=0.005, segs=2)


def build_grip(g, rubber, base):
    """The wrap-around rubber grip (sides and back strap; the front strap stays metal)
    and the thin magazine baseplate under it."""
    top, bottom, r = 0.215, -0.285, 0.022
    zs = ([top, top - 0.002, top - 0.006, top - 0.012, top - 0.022]
          + [0.17, 0.13, 0.09, 0.05, 0.0, -0.06, -0.12, -0.18]
          + [bottom + 0.042, bottom + 0.022, bottom + 0.012, bottom + 0.006, bottom + 0.002, bottom])
    rings = []
    for z in zs:
        # The moulding's top and bottom edges round over with radius r.
        reach = max(z - (top - r), (bottom + r) - z, 0.0)
        inset = r - math.sqrt(max(r * r - reach * reach, 0.0))
        rings.append((z, rubber_back(z) + inset * 0.7, rubber_front(z) - inset,
                      _interp(RUBBER_WIDTH, z) - inset * 0.45, 3.6))
    g.part("Grip", rubber, bm_grip_rings(rings, n=28), bevel=0, smooth=50)
    pebble(kit.material(rubber))
    # A thin baseplate under the grip's footprint, its front lip just past the front strap.
    slab(g, "MagBase", base, sub=2, ctrl=[
        (-0.226, -0.318, "c"), (0.165, -0.318, "c"), (0.18, -0.322), (0.187, -0.331), (0.186, -0.343),
        (0.177, -0.351), (0.16, -0.354, "c"), (-0.218, -0.354, "c"), (-0.228, -0.349), (-0.232, -0.337),
        (-0.23, -0.322)], t=0.16, bevel=0.004, segs=2)


def build_controls(g, accent, pins):
    """Hammer, trigger, slide stop, magazine release and the frame's pins."""
    hammer = slab(g, "Hammer", accent, [
        (-0.15, 0.2, "c"), (-0.098, 0.2, "c"), (-0.128, SLIDE_BASE), (slide_rear(0.3) - 0.004, 0.3),
        (slide_rear(0.33) - 0.004, 0.33), (slide_rear(0.356) - 0.004, 0.356), (-0.092, 0.368), (-0.11, 0.375),
        (-0.135, 0.377), (-0.152, 0.373), (-0.162, 0.362), (-0.166, 0.343), (-0.165, 0.318), (-0.16, 0.293),
        (-0.155, 0.27), (-0.153, 0.25)], 0.046, sub=2, bevel=0.004, segs=2)
    g.cut(hammer, *[kit.bm_box((0, y, 0.381), (0.06, 0.0048, 0.014)) for y in (-0.146, -0.134, -0.122, -0.11)])
    slab(g, "Trigger", accent, [
        (0.343, 0.175, "c"), (0.338, 0.15), (0.333, 0.12), (0.335, 0.09), (0.345, 0.068), (0.358, 0.057),
        (0.351, 0.05), (0.33, 0.058), (0.31, 0.083), (0.302, 0.12), (0.305, 0.15), (0.31, 0.175, "c")],
        0.028, bevel=0.004, segs=2)
    g.cyl("TriggerPin", pins, (-FRAME_W - 0.002, 0.309, 0.222), (FRAME_W + 0.002, 0.309, 0.222), 0.0075, seg=14,
          bevel=0.001)
    # The slide stop above the trigger: a ridged thumb pad, its arm down to the pivot.
    stop = slab(g, "SlideStop", accent, [
        (0.415, 0.263), (0.47, 0.267), (0.515, 0.266), (0.534, 0.256), (0.535, 0.232), (0.523, 0.206),
        (0.505, 0.191), (0.488, 0.197), (0.481, 0.216), (0.468, 0.233), (0.425, 0.236), (0.412, 0.248)],
        0.009, x=FRAME_W + 0.004, sub=2, bevel=0.002, mirror=True)
    for part, sx in zip(stop, (1, -1)):
        g.cut(part, *[kit.bm_box((sx * (FRAME_W + 0.009), 0.445, z), (0.006, 0.05, 0.0028))
                      for z in (0.244, 0.251, 0.258)])
    g.screw("SlideStopPivot", (FRAME_W + 0.0085, 0.505, 0.207), r=0.0115, role=pins, mirror=True)
    # Magazine release behind the guard: the button on the left, its retaining screw on the right.
    g.screw("MagReleaseScrew", (FRAME_W, 0.258, 0.092), r=0.016, role=accent)
    g.lathe("MagRelease", accent, [(0.0, 0.0), (0.019, 0.0), (0.019, 0.006), (0.016, 0.009), (0.0, 0.009)],
            (-FRAME_W + 0.002, 0.258, 0.092), (-1, 0, 0), seg=24, bevel=0)


def hand_cannon(g, slide, barrel, frame, accent, rubber, sights, pins, base, mark=None):
    """The whole gun, every finish an argument so one model serves every variant."""
    build_slide(g, slide, sights)
    build_safety(g, accent, pins)
    build_barrel(g, barrel, sights, pins)
    build_frame(g, frame)
    build_grip(g, rubber, base)
    build_controls(g, accent, pins)
    if mark:
        marking(g, "RollMark", mark, "BADLANDS  .50 A.E.", (0.74, 0.31), 0.026, SLIDE_W + 0.0004)


def badlands_fifty(g):
    """Epic: matte black slide and barrel, brushed-steel hammer, levers and trigger,
    black rubber grip."""
    hand_cannon(g, slide="MatteBlack", barrel="MatteBlack", frame="MatteBlackFrame", accent="BrushedSteel",
                rubber="Rubber", sights="MatteBlack", pins="BrushedSteel", base="MatteBlack", mark="Etch")


def golden_badlands(g):
    """Legendary: the same gun in polished gold, satin-black hammer, levers, trigger,
    sights and magazine base, black rubber grip."""
    hand_cannon(g, slide="DeagleGold", barrel="DeagleGold", frame="DeagleGold", accent="GunBlack",
                rubber="Rubber", sights="GunBlack", pins="DeagleGold", base="GunBlack", mark="GunBlack")


GUNS = [
    dict(key="BadlandsFifty", name="Badlands .50", cls="Pistol", rarity="Epic",
         look="Desert Eagle-style .50 hand cannon: matte black, brushed-steel controls, black rubber grip",
         build=badlands_fifty),
    dict(key="GoldenBadlands", name="Golden Badlands", cls="Pistol", rarity="Legendary",
         look="The Badlands .50 in polished gold with satin-black controls: the grind reward",
         build=golden_badlands),
]
