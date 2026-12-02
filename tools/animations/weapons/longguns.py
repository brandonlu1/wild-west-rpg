"""Long guns: the lever-action rifles and the double-barrel shotguns.

Anime action rules used throughout (the Western anime look page and the
user's notes): snap into a pose in two or three frames, hold it, settle;
big recoil that throws the body; anticipation before every big move; the
gun always reads clearly against the body; elbows and knees always bent.

The R15 arm reaches about 1.66 studs from the shoulder and the shoulders
are almost two studs apart, so a shouldered long gun only works bladed, as
real riflemen stand: hips and chest turned right, the left shoulder toward
the target, the stock in the right shoulder pocket and the left hand on
the forend just ahead of the action. The guns are drawn chunky and short
for the same reason (stock 0.8 behind the grip).

Aims and shots come in pairs, like DuelAim/DuelAimStand: "Stand" clips are
whole body with the hips bladed; the others are upper body only, built on
hips facing ahead (the walk's), the whole turn done by the chest. An upper
body clip's muzzle is only exact over the hips it was built on.

Long guns ride on the back, stock up over the right shoulder and muzzle
down by the left hip; the draw takes them over the shoulder in one big
overhead swing.
"""
import math

import common
from common import (P, ZERO, NEUTRAL, PROPS, merge, mirror, matrix, clip, K, head, lean, support, fk,
                    leg_at, sole_height, shaped, vadd, vsub, vscale, _apply, _mul, _unit, frame_from, smooth,
                    wrist_bend, grip_frame, LINEAR, CUBIC, IN, OUT_, INOUT, IDLE, ACTION, ACTION2, ACTION3, ACTION4,
                    UPPER)

# Arm shapes (raise, out, bend, twist) to start the solver from: forward,
# low, high, out to the side, elbow back.
STARTS = ((60.0, -20.0, 90.0, 0.0), (20.0, -10.0, 30.0, 0.0), (130.0, 10.0, 100.0, 0.0), (40.0, 40.0, 60.0, 0.0),
          (-30.0, 10.0, 110.0, 20.0))


def hold(side, pelvis, chest, grip, forward, up, guess, free="out"):
    """common.hold from several starting arm shapes, keeping the answer that
    puts the grip on the spot with the straightest wrist. With a gun the
    wrist only has to turn the little the forearm leaves, so the arm whose
    forearm already runs along the barrel wins."""
    best = None
    for start in (tuple(guess),) + STARTS:
        before = len(common.ARM_MISSES)
        entries, shape = common.hold(side, pelvis, chest, grip, forward, up, start, free)
        pose = merge(lean(pelvis, chest), entries)
        miss = math.dist(grip_frame(fk(pose), side)[1], grip)
        score = (round(miss, 2), wrist_bend(pose, side))
        if best is None or score < best[0]:
            best = (score, entries, shape)
        del common.ARM_MISSES[before:]
        if best[0][0] < 0.02 and best[0][1] <= 55.0:
            break  # good enough: don't pay for the other starts
    common.ARM_MISSES.append(best[0][0])
    return best[1], best[2]

FWD = (0.0, 0.0, -1.0)
UP = (0.0, 1.0, 0.0)

# both long guns ride the same spot on the back
STOW = ("UpperTorso", (0.42, 0.42, 0.64), (90.0, 146.0, 0.0))
PROPS["rifle"]["stow"] = STOW
PROPS["shotgun"]["stow"] = STOW


def elevated(deg, yaw=0.0):
    """A direction `deg` above level, turned `yaw` degrees to the left."""
    a, b = math.radians(deg), math.radians(yaw)
    return (-math.sin(b) * math.cos(a), math.sin(a), -math.cos(b) * math.cos(a))


def rolled(forward, up, deg):
    """The gun turned `deg` about its own barrel (+ tips the sights to the
    right; - to the left, which brings the right side of the action up)."""
    f = _unit(forward)
    u = _unit(up)
    r = [f[1] * u[2] - f[2] * u[1], f[2] * u[0] - f[0] * u[2], f[0] * u[1] - f[1] * u[0]]  # gun's right... (f x u)
    a = math.radians(deg)
    return [u[i] * math.cos(a) + r[i] * math.sin(a) for i in range(3)]


def pitched(forward, up, deg):
    """forward and up turned together `deg` about the gun's side axis (+ lifts
    the muzzle): a forward roll of the whole gun is negative."""
    f, u = _unit(forward), _unit(up)
    a = math.radians(deg)
    nf = [f[i] * math.cos(a) + u[i] * math.sin(a) for i in range(3)]
    nu = [u[i] * math.cos(a) - f[i] * math.sin(a) for i in range(3)]
    return nf, nu


def in_gun(grip, forward, up, local):
    """A point given in the gun's grip space, in root space."""
    R = frame_from(forward, up)
    return vadd(grip, _apply(R, local))


def stowed(pose):
    """Where the stowed long gun's grip is, and its forward and up, for a pose."""
    part, pos, rot = STOW
    R, p = fk(pose)[part]
    Rg = _mul(R, matrix(*rot))
    return vadd(p, _apply(R, pos)), _apply(Rg, (0.0, 0.0, -1.0)), _apply(Rg, (0.0, 1.0, 0.0))


def guesses():
    return {"right": (14.0, 2.0, -24.0), "left": (14.0, 2.0, -24.0), "r": (60.0, -20.0, 90.0, 0.0),
            "l": (70.0, -30.0, 40.0, 0.0)}


def planted(pelvis, right, left, g):
    """Feet on the ground. right/left = (x, z, toe yaw, thigh turn[, sole
    pitch]) of each ankle (root space; toe yaw + turns the toes left; thigh
    turn the right-leg way, - toes out; pitch + toes up, - up on the toes)."""
    out = {}
    for side, spec in (("Right", right), ("Left", left)):
        x, z, yaw, turn = spec[:4]
        pitch = spec[4] if len(spec) > 4 else 0.0
        out.update(leg_at(side, pelvis, (x, sole_height(pitch), z), turn, g, (pitch, yaw, 0.0)))
    return out


def body(pelvis, chest, hd, legs_fn, g):
    out = merge({"LowerTorso": tuple(pelvis)}, lean(pelvis, chest), head(*hd))
    if legs_fn is not None:
        out = merge(out, legs_fn(pelvis, g))
    return out


def two_hands(pelvis, chest, grip, forward, up, g, forend, left=True):
    """Right hand on the grip, the gun along `forward`; the left on `forend`
    (grip space) when `left`."""
    right, g["r"] = hold("Right", pelvis, chest, grip, forward, up, g["r"])
    out = dict(right)
    if left is True:
        point = in_gun(grip, forward, up, forend)
        arm, g["l"] = support("Left", pelvis, chest, point, g["l"])
        out.update(arm)
    elif left:
        out.update(left)
    return out


def loose_left(pelvis, chest, shape=(-4.0, -9.0, 22.0)):
    return merge(shaped("Left", pelvis, chest, shape), {"LeftHand": P(rx=-6)})


def merge_all(*d):
    out = {}
    for x in d:
        out.update(x)
    return out


def spin_steps(forward, up, quarters=4, start=0.0):
    """A forward roll of the gun about the hand (spin-cock), in quarter
    turns: [(forward, up), ...] after each quarter."""
    out = []
    for q in range(1, quarters + 1):
        out.append(pitched(forward, up, -90.0 * q + start))
    return out


# ================================================================================
# the rifle
# ================================================================================
# Grip space: the stock's butt 0.8 behind the grip (+Z), the sights 0.22
# above it, the forend from 0.55 to 1.25 ahead.
RIFLE_FOREND = (0.0, -0.02, -0.62)  # where the left hand holds it
RIFLE_GATE = (0.15, 0.1, -0.22)  # the loading gate, on the right of the receiver

