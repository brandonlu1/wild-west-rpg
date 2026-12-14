"""Kimodo motions (kimodo_export.py JSON) as make_clips keys for the R15 rig.

Each R15 part is aimed along its bone in the motion: an upper arm from the shoulder to the
elbow, a shin from the knee to the ankle, the chest up its spine with its width along the
shoulders. An elbow or knee bends about the part's X axis (make_clips: lower arm rx+,
lower leg rx-), so that axis is the limb's hinge. The hinge is read from frames where the
limb is bent and kept in the limb root's own frame (the motion's world rotation of the
shoulder or hip), so a straight limb keeps its twist instead of guessing it.

The motion's proportions are not R15's, so only angles are copied. Lengths are scaled by
leg length, and the hips are then set so the body's lowest point tracks the motion's
lowest point: the feet stay on the ground, and a roll stays on its back.

Root modes:
  grounded  the hips ride over the ground as in the motion, less the root's travel (the
            game's push moves the HumanoidRootPart, so the clip stays in place)
  airborne  the hips stay at the HumanoidRootPart, which Roblox's jump carries
"""
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "weapons"))

from common import RIG, fk  # noqa: E402  (exact forward kinematics on the measured R15 rig)
import make_clips as mc  # noqa: E402  (common put tools/animations on the path)

R15_LEG = mc.RIG_THIGH + mc.RIG_SHIN  # studs, hip to ankle
FLOOR_SKIN = 0.05  # meters: SOMA's lowest joints sit about this far above the skin that touches the floor
BENT = math.sin(math.radians(20))  # a limb bent less than this gives no hinge reading
UP = (0.0, 1.0, 0.0)

# (part, root joint, middle joint, end joint, hinge sign). make_clips bends an elbow with
# rx+ (the forearm swings forward) and a knee with rx- (the shin swings back).
LIMBS = [
    ("RightUpperArm", "RightArm", "RightForeArm", "RightHand", 1.0),
    ("LeftUpperArm", "LeftArm", "LeftForeArm", "LeftHand", 1.0),
    ("RightUpperLeg", "RightLeg", "RightShin", "RightFoot", -1.0),
    ("LeftUpperLeg", "LeftLeg", "LeftShin", "LeftFoot", -1.0),
]


def sub(a, b):
    return tuple(a[i] - b[i] for i in range(3))


def add(a, b):
    return tuple(a[i] + b[i] for i in range(3))


def scale(a, s):
    return tuple(v * s for v in a)


def dot(a, b):
    return sum(a[i] * b[i] for i in range(3))


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def length(a):
    return math.sqrt(dot(a, a))


def unit(a):
    n = length(a)
    if n < 1e-9:
        raise ValueError(f"cannot aim along a zero vector {a}")
    return scale(a, 1.0 / n)


def mid(a, b):
    return scale(add(a, b), 0.5)


def columns(x, y, z):
    """Row-major matrix whose columns are the part's X, Y and Z axes."""
    return [[x[i], y[i], z[i]] for i in range(3)]


def aimed(x_hint, y):
    """A part frame with +Y along `y` and +X as close to `x_hint` as that allows."""
    Y = unit(y)
    X = unit(sub(x_hint, scale(Y, dot(x_hint, Y))))
    return columns(X, Y, cross(X, Y))


def apply(M, v):
    return tuple(sum(M[i][k] * v[k] for k in range(3)) for i in range(3))


def apply_t(M, v):
    return tuple(sum(M[k][i] * v[k] for k in range(3)) for i in range(3))


def yaw(M):
    """Radians a frame is turned about +Y (its X axis read in the ground plane)."""
    return math.atan2(-M[2][0], M[0][0])


def turned(M, angle):
    """M turned `angle` radians about the world's +Y."""
    c, s = math.cos(angle), math.sin(angle)
    return mc._mul([[c, 0.0, s], [0.0, 1.0, 0.0], [-s, 0.0, c]], M)


