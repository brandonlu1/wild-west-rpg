"""Renders a sampled region of the live terrain (sample_region.py) with the review textures, mapped
the way Roblox terrain maps them: the top texture on flat ground, the side texture on steep faces,
both box-projected in world studs at each texture's studs-per-tile.

  blender.exe --background --factory-startup --python preview_scene.py -- <region.json> <textures dir> <out.png>
      <cam x,above,z> <look x,above,z> [quick] [sky=<painted sky png>] [models=<landforms json>]

Positions are Roblox world studs; "above" is studs over the terrain at that x, z. Blender gets (x, -z, y).
Grass stays Roblox's own: it is drawn as the manifest's flat stand-in colours, with blade geometry
near the camera standing in for Roblox's grass decoration. A region's "stones" are drawn as rocks.
models= lists models to stand on the terrain: rock-kit exports {"kind": "asset", "glb", "x", "z",
"yaw", "scale": [x, y, z]} or landforms.py shapes {"kind", "seed", "half", "height", "palette", "x", "z",
"yaw"}; either may carry "level_half": [hx, hz] to level the ground under it first.
"""
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector

ARGS = sys.argv[sys.argv.index("--") + 1:]
# absolute: Blender resolves relative image paths against the .blend, not the shell
REGION_PATH, TEX_DIR, OUT_PATH = Path(ARGS[0]).resolve(), Path(ARGS[1]).resolve(), str(Path(ARGS[2]).resolve())
CAM_SPEC = [float(v) for v in ARGS[3].split(",")]
LOOK_SPEC = [float(v) for v in ARGS[4].split(",")]
OPTIONS = {a.split("=", 1)[0]: a.split("=", 1)[1] for a in ARGS[5:] if "=" in a}
QUICK = "quick" in ARGS[5:]
SKY_IMAGE = Path(OPTIONS["sky"]).resolve() if "sky" in OPTIONS else None
MODELS = json.loads(Path(OPTIONS["models"]).read_text()) if "models" in OPTIONS else []
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))  # tools/terrain, for landforms

# Anime lighting; in game these map to Lighting + Atmosphere: a high warm sun with crisp shadows,
# shadows lifted by a bright cool ambient (Ambient/OutdoorAmbient), light warm haze far out.
SKY_HORIZON, SKY_ZENITH = "#d6ecf7", "#3f86d8"  # used when no painted sky is given
AMBIENT_RGB, AMBIENT_STRENGTH = "#b3c2d6", 1.25  # cool but not icy: a stronger blue turned pale ground to snow
HAZE_RGB = "#dfe8ec"
FOG_START, FOG_END, FOG_MAX = 900.0, 4200.0, 0.75  # studs; also hides the sampled region's edge
if "fog" in OPTIONS:  # fog=<start>,<end>: a high bird's-eye camera looks from much further away
    FOG_START, FOG_END = (float(v) for v in OPTIONS["fog"].split(","))
SUN_ELEVATION_DEG, SUN_TURN_DEG, SUN_ENERGY, SUN_COLOUR = 50, 35, 3.0, (1.0, 0.95, 0.86)  # turn: from behind the camera, to its left

ROBLOX_VERTICAL_FOV_DEG = 70  # default Camera.FieldOfView
SIDE_FROM, SIDE_TO = 0.55, 0.78  # normal.z where ground turns from side texture to top texture
GRASS_RADIUS = 120  # studs round the camera that get blades (render cost)
GRASS_DENSITY = 7.0  # blades per square stud of grass: Roblox's decoration grass is a dense, short carpet
GRASS_HEIGHT = (0.5, 1.0)  # studs
GRASS_HALF_WIDTH = 0.16  # studs at the base
GRASS_COLOURS = ("#5a6a2c", "#b9bd6a")  # blade base, blade tip
STONE_RGB = "#a39c91"
BLADE_MATERIALS = ("Grass", "LeafyGrass")  # Roblox grows its decoration grass blades on these
FIGURE_RGB = "#6f84b5"  # the blue scale dummy from earlier review renders
FALLBACK_RGB = "#ff00ff"  # a material with no texture shows magenta, so a gap is obvious
BLEND_RADIUS = 1  # samples; Roblox blends neighbouring voxel materials over about one voxel


