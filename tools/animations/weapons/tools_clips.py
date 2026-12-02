"""Tools: the jobs that aren't fighting (the Tools and weapons page).

Lasso, gold pan, pick, shovel, lantern, spyglass, lockpicks, bear trap,
field tonic and camp kit. Same rules as the weapons: purposeful motion that
snaps and holds, anticipation before the big beats, bent elbows and knees,
planted feet. Circular work (the lasso, the pan) is sampled from a smooth
cycle into evenly spaced Linear keys so it never stops at a key.
"""
import math

from common import (P, ZERO, NEUTRAL, merge, mirror, matrix, clip, K, hold_key, snap, head, lean, hold, support,
                    reach, shaped, point_hand, fk, grip_point, leg_at, sole_height, legs, stand, vadd, vsub, vscale,
                    dot, _unit, _apply, _between, smooth, loose_arm, PROPS, LINEAR, CUBIC, IN, OUT_, INOUT, ACTION,
                    ACTION2, UPPER, ROPE, DARK, STEEL, GLASS, WOOD, LEATHER, CLOTH)
import make_clips as mc  # (on the path once common is imported)
import common
from common import wrist_bend, grip_frame, _cross, IDLE

import os

# TOOLS_ONLY=ClipA,ClipB solves just those clips (a quick loop while posing);
# unset, every clip is built.
_ONLY = {n for n in os.environ.get("TOOLS_ONLY", "").split(",") if n}


def wanted(*names):
    return not _ONLY or any(n in _ONLY for n in names)


UP = (0.0, 1.0, 0.0)
GROUND = mc.RIG_GROUND
WRIST_MOST = 55.0
STARTS = ((60.0, -20.0, 90.0, 0.0), (20.0, -10.0, 30.0, 0.0), (130.0, 10.0, 100.0, 0.0), (40.0, 40.0, 60.0, 0.0),
          (-30.0, 10.0, 110.0, 20.0))


def _hold_best(side, pelvis, chest, grip, forward, up, guess, most=WRIST_MOST):
    """common.hold from several arm shapes: the one on the spot with the straightest wrist."""
    best = None
    for start in (tuple(guess),) + STARTS:
        entries, shape = common.hold(side, pelvis, chest, grip, forward, up, start)
        pose = merge(lean(pelvis, chest), entries)
        miss = math.dist(grip_frame(fk(pose), side)[1], grip)
        score = (round(miss, 2), wrist_bend(pose, side))
        if best is None or score < best[0]:
            best = (score, entries, shape)
        if best[0][0] < 0.02 and best[0][1] <= most:
            break
    return best[1], best[2], best[0]


def hold(side, pelvis, chest, grip, forward, up, guess, free="out", most=WRIST_MOST):
    """common.hold that never breaks the wrist: when the item can't point
    along `forward` within WRIST_MOST of the forearm, it points as near as the
    wrist allows (the item turns a little instead of the hand snapping)."""
    before = len(common.ARM_MISSES)
    want = _unit(forward)
    entries, shape, score = _hold_best(side, pelvis, chest, grip, want, up, guess, most)
    for _ in range(3):
        if score[1] <= most + 3.0:
            break
        pose = merge(lean(pelvis, chest), entries)
        f = toward(forearm_dir(pose, side), want, most)
        entries, shape, score = _hold_best(side, pelvis, chest, grip, f, up, shape, most)
    del common.ARM_MISSES[before:]
    common.ARM_MISSES.append(score[0])
    return entries, shape


def support(side, pelvis, chest, point, guess, palm=(0.0, -1.0, 0.0), along=None, free="out"):
    """common.support, the `along` turned toward the forearm when it would break the wrist."""
    before = len(common.ARM_MISSES)
    entries, shape = common.support(side, pelvis, chest, point, guess, palm=palm, along=along)
    if along is not None:
        for _ in range(3):
            pose = merge(lean(pelvis, chest), entries)
            if wrist_bend(pose, side) <= WRIST_MOST + 3.0:
                break
            a = toward(forearm_dir(pose, side), along, WRIST_MOST)
            entries, shape = common.support(side, pelvis, chest, point, shape, palm=palm, along=a)
    tail = common.ARM_MISSES[before:]
    del common.ARM_MISSES[before:]
    common.ARM_MISSES.append(tail[-1] if tail else 0.0)
    return entries, shape


def held_fwd(pelvis, chest, entries, side="Right"):
    """Where the item in `side`'s hand really points (grip -Z), after any wrist limit."""
    R, _ = grip_frame(fk(merge(lean(pelvis, chest), entries)), side)
    return _apply(R, (0.0, 0.0, -1.0))


# --- helpers ----------------------------------------------------------------------

def shoulder_at(side, pelvis, chest):
    """The shoulder joint in root space for these hips and chest."""
    from make_clips import whole_chest
    sp = pelvis if side == "Right" else common._mirror_pelvis(pelvis)
    sc = chest if side == "Right" else (chest[0], -chest[1], -chest[2])
    s = vadd(mc._pelvis_point(sp, mc.RIG_WAIST), _apply(matrix(*whole_chest(sp, sc)), mc.RIG_SHOULDER))
    return s if side == "Right" else (-s[0], s[1], s[2])


def head_point(pose, local):
    R, p = fk(pose)["Head"]
    return vadd(p, _apply(R, local))


def head_dir(pose, local):
    R, _ = fk(pose)["Head"]
    return _apply(R, local)


def forearm_dir(pose, side):
    R, _ = fk(pose)[side + "LowerArm"]
    return _apply(R, [0.0, -1.0, 0.0])


def toward(a, b, deg):
    """Unit vector a turned `deg` degrees toward unit vector b."""
    a, b = _unit(a), _unit(b)
    ang = math.acos(max(-1.0, min(1.0, dot(a, b))))
    if ang < 1e-6:
        return a
    t = min(1.0, math.radians(deg) / ang)
    s = math.sin(ang)
    return _unit([(math.sin((1 - t) * ang) * a[i] + math.sin(t * ang) * b[i]) / s for i in range(3)])


def hand_limited(pose, side, ideal, up, most=52.0):
    """The hand pointing along `ideal`, unless that cocks the wrist more than
    `most` degrees; then as near it as the wrist allows."""
    fore = forearm_dir(pose, side)
    ang = math.degrees(math.acos(max(-1.0, min(1.0, dot(_unit(ideal), fore)))))
    f = ideal if ang <= most else toward(fore, ideal, most)
    return point_hand(pose, side, f, up), f


def cyc(fn, period, n, style=LINEAR, direction=IN):
    """A seamless loop: n evenly spaced keys from fn(u), u in [0, 1), and the
    first pose again at the end."""
    poses = [fn(i / n) for i in range(n)]
    keys = [K(period * i / n, poses[i], style, direction) for i in range(n)]
    keys.append(K(period, poses[0], style, direction))
    return keys


def kneel(pelvis, g, right=(0.5, 0.85, -75.0), left=(0.62, -0.8, 0.0), turnout=-8.0):
    """Down on the right knee, its foot behind on the toes, the left foot flat
    ahead (make_clips' Deadeye kneel; `left` given the right-leg way)."""
    return mc.pinned_legs(tuple(pelvis), right, left, turnout, g)


def g_legs():
    return {"right": (20.0, 4.0, -40.0), "left": (20.0, 4.0, -40.0)}


def loose_left(back=4.0, out=7.0, bend=18.0):
    return mirror(loose_arm(back, out, bend))


# --- props of our own -----------------------------------------------------------------

PROPS["lasso_loop"] = {"ring": (0.95, 0.09, ROPE), "tip": (0, 0, -0.95)}
# the rope running from a roped steer to the hands (laid in root space)
PROPS["rope_line"] = {"boxes": [((0.09, 0.09, 7.0), (0, 0, -3.0), (0, 0, 0), ROPE)], "tip": (0, 0, -6.5)}
# the pan held by its right rim: the dish reaches to the left (-X)
PROPS["goldpan"] = {
    "boxes": [((1.5, 0.08, 1.5), (-0.72, -0.04, 0.0), (0, 0, 0), STEEL),
              ((1.5, 0.22, 0.08), (-0.72, 0.06, -0.75), (0, 0, 0), STEEL),
              ((1.5, 0.22, 0.08), (-0.72, 0.06, 0.75), (0, 0, 0), STEEL),
              ((0.08, 0.22, 1.5), (0.03, 0.06, 0.0), (0, 0, 0), STEEL),
              ((0.08, 0.22, 1.5), (-1.47, 0.06, 0.0), (0, 0, 0), STEEL),
              ((0.7, 0.04, 0.6), (-0.72, 0.02, 0.0), (0, 0, 0), (130, 112, 84)),
              ((0.16, 0.06, 0.12), (-0.6, 0.05, 0.1), (0, 0, 0), (255, 214, 92))],
    "tip": (-0.72, 0.1, 0.0),
}
# a lantern hangs from its bail: the body below the fist along grip -Y
PROPS["lantern"] = {
    "boxes": [((0.06, 0.36, 0.06), (0, -0.18, 0), (0, 0, 0), DARK),
              ((0.5, 0.1, 0.5), (0, -0.4, 0), (0, 0, 0), DARK),
              ((0.38, 0.5, 0.38), (0, -0.7, 0), (0, 0, 0), (255, 214, 92)),
              ((0.5, 0.12, 0.5), (0, -1.0, 0), (0, 0, 0), DARK)],
    "tip": (0, -0.7, 0),
}
PROPS["tonic_open"] = {
    "boxes": [((0.3, 0.3, 0.5), (0, 0, -0.05), (0, 0, 0), GLASS),
              ((0.14, 0.14, 0.22), (0, 0, -0.38), (0, 0, 0), GLASS)],
    "tip": (0, 0, -0.5),
}
PROPS["bedroll"] = {
    "boxes": [((1.3, 0.45, 0.45), (0, 0, 0), (0, 0, 0), CLOTH),
              ((0.08, 0.5, 0.5), (0.4, 0, 0), (0, 0, 0), LEATHER),
              ((0.08, 0.5, 0.5), (-0.4, 0, 0), (0, 0, 0), LEATHER)],
    "tip": (0, 0, 0),
    "stow": ("UpperTorso", (0.0, 0.72, 0.5), (0, 0, 0)),
}
PROPS["match"] = {"boxes": [((0.05, 0.05, 0.3), (0, 0, -0.1), (0, 0, 0), WOOD),
                            ((0.09, 0.09, 0.09), (0, 0, -0.27), (0, 0, 0), (255, 140, 40))],
                  "tip": (0, 0, -0.27)}



# =================================================================================================
# Round 2 (12-01): every utility is a small set of clips with big, whole-body
# moves. Each contact snaps in, overshoots a touch and holds for 2-3 frames
# (the anime freeze), with a deep wind-up before it and a follow-through
# after. Feet stay planted unless the clip steps.
# =================================================================================================

def reach_best(side, pelvis, chest, wrist, g, key):
    """reach() from several arm shapes: the nearest-reaching one (the last
    shape first, so neighbouring keys keep the same elbow when they can)."""
    best = None
    for start in (tuple(g[key]),) + STARTS:
        before = len(common.ARM_MISSES)
        out, shape = reach(side, pelvis, chest, wrist, start)
        miss = common.ARM_MISSES[-1]
        del common.ARM_MISSES[before:]
        if best is None or miss < best[0] - 1e-3:
            best = (miss, out, shape)
        if miss < 0.02:
            break
    common.ARM_MISSES.append(best[0])
    g[key] = best[2]
    return best[1]


def tip_at(pose, local, side="Right"):
    """A point on the held item (grip space), in root space, for events."""
    return tuple(round(v, 2) for v in grip_point(fk(pose), side, local))


def stand_legs(pelvis, g, right=(0.5, 0.0, 0.0), left=(-0.5, 0.0, 0.0), turnout=-4.0):
    return legs(pelvis, right, left, turnout, g)


def both_loose(back=4.0, out=7.0, bend=18.0):
    return merge(mirror(loose_left(back, out, bend)), loose_left(back, out, bend))


def kneel_g():
    return {"right": (40.0, 4.0, -110.0), "left": (70.0, 4.0, -100.0)}


STAND = (0.0, 0.0, 0.0, 0.0, -0.04, 0.0)
KNEEL = (-6.0, 0.0, 0.0, 0.0, -0.95, 0.0)


def ft(x, z, pitch=0.0):
    """A foot for legs(): (x, z) is where the ankle sits with the foot flat.
    Heel up (pitch -) keeps the toe where the flat foot's toe was; toes up
    (pitch +) keeps the heel, so rising onto the toes doesn't slide the foot."""
    a = math.radians(abs(pitch))
    h, half = mc.RIG_ANKLE_HEIGHT, mc.RIG_FOOT_HALF
    if pitch < 0:
        z -= half * (1 - math.cos(a)) + h * math.sin(a)
    elif pitch > 0:
        z += half * (1 - math.cos(a)) + h * math.sin(a)
    return (x, z, pitch)


def _ankle(at):
    x, z = at[0], at[1]
    pitch = at[2] if len(at) > 2 else 0.0
    lift = at[3] if len(at) > 3 else 0.0
    if lift <= 0.0:
        x, z, pitch = ft(x, z, pitch)
    return (x, sole_height(pitch) + lift, z), pitch


def foot(side, pelvis, g, at, turn=-6.0):
    """One leg. at = (x, z[, pitch[, lift]]): the flat foot's ankle at (x, z),
    the sole pitched (- heel up on the toes), and `lift` studs off the ground
    (0: planted). g is the {"right", "left"} guesses dict."""
    ankle, pitch = _ankle(at)
    yaw = turn if side == "Right" else -turn
    key = side.lower()
    last = g[key]
    # a deep-folded leg with the knee out needs the thigh turned in (make_clips' leg_ik note); the
    # sole keeps its own root-space yaw whatever the thigh does
    for t in (turn, turn + 10.0, turn + 20.0, turn + 35.0):
        for seed in (last, (40.0, 4.0, -80.0), (80.0, 6.0, -130.0), (20.0, 0.0, -30.0), (100.0, 10.0, -150.0)):
            g[key] = seed
            try:
                return leg_at(side, pelvis, ankle, t, g, (pitch, yaw, 0.0))
            except ValueError:
                continue
    g[key] = last
    return leg_at(side, pelvis, ankle, turn, g, (pitch, yaw, 0.0))  # raises: the foot can't reach


LEG_REACH = 1.9  # hip to ankle with the knee just off straight
LEG_FOLD = 1.0  # and with it folded as far as the solver goes reliably


def settle(pelvis, r, l):
    """The hips lowered just enough for both feet to reach their spots."""
    pelvis = list(pelvis)
    for _ in range(60):
        Rp = matrix(*pelvis[:3])
        step = 0.0
        for side, at in (("Right", r), ("Left", l)):
            ankle, _ = _ankle(at)
            hip = _apply(Rp, (mc.RIG_HIP[0] * (1 if side == "Right" else -1), 0.0, 0.0))
            hip = [mc.RIG_ROOT_JOINT[i] + pelvis[3 + i] + hip[i] for i in range(3)]
            d = math.dist(hip, ankle)
            if d > LEG_REACH:
                step = -0.02
            elif d < LEG_FOLD:
                step = 0.02
        if not step:
            break
        pelvis[4] += step
    return tuple(pelvis)


def feet(pelvis, g, r, l, turn=-6.0):
    """Both legs, each foot as `foot` takes it."""
    return merge(foot("Right", pelvis, g, r, turn), foot("Left", pelvis, g, l, turn))


def offset_from(pose, side, R_obj, p_obj):
    """The "R@..."/"L@..." place that holds a prop at (R_obj, p_obj) (root
    space) in `side`'s hand for this pose, so it can ride along from there."""
    from common import _transpose, _mul, _euler
    Rg, pg = grip_frame(fk(pose), side)
    Rt = _transpose(Rg)
    off = _apply(Rt, vsub(p_obj, pg))
    rx, ry, rz = _euler(_mul(Rt, R_obj))
    return "%s@%.3f,%.3f,%.3f,%.2f,%.2f,%.2f" % (side[0], off[0], off[1], off[2], rx, ry, rz)


def roll_about(axis, v, deg):
    """v turned `deg` degrees about the unit `axis` (Rodrigues)."""
    a = math.radians(deg)
    k = _unit(axis)
    c, s = math.cos(a), math.sin(a)
    kxv = _cross(k, v)
    kdv = dot(k, v)
    return [v[i] * c + kxv[i] * s + k[i] * kdv * (1 - c) for i in range(3)]


PROPS["nugget"] = {"boxes": [((0.2, 0.15, 0.17), (0, 0, -0.1), (0, 0, 0), (255, 214, 92))], "tip": (0, 0, -0.1)}
PROPS["relic"] = {"boxes": [((0.5, 0.36, 0.36), (0, 0, -0.22), (0, 0, 0), (120, 84, 52)),
                            ((0.54, 0.08, 0.4), (0, 0.19, -0.22), (0, 0, 0), (222, 170, 58))],
                  "tip": (0, 0, -0.22)}
PROPS["piggin"] = {"boxes": [((0.05, 0.05, 1.0), (0, 0, -0.45), (0, 0, 0), ROPE)], "tip": (0, 0, -0.9)}


# --- lasso ------------------------------------------------------------------------------
# The loop spun flat over the head on a wide circle; the shoulders, chest and
# head roll round with it. The coil rides in the left hand at the chest.

LASSO_SPIN = 0.6
LASSO_CENTRE = (0.36, 2.12, -0.08)  # the circle the right wrist runs round
LASSO_RADIUS = 0.52
LASSO_COIL = (-0.35, -0.05, -0.78)  # the coil's grip in front of the chest
# The loop rides on the hand turned a quarter turn (grip -Z up the forearm,
# the loop's centre along grip +Y), so it lies flat while the wrist stays
# nearly straight.
LASSO_MOUNT = "R@0,0,0,90,0,0"


