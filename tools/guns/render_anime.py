"""Render the anime guns as loot reveals (headless Blender):

  blender -b --factory-startup -P render_anime.py -- --module guns_anime --out DIR [--only Key1,Key2]

Writes reveal_<Key>.jpg (the rarity burst, bloom, sparkles) and side_<Key>.jpg, and
prints each gun's triangle count.
"""
import importlib
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import animekit as ak  # noqa: E402
import gunkit3 as kit  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
STAGE = "16141B"  # a dark stage so the rarity burst and glow carry the picture


def arg(name, default=None):
    return ARGS[ARGS.index(name) + 1] if name in ARGS else default


def main():
    out = os.path.abspath(arg("--out", os.path.join(HERE, "out", "anime")))
    os.makedirs(out, exist_ok=True)
    entries = importlib.import_module(arg("--module", "guns_anime")).GUNS
    only = arg("--only")
    if only:
        wanted = only.split(",")
        entries = [e for e in entries if e["key"] in wanted]
        if len(entries) != len(wanted):
            raise SystemExit(f"Unknown gun in --only {only}")
    for entry in entries:
        kit.reset()
        gun = kit.Gun(entry["key"])
        entry["build"](gun)
        gun.finish()
        kit.stage(background=STAGE, samples=int(arg("--samples", "64")))
        print(f"STATS {entry['key']}: {kit.triangle_count(gun)} tris, {len(gun.parts)} parts")
        # A little front light so flat gold and enamel faces don't read black square-on.
        kit.render_side(os.path.join(out, f"side_{entry['key']}.jpg"), front=0.3)
        ak.render_reveal(os.path.join(out, f"reveal_{entry['key']}.jpg"), entry["rarity"], entry["key"])


main()
