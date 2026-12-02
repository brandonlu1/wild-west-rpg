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
from common import wrist_bend, grip_frame, _cross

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


# --- lasso ------------------------------------------------------------------------------
# The loop is spun flat over the head: the hand runs a small circle above the
# right side of the head and the loop (grip -Z pointing in across the circle)
# swings round with it. The coil hangs from the left hand at the chest.

LASSO_SPIN = 0.6
LASSO_CENTRE = (0.42, 2.02, -0.12)  # the circle the right wrist runs round
LASSO_RADIUS = 0.3
LASSO_CHEST = (5.0, 10.0, 0.0)  # a touch back, gun side round
LASSO_COIL = (-0.35, -0.05, -0.78)  # the coil's grip in front of the chest


def coil_hand(chest, g, pelvis=NEUTRAL):
    arm, g["l"] = hold("Left", pelvis, chest, LASSO_COIL, (0.35, -0.55, -0.75), (0.0, 0.3, -1.0), g["l"])
    return arm


# The loop rides on the hand turned a quarter turn (grip -Z up the forearm,
# the loop's centre along grip +Y), so it lies flat while the wrist stays
# nearly straight.
LASSO_MOUNT = "R@0,0,0,90,0,0"


def lasso_spin_pose(u, g, chest=LASSO_CHEST):
    th = 2 * math.pi * u
    wrist = vadd(LASSO_CENTRE, (LASSO_RADIUS * math.cos(th), 0.04 * math.sin(2 * th), LASSO_RADIUS * math.sin(th)))
    arm, g["r"] = reach("Right", NEUTRAL, chest, wrist, g["r"])
    pose = merge(lean(NEUTRAL, chest), arm)
    inward = (-math.cos(th + 0.6), -0.08, -math.sin(th + 0.6))  # the loop's centre, a little behind the hand's turn
    hand, _ = hand_limited(pose, "Right", UP, inward, most=55.0)
    look = 3.0 * math.sin(th)
    return merge(pose, hand, head(10.0 + look * 0.3, -10.0 + look, 0.0), coil_hand(chest, g))


def lasso_spin():
    g = {"r": (150.0, 30.0, 40.0, 0.0), "l": (60.0, -40.0, 90.0, 0.0)}
    lasso_spin_pose(0.0, g)  # warm the guesses so the first key matches the last
    return cyc(lambda u: lasso_spin_pose(u, g), LASSO_SPIN, 12)


clip("LassoSpin", lasso_spin(), loop=True, priority=ACTION2, only=UPPER, group="Tools", label="Lasso spin",
     desc="The loop spun flat over the head on a small, fast circle of the right wrist; the coil held at the chest "
          "in the left hand. Upper body, so it plays over walking.",
     props=[("lasso_loop", [(0.0, LASSO_MOUNT)]), ("lasso_coil", [(0.0, "L")])], base="AnimeIdle",
     lua='loop mount: CFrame.Angles(math.rad(90), 0, 0) on the right grip (the loop lies flat over the head)')


# The throw: one more half circle, the shoulders wind back, then the whole
# right side drives forward and the loop leaves the hand at the top of the
# cast, arm thrown out straight, held.
LASSO_THROW = 0.55
LASSO_RELEASE = 0.27


def lasso_throw():
    g = {"r": (150.0, 30.0, 40.0, 0.0), "l": (60.0, -40.0, 90.0, 0.0)}
    lasso_spin_pose(0.0, g)
    start = lasso_spin_pose(0.0, g)
    half = lasso_spin_pose(0.5, g, chest=(8.0, -18.0, 0.0))  # wound back: right shoulder back, loop behind
    wind = lasso_spin_pose(0.62, g, chest=(10.0, -24.0, 0.0))

    def cast(chest, wrist, fwd, hd):
        arm, g["r"] = reach("Right", NEUTRAL, chest, wrist, g["r"])
        pose = merge(lean(NEUTRAL, chest), arm)
        hand, _ = hand_limited(pose, "Right", fwd, UP)
        return merge(pose, hand, head(*hd), coil_hand(chest, g))

    # the cast swings the right shoulder through: the loop goes out high
    drive = cast((-4.0, -6.0, 0.0), (0.85, 1.75, -0.55), (0.0, 0.6, -1.0), (2.0, 6.0, 0.0))
    release = cast((-12.0, 18.0, 0.0), (0.78, 1.25, -1.45), (0.0, 0.35, -1.0), (8.0, -16.0, 0.0))
    follow = cast((-14.0, 22.0, 0.0), (0.72, 0.85, -1.55), (0.0, 0.0, -1.0), (8.0, -18.0, 0.0))
    settle = cast((-9.0, 16.0, 0.0), (0.72, 0.7, -1.45), (0.0, 0.0, -1.0), (5.0, -13.0, 0.0))
    return [
        K(0.0, start, LINEAR, IN),
        K(0.14, half, LINEAR, IN),  # the last half circle, winding back
        K(0.19, wind, CUBIC, IN),  # a beat of anticipation, shoulders round
        K(0.24, drive, LINEAR, IN),  # driving forward
        K(LASSO_RELEASE, release, CUBIC, OUT_),  # cast: the loop leaves the hand
        K(0.38, follow, CUBIC, INOUT),  # thrown out, held
        K(LASSO_THROW, settle, CUBIC, OUT_),
    ]


clip("LassoThrow", lasso_throw(), loop=False, priority=ACTION2, only=UPPER, group="Tools", label="Lasso throw",
     desc="One more half circle, the shoulders wind back, then the right side drives forward and the loop is cast at "
          "the top of the swing; the arm is thrown out straight and held. The loop leaves the hand at the release.",
     props=[("lasso_loop", [(0.0, LASSO_MOUNT), (LASSO_RELEASE, "hide")]), ("lasso_coil", [(0.0, "L")])],
     events=[(LASSO_RELEASE, "throw", "lasso_loop")], base="AnimeIdle",
     lua="releaseAt = %.2f" % LASSO_RELEASE)


