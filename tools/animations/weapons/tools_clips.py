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


# --- arms clear of the body (12-02) ------------------------------------------------
# The rig's parts as boxes; an arm box sunk into the torso or head reads as
# the arm passing through the body. check_clips.py measures whole clips with
# these; hold_clear/support_clear pick the elbow that keeps an arm out.
ARM_PARTS = ("UpperArm", "LowerArm", "Hand")
BODY_PARTS = ("UpperTorso", "LowerTorso", "Head")


def part_box(parts, name, elbow_end=False):
    """(centre, axes, half sizes) of a part's box; with elbow_end, only the
    lower part of an upper arm (its top meets the torso at the shoulder joint)."""
    R, p = parts[name]
    half = [v / 2 for v in common.RIG["parts"][name]["size"]]
    axes = [[R[0][i], R[1][i], R[2][i]] for i in range(3)]
    if elbow_end:
        keep = 0.62 * half[1]
        p = [p[i] - (half[1] - keep) * axes[1][i] for i in range(3)]
        half = [half[0], keep, half[2]]
    return p, axes, half


def box_depth(a, b):
    """How far two boxes overlap along their least-overlapping axis (0 when apart)."""
    pa, ax_a, ha = a
    pb, ax_b, hb = b
    d = [pb[i] - pa[i] for i in range(3)]
    best = None
    for n in ax_a + ax_b + [_cross(u, v) for u in ax_a for v in ax_b]:
        ln = dot(n, n) ** 0.5
        if ln < 1e-6:
            continue
        n = [v / ln for v in n]
        ra = sum(ha[i] * abs(dot(ax_a[i], n)) for i in range(3))
        rb = sum(hb[i] * abs(dot(ax_b[i], n)) for i in range(3))
        over = ra + rb - abs(dot(d, n))
        if over <= 0:
            return 0.0
        best = over if best is None else min(best, over)
    return best or 0.0


def arm_sunk(parts, sides=("Right", "Left")):
    """(deepest overlap, "arm part/body part") of the arms into the torso and head."""
    worst = (0.0, "")
    for side in sides:
        for a in ARM_PARTS:
            for b in BODY_PARTS:
                trim = a == "UpperArm" and b == "UpperTorso"
                dpt = box_depth(part_box(parts, side + a, trim), part_box(parts, b))
                if dpt > worst[0]:
                    worst = (dpt, side + a + "/" + b)
    return worst


# elbow seeds: (raise, out, bend, twist); the twist swings the elbow round the shoulder-wrist line
CLEAR_SEEDS = [(r, o, 90.0, t) for r in (30.0, 100.0, 160.0) for o in (10.0, 70.0) for t in (-60.0, 0.0, 60.0)]


def _pick_arm(side, pelvis, chest, g, key, solve, most, extra=None):
    """Try the arm from the last shape and from CLEAR_SEEDS (one quick solve
    each); keep the one that reaches, then has the wrist within `most`, then
    sits clearest of the body; then solve it properly from that shape."""
    best = None
    base = lean(pelvis, chest)
    for seed in [tuple(g[key])] + CLEAR_SEEDS:
        before = len(common.ARM_MISSES)
        entries, shape = solve(seed, True)
        miss = max(common.ARM_MISSES[before:] or [0.0])
        del common.ARM_MISSES[before:]
        pose = merge(base, extra or {}, entries)
        wb = wrist_bend(pose, side)
        sunk = arm_sunk(fk(pose), (side,))[0]
        score = 200.0 * max(0.0, miss - 0.02) + max(0.0, wb - most) + 80.0 * sunk
        if best is None or score < best[0]:
            best = (score, shape)
        if seed == tuple(g[key]) and score == 0.0:
            break
    entries, shape = solve(best[1], False)
    g[key] = shape
    return entries


def hold_clear(side, pelvis, chest, grip, forward, up, g, key, most=WRIST_MOST, extra=None):
    """hold() with the elbow chosen to keep the arm out of the body."""
    def solve(seed, quick):
        if quick:
            return common.hold(side, pelvis, chest, grip, forward, up, seed, rounds=2)
        return hold(side, pelvis, chest, grip, forward, up, seed, most=most)
    return _pick_arm(side, pelvis, chest, g, key, solve, most, extra)


def support_clear(side, pelvis, chest, point, g, key, palm, along, extra=None):
    """support() with the elbow chosen to keep the arm out of the body."""
    def solve(seed, quick):
        if quick:
            return common.support(side, pelvis, chest, point, seed, palm=palm, along=along)
        return support(side, pelvis, chest, point, seed, palm=palm, along=along)
    return _pick_arm(side, pelvis, chest, g, key, solve, WRIST_MOST, extra)


def reach_clear(side, pelvis, chest, wrist, g, key, extra=None):
    """reach() with the elbow chosen to keep the arm out of the body."""
    return _pick_arm(side, pelvis, chest, g, key, lambda s, q: reach(side, pelvis, chest, wrist, s), 180.0, extra)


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
PAN_HANDOVER = 0.3  # the pan passes to the left hand (the right lets go of its rim)
REVEAL_WRIST = (1.8, 1.65, -0.9)  # up and out to the right, outside the shoulder line, ahead of the face


