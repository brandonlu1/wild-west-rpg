"""List each gun's parts: name, finish and grip-space bounds (headless Blender):

  blender -b --factory-startup -P parts_report.py -- --module guns_pistols3 --only Key1,Key2
"""
import importlib
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import gunkit3 as kit  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def arg(name, default=None):
    return ARGS[ARGS.index(name) + 1] if name in ARGS else default


def main():
    wanted = arg("--only", "").split(",")
    for name in arg("--module").split(","):
        for entry in importlib.import_module(name).GUNS:
            if wanted != [""] and entry["key"] not in wanted:
                continue
            kit.reset()
            gun = kit.Gun(entry["key"])
            entry["build"](gun)
            print(f"GUN {entry['key']} tip={gun.tip}")
            for part_name, obj in gun.parts.items():
                xs = [v.co.x for v in obj.data.vertices]
                ys = [v.co.y for v in obj.data.vertices]
                zs = [v.co.z for v in obj.data.vertices]
                print(f"  {part_name:22s} {obj['role']:16s} y {min(ys):+.3f}..{max(ys):+.3f}  "
                      f"z {min(zs):+.3f}..{max(zs):+.3f}  x {min(xs):+.3f}..{max(xs):+.3f}")


main()
