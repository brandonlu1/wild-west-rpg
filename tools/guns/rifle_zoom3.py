"""Close-up renders and per-part triangle counts for one gun (headless Blender):

  blender -b --factory-startup -P rifle_zoom3.py -- --module M --key K --out DIR --at y,z --size S [--dir x,y,z]

Writes zoomside_<key>.jpg (orthographic, right side, centred on y,z, S wide) and
zoomhero_<key>.jpg (perspective from --dir, default the hero direction).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import importlib  # noqa: E402

import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402

import gunkit3 as kit  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def arg(name, default=None):
    return ARGS[ARGS.index(name) + 1] if name in ARGS else default


def camera(name, ortho):
    cam = bpy.data.cameras.new(name)
    if ortho:
        cam.type = "ORTHO"
    obj = bpy.data.objects.new(name, cam)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def main():
    key = arg("--key")
    entries = {e["key"]: e for e in importlib.import_module(arg("--module")).GUNS}
    if key not in entries:
        raise SystemExit(f"Unknown gun {key}")
    out = os.path.abspath(arg("--out"))
    os.makedirs(out, exist_ok=True)
    y, z = (float(v) for v in arg("--at").split(","))
    size = float(arg("--size", "0.8"))
    kit.reset()
    gun = kit.Gun(key)
    entries[key]["build"](gun)
    gun.finish()
    kit.stage(samples=int(arg("--samples", "48")))
    deps = bpy.context.evaluated_depsgraph_get()
    counts = []
    for name, obj in gun.parts.items():
        ev = obj.evaluated_get(deps)
        mesh = ev.to_mesh()
        mesh.calc_loop_triangles()
        counts.append((len(mesh.loop_triangles), name))
        ev.to_mesh_clear()
    counts.sort(reverse=True)
    print("PARTS " + ", ".join(f"{n}:{c}" for c, n in counts[:14]))
    scene = bpy.context.scene
    scene.render.resolution_x, scene.render.resolution_y = 1400, 900
    side = camera("ZoomSide", True)
    side.data.ortho_scale = size
    side.location = (5.0, y, z)
    side.rotation_euler = Vector((-1, 0, 0)).to_track_quat("-Z", "Y").to_euler()
    scene.camera = side
    scene.render.filepath = os.path.join(out, f"zoomside_{key}.jpg")
    bpy.ops.render.render(write_still=True)
    d = Vector(tuple(float(v) for v in arg("--dir", "1.0,0.62,0.42").split(","))).normalized()
    hero = camera("ZoomHero", False)
    hero.data.lens = 50
    hero.location = Vector((0, y, z)) + d * size * 1.35
    hero.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    scene.camera = hero
    scene.render.filepath = os.path.join(out, f"zoomhero_{key}.jpg")
    bpy.ops.render.render(write_still=True)


main()
