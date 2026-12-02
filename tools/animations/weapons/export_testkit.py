"""Writes src/ReplicatedStorage/Shared/Tables/TestKit.luau (2026-12-02).

The test racks by the weapon stand (Server TestRack, Client TestKitController)
let the user take every weapon and tool and try its clips one at a time (user:
"put the tools and weapons and stuff in the weapons stand in our test world so
i can test them individually"). This turns the review reel's data into Luau:
each item's clips, the prop shapes (boxes in grip space, as in common.PROPS) and
each clip's prop timeline, so the game shows the same props at the same moments
as the reel.

Usage (after `python -I preview.py json review/clips.json`):
    python -I tools/animations/weapons/export_testkit.py
A clip shows on a rack only once it is in Config.Library (uploaded).
"""
import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
OUT = os.path.join(ROOT, "src", "ReplicatedStorage", "Shared", "Tables", "TestKit.luau")
CONFIG = os.path.join(ROOT, "src", "ReplicatedStorage", "Shared", "Movement", "Config.luau")

# What each rack holds. `idle`: looped while standing still with it; `primary`:
# what a click plays (several = a combo, in order); `air`: what a click plays
# in the air; `show`: the prop on the rack.
RACKS = [
    ("Weapons", [
        {"id": "rifle", "name": "Rifle", "show": "rifle", "idle": "RifleIdle", "primary": ["RifleShotStand"],
         "clips": ["RifleIdle", "RifleDraw", "RifleAimStand", "RifleShotStand", "RifleAim", "RifleShot", "RifleReload",
                   "LeverRush", "SteadyAim", "SteadyShot", "RifleHolster"]},
        {"id": "shotgun", "name": "Shotgun", "show": "shotgun", "idle": "ShotgunIdle", "primary": ["ShotgunShotStand"],
         "clips": ["ShotgunIdle", "ShotgunDraw", "ShotgunAimStand", "ShotgunShotStand", "ShotgunAim", "ShotgunShot",
                   "ShotgunReload", "BothBarrels", "PointBlank", "Shockwave", "ShotgunHolster"]},
        {"id": "knife", "name": "Knife", "show": None, "idle": "KnifeIdle",
         "primary": ["KnifeSlash1", "KnifeSlash2", "KnifeSlash3"], "air": "KnifeAirStab",
         "clips": ["KnifeIdle", "KnifeDraw", "KnifeSlash1", "KnifeSlash2", "KnifeSlash3", "KnifeAirStab"]},
        {"id": "fists", "name": "Fists", "show": None, "idle": "FistGuard", "primary": ["Jab", "Cross", "Uppercut"],
         "clips": ["FistGuard", "Jab", "Cross", "Uppercut"]},
        {"id": "dynamite", "name": "Dynamite", "show": "dynamite", "idle": None, "primary": ["DynamiteThrow"],
         "clips": ["DynamiteThrow"]},
        {"id": "throwingKnife", "name": "Throwing knife", "show": "throwing_knife", "idle": None,
         "primary": ["KnifeThrow"], "clips": ["KnifeThrow"]},
    ]),
    ("Tools", [
        {"id": "lasso", "name": "Lasso", "show": "lasso_coil", "idle": None, "primary": ["LassoThrow"],
         "clips": ["LassoSpin", "LassoThrow", "LassoPull", "LassoTieDown"]},
        {"id": "pick", "name": "Pickaxe", "show": "pick", "idle": "PickReady", "primary": ["PickSwing"],
         "clips": ["PickReady", "PickSwing", "PickSwingSide", "PickPowerSwing", "PickPry"]},
        {"id": "pan", "name": "Gold pan", "show": "goldpan", "idle": None, "primary": ["PanSwirl"],
         "clips": ["PanScoop", "PanSwirl", "PanShake", "PanFind"]},
        {"id": "shovel", "name": "Shovel", "show": "shovel", "idle": None, "primary": ["ShovelDig"],
         "clips": ["ShovelDig", "ShovelToss", "ShovelFind"]},
        {"id": "lantern", "name": "Lantern", "show": "lantern", "idle": None, "primary": ["LanternRaise"],
         "clips": ["LanternRaise", "LanternSignal"]},
    ]),
    ("Gear", [
        {"id": "spyglass", "name": "Spyglass", "show": "spyglass", "idle": None, "primary": ["Spyglass"],
         "clips": ["Spyglass", "SpyglassSpot"]},
        {"id": "lockpick", "name": "Lockpicks", "show": "lockpick", "idle": None, "primary": ["Lockpick"],
         "clips": ["Lockpick", "LockpickSuccess"]},
        {"id": "beartrap", "name": "Bear trap", "show": "beartrap_shut", "idle": None, "primary": ["BearTrapSet"],
         "clips": ["BearTrapSet"]},
        {"id": "tonic", "name": "Tonic", "show": "tonic", "idle": None, "primary": ["DrinkTonic"],
         "clips": ["DrinkTonic"]},
        {"id": "campkit", "name": "Camp kit", "show": "bedroll", "idle": None, "primary": ["CampKitPitch"],
         "clips": ["CampKitPitch"]},
    ]),
]


