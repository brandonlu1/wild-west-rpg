"""Writes the Western movement clips as KeyframeSequence .rbxmx files.

Usage (from the repo root):  python -I tools/animations/make_clips.py
Output: dev/Animations/<Clip>.rbxmx. Rojo syncs that folder into
ServerStorage.DevAnimations for previewing in Studio; the same files are what
get uploaded to Roblox as Animation assets.

Poses are R15 joint rotations in degrees (and LowerTorso offsets in studs),
measured in Studio on 2026-11-29 (root space: -Z forward, +X right):
  upper arm / upper leg  rx+ swings forward
  right arm / right leg  rz+ moves out to the side (left side: rz-)
  lower leg              rx- bends the knee;  lower arm rx+ bends the elbow
  torso, head            rx- leans forward;  rz- leans to the right
  foot                   rx+ lifts the toes
  LowerTorso y           lowers the whole body
Rotation order matches CFrame.Angles(rx, ry, rz).

Timing follows the Anime look page: smooth cubic easing on walking and
idling; held poses that snap (Constant easing) on the dash and the landing.
Every clip bends elbows and knees.
"""
import math
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "dev", "Animations")

# Pose tree of the R15 rig: child -> parent.
PARENT = {
    "LowerTorso": "HumanoidRootPart",
    "UpperTorso": "LowerTorso",
    "Head": "UpperTorso",
    "LeftUpperArm": "UpperTorso", "LeftLowerArm": "LeftUpperArm", "LeftHand": "LeftLowerArm",
    "RightUpperArm": "UpperTorso", "RightLowerArm": "RightUpperArm", "RightHand": "RightLowerArm",
    "LeftUpperLeg": "LowerTorso", "LeftLowerLeg": "LeftUpperLeg", "LeftFoot": "LeftLowerLeg",
    "RightUpperLeg": "LowerTorso", "RightLowerLeg": "RightUpperLeg", "RightFoot": "RightLowerLeg",
}
JOINTS = list(PARENT.keys())

# PoseEasingStyle values. Measured in Studio on 2026-11-29:
#   Constant on a keyframe jumps straight to the NEXT keyframe's pose, so a
#   held pose is two copies (Linear, then Constant just before the snap).
#   Legacy Cubic has In and Out swapped; CubicV2 behaves as named.
LINEAR, CONSTANT, CUBIC = 0, 1, 5  # CUBIC here is CubicV2
IN, OUT_, INOUT = 0, 1, 2
IDLE, MOVEMENT, ACTION = 0, 1, 2


def P(rx=0.0, ry=0.0, rz=0.0, x=0.0, y=0.0, z=0.0):
    return (rx, ry, rz, x, y, z)


ZERO = P()


def add(a, b):
    return tuple(i + j for i, j in zip(a, b))


def mirror(poses):
    """Left becomes right: swap names, flip yaw, roll and sideways offset."""
    out = {}
    for name, (rx, ry, rz, x, y, z) in poses.items():
        if name.startswith("Left"):
            name = "Right" + name[4:]
        elif name.startswith("Right"):
            name = "Left" + name[5:]
        out[name] = (rx, -ry, -rz, -x, y, z)
    return out


def merge(*dicts):
    out = {}
    for d in dicts:
        for k, v in d.items():
            out[k] = add(out.get(k, ZERO), v)
    return out


# --- rbxmx writer ------------------------------------------------------------