def pan_find():
    from common import _transpose, _mul
    g = pan_g()
    for _ in range(2):
        level = pan_hold(PAN_MIDDLE, UP, FWD, PAN_PELVIS, PAN_CHEST, (-12.0, 0.0, 0.0), g)
    # the pan stops dead, the head drops to look: something glints
    still_p = (-8.0, 0.0, 0.0, 0.0, -0.95, -0.02)
    still = pan_hold(vadd(PAN_MIDDLE, (0.0, 0.04, 0.06)), UP, FWD, still_p, (-12.0, 0.0, 0.0), (-30.0, 0.0, 0.0), g)
    # from here the left hand has the pan on its own, held level by the far rim
    Rl, pl = grip_frame(fk(still), "Left")
    Rp, pp = grip_frame(fk(still), "Right")
    Rlt = _transpose(Rl)
    off_R = _mul(Rlt, Rp)
    off_p = _apply(Rlt, vsub(pp, pl))
    pan_in_left = offset_from(still, "Left", Rp, pp)

    def holding(mid, pelvis, chest, hd, right, legs_=None):
        """The pan level with its middle at `mid`, in the left hand alone; `right` the right arm."""
        p_pan = vadd(mid, (0.72, 0.0, 0.0))  # the pan's grip point is its right rim
        R_l = _transpose(off_R)  # level pan: the left grip = pan * off^-1
        p_l = vsub(p_pan, _apply(R_l, off_p))
        fwd = _apply(R_l, (0.0, 0.0, -1.0))
        up = _apply(R_l, (0.0, 1.0, 0.0))
        left = hold_clear("Left", pelvis, chest, p_l, fwd, up, g, "l")
        return merge(kneel(pelvis, g["legs"]), lean(pelvis, chest), right, left, head(*hd))

    def free_right(pelvis, chest, wrist):
        return reach_clear("Right", pelvis, chest, wrist, g, "r")

    mid = vadd(PAN_MIDDLE, (0.0, 0.04, 0.06))
    # leaned in over it, the right hand hovering above the dish
    look_p = (-12.0, 0.0, 0.0, 0.0, -0.96, -0.06)
    look_c = (-26.0, 4.0, 0.0)
    look = holding(mid, look_p, look_c, (-22.0, 6.0, 0.0), free_right(look_p, look_c, vadd(mid, (0.05, 0.5, 0.0))))
    pluck = holding(mid, look_p, look_c, (-24.0, 6.0, 0.0), free_right(look_p, look_c, vadd(mid, (0.0, 0.22, -0.05))))
    # the pan lowered onto the raised left knee; the nugget held out at arm's length to look at
    knee_mid = (-0.6, -1.52, -1.3)
    up_p = (-2.0, -6.0, 0.0, 0.0, -0.93, 0.04)
    up_c = (-4.0, -8.0, 0.0)
    study = holding(knee_mid, up_p, up_c, (-4.0, -16.0, 0.0), free_right(up_p, up_c, (0.9, 0.2, -1.45)))
    # the anticipation: drawn in low to the chest, the chin down
    draw_c = (-10.0, -4.0, 0.0)
    draw = holding(knee_mid, up_p, draw_c, (-14.0, -8.0, 0.0), free_right(up_p, draw_c, (0.75, -0.45, -1.05)))
    # the reveal: chin up, chest open, the right arm up and out to the side
    rev_p = (2.0, -6.0, 0.0, 0.0, -0.88, 0.0)
    rev_c = (2.0, -8.0, 6.0)  # upright, tipped left to lift the right shoulder
    reveal = holding(knee_mid, rev_p, rev_c, (22.0, -18.0, 0.0), free_right(rev_p, rev_c, REVEAL_WRIST))
    keys = [
        K(0.0, level, CUBIC, OUT_),
        K(0.16, still, CUBIC, OUT_),  # stops dead, the head drops to look
        K(PAN_HANDOVER, still, CUBIC, INOUT),
        K(0.52, look, CUBIC, INOUT),  # leaned in, the hand hovering
        K(0.58, look, CUBIC, IN),
        K(PAN_PLUCK, pluck, LINEAR, IN),  # plucked
        K(0.82, pluck, CUBIC, INOUT),
        K(1.08, study, CUBIC, INOUT),  # held out to look at
        K(1.22, study, CUBIC, INOUT),
        K(1.32, draw, CUBIC, IN),  # drawn in: the anticipation
        K(PAN_RAISE, reveal, LINEAR, IN),  # held up high
        K(2.8, reveal, CUBIC, INOUT),
    ]
    return keys, pan_in_left, tip_at(pluck, (0.0, 0.0, -0.1)), tip_at(reveal, (0.0, 0.0, -0.1))


if wanted("PanFind"):
    _FIND_KEYS, _PAN_IN_LEFT, _PLUCK_AT, _SHINE_AT = pan_find()
    clip("PanFind", _FIND_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Pan find",
         desc="The pan stops dead and the head drops to look; leaned in, the pan passed to the left hand, a nugget "
              "plucked out with the right in one quick pinch and held out at arm's length to study; the pan lowered "
              "onto the raised knee, a short draw in, then the nugget held up high, the arm up and out to the side, "
              "chin up, and held.",
         props=[("goldpan", [(0.0, "R"), (PAN_HANDOVER, _PAN_IN_LEFT)]), ("nugget", [(0.0, "hide"), (PAN_PLUCK, "R")])],
         events=[(PAN_PLUCK, "hit", _PLUCK_AT), (PAN_RAISE, "hit", _SHINE_AT)],
         lua="foundAt = %.2f, shineAt = %.2f (the nugget is in the right hand from foundAt)" % (PAN_PLUCK, PAN_RAISE))


