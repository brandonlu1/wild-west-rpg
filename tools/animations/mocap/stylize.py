"""Anime timing and posing on top of a mocap clip (user, 2026-12-14: the mocap roll, jump
and dashes were "TOO realistic and doesn't fit the anime style anymore"; the hand-keyed
ones before them were "pretty cartoony and weird").

The mocap keeps the body mechanics (where the weight goes, how the limbs swing and land);
on top come two laws of the anime-movement-animation skill:

  snap, then hold  The key poses are the motion's extremes: the frames where the body
                   nearly stops. Between two of them the clip is retimed to cover most of
                   the way at once and ease into the next pose, which then holds while it
                   settles (a moving hold, never frozen). Frames the game times something
                   on (a roll's contact and run-out) are pinned as key poses, so they keep
                   their time. `snap` is the ease's power: 1
                   keeps the mocap's timing; at 3 the body covers 58% of the way in the
                   first quarter of the time and its last 13% in the second half. Each
                   stretch snaps only as hard as the skill's limit allows: no joint turns
                   more than TURN_LIMIT degrees in one 60 fps frame.
  pushed poses     Every joint above the feet turns further from the rig's rest pose (its
                   rotation scaled about its own axis by `push`), then the body is set back
                   on its ground, so a crouch goes deeper, a lean further, a swing wider.

Key poses, retiming and pushing work on make_clips keys: (time, poses, style, direction),
one a frame, as convert.keys() returns them.
"""
import math
from dataclasses import dataclass

import convert as cv
import make_clips as mc

FEW_DEGREES = 1e-3  # radians: a rotation this small has no axis worth scaling
MAX_PUSHED = 160.0  # degrees: no push takes a joint past this; joints already past it stay as they are
UNPUSHED = {"LeftFoot", "RightFoot"}  # the feet carry the ground contact
STUDS_AS_DEGREES = 30.0  # weighs the hips' travel against the joints' turning when finding the still frames
SPEED_SMOOTHING = (0.25, 0.5, 0.25)
MIN_HOLD_GAP = 0.08  # seconds of clip time between two key poses at least
TURN_LIMIT = 45.0  # degrees a joint may turn in one 60 fps frame (anime-movement-animation: never over 45)
SNAP_STEPS = 12  # halvings when searching for the hardest snap under the limit


@dataclass(frozen=True)
class Style:
    label: str
    snap: float  # the ease's power between key poses (1: the mocap's own timing)
    push: float  # how far poses turn from rest (1: the mocap's own poses)


def _rotation(angles):
    return mc.matrix(*angles[:3])


def _angle_between(A, B):
    R = mc._mul(mc._transpose(A), B)
    cos = (R[0][0] + R[1][1] + R[2][2] - 1.0) / 2.0
    return math.degrees(math.acos(max(-1.0, min(1.0, cos))))


def _speeds(keys):
    """How fast the whole body moves at each key, in degrees a second (smoothed)."""
    rotations = [{j: _rotation(pose[j]) for j in mc.JOINTS} for _, pose, _, _ in keys]
    gaps = []
    for i in range(len(keys) - 1):
        dt = keys[i + 1][0] - keys[i][0]
        if dt <= 0:
            raise ValueError(f"keys out of order at {keys[i][0]:.4f} s")
        turn = sum(_angle_between(rotations[i][j], rotations[i + 1][j]) for j in mc.JOINTS)
        a, b = keys[i][1]["LowerTorso"][3:], keys[i + 1][1]["LowerTorso"][3:]
        travel = math.dist(a, b) * STUDS_AS_DEGREES
        gaps.append((turn + travel) / dt)
    raw = [gaps[0]] + [(gaps[i - 1] + gaps[i]) / 2 for i in range(1, len(gaps))] + [gaps[-1]]
    w0, w1, w2 = SPEED_SMOOTHING
    return [w0 * raw[max(0, i - 1)] + w1 * raw[i] + w2 * raw[min(len(raw) - 1, i + 1)] for i in range(len(raw))]


def key_poses(keys, pinned=()):
    """Indices of the key poses: the first and last keys, the pinned ones, and every key
    where the body is slowest locally, at least MIN_HOLD_GAP from the others (the slower
    one wins a clash; pins always win)."""
    last = len(keys) - 1
    if any(not 0 < i < last for i in pinned):
        raise ValueError(f"pinned keys {pinned} must lie inside 1..{last - 1}")
    speed = _speeds(keys)
    stills = [i for i in range(1, last) if speed[i] < speed[i - 1] and speed[i] <= speed[i + 1]]
    chosen = sorted({0, last, *pinned})
    for i in sorted(stills, key=lambda i: speed[i]):
        t = keys[i][0]
        if all(abs(t - keys[c][0]) >= MIN_HOLD_GAP for c in chosen):
            chosen.append(i)
    return sorted(chosen)