def matrix(rx, ry, rz):
    """CFrame.Angles(rx, ry, rz) = Rx * Ry * Rz, as a row-major 3x3."""
    a, b, c = math.radians(rx), math.radians(ry), math.radians(rz)
    cx, sx, cy, sy, cz, sz = math.cos(a), math.sin(a), math.cos(b), math.sin(b), math.cos(c), math.sin(c)
    Rx = [[1, 0, 0], [0, cx, -sx], [0, sx, cx]]
    Ry = [[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]
    Rz = [[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]]

    def mul(A, B):
        return [[sum(A[i][k] * B[k][j] for k in range(3)) for j in range(3)] for i in range(3)]

    return mul(mul(Rx, Ry), Rz)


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
                rx, ry, rz, x, y, z = value
                m = matrix(rx, ry, rz)
                parts = "".join(f"<{t}>{v:.6f}</{t}>" for t, v in zip(("X", "Y", "Z"), (x, y, z)))
                parts += "".join(f"<R{i}{j}>{m[i][j]:.6f}</R{i}{j}>" for i in range(3) for j in range(3))
                self.lines.append(f'{pad}\t\t<CoordinateFrame name="{name}">{parts}</CoordinateFrame>')
            else:
                text = ("true" if value else "false") if kind == "bool" else value
                self.lines.append(f'{pad}\t\t<{kind} name="{name}">{text}</{kind}>')
        self.lines.append(f"{pad}\t</Properties>")

    def close(self, indent):
        self.lines.append("\t" * indent + "</Item>")


def write_clip(name, keys, loop, priority):
    """keys: list of (time, poses, easing_style, easing_direction)."""
    w = Writer()
    w.lines.append('<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" '
                   'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" '
                   'xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">')
    w.item("KeyframeSequence", [("string", "Name", name), ("bool", "Loop", loop),
                                ("token", "Priority", str(priority)),
                                ("float", "AuthoredHipHeight", "2")], 1)
    for time, poses, style, direction in keys:
        w.item("Keyframe", [("string", "Name", "Keyframe"), ("float", "Time", f"{time:.4f}")], 2)

        def pose(joint, indent):
            value = ZERO if joint == "HumanoidRootPart" else poses.get(joint, ZERO)
            w.item("Pose", [("string", "Name", joint), ("CFrame", "CFrame", value),
                            ("token", "EasingDirection", str(direction)),
                            ("token", "EasingStyle", str(style)),
                            ("float", "Weight", "1"), ("float", "MaskWeight", "0")], indent)
            for child in JOINTS:
                if PARENT[child] == joint:
                    pose(child, indent + 1)
            w.close(indent)

        pose("HumanoidRootPart", 3)
        w.close(2)
    w.close(1)
    w.lines.append("</roblox>")
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, f"{name}.rbxmx"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(w.lines) + "\n")
    return len(keys)


# --- cycles --------------------------------------------------------------------

def cycle(length, right_leg, right_arm, extra, smooth=CUBIC):
    """A looped 4-key gait. right_leg/right_arm/extra map a phase index (0..3) to
    poses for the right side; the left side is the right side half a cycle later."""
    keys = []
    for i in range(5):
        k = i % 4
        opposite = (k + 2) % 4
        right = merge(right_leg[k], right_arm[k])
        left = mirror(merge(right_leg[opposite], right_arm[opposite]))
        keys.append((length * i / 4, merge(right, left, extra[k]), smooth, INOUT))
    return keys


def leg(hip, knee, foot, spread=0.0):
    return {"RightUpperLeg": P(rx=hip, rz=spread), "RightLowerLeg": P(rx=knee), "RightFoot": P(rx=foot, rz=-spread)}


def arm(shoulder, elbow, out_=0.0, hand=0.0):
    return {"RightUpperArm": P(rx=shoulder, rz=out_), "RightLowerArm": P(rx=elbow), "RightHand": P(rz=hand)}


def walk():
    hips, knees, feet = [25, 2, -20, 8], [-6, -14, -12, -50], [12, 2, -18, 10]
    shoulders, elbows = [-18, -2, 18, 2], [12, 16, 24, 16]
    twist, bob = [-5, 0, 5, 0], [-0.07, 0.03, -0.07, 0.03]
    legs = [leg(hips[k], knees[k], feet[k], 2) for k in range(4)]
    arms = [arm(shoulders[k], elbows[k], 5, -6) for k in range(4)]
    extra = [{
        "LowerTorso": P(ry=-twist[k] * 0.8, y=bob[k]),
        "UpperTorso": P(rx=-3, ry=twist[k] * 1.8),
        "Head": P(rx=2, ry=-twist[k]),
    } for k in range(4)]
    return cycle(1.0, legs, arms, extra)


def run():
    # Stride sized so the planted foot slides back at about 12.5 studs/s
    # (measured in Studio); players move at 16, so it plays at about 1.3x.
    hips, knees, feet = [50, 10, -35, 26], [-14, -40, -24, -112], [12, 4, -32, 8]
    shoulders, elbows = [-40, -8, 42, 8], [78, 88, 92, 86]
    twist, bob = [-9, 0, 9, 0], [-0.05, -0.22, -0.05, -0.22]
    legs = [leg(hips[k], knees[k], feet[k], 1) for k in range(4)]
    arms = [arm(shoulders[k], elbows[k], 8) for k in range(4)]
    extra = [{
        "LowerTorso": P(ry=-twist[k] * 0.75, y=bob[k]),
        "UpperTorso": P(rx=-12, ry=twist[k] * 1.75),
        "Head": P(rx=10, ry=-twist[k]),
    } for k in range(4)]
    return cycle(0.6, legs, arms, extra)


