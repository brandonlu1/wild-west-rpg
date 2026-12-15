"""Item renders for the UI (the popups' stages and tiles): the game's real models, lit like the gun catalogue, on a
clear background. Keys are Tables/Items keys; tools/items/item_art.py cuts the renders for upload.

    blender -b --factory-startup -P tools/items/render_items.py -- --out <dir> [--only key,...] [--samples N]
        [--size W] [--repo <checkout>]

Guns come from the repo's gun builders (tools/guns), the hat from art/gear/Gear.glb, and the ores and the shard are
built here, chunky and low-poly like the gear. Writes <key>.png (RGBA) per item. Made with Blender 5.1.
"""
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def arg(name, default=None):
    return ARGS[ARGS.index(name) + 1] if name in ARGS else default


REPO = arg("--repo", os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..")))
sys.path.insert(0, os.path.join(REPO, "tools", "guns"))
import gunkit3 as kit  # noqa: E402

# A side-on three-quarter view, a little from above: a gun reads by its outline, so mostly profile.
GUN_VIEW = (1.0, 0.3, 0.3)
THING_VIEW = (1.0, -0.75, 0.62)
EXPOSURE = 1.05  # brighter than the catalogue: these sit on dark glass
THING_EXPOSURE = -0.9  # the kit lights dark gun metal; matte felt and rock wash out to cream under it
FRAME = 1.3  # loose framing; item_art.py cut trims each picture to its edges
THING_RADIUS = 0.45  # things are scaled to about a pistol's size, which the kit's softboxes are placed for


def gun(module, key):
    def build():
        entries = {e["key"]: e for e in __import__(module).GUNS}
        g = kit.Gun(key)
        entries[key]["build"](g)
        g.finish()
    return build, GUN_VIEW, 2.0


def hat():
    bpy.ops.import_scene.gltf(filepath=os.path.join(REPO, "art", "gear", "Gear.glb"))
    keep = {"Hat": (176, 138, 92), "HatBand": (70, 44, 30)}  # gear.py's preview colours
    for obj in list(bpy.context.scene.objects):
        if obj.type == "MESH" and obj.name.split(".")[0] in keep:
            obj.data.materials.clear()
            obj.data.materials.append(matte(keep[obj.name.split(".")[0]]))
        elif obj.type == "MESH":
            bpy.data.objects.remove(obj, do_unlink=True)


def matte(rgb, roughness=0.85, metallic=0.0, emission=None, strength=0.0):
    m = bpy.data.materials.new(f"m{len(bpy.data.materials)}")
    m.use_nodes = True
    p = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    p.inputs["Base Color"].default_value = (*[(c / 255) ** 2.2 for c in rgb], 1)
    p.inputs["Roughness"].default_value = roughness
    p.inputs["Metallic"].default_value = metallic
    if emission:
        p.inputs["Emission Color"].default_value = (*[(c / 255) ** 2.2 for c in emission], 1)
        p.inputs["Emission Strength"].default_value = strength
    return m


def mesh_object(name, bm, material, smooth=False):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for poly in me.polygons:
        poly.use_smooth = smooth
    me.materials.append(material)
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def boulder(rng, radius, squash):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=2, radius=radius)
    for v in bm.verts:
        v.co *= 1 + rng.uniform(-0.16, 0.1)
        v.co.z *= squash
        if v.co.z < -radius * squash * 0.55:
            v.co.z = -radius * squash * 0.55
    return bm


def crystal(bm, base, direction, length, width, sides=6, tip=0.45):
    """A prism with a pointed tip, from base along direction."""
    d = Vector(direction).normalized()
    side = d.orthogonal().normalized()
    up = d.cross(side)
    ring = [bm.verts.new(base + (side * math.cos(a) + up * math.sin(a)) * width)
            for a in (2 * math.pi * i / sides for i in range(sides))]
    top = [bm.verts.new(v.co + d * length * (1 - tip)) for v in ring]
    point = bm.verts.new(base + d * length)
    for i in range(sides):
        j = (i + 1) % sides
        bm.faces.new((ring[i], ring[j], top[j], top[i]))
        bm.faces.new((top[i], top[j], point))
    bm.faces.new(list(reversed(ring)))


