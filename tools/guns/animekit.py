"""animekit: the anime layer over gunkit3, for guns that feel earned.

Round 3's guns were real and polished, but a Legendary looked about as special as a
Common (user, 2026-12-04: "they dont really give me the idea of like 'after grinding
so hard for this item, i finally got it' ... make them more anime like"). This module
adds what anime and gacha weapons use to say "rare": signature colour schemes
(enamel, black chrome, platinum), cut gems in gold bezels, blade fins and wings,
floating halos and rings, ribbons, crowns, and glow that grows with rarity. It also
renders each gun as a reveal: a dark stage, a burst of the rarity's colour behind
the gun, bloom on everything that glows, sparkles for Epic and Legendary.
"""
import math
import os
import random

import bmesh
import bpy
from mathutils import Matrix, Vector

import gunkit3 as kit

kit.FINISHES.update({
    "WhiteEnamel": dict(color="E6E2D8", metal=0.0, rough=0.26, coat=0.6),
    "NavyEnamel": dict(color="1C2C5E", metal=0.0, rough=0.2, coat=0.9),
    # A heavy clear coat over saturated red reads salmon pink; keep the coat light.
    "CrimsonEnamel": dict(color="5C0611", metal=0.0, rough=0.26, coat=0.3),
    "JetEnamel": dict(color="0E0E12", metal=0.0, rough=0.18, coat=0.9),
    "BlackChrome": dict(color="16171C", metal=1.0, rough=0.12),
    "MidnightChrome": dict(color="1E2A4E", metal=1.0, rough=0.16),
    # Satin, not mirror: a mirror finish reads black on a dark stage.
    "Platinum": dict(color="D8DBE1", metal=1.0, rough=0.24),
    "BloodwoodGrip": dict(color="4A1012", metal=0.0, rough=0.35, grain=("440E10", "501315"), coat=0.5,
                          grain_axis="Y"),
    "Ribbon": dict(color="B3122A", metal=0.0, rough=0.55),
    "RibbonBlue": dict(color="2B4FB8", metal=0.0, rough=0.55),
    "GemSapphire": dict(color="2F6BFF", metal=0.0, rough=0.02, transmit=0.85, emit=1.2),
    "GemRuby": dict(color="E0203A", metal=0.0, rough=0.02, transmit=0.85, emit=1.4),
    "GemStar": dict(color="7FE3FF", metal=0.0, rough=0.02, transmit=0.85, emit=2.0),
    "GemAmethyst": dict(color="9B5CFF", metal=0.0, rough=0.02, transmit=0.85, emit=1.4),
    "GemDiamond": dict(color="EEF6FF", metal=0.0, rough=0.02, transmit=0.9, emit=0.8),
    "GemPale": dict(color="8CFFA8", metal=0.0, rough=0.02, transmit=0.85, emit=1.4),
    "Lapis": dict(color="1F3A8A", metal=0.0, rough=0.2, mottle=("1B2C6E", "24409A", "1B2C6E", "2F55C0"),
                  mottle_scale=9.0, coat=0.8),
    "BoneEnamel": dict(color="E4DCC8", metal=0.0, rough=0.3, coat=0.6),
    # Stained, lacquered woods: still wood grain, in the gun's colour.
    # Grain colours close to the base: a wide spread reads as painted stripes.
    "Stormwood": dict(color="1A2550", metal=0.0, rough=0.3, grain=("172247", "1F2D5C"), coat=0.9),
    "Bloodwood": dict(color="4A1012", metal=0.0, rough=0.32, grain=("440E10", "501315"), coat=0.8),
})
kit.GLOWS.update({"GlowCrimson": "FF2E3E", "GlowViolet": "B46BFF", "GlowWhite": "FFF6E8", "GlowPale": "9CFFB0"})

RARITY_GLOW = {"Common": "C9C2B6", "Rare": "6FB7FF", "Epic": "B07CFF", "Legendary": "FFC94A"}


# Restyling a finished gun ----------------------------------------------------------------