# Hauling: heels dug in, sat back against the rope, hand over hand. The rope
# runs forward at waist height past the right hip (laid in root space).
LASSO_PULL = 0.8
ROPE_X, ROPE_Y = 0.06, 0.0


def lasso_pull_pose(u, g):
    th = 2 * math.pi * u
    rock = math.sin(th * 2)  # the body rocks back on each pull (two pulls a loop)
    pelvis = (13.0 + 3.0 * rock, -6.0, 0.0, 0.0, -0.3 - 0.05 * rock, 0.0)
    chest = (8.0 + 3.0 * rock, 2.0, 0.0)
    # the left heel dug in well ahead (leg nearly straight, toes up), the right
    # foot under the body, flat, knee bent, taking the weight
    lg = legs(pelvis, (0.6, 0.3, 0.0), (-0.42, -1.25, 32.0), -10.0, g["legs"])

    def on_rope(phase):
        # 0..0.5 holding and pulling in (far to near), 0.5..1 reaching out above it
        p = phase % 1.0
        if p < 0.5:
            s = smooth(0.0, 1.0, p / 0.5)
            z, lift = -0.92 + 0.5 * s, 0.0
        else:
            s = smooth(0.0, 1.0, (p - 0.5) / 0.5)
            z, lift = -0.42 - 0.5 * s, 0.2 * math.sin(math.pi * s)
        return (ROPE_X, ROPE_Y + lift, z)

    out = merge(lg, lean(pelvis, chest), head(-8.0, 14.0, 0.0))
    for side, phase in (("Right", u), ("Left", u + 0.5)):
        arm, g[side] = hold(side, pelvis, chest, on_rope(phase), (0.0, -0.15, -1.0), (0.0, 1.0, 0.0), g[side])
        out = merge(out, arm)
    return out


def lasso_pull():
    g = {"legs": g_legs(), "Right": (60.0, 0.0, 40.0, 0.0), "Left": (60.0, -20.0, 40.0, 0.0)}
    lasso_pull_pose(0.0, g)
    return cyc(lambda u: lasso_pull_pose(u, g), LASSO_PULL, 16)


clip("LassoPull", lasso_pull(), loop=True, priority=ACTION, only=None, group="Tools", label="Lasso pull",
     desc="Heels dug in and sat back against the rope, hauling it in hand over hand; the body rocks back on each pull.",
     props=[("rope_line", [(0.0, "ground:%.2f,%.2f,0.6,0" % (ROPE_X, ROPE_Y))])])


# --- gold pan -----------------------------------------------------------------------------
# Down on one knee at the water, leaned in over the pan, a rim in each hand.
# The pan's middle runs small circles (the swirl) with a wobble that follows
# them, and once a loop the far edge dips to wash the light gravel out.
PAN_SECONDS = 1.6
PAN_PELVIS = (-6.0, 0.0, 0.0, 0.0, -0.95, 0.0)
PAN_CHEST = (-16.0, 0.0, 0.0)
PAN_MIDDLE = (0.0, -1.62, -1.6)


def bump(u, at, width):
    d = min(abs(u - at), 1 - abs(u - at))
    return max(0.0, math.cos(math.pi * d / width)) ** 2 if d < width / 2 else 0.0


def pan_pose(u, g):
    th = 2 * math.pi * u
    wash = bump(u, 0.75, 0.4)
    mid = vadd(PAN_MIDDLE, (0.13 * math.cos(th), 0.03 * wash, 0.13 * math.sin(th) - 0.06 * wash))
    up = _unit((0.13 * math.cos(th), 1.0, 0.13 * math.sin(th) - 0.3 * wash))
    fwd = _unit((0.06 * math.sin(th), 0.0, -1.0))
    from common import frame_from
    R = frame_from(fwd, up)
    side_x = [R[i][0] for i in range(3)]
    grip = vadd(mid, vscale(side_x, 0.72))  # the right rim
    chest = (PAN_CHEST[0] - 2.0 * wash, 3.0 * math.sin(th), 0.0)
    pelvis = PAN_PELVIS
    right, g["r"] = hold("Right", pelvis, chest, grip, fwd, up, g["r"])
    left_rim = vadd(grip, vscale(side_x, -1.47))
    left, g["l"] = support("Left", pelvis, chest, left_rim, g["l"], palm=up, along=fwd)
    return merge(kneel(pelvis, g["legs"]), lean(pelvis, chest), right, left,
                 head(-14.0, -3.0 * math.sin(th), 0.0))


def gold_pan():
    g = {"legs": {"right": (40.0, 4.0, -110.0), "left": (70.0, 4.0, -100.0)},
         "r": (40.0, 0.0, 60.0, 0.0), "l": (40.0, -10.0, 60.0, 0.0)}
    pan_pose(0.0, g)
    return cyc(lambda u: pan_pose(u, g), PAN_SECONDS, 16)


clip("GoldPan", gold_pan(), loop=True, priority=ACTION, only=None, group="Tools", label="Gold pan",
     desc="Down on one knee at the water's edge, leaned in over the pan with a rim in each hand, swirling it in small "
          "circles; once a loop the far edge dips to wash the gravel out.",
     props=[("goldpan", [(0.0, "R")])])


# --- pick -----------------------------------------------------------------------------------
# Feet wide, left foot ahead. Raised high over the right shoulder (held: the
# anticipation), whipped down into the rock ahead with the knees dropping,
# a shudder on the hit, then hauled back up. Right hand at the end of the
# handle, left hand further up it.
PICK_SECONDS = 1.1
PICK_HIT = 0.3
PICK_LEFT = 0.75  # the left hand this far up the handle from the right


def pick_dir(elev):
    """The handle's direction `elev` degrees above level, ahead (and past
    straight up, behind), and the head's +Y at right angles in the same plane."""
    a = math.radians(elev)
    return (0.0, math.sin(a), -math.cos(a)), (0.0, math.cos(a), math.sin(a))


