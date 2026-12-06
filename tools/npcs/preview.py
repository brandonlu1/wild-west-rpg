"""Preview renders of the town NPCs on R6 bodies: the drawn outfit (outfits.py)
on the five R6 blocks exactly as the classic template maps it, the classic
head with its face (faces.py), and the 3D pieces on top, placed by r6fit.py
exactly as the game's export (export.py) places them. For the review page only.

What the preview copies from Roblox:
  Clothing  transparent pixels show the part's own colour (BodyColors =
            the skin); the Shirt lies over the Pants on the torso
  Head      the classic head mesh (a lathe: cylinder R 0.6012, edges rounded
            on arcs of R/2), the face front-projected over its front
  Joints    R6 shoulders turn about x through y 3.5, hips through y 2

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
import r6fit  # noqa: E402
import roster as R  # noqa: E402
from r6fit import B, HEAD_CENTRE, HEAD_R, HIP_Y, SHOULDER_Y, TO_B  # noqa: E402
import template as T  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = os.path.abspath(ARGS[0]) if ARGS else os.path.join(HERE, "out")
VIEWS = next((a.split("=", 1)[1].split(",") for a in ARGS[1:] if a.startswith("views=")),
             ["hero", "turn", "compare", "crowd", "lineup", "town"])
SAMPLES = 64

ART = os.path.join(REPO, "art", "npcs")
FACE_SPAN = 1.2  # the face picture covers this square on the front of the head


def srgb(c, a=1.0):
    return (c[0] / 255, c[1] / 255, c[2] / 255, a)


def lin(c):
    """sRGB 0..255 -> linear, for shader colours."""
    def f(v):
        v /= 255
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return (f(c[0]), f(c[1]), f(c[2]), 1.0)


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
FINISHES = {r6fit.MATTE: ("Matte", 0.95, 0.0), r6fit.METAL: ("Gunmetal", 0.4, 0.7), r6fit.SHEEN: ("HairSheen", 0.55, 0.0)}


def wear_gear(npc, parts, coll):
    """Every 3D piece the NPC wears, placed by r6fit (as the game places them) and hung on
    the part it moves with. Hair is a little glossier than the matte gear."""
    for piece in r6fit.npc_placements(npc):
        material, rough, metal = FINISHES[piece.finish]
        obj = link(bpy.data.objects.new(piece.name, piece.mesh), coll)
        obj.data.materials.clear()
        obj.data.materials.append(object_colour_material(material, rough, metal))
        obj.color = srgb(npc.hair.colour if piece.slot == "hair" else npc.colour(piece.slot))
        obj.matrix_world = piece.matrix
        rider = parts[piece.rider]
        obj.parent = rider
        obj.matrix_parent_inverse = rider.matrix_world.inverted()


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
    r6fit.load_gear()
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
