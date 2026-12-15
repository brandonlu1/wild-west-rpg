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


# Stand-ins for the General Store's tools and bags: the game's tools are box props until their models are made.
WOOD, IRON, TIN, LEATHER = (132, 88, 52), (92, 96, 104), (178, 182, 188), (120, 74, 42)


def tube(bm, a, b, r1, r2=None, sides=10):
    """A tapered cylinder from point a to point b."""
    r2 = r1 if r2 is None else r2
    d = (Vector(b) - Vector(a)).normalized()
    side = d.orthogonal().normalized()
    up = d.cross(side)
    rings = []
    for c, r in ((Vector(a), r1), (Vector(b), r2)):
        rings.append([bm.verts.new(c + (side * math.cos(t) + up * math.sin(t)) * r)
                      for t in (2 * math.pi * i / sides for i in range(sides))])
    for i in range(sides):
        j = (i + 1) % sides
        bm.faces.new((rings[0][i], rings[0][j], rings[1][j], rings[1][i]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[1])


def box(bm, centre, size, bevel=0.0):
    made = bmesh.ops.create_cube(bm, size=1.0)
    for v in made["verts"]:
        v.co = Vector(centre) + Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    if bevel:
        bmesh.ops.bevel(bm, geom=made["verts"] + [e for e in bm.edges if all(v in made["verts"] for v in e.verts)],
                        offset=bevel, segments=2, affect="EDGES")


def blob(centre, size, sub=2):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
    for v in bm.verts:
        v.co = Vector(centre) + Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    return bm


def gold_pan():
    bm = bmesh.new()
    tube(bm, (0, 0, 0), (0, 0, 0.32), 0.62, 1.0, sides=24)
    bmesh.ops.delete(bm, geom=[max(bm.faces, key=lambda f: f.calc_center_median().z)], context="FACES_ONLY")
    bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.03)
    mesh_object("Pan", bm, matte((120, 116, 110), 0.55, 1.0))
    bm = bmesh.new()
    rng = random.Random(4)
    for _ in range(9):
        a, r = rng.uniform(0, 6.28), rng.uniform(0, 0.4)
        box(bm, (math.cos(a) * r, math.sin(a) * r, 0.04), (0.13, 0.1, 0.06))
    mesh_object("Flakes", bm, matte((240, 190, 80), 0.25, 1.0))


def shovel():
    bm = bmesh.new()
    tube(bm, (0, 0, -0.2), (0, 0, 2.0), 0.06)
    tube(bm, (-0.2, 0, 2.05), (0.2, 0, 2.05), 0.05)
    mesh_object("Handle", bm, matte(WOOD))
    bm = bmesh.new()
    box(bm, (0, 0, -0.6), (0.7, 0.05, 0.9), 0.02)
    for v in bm.verts:
        if v.co.z < -0.75:
            v.co.x *= max(0.15, 1 - (-0.75 - v.co.z) * 2.4)
    mesh_object("Blade", bm, matte(IRON, 0.45, 1.0))


def lantern():
    bm = bmesh.new()
    tube(bm, (0, 0, 0), (0, 0, 0.22), 0.42, 0.42, sides=16)
    tube(bm, (0, 0, 0.95), (0, 0, 1.3), 0.42, 0.12, sides=16)
    for a in range(4):
        t = a * math.pi / 2 + math.pi / 4
        tube(bm, (math.cos(t) * 0.36, math.sin(t) * 0.36, 0.2), (math.cos(t) * 0.36, math.sin(t) * 0.36, 0.97), 0.035)
    for i in range(10):
        t0, t1 = math.pi * i / 10, math.pi * (i + 1) / 10
        tube(bm, (math.cos(t0) * 0.34, 0, 1.3 + math.sin(t0) * 0.42), (math.cos(t1) * 0.34, 0, 1.3 + math.sin(t1) * 0.42), 0.025, sides=6)
    mesh_object("Frame", bm, matte((60, 56, 54), 0.5, 1.0))
    bm = bmesh.new()
    tube(bm, (0, 0, 0.22), (0, 0, 0.95), 0.32, 0.32, sides=16)
    mesh_object("Glass", bm, matte((255, 196, 110), 0.2, 0.0, (255, 170, 70), 2.5))


def pick():
    bm = bmesh.new()
    tube(bm, (0, 0, -1.0), (0, 0, 1.0), 0.07)
    mesh_object("Handle", bm, matte(WOOD))
    bm = bmesh.new()
    for side in (-1, 1):
        steps = 6
        for i in range(steps):
            t0, t1 = i / steps, (i + 1) / steps
            p0 = (side * t0 * 1.0, 0, 1.0 - 0.35 * t0 ** 2)
            p1 = (side * t1 * 1.0, 0, 1.0 - 0.35 * t1 ** 2)
            tube(bm, p0, p1, 0.12 * (1 - t0 * 0.85), 0.12 * (1 - t1 * 0.85), sides=6)
    box(bm, (0, 0, 1.0), (0.16, 0.16, 0.2))
    mesh_object("Head", bm, matte(IRON, 0.45, 1.0))


def camp_kit():
    bm = bmesh.new()
    tube(bm, (-0.8, 0, 0.35), (0.8, 0, 0.35), 0.35, sides=18)
    mesh_object("Roll", bm, matte((150, 62, 48)), smooth=True)
    bm = bmesh.new()
    for x in (-0.45, 0.45):
        tube(bm, (x - 0.06, 0, 0.35), (x + 0.06, 0, 0.35), 0.37, sides=18)
    mesh_object("Straps", bm, matte(LEATHER))
    bm = bmesh.new()
    tube(bm, (0.3, -0.75, 0), (0.3, -0.75, 0.38), 0.26, 0.3, sides=14)
    mesh_object("Pot", bm, matte((50, 50, 54), 0.5, 1.0))