STAND_HIPS = (0.0, -32.0, 0.0, 0.0, -0.12, 0.0)  # bladed: turned right, knees soft
MOVE_HIPS = NEUTRAL
RIFLE_CHEST = {"stand": (-7.0, -6.0, 0.0), "move": (-7.0, -38.0, 0.0)}
RIFLE_HEAD = {"stand": (6.0, 36.0, -9.0), "move": (6.0, 40.0, -9.0)}
RIFLE_GRIP = (0.36, 0.86, -1.08)  # in front of the right shoulder, sights under the eye


def rifle_legs(pelvis, g):
    # left foot ahead toward the target, right foot back; toes follow the hips
    return planted(pelvis, (0.62, 0.42, -28.0, 6.0), (-0.38, -0.5, -18.0, -4.0), g)


def stance(kind):
    """(hips, legs function) for 'stand' or 'move' (upper body only)."""
    return (STAND_HIPS, rifle_legs) if kind == "stand" else (MOVE_HIPS, None)


def rifle_at(kind, g, chest_d=(0.0, 0.0, 0.0), grip_d=(0.0, 0.0, 0.0), forward=FWD, up=UP, hd_d=(0.0, 0.0, 0.0),
             left=True, hips=None):
    pelvis, legs_fn = stance(kind)
    if hips is not None:
        pelvis = hips
    c = RIFLE_CHEST[kind]
    chest = (c[0] + chest_d[0], c[1] + chest_d[1], c[2] + chest_d[2])
    h = RIFLE_HEAD[kind]
    hd = (h[0] + hd_d[0], h[1] + hd_d[1], h[2] + hd_d[2])
    grip = vadd(RIFLE_GRIP, grip_d)
    return merge_all(body(pelvis, chest, hd, legs_fn, g),
                     two_hands(pelvis, chest, grip, forward, up, g, RIFLE_FOREND, left))


def rifle_aim(kind):
    g = guesses()
    a = rifle_at(kind, g)
    b = rifle_at(kind, g, chest_d=(-1.0, 0.0, 0.0), grip_d=(0.0, 0.02, 0.0), hd_d=(0.5, 0.0, 0.0))
    return [K(0.0, a, CUBIC, INOUT), K(1.3, b, CUBIC, INOUT), K(2.6, a, CUBIC, INOUT)]


RIFLE_SHOT_AT = 0.02  # the bullet leaves, seconds into the shot clip
RIFLE_SHOT_SECONDS = 0.5


def rifle_shot(kind):
    """Snap and hold: the kick throws the muzzle up and the shoulders back in
    two frames, held, then the lever is worked (the gun dips forward and
    comes back) and it settles on the aim."""
    g = guesses()
    aim = rifle_at(kind, g)
    kick = rifle_at(kind, g, chest_d=(8.0, 2.0, 0.0), grip_d=(0.02, 0.12, 0.2), forward=elevated(18.0),
                    up=pitched(FWD, UP, 18.0)[1], hd_d=(-5.0, -2.0, 2.0))
    lever = rifle_at(kind, g, chest_d=(-1.0, 0.0, 0.0), grip_d=(0.0, -0.1, -0.05), forward=elevated(-5.0),
                     up=pitched(FWD, UP, -5.0)[1])
    return [
        K(0.0, aim, LINEAR, IN),
        K(0.035, kick, CUBIC, OUT_),  # the kick, in two frames
        K(0.11, kick, CUBIC, INOUT),  # held
        K(0.2, aim, CUBIC, OUT_),
        K(0.27, lever, CUBIC, OUT_),  # lever down
        K(0.35, aim, CUBIC, INOUT),  # and up
        K(RIFLE_SHOT_SECONDS, aim, LINEAR, IN),
    ]


for kind, suffix in (("stand", "Stand"), ("move", "")):
    clip("RifleAim" + suffix, rifle_aim(kind), loop=True, priority=ACTION2,
         only=None if kind == "stand" else UPPER, group="Rifle", label="Aim" + (" (standing)" if suffix else " (moving)"),
         desc="Bladed rifleman's stance: turned right, left shoulder toward the target, stock in the right "
              "shoulder, cheek down on it, left hand on the forend. Breathing."
              + (" Whole body: hips turned, left foot forward." if suffix else " Upper body over the walk: the chest does the whole turn."),
         props=[("rifle", [(0.0, "R")])], base=None if suffix else "AnimeWalk")
    clip("RifleShot" + suffix, rifle_shot(kind), loop=False, priority=ACTION3, only=UPPER, group="Rifle",
         label="Shot" + (" (standing)" if suffix else " (moving)"),
         desc="The kick snaps the muzzle up and the shoulders back in two frames, holds, then the lever is "
              "worked (the rifle dips and comes back) and it settles on the aim.",
         props=[("rifle", [(0.0, "R")])], events=[(RIFLE_SHOT_AT, "shot", "rifle")],
         base="RifleAim" + suffix if suffix else "AnimeWalk", lua=f"shotAt = {RIFLE_SHOT_AT}")


# --- low ready and the idle ---------------------------------------------------
READY_HIPS = (0.0, -18.0, 0.0, 0.0, -0.08, 0.0)
READY_CHEST = (-3.0, -4.0, 0.0)
READY_GRIP = (0.62, -0.32, -0.9)
READY_FWD = _unit((0.3, -0.42, -1.0))  # muzzle down at the ground ahead and across to the left


def ready_legs(pelvis, g):
    return planted(pelvis, (0.6, 0.25, -14.0, 2.0), (-0.48, -0.3, -6.0, -2.0), g)


def rifle_ready(g, chest_d=(0.0, 0.0, 0.0), grip_d=(0.0, 0.0, 0.0), hd=(4.0, 14.0, 0.0), hips=READY_HIPS,
                legs_fn=ready_legs, forward=READY_FWD, forend=RIFLE_FOREND):
    chest = tuple(READY_CHEST[i] + chest_d[i] for i in range(3))
    grip = vadd(READY_GRIP, grip_d)
    return merge_all(body(hips, chest, hd, legs_fn, g),
                     two_hands(hips, chest, grip, forward, UP, g, forend))


# Resting on the shoulder: grip in front of the right shoulder, the barrel
# lying over it pointing up and back; left hand loose; weight on the left
# leg, chin up. The idle's "cool pose".
REST_HIPS = (0.0, -8.0, 3.0, -0.08, -0.1, 0.0)
REST_CHEST = (-1.0, -10.0, -3.0)
REST_GRIP = (0.8, 0.95, -0.45)  # beside the jaw, so the forearm runs up along the rifle
REST_FWD = _unit((0.05, 0.9, 0.4))
REST_UP = _unit((0.0, 0.4, -0.9))


def rest_legs(pelvis, g):
    return planted(pelvis, (0.62, -0.3, -16.0, -12.0), (-0.48, 0.12, 8.0, -6.0), g)


def rifle_rest(g, breath=0.0, grip_d=(0.0, 0.0, 0.0)):
    chest = (REST_CHEST[0] - breath, REST_CHEST[1], REST_CHEST[2])
    right, g["r"] = hold("Right", REST_HIPS, chest, vadd(REST_GRIP, grip_d), REST_FWD, REST_UP, g["r"])
    return merge_all(body(REST_HIPS, chest, (-6.0 + 0.5 * breath, 18.0, 4.0), rest_legs, g), right,
                     loose_left(REST_HIPS, chest, (-6.0, -8.0, 18.0 + breath)))


