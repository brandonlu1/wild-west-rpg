"""Shared pieces for the weapon and tool clips (2026-12-01).

Builds on tools/animations/make_clips.py (same pose format, same rig facts)
and adds what held weapons need:

  fk(pose)                 exact forward kinematics on the measured R15 rig
                           (rig_r15.json), so a grip, a muzzle or a blade tip
                           can be checked where Roblox will really put it
  reach(...)               an arm with its wrist on a point (Newton, as
                           make_clips.arm_reaching), left arms by mirror
  point_hand(...)          turns the hand so the held item's grip -Z runs
                           along `forward` with its +Y toward `up`
  hold(...)                both together: the item's GRIP POINT on a spot,
                           pointing a given way (iterated, since the grip
                           sits 0.289 past the wrist along the hand)
  support(...)             the other hand on a point of the item (a rifle's
                           forend, a shovel's shaft)
  wrist_bends              how far each clip bends a wrist, for checking

Grip space is Roblox's RightGripAttachment / LeftGripAttachment: -Z out of
the fist along the hand (a gun's muzzle, a blade's point), +Y the item's top
(a gun's sights, a blade's spine). Props are boxes in that space.

Every clip is registered with `clip(...)`: its keys plus what the previews
need (which props are held when, shots, swings, throws).
"""
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))

import make_clips as mc  # noqa: E402
from make_clips import (  # noqa: E402,F401
    P, ZERO, NEUTRAL, merge, mirror, matrix, _mul, _apply, _transpose, _euler, _unit, _cross,
    whole_chest, arm_reaching, wrist_of, leg_at, pinned_legs, leg_to, sole_height, loose_arm, smooth,
    _between, _nearest_shape, LINEAR, CONSTANT, CUBIC, IN, OUT_, INOUT, IDLE, MOVEMENT, ACTION,
    ACTION2, ACTION3, ACTION4, ARMS, AHEAD, RIG_GROUND,
)

with open(os.path.join(HERE, "rig_r15.json"), encoding="utf-8") as f:
    RIG = json.load(f)

JOINTS_ALL = list(mc.JOINTS)
UPPER = ARMS | {"UpperTorso", "Head"}
LEGS = {"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot"}

# parents before children
FK_ORDER = ["LowerTorso", "UpperTorso", "Head",
            "RightUpperArm", "RightLowerArm", "RightHand", "LeftUpperArm", "LeftLowerArm", "LeftHand",
            "RightUpperLeg", "RightLowerLeg", "RightFoot", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot"]
IDENTITY = [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]]
GRIP_POS = RIG["grips"]["RightGripAttachment"]["pos"]
GRIP_R = matrix(RIG["grips"]["RightGripAttachment"]["rx"], 0.0, 0.0)
GRIP_PAST_WRIST = RIG["joints"]["RightHand"]["c1"][1] - GRIP_POS[1]  # 0.289


def vadd(a, b):
    return [a[i] + b[i] for i in range(3)]


def vsub(a, b):
    return [a[i] - b[i] for i in range(3)]


def vscale(a, s):
    return [a[i] * s for i in range(3)]


def dot(a, b):
    return sum(a[i] * b[i] for i in range(3))


def fk(pose):
    """{part: (R, p)} in root space (the HumanoidRootPart at the origin),
    exactly as Roblox poses it: Part1 = Part0 * C0 * Transform * C1:Inverse()."""
    out = {"HumanoidRootPart": (IDENTITY, [0.0, 0.0, 0.0])}
    for joint in FK_ORDER:
        j = RIG["joints"][joint]
        R0, p0 = out[j["p0"]]
        v = pose.get(joint, ZERO)
        Rt = matrix(v[0], v[1], v[2])
        local = vadd(vadd(j["c0"], v[3:6]), _apply(Rt, [-c for c in j["c1"]]))
        out[joint] = (_mul(R0, Rt), vadd(p0, _apply(R0, local)))
    return out


def grip_frame(parts, side):
    """The grip attachment of one hand: (R, p) in root space."""
    R, p = parts[side + "Hand"]
    return _mul(R, GRIP_R), vadd(p, _apply(R, GRIP_POS))


def grip_point(parts, side, local):
    """A point given in that hand's grip space, in root space."""
    R, p = grip_frame(parts, side)
    return vadd(p, _apply(R, local))


