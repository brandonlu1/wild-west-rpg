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


# --- vectors ------------------------------------------------------------------------

def vadd(a, b):
    return tuple(a[i] + b[i] for i in range(3))


def vsub(a, b):
    return tuple(a[i] - b[i] for i in range(3))


def vmul(a, k):
    return tuple(x * k for x in a)


def vdot(a, b):
    return sum(a[i] * b[i] for i in range(3))


def vcross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def vunit(a):
    n = math.sqrt(vdot(a, a))
    return tuple(x / n for x in a)


def cols(x, y, z):
    """The 3x3 matrix with these columns."""
    return [[x[0], y[0], z[0]], [x[1], y[1], z[1]], [x[2], y[2], z[2]]]


def arm_point(side, M, local):
    """A point given in an arm's rest space (from the arm block's middle),
    in torso space once the arm is turned by M about its shoulder."""
    s = 1 if side == "Right" else -1
    joint = (s * 1.0, 0.5, 0.0)
    centre = (s * 1.5, 0.0, 0.0)
    rel = vadd(vsub(centre, joint), local)
    return vadd(joint, apply(M, rel))


# --- elbows and knees ---------------------------------------------------------------
# (user, 2026-12-03: "make his animations more dynamic and look anime-style like
# his run should be a swing bent arm running stomping (i think we dont bend the
# arms right now). the jump and slam should feel like he is powerful"). The R6
# arms and legs are one block each, so tools/monsters/judge.py splits his
# pieces at the elbow and the knee: the lower half rides an invisible part on
# its own Motor6D from the R6 limb (Shared.Tables.JudgeMesh.joints), and the
# clips pose that part by name. A pose gives each joint as one number, degrees
# bent: an elbow brings the forearm forward, a knee folds the shin back. Every
# clip poses all four (0 unless it says so) with its limb's weight, so a bent
# run underneath never shows through an aim, the fiddle or a leap.
BENDS = {  # pose key: (the part the clips pose, its R6 limb, the sign of rx)
    "Right Elbow": ("JudgeRightForearm", "Right Arm", 1),
    "Left Elbow": ("JudgeLeftForearm", "Left Arm", 1),
    "Right Knee": ("JudgeRightShin", "Right Leg", -1),
    "Left Knee": ("JudgeLeftShin", "Left Leg", -1),
}
ELBOW_Y = -0.6  # the elbow, from the shoulder joint (the R6 arm's joint is 0.5 below its top)
KNEE_Y = -0.95  # the knee, from the hip joint (the R6 leg's joint is at its top)
THIGH, SHIN = -KNEE_Y, 2.0 + KNEE_Y  # hip joint to knee, knee to the sole
GROUND = -3.0  # root space: the R6 root stands 3 above the ground


def bend(key, pose):
    """The Motor6D Transform of an elbow or a knee: a turn about the limb's X."""
    return angles(BENDS[key][2] * pose.get(key, 0), 0, 0)


def fk(pose):
    """Root-space points of a pose (R6 size): each hip joint, sole (the leg
    block's bottom middle), shoulder joint and fist (the arm block's bottom
    middle)."""
    R, d = solve(pose)["Torso"]
    pts = {}
    for side, s in (("Right", 1), ("Left", -1)):
        hip = vadd(d, apply(R, (s * 1.0, -1.0, 0.0)))
        knee = (-s * 0.5, KNEE_Y, 0.0)
        local = vadd(knee, apply(bend(f"{side} Knee", pose), vsub((-s * 0.5, -2.0, 0.0), knee)))
        pts[f"{side} hip"] = hip
        pts[f"{side} sole"] = vadd(hip, apply(angles(*pose.get(f"{side} Leg", (0, 0, 0))), local))
        shoulder = vadd(d, apply(R, (s * 1.0, 0.5, 0.0)))
        elbow = (s * 0.5, ELBOW_Y, 0.0)
        local = vadd(elbow, apply(bend(f"{side} Elbow", pose), vsub((s * 0.5, -1.5, 0.0), elbow)))
        pts[f"{side} shoulder"] = shoulder
        pts[f"{side} fist"] = vadd(shoulder, apply(mul(R, angles(*pose.get(f"{side} Arm", (0, 0, 0)))), local))
    return pts


def leg_ik(hip, sole):
    """Swing and knee (degrees) putting a sole at `sole` from its hip joint
    `hip`, in the side view (forward is -Z)."""
    fwd = -(sole[2] - hip[2])
    down = hip[1] - sole[1]
    r = min(math.hypot(fwd, down), THIGH + SHIN - 1e-4)
    knee = math.pi - math.acos(max(-1.0, min(1.0, (THIGH ** 2 + SHIN ** 2 - r ** 2) / (2 * THIGH * SHIN))))
    swing = math.atan2(fwd, down) + math.acos(max(-1.0, min(1.0, (THIGH ** 2 + r ** 2 - SHIN ** 2) / (2 * THIGH * r))))
    return math.degrees(swing), math.degrees(knee)


def plant(pose, side, target, out):
    """Bends this leg so its sole sits on `target` (root space), the leg turned
    `out` degrees away from the other (a few passes: the turn lifts it)."""
    s = 1 if side == "Right" else -1
    goal = target
    for _ in range(6):
        swing, knee = leg_ik(fk(pose)[f"{side} hip"], goal)
        pose[f"{side} Leg"] = (swing, 0, s * out)
        pose[f"{side} Knee"] = knee
        got = fk(pose)[f"{side} sole"]
        goal = (goal[0], goal[1] + target[1] - got[1], goal[2] + target[2] - got[2])
    return pose


def grounded(base, feet):
    """`base` with each foot in `feet` (side: (forward, out)) planted on the
    ground `forward` ahead of the root, the leg turned `out` degrees."""
    pose = dict(base)
    for side, (fwd, out) in feet.items():
        s = 1 if side == "Right" else -1
        pose.setdefault(f"{side} Leg", (0, 0, s * out))
        plant(pose, side, (s * 0.5, GROUND, -fwd), out)
    return pose


