"""
Item and ability icons for the Wild West UI: toon renders of the game's own
models (Gear.glb) plus small icon-only models for things with no mesh, all with
one look so they read as one set. Proposed style, test set of four (2026-12-03);
see the "Wild West UI" design system, Icon component.

Run headless from the repo root:
  blender.exe -b --factory-startup -P tools/ui/render_icons.py -- art/gear/Gear.glb <out dir> [hat boots shard dustdevil]
The boots are shot from the side (their open top reads as a bucket from above):
  CAM_ELEV=0.06 BOOT_PITCH=0 BOOT_YAW=-60 blender.exe ... -- art/gear/Gear.glb <out dir> boots

Look (matches the UI kit): 3 flat light bands (100 / 84 / 62 %), no gradients
or cast shadows, an ink outline (#2a211b, inverted hull, about 2.5 px at 256
px), one sun from the upper left so shade falls down and right like the UI's
flat offset shadows. Metal and crystal get one hard white highlight band.
Writes <name>_raw.png at 512 px on a clear background; the icons in
art/ui/icons are those shrunk to 256 px (Pillow, LANCZOS):
  python -c "from PIL import Image; Image.open('hat_raw.png').resize((256, 256), Image.LANCZOS).save('art/ui/icons/hat.png', optimize=True)"
Gear colours come from Shared/Tables/Looks.luau (DrifterHat, RidingBoots).
"""
import bpy, bmesh, math, sys, os
from mathutils import Vector, Matrix

args = sys.argv[sys.argv.index("--") + 1:]
GEAR, OUT = args[0], args[1]
os.makedirs(OUT, exist_ok=True)

INK = (0x2A / 255, 0x21 / 255, 0x1B / 255)
SIZE = 2.0          # every subject is scaled to this largest dimension
OUTLINE = 0.024     # world units at SIZE: about 2.5 px at 256 px


def srgb(r, g, b):
    def lin(c):
        c /= 255
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return (lin(r), lin(g), lin(b), 1)


def clear():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for m in list(bpy.data.meshes):
        bpy.data.meshes.remove(m)


def setup_scene():
    sc = bpy.context.scene
    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            sc.render.engine = eng
            break
        except TypeError:
            pass
    sc.render.resolution_x = sc.render.resolution_y = 512
    sc.render.film_transparent = True
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    w = bpy.data.worlds.new("W") if not sc.world else sc.world
    sc.world = w
    w.use_nodes = True
    bg = w.node_tree.nodes.get("Background")
    bg.inputs[0].default_value = (1, 1, 1, 1)
    bg.inputs[1].default_value = 0.25  # a little fill so shadow sides aren't black
    return sc


_mats = {}


def toon(name, rgb, shine=False):
    """Diffuse -> Shader to RGB -> constant ramp (3 bands) x colour -> emission."""
    key = (name, rgb, shine)
    if key in _mats:
        return _mats[key]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    dif = nt.nodes.new("ShaderNodeBsdfDiffuse")
    s2r = nt.nodes.new("ShaderNodeShaderToRGB")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.interpolation = "CONSTANT"
    els = ramp.color_ramp.elements
    els[0].position, els[0].color = 0.0, (0.62, 0.62, 0.62, 1)
    els[1].position, els[1].color = 0.22, (0.84, 0.84, 0.84, 1)
    e = els.new(0.55)
    e.color = (1, 1, 1, 1)
    bw = nt.nodes.new("ShaderNodeRGBToBW")
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs[0].default_value = 1.0
    mix.inputs[6].default_value = srgb(*rgb)
    emit = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(dif.outputs[0], s2r.inputs[0])
    nt.links.new(s2r.outputs[0], bw.inputs[0])
    nt.links.new(bw.outputs[0], ramp.inputs[0])
    nt.links.new(ramp.outputs[0], mix.inputs[7])
    last = mix.outputs[2]
    if shine:
        # a hard-edged highlight band: glossy -> threshold -> add white
        gl = nt.nodes.new("ShaderNodeBsdfGlossy")
        gl.inputs["Roughness"].default_value = 0.25
        s2 = nt.nodes.new("ShaderNodeShaderToRGB")
        bw2 = nt.nodes.new("ShaderNodeRGBToBW")
        thr = nt.nodes.new("ShaderNodeMath")
        thr.operation = "GREATER_THAN"
        thr.inputs[1].default_value = 0.55
        add = nt.nodes.new("ShaderNodeMix")
        add.data_type = "RGBA"
        add.blend_type = "MIX"
        add.inputs[7].default_value = (1, 1, 1, 1)
        nt.links.new(gl.outputs[0], s2.inputs[0])
        nt.links.new(s2.outputs[0], bw2.inputs[0])
        nt.links.new(bw2.outputs[0], thr.inputs[0])
        nt.links.new(thr.outputs[0], add.inputs[0])
        nt.links.new(last, add.inputs[6])
        last = add.outputs[2]
    nt.links.new(last, emit.inputs[0])
    nt.links.new(emit.outputs[0], out.inputs[0])
    _mats[key] = m
    return m