def frame_from(forward, up):
    """The grip rotation (root space) whose -Z is `forward` and +Y is as near
    `up` as it can be."""
    z = [-c for c in _unit(forward)]
    up = _unit(up)
    y = vsub(up, vscale(z, dot(up, z)))
    if math.sqrt(dot(y, y)) < 1e-6:
        y = vsub([0.0, 0.0, 1.0], vscale(z, z[2]))
    y = _unit(y)
    x = _cross(y, z)
    return [[x[0], y[0], z[0]], [x[1], y[1], z[1]], [x[2], y[2], z[2]]]


def lean(pelvis, chest):
    """Hips and chest pose entries."""
    return {"LowerTorso": tuple(pelvis), "UpperTorso": P(rx=chest[0], ry=chest[1], rz=chest[2])}


def _mirror_pelvis(p):
    return (p[0], -p[1], -p[2], -p[3], p[4], p[5])


ARM_MISSES = []  # (studs) how far a solve left a wrist from its target, for checking


def _solve_from(total, wrist, start, pelvis, prior, lam=2e-5):
    """Damped least squares on (raise, out, bend, twist): the wrist onto
    `wrist`, with a light pull toward `prior` so the free spin of the arm
    stays near the shape asked for."""
    q = list(start)
    for _ in range(60):
        at = wrist_of(total, q, pelvis)
        miss = [wrist[i] - at[i] for i in range(3)]
        J = []
        for k in range(4):
            n = list(q)
            n[k] += 1e-3
            m = wrist_of(total, n, pelvis)
            J.append([(m[i] - at[i]) / 1e-3 for i in range(3)])
        # normal equations (J^T J + lam I) dq = J^T miss + lam (prior - q)
        A = [[sum(J[a][i] * J[b][i] for i in range(3)) + (lam if a == b else 0.0) for b in range(4)] for a in range(4)]
        y = [sum(J[a][i] * miss[i] for i in range(3)) + lam * (prior[a] - q[a]) for a in range(4)]
        dq = _solve4(A, y)
        big = max(abs(v) for v in dq)
        s = min(1.0, 15.0 / big) if big > 0 else 1.0
        q = [q[k] + s * dq[k] for k in range(4)]
        q[2] = max(2.0, min(150.0, q[2]))
        if big < 1e-5:
            break
    at = wrist_of(total, q, pelvis)
    return tuple(q), math.dist(at, wrist)


def _solve4(A, y):
    M = [row[:] + [y[i]] for i, row in enumerate(A)]
    for c in range(4):
        p = max(range(c, 4), key=lambda r: abs(M[r][c]))
        M[c], M[p] = M[p], M[c]
        if abs(M[c][c]) < 1e-12:
            return [0.0] * 4
        for r in range(4):
            if r != c:
                f = M[r][c] / M[c][c]
                M[r] = [M[r][k] - f * M[c][k] for k in range(5)]
    return [M[i][4] / M[i][i] for i in range(4)]


def solve_arm(total, wrist, guess, pelvis):
    best = None
    starts = [guess] + [(guess[0] + dr, guess[1] + do, guess[2], guess[3] + dt)
                        for dr, do, dt in ((30, 0, 0), (-30, 0, 0), (0, -40, 30), (0, 30, -30), (20, -60, 45))]
    for s in starts:
        q, miss = _solve_from(total, wrist, s, pelvis, guess)
        dev = sum((q[k] - guess[k]) ** 2 for k in range(4))
        score = (round(miss, 3), dev)
        if best is None or score < best[0]:
            best = (score, q)
        if miss < 1e-3 and s is guess:
            break
    ARM_MISSES.append(best[0][0])
    return best[1]


