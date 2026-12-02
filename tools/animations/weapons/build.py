"""Writes the weapon and tool clips (2026-12-01).

Usage (from the repo root):  python -I tools/animations/weapons/build.py [Clip ...]
Output: dev/Animations/<Clip>.rbxmx, the same files that get uploaded as
Animation assets. Prints each clip's keyframe count and its worst wrist bend
(degrees between forearm and hand; past about 60 reads as a broken wrist).

Clip groups, one module each: longguns (rifle, shotgun), melee (knife,
saber, fists, thrown), tools (lasso, mining, camp and the rest).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

from common import CLIPS, wrist_bend  # noqa: E402
import make_clips as mc  # noqa: E402

for group in ("longguns", "melee", "tools_clips"):
    if os.path.exists(os.path.join(HERE, group + ".py")):
        try:
            __import__(group)
        except Exception as e:  # one group being edited mustn't stop the others
            import traceback
            print(f"!! {group} failed to load: {e!r}", file=sys.stderr)
            traceback.print_exc(limit=3)


def worst_wrist(c):
    top = 0.0
    for _, pose, _, _ in c["keys"]:
        for side in ("Right", "Left"):
            if c["only"] is None or side + "Hand" in c["only"]:
                top = max(top, wrist_bend(pose, side))
    return top


if __name__ == "__main__":
    wanted = [a for a in sys.argv[1:] if not a.startswith("--")]
    for c in CLIPS:
        if wanted and c["name"] not in wanted:
            continue
        n = mc.write_clip(c["name"], c["keys"], c["loop"], c["priority"], c["only"])
        flag = "  <-- check the wrist" if worst_wrist(c) > 60 else ""
        print(f"{c['name']}: {n} keys, {c['keys'][-1][0]:.2f} s, loop={c['loop']}, wrist {worst_wrist(c):.0f}{flag}")