def _eased(t, t0, t1, snap):
    s = (t - t0) / (t1 - t0)
    return t0 + (t1 - t0) * (1.0 - (1.0 - min(1.0, max(0.0, s))) ** (1.0 / snap))


def retimer(times, snaps):
    """The clip time each mocap time moves to: between key poses at `times` the way is
    covered fast and eased into the next (s = 1 - (1 - u)^snap, inverted), one snap per
    stretch."""
    def when(t):
        for (t0, t1), snap in zip(zip(times, times[1:]), snaps):
            if t <= t1 + 1e-9:
                return t if t <= t0 else _eased(t, t0, t1, snap)
        return t

    return when


def _hardest_snap(stretch, snap):
    """The largest snap up to `snap` that keeps the stretch under TURN_LIMIT."""
    t0, t1 = stretch[0][0], stretch[-1][0]

    def worst(p):
        return worst_turn([(_eased(t, t0, t1, p), pose, e, d) for t, pose, e, d in stretch])[0]

    if worst(snap) <= TURN_LIMIT:
        return snap
    if worst(1.0) > TURN_LIMIT:
        return 1.0  # the motion itself is that fast: leave its timing alone
    low, high = 1.0, snap
    for _ in range(SNAP_STEPS):
        middle = (low + high) / 2
        low, high = (middle, high) if worst(middle) <= TURN_LIMIT else (low, middle)
    return low


def _pushed_rotation(angles, push):
    R = _rotation(angles)
    cos = (R[0][0] + R[1][1] + R[2][2] - 1.0) / 2.0
    theta = math.acos(max(-1.0, min(1.0, cos)))
    if theta < FEW_DEGREES or math.degrees(theta) >= MAX_PUSHED:
        return angles[:3]
    target = math.radians(min(math.degrees(theta) * push, MAX_PUSHED))
    s = 2.0 * math.sin(theta)
    axis = ((R[2][1] - R[1][2]) / s, (R[0][2] - R[2][0]) / s, (R[1][0] - R[0][1]) / s)
    x, y, z = axis
    c, n = math.cos(target), math.sin(target)
    k = 1.0 - c
    M = [[c + x * x * k, x * y * k - z * n, x * z * k + y * n],
         [y * x * k + z * n, c + y * y * k, y * z * k - x * n],
         [z * x * k - y * n, z * y * k + x * n, c + z * z * k]]
    return mc._euler(M)


def pushed(pose, push, root_too, grounded):
    """The pose with every joint above the feet turned `push` times as far from rest.
    root_too also pushes the hips' own lean (not for a roll: it turns a full circle).
    grounded sets the body back on the ground the mocap pose stood on."""
    out = {}
    for joint, value in pose.items():
        if joint in UNPUSHED or (joint == "LowerTorso" and not root_too):
            out[joint] = value
        else:
            out[joint] = (*_pushed_rotation(value, push), *value[3:])
    if grounded:
        rx, ry, rz, x, y, z = out["LowerTorso"]
        out["LowerTorso"] = (rx, ry, rz, x, y + cv._lowest_corner(pose) - cv._lowest_corner(out), z)
    return out


def stylized(keys, style, *, root_too=True, grounded=True, pinned=()):
    """The clip with the style's timing and poses, and the retimer, so moments measured
    on the mocap (a contact, a release) can be moved with it. `pinned` are key indices
    whose time must not move."""
    if style.snap == 1.0 and style.push == 1.0:
        return keys, lambda t: t
    posed = [(t, pushed(pose, style.push, root_too, grounded), easing, direction)
             for t, pose, easing, direction in keys]
    poses = key_poses(keys, pinned)
    snaps = [_hardest_snap(posed[a:b + 1], style.snap) for a, b in zip(poses, poses[1:])]
    when = retimer([keys[i][0] for i in poses], snaps)
    return [(when(t), pose, easing, direction) for t, pose, easing, direction in posed], when


def worst_turn(keys):
    """The most any joint turns in one 60 fps frame anywhere in the clip, and where."""
    worst = (0.0, None, 0.0)
    for (t0, a, _, _), (t1, b, _, _) in zip(keys, keys[1:]):
        for j in mc.JOINTS:
            per_frame = _angle_between(_rotation(a[j]), _rotation(b[j])) / ((t1 - t0) * 60.0)
            if per_frame > worst[0]:
                worst = (per_frame, j, t0)
    return worst
