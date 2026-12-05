"""gunkit3: detailed, polished gun models for the Wild West RPG.

Grip space, 1 Blender unit = 1 stud: origin where the hand holds the gun, +Y the
muzzle, +Z up, +X the gun's right side. A glTF export with +Y up gives Roblox's
grip space (-Z the muzzle).

How a part gets its polish:
  * every part is a clean solid (an outline extruded, a loft through cross-sections,
    or a lathe), then Boolean cuts (windows, flutes, chambers, bores, slots),
    then a Bevel modifier (rounded edges that catch the light) and Weighted
    Normals, so flat faces stay flat and edges read as machined;
  * grips and stocks are lofted through changing cross-sections, so the wrist
    narrows and the butt swells like the real thing;
  * materials are physically based (case-hardened mottle, bluing, nickel, brass,
    gold, wood grain, ivory, pearl) and the renders use Cycles with a studio HDRI.
Roles named Glow* are emissive (Neon in game).
"""
import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.geometry import tessellate_polygon

# Materials ------------------------------------------------------------------------

def srgb(h):
    def lin(c):
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return tuple(lin(int(h[i:i + 2], 16) / 255) for i in (0, 2, 4)) + (1.0,)


# Each finish: base colour(s), metallic, roughness, and an optional pattern.
FINISHES = {
    "Blued": dict(color="2A3344", metal=1.0, rough=0.3),
    "BluedWorn": dict(color="3A4150", metal=1.0, rough=0.38),
    # Colour case hardening: steel grey with faint blue, violet and straw patches.
    "CaseHard": dict(color="3A4050", metal=1.0, rough=0.28, mottle=("2C3650", "433A5C", "6A5838", "3A4250"),
                     mottle_scale=12.0),
    # For big flat case-hardened sides (receivers, actions): finer and muted, or the
    # straw and violet patches read as tie-dye camo.
    "CaseHardFine": dict(color="3A4050", metal=1.0, rough=0.28, mottle=("343A48", "3C3850", "4A4436", "383E4A"),
                         mottle_scale=30.0),
    "Steel": dict(color="8C9099", metal=1.0, rough=0.3),
    "Gunmetal": dict(color="3B3E45", metal=1.0, rough=0.38),
    "BlackIron": dict(color="1B1C20", metal=0.9, rough=0.42),
    "Nickel": dict(color="C8CCD3", metal=1.0, rough=0.16),
    "Silver": dict(color="D9DCE2", metal=1.0, rough=0.12),
    "Brass": dict(color="C59A45", metal=1.0, rough=0.24),
    "Gold": dict(color="E6B547", metal=1.0, rough=0.16),
    "Copper": dict(color="B8693A", metal=1.0, rough=0.28),
    "Walnut": dict(color="3A2416", metal=0.0, rough=0.5, grain=("2E1C0E", "462B17"), coat=0.1),
    "WalnutGrip": dict(color="3A2416", metal=0.0, rough=0.5, grain=("2E1C0E", "462B17"), coat=0.1, grain_axis="Y"),
    "Rosewood": dict(color="5A2218", metal=0.0, rough=0.38, grain=("3E160F", "7A3322"), coat=0.4),
    "RosewoodGrip": dict(color="5A2218", metal=0.0, rough=0.38, grain=("3E160F", "7A3322"), coat=0.4, grain_axis="Y"),
    "Ebony": dict(color="1C1614", metal=0.0, rough=0.3, grain=("140F0D", "2C211C"), coat=0.5),
    "Sandalwood": dict(color="A8784A", metal=0.0, rough=0.4, grain=("8E6038", "C4945E"), coat=0.3, grain_axis="Y"),
    "Maple": dict(color="B07A44", metal=0.0, rough=0.38, grain=("8C5A2C", "C99158"), coat=0.4),
    "WalnutChecker": dict(color="3A2416", metal=0.0, rough=0.55, grain=("2E1C0E", "462B17"), grain_axis="Y",
                          checker=True),
    "EbonyChecker": dict(color="1C1614", metal=0.0, rough=0.45, grain=("140F0D", "2C211C"), grain_axis="Y",
                         checker=True),
    # Engraved finishes: scrollwork cut into the metal, the cuts darker.
    "SilverEngraved": dict(color="B4B9C2", metal=1.0, rough=0.22, engrave=True),
    "NickelEngraved": dict(color="C2C7CF", metal=1.0, rough=0.18, engrave=True),
    "GoldEngraved": dict(color="E2B045", metal=1.0, rough=0.18, engrave=True),
    "BluedEngraved": dict(color="2A3344", metal=1.0, rough=0.28, engrave=True),
    "Ivory": dict(color="EDE3CC", metal=0.0, rough=0.32, mottle=("E6DAC0", "F3EBD8", "DCCDAF", "EFE5CF"), coat=0.3),
    "Pearl": dict(color="F1EEEA", metal=0.0, rough=0.2, film=420, coat=0.6),
    "Stag": dict(color="B9A584", metal=0.0, rough=0.55, mottle=("8E7A5C", "C9B794", "6E5C44", "D8C8A6")),
    "Bone": dict(color="E2D6BC", metal=0.0, rough=0.55),
    "Leather": dict(color="4E2F1C", metal=0.0, rough=0.62),
    "Dark": dict(color="121316", metal=0.6, rough=0.45),
    "Bore": dict(color="050506", metal=0.0, rough=0.9),
    "Glass": dict(color="8FB7C9", metal=0.0, rough=0.05, coat=1.0),
    "Red": dict(color="8E1B1B", metal=0.0, rough=0.35, coat=0.6),
    "Enamel": dict(color="EDE8DC", metal=0.0, rough=0.25, coat=0.8),
}
GLOWS = {"GlowStar": "7FE3FF", "GlowEmber": "FF7A2A", "GlowGold": "FFD27A"}

