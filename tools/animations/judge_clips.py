"""The Judge's R6 move clips (Shared.Tables.JudgeArt.clips).

    python -P -E tools/animations/judge_clips.py

writes dev/Animations/Judge<Name>.rbxmx (KeyframeSequences, uploaded as
Animation assets) and tmp/judge_clips/poses.json (one key pose per clip for
the Blender check: blender ... --python tools/monsters/judge.py -- <out>
poses=<that json>).

Poses are authored the way a person thinks of them, in Roblox axes (-Z
ahead, +X his right), degrees, CFrame.Angles order (Rx * Ry * Rz):
  root           the torso against the root: (rx, ry, rz, x, y, z). rx < 0
                 leans forward. The hips are held where they were (the
                 translation needed is added), so the feet stay put
  Head, arms     against the torso. An arm hangs at 0; rx > 0 raises it
                 forward, rz > 0 swings it toward +X (the right arm out, the
                 left arm in). The head: rx > 0 looks up, ry > 0 turns it
                 to his left
  legs           against the ground (not the torso): 0 stands straight
                 whatever the torso does; rx > 0 swings a leg forward
In that order a hanging limb is raised forward by rx and swung sideways by
rz; ry alone only twists it about its own length (it matters once rz is
not 0). So the right arm comes in across the body with rz < 0, the left
with rz > 0.
Each is turned into its Motor6D's Transform with the R6 C0 rotations
(measured in Studio): T = C0rot^-1 * R * C0rot, and for the root
T = (N^-1 d, N^-1 R N).
"""
import json
import math
import os

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.join(ROOT, "dev", "Animations")
PREVIEW = os.path.join(ROOT, "tmp", "judge_clips")

LINEAR, CONSTANT, CUBIC = 0, 1, 5  # PoseEasingStyle (CUBIC = CubicV2)
IN, OUT_, INOUT = 0, 1, 2
IDLE, MOVEMENT, ACTION = 0, 1, 2

# R6 Motor6D C0 rotations (rows), Studio 2026-12-02.
A = [[0, 0, 1], [0, 1, 0], [-1, 0, 0]]   # Right Shoulder, Right Hip
L = [[0, 0, -1], [0, 1, 0], [1, 0, 0]]   # Left Shoulder, Left Hip
N = [[-1, 0, 0], [0, 0, 1], [0, 1, 0]]   # Neck, RootJoint
C0ROT = {"Torso": N, "Head": N, "Right Arm": A, "Left Arm": L, "Right Leg": A, "Left Leg": L}
PARENT = {"Torso": "HumanoidRootPart", "Head": "Torso", "Right Arm": "Torso", "Left Arm": "Torso",
          "Right Leg": "Torso", "Left Leg": "Torso"}
LIMBS = ["Head", "Right Arm", "Left Arm", "Right Leg", "Left Leg"]
JOINT_OF = {"Head": "Neck", "Right Arm": "Right Shoulder", "Left Arm": "Left Shoulder", "Right Leg": "Right Hip",
            "Left Leg": "Left Hip"}  # judge.py's empties
HIP = (0.0, -1.0, 0.0)  # the hips' middle, from the torso's middle
UPPER = {"Head", "Right Arm", "Left Arm"}
UPPER_ROOT = UPPER | {"Torso"}


# --- 3x3 maths ------------------------------------------------------------------

def mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)] for i in range(3)]


def tr(a):
    return [[a[j][i] for j in range(3)] for i in range(3)]


def apply(m, v):
    return tuple(sum(m[i][k] * v[k] for k in range(3)) for i in range(3))