def coil_hand(chest, g, pelvis=NEUTRAL, bob=(0.0, 0.0, 0.0)):
    at = vadd(vadd(LASSO_COIL, (pelvis[3], pelvis[4], pelvis[5])), bob)
    arm, g["l"] = hold("Left", pelvis, chest, at, (0.35, -0.55, -0.75), (0.0, 0.3, -1.0), g["l"])
    return arm


def spin_chest(u):
    th = 2 * math.pi * u
    # the hand ahead (sin -1): right shoulder round, chest turned left; the
    # whole chest rolls the other way to the loop (a side lean that goes round)
    return (6.0 + 6.0 * math.sin(th), 10.0 - 22.0 * math.sin(th), -9.0 * math.cos(th))


def lasso_spin_pose(u, g, chest=None, pelvis=NEUTRAL, radius=LASSO_RADIUS):
    th = 2 * math.pi * u
    chest = spin_chest(u) if chest is None else chest
    centre = vadd(LASSO_CENTRE, (pelvis[3], pelvis[4], pelvis[5]))
    wrist = vadd(centre, (radius * math.cos(th), 0.08 * math.sin(2 * th), radius * math.sin(th)))
    arm = reach_best("Right", pelvis, chest, wrist, g, "r")
    pose = merge(lean(pelvis, chest), arm)
    inward = (-math.cos(th + 0.6), -0.08, -math.sin(th + 0.6))  # the loop's centre, a little behind the hand
    hand, _ = hand_limited(pose, "Right", UP, inward, most=55.0)
    bob = (0.05 * math.cos(th), 0.08 * math.sin(th), 0.0)  # the coil hand pumps with the spin
    return merge(pose, hand, head(12.0 + 4.0 * math.sin(th), -16.0 + 16.0 * math.sin(th), 6.0 * math.cos(th)),
                 coil_hand(chest, g, pelvis, bob))


def lasso_spin():
    g = {"r": (150.0, 30.0, 40.0, 0.0), "l": (60.0, -40.0, 90.0, 0.0)}
    lasso_spin_pose(0.0, g)  # warm the guesses so the first key matches the last
    return cyc(lambda u: lasso_spin_pose(u, g), LASSO_SPIN, 12)


if wanted("LassoSpin"):
    clip("LassoSpin", lasso_spin(), loop=True, priority=ACTION2, only=UPPER, group="Tools", label="Lasso spin",
         desc="The loop spun flat over the head on a wide, fast circle; the chest rolls and twists right round with "
              "it, the head following the loop, the coil hand pumping at the chest. Upper body, so it plays over "
              "walking.",
         props=[("lasso_loop", [(0.0, LASSO_MOUNT)]), ("lasso_coil", [(0.0, "L")])], base="AnimeIdle",
         lua='loop mount: CFrame.Angles(math.rad(90), 0, 0) on the right grip (the loop lies flat over the head)')


# The throw, with a big step: the weight sinks back onto the right foot as
# the loop goes round behind, the left knee comes right up, plants a long
# stride ahead, and the whole right side drives through into a deep lunge as
# the loop is cast, up on the right toes with the arm thrown out straight.
LASSO_THROW = 1.5
LASSO_RELEASE = 0.62


def lasso_throw():
    g = {"legs": g_legs(), "r": (150.0, 30.0, 40.0, 0.0), "l": (60.0, -40.0, 90.0, 0.0)}
    R0, L0 = (0.55, 0.1), (-0.5, -0.15)
    R1, L1 = (0.55, 0.1, -34.0), (-0.58, -1.3)  # the stride: left foot far ahead, right heel up

    def cast(pelvis, chest, wrist, fwd, hd):
        at = vadd(wrist, (pelvis[3], pelvis[4], pelvis[5]))
        arm = reach_best("Right", pelvis, chest, at, g, "r")
        pose = merge(lean(pelvis, chest), arm)
        hand, _ = hand_limited(pose, "Right", fwd, UP)
        return merge(pose, hand, head(*hd), coil_hand(chest, g, pelvis))

    p0 = (0.0, 0.0, 0.0, 0.0, -0.06, 0.0)
    lasso_spin_pose(0.0, g, pelvis=p0)
    start = merge(lasso_spin_pose(0.0, g, pelvis=p0), feet(p0, g["legs"], R0, L0, -8.0))
    # sunk back onto the right leg, leaning away, the loop round behind
    p1 = settle((8.0, -20.0, 0.0, 0.14, -0.3, 0.16), R0, L0)
    gather = merge(lasso_spin_pose(0.5, g, chest=(12.0, -24.0, 4.0), pelvis=p1),
                   feet(p1, g["legs"], R0, (L0[0], L0[1], -20.0), -8.0))
    # the left knee right up: the stride loads
    p2 = (10.0, -26.0, 0.0, 0.16, -0.16, 0.18)
    wind = merge(lasso_spin_pose(0.62, g, chest=(16.0, -34.0, 4.0), pelvis=p2),
                 feet(p2, g["legs"], R0, (-0.48, -0.55, 20.0, 0.75), -8.0))
    # planted far ahead, the right side driving through
    p3 = settle((-6.0, -4.0, 0.0, 0.02, -0.46, -0.42), R1, L1)
    drive = merge(cast(p3, (-6.0, -6.0, 0.0), (0.85, 1.75, -0.45), (0.0, 0.6, -1.0), (4.0, 6.0, 0.0)),
                  feet(p3, g["legs"], R1, L1, -8.0))
    # cast: the lunge, the arm thrown out straight
    p4 = settle((-14.0, 18.0, 0.0, -0.06, -0.6, -0.56), R1, L1)
    release = merge(cast(p4, (-14.0, 26.0, 0.0), (0.75, 1.55, -2.05), (0.0, 0.35, -1.0), (16.0, -20.0, 0.0)),
                    feet(p4, g["legs"], R1, L1, -8.0))
    p5 = settle((-18.0, 22.0, 0.0, -0.06, -0.66, -0.62), R1, L1)
    follow = merge(cast(p5, (-18.0, 32.0, 0.0), (0.7, 1.2, -2.25), (0.0, 0.05, -1.0), (20.0, -24.0, 0.0)),
                   feet(p5, g["legs"], R1, L1, -8.0))
    p6 = settle((-8.0, 12.0, 0.0, -0.03, -0.46, -0.46), R1, L1)
    settle_ = merge(cast(p6, (-8.0, 14.0, 0.0), (0.75, 0.75, -1.8), (0.0, -0.2, -1.0), (8.0, -12.0, 0.0)),
                    feet(p6, g["legs"], (R1[0], R1[1], -16.0), L1, -8.0))
    keys = [
        K(0.0, start, LINEAR, IN),
        K(0.22, gather, CUBIC, INOUT),  # sunk back, the loop round behind
        K(0.42, wind, CUBIC, IN),  # left knee right up (anticipation)
        K(0.54, drive, LINEAR, IN),  # stride planted, the right side drives through
        K(LASSO_RELEASE, release, CUBIC, OUT_),  # cast into the lunge
        K(0.7, follow, CUBIC, OUT_),  # overshoot
        K(0.92, follow, CUBIC, INOUT),  # held
        K(LASSO_THROW, settle_, CUBIC, OUT_),
    ]
    return keys


if wanted("LassoThrow"):
    clip("LassoThrow", lasso_throw(), loop=False, priority=ACTION, only=None, group="Tools", label="Lasso throw",
         desc="The loop swung round behind with the weight sunk back onto the right leg, the left knee comes right "
              "up into a long stride, and the whole right side drives through into a deep lunge as the loop is cast, "
              "up on the right toes with the arm thrown out straight and held.",
         props=[("lasso_loop", [(0.0, LASSO_MOUNT), (LASSO_RELEASE, "hide")]), ("lasso_coil", [(0.0, "L")])],
         events=[(LASSO_RELEASE, "throw", "lasso_loop"), (0.54, "swing", ("lasso_loop", LASSO_RELEASE))],
         lua="releaseAt = %.2f (whole body now: it steps; play it standing still)" % LASSO_RELEASE)


# Hauling: heels dug in, two hard yanks a loop, hand over hand. Each yank
# snaps the whole body back against the rope, hips dropping, and holds; then
# it is dragged forward while the other hand reaches far out up the rope.
LASSO_PULL = 1.2
ROPE_X, ROPE_Y = 0.06, 0.0
ROPE_FAR, ROPE_NEAR = -1.12, -0.12


def yank_lean(p):
    """The body's lean back through one yank: snap, overshoot, hold, dragged forward."""
    if p < 0.18:
        return 1.15 * (1 - (1 - p / 0.18) ** 3)
    if p < 0.28:
        return 1.15 - 0.15 * smooth(0.0, 1.0, (p - 0.18) / 0.1)
    if p < 0.45:
        return 1.0
    return 1.0 - smooth(0.0, 1.0, (p - 0.45) / 0.55)


def on_rope(p):
    """One hand's place on the rope through a whole loop (it yanks first)."""
    p %= 1.0
    if p < 0.1:
        s = 1 - (1 - p / 0.1) ** 3
        return (ROPE_X, ROPE_Y, ROPE_FAR + (ROPE_NEAR - ROPE_FAR) * s)
    if p < 0.5:
        return (ROPE_X, ROPE_Y, ROPE_NEAR)
    s = smooth(0.0, 1.0, min(1.0, (p - 0.5) / 0.42))
    return (ROPE_X, ROPE_Y + 0.3 * math.sin(math.pi * s), ROPE_NEAR + (ROPE_FAR - ROPE_NEAR) * s)


PULL_FEET = ((0.6, 0.3), (-0.42, -1.25, 32.0))  # the left heel dug in well ahead, toes up


def lasso_pull_pose(u, g):
    lean_back = yank_lean((2 * u) % 1.0)
    pelvis = settle((4.0 + 24.0 * lean_back, -8.0, 0.0, 0.0, -0.28 - 0.22 * lean_back, 0.02 + 0.14 * lean_back),
                    *PULL_FEET)
    chest = (-6.0 + 22.0 * lean_back, 4.0 - 6.0 * lean_back, 0.0)
    lg = feet(pelvis, g["legs"], *PULL_FEET, turn=-10.0)
    out = merge(lg, lean(pelvis, chest), head(-4.0 - 14.0 * lean_back, 12.0, 0.0))
    for side, phase in (("Right", u), ("Left", u + 0.5)):
        arm, g[side] = hold(side, pelvis, chest, on_rope(phase), (0.0, -0.15, -1.0), (0.0, 1.0, 0.0), g[side])
        out = merge(out, arm)
    return out


def lasso_pull():
    g = {"legs": g_legs(), "Right": (60.0, 0.0, 40.0, 0.0), "Left": (60.0, -20.0, 40.0, 0.0)}
    lasso_pull_pose(0.0, g)
    return cyc(lambda u: lasso_pull_pose(u, g), LASSO_PULL, 30)


if wanted("LassoPull"):
    clip("LassoPull", lasso_pull(), loop=True, priority=ACTION, only=None, group="Tools", label="Lasso pull",
         desc="Heels dug in, hauling the rope hand over hand in two hard yanks a loop: each one snaps the whole body "
              "right back against the rope with the hips dropping, and holds; then it is dragged forward as the other "
              "hand reaches far out up the rope.",
         props=[("rope_line", [(0.0, "ground:%.2f,%.2f,0.6,0" % (ROPE_X, ROPE_Y))])],
         lua="yankAt = 0.00 and %.2f (the steer gets tugged)" % (LASSO_PULL / 2))


# Tying down a roped calf: on one knee, the short rope whipped twice round
# its legs in quick, wide loops, a hard two-handed cinch that yanks the whole
# body round, then up off the knee with both arms flung high (time!).
TIE_SECONDS = 2.6
TIE_AT = (0.05, -1.82, -1.25)
TIE_CINCH = 1.08


def lasso_tie_down():
    g = {"legs": kneel_g(), "stand": g_legs(), "r": (40.0, 0.0, 60.0, 0.0), "l": (40.0, -10.0, 60.0, 0.0)}

    def kneeling(chest, right_wrist, left_wrist, hd, pelvis=KNEEL):
        r = reach_best("Right", pelvis, chest, right_wrist, g, "r")
        lft = reach_best("Left", pelvis, chest, left_wrist, g, "l")
        return merge(lean(pelvis, chest), kneel(pelvis, g["legs"]), r, lft, head(*hd))

    def standing(pelvis, chest, right_wrist, left_wrist, hd, toes=0.0):
        stance = ((0.5, 0.15, toes), (-0.62, -0.8, toes))
        pelvis = settle(pelvis, *stance)
        r = reach_best("Right", pelvis, chest, right_wrist, g, "r")
        lft = reach_best("Left", pelvis, chest, left_wrist, g, "l")
        return merge(lean(pelvis, chest), feet(pelvis, g["stand"], *stance), r, lft, head(*hd))

    hold_l = vadd(TIE_AT, (-0.36, -0.02, 0.05))
    grab = kneeling((-38.0, 0.0, 0.0), vadd(TIE_AT, (0.22, 0.06, 0.0)), hold_l, (-12.0, 0.0, 0.0))
    keys = [K(0.0, grab, CUBIC, INOUT)]
    n = 12
    for i in range(n + 1):  # two quick, wide wraps round the legs, the shoulders rolling with them
        a = 4 * math.pi * i / n
        wrist = vadd(TIE_AT, (0.46 * math.cos(a), 0.42 * math.sin(a), -0.08 * math.sin(a)))
        pose = kneeling((-36.0 - 8.0 * math.sin(a), 8.0 * math.cos(a), -6.0 * math.cos(a)), wrist, hold_l,
                        (-12.0, 8.0 * math.cos(a), 0.0))
        keys.append(K(0.12 + 0.68 * i / n, pose, LINEAR, IN))
    gather = kneeling((-46.0, 0.0, 0.0), vadd(TIE_AT, (0.1, 0.0, 0.0)), vadd(TIE_AT, (-0.12, 0.0, 0.0)),
                      (-20.0, 0.0, 0.0))
    # cinched: both hands yanked apart and up, the whole body wrenched round
    cinch = kneeling((-12.0, -18.0, 6.0), (1.0, -0.6, -0.7), (-0.75, -1.7, -1.05), (2.0, -12.0, 0.0))
    cinch_over = kneeling((-8.0, -22.0, 8.0), (1.08, -0.5, -0.62), (-0.8, -1.72, -1.0), (4.0, -14.0, 0.0))
    # up off the knee, both arms flung high, up on the toes
    up_ = standing((8.0, 0.0, 0.0, 0.0, 0.1, 0.06), (14.0, 0.0, 0.0), (1.35, 2.35, -0.1), (-1.35, 2.35, -0.1),
                   (26.0, 0.0, 0.0), toes=-26.0)
    up2 = standing((10.0, 0.0, 0.0, 0.0, 0.12, 0.08), (18.0, 0.0, 0.0), (1.4, 2.4, 0.0), (-1.4, 2.4, 0.0),
                   (30.0, 0.0, 0.0), toes=-30.0)
    held = standing((4.0, 0.0, 0.0, 0.0, -0.04, 0.04), (10.0, 0.0, 0.0), (1.45, 2.2, -0.15), (-1.45, 2.2, -0.15),
                    (20.0, 0.0, 0.0))
    keys += [
        K(0.92, gather, CUBIC, IN),  # hands together: the breath before the cinch
        K(TIE_CINCH, cinch, CUBIC, OUT_),  # cinched: yanked apart, the body wrenched round
        K(1.14, cinch_over, CUBIC, OUT_),
        K(1.26, cinch_over, CUBIC, INOUT),
        K(1.5, up_, CUBIC, OUT_),  # sprung up, both arms flung high
        K(1.58, up2, CUBIC, OUT_),
        K(1.8, up2, CUBIC, INOUT),
        K(TIE_SECONDS, held, CUBIC, INOUT),
    ]
    return keys


if wanted("LassoTieDown"):
    clip("LassoTieDown", lasso_tie_down(), loop=False, priority=ACTION, only=None, group="Tools",
         label="Tie down",
         desc="On one knee at a roped calf: the short rope whipped twice round its legs in quick, wide loops with the "
              "shoulders rolling, hands gathered, a hard cinch that wrenches the whole body round, then sprung up off "
              "the knee onto the toes with both arms flung high.",
         props=[("piggin", [(0.0, "R"), (TIE_CINCH, "hide")])],
         events=[(TIE_CINCH, "hit", TIE_AT)],
         lua="tiedAt = %.2f (the calf's legs about (0, %.2f, %.2f) from the root)" % (TIE_CINCH, TIE_AT[1], TIE_AT[2]))


# --- gold pan -----------------------------------------------------------------------------
# Down on one knee at the water, a rim in each hand. The pan is held by its
# right rim (the dish reaches to the left).
PAN_PELVIS = (-6.0, 0.0, 0.0, 0.0, -0.95, 0.0)
PAN_CHEST = (-16.0, 0.0, 0.0)
PAN_MIDDLE = (0.0, -1.62, -1.6)
FWD = (0.0, 0.0, -1.0)


def bump(u, at, width):
    d = min(abs(u - at), 1 - abs(u - at))
    return max(0.0, math.cos(math.pi * d / width)) ** 2 if d < width / 2 else 0.0


def pan_g():
    return {"legs": kneel_g(), "r": (40.0, 0.0, 60.0, 0.0), "l": (40.0, -10.0, 60.0, 0.0)}


