"""Preview renders of the town NPCs on R6 bodies: the drawn outfit (outfits.py)
on the five R6 blocks exactly as the classic template maps it, the classic
head with its face (faces.py), and the 3D pieces on top (the player gear set
fitted to R6, plus props.py). For the review page only; nothing here goes in
game as is.

What the preview copies from Roblox:
  Clothing  transparent pixels show the part's own colour (BodyColors =
            the skin); the Shirt lies over the Pants on the torso
  Head      the classic head mesh (a lathe: cylinder R 0.6012, edges rounded
            on arcs of R/2), the face front-projected over its front
  Joints    R6 shoulders turn about x through y 3.5, hips through y 2

R6 frames for the player gear (Tables.GearMesh is built for R15 parts):
  head      top of the head, scaled evenly by its width (1.198 / 1.161)
  foot      bottom of each leg; the R6 leg's 1x1 footprint matches the R15 foot
  lowerLeg  0.312 up each leg (the R15 foot's height); the shaft's height is
            scaled by BOOT_SHAFT_Y so the boot stops near the R6 knee, as the
            drawn boot does
  waist     0.16 above the torso's bottom, so the gun belt covers the drawn one
  hip       the leg's top front-outer corner, as gear.py's preview

Run (Blender 5.1, headless, from the repo root; outfits.py and faces.py first):
  blender -b --factory-startup --python tools/npcs/preview.py -- <outdir> [views=hero,turn,compare,crowd,lineup,town]
"""
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(REPO, "tools", "monsters"))

import bmesh  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import loftkit as lk  # noqa: E402
import props  # noqa: E402
import roster as R  # noqa: E402
import template as T  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = os.path.abspath(ARGS[0]) if ARGS else os.path.join(HERE, "out")
VIEWS = next((a.split("=", 1)[1].split(",") for a in ARGS[1:] if a.startswith("views=")),
             ["hero", "turn", "compare", "crowd", "lineup", "town"])
SAMPLES = 64

ART = os.path.join(REPO, "art", "npcs")
GEAR_GLB = os.path.join(REPO, "art", "gear", "Gear.glb")

# ---------------------------------------------------------------- R6 layout (Roblox axes, feet on y = 0)
HEAD_CENTRE = (0.0, 4.5, 0.0)
HEAD_R = props.CLASSIC_HEAD_R
HEAD_WIDTH = 2 * 0.5989
FACE_SPAN = 1.2  # the face picture covers this square on the front of the head
SHOULDER_Y, HIP_Y = 3.5, 2.0

# GearMesh frames (R15 reference sizes) and their R6 fits.
GEAR_REF = {"head": (1.159, 1.182, 1.161), "foot": (1.009, 0.312, 1.001), "lowerLeg": (0.993, 1.301, 0.973),
            "waist": (1.991, 0.401, 1.004)}