def lin(hex_colour, alpha=1.0):
    h = hex_colour.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c) + (alpha,)


# ------------------------------------------------------------------ data
region = json.loads(REGION_PATH.read_text())
manifest = json.loads((TEX_DIR / "manifest.json").read_text())
n, size = region["n"], region["size"]
cx, cz = region["centre"]
step = size / n
heights = np.array(region["heights"], dtype=np.float32)  # [row j along z, column i along x]
# live samples carry Roblox's material names; the roads' textures ride on two unused built-ins
ROBLOX_TO_SLOT = {"Pavement": "DirtRoad", "Asphalt": "Hardpan"}  # tools/terrain/apply_ground_textures.luau SLOTS
mat_names = np.array([[ROBLOX_TO_SLOT.get(m, m) for m in row] for row in region["materials"]])
xs = cx - size / 2 + (np.arange(n) + 0.5) * step
zs = cz - size / 2 + (np.arange(n) + 0.5) * step
X, Z = np.meshgrid(xs, zs)

# What the generator would do under a model: no voxel mesa left beneath it. Flat out to
# LEVEL_INNER x the model's level_half, blending back to the old ground by LEVEL_OUTER.
LEVEL_INNER, LEVEL_OUTER = 1.05, 1.3
for spec in MODELS:
    if "level_half" in spec:
        lx, lz = spec["level_half"]
        d = np.sqrt(((X - spec["x"]) / lx) ** 2 + ((Z - spec["z"]) / lz) ** 2)
        base = float(heights[(d > LEVEL_OUTER) & (d < LEVEL_OUTER + 0.15)].min())
        t = np.clip((d - LEVEL_INNER) / (LEVEL_OUTER - LEVEL_INNER), 0, 1)
        heights = np.where(d < LEVEL_OUTER, base + (heights - base) * t * t * (3 - 2 * t), heights).astype(np.float32)
        spec["base"] = base


def ground_at(x, z):
    i = int(np.clip(round((x - (cx - size / 2)) / step - 0.5), 0, n - 1))
    j = int(np.clip(round((z - (cz - size / 2)) / step - 0.5), 0, n - 1))
    return float(heights[j, i])


def to_blender(x, above, z):
    return Vector((x, -z, ground_at(x, z) + above))


# ------------------------------------------------------------------ scene
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

verts = np.stack([X, -Z, heights], axis=-1).reshape(-1, 3)
I, J = np.meshgrid(np.arange(n - 1), np.arange(n - 1))
a = (J * n + I).ravel()
faces = np.stack([a, a + n, a + n + 1, a + 1], axis=1)  # counter-clockwise from above, so normals face up

mesh = bpy.data.meshes.new("Terrain")
mesh.from_pydata(verts.tolist(), [], faces.tolist())
terrain = bpy.data.objects.new("Terrain", mesh)
scene.collection.objects.link(terrain)
mesh.polygons.foreach_set("use_smooth", np.ones(len(faces), dtype=bool))

images = {}


def image(name, colour=True):
    key = (name, colour)
    if key not in images:
        img = bpy.data.images.load(str(TEX_DIR / f"{name}.png"))
        img.colorspace_settings.name = "sRGB" if colour else "Non-Color"
        images[key] = img
    return images[key]


def mix_socket(node, kind, which):
    return next(s for s in node.inputs if s.name == which and s.type == kind)


def fog_wrap(nt, surface_out):
    """Mixes a surface toward the horizon colour with distance from the camera."""
    nodes, links = nt.nodes, nt.links
    cam = nodes.new("ShaderNodeCameraData")
    fog = nodes.new("ShaderNodeMapRange")
    fog.inputs["From Min"].default_value, fog.inputs["From Max"].default_value = FOG_START, FOG_END
    fog.inputs["To Max"].default_value = FOG_MAX
    fog.clamp = True
    links.new(cam.outputs["View Distance"], fog.inputs["Value"])
    haze = nodes.new("ShaderNodeEmission")
    haze.inputs["Color"].default_value = lin(HAZE_RGB)
    mix = nodes.new("ShaderNodeMixShader")
    links.new(fog.outputs["Result"], mix.inputs["Fac"])
    links.new(surface_out, mix.inputs[1])
    links.new(haze.outputs["Emission"], mix.inputs[2])
    out = nodes.new("ShaderNodeOutputMaterial")
    links.new(mix.outputs["Shader"], out.inputs["Surface"])