def pick_pose(grip, elev, pelvis, chest, hd, g):
    fwd, up = pick_dir(elev)
    right, g["r"] = hold("Right", pelvis, chest, grip, fwd, up, g["r"])
    fwd = held_fwd(pelvis, chest, right)
    left, g["l"] = support("Left", pelvis, chest, vadd(grip, vscale(fwd, PICK_LEFT)), g["l"], palm=up, along=fwd)
    lg = legs(pelvis, (0.72, 0.4, 0.0), (-0.55, -0.55, 0.0), -10.0, g["legs"])
    return merge(lg, lean(pelvis, chest), right, left, head(*hd))


def pick_hit_point():
    fwd, up = pick_dir(-30.0)
    grip = (0.18, -0.75, -1.1)
    head_ = vadd(grip, vscale(fwd, 1.75))
    return tuple(round(v, 2) for v in vadd(head_, vscale(up, -0.9)))


def pick_swing():
    g = {"legs": g_legs(), "r": (150.0, 10.0, 60.0, 0.0), "l": (150.0, -10.0, 60.0, 0.0)}
    top = lambda: pick_pose((0.42, 1.55, 0.25), 122.0, (5.0, -8.0, 0.0, 0.0, -0.24, 0.0), (8.0, -10.0, 0.0),
                            (-4.0, 8.0, 0.0), g)
    top()
    raised = top()
    coil = pick_pose((0.5, 1.7, 0.35), 132.0, (6.0, -12.0, 0.0, 0.0, -0.24, 0.0), (10.0, -14.0, 0.0),
                     (-6.0, 10.0, 0.0), g)
    whip = pick_pose((0.3, 0.75, -1.0), 30.0, (-6.0, -2.0, 0.0, 0.0, -0.2, 0.0), (-16.0, -2.0, 0.0),
                     (6.0, 2.0, 0.0), g)
    hit = pick_pose((0.18, -0.75, -1.1), -30.0, (-8.0, 0.0, 0.0, 0.0, -0.3, 0.0), (-22.0, 0.0, 0.0),
                    (12.0, 0.0, 0.0), g)
    jolt = pick_pose((0.2, -0.62, -1.08), -24.0, (-7.0, 0.0, 0.0, 0.0, -0.27, 0.0), (-18.0, 0.0, 0.0),
                     (10.0, 0.0, 0.0), g)
    lift = pick_pose((0.4, 0.4, -0.55), 70.0, (-2.0, -4.0, 0.0, 0.0, -0.18, 0.0), (-6.0, -6.0, 0.0),
                     (2.0, 4.0, 0.0), g)
    return [
        K(0.0, raised, CUBIC, IN),  # held high: the anticipation ends, the swing starts slow
        K(0.06, coil, CUBIC, IN),  # a last hitch further back
        K(0.22, whip, LINEAR, IN),  # whipping down, fast
        K(PICK_HIT, hit, CUBIC, OUT_),  # into the rock: knees drop
        K(0.35, jolt, LINEAR, IN),  # the shudder back up the handle
        K(0.4, hit, CUBIC, INOUT),
        K(0.55, hit, CUBIC, INOUT),  # a beat on the rock
        K(0.8, lift, CUBIC, INOUT),  # hauled back up
        K(PICK_SECONDS, raised, CUBIC, INOUT),
    ]


clip("PickSwing", pick_swing(), loop=True, priority=ACTION, only=None, group="Tools", label="Pick swing",
     desc="Feet wide, the pick held high over the right shoulder, a hitch back, then whipped down into the rock ahead "
          "with the knees dropping; a shudder on the hit, a beat, and it is hauled back up.",
     props=[("pick", [(0.0, "R")])], events=[(PICK_HIT, "hit", pick_hit_point())],
     lua="hitAt = %.2f" % PICK_HIT)


# --- shovel ---------------------------------------------------------------------------------
# The blade set on the ground ahead, the right boot up onto it, the weight
# stamped down to drive it in, levered back, lifted, and the dirt tossed
# over the left shoulder; back to the start.
SHOVEL_SECONDS = 1.6
SHOVEL_STAMP = 0.42
SHOVEL_TIP = 2.6  # grip origin to the blade's point
PROPS["shovel_dirt"] = {
    "boxes": PROPS["shovel"]["boxes"] + [((0.6, 0.26, 0.6), (0, 0.15, -2.2), (0, 0, 0), (140, 104, 64))],
    "tip": (0, 0.2, -2.2),
}


def shovel_pose(tip, fwd, pelvis, chest, hd, g, right_foot=None, left_foot=(-0.5, -0.35, 0.0)):
    """The blade's point at `tip`, the handle up from it along -fwd."""
    fwd = _unit(fwd)
    grip = vsub(tip, vscale(fwd, SHOVEL_TIP))
    up = _unit(_cross_up(fwd))
    right, g["r"] = hold("Right", pelvis, chest, grip, fwd, up, g["r"])
    fwd = held_fwd(pelvis, chest, right)
    left, g["l"] = support("Left", pelvis, chest, vadd(grip, vscale(fwd, 1.0)), g["l"], palm=up, along=fwd)
    if right_foot is None:
        lg = legs(pelvis, (0.55, 0.3, 0.0), left_foot, -8.0, g["legs"])
    else:
        lg = merge(leg_at("Right", pelvis, right_foot, -6.0, g["legs"], (0.0, 0.0, 0.0)),
                   leg_at("Left", pelvis, (left_foot[0], sole_height(), left_foot[1]), -4.0, g["legs"],
                          (0.0, 0.0, 0.0)))
    return merge(lg, lean(pelvis, chest), right, left, head(*hd))


def _cross_up(fwd):
    """A top for the shovel: the blade's face toward the digger."""
    side = (1.0, 0.0, 0.0)
    return (side[1] * fwd[2] - side[2] * fwd[1], side[2] * fwd[0] - side[0] * fwd[2],
            side[0] * fwd[1] - side[1] * fwd[0])