def rifle_idle():
    """Low ready, breathing; every few seconds the rifle is swung up onto the
    shoulder and rested there (a pose), then brought back down."""
    g = guesses()
    r0 = rifle_ready(g)
    r1 = rifle_ready(g, chest_d=(-1.2, 0.0, 0.0), grip_d=(0.0, 0.015, 0.0), hd=(4.5, 14.0, 0.0))
    g2 = guesses()
    g2["r"] = (110.0, 10.0, 110.0, 0.0)
    up0 = rifle_rest(g2)
    up1 = rifle_rest(g2, breath=1.5, grip_d=(0.0, 0.03, 0.0))
    # the swing up: the muzzle sweeps up past level as the hand rises
    g3 = guesses()
    mid = merge_all(body(REST_HIPS, (-2.0, -8.0, -1.0), (0.0, 16.0, 2.0), rest_legs, g3),
                    hold("Right", REST_HIPS, (-2.0, -8.0, -1.0), (0.85, -0.05, -0.95), elevated(40.0, -10.0),
                         UP, g3["r"])[0],
                    loose_left(REST_HIPS, (-2.0, -8.0, -1.0), (2.0, -10.0, 30.0)))
    return [
        K(0.0, r0, CUBIC, INOUT), K(1.4, r1, CUBIC, INOUT), K(2.8, r0, CUBIC, INOUT),
        K(3.05, mid, CUBIC, OUT_),  # swung up
        K(3.25, up0, CUBIC, OUT_),  # onto the shoulder: a little bounce as it lands
        K(4.4, up1, CUBIC, INOUT), K(5.6, up0, CUBIC, INOUT),
        K(5.85, mid, CUBIC, INOUT),  # down again
        K(6.15, r0, CUBIC, OUT_),
        K(7.0, r0, CUBIC, INOUT),
    ]


clip("RifleIdle", rifle_idle(), loop=True, priority=IDLE, group="Rifle", label="Idle",
     desc="Low ready (muzzle down across the body, both hands on), breathing; every few seconds the rifle is swung "
          "up and rested on the right shoulder, chin up, weight on one leg, then brought back down.",
     props=[("rifle", [(0.0, "R")])])


# --- draw and holster ---------------------------------------------------------
# Upper body, built on hips facing ahead. The swing: the hand reaches over
# the right shoulder to the grip, pulls the rifle up out of the sling, swings
# it back, up and over the head in one big arc and down in front, then
# spin-cocks it (one forward roll around the lever hand) and lands at low
# ready. DRAW_SWAP_AT: the hand has it (the rifle leaves the back).
RIFLE_DRAW_SWAP_AT = 0.1
RIFLE_DRAW_SECONDS = 0.72


def overhead_swing(g, chest_reach=(-4.0, 6.0, 0.0)):
    """The keyed poses from the hand on the stowed grip to the gun level in
    front: [(pose, (grip, forward, up))]. Upper body on NEUTRAL hips."""
    hips = NEUTRAL
    base = merge(lean(hips, chest_reach), head(4.0, 10.0, 0.0))
    grip, f, u = stowed(base)
    out = []

    def pose(chest, grip, forward, up, hd, left_shape):
        right, g["r"] = hold("Right", hips, chest, grip, forward, up, g["r"])
        return merge_all(lean(hips, chest), head(*hd), right, loose_left(hips, chest, left_shape))

    g["r"] = (150.0, 20.0, 120.0, 0.0)
    out.append(pose(chest_reach, grip, f, u, (4.0, 10.0, 0.0), (-6.0, -12.0, 24.0)))  # hand on the grip
    lift = vadd(grip, (0.1, 0.45, -0.1))
    out.append(pose((-2.0, 8.0, 0.0), lift, f, u, (2.0, 8.0, 0.0), (-2.0, -14.0, 30.0)))  # pulled up
    out.append(pose((2.0, 6.0, 0.0), (0.62, 1.45, -0.05), _unit((0.1, -0.35, 0.93)), _unit((0.0, 0.93, 0.35)),
                    (-6.0, 6.0, 0.0), (10.0, -18.0, 40.0)))  # swung back over the shoulder
    out.append(pose((4.0, 2.0, 0.0), (0.55, 1.75, -0.45), _unit((0.05, 0.85, 0.5)), _unit((0.0, 0.5, -0.85)),
                    (-10.0, 0.0, 0.0), (20.0, -20.0, 50.0)))  # overhead, muzzle at the sky
    out.append(pose((-4.0, -2.0, 0.0), (0.6, 1.1, -1.05), _unit((0.05, 0.75, -0.65)), _unit((0.0, 0.65, 0.75)),
                    (-2.0, 4.0, 0.0), (20.0, -16.0, 50.0)))  # coming over the front
    out.append(pose((-8.0, -6.0, 0.0), (0.72, 0.05, -1.05), FWD, UP, (4.0, 8.0, 0.0), (10.0, -14.0, 40.0)))  # level
    return out, (grip, f, u)


def spin_cock(g, chest, grip, forward, up, hd, hips=NEUTRAL):
    """The four quarter-turn poses of a spin-cock at `grip` (one forward
    roll of the rifle about the hand; the arm drops a little to clear it)."""
    out = []
    for i, (f, u) in enumerate(spin_steps(forward, up)):
        dip = (0.0, -0.06 if i in (0, 1) else 0.0, 0.0)
        right, g["r"] = common.hold("Right", hips, chest, vadd(grip, dip), f, u, g["r"])
        out.append(merge_all(lean(hips, chest), head(*hd), right, loose_left(hips, chest, (12.0, -16.0, 40.0))))
    return out


def draw_long(g, prop):
    swing, _ = overhead_swing(g)
    spin = spin_cock(g, (-8.0, -6.0, 0.0), (0.82, -0.02, -1.0), FWD, UP, (4.0, 8.0, 0.0))
    chest = (-3.0, -14.0, 0.0)
    ready = merge_all(lean(NEUTRAL, chest), head(4.0, 16.0, 0.0),
                      two_hands(NEUTRAL, chest, (0.6, -0.32, -0.92), READY_FWD, UP, g, RIFLE_FOREND))
    s = RIFLE_DRAW_SWAP_AT
    keys = [
        K(0.0, swing[0], LINEAR, IN),
        K(s, swing[0], CUBIC, OUT_),  # hand closed on the grip
        K(s + 0.06, swing[1], LINEAR, IN),  # pulled up out of the sling
        K(s + 0.12, swing[2], LINEAR, IN),  # swung back
        K(s + 0.17, swing[3], LINEAR, IN),  # overhead
        K(s + 0.22, swing[4], LINEAR, IN),  # over the front
        K(s + 0.27, swing[5], LINEAR, IN),  # level: the spin-cock
    ]
    t = s + 0.27
    for p in spin:
        t += 0.045
        keys.append(K(t, p, LINEAR, IN))
    keys.append(K(t + 0.1, ready, CUBIC, OUT_))  # slapped onto the forend at low ready
    keys.append(K(RIFLE_DRAW_SECONDS, ready, LINEAR, IN))
    return keys, [(prop, [(0.0, "stow"), (s, "R")])]


