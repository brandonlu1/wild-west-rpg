"""Exports the rebuilt movement clips, before and after, for the movement review page.

Usage (from the repo root):
    python -I tools/animations/movement_review/export.py <old make_clips dir> <out clips.json>

<old make_clips dir> holds the previous make_clips.py (for example from
`git show main:tools/animations/make_clips.py`). The page scrolls the ground
under each clip at the speed the character really travels: the clip's ground
speed for runs, and the roll's push curve (Roll.luau) for rolls, so foot slide
and the tumble-to-travel timing can be judged.
"""
import importlib.util
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ANIM = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(ANIM, "weapons"))

from common import RIG  # noqa: E402

OLD_DIR, OUT = sys.argv[1:3]

# The roll's push before and after the 2026-12-06 change (Config.Roll).
OLD_ROLL_PUSH = {"kind": "quad", "peak": 30.0, "duration": 0.6}
NEW_ROLL_PUSH = {"kind": "pow", "peak": 60.0, "duration": 0.45, "exp": 1.25}


def load(name, folder):
    spec = importlib.util.spec_from_file_location(name, os.path.join(folder, "make_clips.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def keys_json(keys):
    out = []
    for t, poses, style, direction in keys:
        out.append([round(t, 4), style, direction,
                    {j: [round(v, 4) for v in poses[j]] for j in poses if any(abs(v) > 1e-6 for v in poses[j])}])
    return out


def clip(module, builder, *, name, group, label, desc, loop, priority, ground):
    return {"name": name, "group": group, "label": label, "desc": desc, "loop": loop, "priority": priority,
            "only": None, "keys": keys_json(getattr(module, builder)()), "props": [], "events": [], "base": None,
            "ground": ground}


old = load("make_clips_old", OLD_DIR)
new = load("make_clips_new", ANIM)
run_ground = {"kind": "constant", "speed": new.RUN_ANIME_SPEED}

PAIRS = [
    ("Run", "run_power", "PowerRun", True, new.MOVEMENT, run_ground, run_ground,
     "The everyday run, 0.42 s a stride (12.6 frames a step), even timing, heel lifted about 1 stud.",
     "12 frames a step. The arms pump hard and hold at each end (fist up by the chin, elbow high behind), snapping through the middle; the heel folds up toward the seat and the knee drives high; the hips sink onto each foot; the flight is held a beat. Elbows stay in, shoulders stay square. Feet stay planted at 18 studs a second."),
    ("Naruto sprint", "run_anime_guns", "AnimeSprint", True, new.MOVEMENT, run_ground, run_ground,
     "The arms-swept-back sprint: 32 degrees of lean, arms about 20 degrees above level, even timing.",
     "Measured from Naruto himself (Naruto Shippuden OP12, Naruto OP5): 48 degrees of lean, both arms straight back near level and nearly still, chin up, heel kicked toward hip height, the flight held a beat. 12 frames a step."),
    ("Jump", "jump_anime", "AnimeJump", True, new.MOVEMENT, None, None,
     "The leap: the knee is already up on the first frame, so the take-off never reads.",
     "Leaves on the press frame in a stretched launch pose (legs long, toes pointed, pistols swept back) held 4 frames, then snaps into a bigger leap: the knee driven above the hip, the trailing leg long, the chest arched, the pistols swept back and up. The fall clip takes over at 0.31 s as before."),
    ("Roll", ("roll", "lunge_roll"), "Roll", False, new.ACTION, OLD_ROLL_PUSH, NEW_ROLL_PUSH,
     "A steady tumble, about 12 degrees a frame, on a push of 30 studs a second easing as 1 - t^2 over 0.6 s: the body is still sliding when it kneels.",
     "Lunge roll: a low lunge off the left foot into one straight superman line (about 0.85 studs up, held), the nose tipping down only as it falls, hands first at 0.23 s, then a diagonal shoulder roll at about 20 degrees a frame into a held kneel at 0.48 s. The push peaks at 60 studs a second and falls as (1 - t)^1.25 over 0.45 s: the same 12 studs, about 80% covered in the air."),
]

clips = []
for group, builder, base, loop, priority, old_ground, new_ground, old_desc, new_desc in PAIRS:
    old_builder, new_builder = builder if isinstance(builder, tuple) else (builder, builder)
    clips.append(clip(old, old_builder, name=f"{base} before", group=group, label="Before", desc=old_desc,
                      loop=loop, priority=priority, ground=old_ground))
    clips.append(clip(new, new_builder, name=f"{base} after", group=group, label="After (rules)", desc=new_desc,
                      loop=loop, priority=priority, ground=new_ground))
clips.append(clip(new, "idle_anime", name="AnimeIdle", group="Base", label="Idle", desc="", loop=True,
                  priority=new.IDLE, ground=None))

with open(OUT, "w", encoding="utf-8") as f:
    json.dump({"rig": RIG, "props": {}, "clips": clips}, f, separators=(",", ":"))
print(OUT, len(clips), "clips")