def pan_hold(mid, up, fwd, pelvis, chest, hd, g, left=None):
    """The pan's middle at `mid`, its face toward `up`. The right hand on the
    right rim; the left on the far (left) rim unless `left` gives that arm."""
    from common import frame_from
    R = frame_from(fwd, up)
    side_x = [R[i][0] for i in range(3)]
    grip = vadd(mid, vscale(side_x, 0.72))
    right, g["r"] = hold("Right", pelvis, chest, grip, fwd, up, g["r"])
    if left is None:
        Rg, pg = grip_frame(fk(merge(lean(pelvis, chest), right)), "Right")
        sx = [Rg[i][0] for i in range(3)]
        left, g["l"] = support("Left", pelvis, chest, vadd(pg, vscale(sx, -1.47)), g["l"], palm=up,
                               along=[Rg[i][2] * -1.0 for i in range(3)])
    return merge(kneel(pelvis, g["legs"]), lean(pelvis, chest), right, left, head(*hd))


PAN_SECONDS = 1.6


def pan_swirl_pose(u, g):
    th = 2 * math.pi * u
    c, s = math.cos(th), math.sin(th)
    wash = bump(u, 0.75, 0.4)
    mid = vadd(PAN_MIDDLE, (0.34 * c, 0.06 + 0.06 * wash, 0.12 + 0.26 * s - 0.12 * wash))
    up = _unit((0.3 * c, 1.0, 0.3 * s - 0.5 * wash))
    fwd = _unit((0.12 * s, 0.0, -1.0))
    # the whole torso rolls round with the pan: the hips shift under it, the
    # chest circles (leans in, twists, tips side to side) and the head rides along
    pelvis = (PAN_PELVIS[0] + 3.0 * s, 0.0, -4.0 * c, 0.12 * c, PAN_PELVIS[4] + 0.03 * s, 0.08 * s)
    chest = (-18.0 + 12.0 * s - 6.0 * wash, -16.0 * c, 9.0 * c)
    return pan_hold(mid, up, fwd, pelvis, chest, (-10.0 - 4.0 * s, 10.0 * c, -6.0 * c), g)


def pan_swirl():
    g = pan_g()
    pan_swirl_pose(0.0, g)
    return cyc(lambda u: pan_swirl_pose(u, g), PAN_SECONDS, 16)


if wanted("PanSwirl"):
    clip("PanSwirl", pan_swirl(), loop=True, priority=ACTION, only=None, group="Tools", label="Pan swirl",
         desc="Down on one knee at the water, a rim in each hand: the pan swirled in big, wide circles with the whole "
              "torso rolling round with it (hips shifting under it, the chest leaning in, twisting and tipping); once "
              "a loop the far edge dips to wash the gravel out.",
         props=[("goldpan", [(0.0, "R")])])


PAN_SHAKE = 0.48


def pan_shake_pose(u, g):
    th = 2 * math.pi * u
    s = math.sin(th)
    mid = vadd(PAN_MIDDLE, (0.32 * s, 0.05 * abs(math.cos(th)), 0.0))
    up = _unit((-0.22 * s, 1.0, 0.0))
    # the shoulders throw it hard side to side, the hips working against them; the head stays put
    pelvis = (PAN_PELVIS[0], 4.0 * s, 0.0, -0.06 * s, PAN_PELVIS[4] + 0.03 * abs(math.cos(th)), 0.0)
    chest = (-18.0, -14.0 * s, 8.0 * s)
    return pan_hold(mid, up, FWD, pelvis, chest, (-16.0, 10.0 * s, -6.0 * s), g)


def pan_shake():
    g = pan_g()
    pan_shake_pose(0.0, g)
    return cyc(lambda u: pan_shake_pose(u, g), PAN_SHAKE, 8)


if wanted("PanShake"):
    clip("PanShake", pan_shake(), loop=True, priority=ACTION, only=None, group="Tools", label="Pan shake",
         desc="The pan thrown hard side to side to settle the gold, the shoulders twisting and tipping with each "
              "throw, the hips working against them, the head held steady over it.",
         props=[("goldpan", [(0.0, "R")])])


PAN_DIP = 0.5
PAN_LIFT = 1.0
DIP_MIDDLE = (0.0, -2.05, -1.75)


def pan_scoop():
    g = pan_g()
    for _ in range(2):
        level = pan_hold(PAN_MIDDLE, UP, FWD, PAN_PELVIS, PAN_CHEST, (-12.0, 0.0, 0.0), g)
    # sat back and up, the pan drawn in: the wind-up
    back = pan_hold((0.0, -1.35, -1.2), _unit((0.0, 1.0, 0.35)), FWD, (2.0, 0.0, 0.0, 0.0, -0.9, 0.12),
                    (-2.0, 0.0, 0.0), (-8.0, 0.0, 0.0), g)
    deep = (-16.0, 0.0, 0.0, 0.0, -0.98, -0.16)
    reach_ = pan_hold((0.0, -1.72, -2.0), _unit((0.0, 1.0, 0.5)), FWD, deep, (-44.0, 0.0, 0.0),
                      (-4.0, 0.0, 0.0), g)  # thrown far out, far edge up
    dip = pan_hold(DIP_MIDDLE, _unit((0.0, 1.0, -0.8)), FWD, deep, (-58.0, 0.0, 0.0), (2.0, 0.0, 0.0), g)
    dip2 = pan_hold(vadd(DIP_MIDDLE, (0.0, -0.06, 0.03)), _unit((0.0, 1.0, -0.9)), FWD, deep, (-60.0, 0.0, 0.0),
                    (2.0, 0.0, 0.0), g)
    drag = pan_hold((0.0, -2.0, -1.3), _unit((0.0, 1.0, -0.3)), FWD, deep, (-44.0, 0.0, 0.0), (-6.0, 0.0, 0.0), g)
    # snapped right up to the chest, the body thrown back with it
    up_p = (6.0, 0.0, 0.0, 0.0, -0.88, 0.14)
    lift = pan_hold((0.0, -1.0, -1.15), _unit((0.0, 1.0, 0.3)), FWD, up_p, (6.0, 0.0, 0.0), (-16.0, 0.0, 0.0), g)
    slosh = pan_hold((0.1, -0.95, -1.12), _unit((0.25, 1.0, 0.3)), FWD, up_p, (8.0, 6.0, 5.0), (-14.0, 4.0, 4.0), g)
    slosh2 = pan_hold((-0.08, -0.98, -1.14), _unit((-0.2, 1.0, 0.3)), FWD, up_p, (7.0, -5.0, -4.0),
                      (-15.0, -3.0, -3.0), g)
    keys = [
        K(0.0, level, CUBIC, INOUT),
        K(0.2, back, CUBIC, INOUT),  # sat back, the pan drawn in
        K(0.38, reach_, CUBIC, IN),  # thrown far out, far edge up
        K(PAN_DIP, dip, CUBIC, OUT_),  # plunged in
        K(0.55, dip2, CUBIC, OUT_),
        K(0.62, dip2, CUBIC, INOUT),
        K(0.84, drag, CUBIC, IN),  # dragged back through the gravel
        K(PAN_LIFT, lift, CUBIC, OUT_),  # snapped up out of the water
        K(1.08, slosh, CUBIC, OUT_),  # sloshing
        K(1.18, slosh2, CUBIC, INOUT),
        K(1.28, slosh, CUBIC, INOUT),
        K(1.6, level, CUBIC, INOUT),
    ]
    return keys, tip_at(dip, (-0.72, 0.0, 0.0)), tip_at(lift, (-0.72, 0.0, 0.0))


if wanted("PanScoop"):
    _SCOOP_KEYS, _DIP_AT, _LIFT_AT = pan_scoop()
    clip("PanScoop", _SCOOP_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Pan scoop",
         desc="Sat back with the pan drawn in, then thrown far out from the knee, folded right over as the far edge "
              "plunges into the stream; dragged back through the gravel and snapped right up to the chest with the "
              "body thrown back, sloshing it side to side.",
         props=[("goldpan", [(0.0, "R")])],
         events=[(PAN_DIP, "hit", _DIP_AT), (PAN_LIFT, "hit", _LIFT_AT)],
         lua="dipAt = %.2f, liftAt = %.2f (the dip reaches about (0, %.2f, %.2f) from the root: water goes there)"
             % (PAN_DIP, PAN_LIFT, DIP_MIDDLE[1], DIP_MIDDLE[2]))


PAN_PLUCK = 0.66
PAN_RAISE = 1.4


def pan_find():
    g = pan_g()
    for _ in range(2):
        level = pan_hold(PAN_MIDDLE, UP, FWD, PAN_PELVIS, PAN_CHEST, (-12.0, 0.0, 0.0), g)
    # the pan stops dead and the whole body jolts back: something glints
    jolt_p = (2.0, 0.0, 0.0, 0.0, -0.9, 0.12)
    stop = pan_hold(vadd(PAN_MIDDLE, (0.0, 0.08, 0.14)), UP, FWD, jolt_p, (-4.0, 0.0, 0.0), (-8.0, 0.0, 0.0), g)

    def one_hand(mid, chest, wrist, hd, pelvis=PAN_PELVIS, up=UP):
        left = reach_best("Left", pelvis, chest, wrist, g, "l")
        return pan_hold(mid, up, FWD, pelvis, chest, hd, g, left=left)

    centre = vadd(PAN_MIDDLE, (0.0, 0.0, 0.05))
    # dived in nose-first to look, hand hovering
    dive_p = (-14.0, 0.0, 0.0, 0.0, -0.98, -0.12)
    look = one_hand(PAN_MIDDLE, (-44.0, 0.0, 4.0), vadd(centre, (-0.1, 0.36, 0.12)), (-20.0, 0.0, 14.0), dive_p)
    pluck = one_hand(PAN_MIDDLE, (-46.0, 0.0, 4.0), vadd(centre, (-0.04, 0.16, 0.05)), (-22.0, 0.0, 14.0), dive_p)
    # brought right up to the eye: is it?
    near_p = (4.0, 0.0, 0.0, 0.0, -0.9, 0.1)
    up_close = one_hand((0.1, -1.6, -1.3), (-4.0, 8.0, 0.0), (-0.15, 0.74, -0.72), (-6.0, 12.0, -10.0), near_p)
    lap = (0.25, -1.45, -1.0)
    # thrust up to the sky at full stretch, chest thrown back
    sky_p = (10.0, 0.0, 0.0, 0.0, -0.84, 0.14)
    raised = one_hand(lap, (22.0, 10.0, 6.0), (-1.0, 1.5, -0.3), (34.0, 14.0, 0.0), sky_p)
    raised2 = one_hand(lap, (26.0, 12.0, 8.0), (-1.05, 1.6, -0.2), (38.0, 16.0, 0.0), sky_p)
    pump = one_hand(lap, (18.0, 8.0, 4.0), (-0.95, 1.2, -0.45), (28.0, 12.0, 0.0), sky_p)
    keys = [
        K(0.0, level, CUBIC, OUT_),
        K(0.1, stop, CUBIC, OUT_),  # stops dead, the body jolts back
        K(0.3, stop, CUBIC, INOUT),
        K(0.5, look, CUBIC, OUT_),  # dived in to look, hand hovering
        K(PAN_PLUCK, pluck, CUBIC, OUT_),  # plucked
        K(0.98, up_close, CUBIC, INOUT),  # right up to the eye: is it?
        K(1.18, up_close, CUBIC, IN),
        K(PAN_RAISE, raised, CUBIC, OUT_),  # thrust up to the sky
        K(1.46, raised2, CUBIC, OUT_),
        K(1.8, raised2, CUBIC, INOUT),
        K(1.92, pump, CUBIC, OUT_),  # pumped
        K(2.04, raised2, CUBIC, OUT_),
        K(2.8, raised, CUBIC, INOUT),
    ]
    return keys, tip_at(pluck, (0.0, 0.0, -0.1), "Left"), tip_at(raised2, (0.0, 0.0, -0.1), "Left")


if wanted("PanFind"):
    _FIND_KEYS, _PLUCK_AT, _SHINE_AT = pan_find()
    clip("PanFind", _FIND_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Pan find",
         desc="The pan stops dead and the whole body jolts back; then dived in nose-first to look, a nugget plucked "
              "out and brought right up to the eye, then thrust up to the sky at full stretch with the chest thrown "
              "back, pumped once; the pan rests in the lap.",
         props=[("goldpan", [(0.0, "R")]), ("nugget", [(0.0, "hide"), (PAN_PLUCK, "L")])],
         events=[(PAN_PLUCK, "hit", _PLUCK_AT), (PAN_RAISE, "hit", _SHINE_AT)],
         lua="foundAt = %.2f, shineAt = %.2f" % (PAN_PLUCK, PAN_RAISE))


# --- pick -----------------------------------------------------------------------------------
# Right hand at the end of the handle, the left further up it. The head's
# lower spike (grip (0, -0.9, -1.75)) is the one that bites. Feet set wide;
# the big swings go up on the toes at the top and crash down into a deep
# squat at the bite.
PICK_LEFT = 0.75
PICK_SPIKE = (0.0, -0.9, -1.75)
PICK_FEET = ((0.82, 0.4), (-0.72, -0.55))
TIPTOE = -30.0


def pick_frame(elev, yaw=0.0):
    """The handle `elev` degrees above level (past 90: over and behind),
    turned `yaw` degrees left; the head's +Y at right angles in that plane."""
    a, y = math.radians(elev), math.radians(yaw)
    fwd = (-math.cos(a) * math.sin(y), math.sin(a), -math.cos(a) * math.cos(y))
    up = (math.sin(a) * math.sin(y), math.cos(a), math.sin(a) * math.cos(y))
    return fwd, up


def pick_feet(toes=0.0, r_heel=None, l_heel=None, ft_=PICK_FEET):
    """The wide stance, both heels up `toes` degrees (or each its own)."""
    r = r_heel if r_heel is not None else toes
    lh = l_heel if l_heel is not None else toes
    return (ft_[0][0], ft_[0][1], r), (ft_[1][0], ft_[1][1], lh)


def pick_pose(grip, fwd, up, pelvis, chest, hd, g, left_at=PICK_LEFT, stance=None, lg=None):
    if lg is None:
        stance = stance or pick_feet()
        pelvis = settle(pelvis, *stance)
    right, g["r"] = hold("Right", pelvis, chest, grip, fwd, up, g["r"])
    f = held_fwd(pelvis, chest, right)
    gp = grip_frame(fk(merge(lean(pelvis, chest), right)), "Right")[1]
    left, g["l"] = support("Left", pelvis, chest, vadd(gp, vscale(f, left_at)), g["l"], palm=up, along=f)
    if lg is None:
        lg = feet(pelvis, g["legs"], *stance, turn=-10.0)
    return merge(lg, lean(pelvis, chest), right, left, head(*hd))


def overhead(grip, elev, pelvis, chest, hd, g, toes=0.0, lg=None, left_at=PICK_LEFT):
    fwd, up = pick_frame(elev)
    return pick_pose(grip, fwd, up, pelvis, chest, hd, g, left_at=left_at, stance=pick_feet(toes), lg=lg)


def pick_g():
    return {"legs": g_legs(), "r": (150.0, 10.0, 60.0, 0.0), "l": (150.0, -10.0, 60.0, 0.0)}


def overhead_poses(g):
    p = {}
    for _ in range(2):  # twice: the first warms the guesses
        p["raised"] = overhead((0.42, 1.55, 0.3), 125.0, (4.0, -10.0, 0.0, 0.06, -0.2, 0.08), (10.0, -14.0, 0.0),
                               (-2.0, 10.0, 0.0), g)
    # right up on the toes, arched back, the head of the pick down behind the back
    p["coil"] = overhead((0.5, 1.9, 0.62), 152.0, (10.0, -14.0, 0.0, 0.08, 0.1, 0.16), (24.0, -18.0, 0.0),
                         (-14.0, 14.0, 0.0), g, toes=TIPTOE, left_at=0.5)
    p["creep"] = overhead((0.5, 1.96, 0.7), 158.0, (12.0, -15.0, 0.0, 0.08, 0.14, 0.18), (28.0, -19.0, 0.0),
                          (-16.0, 15.0, 0.0), g, toes=TIPTOE - 4.0, left_at=0.5)
    p["whip"] = overhead((0.32, 1.2, -0.9), 58.0, (-6.0, -4.0, 0.0, 0.0, -0.36, -0.06), (-16.0, -2.0, 0.0),
                         (6.0, 2.0, 0.0), g)
    # crashed down into a deep squat, folded right over the bite
    p["hit"] = overhead((0.15, -1.0, -1.2), -36.0, (-16.0, 2.0, 0.0, -0.04, -0.78, 0.02), (-30.0, 2.0, 0.0),
                        (18.0, 0.0, 0.0), g, toes=-22.0)
    p["over"] = overhead((0.14, -1.1, -1.16), -42.0, (-18.0, 2.0, 0.0, -0.04, -0.84, 0.03), (-34.0, 2.0, 0.0),
                         (20.0, 0.0, -3.0), g, toes=-22.0)
    p["recoil"] = overhead((0.2, -0.72, -1.1), -24.0, (-12.0, 0.0, 2.0, -0.02, -0.62, 0.0), (-22.0, 0.0, 4.0),
                           (12.0, 0.0, 4.0), g, toes=-6.0)
    p["lift"] = overhead((0.42, 0.35, -0.55), 70.0, (-2.0, -6.0, 0.0, 0.03, -0.28, 0.02), (-4.0, -8.0, 0.0),
                         (2.0, 6.0, 0.0), g)
    return p


PICK_SECONDS = 1.5
PICK_HIT = 0.6


