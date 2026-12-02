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

UP = (0.0, 1.0, 0.0)
GROUND = mc.RIG_GROUND
WRIST_MOST = 55.0
STARTS = ((60.0, -20.0, 90.0, 0.0), (20.0, -10.0, 30.0, 0.0), (130.0, 10.0, 100.0, 0.0), (40.0, 40.0, 60.0, 0.0),
          (-30.0, 10.0, 110.0, 20.0))


def _hold_best(side, pelvis, chest, grip, forward, up, guess):
    """common.hold from several arm shapes: the one on the spot with the straightest wrist."""
    best = None
    for start in (tuple(guess),) + STARTS:
        entries, shape = common.hold(side, pelvis, chest, grip, forward, up, start)
        pose = merge(lean(pelvis, chest), entries)
        miss = math.dist(grip_frame(fk(pose), side)[1], grip)
        score = (round(miss, 2), wrist_bend(pose, side))
        if best is None or score < best[0]:
            best = (score, entries, shape)
        if best[0][0] < 0.02 and best[0][1] <= WRIST_MOST:
            break
    return best[1], best[2], best[0]


def hold(side, pelvis, chest, grip, forward, up, guess, free="out"):
    """common.hold that never breaks the wrist: when the item can't point
    along `forward` within WRIST_MOST of the forearm, it points as near as the
    wrist allows (the item turns a little instead of the hand snapping)."""
    before = len(common.ARM_MISSES)
    want = _unit(forward)
    entries, shape, score = _hold_best(side, pelvis, chest, grip, want, up, guess)
    for _ in range(3):
        if score[1] <= WRIST_MOST + 3.0:
            break
        pose = merge(lean(pelvis, chest), entries)
        f = toward(forearm_dir(pose, side), want, WRIST_MOST)
        entries, shape, score = _hold_best(side, pelvis, chest, grip, f, up, shape)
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
# The loop spun flat over the head on a wide circle; the shoulders and head
# turn with it. The coil hangs from the left hand at the chest.

LASSO_SPIN = 0.6
LASSO_CENTRE = (0.4, 2.08, -0.08)  # the circle the right wrist runs round
LASSO_RADIUS = 0.4
LASSO_COIL = (-0.35, -0.05, -0.78)  # the coil's grip in front of the chest
# The loop rides on the hand turned a quarter turn (grip -Z up the forearm,
# the loop's centre along grip +Y), so it lies flat while the wrist stays
# nearly straight.
LASSO_MOUNT = "R@0,0,0,90,0,0"


def coil_hand(chest, g, pelvis=NEUTRAL):
    at = vadd(LASSO_COIL, (pelvis[3], pelvis[4], pelvis[5]))
    arm, g["l"] = hold("Left", pelvis, chest, at, (0.35, -0.55, -0.75), (0.0, 0.3, -1.0), g["l"])
    return arm


def spin_chest(u):
    th = 2 * math.pi * u
    # the hand ahead (sin -1): right shoulder round, chest turned left
    return (5.0 + 2.0 * math.sin(th), 8.0 - 12.0 * math.sin(th), -3.0 * math.cos(th))


def lasso_spin_pose(u, g, chest=None, pelvis=NEUTRAL, radius=LASSO_RADIUS):
    th = 2 * math.pi * u
    chest = spin_chest(u) if chest is None else chest
    centre = vadd(LASSO_CENTRE, (pelvis[3], pelvis[4], pelvis[5]))
    wrist = vadd(centre, (radius * math.cos(th), 0.06 * math.sin(2 * th), radius * math.sin(th)))
    arm = reach_best("Right", pelvis, chest, wrist, g, "r")
    pose = merge(lean(pelvis, chest), arm)
    inward = (-math.cos(th + 0.6), -0.08, -math.sin(th + 0.6))  # the loop's centre, a little behind the hand
    hand, _ = hand_limited(pose, "Right", UP, inward, most=55.0)
    return merge(pose, hand, head(10.0 + 2.0 * math.sin(th), -12.0 + 8.0 * math.sin(th), 0.0),
                 coil_hand(chest, g, pelvis))


def lasso_spin():
    g = {"r": (150.0, 30.0, 40.0, 0.0), "l": (60.0, -40.0, 90.0, 0.0)}
    lasso_spin_pose(0.0, g)  # warm the guesses so the first key matches the last
    return cyc(lambda u: lasso_spin_pose(u, g), LASSO_SPIN, 12)


clip("LassoSpin", lasso_spin(), loop=True, priority=ACTION2, only=UPPER, group="Tools", label="Lasso spin",
     desc="The loop spun flat over the head on a wide, fast circle; the shoulders and head swing round with it, the "
          "coil held at the chest. Upper body, so it plays over walking.",
     props=[("lasso_loop", [(0.0, LASSO_MOUNT)]), ("lasso_coil", [(0.0, "L")])], base="AnimeIdle",
     lua='loop mount: CFrame.Angles(math.rad(90), 0, 0) on the right grip (the loop lies flat over the head)')


# The throw, with a step: the weight rocks back onto the right foot as the
# loop goes round behind, the left foot lifts and plants a long stride ahead,
# and the whole right side drives through into a lunge as the loop is cast.
LASSO_THROW = 1.0
LASSO_RELEASE = 0.42


def lasso_throw():
    g = {"legs": g_legs(), "r": (150.0, 30.0, 40.0, 0.0), "l": (60.0, -40.0, 90.0, 0.0)}
    feet = ((0.55, 0.1, 0.0), (-0.5, -0.15, 0.0))
    plant = ((0.55, 0.1, -18.0), (-0.55, -1.05, 0.0))

    def body(upper, pelvis, ft=feet, lifted=None):
        if lifted is None:
            lg = legs(pelvis, ft[0], ft[1], -8.0, g["legs"])
        else:
            lg = merge(leg_at("Right", pelvis, (ft[0][0], sole_height(), ft[0][1]), -6.0, g["legs"], (0.0, 0.0, 0.0)),
                       leg_at("Left", pelvis, lifted, -4.0, g["legs"], (20.0, 0.0, 0.0)))
        return merge(upper, lg)

    def cast(pelvis, chest, wrist, fwd, hd):
        at = vadd(wrist, (pelvis[3], pelvis[4], pelvis[5]))
        arm = reach_best("Right", pelvis, chest, at, g, "r")
        pose = merge(lean(pelvis, chest), arm)
        hand, _ = hand_limited(pose, "Right", fwd, UP)
        return merge(pose, hand, head(*hd), coil_hand(chest, g, pelvis))

    p0 = (0.0, 0.0, 0.0, 0.0, -0.06, 0.0)
    lasso_spin_pose(0.0, g, pelvis=p0)
    start = body(lasso_spin_pose(0.0, g, pelvis=p0), p0)
    p1 = (4.0, -12.0, 0.0, 0.08, -0.16, 0.1)
    gather = body(lasso_spin_pose(0.5, g, chest=(8.0, -16.0, 0.0), pelvis=p1), p1)
    p2 = (6.0, -18.0, 0.0, 0.12, -0.12, 0.12)
    lifted = (-0.5, sole_height() + 0.42, -0.5)
    wind = body(lasso_spin_pose(0.62, g, chest=(12.0, -26.0, 0.0), pelvis=p2), p2, lifted=lifted)
    p3 = (-4.0, -6.0, 0.0, 0.02, -0.3, -0.3)
    drive = body(cast(p3, (-4.0, -8.0, 0.0), (0.85, 1.75, -0.45), (0.0, 0.6, -1.0), (2.0, 6.0, 0.0)), p3, plant)
    p4 = (-10.0, 14.0, 0.0, -0.04, -0.44, -0.44)
    release = body(cast(p4, (-12.0, 18.0, 0.0), (0.78, 1.2, -1.35), (0.0, 0.35, -1.0), (10.0, -16.0, 0.0)), p4, plant)
    p5 = (-12.0, 18.0, 0.0, -0.05, -0.5, -0.5)
    follow = body(cast(p5, (-14.0, 22.0, 0.0), (0.7, 0.8, -1.45), (0.0, 0.0, -1.0), (12.0, -20.0, 0.0)), p5, plant)
    p6 = (-6.0, 10.0, 0.0, -0.03, -0.34, -0.38)
    settle = body(cast(p6, (-8.0, 12.0, 0.0), (0.72, 0.55, -1.3), (0.0, -0.2, -1.0), (6.0, -12.0, 0.0)), p6, plant)
    keys = [
        K(0.0, start, LINEAR, IN),
        K(0.16, gather, CUBIC, INOUT),  # the loop goes round behind, weight back
        K(0.3, wind, CUBIC, IN),  # left knee up: the stride starts (anticipation)
        K(0.37, drive, LINEAR, IN),  # foot planted, the right side drives through
        K(LASSO_RELEASE, release, CUBIC, OUT_),  # cast into the lunge
        K(0.5, follow, CUBIC, OUT_),  # overshoot
        K(0.6, follow, CUBIC, INOUT),  # held
        K(LASSO_THROW, settle, CUBIC, OUT_),
    ]
    return keys


clip("LassoThrow", lasso_throw(), loop=False, priority=ACTION, only=None, group="Tools", label="Lasso throw",
     desc="The loop swung round behind with the weight rocking back, the left knee lifts into a long stride, and the "
          "whole right side drives through into a lunge as the loop is cast; the arm is thrown out and held.",
     props=[("lasso_loop", [(0.0, LASSO_MOUNT), (LASSO_RELEASE, "hide")]), ("lasso_coil", [(0.0, "L")])],
     events=[(LASSO_RELEASE, "throw", "lasso_loop"), (0.37, "swing", ("lasso_loop", LASSO_RELEASE))],
     lua="releaseAt = %.2f (whole body now: it steps; play it standing still)" % LASSO_RELEASE)


# Hauling: heels dug in, two hard yanks a loop, hand over hand. Each yank
# snaps the body back against the rope and holds; then it eases forward
# while the other hand reaches out. The rope runs forward at waist height.
LASSO_PULL = 1.2
ROPE_X, ROPE_Y = 0.06, 0.0
ROPE_FAR, ROPE_NEAR = -0.86, -0.36


def yank_lean(p):
    """The body's lean back through one yank: snap, overshoot, hold, ease off."""
    if p < 0.2:
        return 1.12 * (1 - (1 - p / 0.2) ** 3)
    if p < 0.3:
        return 1.12 - 0.12 * smooth(0.0, 1.0, (p - 0.2) / 0.1)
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
    return (ROPE_X, ROPE_Y + 0.25 * math.sin(math.pi * s), ROPE_NEAR + (ROPE_FAR - ROPE_NEAR) * s)


def lasso_pull_pose(u, g):
    lean_back = yank_lean((2 * u) % 1.0)
    pelvis = (6.0 + 14.0 * lean_back, -6.0, 0.0, 0.0, -0.26 - 0.1 * lean_back, 0.06 * lean_back)
    chest = (4.0 + 10.0 * lean_back, 2.0, 0.0)
    # the left heel dug in well ahead (toes up), the right foot under the body taking the weight
    lg = legs(pelvis, (0.6, 0.3, 0.0), (-0.42, -1.25, 32.0), -10.0, g["legs"])
    out = merge(lg, lean(pelvis, chest), head(-6.0 - 6.0 * lean_back, 12.0, 0.0))
    for side, phase in (("Right", u), ("Left", u + 0.5)):
        arm, g[side] = hold(side, pelvis, chest, on_rope(phase), (0.0, -0.15, -1.0), (0.0, 1.0, 0.0), g[side])
        out = merge(out, arm)
    return out