def reach(pose, side, target, elbow):
    """Turns this arm (rx and rz, the elbow kept at `elbow`) so its fist ends
    at `target` (root space): a coarse search, then finer."""
    key = f"{side} Arm"
    best = (math.inf, 0.0, 0.0)
    for step, span in ((5.0, None), (1.0, 6), (0.2, 1.2)):
        if span is None:
            rxs = [-60 + step * i for i in range(int(260 / step) + 1)]
            rzs = [-90 + step * i for i in range(int(180 / step) + 1)]
        else:
            rxs = [best[1] - span + step * i for i in range(int(2 * span / step) + 1)]
            rzs = [best[2] - span + step * i for i in range(int(2 * span / step) + 1)]
        for rx in rxs:
            for rz in rzs:
                pose[key] = (rx, 0, rz)
                pose[f"{side} Elbow"] = elbow
                e = math.dist(fk(pose)[f"{side} fist"], target)
                if e < best[0]:
                    best = (e, rx, rz)
    pose[key] = (round(best[1], 2), 0, round(best[2], 2))
    return pose


def _catmull(points, t, period=None):
    """Catmull-Rom through (time, value) points, times ascending; with a
    period they repeat (the last point runs on into the first)."""
    pts = list(points)
    if period is not None:
        t = (t - pts[0][0]) % period + pts[0][0]
        pts = [(pts[-1][0] - period, pts[-1][1])] + pts + [(pts[0][0] + period, pts[0][1]), (pts[1][0] + period, pts[1][1])]
    else:
        t = min(max(t, pts[0][0]), pts[-1][0])
        pts = [pts[0]] + pts + [pts[-1]]
    for i in range(1, len(pts) - 2):
        (ta, va), (t0, v0), (t1, v1), (tb, vb) = pts[i - 1], pts[i], pts[i + 1], pts[i + 2]
        if t0 <= t <= t1:
            h = t1 - t0
            u = (t - t0) / h
            m0 = (v1 - va) / (t1 - ta) * h
            m1 = (vb - v0) / (tb - t0) * h
            return ((2 * u ** 3 - 3 * u ** 2 + 1) * v0 + (u ** 3 - 2 * u ** 2 + u) * m0
                    + (-2 * u ** 3 + 3 * u ** 2) * v1 + (u ** 3 - u ** 2) * m1)
    return pts[-2][1]


# --- the fiddle and the bow --------------------------------------------------------------
# (user, 2026-12-02: "make sure the fiddle he plays is a real asset, and the
# animation makes it look like he is actually playing"). The fiddle
# (tools/monsters/judge.py, "Fiddle_*") rides his left hand, held the way it is
# in FIDDLE_LEFT: its tail under his chin on the left, its neck over his hand.
# The bow ("Bow_*") hangs on its own joint in his right hand (JudgeMesh.bow: a
# Motor6D "JudgeBow" off the right arm), so the clips can turn it: in every
# key of the fiddling the bow points from his hand through CONTACT, the spot
# on the strings between the bridge and the fingerboard, so whatever the arm
# does the hair stays on the strings and slides along them.
#
# Fiddle space (FS): origin at the tail end of the back plate, -Z along the
# strings to the scroll, +Y out of the top, +X across. Sizes are R6 studs (a
# real violin's proportions, 1.55 long).
FIDDLE_LEFT = (88, 0, 5)          # the left arm holding it up
FIDDLE_TAIL = (-0.4, 1.02, -0.66)  # torso space: the tail end, under his chin on the left
FIDDLE_NECK_ABOVE_HAND = 0.45      # the neck rests on top of his hand (the R6 hand is the arm block's end)
FIDDLE_ROLL = 30                   # degrees the top is turned toward the bow
FIDDLE = {
    "body": 0.94, "lower": 0.27, "upper": 0.22, "waist": 0.145,  # body length, half widths of the bouts and the waist
    "rib": 0.08, "arch": 0.035,                                  # rib height, how far the top and back bulge
    "bridge": 0.52, "bridge_h": 0.13,                            # along, and height over the top
    "board_from": 0.66, "nut": 1.25, "scroll": 1.55,             # fingerboard's free end, the nut, the scroll's end
}
FIDDLE_SCALE = 1.2   # the whole fiddle, about its tail: a real violin's size read as a toy on him
CONTACT_AT = 0.6     # along the strings (at FIDDLE size, before FIDDLE_SCALE), where the bow plays
CONTACT_UP = 0.215   # over the back plate there (string height)
BOW_GRIP = (0.0, -0.98, 0.0)  # arm rest space: the frog, in the hand (the block's end)
BOW_LENGTH = 2.5     # longer than a real bow, so his hand stays out to his right and off his face
STROKE_NEAR, STROKE_FAR = 0.95, 2.25  # how far the frog is off the strings at either end of a stroke
# The bow joint's C0 turn: at rest (no clip) the bow carries on straight down
# the arm, from the hand.
BOW_C0 = angles(-90, 0, 0)
BOW_PART = "JudgeBow"  # the bow stick's name in game: the Motor6D's Part1, so the clips' pose name


def fiddle_frame():
    """(origin, axis to the scroll, top normal, across) in torso space, with the
    left arm at FIDDLE_LEFT."""
    M = solve({"Left Arm": FIDDLE_LEFT})["Left Arm"][0]
    neck = vadd(arm_point("Left", M, (0, -1, 0)), (0, FIDDLE_NECK_ABOVE_HAND, 0))
    a = vunit(vsub(neck, FIDDLE_TAIL))
    up = vunit(vsub((0, 1, 0), vmul(a, vdot((0, 1, 0), a))))
    side = vunit(vcross(a, up))
    if side[0] < 0:
        side = vmul(side, -1)
    r = math.radians(FIDDLE_ROLL)
    n = vunit(vadd(vmul(up, math.cos(r)), vmul(side, math.sin(r))))
    x = vcross(a, n)  # FS +X = FS +Y x FS +Z = n x (-a)
    return FIDDLE_TAIL, a, n, x