# --- single poses ---------------------------------------------------------------

SEGMENT = 1.15  # studs, R15 hip-to-knee and knee-to-ankle (fits the Studio measurements)


def stance(knee=10.0):
    """Soft-kneed stance, feet a little apart. The hips drop exactly as much as
    the bent legs shorten, so the feet stay on the ground."""
    thigh, shin = knee * 0.6, knee * 0.4  # thigh forward, shin back: the foot stays under the hip
    drop = SEGMENT * (1 - math.cos(math.radians(thigh))) + SEGMENT * (1 - math.cos(math.radians(shin)))
    one = {"RightUpperLeg": P(rx=thigh, rz=4), "RightLowerLeg": P(rx=-knee), "RightFoot": P(rx=shin, rz=-4)}
    return merge(one, mirror(one), {"LowerTorso": P(y=-drop)})


def idle():
    base = merge(stance(), {
        "UpperTorso": P(rx=-2), "Head": P(rx=2),
        "RightUpperArm": P(rx=6, rz=10), "RightLowerArm": P(rx=22), "RightHand": P(rz=-8),
        "LeftUpperArm": P(rx=2, rz=-6), "LeftLowerArm": P(rx=12),
    })
    breathe_right = {"UpperTorso": P(rx=-1.5, rz=-1), "LowerTorso": P(rz=-1), "RightUpperLeg": P(rz=1),
                     "LeftUpperLeg": P(rz=1), "RightUpperArm": P(rz=1.5), "Head": P(ry=7)}
    breathe_left = {"UpperTorso": P(rx=-1.5, rz=1), "LowerTorso": P(rz=1), "RightUpperLeg": P(rz=-1),
                    "LeftUpperLeg": P(rz=-1), "RightHand": P(rz=-4), "Head": P(ry=-5)}
    return [
        (0.0, base, CUBIC, INOUT),
        (1.0, merge(base, breathe_right), CUBIC, INOUT),
        (2.0, base, CUBIC, INOUT),
        (3.0, merge(base, breathe_left), CUBIC, INOUT),
        (4.0, base, CUBIC, INOUT),
    ]


def dash(lunge, length=0.35):
    """Crouch, snap to the lunge, hold it, then settle (hold-then-snap timing)."""
    crouch = merge(stance(knee=28), {"UpperTorso": P(rx=-12), "Head": P(rx=10),
                                                "RightUpperArm": P(rx=-10), "LeftUpperArm": P(rx=-10)})
    settle = merge(stance(knee=14), {"UpperTorso": P(rx=-4)})
    return [
        (0.0, crouch, LINEAR, IN),
        (0.035, crouch, CONSTANT, IN),  # hold the crouch, then snap
        (0.04, lunge, LINEAR, IN),
        (0.22, lunge, CUBIC, OUT_),  # hold the lunge, then ease out fast
        (length, settle, CUBIC, OUT_),
    ]


def dash_forward():
    return dash({
        "LowerTorso": P(rx=-8, y=-0.25), "UpperTorso": P(rx=-28), "Head": P(rx=30),
        "RightUpperLeg": P(rx=50), "RightLowerLeg": P(rx=-45), "RightFoot": P(rx=5),
        "LeftUpperLeg": P(rx=-30), "LeftLowerLeg": P(rx=-55), "LeftFoot": P(rx=-20),
        "RightUpperArm": P(rx=-55, rz=18), "RightLowerArm": P(rx=25),
        "LeftUpperArm": P(rx=-55, rz=-18), "LeftLowerArm": P(rx=25),
    })


def dash_back():
    return dash({
        "LowerTorso": P(y=-0.15), "UpperTorso": P(rx=8), "Head": P(rx=-5),
        "RightUpperLeg": P(rx=30), "RightLowerLeg": P(rx=-40), "RightFoot": P(rx=10),
        "LeftUpperLeg": P(rx=10), "LeftLowerLeg": P(rx=-60), "LeftFoot": P(rx=25),
        "RightUpperArm": P(rx=35, rz=12), "RightLowerArm": P(rx=40),
        "LeftUpperArm": P(rx=35, rz=-12), "LeftLowerArm": P(rx=40),
    })