def shovel_dig():
    g = {"legs": g_legs(), "r": (60.0, 10.0, 70.0, 0.0), "l": (50.0, -10.0, 60.0, 0.0)}
    ground_tip = (0.32, GROUND + 0.02, -1.25)
    set_ = lambda: shovel_pose(ground_tip, (0.0, -0.93, -0.36), (-4.0, 0.0, 0.0, 0.0, -0.1, 0.0),
                               (-14.0, 0.0, 0.0), (10.0, 0.0, 0.0), g)
    set_()
    start = set_()
    # the right boot up on the blade's shoulder
    boot = (0.32, GROUND + 0.62, -0.95)
    step = shovel_pose(ground_tip, (0.0, -0.93, -0.36), (-6.0, 4.0, 0.0, 0.0, -0.06, 0.0), (-10.0, 4.0, 0.0),
                       (12.0, 0.0, 0.0), g, right_foot=boot)
    sunk_tip = (0.32, GROUND - 0.3, -1.3)
    stamp = shovel_pose(sunk_tip, (0.0, -0.93, -0.36), (-8.0, 2.0, 0.0, 0.0, -0.35, 0.0), (-16.0, 2.0, 0.0),
                        (14.0, 0.0, 0.0), g, right_foot=(0.32, GROUND + 0.32, -0.88))
    def by_grip(grip, toward_):
        """The shovel from the right hand at `grip`, the blade off toward `toward_`."""
        fwd = _unit(vsub(toward_, grip))
        return vadd(grip, vscale(fwd, SHOVEL_TIP)), fwd

    # levered: the handle pulled down to the right hip, the blade prising up in the ground
    tip, fwd = by_grip((0.82, -1.15, -0.4), (0.38, GROUND - 0.2, -1.62))
    lever = shovel_pose(tip, fwd, (6.0, -6.0, 0.0, 0.0, -0.3, 0.0), (4.0, -6.0, 0.0), (8.0, 4.0, 0.0), g)
    # lifted full: handle end at the hip, the loaded blade up in front of the chest
    tip, fwd = by_grip((0.8, -0.85, -0.3), (-0.3, 0.2, -2.2))
    lift = shovel_pose(tip, fwd, (0.0, -8.0, 0.0, 0.0, -0.15, 0.0), (-4.0, -8.0, 0.0), (4.0, 6.0, 0.0), g)
    # flung: swung across to the left, the blade up past the left shoulder
    tip, fwd = by_grip((-0.15, -0.45, -0.95), (-1.6, 1.6, -0.2))
    toss = shovel_pose(tip, fwd, (2.0, 26.0, 0.0, 0.0, -0.1, 0.0), (4.0, 22.0, 0.0), (-8.0, -34.0, 0.0), g)
    return [
        K(0.0, start, CUBIC, INOUT),
        K(0.24, step, CUBIC, OUT_),  # boot up on the blade
        K(0.3, step, CUBIC, IN),  # a beat
        K(SHOVEL_STAMP, stamp, CUBIC, OUT_),  # stamped down: the blade bites
        K(0.62, lever, CUBIC, INOUT),  # levered back
        K(0.86, lift, CUBIC, INOUT),  # lifted, loaded
        K(1.04, toss, CUBIC, OUT_),  # flung over the left shoulder
        K(1.14, toss, CUBIC, INOUT),
        K(SHOVEL_SECONDS, start, CUBIC, INOUT),
    ]


clip("ShovelDig", shovel_dig(), loop=True, priority=ACTION, only=None, group="Tools", label="Shovel dig",
     desc="The blade set ahead, the right boot up onto it and stamped down so it bites, levered back, lifted full and "
          "the dirt flung over the left shoulder.",
     props=[("shovel", [(0.0, "R"), (0.62, "hide")]), ("shovel_dirt", [(0.0, "hide"), (0.62, "R"), (1.04, "hide")]),
            ("shovel", [(1.04, "R")])],
     events=[(SHOVEL_STAMP, "hit", (0.32, round(GROUND, 2), -1.3)), (1.04, "hit", (-1.4, 1.2, -0.3))],
     lua="biteAt = %.2f, tossAt = 1.04" % SHOVEL_STAMP)


# --- shared for the standing and kneeling jobs below ------------------------------------------

def stand_legs(pelvis, g):
    return legs(pelvis, (0.5, 0.0, 0.0), (-0.5, 0.0, 0.0), -4.0, g)


STAND = (0.0, 0.0, 0.0, 0.0, -0.04, 0.0)
KNEEL = (-6.0, 0.0, 0.0, 0.0, -0.95, 0.0)


def offset_from(pose, side, R_obj, p_obj):
    """The "R@..."/"L@..." place that holds a prop at (R_obj, p_obj) (root
    space) in `side`'s hand for this pose, so it can ride along from there."""
    from common import grip_frame, _transpose, _mul, _euler
    Rg, pg = grip_frame(fk(pose), side)
    Rt = _transpose(Rg)
    off = _apply(Rt, vsub(p_obj, pg))
    rx, ry, rz = _euler(_mul(Rt, R_obj))
    return "%s@%.3f,%.3f,%.3f,%.2f,%.2f,%.2f" % (side[0], off[0], off[1], off[2], rx, ry, rz)


# --- lantern -------------------------------------------------------------------------------------
# Held up and out ahead to light the way, the lantern hanging from the fist
# by its bail. A slow sway (it swings a little on the bail); the head looks
# past it into the dark.
LANTERN_SECONDS = 2.0


def lantern_pose(u, g):
    th = 2 * math.pi * u
    chest = (-3.0 + 1.0 * math.sin(th), -8.0, 0.0)
    # nearly at full stretch, so the forearm runs out level and the fist stays straight on it
    wrist = (1.22, 1.22 + 0.04 * math.sin(th), -1.38)
    arm, g["r"] = reach("Right", NEUTRAL, chest, wrist, g["r"])
    pose = merge(lean(NEUTRAL, chest), arm)
    # the bail hangs plumb, swinging a few degrees side to side
    up = _unit((0.12 * math.sin(th), 1.0, 0.04 * math.cos(th)))
    hand, _ = hand_limited(pose, "Right", _unit((0.25, 0.0, -1.0)), up, most=WRIST_MOST)
    return merge(pose, hand, head(4.0, -6.0 + 3.0 * math.sin(th), 0.0), loose_left(6.0, 8.0, 20.0))