_materials = {}


def _node(nt, kind, loc):
    n = nt.nodes.new(kind)
    n.location = loc
    return n


def _ramp(nt, colors, loc):
    ramp = _node(nt, "ShaderNodeValToRGB", loc)
    els = ramp.color_ramp.elements
    while len(els) < len(colors):
        els.new(0.5)
    for i, (el, c) in enumerate(zip(els, colors)):
        el.position = i / (len(colors) - 1)
        el.color = srgb(c)
    return ramp


def material(role):
    if role in _materials:
        return _materials[role]
    mat = bpy.data.materials.new(role)
    try:
        mat.use_nodes = True
    except AttributeError:
        pass
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    if role in GLOWS:
        col = srgb(GLOWS[role])
        bsdf.inputs["Base Color"].default_value = col
        bsdf.inputs["Emission Color"].default_value = col
        bsdf.inputs["Emission Strength"].default_value = 6.0
        mat.diffuse_color = col
        _materials[role] = mat
        return mat
    if role not in FINISHES:
        raise KeyError(f"No finish called '{role}'")
    f = FINISHES[role]
    bsdf.inputs["Base Color"].default_value = srgb(f["color"])
    bsdf.inputs["Metallic"].default_value = f["metal"]
    bsdf.inputs["Roughness"].default_value = f["rough"]
    if f.get("coat") and "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = f["coat"]
        bsdf.inputs["Coat Roughness"].default_value = 0.12
    if f.get("film") and "Thin Film Thickness" in bsdf.inputs:
        bsdf.inputs["Thin Film Thickness"].default_value = f["film"]
    if f.get("transmit"):
        # Cut gems: clear coloured glass that catches the light.
        bsdf.inputs["Transmission Weight"].default_value = f["transmit"]
        bsdf.inputs["IOR"].default_value = 1.75
    if f.get("emit"):
        bsdf.inputs["Emission Color"].default_value = srgb(f["color"])
        bsdf.inputs["Emission Strength"].default_value = f["emit"]
    coords = _node(nt, "ShaderNodeTexCoord", (-900, 0))
    if f.get("mottle"):
        noise = _node(nt, "ShaderNodeTexNoise", (-650, 200))
        noise.inputs["Scale"].default_value = f.get("mottle_scale", 18.0)
        noise.inputs["Detail"].default_value = 6.0
        nt.links.new(coords.outputs["Object"], noise.inputs["Vector"])
        ramp = _ramp(nt, f["mottle"], (-400, 200))
        nt.links.new(noise.outputs["Fac"], ramp.inputs["Fac"])
        nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    if f.get("grain"):
        mapping = _node(nt, "ShaderNodeMapping", (-700, -150))
        along = f.get("grain_axis", "X")
        # Stretch the noise along the grain so the figure runs the length of the part.
        mapping.inputs["Scale"].default_value = (1, 0.15, 1) if along == "X" else (1, 1, 0.15)
        nt.links.new(coords.outputs["Object"], mapping.inputs["Vector"])
        wave = _node(nt, "ShaderNodeTexWave", (-450, -150))
        wave.wave_type = "BANDS"
        wave.bands_direction = "Z" if along == "X" else "Y"
        # Large smooth parts (a big grip) need a finer grain, or the bands read as stripes.
        wave.inputs["Scale"].default_value = f.get("grain_scale", 7.0)
        wave.inputs["Distortion"].default_value = 4.0
        wave.inputs["Detail"].default_value = 4.0
        nt.links.new(mapping.outputs["Vector"], wave.inputs["Vector"])
        ramp = _ramp(nt, f["grain"], (-200, -150))
        nt.links.new(wave.outputs["Fac"], ramp.inputs["Fac"])
        nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    height = None
    if f.get("checker"):
        # Two crossing sets of grooves, 45 degrees to the grip: diamond checkering.
        turn = _node(nt, "ShaderNodeMapping", (-700, -420))
        turn.inputs["Rotation"].default_value = (math.radians(45), 0, 0)
        nt.links.new(coords.outputs["Object"], turn.inputs["Vector"])
        waves = []
        for i, axis in enumerate(("Y", "Z")):
            w = _node(nt, "ShaderNodeTexWave", (-450, -380 - 140 * i))
            w.wave_type = "BANDS"
            w.bands_direction = axis
            w.inputs["Scale"].default_value = 70.0
            nt.links.new(turn.outputs["Vector"], w.inputs["Vector"])
            waves.append(w)
        mul = _node(nt, "ShaderNodeMath", (-200, -420))
        mul.operation = "MULTIPLY"
        nt.links.new(waves[0].outputs["Fac"], mul.inputs[0])
        nt.links.new(waves[1].outputs["Fac"], mul.inputs[1])
        height = mul
    if f.get("engrave"):
        # Swirling ring waves read as scrollwork; the grooves are darkened.
        w = _node(nt, "ShaderNodeTexWave", (-450, -650))
        w.wave_type = "RINGS"
        w.inputs["Scale"].default_value = 34.0
        w.inputs["Distortion"].default_value = 5.0
        w.inputs["Detail"].default_value = 2.0
        w.inputs["Detail Scale"].default_value = 1.0
        nt.links.new(coords.outputs["Object"], w.inputs["Vector"])
        cut = _node(nt, "ShaderNodeMapRange", (-250, -650))
        cut.inputs["From Min"].default_value = 0.86
        cut.inputs["From Max"].default_value = 0.93
        nt.links.new(w.outputs["Fac"], cut.inputs["Value"])
        dark = _node(nt, "ShaderNodeMix", (-50, 120))
        dark.data_type = "RGBA"
        dark.inputs["A"].default_value = srgb(f["color"])
        dark.inputs["B"].default_value = tuple(c * 0.45 for c in srgb(f["color"])[:3]) + (1.0,)
        nt.links.new(cut.outputs["Result"], dark.inputs["Factor"])
        nt.links.new(dark.outputs["Result"], bsdf.inputs["Base Color"])
        height = cut
    if height is not None:
        bump = _node(nt, "ShaderNodeBump", (100, -400))
        bump.inputs["Strength"].default_value = 0.45
        bump.inputs["Distance"].default_value = 0.002
        nt.links.new(height.outputs[0], bump.inputs["Height"])
        nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    mat.diffuse_color = srgb(f["color"])
    _materials[role] = mat
    return mat