def ink_material():
    if "Ink" in bpy.data.materials:
        return bpy.data.materials["Ink"]
    m = bpy.data.materials.new("Ink")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs[0].default_value = srgb(0x2A, 0x21, 0x1B)
    nt.links.new(em.outputs[0], out.inputs[0])
    m.use_backface_culling = True
    return m


def outline(obj):
    ink = ink_material()
    obj.data.materials.append(ink)
    mod = obj.modifiers.new("Outline", "SOLIDIFY")
    mod.thickness = OUTLINE
    mod.offset = 1.0
    mod.use_flip_normals = True
    mod.use_rim = False
    mod.material_offset = len(obj.data.materials) - 1


def bake_transforms(objs):
    for o in objs:
        o.data.transform(o.matrix_world)
        o.matrix_world = Matrix.Identity(4)


def normalise(objs, yaw=0.0, pitch=0.0):
    bake_transforms(objs)
    rot = Matrix.Rotation(math.radians(yaw), 4, "Z") @ Matrix.Rotation(math.radians(pitch), 4, "X")
    pts = [v.co.copy() for o in objs for v in o.data.vertices]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    centre = (lo + hi) / 2
    s = SIZE / max(hi - lo)
    m = rot @ Matrix.Scale(s, 4) @ Matrix.Translation(-centre)
    for o in objs:
        o.data.transform(m)
        o.data.update()


def shade_smooth(o, smooth=True):
    for p in o.data.polygons:
        p.use_smooth = smooth


def camera_and_light(objs, name):
    sc = bpy.context.scene
    cam_data = bpy.data.cameras.new("Cam")
    cam_data.type = "ORTHO"
    cam = bpy.data.objects.new("Cam", cam_data)
    sc.collection.objects.link(cam)
    direction = Vector((0.55, -1.0, float(os.environ.get("CAM_ELEV", "0.55")))).normalized()
    cam.location = direction * 12
    cam.rotation_euler = (-direction).to_track_quat("-Z", "Y").to_euler()
    roll = float(os.environ.get("CAM_ROLL", "0"))
    if roll:
        from mathutils import Quaternion
        q = cam.rotation_euler.to_quaternion() @ Quaternion((0, 0, 1), math.radians(roll))
        cam.rotation_euler = q.to_euler()
    sc.camera = cam
    bpy.context.view_layer.update()
    # fit: project every vertex into camera space
    inv = cam.matrix_world.inverted()
    pts = [inv @ v.co for o in objs for v in o.data.vertices]
    xs, ys = [p.x for p in pts], [p.y for p in pts]
    w, h = max(xs) - min(xs), max(ys) - min(ys)
    cam_data.ortho_scale = max(w, h) * 1.16
    cam_data.shift_x = ((max(xs) + min(xs)) / 2) / cam_data.ortho_scale
    cam_data.shift_y = ((max(ys) + min(ys)) / 2) / cam_data.ortho_scale
    sun_data = bpy.data.lights.new("Sun", "SUN")
    sun_data.energy = 3.0
    sun_data.use_shadow = False  # shadows speckle a toon ramp
    sun = bpy.data.objects.new("Sun", sun_data)
    sc.collection.objects.link(sun)
    # from the upper left, a little in front: shade falls down-right
    ldir = Vector((-0.9, -0.55, 1.0)).normalized()
    sun.rotation_euler = (-ldir).to_track_quat("-Z", "Y").to_euler()


def render(name):
    sc = bpy.context.scene
    sc.render.filepath = os.path.join(OUT, f"{name}_raw.png")
    bpy.ops.render.render(write_still=True)
    print("RENDERED", sc.render.filepath, flush=True)


# ---------------------------------------------------------------- subjects