def pick_swing():
    p = overhead_poses(pick_g())
    keys = [
        K(0.0, p["raised"], CUBIC, INOUT),
        K(0.26, p["coil"], CUBIC, OUT_),  # up on the toes, arched right back
        K(0.44, p["creep"], CUBIC, IN),  # the last creep of tension, then it goes
        K(PICK_HIT, p["hit"], CUBIC, OUT_),  # into the rock, dropped into a deep squat
        K(0.64, p["over"], CUBIC, OUT_),  # overshoot
        K(0.74, p["over"], CUBIC, INOUT),  # held
        K(0.84, p["recoil"], CUBIC, INOUT),  # the shudder back up the handle
        K(1.1, p["lift"], CUBIC, INOUT),  # hauled out
        K(PICK_SECONDS, p["raised"], CUBIC, INOUT),
    ]
    return keys, tip_at(p["hit"], PICK_SPIKE)


if wanted("PickSwing"):
    _PICK_KEYS, _PICK_HIT_AT = pick_swing()
    clip("PickSwing", _PICK_KEYS, loop=True, priority=ACTION, only=None, group="Tools", label="Pick swing",
         desc="Feet wide, the pick raised right up and back on tiptoe with the whole body arched, a creep of tension, "
              "then crashed down into the rock as the body drops into a deep squat folded over the bite; it overshoots, "
              "holds, shudders back up the handle and is hauled out.",
         props=[("pick", [(0.0, "R")])],
         events=[(PICK_HIT, "hit", _PICK_HIT_AT), (0.44, "swing", ("pick", PICK_HIT))],
         lua="hitAt = %.2f" % PICK_HIT)


# The side swing: from a deep coil to the right, the pick whipped round flat
# at hip height into a rock face ahead and carried right through to the left.
SIDE_SECONDS = 1.45
SIDE_HIT = 0.46
SIDE_FEET = ((0.78, 0.15), (-0.78, -0.3))


def side_pose(grip, yaw, elev, pelvis, chest, hd, g, left_at, r_heel=0.0, l_heel=0.0):
    fwd, _ = pick_frame(elev, yaw)
    y = math.radians(yaw)
    travel = (-math.cos(y), 0.0, math.sin(y))
    return pick_pose(grip, fwd, vscale(travel, -1.0), pelvis, chest, hd, g, left_at=left_at,
                     stance=pick_feet(r_heel=r_heel, l_heel=l_heel, ft_=SIDE_FEET))


def pick_swing_side():
    g = pick_g()
    g["r"], g["l"] = (60.0, 10.0, 90.0, 0.0), (60.0, -10.0, 90.0, 0.0)
    for _ in range(2):
        wound = side_pose((0.5, 0.45, 0.1), -150.0, 15.0, (2.0, -24.0, 0.0, 0.12, -0.36, 0.05), (6.0, -32.0, 0.0),
                          (0.0, 28.0, 0.0), g, 0.3, l_heel=-16.0)
    # coiled tight: the weight sunk onto the right leg, the chest wound right round
    coil = side_pose((0.55, 0.55, 0.25), -162.0, 20.0, (4.0, -30.0, 0.0, 0.18, -0.48, 0.08), (10.0, -40.0, 0.0),
                     (0.0, 34.0, 0.0), g, 0.28, l_heel=-24.0)
    whip = side_pose((0.45, -0.15, -0.4), -70.0, 8.0, (0.0, -8.0, 0.0, 0.02, -0.46, -0.02), (-4.0, -10.0, 0.0),
                     (2.0, 10.0, 0.0), g, 0.45)
    hit = side_pose((0.25, -0.42, -0.6), 5.0, 0.0, (-4.0, 8.0, 0.0, -0.1, -0.52, -0.06), (-10.0, 8.0, 0.0),
                    (4.0, -6.0, 0.0), g, 0.6, r_heel=-12.0)
    over_ = side_pose((0.15, -0.46, -0.62), 16.0, -3.0, (-5.0, 14.0, 0.0, -0.12, -0.56, -0.08), (-12.0, 14.0, 0.0),
                      (5.0, -10.0, 0.0), g, 0.58, r_heel=-16.0)
    # torn free and carried right through: the weight thrown onto the left leg, up on the right toes
    follow = side_pose((-0.2, 0.0, -0.45), 60.0, 20.0, (2.0, 26.0, 0.0, -0.16, -0.36, -0.04), (-2.0, 34.0, 0.0),
                       (2.0, -20.0, 0.0), g, 0.4, r_heel=-32.0)
    follow2 = side_pose((-0.3, 0.12, -0.35), 74.0, 24.0, (3.0, 30.0, 0.0, -0.17, -0.34, -0.04), (0.0, 38.0, 0.0),
                        (2.0, -22.0, 0.0), g, 0.38, r_heel=-34.0)
    back = side_pose((0.4, 0.3, -0.3), -80.0, 20.0, (2.0, -8.0, 0.0, 0.04, -0.3, 0.0), (4.0, -12.0, 0.0),
                     (0.0, 12.0, 0.0), g, 0.4)
    keys = [
        K(0.0, wound, CUBIC, INOUT),
        K(0.24, coil, CUBIC, OUT_),  # coiled tighter: the anticipation
        K(0.36, coil, CUBIC, IN),  # held, then it goes
        K(0.42, whip, LINEAR, IN),
        K(SIDE_HIT, hit, CUBIC, OUT_),  # bitten into the face
        K(0.5, over_, CUBIC, OUT_),
        K(0.58, over_, CUBIC, INOUT),  # held
        K(0.72, follow, CUBIC, OUT_),  # torn free and carried through
        K(0.84, follow2, CUBIC, INOUT),
        K(1.12, back, CUBIC, INOUT),
        K(SIDE_SECONDS, wound, CUBIC, INOUT),
    ]
    return keys, tip_at(hit, PICK_SPIKE)


if wanted("PickSwingSide"):
    _SIDE_KEYS, _SIDE_HIT_AT = pick_swing_side()
    clip("PickSwingSide", _SIDE_KEYS, loop=True, priority=ACTION, only=None, group="Tools",
         label="Pick side swing",
         desc="Sunk onto the right leg with the chest wound right round, the pick whipped round flat at hip height "
              "into the rock face ahead and held in the bite, then torn free and carried right through to the left, "
              "the weight thrown onto the left leg and up on the right toes.",
         props=[("pick", [(0.0, "R")])],
         events=[(SIDE_HIT, "hit", _SIDE_HIT_AT), (0.36, "swing", ("pick", SIDE_HIT))],
         lua="hitAt = %.2f (strikes at hip height, about 2 studs ahead)" % SIDE_HIT)


# The charged finisher: a long, slow load right back on tiptoe (shaking with
# it), a quick first strike that cracks the rock, snapped back up into a hop,
# and a huge second slam that breaks it on landing, held in a deep, shaking
# squat; it ends leaning on the pick.
POWER_SECONDS = 3.0
POWER_CRACK = 1.0
POWER_BREAK = 1.6


def pick_ready_pose(u, g):
    th = 2 * math.pi * u
    s, c = math.sin(th), math.cos(th)
    pelvis = settle((0.0, -6.0 + 2.0 * s, -4.0 - 3.0 * s, 0.1 + 0.06 * s, -0.1 + 0.02 * c, 0.0),
                    (0.55, 0.05), (-0.5, -0.2))
    breath = max(0.0, math.sin(th - 0.4))  # one big breath in, chest up
    chest = (-2.0 + 6.0 * breath, 8.0 + 4.0 * s, -4.0 + 3.0 * s)
    # leaning on it: the pick stood head-down by the right foot, the fist on the handle's end
    # tipped ~30 degrees ahead so the head's flat back spike rests on the ground
    grip = (0.72 + 0.02 * s, -1.16, -0.42)
    fwd = _unit((0.05, -0.866, -0.5))
    up = _unit((0.0, -0.5, 0.866))
    right, g["r"] = hold("Right", pelvis, chest, grip, fwd, up, g["r"])
    lg = feet(pelvis, g["legs"], (0.55, 0.05), (-0.5, -0.2), turn=-8.0)
    # the left fist on the hip, the head looking right round the rock face
    g.setdefault("l", (-10.0, -40.0, 100.0, 0.0))
    left = reach_best("Left", pelvis, chest, vadd((-1.16, -0.7 + 0.04 * breath, 0.02), pelvis[3:]), g, "l")
    return merge(lg, lean(pelvis, chest), right, left,
                 head(2.0 + 8.0 * breath, 4.0 + 34.0 * math.sin(th + 0.6), -4.0 * s))


def pick_power_swing():
    g = pick_g()
    p = overhead_poses(g)
    charge = overhead((0.5, 1.95, 0.68), 156.0, (12.0, -18.0, 0.0, 0.1, 0.12, 0.18), (28.0, -22.0, 0.0),
                      (-16.0, 18.0, 0.0), g, toes=-34.0, left_at=0.5)
    shake_a = overhead((0.52, 1.94, 0.69), 157.0, (12.0, -18.0, 3.0, 0.11, 0.11, 0.18), (29.0, -22.0, 4.0),
                       (-16.0, 18.0, 4.0), g, toes=-34.0, left_at=0.5)
    shake_b = overhead((0.5, 1.95, 0.68), 156.0, (12.0, -18.0, -2.0, 0.1, 0.12, 0.18), (29.0, -22.0, -3.0),
                       (-16.0, 18.0, -4.0), g, toes=-34.0, left_at=0.5)
    crack = overhead((0.17, -0.75, -1.15), -28.0, (-12.0, 2.0, 0.0, -0.03, -0.6, 0.0), (-24.0, 2.0, 0.0),
                     (12.0, 0.0, 0.0), g, toes=-8.0)
    top = overhead((0.45, 1.6, 0.3), 128.0, (4.0, -10.0, 0.0, 0.06, -0.12, 0.08), (14.0, -14.0, 0.0),
                   (-8.0, 8.0, 0.0), g, toes=-20.0)
    # the hop: both feet off the ground at the top, the pick right back
    air = (8.0, -12.0, 0.0, 0.06, 0.34, 0.12)
    hop_legs = feet(air, g["legs"], (0.78, 0.3, -30.0, 0.22), (-0.68, -0.45, -30.0, 0.22), turn=-10.0)
    hop = overhead((0.5, 2.18, 0.5), 150.0, air, (24.0, -16.0, 0.0), (-12.0, 10.0, 0.0), g, lg=hop_legs)
    slam = overhead((0.1, -1.08, -1.18), -44.0, (-18.0, 2.0, 0.0, -0.06, -0.9, 0.02), (-36.0, 2.0, 0.0),
                    (20.0, 0.0, 0.0), g, toes=-24.0)
    slam2 = overhead((0.1, -1.14, -1.15), -48.0, (-19.0, 2.0, 0.0, -0.06, -0.94, 0.03), (-38.0, 2.0, 0.0),
                     (22.0, 0.0, -4.0), g, toes=-24.0)
    shudder = overhead((0.11, -1.06, -1.17), -42.0, (-18.0, 2.0, 3.0, -0.06, -0.9, 0.02), (-36.0, 2.0, 4.0),
                       (20.0, 0.0, 4.0), g, toes=-24.0)
    g["r"] = (40.0, 20.0, 110.0, 0.0)
    rest = pick_ready_pose(0.0, g)
    keys = [
        K(0.0, p["raised"], CUBIC, INOUT),
        K(0.55, charge, CUBIC, OUT_),  # the long load, right back on the toes
        K(0.63, shake_a, LINEAR, IN),  # shaking with the charge
        K(0.7, shake_b, LINEAR, IN),
        K(0.77, shake_a, LINEAR, IN),
        K(0.84, shake_b, LINEAR, IN),
        K(0.9, charge, CUBIC, IN),
        K(POWER_CRACK, crack, CUBIC, OUT_),  # first beat: the rock cracks
        K(1.08, crack, CUBIC, INOUT),
        K(1.24, top, CUBIC, OUT_),  # snapped back up...
        K(1.4, hop, CUBIC, IN),  # ...into a hop
        K(POWER_BREAK, slam, CUBIC, OUT_),  # landed with the finisher: it breaks
        K(1.65, slam2, CUBIC, OUT_),
        K(1.73, shudder, LINEAR, IN),  # the freeze, shaking
        K(1.8, slam2, LINEAR, IN),
        K(1.87, shudder, LINEAR, IN),
        K(2.0, slam2, CUBIC, INOUT),
        K(2.4, p["lift"], CUBIC, INOUT),
        K(POWER_SECONDS, rest, CUBIC, OUT_),  # leaning on the pick
    ]
    return keys, tip_at(crack, PICK_SPIKE), tip_at(slam, PICK_SPIKE)


if wanted("PickPowerSwing"):
    _POWER_KEYS, _CRACK_AT, _BREAK_AT = pick_power_swing()
    clip("PickPowerSwing", _POWER_KEYS, loop=False, priority=ACTION, only=None, group="Tools",
         label="Pick power swing",
         desc="The finisher: a long, slow load right back on tiptoe, arched and shaking with the charge; a first "
              "strike cracks the rock, the pick snaps back up into a hop off both feet and comes down with the landing "
              "in a huge slam that breaks it, held in a deep, shaking squat; it ends leaning on the pick (PickReady's "
              "pose).",
         props=[("pick", [(0.0, "R")])],
         events=[(0.9, "swing", ("pick", POWER_CRACK)), (POWER_CRACK, "hit", _CRACK_AT),
                 (1.4, "swing", ("pick", POWER_BREAK)), (POWER_BREAK, "hit", _BREAK_AT)],
         lua="crackAt = %.2f, breakAt = %.2f (the node breaks on the second hit)" % (POWER_CRACK, POWER_BREAK))


# Prying: the pick's head wedged in a rock at knee height ahead, the handle
# hauled down and back with the whole body hanging off it, straining and
# shaking, until the chunk gives with a jolt that throws the miner back.
PRY_SECONDS = 2.0
PRY_GIVE = 0.86
PRY_HEAD = (0.4, GROUND + 1.6, -2.15)


def pry_pose(theta, pelvis, chest, hd, g, stance=((0.6, 0.35, 0.0), (-0.55, -0.5, 0.0))):
    a = math.radians(theta)
    grip = vadd(PRY_HEAD, (0.0, 1.75 * math.sin(a), 1.75 * math.cos(a)))
    fwd, up = pick_frame(-theta)
    return pick_pose(grip, fwd, up, pelvis, chest, hd, g, left_at=-0.32, stance=stance)


def pick_pry():
    g = pick_g()
    g["r"], g["l"] = (60.0, 10.0, 60.0, 0.0), (60.0, -10.0, 60.0, 0.0)
    for _ in range(2):
        set_ = pry_pose(52.0, (-14.0, 0.0, 0.0, 0.0, -0.4, -0.1), (-34.0, 0.0, 0.0), (16.0, 0.0, 0.0), g)
    # rocked forward over it: the wind-up
    over_ = pry_pose(56.0, (-18.0, 0.0, 0.0, 0.0, -0.34, -0.22), (-40.0, 0.0, 0.0), (20.0, 0.0, 0.0), g,
                     stance=((0.6, 0.35, -20.0), (-0.55, -0.5, 0.0)))
    # sat right back, hanging off the handle
    heave = pry_pose(30.0, (14.0, -4.0, 0.0, 0.0, -0.66, 0.26), (8.0, -4.0, 0.0), (-8.0, 0.0, 0.0), g,
                     stance=((0.6, 0.35, 0.0), (-0.55, -0.5, 24.0)))
    strain_a = pry_pose(29.0, (15.0, -4.0, 3.0, 0.0, -0.68, 0.27), (10.0, -4.0, 4.0), (-10.0, 0.0, 5.0), g,
                        stance=((0.6, 0.35, 0.0), (-0.55, -0.5, 24.0)))
    strain_b = pry_pose(29.5, (15.0, -4.0, -3.0, 0.0, -0.67, 0.27), (10.0, -4.0, -4.0), (-10.0, 0.0, -5.0), g,
                        stance=((0.6, 0.35, 0.0), (-0.55, -0.5, 24.0)))
    # it gives: thrown right back
    give = pry_pose(18.0, (22.0, -6.0, 0.0, 0.0, -0.6, 0.34), (18.0, -6.0, 0.0), (-20.0, 0.0, 0.0), g,
                    stance=((0.6, 0.35, 0.0), (-0.55, -0.5, 30.0)))
    give2 = pry_pose(15.0, (24.0, -6.0, 0.0, 0.0, -0.62, 0.36), (22.0, -6.0, 0.0), (-24.0, 0.0, 4.0), g,
                     stance=((0.6, 0.35, 0.0), (-0.55, -0.5, 30.0)))
    relax = pry_pose(40.0, (-6.0, -2.0, 0.0, 0.0, -0.42, 0.02), (-24.0, -2.0, 0.0), (10.0, 0.0, 0.0), g)
    keys = [
        K(0.0, set_, CUBIC, INOUT),
        K(0.22, over_, CUBIC, INOUT),  # rocked forward over it
        K(0.48, heave, CUBIC, OUT_),  # sat right back, hanging off it
        K(0.56, strain_a, LINEAR, IN),  # straining, shaking
        K(0.63, strain_b, LINEAR, IN),
        K(0.7, strain_a, LINEAR, IN),
        K(0.77, strain_b, LINEAR, IN),
        K(0.82, heave, CUBIC, IN),
        K(PRY_GIVE, give, CUBIC, OUT_),  # it gives: thrown back
        K(0.92, give2, CUBIC, OUT_),
        K(1.08, give2, CUBIC, INOUT),
        K(1.5, relax, CUBIC, INOUT),
        K(PRY_SECONDS, set_, CUBIC, INOUT),
    ]
    return keys