def fiddle_matrix():
    """FS -> torso space (rotation, translation), with the left arm at FIDDLE_LEFT."""
    o, a, n, x = fiddle_frame()
    return cols(x, n, vmul(a, -1)), o


def fiddle_in_arm():
    """FS -> the left arm's rest space (rotation, translation from the
    shoulder joint): where the fiddle sits on the arm, so it lands at
    fiddle_matrix() when the arm is at FIDDLE_LEFT."""
    M = solve({"Left Arm": FIDDLE_LEFT})["Left Arm"][0]
    R, o = fiddle_matrix()
    joint = (-1.0, 0.5, 0.0)
    return mul(tr(M), R), apply(tr(M), vsub(o, joint))


def contact_point():
    o, a, n, _ = fiddle_frame()
    return vadd(vadd(o, vmul(a, CONTACT_AT * FIDDLE_SCALE)), vmul(n, CONTACT_UP * FIDDLE_SCALE))


def bow_transform(right_arm):
    """The JudgeBow joint's Transform (rotation) for the right arm at these
    angles: the bow from the frog in his hand through the contact point,
    the stick on the side away from the fiddle's top. Bow space: the hair
    along -Z from the frog, the stick toward +Y."""
    M = solve({"Right Arm": right_arm})["Right Arm"][0]
    grip = arm_point("Right", M, BOW_GRIP)
    _, _, n, _ = fiddle_frame()
    u = vunit(vsub(contact_point(), grip))
    y = vunit(vsub(n, vmul(u, vdot(n, u))))
    z = vmul(u, -1)
    x = vcross(y, z)
    world = cols(x, y, z)  # bow space -> torso space
    # torso = M * C0 * T  ->  T = C0^-1 * M^-1 * world
    return mul(tr(BOW_C0), mul(tr(M), world)), math.sqrt(vdot(vsub(contact_point(), grip), vsub(contact_point(), grip)))


def solve_reach(target):
    """The right arm angles (rx, 0, rz) whose frog comes closest to `target`."""
    best = None
    for rx in range(10, 140, 2):
        for rz in range(-100, 70, 2):
            M = solve({"Right Arm": (rx, 0, rz)})["Right Arm"][0]
            d = math.dist(arm_point("Right", M, BOW_GRIP), target)
            if best is None or d < best[0]:
                best = (d, (rx, 0, rz))
    return best[1]


def stroke_arms(shares, tilt=-25):
    """Right arm angles along a bow stroke: the frog `share` of the way from
    STROKE_NEAR to STROKE_FAR off the contact point, along a line across the
    strings tilted `tilt` degrees down off the top."""
    _, a, n, x = fiddle_frame()
    side = x if x[0] > 0 else vmul(x, -1)
    t = math.radians(tilt)
    b = vunit(vadd(vmul(side, math.cos(t)), vmul(n, math.sin(t))))
    c = contact_point()
    return [solve_reach(vadd(c, vmul(b, STROKE_NEAR + (STROKE_FAR - STROKE_NEAR) * s))) for s in shares]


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
            for key, (part, limb, _) in BENDS.items():
                if limb == joint:
                    # The elbow or knee under this limb, weighed as the limb is.
                    w.item("Pose", [("string", "Name", part), ("CFrame", "CFrame", (bend(key, pose), (0.0, 0.0, 0.0))),
                                    ("token", "EasingDirection", str(direction)),
                                    ("token", "EasingStyle", str(style)),
                                    ("float", "Weight", "1" if only is None or limb in only else "0"),
                                    ("float", "MaskWeight", "0")], indent + 1)
                    if part == "JudgeRightForearm" and "bow" in pose:
                        # The bow's own joint (JudgeMesh.bow), on the right forearm
                        # since the elbows (so it stays in his fist when it bends):
                        # its Transform as given.
                        w.item("Pose", [("string", "Name", BOW_PART),
                                        ("CFrame", "CFrame", (pose["bow"], (0.0, 0.0, 0.0))),
                                        ("token", "EasingDirection", str(direction)),
                                        ("token", "EasingStyle", str(style)),
                                        ("float", "Weight", "1"), ("float", "MaskWeight", "0")], indent + 2)
                        w.close(indent + 2)
                    w.close(indent + 1)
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

# Fiddling: the chin down on the fiddle, the right arm along a real stroke
# (stroke_arms), the bow through the contact point in every key (bow_transform).
FIDDLE_HEAD = (-14, 16, 10)  # looks down, turned and tilted to his left, onto the chinrest
STROKE_SHARES = (0.0, 0.3, 0.62, 1.0)


def fiddle_keys(t0, half, head_bob=3.0):
    """One down-bow and one up-bow from t0, `half` seconds each."""
    arms = stroke_arms(STROKE_SHARES)
    keys = []
    order = list(range(len(arms))) + list(range(len(arms) - 2, -1, -1))
    steps = len(order) - 1
    for i, k in enumerate(order):
        share = STROKE_SHARES[k]
        rx, ry, rz = FIDDLE_HEAD
        beat = math.sin(math.pi * i / (steps / 2))  # the head nods once a stroke
        pose = {"Left Arm": FIDDLE_LEFT, "Right Arm": arms[k],
                "Head": (rx - head_bob * abs(beat), ry, rz + share * 3), "bow": bow_transform(arms[k])[0]}
        keys.append(k_(t0 + half * 2 * i / steps, pose, LINEAR))
    return keys


def k_(t, pose, style=None, direction=None):
    return (t, pose, CUBIC if style is None else style, INOUT if direction is None else direction)


FIDDLE_POINT = {"Left Arm": (20, 0, -10), "Right Arm": (92, 0, -4), "Head": (0, 0, 0), "bow": I3}