GEAR_AT = {  # Tables.GearMesh pieces: frame and box centre in it
    "Hat": ("head", (0, -0.0717, 0)), "HatBand": ("head", (0, -0.325, 0)),
    "BootVamp": ("foot", (0, 0.375, -0.1225)), "BootSole": ("foot", (0, 0.015, -0.1275)),
    "Spur": ("foot", (0, 0.21, 0.5666)), "BootShaft": ("lowerLeg", (0, 0.475, 0.0009)),
    "BootTrim": ("lowerLeg", (0, 0.865, 0.0009)), "GunBelt": ("waist", (0, 0.06, 0)),
    "Buckle": ("waist", (0, 0.06, -0.5815)), "HolsterRight": ("hip", (0.125, -0.435, -0.13)),
    "HolsterLeft": ("hip", (0.125, -0.435, 0.13)),
}
HOLSTER_SIDE = {"HolsterRight": (1, "RightLeg"), "HolsterLeft": (-1, "LeftLeg")}
BOOT_SHAFT_Y = 0.68
FOOT_HEIGHT = 0.312
WAIST_Y = 2.16
HOLSTER_CANT = 22  # Tables.GearMesh holster.cant
HOLSTER_GUN = (0.15, 0.05, 0.0)  # Tables.GearMesh holster.gun
# The holstered revolver is a preview stand-in shaped like the Peacekeeper; in
# game the holster carries whatever GunProp builds. Grip space, like GunProp:
# y up the grip, -z toward the muzzle.
GUN_WOOD = (96, 58, 36)
GUN_STEEL = (64, 66, 74)
# Where the NPC-only props ride: their frame's origin and the part they move with.
HEAD_TOP = (HEAD_CENTRE[0], HEAD_CENTRE[1] + HEAD_R, HEAD_CENTRE[2])
PROP_RIDES = {
    "bowler": (HEAD_TOP, "Head"),
    "flat_hat": (HEAD_TOP, "Head"),
    "straw_hat": (HEAD_TOP, "Head"),
    "eyeshade": (HEAD_TOP, "Head"),
    "sunbonnet": (HEAD_TOP, "Head"),
    "mask": (HEAD_TOP, "Head"),
    "arm_bandana": ((0.0, 0.0, 0.0), "LeftArm"),  # built in the body's own frame
    "bible": ((0.0, 0.0, 0.0), "LeftArm"),
    "shotgun": ((0.0, 0.0, 0.0), "Torso"),
    "conductor_cap": (HEAD_TOP, "Head"),
    "headband": (HEAD_TOP, "Head"),
    "scout_hair": (HEAD_TOP, "Head"),
    "weaver_hair": (HEAD_TOP, "Head"),
    "lariat": ((0.0, 0.0, 0.0), "LeftLeg"),
    "goggles": (HEAD_TOP, "Head"),
    "miner_candle": (HEAD_TOP, "Head"),
    "pickaxe": ((0.0, 0.0, 0.0), "Torso"),
    "hammer": ((-0.6, 1.84, -0.58), "LeftLeg"),  # on the apron's loop over the left thigh
    "towel": ((0.0, 0.0, 0.0), "Torso"),  # built in the body's own frame
    "top_hat": (HEAD_TOP, "Head"),
    "weeper": (HEAD_TOP, "Head"),
    "kepi": (HEAD_TOP, "Head"),
    "sombrero": (HEAD_TOP, "Head"),
    "fur_cap": (HEAD_TOP, "Head"),
    "knit_cap": (HEAD_TOP, "Head"),
    "newsboy_cap": (HEAD_TOP, "Head"),
    "doctor_bag": ((0.0, 0.0, 0.0), "LeftArm"),  # the held and slung tools are built in the body's own frame
    "axe": ((0.0, 0.0, 0.0), "Torso"),
    "shovel": ((0.0, 0.0, 0.0), "Torso"),
    "gold_pan": ((0.0, 0.0, 0.0), "LeftArm"),
    "camera": ((0.0, 0.0, 0.0), "RightArm"),
    "news_bag": ((0.0, 0.0, 0.0), "Torso"),
    "ladle": ((0.0, 0.0, 0.0), "RightArm"),
}

TO_B = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0)))  # Roblox <-> Blender axes (its own inverse)
HIP_AXES = Matrix(((0, 0, 1), (0, 1, 0), (-1, 0, 0)))  # columns: hip x, y, z in body space


def B(p):
    return lk.to_blender(p)


def srgb(c, a=1.0):
    return (c[0] / 255, c[1] / 255, c[2] / 255, a)


def lin(c):
    """sRGB 0..255 -> linear, for shader colours."""
    def f(v):
        v /= 255
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return (f(c[0]), f(c[1]), f(c[2]), 1.0)


def scale_b(s):
    """A Roblox-axes scale as a Blender matrix."""
    return Matrix.Diagonal((s[0], s[2], s[1], 1.0))


def rot_x(deg):
    """A turn about Roblox +x (R6 shoulders and hips)."""
    return Matrix.Rotation(math.radians(deg), 4, Vector((-1, 0, 0)))


def rot_y(deg):
    return Matrix.Rotation(math.radians(deg), 4, Vector((0, 0, 1)))