def reach(side, pelvis, chest, wrist, guess, free="out"):
    """The arm (upper arm and elbow entries) with its wrist on `wrist` (root
    space), or as near as a straight arm gets. `chest` is the UpperTorso's own
    angles (on top of the hips). Returns (entries, shape); `shape` is the
    solver's (raise, out, bend, twist), the next solve's best guess."""
    if side == "Left":
        pelvis = _mirror_pelvis(pelvis)
        chest = (chest[0], -chest[1], -chest[2])
        wrist = (-wrist[0], wrist[1], wrist[2])
    total = whole_chest(pelvis, chest)
    waist = mc._pelvis_point(pelvis, mc.RIG_WAIST)
    shoulder = vadd(waist, _apply(matrix(*total), mc.RIG_SHOULDER))
    to = vsub(wrist, shoulder)
    far = math.sqrt(dot(to, to))
    if far > 1.62:
        wrist = vadd(shoulder, vscale(to, 1.62 / far))
    elif far < 0.55:
        wrist = vadd(shoulder, vscale(to, 0.55 / max(far, 1e-6)))
    guess = tuple(guess) + (0.0,) * (4 - len(guess))
    shape = solve_arm(total, wrist, guess, pelvis)
    upper = _euler(_mul(_transpose(matrix(*total)), matrix(shape[0], shape[3], shape[1])))
    entries = {"RightUpperArm": P(rx=upper[0], ry=upper[1], rz=upper[2]), "RightLowerArm": P(rx=shape[2])}
    return (mirror(entries) if side == "Left" else entries), shape


def shaped(side, pelvis, chest, shape):
    """An arm in a plain (raise, out, bend[, twist]) shape, meant in root
    space like make_clips.gun_arm (the left one mirrored)."""
    raise_, out, bend = shape[:3]
    twist = shape[3] if len(shape) > 3 else 0.0
    sp = pelvis if side == "Right" else _mirror_pelvis(pelvis)
    sc = chest if side == "Right" else (chest[0], -chest[1], -chest[2])
    total = whole_chest(sp, sc)
    upper = _euler(_mul(_transpose(matrix(*total)), matrix(raise_, twist, out)))
    entries = {"RightUpperArm": P(rx=upper[0], ry=upper[1], rz=upper[2]), "RightLowerArm": P(rx=bend)}
    return mirror(entries) if side == "Left" else entries


def point_hand(pose, side, forward, up):
    """The hand entry that turns `side`'s grip to point along `forward`, its
    +Y toward `up`, given the rest of the arm in `pose`."""
    parts = fk(pose)
    Rlower, _ = parts[side + "LowerArm"]
    want = _mul(frame_from(forward, up), _transpose(GRIP_R))
    local = _euler(_mul(_transpose(Rlower), want))
    return {side + "Hand": P(rx=local[0], ry=local[1], rz=local[2])}


def hold(side, pelvis, chest, grip, forward, up, guess, free="out", rounds=4):
    """The arm and hand with the held item's grip point on `grip` (root
    space), pointing along `forward`, top toward `up`. Returns (entries,
    shape). The wrist is GRIP_PAST_WRIST behind the grip along the hand."""
    f = _unit(forward)
    wrist = vsub(grip, vscale(f, GRIP_PAST_WRIST))
    base = lean(pelvis, chest)
    shape = guess
    for _ in range(rounds):
        arm, shape = reach(side, pelvis, chest, wrist, shape, free)
        pose = merge(base, arm)
        hand = point_hand(pose, side, f, up)
        pose = merge(pose, hand)
        got = grip_frame(fk(pose), side)[1]
        miss = vsub(grip, got)
        if math.sqrt(dot(miss, miss)) < 2e-3:
            break
        wrist = vadd(wrist, miss)
    return merge(arm, hand), shape


def support(side, pelvis, chest, point, guess, palm=(0.0, -1.0, 0.0), along=None, free="out"):
    """A hand steadying an item at `point`: the grip point of the hand on it.
    The hand's grip -Z runs along `along` when given (a shaft held in the fist)
    and otherwise along the forearm; `palm` is where the hand's grip +Y faces
    (for a hand under a forend, down, so the palm is up against the wood)."""
    f = along
    entries, shape = None, guess
    for _ in range(3):
        if f is None:
            # the grip point carries on past the wrist along the forearm
            if entries is None:
                arm, shape = reach(side, pelvis, chest, point, shape, free)
            else:
                arm = entries
            pose = merge(lean(pelvis, chest), arm)
            parts = fk(pose)
            Rl, pl = parts[side + "LowerArm"]
            fore = _apply(Rl, [0.0, -1.0, 0.0])
        else:
            fore = f
        wrist = vsub(point, vscale(_unit(fore), GRIP_PAST_WRIST))
        entries, shape = reach(side, pelvis, chest, wrist, shape, free)
    pose = merge(lean(pelvis, chest), entries)
    parts = fk(pose)
    Rl, _ = parts[side + "LowerArm"]
    fore = _apply(Rl, [0.0, -1.0, 0.0]) if f is None else f
    hand = point_hand(pose, side, fore, palm)
    return merge(entries, hand), shape