if wanted("PickPry"):
    clip("PickPry", pick_pry(), loop=True, priority=ACTION, only=None, group="Tools", label="Pick pry",
         desc="The pick's head wedged in a rock at knee height ahead; rocked forward over it, then sat right back "
              "hanging off the handle with the front toes up, straining and shaking, until the chunk gives with a jolt "
              "that throws the miner right back.",
         props=[("pick", [(0.0, "R")])], events=[(PRY_GIVE, "hit", tuple(round(v, 2) for v in PRY_HEAD))],
         lua="giveAt = %.2f (the pick's head sits about (%.2f, %.2f, %.2f) from the root)"
             % (PRY_GIVE, PRY_HEAD[0], PRY_HEAD[1], PRY_HEAD[2]))


READY_SECONDS = 2.4


def pick_ready():
    g = pick_g()
    g["r"] = (40.0, 20.0, 110.0, 0.0)
    pick_ready_pose(0.0, g)
    return cyc(lambda u: pick_ready_pose(u, g), READY_SECONDS, 12)


if wanted("PickReady"):
    clip("PickReady", pick_ready(), loop=True, priority=IDLE, only=None, group="Tools", label="Pick ready",
         desc="Idle leaning on the pick, its head on the ground by the right foot, the left fist on the hip and the "
              "weight rocking onto it; a big breath that lifts the chest and the head looking right round the rock.",
         props=[("pick", [(0.0, "R")])])


# --- shovel ---------------------------------------------------------------------------------
# The right hand on the T-handle's end (the prop's grip), the left a stud down
# the shaft. Every pose is given by the right grip and the shaft's direction
# (grip to blade).
SHOVEL_TIP = 2.6  # grip origin to the blade's point
TREAD = 0.78  # the blade's top edge (where the boot goes), up the shaft from the point
PROPS["shovel_dirt"] = {
    "boxes": PROPS["shovel"]["boxes"] + [((0.6, 0.26, 0.6), (0, 0.15, -2.2), (0, 0, 0), (140, 104, 64))],
    "tip": (0, 0.2, -2.2),
}


def _cross_up(fwd):
    """A top for the shovel: the blade's face toward the digger."""
    return _cross((1.0, 0.0, 0.0), fwd)


def shovel_g():
    return {"legs": g_legs(), "r": (60.0, 10.0, 70.0, 0.0), "l": (50.0, -10.0, 60.0, 0.0)}


def shovel(grip, fwd, pelvis, chest, hd, g, lg, up=None, roll=0.0, left_at=1.0, most=WRIST_MOST):
    """Both hands on the shovel: the right grip on `grip`, the shaft along `fwd`.
    `most`: the wrist bend allowed (raised only for the over-the-back fling)."""
    fwd = _unit(fwd)
    up = _unit(_cross_up(fwd) if up is None else up)
    if roll:
        up = _unit(roll_about(fwd, up, roll))
    right, g["r"] = hold("Right", pelvis, chest, grip, fwd, up, g["r"], most=most)
    f = held_fwd(pelvis, chest, right)
    gp = grip_frame(fk(merge(lean(pelvis, chest), right)), "Right")[1]
    left, g["l"] = support("Left", pelvis, chest, vadd(gp, vscale(f, left_at)), g["l"], palm=up, along=f)
    return merge(lg, lean(pelvis, chest), right, left, head(*hd))


def planted(tip, fwd):
    """(grip, fwd) of a shovel whose point is at `tip`."""
    fwd = _unit(fwd)
    return vsub(tip, vscale(fwd, SHOVEL_TIP)), fwd


SET_TIP = (0.3, GROUND, -1.5)
SET_FWD = _unit((0.0, -0.94, -0.34))


def sunk(depth, fwd=SET_FWD):
    """The set blade driven `depth` studs down along its shaft: (grip, fwd, tread)."""
    tip = vadd(SET_TIP, vscale(fwd, depth / -fwd[1]))
    grip, fwd = planted(tip, fwd)
    return grip, fwd, vsub(tip, vscale(fwd, TREAD))


def levered(angle):
    """The sunk blade levered back: the shaft turned about where it meets the
    ground, `angle` degrees off the upright (the handle comes back and down)."""
    a = math.radians(angle)
    f = (0.0, -math.cos(a), -math.sin(a))
    pivot = SET_TIP
    return vsub(pivot, vscale(f, SHOVEL_TIP - 0.6)), f


def on_tread(tread):
    """The right boot standing on the blade's top edge."""
    return (tread[0] + 0.14, tread[2], 0.0, tread[1] - GROUND + 0.03)


DIG_FEET = ((0.55, 0.15), (-0.5, 0.3))
UPRIGHT_LEFT = -0.3  # on an upright shovel the left hand is on the T-handle with the right


def dig_set(g):
    grip, f, _ = sunk(0.0)
    pel = (-10.0, 0.0, 0.0, 0.0, -0.14, 0.04)
    return shovel(grip, f, pel, (-14.0, 0.0, 0.0), (-16.0, 0.0, 0.0), g, feet(pel, g["legs"], *DIG_FEET),
                  left_at=UPRIGHT_LEFT)


def from_tip(tip, f):
    f = _unit(f)
    return vsub(tip, vscale(f, SHOVEL_TIP)), f


SCOOP_FEET = ((0.62, 0.05), (-0.55, 0.3, -18.0))


def dig_scoop(g):
    """Bent way over, the full blade pulled up out of the ground ahead: ShovelToss starts here."""
    pel = (-30.0, -6.0, 0.0, 0.0, -0.6, 0.28)
    grip, f = from_tip((0.1, GROUND + 0.35, -2.75), (-0.06, -0.55, -0.83))
    return shovel(grip, f, pel, (-26.0, -16.0, 0.0), (-4.0, 8.0, 0.0), g, feet(pel, g["legs"], *SCOOP_FEET),
                  left_at=0.6)


SHOVEL_SECONDS = 2.3
SHOVEL_STAMP = 0.44
SHOVEL_SCOOP = 1.08
SHOVEL_DUMP = 1.42


def shovel_dig():
    g = shovel_g()
    dig_set(g)
    start = dig_set(g)
    L = DIG_FEET[1]
    Lk = (L[0], L[1], -22.0)  # the left heel up in the deep bends (keeps the shin off the ground)
    up_l = UPRIGHT_LEFT
    grip0, f0, tread0 = sunk(0.0)
    # the right knee comes up high over the blade (rocked back onto the left foot)
    p = (-2.0, 6.0, 0.0, -0.06, -0.04, 0.1)
    lift = shovel(grip0, f0, p, (-6.0, 4.0, 0.0), (-24.0, 0.0, 0.0), g,
                  feet(p, g["legs"], (0.42, -0.7, 10.0, 0.95), L), left_at=up_l)
    p = (-6.0, 0.0, 0.0, 0.0, -0.08, -0.12)
    on = shovel(grip0, f0, p, (-10.0, 0.0, 0.0), (-24.0, 0.0, 0.0), g, feet(p, g["legs"], on_tread(tread0), L),
                left_at=up_l)
    # up onto it: all the weight on the blade, the left foot off the ground
    p = (-2.0, 0.0, -3.0, 0.06, 0.16, -0.36)
    up_ = shovel(grip0, f0, p, (-6.0, 0.0, 0.0), (-18.0, 0.0, 0.0), g,
                 feet(p, g["legs"], on_tread(tread0), (-0.45, 0.3, -30.0, 0.4)), left_at=up_l)
    grip1, f1, tread1 = sunk(0.32)
    p = (-14.0, 0.0, 0.0, 0.0, -0.42, -0.28)
    drive = shovel(grip1, f1, p, (-20.0, 0.0, 0.0), (-26.0, 0.0, 0.0), g, feet(p, g["legs"], on_tread(tread1), Lk),
                   left_at=up_l)
    p = (-8.0, 0.0, 0.0, 0.0, -0.2, -0.3)
    bounce = shovel(grip1, f1, p, (-12.0, 0.0, 0.0), (-20.0, 0.0, 0.0), g,
                    feet(p, g["legs"], on_tread(tread1), (L[0], L[1], -26.0)), left_at=up_l)
    grip2, f2, tread2 = sunk(0.55)
    p = (-16.0, 0.0, 0.0, 0.0, -0.5, -0.26)
    drive2 = shovel(grip2, f2, p, (-24.0, 0.0, 0.0), (-28.0, 0.0, 0.0), g, feet(p, g["legs"], on_tread(tread2), Lk),
                    left_at=up_l)
    # off the tread, the handle hauled back and down
    R = (0.62, 0.05, -14.0)
    grip, f = levered(26.0)
    p = (-12.0, 0.0, 0.0, 0.0, -0.5, 0.16)
    lever = shovel(grip, f, p, (-20.0, 0.0, 0.0), (-10.0, 0.0, 0.0), g, feet(p, g["legs"], R, Lk), left_at=0.45)
    # bent way over and REALLY dug in, the blade driven along the ground far ahead
    p = (-32.0, -6.0, 0.0, 0.0, -0.66, 0.32)
    grip, f = from_tip((0.08, GROUND - 0.08, -3.05), (-0.04, -0.68, -0.73))
    dig = shovel(grip, f, p, (-30.0, -16.0, 0.0), (-2.0, 8.0, 0.0), g, feet(p, g["legs"], R, SCOOP_FEET[1]),
                 left_at=0.6)
    scoop = dig_scoop(g)
    # the dip before the heave, the load low
    p = (-34.0, -10.0, 0.0, 0.04, -0.72, 0.32)
    grip, f = from_tip((0.2, GROUND + 0.45, -2.5), (0.0, -0.6, -0.8))
    dip = shovel(grip, f, p, (-28.0, -20.0, 0.0), (-4.0, 10.0, 0.0), g, feet(p, g["legs"], R, SCOOP_FEET[1]),
                 left_at=0.6)
    # heaved up through the upright...
    p = (-2.0, 4.0, 0.0, 0.0, -0.22, 0.05)
    heave = shovel((0.3, 0.2, -0.95), (-0.1, 0.92, -0.38), p, (-2.0, 8.0, 0.0), (6.0, 0.0, 0.0), g,
                   feet(p, g["legs"], R, L), left_at=0.7)
    # ...and flung way over the back (the user's ask): hands carried behind the
    # head, elbows high, shaft tipped ~70-77 degrees past upright, arched hard
    # on the toes. The wrist may bend to 72 here, a deliberate flick.
    p = (16.0, 0.0, 0.0, 0.0, 0.12, 0.1)
    toes = ((R[0], R[1], -30.0), (L[0], L[1], -30.0))
    fling = shovel((0.25, 1.95, 0.5), (-0.08, 0.34, 0.94), p, (36.0, -4.0, 0.0), (40.0, 0.0, 0.0), g,
                   feet(p, g["legs"], *toes), left_at=0.25, most=72.0)
    p = (18.0, 0.0, 0.0, 0.0, 0.12, 0.12)
    over = shovel((0.22, 1.9, 0.62), (-0.08, 0.22, 0.97), p, (40.0, -4.0, 0.0), (44.0, 0.0, 0.0), g,
                  feet(p, g["legs"], *toes), left_at=0.25, most=72.0)
    # swung back down to set the blade again
    p = (-8.0, 0.0, 0.0, 0.0, -0.18, 0.02)
    down = shovel((0.3, -0.2, -1.0), (0.0, -0.7, -0.71), p, (-10.0, 0.0, 0.0), (-14.0, 0.0, 0.0), g,
                  feet(p, g["legs"], R[:2], L), left_at=0.3)
    keys = [
        K(0.0, start, CUBIC, INOUT),
        K(0.16, lift, CUBIC, OUT_),  # knee up high over the blade
        K(0.26, on, CUBIC, INOUT),  # boot on the tread
        K(0.36, up_, CUBIC, IN),  # up onto it, the other foot off the ground
        K(SHOVEL_STAMP, drive, CUBIC, OUT_),  # all the weight dropped: it bites
        K(0.5, bounce, CUBIC, INOUT),  # a bounce...
        K(0.56, drive2, CUBIC, OUT_),  # ...and in to the tread
        K(0.64, drive2, CUBIC, INOUT),
        K(0.78, lever, CUBIC, OUT_),  # off it, the handle hauled back
        K(0.94, dig, CUBIC, OUT_),  # bent way over, dug in far ahead
        K(SHOVEL_SCOOP, scoop, CUBIC, INOUT),  # pulled up full
        K(1.18, dip, CUBIC, IN),  # the dip before the heave
        K(1.32, heave, LINEAR, IN),
        K(SHOVEL_DUMP, fling, CUBIC, OUT_),  # flung over the back
        K(1.5, over, CUBIC, OUT_),
        K(1.66, over, CUBIC, INOUT),  # held, arched
        K(1.95, down, CUBIC, INOUT),
        K(SHOVEL_SECONDS, start, CUBIC, INOUT),
    ]
    return keys, tip_at(drive, (0.0, 0.0, -2.6)), tip_at(fling, (0.0, 0.2, -2.2))


if wanted("ShovelDig"):
    _DIG_KEYS, _BITE_AT, _DUMP_AT = shovel_dig()
    clip("ShovelDig", _DIG_KEYS, loop=True, priority=ACTION, only=None, group="Tools", label="Shovel dig",
         desc="The blade set ahead; the right knee comes up high and the boot steps onto the tread, the body rides "
              "up onto it with the other foot off the ground and drops its whole weight on it, a bounce and in again; "
              "off it with the handle hauled back, then bent way over and dug in far ahead, the blade heaved up full "
              "and the dirt flung way back over the head, arched back on the toes and held, then swung down to set "
              "again.",
         props=[("shovel", [(0.0, "R"), (1.0, "hide"), (SHOVEL_DUMP, "R")]),
                ("shovel_dirt", [(0.0, "hide"), (1.0, "R"), (SHOVEL_DUMP, "hide")])],
         events=[(SHOVEL_STAMP, "hit", _BITE_AT), (1.18, "swing", ("shovel_dirt", SHOVEL_DUMP)),
                 (SHOVEL_DUMP, "hit", _DUMP_AT)],
         lua="biteAt = %.2f, dumpAt = %.2f (dirt flies back over the head)" % (SHOVEL_STAMP, SHOVEL_DUMP))


TOSS_SECONDS = 2.1
TOSS_RELEASE = 0.78


def shovel_toss():
    g = shovel_g()
    dig_scoop(g)
    start = dig_scoop(g)
    R, L = (0.72, 0.15), (-0.65, -0.2)
    # sunk deep and wound right round to the right, the full blade low behind the hip
    p = (-12.0, -24.0, 0.0, 0.14, -0.66, 0.12)
    coil = shovel((0.92, -0.95, 0.2), (0.3, -0.42, -0.86), p, (-18.0, -30.0, 0.0), (-10.0, -22.0, 0.0), g,
                  feet(p, g["legs"], R, L))
    p = (-13.0, -27.0, 0.0, 0.16, -0.7, 0.14)
    coil2 = shovel((0.96, -1.0, 0.26), (0.34, -0.4, -0.85), p, (-20.0, -33.0, 0.0), (-12.0, -24.0, 0.0), g,
                   feet(p, g["legs"], R, L))
    # driven up and round off the right foot
    p = (0.0, 10.0, 0.0, -0.06, -0.3, 0.0)
    drive = shovel((0.4, -0.1, -0.85), (-0.3, 0.55, -0.78), p, (-4.0, 16.0, 0.0), (0.0, 8.0, 0.0), g,
                   feet(p, g["legs"], (R[0], R[1], -20.0), L))
    # flung high over the left shoulder: up on the right toes, the hips round
    toes = (R[0], R[1], -36.0)
    p = (10.0, 26.0, 0.0, -0.1, -0.1, 0.0)
    release = shovel((-0.05, 1.25, -0.8), (-0.55, 0.6, 0.58), p, (16.0, 30.0, 0.0), (20.0, 22.0, 0.0), g,
                     feet(p, g["legs"], toes, L), left_at=0.3)
    p = (12.0, 30.0, 0.0, -0.12, -0.08, 0.0)
    over = shovel((-0.15, 1.38, -0.68), (-0.6, 0.45, 0.66), p, (20.0, 34.0, 0.0), (24.0, 26.0, 0.0), g,
                  feet(p, g["legs"], toes, L), left_at=0.3)
    p = (4.0, 12.0, 0.0, -0.06, -0.12, 0.0)
    back = shovel((0.3, 0.2, -0.9), (-0.15, -0.3, -0.94), p, (2.0, 12.0, 0.0), (0.0, 8.0, 0.0), g,
                  feet(p, g["legs"], R, L), left_at=0.4)
    p = (-10.0, 0.0, 0.0, 0.0, -0.16, 0.04)
    grip, f, _ = sunk(0.0)
    end = shovel(grip, f, p, (-14.0, 0.0, 0.0), (-16.0, 0.0, 0.0), g, feet(p, g["legs"], R, L),
                 left_at=UPRIGHT_LEFT)
    keys = [
        K(0.0, start, CUBIC, INOUT),
        K(0.34, coil, CUBIC, OUT_),  # sunk deep, wound right round
        K(0.56, coil2, CUBIC, IN),  # the last creep of the coil
        K(0.68, drive, LINEAR, IN),  # driving up and round
        K(TOSS_RELEASE, release, CUBIC, OUT_),  # over the left shoulder: the dirt flies
        K(0.86, over, CUBIC, OUT_),
        K(1.1, over, CUBIC, INOUT),  # held up on the toes
        K(1.5, back, CUBIC, INOUT),
        K(TOSS_SECONDS, end, CUBIC, INOUT),  # blade set for the next dig
    ]
    return keys, tip_at(release, (0.0, 0.2, -2.2))