def holster_long(g, prop, open_prop=None):
    """The draw's swing backwards (no spin): from low ready up over the front,
    overhead, back over the shoulder and down into the sling."""
    swing, _ = overhead_swing(g)
    chest = (-3.0, -14.0, 0.0)
    ready = merge_all(lean(NEUTRAL, chest), head(4.0, 16.0, 0.0),
                      two_hands(NEUTRAL, chest, (0.6, -0.32, -0.92), READY_FWD, UP, g, RIFLE_FOREND))
    seat = 0.42
    keys = [
        K(0.0, ready, CUBIC, OUT_),
        K(0.08, swing[5], LINEAR, IN),
        K(0.14, swing[4], LINEAR, IN),
        K(0.2, swing[3], LINEAR, IN),
        K(0.27, swing[2], CUBIC, IN),
        K(0.35, swing[1], LINEAR, IN),
        K(seat, swing[0], LINEAR, IN),  # seated in the sling: the hand lets go
        K(0.52, swing[0], LINEAR, IN),
    ]
    return keys, [(prop, [(0.0, "R"), (seat, "stow")])], seat


keys, props = draw_long(guesses(), "rifle")
clip("RifleDraw", keys, loop=False, priority=ACTION2, only=UPPER, group="Rifle", label="Draw",
     desc="Right hand over the shoulder to the rifle on the back, pulled up out of the sling and swung back, "
          "overhead and down in front in one big arc, spin-cocked (one forward roll around the lever hand), and "
          "slapped onto the forend at low ready.",
     props=props, events=[(RIFLE_DRAW_SWAP_AT + 0.27, "swing", ["rifle", RIFLE_DRAW_SWAP_AT + 0.47])],
     lua=f"swapAt = {RIFLE_DRAW_SWAP_AT}")
keys, props, seat = holster_long(guesses(), "rifle")
clip("RifleHolster", keys, loop=False, priority=ACTION2, only=UPPER, group="Rifle", label="Holster",
     desc="The draw's swing backwards: up over the front, overhead, back over the shoulder and into the sling.",
     props=props, lua=f"swapAt = {seat}")


# --- reload ---------------------------------------------------------------------
RIFLE_RELOAD_SECONDS = 1.62
RIFLE_RELOAD_PUSHES = (0.42, 0.66, 0.9)  # each cartridge goes into the gate


def rifle_reload():
    """Upper body (hips ahead): the rifle comes in to the chest canted right
    side up, the left hand takes three cartridges from the belt and thumbs
    each into the loading gate, then lets go: the rifle is spin-cocked and
    snapped back up onto the aim."""
    g = guesses()
    hips = NEUTRAL
    chest = (-6.0, -20.0, 0.0)
    hd = (14.0, 18.0, 0.0)
    grip = (0.5, 0.05, -0.78)
    fwd = _unit((-0.35, 0.35, -1.0))
    up = rolled(fwd, UP, -75.0)

    def at(left_point, push=0.0, chest_d=0.0):
        c = (chest[0] + chest_d, chest[1], chest[2])
        right, g["r"] = hold("Right", hips, c, grip, fwd, up, g["r"])
        out = merge_all(lean(hips, c), head(*hd), right)
        arm, g["l"] = support("Left", hips, c, left_point, g["l"], palm=(0.0, 0.0, 1.0))
        out.update(arm)
        return out

    gate = in_gun(grip, fwd, up, RIFLE_GATE)
    above = vadd(gate, vscale(_unit(up), -0.0))
    belt = (-0.85, -0.78, -0.35)
    # "up" of the canted rifle points left, so its right side (the gate) faces up
    over = vadd(gate, (0.0, 0.32, 0.12))
    push = vadd(gate, (0.0, 0.08, 0.2))
    keys = [K(0.0, rifle_at("move", guesses()), CUBIC, OUT_)]
    keys.append(K(0.14, at(over), CUBIC, OUT_))  # canted in, gate up
    for n, t in enumerate(RIFLE_RELOAD_PUSHES):
        keys.append(K(t - 0.16, at(belt, chest_d=-2.0), CUBIC, INOUT))  # a cartridge off the belt
        keys.append(K(t - 0.05, at(over), CUBIC, OUT_))
        keys.append(K(t, at(push), CUBIC, OUT_))  # thumbed in
        keys.append(K(t + 0.04, at(push), LINEAR, IN))
    # let go and spin-cock back to the aim
    lchest = (-8.0, -26.0, 0.0)
    spin = spin_cock(g, lchest, (0.75, -0.05, -1.0), FWD, UP, (6.0, 20.0, 0.0))
    level, g["r"] = hold("Right", hips, lchest, (0.75, -0.05, -1.0), FWD, UP, g["r"])
    level = merge_all(lean(hips, lchest), head(6.0, 20.0, 0.0), level, loose_left(hips, lchest, (12.0, -16.0, 40.0)))
    t = RIFLE_RELOAD_PUSHES[-1] + 0.12
    keys.append(K(t, level, CUBIC, OUT_))
    for p in spin:
        t += 0.045
        keys.append(K(t, p, LINEAR, IN))
    aim = rifle_at("move", guesses())
    keys.append(K(t + 0.14, aim, CUBIC, OUT_))  # snapped up onto the aim
    keys.append(K(RIFLE_RELOAD_SECONDS, aim, LINEAR, IN))
    cart = [(0.0, "hide")]
    for t in RIFLE_RELOAD_PUSHES:
        cart += [(t - 0.16, "L"), (t + 0.02, "hide")]
    return keys, cart


keys, cart = rifle_reload()
clip("RifleReload", keys, loop=False, priority=ACTION2, only=UPPER, group="Rifle", label="Reload",
     desc="Rifle canted in to the chest with the loading gate up; the left hand thumbs three cartridges from the "
          "belt into the gate, lets go, and the rifle is spin-cocked and snapped back onto the aim.",
     props=[("rifle", [(0.0, "R")]), ("cartridge", cart)], base="AnimeWalk",
     lua=f"pushes = {{ {', '.join(str(t) for t in RIFLE_RELOAD_PUSHES)} }}")


# --- Lever Rush (Trailboss signature: four quick shots) --------------------------
LEVER_RUSH_SHOTS = (0.1, 0.4, 0.7, 1.0)
LEVER_RUSH_SECONDS = 1.3


def lever_rush():
    """From the hip, one hand: shot, kick, a spin-cock round the lever hand,
    level, shot; four times, the shoulders swapping a little each time. The
    last kick is held, then it lands back at low ready."""
    g = guesses()
    hips = NEUTRAL
    grip = (0.78, -0.12, -1.0)
    keys = []
    hd = (6.0, 10.0, 0.0)

    def level(n):
        chest = (-10.0, -10.0 + (4.0 if n % 2 else -4.0), 0.0)
        right, g["r"] = hold("Right", hips, chest, grip, FWD, UP, g["r"])
        return merge_all(lean(hips, chest), head(*hd), right, loose_left(hips, chest, (24.0, -24.0, 70.0))), chest

    def kick(n):
        chest = (-2.0, -10.0 + (4.0 if n % 2 else -4.0), 0.0)
        f = elevated(24.0)
        right, g["r"] = hold("Right", hips, chest, vadd(grip, (0.0, 0.14, 0.18)), f, pitched(FWD, UP, 24.0)[1], g["r"])
        return merge_all(lean(hips, chest), head(hd[0] - 4, hd[1], 0.0), right,
                         loose_left(hips, chest, (28.0, -28.0, 80.0)))

    first, _ = level(0)
    keys.append(K(0.0, first, CUBIC, OUT_))
    keys.append(K(LEVER_RUSH_SHOTS[0] - 0.01, first, LINEAR, IN))
    for n, t in enumerate(LEVER_RUSH_SHOTS):
        keys.append(K(t + 0.03, kick(n), CUBIC, OUT_))
        if n == len(LEVER_RUSH_SHOTS) - 1:
            keys.append(K(t + 0.14, kick(n), CUBIC, INOUT))  # the last one held
            break
        keys.append(K(t + 0.07, kick(n), LINEAR, IN))
        nxt, chest = level(n + 1)
        spin = spin_cock(g, chest, grip, FWD, UP, hd)
        tt = t + 0.07
        for p in spin:
            tt += 0.04
            keys.append(K(tt, merge(p, {}), LINEAR, IN))
        keys.append(K(LEVER_RUSH_SHOTS[n + 1] - 0.02, nxt, LINEAR, IN))
    chest = (-3.0, -14.0, 0.0)
    ready = merge_all(lean(hips, chest), head(4.0, 16.0, 0.0),
                      two_hands(hips, chest, (0.6, -0.32, -0.92), READY_FWD, UP, guesses(), RIFLE_FOREND))
    keys.append(K(LEVER_RUSH_SECONDS, ready, CUBIC, OUT_))
    return keys


