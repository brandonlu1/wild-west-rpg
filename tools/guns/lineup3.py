"""Render one class's guns side by side at true scale (headless Blender):

  blender -b --factory-startup -P lineup3.py -- --module guns_pistols3 --out FILE.jpg [--columns 2]

Guns go in the module's GUNS order, `columns` across (the roster puts two per tier,
so each row is a tier).
"""
import importlib
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402
import gunkit3 as kit  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def arg(name, default=None):
    return ARGS[ARGS.index(name) + 1] if name in ARGS else default


def gun_bounds(gun):
    """Bounds of a gun's finished (bevelled, cut) parts in its own grip space."""
    bpy.context.view_layer.update()
    deps = bpy.context.evaluated_depsgraph_get()
    lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    inverse = gun.root.matrix_world.inverted()
    for obj in gun.parts.values():
        ev = obj.evaluated_get(deps)
        for c in ev.bound_box:
            p = inverse @ (ev.matrix_world @ Vector(c))
            lo = Vector(map(min, lo, p))
            hi = Vector(map(max, hi, p))
    return lo, hi


def main():
    entries = importlib.import_module(arg("--module")).GUNS
    columns = int(arg("--columns", "2"))
    out = os.path.abspath(arg("--out"))
    kit.reset()
    built = []
    for e in entries:
        gun = kit.Gun(e["key"])
        e["build"](gun)
        gun.finish()
        built.append((gun, *gun_bounds(gun)))
    gap = 0.5
    col_w = max(hi.y - lo.y for _, lo, hi in built) + gap
    row_h = max(hi.z - lo.z for _, lo, hi in built) + gap * 0.6
    for i, (gun, lo, hi) in enumerate(built):
        col, row = i % columns, i // columns
        gun.root.matrix_world = Matrix.Translation((0, col * col_w - lo.y, -row * row_h - (lo.z + hi.z) / 2))
    kit.stage(samples=48)
    kit.render_side(out, res_x=2400, margin=1.03)


main()