def mix_socket_out(node, kind):
    return next(s for s in node.outputs if s.type == kind)


def land_material(land_names):
    """One shader for all land: each material's top/side pair weighted by its per-vertex share,
    so borders blend over about a voxel the way Roblox terrain does instead of stair-stepping."""
    m = bpy.data.materials.new("Land")
    m.use_nodes = True
    nt = m.node_tree
    nodes, links = nt.nodes, nt.links
    nodes.clear()
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.92
    coord = nodes.new("ShaderNodeTexCoord")
    geo = nodes.new("ShaderNodeNewGeometry")
    sep = nodes.new("ShaderNodeSeparateXYZ")
    links.new(geo.outputs["Normal"], sep.inputs["Vector"])
    top_share = nodes.new("ShaderNodeMapRange")
    top_share.inputs["From Min"].default_value, top_share.inputs["From Max"].default_value = SIDE_FROM, SIDE_TO
    links.new(sep.outputs["Z"], top_share.inputs["Value"])

    def projected(tex_name, colour):
        studs = manifest["textures"][tex_name]["studsPerTile"]
        mapping = nodes.new("ShaderNodeMapping")
        mapping.inputs["Scale"].default_value = (1 / studs,) * 3
        links.new(coord.outputs["Object"], mapping.inputs["Vector"])
        tex = nodes.new("ShaderNodeTexImage")
        tex.image = image(tex_name if colour else f"{tex_name}_h", colour)
        tex.projection = "BOX"
        tex.projection_blend = 0.3
        links.new(mapping.outputs["Vector"], tex.inputs["Vector"])
        return tex

    def stock_standin(hex_colour):
        """Flat colour with a soft brightness wobble: stands in for a Roblox stock texture."""
        noise = nodes.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = 0.08
        links.new(coord.outputs["Object"], noise.inputs["Vector"])
        vary = nodes.new("ShaderNodeMapRange")
        vary.inputs["To Min"].default_value, vary.inputs["To Max"].default_value = 0.85, 1.12
        links.new(noise.outputs["Fac"], vary.inputs["Value"])
        flat = nodes.new("ShaderNodeRGB")
        flat.outputs["Color"].default_value = lin(hex_colour)
        tint = nodes.new("ShaderNodeVectorMath")
        tint.operation = "SCALE"
        links.new(flat.outputs["Color"], tint.inputs["Vector"])
        links.new(vary.outputs["Result"], tint.inputs["Scale"])
        return tint.outputs["Vector"]

    def top_or_side(slot, colour):
        kind = "RGBA" if colour else "VALUE"
        mix = nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA" if colour else "FLOAT"
        links.new(top_share.outputs["Result"], mix.inputs["Factor"])
        links.new(projected(slot["side"], colour).outputs["Color"], mix_socket(mix, kind, "A"))
        links.new(projected(slot["top"], colour).outputs["Color"], mix_socket(mix, kind, "B"))
        return mix_socket_out(mix, kind)

    colour_sum = height_sum = None
    for name in land_names:
        weight = nodes.new("ShaderNodeAttribute")
        weight.attribute_name = f"w_{name}"
        slot = manifest["slots"].get(name)
        standin = manifest.get("stockStandins", {}).get(name)
        if standin:
            colour, height = stock_standin(standin), None
        elif slot is None:
            flat = nodes.new("ShaderNodeRGB")
            flat.outputs["Color"].default_value = lin(FALLBACK_RGB)
            colour, height = flat.outputs["Color"], None
        else:
            colour, height = top_or_side(slot, True), top_or_side(slot, False)
        scaled = nodes.new("ShaderNodeVectorMath")
        scaled.operation = "SCALE"
        links.new(colour, scaled.inputs["Vector"])
        links.new(weight.outputs["Fac"], scaled.inputs["Scale"])
        if colour_sum is None:
            colour_sum = scaled.outputs["Vector"]
        else:
            add = nodes.new("ShaderNodeVectorMath")
            add.operation = "ADD"
            links.new(colour_sum, add.inputs[0])
            links.new(scaled.outputs["Vector"], add.inputs[1])
            colour_sum = add.outputs["Vector"]
        if height is not None:
            h_scaled = nodes.new("ShaderNodeMath")
            h_scaled.operation = "MULTIPLY"
            links.new(height, h_scaled.inputs[0])
            links.new(weight.outputs["Fac"], h_scaled.inputs[1])
            if height_sum is None:
                height_sum = h_scaled.outputs["Value"]
            else:
                h_add = nodes.new("ShaderNodeMath")
                h_add.operation = "ADD"
                links.new(height_sum, h_add.inputs[0])
                links.new(h_scaled.outputs["Value"], h_add.inputs[1])
                height_sum = h_add.outputs["Value"]
    links.new(colour_sum, bsdf.inputs["Base Color"])
    if height_sum is not None:
        bump = nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = 0.35
        bump.inputs["Distance"].default_value = 0.6
        links.new(height_sum, bump.inputs["Height"])
        links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    fog_wrap(nt, bsdf.outputs["BSDF"])
    return m