# --- pick -----------------------------------------------------------------------------------
# Right hand at the end of the handle, the left further up it. The head's
# lower spike (grip (0, -0.9, -1.75)) is the one that bites. Feet set wide;
# the big swings go up on the toes at the top and crash down into a deep
# squat at the bite.
PICK_LEFT = 0.75
PICK_SPIKE = (0.0, -0.9, -1.75)
PICK_FEET = ((0.82, 0.4), (-0.72, -0.55))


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


def pick_g():
    return {"legs": g_legs(), "r": (150.0, 10.0, 60.0, 0.0), "l": (150.0, -10.0, 60.0, 0.0)}


# The pilot swing line (12-02): sharp and weighty, not bouncy. The pick is
# held like a sledge, the right hand slid up the handle near the head and the
# left on the handle's end. A slow load with the head of the pick behind the
# right shoulder and the chest turned away, a strike of a tenth of a second
# down a diagonal across the body into the ground front-left with the torso
# turning through, the finish held, then a smooth recovery. Feet wide and flat.
SLID = 0.85  # how far the right hand sits up the handle from the pick's own grip
PICK_SLID = "R@0,0,%.2f,0,0,0" % SLID
SLID_SPIKE = (0.0, -0.9, -1.75 + SLID)
SLID_LEFT = -0.62  # the left hand near the end, behind the right along the handle
SWING_FEET = ((0.95, 0.45), (-0.88, -0.7))


def swing_plane(theta, turn=28.0, tilt=35.0):
    """The handle's direction and the head's +Y in the swing plane: a plane
    through the front-left strike (turned `turn` degrees left of ahead) whose
    top leans `tilt` degrees over to the right shoulder. theta 0 points level
    at the strike, 90 up the plane, past 120 back over the right shoulder."""
    t, y, k = math.radians(theta), math.radians(turn), math.radians(tilt)
    e1 = (-math.sin(y), 0.0, -math.cos(y))
    r = (math.cos(y), 0.0, -math.sin(y))
    e2 = (math.sin(k) * r[0], math.cos(k), math.sin(k) * r[2])
    f = tuple(math.cos(t) * e1[i] + math.sin(t) * e2[i] for i in range(3))
    up = tuple(-math.sin(t) * e1[i] + math.cos(t) * e2[i] for i in range(3))
    return f, up


def plane_aim(f):
    """A handle direction `f` (root space) with the head's +Y turned into the swing plane."""
    e1, _ = swing_plane(0.0)
    e2, _ = swing_plane(90.0)
    n = _cross(e1, e2)
    f = _unit(f)
    return f, _unit(_cross(n, f))


def swing_pose(grip, aim, pelvis, chest, hd, g, feet_=SWING_FEET, left_at=SLID_LEFT):
    """Both hands on the pick (or a tool held the same way), the right grip on
    `grip`, the handle at `aim` (theta in the swing plane, or a direction),
    the arms kept out of the body."""
    f, up = swing_plane(aim) if isinstance(aim, (int, float)) else plane_aim(aim)
    pelvis = settle(pelvis, *feet_)
    right = hold_clear("Right", pelvis, chest, grip, f, up, g, "r")
    fh = held_fwd(pelvis, chest, right)
    gp = grip_frame(fk(merge(lean(pelvis, chest), right)), "Right")[1]
    left = support_clear("Left", pelvis, chest, vadd(gp, vscale(fh, left_at)), g, "l", palm=up, along=fh)
    return merge(feet(pelvis, g["legs"], *feet_, turn=-10.0), lean(pelvis, chest), right, left, head(*hd))


def spike_grip(spike, theta):
    """The right grip that puts the pick's lower spike on `spike` at `theta`."""
    from common import frame_from
    f, up = swing_plane(theta)
    return vsub(spike, _apply(frame_from(f, up), SLID_SPIKE))