# ---------------------------------------------------------------- scene
def setup_scene():
    sc = lk.reset_scene()
    sc.render.engine = "CYCLES"
    sc.cycles.samples = SAMPLES
    sc.cycles.use_denoising = True
    sc.view_settings.view_transform = "Standard"
    sc.render.film_transparent = False
    device = "CPU"
    prefs = bpy.context.preferences.addons["cycles"].preferences
    for kind in ("OPTIX", "CUDA", "HIP"):
        try:
            prefs.compute_device_type = kind
        except TypeError:
            continue
        prefs.get_devices()
        if any(d.type == kind for d in prefs.devices):
            for d in prefs.devices:
                d.use = d.type == kind
            sc.cycles.device = "GPU"
            device = kind
            break
    print("render device:", device)

    world = sc.world
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs["Color"].default_value = lin((150, 176, 206))
    bg.inputs["Strength"].default_value = 0.85
    sun_data = bpy.data.lights.new("Sun", "SUN")
    sun_data.energy = 3.2
    sun_data.angle = math.radians(2.5)
    sun_data.color = (1.0, 0.94, 0.84)
    sun = bpy.data.objects.new("Sun", sun_data)
    sc.collection.objects.link(sun)
    to_sun = B((0.5, 0.95, -0.75)).normalized()
    sun.rotation_mode = "QUATERNION"
    sun.rotation_quaternion = to_sun.to_track_quat("Z", "Y")

    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=400)
    me = bpy.data.meshes.new("Ground")
    bm.to_mesh(me)
    bm.free()
    ground = bpy.data.objects.new("Ground", me)
    ground.data.materials.append(flat_material("Sand", (214, 184, 140), rough=1.0))
    sc.collection.objects.link(ground)
    return sc


MATERIALS = {}


def flat_material(name, colour, rough=0.9, metal=0.0):
    if name in MATERIALS:
        return MATERIALS[name]
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = lin(colour)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    MATERIALS[name] = mat
    return mat