def water_material():
    m = bpy.data.materials.new("Water")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Base Color"].default_value = lin(manifest["water"]["colour"])
    bsdf.inputs["Roughness"].default_value = 0.12
    fog_wrap(nt, bsdf.outputs["BSDF"])
    return m


is_water = mat_names == "Water"
land_names = sorted(set(mat_names[~is_water].ravel().tolist()))
weights = {}
for name in land_names:
    one_hot = np.pad((mat_names == name).astype(np.float32), BLEND_RADIUS, mode="edge")
    blurred = sum(one_hot[BLEND_RADIUS + dj:BLEND_RADIUS + dj + n, BLEND_RADIUS + di:BLEND_RADIUS + di + n]
                  for dj in range(-BLEND_RADIUS, BLEND_RADIUS + 1) for di in range(-BLEND_RADIUS, BLEND_RADIUS + 1))
    weights[name] = blurred
total = np.maximum(sum(weights.values()), 1e-6)
for name, w in weights.items():
    attr = mesh.attributes.new(f"w_{name}", "FLOAT", "POINT")
    attr.data.foreach_set("value", (w / total).ravel())
mesh.materials.append(land_material(land_names))
mesh.materials.append(water_material())
corner_water = is_water[:-1, :-1].astype(int) + is_water[1:, :-1] + is_water[:-1, 1:] + is_water[1:, 1:]
mesh.polygons.foreach_set("material_index", (corner_water >= 3).astype(np.int32).ravel())
missing = [nm for nm in land_names if nm not in manifest["slots"] and nm not in manifest.get("stockStandins", {})]
if missing:
    print("NO TEXTURE FOR (magenta):", missing)

# ------------------------------------------------------------------ sky, sun, camera, scale figure
world = bpy.data.worlds.new("Sky")
scene.world = world
world.use_nodes = True
wn, wl = world.node_tree.nodes, world.node_tree.links
wn.clear()
wcoord = wn.new("ShaderNodeTexCoord")
if SKY_IMAGE:  # the painted sky, pinned to the frame like a backdrop
    seen = wn.new("ShaderNodeTexImage")
    seen.image = bpy.data.images.load(str(SKY_IMAGE))
    seen.extension = "EXTEND"
    wl.new(wcoord.outputs["Window"], seen.inputs["Vector"])
else:
    wsep = wn.new("ShaderNodeSeparateXYZ")
    wl.new(wcoord.outputs["Generated"], wsep.inputs["Vector"])
    wrange = wn.new("ShaderNodeMapRange")
    wrange.inputs["From Min"].default_value, wrange.inputs["From Max"].default_value = -0.02, 0.55
    wl.new(wsep.outputs["Z"], wrange.inputs["Value"])
    seen = wn.new("ShaderNodeValToRGB")
    seen.color_ramp.elements[0].color = lin(SKY_HORIZON)
    seen.color_ramp.elements[1].color = lin(SKY_ZENITH)
    wl.new(wrange.outputs["Result"], seen.inputs["Fac"])