clip("LeverRush", lever_rush(), loop=False, priority=ACTION2, only=UPPER, group="Rifle", label="Lever Rush",
     desc="Trailboss signature, four quick shots from the hip one-handed: each shot kicks, the rifle is spin-cocked "
          "around the lever hand and levelled again, the shoulders swapping a little each time; the last kick is held.",
     props=[("rifle", [(0.0, "R")])], events=[(t, "shot", "rifle") for t in LEVER_RUSH_SHOTS], base="AnimeWalk",
     lua=f"shotsAt = {{ {', '.join(str(t) for t in LEVER_RUSH_SHOTS)} }}")


# --- Steady Breath (Long Stand signature): kneeling, still ---------------------
KNEEL_HIPS = (-4.0, -30.0, 0.0, 0.0, -0.95, 0.0)


def kneel_legs(pelvis, g):
    # right knee down (the foot behind on its toes), left foot flat ahead
    return planted(pelvis, (0.7, 0.6, -30.0, 10.0, -70.0), (-0.12, -0.72, -24.0, -6.0), g)


def steady_at(g, chest_d=(0.0, 0.0, 0.0), grip_d=(0.0, 0.0, 0.0), forward=FWD, up=UP, hd_d=(0.0, 0.0, 0.0), hips=KNEEL_HIPS):
    chest = tuple(RIFLE_CHEST["stand"][i] + chest_d[i] for i in range(3))
    hd = tuple(RIFLE_HEAD["stand"][i] + hd_d[i] for i in range(3))
    grip = vadd((RIFLE_GRIP[0], RIFLE_GRIP[1] + hips[4], RIFLE_GRIP[2]), grip_d)
    return merge_all(body(hips, chest, hd, kneel_legs, g), two_hands(hips, chest, grip, forward, up, g, RIFLE_FOREND))


def steady_aim():
    g = guesses()
    g["right"], g["left"] = (60.0, 4.0, -110.0), (70.0, 4.0, -100.0)
    a = steady_at(g)
    b = steady_at(g, chest_d=(-0.4, 0.0, 0.0), grip_d=(0.0, 0.006, 0.0))
    return [K(0.0, a, CUBIC, INOUT), K(1.6, b, CUBIC, INOUT), K(3.2, a, CUBIC, INOUT)]


STEADY_SHOT_AT = 0.02


def steady_shot():
    """The held breath let go: a huge kick (muzzle thrown 30 degrees up, the
    shoulders rocked back, the head snapped back), held like a freeze frame,
    then the lever worked and down onto the aim again."""
    g = guesses()
    g["right"], g["left"] = (60.0, 4.0, -110.0), (70.0, 4.0, -100.0)
    aim = steady_at(g)
    kick = steady_at(g, chest_d=(14.0, 4.0, 0.0), grip_d=(0.0, 0.25, 0.3), forward=elevated(30.0),
                     up=pitched(FWD, UP, 30.0)[1], hd_d=(-10.0, -4.0, 4.0))
    lever = steady_at(g, grip_d=(0.0, -0.1, -0.05), forward=elevated(-6.0), up=pitched(FWD, UP, -6.0)[1])
    return [
        K(0.0, aim, LINEAR, IN),
        K(0.04, kick, CUBIC, OUT_),
        K(0.22, kick, CUBIC, INOUT),  # freeze frame
        K(0.42, aim, CUBIC, OUT_),
        K(0.52, lever, CUBIC, OUT_),
        K(0.62, aim, CUBIC, INOUT),
        K(0.8, aim, LINEAR, IN),
    ]


clip("SteadyAim", steady_aim(), loop=True, priority=ACTION2, group="Rifle", label="Steady Breath",
     desc="Long Stand signature (hold): down on the right knee, bladed, stock in the shoulder, almost perfectly "
          "still - the sway stops.",
     props=[("rifle", [(0.0, "R")])])
clip("SteadyShot", steady_shot(), loop=False, priority=ACTION3, group="Rifle", label="Steady shot",
     desc="The held breath let go: a huge kick (muzzle up 30 degrees, shoulders and head snapped back) held like "
          "a freeze frame, then the lever, and back down onto the aim.",
     props=[("rifle", [(0.0, "R")])], events=[(STEADY_SHOT_AT, "shot", "rifle")], lua=f"shotAt = {STEADY_SHOT_AT}")


# ================================================================================
# the shotgun (side-by-side double)
# ================================================================================
# Heavier and lower than the rifle: hips sunk, leaning hard into the gun,
# the stock lower in the shoulder. Two shots, then a break-open reload.
SHOTGUN_FOREND = (0.0, -0.04, -0.62)
SHOTGUN_BREECH = (0.0, 0.34, -0.16)  # just behind the open barrels' ends (shotgun_open)
SG_STAND_HIPS = (0.0, -28.0, 0.0, 0.0, -0.3, 0.0)
SG_CHEST = {"stand": (-13.0, -8.0, 0.0), "move": (-12.0, -34.0, 0.0)}
SG_HEAD = {"stand": (10.0, 34.0, -8.0), "move": (10.0, 36.0, -8.0)}
SG_GRIP = (0.4, 0.6, -1.12)


def sg_legs(pelvis, g):
    return planted(pelvis, (0.66, 0.5, -26.0, 6.0), (-0.42, -0.6, -16.0, -4.0), g)


def sg_at(kind, g, chest_d=(0.0, 0.0, 0.0), grip_d=(0.0, 0.0, 0.0), forward=FWD, up=UP, hd_d=(0.0, 0.0, 0.0),
          left=True, hips_d=None):
    pelvis, legs_fn = (SG_STAND_HIPS, sg_legs) if kind == "stand" else (NEUTRAL, None)
    if hips_d is not None:
        pelvis = tuple(pelvis[i] + hips_d[i] for i in range(6))
    chest = tuple(SG_CHEST[kind][i] + chest_d[i] for i in range(3))
    hd = tuple(SG_HEAD[kind][i] + hd_d[i] for i in range(3))
    grip = vadd(SG_GRIP, grip_d)
    if kind == "stand":
        grip = vadd(grip, (0.0, pelvis[4] - SG_STAND_HIPS[4], 0.0))
    return merge_all(body(pelvis, chest, hd, legs_fn, g),
                     two_hands(pelvis, chest, grip, forward, up, g, SHOTGUN_FOREND, left))


def sg_aim(kind):
    g = guesses()
    a = sg_at(kind, g)
    b = sg_at(kind, g, chest_d=(-1.2, 0.0, 0.0), grip_d=(0.0, 0.02, 0.0))
    return [K(0.0, a, CUBIC, INOUT), K(1.1, b, CUBIC, INOUT), K(2.2, a, CUBIC, INOUT)]


SG_SHOT_AT = 0.02
SG_SHOT_SECONDS = 0.6