def legs(pelvis, right, left, turnout=-6.0, guesses=None):
    """Both feet planted: right/left = (x, z, sole pitch) of each ankle,
    the left given as its real position (make_clips.pinned_legs wants it
    mirrored)."""
    guesses = guesses if guesses is not None else {"right": (20.0, 4.0, -40.0), "left": (20.0, 4.0, -40.0)}
    return pinned_legs(tuple(pelvis), right, (-left[0], left[1], left[2]), turnout, guesses)


def wrist_bend(pose, side):
    """Degrees between the forearm's line and the hand's (roll about the
    forearm doesn't count: a forearm turns that way freely)."""
    v = pose.get(side + "Hand", ZERO)
    R = matrix(v[0], v[1], v[2])
    return math.degrees(math.acos(max(-1.0, min(1.0, R[1][1]))))


# --- props: boxes in grip space ------------------------------------------------
# Each box: (size, centre, rotation degrees (rx, ry, rz), colour). `tip` is
# the point effects come from (a muzzle, a blade's point). `stow`: where it
# rides when not in a hand, relative to a body part.
STEEL = (58, 62, 74)
DARK = (34, 34, 40)
WOOD = (150, 88, 44)
WOOD_DARK = (104, 58, 30)
BRASS = (222, 170, 58)
LEATHER = (112, 66, 36)
ROPE = (214, 178, 112)
RED = (196, 46, 40)
SILVER = (196, 204, 214)
GLASS = (96, 196, 170)
GLOW = (255, 214, 92)
CLOTH = (78, 104, 140)