sky_bg = wn.new("ShaderNodeBackground")
wl.new(seen.outputs["Color"], sky_bg.inputs["Color"])
ambient_bg = wn.new("ShaderNodeBackground")  # what lights the scene: bright and cool, so shadows lift
ambient_bg.inputs["Color"].default_value = lin(AMBIENT_RGB)
ambient_bg.inputs["Strength"].default_value = AMBIENT_STRENGTH
camera_ray = wn.new("ShaderNodeLightPath")
wmix = wn.new("ShaderNodeMixShader")
wl.new(camera_ray.outputs["Is Camera Ray"], wmix.inputs["Fac"])
wl.new(ambient_bg.outputs["Background"], wmix.inputs[1])
wl.new(sky_bg.outputs["Background"], wmix.inputs[2])
wout = wn.new("ShaderNodeOutputWorld")
wl.new(wmix.outputs["Shader"], wout.inputs["Surface"])

cam_pos = to_blender(CAM_SPEC[0], CAM_SPEC[1], CAM_SPEC[2])
look_pos = to_blender(LOOK_SPEC[0], LOOK_SPEC[1], LOOK_SPEC[2])
cam_data = bpy.data.cameras.new("Camera")
cam_data.sensor_fit = "VERTICAL"
cam_data.sensor_height = 24
cam_data.lens = (cam_data.sensor_height / 2) / math.tan(math.radians(ROBLOX_VERTICAL_FOV_DEG / 2))
cam_data.clip_start, cam_data.clip_end = 0.5, max(8000, FOG_END * 1.2)  # past the fog, or far land shows sky through it
camera = bpy.data.objects.new("Camera", cam_data)
scene.collection.objects.link(camera)
camera.location = cam_pos
forward = look_pos - cam_pos
camera.rotation_euler = forward.to_track_quat("-Z", "Y").to_euler()
scene.camera = camera

flat_fwd = Vector((forward.x, forward.y, 0)).normalized()
behind = -flat_fwd
turn = math.radians(SUN_TURN_DEG)
behind = Vector((behind.x * math.cos(turn) - behind.y * math.sin(turn), behind.x * math.sin(turn) + behind.y * math.cos(turn), 0))
elev = math.radians(SUN_ELEVATION_DEG)
to_sun = (behind * math.cos(elev) + Vector((0, 0, math.sin(elev)))).normalized()
sun_data = bpy.data.lights.new("Sun", "SUN")
sun_data.energy = SUN_ENERGY
sun_data.angle = math.radians(1.5)
sun_data.color = SUN_COLOUR
sun = bpy.data.objects.new("Sun", sun_data)
scene.collection.objects.link(sun)
sun.rotation_euler = to_sun.to_track_quat("Z", "Y").to_euler()