# The jig under the fiddling (the book: "his feet are light and nimble"):
# little kicks on the beat, a hop each.
JIG_DOWN = {"root": (-3, 0, 0, 0, 0, 0), "Right Leg": (2, 0, 5), "Left Leg": (2, 0, -5)}
JIG_KICK_R = {"root": (2, 0, -4, 0, 0.22, 0), "Right Leg": (42, 0, 10), "Left Leg": (-6, 0, -5)}
JIG_KICK_L = {"root": (2, 0, 4, 0, 0.22, 0), "Right Leg": (-6, 0, 5), "Left Leg": (42, 0, -10)}

# His own idle and walk (Roblox's R6 ones made a giant look like any player):
# heavy, hunched, breathing; the walk stamps.
IDLE_A = {"root": (-5, 0, 0, 0, 0, 0), "Head": (-6, 0, 3), "Right Arm": (5, 0, 9), "Left Arm": (5, 0, -9),
          "Right Leg": (0, 0, 7), "Left Leg": (0, 0, -7), "Right Elbow": 14, "Left Elbow": 14}
IDLE_B = {"root": (-7, 3, 0, 0, -0.06, 0), "Head": (-3, -7, -2), "Right Arm": (8, 0, 12), "Left Arm": (3, 0, -11),
          "Right Leg": (0, 0, 7), "Left Leg": (0, 0, -7), "Right Elbow": 20, "Left Elbow": 16}
SWING = 30  # degrees each leg swings
DROP = 2 * (1 - math.cos(math.radians(SWING)))  # the hips come down this much with both legs out


def walk_pose(side, phase):
    """side 1: right foot down ahead; phase 0 contact, 1 the passing pose."""
    s = side
    if phase == 0:
        return {"root": (-9, -s * 7, s * 2, 0, -DROP - 0.06, 0), "Head": (6, s * 7, -s * 2),
                "Right Leg": (s * SWING, 0, 4), "Left Leg": (-s * SWING, 0, -4),
                "Right Arm": (-s * 22, 0, 6), "Left Arm": (s * 22, 0, -6),
                "Right Elbow": 19 - 7 * s, "Left Elbow": 19 + 7 * s}  # (2026-12-03) the front arm a little more bent
    return {"root": (-7, 0, -s * 2, 0, 0.04, 0), "Head": (4, 0, s * 2),
            "Right Leg": (-s * 6, 0, 4), "Left Leg": (s * 8, 0, -4),
            "Right Arm": (s * 4, 0, 6), "Left Arm": (-s * 4, 0, -6),
            "Right Elbow": 18, "Left Elbow": 18,
            "Right Knee": 23 - 15 * s, "Left Knee": 23 + 15 * s}  # the passing foot lifts clear


# The leap (v2, 2026-12-03, with knees and elbows; the house anime-cool look:
# slow anticipation, a near-instant strike, a held impact). He sinks into a
# deep coil, knees folded, fists drawn back past his hips, the head up on
# where he will land; springs with everything flung straight; tucks his knees
# with both fists together overhead; cocks them back behind his head as he
# comes down; and hammers both into the ground from a wide squat, held. The
# feet on the ground are placed by plant(): planted, never sliding or sunk.
LEAP_CROUCH = grounded({"root": (-38, 0, 0, 0, -0.62, 0), "Head": (32, 0, 0),
                        "Right Arm": (-24, 0, 16), "Left Arm": (-24, 0, -16), "Right Elbow": 45, "Left Elbow": 45},
                       {"Right": (0.25, 10), "Left": (-0.15, 10)})
LEAP_COIL = grounded({"root": (-44, 0, 0, 0, -0.76, 0), "Head": (38, 0, 0),
                      "Right Arm": (-30, 0, 20), "Left Arm": (-30, 0, -20), "Right Elbow": 34, "Left Elbow": 34},
                     {"Right": (0.25, 11), "Left": (-0.15, 11)})
LEAP_SPRING = {"root": (10, 0, 0, 0, 0.3, 0), "Head": (26, 0, 0),
               "Right Arm": (168, 0, -6), "Left Arm": (168, 0, 6), "Right Elbow": 8, "Left Elbow": 8,
               "Right Leg": (-16, 0, 5), "Left Leg": (-24, 0, -5), "Right Knee": 4, "Left Knee": 14}
LEAP_TUCK = {"root": (-6, 0, 0, 0, 0.25, 0), "Head": (14, 0, 0),
             "Right Arm": (172, 0, -16), "Left Arm": (172, 0, 16), "Right Elbow": 28, "Left Elbow": 28,
             "Right Leg": (62, 0, 8), "Left Leg": (44, 0, -8), "Right Knee": 105, "Left Knee": 112}
LEAP_COCK = {"root": (16, 0, 0, 0, 0.2, 0), "Head": (-22, 0, 0),
             "Right Arm": (196, 0, -12), "Left Arm": (196, 0, 12), "Right Elbow": 78, "Left Elbow": 78,
             "Right Leg": (34, 0, 7), "Left Leg": (16, 0, -7), "Right Knee": 70, "Left Knee": 88}
# The smash: both fists hammered into the ground before him from a wide, deep
# squat, the head up on whoever is in front. (A one-fist three-point landing
# was tried: R6 arms reach only 1.5 below the shoulder, so the back knee or
# the rigid feet went through the ground.)
LEAP_SMASH = grounded({"root": (-64, 0, 0, 0, -1.05, 0), "Head": (56, 0, 0)},
                      {"Right": (0.1, 26), "Left": (0.1, 26)})
reach(LEAP_SMASH, "Right", (0.7, GROUND + 0.05, -1.6), 12)
reach(LEAP_SMASH, "Left", (-0.7, GROUND + 0.05, -1.6), 12)
LEAP_RISE = grounded({"root": (-16, 0, 0, 0, -0.3, 0), "Head": (10, 0, 0), "Right Arm": (22, 0, 14),
                      "Left Arm": (22, 0, -14), "Right Elbow": 30, "Left Elbow": 30},
                     {"Right": (0.15, 8), "Left": (-0.05, 8)})