# Geometry helpers --------------------------------------------------------------------

def spline(ctrl, closed=True, sub=5):
    """Smooth a control outline. Points are (y, z) or (y, z, 'c') for a sharp corner;
    runs between two corners stay straight."""
    pts = [Vector((c[0], c[1])) for c in ctrl]
    sharp = [len(c) > 2 and c[2] == "c" for c in ctrl]
    n = len(pts)
    out = []
    last = n if closed else n - 1
    for i in range(last):
        j = (i + 1) % n
        p1, p2 = pts[i], pts[j]
        if sharp[i] and sharp[j]:
            out.append(p1)
            continue
        p0 = pts[i - 1] if (closed or i > 0) else p1
        p3 = pts[(i + 2) % n] if (closed or i + 2 < n) else p2
        if sharp[i]:
            p0 = p1 - (p2 - p1)
        if sharp[j]:
            p3 = p2 + (p2 - p1)
        for s in range(sub):
            u = s / sub
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u * u
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * u ** 3))
    if not closed:
        out.append(pts[-1])
    return [(p.x, p.y) for p in out]


def smoothstep(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)


def band_pts(centre, w):
    """A closed outline `w` wide round an open centre line of (y, z): levers, loops,
    straps. Smooth the centre line with spline(..., closed=False) first."""
    pts = [Vector(p) for p in centre]
    n = len(pts)
    left, right = [], []
    for k in range(n):
        tan = (pts[min(k + 1, n - 1)] - pts[max(k - 1, 0)]).normalized()
        nrm = Vector((-tan.y, tan.x))
        left.append(pts[k] + nrm * (w / 2))
        right.append(pts[k] - nrm * (w / 2))
    return [(p.x, p.y) for p in left + list(reversed(right))]