# a 5-stud R6-style figure ahead and a little right, for scale; far enough to stay in frame when looking uphill
FIGURE_AHEAD, FIGURE_RIGHT = 40, 8
right = Vector((flat_fwd.y, -flat_fwd.x, 0))
spot = cam_pos + flat_fwd * FIGURE_AHEAD + right * FIGURE_RIGHT
base = ground_at(spot.x, -spot.y)
figure_mat = bpy.data.materials.new("Figure")
figure_mat.use_nodes = True
next(nd for nd in figure_mat.node_tree.nodes if nd.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = lin(FIGURE_RGB)
yaw = math.atan2(-flat_fwd.y, -flat_fwd.x) + math.pi / 2  # faces the camera
for part, (w, d, h, z0, side) in {
    "LeftLeg": (1, 1, 2, 0, -0.5), "RightLeg": (1, 1, 2, 0, 0.5), "Torso": (2, 1, 2, 2, 0),
    "LeftArm": (1, 1, 2, 2, -1.5), "RightArm": (1, 1, 2, 2, 1.5), "Head": (1.2, 1.2, 1, 4, 0),
}.items():
    bpy.ops.mesh.primitive_cube_add(size=1)
    block = bpy.context.active_object
    block.name = part
    block.scale = (w, d, h)
    offset = Vector((math.cos(yaw) * side, math.sin(yaw) * side, 0))
    block.location = Vector((spot.x, spot.y, base + z0 + h / 2)) + offset
    block.rotation_euler = (0, 0, yaw)
    block.data.materials.append(figure_mat)


# ------------------------------------------------------------------ grass blades and edge stones
def height_at(px, pz):
    """Bilinear surface height at world x, z arrays."""
    fi = np.clip((px - (cx - size / 2)) / step - 0.5, 0, n - 1.001)
    fj = np.clip((pz - (cz - size / 2)) / step - 0.5, 0, n - 1.001)
    i0, j0 = fi.astype(int), fj.astype(int)
    tx, tz = fi - i0, fj - j0
    return (heights[j0, i0] * (1 - tx) * (1 - tz) + heights[j0, i0 + 1] * tx * (1 - tz)
            + heights[j0 + 1, i0] * (1 - tx) * tz + heights[j0 + 1, i0 + 1] * tx * tz)


def flat_material(name, hex_colour, roughness):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.node_tree.nodes.clear()
    bsdf = m.node_tree.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Base Color"].default_value = lin(hex_colour)
    bsdf.inputs["Roughness"].default_value = roughness
    fog_wrap(m.node_tree, bsdf.outputs["BSDF"])
    return m, bsdf


blade_names = [nm for nm in land_names if nm in BLADE_MATERIALS]
if blade_names:
    # blades only where the ground is grass, with the same soft borders as the textures, so they stop at path edges
    grass_share = sum(weights[nm] for nm in blade_names) / total
    rng = np.random.default_rng(5)
    count = int(GRASS_DENSITY * math.pi * GRASS_RADIUS ** 2)
    r = GRASS_RADIUS * np.sqrt(rng.random(count))
    theta = rng.random(count) * math.tau
    bx, bz = CAM_SPEC[0] + r * np.cos(theta), CAM_SPEC[2] + r * np.sin(theta)
    ii = np.clip(np.round((bx - (cx - size / 2)) / step - 0.5).astype(int), 0, n - 1)
    jj = np.clip(np.round((bz - (cz - size / 2)) / step - 0.5).astype(int), 0, n - 1)
    keep = rng.random(count) < grass_share[jj, ii] ** 3  # Roblox grows blades on grass voxels only, so none in a path bed
    bx, bz = bx[keep], bz[keep]
    k = len(bx)
    by = height_at(bx, bz)
    tall = rng.uniform(*GRASS_HEIGHT, k)
    yaw = rng.random(k) * math.tau
    lean_dir = rng.random(k) * math.tau
    lean = rng.uniform(0, 0.35, k) * tall
    half_w = GRASS_HALF_WIDTH
    base_l = np.stack([bx - half_w * np.cos(yaw), -(bz - half_w * np.sin(yaw)), by], 1)
    base_r = np.stack([bx + half_w * np.cos(yaw), -(bz + half_w * np.sin(yaw)), by], 1)
    tips = np.stack([bx + lean * np.cos(lean_dir), -(bz + lean * np.sin(lean_dir)), by + tall], 1)
    blade_mesh = bpy.data.meshes.new("GrassBlades")
    blade_mesh.from_pydata(np.concatenate([base_l, base_r, tips]).tolist(), [],
                           np.stack([np.arange(k), np.arange(k) + k, np.arange(k) + 2 * k], 1).tolist())
    tip_attr = blade_mesh.attributes.new("tip", "FLOAT", "POINT")
    tip_attr.data.foreach_set("value", np.concatenate([np.zeros(2 * k), np.ones(k)]).astype(np.float32))
    blade_mat, blade_bsdf = flat_material("GrassBlade", GRASS_COLOURS[0], 0.8)
    tip_node = blade_mat.node_tree.nodes.new("ShaderNodeAttribute")
    tip_node.attribute_name = "tip"
    blade_ramp = blade_mat.node_tree.nodes.new("ShaderNodeValToRGB")
    blade_ramp.color_ramp.elements[0].color = lin(GRASS_COLOURS[0])
    blade_ramp.color_ramp.elements[1].color = lin(GRASS_COLOURS[1])
    blade_mat.node_tree.links.new(tip_node.outputs["Fac"], blade_ramp.inputs["Fac"])
    blade_mat.node_tree.links.new(blade_ramp.outputs["Color"], blade_bsdf.inputs["Base Color"])
    blade_mesh.materials.append(blade_mat)
    scene.collection.objects.link(bpy.data.objects.new("GrassBlades", blade_mesh))
    print(f"grass blades: {k}")

stone_mat, _ = flat_material("EdgeStone", STONE_RGB, 0.85)
for stone in region.get("stones", []):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=stone["radius"])
    rock = bpy.context.active_object
    rock.scale = (1.0, 0.8, 0.55)
    ground = float(height_at(np.array([stone["x"]]), np.array([stone["z"]]))[0])
    rock.location = (stone["x"], -stone["z"], ground + 0.15 * stone["radius"])
    rock.rotation_euler = (0, 0, stone["yaw"])
    rock.data.materials.append(stone_mat)