def swing_poses(g, deep=0.0):
    """rise / load / creep / drive / hit / pull; `deep` (0..1) loads lower and turns further."""
    d = deep
    p = {}
    for _ in range(2):  # twice: the first warms the guesses
        # shouldered: the head of the pick resting up behind the right shoulder
        p["rise"] = swing_pose((0.9, 0.4, -0.35), (0.3, 0.75, 0.6), (0.0, -8.0, 0.0, 0.05, -0.45, 0.04),
                               (-2.0, -10.0, 0.0), (0.0, 10.0, 0.0), g)
    # the right hand by the ear, the left hand's end in front of the right chest, the head of the pick behind
    # the right ear; the chest turned away and the weight sunk onto the right leg
    p["load"] = swing_pose((0.95, 0.72 - 0.1 * d, 0.1), (0.35, 0.5, 0.8),
                           (2.0, -18.0 - 6.0 * d, 0.0, 0.12 + 0.04 * d, -0.6 - 0.18 * d, 0.08),
                           (2.0, -24.0 - 8.0 * d, 0.0), (-4.0, 26.0 + 8.0 * d, 0.0), g)
    p["creep"] = swing_pose((0.98, 0.75 - 0.1 * d, 0.16), (0.35, 0.45, 0.82),
                            (2.0, -19.0 - 6.0 * d, 0.0, 0.13 + 0.04 * d, -0.62 - 0.18 * d, 0.08),
                            (2.0, -27.0 - 8.0 * d, 0.0), (-4.0, 28.0 + 8.0 * d, 0.0), g)
    # coming over: the arms out in front of the face, the head of the pick high
    p["drive"] = swing_pose((0.35, 0.75, -1.45), (-0.2, 0.75, -0.6), (-2.0, 4.0, 0.0, 0.0, -0.66 - 0.1 * d, 0.0),
                            (-6.0, 4.0, 0.0), (0.0, 6.0, 0.0), g)
    p["hit"] = swing_pose(spike_grip((-0.55 - 0.1 * d, GROUND + 0.65 - 0.25 * d, -2.3), -32.0 - 6.0 * d),
                          -32.0 - 6.0 * d, (-8.0, 16.0 + 4.0 * d, 0.0, -0.1, -0.78 - 0.14 * d, -0.04),
                          (-18.0 - 4.0 * d, 12.0 + 4.0 * d, 0.0), (10.0, -4.0, 0.0), g)
    p["pull"] = swing_pose((0.05, -0.55, -1.9), (-0.35, -0.25, -0.9), (-4.0, 8.0, 0.0, -0.04, -0.62, 0.0),
                           (-10.0, 6.0, 0.0), (4.0, 0.0, 0.0), g)
    return p


PICK_SECONDS = 1.6
PICK_HIT = 0.6


def pick_swing():
    p = swing_poses(pick_g())
    keys = [
        K(0.0, p["rise"], CUBIC, INOUT),
        K(0.42, p["load"], LINEAR, IN),  # loaded slowly: the head behind the right shoulder, the chest turned away
        K(0.5, p["creep"], CUBIC, IN),  # the last of the load, then it goes
        K(0.55, p["drive"], LINEAR, IN),
        K(PICK_HIT, p["hit"], LINEAR, IN),  # down the diagonal into the rock, the torso turned through
        K(0.82, p["hit"], CUBIC, INOUT),  # held
        K(1.08, p["pull"], CUBIC, INOUT),  # pulled out
        K(PICK_SECONDS, p["rise"], CUBIC, INOUT),
    ]
    return keys, tip_at(p["hit"], SLID_SPIKE)


if wanted("PickSwing"):
    _PICK_KEYS, _PICK_HIT_AT = pick_swing()
    clip("PickSwing", _PICK_KEYS, loop=True, priority=ACTION, only=None, group="Tools", label="Pick swing",
         desc="Feet wide and flat, held like a sledge (the right hand up near the head): loaded slowly with the head "
              "of the pick behind the right shoulder and the chest turned away, then driven down a diagonal across "
              "the body into the rock front-left in a tenth of a second, the torso turning through; the finish held, "
              "pulled out and raised again.",
         props=[("pick", [(0.0, PICK_SLID)])],
         events=[(PICK_HIT, "hit", _PICK_HIT_AT), (0.5, "swing", ("pick", PICK_HIT))],
         lua="hitAt = %.2f (strikes front-left, about knee height)" % PICK_HIT)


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
    p = swing_poses(g)
    big = swing_poses(g, deep=1.0)
    keys = [
        K(0.0, p["rise"], CUBIC, INOUT),
        K(0.72, big["load"], LINEAR, IN),  # the long load: lower, the chest turned right away
        K(0.88, big["creep"], CUBIC, IN),
        K(0.94, p["drive"], LINEAR, IN),
        K(POWER_CRACK, p["hit"], LINEAR, IN),  # first strike: the rock cracks
        K(1.18, p["hit"], CUBIC, INOUT),  # held
        K(1.42, big["load"], LINEAR, IN),  # straight back up over the shoulder
        K(1.48, big["creep"], CUBIC, IN),
        K(1.54, big["drive"], LINEAR, IN),
        K(POWER_BREAK, big["hit"], LINEAR, IN),  # the finisher, from the deepest stance: it breaks
        K(1.85, big["hit"], CUBIC, INOUT),  # held
        K(2.3, big["pull"], CUBIC, INOUT),  # pulled out
        K(POWER_SECONDS, p["rise"], CUBIC, INOUT),
    ]
    return keys, tip_at(p["hit"], SLID_SPIKE), tip_at(big["hit"], SLID_SPIKE)