def recolor(g, mapping):
    """Give parts a new finish. Keys are part names; a trailing * matches a prefix."""
    for name, obj in g.parts.items():
        for pattern, role in mapping.items():
            hit = name.startswith(pattern[:-1]) if pattern.endswith("*") else name == pattern
            if hit:
                obj.data.materials[0] = kit.material(role)
                obj["role"] = role
                break


def drop(g, *names):
    for name in names:
        obj = g.parts.pop(name, None)
        if obj is not None:
            bpy.data.objects.remove(obj)


# Shapes ---------------------------------------------------------------------------------

def star_pts(cy, cz, r_out, r_in, points=5, turn=0.0):
    return [(cy + (r_out if k % 2 == 0 else r_in) * math.cos(math.pi / 2 + turn + math.pi * k / points),
             cz + (r_out if k % 2 == 0 else r_in) * math.sin(math.pi / 2 + turn + math.pi * k / points))
            for k in range(points * 2)]


def flared(bm, flare, pivot):
    """Tilt a side piece outward by `flare` degrees about a line along Y through pivot (x, z)."""
    x0, z0 = pivot
    turn = (Matrix.Translation((x0, 0, z0)) @ Matrix.Rotation(math.radians(flare), 4, "Y")
            @ Matrix.Translation((-x0, 0, -z0)))
    bmesh.ops.transform(bm, matrix=turn, verts=bm.verts)
    return bm


def fin(g, name, role, ctrl, t, x=0.0, flare=0.0, pivot=None, mirror=False, bevel=0.006, sub=3):
    """A blade, crest or wing: a smooth outline extruded thin, optionally flared out."""
    bm = kit.bm_extrude(kit.spline(ctrl, sub=sub), t, x)
    if flare:
        flared(bm, flare, pivot or (x, 0.0))
    return g.part(name, role, bm, bevel=bevel, mirror=mirror)


def gem(g, name, role, c, r, axis=(1, 0, 0), bezel="Gold", mirror=False):
    """A cut gem (eight facets) whose table faces `axis`, set in a gold bezel."""
    h = r * 0.55
    g.part(name, role, kit.bm_lathe([(0.0, -h * 1.2), (r, 0.0), (r * 0.62, h * 0.5), (0.0, h * 0.5)], c, axis, seg=8,
                                    roll=math.pi / 8), bevel=0, smooth=0, mirror=mirror)
    if bezel:
        g.part(name + "Bezel", bezel, kit.bm_lathe([(r * 0.92, -h * 0.5), (r * 1.28, -h * 0.5), (r * 1.28, h * 0.1),
                                                    (r * 0.92, h * 0.25)], c, axis, seg=24), bevel=0.002,
               mirror=mirror)


def star_badge(g, name, role, c, r, x, gem_role=None, mirror=True):
    """A five-point star on a side face, a gem in its heart."""
    g.part(name, role, kit.bm_extrude(star_pts(c[0], c[1], r, r * 0.45), 0.012, x), bevel=0.003, mirror=mirror)
    if gem_role:
        gem(g, name + "Gem", gem_role, (x + 0.006, c[0], c[1]), r * 0.32, (1, 0, 0), bezel=None, mirror=mirror)


def halo(g, name, role, c, axis, big, small=0.009, seg=40):
    """A thin ring with a real hole (halos, floating rings)."""
    loop = [(big + small * math.cos(2 * math.pi * k / 6), small * math.sin(2 * math.pi * k / 6)) for k in range(6)]
    return g.part(name, role, kit.bm_lathe(loop, c, axis, seg=seg), bevel=0)