def lasso_pull():
    g = {"legs": g_legs(), "Right": (60.0, 0.0, 40.0, 0.0), "Left": (60.0, -20.0, 40.0, 0.0)}
    lasso_pull_pose(0.0, g)
    return cyc(lambda u: lasso_pull_pose(u, g), LASSO_PULL, 30)


clip("LassoPull", lasso_pull(), loop=True, priority=ACTION, only=None, group="Tools", label="Lasso pull",
     desc="Heels dug in, hauling the rope hand over hand in two hard yanks a loop: each one snaps the body back "
          "against the rope and holds, then it eases forward as the other hand reaches out.",
     props=[("rope_line", [(0.0, "ground:%.2f,%.2f,0.6,0" % (ROPE_X, ROPE_Y))])],
     lua="yankAt = 0.00 and %.2f (the steer gets tugged)" % (LASSO_PULL / 2))


# Tying down a roped calf: on one knee, the short rope wrapped twice round
# its legs in quick loops, a hard cinch, and both arms thrown up (time!).
TIE_SECONDS = 2.4
TIE_AT = (0.05, -1.82, -1.25)
TIE_CINCH = 1.2


def lasso_tie_down():
    g = {"legs": kneel_g(), "r": (40.0, 0.0, 60.0, 0.0), "l": (40.0, -10.0, 60.0, 0.0)}

    def kneeling(chest, right_wrist, left_wrist, hd, pelvis=KNEEL):
        r = reach_best("Right", pelvis, chest, right_wrist, g, "r")
        lft = reach_best("Left", pelvis, chest, left_wrist, g, "l")
        return merge(lean(pelvis, chest), kneel(pelvis, g["legs"]), r, lft, head(*hd))

    hold_l = vadd(TIE_AT, (-0.36, -0.02, 0.05))
    grab = kneeling((-34.0, 0.0, 0.0), vadd(TIE_AT, (0.22, 0.06, 0.0)), hold_l, (-12.0, 0.0, 0.0))
    keys = [K(0.0, grab, CUBIC, INOUT)]
    n = 12
    for i in range(n + 1):  # two quick wraps round the legs
        a = 4 * math.pi * i / n
        wrist = vadd(TIE_AT, (0.34 * math.cos(a), 0.3 * math.sin(a), -0.05 * math.sin(a)))
        pose = kneeling((-34.0 - 3.0 * math.sin(a), 3.0 * math.cos(a), 0.0), wrist, hold_l,
                        (-12.0, 4.0 * math.cos(a), 0.0))
        keys.append(K(0.15 + 0.8 * i / n, pose, LINEAR, IN))
    gather = kneeling((-40.0, 0.0, 0.0), vadd(TIE_AT, (0.1, 0.0, 0.0)), vadd(TIE_AT, (-0.12, 0.0, 0.0)),
                      (-18.0, 0.0, 0.0))
    cinch = kneeling((-22.0, -6.0, 0.0), (0.78, -0.95, -0.95), (-0.62, -1.7, -1.0), (-4.0, -6.0, 0.0))
    cinch_over = kneeling((-20.0, -8.0, 0.0), (0.84, -0.88, -0.9), (-0.66, -1.72, -0.96), (-2.0, -8.0, 0.0))
    hands_up = kneeling((10.0, 0.0, 0.0), (1.75, 0.95, -0.15), (-1.75, 0.95, -0.15), (22.0, 0.0, 0.0))
    hands_over = kneeling((13.0, 0.0, 0.0), (1.8, 1.0, -0.1), (-1.8, 1.0, -0.1), (26.0, 0.0, 0.0))
    keys += [
        K(1.08, gather, CUBIC, IN),  # hands together: the breath before the cinch
        K(TIE_CINCH, cinch, CUBIC, OUT_),  # cinched: yanked apart
        K(1.25, cinch_over, CUBIC, OUT_),
        K(1.32, cinch_over, CUBIC, INOUT),
        K(1.5, hands_up, CUBIC, OUT_),  # both arms flung up
        K(1.56, hands_over, CUBIC, OUT_),
        K(TIE_SECONDS, hands_up, CUBIC, INOUT),
    ]
    return keys