def lantern_raise():
    g = {"r": (100.0, 10.0, 30.0, 0.0)}
    lantern_pose(0.0, g)
    return cyc(lambda u: lantern_pose(u, g), LANTERN_SECONDS, 10)


clip("LanternRaise", lantern_raise(), loop=True, priority=ACTION2, only=UPPER, group="Tools", label="Lantern",
     desc="The lantern held up and out ahead to light the way, hanging plumb from its bail with a slow swing; the eyes "
          "look past it into the dark. Upper body.",
     props=[("lantern", [(0.0, "R")])], base="AnimeIdle")


# --- spyglass ----------------------------------------------------------------------------------
# Both hands on the glass at the right eye, elbows up; a slow sweep of the
# horizon from left to right and back (head and shoulders turning together).
SPY_SECONDS = 3.0
SPY_EYE = (0.27, 0.1, -0.6)  # the right eye on the head (head space)


def spy_pose(u, g):
    sweep = 20.0 * math.cos(2 * math.pi * u)
    chest = (-4.0, sweep * 0.45, 0.0)
    base = merge(lean(NEUTRAL, chest), head(-2.0, sweep * 0.55, -7.0))
    eye = head_point(base, SPY_EYE)
    d = _unit(head_dir(base, (0.0, 0.0, -1.0)))
    up = head_dir(base, (0.0, 1.0, 0.0))
    grip = vadd(eye, vscale(d, 0.24))
    right, g["r"] = hold("Right", NEUTRAL, chest, grip, d, up, g["r"])
    d = held_fwd(NEUTRAL, chest, right)
    left, g["l"] = support("Left", NEUTRAL, chest, vadd(grip, vscale(d, 0.72)), g["l"], along=d)
    return merge(base, right, left)


def spyglass():
    g = {"r": (100.0, 50.0, 120.0, 0.0), "l": (80.0, -20.0, 100.0, 0.0)}
    spy_pose(0.0, g)
    return cyc(lambda u: spy_pose(u, g), SPY_SECONDS, 12)


clip("Spyglass", spyglass(), loop=True, priority=ACTION2, only=UPPER, group="Tools", label="Spyglass",
     desc="The spyglass at the right eye in both hands, elbows up, sweeping the horizon slowly left and right with the "
          "head and shoulders. Upper body.",
     props=[("spyglass", [(0.0, "R")])], base="AnimeIdle")


# --- lockpicks ------------------------------------------------------------------------------------
# Crouched at a strongbox sitting on a crate, the tension wrench steady in
# the left hand, the pick raking in the lock in quick strokes, the head
# tipped toward it, listening.
LOCK_SECONDS = 1.2
LOCK_AT = (0.05, GROUND + 1.95, -1.5)
PROPS["strongbox"] = {
    "boxes": [((1.7, 1.3, 1.3), (0.0, 0.65, -2.15), (0, 0, 0), WOOD),
              ((1.3, 0.85, 1.0), (0.0, 1.72, -2.05), (0, 0, 0), (52, 70, 58)),
              ((1.36, 0.12, 1.06), (0.0, 2.0, -2.05), (0, 0, 0), (222, 170, 58)),
              ((0.3, 0.36, 0.06), (0.05, 1.95, -1.54), (0, 0, 0), (222, 170, 58))],
    "tip": (0.05, 1.95, -1.5),
}


def lock_pose(u, g):
    th = 2 * math.pi * u
    rake = math.sin(3 * th)  # three strokes a loop
    pelvis = (-6.0, 0.0, 0.0, 0.0, -0.62, 0.0)
    chest = (-26.0 - 1.5 * rake, 2.0, 0.0)
    lg = legs(pelvis, (0.62, 0.2, 0.0), (-0.58, -0.4, 0.0), -12.0, g["legs"])
    dl = _unit((0.3, 0.05, -1.0))
    left, g["l"] = hold("Left", pelvis, chest, vsub(vadd(LOCK_AT, (-0.04, -0.04, 0.0)), vscale(dl, 0.4)), dl, UP,
                        g["l"])
    a = math.radians(8.0 * rake)
    dr = _unit((-0.25, 0.08 + math.sin(a), -math.cos(a)))
    tip = vadd(LOCK_AT, (0.04, 0.02, 0.02 * math.cos(3 * th)))
    right, g["r"] = hold("Right", pelvis, chest, vsub(tip, vscale(dr, 0.55)), dr, UP, g["r"])
    return merge(lean(pelvis, chest), lg, left, right, head(-8.0, 6.0, 14.0 + 1.0 * rake))


def lockpick():
    g = {"legs": g_legs(), "r": (50.0, 0.0, 60.0, 0.0), "l": (50.0, -10.0, 60.0, 0.0)}
    lock_pose(0.0, g)
    return cyc(lambda u: lock_pose(u, g), LOCK_SECONDS, 12)


clip("Lockpick", lockpick(), loop=True, priority=ACTION, only=None, group="Tools", label="Lockpicks",
     desc="Crouched at a strongbox on a crate: the tension wrench steady in the left hand, the pick raking in quick "
          "strokes in the right, the head tipped toward the lock, listening.",
     props=[("strongbox", [(0.0, "ground:0,%.4f,0,0" % GROUND)]), ("tension", [(0.0, "L")]),
            ("lockpick", [(0.0, "R")])])


