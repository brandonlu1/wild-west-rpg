"""Renders a sampled region of the live terrain (sample_region.py) with the review textures, mapped
the way Roblox terrain maps them: the top texture on flat ground, the side texture on steep faces,
both box-projected in world studs at each texture's studs-per-tile.

  blender.exe --background --factory-startup --python preview_scene.py -- <region.json> <textures dir> <out.png>
      <cam x,above,z> <look x,above,z> [quick]

Positions are Roblox world studs; "above" is studs over the terrain at that x, z. Blender gets (x, -z, y).
"""
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1:]
# absolute: Blender resolves relative image paths against the .blend, not the shell
REGION_PATH, TEX_DIR, OUT_PATH = Path(ARGS[0]).resolve(), Path(ARGS[1]).resolve(), str(Path(ARGS[2]).resolve())
CAM_SPEC = [float(v) for v in ARGS[3].split(",")]
LOOK_SPEC = [float(v) for v in ARGS[4].split(",")]
QUICK = "quick" in ARGS[5:]

ROBLOX_VERTICAL_FOV_DEG = 70  # default Camera.FieldOfView
SIDE_FROM, SIDE_TO = 0.55, 0.78  # normal.z where ground turns from side texture to top texture
FOG_START, FOG_END, FOG_MAX = 600.0, 3200.0, 0.9  # studs; hides the sampled region's edge like Roblox haze
SKY_HORIZON, SKY_ZENITH = "#dfe6e4", "#7fb0de"
SUN_ELEVATION_DEG, SUN_TURN_DEG = 42, 35  # sun behind the camera, turned to its left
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
mat_names = np.array(region["materials"])


def ground_at(x, z):
    i = int(np.clip(round((x - (cx - size / 2)) / step - 0.5), 0, n - 1))
    j = int(np.clip(round((z - (cz - size / 2)) / step - 0.5), 0, n - 1))
    return float(heights[j, i])


def to_blender(x, above, z):
    return Vector((x, -z, ground_at(x, z) + above))


# ------------------------------------------------------------------ scene
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

xs = cx - size / 2 + (np.arange(n) + 0.5) * step
zs = cz - size / 2 + (np.arange(n) + 0.5) * step
X, Z = np.meshgrid(xs, zs)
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
    haze.inputs["Color"].default_value = lin(SKY_HORIZON)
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
        if slot is None:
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
missing = [nm for nm in land_names if nm not in manifest["slots"]]
if missing:
    print("NO TEXTURE FOR (magenta):", missing)

# ------------------------------------------------------------------ sky, sun, camera, scale figure
world = bpy.data.worlds.new("Sky")
scene.world = world
world.use_nodes = True
wn, wl = world.node_tree.nodes, world.node_tree.links
wn.clear()
wcoord = wn.new("ShaderNodeTexCoord")
wsep = wn.new("ShaderNodeSeparateXYZ")
wl.new(wcoord.outputs["Generated"], wsep.inputs["Vector"])
wrange = wn.new("ShaderNodeMapRange")
wrange.inputs["From Min"].default_value, wrange.inputs["From Max"].default_value = -0.02, 0.55
wl.new(wsep.outputs["Z"], wrange.inputs["Value"])
wramp = wn.new("ShaderNodeValToRGB")
wramp.color_ramp.elements[0].color = lin(SKY_HORIZON)
wramp.color_ramp.elements[1].color = lin(SKY_ZENITH)
wl.new(wrange.outputs["Result"], wramp.inputs["Fac"])
bg = wn.new("ShaderNodeBackground")
bg.inputs["Strength"].default_value = 0.8
wl.new(wramp.outputs["Color"], bg.inputs["Color"])
wout = wn.new("ShaderNodeOutputWorld")
wl.new(bg.outputs["Background"], wout.inputs["Surface"])

cam_pos = to_blender(CAM_SPEC[0], CAM_SPEC[1], CAM_SPEC[2])
look_pos = to_blender(LOOK_SPEC[0], LOOK_SPEC[1], LOOK_SPEC[2])
cam_data = bpy.data.cameras.new("Camera")
cam_data.sensor_fit = "VERTICAL"
cam_data.sensor_height = 24
cam_data.lens = (cam_data.sensor_height / 2) / math.tan(math.radians(ROBLOX_VERTICAL_FOV_DEG / 2))
cam_data.clip_start, cam_data.clip_end = 0.5, 8000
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
sun_data.energy = 2.6
sun_data.angle = math.radians(1.5)
sun_data.color = (1.0, 0.96, 0.9)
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