def bag(width, depth, height, rgb, buckles, seed):
    def build():
        dark = tuple(int(c * 0.72) for c in rgb)
        bm = bmesh.new()
        box(bm, (0, 0, 0), (width * 2, depth * 2, height * 2), min(width, depth, height) * 0.45)
        mesh_object("Body", bm, matte(rgb, 0.8))
        bm = bmesh.new()
        box(bm, (0, -depth - 0.03, height * 0.35), (width * 1.9, 0.06, height * 1.1), 0.03)
        box(bm, (0, 0, height + 0.03), (width * 2.0, depth * 2.1, 0.06), 0.03)
        mesh_object("Flap", bm, matte(dark, 0.8))
        bm = bmesh.new()
        for i in range(12):
            t0, t1 = math.pi * i / 12, math.pi * (i + 1) / 12
            tube(bm, (math.cos(t0) * width * 0.9, 0, height + math.sin(t0) * height * 1.1),
                 (math.cos(t1) * width * 0.9, 0, height + math.sin(t1) * height * 1.1), 0.05, sides=6)
        mesh_object("Strap", bm, matte(dark))
        bm = bmesh.new()
        for x in ([-0.5, 0.5] if buckles == 2 else [0]):
            box(bm, (x * width, -depth - 0.08, -height * 0.15), (0.16, 0.04, 0.16), 0.01)
        mesh_object("Buckles", bm, matte((201, 162, 75), 0.3, 1.0))
    return build


ITEMS.update({
    "GoldPan": (gold_pan, THING_VIEW, 1.0),
    "Shovel": (shovel, THING_VIEW, 1.0),
    "Lantern": (lantern, THING_VIEW, 1.0),
    "Pick": (pick, THING_VIEW, 1.0),
    "CampKit": (camp_kit, THING_VIEW, 1.0),
    "PossiblesBag": (bag(0.4, 0.22, 0.48, (150, 104, 66), 1, 1), THING_VIEW, 1.0),
    "Haversack": (bag(0.7, 0.32, 0.55, (128, 122, 92), 2, 2), THING_VIEW, 1.0),
    "TooledSatchel": (bag(0.85, 0.26, 0.55, (96, 50, 30), 2, 3), THING_VIEW, 1.0),
})


# Stand-ins for the creature drops the saddler crafts with, until their models are made.
def hide_sheet(rgb, dark, seed, w=1.6, h=1.1, fur=False):
    def build():
        rng = random.Random(seed)
        bm = bmesh.new()
        made = bmesh.ops.create_grid(bm, x_segments=10, y_segments=8, size=1.0)
        for v in bm.verts:
            x, y = v.co.x, v.co.y
            edge = max(abs(x), abs(y))
            v.co.x = x * w * (1 - 0.18 * abs(y) ** 2) + rng.uniform(-0.05, 0.05) * edge
            v.co.y = y * h * (1 - 0.12 * abs(x) ** 2) + rng.uniform(-0.05, 0.05) * edge
            v.co.z = 0.12 * math.sin(x * 2.1 + seed) * math.cos(y * 1.7) + rng.uniform(-0.02, 0.02)
        bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.05)
        mesh_object("Hide", bm, matte(rgb, 0.95 if fur else 0.8), smooth=True)
        bm = bmesh.new()
        for i in range(14 if fur else 5):
            a, r = rng.uniform(0, 6.28), rng.uniform(0.1, 0.7)
            box(bm, (math.cos(a) * r * w, math.sin(a) * r * h, 0.12), (0.35, 0.05, 0.03))
        mesh_object("Marks", bm, matte(dark, 0.9))
        bpy.data.objects["Hide"].rotation_euler = (math.radians(55), 0, math.radians(-15))
        bpy.data.objects["Marks"].rotation_euler = (math.radians(55), 0, math.radians(-15))
    return build


def silk():
    bm = bmesh.new()
    tube(bm, (0, 0, -0.55), (0, 0, 0.55), 0.42, 0.42, sides=20)
    mesh_object("Spool", bm, matte((236, 234, 226), 0.6), smooth=True)
    bm = bmesh.new()
    tube(bm, (0, 0, -0.7), (0, 0, -0.55), 0.55, 0.55, sides=20)
    tube(bm, (0, 0, 0.55), (0, 0, 0.7), 0.55, 0.55, sides=20)
    mesh_object("Ends", bm, matte(WOOD))


def rattler():
    rng = random.Random(7)
    bm = bmesh.new()
    pts = [(math.cos(t) * (0.9 - t * 0.05), math.sin(t) * (0.9 - t * 0.05), t * 0.09) for t in [i * 0.35 for i in range(22)]]
    for a, b in zip(pts, pts[1:]):
        tube(bm, a, b, 0.17, 0.16, sides=8)
    mesh_object("Skin", bm, matte((176, 150, 96), 0.7), smooth=True)
    bm = bmesh.new()
    for p in pts[::2]:
        box(bm, (p[0], p[1], p[2] + 0.15), (0.16, 0.16, 0.06))
    mesh_object("Diamonds", bm, matte((82, 58, 36), 0.7))


ITEMS.update({
    "CoyoteHide": (hide_sheet((186, 132, 82), (120, 80, 48), 1), THING_VIEW, 1.0),
    "WolfPelt": (hide_sheet((128, 124, 118), (70, 68, 66), 2, fur=True), THING_VIEW, 1.0),
    "DireWolfPelt": (hide_sheet((60, 58, 64), (30, 30, 34), 3, w=1.8, h=1.2, fur=True), THING_VIEW, 1.0),
    "TarantulaSilk": (silk, THING_VIEW, 1.0),
    "GiantRattlerSkin": (rattler, THING_VIEW, 1.0),
})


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