def ribbon(g, name, role, pts, width, thick=0.005, twist=0.0):
    """A cloth ribbon along a 3D path: flat, `width` wide, turning by `twist` degrees end to end."""
    path = [Vector(p) for p in pts]
    n = len(path)
    bm = bmesh.new()
    rows = []
    for k, p in enumerate(path):
        tan = (path[min(k + 1, n - 1)] - path[max(k - 1, 0)]).normalized()
        side = tan.cross(Vector((0, 0, 1)))
        side = side.normalized() if side.length > 1e-4 else Vector((1, 0, 0))
        side = Matrix.Rotation(math.radians(twist * k / max(n - 1, 1)), 3, tan) @ side
        normal = tan.cross(side).normalized()
        w = width * (1.0 - 0.25 * k / max(n - 1, 1))
        rows.append([bm.verts.new(p + side * sx * w / 2 + normal * sy * thick / 2)
                     for sx, sy in ((1, 1), (-1, 1), (-1, -1), (1, -1))])
    for a, b in zip(rows, rows[1:]):
        for i in range(4):
            j = (i + 1) % 4
            bm.faces.new((a[i], a[j], b[j], b[i]))
    bm.faces.new(rows[0])
    bm.faces.new(list(reversed(rows[-1])))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return g.part(name, role, bm, bevel=0, smooth=60)


def crown(g, name, role, c, radius, points=8, height=0.07, axis=(0, 1, 0)):
    """A ring of swept spikes round a muzzle: a crown."""
    halo(g, name + "Ring", role, c, axis, radius, 0.014, seg=32)
    ax = Vector(axis).normalized()
    ref = Vector((0, 0, 1)) if abs(ax.z) < 0.9 else Vector((1, 0, 0))
    u = ax.cross(ref).normalized()
    v = ax.cross(u).normalized()
    for k in range(points):
        a = 2 * math.pi * k / points
        out = u * math.cos(a) + v * math.sin(a)
        base = Vector(c) + out * radius
        tip = base + out * height * 0.55 + ax * height
        g.part(f"{name}Spike{k}", role, kit.bm_cyl(base, tip, 0.016, 0.0, seg=6), bevel=0, smooth=0)


INSCRIPTION_FONT = os.path.join(os.environ.get("WINDIR", "C:/Windows"), "Fonts", "georgiab.ttf")


def _text_bm(text, size, depth):
    """Raised serif letters as a bmesh: text along local +X, up +Y, depth along +Z."""
    curve = bpy.data.curves.new("Inscription", "FONT")
    curve.body = text
    curve.size = size
    curve.extrude = depth / 2
    # The default 12 steps per glyph curve cost ~15k triangles a line; 3 still reads as serif.
    curve.resolution_u = 3
    curve.align_x = "CENTER"
    curve.align_y = "CENTER"
    if os.path.exists(INSCRIPTION_FONT):
        curve.font = bpy.data.fonts.load(INSCRIPTION_FONT, check_existing=True)
    obj = bpy.data.objects.new("Inscription", curve)
    bpy.context.scene.collection.objects.link(obj)
    ev = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    bm = bmesh.new()
    bm.from_mesh(ev.to_mesh())
    ev.to_mesh_clear()
    bpy.data.objects.remove(obj)
    bpy.data.curves.remove(curve)
    return bm