def sg_shot(kind):
    """A big kick: shoulders thrown back, muzzle flung 38 degrees up, head
    snapped back, held a long beat, then it drops back onto the aim."""
    g = guesses()
    aim = sg_at(kind, g)
    kick = sg_at(kind, g, chest_d=(17.0, 4.0, 0.0), grip_d=(0.03, 0.26, 0.34), forward=elevated(38.0),
                 up=pitched(FWD, UP, 38.0)[1], hd_d=(-12.0, -4.0, 4.0))
    after = sg_at(kind, g, chest_d=(6.0, 1.0, 0.0), grip_d=(0.0, 0.1, 0.12), forward=elevated(12.0),
                  up=pitched(FWD, UP, 12.0)[1], hd_d=(-4.0, 0.0, 0.0))
    return [
        K(0.0, aim, LINEAR, IN),
        K(0.035, kick, CUBIC, OUT_),
        K(0.16, kick, CUBIC, INOUT),  # held
        K(0.3, after, CUBIC, INOUT),
        K(0.44, aim, CUBIC, OUT_),
        K(SG_SHOT_SECONDS, aim, LINEAR, IN),
    ]


for kind, suffix in (("stand", "Stand"), ("move", "")):
    clip("ShotgunAim" + suffix, sg_aim(kind), loop=True, priority=ACTION2,
         only=None if kind == "stand" else UPPER, group="Shotgun", label="Aim" + (" (standing)" if suffix else " (moving)"),
         desc="Low and heavy: hips sunk, bladed, leaning hard into the gun, stock low in the shoulder, left hand on "
              "the forend." + (" Whole body." if suffix else " Upper body over the walk."),
         props=[("shotgun", [(0.0, "R")])], base=None if suffix else "AnimeWalk")
    clip("ShotgunShot" + suffix, sg_shot(kind), loop=False, priority=ACTION3, only=UPPER, group="Shotgun",
         label="Shot" + (" (standing)" if suffix else " (moving)"),
         desc="The kick throws the shoulders back and the muzzle 38 degrees up in two frames, holds a long beat, "
              "and drops back onto the aim.",
         props=[("shotgun", [(0.0, "R")])], events=[(SG_SHOT_AT, "shot", "shotgun")],
         base="ShotgunAim" + suffix if suffix else "AnimeWalk", lua=f"shotAt = {SG_SHOT_AT}")


# --- idle: the cocky shoulder rest ------------------------------------------------
def sg_idle():
    """Barrels resting on the right shoulder, hand beside the jaw, left thumb
    hooked in the belt, weight on one leg; every few seconds the gun is
    lifted off the shoulder and dropped back with a little bounce."""
    g = guesses()
    g["r"] = (110.0, 10.0, 110.0, 0.0)
    hips = (0.0, -10.0, 3.5, -0.1, -0.1, 0.0)

    def pose(breath, lift=0.0, tip=0.0):
        chest = (-1.0 - breath, -12.0, -3.0)
        f, u = pitched(_unit((0.05, 0.9, 0.4)), _unit((0.0, 0.4, -0.9)), tip)
        right, g["r"] = hold("Right", hips, chest, (0.8, 0.95 + lift, -0.45), f, u, g["r"])
        thumb, g["l"] = support("Left", hips, chest, (-0.62, -0.62, -0.42), g["l"], palm=(1.0, 0.0, 0.0))
        return merge_all(body(hips, chest, (-7.0 + 0.5 * breath, 16.0, 5.0), rest_legs, g), right, thumb)

    a, b = pose(0.0), pose(1.5)
    lifted = pose(0.5, 0.18, -22.0)
    return [K(0.0, a, CUBIC, INOUT), K(1.5, b, CUBIC, INOUT), K(3.0, a, CUBIC, INOUT),
            K(3.18, lifted, CUBIC, OUT_), K(3.3, pose(0.3, -0.04), CUBIC, OUT_),  # lifted, dropped back
            K(3.42, a, CUBIC, INOUT), K(4.8, b, CUBIC, INOUT), K(6.0, a, CUBIC, INOUT)]


clip("ShotgunIdle", sg_idle(), loop=True, priority=IDLE, group="Shotgun", label="Idle",
     desc="Cocky: barrels resting on the right shoulder, hand by the jaw, left thumb hooked in the belt, weight on "
          "one leg; every few seconds the gun is lifted off the shoulder and dropped back with a bounce.",
     props=[("shotgun", [(0.0, "R")])])


# --- draw and holster: the rifle's overhead swing, a hard stop ------------------
def sg_draw():
    g = guesses()
    swing, _ = overhead_swing(g)
    chest = (-10.0, -16.0, 0.0)
    stop = merge_all(lean(NEUTRAL, chest), head(8.0, 18.0, 0.0),
                     two_hands(NEUTRAL, chest, (0.62, -0.18, -1.02), FWD, UP, g, SHOTGUN_FOREND))
    settle = merge_all(lean(NEUTRAL, (-4.0, -14.0, 0.0)), head(4.0, 16.0, 0.0),
                       two_hands(NEUTRAL, (-4.0, -14.0, 0.0), (0.6, -0.32, -0.92), READY_FWD, UP, g, SHOTGUN_FOREND))
    s = RIFLE_DRAW_SWAP_AT
    keys = [K(0.0, swing[0], LINEAR, IN), K(s, swing[0], CUBIC, OUT_), K(s + 0.06, swing[1], LINEAR, IN),
            K(s + 0.12, swing[2], LINEAR, IN), K(s + 0.17, swing[3], LINEAR, IN), K(s + 0.22, swing[4], LINEAR, IN),
            K(s + 0.28, stop, LINEAR, IN),  # chopped down level and stopped dead, the left hand slapped on
            K(s + 0.38, stop, CUBIC, INOUT),  # held
            K(0.62, settle, CUBIC, OUT_)]
    return keys, [("shotgun", [(0.0, "stow"), (s, "R")])]


keys, props = sg_draw()
clip("ShotgunDraw", keys, loop=False, priority=ACTION2, only=UPPER, group="Shotgun", label="Draw",
     desc="Over the right shoulder and round overhead like the rifle, then chopped down level and stopped dead with "
          "the left hand slapped onto the forend; held a beat, then low ready.",
     props=props, events=[(RIFLE_DRAW_SWAP_AT + 0.12, "swing", ["shotgun", RIFLE_DRAW_SWAP_AT + 0.28])],
     lua=f"swapAt = {RIFLE_DRAW_SWAP_AT}")
keys, props, seat = holster_long(guesses(), "shotgun")
clip("ShotgunHolster", keys, loop=False, priority=ACTION2, only=UPPER, group="Shotgun", label="Holster",
     desc="Swung up, overhead, back over the shoulder and into the sling.", props=props, lua=f"swapAt = {seat}")


# --- reload: break, shells out, two in, flicked shut -----------------------------
SG_RELOAD_SECONDS = 1.35
SG_OPEN_AT = 0.16  # the gun breaks open (swap to shotgun_open) and the empties fly
SG_SHUT_AT = 0.86  # flicked shut