def object_colour_material(name, rough=0.95, metal=0.0):
    """Base colour from each object's colour, like a Roblox part's Color (obj.color is sRGB)."""
    if name in MATERIALS:
        return MATERIALS[name]
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    info = nt.nodes.new("ShaderNodeObjectInfo")
    gamma = nt.nodes.new("ShaderNodeGamma")
    gamma.inputs["Gamma"].default_value = 2.2
    nt.links.new(info.outputs["Color"], gamma.inputs["Color"])
    nt.links.new(gamma.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    MATERIALS[name] = mat
    return mat


def image_material(name, image, rough=0.9):
    if name in MATERIALS:
        return MATERIALS[name]
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = image
    tex.interpolation = "Linear"
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = rough
    MATERIALS[name] = mat
    return mat


# ---------------------------------------------------------------- clothing images
def load_rgba(path):
    img = bpy.data.images.load(path, check_existing=True)
    w, h = img.size
    px = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    return px.reshape(h, w, 4)  # rows bottom-up, as Blender stores them


def over(dst, src):
    a = src[..., 3:4]
    dst[..., :3] = src[..., :3] * a + dst[..., :3] * (1 - a)


def torso_rows_cols():
    """The torso block of the template (every torso face), in bottom-up rows."""
    w, h = T.CANVAS
    xs = [r[0] for r in T.TORSO.values()] + [r[0] + r[2] for r in T.TORSO.values()]
    ys = [r[1] for r in T.TORSO.values()] + [r[1] + r[3] for r in T.TORSO.values()]
    return slice(h - max(ys), h - min(ys)), slice(min(xs), max(xs))


IMAGES = {}


def dressed_images(outfit, skin):
    """The body as Roblox composites it: skin, then the Pants (torso part under
    the shirt), then the Shirt. Returns (torso and arms image, legs image)."""
    key = (outfit, skin)
    if key in IMAGES:
        return IMAGES[key]
    shirt = load_rgba(os.path.join(ART, "outfits", f"{outfit}_shirt.png"))
    pants = load_rgba(os.path.join(ART, "outfits", f"{outfit}_pants.png"))
    h, w = shirt.shape[:2]
    base = np.ones((h, w, 4), dtype=np.float32)
    base[..., :3] = np.array(R.SKINS[skin], dtype=np.float32) / 255
    upper, lower = base.copy(), base.copy()
    rows, cols = torso_rows_cols()
    over(upper[rows, cols], pants[rows, cols])
    over(upper, shirt)
    over(lower, pants)
    out = []
    for tag, arr in (("upper", upper), ("lower", lower)):
        img = bpy.data.images.new(f"{outfit}_{skin}_{tag}", w, h, alpha=False)
        img.pixels.foreach_set(arr.ravel())
        img.pack()
        out.append(img)
    IMAGES[key] = tuple(out)
    return IMAGES[key]


# ---------------------------------------------------------------- body
def link(obj, coll):
    coll.objects.link(obj)
    return obj


def block(part, image, pivot, coll):
    """One R6 block with the template's UVs, its origin on its joint."""
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UV")
    for side in part.rects:
        quad, uvs = T.uv_quad(part, side)
        # The quad runs clockwise as seen from outside; reversed, its normal points out.
        order = (0, 3, 2, 1)
        verts = [bm.verts.new(B(tuple(quad[i] - np.array(pivot)))) for i in order]
        f = bm.faces.new(verts)
        for loop, i in zip(f.loops, order):
            loop[uv].uv = uvs[i]
    me = bpy.data.meshes.new(part.name)
    bm.to_mesh(me)
    bm.free()
    obj = link(bpy.data.objects.new(part.name, me), coll)
    obj.data.materials.append(image_material(image.name, image))
    obj.location = B(pivot)
    return obj


def classic_head_mesh(name):
    """The classic head: a lathe, cylinder radius R with its edges rounded on arcs of R/2."""
    r = HEAD_R
    profile = [(0.0, -r), (r / 2, -r)]
    for k in range(1, 5):
        a = -math.pi / 2 + k * math.pi / 8
        profile.append((r / 2 + r / 2 * math.cos(a), -r / 2 + r / 2 * math.sin(a)))
    profile.append((r, r / 2))
    for k in range(1, 5):
        a = k * math.pi / 8
        profile.append((r / 2 + r / 2 * math.cos(a), r / 2 + r / 2 * math.sin(a)))
    profile.append((0.0, r))
    bm = bmesh.new()
    props.lathe(bm, profile, segments=36)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    uv = bm.loops.layers.uv.new("UV")
    for f in bm.faces:
        front = (TO_B @ f.normal).z < -0.05  # faces turned toward -z (Roblox)
        for loop in f.loops:
            p = TO_B @ loop.vert.co
            loop[uv].uv = (0.5 - p.x / FACE_SPAN, 0.5 + p.y / FACE_SPAN) if front else (-1.0, -1.0)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for poly in me.polygons:
        poly.use_smooth = True
    return me


def head_material(face, skin):
    name = f"Head_{face}_{skin}"
    if name in MATERIALS:
        return MATERIALS[name]
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(os.path.join(ART, "faces", f"{face}.png"), check_existing=True)
    tex.extension = "CLIP"
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.inputs["A"].default_value = lin(R.SKINS[skin])
    nt.links.new(tex.outputs["Alpha"], mix.inputs["Factor"])
    nt.links.new(tex.outputs["Color"], mix.inputs["B"])
    nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.75
    MATERIALS[name] = mat
    return mat


# ---------------------------------------------------------------- gear
GEAR = {}


def load_gear():
    """The player gear meshes, each re-centred on its box (Roblox centres a MeshPart on its box)."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=GEAR_GLB)
    for obj in set(bpy.data.objects) - before:
        if obj.type != "MESH":
            continue
        obj.data.transform(obj.matrix_world)
        xs = [v.co for v in obj.data.vertices]
        mid = (Vector((min(v.x for v in xs), min(v.y for v in xs), min(v.z for v in xs))) +
               Vector((max(v.x for v in xs), max(v.y for v in xs), max(v.z for v in xs)))) / 2
        obj.data.transform(Matrix.Translation(-mid))
        obj.data.use_fake_user = True  # outlives the imported object, removed below
        GEAR[obj.name.split(".")[0]] = obj.data
    for obj in set(bpy.data.objects) - before:
        bpy.data.objects.remove(obj)


def hip_matrix(side_sign, leg_centre):
    origin = Vector(leg_centre) + Vector((side_sign * 0.5, 1.0, -0.5))
    cant = Matrix.Rotation(math.radians(-side_sign * HOLSTER_CANT), 3, "X")
    return Matrix.Translation(B(origin)) @ (TO_B @ HIP_AXES @ cant @ TO_B).to_4x4()


def frame_matrix(frame, leg_x=0.5):
    """A gear frame on the R6 body: origin and scale."""
    if frame == "head":
        s = HEAD_WIDTH / GEAR_REF["head"][2]
        top = (HEAD_CENTRE[0], HEAD_CENTRE[1] + HEAD_R, HEAD_CENTRE[2])
        return Matrix.Translation(B(top)) @ scale_b((s, s, s))
    if frame == "foot":
        sx, sz = 1 / GEAR_REF["foot"][0], 1 / GEAR_REF["foot"][2]
        return Matrix.Translation(B((leg_x, 0, 0))) @ scale_b((sx, (sx + sz) / 2, sz))
    if frame == "lowerLeg":
        ref = GEAR_REF["lowerLeg"]
        return Matrix.Translation(B((leg_x, FOOT_HEIGHT, 0))) @ scale_b((1 / ref[0], BOOT_SHAFT_Y, 1 / ref[2]))
    if frame == "waist":
        ref = GEAR_REF["waist"]
        sx, sz = 2 / ref[0], 1 / ref[2]
        return Matrix.Translation(B((0, WAIST_Y, 0))) @ scale_b((sx, (sx + sz) / 2, sz))
    raise ValueError(f"no R6 fit for frame {frame!r}")


def piece_obj(name, mesh, colour, coll, mat):
    obj = link(bpy.data.objects.new(name, mesh), coll)
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    obj.color = srgb(colour)
    return obj


def _revolver_wood(bm):
    path = [(0, 0.1, 0.02), (0, -0.05, 0.07), (0, -0.2, 0.13), (0, -0.33, 0.17), (0, -0.42, 0.19)]
    props.tube(bm, path, 0.085, lambda t: 0.075 + 0.02 * t)


def _revolver_steel(bm):
    props.box(bm, (0, 0.24, -0.06), (0.17, 0.26, 0.38))           # frame
    props.cylinder(bm, (0, 0.3, -0.27), (0, 0.3, 0.03), 0.135, 12)  # cylinder, faceted like its flutes
    props.cylinder(bm, (0, 0.37, -0.27), (0, 0.37, -1.15), 0.05)    # barrel, inside the holster
    props.box(bm, (0, 0.44, 0.13), (0.05, 0.12, 0.1))              # hammer spur
    props.tube(bm, [(0, 0.12, -0.12), (0, 0.03, -0.1), (0, 0.0, -0.02), (0, 0.04, 0.05), (0, 0.12, 0.06)],
               0.022, lambda t: 0.018, segments=8)                  # trigger guard
    props.box(bm, (0, 0.09, -0.01), (0.03, 0.09, 0.03))            # trigger


def revolver(side_sign, coll, hm):
    """The holstered revolver: built in grip space, moved into the hip frame the
    way Tables.GearMesh holster.gun says, then onto the holster's frame."""
    def gun_to_hip(p):
        gx, gy, gz = HOLSTER_GUN
        return Vector((gx + side_sign * p[0], gy + p[2], -side_sign * p[1]))
    objs = []
    for name, build, colour, mat in (
            ("RevolverGrip", _revolver_wood, GUN_WOOD, object_colour_material("Matte")),
            ("RevolverSteel", _revolver_steel, GUN_STEEL, object_colour_material("Gunmetal", rough=0.4, metal=0.7))):
        bm = bmesh.new()
        build(bm)
        for v in bm.verts:
            v.co = B(gun_to_hip(TO_B @ v.co))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        me = bpy.data.meshes.new(name)
        bm.to_mesh(me)
        bm.free()
        obj = piece_obj(name, me, colour, coll, mat)
        obj.matrix_world = hm
        objs.append(obj)
    return objs


def wear_gear(npc, parts, coll):
    """Fit every 3D piece the NPC wears and hang it on the part it rides."""
    matte = object_colour_material("Matte")
    for set_name in npc.sets:
        slots = R.SETS[set_name]
        if set_name in props.BUILDERS:
            objs = props.build(set_name)
            for name, obj in objs.items():
                link(obj, coll)
                obj.data.materials.append(matte)
                obj.color = srgb(npc.colour(slots[name]))
                origin, rider = PROP_RIDES[set_name]
                obj.matrix_world = Matrix.Translation(B(origin))
                obj.parent = parts[rider]
                obj.matrix_parent_inverse = parts[rider].matrix_world.inverted()
            continue
        for name, slot in slots.items():
            frame, at = GEAR_AT[name]
            legs = (("RightLeg", 0.5), ("LeftLeg", -0.5)) if frame in ("foot", "lowerLeg") else ((None, 0.5),)
            for leg, leg_x in legs:
                obj = piece_obj(name, GEAR[name], npc.colour(slot), coll, matte)
                if frame == "hip":
                    side, rider_leg = HOLSTER_SIDE[name]
                    hm = hip_matrix(side, (0.5 * side, 1.0, 0.0))
                    obj.matrix_world = hm @ Matrix.Translation(B(at))
                    for o in [obj] + revolver(side, coll, hm):
                        o.parent = parts[rider_leg]
                        o.matrix_parent_inverse = parts[rider_leg].matrix_world.inverted()
                    continue
                fm = frame_matrix(frame, leg_x)
                obj.matrix_world = fm @ Matrix.Translation(B(at))
                rider = parts[leg] if leg else parts["Torso"]
                obj.parent = rider
                obj.matrix_parent_inverse = rider.matrix_world.inverted()
    if npc.hair:
        wear_hair(npc, parts["Head"], coll)


def wear_hair(npc, head, coll):
    """The NPC's hair from the kit, trimmed to fit under whatever it wears on its head.
    A little glossier than the matte gear, as polished hair is."""
    sheen = object_colour_material("HairSheen", rough=0.55)
    covers = [props.HAIR_COVERS[s] for s in npc.sets if s in props.HAIR_COVERS]
    for name, obj in props.hair(npc.hair.style, covers).items():
        link(obj, coll)
        obj.data.materials.append(sheen)
        obj.color = srgb(npc.hair_colour(name))
        obj.matrix_world = Matrix.Translation(B(HEAD_TOP))
        obj.parent = head
        obj.matrix_parent_inverse = head.matrix_world.inverted()


# ---------------------------------------------------------------- one NPC
PIVOTS = {"Torso": T.TORSO_CENTRE, "RightArm": (1.5, SHOULDER_Y, 0.0), "LeftArm": (-1.5, SHOULDER_Y, 0.0),
          "RightLeg": (0.5, HIP_Y, 0.0), "LeftLeg": (-0.5, HIP_Y, 0.0)}


def build_npc(key, at, yaw, coll, gear=True, pose=None):
    """An NPC standing at `at` (Roblox axes), turned `yaw` degrees; pose =
    {part: degrees about x} for the arms and legs (positive swings forward)."""
    npc = R.NPCS[key]
    upper, lower = dressed_images(npc.outfit, npc.skin)
    root = link(bpy.data.objects.new(f"NPC_{key}", None), coll)
    parts = {}
    for part in T.PARTS:
        img = upper if part.sheet == "shirt" else lower
        parts[part.name] = block(part, img, PIVOTS[part.name], coll)
    head = link(bpy.data.objects.new("Head", classic_head_mesh("Head")), coll)
    head.data.materials.append(head_material(npc.face, npc.skin))
    head.location = B(HEAD_CENTRE)
    parts["Head"] = head
    bpy.context.view_layer.update()
    if gear:
        wear_gear(npc, parts, coll)
    for obj in parts.values():
        obj.parent = root
    for name, deg in (pose or {}).items():
        parts[name].matrix_basis = Matrix.Translation(B(PIVOTS[name])) @ rot_x(deg)
    root.matrix_world = Matrix.Translation(B(at)) @ rot_y(yaw)
    return root


# ---------------------------------------------------------------- views
def render(name, coll, cam_at, look_at, lens, size):
    sc = bpy.context.scene
    sc.render.resolution_x, sc.render.resolution_y = size
    sc.camera = lk.camera(f"Cam_{name}", cam_at, look_at, lens)
    sc.render.filepath = os.path.join(OUT, f"{name}.png")
    bpy.ops.render.render(write_still=True)
    coll.hide_render = True
    print("rendered", sc.render.filepath)


def new_collection(name):
    coll = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(coll)
    return coll


WALK = {"RightLeg": 18, "LeftLeg": -18, "RightArm": -14, "LeftArm": 14}


def view_hero():
    coll = new_collection("hero")
    build_npc("drover", (1.7, 0, 0), 18, coll)
    build_npc("gunsmith", (-1.7, 0, 0.3), -18, coll)
    render("hero", coll, (0.8, 3.9, -16.5), (0, 2.75, 0), 50, (1600, 1000))


def view_turn(key):
    coll = new_collection(f"turn_{key}")
    for i, yaw in enumerate((0, 40, 90, 180)):
        build_npc(key, (4.8 - 3.2 * i, 0, 0), yaw, coll)
    render(f"turn_{key}", coll, (0, 3.0, -20), (0, 2.75, 0), 50, (1800, 820))


def view_compare():
    coll = new_collection("compare")
    build_npc("drover", (1.6, 0, 0), 12, coll, gear=True)
    build_npc("drover", (-1.6, 0, 0), 12, coll, gear=False)
    render("compare", coll, (0, 3.6, -15.5), (0, 2.75, 0), 50, (1400, 1000))


CROWD = [  # (npc, position, yaw, pose)
    ("drover", (-9, 0, 4), 20, WALK),
    ("trailhand", (-4.5, 0, -2), -30, None),
    ("gunsmith", (0.5, 0, 6), 0, None),
    ("wrangler", (5, 0, 1), 160, {k: -v for k, v in WALK.items()}),
    ("duster", (10, 0, 7), -60, WALK),
    ("gunsmith_b", (-13, 0, 10), 35, None),
    ("drover_kid", (13.5, 0, -1), -110, None),
    ("trail_old", (-1.5, 0, -5), 70, WALK),
]


def view_crowd(gear):
    tag = "crowd_full" if gear else "crowd_drawn"
    coll = new_collection(tag)
    for key, at, yaw, pose in CROWD:
        build_npc(key, at, yaw, coll, gear=gear, pose=pose)
    render(tag, coll, (0, 10, -46), (0, 2.2, 3), 50, (1600, 900))


TOWN_ROLES = ("sheriff", "clerk", "saddler", "farmer", "bartender")
LINEUP_GAP = 4.6  # R6 arms span 4 studs


BANDITS = ("bandit", "bandit_b", "bandit_c")
OUTLAWS = BANDITS + ("gunslinger", "gunslinger_b", "gangster", "gangster_b")
WOMEN = ("waitress", "waitress_b", "pioneer", "pioneer_b", "teacher", "cowgirl")
FRONTIER = ("preacher", "deputy", "conductor", "scout", "weaver")
WORKERS = ("horse_breaker", "forge_smith", "miner")
# The trades batch (2026-12-05), five or six to a lineup so each figure stays sharp.
TRADES_GROUPS = {
    "shops": ("doctor", "banker", "tailor", "stable_master", "hotel_clerk"),
    "trades": ("assayer", "trapper", "fence", "stage_driver", "undertaker"),
    "outposts": ("gravedigger", "trooper", "officer", "padre", "vaquero", "lumberjack"),
    "boomtowns": ("prospector", "card_sharp", "piano_player", "newsboy", "photographer", "rail_worker"),
    "caravan": ("wagon_master", "cook", "gang_leader", "rustler", "claim_jumper", "train_robber"),
}
LINEUP_DISTANCE = 31  # camera distance for five NPCs; more NPCs pull it back in proportion


def view_lineup(tag, roles, turns=(("front", 0), ("back", 180))):
    """NPCs side by side, once per turn (front, back, three-quarters)."""
    n = len(roles)
    dist = LINEUP_DISTANCE * max(1.0, n / 5)
    width = round(2400 * max(1.0, n / 5) ** 0.5 / 100) * 100
    for name, yaw in turns:
        coll = new_collection(f"{tag}_{name}")
        for i, key in enumerate(roles):
            build_npc(key, (LINEUP_GAP * ((n - 1) / 2 - i), 0, 0), yaw, coll)
        render(f"{tag}_{name}", coll, (0, 3.2, -dist), (0, 2.8, 0), 50, (width, 1000))


TOWN = [  # (npc, position, yaw, pose)
    ("sheriff", (-1, 0, -3), 10, None),
    ("bartender", (-10, 0, 6), 30, None),
    ("clerk", (7, 0, 7), -25, None),
    ("farmer", (12, 0, -1), -70, WALK),
    ("saddler_b", (-14, 0, -2), 60, None),
    ("drover", (3.5, 0, 2), 160, {k: -v for k, v in WALK.items()}),
    ("gunsmith", (-5, 0, 10), 15, None),
    ("farmer_b", (-6, 0, 1), 120, WALK),
    ("clerk_b", (15, 0, 9), -40, None),
    ("sheriff_b", (9, 0, -6), -15, WALK),
    ("bartender_b", (-15, 0, 11), 50, None),
    ("saddler", (1, 0, 12), 0, None),
]


TRADES_TOWN = [  # the trades batch mingling in the street
    ("gang_leader", (-1, 0, -3), 10, None),
    ("trooper", (-10, 0, 6), 30, None),
    ("vaquero", (7, 0, 7), -25, None),
    ("prospector", (12, 0, -1), -70, WALK),
    ("undertaker", (-14, 0, -2), 60, None),
    ("newsboy", (3.5, 0, 2), 160, {k: -v for k, v in WALK.items()}),
    ("banker", (-5, 0, 10), 15, None),
    ("lumberjack", (-6, 0, 1), 120, WALK),
    ("photographer", (15, 0, 9), -40, None),
    ("doctor", (9, 0, -6), -15, WALK),
    ("cook", (-15, 0, 11), 50, None),
    ("trapper", (1, 0, 12), 0, None),
]


def view_town(tag, cast):
    coll = new_collection(tag)
    for key, at, yaw, pose in cast:
        build_npc(key, at, yaw, coll, pose=pose)
    render(tag, coll, (0, 11, -50), (0, 2.2, 3), 50, (1800, 1000))


def view_closeup(tag, roles, turns):
    """Heads and shoulders up close, for hair and hats."""
    n = len(roles)
    for name, yaw in turns:
        coll = new_collection(f"{tag}_{name}")
        for i, key in enumerate(roles):
            build_npc(key, (LINEUP_GAP * ((n - 1) / 2 - i), 0, 0), yaw, coll)
        render(f"{tag}_{name}", coll, (0, 4.9, -7.5), (0, 4.4, 0), 40, (1600, 900))


# Head and shoulders, two at a time: every hair style bare, and under each kind of hat.
HAIR_HEADS = {
    "heads_a": ("clerk", "bartender"),  # side part, centre part
    "heads_b": ("card_sharp", "padre"),  # slicked back, receding
    "heads_c": ("waitress", "photographer"),  # bun, braid
    "heads_d": ("forge_smith", "newsboy"),  # close crop, messy under a cap
    "heads_e": ("drover", "prospector"),  # shaggy and wild under hats
    "heads_f": ("trapper", "lumberjack"),  # under a fur cap and a knit cap
    "heads_g": ("pioneer", "cowgirl"),  # under a sunbonnet, a braid under a hat
    "heads_h": ("doctor", "trooper"),  # short under a bowler, crop under a kepi
}
HEAD_GAP = 4.6  # R6 arms span 4 studs


def view_heads(tag, roles, turns, look_y=4.3, lens=50):
    """Two or so NPCs side by side, framed close on the heads (look_y) or wherever asked."""
    n = len(roles)
    dist = HEAD_GAP * n * lens / 36 * 0.75  # the pair fills the frame's width, outer shoulders cropped
    for name, yaw in turns:
        coll = new_collection(f"{tag}_{name}")
        for i, key in enumerate(roles):
            build_npc(key, (HEAD_GAP * ((n - 1) / 2 - i), 0, 0), yaw, coll)
        render(f"{tag}_{name}", coll, (0, look_y + 0.4, -dist), (0, look_y, 0), lens, (1600, 760))


def main():
    os.makedirs(OUT, exist_ok=True)
    setup_scene()
    load_gear()
    if "hero" in VIEWS:
        view_hero()
    if "turn" in VIEWS:
        view_turn("drover")
        view_turn("gunsmith")
    if "compare" in VIEWS:
        view_compare()
    if "crowd" in VIEWS:
        view_crowd(True)
        view_crowd(False)
    if "lineup" in VIEWS:
        view_lineup("lineup", TOWN_ROLES, (("front", 0), ("back", 180), ("34", 35)))
    if "outlaws" in VIEWS:
        view_lineup("outlaws", OUTLAWS)
    if "bandits" in VIEWS:  # the three bandanas from the angles that show the mask wrapping round
        view_lineup("bandits", BANDITS, (("front", 0), ("34", 40), ("side", 90), ("back", 180)))
    if "women" in VIEWS:
        view_lineup("women", WOMEN)
    if "frontier" in VIEWS:
        view_lineup("frontier", FRONTIER, (("front", 0), ("34", 35), ("back", 180)))
    if "workers" in VIEWS:
        view_lineup("workers", WORKERS, (("front", 0), ("34", 35), ("back", 180)))
    for tag, roles in TRADES_GROUPS.items():
        if tag in VIEWS:
            view_lineup(tag, roles, (("front", 0), ("34", 35), ("back", 180)))
    for tag, roles in HAIR_HEADS.items():
        if tag in VIEWS:
            view_heads(tag, roles, (("front", 20), ("back", 160)))
    if "kit_close" in VIEWS:  # the newsboy's bag and the photographer's camera
        view_heads("kit_close", ("newsboy", "photographer"), (("34", 40), ("side", 75)), look_y=2.1, lens=30)
    if "native_hair" in VIEWS:
        view_closeup("native_hair", ("scout", "weaver"), (("front", 25), ("back", 155)))
    if "town" in VIEWS:
        view_town("town", TOWN)
    if "trades_town" in VIEWS:
        view_town("trades_town", TRADES_TOWN)


main()