def angles(rx, ry, rz):
    a, b, c = math.radians(rx), math.radians(ry), math.radians(rz)
    cx, sx, cy, sy, cz, sz = math.cos(a), math.sin(a), math.cos(b), math.sin(b), math.cos(c), math.sin(c)
    Rx = [[1, 0, 0], [0, cx, -sx], [0, sx, cx]]
    Ry = [[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]
    Rz = [[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]]
    return mul(mul(Rx, Ry), Rz)


I3 = angles(0, 0, 0)


# --- poses ------------------------------------------------------------------------

def solve(pose):
    """An authored pose -> {joint: (R in the parent's frame as the author sees
    it, d)} with legs moved into torso space and the hips held."""
    r = pose.get("root", (0, 0, 0, 0, 0, 0))
    r = tuple(r) + (0,) * (6 - len(r))
    R = angles(*r[:3])
    moved = apply(R, HIP)
    d = tuple(r[3 + i] - (moved[i] - HIP[i]) for i in range(3))
    out = {"Torso": (R, d)}
    for name in LIMBS:
        a = pose.get(name, (0, 0, 0))
        M = angles(*a)
        if name.endswith("Leg"):
            M = mul(tr(R), M)  # against the ground -> against the torso
        out[name] = (M, (0.0, 0.0, 0.0))
    return out


def transform(name, M, d):
    C = C0ROT[name]
    T = mul(mul(tr(C), M), C)
    p = apply(tr(C), d)
    return T, p


def merge(*poses):
    out = {}
    for p in poses:
        out.update(p)
    return out


# --- writer -------------------------------------------------------------------------

class Writer:
    def __init__(self):
        self.lines = []
        self.ref = 0

    def item(self, cls, props, indent):
        self.ref += 1
        pad = "\t" * indent
        self.lines.append(f'{pad}<Item class="{cls}" referent="RBX{self.ref}">')
        self.lines.append(f"{pad}\t<Properties>")
        for kind, name, value in props:
            if kind == "CFrame":
                T, p = value
                parts = "".join(f"<{t}>{v:.6f}</{t}>" for t, v in zip(("X", "Y", "Z"), p))
                parts += "".join(f"<R{i}{j}>{T[i][j]:.6f}</R{i}{j}>" for i in range(3) for j in range(3))
                self.lines.append(f'{pad}\t\t<CoordinateFrame name="{name}">{parts}</CoordinateFrame>')
            else:
                text = ("true" if value else "false") if kind == "bool" else value
                self.lines.append(f'{pad}\t\t<{kind} name="{name}">{text}</{kind}>')
        self.lines.append(f"{pad}\t</Properties>")

    def close(self, indent):
        self.lines.append("\t" * indent + "</Item>")


def write_clip(name, keys, loop, priority, only=None):
    """keys: [(time, pose, easing style, easing direction)]. only: the joints
    (Torso = the root joint) this clip moves; the rest weigh 0 so whatever
    plays underneath keeps them."""
    w = Writer()
    w.lines.append('<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" '
                   'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" '
                   'xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">')
    w.item("KeyframeSequence", [("string", "Name", name), ("bool", "Loop", loop),
                                ("token", "Priority", str(priority))], 1)
    for time, pose, style, direction in keys:
        solved = solve(pose)
        w.item("Keyframe", [("string", "Name", "Keyframe"), ("float", "Time", f"{time:.4f}")], 2)

        def emit(joint, indent):
            if joint == "HumanoidRootPart":
                value = (I3, (0.0, 0.0, 0.0))
            else:
                M, d = solved[joint]
                value = transform(joint, M, d)
            weight = "1" if joint != "HumanoidRootPart" and (only is None or joint in only) else "0"
            w.item("Pose", [("string", "Name", joint), ("CFrame", "CFrame", value),
                            ("token", "EasingDirection", str(direction)),
                            ("token", "EasingStyle", str(style)),
                            ("float", "Weight", weight), ("float", "MaskWeight", "0")], indent)
            for child, parent in PARENT.items():
                if parent == joint:
                    emit(child, indent + 1)
            w.close(indent)

        emit("HumanoidRootPart", 3)
        w.close(2)
    w.close(1)
    w.lines.append("</roblox>")
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, f"Judge{name}.rbxmx"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(w.lines) + "\n")


# --- the moves ------------------------------------------------------------------------

REST = {}
STANCE = {"Right Leg": (0, 0, 5), "Left Leg": (6, 0, -5)}

TAUNT_WIDE = merge(STANCE, {"root": (8, 0, 0), "Right Arm": (25, 0, 75), "Left Arm": (25, 0, -75), "Head": (22, 0, 0)})
TAUNT_HAT = merge(STANCE, {"Right Arm": (150, 0, -25), "Left Arm": (10, 0, -12), "Head": (2, 0, 0)})