def sg_reload():
    g = guesses()
    hips = NEUTRAL
    chest = (-10.0, -18.0, 0.0)
    hd = (16.0, 16.0, 0.0)
    grip = (0.58, -0.08, -0.82)
    down = elevated(-32.0, 12.0)
    du = pitched(elevated(0.0, 12.0), UP, -32.0)[1]

    def gun(grip_d=(0.0, 0.0, 0.0), f=down, u=du, left=None, c=chest):
        right, g["r"] = hold("Right", hips, c, vadd(grip, grip_d), f, u, g["r"])
        out = merge_all(lean(hips, c), head(*hd), right)
        if left is None:
            out.update(loose_left(hips, c, (6.0, -12.0, 30.0)))
        else:
            arm, g["l"] = support("Left", hips, c, left, g["l"], palm=(0.0, 0.0, 1.0))
            out.update(arm)
        return out

    breech = in_gun(grip, down, du, SHOTGUN_BREECH)
    belt = (-0.82, -0.8, -0.32)
    aim = sg_at("move", guesses())
    flick_u = pitched(FWD, UP, 20.0)[1]
    keys = [
        K(0.0, aim, CUBIC, OUT_),
        K(SG_OPEN_AT - 0.04, gun((0.0, 0.08, 0.0), left=in_gun(grip, down, du, SHOTGUN_FOREND)), CUBIC, OUT_),
        K(SG_OPEN_AT, gun((0.0, -0.06, 0.0)), CUBIC, OUT_),  # snapped down: it breaks open, the empties fly
        K(SG_OPEN_AT + 0.08, gun(), CUBIC, INOUT),
        K(0.38, gun(left=belt, c=(-12.0, -14.0, 0.0)), CUBIC, INOUT),  # two shells off the belt
        K(0.56, gun(left=vadd(breech, (0.0, 0.2, 0.15))), CUBIC, OUT_),
        K(0.64, gun(left=breech), CUBIC, OUT_),  # pushed home
        K(0.7, gun(left=breech), LINEAR, IN),
        K(SG_SHUT_AT - 0.06, gun((0.0, -0.05, 0.02)), CUBIC, IN),  # a dip...
        K(SG_SHUT_AT, gun((0.0, 0.12, -0.05), f=elevated(20.0), u=flick_u), CUBIC, OUT_),  # ...flicked up shut
        K(SG_SHUT_AT + 0.1, gun((0.0, 0.12, -0.05), f=elevated(20.0), u=flick_u), CUBIC, INOUT),
        K(1.12, aim, CUBIC, OUT_),
        K(SG_RELOAD_SECONDS, aim, LINEAR, IN),
    ]
    props = [("shotgun", [(0.0, "R"), (SG_OPEN_AT, "hide"), (SG_SHUT_AT, "R")]),
             ("shotgun_open", [(0.0, "hide"), (SG_OPEN_AT, "R"), (SG_SHUT_AT, "hide")]),
             ("shell", [(0.0, "hide"), (0.38, "L"), (0.66, "hide")])]
    return keys, props


keys, props = sg_reload()
clip("ShotgunReload", keys, loop=False, priority=ACTION2, only=UPPER, group="Shotgun", label="Reload",
     desc="Snapped down so it breaks open and the empties fly, two shells from the belt pushed home, then a dip and a "
          "one-handed upward flick that slams it shut, held, back on the aim.",
     props=props, events=[(SG_OPEN_AT, "eject", "shotgun_open"), (SG_SHUT_AT, "snap", "shotgun")], base="AnimeWalk",
     lua=f"openAt = {SG_OPEN_AT}, shutAt = {SG_SHUT_AT}")


# --- Both Barrels (Messenger Gun signature) --------------------------------------
BOTH_BARRELS_AT = 0.16
BOTH_BARRELS_SECONDS = 1.0


def both_barrels():
    """Sink and brace, both barrels at once: the whole body is thrown back
    (hips shoved back over the rear foot), muzzle up 55 degrees, held as a
    freeze frame; then it rocks forward onto the aim."""
    g = guesses()
    aim = sg_at("stand", g)
    brace = sg_at("stand", g, chest_d=(-8.0, -2.0, 0.0), grip_d=(0.0, -0.1, 0.08),
                  hips_d=(0, 0, 0, 0.0, -0.16, 0.0), hd_d=(4.0, 0.0, 0.0))
    blown = sg_at("stand", g, chest_d=(26.0, 6.0, 0.0), grip_d=(0.05, 0.45, 0.5), forward=elevated(55.0),
                  up=pitched(FWD, UP, 55.0)[1], hd_d=(-18.0, -6.0, 6.0), hips_d=(6.0, 0, 0, 0.0, -0.06, 0.26))
    rock = sg_at("stand", g, chest_d=(-6.0, -1.0, 0.0), grip_d=(0.0, -0.06, 0.0),
                 hips_d=(-2.0, 0, 0, 0.0, -0.1, -0.05))
    t = BOTH_BARRELS_AT
    return [
        K(0.0, aim, CUBIC, OUT_),
        K(t - 0.03, brace, CUBIC, OUT_),  # sunk and braced
        K(t, brace, LINEAR, IN),
        K(t + 0.04, blown, CUBIC, OUT_),  # both barrels: thrown back
        K(t + 0.3, blown, CUBIC, INOUT),  # freeze frame
        K(t + 0.52, rock, CUBIC, INOUT),  # rocks forward
        K(BOTH_BARRELS_SECONDS, aim, CUBIC, INOUT),
    ]


clip("BothBarrels", both_barrels(), loop=False, priority=ACTION4, group="Shotgun", label="Both Barrels",
     desc="Messenger Gun signature: sink and brace, both barrels at once; the whole body is thrown back over the rear "
          "foot, muzzle flung 55 degrees up, held as a freeze frame, then it rocks forward onto the aim.",
     props=[("shotgun", [(0.0, "R")])],
     events=[(BOTH_BARRELS_AT, "shot", "shotgun"), (BOTH_BARRELS_AT, "blast", "shotgun")],
     lua=f"shotAt = {BOTH_BARRELS_AT}")


# --- Point Blank (Sawed-Off signature): lunge and fire ---------------------------
POINT_BLANK_AT = 0.3
POINT_BLANK_SECONDS = 1.05


def point_blank():
    """One hand. Coil: low, the sawed-off pulled back by the ribs, the left
    hand reaching ahead. Lunge: a deep step on the right foot, the gun
    thrust out at arm's length into the target. Both barrels: the arm is
    thrown up over the head and held; then recover to a ready crouch."""
    g = guesses()

    def pose(pelvis, chest, grip, f, u, hd, left_shape, feet_spec):
        right, g["r"] = hold("Right", pelvis, chest, grip, f, u, g["r"])
        out = merge_all(body(pelvis, chest, hd, None, g), right,
                        merge(shaped("Left", pelvis, chest, left_shape), {"LeftHand": P(rx=-10)}))
        out.update(planted(pelvis, feet_spec[0], feet_spec[1], g))
        return out

    wide = ((0.62, 0.1, -8.0, 0.0), (-0.56, -0.15, 6.0, 0.0))
    lunge = ((0.5, -1.05, -6.0, 0.0), (-0.55, 0.85, 4.0, 2.0, -40.0))
    ready = pose((0.0, -6.0, 0.0, 0.0, -0.22, 0.0), (-8.0, 0.0, 0.0), (0.72, -0.2, -0.9), FWD, UP, (6.0, 4.0, 0.0),
                 (10.0, -14.0, 50.0), wide)
    coil = pose((0.0, 18.0, 0.0, 0.0, -0.55, 0.1), (-18.0, 14.0, 0.0), (0.95, -0.25, -0.5), FWD, UP,
                (12.0, -24.0, 0.0), (70.0, -10.0, 20.0), wide)
    thrust = pose((-8.0, -26.0, 0.0, 0.0, -0.75, -0.45), (-18.0, -12.0, 0.0), (0.4, 0.25, -2.25), FWD, UP,
                  (16.0, 30.0, 0.0), (-40.0, -30.0, 30.0), lunge)
    f_up, u_up = pitched(FWD, UP, 72.0)
    blown = pose((-4.0, -26.0, 0.0, 0.0, -0.72, -0.35), (-6.0, -12.0, 0.0), (0.55, 1.15, -1.55), f_up, u_up,
                 (4.0, 28.0, 0.0), (-46.0, -30.0, 30.0), lunge)
    t = POINT_BLANK_AT
    return [
        K(0.0, ready, CUBIC, OUT_),
        K(0.16, coil, CUBIC, OUT_),  # coiled
        K(t - 0.07, coil, CUBIC, IN),
        K(t - 0.01, thrust, CUBIC, OUT_),  # the lunge
        K(t, thrust, LINEAR, IN),
        K(t + 0.04, blown, CUBIC, OUT_),  # both barrels: arm thrown up
        K(t + 0.28, blown, CUBIC, INOUT),  # held
        K(t + 0.5, thrust, CUBIC, INOUT),
        K(POINT_BLANK_SECONDS, ready, CUBIC, INOUT),
    ]