class Motion:
    """One exported Kimodo sample: positions in Roblox axes (meters), 30 frames a second."""

    def __init__(self, name):
        with open(os.path.join(HERE, f"{name}.json"), encoding="utf-8") as f:
            data = json.load(f)
        self.name = name
        self.fps = data["fps"]
        names = data["joints"]
        self.pos = [{n: tuple(p) for n, p in zip(names, frame)} for frame in data["positions"]]
        self.limb_roots = {bone: [[m[0:3], m[3:6], m[6:9]] for m in mats] for bone, mats in data["limbRoots"].items()}
        self.root = [tuple(p) for p in data["root"]]
        self.contacts = data["contacts"]
        self.count = len(self.pos)
        legs = [length(sub(p[f"{s}Leg"], p[f"{s}Shin"])) + length(sub(p[f"{s}Shin"], p[f"{s}Foot"]))
                for p in self.pos for s in ("Left", "Right")]
        self.scale = R15_LEG / (sum(legs) / len(legs))  # studs per meter
        self.hinges = {part: self._calibrate_hinge(part, a, b, c, sign) for part, a, b, c, sign in LIMBS}

    def _calibrate_hinge(self, part, a, b, c, sign):
        """The hinge axis in the limb root's frame, averaged over every bent frame."""
        total = (0.0, 0.0, 0.0)
        for f, p in enumerate(self.pos):
            bend = cross(unit(sub(p[b], p[a])), unit(sub(p[c], p[b])))
            if length(bend) > BENT:
                total = add(total, apply_t(self.limb_roots[a][f], scale(unit(bend), sign)))
        if length(total) < 1e-6:
            raise ValueError(f"{self.name}: {part} is never bent, so its hinge can't be read")
        return unit(total)

    def lowest(self, f):
        return min(p[1] for p in self.pos[f].values())

    def heading(self, f):
        """The HumanoidRootPart's frame: upright, facing where the hips face at frame f."""
        p = self.pos[f]
        right = sub(p["RightLeg"], p["LeftLeg"])
        return aimed((right[0], 0.0, right[2]), UP)

    def part_frames(self, f):
        """World frame of every R15 part at frame f."""
        p = self.pos[f]
        out = {
            "LowerTorso": aimed(sub(p["RightLeg"], p["LeftLeg"]), sub(p["Spine1"], p["Hips"])),
            "UpperTorso": aimed(sub(p["RightShoulder"], p["LeftShoulder"]), sub(p["Neck1"], p["Chest"])),
            "Head": aimed(sub(p["RightEye"], p["LeftEye"]), sub(p["HeadEnd"], p["Head"])),
        }
        for part, a, b, c, _ in LIMBS:
            hinge = apply(self.limb_roots[a][f], self.hinges[part])
            lower = part.replace("Upper", "Lower")
            out[part] = aimed(hinge, sub(p[a], p[b]))
            out[lower] = aimed(hinge, sub(p[b], p[c]))
            side = "Right" if part.startswith("Right") else "Left"
            if "Arm" in part:
                along = sub(p[c], p[f"{side}HandMiddle1"])  # +Y runs from the knuckles to the wrist
                index_side = sub(p[f"{side}HandIndex1"], p[f"{side}HandPinky1"])  # R15 hands have the index finger at -Z
                out[f"{side}Hand"] = aimed(cross(along, scale(index_side, -1.0)), along)
            else:
                toes = unit(sub(p[c], p[f"{side}ToeBase"]))  # +Z runs from the toes back to the ankle
                x = unit(sub(hinge, scale(toes, dot(hinge, toes))))
                out[f"{side}Foot"] = columns(x, cross(toes, x), toes)
        return out


def _local_pose(frames, heading, offset):
    pose = {}
    for joint in mc.JOINTS:
        parent = mc.PARENT[joint]
        above = heading if parent == "HumanoidRootPart" else frames[parent]
        rx, ry, rz = mc._euler(mc._mul(mc._transpose(above), frames[joint]))
        pose[joint] = (rx, ry, rz, *(offset if joint == "LowerTorso" else (0.0, 0.0, 0.0)))
    return pose