# The stomp (fight v4's STOMP): the right knee hauled up high, fists up and
# out, then the foot driven down ahead with everything behind it, held.
STOMP_LIFT = grounded({"root": (8, 0, 6, 0, -0.08, 0), "Head": (-4, 0, -4),
                       "Right Leg": (80, 0, 8), "Right Knee": 96,
                       "Right Arm": (55, 0, 48), "Left Arm": (55, 0, -48), "Right Elbow": 85, "Left Elbow": 85},
                      {"Left": (0.0, 6)})
STOMP_DOWN = grounded({"root": (-24, 0, 0, 0, -0.42, 0), "Head": (22, 0, 0),
                       "Right Arm": (-12, 0, 30), "Left Arm": (-12, 0, -30), "Right Elbow": 40, "Left Elbow": 40},
                      {"Right": (0.55, 10), "Left": (0.0, 8)})

# The roar when he is pushed past ENRAGED: drawn in, then thrown open.
ROAR_GATHER = {"root": (-22, 0, 0, 0, -0.3, 0), "Head": (-20, 0, 0), "Right Arm": (40, 0, -40), "Left Arm": (40, 0, 40),
               "Right Leg": (14, 0, 10), "Left Leg": (-14, 0, -10)}
ROAR_OPEN = {"root": (14, 0, 0, 0, 0.05, 0), "Head": (34, 0, 0), "Right Arm": (110, 0, 62), "Left Arm": (110, 0, -62),
             "Right Leg": (14, 0, 12), "Left Leg": (-14, 0, -12)}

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

# Fight v3 (user, 2026-12-03: "give him more moves too, maybe just some simple
# point gun at player and shoot them, and maybe a jump leash smash attack?",
# "make him more mobile ... like he could chase us around").

# The run (the chase, and roaming when his target is far). v2 (2026-12-03,
# user: "a swing bent arm running stomping"): leaning hard in, bounding
# strides with a long moment off the ground, each foot stamped down from
# above with the knee driven high before it, the heel kicked up behind; the
# fists pump on bent arms, the front one up by his chin. Worked out every
# 0.05 s: while a foot is down plant() pins it to the ground, sliding back at
# RUN_SPEED (so Judge.RUN_STRIDE is RUN_SPEED at SCALE); in the air it
# follows RUN_AIR.
RUN_T = 0.8  # a loop: two steps
RUN_STEP = RUN_T / 2
RUN_STANCE = 0.2  # seconds each foot is down; the rest of its step is in the air
RUN_REACH, RUN_PUSH = 0.62, 0.9  # the foot lands this far ahead of the root, leaves this far behind
RUN_SPEED = (RUN_REACH + RUN_PUSH) / RUN_STANCE  # R6 studs a second at speed 1
RUN_HIPS = [(0.0, 1.85), (0.05, 1.77), (0.11, 1.81), (0.2, 1.74), (0.3, 1.94)]  # hip height over a step: the stamp dips
RUN_LEAN = [(0.0, -24), (0.05, -28), (0.11, -25), (0.2, -22), (0.3, -21)]
RUN_AIR = [(0.3, -10, 95), (0.45, 30, 115), (0.58, 68, 105), (0.7, 52, 45), (0.76, 42, 28)]  # (since down, swing, knee)


def run_root(u):
    """The body at `u` seconds into the loop (the right foot comes down at 0)."""
    step = u % RUN_STEP
    turn = math.cos(2 * math.pi * u / RUN_T)
    lean = _catmull(RUN_LEAN, step, RUN_STEP)
    return {"root": (lean, -6 * turn, 2 * turn, 0, _catmull(RUN_HIPS, step, RUN_STEP) - 2.0, 0),
            "Head": (-0.75 * lean, 5 * turn, -2 * turn)}


def run_pose(u):
    pose = run_root(u)
    swing = math.cos(2 * math.pi * (u - 0.06) / RUN_T)  # 1: the left fist forward
    for side, f in (("Right", -swing), ("Left", swing)):
        out = 6 - 10 * f  # the front fist comes in a little, the back one swings out
        pose[f"{side} Arm"] = (16 + 56 * f, 0, out if side == "Right" else -out)
        pose[f"{side} Elbow"] = 88 + 14 * f
    for side, s, down in (("Right", 1, 0.0), ("Left", -1, RUN_STEP)):
        p = (u - down) % RUN_T
        if p <= RUN_STANCE + 1e-9:
            plant(pose, side, (s * 0.5, GROUND, -RUN_REACH + RUN_SPEED * p), 4)
            continue
        ends = []
        for at in (down + RUN_STANCE, down):  # leaving the ground, and coming down again
            planted = plant(run_root(at), side, (s * 0.5, GROUND, -RUN_REACH + RUN_SPEED * (at - down)), 4)
            ends.append((planted[f"{side} Leg"][0], planted[f"{side} Knee"]))
        path = [(RUN_STANCE,) + ends[0]] + RUN_AIR + [(RUN_T,) + ends[1]]
        pose[f"{side} Leg"] = (_catmull([(t, a) for t, a, _ in path], p), 0, s * 4)
        pose[f"{side} Knee"] = _catmull([(t, b) for t, _, b in path], p)
    return pose


# The quick-draw: the pistol up and out level at the target (the right arm as
# DRAW_A, so Shared.Monsters.Judge.PISTOL holds), the left hand loose; each
# shot kicks the gun up while the left hand chops across to fan the hammer.
PISTOL_HIP = {"Right Arm": (-12, 0, 14), "Left Arm": (10, 0, -10), "Head": (2, 0, 0)}
PISTOL_AIM = {"Right Arm": (92, 0, 0), "Left Arm": (24, 0, -18), "Head": (0, 0, 0)}
PISTOL_KICK = {"Right Arm": (112, 0, 0), "Left Arm": (80, 0, 34), "Head": (4, 0, 0)}