if wanted("ShovelToss"):
    _TOSS_KEYS, _TOSS_AT = shovel_toss()
    clip("ShovelToss", _TOSS_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Shovel toss",
         desc="Starting bent over with a full blade: sunk deep and wound right round to the right, a creep, then "
              "driven up and round off the right foot so the dirt is flung high over the left shoulder, held up on the "
              "toes with the hips turned through; back down with the blade set for the next dig.",
         props=[("shovel_dirt", [(0.0, "R"), (TOSS_RELEASE, "hide")]),
                ("shovel", [(0.0, "hide"), (TOSS_RELEASE, "R")])],
         events=[(0.56, "swing", ("shovel_dirt", TOSS_RELEASE)), (TOSS_RELEASE, "hit", _TOSS_AT)],
         lua="tossAt = %.2f (dirt flies back over the left shoulder); starts from ShovelDig's scoop (t %.2f)"
             % (TOSS_RELEASE, SHOVEL_SCOOP))


FIND_SECONDS = 3.1
FIND_CLANK = 0.34
FIND_GRAB = 1.62


def shovel_find():
    g = shovel_g()
    g["legs_k"] = kneel_g()
    dig_set(g)
    start = dig_set(g)
    R, L = DIG_FEET
    ul = UPRIGHT_LEFT
    # hoisted up to the chest for a hard jab, up on the toes
    p = (4.0, 0.0, 0.0, 0.0, 0.1, 0.06)
    raise_ = shovel((0.35, 0.25, -0.75), (0.0, -0.92, -0.38), p, (8.0, 0.0, 0.0), (-26.0, 0.0, 0.0), g,
                    feet(p, g["legs"], (R[0], R[1], -26.0), (L[0], L[1], -26.0)), left_at=ul)
    p = (6.0, 0.0, 0.0, 0.0, 0.14, 0.08)
    raise2 = shovel((0.35, 0.36, -0.7), (0.0, -0.92, -0.38), p, (10.0, 0.0, 0.0), (-28.0, 0.0, 0.0), g,
                    feet(p, g["legs"], (R[0], R[1], -30.0), (L[0], L[1], -30.0)), left_at=ul)
    # CLANK: driven down and stopped dead
    grip, f, _ = sunk(0.02)
    p = (-16.0, 0.0, 0.0, 0.0, -0.5, -0.04)
    clank = shovel(grip, f, p, (-22.0, 0.0, 0.0), (-26.0, 0.0, 0.0), g, feet(p, g["legs"], R, (L[0], L[1], -20.0)),
                   left_at=ul)
    # jarred: the blade bounces up, the whole body buzzes back
    grip, f, _ = sunk(-0.32)
    p = (8.0, 0.0, 5.0, 0.0, -0.18, 0.16)
    jar = shovel(grip, f, p, (14.0, 0.0, 7.0), (14.0, 0.0, 12.0), g, feet(p, g["legs"], R, L), left_at=ul)
    grip, f, _ = sunk(-0.12)
    p = (4.0, 0.0, -5.0, 0.0, -0.24, 0.12)
    jar2 = shovel(grip, f, p, (6.0, 0.0, -7.0), (4.0, 0.0, -12.0), g, feet(p, g["legs"], R, L), left_at=ul)
    grip, f, _ = sunk(-0.2)
    p = (5.0, 0.0, 3.0, 0.0, -0.2, 0.12)
    jar3 = shovel(grip, f, p, (8.0, 0.0, 4.0), (8.0, 0.0, 6.0), g, feet(p, g["legs"], R, L), left_at=ul)
    # bent way over it, head cocked: what was that?
    grip, f, _ = sunk(0.0)
    p = (-28.0, 0.0, 0.0, 0.0, -0.45, 0.3)
    peer = shovel(grip, f, p, (-30.0, 0.0, 0.0), (-6.0, 0.0, 22.0), g, feet(p, g["legs"], R, L), left_at=ul)
    p = (-30.0, 0.0, 0.0, 0.0, -0.48, 0.32)
    peer2 = shovel(grip, f, p, (-32.0, 0.0, 0.0), (-4.0, 0.0, -18.0), g, feet(p, g["legs"], R, L), left_at=ul)

    stuck_tip = (0.42, GROUND - 0.2, -1.45)

    def kneeling(chest, left_wrist, hd, pelvis=KNEEL):
        f = _unit((0.0, -0.97, -0.25))
        grip = vsub(stuck_tip, vscale(f, SHOVEL_TIP))
        right, g["r"] = hold("Right", pelvis, chest, grip, f, _cross_up(f), g["r"])
        left = reach_best("Left", pelvis, chest, left_wrist, g, "l")
        return merge(lean(pelvis, chest), kneel(pelvis, g["legs_k"]), right, left, head(*hd))

    hole = (-0.25, -2.02, -1.2)
    paw_in = kneeling((-48.0, 8.0, 0.0), hole, (-14.0, 0.0, 0.0))
    paw_out = kneeling((-42.0, 8.0, 0.0), (-0.65, -1.55, -0.45), (-18.0, 0.0, 0.0))
    grab = kneeling((-50.0, 8.0, 0.0), vadd(hole, (0.0, -0.06, 0.0)), (-16.0, 0.0, 0.0))
    tug = kneeling((-30.0, 8.0, 0.0), (-0.55, -1.55, -0.8), (-8.0, 0.0, 6.0))
    raised = kneeling((18.0, 6.0, -6.0), (-0.9, 2.2, -0.45), (30.0, 14.0, 0.0))
    raised2 = kneeling((22.0, 8.0, -8.0), (-0.95, 2.32, -0.35), (34.0, 16.0, 0.0))
    pump = kneeling((14.0, 6.0, -4.0), (-0.92, 1.85, -0.6), (24.0, 14.0, 0.0))
    keys = [
        K(0.0, start, CUBIC, INOUT),
        K(0.18, raise_, CUBIC, OUT_),  # hoisted high on the toes
        K(0.26, raise2, CUBIC, IN),
        K(FIND_CLANK, clank, CUBIC, OUT_),  # CLANK: something solid
        K(0.39, jar, CUBIC, OUT_),  # jarred back, the arms buzzing
        K(0.44, jar2, LINEAR, IN),
        K(0.49, jar3, LINEAR, IN),
        K(0.54, jar2, CUBIC, OUT_),
        K(0.8, peer, CUBIC, INOUT),  # bent right over it, head cocked
        K(0.98, peer2, CUBIC, INOUT),  # ...and the other way
        K(1.24, paw_in, CUBIC, INOUT),  # down on a knee, pawing at the hole
        K(1.34, paw_out, CUBIC, OUT_),
        K(1.44, paw_in, CUBIC, IN),
        K(1.53, paw_out, CUBIC, OUT_),
        K(FIND_GRAB, grab, CUBIC, OUT_),  # got it
        K(1.72, grab, CUBIC, IN),
        K(1.9, tug, CUBIC, OUT_),  # tugged out
        K(2.08, raised, CUBIC, OUT_),  # thrust up high, arched back
        K(2.14, raised2, CUBIC, OUT_),
        K(2.4, raised2, CUBIC, INOUT),
        K(2.52, pump, CUBIC, OUT_),  # pumped
        K(2.64, raised2, CUBIC, OUT_),
        K(FIND_SECONDS, raised, CUBIC, INOUT),
    ]
    return keys, tip_at(clank, (0.0, 0.0, -2.6)), tip_at(grab, (0.0, 0.0, -0.2), "Left")


if wanted("ShovelFind"):
    _SFIND_KEYS, _CLANK_AT, _GRAB_AT = shovel_find()
    clip("ShovelFind", _SFIND_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Shovel find",
         desc="Hoisted high on the toes and jabbed down hard: CLANK, the blade bounces and the whole body buzzes back; "
              "bent right over it with the head cocked one way then the other, down on one knee pawing at the hole, a "
              "grab, a tug, and the find thrust up high at arm's length with the chest arched back, pumped once.",
         props=[("shovel", [(0.0, "R")]), ("relic", [(0.0, "hide"), (FIND_GRAB, "L")])],
         events=[(0.26, "swing", ("shovel", FIND_CLANK)), (FIND_CLANK, "hit", _CLANK_AT),
                 (FIND_GRAB, "hit", _GRAB_AT)],
         lua="clankAt = %.2f, foundAt = %.2f" % (FIND_CLANK, FIND_GRAB))


# --- lantern -------------------------------------------------------------------------------------
LANTERN_SECONDS = 2.4
R_SHOULDER = (0.97, 0.85, 0.0)


def lantern_pose(u, g):
    th = 2 * math.pi * u
    s, c = math.sin(th), math.cos(th)
    phi = math.radians(-22.0 + 52.0 * s)  # where the light points (+ to the left)
    e = math.radians(20.0 + 22.0 * math.sin(2 * th + 0.5))  # raised high, then pushed out low
    d = (-math.cos(e) * math.sin(phi), math.sin(e), -math.cos(e) * math.cos(phi))
    high = math.sin(2 * th + 0.5)
    # the whole chest turns after the light, leans out under it and rises with it
    chest = (-8.0 + 12.0 * high, 0.65 * math.degrees(phi), -10.0 * c)
    wrist = vadd(shoulder_at("Right", NEUTRAL, chest), vscale(d, 1.6))
    arm = reach_best("Right", NEUTRAL, chest, wrist, g, "r")
    pose = merge(lean(NEUTRAL, chest), arm)
    up = _unit((0.2 * c, 1.0, 0.0))  # the lantern lags on its bail
    hand, _ = hand_limited(pose, "Right", (d[0], 0.0, d[2]), up, most=WRIST_MOST)
    hd = (4.0 + 10.0 * high, 0.5 * math.degrees(phi), 6.0 * c)
    base = merge(lean(NEUTRAL, chest), head(*hd))
    # the left hand up at the brow, shading the eyes, peering after the light
    brow = head_point(base, (-0.3, 0.3, -0.85))
    left = reach_best("Left", NEUTRAL, chest, brow, g, "l")
    lp = merge(pose, left)
    lhand, _ = hand_limited(lp, "Left", head_dir(base, (0.6, 0.0, -0.4)), head_dir(base, (0.0, 0.0, -1.0)),
                            most=WRIST_MOST)
    return merge(pose, hand, head(*hd), left, lhand)


def lantern_raise():
    g = {"r": (100.0, 10.0, 30.0, 0.0), "l": (120.0, -30.0, 120.0, 0.0)}
    lantern_pose(0.0, g)
    return cyc(lambda u: lantern_pose(u, g), LANTERN_SECONDS, 16)


if wanted("LanternRaise"):
    clip("LanternRaise", lantern_raise(), loop=True, priority=ACTION2, only=UPPER, group="Tools", label="Lantern",
         desc="The lantern held out at full stretch and swept wide across the dark, hoisted high then pushed out low, "
              "the chest turning, leaning and rising after it; the left hand shades the eyes, peering after the "
              "light. Upper body.",
         props=[("lantern", [(0.0, "R")])], base="AnimeIdle")


SIGNAL_SECONDS = 1.2


def lantern_signal_pose(u, g):
    th = 2 * math.pi * u
    s = math.sin(th)
    wrist = (0.75 + 1.15 * s, 2.4 - 0.45 * s * s, -0.25)  # a big rainbow arc over the head
    chest = (4.0, 14.0 * s, -16.0 * s)  # bent right over to each side with the swing
    arm = reach_best("Right", NEUTRAL, chest, wrist, g, "r")
    pose = merge(lean(NEUTRAL, chest), arm)
    up = _unit((0.5 * math.cos(th), 1.0, 0.0))  # it swings out on the bail with the arm
    hand, _ = hand_limited(pose, "Right", (0.0, 0.3, -1.0), up, most=WRIST_MOST)
    # the free arm flung out the other way as a counterweight
    left = loose_left(4.0 - 6.0 * s, 24.0 + 22.0 * s, 30.0)
    return merge(pose, hand, head(10.0, 14.0 * s, -8.0 * s), left)


def lantern_signal():
    g = {"r": (160.0, 20.0, 30.0, 0.0)}
    lantern_signal_pose(0.0, g)
    return cyc(lambda u: lantern_signal_pose(u, g), SIGNAL_SECONDS, 12)


if wanted("LanternSignal"):
    clip("LanternSignal", lantern_signal(), loop=True, priority=ACTION2, only=UPPER, group="Tools",
         label="Lantern signal",
         desc="The lantern swung overhead in huge side-to-side arcs to signal, the body bending right over to each "
              "side with the swing and the free arm flung out the other way. Upper body.",
         props=[("lantern", [(0.0, "R")])], base="AnimeIdle")


# --- spyglass ----------------------------------------------------------------------------------
SPY_SECONDS = 3.2
SPY_EYE = (0.27, 0.1, -0.6)  # the right eye on the head (head space)


def spy_at(sweep, g, lean_in=0.0, tilt=0.0):
    chest = (-6.0 - lean_in, sweep * 0.6, tilt)
    base = merge(lean(NEUTRAL, chest), head(-2.0 - 0.3 * lean_in, sweep * 0.45, -8.0 - 0.5 * tilt))
    eye = head_point(base, SPY_EYE)
    d = _unit(head_dir(base, (0.0, 0.0, -1.0)))
    up = head_dir(base, (0.0, 1.0, 0.0))
    grip = vadd(eye, vscale(d, 0.24))
    right, g["r"] = hold("Right", NEUTRAL, chest, grip, d, up, g["r"])
    d = held_fwd(NEUTRAL, chest, right)
    left, g["l"] = support("Left", NEUTRAL, chest, vadd(grip, vscale(d, 0.72)), g["l"], along=d)
    return merge(base, right, left)


def spy_g():
    return {"r": (100.0, 50.0, 120.0, 0.0), "l": (80.0, -20.0, 100.0, 0.0)}


def spyglass():
    g = spy_g()
    # wide to the left, less far right (past ~25 degrees right the glass can't stay at the eye);
    # craning in, then rearing back, and tipping into each side of the sweep
    f = lambda u: spy_at(4.0 + 34.0 * math.cos(2 * math.pi * u), g,
                         7.0 + 9.0 * math.sin(4 * math.pi * u), 8.0 * math.cos(2 * math.pi * u))
    f(0.0)
    return cyc(f, SPY_SECONDS, 16)


if wanted("Spyglass"):
    clip("Spyglass", spyglass(), loop=True, priority=ACTION2, only=UPPER, group="Tools", label="Spyglass",
         desc="The spyglass at the right eye in both hands, elbows up, sweeping the horizon wide left and right with "
              "the whole chest, craning far in and rearing back, tipping into each side of the sweep. Upper body.",
         props=[("spyglass", [(0.0, "R")])], base="AnimeIdle")


SPOT_SECONDS = 2.1
SPOT_AT = 0.4
POINT_AT = 0.9


def spyglass_spot():
    g = spy_g()
    spy_at(0.0, g)
    scan = spy_at(0.0, g)
    scan2 = spy_at(26.0, g, tilt=6.0)
    lock = spy_at(14.0, g, lean_in=20.0)
    lock2 = spy_at(14.0, g, lean_in=24.0)
    g["l2"] = (80.0, -20.0, 30.0, 0.0)

    def pointing(chest, d, hd, glass_grip):
        right, g["r"] = hold("Right", NEUTRAL, chest, glass_grip, (0.1, 0.9, -0.4), (0.0, 0.3, 1.0), g["r"])
        wrist = vadd((-0.97, 0.85, 0.0), vscale(d, 1.7))
        larm = reach_best("Left", NEUTRAL, chest, wrist, g, "l2")
        pose = merge(lean(NEUTRAL, chest), right, larm)
        hand, _ = hand_limited(pose, "Left", d, (0.0, 1.0, 0.0), most=WRIST_MOST)
        return merge(pose, hand, head(*hd))

    # the glass whipped down and the left arm thrown out at it, the whole chest driven round behind the point
    point = pointing((-14.0, 30.0, 6.0), _unit((-0.55, 0.3, -0.8)), (-4.0, 12.0, 0.0), (0.5, 0.15, -0.5))
    point2 = pointing((-17.0, 36.0, 8.0), _unit((-0.62, 0.28, -0.74)), (-6.0, 14.0, 0.0), (0.55, 0.1, -0.42))
    keys = [
        K(0.0, scan, CUBIC, INOUT),
        K(0.28, scan2, CUBIC, INOUT),  # scanning left...
        K(SPOT_AT, lock, CUBIC, OUT_),  # snap: there. Craned right in
        K(0.66, lock2, CUBIC, INOUT),
        K(0.8, lock2, CUBIC, IN),
        K(POINT_AT, point, CUBIC, OUT_),  # glass down, arm thrown out pointing
        K(0.96, point2, CUBIC, OUT_),
        K(SPOT_SECONDS, point2, CUBIC, INOUT),
    ]
    return keys


if wanted("SpyglassSpot"):
    clip("SpyglassSpot", spyglass_spot(), loop=False, priority=ACTION2, only=UPPER, group="Tools",
         label="Spyglass spot",
         desc="Scanning, then a snap stop on something and a long crane in; the glass whips down and the left arm is "
              "thrown out pointing hard at it, the whole chest driven round behind the point. Upper body.",
         props=[("spyglass", [(0.0, "R")])], base="AnimeIdle",
         lua="spotAt = %.2f, pointAt = %.2f (points about 35 degrees left of straight ahead, a little up)"
             % (SPOT_AT, POINT_AT))


# --- lockpicks ------------------------------------------------------------------------------------
LOCK_SECONDS = 1.6
LOCK_AT = (0.05, GROUND + 1.95, -1.5)
PROPS["strongbox"] = {
    "boxes": [((1.7, 1.3, 1.3), (0.0, 0.65, -2.15), (0, 0, 0), WOOD),
              ((1.3, 0.85, 1.0), (0.0, 1.72, -2.05), (0, 0, 0), (52, 70, 58)),
              ((1.36, 0.12, 1.06), (0.0, 2.0, -2.05), (0, 0, 0), (222, 170, 58)),
              ((0.3, 0.36, 0.06), (0.05, 1.95, -1.54), (0, 0, 0), (222, 170, 58))],
    "tip": (0.05, 1.95, -1.5),
}
LOCK_PROPS = [("strongbox", [(0.0, "ground:0,%.4f,0,0" % GROUND)]), ("tension", [(0.0, "L")]),
              ("lockpick", [(0.0, "R")])]