def _lowest_corner(pose):
    """Lowest point of the R15 body (part boxes) in root space."""
    low = math.inf
    for part, (R, centre) in fk(pose).items():
        if part == "HumanoidRootPart":
            continue
        hx, hy, hz = (s / 2 for s in RIG["parts"][part]["size"])
        for sx in (-hx, hx):
            for sy in (-hy, hy):
                for sz in (-hz, hz):
                    low = min(low, centre[1] + apply(R, (sx, sy, sz))[1])
    return low


def pose_at(motion, f, heading, root="grounded", anchor=None):
    """make_clips pose for frame f. `anchor` is the point (meters) the HumanoidRootPart
    stands over: the motion's own smoothed root by default."""
    frames = motion.part_frames(f)
    if root == "airborne":
        return _local_pose(frames, heading, (0.0, 0.0, 0.0))
    if root != "grounded":
        raise ValueError(f"unknown root mode {root!r}")
    p = motion.pos[f]
    hips = mid(p["LeftLeg"], p["RightLeg"])
    over = motion.root[f] if anchor is None else anchor
    drift = apply_t(heading, scale(sub(hips, over), motion.scale))
    pose = _local_pose(frames, heading, (drift[0], 0.0, drift[2]))
    target = mc.RIG_GROUND + max(0.0, motion.scale * (motion.lowest(f) - FLOOR_SKIN))
    lift = target - _lowest_corner(pose)
    rx, ry, rz, x, _, z = pose["LowerTorso"]
    pose["LowerTorso"] = (rx, ry, rz, x, lift, z)
    return pose


def keys(motion, first, last, *, anchors=None, root="grounded", heading_frame=None, anchor=None, unwind=False):
    """Keys for frames first..last, one a frame, Linear between them.

    anchors: (motion seconds from `first`, clip seconds) pairs that retime the clip
    piecewise linearly, so a game clip can be shorter than real time where it needs to be.
    Without them the clip plays at real time.
    unwind: take out the motion's net turn from `first` to `last` a little each frame, so
    the clip ends facing the way it started (the game's facing doesn't turn with it)."""
    heading = motion.heading(first if heading_frame is None else heading_frame)
    net_turn = 0.0
    if unwind:
        net_turn = yaw(motion.heading(last)) - yaw(motion.heading(first))
        net_turn = (net_turn + math.pi) % (2 * math.pi) - math.pi
    span = (last - first) / motion.fps
    warp = anchors or [(0.0, 0.0), (span, span)]
    if warp[0] != (0.0, 0.0) or abs(warp[-1][0] - span) > 1e-6:
        raise ValueError(f"anchors must run from (0, 0) to the span's end ({span:.3f} s), got {warp}")

    def retime(s):
        for (s0, t0), (s1, t1) in zip(warp, warp[1:]):
            if s <= s1 + 1e-9:
                return t0 + (t1 - t0) * (s - s0) / (s1 - s0)
        raise ValueError(f"time {s} is past the anchors")

    fixed = None if anchor != "first" else motion.root[first]
    out = []
    for f in range(first, last + 1):
        share = (f - first) / (last - first) if last > first else 0.0
        pose = pose_at(motion, f, turned(heading, net_turn * share), root, fixed)
        out.append((retime((f - first) / motion.fps), pose, mc.LINEAR, mc.IN))
    return out


def travel(motion, first, last, heading_frame=None):
    """Studs the smoothed root has moved along the heading's forward (-Z) and right (+X),
    per frame from `first`: what the game's push has to match."""
    heading = motion.heading(first if heading_frame is None else heading_frame)
    start = motion.root[first]
    out = []
    for f in range(first, last + 1):
        d = apply_t(heading, scale(sub(motion.root[f], start), motion.scale))
        out.append((round((f - first) / motion.fps, 4), round(-d[2], 3), round(d[0], 3)))
    return out