clip("LassoTieDown", lasso_tie_down(), loop=False, priority=ACTION, only=None, group="Tools", label="Tie down",
     desc="On one knee at a roped calf: the short rope whipped twice round its legs, hands gathered, a hard cinch, "
          "and both arms flung up in the air.",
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
    wash = bump(u, 0.75, 0.4)
    mid = vadd(PAN_MIDDLE, (0.22 * math.cos(th), 0.04 + 0.05 * wash, 0.15 + 0.18 * math.sin(th) - 0.1 * wash))
    up = _unit((0.2 * math.cos(th), 1.0, 0.2 * math.sin(th) - 0.45 * wash))
    fwd = _unit((0.08 * math.sin(th), 0.0, -1.0))
    # the whole torso rides round with the pan
    pelvis = (PAN_PELVIS[0], 0.0, 0.0, 0.06 * math.cos(th), PAN_PELVIS[4], 0.04 * math.sin(th))
    chest = (-16.0 + 6.0 * math.sin(th) - 5.0 * wash, -9.0 * math.cos(th), 3.0 * math.cos(th))
    return pan_hold(mid, up, fwd, pelvis, chest, (-12.0, 7.0 * math.cos(th), 0.0), g)


def pan_swirl():
    g = pan_g()
    pan_swirl_pose(0.0, g)
    return cyc(lambda u: pan_swirl_pose(u, g), PAN_SECONDS, 16)


clip("PanSwirl", pan_swirl(), loop=True, priority=ACTION, only=None, group="Tools", label="Pan swirl",
     desc="Down on one knee at the water, a rim in each hand: the pan swirled in wide circles with the whole torso "
          "riding round with it; once a loop the far edge dips to wash the gravel out.",
     props=[("goldpan", [(0.0, "R")])])


PAN_SHAKE = 0.48


def pan_shake_pose(u, g):
    th = 2 * math.pi * u
    s = math.sin(th)
    mid = vadd(PAN_MIDDLE, (0.2 * s, 0.03 * abs(math.cos(th)), 0.0))
    up = _unit((-0.14 * s, 1.0, 0.0))
    pelvis = (PAN_PELVIS[0], 0.0, 0.0, 0.04 * s, PAN_PELVIS[4], 0.0)
    chest = (-17.0, -5.0 * s, 3.0 * s)
    return pan_hold(mid, up, FWD, pelvis, chest, (-14.0, 2.0 * s, -2.0 * s), g)


def pan_shake():
    g = pan_g()
    pan_shake_pose(0.0, g)
    return cyc(lambda u: pan_shake_pose(u, g), PAN_SHAKE, 8)


clip("PanShake", pan_shake(), loop=True, priority=ACTION, only=None, group="Tools", label="Pan shake",
     desc="The pan shaken hard side to side to settle the gold, the shoulders working against it, the head steady.",
     props=[("goldpan", [(0.0, "R")])])


PAN_DIP = 0.42
PAN_LIFT = 0.86
DIP_MIDDLE = (0.0, -2.02, -1.5)


def pan_scoop():
    g = pan_g()
    level = pan_hold(PAN_MIDDLE, UP, FWD, PAN_PELVIS, PAN_CHEST, (-12.0, 0.0, 0.0), g)
    level = pan_hold(PAN_MIDDLE, UP, FWD, PAN_PELVIS, PAN_CHEST, (-12.0, 0.0, 0.0), g)
    deep = (-10.0, 0.0, 0.0, 0.0, -0.95, -0.08)
    reach_ = pan_hold((0.0, -1.7, -1.75), _unit((0.0, 1.0, 0.45)), FWD, deep, (-34.0, 0.0, 0.0),
                      (-14.0, 0.0, 0.0), g)  # far edge up: the wind-up
    dip = pan_hold(DIP_MIDDLE, _unit((0.0, 1.0, -0.75)), FWD, deep, (-46.0, 0.0, 0.0), (-6.0, 0.0, 0.0), g)
    dip2 = pan_hold(vadd(DIP_MIDDLE, (0.0, -0.05, 0.02)), _unit((0.0, 1.0, -0.8)), FWD, deep, (-48.0, 0.0, 0.0),
                    (-6.0, 0.0, 0.0), g)
    drag = pan_hold((0.0, -1.98, -1.2), _unit((0.0, 1.0, -0.3)), FWD, deep, (-38.0, 0.0, 0.0), (-8.0, 0.0, 0.0), g)
    lift = pan_hold((0.0, -1.4, -1.38), _unit((0.0, 1.0, 0.25)), FWD, PAN_PELVIS, (-12.0, 0.0, 0.0),
                    (-10.0, 0.0, 0.0), g)
    slosh = pan_hold((0.05, -1.34, -1.34), _unit((0.12, 1.0, 0.3)), FWD, PAN_PELVIS, (-8.0, 0.0, 2.0),
                     (-8.0, 0.0, 0.0), g)
    keys = [
        K(0.0, level, CUBIC, INOUT),
        K(0.26, reach_, CUBIC, IN),  # leaned far out, far edge up
        K(PAN_DIP, dip, CUBIC, OUT_),  # plunged in
        K(0.46, dip2, CUBIC, OUT_),
        K(0.52, dip2, CUBIC, INOUT),
        K(0.72, drag, CUBIC, IN),  # dragged back through the gravel
        K(PAN_LIFT, lift, CUBIC, OUT_),  # snapped up out of the water
        K(0.94, slosh, CUBIC, OUT_),
        K(1.2, level, CUBIC, INOUT),
        K(1.4, level, CUBIC, INOUT),
    ]
    return keys, tip_at(dip, (-0.72, 0.0, 0.0)), tip_at(lift, (-0.72, 0.0, 0.0))


_SCOOP_KEYS, _DIP_AT, _LIFT_AT = pan_scoop()
clip("PanScoop", _SCOOP_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Pan scoop",
     desc="Leaned far out from the knee, the far edge of the pan plunged into the stream, dragged back through the "
          "gravel and snapped up out of the water with a slosh.",
     props=[("goldpan", [(0.0, "R")])],
     events=[(PAN_DIP, "hit", _DIP_AT), (PAN_LIFT, "hit", _LIFT_AT)],
     lua="dipAt = %.2f, liftAt = %.2f (the dip reaches about (0, %.2f, %.2f) from the root: water goes there)"
         % (PAN_DIP, PAN_LIFT, DIP_MIDDLE[1], DIP_MIDDLE[2]))


PAN_PLUCK = 0.6
PAN_RAISE = 1.08


def pan_find():
    g = pan_g()
    level = pan_hold(PAN_MIDDLE, UP, FWD, PAN_PELVIS, PAN_CHEST, (-12.0, 0.0, 0.0), g)
    level = pan_hold(PAN_MIDDLE, UP, FWD, PAN_PELVIS, PAN_CHEST, (-12.0, 0.0, 0.0), g)
    stop = pan_hold(vadd(PAN_MIDDLE, (0.0, 0.05, 0.06)), UP, FWD, PAN_PELVIS, (-22.0, 0.0, 0.0), (-26.0, 0.0, 6.0), g)

    def one_hand(mid, chest, wrist, hd, pelvis=PAN_PELVIS, up=UP):
        left = reach_best("Left", pelvis, chest, wrist, g, "l")
        return pan_hold(mid, up, FWD, pelvis, chest, hd, g, left=left)

    centre = vadd(PAN_MIDDLE, (0.0, 0.0, 0.05))
    look = one_hand(PAN_MIDDLE, (-28.0, 0.0, 0.0), vadd(centre, (-0.1, 0.32, 0.1)), (-30.0, 0.0, 8.0))
    pluck = one_hand(PAN_MIDDLE, (-30.0, 0.0, 0.0), vadd(centre, (-0.04, 0.16, 0.05)), (-32.0, 0.0, 8.0))
    up_close = one_hand((0.1, -1.68, -1.35), (-6.0, 4.0, 0.0), (-0.3, 0.95, -0.85), (-4.0, 6.0, 0.0))
    lap = (0.1, -1.5, -1.0)
    raised = one_hand(lap, (12.0, 8.0, 0.0), (-0.8, 1.15, -0.95), (24.0, 18.0, 0.0))
    raised2 = one_hand(lap, (15.0, 10.0, 2.0), (-0.84, 1.22, -0.92), (28.0, 20.0, 0.0))
    keys = [
        K(0.0, level, CUBIC, OUT_),
        K(0.12, stop, CUBIC, OUT_),  # the pan stops dead: something glints
        K(0.3, stop, CUBIC, INOUT),
        K(0.46, look, CUBIC, INOUT),  # leaned in, hand hovering
        K(PAN_PLUCK, pluck, CUBIC, OUT_),  # plucked
        K(0.86, up_close, CUBIC, INOUT),  # brought up close: is it?
        K(0.96, up_close, CUBIC, IN),
        K(PAN_RAISE, raised, CUBIC, OUT_),  # held up to the light
        K(1.13, raised2, CUBIC, OUT_),
        K(1.6, raised, CUBIC, INOUT),
        K(2.2, raised2, CUBIC, INOUT),
    ]
    return keys, tip_at(pluck, (0.0, 0.0, -0.1), "Left"), tip_at(raised2, (0.0, 0.0, -0.1), "Left")


_FIND_KEYS, _PLUCK_AT, _SHINE_AT = pan_find()
clip("PanFind", _FIND_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Pan find",
     desc="The pan stops dead, the head snaps down to look, a nugget is plucked out, brought up close, then thrust up "
          "to the light with the chest thrown back; the pan rests in the lap.",
     props=[("goldpan", [(0.0, "R")]), ("nugget", [(0.0, "hide"), (PAN_PLUCK, "L")])],
     events=[(PAN_PLUCK, "hit", _PLUCK_AT), (PAN_RAISE, "hit", _SHINE_AT)],
     lua="foundAt = %.2f, shineAt = %.2f" % (PAN_PLUCK, PAN_RAISE))


# --- pick -----------------------------------------------------------------------------------
# Right hand at the end of the handle, the left further up it. The head's
# lower spike (grip (0, -0.9, -1.75)) is the one that bites.
PICK_LEFT = 0.75
PICK_SPIKE = (0.0, -0.9, -1.75)
PICK_FEET = ((0.75, 0.45, 0.0), (-0.6, -0.6, 0.0))


def pick_frame(elev, yaw=0.0):
    """The handle `elev` degrees above level (past 90: over and behind),
    turned `yaw` degrees left; the head's +Y at right angles in that plane."""
    a, y = math.radians(elev), math.radians(yaw)
    fwd = (-math.cos(a) * math.sin(y), math.sin(a), -math.cos(a) * math.cos(y))
    up = (math.sin(a) * math.sin(y), math.cos(a), math.sin(a) * math.cos(y))
    return fwd, up


def pick_pose(grip, fwd, up, pelvis, chest, hd, g, left_at=PICK_LEFT, feet=PICK_FEET):
    right, g["r"] = hold("Right", pelvis, chest, grip, fwd, up, g["r"])
    f = held_fwd(pelvis, chest, right)
    left, g["l"] = support("Left", pelvis, chest, vadd(grip, vscale(f, left_at)), g["l"], palm=up, along=f)
    lg = legs(pelvis, feet[0], feet[1], -10.0, g["legs"])
    return merge(lg, lean(pelvis, chest), right, left, head(*hd))


def overhead(grip, elev, pelvis, chest, hd, g):
    fwd, up = pick_frame(elev)
    return pick_pose(grip, fwd, up, pelvis, chest, hd, g)


def pick_g():
    return {"legs": g_legs(), "r": (150.0, 10.0, 60.0, 0.0), "l": (150.0, -10.0, 60.0, 0.0)}


def overhead_poses(g):
    raised = lambda: overhead((0.42, 1.55, 0.3), 125.0, (4.0, -10.0, 0.0, 0.06, -0.2, 0.08), (10.0, -14.0, 0.0),
                              (-2.0, 10.0, 0.0), g)
    raised()
    p = {"raised": raised()}
    p["coil"] = overhead((0.55, 1.66, 0.5), 142.0, (6.0, -16.0, 0.0, 0.1, -0.24, 0.14), (18.0, -22.0, 0.0),
                         (-8.0, 16.0, 0.0), g)
    p["creep"] = overhead((0.57, 1.7, 0.56), 147.0, (7.0, -17.0, 0.0, 0.11, -0.26, 0.15), (21.0, -23.0, 0.0),
                          (-9.0, 17.0, 0.0), g)
    p["whip"] = overhead((0.3, 0.85, -0.95), 35.0, (-4.0, -4.0, 0.0, 0.0, -0.32, -0.06), (-14.0, -2.0, 0.0),
                         (4.0, 2.0, 0.0), g)
    p["hit"] = overhead((0.15, -0.78, -1.12), -32.0, (-10.0, 2.0, 0.0, -0.04, -0.5, -0.14), (-26.0, 2.0, 0.0),
                        (12.0, 0.0, 0.0), g)
    p["over"] = overhead((0.14, -0.9, -1.1), -38.0, (-11.0, 2.0, 0.0, -0.04, -0.56, -0.15), (-29.0, 2.0, 0.0),
                         (14.0, 0.0, -3.0), g)
    p["recoil"] = overhead((0.2, -0.58, -1.05), -20.0, (-8.0, 0.0, 0.0, -0.02, -0.44, -0.1), (-20.0, 0.0, 0.0),
                           (8.0, 0.0, 0.0), g)
    p["lift"] = overhead((0.42, 0.35, -0.55), 70.0, (-2.0, -6.0, 0.0, 0.03, -0.28, 0.02), (-4.0, -8.0, 0.0),
                         (2.0, 6.0, 0.0), g)
    return p


PICK_SECONDS = 1.2
PICK_HIT = 0.45


def pick_swing():
    p = overhead_poses(pick_g())
    keys = [
        K(0.0, p["raised"], CUBIC, INOUT),
        K(0.16, p["coil"], LINEAR, IN),  # wound right back, chest arched
        K(0.3, p["creep"], CUBIC, IN),  # the last creep of tension, then it goes
        K(0.4, p["whip"], LINEAR, IN),
        K(PICK_HIT, p["hit"], CUBIC, OUT_),  # into the rock, knees dropping hard
        K(0.49, p["over"], CUBIC, OUT_),  # overshoot
        K(0.56, p["over"], CUBIC, INOUT),  # held
        K(0.65, p["recoil"], CUBIC, INOUT),  # the shudder back up the handle
        K(0.87, p["lift"], CUBIC, INOUT),  # hauled out
        K(PICK_SECONDS, p["raised"], CUBIC, INOUT),
    ]
    return keys, tip_at(p["hit"], PICK_SPIKE)


_PICK_KEYS, _PICK_HIT_AT = pick_swing()
clip("PickSwing", _PICK_KEYS, loop=True, priority=ACTION, only=None, group="Tools", label="Pick swing",
     desc="Feet wide, the pick wound right back over the shoulder with the chest arched, a creep of tension, then "
          "whipped down into the rock with the knees dropping hard; it overshoots, holds, shudders and is hauled out.",
     props=[("pick", [(0.0, "R")])],
     events=[(PICK_HIT, "hit", _PICK_HIT_AT), (0.3, "swing", ("pick", PICK_HIT))],
     lua="hitAt = %.2f" % PICK_HIT)


# The side swing: from a deep coil to the right, the pick whipped round flat
# at hip height into a rock face ahead and carried through to the left.
SIDE_SECONDS = 1.15
SIDE_HIT = 0.32
SIDE_FEET = ((0.72, 0.15, 0.0), (-0.72, -0.3, 0.0))


def side_pose(grip, yaw, elev, pelvis, chest, hd, g, left_at):
    fwd, _ = pick_frame(elev, yaw)
    y = math.radians(yaw)
    travel = (-math.cos(y), 0.0, math.sin(y))
    return pick_pose(grip, fwd, vscale(travel, -1.0), pelvis, chest, hd, g, left_at=left_at, feet=SIDE_FEET)


def pick_swing_side():
    g = pick_g()
    g["r"], g["l"] = (60.0, 10.0, 90.0, 0.0), (60.0, -10.0, 90.0, 0.0)
    wind = lambda: side_pose((0.45, 0.45, 0.05), -150.0, 15.0, (2.0, -22.0, 0.0, 0.1, -0.3, 0.05),
                             (6.0, -30.0, 0.0), (0.0, 26.0, 0.0), g, 0.3)
    wind()
    wound = wind()
    coil = side_pose((0.5, 0.5, 0.15), -158.0, 18.0, (3.0, -26.0, 0.0, 0.12, -0.33, 0.06), (8.0, -34.0, 0.0),
                     (0.0, 30.0, 0.0), g, 0.28)
    whip = side_pose((0.45, -0.1, -0.35), -70.0, 8.0, (0.0, -8.0, 0.0, 0.04, -0.34, -0.02), (-2.0, -10.0, 0.0),
                     (2.0, 10.0, 0.0), g, 0.45)
    hit = side_pose((0.25, -0.35, -0.55), 5.0, 0.0, (-2.0, 6.0, 0.0, -0.06, -0.38, -0.06), (-8.0, 6.0, 0.0),
                    (4.0, -4.0, 0.0), g, 0.6)
    over_ = side_pose((0.15, -0.38, -0.58), 14.0, -3.0, (-3.0, 12.0, 0.0, -0.08, -0.42, -0.08), (-10.0, 12.0, 0.0),
                      (5.0, -8.0, 0.0), g, 0.58)
    follow = side_pose((-0.05, -0.2, -0.5), 40.0, 10.0, (0.0, 16.0, 0.0, -0.06, -0.32, -0.04), (-4.0, 20.0, 0.0),
                       (2.0, -14.0, 0.0), g, 0.45)
    back = side_pose((0.4, 0.25, -0.3), -80.0, 20.0, (2.0, -8.0, 0.0, 0.04, -0.24, 0.0), (4.0, -12.0, 0.0),
                     (0.0, 12.0, 0.0), g, 0.4)
    keys = [
        K(0.0, wound, CUBIC, INOUT),
        K(0.18, coil, CUBIC, IN),  # coiled tighter: the anticipation
        K(0.27, whip, LINEAR, IN),
        K(SIDE_HIT, hit, CUBIC, OUT_),  # bitten into the face
        K(0.36, over_, CUBIC, OUT_),
        K(0.43, over_, CUBIC, INOUT),  # held
        K(0.6, follow, CUBIC, INOUT),  # torn free and carried through
        K(0.86, back, CUBIC, INOUT),
        K(SIDE_SECONDS, wound, CUBIC, INOUT),
    ]
    return keys, tip_at(hit, PICK_SPIKE)


_SIDE_KEYS, _SIDE_HIT_AT = pick_swing_side()
clip("PickSwingSide", _SIDE_KEYS, loop=True, priority=ACTION, only=None, group="Tools", label="Pick side swing",
     desc="Coiled hard to the right, the pick whipped round flat at hip height into the rock face ahead, held in the "
          "bite, then torn free and carried through to the left.",
     props=[("pick", [(0.0, "R")])],
     events=[(SIDE_HIT, "hit", _SIDE_HIT_AT), (0.18, "swing", ("pick", SIDE_HIT))],
     lua="hitAt = %.2f (strikes at hip height, about 2 studs ahead)" % SIDE_HIT)


# The charged finisher: a long, slow load right back (shaking with it), a
# quick first strike that cracks the rock, snapped straight back up, and a
# huge second slam that breaks it, held in a deep freeze; it ends leaning
# on the pick.
POWER_SECONDS = 2.2
POWER_CRACK = 0.86
POWER_BREAK = 1.26


def pick_ready_pose(u, g):
    th = 2 * math.pi * u
    pelvis = (0.0, -6.0, -3.0 - 1.0 * math.sin(th), 0.1 + 0.03 * math.sin(th), -0.08, 0.0)
    chest = (-2.0 + 1.5 * math.sin(th), 8.0, -4.0)
    # leaning on it: the pick stood head-down by the right foot, the fist on the handle's end
    # tipped ~30 degrees ahead so the head's flat back spike rests on the ground
    grip = (0.72 + 0.02 * math.sin(th), -1.16, -0.42)
    fwd = _unit((0.05, -0.866, -0.5))
    up = _unit((0.0, -0.5, 0.866))
    right, g["r"] = hold("Right", pelvis, chest, grip, fwd, up, g["r"])
    lg = legs(pelvis, (0.55, 0.05, 0.0), (-0.5, -0.2, 0.0), -8.0, g["legs"])
    return merge(lg, lean(pelvis, chest), right, loose_left(6.0, 12.0, 26.0),
                 head(2.0, 6.0 + 10.0 * math.sin(th + 0.6), 0.0))


def pick_power_swing():
    g = pick_g()
    p = overhead_poses(g)
    charge = overhead((0.56, 1.68, 0.52), 146.0, (7.0, -18.0, 0.0, 0.12, -0.32, 0.15), (21.0, -24.0, 0.0),
                      (-12.0, 18.0, 0.0), g)
    shake_a = overhead((0.57, 1.67, 0.53), 147.0, (7.0, -18.0, 2.0, 0.13, -0.34, 0.15), (22.0, -24.0, 2.0),
                       (-12.0, 18.0, 2.0), g)
    shake_b = overhead((0.56, 1.68, 0.52), 146.0, (7.0, -18.0, 1.0, 0.12, -0.33, 0.15), (22.0, -24.0, 1.0),
                       (-12.0, 18.0, -2.0), g)
    crack = overhead((0.17, -0.62, -1.12), -26.0, (-8.0, 2.0, 0.0, -0.03, -0.42, -0.12), (-22.0, 2.0, 0.0),
                     (10.0, 0.0, 0.0), g)
    top = overhead((0.45, 1.6, 0.3), 128.0, (2.0, -10.0, 0.0, 0.06, -0.16, 0.06), (12.0, -14.0, 0.0),
                   (-6.0, 8.0, 0.0), g)
    top2 = overhead((0.48, 1.68, 0.38), 135.0, (3.0, -12.0, 0.0, 0.07, -0.18, 0.08), (14.0, -16.0, 0.0),
                    (-6.0, 10.0, 0.0), g)
    slam = overhead((0.1, -0.98, -1.12), -42.0, (-12.0, 2.0, 0.0, -0.06, -0.62, -0.18), (-32.0, 2.0, 0.0),
                    (16.0, 0.0, 0.0), g)
    slam2 = overhead((0.1, -1.04, -1.1), -46.0, (-13.0, 2.0, 0.0, -0.06, -0.66, -0.19), (-34.0, 2.0, 0.0),
                     (18.0, 0.0, -4.0), g)
    shudder = overhead((0.11, -0.96, -1.11), -40.0, (-12.0, 2.0, 0.0, -0.06, -0.62, -0.18), (-32.0, 2.0, 2.0),
                       (16.0, 0.0, 2.0), g)
    g["r"] = (40.0, 20.0, 110.0, 0.0)
    rest = pick_ready_pose(0.0, g)
    keys = [
        K(0.0, p["raised"], CUBIC, INOUT),
        K(0.45, charge, CUBIC, OUT_),  # the long load, right back
        K(0.53, shake_a, LINEAR, IN),  # shaking with the charge
        K(0.6, shake_b, LINEAR, IN),
        K(0.67, shake_a, LINEAR, IN),
        K(0.74, charge, CUBIC, IN),
        K(0.81, p["whip"], LINEAR, IN),
        K(POWER_CRACK, crack, CUBIC, OUT_),  # first beat: the rock cracks
        K(0.92, crack, CUBIC, INOUT),
        K(1.04, top, CUBIC, OUT_),  # snapped straight back up
        K(1.12, top2, CUBIC, IN),
        K(1.2, p["whip"], LINEAR, IN),
        K(POWER_BREAK, slam, CUBIC, OUT_),  # the finisher: it breaks
        K(1.3, slam2, CUBIC, OUT_),
        K(1.42, shudder, LINEAR, IN),  # the freeze, shaking
        K(1.5, slam2, CUBIC, INOUT),
        K(1.8, p["lift"], CUBIC, INOUT),
        K(POWER_SECONDS, rest, CUBIC, OUT_),  # leaning on the pick
    ]
    return keys, tip_at(crack, PICK_SPIKE), tip_at(slam, PICK_SPIKE)


_POWER_KEYS, _CRACK_AT, _BREAK_AT = pick_power_swing()
clip("PickPowerSwing", _POWER_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Pick power swing",
     desc="The finisher: a long, slow load right back, shaking with the charge; a first strike cracks the rock, the "
          "pick snaps straight back up and a huge second slam breaks it, held in a deep, shaking freeze; it ends leaning "
          "on the pick (PickReady's pose).",
     props=[("pick", [(0.0, "R")])],
     events=[(0.74, "swing", ("pick", POWER_CRACK)), (POWER_CRACK, "hit", _CRACK_AT),
             (1.12, "swing", ("pick", POWER_BREAK)), (POWER_BREAK, "hit", _BREAK_AT)],
     lua="crackAt = %.2f, breakAt = %.2f (the node breaks on the second hit)" % (POWER_CRACK, POWER_BREAK))


# Prying: the pick's head wedged in a rock at knee height ahead, the handle
# hauled down and back with the whole body leaning against it until the
# chunk gives with a jolt.
PRY_SECONDS = 1.5
PRY_GIVE = 0.54
PRY_HEAD = (0.4, GROUND + 1.6, -2.15)


def pry_pose(theta, pelvis, chest, hd, g):
    a = math.radians(theta)
    grip = vadd(PRY_HEAD, (0.0, 1.75 * math.sin(a), 1.75 * math.cos(a)))
    fwd, up = pick_frame(-theta)
    return pick_pose(grip, fwd, up, pelvis, chest, hd, g, left_at=0.55, feet=((0.6, 0.35, 0.0), (-0.55, -0.5, 0.0)))


def pick_pry():
    g = pick_g()
    g["r"], g["l"] = (60.0, 10.0, 60.0, 0.0), (60.0, -10.0, 60.0, 0.0)
    pry_pose(52.0, (-6.0, 0.0, 0.0, 0.0, -0.35, -0.08), (-18.0, 0.0, 0.0), (8.0, 0.0, 0.0), g)
    set_ = pry_pose(52.0, (-6.0, 0.0, 0.0, 0.0, -0.35, -0.08), (-18.0, 0.0, 0.0), (8.0, 0.0, 0.0), g)
    heave = pry_pose(32.0, (8.0, -4.0, 0.0, 0.0, -0.45, 0.1), (4.0, -4.0, 0.0), (-4.0, 0.0, 0.0), g)
    give = pry_pose(27.0, (12.0, -6.0, 0.0, 0.0, -0.5, 0.12), (8.0, -6.0, 0.0), (-10.0, 0.0, 0.0), g)
    give2 = pry_pose(24.0, (14.0, -6.0, 0.0, 0.0, -0.53, 0.14), (10.0, -6.0, 0.0), (-12.0, 0.0, 3.0), g)
    relax = pry_pose(40.0, (0.0, -2.0, 0.0, 0.0, -0.4, 0.02), (-8.0, -2.0, 0.0), (4.0, 0.0, 0.0), g)
    keys = [
        K(0.0, set_, CUBIC, INOUT),
        K(0.4, heave, CUBIC, IN),  # straining back against it
        K(PRY_GIVE, give, CUBIC, OUT_),  # it gives: thrown back
        K(0.58, give2, CUBIC, OUT_),
        K(0.66, give2, CUBIC, INOUT),
        K(0.98, relax, CUBIC, INOUT),
        K(PRY_SECONDS, set_, CUBIC, INOUT),
    ]
    return keys


clip("PickPry", pick_pry(), loop=True, priority=ACTION, only=None, group="Tools", label="Pick pry",
     desc="The pick's head wedged in a rock at knee height ahead; the handle hauled down and back with the whole body "
          "leaning against it until the chunk gives with a jolt that throws the miner back.",
     props=[("pick", [(0.0, "R")])], events=[(PRY_GIVE, "hit", tuple(round(v, 2) for v in PRY_HEAD))],
     lua="giveAt = %.2f (the pick's head sits about (%.2f, %.2f, %.2f) from the root)"
         % (PRY_GIVE, PRY_HEAD[0], PRY_HEAD[1], PRY_HEAD[2]))


READY_SECONDS = 2.4


def pick_ready():
    g = pick_g()
    g["r"] = (40.0, 20.0, 110.0, 0.0)
    pick_ready_pose(0.0, g)
    return cyc(lambda u: pick_ready_pose(u, g), READY_SECONDS, 8, CUBIC, INOUT)


clip("PickReady", pick_ready(), loop=True, priority=IDLE, only=None, group="Tools", label="Pick ready",
     desc="Idle leaning on the pick, its head on the ground by the right foot and the weight tipped onto it; slow "
          "breaths, eyes wandering over the rock.",
     props=[("pick", [(0.0, "R")])])


# --- shovel ---------------------------------------------------------------------------------
SHOVEL_TIP = 2.6  # grip origin to the blade's point
PROPS["shovel_dirt"] = {
    "boxes": PROPS["shovel"]["boxes"] + [((0.6, 0.26, 0.6), (0, 0.15, -2.2), (0, 0, 0), (140, 104, 64))],
    "tip": (0, 0.2, -2.2),
}


def _cross_up(fwd):
    """A top for the shovel: the blade's face toward the digger."""
    return _cross((1.0, 0.0, 0.0), fwd)


def shovel_by_grip(grip, toward_):
    """The shovel from the right hand at `grip`, the blade off toward `toward_`: (tip, fwd)."""
    fwd = _unit(vsub(toward_, grip))
    return vadd(grip, vscale(fwd, SHOVEL_TIP)), fwd


def shovel_pose(tip, fwd, pelvis, chest, hd, g, right_foot=None, left_foot=(-0.5, -0.35, 0.0), up=None, roll=0.0,
                feet=None):
    """The blade's point at `tip`, the handle up from it along -fwd."""
    fwd = _unit(fwd)
    grip = vsub(tip, vscale(fwd, SHOVEL_TIP))
    up = _unit(_cross_up(fwd) if up is None else up)
    if roll:
        up = _unit(roll_about(fwd, up, roll))
    right, g["r"] = hold("Right", pelvis, chest, grip, fwd, up, g["r"])
    fwd = held_fwd(pelvis, chest, right)
    left, g["l"] = support("Left", pelvis, chest, vadd(grip, vscale(fwd, 1.0)), g["l"], palm=up, along=fwd)
    if right_foot is None:
        ft = feet if feet is not None else ((0.55, 0.3, 0.0), left_foot)
        lg = legs(pelvis, ft[0], ft[1], -8.0, g["legs"])
    else:
        lg = merge(leg_at("Right", pelvis, right_foot, -6.0, g["legs"], (0.0, 0.0, 0.0)),
                   leg_at("Left", pelvis, (left_foot[0], sole_height(), left_foot[1]), -4.0, g["legs"],
                          (0.0, 0.0, 0.0)))
    return merge(lg, lean(pelvis, chest), right, left, head(*hd))


def shovel_g():
    return {"legs": g_legs(), "r": (60.0, 10.0, 70.0, 0.0), "l": (50.0, -10.0, 60.0, 0.0)}


GROUND_TIP = (0.32, GROUND + 0.02, -1.25)
SET_FWD = (0.0, -0.93, -0.36)


def shovel_set(g):
    shovel_pose(GROUND_TIP, SET_FWD, (-4.0, 0.0, 0.0, 0.0, -0.1, 0.0), (-14.0, 0.0, 0.0), (-10.0, 0.0, 0.0), g)
    return shovel_pose(GROUND_TIP, SET_FWD, (-4.0, 0.0, 0.0, 0.0, -0.1, 0.0), (-14.0, 0.0, 0.0), (-10.0, 0.0, 0.0), g)


def shovel_loaded(g):
    tip, fwd = shovel_by_grip((0.7, -0.6, -0.35), (-0.2, 0.6, -2.1))
    return shovel_pose(tip, fwd, (-2.0, -6.0, 0.0, 0.0, -0.12, 0.0), (-6.0, -8.0, 0.0), (-2.0, 6.0, 0.0), g)


SHOVEL_SECONDS = 1.8
SHOVEL_STAMP = 0.32
SHOVEL_DUMP = 1.1


def shovel_dig():
    g = shovel_g()
    start = shovel_set(g)
    cock = shovel_pose(GROUND_TIP, SET_FWD, (-2.0, 4.0, 0.0, -0.12, -0.14, 0.0), (-6.0, 4.0, 0.0), (-16.0, 0.0, 0.0),
                       g, right_foot=(0.32, GROUND + 1.1, -0.78), left_foot=(-0.48, -0.12, 0.0))
    sunk = (0.32, GROUND - 0.35, -1.3)
    stamp = shovel_pose(sunk, SET_FWD, (-10.0, 2.0, 0.0, 0.0, -0.42, -0.02), (-20.0, 2.0, 0.0), (-14.0, 0.0, 0.0), g,
                        right_foot=(0.32, GROUND + 0.34, -0.88))
    stamp2 = shovel_pose(vadd(sunk, (0.0, -0.06, 0.0)), SET_FWD, (-11.0, 2.0, 0.0, 0.0, -0.48, -0.03),
                         (-23.0, 2.0, 0.0), (-16.0, 0.0, 0.0), g, right_foot=(0.32, GROUND + 0.32, -0.88))
    tip, fwd = shovel_by_grip((0.85, -1.2, -0.35), (0.38, GROUND - 0.25, -1.62))
    lever = shovel_pose(tip, fwd, (10.0, -8.0, 0.0, 0.04, -0.42, 0.08), (8.0, -8.0, 0.0), (4.0, 4.0, 0.0), g)
    loaded = shovel_loaded(g)
    tip, fwd = shovel_by_grip((0.75, -0.42, -0.25), (1.75, 0.15, -1.55))
    dump = shovel_pose(tip, fwd, (0.0, -24.0, 0.0, 0.06, -0.2, 0.0), (-4.0, -20.0, 0.0), (2.0, -26.0, 0.0), g,
                       roll=-110.0)
    tip, fwd = shovel_by_grip((0.78, -0.45, -0.22), (1.85, 0.1, -1.45))
    dump2 = shovel_pose(tip, fwd, (0.0, -27.0, 0.0, 0.07, -0.22, 0.0), (-5.0, -22.0, 0.0), (2.0, -28.0, 0.0), g,
                        roll=-125.0)
    keys = [
        K(0.0, start, CUBIC, INOUT),
        K(0.2, cock, CUBIC, IN),  # knee cocked high over the blade
        K(SHOVEL_STAMP, stamp, CUBIC, OUT_),  # stamped: the blade bites, knees drop
        K(0.36, stamp2, CUBIC, OUT_),
        K(0.44, stamp2, CUBIC, INOUT),  # held
        K(0.68, lever, CUBIC, INOUT),  # heaved back on the handle
        K(0.92, loaded, CUBIC, INOUT),  # lifted full
        K(SHOVEL_DUMP, dump, CUBIC, OUT_),  # turned and dumped to the right
        K(1.14, dump2, CUBIC, OUT_),
        K(1.22, dump2, CUBIC, INOUT),
        K(SHOVEL_SECONDS, start, CUBIC, INOUT),
    ]
    return keys, tip_at(stamp, (0.0, 0.0, -2.6)), tip_at(dump, (0.0, 0.2, -2.2))


_DIG_KEYS, _BITE_AT, _DUMP_AT = shovel_dig()
clip("ShovelDig", _DIG_KEYS, loop=True, priority=ACTION, only=None, group="Tools", label="Shovel dig",
     desc="The blade set ahead, the right knee cocked high and stamped down onto it so it bites, a heave back on the "
          "handle, lifted full and dumped off to the right with a turn.",
     props=[("shovel", [(0.0, "R"), (0.68, "hide"), (SHOVEL_DUMP, "R")]),
            ("shovel_dirt", [(0.0, "hide"), (0.68, "R"), (SHOVEL_DUMP, "hide")])],
     events=[(SHOVEL_STAMP, "hit", _BITE_AT), (SHOVEL_DUMP, "hit", _DUMP_AT)],
     lua="biteAt = %.2f, dumpAt = %.2f" % (SHOVEL_STAMP, SHOVEL_DUMP))


TOSS_SECONDS = 1.3
TOSS_RELEASE = 0.58


def shovel_toss():
    g = shovel_g()
    loaded = shovel_loaded(g)
    loaded = shovel_loaded(g)
    tip, fwd = shovel_by_grip((0.75, -0.95, -0.2), (0.95, -1.9, -2.0))
    dip = shovel_pose(tip, fwd, (-6.0, -20.0, 0.0, 0.1, -0.42, 0.02), (-14.0, -22.0, 0.0), (-8.0, -10.0, 0.0), g)
    tip, fwd = shovel_by_grip((0.78, -1.0, -0.15), (1.0, -1.95, -1.95))
    dip2 = shovel_pose(tip, fwd, (-7.0, -23.0, 0.0, 0.11, -0.46, 0.03), (-16.0, -25.0, 0.0), (-8.0, -12.0, 0.0), g)
    tip, fwd = shovel_by_grip((0.4, -0.2, -0.6), (-0.3, 1.0, -2.0))
    drive = shovel_pose(tip, fwd, (0.0, 6.0, 0.0, 0.0, -0.25, -0.04), (-2.0, 12.0, 0.0), (0.0, 6.0, 0.0), g)
    tip, fwd = shovel_by_grip((0.05, 0.35, -0.7), (-1.3, 2.4, 0.7))
    release = shovel_pose(tip, fwd, (4.0, 24.0, 0.0, -0.08, -0.14, -0.02), (8.0, 22.0, 0.0), (6.0, 18.0, 0.0), g)
    tip, fwd = shovel_by_grip((0.0, 0.45, -0.62), (-1.45, 2.5, 0.85))
    over_ = shovel_pose(tip, fwd, (5.0, 28.0, 0.0, -0.09, -0.12, -0.02), (10.0, 26.0, 0.0), (8.0, 22.0, 0.0), g)
    start = shovel_set(g)
    keys = [
        K(0.0, loaded, CUBIC, INOUT),
        K(0.26, dip, CUBIC, OUT_),  # dropped low and coiled to the right
        K(0.38, dip2, CUBIC, IN),
        K(0.5, drive, LINEAR, IN),  # driving up and round
        K(TOSS_RELEASE, release, CUBIC, OUT_),  # over the left shoulder: the dirt flies
        K(0.63, over_, CUBIC, OUT_),
        K(0.74, over_, CUBIC, INOUT),
        K(TOSS_SECONDS, start, CUBIC, INOUT),  # back down, blade set for the next dig
    ]
    return keys, tip_at(release, (0.0, 0.2, -2.2))


_TOSS_KEYS, _TOSS_AT = shovel_toss()
clip("ShovelToss", _TOSS_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Shovel toss",
     desc="Starting loaded: dropped low and coiled to the right, then driven up and round with the hips so the dirt "
          "flies over the left shoulder; held, and back down with the blade set for the next dig.",
     props=[("shovel_dirt", [(0.0, "R"), (TOSS_RELEASE, "hide")]), ("shovel", [(0.0, "hide"), (TOSS_RELEASE, "R")])],
     events=[(0.38, "swing", ("shovel_dirt", TOSS_RELEASE)), (TOSS_RELEASE, "hit", _TOSS_AT)],
     lua="tossAt = %.2f (dirt flies back over the left shoulder); starts from ShovelDig's loaded pose (t 0.92)"
         % TOSS_RELEASE)


FIND_SECONDS = 2.3
FIND_CLANK = 0.28
FIND_GRAB = 1.15


def shovel_find():
    g = shovel_g()
    g["legs_k"] = kneel_g()
    start = shovel_set(g)
    tip, fwd = shovel_by_grip((0.55, -0.15, -0.45), (0.35, GROUND + 0.7, -1.4))
    jab_up = shovel_pose(tip, fwd, (0.0, 0.0, 0.0, 0.0, -0.12, 0.04), (-6.0, 0.0, 0.0), (-6.0, 0.0, 0.0), g)
    clank = shovel_pose((0.32, GROUND - 0.05, -1.3), SET_FWD, (-8.0, 0.0, 0.0, 0.0, -0.36, -0.04), (-20.0, 0.0, 0.0),
                        (-14.0, 0.0, 0.0), g)
    jar = shovel_pose((0.33, GROUND + 0.12, -1.28), SET_FWD, (-4.0, 0.0, 2.0, 0.0, -0.28, 0.02), (-12.0, 0.0, 3.0),
                      (-4.0, 0.0, 6.0), g)
    peer = shovel_pose((0.32, GROUND - 0.05, -1.3), SET_FWD, (-10.0, 0.0, 0.0, 0.0, -0.3, -0.06), (-24.0, 0.0, 0.0),
                       (-18.0, 0.0, 12.0), g)

    planted_tip = (0.42, GROUND - 0.2, -1.45)

    def kneeling(chest, left_wrist, hd):
        fwd = _unit((0.0, -0.97, -0.25))
        grip = vsub(planted_tip, vscale(fwd, SHOVEL_TIP))
        right, g["r"] = hold("Right", KNEEL, chest, grip, fwd, _cross_up(fwd), g["r"])
        left = reach_best("Left", KNEEL, chest, left_wrist, g, "l")
        return merge(lean(KNEEL, chest), kneel(KNEEL, g["legs_k"]), right, left, head(*hd))

    dig_in = kneeling((-44.0, 6.0, 0.0), (-0.2, -1.95, -1.15), (-14.0, 0.0, 0.0))
    grab = kneeling((-46.0, 6.0, 0.0), (-0.2, -2.02, -1.12), (-16.0, 0.0, 0.0))
    raised = kneeling((10.0, 4.0, 0.0), (-0.85, 0.85, -1.0), (20.0, 16.0, 0.0))
    raised2 = kneeling((13.0, 6.0, 0.0), (-0.88, 0.92, -0.98), (24.0, 18.0, 0.0))
    keys = [
        K(0.0, start, CUBIC, INOUT),
        K(0.16, jab_up, CUBIC, IN),  # lifted for a hard jab
        K(FIND_CLANK, clank, CUBIC, OUT_),  # CLANK: something solid
        K(0.33, jar, CUBIC, OUT_),  # jarred back up the handle
        K(0.42, jar, CUBIC, INOUT),
        K(0.66, peer, CUBIC, INOUT),  # leaned in, head cocked
        K(0.98, dig_in, CUBIC, INOUT),  # down on a knee, hand into the hole
        K(FIND_GRAB, grab, CUBIC, OUT_),
        K(1.28, grab, CUBIC, IN),
        K(1.48, raised, CUBIC, OUT_),  # hauled out and held up high
        K(1.54, raised2, CUBIC, OUT_),
        K(FIND_SECONDS, raised, CUBIC, INOUT),
    ]
    return keys, tip_at(clank, (0.0, 0.0, -2.6)), tip_at(grab, (0.0, 0.0, -0.2), "Left")


_SFIND_KEYS, _CLANK_AT, _GRAB_AT = shovel_find()
clip("ShovelFind", _SFIND_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Shovel find",
     desc="A hard jab that stops with a clank, jarred back up the handle; a curious look, then down on one knee with "
          "the shovel planted, a hand into the hole, and the find hauled out and held up high.",
     props=[("shovel", [(0.0, "R")]), ("relic", [(0.0, "hide"), (FIND_GRAB, "L")])],
     events=[(FIND_CLANK, "hit", _CLANK_AT), (FIND_GRAB, "hit", _GRAB_AT)],
     lua="clankAt = %.2f, foundAt = %.2f" % (FIND_CLANK, FIND_GRAB))


# --- lantern -------------------------------------------------------------------------------------
LANTERN_SECONDS = 2.4
R_SHOULDER = (0.97, 0.85, 0.0)


def lantern_pose(u, g):
    th = 2 * math.pi * u
    phi = math.radians(-20.0 + 36.0 * math.sin(th))  # where the light points (+ to the left)
    e = math.radians(32.0 + 6.0 * math.cos(th))
    d = (-math.cos(e) * math.sin(phi), math.sin(e), -math.cos(e) * math.cos(phi))
    chest = (-4.0 + 2.0 * math.cos(th), 0.5 * math.degrees(phi), 0.0)
    wrist = vadd(R_SHOULDER, vscale(d, 1.45))
    arm = reach_best("Right", NEUTRAL, chest, wrist, g, "r")
    pose = merge(lean(NEUTRAL, chest), arm)
    up = _unit((0.16 * math.cos(th), 1.0, 0.0))  # the lantern lags on its bail
    hand, _ = hand_limited(pose, "Right", (d[0], 0.0, d[2]), up, most=WRIST_MOST)
    return merge(pose, hand, head(6.0, 0.45 * math.degrees(phi), 0.0), loose_left(6.0, 8.0, 20.0))


def lantern_raise():
    g = {"r": (100.0, 10.0, 30.0, 0.0)}
    lantern_pose(0.0, g)
    return cyc(lambda u: lantern_pose(u, g), LANTERN_SECONDS, 12)


clip("LanternRaise", lantern_raise(), loop=True, priority=ACTION2, only=UPPER, group="Tools", label="Lantern",
     desc="The lantern held up and out at arm's length and swept slowly across the dark, the shoulders and eyes "
          "turning with the light; it swings a little on its bail. Upper body.",
     props=[("lantern", [(0.0, "R")])], base="AnimeIdle")


SIGNAL_SECONDS = 1.2


def lantern_signal_pose(u, g):
    th = 2 * math.pi * u
    s = math.sin(th)
    wrist = (0.9 + 0.85 * s, 2.35 - 0.3 * s * s, -0.3)  # a rainbow arc over the head
    chest = (2.0, 8.0 * s, -7.0 * s)
    arm = reach_best("Right", NEUTRAL, chest, wrist, g, "r")
    pose = merge(lean(NEUTRAL, chest), arm)
    up = _unit((0.4 * math.cos(th), 1.0, 0.0))  # it swings out on the bail with the arm
    hand, _ = hand_limited(pose, "Right", (0.0, 0.3, -1.0), up, most=WRIST_MOST)
    return merge(pose, hand, head(8.0, 8.0 * s, 0.0), loose_left(4.0, 12.0, 30.0))


def lantern_signal():
    g = {"r": (160.0, 20.0, 30.0, 0.0)}
    lantern_signal_pose(0.0, g)
    return cyc(lambda u: lantern_signal_pose(u, g), SIGNAL_SECONDS, 12)


clip("LanternSignal", lantern_signal(), loop=True, priority=ACTION2, only=UPPER, group="Tools",
     label="Lantern signal",
     desc="The lantern swung overhead in big side-to-side arcs to signal, the body leaning with each swing. Upper "
          "body.",
     props=[("lantern", [(0.0, "R")])], base="AnimeIdle")


# --- spyglass ----------------------------------------------------------------------------------
SPY_SECONDS = 3.2
SPY_EYE = (0.27, 0.1, -0.6)  # the right eye on the head (head space)


def spy_at(sweep, g, lean_in=0.0):
    chest = (-6.0 - lean_in, sweep * 0.5, 0.0)
    base = merge(lean(NEUTRAL, chest), head(-2.0 - 0.3 * lean_in, sweep * 0.5, -8.0))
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
    # wide to the left, less far right (past ~22 degrees right the glass can't stay at the eye)
    f = lambda u: spy_at(6.0 + 28.0 * math.cos(2 * math.pi * u), g, 3.0 + 3.0 * math.sin(4 * math.pi * u))
    f(0.0)
    return cyc(f, SPY_SECONDS, 12)


clip("Spyglass", spyglass(), loop=True, priority=ACTION2, only=UPPER, group="Tools", label="Spyglass",
     desc="The spyglass at the right eye in both hands, elbows up, sweeping the horizon wide left and right with the "
          "head and shoulders, leaning in and out. Upper body.",
     props=[("spyglass", [(0.0, "R")])], base="AnimeIdle")


SPOT_SECONDS = 1.9
SPOT_AT = 0.36
POINT_AT = 0.82


def spyglass_spot():
    g = spy_g()
    spy_at(0.0, g)
    scan = spy_at(0.0, g)
    scan2 = spy_at(22.0, g)
    lock = spy_at(14.0, g, lean_in=10.0)
    lock2 = spy_at(14.0, g, lean_in=13.0)
    g["l2"] = (80.0, -20.0, 30.0, 0.0)

    def pointing(chest, d, hd, glass_grip):
        right, g["r"] = hold("Right", NEUTRAL, chest, glass_grip, (0.1, 0.9, -0.4), (0.0, 0.3, 1.0), g["r"])
        wrist = vadd((-0.97, 0.85, 0.0), vscale(d, 1.5))
        larm = reach_best("Left", NEUTRAL, chest, wrist, g, "l2")
        pose = merge(lean(NEUTRAL, chest), right, larm)
        hand, _ = hand_limited(pose, "Left", d, (0.0, 1.0, 0.0), most=WRIST_MOST)
        return merge(pose, hand, head(*hd))

    d = _unit((-0.55, 0.3, -0.8))  # out to the left, the left arm's own side
    point = pointing((-8.0, 18.0, 0.0), d, (-2.0, 16.0, 0.0), (0.45, 0.25, -0.6))
    point2 = pointing((-10.0, 22.0, 0.0), _unit((-0.6, 0.28, -0.76)), (-4.0, 20.0, 0.0), (0.5, 0.2, -0.55))
    keys = [
        K(0.0, scan, CUBIC, INOUT),
        K(0.26, scan2, CUBIC, INOUT),  # scanning left...
        K(SPOT_AT, lock, CUBIC, OUT_),  # snap: there. Leaned in
        K(0.62, lock2, CUBIC, INOUT),
        K(0.74, lock2, CUBIC, IN),
        K(POINT_AT, point, CUBIC, OUT_),  # glass down, arm thrown out pointing
        K(0.87, point2, CUBIC, OUT_),
        K(SPOT_SECONDS, point2, CUBIC, INOUT),
    ]
    return keys


clip("SpyglassSpot", spyglass_spot(), loop=False, priority=ACTION2, only=UPPER, group="Tools", label="Spyglass spot",
     desc="Scanning, then a snap stop on something and a lean in; the glass drops and the left arm is thrown out "
          "pointing hard at it. Upper body.",
     props=[("spyglass", [(0.0, "R")])], base="AnimeIdle",
     lua="spotAt = %.2f, pointAt = %.2f (points about 35 degrees left of straight ahead, a little up)" % (SPOT_AT, POINT_AT))


# --- lockpicks ------------------------------------------------------------------------------------
LOCK_SECONDS = 1.2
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


def lock_legs(pelvis, g):
    return legs(pelvis, (0.62, 0.2, 0.0), (-0.58, -0.4, 0.0), -12.0, g["legs"])


def lock_pose(u, g):
    th = 2 * math.pi * u
    rake = math.sin(3 * th)  # three strokes a loop
    pelvis = (-6.0, 0.0, 0.0, 0.03 * rake, -0.62, 0.0)
    chest = (-27.0 - 3.0 * rake, 2.0, 2.0 * rake)
    hands = lock_hands(pelvis, chest, g, rake=rake, jiggle=0.015 * math.sin(6 * th))
    return merge(lean(pelvis, chest), lock_legs(pelvis, g), hands, head(-8.0, 6.0, 18.0 + 3.0 * rake))


def lockpick():
    g = lock_g()
    lock_pose(0.0, g)
    return cyc(lambda u: lock_pose(u, g), LOCK_SECONDS, 12)


clip("Lockpick", lockpick(), loop=True, priority=ACTION, only=None, group="Tools", label="Lockpicks",
     desc="Crouched at a strongbox on a crate: the tension wrench working in the left hand, the pick raking hard in "
          "the right, the shoulders rocking with each stroke and the head tipped right over, listening.",
     props=LOCK_PROPS)


LOCK_POP = 0.26
LOCK_OK_SECONDS = 1.3


def lockpick_success():
    g = lock_g()
    lock_pose(0.0, g)
    start = lock_pose(0.0, g)
    p_in = (-8.0, 0.0, 0.0, 0.0, -0.64, -0.04)
    c_in = (-33.0, 2.0, 0.0)
    set_ = merge(lean(p_in, c_in), lock_legs(p_in, g), lock_hands(p_in, c_in, g, rake=-0.8, turn=0.6),
                 head(-14.0, 6.0, 22.0))
    p_pop = (-3.0, 0.0, 0.0, 0.0, -0.58, 0.06)
    c_pop = (-17.0, 0.0, 0.0)
    pop = merge(lean(p_pop, c_pop), lock_legs(p_pop, g), lock_hands(p_pop, c_pop, g, back=0.1, turn=1.0),
                head(4.0, 0.0, -6.0))
    c_pop2 = (-16.0, 0.0, 0.0)
    pop2 = merge(lean(p_pop, c_pop2), lock_legs(p_pop, g), lock_hands(p_pop, c_pop2, g, back=0.11, turn=1.0),
                 head(6.0, 0.0, -8.0))
    p_up = (-2.0, -6.0, 0.0, 0.0, -0.56, 0.06)

    def flourish(chest, grip, hd):
        right, g["r"] = hold("Right", p_up, chest, grip, (0.1, 1.0, 0.1), (0.0, 0.0, -1.0), g["r"])
        return merge(lean(p_up, chest), lock_legs(p_up, g), right, loose_left(-10.0, 10.0, 60.0), head(*hd))

    flip = flourish((-6.0, -10.0, 0.0), (0.72, 1.15, -0.45), (6.0, -16.0, 0.0))
    flip2 = flourish((-4.0, -12.0, 0.0), (0.74, 1.22, -0.42), (8.0, -18.0, 0.0))
    keys = [
        K(0.0, start, CUBIC, INOUT),
        K(0.16, set_, CUBIC, IN),  # leaned right in, the last turn
        K(LOCK_POP, pop, CUBIC, OUT_),  # POP: the lock gives, the body jolts back
        K(0.3, pop2, CUBIC, OUT_),
        K(0.4, pop2, CUBIC, INOUT),
        K(0.62, flip, CUBIC, OUT_),  # the pick flipped up by the face
        K(0.68, flip2, CUBIC, OUT_),
        K(LOCK_OK_SECONDS, flip2, CUBIC, INOUT),
    ]
    return keys


clip("LockpickSuccess", lockpick_success(), loop=False, priority=ACTION, only=None, group="Tools",
     label="Lockpick success",
     desc="Leaned right in for the last turn, then POP: the lock gives and the body jolts back; the pick is flipped "
          "up by the face with a cocky look aside.",
     props=LOCK_PROPS, events=[(LOCK_POP, "hit", LOCK_AT)], lua="openAt = %.2f" % LOCK_POP)


# --- bear trap -----------------------------------------------------------------------------------
# Carried by its chain; down on one knee, the trap brought up in both hands
# and its jaws wrenched open against the springs (shaking with it), slammed
# down set, and a jump back from it.
TRAP_SECONDS = 2.4
TRAP_OPEN = 0.8
TRAP_DOWN = 1.26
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

    def standing(chest, extra, hd=(0.0, 0.0, 0.0), pelvis=STAND):
        return merge(lean(pelvis, chest), stand_legs(pelvis, g["legs"]), extra, head(*hd))

    def kneeling(chest, extra, hd):
        return merge(lean(KNEEL, chest), kneel(KNEEL, g["kneel"]), extra, head(*hd))

    carry_arm, g["r"] = hold("Right", STAND, (-2.0, 0.0, 0.0), (0.62, -0.75, -0.55), (0.0, -1.0, 0.0), (0.0, 0.0, -1.0),
                             g["r"])
    carry = standing((-2.0, 0.0, 0.0), merge(carry_arm, loose_left()))
    lifted = kneeling((-14.0, 0.0, 0.0), trap_hands(KNEEL, (-14.0, 0.0, 0.0), TRAP_HELD, 0.52, g), (-12.0, 0.0, 0.0))
    strain_a = kneeling((-6.0, 0.0, 4.0), trap_hands(KNEEL, (-6.0, 0.0, 4.0), vadd(TRAP_HELD, (0.0, 0.08, 0.06)),
                                                     0.58, g), (-2.0, 0.0, 8.0))
    strain_b = kneeling((-6.0, 0.0, -4.0), trap_hands(KNEEL, (-6.0, 0.0, -4.0), vadd(TRAP_HELD, (0.0, 0.1, 0.06)),
                                                      0.6, g), (-2.0, 0.0, -6.0))
    wrenched = kneeling((-10.0, 0.0, 0.0), trap_hands(KNEEL, (-10.0, 0.0, 0.0), vadd(TRAP_HELD, (0.0, 0.02, 0.02)),
                                                      0.7, g), (-10.0, 0.0, 0.0))
    wrenched2 = kneeling((-12.0, 0.0, 0.0), trap_hands(KNEEL, (-12.0, 0.0, 0.0), vadd(TRAP_HELD, (0.0, 0.0, 0.02)),
                                                       0.74, g), (-12.0, 0.0, 0.0))
    raise_ = kneeling((-2.0, 0.0, 0.0), trap_hands(KNEEL, (-2.0, 0.0, 0.0), (0.0, -0.95, -1.1), 0.7, g),
                      (-4.0, 0.0, 0.0))  # lifted a little: the wind-up for the slam
    low_mid = (0.0, -1.9, -1.3)
    slam = kneeling((-44.0, 0.0, 0.0), trap_hands(KNEEL, (-44.0, 0.0, 0.0), low_mid, 0.7, g), (-4.0, 0.0, 0.0))
    off_hands = trap_hands(KNEEL, (-22.0, 0.0, 0.0), (0.0, -1.15, -0.95), 0.78, g)
    let_go = kneeling((-22.0, 0.0, 0.0), off_hands, (-20.0, 0.0, 0.0))
    g["r"], g["l"] = (40.0, 20.0, 100.0, 0.0), (40.0, -20.0, 100.0, 0.0)
    p_back = (8.0, 0.0, 0.0, 0.0, -0.22, 0.24)
    guard = merge(reach_best("Right", p_back, (10.0, 0.0, 0.0), (0.5, 0.45, -0.75), g, "r"),
                  reach_best("Left", p_back, (10.0, 0.0, 0.0), (-0.5, 0.45, -0.75), g, "l"))
    jump_back = standing((10.0, 0.0, 0.0), guard, (-12.0, 0.0, 0.0), pelvis=p_back)
    up = standing((6.0, 0.0, 0.0), both_loose(-4.0, 14.0, 30.0), (-10.0, 0.0, 0.0),
                  pelvis=(4.0, 0.0, 0.0, 0.0, -0.08, 0.12))

    shut_place = offset_from(lifted, "Right", matrix(0.0, 0.0, 0.0), TRAP_HELD)
    open_place = offset_from(wrenched, "Right", matrix(0.0, 0.0, 0.0), vadd(TRAP_HELD, (0.0, 0.02, 0.02)))
    keys = [
        K(0.0, carry, CUBIC, INOUT),
        K(0.38, lifted, CUBIC, OUT_),  # down on the knee, the trap up in both hands
        K(0.48, lifted, CUBIC, IN),
        K(0.58, strain_a, CUBIC, INOUT),  # wrenching against the springs, shaking
        K(0.66, strain_b, LINEAR, IN),
        K(0.73, strain_a, CUBIC, IN),
        K(TRAP_OPEN, wrenched, CUBIC, OUT_),  # snap: open
        K(0.85, wrenched2, CUBIC, OUT_),
        K(0.96, wrenched2, CUBIC, INOUT),
        K(1.14, raise_, CUBIC, IN),  # up a touch...
        K(TRAP_DOWN, slam, CUBIC, OUT_),  # ...and slammed down set
        K(1.36, let_go, CUBIC, OUT_),  # hands snatched off it
        K(1.62, let_go, CUBIC, IN),
        K(1.84, jump_back, CUBIC, OUT_),  # up and back from it, hands up
        K(1.96, jump_back, CUBIC, INOUT),
        K(TRAP_SECONDS, up, CUBIC, INOUT),
    ]
    props = [
        ("beartrap_hang", [(0.0, "R"), (0.3, "hide")]),
        ("beartrap_shut", [(0.0, "hide"), (0.3, shut_place), (0.78, "hide")]),
        ("beartrap", [(0.0, "hide"), (0.78, open_place), (TRAP_DOWN, "ground:%.2f,%.3f,%.2f,0" % TRAP_GROUND)]),
    ]
    return keys, props


_TRAP_KEYS, _TRAP_PROPS = bear_trap_set()
clip("BearTrapSet", _TRAP_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Bear trap",
     desc="Carried by its chain; down on one knee, the jaws wrenched open against the springs with the shoulders "
          "shaking, lifted a touch and slammed down set with a clank; a spring back up off it, hands up.",
     props=_TRAP_PROPS, events=[(TRAP_OPEN, "hit", TRAP_HELD), (TRAP_DOWN, "hit", TRAP_GROUND)],
     lua="openAt = %.2f, setAt = %.2f (the trap goes into the world here, at about (0, ground, -1.35) from the root)"
         % (TRAP_OPEN, TRAP_DOWN))


# --- field tonic ---------------------------------------------------------------------------------
TONIC_SECONDS = 1.75
TONIC_POP = 0.36
TONIC_FLICK = 1.38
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

    snatch = held((-8.0, 14.0, 0.0), (0.78, -0.72, -0.3), (0.1, -1.0, -0.1), (0.0, 0.0, -1.0), (-18.0, -14.0, 0.0))
    up_ = held((-2.0, 6.0, 0.0), (0.3, 0.3, -0.78), (-0.1, 1.0, -0.15), (0.0, 0.2, 1.0), (-6.0, 4.0, 0.0))
    pop = held((4.0, 6.0, 0.0), (0.32, 0.4, -0.72), (-0.2, 1.0, -0.05), (0.0, 0.1, 1.0), (4.0, 8.0, -6.0))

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
        return merge(lean(NEUTRAL, chest), right, loose_left(-6.0, 16.0, 40.0), head(*hd))

    gulp1 = chug((16.0, 2.0, 0.0), (34.0, 0.0, 0.0), 0.7)
    gulp2 = chug((22.0, 2.0, 0.0), (46.0, 0.0, 4.0), 0.95)
    lowered = held((-12.0, 0.0, 0.0), (0.72, -0.05, -0.62), (0.2, 0.6, -0.8), (0.0, 1.0, 0.6), (-16.0, 0.0, 0.0))

    def wiping(x_from, twist):
        chest = (-6.0, twist, 0.0)
        base = merge(lean(NEUTRAL, chest), head(-10.0, 0.0, 0.0))
        left = reach_best("Left", NEUTRAL, chest, head_point(base, (x_from, -0.3, -0.82)), g, "l")
        return held(chest, (0.72, 0.0, -0.62), (0.2, 0.6, -0.8), (0.0, 1.0, 0.6),
                    (-10.0, -10.0 if x_from > 0 else 10.0, 0.0), left)

    wipe_a = wiping(-0.4, 8.0)
    wipe_b = wiping(0.5, -8.0)
    wind = held((-4.0, 20.0, 0.0), (0.35, 0.6, -0.65), (0.3, 0.9, 0.3), (0.0, 0.3, -1.0), (-6.0, 4.0, 0.0))
    flick = held((-2.0, -26.0, 0.0), (1.45, 0.25, 0.15), (1.0, 0.2, 0.6), (0.0, 1.0, 0.0), (-4.0, -16.0, 0.0))
    flick2 = held((-2.0, -30.0, 0.0), (1.5, 0.15, 0.3), (1.0, 0.0, 0.8), (0.0, 1.0, 0.0), (-4.0, -18.0, 0.0))

    keys = [
        K(0.0, rest, CUBIC, IN),
        K(0.14, snatch, CUBIC, OUT_),  # snatched off the belt with a turn
        K(0.28, up_, CUBIC, INOUT),
        K(TONIC_POP, pop, CUBIC, OUT_),  # thumb flicks the cork off: the head jerks
        K(0.42, pop, CUBIC, INOUT),
        K(0.52, gulp1, CUBIC, INOUT),  # thrown back, chugging
        K(0.8, gulp2, CUBIC, INOUT),
        K(0.97, gulp2, CUBIC, IN),
        K(1.08, lowered, CUBIC, OUT_),  # "ahh", bent over it
        K(1.16, wipe_a, CUBIC, INOUT),
        K(1.26, wipe_b, CUBIC, IN),  # the back of the hand drags across the mouth
        K(1.32, wind, CUBIC, IN),
        K(TONIC_FLICK, flick, CUBIC, OUT_),  # the empty flicked away, arm thrown wide
        K(1.43, flick2, CUBIC, OUT_),
        K(1.5, flick2, CUBIC, INOUT),
        K(TONIC_SECONDS, rest, CUBIC, INOUT),
    ]
    cork = grip_point(fk(pop), "Right", (0.0, 0.0, -0.55))
    return keys, cork


_TONIC_KEYS, _CORK = drink_tonic()
clip("DrinkTonic", _TONIC_KEYS, loop=False, priority=ACTION2, only=UPPER, group="Tools", label="Tonic",
     desc="Bottle snatched off the belt with a turn, the cork thumbed off with a jerk of the head, thrown right back "
          "for a long chug, bent over with the back of the hand dragged across the mouth, and the empty flicked away "
          "with the arm thrown wide. Upper body.",
     props=[("tonic", [(0.0, "hide"), (0.12, "R"), (TONIC_POP, "hide")]),
            ("tonic_open", [(0.0, "hide"), (TONIC_POP, "R"), (0.46, "hide"), (1.0, "R"), (TONIC_FLICK, "hide")]),
            ("tonic_swig", [(0.0, "hide"), (0.46, "R"), (1.0, "hide")])],
     events=[(TONIC_POP, "hit", tuple(round(v, 2) for v in _CORK)), (TONIC_FLICK, "throw", "tonic_open")],
     lua="healAt = 0.80 (mid-chug), popAt = %.2f, throwAt = %.2f" % (TONIC_POP, TONIC_FLICK), base="AnimeIdle")


# --- camp kit ------------------------------------------------------------------------------------
CAMP_SECONDS = 2.5
CAMP_GRAB = 0.22
CAMP_DROP = 0.7
CAMP_OPEN = 1.02
CAMP_STRIKE = 1.46
CAMP_FIRE = 1.86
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
    c_grab = (4.0, -26.0, 0.0)  # twisted round to reach the roll
    grab = standing(c_grab, merge(arm("Right", STAND, c_grab, (0.6, 1.3, 0.1)), loose_left(6.0, 14.0, 30.0)),
                    (-4.0, -30.0, 0.0))
    c_carry = (-14.0, 0.0, 0.0)
    carry_mid = (0.0, -1.45, -1.0)
    carry = kneeling(c_carry, merge(arm("Right", KNEEL, c_carry, vadd(carry_mid, (0.55, 0.0, 0.0))),
                                    arm("Left", KNEEL, c_carry, vadd(carry_mid, (-0.55, 0.0, 0.0)))),
                     (-14.0, 0.0, 0.0))
    c_drop = (-34.0, 0.0, 0.0)
    dropped = kneeling(c_drop, merge(arm("Right", KNEEL, c_drop, (0.5, -2.05, -1.35)),
                                     arm("Left", KNEEL, c_drop, (-0.6, -2.05, -1.35))), (-24.0, 0.0, 0.0))
    c_cock = (-24.0, 0.0, 0.0)
    cocked = kneeling(c_cock, merge(arm("Right", KNEEL, c_cock, (0.45, -1.7, -1.1)),
                                    arm("Left", KNEEL, c_cock, (-0.55, -1.7, -1.1))), (-20.0, 0.0, 0.0))
    c_shove = (-46.0, 0.0, 0.0)
    shove = kneeling(c_shove, merge(arm("Right", KNEEL, c_shove, (0.42, -2.1, -2.15)),
                                    arm("Left", KNEEL, c_shove, (-0.52, -2.1, -2.15))), (-16.0, 0.0, 0.0))
    c_turn = (-14.0, -30.0, 0.0)
    ready = kneeling(c_turn, merge(arm("Right", KNEEL, c_turn, (0.5, -0.55, -0.7)),
                                   arm("Left", KNEEL, c_turn, (0.1, -0.95, -0.8))), (-16.0, -30.0, 0.0))
    struck = kneeling((-18.0, -34.0, 0.0), merge(arm("Right", KNEEL, (-18.0, -34.0, 0.0), (1.1, -1.45, -0.75)),
                                                 arm("Left", KNEEL, (-18.0, -34.0, 0.0), (0.1, -0.95, -0.8))),
                      (-22.0, -34.0, 0.0))
    c_low = (-30.0, -30.0, 0.0)
    lit_r = vadd(FIRE_AT, (-0.15, 0.85, 0.15))
    cupped = kneeling(c_low, merge(arm("Right", KNEEL, c_low, lit_r),
                                   arm("Left", KNEEL, c_low, vadd(lit_r, (-0.2, 0.15, -0.25)))), (-24.0, -32.0, 0.0))
    c_back = (12.0, -18.0, 0.0)
    flare = kneeling(c_back, merge(arm("Right", KNEEL, c_back, (0.75, -0.75, -0.45)),
                                   arm("Left", KNEEL, c_back, (-0.3, -0.85, -0.65))), (6.0, -24.0, 0.0))
    c_back2 = (14.0, -18.0, 0.0)
    flare2 = kneeling(c_back2, merge(arm("Right", KNEEL, c_back2, (0.78, -0.7, -0.4)),
                                     arm("Left", KNEEL, c_back2, (-0.3, -0.8, -0.6))), (8.0, -24.0, 0.0))
    up = standing((2.0, -10.0, 0.0), both_loose(-2.0, 10.0, 26.0), (-8.0, -16.0, 0.0),
                  pelvis=(2.0, 0.0, 0.0, 0.0, -0.06, 0.0))

    R_t, p_t = fk(grab)["UpperTorso"]
    stow_p = vadd(p_t, _apply(R_t, PROPS["bedroll"]["stow"][1]))
    grab_place = offset_from(grab, "Right", R_t, stow_p)
    match_tip = grip_point(fk(struck), "Right", (0.0, 0.0, -0.27))

    keys = [
        K(0.0, start, CUBIC, IN),
        K(CAMP_GRAB, grab, CUBIC, OUT_),  # twisted round, over the shoulder
        K(0.5, carry, CUBIC, INOUT),  # swung round, down on the knee
        K(CAMP_DROP, dropped, CUBIC, OUT_),  # slammed down
        K(0.8, dropped, CUBIC, IN),
        K(0.9, cocked, CUBIC, IN),  # drawn back...
        K(CAMP_OPEN, shove, CUBIC, OUT_),  # ...and shoved: it rolls out
        K(1.12, shove, CUBIC, INOUT),
        K(1.32, ready, CUBIC, IN),  # match up
        K(CAMP_STRIKE, struck, CUBIC, OUT_),  # struck in a wide flick
        K(1.56, struck, CUBIC, INOUT),
        K(1.78, cupped, CUBIC, IN),  # cupped to the kindling
        K(CAMP_FIRE, flare, CUBIC, OUT_),  # it catches: thrown back from the flare
        K(1.9, flare2, CUBIC, OUT_),
        K(2.1, flare2, CUBIC, INOUT),
        K(CAMP_SECONDS, up, CUBIC, OUT_),
    ]
    roll_ground = "ground:%.2f,%.3f,%.2f,0" % (ROLL_AT[0], GROUND + 0.22, -1.6)
    props = [
        ("bedroll", [(0.0, "stow"), (CAMP_GRAB, grab_place), (CAMP_DROP, roll_ground), (CAMP_OPEN, "hide")]),
        ("bedroll_open", [(0.0, "hide"), (CAMP_OPEN, "ground:%.2f,%.3f,%.2f,0" % ROLL_AT)]),
        ("match", [(0.0, "hide"), (1.26, "R"), (CAMP_FIRE, "hide")]),
        ("campfire", [(0.0, "hide"), (CAMP_FIRE, "ground:%.2f,%.3f,%.2f,0" % FIRE_AT)]),
    ]
    return keys, props, match_tip


_CAMP_KEYS, _CAMP_PROPS, _MATCH_TIP = camp_kit()
clip("CampKitPitch", _CAMP_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Camp kit",
     desc="Twisted round to pull the bedroll off the back, down on one knee, slammed down, drawn back and shoved so it "
          "rolls out ahead; a match struck in a wide flick, cupped to the kindling, and thrown back from the flare.",
     props=_CAMP_PROPS,
     events=[(CAMP_DROP, "hit", (ROLL_AT[0], round(GROUND, 2), -1.6)),
             (CAMP_STRIKE, "hit", tuple(round(v, 2) for v in _MATCH_TIP)),
             (CAMP_FIRE, "hit", (FIRE_AT[0], round(GROUND + 0.4, 2), FIRE_AT[2]))],
     lua="rollAt = %.2f (bedroll ahead, ~(%.2f, ground, %.2f)), fireAt = %.2f (fire at ~(%.2f, ground, %.2f) from "
         "the root)" % (CAMP_OPEN, ROLL_AT[0], ROLL_AT[2], CAMP_FIRE, FIRE_AT[0], FIRE_AT[2]))