# ------------------------------------------------------------------ models
ROCK_KIT_TURN = math.pi  # tools/terrain/rocklib axes (Roblox x mirrored) are a half turn from this script's
fogged = set()


def add_fog(material):
    if material.name in fogged:
        return
    fogged.add(material.name)
    tree = material.node_tree
    bsdf = next((nd for nd in tree.nodes if nd.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        return
    for node in [nd for nd in tree.nodes if nd.type == "OUTPUT_MATERIAL"]:
        tree.nodes.remove(node)
    fog_wrap(tree, bsdf.outputs["BSDF"])


asset_library = {}  # glb path -> its imported objects, hidden; placements are copies sharing their meshes


def library(glb):
    path = str(Path(glb).resolve())
    if path not in asset_library:
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=path)
        objs = [o for o in bpy.data.objects if o not in before]
        for obj in objs:
            obj.hide_render = obj.hide_viewport = True
            for slot in obj.material_slots:
                if slot.material:
                    add_fog(slot.material)
        asset_library[path] = objs
    return asset_library[path]


def is_piece(obj, piece):
    """The piece itself, or one of its baked tiles (<piece>_<n>)."""
    tail = obj.name[len(piece) + 1:]
    return obj.name == piece or (obj.name.startswith(piece + "_") and tail.isdigit())


BURIED_CLEARANCE = 1.0  # studs every vertex built to sit under the ground stays under the terrain


def buried_base(parts, holder_matrix, sy):
    """The holder height that keeps every vertex of the piece at or under its ground line (z <= 0 in
    the piece) BURIED_CLEARANCE under the terrain. Kit bottoms are cut flat, so one left above a dip
    shows as a rock with a flat underside in the air (user, 2026-12-06). holder_matrix: the holder's
    turn and scale at height 0; sy: its scale up."""
    hm = np.array(holder_matrix)
    lows = []
    for part in parts:
        co = np.empty(len(part.data.vertices) * 3)
        part.data.vertices.foreach_get("co", co)
        mb = np.array(part.matrix_basis)
        local = co.reshape(-1, 3) @ mb[:3, :3].T + mb[:3, 3]  # in the holder, before its turn and scale
        buried = local[local[:, 2] <= 0.0]
        if len(buried):
            world = buried @ hm[:3, :3].T + hm[:3, 3]
            lows.append(height_at(world[:, 0], -world[:, 1]) - buried[:, 2] * sy)
    if not lows:
        raise ValueError(f"{[p.name for p in parts]}: no vertex at or under the ground line")
    return float(np.concatenate(lows).min()) - BURIED_CLEARANCE


def place_asset(spec):
    """A rock-kit export (mountains.py ... only=<names> export): the whole file, or one "piece" of it,
    stood on its levelled ground (or the ground under its origin). scale is Roblox (x, y up, z)."""
    objs = [o for o in library(spec["glb"]) if o.type == "MESH" and ("piece" not in spec or is_piece(o, spec["piece"]))]
    if not objs:
        raise ValueError(f"no piece {spec.get('piece')!r} in {spec['glb']}")
    holder = bpy.data.objects.new(spec.get("piece", Path(spec["glb"]).stem), None)
    scene.collection.objects.link(holder)
    parts = []
    for obj in objs:
        copy = obj.copy()
        scene.collection.objects.link(copy)
        copy.hide_render = copy.hide_viewport = False
        copy.parent = holder  # the holder is still at the origin, so the copy keeps its place in the piece
        parts.append(copy)
    sx, sy, sz = spec.get("scale", (1.0, 1.0, 1.0))
    turn = Euler((0, 0, ROCK_KIT_TURN + spec.get("yaw", 0.0)))
    if "base" in spec:
        base = spec["base"]
    else:
        base = buried_base(parts, Matrix.LocRotScale(Vector((spec["x"], -spec["z"], 0.0)), turn, Vector((sx, sz, sy))), sy)
    holder.location = (spec["x"], -spec["z"], base)
    holder.rotation_euler = turn
    holder.scale = (sx, sz, sy)


for spec in MODELS:
    if spec["kind"] == "asset":
        place_asset(spec)

if any(spec["kind"] != "asset" for spec in MODELS):
    import landforms

    edge_angles = np.linspace(0, math.tau, 48, endpoint=False)

    def base_under(spec):
        """Lowest ground round the model's edge, so no side floats."""
        hx, hz = spec["half"]
        return float(height_at(spec["x"] + np.cos(edge_angles) * hx * 1.1, spec["z"] + np.sin(edge_angles) * hz * 1.1).min())

    def fit_over_voxels(spec):
        """The live voxel mesas are larger than their MESAS entries, so measure the real one: the high
        ground connected to the top near the given centre; the model takes its box and clears its top."""
        hx, hz = spec["half"]
        near = (np.abs(X - spec["x"]) <= hx * 2.2) & (np.abs(Z - spec["z"]) <= hz * 2.2)
        core = (np.abs(X - spec["x"]) <= hx * 0.6) & (np.abs(Z - spec["z"]) <= hz * 0.6)
        ground, top = float(heights[near].min()), float(heights[core].max())
        high = near & (heights > ground + 0.5 * (top - ground))
        seen = np.zeros_like(high)
        stack = [np.unravel_index(np.where(core, heights, -np.inf).argmax(), heights.shape)]
        while stack:
            j, i = stack.pop()
            if 0 <= j < n and 0 <= i < n and high[j, i] and not seen[j, i]:
                seen[j, i] = True
                stack += [(j + 1, i), (j - 1, i), (j, i + 1), (j, i - 1)]
        xs_in, zs_in = X[seen], Z[seen]
        fitted = dict(spec, x=float(xs_in.min() + xs_in.max()) / 2, z=float(zs_in.min() + zs_in.max()) / 2,
                      half=[float(xs_in.max() - xs_in.min()) / 2 * 1.06 + 4, float(zs_in.max() - zs_in.min()) / 2 * 1.06 + 4])
        return dict(fitted, height=top - base_under(fitted) + 6)

    for spec in [s for s in MODELS if s["kind"] != "asset"]:
        if spec.get("cover_voxels"):
            spec = fit_over_voxels(spec)
        base = spec.get("base", base_under(spec))
        landform = landforms.build(spec)
        scene.collection.objects.link(landform)
        landform.location = (spec["x"], -spec["z"], base)
        landform.rotation_euler = (0, 0, spec.get("yaw", 0.0))
    landform_tree = bpy.data.materials["Landform"].node_tree
    for node in [nd for nd in landform_tree.nodes if nd.type == "OUTPUT_MATERIAL"]:
        landform_tree.nodes.remove(node)
    fog_wrap(landform_tree, next(nd for nd in landform_tree.nodes if nd.type == "BSDF_PRINCIPLED").outputs["BSDF"])

# ------------------------------------------------------------------ render
scene.render.engine = "CYCLES"
prefs = bpy.context.preferences.addons["cycles"].preferences
try:
    prefs.compute_device_type = "CUDA"  # OptiX kernels fail to compile on the GTX 1060 here (tools/buildings/kit.py)
    prefs.get_devices()
    for dev in prefs.devices:
        dev.use = dev.type != "CPU"
    scene.cycles.device = "GPU"
except Exception as err:  # noqa: BLE001 -- fall back to CPU, but say so
    print("GPU unavailable, rendering on CPU:", err)
scene.cycles.samples = 16 if QUICK else 48
scene.cycles.use_denoising = True
scene.cycles.max_bounces = 4
scene.render.resolution_x, scene.render.resolution_y = 1600, 900
scene.render.resolution_percentage = 50 if QUICK else 100
scene.view_settings.view_transform = "Standard"  # keeps the painted colours as designed; AgX washed them out
scene.render.image_settings.file_format = "PNG"
scene.render.filepath = OUT_PATH
bpy.ops.render.render(write_still=True)
print("rendered", OUT_PATH)