PROPS = {
    "pistol": {
        "boxes": [((0.2, 0.62, 0.28), (0, -0.14, 0.1), (-18, 0, 0), WOOD),
                  ((0.28, 0.34, 0.5), (0, 0.26, -0.1), (0, 0, 0), STEEL),
                  ((0.14, 0.14, 0.95), (0, 0.33, -0.8), (0, 0, 0), STEEL),
                  ((0.08, 0.16, 0.1), (0, 0.48, 0.17), (0, 0, 0), STEEL)],
        "tip": (0, 0.33, -1.3),
    },
    # lever-action repeater: stock back along +Z to the shoulder, barrel and
    # magazine tube ahead, brass receiver, the lever loop under the grip
    "rifle": {
        "boxes": [((0.2, 0.3, 0.55), (0, -0.02, 0.32), (8, 0, 0), WOOD),
                  ((0.26, 0.5, 0.45), (0, -0.14, 0.78), (14, 0, 0), WOOD),
                  ((0.26, 0.36, 0.7), (0, 0.12, -0.2), (0, 0, 0), BRASS),
                  ((0.14, 0.14, 2.0), (0, 0.22, -1.5), (0, 0, 0), STEEL),
                  ((0.12, 0.12, 1.6), (0, 0.06, -1.3), (0, 0, 0), STEEL),
                  ((0.22, 0.16, 0.7), (0, 0.06, -0.9), (0, 0, 0), WOOD_DARK),
                  ((0.06, 0.06, 0.42), (0, -0.2, -0.05), (0, 0, 0), STEEL),
                  ((0.06, 0.2, 0.06), (0, -0.12, -0.25), (0, 0, 0), STEEL)],
        "tip": (0, 0.22, -2.5),
        "stow": ("UpperTorso", (0.15, 0.1, 0.62), (0, 0, -142)),
    },
    # side-by-side double: two barrels, a short wood forend, a steel action
    "shotgun": {
        "boxes": [((0.24, 0.32, 0.5), (0, -0.03, 0.3), (8, 0, 0), WOOD),
                  ((0.28, 0.52, 0.45), (0, -0.15, 0.74), (14, 0, 0), WOOD),
                  ((0.3, 0.36, 0.42), (0, 0.12, -0.12), (0, 0, 0), STEEL),
                  ((0.15, 0.15, 1.55), (0.08, 0.22, -1.1), (0, 0, 0), DARK),
                  ((0.15, 0.15, 1.55), (-0.08, 0.22, -1.1), (0, 0, 0), DARK),
                  ((0.3, 0.14, 0.6), (0, 0.08, -0.7), (0, 0, 0), WOOD_DARK)],
        "tip": (0, 0.22, -1.88),
        "stow": ("UpperTorso", (-0.15, 0.1, 0.62), (0, 0, 142)),
    },
    # the shotgun broken open: the barrels hinged down 40 degrees at the action
    "shotgun_open": {
        "boxes": [((0.24, 0.32, 0.5), (0, -0.03, 0.3), (8, 0, 0), WOOD),
                  ((0.28, 0.52, 0.45), (0, -0.15, 0.74), (14, 0, 0), WOOD),
                  ((0.3, 0.36, 0.42), (0, 0.12, -0.12), (0, 0, 0), STEEL),
                  ((0.15, 0.15, 1.55), (0.08, -0.32, -0.83), (-40, 0, 0), DARK),
                  ((0.15, 0.15, 1.55), (-0.08, -0.32, -0.83), (-40, 0, 0), DARK),
                  ((0.3, 0.14, 0.6), (0, -0.33, -0.5), (-40, 0, 0), WOOD_DARK)],
        "tip": (0, -0.82, -1.45),
    },
    "sawedoff": {
        "boxes": [((0.26, 0.5, 0.4), (0, -0.2, 0.2), (30, 0, 0), WOOD),
                  ((0.3, 0.36, 0.42), (0, 0.12, -0.12), (0, 0, 0), STEEL),
                  ((0.15, 0.15, 0.9), (0.08, 0.22, -0.75), (0, 0, 0), DARK),
                  ((0.15, 0.15, 0.9), (-0.08, 0.22, -0.75), (0, 0, 0), DARK),
                  ((0.3, 0.14, 0.45), (0, 0.08, -0.55), (0, 0, 0), WOOD_DARK)],
        "tip": (0, 0.22, -1.2),
    },
    "shell": {"boxes": [((0.14, 0.14, 0.3), (0, 0, -0.1), (0, 0, 0), RED)], "tip": (0, 0, -0.25)},
    "cartridge": {"boxes": [((0.08, 0.08, 0.22), (0, 0, -0.08), (0, 0, 0), BRASS)], "tip": (0, 0, -0.2)},
    # Bowie knife, forward grip: handle in the fist, blade out along -Z
    "knife": {
        "boxes": [((0.14, 0.2, 0.42), (0, 0, 0.0), (0, 0, 0), LEATHER),
                  ((0.36, 0.1, 0.06), (0, 0.02, -0.24), (0, 0, 0), BRASS),
                  ((0.05, 0.22, 0.78), (0, 0.0, -0.66), (0, 0, 0), SILVER),
                  ((0.05, 0.12, 0.2), (0, -0.05, -1.1), (-28, 0, 0), SILVER)],
        "tip": (0, -0.08, -1.18),
    },
    # the same knife in a reverse grip: blade out of the thumb side (+Z)
    "knife_rev": {
        "boxes": [((0.14, 0.2, 0.42), (0, 0, 0.0), (0, 0, 0), LEATHER),
                  ((0.36, 0.1, 0.06), (0, 0.02, 0.24), (0, 0, 0), BRASS),
                  ((0.05, 0.22, 0.78), (0, 0.0, 0.66), (0, 0, 0), SILVER),
                  ((0.05, 0.12, 0.2), (0, -0.05, 1.1), (28, 0, 0), SILVER)],
        "tip": (0, -0.08, 1.18),
        "stow": ("LowerTorso", (0.0, 0.0, 0.6), (90, 0, 90)),
    },
    # cavalry saber: a long, slightly curved blade, brass basket guard
    "saber": {
        "boxes": [((0.14, 0.2, 0.5), (0, 0, 0.04), (0, 0, 0), LEATHER),
                  ((0.18, 0.42, 0.1), (0, -0.12, -0.24), (0, 0, 0), BRASS),
                  ((0.08, 0.1, 0.5), (0, -0.28, 0.0), (0, 0, 0), BRASS),
                  ((0.05, 0.2, 1.4), (0, 0.0, -0.98), (0, 0, 0), SILVER),
                  ((0.05, 0.18, 1.1), (0, 0.08, -2.2), (5, 0, 0), SILVER)],
        "tip": (0, 0.14, -2.75),
        "stow": ("LowerTorso", (-1.08, -0.1, 0.1), (-120, 0, 0)),
    },
    "dynamite": {
        "boxes": [((0.24, 0.24, 0.78), (0, 0, -0.1), (0, 0, 0), RED),
                  ((0.26, 0.26, 0.08), (0, 0, -0.32), (0, 0, 0), (236, 226, 200)),
                  ((0.04, 0.04, 0.22), (0, 0.0, -0.6), (0, 0, 0), DARK)],
        "tip": (0, 0, -0.72),
    },
    "throwing_knife": {
        "boxes": [((0.1, 0.14, 0.3), (0, 0, 0.0), (0, 0, 0), DARK),
                  ((0.04, 0.16, 0.55), (0, 0, -0.42), (0, 0, 0), SILVER)],
        "tip": (0, 0, -0.72),
    },
    # lasso: the coil in the left hand and the loop spun in the right
    "lasso_coil": {
        "boxes": [((0.12, 0.7, 0.7), (0.1, -0.2, 0.0), (0, 0, 0), ROPE)],
        "tip": (0, -0.2, 0),
    },
    "lasso_loop": {"ring": (1.25, 0.09, ROPE), "tip": (0, 0, -1.25)},
    "pick": {
        "boxes": [((0.16, 0.16, 2.3), (0, 0, -0.65), (0, 0, 0), WOOD),
                  ((0.18, 1.4, 0.2), (0, 0.0, -1.75), (0, 0, 0), STEEL),
                  ((0.14, 0.3, 0.16), (0, 0.78, -1.75), (0, 0, 0), STEEL),
                  ((0.14, 0.3, 0.16), (0, -0.78, -1.75), (0, 0, 0), STEEL)],
        "tip": (0, 0.9, -1.75),
        "stow": ("UpperTorso", (0.2, 0.1, 0.62), (0, 0, -150)),
    },
    "shovel": {
        "boxes": [((0.15, 0.15, 2.4), (0, 0, -0.75), (0, 0, 0), WOOD),
                  ((0.42, 0.1, 0.12), (0, 0, 0.42), (0, 0, 0), WOOD_DARK),
                  ((0.7, 0.08, 0.8), (0, 0, -2.25), (0, 0, 0), STEEL)],
        "tip": (0, 0, -2.6),
    },
    "goldpan": {
        "boxes": [((1.6, 0.1, 1.6), (0, 0.15, -0.8), (0, 0, 0), STEEL),
                  ((1.6, 0.22, 0.1), (0, 0.24, -1.6), (0, 0, 0), STEEL),
                  ((1.6, 0.22, 0.1), (0, 0.24, 0.0), (0, 0, 0), STEEL),
                  ((0.1, 0.22, 1.6), (0.8, 0.24, -0.8), (0, 0, 0), STEEL),
                  ((0.1, 0.22, 1.6), (-0.8, 0.24, -0.8), (0, 0, 0), STEEL),
                  ((0.7, 0.04, 0.6), (0, 0.22, -0.8), (0, 0, 0), (130, 112, 84))],
        "tip": (0, 0.3, -0.8),
    },
    "lantern": {
        "boxes": [((0.06, 0.4, 0.06), (0, 0, -0.2), (0, 0, 0), DARK),
                  ((0.5, 0.1, 0.5), (0, 0, -0.45), (0, 0, 0), DARK),
                  ((0.38, 0.5, 0.38), (0, 0, -0.75), (0, 0, 0), GLOW),
                  ((0.5, 0.12, 0.5), (0, 0, -1.04), (0, 0, 0), DARK)],
        "tip": (0, 0, -0.75),
    },
    "spyglass": {
        "boxes": [((0.26, 0.26, 0.6), (0, 0, -0.1), (0, 0, 0), BRASS),
                  ((0.2, 0.2, 0.5), (0, 0, -0.6), (0, 0, 0), BRASS),
                  ((0.16, 0.16, 0.4), (0, 0, -0.98), (0, 0, 0), BRASS)],
        "tip": (0, 0, -1.2),
    },
    "lockpick": {
        "boxes": [((0.08, 0.08, 0.3), (0, 0, 0), (0, 0, 0), DARK),
                  ((0.03, 0.03, 0.4), (0, 0, -0.35), (0, 0, 0), SILVER)],
        "tip": (0, 0, -0.55),
    },
    "tension": {
        "boxes": [((0.03, 0.03, 0.4), (0, 0, -0.2), (0, 0, 0), SILVER),
                  ((0.03, 0.12, 0.03), (0, 0.05, -0.4), (0, 0, 0), SILVER)],
        "tip": (0, 0, -0.4),
    },
    "tonic": {
        "boxes": [((0.3, 0.3, 0.5), (0, 0, -0.05), (0, 0, 0), GLASS),
                  ((0.14, 0.14, 0.22), (0, 0, -0.38), (0, 0, 0), GLASS),
                  ((0.12, 0.12, 0.1), (0, 0, -0.52), (0, 0, 0), WOOD)],
        "tip": (0, 0, -0.5),
    },
    "beartrap": {
        "boxes": [((1.3, 0.08, 1.3), (0, 0, 0), (0, 0, 0), DARK),
                  ((1.3, 0.3, 0.06), (0, 0.12, -0.62), (0, 0, 0), STEEL),
                  ((1.3, 0.3, 0.06), (0, 0.12, 0.62), (0, 0, 0), STEEL),
                  ((0.3, 0.05, 0.3), (0, 0.06, 0), (0, 0, 0), BRASS)],
        "tip": (0, 0.1, 0),
    },
    "bedroll": {
        "boxes": [((1.3, 0.45, 0.45), (0, 0, -0.1), (0, 0, 0), CLOTH),
                  ((0.08, 0.5, 0.5), (0.4, 0, -0.1), (0, 0, 0), LEATHER),
                  ((0.08, 0.5, 0.5), (-0.4, 0, -0.1), (0, 0, 0), LEATHER)],
        "tip": (0, 0, -0.1),
    },
    "bedroll_open": {
        "boxes": [((1.4, 0.08, 3.0), (0, 0, 0), (0, 0, 0), CLOTH),
                  ((1.4, 0.3, 0.4), (0, 0.1, 1.3), (0, 0, 0), (180, 170, 150))],
        "tip": (0, 0, 0),
    },
    "campfire": {
        "boxes": [((0.9, 0.18, 0.18), (0, 0.09, 0), (0, 45, 0), WOOD_DARK),
                  ((0.9, 0.18, 0.18), (0, 0.09, 0), (0, -45, 0), WOOD_DARK),
                  ((0.35, 0.55, 0.35), (0, 0.4, 0), (0, 45, 0), (255, 140, 40))],
        "tip": (0, 0.5, 0),
    },
}