def dash_right_poses():
    return {
        "LowerTorso": P(rz=-12, y=-0.12), "UpperTorso": P(rx=-6, rz=-8), "Head": P(rz=15),
        "RightUpperLeg": P(rx=10, rz=25), "RightLowerLeg": P(rx=-35), "RightFoot": P(rz=-20),
        "LeftUpperLeg": P(rx=-5, rz=8), "LeftLowerLeg": P(rx=-20), "LeftFoot": P(rz=4),
        "RightUpperArm": P(rx=10, rz=20), "RightLowerArm": P(rx=40),
        "LeftUpperArm": P(rx=-10, rz=-55), "LeftLowerArm": P(rx=20),
    }


def jump():
    pose = {
        "UpperTorso": P(rx=-5), "Head": P(rx=3),
        "RightUpperLeg": P(rx=45), "RightLowerLeg": P(rx=-70), "RightFoot": P(rx=10),
        "LeftUpperLeg": P(rx=-8), "LeftLowerLeg": P(rx=-20), "LeftFoot": P(rx=-15),
        "RightUpperArm": P(rx=35, rz=25), "RightLowerArm": P(rx=30),
        "LeftUpperArm": P(rx=20, rz=-30), "LeftLowerArm": P(rx=30),
    }
    reach = merge(pose, {"RightUpperArm": P(rx=6), "LeftUpperArm": P(rx=6)})
    return [(0.0, pose, CUBIC, INOUT), (0.3, reach, CUBIC, INOUT), (0.6, pose, CUBIC, INOUT)]


def fall():
    a = {
        "UpperTorso": P(rx=2), "Head": P(rx=-4),
        "RightUpperLeg": P(rx=20, rz=4), "RightLowerLeg": P(rx=-35), "RightFoot": P(rx=-10),
        "LeftUpperLeg": P(rx=-5, rz=-4), "LeftLowerLeg": P(rx=-25), "LeftFoot": P(rx=-15),
        "RightUpperArm": P(rx=10, rz=75), "RightLowerArm": P(rx=25),
        "LeftUpperArm": P(rx=10, rz=-70), "LeftLowerArm": P(rx=25),
    }
    b = merge(a, {"RightUpperArm": P(rz=10), "LeftUpperArm": P(rz=-12),
                  "RightUpperLeg": P(rx=-10), "LeftUpperLeg": P(rx=14)})
    return [(0.0, a, CUBIC, INOUT), (0.4, b, CUBIC, INOUT), (0.8, a, CUBIC, INOUT)]


def land():
    one = {"RightUpperLeg": P(rx=45, rz=6), "RightLowerLeg": P(rx=-80), "RightFoot": P(rx=35, rz=-6),
           "RightUpperArm": P(rx=20, rz=15), "RightLowerArm": P(rx=20)}
    squat = merge(one, mirror(one), {"LowerTorso": P(y=-0.48), "UpperTorso": P(rx=-18), "Head": P(rx=18)})
    settle = stance(knee=10)
    return [(0.0, squat, LINEAR, IN), (0.08, squat, CUBIC, OUT_), (0.3, settle, CUBIC, OUT_)]


# Hip height (LowerTorso y, studs) for each Roll keyframe, measured in Studio so
# the lowest point of the body touches the ground at every key. Re-measure if
# the roll poses below change; with the list empty the hips stay at 0.
# With these the body stays within 0.25 studs of the ground for the whole clip.
ROLL_GROUND_Y = [0.01, -0.23, 0.85, 0.98, -0.48, -1.54, -1.68, -1.40, -0.50, -0.74, -0.18, -0.01]