def key_of(name):
    return name[0].lower() + name[1:]


def lua(v, indent=""):
    if v is None:
        return "nil"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        r = round(float(v), 4)
        return str(int(r)) if r == int(r) else repr(r)
    if isinstance(v, str):
        return json.dumps(v)
    if isinstance(v, (list, tuple)):
        inner = ", ".join(lua(x, indent) for x in v)
        return "{ " + inner + " }" if inner else "{}"
    if isinstance(v, dict):
        pad = indent + "\t"
        rows = []
        for k, x in v.items():
            name = k if re.fullmatch(r"[A-Za-z_]\w*", k) else "[" + json.dumps(k) + "]"
            rows.append(f"{pad}{name} = {lua(x, pad)},")
        return "{\n" + "\n".join(rows) + "\n" + indent + "}" if rows else "{}"
    raise TypeError(type(v))


def main():
    data = json.load(open(os.path.join(HERE, "review", "clips.json"), encoding="utf-8"))
    clips = {c["name"]: c for c in data["clips"]}
    library = set(re.findall(r"^\t(\w+) = \{ id = \d+", open(CONFIG, encoding="utf-8").read(), re.M))

    used_props = set()
    out_clips = {}
    racks = []
    for rack_name, items in RACKS:
        out_items = []
        for item in items:
            names = [n for n in item["clips"] if n in clips and key_of(n) in library]
            if not names:
                print(f"skip {item['id']}: none of its clips is uploaded yet")
                continue
            for n in names:
                c = clips[n]
                ends = max(k[0] for k in c["keys"])
                out_clips[n] = {
                    "key": key_of(n), "label": c.get("label") or n, "loop": c["loop"], "length": ends,
                    "props": [[p, [[t, w] for t, w in tl]] for p, tl in c.get("props", [])],
                    "events": [[e[0], e[1], e[2]] for e in c.get("events", []) if e[1] in ("shot", "blast", "throw")],
                }
                for p, _ in c.get("props", []):
                    used_props.add(p)
            if item["show"] is None and item["id"] != "fists":
                # No fixed prop named (the knife's changes with its grip): the
                # first prop its idle or first clip holds.
                first = clips[item["idle"] if item["idle"] in names else names[0]].get("props", [])
                item = dict(item, show=first[0][0] if first else None)
            if item["show"]:
                used_props.add(item["show"])
            out_items.append({
                "id": item["id"], "name": item["name"], "show": item["show"],
                "idle": item["idle"] if item["idle"] in names else None,
                "primary": [n for n in item["primary"] if n in names],
                "air": item.get("air") if item.get("air") in names else None,
                "clips": names,
            })
        racks.append({"name": rack_name, "items": out_items})

    props = {}
    for name in sorted(used_props):
        p = data["props"][name]
        props[name] = {"boxes": p["boxes"], "tip": p["tip"]}
        if "stow" in p:
            props[name]["stow"] = p["stow"]

    body = lua({"racks": racks, "clips": out_clips, "props": props})
    text = f'''--[[
	TestKit: GENERATED by tools/animations/weapons/export_testkit.py from the
	review reel's data; edit the generator, not this file.

	What the test racks by the weapon stand hold (Server TestRack) and how
	each item plays (Client TestKitController):
	  racks   each rack's items: id, name, `show` (the prop on the rack),
	          `idle` (looped while standing still with it), `primary` (what a
	          click plays; several = a combo), `air` (what a click plays in the
	          air) and `clips` (every clip it has)
	  clips   by clip name: `key` in Config.Library, label, loop, length (s),
	          `props` (each prop's timeline: {{time, where}}) and `events`
	          ({{time, "shot" | "blast" | "throw", prop}})
	  props   box shapes in grip space ({{size, centre, rotation, colour}}),
	          `tip`, and `stow` (part, position, rotation) where it rides on the body

	`where` is R or L (the hand's grip), R@x,y,z,rx,ry,rz (offset from the
	grip), stow, hide, or ground:x,y,z,ry (root space, -Z ahead, the ground
	at y -3.1924).
]]

return {body}
'''
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    count = sum(len(r["items"]) for r in racks)
    print(f"{OUT}: {count} items, {len(out_clips)} clips, {len(props)} props")


if __name__ == "__main__":
    main()