def gear(pieces, colours, yaw, pitch, shine=(), lift=1.0):
    clear()
    bpy.ops.import_scene.gltf(filepath=GEAR)
    keep = []
    for o in list(bpy.data.objects):
        if o.type == "MESH" and o.name in pieces:
            keep.append(o)
        else:
            bpy.data.objects.remove(o, do_unlink=True)
    for o in keep:
        if o.name == "Spur":
            # icons keep the rowel and shank; the strap links around the heel read as clutter
            bm = bmesh.new(); bm.from_mesh(o.data)
            seen, drop = set(), []
            for f in bm.faces:
                if f.index in seen:
                    continue
                stack, comp = [f], []
                seen.add(f.index)
                while stack:
                    g = stack.pop(); comp.append(g)
                    for e in g.edges:
                        for h in e.link_faces:
                            if h.index not in seen:
                                seen.add(h.index); stack.append(h)
                vs = {v for g in comp for v in g.verts}
                cy = sum((o.matrix_world @ v.co).y for v in vs) / len(vs)
                if cy < 0.7:
                    drop.extend(comp)
            bmesh.ops.delete(bm, geom=drop, context="FACES")
            bm.to_mesh(o.data); bm.free()
    for o in keep:
        o.data.materials.clear()
        c = tuple(min(255, v * lift) for v in colours[o.name])
        o.data.materials.append(toon(o.name, c, shine=o.name in shine))
    normalise(keep, yaw, pitch)
    for o in keep:
        outline(o)
    return keep


def glb(path, colours, yaw, pitch, shine=()):
    """Any glb, each mesh coloured by its first material's name (colours[name])."""
    clear()
    bpy.ops.import_scene.gltf(filepath=path)
    keep = []
    for o in list(bpy.data.objects):
        if o.type == "MESH":
            keep.append(o)
        else:
            bpy.data.objects.remove(o, do_unlink=True)
    for o in keep:
        # glbs written in Roblox axes are mirrored, so their faces point inward: fix before shading
        bm = bmesh.new(); bm.from_mesh(o.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)  # flat-shaded exports arrive as loose faces
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(o.data); bm.free()
        cn = o.data.attributes.get("custom_normal")
        if cn:
            o.data.attributes.remove(cn)  # stored normals override the fixed faces
        mname = o.data.materials[0].name.split(".")[0] if o.data.materials else ""
        o.data.materials.clear()
        o.data.materials.append(toon(o.name, colours.get(mname, (180, 180, 180)), shine=mname in shine))
        shade_smooth(o, False)
    normalise(keep, yaw, pitch)
    for o in keep:
        outline(o)
    return keep


def mesh_object(name, bm, mat, smooth=False):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    me.materials.append(mat)
    shade_smooth(o, smooth)
    return o


def crystal(bm, base, axis, length, radius, sides=6):
    """A hexagonal prism with a pointed tip, from base along axis."""
    axis = axis.normalized()
    q = axis.to_track_quat("Z", "Y")
    ring_lo, ring_hi = [], []
    for i in range(sides):
        a = 2 * math.pi * i / sides
        p = Vector((math.cos(a) * radius, math.sin(a) * radius, 0))
        ring_lo.append(bm.verts.new(base + q @ p))
        ring_hi.append(bm.verts.new(base + q @ (p * 0.92 + Vector((0, 0, length * 0.7)))))
    tip = bm.verts.new(base + axis * length)
    for i in range(sides):
        j = (i + 1) % sides
        bm.faces.new((ring_lo[i], ring_lo[j], ring_hi[j], ring_hi[i]))
        bm.faces.new((ring_hi[i], ring_hi[j], tip))
    bm.faces.new(list(reversed(ring_lo)))


def shard():
    clear()
    light = toon("Shard", (127, 227, 255), shine=True)
    deep = toon("ShardDeep", (64, 170, 214), shine=True)
    rock = toon("Rock", (120, 96, 80))
    objs = []
    bm = bmesh.new()
    crystal(bm, Vector((0, 0, 0)), Vector((0.05, 0.0, 1)), 2.0, 0.34)
    objs.append(mesh_object("Main", bm, light))
    bm = bmesh.new()
    crystal(bm, Vector((0.28, 0.05, 0)), Vector((0.75, 0.15, 1)), 1.15, 0.22)
    crystal(bm, Vector((-0.25, 0.1, 0)), Vector((-0.8, -0.2, 1)), 1.0, 0.2)
    crystal(bm, Vector((0.05, -0.25, 0)), Vector((0.2, -0.9, 1)), 0.7, 0.15)
    objs.append(mesh_object("Side", bm, deep))
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=1, radius=0.62)
    for v in bm.verts:
        v.co.z *= 0.42
        v.co.z -= 0.12
        v.co.x *= 1.25
    objs.append(mesh_object("Base", bm, rock))
    normalise(objs, yaw=-20, pitch=0)
    for o in objs:
        outline(o)
    return objs