# The leash: the noose whirled over his head (the right hand going round), the
# left hand low with the slack; thrown with a lunge; the rope seized in both
# hands and hauled back.
LASSO_ROUND = [
    {"root": (4, 0, 0), "Right Arm": (148, 0, 30), "Left Arm": (34, 0, -12), "Head": (14, 0, 0)},
    {"root": (4, 0, 0), "Right Arm": (162, 0, 38), "Left Arm": (34, 0, -12), "Head": (16, 0, 0)},
    {"root": (4, 0, 0), "Right Arm": (148, 0, 50), "Left Arm": (34, 0, -12), "Head": (14, 0, 0)},
    {"root": (4, 0, 0), "Right Arm": (134, 0, 38), "Left Arm": (34, 0, -12), "Head": (12, 0, 0)},
]
LASSO_THROW = {"root": (-16, -12, 0, 0, -0.2, -0.3), "Right Arm": (100, 0, -6), "Left Arm": (-20, 0, -12),
               "Head": (2, 12, 0), "Right Leg": (-14, 0, 6), "Left Leg": (16, 0, -6)}
LASSO_OUT = merge(LASSO_THROW, {"Right Arm": (86, 0, -4)})
YANK_GRAB = {"root": (-10, 0, 0, 0, -0.2, 0), "Right Arm": (80, 0, -14), "Left Arm": (84, 0, 18), "Head": (4, 0, 0),
             "Right Leg": (-12, 0, 6), "Left Leg": (14, 0, -6)}
YANK_PULL = {"root": (12, 18, 0, 0, -0.3, 0.5), "Right Arm": (10, 0, 16), "Left Arm": (52, 0, 26), "Head": (-8, -14, 0),
             "Right Leg": (-20, 0, 8), "Left Leg": (22, 0, -6)}


def held(keys, until):
    """Adds a copy of the last pose at `until` (the clip holds it)."""
    t, pose, _, _ = keys[-1]
    return keys + [(until, pose, LINEAR, INOUT)]


def k(t, pose, style=CUBIC, direction=INOUT):
    return (t, pose, style, direction)


FIDDLE_KEYS = fiddle_keys(0, 0.45)
LOWER_ROOT = {"Torso", "Right Leg", "Left Leg"}


def walk_keys():
    impact = lambda s: merge(walk_pose(s, 0), {"root": (-12, -s * 7, s * 2, 0, -DROP - 0.16, 0)})
    return [k(0, walk_pose(1, 0)), k(0.08, impact(1), CUBIC, OUT_), k(0.25, walk_pose(1, 1)),
            k(0.5, walk_pose(-1, 0)), k(0.58, impact(-1), CUBIC, OUT_), k(0.75, walk_pose(-1, 1)),
            k(1.0, walk_pose(1, 0))]


WALK_KEYS = walk_keys()  # one stride (two steps) a second covers WALK_STUDS (R6 size)
WALK_STUDS = 4 * 2 * math.sin(math.radians(SWING))


RUN_KEYS = [k(round(0.05 * i, 2), run_pose(0.05 * i), LINEAR) for i in range(16)] + [k(RUN_T, run_pose(0.0), LINEAR)]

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
    "Fiddle": (FIDDLE_KEYS, True, ACTION, UPPER, FIDDLE_KEYS[3][1]),
    "FiddlePoint": (held([k(0, FIDDLE_KEYS[0][1]), k(0.35, FIDDLE_POINT)], 0.6), False, ACTION, UPPER, FIDDLE_POINT),
    "Jig": ([k(0, JIG_DOWN), k(0.225, JIG_KICK_R, CUBIC, OUT_), k(0.45, JIG_DOWN, CUBIC, IN),
             k(0.675, JIG_KICK_L, CUBIC, OUT_), k(0.9, JIG_DOWN, CUBIC, IN)], True, ACTION, LOWER_ROOT, JIG_KICK_R),
    "Idle": ([k(0, IDLE_A), k(1.7, IDLE_B), k(3.4, IDLE_A)], True, IDLE, None, IDLE_A),
    "Walk": (WALK_KEYS, True, MOVEMENT, None, walk_pose(1, 0)),
    # v2 (2026-12-03): the slow sink keeps going until he springs (Judge.LEAP.crouch 0.6)
    "LeapCrouch": (held([k(0, REST), k(0.36, LEAP_CROUCH), k(0.6, LEAP_COIL)], 0.7), False, ACTION, None, LEAP_COIL),
    "LeapAir": (held([k(0, LEAP_COIL), k(0.07, LEAP_SPRING, CUBIC, OUT_), k(0.3, LEAP_TUCK), k(0.55, LEAP_COCK)], 0.9),
                False, ACTION, None, LEAP_COCK),
    "LeapLand": ([k(0, LEAP_COCK), k(0.06, LEAP_SMASH, CUBIC, OUT_), k(0.55, LEAP_SMASH), k(0.9, LEAP_RISE),
                  k(1.25, REST)], False, ACTION, None, LEAP_SMASH),
    # the stomp's slam lands at Judge.STOMP.windup (0.32): the foot accelerates into it
    "Stomp": ([k(0, REST), k(0.2, STOMP_LIFT, CUBIC, OUT_), k(0.26, STOMP_LIFT), k(0.32, STOMP_DOWN, CUBIC, IN),
               k(0.62, STOMP_DOWN), k(0.95, REST)], False, ACTION, None, STOMP_DOWN),
    "Roar": ([k(0, REST), k(0.35, ROAR_GATHER), k(0.5, ROAR_OPEN, CUBIC, OUT_),
              k(1.1, merge(ROAR_OPEN, {"Head": (30, 8, 4)})), k(1.5, merge(ROAR_OPEN, {"Head": (34, -6, -3)})),
              k(2.0, REST)], False, ACTION, None, ROAR_OPEN),
    "Point": (held([k(0, REST), k(0.35, POINT, CUBIC, OUT_)], 0.9), False, ACTION, None, POINT),
    "Flip": (held([k(0, REST), k(0.3, FLIP_READY), k(0.45, FLIP_FLICK, CUBIC, OUT_), k(0.7, FLIP_WATCH),
                   k(1.35, FLIP_TOP), k(2.2, FLIP_LAND)], 2.35), False, ACTION, UPPER, FLIP_TOP),
    "Draw": (held([k(0, FLIP_LAND), k(0.08, DRAW_A, CUBIC, OUT_), k(0.16, DRAW_B), k(0.24, DRAW_A), k(0.32, DRAW_B),
                   k(0.40, DRAW_A), k(0.48, DRAW_B), k(0.56, DRAW_A)], 1.2), False, ACTION, UPPER, DRAW_A),
    "Stagger": ([k(0, REST), k(0.15, REEL, CUBIC, OUT_), k(0.6, HUNCH_A), k(1.2, HUNCH_B), k(1.8, HUNCH_A), k(2.6, REST)],
                False, ACTION, None, REEL),
    "Bow": (held([k(0, REST), k(0.7, BOWED)], 3.0), False, ACTION, None, BOWED),
    # fight v3
    "Run": (RUN_KEYS, True, MOVEMENT, None, run_pose(0.05)),
    "PistolAim": (held([k(0, PISTOL_HIP), k(0.14, PISTOL_HIP), k(0.3, PISTOL_AIM, CUBIC, OUT_)], 0.6), False, ACTION,
                  UPPER, PISTOL_AIM),
    "PistolKick": ([k(0, PISTOL_AIM), k(0.05, PISTOL_KICK, CUBIC, OUT_), k(0.12, merge(PISTOL_KICK, {"Right Arm": (106, 0, 0)})),
                    k(0.3, PISTOL_AIM)], False, ACTION, UPPER, PISTOL_KICK),
    "Lasso": ([k(0, LASSO_ROUND[0]), k(0.12, LASSO_ROUND[1]), k(0.24, LASSO_ROUND[2]), k(0.36, LASSO_ROUND[3]),
               k(0.48, LASSO_ROUND[0])], True, ACTION, UPPER_ROOT, LASSO_ROUND[1]),
    "LassoThrow": (held([k(0, LASSO_ROUND[1]), k(0.12, LASSO_THROW, CUBIC, OUT_), k(0.4, LASSO_OUT)], 0.6), False, ACTION,
                   None, LASSO_THROW),
    "Yank": (held([k(0, LASSO_OUT), k(0.06, YANK_GRAB), k(0.22, YANK_PULL, CUBIC, OUT_)], 0.5), False, ACTION, None,
             YANK_PULL),
}