def inscription(g, name, role, text, centre, size, x, depth=0.004):
    """Gold letters on both side faces, centred on (y, z), each side reading front to
    back as the viewer sees it (so the left side is not mirror-writing)."""
    y, z = centre
    for side, sign in (("R", 1), ("L", -1)):
        bm = _text_bm(text, size, depth)
        # Text +X runs to the viewer's right: toward the muzzle on the right side, away from it on the left.
        turn = Matrix(((0, 0, sign, 0), (sign, 0, 0, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
        bmesh.ops.transform(bm, matrix=Matrix.Translation((sign * (x + depth / 2), y, z)) @ turn, verts=bm.verts)
        g.part(name + side, role, bm, bevel=0, smooth=40)


# The reveal ----------------------------------------------------------------------------------

# Per rarity: burst strength, ray count (0 = a plain glow), glints, rim light power.
REVEAL = {
    "Common": dict(core=0.7, rays=0, sparkles=0, rim=100),
    "Rare": dict(core=1.5, rays=12, sparkles=0, rim=200),
    "Epic": dict(core=1.9, rays=16, sparkles=5, rim=260),
    "Legendary": dict(core=2.3, rays=20, sparkles=8, rim=320),
}


def _bloom(scene):
    """Glow round everything emissive, as the game's bloom does on Neon."""
    try:
        tree = bpy.data.node_groups.new("Bloom", "CompositorNodeTree")
        scene.compositing_node_group = tree
        tree.interface.new_socket("Image", in_out="OUTPUT", socket_type="NodeSocketColor")
        layers = tree.nodes.new("CompositorNodeRLayers")
        glare = tree.nodes.new("CompositorNodeGlare")
        out = tree.nodes.new("NodeGroupOutput")
        for prop, value in (("glare_type", "BLOOM"), ("quality", "HIGH")):
            if hasattr(glare, prop):
                setattr(glare, prop, value)
        for socket, value in (("Type", "Bloom"), ("Threshold", 1.0), ("Strength", 0.45), ("Size", 0.5)):
            if socket in glare.inputs:
                try:
                    glare.inputs[socket].default_value = value
                except (TypeError, ValueError):
                    pass
        tree.links.new(layers.outputs["Image"], glare.inputs["Image"])
        tree.links.new(glare.outputs["Image"], out.inputs[0])
    except Exception as err:  # the compositor API moved in Blender 5; the render still works without it
        print(f"animekit: bloom skipped ({err})")


def _math(nt, op, a, b=None):
    node = nt.nodes.new("ShaderNodeMath")
    node.operation = op
    for i, v in enumerate((a, b)):
        if v is None:
            continue
        if isinstance(v, (int, float)):
            node.inputs[i].default_value = v
        else:
            nt.links.new(v, node.inputs[i])
    return node.outputs[0]


def _burst_material(colour, core, rays):
    """Emission on a square of local size 1: a hot core in the rarity colour, rays
    round it, everything fading to the dark stage at the edges."""
    mat = bpy.data.materials.new("Burst")
    try:
        mat.use_nodes = True
    except AttributeError:
        pass
    nt = mat.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    coords = nt.nodes.new("ShaderNodeTexCoord")
    xyz = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(coords.outputs["Object"], xyz.inputs[0])
    x, y = xyz.outputs["X"], xyz.outputs["Y"]
    r = _math(nt, "MULTIPLY", _math(nt, "SQRT", _math(nt, "ADD", _math(nt, "MULTIPLY", x, x),
                                                       _math(nt, "MULTIPLY", y, y))), 2.0)
    fade = _math(nt, "POWER", _math(nt, "MAXIMUM", _math(nt, "SUBTRACT", 1.0, r), 0.0), 2.4)
    hot = _math(nt, "POWER", _math(nt, "MAXIMUM", _math(nt, "SUBTRACT", 1.0, _math(nt, "MULTIPLY", r, 2.6)), 0.0),
                2.0)
    glow = _math(nt, "ADD", _math(nt, "MULTIPLY", fade, 0.55), _math(nt, "MULTIPLY", hot, 1.6))
    if rays:
        angle = _math(nt, "ARCTAN2", y, x)
        wave = _math(nt, "MULTIPLY", _math(nt, "ADD", _math(nt, "COSINE", _math(nt, "MULTIPLY", angle, rays)), 1.0),
                     0.5)
        sharp = _math(nt, "POWER", wave, 6.0)
        glow = _math(nt, "ADD", glow, _math(nt, "MULTIPLY", _math(nt, "MULTIPLY", sharp, fade), 1.1))
    emit = nt.nodes.new("ShaderNodeEmission")
    emit.inputs["Color"].default_value = kit.srgb(colour)
    nt.links.new(_math(nt, "MULTIPLY", glow, core), emit.inputs["Strength"])
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(emit.outputs[0], out.inputs[0])
    return mat


def _facing_plane(name, centre, facing, size, mat):
    """A square `size` wide at centre, its face toward `facing` (local coords -0.5..0.5)."""
    bm = bmesh.new()
    verts = [bm.verts.new((sx * 0.5, sy * 0.5, 0)) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    bm.faces.new(verts)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    obj.location = centre
    obj.rotation_euler = Vector(facing).to_track_quat("Z", "Y").to_euler()
    obj.scale = (size, size, 1)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def _sparkles(centre, facing, radius, count, seed):
    """Little four-point glints round the gun, between it and the burst."""
    rnd = random.Random(seed)
    f = Vector(facing).normalized()
    u = f.cross(Vector((0, 0, 1))).normalized()
    v = u.cross(f)
    mat = kit.material("GlowWhite")
    for k in range(count):
        a = 2 * math.pi * (k + rnd.uniform(-0.3, 0.3)) / count
        d = radius * rnd.uniform(0.8, 1.15)
        s = radius * rnd.uniform(0.018, 0.04)
        pos = Vector(centre) + (u * math.cos(a) + v * math.sin(a) * 0.62) * d
        bm = bmesh.new()
        verts = [bm.verts.new((s * (1 if i % 2 == 0 else 0.16) * math.cos(math.pi * i / 4),
                               s * (1 if i % 2 == 0 else 0.16) * math.sin(math.pi * i / 4), 0)) for i in range(8)]
        bm.faces.new(verts)
        mesh = bpy.data.meshes.new(f"Glint{k}")
        bm.to_mesh(mesh)
        bm.free()
        mesh.materials.append(mat)
        obj = bpy.data.objects.new(f"Glint{k}", mesh)
        obj.location = pos
        obj.rotation_euler = f.to_track_quat("Z", "Y").to_euler()
        bpy.context.scene.collection.objects.link(obj)


def _rim(name, location, target, power, colour):
    light = bpy.data.lights.new(name, "AREA")
    light.shape = "DISK"
    light.size = 1.2
    light.energy = power
    light.color = kit.srgb(colour)[:3]
    obj = bpy.data.objects.new(name, light)
    obj.location = location
    obj.rotation_euler = (Vector(target) - Vector(location)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(obj)


def render_reveal(path, rarity, key, res=(1600, 1000), direction=(1.0, 0.55, 0.38), lens=70, fill=0.92):
    """The gun as a loot reveal: a dark stage, a burst of its rarity colour behind it
    (rays from Rare up), rim lights in that colour, bloom, glints for Epic and Legendary."""
    look = REVEAL[rarity]
    colour = RARITY_GLOW[rarity]
    scene = bpy.context.scene
    scene.render.resolution_x, scene.render.resolution_y = res
    pts = kit._mesh_corners()
    centre = sum(pts, Vector()) / len(pts)
    radius = max((p - centre).length for p in pts)
    d = Vector(direction).normalized()
    side = d.cross(Vector((0, 0, 1))).normalized()
    burst = _facing_plane("Burst", centre - d * radius * 1.6, d, radius * 4.2,
                          _burst_material(colour, look["core"], look["rays"]))
    # Seen by the camera and in reflections, but it doesn't light the gun: lit
    # from behind by a plane that bright, pale finishes wash out.
    burst.visible_diffuse = False
    burst.visible_glossy = False
    burst.visible_transmission = False
    burst.visible_volume_scatter = False
    for sign in (1, -1):
        spot = centre - d * radius * 1.2 + side * sign * radius * 1.1 + Vector((0, 0, radius * 0.6))
        _rim(f"Rim{sign}", spot, centre, look["rim"], colour)
    if look["sparkles"]:
        _sparkles(centre - d * radius * 0.5, d, radius, look["sparkles"], key)
    _bloom(scene)
    cam = bpy.data.cameras.new("Reveal")
    cam.lens = lens
    cam.sensor_fit = "HORIZONTAL"
    fov = 2 * math.atan(cam.sensor_width / (2 * lens))
    obj = bpy.data.objects.new("Reveal", cam)
    obj.location = centre + d * (radius / math.tan(fov / 2) / fill)
    obj.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(obj)
    scene.camera = obj
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
