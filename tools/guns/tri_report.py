"""Print each gun's heaviest parts by triangle count (headless Blender):

  blender -b --factory-startup -P tri_report.py -- --module guns_pistols3 --only Key1,Key2 [--top N]
"""
import importlib
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402
import gunkit3 as kit  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def arg(name, default=None):
    return ARGS[ARGS.index(name) + 1] if name in ARGS else default


def main():
    entries = importlib.import_module(arg("--module", "guns_pistols3")).GUNS
    only = arg("--only")
    if only:
        entries = [e for e in entries if e["key"] in only.split(",")]
    top = int(arg("--top", "14"))
    for entry in entries:
        kit.reset()
        gun = kit.Gun(entry["key"])
        entry["build"](gun)
        gun.finish()
        deps = bpy.context.evaluated_depsgraph_get()
        counts = []
        for name, obj in gun.parts.items():
            ev = obj.evaluated_get(deps)
            mesh = ev.to_mesh()
            mesh.calc_loop_triangles()
            counts.append((len(mesh.loop_triangles), name))
            ev.to_mesh_clear()
        counts.sort(reverse=True)
        print(f"TRIS {entry['key']}: {sum(c for c, _ in counts)} total; "
              + ", ".join(f"{n}={c}" for c, n in counts[:top]))


main()