def preview_entry(pose):
    solved = solve(pose)
    R, d = solved["Torso"]
    entry = {"root": {"R": R, "d": d}}
    for name in LIMBS:
        entry[JOINT_OF[name]] = solved[name][0]
    for key in BENDS:
        entry[key] = bend(key, pose)  # judge.py's empties of the same names
    return entry


# His duster's tails as the game swings them (JudgeRenderer/Coat with
# Judge.COAT in Shared/Monsters/Judge.luau), for the renders: the angles each
# tail settles on in a pose while he moves at `velocity` (studs a second,
# root space, -Z ahead), without the flutter. Keep this in step with Coat.
COAT = {"gust": 10, "backMost": 118, "forwardMost": 10, "clear": 0.15, "clearLegs": 0.1, "full": 30,
        "curl": 18, "flare": 12, "sideBack": 0.9, "sideBackMost": 70}
FLAP_WIDTH = 1.2  # a side flap's front edge (its hinge) to its back edge
COAT_LENGTH = 1.79  # waist to hem (judge.py COAT_TOP to COAT_HEM)
COAT_BACK = (0.54, -0.95, 0.6)  # the back tail's joint, torso space (s * x)
COAT_FLAP = (1.08, -0.95, -0.6)  # the side flap's joint


def coat_preview(pose, velocity):
    R, d = solve(pose)["Torso"]
    Rt = tr(R)
    speed = min(max(math.sqrt(vdot(velocity, velocity)) / COAT["full"], 0.0), 1.3)
    wind = (-velocity[0], -COAT["gust"] - velocity[1], -velocity[2])
    size = math.sqrt(vdot(wind, wind))
    out = {}
    for side, s in (("Right", 1), ("Left", -1)):
        dw = tuple(c / size for c in wind) if size > 1e-3 else (0.0, -1.0, 0.0)
        back_at = (s * COAT_BACK[0], COAT_BACK[1], COAT_BACK[2])
        flap_at = (s * COAT_FLAP[0], COAT_FLAP[1], COAT_FLAP[2])
        pivot = vadd(d, apply(R, back_at))
        if pivot[1] + COAT_LENGTH * dw[1] < GROUND + COAT["clear"]:
            dy = max(-1.0, min(1.0, (GROUND + COAT["clear"] - pivot[1]) / COAT_LENGTH))
            h = (dw[0], 0.0, dw[2])
            if math.hypot(h[0], h[2]) < 0.05:
                back = apply(R, (0.0, 0.0, 1.0))
                h = (back[0], 0.0, back[2])
            n = math.hypot(h[0], h[2]) or 1.0
            r = math.sqrt(max(0.0, 1 - dy * dy))
            dw = (h[0] / n * r, dy, h[2] / n * r)
        dl = apply(Rt, dw)
        rx = -math.atan2(dl[2], -dl[1])
        if rx > math.pi / 2:
            rx -= 2 * math.pi
        rz = math.asin(max(-0.5, min(0.5, dl[0])))
        # behind this side's knee and heel, the flap outside them
        Rleg = mul(angles(*pose.get(f"{side} Leg", (0, 0, 0))), bend(f"{side} Knee", pose))
        knee = vadd(vadd(d, apply(R, (s * 1.0, -1.0, 0.0))), apply(angles(*pose.get(f"{side} Leg", (0, 0, 0))),
                                                                   (-s * 0.5, KNEE_Y, 0.0)))
        need_back = need_out = -math.inf
        for y in (0.0, -SHIN):
            behind = vsub(apply(Rt, vsub(vadd(knee, apply(Rleg, (0.0, y, 0.54))), d)), back_at)
            if behind[1] < 0:
                need_back = max(need_back, math.atan2(behind[2] + COAT["clearLegs"], -behind[1]))
            outside = vsub(apply(Rt, vsub(vadd(knee, apply(Rleg, (s * 0.54, y, 0.0))), d)), flap_at)
            if outside[1] < 0:
                need_out = max(need_out, math.atan2(s * outside[0] + COAT["clearLegs"], -outside[1]))
        rx = max(-math.radians(COAT["backMost"]), min(math.radians(COAT["forwardMost"]), min(rx, -need_back)))
        rz += s * math.radians(4) * speed
        flare = max(0.0, min(math.radians(60), max(math.radians(COAT["flare"]) * min(speed, 1.0), need_out)))
        flap_rx = max(-math.radians(COAT["sideBackMost"]), min(math.radians(5), rx * COAT["sideBack"]))
        flap_pivot = vadd(d, apply(R, flap_at))
        for _ in range(16):  # tipped back while its hem would be in the ground
            turned = mul(R, angles(math.degrees(flap_rx), 0, math.degrees(s * flare)))
            low = min(flap_pivot[1] + apply(turned, (0.0, -COAT_LENGTH, z))[1] for z in (0.0, FLAP_WIDTH))
            if low >= GROUND + COAT["clear"] or flap_rx <= -math.radians(COAT["sideBackMost"]):
                break
            flap_rx = max(flap_rx - math.radians(5), -math.radians(COAT["sideBackMost"]))
        out[f"{side} Coat Back"] = angles(math.degrees(rx), 0, math.degrees(rz))
        out[f"{side} Coat Tail"] = angles(-COAT["curl"] * speed, 0, 0)
        out[f"{side} Coat Side"] = angles(math.degrees(flap_rx), 0, math.degrees(s * flare))
    return out


