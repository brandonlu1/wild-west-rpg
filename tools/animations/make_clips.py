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
import json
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


def write_clip(name, keys, loop, priority, only=None):
    """keys: list of (time, poses, easing_style, easing_direction).
    only: the joints this clip moves; the rest get weight 0, so whatever plays
    underneath (the run, the idle) keeps them. None means every joint."""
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
                            ("float", "Weight", "1" if only is None or joint in only else "0"),
                            ("float", "MaskWeight", "0")], indent)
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


# --- ground fitting -------------------------------------------------------------
# Forward kinematics on the measured R15 rig (weapons/rig_r15.json, the same
# rig weapons/common.fk uses), so a clip can put the lowest point of the body
# exactly on the ground, or a set height above it, at every key.
RIG_R15_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "weapons", "rig_r15.json")
with open(RIG_R15_FILE, encoding="utf-8") as _rig_file:
    RIG_R15 = json.load(_rig_file)
FK_PARTS = ["LowerTorso", "UpperTorso", "Head",
            "RightUpperArm", "RightLowerArm", "RightHand", "LeftUpperArm", "LeftLowerArm", "LeftHand",
            "RightUpperLeg", "RightLowerLeg", "RightFoot", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot"]
BOX_CORNERS = [(sx, sy, sz) for sx in (-0.5, 0.5) for sy in (-0.5, 0.5) for sz in (-0.5, 0.5)]


def lowest_point(pose):
    """The lowest y (root space) of any body part's box for `pose`."""
    frames = {"HumanoidRootPart": ([[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]], [0.0, 0.0, 0.0])}
    low = math.inf
    for part in FK_PARTS:
        joint = RIG_R15["joints"][part]
        R0, p0 = frames[joint["p0"]]
        v = tuple(pose.get(part, ZERO)) + (0.0,) * (6 - len(pose.get(part, ZERO)))
        Rt = matrix(v[0], v[1], v[2])
        back = _apply(Rt, [-c for c in joint["c1"]])
        local = [joint["c0"][k] + v[3 + k] + back[k] for k in range(3)]
        R = _mul(R0, Rt)
        p = [p0[k] + d for k, d in enumerate(_apply(R0, local))]
        frames[part] = (R, p)
        size = RIG_R15["parts"][part]["size"]
        for corner in BOX_CORNERS:
            offset = _apply(R, [corner[k] * size[k] for k in range(3)])
            low = min(low, p[1] + offset[1])
    return low


def sit_on_ground(pose, clearance=0.0):
    """`pose` with LowerTorso moved up or down so its lowest point is `clearance` studs above the ground."""
    lt = tuple(pose["LowerTorso"]) + (0.0,) * (6 - len(pose["LowerTorso"]))
    level = dict(pose, LowerTorso=(lt[0], lt[1], lt[2], lt[3], 0.0, lt[5]))
    lift = RIG_GROUND + clearance - lowest_point(level)
    return dict(pose, LowerTorso=(lt[0], lt[1], lt[2], lt[3], lift, lt[5]))


# --- the roll -----------------------------------------------------------------
# Lunge roll (user, 2026-12-06: "maybe the roll becomes a lunge roll?"). A dive
# roll in the anime way (see the anime-movement-animation skill): a low lunge
# in one straight superman line, the nose tipping down only as it falls, the
# hands landing first, then a diagonal shoulder roll that comes up running.
# The lift into the air is in the clip only; the character's physics and
# hitboxes stay on the ground and the push (Config.Roll) is unchanged: it has
# covered about 80% of its 12 studs by the hand plant at 0.23 s.
LUNGE_APEX = 0.85  # studs between the body's lowest point and the ground at the top of the lunge
LUNGE_FALLING = 0.45  # the same as the nose tips down


def lunge_roll():
    def body(spin, waist, head, r_leg, l_leg, r_arm, l_arm):
        return {
            "LowerTorso": P(rx=spin[0], ry=spin[1], rz=spin[2]),
            "UpperTorso": P(rx=waist[0], ry=waist[1]), "Head": P(rx=head[0], ry=head[1], rz=head[2]),
            "RightUpperLeg": P(rx=r_leg[0]), "RightLowerLeg": P(rx=r_leg[1]), "RightFoot": P(rx=r_leg[2]),
            "LeftUpperLeg": P(rx=l_leg[0]), "LeftLowerLeg": P(rx=l_leg[1]), "LeftFoot": P(rx=l_leg[2]),
            "RightUpperArm": P(rx=r_arm[0], rz=r_arm[1]), "RightLowerArm": P(rx=r_arm[2]),
            "LeftUpperArm": P(rx=l_arm[0], rz=l_arm[1]), "LeftLowerArm": P(rx=l_arm[2]),
        }

    tuck_leg = (115, -125, 10)
    wrap_arm = (40, -45, 90)  # right arm swept under and across the belly
    hug_arm = (75, 5, 80)  # left arm around the knees
    # time, pose, clearance (None: a tumble key, sitting on the ground), easing to the next key
    stations = [
        # coil: deep lunge on the right leg, the left pushing, arms swung back (the push is already moving)
        (0.00, body((-30, 0, 0), (-10, 0), (20, 0, 0), (70, -95, 15), (-20, -35, -30), (-45, 10, 20), (-45, -10, 20)), 0.0, CUBIC, OUT_),
        # launch: driven off the left foot, arms thrown forward, eyes ahead
        (0.05, body((-62, 0, 0), (-6, 0), (45, 0, 0), (20, -20, -30), (-30, -5, -45), (150, 12, 10), (150, -12, 10)), 0.0, CUBIC, OUT_),
        # the lunge: one straight line from fingertips to pointed toes, held
        (0.11, body((-84, 0, 0), (-2, 0), (62, 0, 0), (-4, -12, -45), (-10, -8, -48), (172, 10, 4), (172, -10, 4)), LUNGE_APEX, CUBIC, IN),
        # still flying, the nose tipping down as it falls, heels lifting
        (0.18, body((-98, 0, 0), (-4, 0), (55, 0, 0), (0, -18, -45), (-6, -12, -45), (168, 10, 10), (168, -10, 10)), LUNGE_FALLING, LINEAR, IN),
        # hands first: arms reaching for the ground, chin coming down
        (0.23, body((-112, 0, 0), (-12, 0), (25, 0, 0), (12, -40, -40), (4, -30, -40), (150, 14, 30), (150, -14, 30)), 0.0, CUBIC, OUT_),
        # the elbows give and the right shoulder turns under for the diagonal roll
        (0.26, body((-130, 20, 18), (-30, 8), (-40, 15, 25), (70, -90, 0), (55, -80, 0), (95, -25, 85), (110, -8, 60)), 0.0, LINEAR, IN),
        # upside down on the right shoulder, tucked
        (0.29, body((-160, 42, 38), (-46, 10), (-72, 28, 42), tuck_leg, tuck_leg, wrap_arm, hug_arm), None, LINEAR, IN),
        # across the back toward the left hip
        (0.35, body((-250, 34, 28), (-46, 6), (-72, 20, 42), tuck_leg, tuck_leg, wrap_arm, hug_arm), None, LINEAR, IN),
        # feet come under, body squaring up
        (0.41, body((-325, 14, 4), (-35, 0), (-10, 5, 0), (100, -115, 5), (105, -110, 10), (50, 5, 40), (30, -25, 30)), None, CUBIC, OUT_),
        # one knee, hand planted, held a beat
        (0.48, body((-375, 0, 0), (-50, 0), (50, 0, 0), (10, -105, -35), (100, -95, 10), (60, 10, 5), (-20, -40, 35)), 0.0, CUBIC, IN),
        # standing, knees soft
        (0.70, body((-360, 0, 0), (-4, 0), (0, 0, 0), (8.4, -14, 5.6), (8.4, -14, 5.6), (0, 0, 0), (0, 0, 0)), 0.0, CUBIC, OUT_),
    ]

    def halfway(a, b):
        return {joint: tuple((u + v) / 2 for u, v in zip(a[joint], b[joint])) for joint in a}

    keys = []
    for i, (time, pose, clearance, style, direction) in enumerate(stations):
        keys.append((time, sit_on_ground(pose, clearance or 0.0), style, direction))
        # Mid-tumble, an extra key on the ground keeps the body from sinking or
        # floating between the stations of the spin.
        if clearance is None and i + 1 < len(stations):
            next_time, next_pose = stations[i + 1][0], stations[i + 1][1]
            keys.append(((time + next_time) / 2, sit_on_ground(halfway(pose, next_pose)), LINEAR, IN))
    return keys


ACTION2, ACTION3, ACTION4 = 3, 4, 5


def bump(p, centre, width):
    """A smooth hill from 0 up to 1 and back, centred on phase `centre` and
    `width` wide on each side. Phase wraps around at 1."""
    d = abs((p - centre + 0.5) % 1.0 - 0.5)
    return 0.0 if d >= width else 0.5 * (1 + math.cos(math.pi * d / width))


# --- planted feet (inverse kinematics) -----------------------------------------
# The default R15 rig, measured in Studio on 2026-11-29. Studs, root space:
# +X right, +Y up, -Z forward, the HumanoidRootPart's centre at the origin.
# Standing, the legs are perfectly straight: hip to ankle is 1.93 studs.
RIG_ROOT_JOINT = (0.0, -1.0, 0.0)  # the point LowerTorso turns about
RIG_HIP = (0.4979, 0.0, 0.0)  # right hip joint, from the root joint
RIG_THIGH = 0.9205  # hip to knee
RIG_SHIN = 1.0098  # knee to ankle
RIG_ANKLE_HEIGHT = 0.262  # ankle joint above the sole
RIG_FOOT_HALF = 0.5  # the sole reaches this far in front of and behind the ankle
RIG_GROUND = -3.1924  # the ground


def _mul(A, B):
    return [[sum(A[i][k] * B[k][j] for k in range(3)) for j in range(3)] for i in range(3)]


def _apply(M, v):
    return [sum(M[i][k] * v[k] for k in range(3)) for i in range(3)]


def _transpose(M):
    return [[M[j][i] for j in range(3)] for i in range(3)]


def _euler(M):
    """The (rx, ry, rz) in degrees for which matrix(rx, ry, rz) is M."""
    ry = math.asin(max(-1.0, min(1.0, M[0][2])))
    rx = math.atan2(-M[1][2], M[2][2])
    rz = math.atan2(-M[0][1], M[0][0])
    return math.degrees(rx), math.degrees(ry), math.degrees(rz)


def smooth(a, b, p):
    """0 before a, 1 after b, an eased rise between."""
    t = max(0.0, min(1.0, (p - a) / (b - a)))
    return t * t * (3 - 2 * t)


def _right_ankle(pelvis, turnout, q):
    """Where the right ankle ends up for a LowerTorso pose `pelvis` and leg
    angles q = (thigh rx, thigh rz, knee rx). Also returns the shin's rotation."""
    Rp = matrix(*pelvis[:3])
    hip = _apply(Rp, RIG_HIP)
    hip = [RIG_ROOT_JOINT[i] + pelvis[3 + i] + hip[i] for i in range(3)]
    Rthigh = _mul(Rp, matrix(q[0], turnout, q[1]))
    knee = [hip[i] + v for i, v in enumerate(_apply(Rthigh, (0.0, -RIG_THIGH, 0.0)))]
    Rshin = _mul(Rthigh, matrix(q[2], 0.0, 0.0))
    ankle = [knee[i] + v for i, v in enumerate(_apply(Rshin, (0.0, -RIG_SHIN, 0.0)))]
    return ankle, Rshin


def _right_ankle_turned(pelvis, turn, q):
    """_right_ankle for a leg turned at the hip: the thigh is turned `turn`
    degrees about the upright first, then pitched q[0] and rolled q[1] in
    that turned frame, so a leg turned sideways still swings along the way
    it is turned. (In _right_ankle the pitch comes first and is always about
    the hips' side-to-side line, and by a turn of 70 degrees the roll has
    come round to nearly the same line: the leg can no longer reach
    sideways at all.)"""
    Rp = matrix(*pelvis[:3])
    hip = _apply(Rp, RIG_HIP)
    hip = [RIG_ROOT_JOINT[i] + pelvis[3 + i] + hip[i] for i in range(3)]
    Rthigh = _mul(Rp, _mul(matrix(0.0, turn, 0.0), matrix(q[0], 0.0, q[1])))
    knee = [hip[i] + v for i, v in enumerate(_apply(Rthigh, (0.0, -RIG_THIGH, 0.0)))]
    Rshin = _mul(Rthigh, matrix(q[2], 0.0, 0.0))
    ankle = [knee[i] + v for i, v in enumerate(_apply(Rshin, (0.0, -RIG_SHIN, 0.0)))]
    return ankle, Rshin


def turned_thigh(turn, q):
    """The UpperLeg pose angles (rx, ry, rz) for a _right_ankle_turned answer."""
    return _euler(_mul(matrix(0.0, turn, 0.0), matrix(q[0], 0.0, q[1])))


def leg_ik(pelvis, target, turnout, guess, _right_ankle=None):
    """Leg angles that put the right ankle exactly on `target`. Newton steps
    from `guess` (the neighbouring frame's answer), knee kept bending forward.
    `_right_ankle`: how the angles make a leg (default: the function of that
    name; _right_ankle_turned for a leg turned at the hip)."""
    _right_ankle = _right_ankle or globals()["_right_ankle"]
    q = list(guess)
    for _ in range(80):
        ankle, _ = _right_ankle(pelvis, turnout, q)
        err = [ankle[i] - target[i] for i in range(3)]
        if max(abs(e) for e in err) < 1e-7:
            break
        cols = []
        for j in range(3):
            dq = list(q)
            dq[j] += 0.01
            moved, _ = _right_ankle(pelvis, turnout, dq)
            cols.append([(moved[i] - ankle[i]) / 0.01 for i in range(3)])
        J = [[cols[j][i] for j in range(3)] for i in range(3)]

        def det(M):
            return (M[0][0] * (M[1][1] * M[2][2] - M[1][2] * M[2][1])
                    - M[0][1] * (M[1][0] * M[2][2] - M[1][2] * M[2][0])
                    + M[0][2] * (M[1][0] * M[2][1] - M[1][1] * M[2][0]))

        d = det(J)
        if abs(d) < 1e-12:
            q[2] -= 5.0  # a dead-straight leg has no answer; bend the knee and retry
            continue
        step = []
        for j in range(3):
            Mj = [[(-err[i] if k == j else J[i][k]) for k in range(3)] for i in range(3)]
            step.append(det(Mj) / d)
        biggest = max(abs(s) for s in step)
        scale = min(1.0, 12.0 / biggest) if biggest > 0 else 1.0
        q = [q[j] + step[j] * scale for j in range(3)]
        q[2] = min(q[2], -1.0)
    ankle, Rshin = _right_ankle(pelvis, turnout, q)
    miss = max(abs(ankle[i] - target[i]) for i in range(3))
    if miss > 1e-3:
        raise ValueError(f"foot target out of reach by {miss:.3f} studs")
    return q, Rshin


# Arms, same rig and space as the legs above.
RIG_WAIST = (0.0, 0.4006, 0.0)  # waist joint, from the root joint (UpperTorso turns about it)
RIG_SHOULDER = (0.9716, 1.4465, 0.0)  # right shoulder joint, from the waist joint
RIG_UPPER_ARM = (0.5005, -0.7739, 0.0)  # shoulder to elbow: the arm hangs beside the torso, not under the joint
RIG_FOREARM = 0.8069  # elbow to wrist


def _unit(v):
    size = math.sqrt(sum(c * c for c in v))
    return [c / size for c in v]


def _cross(a, b):
    return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]


def _turn_about(axis, angle):
    """Rotation by `angle` radians about the unit vector `axis`."""
    x, y, z = axis
    c, s = math.cos(angle), math.sin(angle)
    k = 1 - c
    return [[c + x * x * k, x * y * k - z * s, x * z * k + y * s],
            [y * x * k + z * s, c + y * y * k, y * z * k - x * s],
            [z * x * k - y * s, z * y * k + x * s, c + z * z * k]]


def _pelvis_point(pelvis, local):
    """A point fixed to the hips (given from the root joint) in root space."""
    moved = _apply(matrix(*pelvis[:3]), local)
    return [RIG_ROOT_JOINT[i] + pelvis[3 + i] + moved[i] for i in range(3)]


def arm_ik(pelvis, chest, target, flare, point=None):
    """Poses for the right upper arm and forearm that put the wrist exactly on
    `target` (root space), for LowerTorso pose `pelvis` and UpperTorso angles
    `chest`.

    The elbow bend follows from how far the hand is from the shoulder. That
    leaves the arm free to spin about the shoulder-to-hand line; it is spun to
    where the elbow sits furthest along `flare` (a root-space direction), or,
    when `point` is given, to where the forearm points most nearly along
    `point` (what matters for a gun, whose barrel runs along the forearm).
    Returns ((rx, ry, rz) for the upper arm, elbow rx, the elbow's position)."""
    Rchest = _mul(matrix(*pelvis[:3]), matrix(*chest))
    waist = _pelvis_point(pelvis, RIG_WAIST)
    shoulder = [waist[i] + v for i, v in enumerate(_apply(Rchest, RIG_SHOULDER))]
    reach = _apply(_transpose(Rchest), [target[i] - shoulder[i] for i in range(3)])  # in the chest's frame
    distance = math.sqrt(sum(c * c for c in reach))

    ux, uy, _ = RIG_UPPER_ARM
    cos_bend = (distance ** 2 - ux * ux - uy * uy - RIG_FOREARM ** 2) / (-2 * uy * RIG_FOREARM)
    if abs(cos_bend) > 1:
        raise ValueError(f"hand target out of reach (it is {distance:.2f} studs from the shoulder)")
    bend = math.acos(cos_bend)  # + folds the forearm forward
    # shoulder to wrist in the upper arm's own frame, with the elbow bent that much
    wrist = [ux, uy - RIG_FOREARM * math.cos(bend), -RIG_FOREARM * math.sin(bend)]

    a, b = _unit(wrist), _unit(reach)
    axis = _cross(a, b)
    sine = math.sqrt(sum(c * c for c in axis))
    cosine = sum(a[i] * b[i] for i in range(3))
    aim = _turn_about(_unit(axis), math.atan2(sine, cosine)) if sine > 1e-9 else matrix(0, 0, 0)

    forearm_local = (0.0, -math.cos(bend), -math.sin(bend))  # the forearm in the upper arm's frame
    best = None
    for step in range(720):
        Rupper = _mul(_turn_about(b, math.radians(step / 2)), aim)
        elbow = _apply(Rchest, _apply(Rupper, RIG_UPPER_ARM))
        score = sum(elbow[i] * flare[i] for i in range(3))
        if point is not None:
            forearm = _apply(Rchest, _apply(Rupper, forearm_local))
            score = sum(forearm[i] * point[i] for i in range(3)) + 0.001 * score
        if best is None or score > best[0]:
            best = (score, Rupper, elbow)
    _, Rupper, elbow = best
    return _euler(Rupper), math.degrees(bend), [shoulder[i] + elbow[i] for i in range(3)]


# The ground speed the cowboy walk's stride is built for. Config.Speed.walk and
# Config.Locomotion.walkClipSpeed must match it, or the boots slide.
WALK_COWBOY_SPEED = 5.5