def roll():
    """Forward tumble: a dive, a tight tucked roll over the right shoulder, up
    onto one knee with a hand on the ground, then stand. The whole body turns
    once around the hips (LowerTorso rx goes from 0 to -360)."""

    def body(angle, tilt, waist, head, r_leg, l_leg, r_arm, l_arm):
        return {
            "LowerTorso": P(rx=angle, rz=tilt),
            "UpperTorso": P(rx=waist), "Head": P(rx=head),
            "RightUpperLeg": P(rx=r_leg[0]), "RightLowerLeg": P(rx=r_leg[1]), "RightFoot": P(rx=r_leg[2]),
            "LeftUpperLeg": P(rx=l_leg[0]), "LeftLowerLeg": P(rx=l_leg[1]), "LeftFoot": P(rx=l_leg[2]),
            "RightUpperArm": P(rx=r_arm[0], rz=r_arm[1]), "RightLowerArm": P(rx=r_arm[2]),
            "LeftUpperArm": P(rx=l_arm[0], rz=l_arm[1]), "LeftLowerArm": P(rx=l_arm[2]),
        }

    tuck_leg = (115, -125, 10)
    stations = [
        # time, pose: spin, shoulder tilt, waist curl, head, right leg, left leg, right arm, left arm
        (0.00, body(-12, 0, -15, 5, (18, -30, 12), (18, -30, 12), (-25, 6, 15), (-25, -6, 15))),  # wind-up crouch
        (0.09, body(-70, -4, -20, -10, (35, -15, -30), (75, -70, 0), (115, 8, 20), (115, -8, 20))),  # dive, hands down
        (0.20, body(-160, -12, -40, -35, tuck_leg, tuck_leg, (75, -5, 80), (75, 5, 80))),  # upside down, tucked
        (0.31, body(-250, -8, -40, -35, tuck_leg, tuck_leg, (75, -5, 80), (75, 5, 80))),  # over the back
        (0.42, body(-325, -3, -35, -10, (100, -115, 5), (105, -110, 10), (50, 5, 40), (30, -25, 30))),  # feet come under
        # one knee, hand planted: the hips tip 15 degrees past upright (-375) and the waist folds
        (0.52, body(-375, 0, -50, 50, (10, -105, -35), (100, -95, 10), (60, 10, 5), (-20, -40, 35))),
        (0.70, body(-360, 0, -4, 0, (8.4, -14, 5.6), (8.4, -14, 5.6), (0, 0, 0), (0, 0, 0))),  # standing, knees soft
    ]

    def halfway(a, b):
        return {joint: tuple((u + v) / 2 for u, v in zip(a[joint], b[joint])) for joint in a}

    keys = []
    for i, (time, pose) in enumerate(stations):
        keys.append((time, pose))
        if 1 <= i < len(stations) - 1:  # an extra key mid-spin keeps the body on the ground between stations
            next_time, next_pose = stations[i + 1]
            keys.append(((time + next_time) / 2, halfway(pose, next_pose)))

    # The spin runs at a steady rate (Linear); standing up from the knee eases
    # in, then out (the last three keys).
    out = []
    for i, (time, pose) in enumerate(keys):
        hips = ROLL_GROUND_Y[i] if len(ROLL_GROUND_Y) == len(keys) else 0.0
        rx, ry, rz = pose["LowerTorso"][:3]
        pose = dict(pose, LowerTorso=(rx, ry, rz, 0.0, hips, 0.0))
        if i == len(keys) - 3:
            out.append((time, pose, CUBIC, IN))
        elif i >= len(keys) - 2:
            out.append((time, pose, CUBIC, OUT_))
        else:
            out.append((time, pose, LINEAR, IN))
    return out


CLIPS = [
    ("Roll", roll(), False, ACTION),
    ("Idle", idle(), True, IDLE),
    ("Walk", walk(), True, MOVEMENT),
    ("Run", run(), True, MOVEMENT),
    ("Jump", jump(), True, MOVEMENT),
    ("Fall", fall(), True, MOVEMENT),
    ("Land", land(), False, ACTION),
    ("DashForward", dash_forward(), False, ACTION),
    ("DashBack", dash_back(), False, ACTION),
    ("DashRight", dash(dash_right_poses()), False, ACTION),
    ("DashLeft", dash(mirror(dash_right_poses())), False, ACTION),
]

def lua_table():
    """The same clips as one compact Lua table, for building them inside Studio
    (preview without a Rojo restart). Only non-zero joint values are kept."""
    def num(v):
        s = f"{v:.2f}".rstrip("0").rstrip(".")
        return "0" if s in ("-0", "") else s

    only = [a for a in sys.argv[1:] if not a.startswith("--")]
    parts = ["{"]
    for name, keys, loop, priority in CLIPS:
        if only and name not in only:
            continue
        ks = []
        for time, poses, style, direction in keys:
            joints = []
            for joint in JOINTS:
                value = poses.get(joint, ZERO)
                if any(abs(v) > 1e-6 for v in value):
                    joints.append(f"{joint}={{{','.join(num(v) for v in value)}}}")
            ks.append(f"{{{num(time)},{style},{direction},{{{','.join(joints)}}}}}")
        parts.append(f"{name}={{loop={'true' if loop else 'false'},priority={priority},keys={{{','.join(ks)}}}}},")
    parts.append("}")
    return "".join(parts)


if __name__ == "__main__":
    if "--lua" in sys.argv:
        print(lua_table())
        sys.exit(0)
    for name, keys, loop, priority in CLIPS:
        n = write_clip(name, keys, loop, priority)
        print(f"{name}: {n} keyframes, loop={loop}")
    sys.exit(0)