# The anime pass's key poses, for the Blender check (side and three-quarter
# views), each with the velocity the coat is shown in.
RUN_V, WALK_V = (0.0, 0.0, -29.0), (0.0, 0.0, -12.0)  # Judge.CHASE.speed; a walk
EXTRA = [("run_down", run_pose(0.0), RUN_V), ("run_stamp", run_pose(0.05), RUN_V),
         ("run_mid", run_pose(0.11), RUN_V), ("run_push", run_pose(0.2), RUN_V), ("run_air", run_pose(0.3), RUN_V),
         ("run_knee", run_pose(0.58 - RUN_STEP), RUN_V),
         ("leap_crouch", LEAP_CROUCH, (0, 0, 0)), ("leap_coil", LEAP_COIL, (0, 0, 0)),
         ("leap_spring", LEAP_SPRING, (0, 45, -40)), ("leap_tuck", LEAP_TUCK, (0, 5, -45)),
         ("leap_cock", LEAP_COCK, (0, -45, -40)), ("leap_smash", LEAP_SMASH, (0, 0, 0)),
         ("leap_rise", LEAP_RISE, (0, 0, 0)), ("stomp_lift", STOMP_LIFT, (0, 0, 0)),
         ("stomp_down", STOMP_DOWN, (0, 0, 0)), ("walk_pass", walk_pose(1, 1), WALK_V),
         ("stand", REST, (0, 0, 0))]


def report_contacts():
    """How far each planted sole is off the ground and where the smash's
    fists end (R6 studs: 0 is on the ground)."""
    for name, pose, _ in EXTRA:
        p = fk(pose)
        print(f"{name:12s} soles {p['Right sole'][1] - GROUND:+.3f} {p['Left sole'][1] - GROUND:+.3f}  "
              f"fists {p['Right fist'][1] - GROUND:+.3f} {p['Left fist'][1] - GROUND:+.3f}  "
              f"knees {pose.get('Right Knee', 0):5.1f} {pose.get('Left Knee', 0):5.1f}")
    slide = []
    for i in range(5):  # the right foot's stance: it should stay put on the ground
        u = 0.05 * i
        sole = fk(run_pose(u))["Right sole"]
        slide.append((round(sole[2] - RUN_SPEED * u, 3), round(sole[1] - GROUND, 3)))
    print("run: the planted right sole (z less the root's travel, height):", slide)
    print(f"RUN_SPEED {RUN_SPEED:.2f} R6 studs a second at speed 1: Judge.RUN_STRIDE = {RUN_SPEED:.2f} * SCALE; "
          f"a step every {RUN_SPEED * RUN_STEP:.2f} R6 studs")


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
    print("pistol muzzle (pistol aim)", arm_point(PISTOL_AIM, "Right", (0, -1.45, -0.05)))
    print("right hand (lasso, top of the swing)", arm_point(LASSO_ROUND[1], "Right", (0, -1, 0)))
    print("right hand (lasso thrown)", arm_point(LASSO_THROW, "Right", (0, -1, 0)))


def main():
    os.makedirs(PREVIEW, exist_ok=True)
    preview = []
    for name, (keys, loop, priority, only, shown) in CLIPS.items():
        write_clip(name, keys, loop, priority, only)
        preview.append({"name": name, "pose": preview_entry(shown)})
    with open(os.path.join(PREVIEW, "poses.json"), "w", encoding="utf-8") as f:
        json.dump(preview, f)
    with open(os.path.join(PREVIEW, "anime.json"), "w", encoding="utf-8") as f:
        json.dump([{"name": n, "pose": preview_entry(p), "side": True, "coat": coat_preview(p, v)}
                   for n, p, v in EXTRA], f)
    for n, p, v in EXTRA:  # the back tail as shown: degrees back from hanging straight down
        m = coat_preview(p, v)["Right Coat Back"]
        print(f"coat {n:12s} back tail {math.degrees(math.atan2(m[2][1], m[1][1])):6.1f}")
    print(f"wrote {len(CLIPS)} clips to {OUT}")
    report_points()
    report_contacts()


if __name__ == "__main__":
    main()