CLIPS = []
SEEN = set()


def clip(name, keys, *, loop, priority, only=None, group, label, desc, props=(), events=(), base=None,
         lua=None, speed=None):
    """Register a clip.
    props: [(prop, [(t, where), ...])], where is "R"/"L" (that hand's grip),
           "R@x,y,z,rx,ry,rz" / "L@..." (the prop's origin at that offset in
           the hand's grip space), "stow", "hide", "ground:x,y,z,ry" (root
           space, for things set down)
    events: [(t, kind, info)]: kind "shot" (info = prop), "swing" (info =
           (prop, t_end)), "throw" (info = prop), "hit" (info = (x, y, z))
    base: the clip playing underneath in the preview (for upper-body clips)
    lua: what the game needs to know (shot times and so on), as text for Config
    """
    assert name not in SEEN, name
    SEEN.add(name)
    CLIPS.append(dict(name=name, keys=keys, loop=loop, priority=priority, only=only, group=group, label=label,
                      desc=desc, props=list(props), events=list(events), base=base, lua=lua, speed=speed))


def K(t, pose, style=CUBIC, direction=OUT_):
    return (round(t, 4), pose, style, direction)


def hold_key(t, pose):
    """A held pose (Linear into the next key: copy the pose at both ends)."""
    return (round(t, 4), pose, LINEAR, IN)


def snap(t, pose):
    """Arrive fast and settle: CubicV2 Out into the next key."""
    return (round(t, 4), pose, CUBIC, OUT_)


def head(rx=0.0, ry=0.0, rz=0.0):
    return {"Head": P(rx=rx, ry=ry, rz=rz)}


def stand():
    """The rest pose with soft knees (planted feet), for clips that start or
    end standing."""
    pel = (0.0, 0.0, 0.0, 0.0, -0.04, 0.0)
    return merge({"LowerTorso": pel}, legs(pel, (0.5, 0.0, 0.0), (-0.5, 0.0, 0.0), -4.0))