if wanted("PickPowerSwing"):
    _POWER_KEYS, _CRACK_AT, _BREAK_AT = pick_power_swing()
    clip("PickPowerSwing", _POWER_KEYS, loop=False, priority=ACTION, only=None, group="Tools",
         label="Pick power swing",
         desc="The finisher, PickSwing's line made bigger: a long load from a lower stance with the chest turned right "
              "away, a first strike down the diagonal that cracks the rock, held; straight back up over the shoulder "
              "and the second strike from the deepest stance breaks it, held; pulled out and raised (PickSwing's "
              "start pose).",
         props=[("pick", [(0.0, PICK_SLID)])],
         events=[(0.88, "swing", ("pick", POWER_CRACK)), (POWER_CRACK, "hit", _CRACK_AT),
                 (1.48, "swing", ("pick", POWER_BREAK)), (POWER_BREAK, "hit", _BREAK_AT)],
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


def shovel(grip, fwd, pelvis, chest, hd, g, lg, up=None, left_at=None):
    """Both hands on the shovel, held the digger's way (12-02): the left hand
    on the T-handle, the right slid down the shaft (the prop rides SHOVEL_SLID
    in the right hand). `grip` is the right hand's grip, `fwd` the shaft from
    the handle toward the blade; the elbows are picked to keep the arms out
    of the body."""
    fwd = _unit(fwd)
    up = _unit(_cross_up(fwd) if up is None else up)
    right = hold_clear("Right", pelvis, chest, grip, fwd, up, g, "r")
    Rg, gp = grip_frame(fk(merge(lean(pelvis, chest), right)), "Right")
    f = _apply(Rg, (0.0, 0.0, -1.0))
    bar = _apply(Rg, (1.0, 0.0, 0.0))  # the T's crossbar
    at = vadd(gp, vscale(f, SPADE_LEFT if left_at is None else left_at))
    best = None
    for along in (bar, vscale(bar, -1.0)):  # the left fist round the crossbar, either way
        gl = dict(g)
        left = support_clear("Left", pelvis, chest, at, gl, "l", palm=f, along=along)
        sunk_ = arm_sunk(fk(merge(lg, lean(pelvis, chest), right, left)), ("Left",))[0]
        if best is None or sunk_ < best[0]:
            best = (sunk_, left, gl["l"])
    g["l"] = best[2]
    return merge(lg, lean(pelvis, chest), right, best[1], head(*hd))


SLIDE = 0.6  # the right hand this far down the shaft from the T-handle's end (the prop's grip)
SHOVEL_SLID = "R@0,0,%.2f,0,0,0" % SLIDE
SPADE_TIP = SHOVEL_TIP - SLIDE  # right grip to the blade's point
SPADE_LEFT = -(SLIDE + 0.4)  # the left fist round the T's crossbar, back along the shaft from the right
SPADE_POINT = (0.0, 0.0, -SPADE_TIP)  # the blade's point in the right grip's space


def spade_tip(tip, fwd):
    """(grip, fwd) of the shovel with its point at `tip`."""
    fwd = _unit(fwd)
    return vsub(tip, vscale(fwd, SPADE_TIP)), fwd


def spade_handle(handle, tip):
    """(grip, fwd) of the shovel with the left hand's T-handle at `handle` and the point toward `tip`."""
    fwd = _unit(vsub(tip, handle))
    return vadd(handle, vscale(fwd, -SPADE_LEFT)), fwd


SET_TIP = (0.1, GROUND, -2.1)
SET_FWD = _unit((0.0, -0.95, -0.31))


def sunk(depth, fwd=SET_FWD):
    """The set blade driven `depth` studs down along its shaft: (grip, fwd, tread)."""
    tip = vadd(SET_TIP, vscale(fwd, depth / -fwd[1]))
    grip, fwd = spade_tip(tip, fwd)
    return grip, fwd, vsub(tip, vscale(fwd, TREAD))


def levered(angle, depth=0.45):
    """The sunk blade levered back: the shaft turned about where it meets the
    ground, `angle` degrees off the upright (the handle comes back and down)."""
    a = math.radians(angle)
    f = (0.0, -math.cos(a), -math.sin(a))
    return vsub(SET_TIP, vscale(f, SPADE_TIP - depth)), f


def on_tread(tread):
    """The right boot standing on the blade's top edge."""
    return (tread[0] + 0.14, tread[2], 0.0, tread[1] - GROUND + 0.03)


DIG_FEET = ((0.66, -0.05), (-0.62, 0.3))  # one wide stance for the whole dig: the feet never shuffle
SCOOP_FEET = DIG_FEET


def dig_set(g):
    grip, f, _ = sunk(0.0)
    pel = settle((-10.0, 28.0, 0.0, 0.0, -0.42, 0.08), *DIG_FEET)  # side-on to the blade, the right shoulder forward
    return shovel(grip, f, pel, (-12.0, 14.0, 0.0), (-6.0, -30.0, 0.0), g, feet(pel, g["legs"], *DIG_FEET))


def dig_scoop(g, deep=0.0):
    """Sunk low, the full blade pulled up out of the ground ahead, the T-handle
    by the left thigh: ShovelToss starts here."""
    pel = settle((-16.0, 4.0, 0.0, -0.04, -0.7 - 0.1 * deep, 0.12), *SCOOP_FEET)
    grip, f = spade_handle((-0.5, -1.1 - 0.1 * deep, -1.0), (0.15, GROUND + 0.4, -2.85))
    return shovel(grip, f, pel, (-16.0, 6.0, 0.0), (8.0, -4.0, 0.0), g, feet(pel, g["legs"], *SCOOP_FEET))


def dig_down(g):
    """Back down to set the blade again: the set, the blade still clear of the ground."""
    grip, f = spade_tip(vadd(SET_TIP, (0.0, 0.35, -0.05)), SET_FWD)
    pel = settle((-10.0, 20.0, 0.0, 0.0, -0.4, 0.06), *DIG_FEET)
    return shovel(grip, f, pel, (-12.0, 10.0, 0.0), (-8.0, -24.0, 0.0), g, feet(pel, g["legs"], *DIG_FEET))


def dig_load(g, deep=0.0):
    """The anticipation of the throw: lower still, the loaded blade drawn down to the left."""
    pel = settle((-14.0, 10.0 + 6.0 * deep, 0.0, -0.08, -0.78 - 0.1 * deep, 0.1), *SCOOP_FEET)
    grip, f = spade_handle((-0.75, -1.1 - 0.08 * deep, -0.7), (-1.05 - 0.2 * deep, GROUND + 0.5, -2.6))
    return shovel(grip, f, pel, (-14.0, 12.0 + 6.0 * deep, 0.0), (6.0, -8.0, 0.0), g,
                  feet(pel, g["legs"], *SCOOP_FEET))


def dig_sweep(g, deep=0.0):
    """Mid-throw: the blade swept up across the front to the right."""
    pel = settle((-4.0, -6.0 - 4.0 * deep, 0.0, 0.04, -0.62 - 0.08 * deep, 0.06), *SCOOP_FEET)
    grip, f = spade_handle((0.0, -0.7, -1.4), (1.9, 0.0, -2.0))
    return shovel(grip, f, pel, (-6.0, -10.0 - 4.0 * deep, 0.0), (4.0, -10.0, 0.0), g,
                  feet(pel, g["legs"], *SCOOP_FEET))


def dig_dump(g, deep=0.0):
    """The throw's finish: the right hand by the ear, the blade up over and
    behind the right shoulder on a diagonal, the T-handle across the front of
    the chest, the torso turned right round after it; feet flat."""
    pel = settle((2.0, -18.0 - 6.0 * deep, 0.0, 0.12 + 0.04 * deep, -0.55 - 0.1 * deep, 0.08), *SCOOP_FEET)
    return shovel((0.95, 0.72 - 0.06 * deep, 0.1), (0.35, 0.5, 0.8), pel, (2.0, -24.0 - 8.0 * deep, 0.0),
                  (-6.0, 26.0 + 8.0 * deep, 0.0), g, feet(pel, g["legs"], *SCOOP_FEET))


SHOVEL_SECONDS = 2.3
SHOVEL_STAMP = 0.44
SHOVEL_SCOOP = 1.08
SHOVEL_DUMP = 1.42


def shovel_dig():
    g = shovel_g()
    dig_set(g)
    start = dig_set(g)
    R, L = DIG_FEET
    grip0, f0, tread0 = sunk(0.0)
    # the right knee drawn up over the blade, the weight on the left foot
    p = settle((-8.0, 26.0, 0.0, -0.08, -0.3, 0.02), (0.32, -1.45, 0.0, 0.95), L)
    lift = shovel(grip0, f0, p, (-12.0, 14.0, 0.0), (-10.0, -30.0, 0.0), g,
                  feet(p, g["legs"], (0.32, -1.45, 0.0, 0.95), L))
    # STOMP: the boot drives the blade in, the whole weight dropped onto it
    grip1, f1, tread1 = sunk(0.45)
    p = settle((-14.0, 22.0, 0.0, 0.06, -0.62, -0.42), on_tread(tread1), L)
    drive = shovel(grip1, f1, p, (-18.0, 12.0, 0.0), (-14.0, -28.0, 0.0), g, feet(p, g["legs"], on_tread(tread1), L))
    # off the tread, the handle hauled back and down, sat back against it
    grip, f = levered(22.0)
    p = settle((-2.0, 24.0, 0.0, 0.0, -0.55, 0.16), R, L)
    lever = shovel(grip, f, p, (-6.0, 12.0, 0.0), (-6.0, -28.0, 0.0), g, feet(p, g["legs"], R, L))
    # stepping off the tread: the boot lifted clear on its way back
    grip, f = levered(10.0)
    off_foot = (0.5, -0.95, 0.0, 0.4)
    p = settle((-8.0, 24.0, 0.0, 0.0, -0.5, 0.04), off_foot, L)
    off = shovel(grip, f, p, (-12.0, 12.0, 0.0), (-10.0, -28.0, 0.0), g, feet(p, g["legs"], off_foot, L))
    scoop = dig_scoop(g)
    load = dig_load(g)
    sweep = dig_sweep(g)
    dump = dig_dump(g)
    # back down to set the blade again
    down = dig_down(g)
    keys = [
        K(0.0, start, CUBIC, INOUT),
        K(0.32, lift, CUBIC, IN),  # the knee drawn up over the blade
        K(SHOVEL_STAMP, drive, LINEAR, IN),  # STOMP: it bites
        K(0.62, drive, CUBIC, INOUT),  # held
        K(0.72, off, CUBIC, INOUT),  # stepped off
        K(0.86, lever, CUBIC, INOUT),  # levered back
        K(SHOVEL_SCOOP, scoop, CUBIC, INOUT),  # pulled up full
        K(1.32, load, CUBIC, IN),  # drawn down to the left: the anticipation
        K(1.37, sweep, LINEAR, IN),
        K(SHOVEL_DUMP, dump, LINEAR, IN),  # thrown over the right shoulder
        K(1.64, dump, CUBIC, INOUT),  # held
        K(1.98, down, CUBIC, INOUT),
        K(SHOVEL_SECONDS, start, CUBIC, INOUT),
    ]
    return keys, tip_at(drive, SPADE_POINT), tip_at(dump, (0.0, 0.2, -SPADE_TIP + 0.4))


if wanted("ShovelDig"):
    _DIG_KEYS, _BITE_AT, _DUMP_AT = shovel_dig()
    clip("ShovelDig", _DIG_KEYS, loop=True, priority=ACTION, only=None, group="Tools", label="Shovel dig",
         desc="Held the digger's way (left hand on the T-handle, right down the shaft): the right knee drawn up and "
              "the boot stomped onto the tread, the weight dropped on it and held; levered back, pulled up full and "
              "drawn down low to the left, then thrown up a diagonal over the right shoulder with the torso turning "
              "right round after it, feet flat; the finish held, then down to set the blade again.",
         props=[("shovel", [(0.0, SHOVEL_SLID), (1.0, "hide"), (SHOVEL_DUMP, SHOVEL_SLID)]),
                ("shovel_dirt", [(0.0, "hide"), (1.0, SHOVEL_SLID), (SHOVEL_DUMP, "hide")])],
         events=[(SHOVEL_STAMP, "hit", _BITE_AT), (1.32, "swing", ("shovel_dirt", SHOVEL_DUMP)),
                 (SHOVEL_DUMP, "hit", _DUMP_AT)],
         lua="biteAt = %.2f, dumpAt = %.2f (dirt flies back over the right shoulder)" % (SHOVEL_STAMP, SHOVEL_DUMP))


TOSS_SECONDS = 2.1
TOSS_RELEASE = 0.78


def shovel_toss():
    g = shovel_g()
    dig_scoop(g)
    start = dig_scoop(g)
    load = dig_load(g, deep=1.0)
    sweep = dig_sweep(g, deep=1.0)
    release = dig_dump(g, deep=1.0)
    R, L = DIG_FEET
    down = dig_down(g)
    end = dig_set(g)
    keys = [
        K(0.0, start, CUBIC, INOUT),
        K(0.64, load, CUBIC, IN),  # the long draw down to the left, sinking lower
        K(0.71, sweep, LINEAR, IN),
        K(TOSS_RELEASE, release, LINEAR, IN),  # thrown over the right shoulder: the dirt flies
        K(1.02, release, CUBIC, INOUT),  # held
        K(1.5, down, CUBIC, INOUT),
        K(TOSS_SECONDS, end, CUBIC, INOUT),  # blade set for the next dig
    ]
    return keys, tip_at(release, (0.0, 0.2, -SPADE_TIP + 0.4))


if wanted("ShovelToss"):
    _TOSS_KEYS, _TOSS_AT = shovel_toss()
    clip("ShovelToss", _TOSS_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Shovel toss",
         desc="Starting low with a full blade (ShovelDig's scoop): a long draw down to the left, sinking lower, then "
              "the dirt thrown up a diagonal over the right shoulder in one stroke with the torso turning right round, "
              "feet flat; the finish held, then back down with the blade set for the next dig.",
         props=[("shovel_dirt", [(0.0, SHOVEL_SLID), (TOSS_RELEASE, "hide")]),
                ("shovel", [(0.0, "hide"), (TOSS_RELEASE, SHOVEL_SLID)])],
         events=[(0.64, "swing", ("shovel_dirt", TOSS_RELEASE)), (TOSS_RELEASE, "hit", _TOSS_AT)],
         lua="tossAt = %.2f (dirt flies back over the right shoulder); starts from ShovelDig's scoop (t %.2f)"
             % (TOSS_RELEASE, SHOVEL_SCOOP))


FIND_SECONDS = 3.1
FIND_CLANK = 0.34
FIND_GRAB = 1.62
FIND_REVEAL = 2.36
DROP_AT = 0.96  # tossed aside
SHOVEL_DROPPED = "ground:1.6,%.3f,-0.35,-40" % (GROUND + 0.08)
FIND_FEET = ((0.5, 0.62), (-0.62, -0.8))  # the left foot ahead, where it stays for the kneel
FIND_KNEEL = (2.0, 0.0, 0.0, 0.0, -0.92, 0.04)


def knee_top(pelvis, g):
    """Where the left hand rests on the raised left knee."""
    parts = fk(merge(lean(pelvis, (0.0, 0.0, 0.0)), kneel(pelvis, g)))
    R, p = parts["LeftLowerLeg"]
    return vadd(vadd(p, _apply(R, (0.0, 0.65, 0.0))), (-0.12, 0.38, 0.02))


def shovel_find():
    g = shovel_g()
    g["legs_k"] = kneel_g()
    R, L = FIND_FEET

    def standing(grip, f, pelvis, chest, hd):
        p = settle(pelvis, R, L)
        return shovel(grip, f, p, chest, hd, g, feet(p, g["legs"], R, L))

    grip, f, _ = sunk(0.0)
    standing(grip, f, (-10.0, 20.0, 0.0, 0.0, -0.42, 0.08), (-12.0, 10.0, 0.0), (-6.0, -24.0, 0.0))
    start = standing(grip, f, (-10.0, 20.0, 0.0, 0.0, -0.42, 0.08), (-12.0, 10.0, 0.0), (-6.0, -24.0, 0.0))
    # hoisted to jab: the blade lifted clear, the knees bent under it
    grip, f = spade_tip(vadd(SET_TIP, (0.0, 0.6, -0.15)), SET_FWD)
    raise_ = standing(grip, f, (-4.0, 18.0, 0.0, 0.0, -0.34, 0.06), (-6.0, 10.0, 0.0), (-8.0, -22.0, 0.0))
    # CLANK: driven down and stopped dead
    grip, f, _ = sunk(0.05)
    clank = standing(grip, f, (-12.0, 18.0, 0.0, 0.0, -0.55, -0.04), (-8.0, 10.0, 0.0), (-18.0, -22.0, 0.0))
    # bent over it: what was that?
    peer = standing(grip, f, (-14.0, 16.0, 0.0, 0.0, -0.62, 0.12), (-10.0, 8.0, 0.0), (-34.0, -20.0, 0.0))
    # tossed aside to the right, sinking toward the knee
    p = settle((-10.0, -6.0, 0.0, 0.0, -0.7, 0.06), R, L)
    toss_c = (-14.0, -14.0, 0.0)
    toss_r = hold_clear("Right", p, toss_c, (1.25, -1.35, -1.15), _unit((0.55, -0.35, -0.75)),
                        _unit(_cross_up(_unit((0.55, -0.35, -0.75)))), g, "r")
    toss_l = reach_clear("Left", p, toss_c, (-1.0, -1.25, -0.75), g, "l")
    toss = merge(feet(p, g["legs"], R, L), lean(p, toss_c), toss_r, toss_l, head(-20.0, 0.0, 0.0))

    kp = FIND_KNEEL
    knee = knee_top(kp, g["legs_k"])

    def kneeling(pelvis, chest, right_wrist, hd):
        right = reach_clear("Right", pelvis, chest, right_wrist, g, "r")
        left = reach_clear("Left", pelvis, chest, knee, g, "l")
        return merge(lean(pelvis, chest), kneel(pelvis, g["legs_k"]), right, left, head(*hd))

    # down on the right knee, the left hand on the raised knee, the right hand in the hole
    hole = (0.6, -2.45, -1.25)
    dig_p = (-2.0, -10.0, 0.0, 0.0, -0.95, 0.0)
    paw_in = kneeling(dig_p, (-26.0, -18.0, 0.0), hole, (-16.0, 4.0, 0.0))
    paw_out = kneeling(dig_p, (-20.0, -22.0, 0.0), (1.3, -2.1, -0.55), (-18.0, 4.0, 0.0))
    grab = kneeling(dig_p, (-28.0, -18.0, 0.0), vadd(hole, (0.0, -0.08, 0.0)), (-16.0, 4.0, 0.0))
    # brought up and held out at arm's length to look at
    look = kneeling(kp, (-4.0, -8.0, 0.0), (0.9, 0.1, -1.45), (-6.0, -16.0, 0.0))
    # the anticipation: drawn in low, the chin down
    draw = kneeling(kp, (-10.0, -4.0, 0.0), (0.75, -0.45, -1.05), (-14.0, -8.0, 0.0))
    # the reveal: chin up, chest open, the right arm up and out to the side
    reveal = kneeling((2.0, -6.0, 0.0, 0.0, -0.88, 0.0), (2.0, -8.0, 6.0), REVEAL_WRIST, (22.0, -18.0, 0.0))
    keys = [
        K(0.0, start, CUBIC, INOUT),
        K(0.24, raise_, CUBIC, IN),  # hoisted
        K(FIND_CLANK, clank, LINEAR, IN),  # CLANK: something solid
        K(0.56, clank, CUBIC, INOUT),  # stopped dead, held
        K(0.8, peer, CUBIC, INOUT),  # bent over it
        K(DROP_AT, toss, CUBIC, IN),  # tossed aside
        K(1.16, paw_in, CUBIC, INOUT),  # down on a knee, a hand in the hole
        K(1.34, paw_out, CUBIC, INOUT),  # a scoop of dirt aside
        K(1.52, paw_in, CUBIC, IN),
        K(FIND_GRAB, grab, CUBIC, OUT_),  # got it
        K(1.76, grab, CUBIC, INOUT),
        K(2.02, look, CUBIC, INOUT),  # held out to look at
        K(2.16, look, CUBIC, INOUT),
        K(2.27, draw, CUBIC, IN),  # drawn in: the anticipation
        K(FIND_REVEAL, reveal, LINEAR, IN),  # held up high
        K(FIND_SECONDS, reveal, CUBIC, INOUT),
    ]
    return keys, tip_at(clank, SPADE_POINT), tip_at(grab, (0.0, 0.0, -0.2))


if wanted("ShovelFind"):
    _SFIND_KEYS, _CLANK_AT, _GRAB_AT = shovel_find()
    clip("ShovelFind", _SFIND_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Shovel find",
         desc="Hoisted and jabbed down: CLANK, stopped dead and held; bent over it, the shovel tossed aside and down "
              "on the right knee, the left hand on the raised knee and the right hand in the hole: a scoop aside, a "
              "grab, held out at arm's length to look at, a short draw in, then held up high, the arm up and out to "
              "the side, chin up, and held.",
         props=[("shovel", [(0.0, SHOVEL_SLID), (DROP_AT, SHOVEL_DROPPED)]),
                ("relic", [(0.0, "hide"), (FIND_GRAB, "R")])],
         events=[(0.24, "swing", ("shovel", FIND_CLANK)), (FIND_CLANK, "hit", _CLANK_AT),
                 (FIND_GRAB, "hit", _GRAB_AT)],
         lua="clankAt = %.2f, foundAt = %.2f, revealAt = %.2f" % (FIND_CLANK, FIND_GRAB, FIND_REVEAL))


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