def walk_cowboy(count=24, length=0.66, speed=WALK_COWBOY_SPEED, carry="holsters"):
    """Cowboy swagger: bow-legged, heel first, the hips swaying out over each
    planted boot while the shoulders roll the other way, a hand resting on
    each holster at the side of the hips with the elbows angled back, chin a
    little down.

    The boots come first. Each planted boot is pinned to the ground: it moves
    straight back at exactly `speed`, at a fixed height and width, for 60% of
    the stride, then lifts and swings forward. The hip and knee angles are
    solved to put the ankle there whatever the hips are doing, so the boots
    cannot slide or float. Sampled at `count` keys with Linear easing. Phase 0
    is the right heel striking; the left side is the same half a stride later.

    The legs are only 1.93 studs long, which caps a relaxed walk at about this
    speed; a faster walk needs a quicker `length`, not a longer stride.

    `carry` picks the arms. "holsters" (the gunslinger walk): a hand resting
    on each holster. "guns": a pistol carried low in each hand, arms loose."""
    stance = 0.6  # share of the stride each boot spends on the ground
    travel = speed * stance * length  # how far the ground moves under a planted boot
    front = 0.47 * travel  # the heel strikes this far ahead of the hips
    back = travel - front
    width = RIG_HIP[0] + 0.14  # boots planted a little wider than the hips
    turnout = -14.0  # knees turned out
    toe_yaw = -12.0  # toes turned out, held fixed while the boot is planted

    def pelvis(p):
        sway = 2 * math.pi * (p - 0.05)  # timed to the middle of each boot's time on the ground
        return (
            3.0,  # a slight lean back
            7 * math.cos(2 * math.pi * p),  # the stepping side leads
            4 * math.sin(sway),  # the free side drops
            0.12 * math.sin(sway),  # shifting over the planted boot
            -0.17 - 0.11 * math.cos(2 * sway),  # lowest with both boots down, rising over the planted leg
            0.0,
        )

    def sole_pitch(p):  # + is toes up
        if p < 0.08:
            return 12 * (1 - smooth(0.0, 0.08, p))  # the heel lands first, then the boot rolls flat
        if p < 0.42:
            return 0.0
        if p < stance:
            return -25 * smooth(0.42, stance, p)  # the heel peels up before the toe leaves
        return -25 + 37 * smooth(stance, 0.94, p)  # toes come back up for the next heel strike

    def ankle_target(p):
        pitch = math.radians(sole_pitch(p))
        # ankle height that keeps the lowest edge of the tilted sole on the ground
        contact = RIG_ANKLE_HEIGHT * math.cos(pitch) + RIG_FOOT_HALF * math.sin(abs(pitch))
        if p < stance:
            z = -front + travel * p / stance
            lift = 0.0
        else:
            u = (p - stance) / (1 - stance)
            ease = 0.5 * travel / stance * (1 - stance)  # leaves and lands still moving back a little
            z = ((2 * u ** 3 - 3 * u ** 2 + 1) * back + (u ** 3 - 2 * u ** 2 + u) * ease
                 + (-2 * u ** 3 + 3 * u ** 2) * -front + (u ** 3 - u ** 2) * ease)
            lift = 0.2 * math.sin(math.pi * u) ** 2
        return (width, RIG_GROUND + contact + lift, z)

    # Solve the right leg at every sample, each from its neighbour's answer,
    # starting mid-stride where the leg is comfortably bent.
    legs = [None] * count
    guess = (10.0, 3.0, -35.0)
    start = round(0.3 * count)
    for step in range(count):
        i = (start + step) % count
        p = i / count
        q, Rshin = leg_ik(pelvis(p), ankle_target(p), turnout, guess)
        guess = q
        sole = _mul(matrix(0.0, toe_yaw, 0.0), matrix(sole_pitch(p), 0.0, 0.0))  # flat to the ground, toes out
        foot = _euler(_mul(_transpose(Rshin), sole))
        legs[i] = {
            "RightUpperLeg": P(rx=q[0], ry=turnout, rz=q[1]),
            "RightLowerLeg": P(rx=q[2]),
            "RightFoot": P(rx=foot[0], ry=foot[1], rz=foot[2]),
        }

    def chest(p):  # UpperTorso angles: the shoulders roll against the hips and dip toward the planted side
        sway = 2 * math.pi * (p - 0.05)
        return (2.0, -14 * math.cos(2 * math.pi * p), -6 * math.sin(sway))

    # A hand on each holster. Each wrist is pinned to a spot on the side of the
    # hips at belt height (given from the root joint), and the arm is solved to
    # reach it with the elbow angled back, so the hands ride the hips while the
    # shoulders roll. Belt height, not lower: straight arms hang exactly to the
    # belt, so the hand has to sit there for the elbow to bend at all.
    # The hand gives a little with the shoulders (`give`: 0 is locked to the
    # hips, 1 rides the chest). Locked, the elbows pump hard with every roll of
    # the shoulders; a little give keeps them quiet.
    holster = (1.3, 0.5, -0.1)
    give = 0.5
    elbows = (0.35, 0.0, 1.0)  # back, and a little out
    arms = [None] * count
    for i in range(count):
        p = i / count
        hips = pelvis(p)
        on_hips = _pelvis_point(hips, holster)
        Rchest = _mul(matrix(*hips[:3]), matrix(*chest(p)))
        waist = _pelvis_point(hips, RIG_WAIST)
        from_waist = [holster[k] - RIG_WAIST[k] for k in range(3)]
        on_chest = [waist[k] + v for k, v in enumerate(_apply(Rchest, from_waist))]
        spot = [on_hips[k] + give * (on_chest[k] - on_hips[k]) for k in range(3)]
        upper, bend, _ = arm_ik(hips, chest(p), spot, elbows)
        arms[i] = {
            "RightUpperArm": P(rx=upper[0], ry=upper[1], rz=upper[2]),
            "RightLowerArm": P(rx=bend),
        }
        if carry == "guns":
            c = math.cos(2 * math.pi * p)  # the arm swings back as its own leg steps forward
            arms[i] = {
                "RightUpperArm": P(rx=-5 - 7 * c, rz=9),
                "RightLowerArm": P(rx=24 - 5 * c),
                "RightHand": P(rx=-6),
            }

    keys = []
    for n in range(count + 1):
        i = n % count
        j = (i + count // 2) % count
        p = i / count
        sway = 2 * math.pi * (p - 0.05)
        c = math.cos(2 * math.pi * p)
        ribs = chest(p)
        right = merge(legs[i], arms[i])
        left = mirror(merge(legs[j], arms[j]))
        body = {
            "LowerTorso": pelvis(p),
            "UpperTorso": P(rx=ribs[0], ry=ribs[1], rz=ribs[2]),
            "Head": P(rx=-4, ry=6 * c, rz=2 * math.sin(sway)),
        }
        keys.append((length * n / count, merge(right, left, body), LINEAR, IN))
    return keys

# Added to the anime run's hip height so the planted foot meets the ground
# (measured in Studio; the forward lean lifts the feet otherwise).
RUN_ANIME_LIFT = 0.2


def run_anime():
    """Anime sprint: the body pitched well forward, both arms trailing straight
    back with a small sway, long reaching strides, head up."""
    lean = 12  # the hips tip forward this much; the thighs swing forward to match
    hips, knees, feet = [50, 10, -35, 26], [-14, -40, -24, -112], [12, 4, -32, 8]
    shoulders = [-58, -64, -70, -64]  # arms held back, swaying a little with the stride
    twist, bob = [-7, 0, 7, 0], [-0.05, -0.2, -0.05, -0.2]
    legs = [leg(hips[k] + lean, knees[k], feet[k], 1) for k in range(4)]
    arms = [{"RightUpperArm": P(rx=shoulders[k], rz=14), "RightLowerArm": P(rx=8), "RightHand": P(rx=-10)}
            for k in range(4)]
    extra = [{
        "LowerTorso": P(rx=-lean, ry=-twist[k] * 0.6, y=bob[k] + RUN_ANIME_LIFT),
        "UpperTorso": P(rx=-26, ry=twist[k] * 1.4),
        "Head": P(rx=30, ry=-twist[k] * 0.8),
    } for k in range(4)]
    return cycle(0.52, legs, arms, extra)


# The gun arm and the turned shoulders; the legs and the left arm keep whatever
# is playing underneath.
AIM_JOINTS = {"UpperTorso", "Head", "RightUpperArm", "RightLowerArm", "RightHand"}
FIRE_JOINTS = {"UpperTorso", "RightUpperArm", "RightLowerArm", "RightHand"}


def aim_pose(arm=96.0, elbow=6.0, wrist=0.0, lean=-4.0, turn=18.0):
    """One-handed duelist stance: shoulders turned so the gun side leads, the
    right arm out level. The arm swings `turn` degrees outward to undo the
    shoulder turn, so the gun still points straight ahead."""
    return {
        "UpperTorso": P(rx=lean, ry=turn),
        "Head": P(rx=2, ry=-turn * 0.9),
        "RightUpperArm": P(rx=arm, rz=turn),
        "RightLowerArm": P(rx=elbow),
        "RightHand": P(rx=wrist),
    }


def aim():
    """Held pistol aim, with a slow breath so it isn't frozen."""
    return [
        (0.0, aim_pose(), CUBIC, INOUT),
        (1.2, aim_pose(arm=94.5, elbow=7.5, lean=-3.0), CUBIC, INOUT),
        (2.4, aim_pose(), CUBIC, INOUT),
    ]


def fire():
    """One shot: the muzzle snaps up about 30 degrees and the shoulder rocks
    back, a short hold, then it settles back onto the aim pose. (Arm, elbow,
    wrist and lean all add to the climb, so each one is small.)"""
    kick = aim_pose(arm=101, elbow=18, wrist=10, lean=2, turn=14)
    return [
        (0.0, aim_pose(), LINEAR, IN),
        (0.03, kick, LINEAR, IN),
        (0.08, aim_pose(arm=100, elbow=15, wrist=8, lean=1, turn=15), CUBIC, OUT_),
        (0.32, aim_pose(), CUBIC, OUT_),
    ]


# --- the anime set: a pistol in each hand ---------------------------------------
# Style notes (anime action games and shows in general): a light, upright
# walk with a free arm swing; a deep-leaning sprint with the arms swept back;
# jumps with one knee driven up; poses that snap and hold; big recoil. The
# pistol barrel runs along the forearm, so where the forearm points is where
# the gun points.

NEUTRAL = (0.0, 0.0, 0.0, 0.0, 0.0, 0.0)  # LowerTorso at rest


def arm_pose(side, chest, target, flare, wrist=0.0, pelvis=NEUTRAL, point=None):
    """Upper arm, forearm and hand poses for one arm, for UpperTorso angles
    `chest`. The left arm is solved as a right arm in a mirror.

    Without `point`: the wrist goes exactly to `target` (root space) with the
    elbow pushed along `flare`. With `point` (a unit direction): the forearm,
    and so the pistol, points exactly along it, and the wrist goes as near to
    `target` as that allows (the elbow has to sit straight behind the wrist,
    which fixes how far the hand can be from the shoulder)."""
    if side == "Left":
        chest = (chest[0], -chest[1], -chest[2])
        target = (-target[0], target[1], target[2])
        flare = (-flare[0], flare[1], flare[2])
        pelvis = (pelvis[0], -pelvis[1], -pelvis[2], -pelvis[3], pelvis[4], pelvis[5])
        point = None if point is None else (-point[0], point[1], point[2])
    if point is not None:
        Rchest = _mul(matrix(*pelvis[:3]), matrix(*chest))
        waist = _pelvis_point(pelvis, RIG_WAIST)
        shoulder = [waist[i] + v for i, v in enumerate(_apply(Rchest, RIG_SHOULDER))]
        # The elbow is one upper-arm length from the shoulder and one forearm
        # behind the wrist, so the wrist lies on a sphere around this centre.
        centre = [shoulder[i] + RIG_FOREARM * point[i] for i in range(3)]
        away = _unit([target[i] - centre[i] for i in range(3)])
        # The upper arm hangs beside the shoulder joint, not under it, so it can
        # never line up with the forearm: keep it at least 36 degrees off the
        # pointing direction (the rig's own limit is 33).
        along = sum(away[i] * point[i] for i in range(3))
        limit = math.cos(math.radians(36))
        if along > limit:
            side_way = [away[i] - along * point[i] for i in range(3)]
            if math.sqrt(sum(c * c for c in side_way)) < 1e-6:
                side_way = [0.6, -0.8, 0.0]  # out and down, where the arm naturally sits
                lean_on = sum(side_way[i] * point[i] for i in range(3))
                side_way = [side_way[i] - lean_on * point[i] for i in range(3)]
            side_way = _unit(side_way)
            away = [limit * point[i] + math.sin(math.radians(36)) * side_way[i] for i in range(3)]
        upper_length = math.hypot(RIG_UPPER_ARM[0], RIG_UPPER_ARM[1])
        target = [centre[i] + upper_length * away[i] for i in range(3)]
    upper, bend, _ = arm_ik(pelvis, chest, target, flare, point)
    pose = {
        "RightUpperArm": P(rx=upper[0], ry=upper[1], rz=upper[2]),
        "RightLowerArm": P(rx=bend),
        "RightHand": P(rx=wrist),
    }
    return mirror(pose) if side == "Left" else pose


def low_carry(swing=0.0, reach=20.0):
    """Right-arm angles for a pistol hanging at the side. `swing` runs from -1
    (arm forward) to 1 (arm back); `reach` is how far it swings, in degrees."""
    return {
        "RightUpperArm": P(rx=-2 - reach * swing, rz=6),
        "RightLowerArm": P(rx=16 - 8 * swing),
        "RightHand": P(rx=-4),
    }


def flight_time(u, stance_share, hold):
    """Anime timing for a run's flight: maps a key's place in the stride (0..1)
    to its place in time. While a foot is planted, time runs evenly, so the
    planted foot still moves at exactly the ground speed. While both feet are
    off the ground the pose snaps out of the push, lingers on the up pose and
    snaps into the landing: `hold` is how much slower the middle of the flight
    plays than its ends (0 keeps even timing)."""
    if hold <= 0 or stance_share >= 0.5:
        return u
    for a in (stance_share, 0.5 + stance_share):
        b = a + 0.5 - stance_share
        if a < u < b:
            v = (u - a) / (b - a)
            return a + (b - a) * (v - hold * math.sin(2 * math.pi * v) / (2 * math.pi))
    return u


def heel_kick_lift(heel, knee):
    """A swing path for anime runs (ankle height above the ground, u = 0 at
    lift-off to 1 at landing): the heel kicks up high while the foot is still
    behind the body (`heel`, studs), then the foot rises again as the knee
    drives through in front (`knee`) before reaching down for the ground. The
    measured anime runs all kick the heel to knee height or higher."""
    def lift(u):
        envelope = math.sin(math.pi * u) ** 0.35
        return envelope * (heel * math.exp(-((u - 0.28) / 0.15) ** 2) + knee * math.exp(-((u - 0.70) / 0.12) ** 2))
    return lift


def planted_gait(*, count, length, speed, stance_share, front_share, width, turnout, toe_yaw,
                 pelvis, chest, head, sole_pitch, lift, ease, arm, guess, start, flight_hold=0.0):
    """A looped walk or run whose feet cannot slide. Each planted foot moves
    straight back at exactly `speed`, at a fixed height and width, for
    `stance_share` of the stride, then lifts (`lift(u)`, u from 0 to 1 over
    the swing) and comes forward. The hip and knee are solved to put the ankle
    there whatever the hips are doing. `pelvis(p)`, `chest(p)`, `head(p)`,
    `sole_pitch(p)` and `arm(p)` give the rest of the body at phase p; phase 0
    is the right foot landing, and the left side is the same half a stride
    later. Sampled at `count` keys with Linear easing."""
    travel = speed * stance_share * length  # how far the ground moves under a planted foot
    front = front_share * travel
    back = travel - front

    def ankle_target(p):
        pitch = math.radians(sole_pitch(p))
        # ankle height that keeps the lowest edge of the tilted sole on the ground
        contact = RIG_ANKLE_HEIGHT * math.cos(pitch) + RIG_FOOT_HALF * math.sin(abs(pitch))
        if p < stance_share:
            return (width, RIG_GROUND + contact, -front + travel * p / stance_share)
        u = (p - stance_share) / (1 - stance_share)
        slope = ease * travel / stance_share * (1 - stance_share)  # still moving back as it leaves and lands
        z = ((2 * u ** 3 - 3 * u ** 2 + 1) * back + (u ** 3 - 2 * u ** 2 + u) * slope
             + (-2 * u ** 3 + 3 * u ** 2) * -front + (u ** 3 - u ** 2) * slope)
        return (width, RIG_GROUND + contact + lift(u), z)

    legs = [None] * count
    first = round(start * count)
    for step in range(count):
        i = (first + step) % count
        p = i / count
        q, Rshin = leg_ik(pelvis(p), ankle_target(p), turnout, guess)
        guess = q
        sole = _mul(matrix(0.0, toe_yaw, 0.0), matrix(sole_pitch(p), 0.0, 0.0))
        foot = _euler(_mul(_transpose(Rshin), sole))
        legs[i] = {
            "RightUpperLeg": P(rx=q[0], ry=turnout, rz=q[1]),
            "RightLowerLeg": P(rx=q[2]),
            "RightFoot": P(rx=foot[0], ry=foot[1], rz=foot[2]),
        }

    keys = []
    for n in range(count + 1):
        i = n % count
        j = (i + count // 2) % count
        p = i / count
        ribs = chest(p)
        body = {
            "LowerTorso": pelvis(p),
            "UpperTorso": P(rx=ribs[0], ry=ribs[1], rz=ribs[2]),
            "Head": head(p),
        }
        right = merge(legs[i], arm(p))
        left = mirror(merge(legs[j], arm(p + 0.5)))
        keys.append((length * flight_time(n / count, stance_share, flight_hold), merge(right, left, body), LINEAR, IN))
    return keys


# The ground speeds the anime walk and sprint are built for. Config.Speed
# takes them from the library, so the feet stay planted.
WALK_ANIME_SPEED = 6.0
RUN_ANIME_SPEED = 18.0


def walk_anime():
    """Anime-RPG walk: light and upright, feet close to one line with the toes
    ahead, the hips gliding, a free and easy arm swing with a pistol loose in
    each hand, eyes up. Brisker than the cowboy walk."""
    def pelvis(p):
        sway = 2 * math.pi * (p - 0.05)  # timed to the middle of each foot's time on the ground
        return (
            -2.0,  # a touch of forward lean
            6 * math.cos(2 * math.pi * p),  # the stepping side leads
            3 * math.sin(sway),
            0.06 * math.sin(sway),
            -0.17 - 0.11 * math.cos(2 * sway),  # lowest with both feet down, rising over the planted leg
            0.0,
        )

    def sole_pitch(p):  # + is toes up
        if p < 0.08:
            return 12 * (1 - smooth(0.0, 0.08, p))  # heel first, then the foot rolls flat
        if p < 0.42:
            return 0.0
        if p < 0.6:
            return -25 * smooth(0.42, 0.6, p)  # the heel peels up before the toe leaves
        return -25 + 37 * smooth(0.6, 0.94, p)

    return planted_gait(
        count=24, length=0.6, speed=WALK_ANIME_SPEED, stance_share=0.6, front_share=0.47,
        width=RIG_HIP[0] + 0.03, turnout=-4.0, toe_yaw=-5.0,
        pelvis=pelvis,
        chest=lambda p: (-3.0, -10 * math.cos(2 * math.pi * p), -2 * math.sin(2 * math.pi * (p - 0.05))),
        head=lambda p: P(rx=3, ry=5 * math.cos(2 * math.pi * p)),
        sole_pitch=sole_pitch,
        lift=lambda u: 0.2 * math.sin(math.pi * u) ** 2,
        ease=0.5,
        arm=lambda p: low_carry(math.cos(2 * math.pi * p)),  # back as its own leg steps forward
        guess=(10.0, 3.0, -35.0), start=0.3,
    )


# The arms-back sprint (AnimeSprint), measured from the Naruto run (2026-12-06).
SPRINT_SECONDS = 0.40  # 12 frames a step at 60 fps
SPRINT_PELVIS_LEAN = 14.0
SPRINT_CHEST_LEAN = 34.0  # 48 degrees in all
SPRINT_ARM_WORLD = -94.0  # upper arm against the world: straight back, near level
SPRINT_HEEL = 1.4  # studs: the heel kicked toward hip height behind
SPRINT_KNEE = 0.45
SPRINT_FLIGHT_HOLD = 0.4


def run_anime_guns():
    """Anime sprint: leaning well forward but tall in the hips, both pistols
    swept back and out like wings, quick light contacts with long air time
    (each foot is down for a quarter of the stride), the heel kicking up
    behind and the knee coming through in front.

    The hips stay high on purpose. R15 legs are short, so sinking the hips
    even a little folds the knees hard, which reads as hunched and drives the
    thighs into the torso; a short contact keeps the stride within reach of
    a nearly straight leg instead.

    Second version (2026-12-06), measured from Naruto himself in Naruto
    Shippuden opening 12 and Naruto opening 5 (Sakugabooru 175538, 128511):
    about 48 degrees of lean (was 32), both arms straight back near level
    with the ground and nearly still, open hands, chin up, the heel kicked to
    hip height right after the push. The anime keeps each foot down for about
    two fifths of the stride by letting it slide; at 18 studs a second R15
    legs can't reach that far, so the quarter-stride contact stays."""
    down = 0.25  # share of the stride each foot spends on the ground
    mid = down / 2

    def pelvis(p):
        drive = 2 * math.pi * (p - mid)  # timed to the middle of the right foot's time down
        return (
            -SPRINT_PELVIS_LEAN,  # the hips tip forward; most of the lean is in the chest
            8 * math.cos(2 * math.pi * p),  # the stepping side leads
            3 * math.sin(drive),
            0.04 * math.sin(drive),
            -0.2 - 0.08 * math.cos(2 * drive),  # a small dip onto each foot, rising in the air
            0.0,
        )

    def sole_pitch(p):  # + is toes up
        if p < down:
            return -4 - 41 * smooth(0.1, down, p)  # lands nearly flat, the heel peeling up into the push
        return -45 + 41 * smooth(down, 0.9, p)

    def wing(p):  # the arm swept back and out, lifting a little as its own leg drives
        c = math.cos(2 * math.pi * p)
        return {
            # arm angle against the chest = its angle to the world plus the lean,
            # so this holds it near level behind (Naruto: -90 to -97 to the ground)
            "RightUpperArm": P(rx=SPRINT_ARM_WORLD + SPRINT_PELVIS_LEAN + SPRINT_CHEST_LEAN - 3 * c, rz=14 + 2 * c),
            "RightLowerArm": P(rx=6),
            "RightHand": P(rx=-4),
        }

    return planted_gait(
        count=24, length=SPRINT_SECONDS, speed=RUN_ANIME_SPEED, stance_share=down, front_share=0.39,
        width=RIG_HIP[0] - 0.06, turnout=0.0, toe_yaw=0.0,
        pelvis=pelvis,
        chest=lambda p: (-SPRINT_CHEST_LEAN, -12 * math.cos(2 * math.pi * p), -3 * math.sin(2 * math.pi * (p - mid))),
        head=lambda p: P(rx=34, ry=5 * math.cos(2 * math.pi * p)),
        sole_pitch=sole_pitch,
        # The heel kicks up early, while the foot is still behind the body, and
        # is lower again as it passes under the hip, so the knee never has to
        # fold flat and the thigh stays clear of the chest.
        lift=heel_kick_lift(heel=SPRINT_HEEL, knee=SPRINT_KNEE),
        ease=0.35,
        arm=wing,
        guess=(45.0, 0.0, -60.0), start=mid,
        flight_hold=SPRINT_FLIGHT_HOLD,
    )


def idle_anime():
    """Standing easy with a pistol loose in each hand: a slow breath, a small
    shift of weight and a look to each side."""
    def pose(breath, look, shift):
        return merge(stance(knee=8.0), low_carry(0.1 * breath, 6), mirror(low_carry(-0.1 * breath, 6)), {
            "LowerTorso": P(rz=shift, y=-0.02),
            "UpperTorso": P(rx=-2 - breath, rz=-shift),
            "Head": P(rx=2, ry=look),
        })
    return [
        (0.0, pose(0.0, 0.0, 0.0), CUBIC, INOUT),
        (1.0, pose(1.5, 8.0, 1.0), CUBIC, INOUT),
        (2.0, pose(0.0, 0.0, 0.0), CUBIC, INOUT),
        (3.0, pose(1.5, -6.0, -1.0), CUBIC, INOUT),
        (4.0, pose(0.0, 0.0, 0.0), CUBIC, INOUT),
    ]


def jump_anime():
    """The leap: one knee driven up, the other leg trailing long with the toes
    pointed, the chest pushed forward and both pistols swept back."""
    def pose(stretch):
        return {
            # Bigger leap (2026-12-06): the knee driven well above the hip, the
            # trailing leg long behind, the chest arched forward and both pistols
            # swept back and up, so the split reads from across the street.
            "LowerTorso": P(rx=-12),
            "UpperTorso": P(rx=-16 - stretch), "Head": P(rx=24),
            "RightUpperLeg": P(rx=100 - 2 * stretch), "RightLowerLeg": P(rx=-120), "RightFoot": P(rx=-22),
            "LeftUpperLeg": P(rx=-44 - stretch), "LeftLowerLeg": P(rx=-12), "LeftFoot": P(rx=-45),
            "RightUpperArm": P(rx=-92, rz=24), "RightLowerArm": P(rx=10), "RightHand": P(rx=-12),
            "LeftUpperArm": P(rx=-92, rz=-24), "LeftLowerArm": P(rx=10), "LeftHand": P(rx=-12),
        }
    # Second version (2026-12-06, anime movement rules): the jump leaves on the
    # press frame in a stretched launch pose, both legs pushed long under the
    # body with the toes pointed and the pistols swept back, held 3 frames,
    # then snaps into the knee-up leap. (Before, the knee was already up on
    # the first frame, so the take-off never read.)
    launch = {
        "LowerTorso": P(rx=-4),
        "UpperTorso": P(rx=6), "Head": P(rx=10),
        "RightUpperLeg": P(rx=-2), "RightLowerLeg": P(rx=-8), "RightFoot": P(rx=-38),
        "LeftUpperLeg": P(rx=-16), "LeftLowerLeg": P(rx=-12), "LeftFoot": P(rx=-42),
        "RightUpperArm": P(rx=-80, rz=22), "RightLowerArm": P(rx=8), "RightHand": P(rx=-10),
        "LeftUpperArm": P(rx=-80, rz=-22), "LeftLowerArm": P(rx=8), "LeftHand": P(rx=-10),
    }
    return [
        (0.0, launch, CONSTANT, IN),
        (JUMP_LAUNCH_HOLD, launch, CUBIC, OUT_),  # snap out of the stretch
        (JUMP_LAUNCH_HOLD + JUMP_SNAP, pose(0), CUBIC, INOUT),
        (0.3, pose(5), CUBIC, INOUT),
        (0.6, pose(0), CUBIC, INOUT),
    ]


JUMP_LAUNCH_HOLD = 0.07  # 4 frames at 60 fps, long enough to read
JUMP_SNAP = 0.05  # into the leap in 3 more


def fall_anime():
    """Coming down: knees tucked unevenly, arms flung out and up for balance,
    eyes on the landing."""
    def pose(flutter):
        return {
            "LowerTorso": P(rx=4), "UpperTorso": P(rx=6), "Head": P(rx=-12),
            "RightUpperLeg": P(rx=52 + 4 * flutter), "RightLowerLeg": P(rx=-78), "RightFoot": P(rx=-18),
            "LeftUpperLeg": P(rx=18 - 4 * flutter), "LeftLowerLeg": P(rx=-46), "LeftFoot": P(rx=-28),
            "RightUpperArm": P(rx=-18, rz=72 + 6 * flutter), "RightLowerArm": P(rx=28),
            "LeftUpperArm": P(rx=-18, rz=-72 + 6 * flutter), "LeftLowerArm": P(rx=28),
        }
    return [(0.0, pose(-1), CUBIC, INOUT), (0.35, pose(1), CUBIC, INOUT), (0.7, pose(-1), CUBIC, INOUT)]


# The landing clip's length (Config.Locomotion.landSeconds must match).
LAND_ANIME_SECONDS = 0.44


def land_anime():
    """The landing: the legs take the hit and fold deep, one foot ahead and
    one behind, the chest dropping forward with the right hand reaching for
    the ground and the left arm thrown back; a beat held, then up. Both feet
    are pinned where they land, so nothing slides while the body moves."""
    floor = RIG_GROUND + RIG_ANKLE_HEIGHT
    heel_up = -35.0  # the back foot is on its toes, which keeps that knee off the floor
    on_toes = RIG_GROUND + RIG_ANKLE_HEIGHT * math.cos(math.radians(heel_up)) \
        + RIG_FOOT_HALF * math.sin(math.radians(-heel_up))
    behind = (0.62, on_toes, 0.34)  # the right foot
    ahead = (0.6, floor, -0.4)  # the left foot, given as if it were a right foot
    guesses = {"right": (40.0, 5.0, -80.0), "left": (70.0, 5.0, -80.0)}

    def blend(a, b, t):
        return tuple(x + (y - x) * t for x, y in zip(a, b))

    def pose(drop, fold):  # `drop`: how far the hips sink; `fold`: 0 standing to 1 fully braced
        pelvis = (-10.0 * fold, 0.0, 0.0, 0.0, -drop, 0.0)
        out = {"LowerTorso": pelvis, "UpperTorso": P(rx=-24 * fold), "Head": P(rx=20 * fold)}
        for side, target in (("right", behind), ("left", ahead)):
            q, Rshin = leg_ik(pelvis, target, -8.0, guesses[side])
            guesses[side] = q
            pitch = heel_up if side == "right" else 0.0  # the front foot is flat
            sole = _mul(matrix(0.0, -8.0, 0.0), matrix(pitch, 0.0, 0.0))  # toes a little out
            foot = _euler(_mul(_transpose(Rshin), sole))
            leg_pose = {
                "RightUpperLeg": P(rx=q[0], ry=-8.0, rz=q[1]),
                "RightLowerLeg": P(rx=q[2]),
                "RightFoot": P(rx=foot[0], ry=foot[1], rz=foot[2]),
            }
            out.update(leg_pose if side == "right" else mirror(leg_pose))
        loose = low_carry(0.0)
        reach = {"RightUpperArm": P(rx=40, rz=10), "RightLowerArm": P(rx=18), "RightHand": P(rx=-4)}
        thrown = {"RightUpperArm": P(rx=-58, rz=34), "RightLowerArm": P(rx=14), "RightHand": P(rx=-4)}
        out.update({joint: blend(loose[joint], reach[joint], fold) for joint in loose})
        out.update(mirror({joint: blend(loose[joint], thrown[joint], fold) for joint in loose}))
        return out

    return [
        (0.0, pose(0.4, 0.5), LINEAR, IN),  # the feet touch
        (0.07, pose(0.82, 1.0), LINEAR, IN),  # folded all the way
        (0.16, pose(0.82, 1.0), CUBIC, INOUT),  # held
        (0.3, pose(0.45, 0.4), CUBIC, OUT_),
        (LAND_ANIME_SECONDS, pose(0.05, 0.0), CUBIC, OUT_),
    ]


# --- crouch and slide (Left Ctrl) ---------------------------------------------

def pinned_legs(pelvis, right, left, turnout, guesses):
    """Both legs with their feet pinned to the ground, for LowerTorso pose
    `pelvis`. `right` and `left` are (x, z, sole pitch): where the ankle sits
    (the left one given as if it were a right foot) and how the sole is tilted
    (+ toes up on the heel, - heel up on the toes). `guesses` holds each leg's
    last answer and is updated."""
    out = {}
    for side, (x, z, pitch) in (("right", right), ("left", left)):
        rad = math.radians(pitch)
        contact = RIG_ANKLE_HEIGHT * math.cos(rad) + RIG_FOOT_HALF * math.sin(abs(rad))
        # the left leg is solved as a right leg in a mirror
        pel = pelvis if side == "right" else (pelvis[0], -pelvis[1], -pelvis[2], -pelvis[3], pelvis[4], pelvis[5])
        q, Rshin = leg_ik(pel, (x, RIG_GROUND + contact, z), turnout, guesses[side])
        guesses[side] = q
        sole = _mul(matrix(0.0, turnout, 0.0), matrix(pitch, 0.0, 0.0))
        foot = _euler(_mul(_transpose(Rshin), sole))
        leg = {
            "RightUpperLeg": P(rx=q[0], ry=turnout, rz=q[1]),
            "RightLowerLeg": P(rx=q[2]),
            "RightFoot": P(rx=foot[0], ry=foot[1], rz=foot[2]),
        }
        out.update(leg if side == "right" else mirror(leg))
    return out


CROUCH_DROP = 0.75  # how far the hips sink in a crouch (studs)


def crouch_arm(swing=0.0):
    """Right arm for the crouch: elbow bent, hand forward by the knee."""
    return {
        "RightUpperArm": P(rx=24 - 10 * swing, rz=8),
        "RightLowerArm": P(rx=42),
        "RightHand": P(rx=-4),
    }


def crouch_idle():
    """Crouched and still: hips low, one foot ahead and flat, the other behind
    on its toes, the back leaning forward a little, eyes up. A slow breath."""
    guesses = {"right": (50.0, 4.0, -100.0), "left": (70.0, 4.0, -100.0)}

    def pose(breath):
        pelvis = (-8.0, 0.0, 0.0, 0.0, -CROUCH_DROP - 0.03 * breath, 0.0)
        return merge(
            {"LowerTorso": pelvis, "UpperTorso": P(rx=-16 - breath), "Head": P(rx=20)},
            pinned_legs(pelvis, (0.58, 0.32, -30.0), (0.58, -0.36, 0.0), -8.0, guesses),
            crouch_arm(0.05 * breath), mirror(crouch_arm(-0.05 * breath)),
        )
    return [
        (0.0, pose(0.0), CUBIC, INOUT),
        (1.3, pose(1.0), CUBIC, INOUT),
        (2.6, pose(0.0), CUBIC, INOUT),
    ]


CROUCH_WALK_SPEED = 3.0  # studs a second; Config.Crouch.speed takes it from the library


def crouch_walk():
    """Crouch-walk: the hips stay low and level, short careful steps with the
    feet planted, the back leaning forward, eyes up."""
    def pelvis(p):
        sway = 2 * math.pi * (p - 0.05)
        return (
            -8.0,
            5 * math.cos(2 * math.pi * p),
            2 * math.sin(sway),
            0.05 * math.sin(sway),
            -CROUCH_DROP + 0.04 * math.cos(2 * sway),
            0.0,
        )

    def sole_pitch(p):  # + is toes up
        if p < 0.1:
            return 8 * (1 - smooth(0.0, 0.1, p))
        if p < 0.45:
            return 0.0
        if p < 0.62:
            return -22 * smooth(0.45, 0.62, p)
        return -22 + 30 * smooth(0.62, 0.95, p)

    return planted_gait(
        count=24, length=0.8, speed=CROUCH_WALK_SPEED, stance_share=0.62, front_share=0.5,
        width=RIG_HIP[0] + 0.08, turnout=-6.0, toe_yaw=-6.0,
        pelvis=pelvis,
        chest=lambda p: (-16.0, -7 * math.cos(2 * math.pi * p), -2 * math.sin(2 * math.pi * (p - 0.05))),
        head=lambda p: P(rx=20, ry=4 * math.cos(2 * math.pi * p)),
        sole_pitch=sole_pitch,
        lift=lambda u: 0.16 * math.sin(math.pi * u) ** 2,
        ease=0.5,
        arm=lambda p: crouch_arm(math.cos(2 * math.pi * p)),
        guess=(60.0, 3.0, -100.0), start=0.3,
    )


SLIDE_ROLL = 58.0  # degrees the hips are rolled onto the left side
SLIDE_LEAN = 30.0  # and leaned back
# LowerTorso y. The left hip joint ends up 0.66 studs above the ground: the leg
# is a stud square and lies rolled onto one edge, which sits 0.69 below its middle.
SLIDE_HIPS = -1.15
SLIDE_LEG_HEIGHT = 0.66  # the lead ankle above the ground, for the same reason


def leg_to(side, pelvis, ankle, turnout, guess, foot=ZERO):
    """One leg with its ankle at `ankle` (root space), for LowerTorso pose
    `pelvis`; the foot is posed `foot` from the shin. The left leg is solved
    as a right leg in a mirror. Unlike pinned_legs this doesn't assume the
    sole is on the ground, so it works for a leg lying on its side."""
    if side == "Left":
        pelvis = (pelvis[0], -pelvis[1], -pelvis[2], -pelvis[3], pelvis[4], pelvis[5])
        ankle = (-ankle[0], ankle[1], ankle[2])
    q, _ = leg_ik(pelvis, ankle, turnout, guess)
    leg = {"RightUpperLeg": P(rx=q[0], ry=turnout, rz=q[1]), "RightLowerLeg": P(rx=q[2]), "RightFoot": foot}
    return mirror(leg) if side == "Left" else leg


def arm_to(side, pelvis, chest, wrist, guess, hand=ZERO):
    """One arm with its wrist at `wrist` (root space), or as near as it can
    reach, for LowerTorso pose `pelvis` and UpperTorso angles `chest`. The
    left arm is solved as a right arm in a mirror."""
    if side == "Left":
        pelvis = (pelvis[0], -pelvis[1], -pelvis[2], -pelvis[3], pelvis[4], pelvis[5])
        chest = (chest[0], -chest[1], -chest[2])
        wrist = (-wrist[0], wrist[1], wrist[2])
    total = whole_chest(pelvis, chest)
    waist = _pelvis_point(pelvis, RIG_WAIST)
    shoulder = [waist[i] + v for i, v in enumerate(_apply(matrix(*total), RIG_SHOULDER))]
    reach = [wrist[i] - shoulder[i] for i in range(3)]
    far = math.sqrt(sum(c * c for c in reach))
    if far > 1.6:  # a nearly straight arm is as far as it goes
        wrist = [shoulder[i] + reach[i] * 1.6 / far for i in range(3)]
    shape = arm_reaching(total, wrist, guess, pelvis)
    upper = _euler(_mul(_transpose(matrix(*total)), matrix(shape[0], shape[3], shape[1])))
    arm = {"RightUpperArm": P(rx=upper[0], ry=upper[1], rz=upper[2]), "RightLowerArm": P(rx=shape[2]), "RightHand": hand}
    return mirror(arm) if side == "Left" else arm


def slide(gun=None):
    """`gun`: the right arm's shape and where its pistol points, as
    (gun_arm shape, muzzle). Left out, the arm is level and pointing ahead.

    The slide, on the side of the body (user, 2026-11-30: "like the player
    is sliding on the side of their body instead of their butt"): rolled onto
    the left hip and the outside of the left thigh, leaning back, the left
    leg straight out in front along the ground, the right leg on top with its
    knee up and its foot down ahead, the left hand down on the ground behind
    for balance, the right arm (the gun arm) free and forward, the head
    turned level to look where it is going. A held pose with a small shudder;
    Animate fades it in and out.

    (Before this: a seated slide, feet first with a straight lead leg, asset
    109560623453281; and the first one, sat higher with that knee bent 75
    degrees, 129912556067775.)"""
    guesses = {"lead": (95.0, 0.0, -12.0), "top": (45.0, -20.0, -71.0), "prop": (-40.0, 20.0, 20.0)}

    def pose(shudder):
        pelvis = (SLIDE_LEAN, 6.0, SLIDE_ROLL, 0.0, SLIDE_HIPS + 0.02 * shudder, 0.0)
        chest = (-16.0, -6.0, -20.0)  # curled forward and rolled part of the way back up
        # The lead (left) leg: lying on its side, as straight as it reaches.
        lead = None
        for step in range(40):
            try:
                height = RIG_GROUND + SLIDE_LEG_HEIGHT
                lead = leg_to("Left", pelvis, (-0.3, height, -2.12 + 0.01 * step), 0.0, guesses["lead"])
                lead = leg_to("Left", pelvis, (-0.3, height, -2.12 + 0.01 * (step + 1)), 0.0, guesses["lead"])
                break
            except ValueError:
                continue
        # The top (right) leg: knee up and forward, foot down on the ground
        # ahead. The turnout swings the knee up over the hip; with none it
        # falls across the lead leg.
        top = leg_to("Right", pelvis, (0.5, RIG_GROUND + 0.4, -1.1), -50.0, guesses["top"], P(rx=-10))
        # The left hand on the ground under and a little behind its shoulder
        # (which is 1.66 studs up and 2 studs out to the left).
        prop = arm_to("Left", pelvis, chest, (-2.0, RIG_GROUND + 0.5, 0.55), guesses["prop"], P(rx=-20))
        # The gun arm out ahead, level with the ground however the chest is
        # rolled, so a pistol in it points where the slide is going.
        shape, muzzle = gun or ((72.0, 6.0, 20.0), AHEAD)
        ahead = gun_arm("Right", whole_chest(pelvis, chest), shape, muzzle)
        return merge(
            {"LowerTorso": pelvis, "UpperTorso": P(rx=chest[0], ry=chest[1], rz=chest[2]),
             "Head": P(rx=-8, ry=4, rz=-30)},
            lead, top, prop, ahead,
        )
    return [
        (0.0, pose(0.0), LINEAR, IN),
        (0.1, pose(1.0), LINEAR, IN),
        (0.2, pose(0.0), LINEAR, IN),
    ]


ARMS = {"RightUpperArm", "RightLowerArm", "RightHand", "LeftUpperArm", "LeftLowerArm", "LeftHand"}
TWO_GUN_AIM_JOINTS = ARMS | {"UpperTorso", "Head"}
TWO_GUN_FIRE_JOINTS = ARMS | {"UpperTorso", "Head"}
SPIN_JOINTS = {"RightUpperArm", "RightLowerArm", "RightHand"}


def gun_arm(side, chest, arm, muzzle, spin=0.0):
    """One arm holding a pistol, for UpperTorso angles `chest`.

    `arm` is (raise, out, bend) in degrees: how far the upper arm is swung
    forward, how far out to the side (- is in toward the body), and the elbow
    bend. Plain angles on purpose: this rig's arms look cleanest held simply,
    and solving for a hand position twists them. The shape holds in root
    space however the shoulders have turned, so the arm keeps pointing ahead
    while the shoulder carries it forward or back. Then the hand is turned at
    the wrist by the little that is left, so the muzzle points exactly along
    `muzzle` with the sights up. `spin` then turns the gun
    about the hand, in degrees. The left arm is built as a right arm in a
    mirror."""
    if side == "Left":
        chest = (chest[0], -chest[1], -chest[2])
        muzzle = (-muzzle[0], muzzle[1], muzzle[2])
    raise_, out, bend = arm[:3]
    twist = arm[3] if len(arm) > 3 else 0.0  # the raised arm swung about the upright axis
    # The upper arm rolled about its own length, which turns the plane the
    # elbow bends in: with the arm out to the side, 90 makes the elbow fold
    # the forearm upward instead of forward.
    roll = arm[4] if len(arm) > 4 else 0.0
    # The arm shape is meant in root space, whichever way the chest has leaned
    # and turned: work out the upper arm's angles relative to the chest.
    Rupper = _mul(matrix(raise_, twist, out), matrix(0.0, roll, 0.0))
    upper = _euler(_mul(_transpose(matrix(*chest)), Rupper))
    Rfore = _mul(Rupper, matrix(bend, 0.0, 0.0))

    # The gun in the hand's own frame: the muzzle is the hand's -Y and the
    # sights are its -Z (measured in Studio). Build the hand rotation that
    # puts those along `muzzle` and straight up.
    f = _unit(muzzle)
    up = [-f[1] * f[0], 1.0 - f[1] * f[1], -f[1] * f[2]]
    up = _unit(up) if math.sqrt(sum(c * c for c in up)) > 1e-6 else [0.0, 0.0, 1.0]
    y = [-c for c in f]
    z = [-c for c in up]
    x = _cross(y, z)
    Rhand = [[x[0], y[0], z[0]], [x[1], y[1], z[1]], [x[2], y[2], z[2]]]
    hand = _euler(_mul(_mul(_transpose(Rfore), Rhand), matrix(spin, 0.0, 0.0)))

    pose = {
        "RightUpperArm": P(rx=upper[0], ry=upper[1], rz=upper[2]),
        "RightLowerArm": P(rx=bend),
        "RightHand": P(rx=hand[0], ry=hand[1], rz=hand[2]),
    }
    return mirror(pose) if side == "Left" else pose


# Where the pistol points, and arm shapes as (raise, out, bend).
AHEAD = (0.0, 0.0, -1.0)
CLIMBING = (0.0, 0.707, -0.707)  # 45 degrees up: the muzzle thrown up by the recoil
HELD = (88.0, -4.0, 6.0)  # arm straight out in front, a touch inward
HELD_LOW = (80.0, -4.0, 12.0)  # the same, a little lower and softer, for the second gun
PUNCHED = (90.0, -5.0, 2.0)  # arm locked straight out
THROWN = (112.0, -4.0, 22.0)  # the same arm thrown up by the recoil, elbow giving
DRAWN = (-30.0, 6.0, 115.0)  # elbow pulled back, forearm level beside the ribs
OUT_FRONT = (4.0, 12.0, 84.0)  # upper arm at the side, forearm level out in front (for the spin)


def two_gun_stance(turn, lean, right, left, right_muzzle=AHEAD, left_muzzle=AHEAD):
    """A whole upper-body pose: the shoulders turned `turn` degrees (+ is to
    the left, which brings the right gun forward) and leaned `lean`, each arm
    in one of the shapes above, the head kept facing ahead."""
    chest = (lean, turn, 0.0)
    return merge(
        {"UpperTorso": P(rx=lean, ry=turn), "Head": P(rx=2 - lean * 0.5, ry=-turn * 0.85)},
        gun_arm("Right", chest, right, right_muzzle),
        gun_arm("Left", chest, left, left_muzzle),
    )


def aim_stance(breath=0.0):
    """Holding an aim: both arms straight out in front, the right gun level at
    the shoulder and the left a little lower, shoulders turned slightly so
    the right gun leads."""
    return two_gun_stance(10.0, -5.0 + breath, HELD, HELD_LOW)


def two_gun_aim():
    return [
        (0.0, aim_stance(), CUBIC, INOUT),
        (1.2, aim_stance(1.2), CUBIC, INOUT),
        (2.4, aim_stance(), CUBIC, INOUT),
    ]


# When each pistol goes off, seconds into the DoubleShot clip
# (Config.Gun.firstShotAt and secondShotAt must match).
DOUBLE_SHOT_FIRST = 0.05
DOUBLE_SHOT_SECOND = 0.24
DOUBLE_SHOT_SECONDS = 0.6


def double_shot():
    """Two shots, snap and hold. The shoulders whip round and the right gun
    punches out; the recoil throws that arm up and it holds there; then the
    shoulders whip the other way and the left gun punches out as the right is
    drawn back to the ribs; then it settles onto the aim. Each muzzle is
    exactly ahead as it fires."""
    right_out = two_gun_stance(30.0, -8.0, PUNCHED, DRAWN)
    right_kick = two_gun_stance(22.0, -2.0, THROWN, DRAWN, right_muzzle=CLIMBING)
    left_out = two_gun_stance(-30.0, -8.0, DRAWN, PUNCHED)
    left_kick = two_gun_stance(-22.0, -2.0, DRAWN, THROWN, left_muzzle=CLIMBING)
    first, second = DOUBLE_SHOT_FIRST, DOUBLE_SHOT_SECOND
    return [
        (0.0, aim_stance(), LINEAR, IN),
        (first - 0.01, right_out, LINEAR, IN),  # the punch, in a few frames
        (first + 0.03, right_kick, CUBIC, OUT_),  # the recoil
        (first + 0.11, right_kick, LINEAR, IN),  # held
        (second - 0.01, left_out, LINEAR, IN),  # the whip round and the second punch
        (second + 0.03, left_kick, CUBIC, OUT_),
        (second + 0.11, left_kick, CUBIC, INOUT),  # held
        (DOUBLE_SHOT_SECONDS, aim_stance(), CUBIC, OUT_),
    ]


def gun_spin():
    """A flourish for the walk: the right forearm comes up level, the pistol
    spins twice around the hand, and the arm drops back to the side. Right
    arm only, so it plays over the walk."""
    rest = low_carry(0.0)
    keys = [(0.0, rest, CUBIC, OUT_)]
    start, each = 0.16, 0.055
    for quarter in range(9):  # two full turns in quarter turns, at a steady rate
        out = gun_arm("Right", (0.0, 0.0, 0.0), OUT_FRONT, AHEAD, spin=-90.0 * quarter)
        keys.append((start + each * quarter, out, LINEAR, IN))
    keys[-1] = (keys[-1][0], keys[-1][1], CUBIC, INOUT)
    keys.append((0.86, rest, CUBIC, OUT_))
    return keys


# Drawing and holstering both pistols (key 1). The guns sit in holsters on
# the belt, exactly where the hands hold them in the GRIP pose; GunProp works
# the holster spot out from these same angles (Config.Equip.gripPose, printed
# by `--grip`), so the swap from holster to hand is seamless.
# Config.Equip must match these numbers.
DRAW_SECONDS = 0.42
DRAW_SWAP_AT = 0.08  # hands on the grips: the guns leave the holsters
HOLSTER_SECONDS = 0.4
HOLSTER_SWAP_AT = 0.3  # hands back on the grips: the guns are in the holsters

GRIP = (0.0, 3.0, 6.0)  # arm hanging by the hip, elbow soft
GRIP_MUZZLE = (0.0, -1.0, -0.12)  # barrel down, tipped a touch forward, sights forward
GRIP_LEAN = -4.0  # a slight dip of the shoulders onto the grips
EQUIP_JOINTS = ARMS | {"UpperTorso"}


def both_guns(lean, arm, muzzle, spin=0.0):
    """Both arms in the same shape (mirrored), the shoulders leaned `lean`."""
    chest = (lean, 0.0, 0.0)
    return merge(
        {"UpperTorso": P(rx=lean)},
        gun_arm("Right", chest, arm, muzzle, spin),
        gun_arm("Left", chest, arm, muzzle, spin),
    )


def grip_pose():
    return both_guns(GRIP_LEAN, GRIP, GRIP_MUZZLE)


def draw_guns():
    """Hands drop onto the holstered grips (the fade-in carries them there),
    the pistols snap up level and spin once forward, then settle; the clip
    fades back into whatever the arms were doing."""
    grip = grip_pose()
    keys = [
        (0.0, grip, LINEAR, IN),
        (DRAW_SWAP_AT, grip, CUBIC, OUT_),  # the pull
    ]
    start, each = 0.15, 0.05
    for quarter in range(5):  # one full turn in quarter turns
        keys.append((start + each * quarter, both_guns(2.0, OUT_FRONT, AHEAD, spin=-90.0 * quarter), LINEAR, IN))
    keys[-1] = (keys[-1][0], keys[-1][1], CUBIC, INOUT)
    keys.append((DRAW_SECONDS, merge(low_carry(0.0), mirror(low_carry(0.0))), CUBIC, OUT_))
    return keys


def holster_guns():
    """The forearms come up level, the pistols spin once backward, and drop
    into the holsters."""
    keys = [(0.0, both_guns(2.0, OUT_FRONT, AHEAD), LINEAR, IN)]
    each = 0.05
    for quarter in range(1, 5):
        keys.append((each * quarter, both_guns(2.0, OUT_FRONT, AHEAD, spin=90.0 * quarter), LINEAR, IN))
    keys[-1] = (keys[-1][0], keys[-1][1], CUBIC, IN)
    grip = grip_pose()
    keys.append((HOLSTER_SWAP_AT, grip, LINEAR, IN))  # in
    keys.append((HOLSTER_SECONDS, grip, LINEAR, IN))  # held, then the clip fades out
    return keys


# --- one pistol: a real draw from the holster (right hand) ----------------------
# User, 2026-11-30: "lets focus on one hand for now, and lets make it look like
# its actually drawn from its holster, instead of just being twirled and then
# shown". So: the hand drops onto the grip, the pistol is pulled straight out
# along its own barrel until the muzzle is clear of the leather, rocked level
# at the hip, and pushed out in front. No spin.
#
# The holster sits on the side of the hip, high: the grip above the belt and
# the barrel ending at the upper thigh (user, 2026-11-30: "the holsters would
# have the guns right by the waist sticking by them instead of near the
# hands", then picked "side of the hips, higher"). It lies flat on the body:
# the wrist is PISTOL_HOLSTER_X from the middle, which puts the pistol's back
# plate on the side of the leg ("hugging the body instead of protruding out").
# PISTOL_GRIP_HANG is where a hanging arm would hold it; the holster is
# PISTOL_HOLSTER_RAISE above that and PISTOL_HOLSTER_BACK behind it, so the
# pistol lies on the side of the hip instead of overhanging the front of the
# thigh. The barrel leans only PISTOL_RAKE degrees forward of straight down:
# the side of the hip is one stud deep and an upright pistol is 0.85 from
# backstrap to sights, so it fits; raked 28 degrees it is 1.46 and half a
# stud of barrel hangs out in front of the leg. (The price is a wrist cocked
# 25 to 40 degrees through the pull, since the forearm can't stay in line
# with an upright barrel.)
#
# The price of a high holster is a short pull. With the hand already at the
# waist there is little room under the shoulder: past about 0.45 studs the
# elbow has to fold flat. So PISTOL_PULL is short, and GunProp cuts the pouch
# down to a pocket for the muzzle so the barrel is clear by then
# (POUCH_CLEAR there). With the holster down by the hanging hand the pull
# was 0.78 at a 26 degree rake, with the forearm in line with the barrel.
# Config.Equip (one pistol) must match these numbers; `--grip1` prints its gripPose.
PISTOL_RAKE = 10.0
PISTOL_MUZZLE = (0.0, -math.cos(math.radians(PISTOL_RAKE)), -math.sin(math.radians(PISTOL_RAKE)))
PISTOL_GRIP_HANG = (-8.0, 3.0, 30.0)
PISTOL_HOLSTER_X = 1.28
PISTOL_HOLSTER_RAISE = 0.33
PISTOL_HOLSTER_BACK = 0.42
PISTOL_GRIP_CHEST = (-4.0, 0.0, 0.0)  # a slight dip of the shoulders onto the grip
PISTOL_PULL = 0.4  # studs the pistol travels along its barrel
PISTOL_TOP_CHEST = (0.0, -4.0, 3.0)  # top of the pull: upright again, gun shoulder a little back and up
PISTOL_HIP = (-32.0, 8.0, 120.0)  # elbow back, forearm level beside the ribs: the pistol rocked level
PISTOL_OUT = (12.0, 9.0, 74.0)  # pushed out in front at waist height
PISTOL_READY = (8.0, 10.0, 80.0)  # and settled
PISTOL_JOINTS = {"UpperTorso", "RightUpperArm", "RightLowerArm", "RightHand"}

DRAW_PISTOL_SECONDS = 0.5
DRAW_PISTOL_SWAP_AT = 0.09  # hand closed on the grip: the pistol leaves the holster
HOLSTER_PISTOL_SECONDS = 0.4
HOLSTER_PISTOL_SWAP_AT = 0.24  # the pistol is seated: back in the holster


def wrist_of(chest, arm, pelvis=NEUTRAL):
    """Where the right wrist is (root space) for UpperTorso angles `chest` and
    a gun_arm shape `arm` = (raise, out, bend). With a LowerTorso pose
    `pelvis`, `chest` is the UpperTorso's rotation in root space (whole_chest)."""
    raise_, out, bend = arm[:3]
    twist = arm[3] if len(arm) > 3 else 0.0  # the upper arm turned about its own length
    waist = _pelvis_point(pelvis, RIG_WAIST)
    shoulder = [waist[i] + v for i, v in enumerate(_apply(matrix(*chest), RIG_SHOULDER))]
    Rupper = matrix(raise_, twist, out)
    elbow = [shoulder[i] + v for i, v in enumerate(_apply(Rupper, RIG_UPPER_ARM))]
    forearm = _apply(_mul(Rupper, matrix(bend, 0.0, 0.0)), (0.0, -RIG_FOREARM, 0.0))
    return [elbow[i] + forearm[i] for i in range(3)]


def _det(A):
    return (A[0][0] * (A[1][1] * A[2][2] - A[1][2] * A[2][1])
            - A[0][1] * (A[1][0] * A[2][2] - A[1][2] * A[2][0])
            + A[0][2] * (A[1][0] * A[2][1] - A[1][1] * A[2][0]))


def arm_reaching(chest, target, guess, pelvis=NEUTRAL, free="out"):
    """The gun_arm shape (raise, out, bend, twist) that puts the right wrist
    exactly on `target`, found by Newton's method from `guess`. The hand turns
    with gun_arm's muzzle, not with the arm, so a pistol held in it moves
    exactly as the wrist does. `pelvis` as in wrist_of.

    The raise and the bend are always solved for. `free` picks the third:
    "out" (the arm swinging out to the side; the twist stays as guessed) or
    "twist" (the upper arm turning about its own length, which carries a bent
    forearm in toward the body while the elbow stays outside the ribs; the out
    angle stays as guessed). A hand on a hip needs the twist: with "out" the
    whole arm leans in through the side of the chest."""
    q = list(guess) + [0.0] * (4 - len(guess))
    solved = (0, 3, 2) if free == "twist" else (0, 1, 2)
    for _ in range(80):
        at = wrist_of(chest, q, pelvis)
        miss = [target[i] - at[i] for i in range(3)]
        if max(abs(c) for c in miss) < 1e-7:
            return tuple(q)
        columns = []
        for k in solved:
            nudged = list(q)
            nudged[k] += 1e-4
            moved = wrist_of(chest, nudged, pelvis)
            columns.append([(moved[i] - at[i]) / 1e-4 for i in range(3)])
        A = [[columns[k][i] for k in range(3)] for i in range(3)]
        d = _det(A)
        if abs(d) < 1e-12:
            break
        step = []
        for j in range(3):
            B = [row[:] for row in A]
            for i in range(3):
                B[i][j] = miss[i]
            step.append(_det(B) / d)
        scale = min(1.0, 12.0 / max(abs(c) for c in step))
        for j, k in enumerate(solved):
            q[k] += scale * step[j]
    raise ValueError(f"the wrist can't reach {target}")


# The hand on the holstered grip: elbow back and outside the ribs, forearm
# turned in to the hip. (raise, out, bend, twist)
_hang = wrist_of(PISTOL_GRIP_CHEST, PISTOL_GRIP_HANG)
PISTOL_GRIP = arm_reaching(
    PISTOL_GRIP_CHEST,
    [PISTOL_HOLSTER_X, _hang[1] + PISTOL_HOLSTER_RAISE, _hang[2] + PISTOL_HOLSTER_BACK],
    (-55.0, 6.0, 94.0, 18.0), free="twist")


def pistol_pose(chest, arm, muzzle):
    """The gun arm in shape `arm` with the pistol pointing along `muzzle`, and
    the shoulders at `chest`."""
    return merge({"UpperTorso": P(rx=chest[0], ry=chest[1], rz=chest[2])}, gun_arm("Right", chest, arm, muzzle))


def _between(a, b, u):
    return tuple(x + (y - x) * u for x, y in zip(a, b))


def pistol_grip_pose():
    return pistol_pose(PISTOL_GRIP_CHEST, PISTOL_GRIP, PISTOL_MUZZLE)


def pistol_pull(steps=4):
    """The pistol on its way out of the holster, from seated to clear in
    `steps` equal steps: the wrist moves back along the barrel, the pistol
    still pointing down it. Returns a list of (pose, arm shape, chest)."""
    seated = wrist_of(PISTOL_GRIP_CHEST, PISTOL_GRIP)
    out, arm = [], PISTOL_GRIP
    for i in range(steps + 1):
        u = i / steps
        target = [seated[k] - PISTOL_PULL * u * PISTOL_MUZZLE[k] for k in range(3)]
        chest = _between(PISTOL_GRIP_CHEST, PISTOL_TOP_CHEST, u)
        arm = arm_reaching(chest, target, arm, free="twist")
        out.append((pistol_pose(chest, arm, PISTOL_MUZZLE), arm, chest))
    return out


def pistol_reach():
    """The hand just above the grip, about to close on it (or just let go)."""
    seated = wrist_of(PISTOL_GRIP_CHEST, PISTOL_GRIP)
    chest = (-1.0, 0.0, 0.0)
    target = [seated[0] + 0.06, seated[1] + 0.16, seated[2] + 0.05]
    return pistol_pose(chest, arm_reaching(chest, target, PISTOL_GRIP, free="twist"), PISTOL_MUZZLE)


def pistol_ready():
    return pistol_pose((-3.0, 4.0, 0.0), PISTOL_READY, AHEAD)


def draw_pistol():
    """Reach, grip, pull, rock, present: the hand drops onto the holstered
    grip and closes; the pistol comes straight out along its barrel as the
    elbow goes back and up; the muzzle rocks level beside the ribs; the pistol
    is pushed out in front at the waist and settles there. The clip then
    fades into whatever the arm does next (the carry, or the aim)."""
    grip = pistol_grip_pose()
    keys = [
        (0.0, pistol_reach(), CUBIC, IN),
        (0.07, grip, LINEAR, IN),  # the hand lands on the grip
        (0.10, grip, LINEAR, IN),  # closed on it; the pull starts
    ]
    pull = pistol_pull()
    for i in range(1, len(pull)):  # the pull, in a straight line
        keys.append((0.10 + 0.13 * i / (len(pull) - 1), pull[i][0], LINEAR, IN))
    _, arm, chest = pull[-1]
    # The rock: the muzzle comes up to level as the elbow drops forward.
    half = _unit([PISTOL_MUZZLE[i] + AHEAD[i] for i in range(3)])
    keys.append((0.275, pistol_pose(_between(chest, (-1.0, -5.0, 2.0), 0.5), _between(arm, PISTOL_HIP + (0.0,), 0.5), half), LINEAR, IN))
    keys.append((0.32, pistol_pose((-1.0, -5.0, 2.0), PISTOL_HIP, AHEAD), CUBIC, OUT_))
    keys.append((0.40, pistol_pose((-5.0, 6.0, 0.0), PISTOL_OUT, AHEAD), CUBIC, OUT_))  # the push
    keys.append((0.45, pistol_ready(), LINEAR, IN))
    keys.append((DRAW_PISTOL_SECONDS, pistol_ready(), LINEAR, IN))  # held
    return keys


def holster_pistol():
    """The draw backwards: the pistol tips over the holster's mouth, slides in
    along its barrel, and the hand lets go."""
    keys = [(0.0, pistol_ready(), CUBIC, INOUT)]
    pull = pistol_pull()
    last = len(pull) - 1
    for i in range(last, -1, -1):  # over the mouth of the holster, then in along the barrel
        keys.append((0.09 + 0.13 * (last - i) / last, pull[i][0], LINEAR, IN))
    keys.append((0.30, pistol_grip_pose(), CUBIC, OUT_))  # seated, the hand still on it
    keys.append((HOLSTER_PISTOL_SECONDS, pistol_reach(), LINEAR, IN))  # the hand comes off
    return keys


ONE_GUN_JOINTS = {"UpperTorso", "Head", "RightUpperArm", "RightLowerArm", "RightHand"}
ONE_GUN_SHOT_AT = 0.05  # Config.Gun.firstShotAt (one pistol) must match
ONE_GUN_SHOT_SECONDS = 0.36


def one_gun_stance(turn, lean, arm, muzzle=AHEAD):
    """two_gun_stance with only the right pistol: the left arm keeps whatever
    is playing underneath."""
    chest = (lean, turn, 0.0)
    return merge(
        {"UpperTorso": P(rx=lean, ry=turn), "Head": P(rx=2 - lean * 0.5, ry=-turn * 0.85)},
        gun_arm("Right", chest, arm, muzzle),
    )


def one_gun_aim():
    """Holding an aim with one pistol: the arm straight out, the shoulders
    turned so the gun side leads, a slow breath."""
    return [
        (0.0, one_gun_stance(14.0, -5.0, HELD), CUBIC, INOUT),
        (1.2, one_gun_stance(14.0, -3.8, HELD), CUBIC, INOUT),
        (2.4, one_gun_stance(14.0, -5.0, HELD), CUBIC, INOUT),
    ]


def one_gun_shot():
    """One shot, snap and hold: the shoulders whip round and the pistol punches
    out, the recoil throws the arm up and it holds there, then it settles
    onto the aim. The muzzle is exactly ahead as it fires."""
    at = ONE_GUN_SHOT_AT
    kick = one_gun_stance(20.0, -2.0, THROWN, CLIMBING)
    return [
        (0.0, one_gun_stance(14.0, -5.0, HELD), LINEAR, IN),
        (at - 0.01, one_gun_stance(28.0, -8.0, PUNCHED), LINEAR, IN),  # the punch, in a few frames
        (at + 0.03, kick, CUBIC, OUT_),  # the recoil
        (at + 0.12, kick, CUBIC, INOUT),  # held
        (ONE_GUN_SHOT_SECONDS, one_gun_stance(14.0, -5.0, HELD), CUBIC, OUT_),
    ]


# --- the pistol out: its own idle and run (2026-11-30) ---------------------------
# User: "a gunslinger run animation where its kinda like the normal run
# animation, a little more animated", holding the gun "out in front of them,
# like in a right angle pointing it up", and "a different idle animation for
# when the player has their pistol out". Animate plays these instead of the
# idle and the sprint while the character's Armed attribute is true.

UP_AHEAD = (0.0, math.cos(math.radians(20.0)), -math.sin(math.radians(20.0)))  # the sky, tipped a little forward
LOW_READY = (0.0, -math.sin(math.radians(40.0)), -math.cos(math.radians(40.0)))  # forward and down at the ground ahead
PISTOL_RUN_SPEED = RUN_ANIME_SPEED  # same legs and ground speed as the sprint


def whole_chest(pelvis, chest):
    """The UpperTorso's angles in root space: the hips' turn and lean with the
    chest's on top. gun_arm and wrist_of take this, so an arm shape means the
    same thing however the hips are posed."""
    return _euler(_mul(matrix(*pelvis[:3]), matrix(*chest)))


def run_pistol():
    """The gunslinger run, pistol out: the sprint's legs with more in the body
    (the shoulders twist further and the hips bounce more), a little more
    upright, the gun arm bent at a right angle in front with the pistol
    pointing up, riding each footfall, and the left arm pumping hard."""
    down = 0.25
    mid = down / 2
    count = 24

    def pelvis(p):
        drive = 2 * math.pi * (p - mid)
        return (
            -9.0,
            10 * math.cos(2 * math.pi * p),  # the stepping side leads
            3.5 * math.sin(drive),
            0.05 * math.sin(drive),
            -0.2 - 0.1 * math.cos(2 * drive),  # a dip onto each foot, rising in the air
            0.0,
        )

    def chest(p):
        return (-16.0, -16 * math.cos(2 * math.pi * p), -4 * math.sin(2 * math.pi * (p - mid)))

    def sole_pitch(p):  # + is toes up
        if p < down:
            return -4 - 41 * smooth(0.1, down, p)
        return -45 + 41 * smooth(down, 0.9, p)

    def pump(p):  # a right arm driving forward as its own leg goes back; mirrored for the left
        c = math.cos(2 * math.pi * p)
        return {
            "RightUpperArm": P(rx=-18 - 46 * c, rz=8),
            "RightLowerArm": P(rx=90 - 16 * c),
            "RightHand": P(rx=-6),
        }

    keys = planted_gait(
        count=count, length=0.42, speed=PISTOL_RUN_SPEED, stance_share=down, front_share=0.39,
        width=RIG_HIP[0] - 0.06, turnout=0.0, toe_yaw=0.0,
        pelvis=pelvis, chest=chest,
        head=lambda p: P(rx=23, ry=8 * math.cos(2 * math.pi * p)),
        sole_pitch=sole_pitch,
        lift=lambda u: 0.55 * math.sin(math.pi * u ** 0.6) ** 1.5,
        ease=0.35,
        arm=lambda p: {},  # the arms differ left and right, so they go on below
        guess=(45.0, 0.0, -60.0), start=mid,
    )
    out = []
    for n, (time, pose, style, direction) in enumerate(keys):
        p = (n % count) / count
        bounce = math.cos(4 * math.pi * (p - mid))  # once for each footfall
        gun = gun_arm("Right", whole_chest(pelvis(p), chest(p)), (56.0 - 5 * bounce, 7.0, 92.0 + 4 * bounce), UP_AHEAD)
        out.append((time, merge(pose, gun, mirror(pump(p + 0.5))), style, direction))
    return out


def idle_pistol():
    """Standing with the pistol out: feet apart with the gun side a little
    ahead, hips and shoulders turned, the pistol held low in front pointing at
    the ground ahead, the left hand resting on the other pistol in its
    holster, eyes forward. A slow breath, a shift of weight, a look around."""
    guesses = {"right": (12.0, 4.0, -20.0), "left": (6.0, 4.0, -20.0)}
    seated = wrist_of(PISTOL_GRIP_CHEST, PISTOL_GRIP)
    holstered = [seated[i] - RIG_ROOT_JOINT[i] for i in range(3)]  # the right holstered grip, from the root joint
    holstered[1] += 0.06  # the hand rests on top of it

    def pose(breath, look, shift):
        pelvis = (0.0, 12.0, shift, 0.03 * shift, -0.035 - 0.008 * breath, 0.0)
        chest = (-3.0 - breath, 6.0, -shift)
        total = whole_chest(pelvis, chest)
        gun = gun_arm("Right", total, (6.0 + breath, 8.0, 56.0 - breath), LOW_READY)
        # The left arm is solved as a right arm in a mirror.
        mirrored = (pelvis[0], -pelvis[1], -pelvis[2], -pelvis[3], pelvis[4], pelvis[5])
        rest = arm_reaching(whole_chest(mirrored, (chest[0], -chest[1], -chest[2])),
                            _pelvis_point(mirrored, holstered), PISTOL_GRIP, mirrored, free="twist")
        down_barrel = _apply(matrix(*mirrored[:3]), PISTOL_MUZZLE)
        off = mirror(gun_arm("Right", whole_chest(mirrored, (chest[0], -chest[1], -chest[2])), rest, down_barrel))
        return merge(
            {"LowerTorso": pelvis, "UpperTorso": P(rx=chest[0], ry=chest[1], rz=chest[2]),
             "Head": P(rx=3, ry=-14 + look)},
            pinned_legs(pelvis, (0.58, -0.22, 0.0), (0.58, 0.18, 0.0), -10.0, guesses),
            gun, off,
        )
    return [
        (0.0, pose(0.0, 0.0, 0.0), CUBIC, INOUT),
        (1.1, pose(1.5, 9.0, 1.2), CUBIC, INOUT),
        (2.2, pose(0.0, 0.0, 0.0), CUBIC, INOUT),
        (3.3, pose(1.5, -7.0, -1.0), CUBIC, INOUT),
        (4.4, pose(0.0, 0.0, 0.0), CUBIC, INOUT),
    ]


# --- taking a hit ---------------------------------------------------------------

def hit_flinch():
    """A target taking a hit (user, 2026-11-30: hits should look impactful):
    the chest snaps back and twists, the head whips back, the arms jolt out,
    the knees give and the hips are knocked back a little; it holds there for
    a couple of frames, rocks forward past upright, and settles. Whole body,
    a third of a second. Each client plays it on the target (EffectsHud) over
    whatever the target was doing; the snap is nearly instant on purpose."""
    def arms(back, out, bend):
        one = {"RightUpperArm": P(rx=-back, rz=out), "RightLowerArm": P(rx=bend)}
        return merge(one, mirror(one))

    rest = merge(stance(8.0), arms(2, 6, 16), {"UpperTorso": P(rx=-2), "Head": P(rx=2)})
    hit = merge(stance(24.0), arms(30, 34, 42), {
        "LowerTorso": P(rx=6, z=0.14),
        "UpperTorso": P(rx=21, ry=-11), "Head": P(rx=17, ry=7),
    })
    held = merge(stance(22.0), arms(26, 30, 40), {
        "LowerTorso": P(rx=5, z=0.12),
        "UpperTorso": P(rx=18, ry=-9), "Head": P(rx=14, ry=6),
    })
    rock = merge(stance(15.0), arms(-8, 10, 24), {
        "LowerTorso": P(rx=-2, z=-0.03),
        "UpperTorso": P(rx=-10, ry=3), "Head": P(rx=-6),
    })
    return [
        (0.0, rest, LINEAR, IN),
        (0.04, hit, LINEAR, IN),  # the snap, in a frame or two
        (0.1, held, CUBIC, INOUT),  # held
        (0.21, rock, CUBIC, INOUT),  # rocking forward past upright
        (0.34, rest, CUBIC, OUT_),
    ]


# --- the second pistol look (2026-11-30) ------------------------------------------
# User: the pistol idle should be "more cool" than a hand on the gun and a
# hand on the belt: "hands normal", and every so often the gun goes from
# hanging down to "flipping it up and having it pointed up", "like a cool
# anime guy posing"; aiming should "TURN their body so they are turning their
# head to the side"; slides for the side directions and ones for holding the
# pistol ("maybe they have their arm bent?"); "a different run animation",
# with the arms-back anime run saved for a high enough speed level.


def leg_at(side, pelvis, ankle, thigh_turn, guess, sole):
    """One leg with its ankle at `ankle` (root space) for LowerTorso pose
    `pelvis`, the thigh turned `thigh_turn` degrees from the hips, and the
    foot held at `sole` = (pitch, yaw, roll) in root space whatever the shin
    does (+ pitch is toes up, + yaw turns the toes left, - roll puts the
    right edge down). The left leg is solved as a right leg in a mirror, so
    give its `thigh_turn` the right-leg way (- is toes out); `ankle` and
    `sole` are given as they really are. `guess` is where the solver starts:
    one leg's angles, or a dict holding both legs' last answers, which is
    then kept up to date."""
    if side == "Left":
        pelvis = (pelvis[0], -pelvis[1], -pelvis[2], -pelvis[3], pelvis[4], pelvis[5])
        ankle = (-ankle[0], ankle[1], ankle[2])
        sole = (sole[0], -sole[1], -sole[2])
    memory = guess if isinstance(guess, dict) else None  # {"right": .., "left": ..}: each leg's last answer
    q, Rshin = leg_ik(pelvis, ankle, thigh_turn, memory[side.lower()] if memory else guess)
    if memory:
        memory[side.lower()] = q
    foot = _euler(_mul(_transpose(Rshin), matrix(*sole)))
    leg = {
        "RightUpperLeg": P(rx=q[0], ry=thigh_turn, rz=q[1]),
        "RightLowerLeg": P(rx=q[2]),
        "RightFoot": P(rx=foot[0], ry=foot[1], rz=foot[2]),
    }
    return mirror(leg) if side == "Left" else leg


def sole_height(pitch=0.0, roll=0.0):
    """How high the ankle sits with the lowest edge of a tilted sole on the
    ground (the sole is a stud long and a stud wide)."""
    p, r = math.radians(abs(pitch)), math.radians(abs(roll))
    return RIG_GROUND + RIG_ANKLE_HEIGHT * math.cos(p) * math.cos(r) + RIG_FOOT_HALF * (math.sin(p) + math.sin(r))


def loose_arm(back=4.0, out=7.0, bend=14.0):
    """A right arm hanging naturally: a little behind the body, elbow soft."""
    return {"RightUpperArm": P(rx=-back, rz=out), "RightLowerArm": P(rx=bend), "RightHand": P(rx=-4)}


# The pistol as a turn about the hand, in degrees from level and pointing
# ahead (+ lifts the muzzle). Hanging at the side it points down and a touch
# forward with the sights forward; held up it points at the sky, tipped a
# little forward, with the sights toward the face. Going from one to the
# other by way of level is how a wrist really turns.
GUN_HANGING = -80.0
GUN_SKYWARD = 76.0
ARM_HANGING = (5.0, 7.0, 14.0, 0.0)  # (raise, out, bend, twist)
ARM_SKYWARD = (26.0, 16.0, 118.0, 8.0)  # upper arm by the ribs, forearm folded up, pistol beside the jaw
FLIP_SECONDS = 0.42
FLIP_STEPS = 8


def idle_gunslinger():
    """Standing with the pistol out, posing. Two held looks and a flip
    between them, about ten seconds round:

      gun down  weight on the left leg, the right foot out ahead, shoulders
                tipped against the hips, chin down and the eyes off to the
                left, both arms hanging, the pistol pointing at the ground
      the flip  the pistol whirls once around the hand as the forearm
                snaps up (and once the other way going back down)
      gun up    weight across onto the right leg, squarer, the pistol
                upright beside the jaw, eyes ahead over the gun shoulder

    The hips never turn (only shift and tip), so the stride fades in over
    this without the body swinging round."""
    guesses = {"right": (10.0, 4.0, -15.0), "left": (6.0, 4.0, -15.0)}
    down = dict(pelvis=(0.0, 0.0, -3.0, -0.09, -0.1, 0.0), chest=(-1.0, 5.0, 5.0), head=(-7.0, 20.0, 3.0),
                arm=ARM_HANGING, off=(6.0, 8.0, 12.0))
    up = dict(pelvis=(0.0, 0.0, 2.5, 0.07, -0.1, 0.0), chest=(-3.0, 8.0, -3.0), head=(-5.0, -16.0, -3.0),
              arm=ARM_SKYWARD, off=(-2.0, 6.0, 20.0))

    def pose(w, breath, gun):
        """w: 0 is the gun-down look, 1 the gun-up one. gun: the pistol's turn."""
        pelvis = _between(down["pelvis"], up["pelvis"], w)
        pelvis = pelvis[:4] + (pelvis[4] - 0.008 * breath,) + pelvis[5:]
        chest = _between(down["chest"], up["chest"], w)
        chest = (chest[0] - breath, chest[1], chest[2])
        head = _between(down["head"], up["head"], w)
        arm = _between(down["arm"], up["arm"], w)
        arm = (arm[0] + 0.6 * breath, arm[1], arm[2] - breath * (1 - w), arm[3])
        off = _between(down["off"], up["off"], w)
        return merge(
            {"LowerTorso": pelvis, "UpperTorso": P(rx=chest[0], ry=chest[1], rz=chest[2]),
             "Head": P(rx=head[0] + 0.5 * breath, ry=head[1], rz=head[2])},
            leg_at("Right", pelvis, (0.63, sole_height(), -0.3), -14.0, guesses, (0.0, -16.0, 0.0)),
            leg_at("Left", pelvis, (-0.52, sole_height(), 0.14), -8.0, guesses, (0.0, 10.0, 0.0)),
            gun_arm("Right", whole_chest(pelvis, chest), arm, AHEAD, spin=gun),
            mirror(loose_arm(off[0], off[1], off[2] + breath)),
        )

    def flip(start, rising):
        keys = []
        a, b = (GUN_HANGING, GUN_SKYWARD + 360.0) if rising else (GUN_SKYWARD, GUN_HANGING - 360.0)
        for i in range(1, FLIP_STEPS + 1):
            u = i / FLIP_STEPS
            w = smooth(0.0, 1.0, u) if rising else 1 - smooth(0.0, 1.0, u)
            keys.append((start + FLIP_SECONDS * u, pose(w, 0.0, a + (b - a) * u), LINEAR, IN))
        return keys

    keys = [
        (0.0, pose(0, 0.0, GUN_HANGING), CUBIC, INOUT),
        (1.6, pose(0, 1.5, GUN_HANGING), CUBIC, INOUT),
        (3.2, pose(0, 0.0, GUN_HANGING), LINEAR, IN),
    ]
    keys += flip(3.2, True)
    keys[-1] = keys[-1][:2] + (CUBIC, INOUT)
    keys += [
        (5.4, pose(1, 1.5, GUN_SKYWARD), CUBIC, INOUT),
        (7.2, pose(1, 0.0, GUN_SKYWARD), LINEAR, IN),
    ]
    keys += flip(7.2, False)
    keys[-1] = keys[-1][:2] + (CUBIC, INOUT)
    keys += [
        (8.8, pose(0, 1.5, GUN_HANGING), CUBIC, INOUT),
        (10.0, pose(0, 0.0, GUN_HANGING), CUBIC, INOUT),
    ]
    return keys


# The duelist aim: side on to the target, the gun shoulder leading, the pistol
# arm straight out along the line of the shoulders, the head turned to look
# down it. Standing, the hips turn DUEL_HIPS and the chest the rest of
# DUEL_TURN; on the move the hips belong to the walk and face ahead, so the
# turn is all in the waist and smaller. Animate cross-fades the standing and
# moving clips by how much the legs are striding. Each pair is built for its
# own hips, so the muzzle is exactly ahead in both.
DUEL_HIPS = 34.0
DUEL_TURN = 68.0  # hips and chest together, standing
DUEL_TURN_MOVING = 44.0
DUEL_LEAN = -5.0  # toward the target
DUEL_HELD = (89.0, -3.0, 5.0)


def duel_upper(hips, turn, lean, arm, muzzle=AHEAD, look=5.0):
    """The chest, head and gun arm for a pelvis turned `hips` degrees: the
    chest ends up turned `turn` and leaned `lean` in root space, the head
    looking `look` degrees left of dead ahead, the arm in `arm`'s shape."""
    total = (lean, turn, 0.0)
    chest = _euler(_mul(_transpose(matrix(0.0, hips, 0.0)), matrix(*total)))
    head = _euler(_mul(_transpose(matrix(*total)), matrix(-4.0, look, -3.0)))
    return merge(
        {"UpperTorso": P(rx=chest[0], ry=chest[1], rz=chest[2]), "Head": P(rx=head[0], ry=head[1], rz=head[2])},
        gun_arm("Right", total, arm, muzzle),
    )


def duel_legs(breath=0.0, guesses=None):
    """The standing duelist's hips, legs and off arm: the right foot ahead
    pointing at the target, the left behind and turned out, knees soft, the
    left arm hanging a little behind."""
    guesses = guesses or {"right": (20.0, 0.0, -20.0), "left": (-10.0, 6.0, -20.0)}
    pelvis = (0.0, DUEL_HIPS, 0.0, 0.0, -0.13 - 0.006 * breath, -0.05)
    return merge(
        {"LowerTorso": pelvis},
        leg_at("Right", pelvis, (0.36, sole_height(), -0.78), -28.0, guesses, (0.0, 6.0, 0.0)),
        leg_at("Left", pelvis, (-0.5, sole_height(), 0.6), -20.0, guesses, (0.0, 58.0, 0.0)),
        mirror(loose_arm(16.0, 9.0, 26.0)),
    )


def duel_aim(standing):
    hips, turn = (DUEL_HIPS, DUEL_TURN) if standing else (0.0, DUEL_TURN_MOVING)
    guesses = {"right": (20.0, 0.0, -20.0), "left": (-10.0, 6.0, -20.0)}

    def pose(breath):
        upper = duel_upper(hips, turn, DUEL_LEAN + breath, DUEL_HELD)
        return merge(upper, duel_legs(breath, guesses)) if standing else upper
    return [
        (0.0, pose(0.0), CUBIC, INOUT),
        (1.2, pose(1.2), CUBIC, INOUT),
        (2.4, pose(0.0), CUBIC, INOUT),
    ]


DUEL_SHOT_AT = 0.05  # Config.Gun.firstShotAt (one pistol) must match
DUEL_SHOT_SECONDS = 0.36


def duel_shot(standing):
    """One shot from the duelist aim, snap and hold: the shoulders whip a
    little further round and the pistol punches out, the recoil throws the
    arm up and rocks the chest back and it holds there, then it settles onto
    the aim. The muzzle is exactly ahead as it fires. Upper body only."""
    hips, turn = (DUEL_HIPS, DUEL_TURN) if standing else (0.0, DUEL_TURN_MOVING)
    at = DUEL_SHOT_AT
    held = duel_upper(hips, turn, DUEL_LEAN, DUEL_HELD)
    kick = duel_upper(hips, turn - 5.0, DUEL_LEAN + 6.0, THROWN, CLIMBING, look=3.0)
    return [
        (0.0, held, LINEAR, IN),
        (at - 0.01, duel_upper(hips, turn + 8.0, DUEL_LEAN - 3.0, PUNCHED), LINEAR, IN),  # the punch, in a few frames
        (at + 0.03, kick, CUBIC, OUT_),  # the recoil
        (at + 0.12, kick, CUBIC, INOUT),  # held
        (DUEL_SHOT_SECONDS, held, CUBIC, OUT_),
    ]


POWER_RUN_SPEED = RUN_ANIME_SPEED  # same legs and ground speed as the sprint
# Third version (2026-12-06, anime movement rules): 12 frames a step at 60 fps
# (was 0.42 s a stride), the heel kicked above knee height behind, the knee
# driven through in front, and the flight held a beat while both feet are off
# the ground. Planted feet still move at exactly the ground speed.
POWER_RUN_SECONDS = 0.40
POWER_RUN_HEEL = 1.45  # studs: the heel folded up toward the seat behind
POWER_RUN_KNEE = 0.95  # the knee driven high through the front
POWER_RUN_FLIGHT_HOLD = 0.8
POWER_RUN_SINK = 0.13  # studs: how far the hips drop onto each foot (was 0.08)
POWER_RUN_ARM_MID = 5.0  # degrees against the chest
POWER_RUN_ARM_SWING = 65.0  # back to -60 (elbow high behind), forward to +70 (fist by the chin)
SNAP_POWER = 0.45  # below 1, a wave lingers at its ends and snaps through the middle


def snap_wave(c):
    """A -1..1 wave reshaped the anime way: it holds near each extreme and
    snaps through zero. Used for arms and twists, never for the planted legs."""
    return math.copysign(abs(c) ** SNAP_POWER, c)


def run_power():
    """The everyday run: the sprint's planted legs and forward lean with both
    arms pumping close to the body, fore and aft, each fist driving forward
    as its own leg goes back and passing the hip on the way.

    Second version. The first carried the forearms level at chest height
    with the elbows out and twisted the shoulders 15 degrees against the
    hips, and the user said it "seems like we are crab walking": from the
    front it was all elbows, and the twist read as a side-to-side scuttle.
    Here the arms stay flat to the sides and hang lower, and the shoulders
    and hips barely turn, so everything in it moves along the line of the
    run. (The arms-swept-back sprint is kept for characters with a high
    enough speed level. First version: asset 75448985160078.)"""
    down = 0.25
    mid = down / 2

    def pelvis(p):
        drive = 2 * math.pi * (p - mid)
        return (
            -10.0,
            5 * math.cos(2 * math.pi * p),  # the stepping side leads, a little
            2 * math.sin(drive),
            0.03 * math.sin(drive),
            -0.22 - POWER_RUN_SINK * math.cos(2 * drive),  # the force goes into the sink onto each foot, rising in the air
            0.0,
        )

    def sole_pitch(p):  # + is toes up
        if p < down:
            return -4 - 41 * smooth(0.1, down, p)
        return -45 + 41 * smooth(down, 0.9, p)

    def pump(p):
        c = snap_wave(math.cos(2 * math.pi * p))  # 1 as the right foot lands: the right arm is back
        # Anime pump (third version): the fist comes up by the chin in front and
        # the elbow drives high behind, each held a beat at its extreme and
        # snapped through the middle. Elbows stay in at the sides (rz 3), so it
        # still moves along the line of the run, not the old crab walk.
        return {
            "RightUpperArm": P(rx=POWER_RUN_ARM_MID - POWER_RUN_ARM_SWING * c, rz=3),
            "RightLowerArm": P(rx=90 - 22 * c),  # bent hardest when in front
            "RightHand": P(rx=-6),
        }

    return planted_gait(
        count=24, length=POWER_RUN_SECONDS, speed=POWER_RUN_SPEED, stance_share=down, front_share=0.39,
        width=RIG_HIP[0] - 0.06, turnout=0.0, toe_yaw=0.0,
        pelvis=pelvis,
        chest=lambda p: (-22.0, -7 * snap_wave(math.cos(2 * math.pi * p)), -2 * math.sin(2 * math.pi * (p - mid))),
        head=lambda p: P(rx=25, ry=3 * math.cos(2 * math.pi * p)),
        sole_pitch=sole_pitch,
        lift=heel_kick_lift(heel=POWER_RUN_HEEL, knee=POWER_RUN_KNEE),
        ease=0.35,
        arm=pump,
        guess=(45.0, 0.0, -60.0), start=mid,
        flight_hold=POWER_RUN_FLIGHT_HOLD,
    )


# Slides with the pistol out. With the gun down the character faces the way
# it slides, so that is the bare-handed slide with the gun arm folded up.
# With the gun up the character keeps facing the crosshair while the slide
# carries it wherever it was going: ahead, to either side, or backward. In
# those four the hips stay level and face ahead (they only sink, shift and
# tip sideways), because the aim and shot clips sit on top of them and are
# built for hips like that; tipped any other way the muzzle would leave the
# crosshair. Each carries the moving duelist aim itself, so it looks the same
# in the moment after the gun comes down.
SLIDE_ARM_FOLDED = ((34.0, 14.0, 122.0), UP_AHEAD)


def slide_aiming(pelvis, right, left, off):
    """A held slide pose with a small shudder. `right` and `left` are
    (ankle, thigh turn, guess, sole) for leg_at; `off` is the left arm as
    (back, out, bend)."""
    def pose(shudder):
        hips = pelvis[:4] + (pelvis[4] + 0.02 * shudder,) + pelvis[5:]
        return merge(
            {"LowerTorso": hips},
            leg_at("Right", hips, *right), leg_at("Left", hips, *left),
            duel_upper(0.0, DUEL_TURN_MOVING, DUEL_LEAN, DUEL_HELD),
            mirror(loose_arm(*off)),
        )
    return [
        (0.0, pose(0.0), LINEAR, IN),
        (0.1, pose(1.0), LINEAR, IN),
        (0.2, pose(0.0), LINEAR, IN),
    ]


def slide_aim_forward():
    """On one knee: the left knee and shin down and trailing, the right foot
    planted out in front, the body upright over them."""
    return slide_aiming(
        (0.0, 0.0, 0.0, 0.0, -0.9, 0.0),
        ((0.52, sole_height(8.0), -1.0), -6.0, (80.0, 0.0, -80.0), (8.0, 0.0, 0.0)),
        ((-0.5, RIG_GROUND + 0.5, 1.4), 0.0, (-20.0, 0.0, -90.0), (-80.0, 0.0, 0.0)),
        (30.0, 26.0, 30.0),
    )


def slide_aim_side(to_left):
    """A side skid: the leg on the side it is travelling to stretched out
    along the ground on the inside edge of its foot, the other folded under
    the hips in a deep squat on the ball of its foot, the body tipped back
    from the way it is going."""
    lead = ((1.8, sole_height(roll=24.0), -0.15), -4.0, (10.0, 60.0, -15.0), (0.0, 0.0, 24.0))
    # A thigh folded this far forward spins about its own length when it is
    # "turned", which swings the shin: + is what carries the knee outward here.
    # (The ankle sits 0.1 higher than the sole needs: folded this far, the
    # back corner of the shin would otherwise dip into the ground.)
    fold = ((-0.85, sole_height(-28.0) + 0.1, 0.1), 30.0, (65.0, 20.0, -140.0), (-28.0, 20.0, 0.0))
    if to_left:
        # mirror: what was worked out for a right lead leg becomes the left one
        lead_l = ((-lead[0][0], lead[0][1], lead[0][2]), lead[1], lead[2], (lead[3][0], -lead[3][1], -lead[3][2]))
        fold_r = ((-fold[0][0], fold[0][1], fold[0][2]), fold[1], fold[2], (fold[3][0], -fold[3][1], -fold[3][2]))
        return slide_aiming((0.0, 0.0, -12.0, 0.12, -1.02, 0.0), fold_r, lead_l, (-10.0, 52.0, 24.0))
    return slide_aiming((0.0, 0.0, 12.0, -0.12, -1.02, 0.0), lead, fold, (14.0, 30.0, 34.0))


def slide_aim_back():
    """Skidding backward: the right leg stretched out in front with the heel
    dug in, the left folded under the hips on the ball of its foot."""
    return slide_aiming(
        (0.0, 0.0, 0.0, 0.0, -1.0, 0.1),
        ((0.5, sole_height(16.0), -1.5), -4.0, (60.0, 0.0, -20.0), (16.0, 0.0, 0.0)),
        ((-0.74, sole_height(-30.0) + 0.1, 0.3), 30.0, (65.0, 20.0, -140.0), (-30.0, 22.0, 0.0)),
        (24.0, 30.0, 40.0),
    )


# --- side steps: walking any way while facing the target (2026-11-30) --------------
# User: with the pistol out the character faces the crosshair, and moving
# sideways played the forward walk; "we want to have animations that make
# sense, like the player is facing a target but walking to the sides".
#
# planted_gait only walks straight ahead (and builds the left leg as the
# right leg half a stride later, which only holds going straight). This one
# walks at any angle with the body still facing ahead: each planted foot
# moves straight back along the line of travel at exactly `speed`.

def directed_gait(*, angle, count, length, speed, stance_share, front_share, width, turnout, toe_yaw,
                  pelvis, chest, head, sole_pitch, lift, ease, arm, guess, turn=0.0, middle=None):
    """A looped walk that travels `angle` degrees to the right of where the
    body faces (0 ahead, 90 straight to the right), feet planted. Arguments
    as planted_gait; `width` is how far each foot's track is from the middle
    at its midpoint. Phase 0 is the right foot landing, the left lands half
    a stride later."""
    travel = speed * stance_share * length
    front = front_share * travel
    back = travel - front
    way = (math.sin(math.radians(angle)), -math.cos(math.radians(angle)))  # (x, z) of the line of travel
    # `turn`: the legs are turned this many degrees to the right at the hip
    # joints, as if the lower body faced that way, while the hips themselves
    # stay where `pelvis` puts them. The middles of the two feet's tracks turn
    # with them (the right foot's swings round behind, the left's in front),
    # and so do the knees and the toes.
    swing = math.radians(turn)
    # `middle` may be given outright: (x, z) of the middle of the right foot's
    # track (the left's is opposite).
    middle = middle or (width * math.cos(swing), width * math.sin(swing))

    def along(p):
        """How far along the line of travel the foot is from the middle of
        its track at phase p (0 is landing), and how high it is lifted."""
        if p < stance_share:
            return front - travel * p / stance_share, 0.0
        u = (p - stance_share) / (1 - stance_share)
        slope = -ease * travel / stance_share * (1 - stance_share)  # still moving back as it leaves and lands
        s = ((2 * u ** 3 - 3 * u ** 2 + 1) * -back + (u ** 3 - 2 * u ** 2 + u) * slope
             + (-2 * u ** 3 + 3 * u ** 2) * front + (u ** 3 - u ** 2) * slope)
        return s, lift(u)

    def solve(side):
        sign = 1.0 if side == "Right" else -1.0
        offset = 0.0 if side == "Right" else 0.5
        # The left leg is solved as a right leg in a mirror, where a turn to
        # the right is a turn inward.
        thigh_turn = turnout - turn if side == "Right" else turnout + turn
        sole_yaw = toe_yaw - turn if side == "Right" else toe_yaw + turn
        poses, q = [None] * count, guess
        for lap in range(2):  # the first lap only warms the solver up, so the loop closes smoothly
            for i in range(count):
                p = i / count
                mine = (p + offset) % 1.0
                s, up = along(mine)
                pitch = sole_pitch(mine)
                rad = math.radians(pitch)
                contact = RIG_ANKLE_HEIGHT * math.cos(rad) + RIG_FOOT_HALF * math.sin(abs(rad))
                ankle = (sign * middle[0] + way[0] * s, RIG_GROUND + contact + up, sign * middle[1] + way[1] * s)
                hips = pelvis(p)
                if side == "Left":  # solved as a right leg in a mirror
                    hips = (hips[0], -hips[1], -hips[2], -hips[3], hips[4], hips[5])
                    ankle = (-ankle[0], ankle[1], ankle[2])
                q, Rshin = leg_ik(hips, ankle, thigh_turn, q, _right_ankle_turned)
                sole = _mul(matrix(0.0, sole_yaw, 0.0), matrix(pitch, 0.0, 0.0))
                foot = _euler(_mul(_transpose(Rshin), sole))
                thigh = turned_thigh(thigh_turn, q)
                leg = {
                    "RightUpperLeg": P(rx=thigh[0], ry=thigh[1], rz=thigh[2]),
                    "RightLowerLeg": P(rx=q[2]),
                    "RightFoot": P(rx=foot[0], ry=foot[1], rz=foot[2]),
                }
                poses[i] = mirror(leg) if side == "Left" else leg
        return poses

    right, left = solve("Right"), solve("Left")
    keys = []
    for n in range(count + 1):
        i = n % count
        p = i / count
        ribs = chest(p)
        body = {
            "LowerTorso": pelvis(p),
            "UpperTorso": P(rx=ribs[0], ry=ribs[1], rz=ribs[2]),
            "Head": head(p),
        }
        keys.append((length * n / count, merge(right[i], left[i], arm(p), mirror(arm(p + 0.5)), body), LINEAR, IN))
    return keys


def mirrored(keys):
    """A whole clip flipped left for right."""
    return [(time, mirror(poses), style, direction) for time, poses, style, direction in keys]


STRAFE_SPEED = WALK_ANIME_SPEED  # the same ground speed as the walk, so the pace doesn't change with direction


def turned_walk(angle, turn, middle=None, length=0.52, drop=0.17):
    """Walking `angle` degrees to the right of where the body faces with the
    legs turned `turn` degrees that way: an ordinary heel-to-toe walk laid
    along the line of travel at standing height, knees and toes pointing
    most of the way toward where it is going, each foot stepping across the
    other (the left in front, the right behind). The second version of the
    side steps: the first was a wide, low shuffle with the feet pointing
    ahead, which the user said "looks like they are crab walking"; "the side
    walks should be like the player is turning their body and their legs are
    walking in the direction".

    The hips themselves still face ahead and stay level, because the aim and
    shot clips sit on top of them and are built for hips like that: turn the
    hips and the muzzle leaves the crosshair. The turn is made at the hip
    joints instead. With the gun down the clip's own chest turns part of the
    way with the legs and the head looks back ahead."""
    rad = math.radians(angle)

    def pelvis(p):
        sway = 2 * math.pi * (p - 0.05)
        side = 0.05 * math.sin(sway)  # a little weight shift across the line of travel
        return (
            0.0,
            0.0,
            -2.5 * math.sin(rad),  # leaning a touch into the way it is going
            side * math.cos(rad),
            -drop - 0.1 * math.cos(2 * sway),  # lowest with both feet down, rising over the planted leg
            side * math.sin(rad),
        )

    def sole_pitch(p):  # + is toes up
        if p < 0.08:
            return 12 * (1 - smooth(0.0, 0.08, p))  # heel first, then the foot rolls flat
        if p < 0.4:
            return 0.0
        if p < 0.58:
            return -24 * smooth(0.4, 0.58, p)  # the heel peels up before the toe leaves
        return -24 + 36 * smooth(0.58, 0.94, p)

    twist = 0.45 * turn  # how far the chest goes round with the legs (gun down)
    return directed_gait(
        angle=angle, turn=turn, middle=middle, count=24, length=length, speed=STRAFE_SPEED, stance_share=0.58, front_share=0.47,
        width=0.53, turnout=-4.0, toe_yaw=-5.0,
        pelvis=pelvis,
        chest=lambda p: (-3.0, -twist - 7 * math.cos(2 * math.pi * p), 0.0),
        head=lambda p: P(rx=3, ry=0.85 * twist + 3 * math.cos(2 * math.pi * p)),
        sole_pitch=sole_pitch,
        lift=lambda u: 0.2 * math.sin(math.pi * u) ** 2,
        ease=0.5,
        arm=lambda p: low_carry(0.8 * math.cos(2 * math.pi * p)),  # back as its own leg steps forward
        guess=(10.0, 3.0, -35.0),
    )


def strafe_forward():
    """Walking straight ahead with the pistol out: the same walk as the side
    steps with nothing turned. The everyday walk swings its hips 6 degrees
    each way and tips them forward, and the aim on top swung with them (the
    muzzle wandered 6 degrees off the crosshair every step, measured with
    TransitionAudit); these hips stay level and facing ahead. Played backward
    it is the walk backward."""
    return turned_walk(0.0, 0.0, length=0.56)


def strafe_right():
    """Walking straight to the right while facing ahead (the left one is its
    mirror). (The first version, the shuffle: assets 128979667733168 right,
    80504678964245 left.)"""
    # The hips stay side by side across the line of travel, a stud apart, so
    # each foot's track is centred nearer its own hip than a body really
    # facing that way would have it; otherwise the trailing leg can't reach
    # its landing.
    return turned_walk(90.0, 70.0, middle=(0.45, 0.47), length=0.48)


def strafe_forward_right():
    """Walking ahead and to the right at 45 degrees while facing ahead (its
    mirror goes ahead and to the left; played backward they are the two
    backward diagonals). (The first version, legs not turned: assets
    106243741342876 right, 78675237613425 left.)"""
    return turned_walk(45.0, 36.0, length=0.46, drop=0.19)


def run_pistol_back():
    """The run with the pistol out, second version (user, 2026-11-30: the
    first, pistol held up in front on a right-angle arm, "looks kinda
    goofy"; instead "leaning forwards", the "non dominant hand" pumping,
    and "they kinda hold their pistol back"). The sprint's planted legs and
    forward lean; the left arm pumps hard, its fist driving forward as the
    left leg goes back; the gun arm is swept back and a little out behind
    the hip, nearly straight, the pistol trailing along it, swaying only
    slightly with the stride."""
    down = 0.25
    mid = down / 2

    def pelvis(p):
        drive = 2 * math.pi * (p - mid)
        return (
            -10.0,
            8 * math.cos(2 * math.pi * p),  # the stepping side leads
            3 * math.sin(drive),
            0.04 * math.sin(drive),
            -0.2 - 0.08 * math.cos(2 * drive),
            0.0,
        )

    def sole_pitch(p):  # + is toes up
        if p < down:
            return -4 - 41 * smooth(0.1, down, p)
        return -45 + 41 * smooth(down, 0.9, p)

    def pump(p):  # as a right arm; mirrored for the left
        c = math.cos(2 * math.pi * p)
        return {
            "RightUpperArm": P(rx=-12 - 52 * c, rz=9 + 3 * c),
            "RightLowerArm": P(rx=96 - 18 * c),
            "RightHand": P(rx=-6),
        }

    def trailing(p):  # the gun arm, held back
        c = math.cos(2 * math.pi * p)
        return {
            "RightUpperArm": P(rx=-70 - 4 * c, rz=18 + 2 * c),
            "RightLowerArm": P(rx=14 + 3 * c),
            "RightHand": P(rx=-10),
        }

    count = 24
    keys = planted_gait(
        count=count, length=0.42, speed=PISTOL_RUN_SPEED, stance_share=down, front_share=0.39,
        width=RIG_HIP[0] - 0.06, turnout=0.0, toe_yaw=0.0,
        pelvis=pelvis,
        chest=lambda p: (-21.0, -12 * math.cos(2 * math.pi * p), -3 * math.sin(2 * math.pi * (p - mid))),
        head=lambda p: P(rx=27, ry=5 * math.cos(2 * math.pi * p)),
        sole_pitch=sole_pitch,
        lift=lambda u: 0.55 * math.sin(math.pi * u ** 0.6) ** 1.5,
        ease=0.35,
        arm=lambda p: {},  # the arms differ left and right, so they go on below
        guess=(45.0, 0.0, -60.0), start=mid,
    )
    out = []
    for n, (time, pose, style, direction) in enumerate(keys):
        p = (n % count) / count
        out.append((time, merge(pose, trailing(p), mirror(pump(p + 0.5))), style, direction))
    return out


# --- reloading the pistol (2026-11-30) ---------------------------------------------
# User: "what if we also make a reload pistol animation?". Upper body only, so
# it plays over standing, walking or running. Config.Gun.reloadSeconds must
# match RELOAD_SECONDS.
RELOAD_SECONDS = 1.15
RELOAD_JOINTS = ARMS | {"UpperTorso", "Head"}
RELOAD_HELD = (30.0, -14.0, 97.0)  # the pistol brought in front of the chest, forearm folded up
RELOAD_TIPPED = (-0.38, 0.84, -0.39)  # its muzzle thrown up and to the left: the cylinder swung open


def reload_pistol():
    """A revolver reload, quick and showy: the pistol snaps up in front of
    the chest with the muzzle thrown up and across (the cylinder open), the
    eyes drop to it, the left hand comes over and presses rounds home twice,
    the wrist flicks the pistol level again (the cylinder shut), it spins
    once around the hand, and settles out in front at the waist."""
    guess = {"left": (40.0, -20.0, 95.0)}

    def pose(chest, gun, muzzle, look, hand=None, spin=0.0):
        """hand: where the left wrist goes, as an offset from the right
        wrist (root space); None leaves the left arm hanging."""
        out = merge(
            {"UpperTorso": P(rx=chest[0], ry=chest[1], rz=chest[2]), "Head": P(rx=look[0], ry=look[1])},
            gun_arm("Right", chest, gun, muzzle, spin=spin),
        )
        if hand is None:
            return merge(out, mirror(loose_arm(2.0, 7.0, 24.0)))
        wrist = wrist_of(chest, gun)
        target = (wrist[0] + hand[0], wrist[1] + hand[1], wrist[2] + hand[2])
        left = arm_to("Left", NEUTRAL, chest, target, guess["left"], P(rx=-10))
        return merge(out, left)

    ready = pose((-3.0, 4.0, 0.0), PISTOL_READY, AHEAD, (2.0, 0.0))
    over = (-8.0, -7.0, 0.0)  # curled over the pistol, turned a little toward it
    held = lambda hand, dip=0.0: pose(over, (RELOAD_HELD[0] - dip, RELOAD_HELD[1], RELOAD_HELD[2]),
                                      RELOAD_TIPPED, (-14.0, -8.0), hand)
    near, home = (-0.5, 0.06, -0.12), (-0.38, 0.0, -0.1)  # the left hand beside the cylinder, and pressed in
    keys = [
        (0.0, ready, CUBIC, OUT_),
        (0.12, held(None), LINEAR, IN),  # snapped up and open
        (0.16, held(None), CUBIC, INOUT),
        (0.32, held(near), CUBIC, OUT_),  # the left hand arrives
        (0.40, held(home, 3.0), CUBIC, INOUT),  # first rounds pressed home
        (0.50, held(near), CUBIC, INOUT),
        (0.58, held(home, 3.0), CUBIC, INOUT),  # and the rest
        (0.66, held(near), LINEAR, IN),
    ]
    # The flick shut: the muzzle whips level as the pistol is pushed out and
    # the left hand comes away. Then one spin, in quarter turns.
    flick = (-5.0, 5.0, 0.0)
    keys.append((0.72, pose(flick, PISTOL_OUT, AHEAD, (0.0, 0.0)), LINEAR, IN))
    for quarter in range(1, 5):
        keys.append((0.72 + 0.05 * quarter, pose(flick, PISTOL_OUT, AHEAD, (2.0, 0.0), spin=-90.0 * quarter), LINEAR, IN))
    keys[-1] = keys[-1][:2] + (CUBIC, INOUT)
    keys.append((1.04, ready, LINEAR, IN))
    keys.append((RELOAD_SECONDS, ready, LINEAR, IN))  # held
    return keys


# --- Burst Fire: fanning the hammer (2026-12-01) --------------------------------
# User: "a classic gun slinger animation where we hold the gun by our waist
# above the holster, and we use the other hand to do 3 pulls of the back
# hammer thing, like they do in real life". Fanning: the trigger is held
# down and the flat of the other hand sweeps the hammer back; each sweep
# cocks it and lets it drop, one shot each.
#
# An R15 arm reaches at most about 1.66 studs and the shoulders are almost
# two studs apart, so the left hand can't get to a gun held out beside the
# hip. The pose is the hunched one: shoulders turned toward the gun and
# leaned over it, the pistol in front of the right hip. Upper body only, so
# it plays over whatever the legs are doing.

BURST_SECONDS = 1.0
BURST_SHOTS = (0.17, 0.35, 0.53)  # Config.BurstFire.shotsAt must match
BURST_JOINTS = ARMS | {"UpperTorso", "Head"}
BURST_CHEST = (-16.0, -28.0, 0.0)  # leaned over the gun, the left shoulder brought round toward it
BURST_WRIST = (0.75, -0.35, -0.65)  # the gun hand in front of the right hip, just above the holster
BURST_KICK = 16.0  # degrees the muzzle climbs on each shot
# The left hand, as offsets from the hammer (root space): raised over the
# barrel, chopping down onto the hammer, and swept on past it toward the
# body (the shot). Real fanning sweeps front to back like this.
FAN_HIGH = (-0.15, 0.35, -0.55)
FAN_STRIKE = (-0.05, 0.1, -0.05)
FAN_THROUGH = (0.0, -0.06, 0.28)
GRIP_BELOW_WRIST = 0.2894  # RightGripAttachment below the wrist joint, along the hand (measured 2026-12-01)
HAMMER_UP, HAMMER_BACK = 0.48, 0.17  # the hammer in grip space (GunProp's Hammer block)
STRIKE_REACH = 0.2  # where the left hand strikes, past its wrist along the forearm
FAN_MISSES = []  # how far each striking hand ended up from where it was sent (studs), for checking
FAN_TWIST = 30.0  # the left upper arm turned about its length, so the forearm can cross the chest


def _nearest_shape(chest, wrist, twist):
    """The (raise, out, bend, twist) on a coarse grid, with the twist held,
    whose wrist comes nearest `wrist`: a start for arm_reaching."""
    top = (math.inf, None)
    for raise_ in range(-20, 131, 10):
        for out in range(-130, 1, 10):
            for bend in range(0, 151, 10):
                shape = (float(raise_), float(out), float(bend), twist)
                d = math.dist(wrist_of(chest, shape), wrist)
                if d < top[0]:
                    top = (d, shape)
    return top[1]


def gun_up(muzzle):
    """The pistol's up direction (the sights), as gun_arm builds it."""
    f = _unit(muzzle)
    up = [-f[1] * f[0], 1.0 - f[1] * f[1], -f[1] * f[2]]
    return _unit(up)


def hammer_of(wrist, muzzle):
    """Where the hammer is (root space), for the right wrist at `wrist` and
    the pistol pointing along `muzzle`: the grip sits below the wrist along
    the hand, which points down the barrel, and the hammer above and behind
    the grip."""
    f, up = _unit(muzzle), gun_up(muzzle)
    along = GRIP_BELOW_WRIST - HAMMER_BACK
    return [wrist[i] + along * f[i] + HAMMER_UP * up[i] for i in range(3)]


def left_strike(chest, contact, guess):
    """The left arm with the striking part of its hand (STRIKE_REACH past
    the wrist, along the forearm) on `contact`. Solved as a right arm in a
    mirror, a few times over, since where the wrist must go depends on which
    way the forearm ends up pointing."""
    mchest = (chest[0], -chest[1], -chest[2])
    waist = _pelvis_point(NEUTRAL, RIG_WAIST)
    shoulder = [waist[i] + v for i, v in enumerate(_apply(matrix(*mchest), RIG_SHOULDER))]
    target = (-contact[0], contact[1], contact[2])
    along = _unit((-1.0, -0.2, -0.3))  # mirrored: the forearm reaching across the chest
    shape = guess
    for _ in range(4):
        wrist = [target[i] - STRIKE_REACH * along[i] for i in range(3)]
        reach = [wrist[i] - shoulder[i] for i in range(3)]
        far = math.sqrt(sum(c * c for c in reach))
        if far > 1.6:
            wrist = [shoulder[i] + reach[i] * 1.6 / far for i in range(3)]
        try:
            shape = arm_reaching(mchest, wrist, shape)
        except ValueError:
            # Reaching across the chest needs the upper arm turned about
            # its length; Newton only finds that from a close start.
            shape = arm_reaching(mchest, wrist, _nearest_shape(mchest, wrist, FAN_TWIST))
        raise_, out, bend, twist = shape
        Rupper = matrix(raise_, twist, out)
        along = _unit(_apply(_mul(Rupper, matrix(bend, 0.0, 0.0)), (0.0, -1.0, 0.0)))
    got = wrist_of(mchest, shape)
    hit = [got[i] + STRIKE_REACH * along[i] for i in range(3)]
    FAN_MISSES.append(math.sqrt(sum((hit[i] - target[i]) ** 2 for i in range(3))))
    raise_, out, bend, twist = shape
    upper = _euler(_mul(_transpose(matrix(*mchest)), matrix(raise_, twist, out)))
    arm = {"RightUpperArm": P(rx=upper[0], ry=upper[1], rz=upper[2]), "RightLowerArm": P(rx=bend),
           "RightHand": P(rx=-12.0)}
    return mirror(arm), shape


def burst_fire():
    """Burst Fire: three shots fanned from the hip. The pistol drops to the
    waist in front of the right hip, level, the shoulders hunch round over
    it and the left hand comes up flat above it. Three times: the hand
    chops down across the hammer and sweeps it back toward the body, the
    shot goes off as it passes (the muzzle kicks up and is held a moment),
    and the hand rises for the next. Snap and hold, then back to the ready."""
    guess = (30.0, -100.0, 60.0, FAN_TWIST)
    hip = arm_reaching(BURST_CHEST, BURST_WRIST, PISTOL_HIP + (0.0,), free="twist")
    kicked_wrist = (BURST_WRIST[0], BURST_WRIST[1] + 0.05, BURST_WRIST[2] + 0.04)
    kicked = arm_reaching(BURST_CHEST, kicked_wrist, hip, free="twist")
    climb = math.radians(BURST_KICK)
    climbing = (0.0, math.sin(climb), -math.cos(climb))
    look = (2.0 - BURST_CHEST[0] * 0.5 - 4.0, -BURST_CHEST[1] * 0.85)

    def pose(chest, arm, muzzle, fan=None, rock=0.0):
        """fan: the left hand's offset from the hammer; None leaves it hanging."""
        chest = (chest[0] + rock, chest[1], chest[2])
        out = merge(
            {"UpperTorso": P(rx=chest[0], ry=chest[1], rz=chest[2]),
             "Head": P(rx=look[0] - rock, ry=look[1])},
            gun_arm("Right", chest, arm, muzzle),
        )
        if fan is None:
            return merge(out, mirror(loose_arm(2.0, 7.0, 24.0)))
        hammer = hammer_of(wrist_of(chest, arm), muzzle)
        contact = [hammer[i] + fan[i] for i in range(3)]
        left, _ = left_strike(chest, contact, guess)
        return merge(out, left)

    ready = merge(
        {"UpperTorso": P(rx=-3.0, ry=4.0), "Head": P(rx=2.0)},
        gun_arm("Right", (-3.0, 4.0, 0.0), PISTOL_READY, AHEAD),
        mirror(loose_arm(2.0, 7.0, 24.0)),
    )
    high = pose(BURST_CHEST, hip, AHEAD, FAN_HIGH)
    keys = [
        (0.0, ready, CUBIC, OUT_),
        (0.08, high, LINEAR, IN),  # dropped to the hip, the left hand up
        (0.10, high, LINEAR, IN),  # a beat of anticipation
    ]
    for n, shot in enumerate(BURST_SHOTS):
        last = n == len(BURST_SHOTS) - 1
        keys.append((shot - 0.03, pose(BURST_CHEST, hip, AHEAD, FAN_STRIKE), LINEAR, IN))  # the chop
        fired = pose(BURST_CHEST, kicked, climbing, FAN_THROUGH, rock=3.0)
        keys.append((shot, fired, CUBIC, OUT_))  # swept back: the shot, the kick
        keys.append((shot + (0.09 if last else 0.04), fired, CUBIC, INOUT))  # held
        if not last:
            keys.append((shot + 0.12, high, CUBIC, INOUT))  # up for the next
    keys.append((0.75, pose(BURST_CHEST, hip, AHEAD, FAN_HIGH), CUBIC, INOUT))  # settled over the gun
    keys.append((0.92, ready, LINEAR, IN))
    keys.append((BURST_SECONDS, ready, LINEAR, IN))  # held
    return keys


# --- Brands: the ultimates (Shared.Tables.Brands) ------------------------------
#
# Dust Devil: the character rises off the ground and spins, both pistols
# firing in turn at everyone around. The spin itself is not in the clips: the
# simulation turns the whole body (Shared.Movement.Brand), so these are held
# poses. Whole body, on Action4, over everything else.

# Seconds between the Dust Devil's shots, the pistols taking turns, right
# first (Tables.Brands DustDevil.shotEvery must match). The spin clip is one
# right shot and one left shot long.
DUST_DEVIL_SHOT_EVERY = 0.1

# Arm shapes as (raise, out, bend, twist, roll), and where each pistol points.
# The outstretched arms are rolled -90 so the elbow folds the forearm upward:
# the recoil throws the pistol up, and the wrist stays straight (2 degrees
# held, 11 in the kick; without the roll the hand had to turn 90).
DEVIL_READY = (40.0, 22.0, 130.0)  # elbow folded, pistol upright beside the face
DEVIL_UP = (0.0, 0.985, -0.174)  # nearly straight up, tipped a touch forward
DEVIL_OUT = (0.0, 74.0, 8.0, 20.0, -90.0)  # arm flung out to the side, a little ahead of the shoulder line
DEVIL_KICK = (0.0, 80.0, 35.0, 14.0, -90.0)  # the same arm thrown up by the recoil, elbow giving
DEVIL_AIM = (0.925, -0.174, -0.337)  # the right pistol: out to the side, a little ahead and down (the left is its mirror)
DEVIL_CLIMB = (0.88, 0.3, -0.36)  # thrown up by the recoil


def _left(direction):
    return (-direction[0], direction[1], direction[2])


def dust_devil_legs(tuck):
    """Legs hanging in the air. `tuck` 0: one knee drawn up, the other leg
    trailing long with the toes pointed. `tuck` 1: both knees pulled up."""
    return {
        "RightUpperLeg": P(rx=56 + 8 * tuck, rz=4), "RightLowerLeg": P(rx=-86 - 8 * tuck), "RightFoot": P(rx=-24),
        "LeftUpperLeg": P(rx=-18 + 56 * tuck, rz=-5), "LeftLowerLeg": P(rx=-12 - 60 * tuck), "LeftFoot": P(rx=-40),
    }


def dust_devil_rise():
    """Lifting off: knees pulled up, shoulders curled in, a pistol upright
    beside each side of the face. Held: the fade into it is the motion."""
    def pose(breath):
        chest = (-10.0 + breath, 0.0, 0.0)
        return merge(
            {"LowerTorso": P(rx=-4), "UpperTorso": P(rx=chest[0]), "Head": P(rx=6)},
            dust_devil_legs(1.0),
            gun_arm("Right", chest, DEVIL_READY, DEVIL_UP),
            gun_arm("Left", chest, DEVIL_READY, _left(DEVIL_UP)),
        )
    return [(0.0, pose(0.0), CUBIC, INOUT), (0.3, pose(2.0), CUBIC, INOUT), (0.6, pose(0.0), CUBIC, INOUT)]


def dust_devil_spin():
    """The spin: chest open, both arms flung out to the sides with the pistols
    pointing outward and a little down, one knee up. Each pistol kicks as it
    fires, the right at the start of the loop and the left half way through,
    and the shoulders give with each shot."""
    def pose(turn, right, right_muzzle, left, left_muzzle):
        chest = (5.0, turn, 0.0)
        return merge(
            {"LowerTorso": P(rx=2), "UpperTorso": P(rx=chest[0], ry=turn), "Head": P(rx=-8, ry=-turn * 0.8)},
            dust_devil_legs(0.0),
            gun_arm("Right", chest, right, right_muzzle),
            gun_arm("Left", chest, left, _left(left_muzzle)),
        )
    held = pose(0.0, DEVIL_OUT, DEVIL_AIM, DEVIL_OUT, DEVIL_AIM)
    right_kick = pose(-7.0, DEVIL_KICK, DEVIL_CLIMB, DEVIL_OUT, DEVIL_AIM)
    left_kick = pose(7.0, DEVIL_OUT, DEVIL_AIM, DEVIL_KICK, DEVIL_CLIMB)
    e = DUST_DEVIL_SHOT_EVERY
    return [
        (0.0, held, LINEAR, IN),  # the right pistol goes off
        (0.025, right_kick, CUBIC, OUT_),  # thrown by the recoil, in a frame or two
        (e - 0.015, held, LINEAR, IN),  # back level
        (e, held, LINEAR, IN),  # the left pistol goes off
        (e + 0.025, left_kick, CUBIC, OUT_),
        (2 * e - 0.015, held, LINEAR, IN),
        (2 * e, held, LINEAR, IN),
    ]


# Deadeye (2026-12-01, user: "the player crouches down, pulls out their
# sniper, and fires a big anime style energy beam in front of them"). One
# whole-body clip for the whole power, on Action4, started with it, so its
# beats land on the simulation's phases (Tables.Brands Deadeye must match):
#   0.0  - 0.5  down on one knee, the right hand reaches over the right
#               shoulder, takes the rifle off the back (it appears in the
#               hand at DEADEYE_SNIPER_IN) and swings it round to the shoulder
#   0.5  - 1.0  the charge: sighting down the scope, breathing
#   1.0  - 1.7  the beam: thrown back by the kick, braced, shaking
#   1.7  - 2.2  the rifle comes down and back over the shoulder (gone at
#               DEADEYE_SNIPER_OUT), and the body rises
# The rifle is in grip space like the pistols (-Z the muzzle, +Y up), held at
# the RightGripAttachment, so gun_arm's muzzle direction aims it.

# The charge is 0.85 s (user, 2026-12-01: "one big windup and then a flash";
# the first cut's 0.5 s was too short to read as big). Sniper out 0.3 s after the beam.
DEADEYE_DRAW, DEADEYE_CHARGE, DEADEYE_BEAM, DEADEYE_RECOVER = 0.5, 0.85, 0.7, 0.5
DEADEYE_SECONDS = DEADEYE_DRAW + DEADEYE_CHARGE + DEADEYE_BEAM + DEADEYE_RECOVER
DEADEYE_SNIPER_IN = 0.2
DEADEYE_SNIPER_OUT = DEADEYE_DRAW + DEADEYE_CHARGE + DEADEYE_BEAM + 0.3
DEADEYE_KNEEL = (-4.0, 18.0, 0.0, 0.0, -0.95, 0.0)  # hips down 0.95 (the right knee rests 0.33 above the ground), turned left
DEADEYE_CHEST = (-6.0, 10.0, 0.0)  # the shoulders turned a little further, so the right one leads
DEADEYE_OVER_SHOULDER = (0.0, 0.9, 0.44)  # the rifle on the back: muzzle up and back
DEADEYE_LOWERED = (0.0, -0.55, -0.83)  # muzzle down at the ground ahead


def deadeye_legs(pelvis):
    guesses = {"right": (40.0, 4.0, -110.0), "left": (70.0, 4.0, -100.0)}
    # Right knee down, its foot behind on the toes; left foot flat ahead.
    return pinned_legs(pelvis, (0.5, 0.85, -75.0), (0.62, -0.8, 0.0), -8.0, guesses)


def deadeye_stand_legs(u):
    """From standing (u 0) to the kneel (u 1), as the hips' pose."""
    p = DEADEYE_KNEEL
    return (p[0] * u, p[1] * u, 0.0, 0.0, p[4] * u, 0.0)


def deadeye_shoulder(pelvis, chest):
    total = whole_chest(pelvis, chest)
    waist = _pelvis_point(pelvis, RIG_WAIST)
    return total, [waist[i] + v for i, v in enumerate(_apply(matrix(*total), RIG_SHOULDER))]


def deadeye_upper(pelvis, chest, grip, muzzle, guess, left_hand=True, head=(4.0, -26.0, -10.0)):
    """The upper body: the right wrist at `grip` (offset from the right
    shoulder, root space) with the rifle along `muzzle`; with `left_hand` the
    left hand under the barrel 1.3 studs ahead of the right."""
    total, shoulder = deadeye_shoulder(pelvis, chest)
    wrist = [shoulder[i] + grip[i] for i in range(3)]
    shape = arm_reaching(total, wrist, guess, pelvis)
    out = merge(
        {"UpperTorso": P(rx=chest[0], ry=chest[1], rz=chest[2]), "Head": P(rx=head[0], ry=head[1], rz=head[2])},
        gun_arm("Right", total, shape, muzzle),
    )
    if left_hand:
        m = _unit(muzzle)
        fore = [wrist[i] + 1.3 * m[i] for i in range(3)]
        fore = [fore[0] - 0.12, fore[1] - 0.14, fore[2]]
        out.update(arm_to("Left", pelvis, chest, fore, (40.0, -30.0, 40.0), P(rx=10, rz=-20)))
    else:
        out.update(mirror({"RightUpperArm": P(rx=10, rz=12), "RightLowerArm": P(rx=30), "RightHand": ZERO}))
    return out, shape


def deadeye_shot():
    aim_grip = (-0.38, -0.12, -1.05)  # the grip in front of the chin, a little inboard
    reach_grip = (-0.05, 0.55, 0.25)  # the hand over the shoulder, on the rifle's grip
    low_grip = (-0.3, -0.55, -0.85)
    kneel = DEADEYE_KNEEL
    keys = []

    def pose(u, chest, grip, muzzle, guess, left=True, head=(4.0, -26.0, -10.0), kick=0.0):
        pelvis = deadeye_stand_legs(u)
        pelvis = (pelvis[0] + kick * 0.3, pelvis[1], pelvis[2], pelvis[3], pelvis[4], pelvis[5])
        upper, shape = deadeye_upper(pelvis, chest, grip, muzzle, guess, left, head)
        legs = deadeye_legs(pelvis) if u > 0.999 else {}
        if 0.05 < u <= 0.999:
            # on the way down or up: knees bending in step with the hips
            g = {"right": (20.0, 2.0, -60.0), "left": (30.0, 2.0, -60.0)}
            legs = pinned_legs(pelvis, (0.5, 0.85 * u + 0.1 * (1 - u), -75.0 * u), (0.62 * u + 0.5 * (1 - u), -0.8 * u, 0.0), -8.0, g)
        # (u near 0: standing, the rest pose; a dead-straight leg has no exact answer)
        return merge({"LowerTorso": pelvis}, legs, upper), shape

    g = (60.0, -10.0, 95.0, 0.0)
    aim, g = pose(1.0, DEADEYE_CHEST, aim_grip, AHEAD, g)
    breathe, _ = pose(1.0, (DEADEYE_CHEST[0] - 1.5, DEADEYE_CHEST[1], 0.0), (aim_grip[0], aim_grip[1] + 0.03, aim_grip[2]), AHEAD, g)
    # the moment before the release: leaned into the stock, head down on it
    braced, _ = pose(1.0, (DEADEYE_CHEST[0] - 5.0, DEADEYE_CHEST[1] + 2.0, 0.0), (aim_grip[0] + 0.02, aim_grip[1] - 0.02, aim_grip[2] + 0.05),
                     AHEAD, g, head=(8.0, -27.0, -12.0), kick=-0.4)
    kicked, _ = pose(1.0, (DEADEYE_CHEST[0] + 9.0, DEADEYE_CHEST[1] - 3.0, 0.0),
                     (aim_grip[0], aim_grip[1] + 0.12, aim_grip[2] + 0.22), _unit((0.0, 0.2, -1.0)), g,
                     head=(-4.0, -24.0, -8.0), kick=1.0)
    shake_a, _ = pose(1.0, (DEADEYE_CHEST[0] + 6.0, DEADEYE_CHEST[1] - 1.0, 1.5),
                      (aim_grip[0], aim_grip[1] + 0.08, aim_grip[2] + 0.15), _unit((0.02, 0.12, -1.0)), g,
                      head=(-2.0, -25.0, -9.0), kick=0.7)
    shake_b, _ = pose(1.0, (DEADEYE_CHEST[0] + 7.0, DEADEYE_CHEST[1] - 2.0, -1.5),
                      (aim_grip[0], aim_grip[1] + 0.1, aim_grip[2] + 0.17), _unit((-0.02, 0.15, -1.0)), g,
                      head=(-3.0, -25.0, -7.0), kick=0.8)
    over_half, _ = pose(0.55, (-2.0, 6.0, 0.0), reach_grip, DEADEYE_OVER_SHOULDER, (150.0, 20.0, 120.0, 0.0),
                        left=False, head=(6.0, -10.0, 0.0))
    over, _ = pose(1.0, (-4.0, 8.0, 0.0), reach_grip, DEADEYE_OVER_SHOULDER, (150.0, 20.0, 120.0, 0.0),
                   left=False, head=(6.0, -16.0, 0.0))
    swing, _ = pose(1.0, (-8.0, 14.0, 0.0), (-0.2, 0.15, -0.9), _unit((0.0, 0.35, -1.0)), (70.0, -5.0, 90.0, 0.0),
                    head=(2.0, -22.0, -6.0))
    lowered, _ = pose(1.0, (-4.0, 8.0, 0.0), low_grip, DEADEYE_LOWERED, (40.0, -10.0, 80.0, 0.0), head=(10.0, -16.0, 0.0))
    stow_half, _ = pose(0.6, (-2.0, 6.0, 0.0), reach_grip, DEADEYE_OVER_SHOULDER, (150.0, 20.0, 120.0, 0.0),
                        left=False, head=(4.0, -8.0, 0.0))
    up, _ = pose(0.0, (0.0, 0.0, 0.0), (-0.1, -1.1, -0.35), (0.0, -1.0, -0.12), (5.0, 3.0, 10.0, 0.0),
                 left=False, head=(0.0, 0.0, 0.0))

    D, C, B = DEADEYE_DRAW, DEADEYE_DRAW + DEADEYE_CHARGE, DEADEYE_DRAW + DEADEYE_CHARGE + DEADEYE_BEAM
    keys = [
        (0.0, over_half, CUBIC, OUT_),  # dropping, the hand already going back over the shoulder
        (0.16, over, LINEAR, IN),  # down on the knee, hand on the rifle
        (DEADEYE_SNIPER_IN + 0.02, over, CUBIC, OUT_),  # it comes off the back
        (0.38, swing, CUBIC, OUT_),  # swung round
        (D - 0.04, aim, CUBIC, INOUT),  # shouldered
        (D + 0.25, breathe, CUBIC, INOUT),  # the charge: sighting, breathing
        (D + 0.5, aim, CUBIC, INOUT),
        (C - 0.12, braced, CUBIC, INOUT),  # tucked in tight for the release
        (C - 0.01, braced, LINEAR, IN),
        (C + 0.035, kicked, CUBIC, OUT_),  # the beam: thrown back
        (C + 0.15, shake_a, LINEAR, IN),  # braced, shaking with it
        (C + 0.25, shake_b, LINEAR, IN),
        (C + 0.35, shake_a, LINEAR, IN),
        (C + 0.45, shake_b, LINEAR, IN),
        (C + 0.55, shake_a, LINEAR, IN),
        (B - 0.02, shake_b, CUBIC, INOUT),
        (B + 0.12, aim, CUBIC, INOUT),  # settles
        (B + 0.22, lowered, CUBIC, INOUT),  # down
        (DEADEYE_SNIPER_OUT - 0.02, stow_half, CUBIC, INOUT),  # back over the shoulder, rising
        (DEADEYE_SECONDS, up, CUBIC, OUT_),  # standing
    ]
    return keys


# Hailstorm (2026-12-01, user: "like a gattling gun ... shoot the gattling
# gun in a spiral into the air, and the bullets would fall down"). One
# whole-body clip for the whole power, on Action4, started with it, so its
# beats land on the simulation's phases (Tables.Brands Hailstorm must match):
#   0.0 - 0.4  feet planted wide, the gatling swung round to the right hip
#              (it appears in the hands at HAILSTORM_GATLING_IN), muzzle low
#   0.4 - 0.7  the barrels spin up as the muzzle tips up at the sky
#   0.7 - 2.1  the spray: braced, leaning back a little, shaking with it (the
#              simulation turns the whole body, so the clip holds still)
#   2.1 - 2.6  lowered, the gatling gone at HAILSTORM_GATLING_OUT, standing
# The gatling is in grip space like the pistols and the rifle (-Z the muzzle,
# +Y up), held at the RightGripAttachment; the left hand is on its front grip
# 1.3 studs ahead along the barrels (tools/vfx/hailstorm_gatling.py).
HAILSTORM_DRAW, HAILSTORM_CHARGE, HAILSTORM_SPRAY, HAILSTORM_RECOVER = 0.4, 0.3, 1.4, 0.5
HAILSTORM_SECONDS = HAILSTORM_DRAW + HAILSTORM_CHARGE + HAILSTORM_SPRAY + HAILSTORM_RECOVER
HAILSTORM_GATLING_IN = 0.1
HAILSTORM_GATLING_OUT = 2.5
HAILSTORM_ELEVATION = 62.0  # degrees above level while spraying
HAILSTORM_STANCE = (5.0, 12.0, 0.0, 0.0, -0.32, 0.0)  # hips sunk 0.32, leaned back a little, turned left


def _elevated(degrees):
    r = math.radians(degrees)
    return (0.0, math.sin(r), -math.cos(r))


def hailstorm_shot():
    hip_grip = (-0.7, -1.05, -0.35)  # the right hand by the hip, a little in front and inboard
    g = (20.0, -10.0, 70.0, 0.0)

    def pose(u, chest, grip, muzzle, head=(2.0, -10.0, 0.0), left=True):
        p = HAILSTORM_STANCE
        pelvis = (p[0] * u, p[1] * u, 0.0, 0.0, p[4] * u, 0.0)
        upper, _ = deadeye_upper(pelvis, chest, grip, muzzle, g, left, head)
        legs = {}
        if u > 0.05:
            guesses = {"right": (20.0, 0.0, -30.0), "left": (10.0, 4.0, -30.0)}
            legs = pinned_legs(pelvis, (0.5 + 0.12 * u, -0.42 * u, 0.0), (0.5 + 0.12 * u, 0.42 * u, 0.0), -10.0 * u, guesses)
        return merge({"LowerTorso": pelvis}, legs, upper)

    low = _unit((0.0, -0.45, -0.89))  # muzzle forward and down at the ground ahead
    level = _unit((0.0, 0.15, -0.99))
    up = _elevated(HAILSTORM_ELEVATION)
    chest = (8.0, 6.0, 0.0)  # leaned back against the kick
    held_low = pose(1.0, (-2.0, 8.0, 0.0), hip_grip, low)
    raised = pose(1.0, (2.0, 7.0, 0.0), (hip_grip[0], hip_grip[1] + 0.05, hip_grip[2]), level)
    aimed = pose(1.0, chest, (hip_grip[0], hip_grip[1] + 0.1, hip_grip[2] + 0.05), up, head=(-14.0, -8.0, 0.0))

    def shake(k):
        # small kicks, alternating: the chest and the muzzle jolted back and up
        s = 1.0 if k % 2 == 0 else -1.0
        return pose(1.0, (chest[0] + 2.5, chest[1] + 1.5 * s, 1.0 * s),
                    (hip_grip[0] + 0.02 * s, hip_grip[1] + 0.13, hip_grip[2] + 0.09),
                    _elevated(HAILSTORM_ELEVATION + 3.0 + 1.5 * s), head=(-15.0, -8.0 + 1.5 * s, 0.0))

    start = pose(0.25, (0.0, 2.0, 0.0), (hip_grip[0] + 0.1, hip_grip[1] - 0.05, hip_grip[2] + 0.2), low, left=False)
    stand = pose(0.0, (0.0, 0.0, 0.0), (-0.1, -1.1, -0.35), (0.0, -1.0, -0.12), head=(0.0, 0.0, 0.0), left=False)

    D, C, S = HAILSTORM_DRAW, HAILSTORM_DRAW + HAILSTORM_CHARGE, HAILSTORM_DRAW + HAILSTORM_CHARGE + HAILSTORM_SPRAY
    keys = [
        (0.0, start, CUBIC, OUT_),  # sinking into the stance, the right hand going to the hip
        (HAILSTORM_GATLING_IN + 0.02, held_low, CUBIC, OUT_),  # the gatling in both hands, low
        (D, raised, CUBIC, INOUT),  # swung up level
        (C - 0.03, aimed, CUBIC, INOUT),  # tipped up at the sky as the barrels spin up
    ]
    t, k = C + 0.02, 0
    while t < S - 0.04:
        keys.append((round(t, 3), shake(k), LINEAR, IN))
        t += 0.05
        k += 1
    keys += [
        (S, aimed, CUBIC, INOUT),  # the last round away
        (S + 0.2, held_low, CUBIC, INOUT),  # lowered
        (HAILSTORM_GATLING_OUT - 0.02, held_low, CUBIC, INOUT),
        (HAILSTORM_SECONDS, stand, CUBIC, OUT_),  # standing
    ]
    return keys


# --- the 2026-12-01 Legendaries -----------------------------------------------
# User: "things that are a little different from dust devil and deadeye but
# still in the same realm of being cool ... a massive anime ghost train
# forwards, or ... a lasso that is huge and grabs everything in the center";
# "the legendaries should be pretty OP and should be accompanied by cool
# anime VFX and animations". One whole-body clip each for the whole power,
# on Action4, started with it, so its beats land on the simulation's phases
# (Tables.Brands GhostTrain, Roundup, DeadMansHand, SheriffStar must match).
# Positive rx on the hips or chest leans back; positive ry turns left; -Z is
# ahead, +X the right.

def planted(pelvis, right, left, guesses, turnout=-8.0):
    """Both feet pinned at (x, z, pitch) (the left given as a right foot),
    for hips sunk enough that no leg is dead straight."""
    return pinned_legs(pelvis, right, left, turnout, guesses)


def stance_hips(u, base):
    """From standing (u 0) to the hips' pose `base` (u 1)."""
    return tuple(v * u for v in base)


_FREE_LAST = {}


def _seed_shape(total, wrist, pelvis):
    """The (raise, out, bend, twist) on a coarse grid whose wrist comes
    nearest `wrist` (root space; the right arm), a start for arm_reaching."""
    top = (math.inf, None)
    for twist in (0.0, 30.0, -30.0, 60.0):
        for raise_ in range(-40, 201, 15):
            for out in range(-60, 121, 15):
                for bend in range(0, 151, 15):
                    shape = (float(raise_), float(out), float(bend), twist)
                    d = math.dist(wrist_of(total, shape, pelvis), wrist)
                    if d < top[0] - 1e-9:
                        top = (d, shape)
    return top[1]


def free_arm(side, pelvis, chest, wrist, guess, hand=ZERO):
    """One arm with its wrist at `wrist` (root space), like arm_to, starting
    from this side's last answer (or `guess`) and falling back to a grid
    seed when Newton can't get there from it."""
    m_pelvis = pelvis if side == "Right" else (pelvis[0], -pelvis[1], -pelvis[2], -pelvis[3], pelvis[4], pelvis[5])
    m_chest = chest if side == "Right" else (chest[0], -chest[1], -chest[2])
    m_wrist = list(wrist) if side == "Right" else [-wrist[0], wrist[1], wrist[2]]
    total = whole_chest(m_pelvis, m_chest)
    waist = _pelvis_point(m_pelvis, RIG_WAIST)
    shoulder = [waist[i] + v for i, v in enumerate(_apply(matrix(*total), RIG_SHOULDER))]
    reach = [m_wrist[i] - shoulder[i] for i in range(3)]
    far = math.sqrt(sum(c * c for c in reach))
    if far > 1.6:
        m_wrist = [shoulder[i] + reach[i] * 1.6 / far for i in range(3)]
    shape = None
    for start in (_FREE_LAST.get(side), guess):
        if start is None:
            continue
        try:
            shape = arm_reaching(total, m_wrist, start, m_pelvis)
            break
        except ValueError:
            pass
    if shape is None:
        # Out of reach, or a singular start: pull the wrist in toward the
        # shoulder until the arm gets there.
        for k in range(12):
            scale = 1.0 - 0.04 * k
            target = [shoulder[i] + (m_wrist[i] - shoulder[i]) * scale for i in range(3)]
            try:
                shape = arm_reaching(total, target, _seed_shape(total, target, m_pelvis), m_pelvis)
                break
            except ValueError:
                continue
        if shape is None:
            raise ValueError(f"free_arm: {side} wrist can't reach {wrist}")
    _FREE_LAST[side] = shape
    upper = _euler(_mul(_transpose(matrix(*total)), matrix(shape[0], shape[3], shape[1])))
    arm = {"RightUpperArm": P(rx=upper[0], ry=upper[1], rz=upper[2]), "RightLowerArm": P(rx=shape[2]), "RightHand": hand}
    return mirror(arm) if side == "Left" else arm


STAND_UP = {"LowerTorso": ZERO}


# Ghost Train: the revolver thrust at the sky, the free hand pointing down
# the line; the shot is the whistle, and the train thunders past.
#   0.0 - 0.3  the pistol drawn (in the hand at GHOST_TRAIN_PISTOL_IN) and
#              thrust up overhead, feet planting wide
#   0.3 - 1.0  the charge: the left arm sweeps out to point ahead, the body
#              coils, the head tips back to look up the barrel
#   1.0 - 2.3  the shot: thrown back by it, then braced against the wind as
#              the train runs, shaking with the rumble, the pistol brought
#              down to point along the track like a conductor's signal
#   2.3 - 2.8  holstered (GHOST_TRAIN_PISTOL_OUT), standing
GHOST_TRAIN_DRAW, GHOST_TRAIN_CHARGE, GHOST_TRAIN_ACT, GHOST_TRAIN_RECOVER = 0.3, 0.7, 1.3, 0.5
GHOST_TRAIN_SECONDS = GHOST_TRAIN_DRAW + GHOST_TRAIN_CHARGE + GHOST_TRAIN_ACT + GHOST_TRAIN_RECOVER
GHOST_TRAIN_PISTOL_IN = 0.08
GHOST_TRAIN_PISTOL_OUT = 2.7
GHOST_TRAIN_HIPS = (2.0, 10.0, 0.0, 0.0, -0.3, 0.0)  # sunk, turned a little left so the right side opens up
SKYWARD = _unit((0.0, 1.0, -0.12))


def ghost_train_shot():
    g = {"right": (20.0, 0.0, -30.0), "left": (10.0, 4.0, -30.0)}

    def legs(u, pelvis):
        if u < 0.05:
            return {}
        return planted(pelvis, (0.55 + 0.15 * u, -0.45 * u, 0.0), (0.55 + 0.15 * u, 0.4 * u, 0.0), g)

    def pose(u, chest, right_arm, right_muzzle, left, head, lean=0.0):
        pelvis = stance_hips(u, GHOST_TRAIN_HIPS)
        pelvis = (pelvis[0] + lean, pelvis[1], pelvis[2], pelvis[3], pelvis[4], pelvis[5])
        total = whole_chest(pelvis, chest)
        out = merge({"LowerTorso": P(*pelvis), "UpperTorso": P(rx=chest[0], ry=chest[1], rz=chest[2]),
                     "Head": P(rx=head[0], ry=head[1], rz=head[2])}, legs(u, pelvis),
                    gun_arm("Right", total, right_arm, right_muzzle))
        out.update(left(pelvis, chest))
        return out

    def point_ahead(pelvis, chest):
        # left arm straight out along the track, a little across the body
        return gun_arm("Left", whole_chest(pelvis, chest), (86.0, -6.0, 6.0), AHEAD)

    def hand_down(pelvis, chest):
        return mirror({"RightUpperArm": P(rx=8, rz=10), "RightLowerArm": P(rx=20), "RightHand": ZERO})

    def hat_brim(pelvis, chest):
        # holding the hat on against the wind: the hand at its front brim
        return free_arm("Left", pelvis, chest, (-0.3, 1.75, -0.5), (150.0, -20.0, 120.0, 0.0), P(rx=-20))

    high = (178.0, 6.0, 8.0)  # thrust straight up
    thrown = (196.0, 8.0, 22.0)  # kicked back past vertical by the shot
    signal = (96.0, 4.0, 4.0)  # pointed straight down the track

    start = pose(0.3, (0.0, 0.0, 0.0), PISTOL_HIP, (0.0, -0.17, -0.98), hand_down, (0.0, 0.0, 0.0))
    up_ = pose(1.0, (4.0, -6.0, 0.0), high, SKYWARD, hand_down, (-18.0, 4.0, 0.0))
    coil = pose(1.0, (-6.0, -10.0, 2.0), high, SKYWARD, point_ahead, (-24.0, 6.0, 0.0), lean=-4.0)
    coil_b = pose(1.0, (-8.0, -12.0, 2.0), (175.0, 6.0, 12.0), SKYWARD, point_ahead, (-26.0, 6.0, 0.0), lean=-5.0)
    kick = pose(1.0, (12.0, -4.0, -2.0), thrown, _unit((0.0, 0.85, 0.5)), point_ahead, (-30.0, 4.0, 0.0), lean=6.0)

    def rumble(k):
        s = 1.0 if k % 2 == 0 else -1.0
        return pose(1.0, (8.0 + 1.5 * s, -2.0 + 1.5 * s, 1.5 * s), signal, _unit((0.0, 0.05 + 0.03 * s, -1.0)),
                    hat_brim, (4.0, 2.0 * s, 1.5 * s), lean=4.0)

    settle = pose(1.0, (2.0, -2.0, 0.0), signal, AHEAD, hand_down, (2.0, 0.0, 0.0), lean=1.0)
    lowered = pose(0.6, (0.0, 0.0, 0.0), PISTOL_HIP, (0.0, -0.17, -0.98), hand_down, (0.0, 0.0, 0.0))
    stand = merge(STAND_UP, mirror({"RightUpperArm": ZERO}))

    D, C, A = GHOST_TRAIN_DRAW, GHOST_TRAIN_DRAW + GHOST_TRAIN_CHARGE, GHOST_TRAIN_DRAW + GHOST_TRAIN_CHARGE + GHOST_TRAIN_ACT
    keys = [
        (0.0, start, CUBIC, OUT_),  # hand on the grip as the feet go wide
        (D, up_, CUBIC, OUT_),  # thrust at the sky
        (D + 0.25, coil, CUBIC, INOUT),  # the free arm sweeps out to point down the line
        (C - 0.1, coil_b, CUBIC, INOUT),  # coiled, the tension before the whistle
        (C - 0.01, coil_b, LINEAR, IN),
        (C + 0.04, kick, CUBIC, OUT_),  # the shot: thrown back
        (C + 0.22, settle, CUBIC, INOUT),  # brought down to signal along the track
    ]
    t, k = C + 0.3, 0
    while t < A - 0.05:
        keys.append((round(t, 3), rumble(k), LINEAR, IN))  # braced against the passing train
        t += 0.08
        k += 1
    keys += [
        (A, settle, CUBIC, INOUT),
        (A + 0.25, lowered, CUBIC, INOUT),  # back to the holster
        (GHOST_TRAIN_SECONDS, stand, CUBIC, OUT_),
    ]
    return keys


# Roundup: the giant lasso.
#   0.0  - 0.25  the coil taken from the belt, the right hand lifts the loop
#   0.25 - 1.1   whirled overhead, three turns, the body coiling into it
#   1.1  - 1.45  the throw: a lunge, the arm whipping forward
#   1.45 - 1.8   the cinch: both hands on the rope, yanked back hard
#   1.8  - 2.9   the hold: leaned back, tugging
#   2.9  - 3.5   the slam: the rope heaved up over the head and brought down
#                like a sledgehammer (the bundle lands at Brand.SLAM_HIT),
#                then standing
ROUNDUP_DRAW, ROUNDUP_CHARGE, ROUNDUP_ACT = 0.25, 0.85, 0.35
ROUNDUP_CINCH, ROUNDUP_HOLD, ROUNDUP_SLAM = 0.35, 1.1, 0.6
ROUNDUP_SECONDS = ROUNDUP_DRAW + ROUNDUP_CHARGE + ROUNDUP_ACT + ROUNDUP_CINCH + ROUNDUP_HOLD + ROUNDUP_SLAM
ROUNDUP_SLAM_HIT = 0.72  # Movement.Brand.SLAM_HIT
ROUNDUP_HIPS = (0.0, 8.0, 0.0, 0.0, -0.35, 0.0)


def roundup_throw():
    g = {"right": (20.0, 0.0, -30.0), "left": (10.0, 4.0, -30.0)}
    rg = [(150.0, 10.0, 60.0, 0.0)]
    lg = [(40.0, -20.0, 80.0, 0.0)]

    def pose(u, chest, right_wrist, left_wrist, head=(0.0, 0.0, 0.0), lean=0.0, right_hand=ZERO, left_hand=ZERO):
        pelvis = stance_hips(u, ROUNDUP_HIPS)
        pelvis = (pelvis[0] + lean, pelvis[1], pelvis[2], pelvis[3], pelvis[4], pelvis[5])
        legs = {} if u < 0.05 else planted(pelvis, (0.6 + 0.1 * u, -0.5 * u, 0.0), (0.6 + 0.1 * u, 0.45 * u, 0.0), g)
        right = free_arm("Right", pelvis, chest, right_wrist, rg[0], right_hand)
        left = free_arm("Left", pelvis, chest, left_wrist, lg[0], left_hand)
        return merge({"LowerTorso": P(*pelvis), "UpperTorso": P(rx=chest[0], ry=chest[1], rz=chest[2]),
                      "Head": P(rx=head[0], ry=head[1], rz=head[2])}, legs, right, left)

    coil_hand = (-0.45, -0.4, -0.45)  # the left hand holding the coil at the belt
    keys = []
    keys.append((0.0, pose(0.4, (0.0, 0.0, 0.0), (0.6, -0.1, -0.5), coil_hand), CUBIC, OUT_))
    keys.append((ROUNDUP_DRAW, pose(1.0, (2.0, -4.0, 0.0), (0.4, 2.0, -0.1), coil_hand, (-10.0, 0.0, 0.0)), CUBIC, OUT_))
    # the whirl: the wrist round a circle over the head, three turns
    D, C = ROUNDUP_DRAW, ROUNDUP_DRAW + ROUNDUP_CHARGE
    steps = 12
    for i in range(1, steps + 1):
        t = D + ROUNDUP_CHARGE * i / steps - 0.02
        a = 2 * math.pi * 3 * i / steps
        wrist = (0.35 + 0.3 * math.cos(a), 2.05 + 0.05 * math.sin(a), -0.1 + 0.3 * math.sin(a))
        coil_u = i / steps
        chest = (-3.0 - 4.0 * coil_u, -6.0 - 10.0 * coil_u + 3.0 * math.sin(a), 0.0)
        keys.append((round(t, 3), pose(1.0, chest, wrist, coil_hand, (-12.0, 4.0 * math.sin(a), 0.0), lean=-2.0 * coil_u), LINEAR, IN))
    # the throw: a lunge and a whip
    A = C + ROUNDUP_ACT
    keys.append((C + 0.07, pose(1.0, (-14.0, 14.0, 0.0), (0.6, 1.0, -1.35), coil_hand, (6.0, -8.0, 0.0), lean=-8.0), CUBIC, OUT_))
    keys.append((C + 0.2, pose(1.0, (-12.0, 18.0, 0.0), (0.35, 0.3, -1.4), (-0.3, 0.1, -1.0), (8.0, -10.0, 0.0), lean=-7.0), CUBIC, INOUT))
    # the cinch: both hands on the rope, yanked back
    rope = lambda f, y: (0.15 + 0.1 * f, y, -1.15 + 0.85 * f)
    keys.append((A + 0.02, pose(1.0, (-6.0, 6.0, 0.0), rope(0.0, 0.2), (-0.15, 0.2, -0.9), (4.0, -4.0, 0.0), lean=-4.0), CUBIC, INOUT))
    keys.append((A + ROUNDUP_CINCH - 0.03, pose(1.0, (10.0, -2.0, 0.0), rope(1.0, 0.1), (-0.05, 0.2, -0.55), (-6.0, 0.0, 0.0), lean=9.0), CUBIC, OUT_))
    # the hold: leaned back, tugging
    H = A + ROUNDUP_CINCH
    for k in range(1, 6):
        s = 1.0 if k % 2 == 0 else -1.0
        t = H + ROUNDUP_HOLD * k / 6
        f = 0.85 + 0.12 * s
        keys.append((round(t, 3), pose(1.0, (9.0 + 2.0 * s, -2.0 + 2.0 * s, 1.0 * s), rope(f, 0.1),
                                       (-0.05, 0.2, -0.65 + 0.1 * s), (-6.0, 2.0 * s, 0.0), lean=8.0 + 1.5 * s), LINEAR, IN))
    # the slam: heaved overhead and brought down
    S = H + ROUNDUP_HOLD
    keys.append((S + 0.2, pose(1.0, (16.0, 4.0, 0.0), (0.25, 2.0, 0.15), (-0.25, 1.95, 0.1), (-20.0, 0.0, 0.0), lean=10.0), CUBIC, OUT_))
    keys.append((S + 0.32, pose(1.0, (14.0, 4.0, 0.0), (0.25, 2.05, 0.1), (-0.25, 2.0, 0.05), (-22.0, 0.0, 0.0), lean=9.0), LINEAR, IN))
    keys.append((round(S + ROUNDUP_SLAM * ROUNDUP_SLAM_HIT, 3), pose(1.0, (-22.0, 2.0, 0.0), (0.25, -0.2, -1.1), (-0.25, -0.15, -1.0), (16.0, 0.0, 0.0), lean=-14.0), CUBIC, IN))
    keys.append((ROUNDUP_SECONDS, merge(STAND_UP, mirror({"RightUpperArm": ZERO})), CUBIC, OUT_))
    return keys


# Dead Man's Hand: a fan of cards, a domain, and a shot per card.
#   0.0  - 0.35  the left hand fans the cards up beside the face
#   0.35 - 1.2   flung out wide (they leave the hand at DEAD_MANS_HAND_THROW),
#                held in the flourish, the right hand going to the holster
#   1.2  - 2.1   drawn (DEAD_MANS_HAND_PISTOL_IN) and five shots, the arm
#                sweeping a little across as it picks off each card
#   2.1  - 2.6   holstered (DEAD_MANS_HAND_PISTOL_OUT), standing
DEAD_MANS_HAND_DRAW, DEAD_MANS_HAND_CHARGE, DEAD_MANS_HAND_ACT, DEAD_MANS_HAND_RECOVER = 0.35, 0.85, 0.9, 0.5
DEAD_MANS_HAND_SECONDS = DEAD_MANS_HAND_DRAW + DEAD_MANS_HAND_CHARGE + DEAD_MANS_HAND_ACT + DEAD_MANS_HAND_RECOVER
DEAD_MANS_HAND_THROW = DEAD_MANS_HAND_DRAW + 0.15
DEAD_MANS_HAND_PISTOL_IN = 1.15
DEAD_MANS_HAND_PISTOL_OUT = 2.45
DEAD_MANS_HAND_FIRST, DEAD_MANS_HAND_GAP, DEAD_MANS_HAND_CARDS = 0.12, 0.15, 5
DEAD_MANS_HAND_HIPS = (0.0, -12.0, 0.0, 0.0, -0.22, 0.0)  # turned a little right: the right side leads for the draw


def dead_mans_hand():
    g = {"right": (20.0, 0.0, -30.0), "left": (10.0, 4.0, -30.0)}

    def legs(u, pelvis):
        if u < 0.05:
            return {}
        return planted(pelvis, (0.55 + 0.1 * u, 0.25 * u, 0.0), (0.55 + 0.1 * u, -0.35 * u, 0.0), g)

    def pose(u, chest, right, left, head=(0.0, 0.0, 0.0), lean=0.0):
        pelvis = stance_hips(u, DEAD_MANS_HAND_HIPS)
        pelvis = (pelvis[0] + lean, pelvis[1], pelvis[2], pelvis[3], pelvis[4], pelvis[5])
        out = merge({"LowerTorso": P(*pelvis), "UpperTorso": P(rx=chest[0], ry=chest[1], rz=chest[2]),
                     "Head": P(rx=head[0], ry=head[1], rz=head[2])}, legs(u, pelvis))
        out.update(right(pelvis, chest))
        out.update(left(pelvis, chest))
        return out

    def right_loose(pelvis, chest):
        return {"RightUpperArm": P(rx=6, rz=8), "RightLowerArm": P(rx=16), "RightHand": ZERO}

    def right_grip(pelvis, chest):
        return gun_arm("Right", whole_chest(pelvis, chest), PISTOL_GRIP, PISTOL_MUZZLE)

    def right_gun(arm, muzzle):
        return lambda pelvis, chest: gun_arm("Right", whole_chest(pelvis, chest), arm, muzzle)

    def left_at(wrist, hand=ZERO):
        return lambda pelvis, chest: free_arm("Left", pelvis, chest, wrist, (100.0, -10.0, 110.0, 0.0), hand)

    def left_out(arm):
        # gun_arm keeps the plain shape; the "muzzle" is where the fingers point
        return lambda pelvis, chest: gun_arm("Left", whole_chest(pelvis, chest), arm, _unit((-1.0, 0.1, -0.3)))

    fan = left_at((-0.3, 1.45, -0.55), P(rx=-30, rz=20))  # the fan held up beside the face
    fan_b = left_at((-0.35, 1.5, -0.5), P(rx=-34, rz=24))
    flung = left_out((92.0, 70.0, 4.0))  # flung out wide to the left, palm open
    flourish = left_out((98.0, 76.0, 10.0))
    low_left = left_at((-1.0, -0.4, -0.2))

    D, C, A = DEAD_MANS_HAND_DRAW, DEAD_MANS_HAND_DRAW + DEAD_MANS_HAND_CHARGE, DEAD_MANS_HAND_DRAW + DEAD_MANS_HAND_CHARGE + DEAD_MANS_HAND_ACT
    keys = [
        (0.0, pose(0.3, (0.0, 0.0, 0.0), right_loose, left_at((-0.6, 0.0, -0.5))), CUBIC, OUT_),
        (D - 0.05, pose(1.0, (-2.0, 14.0, 0.0), right_loose, fan, (6.0, 10.0, 0.0)), CUBIC, OUT_),  # the fan up, a look over it
        (DEAD_MANS_HAND_THROW - 0.04, pose(1.0, (-4.0, 18.0, 0.0), right_loose, fan_b, (6.0, 12.0, 0.0)), CUBIC, INOUT),
        (DEAD_MANS_HAND_THROW + 0.08, pose(1.0, (2.0, -14.0, 0.0), right_loose, flung, (0.0, -6.0, 0.0)), CUBIC, OUT_),  # flung
        (C - 0.12, pose(1.0, (3.0, -16.0, 2.0), right_grip, flourish, (0.0, -8.0, 0.0)), CUBIC, INOUT),  # hand on the grip
        (DEAD_MANS_HAND_PISTOL_IN + 0.02, pose(1.0, (2.0, -16.0, 2.0), right_grip, flourish, (0.0, -8.0, 0.0)), LINEAR, IN),
    ]
    # five shots, the aim sweeping from a little left to a little right
    for n in range(DEAD_MANS_HAND_CARDS):
        shot = C + DEAD_MANS_HAND_FIRST + n * DEAD_MANS_HAND_GAP
        a = math.radians(-18.0 + 9.0 * n)
        aim = _unit((math.sin(a), 0.05, -math.cos(a)))
        climb = _unit((math.sin(a), 0.6, -math.cos(a)))
        chest = (0.0, -10.0 - 4.0 * n, 0.0)
        keys.append((round(shot - 0.03, 3), pose(1.0, chest, right_gun(HELD, aim), flourish, (0.0, -6.0 - 3 * n, 0.0)), CUBIC, INOUT))
        keys.append((round(shot + 0.03, 3), pose(1.0, (chest[0] + 4.0, chest[1], 0.0), right_gun(THROWN, climb), flourish, (-2.0, -6.0 - 3 * n, 0.0)), CUBIC, OUT_))
    keys += [
        (A, pose(1.0, (0.0, -16.0, 0.0), right_gun(HELD, AHEAD), flourish, (0.0, -10.0, 0.0)), CUBIC, INOUT),
        (DEAD_MANS_HAND_PISTOL_OUT - 0.05, pose(0.6, (-2.0, -6.0, 0.0), right_grip, low_left), CUBIC, INOUT),
        (DEAD_MANS_HAND_SECONDS, merge(STAND_UP, mirror({"RightUpperArm": ZERO})), CUBIC, OUT_),
    ]
    return keys


# Sheriff's Star: drawn off the chest and thrown like a discus.
#   0.0  - 0.3   the right hand takes the star off the chest and swings it out
#   0.3  - 0.65  the wind-up: the arm carried across the body, the hips and
#                shoulders coiled left, sunk low
#   0.65 - 0.9   the throw: uncoiled right, the arm whipping across and out
#                (it leaves the hand at SHERIFF_STAR_RELEASE)
#   0.9  - 1.3   the follow-through, standing
SHERIFF_STAR_DRAW, SHERIFF_STAR_CHARGE, SHERIFF_STAR_ACT, SHERIFF_STAR_RECOVER = 0.3, 0.35, 0.25, 0.4
SHERIFF_STAR_SECONDS = SHERIFF_STAR_DRAW + SHERIFF_STAR_CHARGE + SHERIFF_STAR_ACT + SHERIFF_STAR_RECOVER
SHERIFF_STAR_RELEASE = SHERIFF_STAR_DRAW + SHERIFF_STAR_CHARGE + 0.05
SHERIFF_STAR_HIPS = (0.0, 0.0, 0.0, 0.0, -0.4, 0.0)


def sheriff_star_throw():
    g = {"right": (20.0, 0.0, -30.0), "left": (10.0, 4.0, -30.0)}

    def pose(u, turn, chest, right_wrist, left_wrist, head=(0.0, 0.0, 0.0), lean=0.0, palm=P(rz=-80)):
        base = SHERIFF_STAR_HIPS
        pelvis = (base[0] * u + lean, base[1] * u + turn, 0.0, 0.0, base[4] * u, 0.0)
        legs = {} if u < 0.05 else planted(pelvis, (0.65 * u + 0.5 * (1 - u), -0.3 * u, 0.0), (0.65 * u + 0.5 * (1 - u), 0.45 * u, 0.0), g)
        right = free_arm("Right", pelvis, chest, right_wrist, (90.0, 20.0, 60.0, 0.0), palm)
        left = free_arm("Left", pelvis, chest, left_wrist, (60.0, -20.0, 40.0, 0.0))
        return merge({"LowerTorso": P(*pelvis), "UpperTorso": P(rx=chest[0], ry=chest[1], rz=chest[2]),
                      "Head": P(rx=head[0], ry=head[1], rz=head[2])}, legs, right, left)

    on_chest = pose(0.4, 0.0, (2.0, 0.0, 0.0), (-0.25, 0.55, -0.6), (-1.1, -0.4, -0.3))
    out_side = pose(1.0, 8.0, (0.0, 6.0, 0.0), (1.6, 0.75, -0.6), (-1.1, 0.2, -0.6), (0.0, 6.0, 0.0))
    wound = pose(1.0, 22.0, (-6.0, 26.0, -6.0), (-0.7, 0.4, 0.0), (-1.1, 0.6, -0.9), (0.0, -30.0, 0.0), lean=-6.0)
    wound_b = pose(1.0, 24.0, (-8.0, 30.0, -6.0), (-0.8, 0.35, 0.1), (-1.15, 0.6, -0.95), (0.0, -34.0, 0.0), lean=-7.0)
    release = pose(1.0, -16.0, (-10.0, -20.0, 6.0), (0.9, 0.8, -1.35), (-1.2, 0.2, 0.4), (0.0, 12.0, 0.0), lean=-9.0, palm=P(rz=-60))
    through = pose(1.0, -26.0, (-8.0, -30.0, 4.0), (1.7, 0.35, -0.3), (-1.1, 0.0, 0.6), (0.0, 20.0, 0.0), lean=-6.0)
    stand = merge(STAND_UP, mirror({"RightUpperArm": ZERO}))

    D, C, A = SHERIFF_STAR_DRAW, SHERIFF_STAR_DRAW + SHERIFF_STAR_CHARGE, SHERIFF_STAR_DRAW + SHERIFF_STAR_CHARGE + SHERIFF_STAR_ACT
    return [
        (0.0, on_chest, CUBIC, OUT_),  # the hand on the badge
        (D, out_side, CUBIC, OUT_),  # swung out, the star growing in the hand
        (C - 0.12, wound, CUBIC, INOUT),  # carried across the body, coiled
        (C - 0.01, wound_b, CUBIC, INOUT),
        (SHERIFF_STAR_RELEASE, release, CUBIC, OUT_),  # whipped across: away
        (A + 0.05, through, CUBIC, OUT_),  # the follow-through
        (SHERIFF_STAR_SECONDS, stand, CUBIC, OUT_),
    ]


# ---------------------------------------------------------------------------
# The 2026-12-02 Legendaries. Timings match Tables/Brands.luau.

def _legs_free(pelvis, right, left, g, right_ankle=None, right_guess=(70.0, 0.0, -10.0), foot=ZERO):
    """Both feet planted at (x, z, pitch), or the right one free at
    `right_ankle` (root space) for a kick."""
    legs = planted(pelvis, right, left, g)
    if right_ankle is not None:
        legs.update(leg_to("Right", pelvis, right_ankle, -6.0, right_guess, foot))
    return legs


def _body(pelvis, chest, head, legs, right, left):
    out = merge({"LowerTorso": P(*pelvis), "UpperTorso": P(rx=chest[0], ry=chest[1], rz=chest[2]),
                 "Head": P(rx=head[0], ry=head[1], rz=head[2])}, legs)
    out.update(right(pelvis, chest))
    out.update(left(pelvis, chest))
    return out


def _right_loose(pelvis, chest):
    return {"RightUpperArm": P(rx=6, rz=8), "RightLowerArm": P(rx=16), "RightHand": ZERO}


def _right_grip(pelvis, chest):
    return gun_arm("Right", whole_chest(pelvis, chest), PISTOL_GRIP, PISTOL_MUZZLE)


def _right_gun(arm, muzzle):
    return lambda pelvis, chest: gun_arm("Right", whole_chest(pelvis, chest), arm, muzzle)


def _hand_at(side, wrist, hand=ZERO, guess=None):
    if guess is None:
        guess = (60.0, 20.0, 40.0, 0.0) if side == "Right" else (60.0, -20.0, 40.0, 0.0)
    out = 1.0 if side == "Right" else -1.0

    def solve(pelvis, chest):
        # A wrist inside the body or past the reach for this pose: nudged out
        # to the side and up until the arm gets there.
        for k in range(6):
            target = (wrist[0] + out * 0.15 * k, wrist[1] + 0.15 * k, wrist[2])
            try:
                return free_arm(side, pelvis, chest, target, guess, hand)
            except ValueError:
                continue
        raise ValueError(f"_hand_at: {side} wrist can't reach {wrist}")

    return solve


def _hips(lean, turn, sink, side=0.0):
    return (lean, turn, side, 0.0, sink, 0.0)


HAT_BRIM = (-0.28, 1.75, -0.62)  # the left hand at the hat's brim


# Flash Draw: the quick-draw blink.
#   0.0  - 0.25  hand on the grip, sinking, the other hand out low
#   0.25 - 0.45  coiled lower
#   0.45 - 0.65  the dash: bent double, the gun out and both arms swept back
#   0.65 - 1.15  skidded to a stop, the arm out to the side, a look back,
#                the gun holstered (FLASH_DRAW_PISTOL_OUT)
#   1.15 - 1.65  the hand at the hat brim as they drop, then standing
FLASH_DRAW_DRAW, FLASH_DRAW_CHARGE, FLASH_DRAW_ACT, FLASH_DRAW_RECOVER = 0.25, 0.2, 0.2, 1.0
FLASH_DRAW_SECONDS = FLASH_DRAW_DRAW + FLASH_DRAW_CHARGE + FLASH_DRAW_ACT + FLASH_DRAW_RECOVER
FLASH_DRAW_PISTOL_IN, FLASH_DRAW_PISTOL_OUT, FLASH_DRAW_CUT = 0.4, 1.15, 1.2


def flash_draw():
    g = {"right": (20.0, 0.0, -30.0), "left": (10.0, 4.0, -30.0)}
    stance = ((0.6, 0.1, 0.0), (0.6, -0.3, 0.0))
    low = ((0.65, -0.5, 0.0), (0.6, 0.7, -20.0))
    sprint = ((0.55, -0.9, 0.0), (0.55, 1.0, -30.0))
    skid = ((0.75, -0.3, 10.0), (0.7, 0.6, -10.0))

    def pose(hips, chest, head, feet, right, left):
        legs = _legs_free(hips, feet[0], feet[1], g)
        return _body(hips, chest, head, legs, right, left)

    left_low = _hand_at("Left", (-0.8, -0.4, -0.9))
    left_back = _hand_at("Left", (-0.9, -0.6, 1.1), guess=(-30.0, -10.0, 20.0, 0.0))
    right_back = _hand_at("Right", (0.9, -0.5, 1.1), guess=(-30.0, 10.0, 20.0, 0.0))
    right_out = _hand_at("Right", (2.4, 0.8, -0.35), guess=(90.0, 80.0, 5.0, 0.0))
    left_side = _hand_at("Left", (-1.0, -0.3, 0.2))
    brim = _hand_at("Left", HAT_BRIM, P(rx=-20), guess=(140.0, -30.0, 130.0, 0.0))

    D, C, A = FLASH_DRAW_DRAW, FLASH_DRAW_DRAW + FLASH_DRAW_CHARGE, FLASH_DRAW_DRAW + FLASH_DRAW_CHARGE + FLASH_DRAW_ACT
    return [
        (0.0, pose(_hips(-2.0, 0.0, -0.1), (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), stance, _right_loose, left_low), CUBIC, OUT_),
        (D, pose(_hips(-14.0, -18.0, -0.55), (-6.0, -4.0, 0.0), (10.0, 20.0, 0.0), low, _right_grip, left_low), CUBIC, OUT_),
        (C - 0.02, pose(_hips(-20.0, -20.0, -0.7), (-10.0, -4.0, 0.0), (14.0, 22.0, 0.0), low, _right_grip, left_low), CUBIC, INOUT),
        (C + 0.04, pose(_hips(-30.0, 0.0, -0.75), (-14.0, 0.0, 0.0), (22.0, 0.0, 0.0), sprint, right_back, left_back), CUBIC, OUT_),
        (A - 0.02, pose(_hips(-30.0, 0.0, -0.75), (-14.0, 0.0, 0.0), (22.0, 0.0, 0.0), sprint, right_back, left_back), LINEAR, IN),
        (A + 0.08, pose(_hips(-6.0, 22.0, -0.5), (0.0, 10.0, 0.0), (0.0, -30.0, 0.0), skid, right_out, left_side), CUBIC, OUT_),
        (A + 0.35, pose(_hips(-4.0, 24.0, -0.45), (0.0, 12.0, 0.0), (-4.0, -40.0, 0.0), skid, right_out, left_side), CUBIC, INOUT),
        (FLASH_DRAW_PISTOL_OUT - 0.04, pose(_hips(-2.0, 10.0, -0.3), (0.0, 4.0, 0.0), (-6.0, -20.0, 0.0), skid, _right_grip, left_side), CUBIC, INOUT),
        (FLASH_DRAW_CUT + 0.05, pose(_hips(-2.0, 6.0, -0.25), (0.0, 2.0, 0.0), (-14.0, -10.0, 0.0), skid, _right_grip, brim), CUBIC, OUT_),
        (FLASH_DRAW_SECONDS, merge(STAND_UP, mirror({"RightUpperArm": ZERO})), CUBIC, OUT_),
    ]


# Gun Kata: omnislash with two revolvers. The body vanishes as the charge
# ends; BrandController.GunKataArt shows a double of it at each target by
# playing this same clip in step, so the six jump poses below are what the
# double shows. The art turns the double's root (upside down above the
# target for jump 2, low for the slide in 3, rolled on its side for 5, its
# back to the target for 6), so each pose here aims straight AHEAD (or, for
# 6, straight back) in its own root space. Order = GunKataArt.STYLES.
#   0.0  - 0.3   both hands to the holsters, drawn (GUN_KATA_PISTOL_IN)
#   0.3  - 0.45  coiled low, both guns up by the face
#   0.45 - 1.65  six jumps of 0.2 s: the pose, the shot at +0.07, the kick
#   1.65 - 2.2   back: landed with both guns out, then spun round the
#                trigger fingers
#   2.25         holstered with a click (GUN_KATA_CLICK); 2.25 - 2.7 standing
GUN_KATA_DRAW, GUN_KATA_CHARGE, GUN_KATA_ACT, GUN_KATA_RECOVER = 0.3, 0.15, 1.2, 1.05
GUN_KATA_SECONDS = GUN_KATA_DRAW + GUN_KATA_CHARGE + GUN_KATA_ACT + GUN_KATA_RECOVER
GUN_KATA_PISTOL_IN, GUN_KATA_JUMPS, GUN_KATA_GAP, GUN_KATA_SHOT = 0.15, 6, 0.2, 0.07
GUN_KATA_BACK = GUN_KATA_DRAW + GUN_KATA_CHARGE + GUN_KATA_JUMPS * GUN_KATA_GAP
GUN_KATA_CLICK = GUN_KATA_BACK + 0.6


def gun_kata():
    g = {"right": (20.0, 0.0, -30.0), "left": (10.0, 4.0, -30.0)}

    def gun(side, arm, muzzle, spin=0.0):
        return lambda pelvis, chest: gun_arm(side, whole_chest(pelvis, chest), arm, muzzle, spin)

    def kicked(arm, muzzle):
        arm = (arm[0] + 20.0, arm[1], arm[2] + 16.0) + tuple(arm[3:])
        return arm, _unit((muzzle[0], muzzle[1] + 0.45, muzzle[2]))

    def both(r_arm, r_muzzle, l_arm, l_muzzle, kick=False, spin=0.0):
        if kick:
            r_arm, r_muzzle = kicked(r_arm, r_muzzle)
            l_arm, l_muzzle = kicked(l_arm, l_muzzle)
        return gun("Right", r_arm, r_muzzle, spin), gun("Left", l_arm, l_muzzle, -spin)

    def standing(hips, chest, head, feet, arms):
        legs = _legs_free(hips, feet[0], feet[1], g)
        return _body(hips, chest, head, legs, arms[0], arms[1])

    def airborne(hips, chest, head, legs, arms):
        return _body(hips, chest, head, legs, arms[0], arms[1])

    ahead = AHEAD
    behind_r = _unit((0.2, -0.2, 1.0))
    behind_l = _unit((-0.2, -0.2, 1.0))
    back_arm = (-40.0, 14.0, 8.0)
    crossed = (88.0, -38.0, 4.0)

    def jump_pose(n, kick):
        if n == 1:  # lunge, both guns jammed into them
            return standing(_hips(-12.0, 0.0, -0.6), (-8.0, 0.0, 0.0), (8.0, 0.0, 0.0),
                            ((0.65, -0.75, 0.0), (0.6, 0.85, -25.0)), both(HELD, ahead, HELD, ahead, kick))
        if n == 2:  # upside down over them (the art flips the root)
            legs = {"RightUpperLeg": P(rx=35), "RightLowerLeg": P(rx=-50), "RightFoot": P(rx=-30),
                    "LeftUpperLeg": P(rx=-15), "LeftLowerLeg": P(rx=-70), "LeftFoot": P(rx=-40)}
            return airborne(_hips(0.0, 0.0, 0.0), (0.0, 0.0, 0.0), (20.0, 0.0, 0.0), legs, both(HELD, ahead, HELD, ahead, kick))
        if n == 3:  # the slide: leaned back, one leg out long, one folded under
            legs = {"RightUpperLeg": P(rx=40), "RightLowerLeg": P(rx=-5), "RightFoot": P(rx=-20),
                    "LeftUpperLeg": P(rx=0), "LeftLowerLeg": P(rx=-95), "LeftFoot": P(rx=-10)}
            return airborne(_hips(40.0, 0.0, 0.0), (-15.0, 0.0, 0.0), (-10.0, 0.0, 0.0), legs, both(HELD, ahead, HELD, ahead, kick))
        if n == 4:  # arms crossed in an X, head bowed
            return standing(_hips(-4.0, 0.0, -0.35), (-6.0, 0.0, 0.0), (14.0, 0.0, 0.0),
                            ((0.85, -0.2, 0.0), (0.85, 0.3, 0.0)), both(crossed, ahead, crossed, ahead, kick))
        if n == 5:  # a barrel roll, knees tucked (the art rolls the root)
            return airborne(_hips(0.0, 0.0, 0.0), (-10.0, 0.0, 0.0), (6.0, 0.0, 0.0), dust_devil_legs(1.0),
                            both(HELD, ahead, HELD, ahead, kick))
        # 6: back to back with them, both guns fired back past the ribs
        return standing(_hips(4.0, 0.0, -0.25), (6.0, 0.0, 0.0), (0.0, 50.0, 0.0),
                        ((0.55, 0.0, 0.0), (0.55, 0.05, 0.0)), both(back_arm, behind_r, back_arm, behind_l, kick))

    left_grip = gun("Left", PISTOL_GRIP, PISTOL_MUZZLE)
    loose_left = lambda pelvis, chest: mirror(_right_loose(pelvis, chest))
    stance = ((0.6, 0.1, 0.0), (0.6, -0.3, 0.0))
    low = ((0.7, -0.4, 0.0), (0.7, 0.5, -15.0))
    by_face = both(DEVIL_READY, DEVIL_UP, DEVIL_READY, _left(DEVIL_UP))
    out_wide = both(DEVIL_OUT, DEVIL_AIM, DEVIL_OUT, _left(DEVIL_AIM))

    B = GUN_KATA_BACK
    keys = [
        (0.0, standing(_hips(-2.0, 0.0, -0.1), (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), stance, (_right_loose, loose_left)), CUBIC, OUT_),
        (GUN_KATA_PISTOL_IN, standing(_hips(-6.0, 0.0, -0.3), (-4.0, 0.0, 0.0), (6.0, 0.0, 0.0), stance, (_right_grip, left_grip)), CUBIC, INOUT),
        (GUN_KATA_DRAW, standing(_hips(-10.0, 0.0, -0.55), (-8.0, 0.0, 0.0), (12.0, 0.0, 0.0), low, by_face), CUBIC, INOUT),
        (GUN_KATA_DRAW + GUN_KATA_CHARGE - 0.02, standing(_hips(-16.0, 0.0, -0.7), (-12.0, 0.0, 0.0), (16.0, 0.0, 0.0), low, by_face), CUBIC, IN),
    ]
    for n in range(1, GUN_KATA_JUMPS + 1):
        j = GUN_KATA_DRAW + GUN_KATA_CHARGE + (n - 1) * GUN_KATA_GAP
        aim = jump_pose(n, False)
        keys += [
            (round(j + 0.005, 3), aim, CUBIC, INOUT),
            (round(j + GUN_KATA_SHOT, 3), aim, CUBIC, OUT_),
            (round(j + GUN_KATA_SHOT + 0.03, 3), jump_pose(n, True), CUBIC, INOUT),
            (round(j + GUN_KATA_GAP - 0.012, 3), aim, CUBIC, INOUT),
        ]
    keys.append((round(B + 0.01, 3), standing(_hips(-12.0, 0.0, -0.7), (-6.0, 0.0, 0.0), (10.0, 0.0, 0.0), low, out_wide), CUBIC, OUT_))
    keys.append((round(B + 0.12, 3), standing(_hips(-6.0, 0.0, -0.45), (-4.0, 0.0, 0.0), (4.0, 0.0, 0.0), stance, out_wide), CUBIC, INOUT))
    # the twirl: forearms level out in front, both guns spun round the
    # trigger fingers, 120 degrees a step (under 180, so each step turns the
    # right way), the last step home to the grip
    spin = 0.0
    t = B + 0.18
    while t < GUN_KATA_CLICK - 0.12:
        keys.append((round(t, 3), standing(_hips(-4.0, 0.0, -0.4), (-2.0, 0.0, 0.0), (6.0, 0.0, 0.0), stance,
                                           both(OUT_FRONT, AHEAD, OUT_FRONT, AHEAD, spin=spin)), LINEAR, IN))
        spin += 120.0
        t += 0.045
    keys += [
        (round(GUN_KATA_CLICK - 0.05, 3), standing(_hips(-4.0, 0.0, -0.35), (-2.0, 0.0, 0.0), (8.0, 0.0, 0.0), stance, (_right_grip, left_grip)), CUBIC, OUT_),
        (GUN_KATA_CLICK, standing(_hips(-6.0, 0.0, -0.42), (-4.0, 0.0, 0.0), (14.0, 0.0, 0.0), stance, (_right_grip, left_grip)), CUBIC, INOUT),
        (round(GUN_KATA_SECONDS, 3), merge(STAND_UP, mirror({"RightUpperArm": ZERO})), CUBIC, OUT_),
    ]
    return keys


# Curtain Call (after Jhin's ult): Deadeye's kneel with the long rifle, then
# four slow heavy shots, the last after a held breath and kicking hardest.
# The rifle (Deadeye's, in grip space) is in the hand from CURTAIN_SNIPER_IN
# to CURTAIN_SNIPER_OUT. Tables.Brands CurtainCall must match.
#   0.0  - 0.5   down on the knee, the rifle off the back and shouldered
#   0.5  - 0.8   sighting
#   0.85, 1.45, 2.05  shots 1-3: braced, kicked, back on the sights
#   2.8          shot 4: the long hold, then the biggest kick, held
#   2.9  - 3.45  lowered, back over the shoulder (gone at 3.2), standing
CURTAIN_DRAW, CURTAIN_CHARGE, CURTAIN_ACT, CURTAIN_RECOVER = 0.5, 0.3, 2.1, 0.55
CURTAIN_SECONDS = CURTAIN_DRAW + CURTAIN_CHARGE + CURTAIN_ACT + CURTAIN_RECOVER
CURTAIN_SNIPER_IN, CURTAIN_SNIPER_OUT = 0.2, 3.2
CURTAIN_SHOTS = (0.05, 0.65, 1.25, 2.0)  # into the fire phase


def _rifle_pose(u, chest, grip, muzzle, guess, left=True, head=(4.0, -26.0, -10.0), kick=0.0):
    """Deadeye's kneel (u 1) or standing (u 0) with the rifle at `grip`."""
    pelvis = deadeye_stand_legs(u)
    pelvis = (pelvis[0] + kick * 0.3, pelvis[1], pelvis[2], pelvis[3], pelvis[4], pelvis[5])
    upper, shape = deadeye_upper(pelvis, chest, grip, muzzle, guess, left, head)
    legs = deadeye_legs(pelvis) if u > 0.999 else {}
    if 0.05 < u <= 0.999:
        g = {"right": (20.0, 2.0, -60.0), "left": (30.0, 2.0, -60.0)}
        legs = pinned_legs(pelvis, (0.5, 0.85 * u + 0.1 * (1 - u), -75.0 * u), (0.62 * u + 0.5 * (1 - u), -0.8 * u, 0.0), -8.0, g)
    return merge({"LowerTorso": pelvis}, legs, upper), shape


def curtain_call():
    aim_grip = (-0.38, -0.12, -1.05)
    reach_grip = (-0.05, 0.55, 0.25)
    low_grip = (-0.3, -0.55, -0.85)
    g = (60.0, -10.0, 95.0, 0.0)
    ch = DEADEYE_CHEST
    aim, g = _rifle_pose(1.0, ch, aim_grip, AHEAD, g)
    braced, _ = _rifle_pose(1.0, (ch[0] - 4.0, ch[1] + 2.0, 0.0), (aim_grip[0] + 0.02, aim_grip[1] - 0.02, aim_grip[2] + 0.05),
                            AHEAD, g, head=(8.0, -27.0, -12.0), kick=-0.4)
    kicked, _ = _rifle_pose(1.0, (ch[0] + 8.0, ch[1] - 3.0, 0.0), (aim_grip[0], aim_grip[1] + 0.12, aim_grip[2] + 0.2),
                            _unit((0.0, 0.25, -1.0)), g, head=(-4.0, -24.0, -8.0), kick=0.9)
    big_kick, _ = _rifle_pose(1.0, (ch[0] + 14.0, ch[1] - 5.0, 2.0), (aim_grip[0], aim_grip[1] + 0.2, aim_grip[2] + 0.3),
                              _unit((0.0, 0.45, -1.0)), g, head=(-10.0, -22.0, -6.0), kick=1.4)
    settle, _ = _rifle_pose(1.0, (ch[0] + 3.0, ch[1] - 1.0, 0.0), (aim_grip[0], aim_grip[1] + 0.04, aim_grip[2] + 0.06),
                            _unit((0.0, 0.08, -1.0)), g, head=(2.0, -25.0, -9.0), kick=0.3)
    over_half, _ = _rifle_pose(0.55, (-2.0, 6.0, 0.0), reach_grip, DEADEYE_OVER_SHOULDER, (150.0, 20.0, 120.0, 0.0),
                               left=False, head=(6.0, -10.0, 0.0))
    over, _ = _rifle_pose(1.0, (-4.0, 8.0, 0.0), reach_grip, DEADEYE_OVER_SHOULDER, (150.0, 20.0, 120.0, 0.0),
                          left=False, head=(6.0, -16.0, 0.0))
    swing, _ = _rifle_pose(1.0, (-8.0, 14.0, 0.0), (-0.2, 0.15, -0.9), _unit((0.0, 0.35, -1.0)), (70.0, -5.0, 90.0, 0.0),
                           head=(2.0, -22.0, -6.0))
    lowered, _ = _rifle_pose(1.0, (-4.0, 8.0, 0.0), low_grip, DEADEYE_LOWERED, (40.0, -10.0, 80.0, 0.0), head=(10.0, -16.0, 0.0))
    stow_half, _ = _rifle_pose(0.6, (-2.0, 6.0, 0.0), reach_grip, DEADEYE_OVER_SHOULDER, (150.0, 20.0, 120.0, 0.0),
                               left=False, head=(4.0, -8.0, 0.0))
    up, _ = _rifle_pose(0.0, (0.0, 0.0, 0.0), (-0.1, -1.1, -0.35), (0.0, -1.0, -0.12), (5.0, 3.0, 10.0, 0.0),
                        left=False, head=(0.0, 0.0, 0.0))

    D, C = CURTAIN_DRAW, CURTAIN_DRAW + CURTAIN_CHARGE
    keys = [
        (0.0, over_half, CUBIC, OUT_),
        (0.16, over, LINEAR, IN),
        (CURTAIN_SNIPER_IN + 0.02, over, CUBIC, OUT_),
        (0.38, swing, CUBIC, OUT_),
        (D - 0.04, aim, CUBIC, INOUT),
    ]
    for n, at in enumerate(CURTAIN_SHOTS):
        t = C + at
        last = n == len(CURTAIN_SHOTS) - 1
        hold = 0.3 if last else 0.12  # the last one: a long breath held on the sights
        keys += [
            (round(t - hold, 3), braced, CUBIC, INOUT),
            (round(t - 0.01, 3), braced, LINEAR, IN),
            (round(t + 0.035, 3), big_kick if last else kicked, CUBIC, OUT_),
        ]
        if last:
            keys.append((round(t + 0.1, 3), big_kick, CUBIC, INOUT))
        else:
            keys.append((round(t + 0.2, 3), settle, CUBIC, INOUT))
            keys.append((round(t + 0.38, 3), aim, CUBIC, INOUT))
    B = C + CURTAIN_ACT
    keys += [
        (round(B + 0.05, 3), settle, CUBIC, INOUT),
        (round(B + 0.18, 3), lowered, CUBIC, INOUT),
        (round(CURTAIN_SNIPER_OUT - 0.02, 3), stow_half, CUBIC, INOUT),
        (round(CURTAIN_SECONDS, 3), up, CUBIC, OUT_),
    ]
    return keys


# Collateral Damage (after Graves' ult): the double-barrel shouldered, braced,
# one explosive slug, and the kick throws the body back (the simulation
# moves the root: Movement.Brand.kickSpeed; the clip leans into it). The
# shotgun (LegendaryArtTable.shotgun, grip space like the rifle) is in the
# hands from COLLATERAL_IN to COLLATERAL_OUT. Tables.Brands CollateralDamage.
#   0.0  - 0.25  swung up off the hip and shouldered
#   0.25 - 0.45  braced, leaning into it
#   0.45         the shot: thrown back, the muzzle up, a foot off the ground
#   0.45 - 0.95  skidding back, then caught on the back foot
#   0.95 - 1.55  broken open over the forearm, laid on the shoulder, gone
COLLATERAL_DRAW, COLLATERAL_CHARGE, COLLATERAL_ACT, COLLATERAL_RECOVER = 0.25, 0.2, 0.5, 0.6
COLLATERAL_SECONDS = COLLATERAL_DRAW + COLLATERAL_CHARGE + COLLATERAL_ACT + COLLATERAL_RECOVER
COLLATERAL_IN, COLLATERAL_OUT = 0.08, 1.4


def collateral_damage():
    g = {"right": (20.0, 0.0, -30.0), "left": (10.0, 4.0, -30.0)}
    aim_grip = (-0.38, -0.1, -1.0)

    def pose(hips, feet, chest, grip, muzzle, guess, left=True, head=(4.0, -26.0, -10.0)):
        legs = _legs_free(hips, feet[0], feet[1], g)
        upper, shape = deadeye_upper(hips, chest, grip, muzzle, guess, left, head)
        return merge({"LowerTorso": P(*hips)}, legs, upper), shape

    stance = ((0.6, 0.45, 0.0), (0.6, -0.5, 0.0))  # right foot back, left ahead
    skid = ((0.62, 0.75, 8.0), (0.6, -0.75, -12.0))
    caught = ((0.62, 0.55, 0.0), (0.6, -0.6, -6.0))
    guess = (60.0, -10.0, 95.0, 0.0)
    hip, guess = pose(_hips(-2.0, 10.0, -0.2), stance, (-2.0, 6.0, 0.0), (-0.3, -0.75, -0.7), _unit((0.0, -0.3, -1.0)), guess,
                      head=(2.0, -10.0, -4.0))
    shoulder, guess = pose(_hips(-4.0, 18.0, -0.35), stance, (-6.0, 10.0, 0.0), aim_grip, AHEAD, guess)
    braced, _ = pose(_hips(-10.0, 18.0, -0.45), stance, (-10.0, 12.0, 0.0), (aim_grip[0], aim_grip[1] - 0.02, aim_grip[2] + 0.04),
                     AHEAD, guess, head=(8.0, -27.0, -12.0))
    kicked, _ = pose(_hips(12.0, 14.0, -0.5), skid, (14.0, 6.0, 2.0), (aim_grip[0], aim_grip[1] + 0.3, aim_grip[2] + 0.35),
                     _unit((0.0, 0.7, -0.7)), guess, head=(-12.0, -18.0, -4.0))
    skidding, _ = pose(_hips(8.0, 14.0, -0.55), skid, (8.0, 6.0, 0.0), (aim_grip[0], aim_grip[1] + 0.2, aim_grip[2] + 0.25),
                       _unit((0.0, 0.45, -0.9)), guess, head=(-6.0, -20.0, -6.0))
    recovered, _ = pose(_hips(-2.0, 12.0, -0.4), caught, (-2.0, 8.0, 0.0), aim_grip, _unit((0.0, 0.1, -1.0)), guess)
    broken, _ = pose(_hips(-2.0, 8.0, -0.3), caught, (2.0, 4.0, 0.0), (-0.3, -0.55, -0.8), DEADEYE_LOWERED, (40.0, -10.0, 80.0, 0.0),
                     head=(12.0, -10.0, 0.0))
    on_shoulder, _ = pose(_hips(0.0, 4.0, -0.15), caught, (0.0, 2.0, 0.0), (-0.05, 0.55, 0.25), DEADEYE_OVER_SHOULDER,
                          (150.0, 20.0, 120.0, 0.0), left=False, head=(4.0, -6.0, 0.0))
    up = merge(STAND_UP, mirror({"RightUpperArm": ZERO}))

    D, C, A = COLLATERAL_DRAW, COLLATERAL_DRAW + COLLATERAL_CHARGE, COLLATERAL_DRAW + COLLATERAL_CHARGE + COLLATERAL_ACT
    return [
        (0.0, hip, CUBIC, OUT_),
        (D - 0.03, shoulder, CUBIC, INOUT),
        (C - 0.01, braced, LINEAR, IN),
        (C + 0.04, kicked, CUBIC, OUT_),  # the shot: thrown back
        (C + 0.25, skidding, CUBIC, INOUT),  # riding the kick
        (A - 0.02, recovered, CUBIC, INOUT),  # caught on the back foot
        (A + 0.2, broken, CUBIC, INOUT),  # broken open, the empties out
        (COLLATERAL_OUT - 0.04, on_shoulder, CUBIC, INOUT),
        (COLLATERAL_SECONDS, up, CUBIC, OUT_),
    ]


# The anime-styles set (2026-12-02). Tables.Brands HighNoon, InkBrand,
# Ricochet and LightsOut must match these timings.

def _yaw(v, deg):
    """A root-space direction turned `deg` degrees about Y (+ to the left)."""
    a = math.radians(deg)
    x, y, z = v
    return _unit((x * math.cos(a) + z * math.sin(a), y, -x * math.sin(a) + z * math.cos(a)))


# High Noon: the duel.
#   0.0  - 0.6   squared up, feet wide, the hand hovering over the gun, the
#                head down under the hat brim
#   0.85, 1.45, 2.05  the bells: a settle, the fingers tensing, the head
#                coming up a little each time
#   2.55 - 2.6   the draw from the hip (HIGH_NOON_PISTOL_IN) and the shot
#   2.6  - 3.35  kicked up, held on the foe, the barrel up by the face,
#                holstered (HIGH_NOON_PISTOL_OUT)
#   3.35 - 3.7   a tip of the hat, standing
HIGH_NOON_DRAW, HIGH_NOON_CHARGE, HIGH_NOON_ACT, HIGH_NOON_RECOVER = 0.3, 0.3, 2.2, 0.9
HIGH_NOON_SECONDS = HIGH_NOON_DRAW + HIGH_NOON_CHARGE + HIGH_NOON_ACT + HIGH_NOON_RECOVER
HIGH_NOON_PISTOL_IN, HIGH_NOON_PISTOL_OUT = 2.55, 3.35
HIGH_NOON_TOLLS = (0.25, 0.85, 1.45)
HIGH_NOON_DRAW_AT = 2.0


def high_noon():
    g = {"right": (20.0, 0.0, -30.0), "left": (10.0, 4.0, -30.0)}
    wide = ((0.85, 0.2, 0.0), (0.85, -0.25, 0.0))

    def pose(hips, chest, head, right, left):
        return _body(hips, chest, head, _legs_free(hips, wide[0], wide[1], g), right, left)

    hover = _hand_at("Right", (1.2, -0.4, 0.05), P(rz=-10), guess=(10.0, 30.0, 20.0, 0.0))
    tense = _hand_at("Right", (1.15, -0.5, 0.0), P(rz=-25), guess=(10.0, 30.0, 20.0, 0.0))
    left_loose = _hand_at("Left", (-1.1, -0.45, 0.05))
    left_hip = _hand_at("Left", (-0.9, -0.3, 0.3), guess=(20.0, -30.0, 60.0, 0.0))
    brim = _hand_at("Left", HAT_BRIM, P(rx=-20), guess=(140.0, -30.0, 130.0, 0.0))
    hip_fire = (62.0, -2.0, 22.0)
    kicked = (98.0, -2.0, 30.0)
    barrel_up = (24.0, 8.0, 128.0)

    R = HIGH_NOON_DRAW + HIGH_NOON_CHARGE
    S = R + HIGH_NOON_DRAW_AT
    squared = _hips(-4.0, -6.0, -0.4)
    keys = [
        (0.0, pose(_hips(0.0, 0.0, -0.1), (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), _right_loose, left_loose), CUBIC, OUT_),
        (HIGH_NOON_DRAW, pose(squared, (-2.0, -4.0, 0.0), (14.0, 0.0, 0.0), hover, left_loose), CUBIC, OUT_),
        (R, pose(squared, (-3.0, -4.0, 0.0), (16.0, 0.0, 0.0), hover, left_loose), CUBIC, INOUT),
    ]
    for i, toll in enumerate(HIGH_NOON_TOLLS):
        t = R + toll
        head = 16.0 - 6.0 * (i + 1)
        keys.append((round(t - 0.04, 3), pose(squared, (-3.0, -4.0, 0.0), (head + 3.0, 0.0, 0.0), hover, left_loose), CUBIC, INOUT))
        keys.append((round(t + 0.12, 3), pose(_hips(-5.0, -6.0, -0.44), (-4.0, -4.0, 0.0), (head, 0.0, 0.0), tense, left_loose), CUBIC, OUT_))
    keys += [
        (round(S - 0.2, 3), pose(_hips(-6.0, -6.0, -0.46), (-4.0, -4.0, 0.0), (-2.0, 0.0, 0.0), tense, left_loose), CUBIC, INOUT),
        (round(HIGH_NOON_PISTOL_IN, 3), pose(_hips(-6.0, -8.0, -0.46), (-4.0, -6.0, 0.0), (-2.0, 2.0, 0.0), _right_grip, left_loose), LINEAR, IN),
        (round(S, 3), pose(_hips(-6.0, -12.0, -0.48), (-4.0, -10.0, 0.0), (-2.0, 8.0, 0.0), _right_gun(hip_fire, AHEAD), left_loose), LINEAR, IN),
        (round(S + 0.05, 3), pose(_hips(4.0, -12.0, -0.45), (8.0, -10.0, 0.0), (-6.0, 8.0, 0.0), _right_gun(kicked, _unit((0.0, 0.6, -0.8))), left_loose), CUBIC, OUT_),
        (round(S + 0.3, 3), pose(_hips(-2.0, -10.0, -0.4), (0.0, -8.0, 0.0), (0.0, 6.0, 0.0), _right_gun(HELD, AHEAD), left_hip), CUBIC, INOUT),
        (round(S + 0.5, 3), pose(_hips(-1.0, -6.0, -0.3), (0.0, -4.0, 0.0), (-4.0, -10.0, 0.0), _right_gun(barrel_up, (0.0, 1.0, 0.0)), left_hip), CUBIC, INOUT),
        (round(HIGH_NOON_PISTOL_OUT - 0.04, 3), pose(_hips(0.0, -4.0, -0.25), (0.0, -2.0, 0.0), (2.0, 0.0, 0.0), _right_grip, left_loose), CUBIC, INOUT),
        (round(HIGH_NOON_PISTOL_OUT + 0.15, 3), pose(_hips(0.0, -2.0, -0.2), (0.0, 0.0, 0.0), (8.0, 0.0, 0.0), _right_loose, brim), CUBIC, OUT_),
        (HIGH_NOON_SECONDS, merge(STAND_UP, mirror({"RightUpperArm": ZERO})), CUBIC, OUT_),
    ]
    return keys


# Ink Brand: six fanned shots into the dirt, then the seal.
#   0.0  - 0.45  drawn low (INK_PISTOL_IN), bladed, the muzzle at the dirt
#   0.5  - 1.35  six shots 0.17 apart, the left palm fanning the hammer,
#                the gun sweeping from right to left round the circle
#   1.5          holstered (INK_PISTOL_OUT) as the circle closes; the left
#                hand up before the face, two fingers raised: the seal
#   2.3          the seal thrust forward as the ink erupts; 2.45 standing
INK_DRAW, INK_CHARGE, INK_ACT, INK_RECOVER = 0.3, 0.15, 1.1, 0.9
INK_SECONDS = INK_DRAW + INK_CHARGE + INK_ACT + INK_RECOVER
INK_PISTOL_IN, INK_PISTOL_OUT = 0.15, 1.5
INK_STROKES, INK_STROKE_AT, INK_STROKE_GAP, INK_SEAL_AT, INK_ERUPT_AT = 6, 0.05, 0.17, 1.05, 1.85


def ink_brand():
    g = {"right": (20.0, 0.0, -30.0), "left": (10.0, 4.0, -30.0)}
    feet = ((0.8, 0.35, 0.0), (0.7, -0.45, 0.0))

    def pose(hips, chest, head, right, left):
        return _body(hips, chest, head, _legs_free(hips, feet[0], feet[1], g), right, left)

    low = _unit((0.0, -0.5, -0.87))
    arm = (60.0, -4.0, 18.0)
    kick = (74.0, -4.0, 26.0)
    fan_back = _hand_at("Left", (0.1, 0.05, -0.4), guess=(60.0, -30.0, 90.0, 0.0))
    fan_front = _hand_at("Left", (0.25, -0.15, -0.9), guess=(60.0, -20.0, 60.0, 0.0))
    left_low = _hand_at("Left", (-1.0, -0.4, -0.3))
    seal = _hand_at("Left", (-0.1, 1.15, -0.6), P(rx=-10), guess=(120.0, -20.0, 140.0, 0.0))
    thrust = _hand_at("Left", (-0.1, 0.95, -1.35), P(rx=-30), guess=(100.0, -10.0, 30.0, 0.0))

    R = INK_DRAW + INK_CHARGE
    sweep = [30.0 - 12.0 * n for n in range(INK_STROKES)]
    keys = [
        (0.0, pose(_hips(0.0, 0.0, -0.1), (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), _right_loose, left_low), CUBIC, OUT_),
        (INK_PISTOL_IN - 0.02, pose(_hips(-4.0, 10.0, -0.3), (-2.0, 6.0, 0.0), (6.0, 0.0, 0.0), _right_grip, left_low), CUBIC, OUT_),
        (R - 0.05, pose(_hips(-10.0, 14.0, -0.5), (-6.0, 10.0, 0.0), (16.0, -6.0, 0.0), _right_gun(arm, _yaw(low, sweep[0])), fan_back), CUBIC, INOUT),
    ]
    for n, turn in enumerate(sweep):
        t = R + INK_STROKE_AT + n * INK_STROKE_GAP
        hips = _hips(-10.0, 14.0 + turn * 0.4, -0.5)
        chest = (-6.0, 10.0 + turn * 0.3, 0.0)
        head = (16.0, -6.0 + turn * 0.3, 0.0)
        aim = _yaw(low, turn)
        keys.append((round(t - 0.015, 3), pose(hips, chest, head, _right_gun(arm, aim), fan_back), LINEAR, IN))
        keys.append((round(t + 0.05, 3), pose(hips, chest, head, _right_gun(kick, _unit((aim[0], aim[1] + 0.35, aim[2]))), fan_front), CUBIC, OUT_))
    seal_t = R + INK_SEAL_AT
    erupt_t = R + INK_ERUPT_AT
    keys += [
        (round(INK_PISTOL_OUT - 0.03, 3), pose(_hips(-4.0, 6.0, -0.35), (-2.0, 4.0, 0.0), (6.0, 0.0, 0.0), _right_grip, left_low), CUBIC, INOUT),
        (round(seal_t + 0.12, 3), pose(_hips(-2.0, 4.0, -0.3), (-2.0, 2.0, 0.0), (10.0, 0.0, 0.0), _right_loose, seal), CUBIC, OUT_),
        (round(erupt_t - 0.04, 3), pose(_hips(-2.0, 4.0, -0.32), (-3.0, 2.0, 0.0), (12.0, 0.0, 0.0), _right_loose, seal), LINEAR, IN),
        (round(erupt_t + 0.06, 3), pose(_hips(-6.0, 4.0, -0.35), (-8.0, 2.0, 0.0), (4.0, 0.0, 0.0), _right_loose, thrust), CUBIC, OUT_),
        (INK_SECONDS, merge(STAND_UP, mirror({"RightUpperArm": ZERO})), CUBIC, OUT_),
    ]
    return keys


# Ricochet: the no-look shot.
#   0.0  - 0.25  drawn (RICOCHET_PISTOL_IN) and flipped up, the barrel by the
#                face
#   0.25 - 0.5   the head turned away, the gun dropped level from the hip
#   0.5          the shot, not looking; kicked
#   0.6  - 1.5   the barrel back up by the face, still looking away while
#                the bolt does its work; the head turns back to the barrel
#   1.9          holstered (RICOCHET_PISTOL_OUT); 2.4 standing
RICOCHET_DRAW, RICOCHET_CHARGE, RICOCHET_ACT, RICOCHET_RECOVER = 0.25, 0.25, 1.3, 0.6
RICOCHET_SECONDS = RICOCHET_DRAW + RICOCHET_CHARGE + RICOCHET_ACT + RICOCHET_RECOVER
RICOCHET_PISTOL_IN, RICOCHET_PISTOL_OUT = 0.12, 1.9


def ricochet():
    g = {"right": (20.0, 0.0, -30.0), "left": (10.0, 4.0, -30.0)}
    feet = ((0.6, 0.1, 0.0), (0.6, -0.3, 0.0))

    def pose(hips, chest, head, right, left):
        return _body(hips, chest, head, _legs_free(hips, feet[0], feet[1], g), right, left)

    left_low = _hand_at("Left", (-1.0, -0.4, -0.3))
    left_hip = _hand_at("Left", (-0.9, -0.3, 0.3), guess=(20.0, -30.0, 60.0, 0.0))
    barrel_up = (24.0, 8.0, 128.0)
    hip_fire = (62.0, -2.0, 22.0)
    kicked = (90.0, -2.0, 34.0)
    away = (4.0, 55.0, 0.0)  # looking off to the left

    R = RICOCHET_DRAW + RICOCHET_CHARGE
    return [
        (0.0, pose(_hips(0.0, 0.0, -0.1), (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), _right_loose, left_low), CUBIC, OUT_),
        (RICOCHET_PISTOL_IN - 0.02, pose(_hips(-2.0, 0.0, -0.2), (-2.0, 0.0, 0.0), (6.0, 0.0, 0.0), _right_grip, left_low), CUBIC, OUT_),
        (RICOCHET_DRAW, pose(_hips(0.0, -6.0, -0.2), (0.0, -6.0, 0.0), (-4.0, -14.0, 0.0), _right_gun(barrel_up, (0.0, 1.0, 0.0)), left_hip), CUBIC, OUT_),
        (R - 0.08, pose(_hips(-2.0, -10.0, -0.25), (-2.0, -8.0, 0.0), away, _right_gun(hip_fire, AHEAD), left_hip), CUBIC, INOUT),
        (R - 0.01, pose(_hips(-2.0, -10.0, -0.25), (-2.0, -8.0, 0.0), away, _right_gun(hip_fire, AHEAD), left_hip), LINEAR, IN),
        (R + 0.05, pose(_hips(4.0, -10.0, -0.25), (6.0, -8.0, 0.0), (0.0, 58.0, 0.0), _right_gun(kicked, _unit((0.0, 0.7, -0.7))), left_hip), CUBIC, OUT_),
        (R + 0.35, pose(_hips(0.0, -6.0, -0.2), (0.0, -6.0, 0.0), away, _right_gun(barrel_up, (0.0, 1.0, 0.0)), left_hip), CUBIC, INOUT),
        (R + 0.9, pose(_hips(0.0, -6.0, -0.2), (0.0, -6.0, 0.0), (6.0, 30.0, 0.0), _right_gun(barrel_up, (0.0, 1.0, 0.0)), left_hip), CUBIC, INOUT),
        (R + 1.15, pose(_hips(0.0, -6.0, -0.2), (0.0, -6.0, 0.0), (-2.0, -16.0, 8.0), _right_gun(barrel_up, (0.0, 1.0, 0.0)), left_hip), CUBIC, INOUT),
        (RICOCHET_PISTOL_OUT - 0.04, pose(_hips(0.0, -2.0, -0.15), (0.0, -2.0, 0.0), (2.0, 0.0, 0.0), _right_grip, left_low), CUBIC, INOUT),
        (RICOCHET_SECONDS, merge(STAND_UP, mirror({"RightUpperArm": ZERO})), CUBIC, OUT_),
    ]


# Lights Out: the dash, the gun jammed in, the shot.
#   0.0  - 0.2   hand on the grip, sinking
#   0.2  - 0.35  coiled low, drawn (LIGHTS_OUT_PISTOL_IN)
#   0.35 - 0.55  the dash (the simulation moves the body): bent forward, the
#                gun arm driving ahead, the left arm back
#   0.55         jammed in and fired: the arm locked out, then kicked
#   0.6  - 1.3   the follow-through held, holstered (LIGHTS_OUT_PISTOL_OUT)
#   1.3  - 1.6   standing
LIGHTS_OUT_DRAW, LIGHTS_OUT_CHARGE, LIGHTS_OUT_ACT, LIGHTS_OUT_RECOVER = 0.2, 0.15, 0.2, 1.05
LIGHTS_OUT_SECONDS = LIGHTS_OUT_DRAW + LIGHTS_OUT_CHARGE + LIGHTS_OUT_ACT + LIGHTS_OUT_RECOVER
LIGHTS_OUT_PISTOL_IN, LIGHTS_OUT_PISTOL_OUT = 0.15, 1.3


def lights_out():
    g = {"right": (20.0, 0.0, -30.0), "left": (10.0, 4.0, -30.0)}
    stance = ((0.6, 0.1, 0.0), (0.6, -0.3, 0.0))
    low = ((0.65, -0.5, 0.0), (0.6, 0.7, -20.0))
    lunge = ((0.6, -1.0, 0.0), (0.6, 1.0, -30.0))

    def pose(hips, chest, head, feet, right, left):
        return _body(hips, chest, head, _legs_free(hips, feet[0], feet[1], g), right, left)

    left_low = _hand_at("Left", (-0.8, -0.4, -0.9))
    left_back = _hand_at("Left", (-0.9, -0.6, 1.1), guess=(-30.0, -10.0, 20.0, 0.0))
    left_brace = _hand_at("Left", (-0.6, 0.1, -0.6), guess=(60.0, -30.0, 60.0, 0.0))
    coil = (40.0, -2.0, 70.0)
    drive = (80.0, -4.0, 10.0)
    locked = (86.0, -4.0, 2.0)
    kicked = (110.0, -4.0, 24.0)

    D = LIGHTS_OUT_DRAW
    C = D + LIGHTS_OUT_CHARGE
    A = C + LIGHTS_OUT_ACT
    return [
        (0.0, pose(_hips(-2.0, 0.0, -0.1), (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), stance, _right_loose, left_low), CUBIC, OUT_),
        (D, pose(_hips(-14.0, -14.0, -0.5), (-6.0, -4.0, 0.0), (10.0, 14.0, 0.0), low, _right_grip, left_low), CUBIC, OUT_),
        (C - 0.02, pose(_hips(-20.0, -16.0, -0.65), (-10.0, -6.0, 0.0), (16.0, 16.0, 0.0), low, _right_gun(coil, AHEAD), left_brace), CUBIC, INOUT),
        (C + 0.05, pose(_hips(-30.0, -4.0, -0.7), (-14.0, -2.0, 0.0), (22.0, 4.0, 0.0), lunge, _right_gun(drive, AHEAD), left_back), CUBIC, OUT_),
        (A - 0.01, pose(_hips(-26.0, -6.0, -0.7), (-12.0, -4.0, 0.0), (20.0, 6.0, 0.0), lunge, _right_gun(locked, AHEAD), left_back), LINEAR, IN),
        (A + 0.04, pose(_hips(-10.0, -6.0, -0.6), (4.0, -4.0, 0.0), (8.0, 6.0, 0.0), lunge, _right_gun(kicked, _unit((0.0, 0.6, -0.8))), left_back), CUBIC, OUT_),
        (A + 0.35, pose(_hips(-12.0, -6.0, -0.6), (-2.0, -4.0, 0.0), (10.0, 6.0, 0.0), lunge, _right_gun(HELD, AHEAD), left_back), CUBIC, INOUT),
        (LIGHTS_OUT_PISTOL_OUT - 0.04, pose(_hips(-2.0, 0.0, -0.25), (0.0, 0.0, 0.0), (2.0, 0.0, 0.0), stance, _right_grip, left_low), CUBIC, INOUT),
        (LIGHTS_OUT_SECONDS, merge(STAND_UP, mirror({"RightUpperArm": ZERO})), CUBIC, OUT_),
    ]


# The ranged Wild West set (2026-12-02). Tables.Brands BuzzardCircle,
# HotIron, BlackGold and TelegraphLine must match these timings.

def _west_pose(feet):
    g = {"right": (20.0, 0.0, -30.0), "left": (10.0, 4.0, -30.0)}

    def pose(hips, chest, head, right, left):
        return _body(hips, chest, head, _legs_free(hips, feet[0], feet[1], g), right, left)

    return pose


def _stand():
    return merge(STAND_UP, mirror({"RightUpperArm": ZERO}))


# Buzzard Circle: the shot that calls the buzzards.
#   0.0  - 0.25  drawn (BUZZARD_PISTOL_IN) and raised high over the spot,
#                the left hand on the hat brim, looking up
#   0.5          the shot into the sky over the spot; kicked
#   0.8  - 0.95  the gun brought down to point at the spot, the head still
#                tipped up at the gathering birds
#   1.15         holstered (BUZZARD_PISTOL_OUT); 1.4 standing
BUZZARD_DRAW, BUZZARD_CHARGE, BUZZARD_ACT, BUZZARD_RECOVER = 0.25, 0.25, 0.3, 0.6
BUZZARD_SECONDS = BUZZARD_DRAW + BUZZARD_CHARGE + BUZZARD_ACT + BUZZARD_RECOVER
BUZZARD_PISTOL_IN, BUZZARD_PISTOL_OUT = 0.1, 1.15


def buzzard_circle():
    pose = _west_pose(((0.6, 0.1, 0.0), (0.6, -0.3, 0.0)))
    left_low = _hand_at("Left", (-1.0, -0.4, -0.3))
    brim = _hand_at("Left", HAT_BRIM, P(rx=-20), guess=(140.0, -30.0, 130.0, 0.0))
    raised = (140.0, 4.0, 8.0)
    kicked = (158.0, 6.0, 18.0)
    up_ahead = _unit((0.0, 0.77, -0.64))
    pointing = (80.0, -4.0, 12.0)
    at_spot = _unit((0.0, -0.3, -0.95))

    R = BUZZARD_DRAW + BUZZARD_CHARGE
    return [
        (0.0, pose(_hips(0.0, 0.0, -0.1), (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), _right_loose, left_low), CUBIC, OUT_),
        (BUZZARD_PISTOL_IN - 0.02, pose(_hips(-2.0, 0.0, -0.2), (-2.0, 0.0, 0.0), (4.0, 0.0, 0.0), _right_grip, left_low), CUBIC, OUT_),
        (BUZZARD_DRAW, pose(_hips(2.0, -4.0, -0.2), (6.0, -4.0, 0.0), (-20.0, 0.0, 0.0), _right_gun(raised, up_ahead), brim), CUBIC, OUT_),
        (R - 0.01, pose(_hips(3.0, -4.0, -0.22), (8.0, -4.0, 0.0), (-24.0, 0.0, 0.0), _right_gun(raised, up_ahead), brim), CUBIC, INOUT),
        (R + 0.04, pose(_hips(5.0, -4.0, -0.2), (12.0, -4.0, 0.0), (-28.0, 0.0, 0.0), _right_gun(kicked, _unit((0.0, 0.95, -0.3))), brim), CUBIC, OUT_),
        (R + 0.3, pose(_hips(-2.0, -6.0, -0.25), (-2.0, -6.0, 0.0), (-14.0, 4.0, 0.0), _right_gun(pointing, at_spot), left_low), CUBIC, INOUT),
        (R + 0.45, pose(_hips(-2.0, -6.0, -0.25), (-2.0, -6.0, 0.0), (-18.0, -6.0, 0.0), _right_gun(pointing, at_spot), left_low), CUBIC, INOUT),
        (BUZZARD_PISTOL_OUT - 0.04, pose(_hips(0.0, -2.0, -0.15), (0.0, -2.0, 0.0), (-10.0, 0.0, 0.0), _right_grip, left_low), CUBIC, INOUT),
        (BUZZARD_SECONDS, _stand(), CUBIC, OUT_),
    ]


# Hot Iron: the shot at the sky, then the iron called down like a gavel.
#   0.0  - 0.25  drawn (HOT_IRON_PISTOL_IN), feet wide, thrust straight up
#   0.25 - 0.55  coiled, the left arm out pointing at the spot
#   0.55         the shot; thrown back past vertical
#   0.75         gathered overhead again
#   1.15         brought down hard at the spot as the iron lands (dropAt)
#   1.38         holstered (HOT_IRON_PISTOL_OUT); 1.5 standing
HOT_IRON_DRAW, HOT_IRON_CHARGE, HOT_IRON_ACT, HOT_IRON_RECOVER = 0.25, 0.3, 0.35, 0.6
HOT_IRON_SECONDS = HOT_IRON_DRAW + HOT_IRON_CHARGE + HOT_IRON_ACT + HOT_IRON_RECOVER
HOT_IRON_PISTOL_IN, HOT_IRON_PISTOL_OUT = 0.12, 1.38
HOT_IRON_DROP_AT = 0.6


def hot_iron():
    pose = _west_pose(((0.75, 0.15, 0.0), (0.75, -0.35, 0.0)))
    left_low = _hand_at("Left", (-1.0, -0.4, -0.3))

    def left_point(pelvis, chest):
        return gun_arm("Left", whole_chest(pelvis, chest), (86.0, -6.0, 6.0), AHEAD)

    high = (178.0, 6.0, 8.0)
    coiled = (175.0, 6.0, 12.0)
    thrown = (196.0, 8.0, 22.0)
    gathered = (165.0, 4.0, 10.0)
    gavel = (70.0, -4.0, 10.0)
    at_spot = _unit((0.0, -0.5, -0.87))

    R = HOT_IRON_DRAW + HOT_IRON_CHARGE
    S = R + HOT_IRON_DROP_AT
    return [
        (0.0, pose(_hips(0.0, 0.0, -0.1), (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), _right_loose, left_low), CUBIC, OUT_),
        (HOT_IRON_PISTOL_IN - 0.02, pose(_hips(-2.0, 0.0, -0.25), (-2.0, 0.0, 0.0), (4.0, 0.0, 0.0), _right_grip, left_low), CUBIC, OUT_),
        (HOT_IRON_DRAW, pose(_hips(2.0, -6.0, -0.3), (4.0, -6.0, 0.0), (-18.0, 4.0, 0.0), _right_gun(high, SKYWARD), left_low), CUBIC, OUT_),
        (R - 0.01, pose(_hips(-4.0, -10.0, -0.35), (-6.0, -10.0, 2.0), (-24.0, 6.0, 0.0), _right_gun(coiled, SKYWARD), left_point), CUBIC, INOUT),
        (R + 0.04, pose(_hips(6.0, -4.0, -0.3), (12.0, -4.0, -2.0), (-30.0, 4.0, 0.0), _right_gun(thrown, _unit((0.0, 0.85, 0.5))), left_point), CUBIC, OUT_),
        (R + 0.2, pose(_hips(2.0, -6.0, -0.3), (4.0, -6.0, 0.0), (-16.0, 4.0, 0.0), _right_gun(gathered, _unit((0.0, 0.9, -0.4))), left_point), CUBIC, INOUT),
        (round(S - 0.12, 3), pose(_hips(4.0, -6.0, -0.32), (8.0, -6.0, 0.0), (-10.0, 4.0, 0.0), _right_gun(high, SKYWARD), left_low), CUBIC, IN),
        (round(S - 0.01, 3), pose(_hips(-10.0, -6.0, -0.45), (-10.0, -6.0, 0.0), (10.0, 4.0, 0.0), _right_gun(gavel, at_spot), left_low), LINEAR, IN),
        (round(S + 0.06, 3), pose(_hips(-12.0, -6.0, -0.5), (-12.0, -6.0, 0.0), (12.0, 4.0, 0.0), _right_gun(gavel, at_spot), left_low), CUBIC, OUT_),
        (HOT_IRON_PISTOL_OUT - 0.04, pose(_hips(-2.0, -2.0, -0.25), (0.0, -2.0, 0.0), (4.0, 0.0, 0.0), _right_grip, left_low), CUBIC, INOUT),
        (HOT_IRON_SECONDS, _stand(), CUBIC, OUT_),
    ]


# Black Gold: the strike and the light.
#   0.0  - 0.4   drawn (BLACK_GOLD_PISTOL_IN), aimed at the dirt
#   0.4          the first shot; kicked
#   0.7  - 1.4   stepped back, the gun low, the left hand at the hat brim
#                against the oil rain, looking up at the gusher
#   1.4  - 1.7   a slow, steady aim at it
#   1.7          the second shot (igniteAt); kicked
#   1.85 - 2.0   the barrel up by the face, looking away from the fire,
#                holstered (BLACK_GOLD_PISTOL_OUT); 2.25 standing
BLACK_GOLD_DRAW, BLACK_GOLD_CHARGE, BLACK_GOLD_ACT, BLACK_GOLD_RECOVER = 0.2, 0.2, 1.25, 0.6
BLACK_GOLD_SECONDS = BLACK_GOLD_DRAW + BLACK_GOLD_CHARGE + BLACK_GOLD_ACT + BLACK_GOLD_RECOVER
BLACK_GOLD_PISTOL_IN, BLACK_GOLD_PISTOL_OUT = 0.1, 2.0
BLACK_GOLD_IGNITE_AT = 1.3


def black_gold():
    pose = _west_pose(((0.6, 0.1, 0.0), (0.6, -0.3, 0.0)))
    left_low = _hand_at("Left", (-1.0, -0.4, -0.3))
    left_hip = _hand_at("Left", (-0.9, -0.3, 0.3), guess=(20.0, -30.0, 60.0, 0.0))
    brim = _hand_at("Left", HAT_BRIM, P(rx=-20), guess=(140.0, -30.0, 130.0, 0.0))
    at_dirt = (66.0, -4.0, 14.0)
    dirt = _unit((0.0, -0.22, -0.97))
    kicked = (86.0, -4.0, 26.0)
    low = (24.0, -2.0, 12.0)
    aimed = (86.0, -4.0, 6.0)
    level = _unit((0.0, 0.12, -0.99))
    kicked_hard = (104.0, -4.0, 30.0)
    barrel_up = (24.0, 8.0, 128.0)

    R = BLACK_GOLD_DRAW + BLACK_GOLD_CHARGE
    L = R + BLACK_GOLD_IGNITE_AT
    return [
        (0.0, pose(_hips(0.0, 0.0, -0.1), (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), _right_loose, left_low), CUBIC, OUT_),
        (BLACK_GOLD_PISTOL_IN - 0.02, pose(_hips(-2.0, 0.0, -0.2), (-2.0, 0.0, 0.0), (6.0, 0.0, 0.0), _right_grip, left_low), CUBIC, OUT_),
        (BLACK_GOLD_DRAW, pose(_hips(-4.0, -6.0, -0.25), (-4.0, -6.0, 0.0), (10.0, 4.0, 0.0), _right_gun(at_dirt, dirt), left_hip), CUBIC, OUT_),
        (R - 0.01, pose(_hips(-4.0, -6.0, -0.26), (-4.0, -6.0, 0.0), (10.0, 4.0, 0.0), _right_gun(at_dirt, dirt), left_hip), LINEAR, IN),
        (R + 0.04, pose(_hips(2.0, -6.0, -0.25), (4.0, -6.0, 0.0), (4.0, 4.0, 0.0), _right_gun(kicked, _unit((0.0, 0.5, -0.86))), left_hip), CUBIC, OUT_),
        (R + 0.3, pose(_hips(6.0, -2.0, -0.2), (8.0, -2.0, 0.0), (-16.0, 0.0, 0.0), _right_gun(low, _unit((0.0, -0.6, -0.8))), brim), CUBIC, INOUT),
        (R + 0.75, pose(_hips(5.0, -2.0, -0.2), (6.0, -2.0, 0.0), (-20.0, -4.0, 0.0), _right_gun(low, _unit((0.0, -0.6, -0.8))), brim), CUBIC, INOUT),
        (R + 1.0, pose(_hips(-2.0, -8.0, -0.25), (-2.0, -8.0, 0.0), (-4.0, 6.0, 0.0), _right_gun(aimed, level), left_hip), CUBIC, INOUT),
        (round(L - 0.01, 3), pose(_hips(-3.0, -10.0, -0.26), (-3.0, -10.0, 0.0), (-4.0, 8.0, 0.0), _right_gun(aimed, level), left_hip), LINEAR, IN),
        (round(L + 0.04, 3), pose(_hips(3.0, -10.0, -0.25), (6.0, -10.0, 0.0), (-8.0, 8.0, 0.0), _right_gun(kicked_hard, _unit((0.0, 0.7, -0.7))), left_hip), CUBIC, OUT_),
        (round(L + 0.15, 3), pose(_hips(0.0, -4.0, -0.2), (0.0, -2.0, 0.0), (2.0, 40.0, 0.0), _right_gun(barrel_up, (0.0, 1.0, 0.0)), left_hip), CUBIC, OUT_),
        (BLACK_GOLD_PISTOL_OUT - 0.04, pose(_hips(0.0, -2.0, -0.15), (0.0, 0.0, 0.0), (4.0, 30.0, 0.0), _right_grip, left_low), CUBIC, INOUT),
        (BLACK_GOLD_SECONDS, _stand(), CUBIC, OUT_),
    ]


# Telegraph Line: a pole shot in to each side, then the line keyed.
#   0.0  - 0.45  drawn (TELEGRAPH_PISTOL_IN), aimed left of the spot
#   0.45         the first pole's shot; kicked
#   0.62         swung right of the spot; 0.65 the second shot (poleGap)
#   0.8  - 1.1   the barrel up by the face, the left hand out low tapping
#                the key: dot, dot, dash
#   1.3          holstered (TELEGRAPH_PISTOL_OUT); 1.55 standing
TELEGRAPH_DRAW, TELEGRAPH_CHARGE, TELEGRAPH_ACT, TELEGRAPH_RECOVER = 0.2, 0.25, 0.5, 0.6
TELEGRAPH_SECONDS = TELEGRAPH_DRAW + TELEGRAPH_CHARGE + TELEGRAPH_ACT + TELEGRAPH_RECOVER
TELEGRAPH_PISTOL_IN, TELEGRAPH_PISTOL_OUT = 0.1, 1.3
TELEGRAPH_POLE_GAP = 0.2


def telegraph_line():
    pose = _west_pose(((0.65, 0.1, 0.0), (0.65, -0.3, 0.0)))
    left_low = _hand_at("Left", (-1.0, -0.4, -0.3))
    left_hip = _hand_at("Left", (-0.9, -0.3, 0.3), guess=(20.0, -30.0, 60.0, 0.0))
    key_up = _hand_at("Left", (-0.25, -0.1, -0.8), P(rx=-10), guess=(60.0, -20.0, 60.0, 0.0))
    key_down = _hand_at("Left", (-0.25, -0.24, -0.8), P(rx=20), guess=(60.0, -20.0, 60.0, 0.0))
    level = _unit((0.0, -0.1, -0.99))
    kicked = (102.0, -4.0, 24.0)
    barrel_up = (24.0, 8.0, 128.0)

    R = TELEGRAPH_DRAW + TELEGRAPH_CHARGE
    B = R + TELEGRAPH_POLE_GAP
    left_aim = _yaw(level, 18.0)
    right_aim = _yaw(level, -18.0)
    keys = [
        (0.0, pose(_hips(0.0, 0.0, -0.1), (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), _right_loose, left_low), CUBIC, OUT_),
        (TELEGRAPH_PISTOL_IN - 0.02, pose(_hips(-2.0, 0.0, -0.2), (-2.0, 0.0, 0.0), (4.0, 0.0, 0.0), _right_grip, left_low), CUBIC, OUT_),
        (TELEGRAPH_DRAW, pose(_hips(-2.0, 8.0, -0.25), (-2.0, 8.0, 0.0), (2.0, 10.0, 0.0), _right_gun(HELD, left_aim), left_hip), CUBIC, OUT_),
        (R - 0.01, pose(_hips(-2.0, 10.0, -0.25), (-2.0, 10.0, 0.0), (2.0, 12.0, 0.0), _right_gun(HELD, left_aim), left_hip), LINEAR, IN),
        (R + 0.04, pose(_hips(2.0, 10.0, -0.25), (4.0, 10.0, 0.0), (-2.0, 12.0, 0.0), _right_gun(kicked, _unit((left_aim[0], 0.6, left_aim[2]))), left_hip), CUBIC, OUT_),
        (round(B - 0.03, 3), pose(_hips(-2.0, -10.0, -0.25), (-2.0, -10.0, 0.0), (2.0, -12.0, 0.0), _right_gun(HELD, right_aim), left_hip), CUBIC, INOUT),
        (round(B - 0.005, 3), pose(_hips(-2.0, -10.0, -0.25), (-2.0, -10.0, 0.0), (2.0, -12.0, 0.0), _right_gun(HELD, right_aim), left_hip), LINEAR, IN),
        (round(B + 0.04, 3), pose(_hips(2.0, -10.0, -0.25), (4.0, -10.0, 0.0), (-2.0, -12.0, 0.0), _right_gun(kicked, _unit((right_aim[0], 0.6, right_aim[2]))), left_hip), CUBIC, OUT_),
    ]
    # the key: dot, dot, dash
    t = B + 0.15
    for down, hold in ((True, 0.05), (False, 0.05), (True, 0.05), (False, 0.05), (True, 0.14), (False, 0.05)):
        hand = key_down if down else key_up
        keys.append((round(t, 3), pose(_hips(-2.0, -2.0, -0.22), (-4.0, -2.0, 0.0), (10.0, 0.0, 0.0),
                                       _right_gun(barrel_up, (0.0, 1.0, 0.0)), hand), LINEAR if down else CUBIC, IN if down else OUT_))
        t += hold
    keys += [
        (TELEGRAPH_PISTOL_OUT - 0.04, pose(_hips(0.0, -2.0, -0.15), (0.0, 0.0, 0.0), (4.0, 0.0, 0.0), _right_grip, left_low), CUBIC, INOUT),
        (TELEGRAPH_SECONDS, _stand(), CUBIC, OUT_),
    ]
    return keys


# Iron Deputy: the tripod pulled off the back over the right shoulder with
# both hands, swung over and slammed down ahead, then the hat tipped to it.
#   0.0 - 0.3  both hands over the right shoulder
#   0.3 - 0.6  swung overhead and slammed down (it lands at 0.6)
#   0.6 - 0.8  held low on the slam
#   0.8 - 1.2  standing, a touch of the hat brim
IRON_DEPUTY_DRAW, IRON_DEPUTY_CHARGE, IRON_DEPUTY_ACT, IRON_DEPUTY_RECOVER = 0.3, 0.3, 0.2, 0.4
IRON_DEPUTY_SECONDS = IRON_DEPUTY_DRAW + IRON_DEPUTY_CHARGE + IRON_DEPUTY_ACT + IRON_DEPUTY_RECOVER


def iron_deputy():
    g = {"right": (20.0, 0.0, -30.0), "left": (10.0, 4.0, -30.0)}
    wide = ((0.75, 0.2, 0.0), (0.75, -0.25, 0.0))

    def pose(hips, chest, head, right, left):
        legs = _legs_free(hips, wide[0], wide[1], g)
        return _body(hips, chest, head, legs, right, left)

    r_shoulder = _hand_at("Right", (0.55, 1.35, 0.45), guess=(150.0, 30.0, 120.0, 0.0))
    l_shoulder = _hand_at("Left", (0.15, 1.4, 0.3), guess=(150.0, -40.0, 120.0, 0.0))
    r_over = _hand_at("Right", (0.25, 2.3, -0.6), guess=(170.0, 10.0, 30.0, 0.0))
    l_over = _hand_at("Left", (-0.25, 2.3, -0.6), guess=(170.0, -10.0, 30.0, 0.0))
    r_slam = _hand_at("Right", (0.3, -1.4, -1.9), guess=(70.0, 0.0, 10.0, 0.0))
    l_slam = _hand_at("Left", (-0.3, -1.4, -1.9), guess=(70.0, 0.0, 10.0, 0.0))
    brim = _hand_at("Left", HAT_BRIM, P(rx=-20), guess=(140.0, -30.0, 130.0, 0.0))
    left_low = _hand_at("Left", (-1.0, -0.4, -0.3))

    D, C, A = IRON_DEPUTY_DRAW, IRON_DEPUTY_DRAW + IRON_DEPUTY_CHARGE, IRON_DEPUTY_DRAW + IRON_DEPUTY_CHARGE + IRON_DEPUTY_ACT
    return [
        (0.0, pose(_hips(0.0, 0.0, -0.1), (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), _right_loose, left_low), CUBIC, OUT_),
        (D, pose(_hips(4.0, 16.0, -0.35), (6.0, 14.0, 0.0), (0.0, -10.0, 0.0), r_shoulder, l_shoulder), CUBIC, OUT_),
        (D + 0.14, pose(_hips(8.0, 4.0, -0.3), (8.0, 2.0, 0.0), (10.0, 0.0, 0.0), r_over, l_over), CUBIC, IN),
        (C, pose(_hips(-28.0, 0.0, -1.0), (-24.0, 0.0, 0.0), (20.0, 0.0, 0.0), r_slam, l_slam), CUBIC, OUT_),
        (A, pose(_hips(-26.0, 0.0, -0.95), (-22.0, 0.0, 0.0), (22.0, 0.0, 0.0), r_slam, l_slam), CUBIC, INOUT),
        (A + 0.22, pose(_hips(-2.0, 0.0, -0.2), (0.0, 0.0, 0.0), (-8.0, 0.0, 0.0), _right_loose, brim), CUBIC, OUT_),
        (IRON_DEPUTY_SECONDS, merge(STAND_UP, mirror({"RightUpperArm": ZERO})), CUBIC, OUT_),
    ]


# Powder Keg: set down, kicked away, then drawn on and shot.
#   0.0  - 0.3   bent over, both hands setting the keg down at the feet
#   0.3  - 0.55  the right leg drawn back, arms out for balance
#   0.55 - 0.8   the kick and the foot back down
#   0.8  - 1.4   hand on the grip, drawn (POWDER_KEG_PISTOL_IN), aimed low
#                down the street at the keg
#   1.4          the shot; the blast throws the body back, the left forearm
#                up over the face
#   1.5  - 2.0   holstered (POWDER_KEG_PISTOL_OUT), standing
POWDER_KEG_DRAW, POWDER_KEG_CHARGE, POWDER_KEG_ACT, POWDER_KEG_RECOVER = 0.3, 0.25, 0.95, 0.5
POWDER_KEG_SECONDS = POWDER_KEG_DRAW + POWDER_KEG_CHARGE + POWDER_KEG_ACT + POWDER_KEG_RECOVER
POWDER_KEG_PISTOL_IN, POWDER_KEG_PISTOL_OUT, POWDER_KEG_SHOT = 1.0, 1.85, 1.4


def powder_keg():
    g = {"right": (20.0, 0.0, -30.0), "left": (10.0, 4.0, -30.0)}
    feet = ((0.6, 0.15, 0.0), (0.6, -0.3, 0.0))

    def pose(hips, chest, head, right, left, kick=None, guess=(70.0, 0.0, -10.0), foot=ZERO):
        legs = _legs_free(hips, feet[0], feet[1], g, kick, guess, foot)
        return _body(hips, chest, head, legs, right, left)

    r_set = _hand_at("Right", (0.4, -1.5, -1.3), guess=(60.0, 0.0, 20.0, 0.0))
    l_set = _hand_at("Left", (-0.4, -1.5, -1.3), guess=(60.0, 0.0, 20.0, 0.0))
    r_bal = _hand_at("Right", (1.6, 0.2, 0.2), guess=(90.0, 80.0, 10.0, 0.0))
    l_bal = _hand_at("Left", (-1.4, 0.3, -0.5), guess=(90.0, -70.0, 10.0, 0.0))
    r_swing = _hand_at("Right", (1.2, -0.1, 0.8))
    l_swing = _hand_at("Left", (-1.1, 0.5, -0.9), guess=(90.0, -40.0, 20.0, 0.0))
    l_wide = _hand_at("Left", (-1.5, 0.1, -0.4), guess=(90.0, -70.0, 10.0, 0.0))
    shield = _hand_at("Left", (-0.15, 1.45, -0.85), P(rx=-10), guess=(130.0, -20.0, 140.0, 0.0))
    left_low = _hand_at("Left", (-1.0, -0.4, -0.3))
    to_keg = _unit((-0.97, -2.95, -22.0))
    kicked_up = _unit((0.0, 0.7, -0.7))

    D, C, A = POWDER_KEG_DRAW, POWDER_KEG_DRAW + POWDER_KEG_CHARGE, POWDER_KEG_DRAW + POWDER_KEG_CHARGE + POWDER_KEG_ACT
    return [
        (0.0, pose(_hips(0.0, 0.0, -0.1), (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), _right_loose, left_low), CUBIC, OUT_),
        (D - 0.05, pose(_hips(-22.0, 0.0, -0.6), (-20.0, 0.0, 0.0), (20.0, 0.0, 0.0), r_set, l_set), CUBIC, OUT_),
        (C - 0.03, pose(_hips(-6.0, 0.0, -0.3), (-4.0, 0.0, 0.0), (4.0, 0.0, 0.0), r_bal, l_bal,
                        (0.5, -2.3, 1.2), (-40.0, 0.0, -70.0), P(rx=20)), CUBIC, INOUT),
        (C + 0.06, pose(_hips(12.0, 0.0, -0.25), (6.0, 0.0, 0.0), (-6.0, 0.0, 0.0), r_swing, l_swing,
                        (0.5, -1.75, -1.6), (75.0, 0.0, -10.0), P(rx=-25)), CUBIC, OUT_),
        (C + 0.25, pose(_hips(0.0, -8.0, -0.25), (0.0, -6.0, 0.0), (0.0, 0.0, 0.0), _right_loose, left_low), CUBIC, INOUT),
        (POWDER_KEG_PISTOL_IN - 0.06, pose(_hips(0.0, -12.0, -0.3), (0.0, -8.0, 0.0), (0.0, 0.0, 0.0), _right_grip, left_low), CUBIC, INOUT),
        (POWDER_KEG_PISTOL_IN + 0.1, pose(_hips(-2.0, -12.0, -0.35), (-4.0, -10.0, 0.0), (-6.0, 6.0, 0.0), _right_gun(HELD, to_keg), l_wide), CUBIC, OUT_),
        (POWDER_KEG_SHOT - 0.02, pose(_hips(-2.0, -12.0, -0.35), (-4.0, -10.0, 0.0), (-6.0, 6.0, 0.0), _right_gun(HELD, to_keg), l_wide), LINEAR, IN),
        (POWDER_KEG_SHOT + 0.05, pose(_hips(10.0, -12.0, -0.35), (10.0, -10.0, 0.0), (-10.0, 6.0, 0.0), _right_gun(THROWN, kicked_up), shield), CUBIC, OUT_),
        (A + 0.1, pose(_hips(8.0, -10.0, -0.3), (8.0, -8.0, 0.0), (-8.0, 4.0, 0.0), _right_gun(THROWN, kicked_up), shield), CUBIC, INOUT),
        (POWDER_KEG_PISTOL_OUT - 0.05, pose(_hips(0.0, -4.0, -0.15), (0.0, -4.0, 0.0), (0.0, 0.0, 0.0), _right_grip, left_low), CUBIC, INOUT),
        (POWDER_KEG_SECONDS, merge(STAND_UP, mirror({"RightUpperArm": ZERO})), CUBIC, OUT_),
    ]


def grip_lua(pose=None):
    """The GRIP pose as Lua, for Config.Equip.gripPose."""
    pose = pose or grip_pose()
    rows = []
    for joint in ("UpperTorso", "RightUpperArm", "RightLowerArm", "RightHand",
                  "LeftUpperArm", "LeftLowerArm", "LeftHand"):
        rx, ry, rz = pose[joint][:3]
        rows.append(f"\t\t{joint} = {{ {rx:.3f}, {ry:.3f}, {rz:.3f} }},")
    return "\n".join(rows)


# name, keys, loop, priority, joints (None = whole body)
def ride_sit():
    """In the saddle (2026-12-01, horses): thighs swung out over the horse's
    barrel, shins hanging outside it to the stirrups, heels down, both hands
    low in front of the withers holding the reins. A slow two-key loop so the
    rider breathes; the horse's gait carries the rest. The SeatWeld puts the
    hip joints on the saddle's seat (root 1 stud above), so LowerTorso keeps
    its height. Targets in root space from HorseMesh: the stirrup treads sit
    at horse y 3.57 (R15 legs reach no lower round a real-sized barrel), out
    at x 1.25; the reins are held over the withers, horse (0.3, 6.0, -1.45)."""
    ankle = (1.25, -2.69, 0.25)
    wrist = (0.3, -0.45, -0.9)
    chest = (-3.0, 0.0, 0.0)
    right_leg = leg_to("Right", NEUTRAL, ankle, -6.0, (20.0, 30.0, -40.0), foot=P(rx=12))
    left_leg = leg_to("Left", NEUTRAL, (-ankle[0], ankle[1], ankle[2]), -6.0, (20.0, 30.0, -40.0), foot=P(rx=12))
    right_arm = arm_to("Right", NEUTRAL, chest, wrist, (40.0, 10.0, 60.0, 0.0), hand=P(rx=-8))
    left_arm = arm_to("Left", NEUTRAL, chest, (-wrist[0], wrist[1], wrist[2]), (40.0, 10.0, 60.0, 0.0), hand=P(rx=-8))
    base = merge(right_leg, left_leg, right_arm, left_arm, {"UpperTorso": P(rx=chest[0]), "Head": P(rx=3)})
    breathe = merge(base, {"UpperTorso": P(rx=chest[0] - 1.5), "Head": P(rx=4.5)})
    return [(0.0, base, CUBIC, INOUT), (1.6, breathe, CUBIC, INOUT), (3.2, base, CUBIC, INOUT)]


CLIPS = [
    ("RideSit", ride_sit(), True, MOVEMENT, None),
    ("AnimeIdle", idle_anime(), True, IDLE, None),
    ("AnimeWalk", walk_anime(), True, MOVEMENT, None),
    ("AnimeSprint", run_anime_guns(), True, MOVEMENT, None),
    ("AnimeJump", jump_anime(), True, MOVEMENT, None),
    ("AnimeFall", fall_anime(), True, MOVEMENT, None),
    ("AnimeLand", land_anime(), False, ACTION, None),
    ("CrouchIdle", crouch_idle(), True, IDLE, None),
    ("CrouchWalk", crouch_walk(), True, MOVEMENT, None),
    ("Slide", slide(), True, ACTION, None),
    ("TwoGunAim", two_gun_aim(), True, ACTION2, TWO_GUN_AIM_JOINTS),
    ("DoubleShot", double_shot(), False, ACTION3, TWO_GUN_FIRE_JOINTS),
    ("GunSpin", gun_spin(), False, ACTION2, SPIN_JOINTS),
    ("DrawGuns", draw_guns(), False, ACTION2, EQUIP_JOINTS),
    ("HolsterGuns", holster_guns(), False, ACTION2, EQUIP_JOINTS),
    ("DrawPistol", draw_pistol(), False, ACTION2, PISTOL_JOINTS),
    ("HolsterPistol", holster_pistol(), False, ACTION2, PISTOL_JOINTS),
    ("GunslingerRun", run_pistol(), True, MOVEMENT, None),
    ("PistolIdle", idle_pistol(), True, IDLE, None),
    ("HitFlinch", hit_flinch(), False, ACTION, None),
    ("GunslingerIdle", idle_gunslinger(), True, IDLE, None),
    ("DuelAim", duel_aim(False), True, ACTION2, ONE_GUN_JOINTS),
    ("DuelAimStand", duel_aim(True), True, ACTION2, None),
    ("DuelShot", duel_shot(False), False, ACTION3, ONE_GUN_JOINTS),
    ("DuelShotStand", duel_shot(True), False, ACTION3, ONE_GUN_JOINTS),
    ("PowerRun", run_power(), True, MOVEMENT, None),
    ("SlidePistol", slide(SLIDE_ARM_FOLDED), True, ACTION, None),
    ("SlideAimForward", slide_aim_forward(), True, ACTION, None),
    ("SlideAimLeft", slide_aim_side(True), True, ACTION, None),
    ("SlideAimRight", slide_aim_side(False), True, ACTION, None),
    ("SlideAimBack", slide_aim_back(), True, ACTION, None),
    ("PistolSprint", run_pistol_back(), True, MOVEMENT, None),
    ("ReloadPistol", reload_pistol(), False, ACTION2, RELOAD_JOINTS),
    ("BurstFire", burst_fire(), False, ACTION2, BURST_JOINTS),
    ("DustDevilRise", dust_devil_rise(), True, ACTION4, None),
    ("DustDevilSpin", dust_devil_spin(), True, ACTION4, None),
    ("DeadeyeShot", deadeye_shot(), False, ACTION4, None),
    ("HailstormShot", hailstorm_shot(), False, ACTION4, None),
    ("GhostTrainShot", ghost_train_shot(), False, ACTION4, None),
    ("RoundupThrow", roundup_throw(), False, ACTION4, None),
    ("DeadMansHand", dead_mans_hand(), False, ACTION4, None),
    ("SheriffStarThrow", sheriff_star_throw(), False, ACTION4, None),
    ("FlashDraw", flash_draw(), False, ACTION4, None),
    ("GunKata", gun_kata(), False, ACTION4, None),
    ("CurtainCall", curtain_call(), False, ACTION4, None),
    ("CollateralDamage", collateral_damage(), False, ACTION4, None),
    ("HighNoon", high_noon(), False, ACTION4, None),
    ("InkBrand", ink_brand(), False, ACTION4, None),
    ("Ricochet", ricochet(), False, ACTION4, None),
    ("LightsOut", lights_out(), False, ACTION4, None),
    ("BuzzardCircle", buzzard_circle(), False, ACTION4, None),
    ("HotIron", hot_iron(), False, ACTION4, None),
    ("BlackGold", black_gold(), False, ACTION4, None),
    ("TelegraphLine", telegraph_line(), False, ACTION4, None),
    ("IronDeputy", iron_deputy(), False, ACTION4, None),
    ("PowderKeg", powder_keg(), False, ACTION4, None),
    ("StrafeForward", strafe_forward(), True, MOVEMENT, None),
    ("StrafeRight", strafe_right(), True, MOVEMENT, None),
    ("StrafeLeft", mirrored(strafe_right()), True, MOVEMENT, None),
    ("StrafeForwardRight", strafe_forward_right(), True, MOVEMENT, None),
    ("StrafeForwardLeft", mirrored(strafe_forward_right()), True, MOVEMENT, None),
    ("OneGunAim", one_gun_aim(), True, ACTION2, ONE_GUN_JOINTS),
    ("OneGunShot", one_gun_shot(), False, ACTION3, ONE_GUN_JOINTS),
    ("WalkCowboy", walk_cowboy(), True, MOVEMENT, None),
    ("RunAnime", run_anime(), True, MOVEMENT, None),
    ("Aim", aim(), True, ACTION2, AIM_JOINTS),
    ("Fire", fire(), False, ACTION3, FIRE_JOINTS),
    ("Roll", lunge_roll(), False, ACTION, None),
    ("Idle", idle(), True, IDLE, None),
    ("Walk", walk(), True, MOVEMENT, None),
    ("Run", run(), True, MOVEMENT, None),
    ("Jump", jump(), True, MOVEMENT, None),
    ("Fall", fall(), True, MOVEMENT, None),
    ("Land", land(), False, ACTION, None),
    ("DashForward", dash_forward(), False, ACTION, None),
    ("DashBack", dash_back(), False, ACTION, None),
    ("DashRight", dash(dash_right_poses()), False, ACTION, None),
    ("DashLeft", dash(mirror(dash_right_poses())), False, ACTION, None),
]


def lua_table():
    """The same clips as one compact Lua table, for building them inside Studio
    (preview without a Rojo restart). Only non-zero joint values are kept."""
    def num(v):
        s = f"{v:.3f}".rstrip("0").rstrip(".")
        return "0" if s in ("-0", "") else s

    wanted = [a for a in sys.argv[1:] if not a.startswith("--")]
    parts = ["{"]
    for name, keys, loop, priority, only in CLIPS:
        if wanted and name not in wanted:
            continue
        ks = []
        for time, poses, style, direction in keys:
            joints = []
            for joint in JOINTS:
                value = poses.get(joint, ZERO)
                if any(abs(v) > 1e-6 for v in value):
                    joints.append(f"{joint}={{{','.join(num(v) for v in value)}}}")
            ks.append(f"{{{num(time)},{style},{direction},{{{','.join(joints)}}}}}")
        mask = "nil" if only is None else "{" + ",".join(f"{j}=true" for j in sorted(only)) + "}"
        parts.append(f"{name}={{loop={'true' if loop else 'false'},priority={priority},only={mask},"
                     f"keys={{{','.join(ks)}}}}},")
    parts.append("}")
    return "".join(parts)


if __name__ == "__main__":
    if "--lua" in sys.argv:
        print(lua_table())
        sys.exit(0)
    if "--grip" in sys.argv:
        print(grip_lua())
        sys.exit(0)
    if "--grip1" in sys.argv:  # the one-pistol grip; the left side is its mirror, for the left holster
        right = pistol_grip_pose()
        print(grip_lua(merge(right, {k: v for k, v in mirror(right).items() if k != "UpperTorso"})))
        sys.exit(0)
    # Clip names on the command line write only those clips.
    wanted = [a for a in sys.argv[1:] if not a.startswith("--")]
    for name, keys, loop, priority, only in CLIPS:
        if wanted and name not in wanted:
            continue
        n = write_clip(name, keys, loop, priority, only)
        print(f"{name}: {n} keyframes, loop={loop}")
    sys.exit(0)