def ribbon(bm, radius, z, start, sweep, width, thick, wobble):
    """One whirl of the dust devil: a curved band that tapers to points."""
    n = 40
    rows = []
    for i in range(n + 1):
        t = i / n
        a = start + sweep * t
        taper = math.sin(math.pi * t) ** 0.7
        h = width * taper
        r = radius * (1 + 0.06 * math.sin(3 * a))
        cz = z + wobble * math.sin(a * 1.5) + 0.25 * width * t
        c, s = math.cos(a), math.sin(a)
        out_ = Vector((c, s, 0))
        pts = [
            Vector((c * r, s * r, cz - h / 2)),
            Vector((c * r, s * r, cz + h / 2)),
            Vector((c * (r - thick * taper), s * (r - thick * taper), cz + h / 2)),
            Vector((c * (r - thick * taper), s * (r - thick * taper), cz - h / 2)),
        ]
        rows.append([bm.verts.new(p) for p in pts])
    for i in range(n):
        a, b = rows[i], rows[i + 1]
        for k in range(4):
            k2 = (k + 1) % 4
            bm.faces.new((a[k], b[k], b[k2], a[k2]))


def dust_devil():
    clear()
    tones = [toon("DustLight", (241, 228, 200)), toon("DustMid", (220, 190, 140)), toon("DustDark", (178, 134, 88))]
    rock = toon("Debris", (138, 90, 54))
    objs = []
    whirls = 9
    for i in range(whirls):
        t = i / (whirls - 1)
        bm = bmesh.new()
        radius = 0.28 + 1.0 * t ** 1.15
        z = -1.25 + 2.7 * t
        ribbon(bm, radius, z, start=0.9 * i, sweep=math.radians(250 + 30 * (i % 2)),
               width=0.3 + 0.2 * t, thick=0.12 + 0.1 * t, wobble=0.04)
        objs.append(mesh_object(f"Whirl{i}", bm, tones[i % 3], smooth=True))
    # a few rocks caught in the wind
    for i, (a, r, z, s) in enumerate([(0.4, 1.25, 0.9, 0.13), (2.6, 1.05, 0.0, 0.1), (4.4, 0.8, -0.7, 0.09), (5.4, 1.4, 1.5, 0.11)]):
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=1, radius=s)
        for v in bm.verts:
            v.co += Vector((math.cos(a) * r, math.sin(a) * r, z))
        objs.append(mesh_object(f"Rock{i}", bm, rock))
    # the dust cloud it kicks up
    for i, (x, y, r) in enumerate([(-0.45, 0.1, 0.32), (0.4, 0.05, 0.36), (0.0, -0.25, 0.3), (0.05, 0.3, 0.28), (-0.8, -0.05, 0.2), (0.82, -0.1, 0.22)]):
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=2, radius=r)
        for v in bm.verts:
            v.co.z *= 0.7
            v.co += Vector((x, y, -1.45))
        objs.append(mesh_object(f"Cloud{i}", bm, tones[i % 2], smooth=True))
    normalise(objs, yaw=0, pitch=0)
    for o in objs:
        outline(o)
    return objs


setup_scene()
rgb = lambda r, g, b: (r, g, b)
SUBJECTS = {
    # Tables/Looks.luau colours
    "hat": lambda: gear(["Hat", "HatBand"], {"Hat": rgb(176, 138, 92), "HatBand": rgb(70, 44, 30)}, yaw=25, pitch=-12),
    "boots": lambda: gear(["BootShaft", "BootSole", "BootTrim", "BootVamp", "Spur"],
                          {"BootVamp": rgb(66, 40, 26), "BootSole": rgb(30, 22, 17), "BootShaft": rgb(66, 40, 26),
                           "BootTrim": rgb(42, 27, 19), "Spur": rgb(176, 180, 188)}, yaw=float(os.environ.get("BOOT_YAW", "-90")), pitch=float(os.environ.get("BOOT_PITCH", "14")), shine=("Spur",), lift=1.7),
    "shard": shard,
    # the Legendary shotgun (tools/vfx/legendary_props.py export); pass its path as SHOTGUN
    "shotgun": lambda: glb(os.environ["SHOTGUN"], {"gold": rgb(201, 162, 75), "iron": rgb(78, 80, 90), "wood": rgb(150, 96, 56)},
                           yaw=120, pitch=0, shine=("gold", "iron")),
    "dustdevil": dust_devil,
}
only = args[2:] or list(SUBJECTS)
for name in only:
    objs = SUBJECTS[name]()
    camera_and_light(objs, name)
    render(name)