# --- bear trap -----------------------------------------------------------------------------------
# Carried by its chain; down on one knee, the trap brought up in both hands
# and its jaws wrenched open against the springs, then lowered and dropped
# set onto the ground with a clank; up, and a step back from it.
TRAP_SECONDS = 2.2
TRAP_DOWN = 1.22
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
    g = {"legs": g_legs(), "kneel": {"right": (40.0, 4.0, -110.0), "left": (70.0, 4.0, -100.0)},
         "r": (40.0, 0.0, 60.0, 0.0), "l": (40.0, -10.0, 60.0, 0.0)}

    def standing(chest, extra, hd=(0.0, 0.0, 0.0), pelvis=STAND):
        return merge(lean(pelvis, chest), stand_legs(pelvis, g["legs"]), extra, head(*hd))

    def kneeling(chest, extra, hd):
        return merge(lean(KNEEL, chest), kneel(KNEEL, g["kneel"]), extra, head(*hd))

    carry_arm, g["r"] = hold("Right", STAND, (-2.0, 0.0, 0.0), (0.62, -0.75, -0.55), (0.0, -1.0, 0.0), (0.0, 0.0, -1.0),
                             g["r"])
    carry = standing((-2.0, 0.0, 0.0), merge(carry_arm, loose_left()))
    lifted_hands = trap_hands(KNEEL, (-14.0, 0.0, 0.0), TRAP_HELD, 0.52, g)
    lifted = kneeling((-14.0, 0.0, 0.0), lifted_hands, (-12.0, 0.0, 0.0))
    strain_hands = trap_hands(KNEEL, (-10.0, 0.0, 0.0), vadd(TRAP_HELD, (0.0, 0.06, 0.05)), 0.6, g)
    strain = kneeling((-10.0, 0.0, 0.0), strain_hands, (-6.0, 0.0, 4.0))
    wrenched_hands = trap_hands(KNEEL, (-12.0, 0.0, 0.0), vadd(TRAP_HELD, (0.0, 0.02, 0.02)), 0.68, g)
    wrenched = kneeling((-12.0, 0.0, 0.0), wrenched_hands, (-10.0, 0.0, -3.0))
    low_mid = (0.0, -1.85, -1.3)
    lowered = kneeling((-38.0, 0.0, 0.0), trap_hands(KNEEL, (-38.0, 0.0, 0.0), low_mid, 0.68, g), (-6.0, 0.0, 0.0))
    off_hands = trap_hands(KNEEL, (-20.0, 0.0, 0.0), (0.0, -1.2, -1.0), 0.75, g)
    let_go = kneeling((-20.0, 0.0, 0.0), off_hands, (-20.0, 0.0, 0.0))
    up = standing((6.0, 0.0, 0.0), merge(mirror(loose_left(-4.0, 14.0, 30.0)), loose_left(-4.0, 14.0, 30.0)),
                  (-10.0, 0.0, 0.0), pelvis=(4.0, 0.0, 0.0, 0.0, -0.08, 0.0))

    # the trap rides in the right hand from the lift on, jaws between the hands
    shut_place = offset_from(lifted, "Right", matrix(0.0, 0.0, 0.0), TRAP_HELD)
    open_place = offset_from(wrenched, "Right", matrix(0.0, 0.0, 0.0), vadd(TRAP_HELD, (0.0, 0.02, 0.02)))
    keys = [
        K(0.0, carry, CUBIC, INOUT),
        K(0.38, lifted, CUBIC, OUT_),  # down on the knee, the trap up in both hands
        K(0.5, lifted, CUBIC, IN),
        K(0.68, strain, CUBIC, INOUT),  # wrenching against the springs
        K(0.76, wrenched, CUBIC, OUT_),  # snap: open
        K(0.92, wrenched, CUBIC, INOUT),
        K(TRAP_DOWN - 0.04, lowered, CUBIC, IN),  # lowered, and let drop
        K(TRAP_DOWN + 0.08, let_go, CUBIC, OUT_),  # hands snatched back off it
        K(1.5, let_go, CUBIC, INOUT),
        K(TRAP_SECONDS, up, CUBIC, OUT_),  # up and leaning away from it
    ]
    props = [
        ("beartrap_hang", [(0.0, "R"), (0.3, "hide")]),
        ("beartrap_shut", [(0.0, "hide"), (0.3, shut_place), (0.74, "hide")]),
        ("beartrap", [(0.0, "hide"), (0.74, open_place), (TRAP_DOWN, "ground:%.2f,%.3f,%.2f,0" % TRAP_GROUND)]),
    ]
    return keys, props


_TRAP_KEYS, _TRAP_PROPS = bear_trap_set()
clip("BearTrapSet", _TRAP_KEYS, loop=False, priority=ACTION, only=None, group="Tools", label="Bear trap",
     desc="Carried by its chain; down on one knee, the trap brought up in both hands and its jaws wrenched open against "
          "the springs, lowered and dropped set onto the ground with a clank; up and leaning away from it.",
     props=_TRAP_PROPS, events=[(0.76, "hit", TRAP_HELD), (TRAP_DOWN, "hit", TRAP_GROUND)],
     lua="openAt = 0.76, setAt = %.2f (the trap goes into the world here, at about (0, ground, -1.35) from the root)"
         % TRAP_DOWN)


# --- field tonic ---------------------------------------------------------------------------------
# Bottle snatched off the belt, the cork thumbed off with a pop, the head
# thrown back for a long chug, the back of the left hand drags across the
# mouth, and the empty is flicked away. Upper body, plays over anything.
TONIC_SECONDS = 1.6
TONIC_POP = 0.38
TONIC_FLICK = 1.36
MOUTH = (0.0, -0.28, -0.58)  # head space
# the open bottle held across the fist for the swig: its neck along grip +X
PROPS["tonic_swig"] = {
    "boxes": [((0.5, 0.3, 0.3), (0.05, 0.0, 0.0), (0, 0, 0), GLASS),
              ((0.22, 0.14, 0.14), (0.38, 0.0, 0.0), (0, 0, 0), GLASS)],
    "tip": (0.5, 0.0, 0.0),
}
SWIG_NECK = 0.5