AIM = merge(STANCE, {"root": (0, -25, 0), "Right Arm": (92, 0, -30), "Left Arm": (88, 0, 29), "Head": (-4, 22, 0)})
KICK = merge(AIM, {"root": (5, -25, 0), "Right Arm": (106, 0, -30), "Left Arm": (99, 0, 29), "Head": (3, 22, 0)})

SKETCH = [
    {"Left Arm": (65, 0, 20), "Right Arm": (60, 0, -30), "Head": (-18, 10, 0)},
    {"Left Arm": (66, 0, 20), "Right Arm": (55, 0, -16), "Head": (-17, 12, 0)},
    {"Left Arm": (65, 0, 20), "Right Arm": (65, 0, -40), "Head": (-19, 8, 0)},
]
SNAP_CLAP = {"Left Arm": (66, 0, 25), "Right Arm": (66, 0, -45), "Head": (-10, 6, 0)}
SNAP_THRUST = {"root": (-6, 0, 0), "Left Arm": (100, 0, 0), "Right Arm": (15, 0, 10), "Head": (4, 0, 0)}

REACH = {"root": (-18, 0, 0, 0, -0.25, 0), "Right Arm": (-35, 0, 25), "Left Arm": (40, 0, 10), "Head": (14, 0, 0),
         "Right Leg": (-14, 0, 4), "Left Leg": (22, 0, -4)}
LUNGE = {"root": (-26, 0, 0, 0, -0.45, -0.6), "Right Arm": (105, 0, -15), "Left Arm": (-30, 0, -15), "Head": (20, 0, 0),
         "Right Leg": (-32, 0, 4), "Left Leg": (36, 0, -4)}
FLING = {"root": (-12, -30, 0, 0, -0.3, -0.6), "Right Arm": (0, 0, 110), "Left Arm": (30, 0, -20), "Head": (5, -25, 0),
         "Right Leg": (-20, 0, 6), "Left Leg": (28, 0, -6)}

CROUCH = {"root": (-32, 0, 0, 0, -0.4, 0), "Right Arm": (35, 0, -10), "Left Arm": (35, 0, 10), "Head": (22, 0, 0),
          "Right Leg": (-35, 0, 6), "Left Leg": (38, 0, -6)}
STRAIN = {"root": (-24, 0, 0, 0, -0.3, 0), "Right Arm": (55, 0, -10), "Left Arm": (55, 0, 10), "Head": (18, 0, 0),
          "Right Leg": (-28, 0, 6), "Left Leg": (30, 0, -6)}
OVERHEAD = {"root": (6, 0, 0), "Right Arm": (172, 0, -8), "Left Arm": (172, 0, 8), "Head": (24, 0, 0),
            "Right Leg": (-8, 0, 6), "Left Leg": (10, 0, -6)}
THROW = {"root": (-22, 0, 0, 0, -0.2, -0.3), "Right Arm": (70, 0, -4), "Left Arm": (70, 0, 4), "Head": (0, 0, 0),
         "Right Leg": (-20, 0, 6), "Left Leg": (24, 0, -6)}
THROWN = {"root": (-4, 0, 0), "Right Arm": (15, 0, 0), "Left Arm": (15, 0, 0), "Right Leg": (-4, 0, 4), "Left Leg": (6, 0, -4)}

STUMBLE = {"root": (-10, 0, 6, 0, -0.3, 0), "Right Arm": (20, 0, 15), "Left Arm": (25, 0, -20), "Head": (-10, 0, 8),
           "Right Leg": (-6, 0, 6), "Left Leg": (10, 0, -6)}
KNEEL = {"root": (-16, 0, 0, 0, -1.2, 0), "Left Arm": (55, 0, 15), "Right Arm": (12, 0, 10), "Head": (-25, 0, 6),
         "Left Leg": (70, 0, -4), "Right Leg": (-65, 0, 4)}

BOW_A = {"Left Arm": (78, 0, -30), "Right Arm": (62, 0, -48), "Head": (-10, 8, 10)}  # up-bow: the hand in by the fiddle
BOW_B = {"Left Arm": (78, 0, -30), "Right Arm": (58, 0, 15), "Head": (-8, 4, 14)}   # down-bow: the hand out to the right
FIDDLE_POINT = {"Left Arm": (20, 0, -10), "Right Arm": (92, 0, -4), "Head": (0, 0, 0)}