clip("PointBlank", point_blank(), loop=False, priority=ACTION4, group="Shotgun", label="Point Blank",
     desc="Sawed-Off signature, one-handed: coil low with the gun pulled back by the ribs, lunge on a deep step with "
          "the gun thrust out at arm's length, both barrels; the arm is thrown up over the head and held, then a "
          "ready crouch. (The forward travel is the simulation's; the clip's feet stay put.)",
     props=[("sawedoff", [(0.0, "R")])],
     events=[(POINT_BLANK_AT, "shot", "sawedoff"), (POINT_BLANK_AT, "blast", "sawedoff")],
     lua=f"shotAt = {POINT_BLANK_AT}")


# --- Shockwave (Crater Thunder legendary): fired into the ground ----------------
SHOCKWAVE_AT = 0.42
SHOCKWAVE_SECONDS = 1.3


def shockwave():
    """The gun raised high in both hands, then slammed muzzle-down into the
    ground in front of the feet as the body drops into a deep crouch; the
    blast throws the body up onto its toes with the gun flung up overhead;
    it lands back in a crouch and stands to the aim."""
    g = guesses()
    g["right"], g["left"] = (40.0, 4.0, -80.0), (40.0, 4.0, -80.0)

    def pose(pelvis, chest, grip, f, u, hd, feet_pitch=0.0):
        right, g["r"] = hold("Right", pelvis, chest, grip, f, u, g["r"])
        out = merge_all(body(pelvis, chest, hd, None, g), right)
        arm, g["l"] = support("Left", pelvis, chest, in_gun(grip, f, u, SHOTGUN_FOREND), g["l"])
        out.update(arm)
        out.update(planted(pelvis, (0.72, 0.1, -10.0, -6.0, feet_pitch), (-0.72, 0.1, 10.0, -6.0, feet_pitch), g))
        return out

    aim = sg_at("stand", guesses())
    f_hi, u_hi = pitched(FWD, UP, 80.0)
    high = pose((0.0, 0.0, 0.0, 0.0, -0.1, 0.0), (6.0, 0.0, 0.0), (0.4, 2.15, -0.3), f_hi, u_hi, (-14.0, 0.0, 0.0))
    f_dn, u_dn = pitched(FWD, UP, -78.0)
    slam = pose((10.0, 0.0, 0.0, 0.0, -1.05, 0.0), (-30.0, 0.0, 0.0), (0.3, -1.45, -1.05), f_dn, u_dn,
                (22.0, 0.0, 0.0))
    f_fl, u_fl = pitched(FWD, UP, 100.0)
    flung = pose((-4.0, 0.0, 0.0, 0.0, -0.06, 0.0), (12.0, 0.0, 0.0), (0.4, 2.15, 0.1), f_fl, u_fl,
                 (-20.0, 0.0, 0.0), feet_pitch=-30.0)
    land = pose((6.0, 0.0, 0.0, 0.0, -0.7, 0.0), (-16.0, 0.0, 0.0), (0.5, -0.5, -1.45), elevated(-20.0),
                pitched(FWD, UP, -20.0)[1], (10.0, 0.0, 0.0))
    t = SHOCKWAVE_AT
    return [
        K(0.0, aim, CUBIC, OUT_),
        K(0.22, high, CUBIC, OUT_),  # raised high
        K(t - 0.1, high, CUBIC, IN),
        K(t - 0.01, slam, CUBIC, OUT_),  # slammed down
        K(t, slam, LINEAR, IN),
        K(t + 0.06, flung, CUBIC, OUT_),  # the blast throws it all up
        K(t + 0.26, flung, CUBIC, INOUT),  # held at the top
        K(t + 0.44, land, CUBIC, IN),  # back down
        K(t + 0.62, land, CUBIC, INOUT),
        K(SHOCKWAVE_SECONDS, aim, CUBIC, INOUT),
    ]


clip("Shockwave", shockwave(), loop=False, priority=ACTION4, group="Shotgun", label="Shockwave",
     desc="Crater Thunder (starsteel legendary): the gun raised high, slammed muzzle-down into the ground as the body "
          "drops into a deep crouch; the blast throws the body up onto its toes with the gun flung overhead, held, "
          "then it lands in a crouch and comes back to the aim.",
     props=[("shotgun", [(0.0, "R")])],
     events=[(SHOCKWAVE_AT, "shot", "shotgun"), (SHOCKWAVE_AT, "ground", "shotgun")],
     lua=f"shotAt = {SHOCKWAVE_AT}")


# --- the carry: low ready over the walk (2026-12-02) -----------------------------
# The game plays these with the long gun out but down while the legs walk, run,
# crouch or hang in the air (Shared/Movement/Animate): the walk's own arm swing
# would otherwise swing the gun about. Upper body on the walk's hips (NEUTRAL),
# both hands on the gun, the muzzle down and forward. The pose is the one the
# draws and Lever Rush end on, so the hand-overs match; only a small bob and
# breath move, slow and slight so it never fights the stride it is laid over
# (it plays at its own speed, not the walk's).
CARRY_SECONDS = 1.2


def carry(forend, grip=(0.6, -0.32, -0.92), chest=(-3.0, -14.0, 0.0), hd=(4.0, 16.0, 0.0)):
    g = guesses()

    def at(lift=0.0, breath=0.0, sway=0.0):
        c = (chest[0] - breath, chest[1] + sway, chest[2])
        return merge_all(lean(NEUTRAL, c), head(hd[0] + 0.5 * breath, hd[1] - sway, hd[2]),
                         two_hands(NEUTRAL, c, vadd(grip, (0.0, lift, 0.0)), READY_FWD, UP, g, forend))

    a = at()
    b = at(lift=-0.025, breath=1.0, sway=1.5)
    return [K(0.0, a, CUBIC, INOUT), K(CARRY_SECONDS / 2, b, CUBIC, INOUT), K(CARRY_SECONDS, a, CUBIC, INOUT)]


clip("RifleCarry", carry(RIFLE_FOREND), loop=True, priority=ACTION2, only=UPPER, group="Rifle", label="Carry",
     desc="Low ready over the walk: both hands on, the stock by the right hip, the muzzle down and forward; a slight "
          "bob and breath. Upper body, built on the walk's hips; the pose the draw and Lever Rush end on.",
     props=[("rifle", [(0.0, "R")])], base="AnimeWalk")
clip("ShotgunCarry", carry(SHOTGUN_FOREND), loop=True, priority=ACTION2, only=UPPER, group="Shotgun", label="Carry",
     desc="Low ready over the walk, as the draw settles: both hands on, the muzzle down and forward; a slight bob "
          "and breath. Upper body, built on the walk's hips.",
     props=[("shotgun", [(0.0, "R")])], base="AnimeWalk")