def lock_hands(pelvis, chest, g, rake=0.0, turn=0.0, back=0.0, jiggle=0.0):
    dl = _unit((0.3, 0.05 + 0.2 * turn, -1.0))
    t_at = vadd(LOCK_AT, (-0.04, -0.04 + jiggle, back))
    left, g["l"] = hold("Left", pelvis, chest, vsub(t_at, vscale(dl, 0.4)), dl, UP, g["l"])
    a = math.radians(14.0 * rake)
    dr = _unit((-0.25, 0.08 + math.sin(a), -math.cos(a)))
    tip = vadd(LOCK_AT, (0.04, 0.02, back))
    right, g["r"] = hold("Right", pelvis, chest, vsub(tip, vscale(dr, 0.55)), dr, UP, g["r"])
    return merge(left, right)


def lock_g():
    return {"legs": g_legs(), "r": (50.0, 0.0, 60.0, 0.0), "l": (50.0, -10.0, 60.0, 0.0)}


LOCK_FEET = ((0.66, 0.2), (-0.62, -0.4))


def lock_legs(pelvis, g, r_heel=0.0, l_heel=0.0):
    return feet(pelvis, g["legs"], (LOCK_FEET[0][0], LOCK_FEET[0][1], r_heel),
                (LOCK_FEET[1][0], LOCK_FEET[1][1], l_heel), turn=-12.0)


def lock_rhythm(u):
    """(rake stroke, listening) through a loop: three hard rakes, then a
    freeze with the ear right down at the lock, then easing off."""
    if u < 0.5:
        return math.sin(12.0 * math.pi * u), 0.0
    listen = smooth(0.0, 1.0, (u - 0.5) / 0.12) * (1.0 - smooth(0.0, 1.0, (u - 0.82) / 0.18))
    return 0.0, listen


def lock_pose(u, g):
    rake, listen = lock_rhythm(u)
    # hunched right over the lock, the shoulders rocking hard with each rake;
    # on the listen the whole body sinks in closer and the head tips right over
    pelvis = (-10.0 - 4.0 * listen, 4.0 * rake, 0.0, 0.05 * rake, -0.7 - 0.08 * listen, -0.04 * listen)
    chest = (-36.0 - 4.0 * rake - 8.0 * listen, 4.0 - 6.0 * rake, 5.0 * rake)
    hands = lock_hands(pelvis, chest, g, rake=1.6 * rake, jiggle=0.02 * rake)
    return merge(lean(pelvis, chest), lock_legs(pelvis, g, l_heel=-12.0), hands,
                 head(-2.0 + 4.0 * listen, 8.0 + 6.0 * listen, 20.0 + 6.0 * rake + 16.0 * listen))


def lockpick():
    g = lock_g()
    lock_pose(0.0, g)
    return cyc(lambda u: lock_pose(u, g), LOCK_SECONDS, 30)


if wanted("Lockpick"):
    clip("Lockpick", lockpick(), loop=True, priority=ACTION, only=None, group="Tools", label="Lockpicks",
         desc="Hunched right over a strongbox on a crate: the tension wrench in the left hand, three hard rakes of "
              "the pick with the shoulders rocking into each, then a freeze with the body sunk in and the head tipped "
              "right over, ear to the lock, listening.",
         props=LOCK_PROPS)


LOCK_POP = 0.3
LOCK_OK_SECONDS = 1.9


def lockpick_success():
    g = lock_g()
    lock_pose(0.0, g)
    start = lock_pose(0.0, g)
    p_in = (-14.0, 0.0, 0.0, 0.0, -0.76, -0.06)
    c_in = (-44.0, 2.0, 0.0)
    set_ = merge(lean(p_in, c_in), lock_legs(p_in, g, l_heel=-12.0), lock_hands(p_in, c_in, g, rake=-0.8, turn=0.6),
                 head(-2.0, 10.0, 34.0))
    # POP: the lock gives and the whole body jolts back off it
    p_pop = (2.0, 0.0, 0.0, 0.0, -0.6, 0.12)
    c_pop = (-14.0, 0.0, 0.0)
    pop = merge(lean(p_pop, c_pop), lock_legs(p_pop, g), lock_hands(p_pop, c_pop, g, back=0.1, turn=1.0),
                head(8.0, 0.0, -8.0))
    c_pop2 = (-12.0, 0.0, 0.0)
    pop2 = merge(lean(p_pop, c_pop2), lock_legs(p_pop, g), lock_hands(p_pop, c_pop2, g, back=0.11, turn=1.0),
                 head(10.0, 0.0, -10.0))

    def pumping(pelvis, chest, wrist, hd, toes=0.0, left=None):
        pelvis = settle(pelvis, *((LOCK_FEET[0][0], LOCK_FEET[0][1], toes), (LOCK_FEET[1][0], LOCK_FEET[1][1], toes)))
        right = reach_best("Right", pelvis, chest, wrist, g, "r")
        pose = merge(lean(pelvis, chest), right)
        hand, _ = hand_limited(pose, "Right", (0.0, 1.0, -0.2), (0.0, 0.0, 1.0), most=WRIST_MOST)
        return merge(pose, hand, lock_legs(pelvis, g, toes, toes), left or loose_left(-6.0, 18.0, 50.0),
                     head(*hd))

    # sprung up tall onto the toes, the fist (pick and all) punched straight up
    g["r"] = (160.0, 10.0, 30.0, 0.0)
    punch = pumping((8.0, -6.0, 0.0, 0.0, 0.12, 0.08), (16.0, -8.0, 0.0), (1.05, 2.5, -0.2), (24.0, -10.0, 0.0),
                    toes=-28.0)
    punch2 = pumping((10.0, -6.0, 0.0, 0.0, 0.14, 0.1), (20.0, -10.0, 0.0), (1.05, 2.6, -0.1), (28.0, -12.0, 0.0),
                     toes=-32.0)
    # ...and yanked down: YES
    yank = pumping((-6.0, 10.0, 0.0, 0.0, -0.34, 0.0), (-16.0, 14.0, -6.0), (0.62, -0.2, -0.65), (-10.0, 10.0, 0.0))
    yank2 = pumping((-7.0, 12.0, 0.0, 0.0, -0.38, 0.0), (-18.0, 16.0, -7.0), (0.6, -0.28, -0.6), (-12.0, 12.0, 0.0))
    keys = [
        K(0.0, start, CUBIC, INOUT),
        K(0.2, set_, CUBIC, IN),  # leaned right in for the last turn
        K(LOCK_POP, pop, CUBIC, OUT_),  # POP: the lock gives, the body jolts back
        K(0.36, pop2, CUBIC, OUT_),
        K(0.5, pop2, CUBIC, INOUT),
        K(0.7, punch, CUBIC, OUT_),  # sprung up, fist punched to the sky
        K(0.78, punch2, CUBIC, OUT_),
        K(0.96, punch2, CUBIC, IN),
        K(1.08, yank, CUBIC, OUT_),  # yanked down: YES
        K(1.14, yank2, CUBIC, OUT_),
        K(LOCK_OK_SECONDS, yank, CUBIC, INOUT),
    ]
    return keys


if wanted("LockpickSuccess"):
    clip("LockpickSuccess", lockpick_success(), loop=False, priority=ACTION, only=None, group="Tools",
         label="Lockpick success",
         desc="Leaned right in for the last turn, then POP: the lock gives and the body jolts back off it; sprung up "
              "tall onto the toes with the fist (pick and all) punched to the sky, then yanked down hard in a "
              "fist pump.",
         props=LOCK_PROPS, events=[(LOCK_POP, "hit", LOCK_AT)], lua="openAt = %.2f" % LOCK_POP)


# --- bear trap -----------------------------------------------------------------------------------
# Carried by its chain; down on one knee, the trap brought up in both hands
# and its jaws wrenched open against the springs (shaking with it), slammed
# down set, and a jump back from it.
TRAP_SECONDS = 2.5
TRAP_OPEN = 0.8
TRAP_DOWN = 1.36
_SHUT = [((1.0, 0.08, 1.0), (0, 0, 0), (0, 0, 0), DARK),
         ((1.0, 0.3, 0.06), (0, 0.15, -0.04), (0, 0, 0), STEEL),
         ((1.0, 0.3, 0.06), (0, 0.15, 0.04), (0, 0, 0), STEEL),
         ((0.24, 0.05, 0.24), (0, 0.06, 0.3), (0, 0, 0), (222, 170, 58))]
_OPEN = [((1.0, 0.08, 1.0), (0, 0, 0), (0, 0, 0), DARK),
         ((1.0, 0.3, 0.06), (0, 0.12, -0.47), (0, 0, 0), STEEL),
         ((1.0, 0.3, 0.06), (0, 0.12, 0.47), (0, 0, 0), STEEL),
         ((0.24, 0.05, 0.24), (0, 0.06, 0.0), (0, 0, 0), (222, 170, 58))]
PROPS["beartrap_shut"] = {"boxes": _SHUT, "tip": (0, 0.1, 0)}
PROPS["beartrap"] = {"boxes": _OPEN, "tip": (0, 0.1, 0)}
PROPS["beartrap_hang"] = {
    "boxes": [((0.05, 0.05, 0.62), (0, 0, -0.31), (0, 0, 0), STEEL)]
    + [(s, (c[0], -c[2], -0.7 + c[1]), (r[0] + 90, r[1], r[2]), col) for s, c, r, col in _SHUT],
    "tip": (0, 0, -0.7),
}
TRAP_HELD = (0.0, -1.35, -1.25)  # the trap's middle, held up in front of the kneeling body
TRAP_GROUND = (0.0, GROUND + 0.04, -1.35)


def trap_hands(pelvis, chest, middle, half, g):
    """Both hands on the jaws, `half` out from the middle each side, pointing in."""
    right, g["r"] = hold("Right", pelvis, chest, vadd(middle, (half, 0.0, 0.0)), (-0.6, 0.0, -0.8), UP, g["r"])
    left, g["l"] = hold("Left", pelvis, chest, vadd(middle, (-half, 0.0, 0.0)), (0.6, 0.0, -0.8), UP, g["l"])
    return merge(right, left)


def bear_trap_set():
    g = {"legs": g_legs(), "kneel": kneel_g(), "r": (40.0, 0.0, 60.0, 0.0), "l": (40.0, -10.0, 60.0, 0.0)}

    def standing(chest, extra, hd=(0.0, 0.0, 0.0), pelvis=STAND, lg=None):
        return merge(lean(pelvis, chest), lg or stand_legs(pelvis, g["legs"]), extra, head(*hd))

    def kneeling(chest, extra, hd, pelvis=KNEEL):
        return merge(lean(pelvis, chest), kneel(pelvis, g["kneel"]), extra, head(*hd))

    carry_arm, g["r"] = hold("Right", STAND, (-2.0, 0.0, 0.0), (0.62, -0.75, -0.55), (0.0, -1.0, 0.0), (0.0, 0.0, -1.0),
                             g["r"])
    carry = standing((-2.0, 0.0, 0.0), merge(carry_arm, loose_left()))
    lifted = kneeling((-14.0, 0.0, 0.0), trap_hands(KNEEL, (-14.0, 0.0, 0.0), TRAP_HELD, 0.52, g), (-12.0, 0.0, 0.0))
    # wrenching the jaws against the springs: the shoulders shaking side to side, the chest hunched over it
    strain = []
    for k, sgn in enumerate((1.0, -1.0, 1.0, -1.0)):
        ch = (-18.0 + 2.0 * k, 0.0, 9.0 * sgn)
        strain.append(kneeling(ch, trap_hands(KNEEL, ch, vadd(TRAP_HELD, (0.0, 0.06 + 0.02 * k, 0.06)),
                                              0.56 + 0.03 * k, g), (-14.0, 0.0, 14.0 * sgn)))
    # snap: open, wrenched wide, the chest thrown up and back
    wrenched = kneeling((4.0, 0.0, 0.0), trap_hands(KNEEL, (4.0, 0.0, 0.0), vadd(TRAP_HELD, (0.0, 0.1, 0.06)),
                                                    0.74, g), (6.0, 0.0, 0.0))
    wrenched2 = kneeling((8.0, 0.0, 0.0), trap_hands(KNEEL, (8.0, 0.0, 0.0), vadd(TRAP_HELD, (0.0, 0.12, 0.08)),
                                                     0.78, g), (10.0, 0.0, 0.0))
    # hoisted up over the head: the wind-up for the slam
    raise_ = kneeling((14.0, 0.0, 0.0), trap_hands(KNEEL, (14.0, 0.0, 0.0), (0.0, 0.55, -0.55), 0.7, g),
                      (24.0, 0.0, 0.0))
    low_mid = (0.0, -2.3, -1.4)
    slam = kneeling((-52.0, 0.0, 0.0), trap_hands(KNEEL, (-52.0, 0.0, 0.0), low_mid, 0.7, g), (-2.0, 0.0, 0.0))
    # hands snatched off it and flung up and back
    g["r"], g["l"] = (40.0, 20.0, 100.0, 0.0), (40.0, -20.0, 100.0, 0.0)
    c_off = (6.0, 0.0, 0.0)
    snatch = kneeling(c_off, merge(reach_best("Right", KNEEL, c_off, (0.95, 0.35, 0.1), g, "r"),
                                   reach_best("Left", KNEEL, c_off, (-0.95, 0.35, 0.1), g, "l")), (-16.0, 0.0, 0.0))
    # a startled hop up off the knee, feet tucked, hands up
    air = (10.0, 0.0, 0.0, 0.0, 0.18, 0.3)
    hop_legs = feet(air, g["legs"], (0.5, 0.25, -24.0, 0.3), (-0.5, 0.15, -24.0, 0.3))
    guard = merge(reach_best("Right", air, (14.0, 0.0, 0.0), (0.75, 1.2, -0.6), g, "r"),
                  reach_best("Left", air, (14.0, 0.0, 0.0), (-0.75, 1.2, -0.6), g, "l"))
    hop = standing((14.0, 0.0, 0.0), guard, (-14.0, 0.0, 0.0), pelvis=air, lg=hop_legs)
    landed_p = (6.0, 0.0, 0.0, 0.0, -0.4, 0.26)
    land_legs = feet(landed_p, g["legs"], (0.5, 0.25), (-0.5, 0.15))
    guard2 = merge(reach_best("Right", landed_p, (10.0, 0.0, 0.0), (0.6, 0.5, -0.8), g, "r"),
                   reach_best("Left", landed_p, (10.0, 0.0, 0.0), (-0.6, 0.5, -0.8), g, "l"))
    landed = standing((10.0, 0.0, 0.0), guard2, (-16.0, 0.0, 0.0), pelvis=landed_p, lg=land_legs)
    up_p = (4.0, 0.0, 0.0, 0.0, -0.08, 0.14)
    up = standing((6.0, 0.0, 0.0), both_loose(-4.0, 14.0, 30.0), (-10.0, 0.0, 0.0), pelvis=up_p,
                  lg=feet(up_p, g["legs"], (0.5, 0.25), (-0.5, 0.15)))

    shut_place = offset_from(lifted, "Right", matrix(0.0, 0.0, 0.0), TRAP_HELD)
    open_place = offset_from(wrenched, "Right", matrix(0.0, 0.0, 0.0), vadd(TRAP_HELD, (0.0, 0.1, 0.06)))
    keys = [
        K(0.0, carry, CUBIC, INOUT),
        K(0.38, lifted, CUBIC, OUT_),  # down on the knee, the trap up in both hands
        K(0.46, lifted, CUBIC, IN),
        K(0.55, strain[0], CUBIC, INOUT),  # wrenching against the springs, shaking
        K(0.62, strain[1], LINEAR, IN),
        K(0.69, strain[2], LINEAR, IN),
        K(0.76, strain[3], CUBIC, IN),
        K(TRAP_OPEN, wrenched, CUBIC, OUT_),  # snap: open, thrown up and back
        K(0.86, wrenched2, CUBIC, OUT_),
        K(0.98, wrenched2, CUBIC, INOUT),
        K(1.18, raise_, CUBIC, OUT_),  # hoisted up over the head...
        K(1.26, raise_, CUBIC, IN),
        K(TRAP_DOWN, slam, CUBIC, OUT_),  # ...and slammed down set
        K(1.46, slam, CUBIC, INOUT),
        K(1.54, snatch, CUBIC, OUT_),  # hands snatched off it
        K(1.72, hop, CUBIC, OUT_),  # a startled hop up off the knee
        K(1.86, landed, CUBIC, OUT_),  # landed, hands up
        K(2.0, landed, CUBIC, INOUT),
        K(TRAP_SECONDS, up, CUBIC, INOUT),
    ]
    props = [
        ("beartrap_hang", [(0.0, "R"), (0.3, "hide")]),
        ("beartrap_shut", [(0.0, "hide"), (0.3, shut_place), (0.78, "hide")]),
        ("beartrap", [(0.0, "hide"), (0.78, open_place), (TRAP_DOWN, "ground:%.2f,%.3f,%.2f,0" % TRAP_GROUND)]),
    ]
    return keys, props


