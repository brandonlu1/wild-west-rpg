"""Render guns built with gunkit3 (headless Blender):

  blender -b --factory-startup -P render3.py -- --module guns_pistols3 --out DIR [--only key,key] [--samples N]

Each module's GUNS is a list of entries: key, name, cls, tier, rarity, theme, inspiration, signature, build.
Writes side_<key>.jpg and hero_<key>.jpg per gun, and prints its triangle count.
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
    out = os.path.abspath(arg("--out", os.path.join(HERE, "out")))
    os.makedirs(out, exist_ok=True)
    entries = []
    for name in arg("--module", "guns_pistols3").split(","):
        entries += importlib.import_module(name).GUNS
    only = arg("--only")
    if only:
        wanted = only.split(",")
        entries = [e for e in entries if e["key"] in wanted]
        if len(entries) != len(wanted):
            raise SystemExit(f"Unknown gun in --only {only}")
    samples = int(arg("--samples", "64"))
    for entry in entries:
        kit.reset()
        gun = kit.Gun(entry["key"])
        entry["build"](gun)
        gun.finish()
        kit.stage(samples=samples)
        print(f"STATS {entry['key']}: {kit.triangle_count(gun)} tris, {len(gun.parts)} parts")
        kit.render_side(os.path.join(out, f"side_{entry['key']}.jpg"))
        kit.render_hero(os.path.join(out, f"hero_{entry['key']}.jpg"))


main()