def drink_tonic():
    g = {"r": (60.0, 20.0, 80.0, 0.0), "l": (40.0, -10.0, 60.0, 0.0)}
    rest = merge(lean(NEUTRAL, (0.0, 0.0, 0.0)), mirror(loose_left()), loose_left())

    def held(chest, grip, fwd, up, hd, left=None):
        right, g["r"] = hold("Right", NEUTRAL, chest, grip, _unit(fwd), _unit(up), g["r"])
        return merge(lean(NEUTRAL, chest), right, left if left is not None else loose_left(), head(*hd))

    snatch = held((-4.0, 6.0, 0.0), (0.78, -0.72, -0.3), (0.1, -1.0, -0.1), (0.0, 0.0, -1.0), (-14.0, -10.0, 0.0))
    up_ = held((0.0, 4.0, 0.0), (0.3, 0.3, -0.78), (-0.1, 1.0, -0.15), (0.0, 0.2, 1.0), (-6.0, 4.0, 0.0))
    pop = held((2.0, 4.0, 0.0), (0.32, 0.36, -0.74), (-0.2, 1.0, -0.05), (0.0, 0.1, 1.0), (-2.0, 6.0, -4.0))

    def chug(chest, hd, steep):
        """Elbow up, the bottle across the fist (tonic_swig: neck along grip +X)
        tipped down into the mouth; the hand stays straight on the forearm."""
        base = merge(lean(NEUTRAL, chest), head(*hd))
        mouth = head_point(base, MOUTH)
        neck = _unit((-0.6, -steep, 0.55))  # base to neck: from up, right and ahead, down into the mouth
        grip = vsub(mouth, vscale(neck, SWIG_NECK))
        f = _unit(vsub(grip, (0.97, 0.75, 0.0)))
        for _ in range(3):
            up = _cross((-f[0], -f[1], -f[2]), neck)  # so the grip's +X runs along `neck`
            right, g["r"] = hold("Right", NEUTRAL, chest, grip, f, up, g["r"])
            f = forearm_dir(merge(lean(NEUTRAL, chest), right), "Right")
        return merge(lean(NEUTRAL, chest), right, loose_left(), head(*hd))

    gulp1 = chug((10.0, 2.0, 0.0), (30.0, 0.0, 0.0), 0.7)
    gulp2 = chug((14.0, 2.0, 0.0), (40.0, 0.0, 4.0), 0.95)
    lowered = held((-6.0, 0.0, 0.0), (0.72, 0.0, -0.62), (0.2, 0.6, -0.8), (0.0, 1.0, 0.6), (-10.0, 0.0, 0.0))

    def wiping(x_from):
        base = merge(lean(NEUTRAL, (-6.0, 0.0, 0.0)), head(-10.0, 0.0, 0.0))
        left, g["l"] = reach("Left", NEUTRAL, (-6.0, 0.0, 0.0), head_point(base, (x_from, -0.3, -0.82)), g["l"])
        return held((-6.0, 0.0, 0.0), (0.72, 0.0, -0.62), (0.2, 0.6, -0.8), (0.0, 1.0, 0.6),
                    (-10.0, -6.0 if x_from > 0 else 6.0, 0.0), left)

    wipe_a = wiping(-0.35)
    wipe_b = wiping(0.45)
    wind = held((-4.0, 12.0, 0.0), (0.4, 0.55, -0.7), (0.3, 0.9, 0.3), (0.0, 0.3, -1.0), (-6.0, 0.0, 0.0))
    flick = held((-2.0, -16.0, 0.0), (1.4, 0.2, 0.05), (1.0, 0.2, 0.6), (0.0, 1.0, 0.0), (-4.0, -10.0, 0.0))

    keys = [
        K(0.0, rest, CUBIC, IN),
        K(0.14, snatch, CUBIC, OUT_),  # snatched off the belt
        K(0.3, up_, CUBIC, INOUT),
        K(TONIC_POP, pop, CUBIC, OUT_),  # thumb flicks the cork off
        K(0.5, gulp1, CUBIC, INOUT),  # head back, chugging
        K(0.78, gulp2, CUBIC, INOUT),
        K(0.95, gulp2, CUBIC, IN),
        K(1.06, lowered, CUBIC, OUT_),  # "ahh"
        K(1.14, wipe_a, CUBIC, INOUT),
        K(1.24, wipe_b, CUBIC, IN),  # the back of the hand drags across the mouth
        K(1.3, wind, CUBIC, IN),
        K(TONIC_FLICK, flick, CUBIC, OUT_),  # the empty flicked away
        K(TONIC_SECONDS, rest, CUBIC, INOUT),
    ]
    cork = grip_point(fk(pop), "Right", (0.0, 0.0, -0.55))
    return keys, cork


_TONIC_KEYS, _CORK = drink_tonic()
clip("DrinkTonic", _TONIC_KEYS, loop=False, priority=ACTION2, only=UPPER, group="Tools", label="Tonic",
     desc="Bottle snatched off the belt, the cork thumbed off with a pop, the head thrown back for a long chug, the "
          "back of the left hand dragged across the mouth, and the empty flicked away. Upper body.",
     props=[("tonic", [(0.0, "hide"), (0.12, "R"), (TONIC_POP, "hide")]),
            ("tonic_open", [(0.0, "hide"), (TONIC_POP, "R"), (0.44, "hide"), (1.0, "R"), (TONIC_FLICK, "hide")]),
            ("tonic_swig", [(0.0, "hide"), (0.44, "R"), (1.0, "hide")])],
     events=[(TONIC_POP, "hit", tuple(round(v, 2) for v in _CORK)), (TONIC_FLICK, "throw", "tonic_open")],
     lua="healAt = 0.78 (mid-chug), popAt = %.2f, throwAt = %.2f" % (TONIC_POP, TONIC_FLICK), base="AnimeIdle")


# --- camp kit ------------------------------------------------------------------------------------
# The bedroll pulled off the back over the right shoulder, down on one knee,
# dropped and shoved so it rolls out ahead, a match struck and cupped and
# put to the kindling off to the right, and the fire catches; up again.
CAMP_SECONDS = 2.4
CAMP_GRAB = 0.22
CAMP_DROP = 0.7
CAMP_OPEN = 1.02
CAMP_STRIKE = 1.46
CAMP_FIRE = 1.86
FIRE_AT = (1.35, GROUND, -1.25)
ROLL_AT = (-0.15, GROUND + 0.04, -3.0)