def ore(metal_rgb, seed):
    def build():
        rng = random.Random(seed)
        mesh_object("Rock", boulder(rng, 1.0, 0.72), matte((58, 52, 48), 0.95))
        bm = bmesh.new()
        for _ in range(16):  # a crowded vein, so the metal reads before the rock does
            a, b = rng.uniform(0, 2 * math.pi), rng.uniform(0.0, 1.05)
            n = Vector((math.cos(a) * math.sin(b), math.sin(a) * math.sin(b), math.cos(b)))
            base = Vector((n.x * 0.7, n.y * 0.7, n.z * 0.48))
            crystal(bm, base, n + Vector((0, 0, 0.5)), rng.uniform(0.38, 0.7), rng.uniform(0.12, 0.2),
                    sides=rng.choice((4, 5, 6)), tip=rng.uniform(0.3, 0.5))
        mesh_object("Metal", bm, matte(metal_rgb, 0.28, 1.0))
    return build, THING_VIEW, 1.0


def shard():
    rng = random.Random(7)
    bm = bmesh.new()
    crystal(bm, Vector((0, 0, -0.2)), (0.05, 0.1, 1), 2.1, 0.34, sides=6, tip=0.3)
    crystal(bm, Vector((0.25, -0.1, -0.25)), (0.6, -0.1, 0.8), 1.2, 0.22, sides=6, tip=0.35)
    crystal(bm, Vector((-0.25, 0.05, -0.25)), (-0.7, 0.2, 0.7), 0.95, 0.19, sides=6, tip=0.35)
    mesh_object("Shard", bm, matte((120, 186, 255), 0.2, 0.0, (80, 150, 255), 0.6))
    mesh_object("Base", boulder(rng, 0.55, 0.5), matte((52, 50, 58), 0.95)).location = (0, 0, -0.3)


ITEMS = {
    "Peacekeeper": gun("guns_pistols3", "Peacekeeper"),
    "TrailbossRepeater": gun("guns_rifles3", "TrailbossRepeater"),
    "MessengerGun": gun("guns_shotguns3", "MessengerGun"),
    "DrifterHat": (hat, THING_VIEW, 1.0),
    "CopperOre": ore((214, 120, 66), 3),
    "SilverOre": ore((206, 210, 218), 5),
    "GoldOre": ore((240, 190, 80), 9),
    "StarsteelShard": (shard, THING_VIEW, 1.0),
}


def fit_things(radius):
    """Scale every object about the world origin so the whole set's bounding sphere has this radius."""
    pts = kit._mesh_corners()
    centre = sum(pts, Vector()) / len(pts)
    scale = radius / max((p - centre).length for p in pts)
    for obj in bpy.context.scene.objects:
        if obj.parent is None:
            obj.scale = obj.scale * scale
            obj.location = (obj.location - centre) * scale


def render(key, path, view, aspect, samples, size):
    scene = bpy.context.scene
    kit.stage(samples=samples)
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.exposure = THING_EXPOSURE if view is THING_VIEW else EXPOSURE
    scene.render.resolution_x, scene.render.resolution_y = size, round(size / aspect)
    pts = kit._mesh_corners()
    centre = sum(pts, Vector()) / len(pts)
    radius = max((p - centre).length for p in pts)
    cam = bpy.data.cameras.new("Item")
    cam.lens = 85
    cam.sensor_fit = "HORIZONTAL" if aspect >= 1 else "VERTICAL"
    fov = 2 * math.atan(cam.sensor_width / (2 * cam.lens))
    d = Vector(view).normalized()
    obj = bpy.data.objects.new("Item", cam)
    obj.location = centre + d * radius / math.tan(fov / 2) * FRAME
    obj.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(obj)
    scene.camera = obj
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print(f"RENDERED {key} -> {path}")


def main():
    out = os.path.abspath(arg("--out", "items"))
    os.makedirs(out, exist_ok=True)
    only = arg("--only")
    keys = only.split(",") if only else list(ITEMS)
    unknown = [k for k in keys if k not in ITEMS]
    if unknown:
        raise SystemExit(f"Unknown items: {unknown}")
    for key in keys:
        build, view, aspect = ITEMS[key]
        kit.reset()
        build()
        if view is THING_VIEW:
            fit_things(THING_RADIUS)
        render(key, os.path.join(out, f"{key}.png"), view, aspect, int(arg("--samples", "96")), int(arg("--size", "1000")))


main()