if wanted("BearTrapSet"):
    _TRAP_KEYS, _TRAP_PROPS = bear_trap_set()
    clip("BearTrapSet", _TRAP_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Bear trap",
         desc="Carried by its chain; down on one knee, the jaws wrenched open against the springs with the shoulders "
              "shaking hard, snapped wide with the chest thrown back, hoisted up over the head and slammed down set "
              "with the whole body folding over it; the hands snatched off it and a startled hop up off the knee, "
              "landing with the hands up.",
         props=_TRAP_PROPS, events=[(TRAP_OPEN, "hit", TRAP_HELD), (TRAP_DOWN, "hit", TRAP_GROUND)],
         lua="openAt = %.2f, setAt = %.2f (the trap goes into the world here, at about (0, ground, -1.35) from the "
             "root)" % (TRAP_OPEN, TRAP_DOWN))


# --- field tonic ---------------------------------------------------------------------------------
TONIC_SECONDS = 2.4
TONIC_POP = 0.36
TONIC_FLICK = 1.78
MOUTH = (0.0, -0.28, -0.58)  # head space
# the open bottle held across the fist for the swig: its neck along grip +X
PROPS["tonic_open"] = {
    "boxes": [((0.3, 0.3, 0.5), (0, 0, -0.05), (0, 0, 0), GLASS),
              ((0.14, 0.14, 0.22), (0, 0, -0.38), (0, 0, 0), GLASS)],
    "tip": (0, 0, -0.5),
}
PROPS["tonic_swig"] = {
    "boxes": [((0.5, 0.3, 0.3), (0.05, 0.0, 0.0), (0, 0, 0), GLASS),
              ((0.22, 0.14, 0.14), (0.38, 0.0, 0.0), (0, 0, 0), GLASS)],
    "tip": (0.5, 0.0, 0.0),
}
SWIG_NECK = 0.5


def drink_tonic():
    g = {"r": (60.0, 20.0, 80.0, 0.0), "l": (40.0, -10.0, 60.0, 0.0)}
    rest = merge(lean(NEUTRAL, (0.0, 0.0, 0.0)), both_loose())

    def held(chest, grip, fwd, up, hd, left=None):
        right, g["r"] = hold("Right", NEUTRAL, chest, grip, _unit(fwd), _unit(up), g["r"])
        return merge(lean(NEUTRAL, chest), right, left if left is not None else loose_left(), head(*hd))

    snatch = held((-14.0, 30.0, 0.0), (0.82, -0.72, -0.2), (0.1, -1.0, -0.1), (0.0, 0.0, -1.0), (-24.0, -20.0, 0.0))
    up_ = held((-2.0, 6.0, 0.0), (0.3, 0.3, -0.78), (-0.1, 1.0, -0.15), (0.0, 0.2, 1.0), (-6.0, 4.0, 0.0))
    pop = held((8.0, 6.0, 0.0), (0.32, 0.4, -0.72), (-0.2, 1.0, -0.05), (0.0, 0.1, 1.0), (12.0, 12.0, -10.0))

    def chug(chest, hd, steep):
        """Elbow up, the bottle across the fist (tonic_swig: neck along grip +X)
        tipped down into the mouth; the hand stays straight on the forearm."""
        base = merge(lean(NEUTRAL, chest), head(*hd))
        mouth = head_point(base, MOUTH)
        neck = _unit((-0.6, -steep, 0.55))
        grip = vsub(mouth, vscale(neck, SWIG_NECK))
        f = _unit(vsub(grip, (0.97, 0.75, 0.0)))
        for _ in range(3):
            up = _cross((-f[0], -f[1], -f[2]), neck)  # so the grip's +X runs along `neck`
            right, g["r"] = hold("Right", NEUTRAL, chest, grip, f, up, g["r"])
            f = forearm_dir(merge(lean(NEUTRAL, chest), right), "Right")
        return merge(lean(NEUTRAL, chest), right, loose_left(-10.0, 30.0, 50.0), head(*hd))

    # thrown right back, the head tipped all the way up, the chest arched
    gulp1 = chug((22.0, 2.0, 0.0), (44.0, 0.0, 0.0), 0.8)
    gulp2 = chug((30.0, 2.0, 0.0), (60.0, 0.0, 6.0), 1.1)
    # snapped forward over it: a full-body shudder, the chest and head shaking hard
    def lowered(rz, hy, rx=-26.0):
        return held((rx, 0.0, rz), (0.72, -0.15, -0.62), (0.2, 0.6, -0.8), (0.0, 1.0, 0.6), (-24.0, hy, -rz))
    shudder = [lowered(12.0, 22.0), lowered(-12.0, -22.0), lowered(10.0, 18.0, -24.0), lowered(-8.0, -14.0, -22.0)]

    def wiping(x_from, twist):
        chest = (-10.0, twist, 0.0)
        base = merge(lean(NEUTRAL, chest), head(-12.0, 0.0, 0.0))
        left = reach_best("Left", NEUTRAL, chest, head_point(base, (x_from, -0.3, -0.82)), g, "l")
        return held(chest, (0.72, 0.0, -0.62), (0.2, 0.6, -0.8), (0.0, 1.0, 0.6),
                    (-10.0, -16.0 if x_from > 0 else 16.0, 0.0), left)

    wipe_a = wiping(-0.45, 16.0)
    wipe_b = wiping(0.6, -16.0)
    # wound right round across the body, then flung out wide behind
    wind = held((-6.0, 36.0, 0.0), (0.15, 0.55, -0.7), (0.3, 0.9, 0.3), (0.0, 0.3, -1.0), (-6.0, 8.0, 0.0))
    flick = held((-2.0, -38.0, 0.0), (1.5, 0.35, 0.35), (1.0, 0.2, 0.6), (0.0, 1.0, 0.0), (-4.0, -24.0, 0.0))
    flick2 = held((0.0, -44.0, -4.0), (1.5, 0.3, 0.55), (1.0, 0.0, 0.8), (0.0, 1.0, 0.0), (-2.0, -26.0, 0.0))

    keys = [
        K(0.0, rest, CUBIC, IN),
        K(0.14, snatch, CUBIC, OUT_),  # snatched off the belt with a big turn
        K(0.28, up_, CUBIC, INOUT),
        K(TONIC_POP, pop, CUBIC, OUT_),  # thumb flicks the cork off: the head jerks back
        K(0.42, pop, CUBIC, INOUT),
        K(0.54, gulp1, CUBIC, INOUT),  # thrown right back, chugging
        K(0.88, gulp2, CUBIC, INOUT),
        K(1.0, gulp2, CUBIC, IN),
        K(1.1, shudder[0], CUBIC, OUT_),  # snapped over it: a full-body shudder
        K(1.16, shudder[1], LINEAR, IN),
        K(1.22, shudder[2], LINEAR, IN),
        K(1.28, shudder[3], LINEAR, IN),
        K(1.36, lowered(0.0, 0.0, -20.0), CUBIC, OUT_),
        K(1.46, wipe_a, CUBIC, INOUT),
        K(1.58, wipe_b, CUBIC, IN),  # the back of the hand drags across the mouth
        K(1.7, wind, CUBIC, IN),  # wound right round...
        K(TONIC_FLICK, flick, CUBIC, OUT_),  # ...and the empty flung away, arm thrown wide
        K(1.84, flick2, CUBIC, OUT_),
        K(1.96, flick2, CUBIC, INOUT),
        K(TONIC_SECONDS, rest, CUBIC, INOUT),
    ]
    cork = grip_point(fk(pop), "Right", (0.0, 0.0, -0.55))
    return keys, cork


if wanted("DrinkTonic"):
    _TONIC_KEYS, _CORK = drink_tonic()
    clip("DrinkTonic", _TONIC_KEYS, loop=False, priority=ACTION2, only=UPPER, group="Tools", label="Tonic",
         desc="Bottle snatched off the belt with a big turn, the cork thumbed off with a jerk of the head, thrown right "
              "back with the head tipped all the way up for a long chug, snapped forward into a full-body shudder, the "
              "back of the hand dragged across the mouth, and the empty wound across the body and flung away wide. "
              "Upper body.",
         props=[("tonic", [(0.0, "hide"), (0.12, "R"), (TONIC_POP, "hide")]),
                ("tonic_open", [(0.0, "hide"), (TONIC_POP, "R"), (0.46, "hide"), (1.04, "R"), (TONIC_FLICK, "hide")]),
                ("tonic_swig", [(0.0, "hide"), (0.46, "R"), (1.04, "hide")])],
         events=[(TONIC_POP, "hit", tuple(round(v, 2) for v in _CORK)), (TONIC_FLICK, "throw", "tonic_open")],
         lua="healAt = 0.80 (mid-chug), popAt = %.2f, throwAt = %.2f" % (TONIC_POP, TONIC_FLICK), base="AnimeIdle")


# --- camp kit ------------------------------------------------------------------------------------
CAMP_SECONDS = 3.1
CAMP_GRAB = 0.3
CAMP_DROP = 0.86
CAMP_OPEN = 1.26
CAMP_STRIKE = 1.8
CAMP_FIRE = 2.24
FIRE_AT = (1.35, GROUND, -1.25)
ROLL_AT = (-0.15, GROUND + 0.04, -3.0)


def camp_kit():
    g = {"legs": g_legs(), "kneel": kneel_g(), "r": (60.0, 10.0, 80.0, 0.0), "l": (40.0, -10.0, 60.0, 0.0)}

    def standing(chest, extra, hd=(0.0, 0.0, 0.0), pelvis=STAND):
        return merge(lean(pelvis, chest), stand_legs(pelvis, g["legs"]), extra, head(*hd))

    def kneeling(chest, extra, hd):
        return merge(lean(KNEEL, chest), kneel(KNEEL, g["kneel"]), extra, head(*hd))

    def arm(side, pelvis, chest, wrist):
        return reach_best(side, pelvis, chest, wrist, g, "r" if side == "Right" else "l")

    start = standing((0.0, 0.0, 0.0), both_loose())
    # twisted hard round, the arm thrown up over the shoulder for the roll
    c_grab = (8.0, -44.0, -6.0)
    grab = standing(c_grab, merge(arm("Right", STAND, c_grab, (0.45, 1.45, 0.3)), loose_left(10.0, 20.0, 40.0)),
                    (-2.0, -44.0, 0.0))
    # swung round overhead in both hands: the wind-up for the slam
    c_over = (14.0, 0.0, 0.0)
    over_mid = (0.0, 2.25, -0.3)
    overhead = standing(c_over, merge(arm("Right", STAND, c_over, vadd(over_mid, (0.55, 0.0, 0.0))),
                                      arm("Left", STAND, c_over, vadd(over_mid, (-0.55, 0.0, 0.0)))),
                        (16.0, 0.0, 0.0))
    # dropped to the knee and slammed down, folded right over it
    c_drop = (-52.0, 0.0, 0.0)
    dropped = kneeling(c_drop, merge(arm("Right", KNEEL, c_drop, (0.5, -2.1, -1.5)),
                                     arm("Left", KNEEL, c_drop, (-0.6, -2.1, -1.5))), (-14.0, 0.0, 0.0))
    c_cock = (-18.0, 0.0, 0.0)
    cocked = kneeling(c_cock, merge(arm("Right", KNEEL, c_cock, (0.45, -1.65, -0.95)),
                                    arm("Left", KNEEL, c_cock, (-0.55, -1.65, -0.95))), (-16.0, 0.0, 0.0))
    # shoved at full stretch, the whole body thrown after it
    c_shove = (-60.0, 0.0, 0.0)
    shove = kneeling(c_shove, merge(arm("Right", KNEEL, c_shove, (0.42, -2.15, -2.45)),
                                    arm("Left", KNEEL, c_shove, (-0.52, -2.15, -2.45))), (-10.0, 0.0, 0.0))
    # the match raised high across the body, the box low in the left...
    c_turn = (-4.0, 26.0, 0.0)
    ready = kneeling(c_turn, merge(arm("Right", KNEEL, c_turn, (-0.3, 0.45, -0.8)),
                                   arm("Left", KNEEL, c_turn, (-0.2, -0.95, -0.85))), (-10.0, 6.0, 0.0))
    # ...and struck in a huge arc down and out wide to the right, the chest wrenched round after it
    c_struck = (-22.0, -42.0, -8.0)
    struck = kneeling(c_struck, merge(arm("Right", KNEEL, c_struck, (1.6, -1.25, -0.45)),
                                      arm("Left", KNEEL, c_struck, (0.0, -0.95, -0.8))), (-20.0, -40.0, 0.0))
    c_low = (-36.0, -30.0, 0.0)
    lit_r = vadd(FIRE_AT, (-0.15, 0.85, 0.15))
    cupped = kneeling(c_low, merge(arm("Right", KNEEL, c_low, lit_r),
                                   arm("Left", KNEEL, c_low, vadd(lit_r, (-0.2, 0.15, -0.25)))), (-26.0, -32.0, 0.0))
    # it catches: thrown right back, arms up in front of the face
    c_back = (24.0, -14.0, 4.0)
    flare = kneeling(c_back, merge(arm("Right", KNEEL, c_back, (0.55, 0.15, -0.55)),
                                   arm("Left", KNEEL, c_back, (-0.25, 0.05, -0.65))), (16.0, -20.0, 0.0))
    c_back2 = (28.0, -14.0, 6.0)
    flare2 = kneeling(c_back2, merge(arm("Right", KNEEL, c_back2, (0.6, 0.25, -0.45)),
                                     arm("Left", KNEEL, c_back2, (-0.2, 0.15, -0.55))), (20.0, -22.0, 0.0))
    c_settle = (6.0, -14.0, 0.0)
    settled = kneeling(c_settle, merge(arm("Right", KNEEL, c_settle, (0.75, -0.75, -0.45)),
                                       arm("Left", KNEEL, c_settle, (-0.3, -0.85, -0.65))), (2.0, -22.0, 0.0))
    up = standing((2.0, -10.0, 0.0), both_loose(-2.0, 10.0, 26.0), (-8.0, -16.0, 0.0),
                  pelvis=(2.0, 0.0, 0.0, 0.0, -0.06, 0.0))

    R_t, p_t = fk(grab)["UpperTorso"]
    stow_p = vadd(p_t, _apply(R_t, PROPS["bedroll"]["stow"][1]))
    grab_place = offset_from(grab, "Right", R_t, stow_p)
    match_tip = grip_point(fk(struck), "Right", (0.0, 0.0, -0.27))

    keys = [
        K(0.0, start, CUBIC, IN),
        K(CAMP_GRAB, grab, CUBIC, OUT_),  # twisted hard round, over the shoulder
        K(0.38, grab, CUBIC, INOUT),
        K(0.6, overhead, CUBIC, OUT_),  # swung up overhead...
        K(0.7, overhead, CUBIC, IN),
        K(CAMP_DROP, dropped, CUBIC, OUT_),  # ...dropped to the knee and slammed down
        K(0.98, dropped, CUBIC, INOUT),
        K(1.12, cocked, CUBIC, IN),  # drawn back...
        K(CAMP_OPEN, shove, CUBIC, OUT_),  # ...and shoved at full stretch: it rolls out
        K(1.4, shove, CUBIC, INOUT),
        K(1.64, ready, CUBIC, INOUT),  # match raised high across the body
        K(1.7, ready, CUBIC, IN),
        K(CAMP_STRIKE, struck, CUBIC, OUT_),  # struck in a huge arc out wide
        K(1.92, struck, CUBIC, INOUT),
        K(2.14, cupped, CUBIC, IN),  # cupped to the kindling
        K(CAMP_FIRE, flare, CUBIC, OUT_),  # it catches: thrown right back
        K(2.3, flare2, CUBIC, OUT_),
        K(2.46, flare2, CUBIC, INOUT),
        K(2.7, settled, CUBIC, INOUT),
        K(CAMP_SECONDS, up, CUBIC, OUT_),
    ]
    roll_ground = "ground:%.2f,%.3f,%.2f,0" % (ROLL_AT[0], GROUND + 0.22, -1.6)
    props = [
        ("bedroll", [(0.0, "stow"), (CAMP_GRAB, grab_place), (CAMP_DROP, roll_ground), (CAMP_OPEN, "hide")]),
        ("bedroll_open", [(0.0, "hide"), (CAMP_OPEN, "ground:%.2f,%.3f,%.2f,0" % ROLL_AT)]),
        ("match", [(0.0, "hide"), (1.5, "R"), (CAMP_FIRE, "hide")]),
        ("campfire", [(0.0, "hide"), (CAMP_FIRE, "ground:%.2f,%.3f,%.2f,0" % FIRE_AT)]),
    ]
    return keys, props, match_tip


if wanted("CampKitPitch"):
    _CAMP_KEYS, _CAMP_PROPS, _MATCH_TIP = camp_kit()
    clip("CampKitPitch", _CAMP_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Camp kit",
         desc="Twisted hard round to pull the bedroll off the back, swung up overhead, dropped to one knee and slammed "
              "down folded right over it, drawn back and shoved at full stretch so it rolls out ahead; a match raised "
              "high across the body and struck in a huge arc out wide, cupped to the kindling, and thrown right back "
              "from the flare with the arms up.",
         props=_CAMP_PROPS,
         events=[(CAMP_DROP, "hit", (ROLL_AT[0], round(GROUND, 2), -1.6)),
                 (CAMP_STRIKE, "hit", tuple(round(v, 2) for v in _MATCH_TIP)),
                 (CAMP_FIRE, "hit", (FIRE_AT[0], round(GROUND + 0.4, 2), FIRE_AT[2]))],
         lua="rollAt = %.2f (bedroll ahead, ~(%.2f, ground, %.2f)), fireAt = %.2f (fire at ~(%.2f, ground, %.2f) from "
             "the root)" % (CAMP_OPEN, ROLL_AT[0], ROLL_AT[2], CAMP_FIRE, FIRE_AT[0], FIRE_AT[2]))