def camp_kit():
    g = {"legs": g_legs(), "kneel": {"right": (40.0, 4.0, -110.0), "left": (70.0, 4.0, -100.0)},
         "r": (60.0, 10.0, 80.0, 0.0), "l": (40.0, -10.0, 60.0, 0.0)}

    def standing(chest, extra, hd=(0.0, 0.0, 0.0), pelvis=STAND):
        return merge(lean(pelvis, chest), stand_legs(pelvis, g["legs"]), extra, head(*hd))

    def kneeling(chest, extra, hd):
        return merge(lean(KNEEL, chest), kneel(KNEEL, g["kneel"]), extra, head(*hd))

    def arm(side, pelvis, chest, wrist):
        key = "r" if side == "Right" else "l"
        best = None
        for start in (tuple(g[key]),) + STARTS:  # the nearest-reaching of several arm shapes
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

    start = standing((0.0, 0.0, 0.0), merge(mirror(loose_left()), loose_left()))
    # over the shoulder to the roll
    c_grab = (2.0, -14.0, 0.0)
    grab = standing(c_grab, merge(arm("Right", STAND, c_grab, (0.6, 1.3, 0.1)), loose_left(6.0, 12.0, 24.0)),
                    (-4.0, -24.0, 0.0))
    # swung round in front, both hands on it, going down to the knee
    c_carry = (-12.0, 0.0, 0.0)
    carry_mid = (0.0, -1.45, -1.0)
    carry = kneeling(c_carry, merge(arm("Right", KNEEL, c_carry, vadd(carry_mid, (0.55, 0.0, 0.0))),
                                    arm("Left", KNEEL, c_carry, vadd(carry_mid, (-0.55, 0.0, 0.0)))),
                     (-14.0, 0.0, 0.0))
    # dropped: hands snap open just above where it fell
    c_drop = (-30.0, 0.0, 0.0)
    dropped = kneeling(c_drop, merge(arm("Right", KNEEL, c_drop, (0.5, -2.05, -1.35)),
                                     arm("Left", KNEEL, c_drop, (-0.6, -2.05, -1.35))), (-24.0, 0.0, 0.0))
    # the shove: both palms drive it out ahead and it unrolls
    c_shove = (-40.0, 0.0, 0.0)
    shove = kneeling(c_shove, merge(arm("Right", KNEEL, c_shove, (0.42, -2.1, -2.05)),
                                    arm("Left", KNEEL, c_shove, (-0.52, -2.1, -2.05))), (-18.0, 0.0, 0.0))
    # turned to the right, the match out
    c_turn = (-14.0, -26.0, 0.0)
    ready = kneeling(c_turn, merge(arm("Right", KNEEL, c_turn, (0.5, -0.7, -0.7)),
                                   arm("Left", KNEEL, c_turn, (0.1, -0.95, -0.8))), (-16.0, -28.0, 0.0))
    # strike: a hard flick down the left forearm
    struck = kneeling(c_turn, merge(arm("Right", KNEEL, c_turn, (1.05, -1.4, -0.8)),
                                    arm("Left", KNEEL, c_turn, (0.1, -0.95, -0.8))), (-20.0, -32.0, 0.0))
    # cupped and lowered to the kindling
    c_low = (-30.0, -30.0, 0.0)
    lit_r = vadd(FIRE_AT, (-0.15, 0.85, 0.15))
    cupped = kneeling(c_low, merge(arm("Right", KNEEL, c_low, lit_r),
                                   arm("Left", KNEEL, c_low, vadd(lit_r, (-0.2, 0.15, -0.25)))), (-24.0, -32.0, 0.0))
    # it catches: hands snatched back, a lean away from the flare
    c_back = (6.0, -20.0, 0.0)
    flare = kneeling(c_back, merge(arm("Right", KNEEL, c_back, (0.7, -0.9, -0.55)),
                                   arm("Left", KNEEL, c_back, (-0.3, -1.0, -0.7))), (2.0, -24.0, 0.0))
    up = standing((2.0, -10.0, 0.0), merge(mirror(loose_left(-2.0, 10.0, 26.0)), loose_left(-2.0, 10.0, 26.0)),
                  (-8.0, -16.0, 0.0), pelvis=(2.0, 0.0, 0.0, 0.0, -0.06, 0.0))

    # where the stowed roll sits at the grab, as an offset from the right hand
    R_t, p_t = fk(grab)["UpperTorso"]
    stow_p = vadd(p_t, _apply(R_t, PROPS["bedroll"]["stow"][1]))
    grab_place = offset_from(grab, "Right", R_t, stow_p)
    match_tip = grip_point(fk(struck), "Right", (0.0, 0.0, -0.27))

    keys = [
        K(0.0, start, CUBIC, IN),
        K(CAMP_GRAB, grab, CUBIC, OUT_),  # over the shoulder
        K(0.5, carry, CUBIC, INOUT),  # swung round, down on the knee
        K(CAMP_DROP, dropped, CUBIC, OUT_),  # dropped
        K(0.82, dropped, CUBIC, IN),
        K(CAMP_OPEN, shove, CUBIC, OUT_),  # shoved: it rolls out
        K(1.12, shove, CUBIC, INOUT),
        K(1.32, ready, CUBIC, IN),  # match out
        K(CAMP_STRIKE, struck, CUBIC, OUT_),  # strike
        K(1.56, struck, CUBIC, INOUT),
        K(1.78, cupped, CUBIC, IN),  # cupped to the kindling
        K(CAMP_FIRE, flare, CUBIC, OUT_),  # it catches
        K(2.06, flare, CUBIC, INOUT),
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
     desc="The bedroll pulled off the back over the shoulder, down on one knee, dropped and shoved so it rolls out "
          "ahead; a match struck down the forearm, cupped to the kindling off to the right, and the fire flares.",
     props=_CAMP_PROPS,
     events=[(CAMP_DROP, "hit", (ROLL_AT[0], round(GROUND, 2), -1.6)),
             (CAMP_STRIKE, "hit", tuple(round(v, 2) for v in _MATCH_TIP)),
             (CAMP_FIRE, "hit", (FIRE_AT[0], round(GROUND + 0.4, 2), FIRE_AT[2]))],
     lua="rollAt = %.2f (bedroll ahead, ~(%.2f, ground, %.2f)), fireAt = %.2f (fire at ~(%.2f, ground, %.2f) from "
         "the root)" % (CAMP_OPEN, ROLL_AT[0], ROLL_AT[2], CAMP_FIRE, FIRE_AT[0], FIRE_AT[2]))