POINT = {"root": (4, -10, 0), "Right Arm": (95, 0, 6), "Left Arm": (-15, 0, -8), "Head": (4, 10, 0),
         "Right Leg": (0, 0, 5), "Left Leg": (0, 0, -5)}

FLIP_READY = {"Right Arm": (65, 0, -25), "Left Arm": (-8, 0, -28), "Head": (0, 0, 0)}
FLIP_FLICK = {"Right Arm": (95, 0, -20), "Left Arm": (-8, 0, -28), "Head": (8, 0, 0)}
FLIP_WATCH = {"Right Arm": (40, 0, -10), "Left Arm": (-8, 0, -28), "Head": (20, 0, 0)}
FLIP_TOP = {"Right Arm": (35, 0, -10), "Left Arm": (-8, 0, -28), "Head": (38, 0, 0)}
FLIP_LAND = {"Right Arm": (20, 0, 8), "Left Arm": (-8, 0, -28), "Head": (5, 0, 0)}
DRAW_A = {"Right Arm": (92, 0, 0), "Left Arm": (70, 0, 35), "Head": (0, 0, 0)}
DRAW_B = {"Right Arm": (100, 0, 0), "Left Arm": (84, 0, 30), "Head": (0, 0, 0)}

REEL = {"root": (14, 0, 0, 0, 0, 0.4), "Right Arm": (-25, 0, 40), "Left Arm": (-25, 0, -40), "Head": (26, 0, 0),
        "Right Leg": (-6, 0, 6), "Left Leg": (12, 0, -6)}
HUNCH_A = {"root": (-18, 0, 6, 0, -0.3, 0), "Right Arm": (10, 0, 8), "Left Arm": (14, 0, -10), "Head": (-22, 0, 10),
           "Right Leg": (-4, 0, 6), "Left Leg": (6, 0, -6)}
HUNCH_B = merge(HUNCH_A, {"root": (-14, 0, -6, 0, -0.25, 0), "Head": (-16, 0, -10)})

BOWED = {"root": (-38, 0, 0), "Right Arm": (45, 0, -55), "Left Arm": (-15, 0, -55), "Head": (-15, 0, 0),
         "Right Leg": (-8, 0, 3), "Left Leg": (0, 0, -3)}


def held(keys, until):
    """Adds a copy of the last pose at `until` (the clip holds it)."""
    t, pose, _, _ = keys[-1]
    return keys + [(until, pose, LINEAR, INOUT)]


def k(t, pose, style=CUBIC, direction=INOUT):
    return (t, pose, style, direction)