def bm_band(centre, w, t, x=0.0):
    """A strip `w` wide along an open centre line of (y, z), `t` thick across X, built
    from quads so tight curls never fill in."""
    pts = [Vector((0, p[0], p[1])) for p in centre]
    n = len(pts)
    bm = bmesh.new()
    rows = []
    for k in range(n):
        tan = (pts[min(k + 1, n - 1)] - pts[max(k - 1, 0)]).normalized()
        nrm = Vector((0, -tan.z, tan.y))
        o, i = pts[k] + nrm * (w / 2), pts[k] - nrm * (w / 2)
        rows.append((bm.verts.new((x + t / 2, o.y, o.z)), bm.verts.new((x + t / 2, i.y, i.z)),
                     bm.verts.new((x - t / 2, o.y, o.z)), bm.verts.new((x - t / 2, i.y, i.z))))
    for k in range(n - 1):
        a, c = rows[k], rows[k + 1]
        bm.faces.new((a[0], c[0], c[1], a[1]))
        bm.faces.new((a[3], c[3], c[2], a[2]))
        bm.faces.new((a[2], c[2], c[0], a[0]))
        bm.faces.new((a[1], c[1], c[3], a[3]))
    for a in (rows[0], rows[-1]):
        bm.faces.new((a[0], a[1], a[3], a[2]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def axis_turn(direction):
    d = Vector(direction).normalized()
    if d.z < -0.9999:
        return Matrix.Rotation(math.pi, 4, "X")
    return Vector((0, 0, 1)).rotation_difference(d).to_matrix().to_4x4()


def bm_extrude(pts, t, x=0.0):
    """A closed outline (y, z) extruded across X. The caps are filled by
    tessellate_polygon: bmesh's ear clipping filled some concave outlines (a frizzen,
    a hammer's notch) out to their hull, which also broke Boolean cuts."""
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


def bm_lathe(loop, origin=(0, 0, 0), axis=(0, 1, 0), seg=24, roll=0.0):
    """Revolve an outline of (radius, distance) round `axis`. An open list from the
    axis to the axis makes a solid; a closed loop (first != last) makes a ring with a hole."""
    bm = bmesh.new()
    rings = []
    for r, d in loop:
        if r < 1e-5:
            rings.append([bm.verts.new((0, 0, d))])
        else:
            rings.append([bm.verts.new((r * math.cos(roll + 2 * math.pi * i / seg),
                                        r * math.sin(roll + 2 * math.pi * i / seg), d)) for i in range(seg)])
    closed = loop[0][0] > 1e-5 and loop[-1][0] > 1e-5
    pairs = list(zip(rings, rings[1:])) + ([(rings[-1], rings[0])] if closed else [])
    for a, b in pairs:
        if len(a) == 1 and len(b) == 1:
            continue
        if len(a) == 1:
            for i in range(seg):
                bm.faces.new((a[0], b[(i + 1) % seg], b[i]))
        elif len(b) == 1:
            for i in range(seg):
                bm.faces.new((a[i], a[(i + 1) % seg], b[0]))
        else:
            for i in range(seg):
                bm.faces.new((a[i], a[(i + 1) % seg], b[(i + 1) % seg], b[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bmesh.ops.transform(bm, matrix=Matrix.Translation(origin) @ axis_turn(axis), verts=bm.verts)
    return bm


def _cr(points, t):
    n = len(points) - 1
    x = min(max(t, 0.0), 1.0) * n
    i = min(int(x), n - 1)
    u = x - i
    p0, p1 = points[max(i - 1, 0)], points[i]
    p2, p3 = points[i + 1], points[min(i + 2, n)]
    return 0.5 * ((2 * p1) + (-p0 + p2) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u * u
                  + (-p0 + 3 * p1 - 3 * p2 + p3) * u ** 3)


def bm_loft(stations, n=24, per=4, side=Vector((1, 0, 0))):
    """A closed tube through stations (centre (x, y, z), half width along `side`,
    height on the 'up' side, depth on the other side, squareness p (2 = ellipse)).
    'Up' is tangent x side, which is +Z for a part running toward -Y (a stock) and
    the back edge for a grip running down and back."""
    centres = [Vector(s[0]) for s in stations]
    dims = [Vector((s[1], s[2], s[3])) for s in stations]
    pows = [Vector((s[4] if len(s) > 4 else 2.0, 0, 0)) for s in stations]
    count = (len(stations) - 1) * per
    bm = bmesh.new()
    rings = []
    for k in range(count + 1):
        t = k / count
        c = _cr(centres, t)
        a = _cr(centres, max(t - 1e-3, 0))
        b = _cr(centres, min(t + 1e-3, 1))
        tan = (b - a).normalized()
        sd = (side - tan * side.dot(tan)).normalized()
        up = tan.cross(sd).normalized()
        w, top, bot = _cr(dims, t)
        p = _cr(pows, t).x
        e = 2 / max(p, 1.2)
        ring = []
        for i in range(n):
            th = 2 * math.pi * i / n
            cs, sn = math.cos(th), math.sin(th)
            x = w * math.copysign(abs(cs) ** e, cs)
            h = (top if sn > 0 else bot) * math.copysign(abs(sn) ** e, sn)
            ring.append(bm.verts.new(c + sd * x + up * h))
        rings.append(ring)
    for ra, rb in zip(rings, rings[1:]):
        for i in range(n):
            bm.faces.new((ra[i], ra[(i + 1) % n], rb[(i + 1) % n], rb[i]))
    for ring in (rings[0], rings[-1]):
        face = bm.faces.new(ring)
        bmesh.ops.triangulate(bm, faces=[face], quad_method="BEAUTY", ngon_method="EAR_CLIP")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def bm_sweep(pts, radius, seg=10):
    """A round tube along a 3D polyline (frames carried so it never twists)."""
    path = [Vector(p) for p in pts]
    radii = radius if isinstance(radius, (list, tuple)) else [radius] * len(path)
    n = len(path)
    tangents = [(path[min(k + 1, n - 1)] - path[max(k - 1, 0)]).normalized() for k in range(n)]
    helper = Vector((0, 0, 1)) if abs(tangents[0].z) < 0.9 else Vector((1, 0, 0))
    normal = (helper - tangents[0] * helper.dot(tangents[0])).normalized()
    bm = bmesh.new()
    rings = []
    for p, t, r in zip(path, tangents, radii):
        normal = (normal - t * normal.dot(t)).normalized()
        binormal = t.cross(normal)
        r = max(r, 0.0015)
        rings.append([bm.verts.new(p + (normal * math.cos(2 * math.pi * i / seg)
                                        + binormal * math.sin(2 * math.pi * i / seg)) * r) for i in range(seg)])
    for a, b in zip(rings, rings[1:]):
        for i in range(seg):
            bm.faces.new((a[i], a[(i + 1) % seg], b[(i + 1) % seg], b[i]))
    for ring in (rings[0], rings[-1]):
        face = bm.faces.new(ring)
        bmesh.ops.triangulate(bm, faces=[face])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def bm_box(c, s, rot=(0, 0, 0)):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=s, verts=bm.verts)
    turn = (Matrix.Rotation(math.radians(rot[2]), 4, "Z") @ Matrix.Rotation(math.radians(rot[1]), 4, "Y")
            @ Matrix.Rotation(math.radians(rot[0]), 4, "X"))
    bmesh.ops.transform(bm, matrix=Matrix.Translation(c) @ turn, verts=bm.verts)
    return bm


def bm_cyl(a, b, r0, r1=None, seg=20, roll=0.0):
    pa, pb = Vector(a), Vector(b)
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=seg, radius1=r0,
                          radius2=r0 if r1 is None else r1, depth=(pb - pa).length)
    turn = axis_turn(pb - pa) @ Matrix.Rotation(roll, 4, "Z")
    bmesh.ops.transform(bm, matrix=Matrix.Translation((pa + pb) / 2) @ turn, verts=bm.verts)
    return bm


def bm_sphere(c, r, scale=(1, 1, 1), seg=(16, 10)):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=seg[0], v_segments=seg[1], radius=r)
    bmesh.ops.scale(bm, vec=scale, verts=bm.verts)
    bmesh.ops.translate(bm, vec=c, verts=bm.verts)
    return bm


def bm_mirror(bm):
    """The reflection across X (a new bmesh)."""
    twin = bm.copy()
    bmesh.ops.scale(twin, vec=(-1, 1, 1), verts=twin.verts)
    bmesh.ops.reverse_faces(twin, faces=twin.faces)
    return twin


def bm_merge(*bms):
    """Join several bmeshes into the first."""
    target = bms[0]
    for other in bms[1:]:
        mesh = bpy.data.meshes.new("_tmp")
        other.to_mesh(mesh)
        target.from_mesh(mesh)
        bpy.data.meshes.remove(mesh)
        other.free()
    return target


def spiral(c, r0, r1, turns, x, start=0.0, steps=28, flip=1):
    """Points of a flat scroll (a spiral in the YZ plane at side offset x)."""
    out = []
    for k in range(steps + 1):
        t = k / steps
        a = start + flip * 2 * math.pi * turns * t
        r = r0 + (r1 - r0) * t
        out.append((x, c[0] + r * math.cos(a), c[1] + r * math.sin(a)))
    return out


# The gun ----------------------------------------------------------------------------

class Gun:
    """One gun: parts parented to a root empty at `origin` (with `turn`)."""

    def __init__(self, key, origin=(0, 0, 0), turn=None):
        self.key = key
        self.root = bpy.data.objects.new(f"{key}_root", None)
        self.root.matrix_world = Matrix.Translation(origin) @ (turn or Matrix.Identity(4))
        bpy.context.scene.collection.objects.link(self.root)
        self.parts = {}
        self.tip = None

    def part(self, name, role, bm, bevel=0.008, segs=2, smooth=30, mirror=False):
        """Store a solid. Bevel and normals go on at finish(), after any cuts."""
        bms = [(name + ("R" if mirror else ""), bm)]
        if mirror:
            bms.append((name + "L", bm_mirror(bm)))
        made = []
        for nm, b in bms:
            mesh = bpy.data.meshes.new(f"{self.key}_{nm}")
            b.to_mesh(mesh)
            b.free()
            mesh.materials.append(material(role))
            for poly in mesh.polygons:
                poly.use_smooth = True
            if smooth:
                mesh.set_sharp_from_angle(angle=math.radians(smooth))
            obj = bpy.data.objects.new(f"{self.key}_{nm}", mesh)
            obj["role"] = role
            obj["bevel"] = bevel
            obj["segs"] = segs
            obj.parent = self.root
            bpy.context.scene.collection.objects.link(obj)
            self.parts[nm] = obj
            made.append(obj)
        return made[0] if len(made) == 1 else made

    def cut(self, target, *cutters):
        """Boolean-subtract the cutter bmeshes from `target` (a part or its name)."""
        obj = self.parts[target] if isinstance(target, str) else target
        coll = bpy.data.collections.new(f"{obj.name}_cuts")
        bpy.context.scene.collection.children.link(coll)
        coll.hide_render = True
        coll.hide_viewport = True
        for i, bm in enumerate(cutters):
            mesh = bpy.data.meshes.new(f"{obj.name}_cut{i}")
            bm.to_mesh(mesh)
            bm.free()
            cobj = bpy.data.objects.new(mesh.name, mesh)
            coll.objects.link(cobj)
            cobj.parent = self.root
            cobj.hide_render = True
        mod = obj.modifiers.new("Cut", "BOOLEAN")
        mod.operation = "DIFFERENCE"
        for solver in ("EXACT", "MANIFOLD", "FLOAT"):
            try:
                mod.solver = solver
                break
            except TypeError:
                continue
        mod.operand_type = "COLLECTION"
        mod.collection = coll

    def finish(self):
        """Bevel every part's hard edges and set weighted normals."""
        for obj in self.parts.values():
            width = obj["bevel"]
            if width > 0:
                bev = obj.modifiers.new("Bevel", "BEVEL")
                bev.width = width
                bev.segments = obj["segs"]
                bev.limit_method = "ANGLE"
                bev.angle_limit = math.radians(35)
                bev.use_clamp_overlap = True
                bev.harden_normals = True
            wn = obj.modifiers.new("Normals", "WEIGHTED_NORMAL")
            wn.keep_sharp = True
        return self

    # Shorthands ------------------------------------------------------------------------

    def outline(self, name, role, ctrl, t, x=0.0, sub=3, mirror=False, **kw):
        return self.part(name, role, bm_extrude(spline(ctrl, sub=sub), t, x), mirror=mirror, **kw)

    def lathe(self, name, role, loop, origin=(0, 0, 0), axis=(0, 1, 0), seg=20, roll=0.0, **kw):
        return self.part(name, role, bm_lathe(loop, origin, axis, seg, roll), **kw)

    def loft(self, name, role, stations, n=18, per=3, side=(1, 0, 0), **kw):
        return self.part(name, role, bm_loft(stations, n, per, Vector(side)), **kw)

    def sweep(self, name, role, pts, radius, seg=10, mirror=False, **kw):
        kw.setdefault("bevel", 0)
        return self.part(name, role, bm_sweep(pts, radius, seg), mirror=mirror, **kw)

    def box(self, name, role, c, s, rot=(0, 0, 0), mirror=False, **kw):
        return self.part(name, role, bm_box(c, s, rot), mirror=mirror, **kw)

    def cyl(self, name, role, a, b, r0, r1=None, seg=20, roll=0.0, mirror=False, **kw):
        return self.part(name, role, bm_cyl(a, b, r0, r1, seg, roll), mirror=mirror, **kw)

    def sphere(self, name, role, c, r, scale=(1, 1, 1), seg=(16, 10), mirror=False, **kw):
        kw.setdefault("bevel", 0)
        return self.part(name, role, bm_sphere(c, r, scale, seg), mirror=mirror, **kw)

    def screw(self, name, c, r=0.016, role="Blued", side=1, mirror=False):
        """A domed screw head on a side face (side +1 = right, -1 = left), with its slot."""
        x, y, z = c
        dome = bm_lathe([(0.0, 0.0), (r, 0.0), (r, 0.004), (r * 0.7, 0.009), (0.0, 0.011)],
                        (x, y, z), (side, 0, 0), seg=14)
        obj = self.part(name, role, dome, bevel=0, mirror=mirror)
        self.box(name + "Slot", "Dark", (x + side * 0.009, y, z), (0.006, r * 1.6, 0.0035), bevel=0, mirror=mirror)
        return obj

    def scroll(self, name, role, c, r0, r1, turns, x, start=0.0, flip=1, thick=0.0045, mirror=False):
        """A raised engraved scroll on a side face."""
        return self.sweep(name, role, spiral(c, r0, r1, turns, x, start, flip=flip), thick, seg=6, mirror=mirror)

    def barrel(self, name, role, y0, y1, r, z, x=0.0, bore=0.5, crown=0.012, sides=0, taper=None, seg=28):
        """A barrel with a real bore and a crowned muzzle. `sides` 8 makes it octagonal."""
        r1 = taper if taper is not None else r
        if sides:
            bm = bm_cyl((x, y0, z), (x, y1, z), r / math.cos(math.pi / sides), r1 / math.cos(math.pi / sides),
                        seg=sides, roll=math.pi / sides)
            obj = self.part(name, role, bm, bevel=0.006, segs=2)
        else:
            loop = [(0.0, 0.0), (r, 0.0), (r1, (y1 - y0) - crown), (r1 - crown * 0.6, y1 - y0), (0.0, y1 - y0)]
            obj = self.lathe(name, role, loop, (x, y0, z), seg=seg, bevel=0.004, segs=2)
        self.cut(obj, bm_cyl((x, y1 - 0.35, z), (x, y1 + 0.05, z), r1 * bore, seg=20))
        self.cyl(name + "Bore", "Bore", (x, y1 - 0.34, z), (x, y1 - 0.30, z), r1 * bore, seg=16, bevel=0)
        if self.tip is None or y1 > self.tip[0]:
            self.tip = (y1, z)
        return obj

    def revolver_cylinder(self, name, role, y0, y1, r, z, shots=6, chamber_at=0.6, chamber_r=0.21,
                          fluted=True, flute_r=0.2, glow=None):
        """A revolver cylinder: chamfered ends, flutes between the chambers, chambers
        bored into the front face (with a glow inside if `glow`)."""
        length = y1 - y0
        ch = min(0.02, length * 0.08)
        body = self.lathe(name, role, [(0.0, 0.0), (r - ch, 0.0), (r, ch), (r, length - ch), (r - ch * 0.7, length),
                                       (0.0, length)], (0, y0, z), seg=30, bevel=0.003, segs=2)
        cutters = []
        for k in range(shots):
            a = math.pi / 2 + 2 * math.pi * k / shots
            cx, cz = math.cos(a) * r * chamber_at, z + math.sin(a) * r * chamber_at
            cutters.append(bm_cyl((cx, y1 - 0.06, cz), (cx, y1 + 0.02, cz), r * chamber_r, seg=14))
            if fluted:
                fa = a + math.pi / shots
                fx, fz = math.cos(fa) * r * 1.04, z + math.sin(fa) * r * 1.04
                cutters.append(bm_cyl((fx, y0 + length * 0.18, fz), (fx, y1 - length * 0.12, fz), r * flute_r, seg=12))
                for yy in (y0 + length * 0.18, y1 - length * 0.12):
                    cutters.append(bm_sphere((fx, yy, fz), r * flute_r, seg=(12, 8)))
        self.cut(body, *cutters)
        for k in range(shots):
            a = math.pi / 2 + 2 * math.pi * k / shots
            cx, cz = math.cos(a) * r * chamber_at, z + math.sin(a) * r * chamber_at
            self.cyl(f"{name}Ch{k}", glow or "Bore", (cx, y1 - 0.055, cz), (cx, y1 - 0.045, cz), r * chamber_r, seg=12,
                     bevel=0)
        return body

    def band(self, name, role, centre, w, t, x=0.0, sub=4, mirror=False, **kw):
        """A strip `w` wide along a centre line of (y, z) control points, `t` thick."""
        line = spline(centre, closed=False, sub=sub)
        return self.part(name, role, bm_band(line, w, t, x), mirror=mirror, **kw)

    def stock(self, name, role, wy, by, top, heel, toe, belly, w_wrist=0.045, w_butt=0.07, pistol=None,
              plate=None, plate_t=0.018, p=2.3):
        """A buttstock lofted from the wrist (y = wy) back to the butt (y = by). `top`
        and `heel` are the comb's height at the wrist and the butt, `belly` the wrist's
        underside and `toe` the butt's lowest point. `pistol` = (y, depth) adds a pistol
        grip that drops under the wrist. `plate` puts a buttplate of that finish on the end."""
        # The comb dips just behind the tang and rises again; the belly line keeps the
        # wrist slim, then drops to the toe; the butt is squarer than the wrist.
        stations = []
        for s in (0.0, 0.08, 0.18, 0.3, 0.45, 0.6, 0.75, 0.9, 1.0):
            y = wy + (by - wy) * s
            hi = top + (heel - top) * (s ** 1.2) - 0.035 * math.exp(-((s - 0.17) / 0.1) ** 2)
            lo = belly + (toe - belly) * smoothstep(0.1, 1.0, s) ** 1.1
            if pistol is not None:
                py, depth = pistol
                d = (y - py) / 0.12
                lo -= depth * math.exp(-d * d)
            c = (hi + lo) / 2
            w = w_wrist + (w_butt - w_wrist) * smoothstep(0.15, 0.65, s)
            stations.append(((0, y, c), w, hi - c, c - lo, p + 0.4 * s))
        obj = self.loft(name, role, stations, n=24, per=3, bevel=0.0, smooth=50)
        if plate:
            last = stations[-1]
            c = last[0]
            self.loft(name + "Plate", plate, [((0, by + 0.002, c[2]), last[1] + 0.004, last[2] + 0.004, last[3] + 0.004,
                                               last[4]),
                                              ((0, by - plate_t, c[2]), last[1] + 0.004, last[2] + 0.004,
                                               last[3] + 0.004, last[4])], n=24, per=1, bevel=0.004, segs=2)
        return obj

    def grip(self, name, role, path, widths, depths_back, depths_front, p=2.6, n=24):
        """A grip lofted down `path` (list of (y, z)), with half widths across X and
        depths toward the back and front edges at each point."""
        stations = [((0, y, z), w, db, df, p) for (y, z), w, db, df in zip(path, widths, depths_back, depths_front)]
        return self.loft(name, role, stations, n=n, per=4, bevel=0.0, smooth=50)


# Scenes and renders -----------------------------------------------------------------------

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _materials.clear()


def _cycles(scene, samples):
    scene.render.engine = "CYCLES"
    prefs = bpy.context.preferences.addons["cycles"].preferences
    for kind in ("OPTIX", "CUDA"):
        try:
            prefs.compute_device_type = kind
            prefs.get_devices()
            devices = [d for d in prefs.devices if d.type == kind]
            if devices:
                for d in prefs.devices:
                    d.use = d.type == kind
                scene.cycles.device = "GPU"
                break
        except TypeError:
            continue
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 6


def _world(scene, background, hdri="studio.exr", strength=1.0):
    world = bpy.data.worlds.new("World")
    scene.world = world
    try:
        world.use_nodes = True
    except AttributeError:
        pass
    nt = world.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputWorld")
    env = nt.nodes.new("ShaderNodeTexEnvironment")
    env.image = bpy.data.images.load(os.path.join(bpy.utils.system_resource("DATAFILES"), "studiolights", "world", hdri))
    lit = nt.nodes.new("ShaderNodeBackground")
    lit.inputs["Strength"].default_value = strength
    nt.links.new(env.outputs["Color"], lit.inputs["Color"])
    plain = nt.nodes.new("ShaderNodeBackground")
    plain.inputs["Color"].default_value = srgb(background)
    path = nt.nodes.new("ShaderNodeLightPath")
    mix = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(path.outputs["Is Camera Ray"], mix.inputs["Fac"])
    nt.links.new(lit.outputs["Background"], mix.inputs[1])
    nt.links.new(plain.outputs["Background"], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs[0])


def _sun(direction, strength, colour=(1, 0.97, 0.92), angle=3):
    light = bpy.data.lights.new("Sun", "SUN")
    light.energy = strength
    light.color = colour
    light.angle = math.radians(angle)
    obj = bpy.data.objects.new("Sun", light)
    obj.rotation_euler = (-Vector(direction)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(obj)


def stage(background="4C515B", samples=64):
    """Light the scene once: Cycles, studio HDRI reflections, a key and a rim sun."""
    scene = bpy.context.scene
    _cycles(scene, samples)
    scene.view_settings.view_transform = "AgX"
    try:
        scene.view_settings.look = "AgX - Medium High Contrast"
    except TypeError:
        pass
    scene.view_settings.exposure = 0.7
    scene.render.image_settings.file_format = "JPEG"
    scene.render.image_settings.quality = 92
    scene.render.film_transparent = False
    _world(scene, background, strength=1.3)
    _sun((0.6, -0.5, 1.0), 2.2)
    _sun((-0.8, 0.6, 0.4), 1.2, (0.75, 0.85, 1.0))
    # Long softboxes above and in front: flat polished faces reflect a bright panel
    # instead of the dark room, the way product shots are lit.
    _softbox("SoftTop", (0.6, 0.8, 3.0), (0, 0.8, 0), (5.0, 1.6), 260)
    _softbox("SoftFront", (3.2, 1.6, 0.9), (0, 0.6, 0.1), (4.0, 1.4), 160)


def _softbox(name, location, target, size, power, colour=(1.0, 0.98, 0.95)):
    light = bpy.data.lights.new(name, "AREA")
    light.shape = "RECTANGLE"
    light.size, light.size_y = size
    light.energy = power
    light.color = colour
    obj = bpy.data.objects.new(name, light)
    obj.location = location
    obj.rotation_euler = (Vector(target) - Vector(location)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(obj)


def _mesh_corners():
    bpy.context.view_layer.update()
    deps = bpy.context.evaluated_depsgraph_get()
    pts = []
    for obj in bpy.context.scene.objects:
        if obj.type != "MESH" or obj.hide_render:
            continue
        ev = obj.evaluated_get(deps)
        pts += [ev.matrix_world @ Vector(c) for c in ev.bound_box]
    return pts


def render_side(path, res_x=1600, margin=1.06, front=0.0):
    """Flat side view, orthographic, gun's right side to camera, muzzle to the right.
    `front` keeps that fraction of the front softbox (0 hides it)."""
    scene = bpy.context.scene
    pts = _mesh_corners()
    ys = [p.y for p in pts]
    zs = [p.z for p in pts]
    xs = [p.x for p in pts]
    w, h = max(ys) - min(ys), max(zs) - min(zs)
    res_y = max(300, int(res_x * h / w * margin + 60))
    scene.render.resolution_x, scene.render.resolution_y = res_x, res_y
    cam = bpy.data.cameras.new("Side")
    cam.type = "ORTHO"
    cam.sensor_fit = "HORIZONTAL"
    cam.ortho_scale = max(w, h * res_x / res_y) * margin
    obj = bpy.data.objects.new("Side", cam)
    obj.location = (max(xs) + 20, (max(ys) + min(ys)) / 2, (max(zs) + min(zs)) / 2)
    obj.rotation_euler = Vector((-1, 0, 0)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(obj)
    scene.camera = obj
    scene.render.filepath = path
    # Square-on, the flat sides would mirror the front softbox at full power and wash
    # out; the three-quarter view keeps it.
    box = scene.objects.get("SoftFront")
    power = box.data.energy if box else 0.0
    if box:
        box.data.energy = power * front
        box.hide_render = front <= 0
    bpy.ops.render.render(write_still=True)
    if box:
        box.data.energy = power
        box.hide_render = False


def render_hero(path, res=(1600, 1000), direction=(1.0, 0.62, 0.42), lens=70, fill=1.0):
    """A three-quarter product shot: perspective, muzzle toward the camera's right."""
    scene = bpy.context.scene
    scene.render.resolution_x, scene.render.resolution_y = res
    pts = _mesh_corners()
    centre = sum(pts, Vector()) / len(pts)
    radius = max((p - centre).length for p in pts)
    cam = bpy.data.cameras.new("Hero")
    cam.lens = lens
    cam.sensor_fit = "HORIZONTAL"
    fov = 2 * math.atan(cam.sensor_width / (2 * lens))
    dist = radius / math.tan(fov / 2) / fill
    d = Vector(direction).normalized()
    obj = bpy.data.objects.new("Hero", cam)
    obj.location = centre + d * dist
    obj.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(obj)
    scene.camera = obj
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


def triangle_count(gun):
    deps = bpy.context.evaluated_depsgraph_get()
    total = 0
    for obj in gun.parts.values():
        ev = obj.evaluated_get(deps)
        mesh = ev.to_mesh()
        mesh.calc_loop_triangles()
        total += len(mesh.loop_triangles)
        ev.to_mesh_clear()
    return total
