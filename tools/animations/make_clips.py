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


# Hip height (LowerTorso y, studs) for each Roll keyframe, measured in Studio so
# the lowest point of the body touches the ground at every key. Re-measure if
# the roll poses below change; with the list empty the hips stay at 0.
# With these the body stays within 0.25 studs of the ground for the whole clip.
ROLL_GROUND_Y = [0.04, -0.05, 0.52, -0.06, -0.44, -1.13, -1.30, -1.31, -0.53, -0.74, -0.18, -0.01]


def roll():
    """Forward shoulder roll: a dive that leads with the right shoulder, a tight
    tucked roll diagonally across the back (right shoulder to left hip) with
    the head tucked to the left, up onto one knee, then stand.

    The whole body turns once around the hips: `spin` is (turn, yaw, tilt) on
    LowerTorso, applied as tilt, then yaw, then the forward turn (0 to -360).
    Yaw + brings the right shoulder forward so it meets the ground first; tilt +
    is a lean to the left, which drops the right shoulder once upside down."""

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
    stations = [
        # time, pose: spin, waist (curl, twist), head (nod, turn, tilt), right leg, left leg, right arm, left arm
        # wind-up crouch, right arm starting to reach across
        (0.00, body((-12, 10, 0), (-15, 5), (5, 0, 0), (18, -30, 12), (18, -30, 12), (20, -10, 25), (-25, -6, 15))),
        # dive: right shoulder leads, right arm sweeps under, left hand plants, head starts tucking left
        (0.09, body((-70, 32, -8), (-24, 12), (-28, 22, 14), (35, -15, -30), (75, -70, 0), (75, -32, 45), (115, -8, 20))),
        # upside down on the right shoulder, tucked
        (0.20, body((-160, 42, 38), (-46, 10), (-72, 28, 42), tuck_leg, tuck_leg, wrap_arm, hug_arm)),
        # across the back toward the left hip, chin still hard on the chest
        (0.31, body((-250, 34, 28), (-46, 6), (-72, 20, 42), tuck_leg, tuck_leg, wrap_arm, hug_arm)),
        # feet come under, body squaring up
        (0.42, body((-325, 14, 4), (-35, 0), (-10, 5, 0), (100, -115, 5), (105, -110, 10), (50, 5, 40), (30, -25, 30))),
        # one knee, hand planted: the hips tip 15 degrees past upright (-375) and the waist folds
        (0.52, body((-375, 0, 0), (-50, 0), (50, 0, 0), (10, -105, -35), (100, -95, 10), (60, 10, 5), (-20, -40, 35))),
        # standing, knees soft
        (0.70, body((-360, 0, 0), (-4, 0), (0, 0, 0), (8.4, -14, 5.6), (8.4, -14, 5.6), (0, 0, 0), (0, 0, 0))),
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


ACTION2, ACTION3 = 3, 4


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


def leg_ik(pelvis, target, turnout, guess):
    """Leg angles that put the right ankle exactly on `target`. Newton steps
    from `guess` (the neighbouring frame's answer), knee kept bending forward."""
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


def arm_ik(pelvis, chest, target, flare):
    """Poses for the right upper arm and forearm that put the wrist exactly on
    `target` (root space), for LowerTorso pose `pelvis` and UpperTorso angles
    `chest`.

    The elbow bend follows from how far the hand is from the shoulder. That
    leaves the arm free to spin about the shoulder-to-hand line; it is spun to
    where the elbow sits furthest along `flare` (a root-space direction).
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

    best = None
    for step in range(360):
        Rupper = _mul(_turn_about(b, math.radians(step)), aim)
        elbow = _apply(Rchest, _apply(Rupper, RIG_UPPER_ARM))
        score = sum(elbow[i] * flare[i] for i in range(3))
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
    on each holster. "guns" (the two-gun walk): a pistol carried low in each
    hand, arms loose, swinging a little against the legs."""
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


# --- the two-gun set: a pistol in each hand -------------------------------------

# Added to the two-gun run's hip height so the planted foot meets the ground.
RUN_TWO_GUN_LIFT = 0.17


def run_two_gun():
    """Two-gun sprint: leaning into it, both pistols held up by the shoulders
    with the elbows tucked, each arm pumping a little against its own leg."""
    lean = 10
    hips, knees, feet = [50, 10, -35, 26], [-14, -40, -24, -112], [12, 4, -32, 8]
    pump = [10, 0, -10, 0]  # the arm is back while its own leg is forward
    twist, bob = [-8, 0, 8, 0], [-0.05, -0.2, -0.05, -0.2]
    legs = [leg(hips[k] + lean, knees[k], feet[k], 1) for k in range(4)]
    arms = [{
        "RightUpperArm": P(rx=-12 - pump[k], rz=16),
        "RightLowerArm": P(rx=112 + pump[k] * 0.6),  # forearm folded up: the muzzle points up and ahead
        "RightHand": P(rx=6),
    } for k in range(4)]
    extra = [{
        "LowerTorso": P(rx=-lean, ry=-twist[k] * 0.6, y=bob[k] + RUN_TWO_GUN_LIFT),
        "UpperTorso": P(rx=-14, ry=twist[k] * 1.5),
        "Head": P(rx=18, ry=-twist[k] * 0.9),
    } for k in range(4)]
    return cycle(0.52, legs, arms, extra)


TWO_GUN_AIM_JOINTS = {"UpperTorso", "Head", "RightUpperArm", "RightLowerArm", "RightHand",
                      "LeftUpperArm", "LeftLowerArm", "LeftHand"}
TWO_GUN_FIRE_JOINTS = TWO_GUN_AIM_JOINTS - {"Head"}
SPIN_JOINTS = {"RightUpperArm", "RightLowerArm", "RightHand"}


def two_gun_pose(right=(94.0, 5.0, 0.0), left=(90.0, 5.0, 0.0), lean=-4.0, turn=0.0):
    """Both pistols levelled, shoulders square, the guns angled in a touch so
    they converge. `right` and `left` are (arm raise, elbow bend, wrist kick).
    `turn` twists the shoulders (+ is to the left); each arm swings the other
    way by the same amount, so both guns keep pointing straight ahead."""
    return {
        "UpperTorso": P(rx=lean, ry=turn),
        "Head": P(rx=2, ry=-turn * 0.9),
        "RightUpperArm": P(rx=right[0], rz=turn - 5),
        "RightLowerArm": P(rx=right[1]),
        "RightHand": P(rx=right[2]),
        "LeftUpperArm": P(rx=left[0], rz=turn + 5),
        "LeftLowerArm": P(rx=left[1]),
        "LeftHand": P(rx=left[2]),
    }


def two_gun_aim():
    """Both pistols held on target, with a slow breath."""
    return [
        (0.0, two_gun_pose(), CUBIC, INOUT),
        (1.2, two_gun_pose(right=(92.5, 6.5, 0.0), left=(88.5, 6.5, 0.0), lean=-3.0), CUBIC, INOUT),
        (2.4, two_gun_pose(), CUBIC, INOUT),
    ]


# When the second pistol goes off, seconds into the DoubleShot clip
# (Config.Gun.secondShotAt must match).
DOUBLE_SHOT_SECOND = 0.15


def double_shot():
    """One pistol, then the other: the right gun kicks and the right shoulder
    rocks back, and as it settles the left gun kicks the other way."""
    rest, kick, ease = (94.0, 5.0, 0.0), (100.0, 18.0, 10.0), (98.0, 13.0, 6.0)
    left_rest, left_kick, left_ease = (90.0, 5.0, 0.0), (96.0, 18.0, 10.0), (94.0, 13.0, 6.0)
    second = DOUBLE_SHOT_SECOND
    return [
        (0.0, two_gun_pose(), LINEAR, IN),
        (0.03, two_gun_pose(right=kick, lean=-2, turn=-6), LINEAR, IN),
        (0.09, two_gun_pose(right=ease, lean=-3, turn=-4), CUBIC, OUT_),
        (second, two_gun_pose(right=(95.0, 7.0, 1.0)), LINEAR, IN),
        (second + 0.03, two_gun_pose(left=left_kick, lean=-2, turn=6), LINEAR, IN),
        (second + 0.09, two_gun_pose(left=left_ease, lean=-3, turn=4), CUBIC, OUT_),
        (0.5, two_gun_pose(), CUBIC, OUT_),
    ]


def gun_spin():
    """A quick flourish for the walk: the right forearm comes up and the pistol
    spins twice around the hand, then drops back to the side. Right arm only,
    so it plays over the walk."""
    def arm(raise_, out, elbow, spin):
        return {"RightUpperArm": P(rx=raise_, rz=out), "RightLowerArm": P(rx=elbow), "RightHand": P(rx=spin)}

    low = arm(-5, 9, 24, -6)  # where the two-gun walk carries the arm, mid-swing
    keys = [(0.0, low, CUBIC, OUT_)]
    start, each = 0.14, 0.06
    for quarter in range(9):  # two full turns in quarter turns, at a steady rate
        bob = 4 * math.sin(math.pi * quarter / 4)
        keys.append((start + each * quarter, arm(6, 14, 78 + bob, -90 * quarter), LINEAR, IN))
    keys[-1] = (keys[-1][0], keys[-1][1], CUBIC, INOUT)
    keys.append((0.86, low, CUBIC, OUT_))
    return keys


# name, keys, loop, priority, joints (None = whole body)
CLIPS = [
    ("TwoGunWalk", walk_cowboy(carry="guns"), True, MOVEMENT, None),
    ("TwoGunRun", run_two_gun(), True, MOVEMENT, None),
    ("TwoGunAim", two_gun_aim(), True, ACTION2, TWO_GUN_AIM_JOINTS),
    ("DoubleShot", double_shot(), False, ACTION3, TWO_GUN_FIRE_JOINTS),
    ("GunSpin", gun_spin(), False, ACTION2, SPIN_JOINTS),
    ("WalkCowboy", walk_cowboy(), True, MOVEMENT, None),
    ("RunAnime", run_anime(), True, MOVEMENT, None),
    ("Aim", aim(), True, ACTION2, AIM_JOINTS),
    ("Fire", fire(), False, ACTION3, FIRE_JOINTS),
    ("Roll", roll(), False, ACTION, None),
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
    for name, keys, loop, priority, only in CLIPS:
        n = write_clip(name, keys, loop, priority, only)
        print(f"{name}: {n} keyframes, loop={loop}")
    sys.exit(0)