CLIPS = {
    # name: (keys, loop, priority, only, the pose shown in the check)
    "Taunt": ([k(0, REST), k(0.45, TAUNT_WIDE), k(0.7, merge(TAUNT_WIDE, {"Head": (14, 0, 4)})),
               k(0.95, merge(TAUNT_WIDE, {"Head": (24, 0, -3)})), k(1.2, merge(TAUNT_WIDE, {"Head": (14, 0, 0)})),
               k(1.6, TAUNT_HAT), k(2.1, TAUNT_HAT), k(2.6, REST)], False, ACTION, None, TAUNT_WIDE),
    "RifleAim": (held([k(0, REST), k(0.35, AIM)], 0.7), False, ACTION, None, AIM),
    "RifleKick": ([k(0, AIM), k(0.06, KICK, CUBIC, OUT_), k(0.45, AIM)], False, ACTION, None, KICK),
    "Ledger": ([k(0, SKETCH[0]), k(0.25, SKETCH[1]), k(0.5, SKETCH[2]), k(0.75, SKETCH[1]), k(1.0, SKETCH[0])],
               True, ACTION, UPPER, SKETCH[0]),
    "LedgerSnap": (held([k(0, SKETCH[0]), k(0.1, SNAP_CLAP), k(0.22, SNAP_THRUST, CUBIC, OUT_)], 0.7), False, ACTION,
                   UPPER_ROOT, SNAP_THRUST),
    "GrabReach": (held([k(0, REST), k(0.5, REACH)], 0.8), False, ACTION, None, REACH),
    "GrabFling": ([k(0, REACH), k(0.12, LUNGE, CUBIC, OUT_), k(0.3, FLING, CUBIC, OUT_), k(0.65, FLING), k(1.2, REST)],
                  False, ACTION, None, FLING),
    "Heave": (held([k(0, REST), k(0.35, CROUCH), k(0.6, STRAIN), k(1.0, OVERHEAD, CUBIC, OUT_)], 1.55), False, ACTION,
              None, CROUCH),
    "Hurl": ([k(0, OVERHEAD), k(0.14, THROW, CUBIC, OUT_), k(0.6, THROWN)], False, ACTION, None, THROW),
    "Kneel": (held([k(0, REST), k(0.25, STUMBLE), k(0.6, KNEEL, CUBIC, OUT_)], 2.4), False, ACTION, None, KNEEL),
    "Fiddle": ([k(0, BOW_A), k(0.55, BOW_B), k(1.1, BOW_A)], True, ACTION, UPPER, BOW_A),
    "FiddlePoint": (held([k(0, BOW_A), k(0.35, FIDDLE_POINT)], 0.6), False, ACTION, UPPER, FIDDLE_POINT),
    "Point": (held([k(0, REST), k(0.35, POINT, CUBIC, OUT_)], 0.9), False, ACTION, None, POINT),
    "Flip": (held([k(0, REST), k(0.3, FLIP_READY), k(0.45, FLIP_FLICK, CUBIC, OUT_), k(0.7, FLIP_WATCH),
                   k(1.35, FLIP_TOP), k(2.2, FLIP_LAND)], 2.35), False, ACTION, UPPER, FLIP_TOP),
    "Draw": (held([k(0, FLIP_LAND), k(0.08, DRAW_A, CUBIC, OUT_), k(0.16, DRAW_B), k(0.24, DRAW_A), k(0.32, DRAW_B),
                   k(0.40, DRAW_A), k(0.48, DRAW_B), k(0.56, DRAW_A)], 1.2), False, ACTION, UPPER, DRAW_A),
    "Stagger": ([k(0, REST), k(0.15, REEL, CUBIC, OUT_), k(0.6, HUNCH_A), k(1.2, HUNCH_B), k(1.8, HUNCH_A), k(2.6, REST)],
                False, ACTION, None, REEL),
    "Bow": (held([k(0, REST), k(0.7, BOWED)], 3.0), False, ACTION, None, BOWED),
}


def preview_entry(pose):
    solved = solve(pose)
    R, d = solved["Torso"]
    entry = {"root": {"R": R, "d": d}}
    for name in LIMBS:
        entry[JOINT_OF[name]] = solved[name][0]
    return entry


def report_points():
    """Where the props end up in a few poses (root space, R6 size): the
    numbers in Shared.Monsters.Judge should match these."""
    def arm_point(pose, side, local):
        solved = solve(pose)
        R, d = solved["Torso"]
        M = solved[f"{side} Arm"][0]
        joint = (1, 0.5, 0) if side == "Right" else (-1, 0.5, 0)
        centre = (1.5, 0, 0) if side == "Right" else (-1.5, 0, 0)
        rel = tuple(centre[i] - joint[i] + local[i] for i in range(3))
        in_torso = tuple(joint[i] + apply(M, rel)[i] for i in range(3))
        return tuple(round(apply(R, in_torso)[i] + d[i], 2) for i in range(3))

    print("muzzle (aim)", arm_point(AIM, "Right", (-0.45, -3.0, -0.1)))
    print("right hand (overhead)", arm_point(OVERHEAD, "Right", (0, -1, 0)))
    print("right hand (lunge)", arm_point(LUNGE, "Right", (0, -1, 0)))
    print("right hand (draw)", arm_point(DRAW_A, "Right", (0, -1.45, -0.05)))
    print("right hand (flip)", arm_point(FLIP_FLICK, "Right", (0, -1, 0)))


def main():
    os.makedirs(PREVIEW, exist_ok=True)
    preview = []
    for name, (keys, loop, priority, only, shown) in CLIPS.items():
        write_clip(name, keys, loop, priority, only)
        preview.append({"name": name, "pose": preview_entry(shown)})
    with open(os.path.join(PREVIEW, "poses.json"), "w", encoding="utf-8") as f:
        json.dump(preview, f)
    print(f"wrote {len(CLIPS)} clips to {OUT}")
    report_points()


if __name__ == "__main__":
    main()
