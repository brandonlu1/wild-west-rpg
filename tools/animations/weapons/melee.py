"""Melee and thrown: the Bowie knife, the cavalry saber, bare knuckles,
dynamite and throwing knives (2026-12-01).

Every pose is a `state` (a dict of plain numbers) built into joint angles by
`build`, so swings can be sampled between two states: the blade's direction
is lerped as (yaw, pitch) angles, which sweeps a real arc, and the grip is
placed relative to its shoulder, so it rides the torso's turn. During a
swing the blade's spine is set to trail its motion (the edge leads).

State fields:
  pel    LowerTorso (rx, ry, rz, x, y, z)       chest  UpperTorso (rx, ry, rz)
  hd     Head (rx, ry, rz)
  rf/lf  feet: (x, z, toe yaw, thigh turn, lift, sole pitch), ankles in
         root space (the left given as it really is), thigh turn the
         right-leg way (- toes out), lift above the ground, pitch - = heel up
  grip   right hand holding something: offset of its grip point from the
         right shoulder (root space); bl = (yaw, pitch) of the grip's -Z
         (yaw + to the left, pitch + up); up = the item's +Y hint
  rw     right hand empty: wrist offset from the right shoulder; rh hand pose
  lw     left wrist offset from the left shoulder; lh hand pose

Anime rules (see longguns.py): anticipation, a snap through the swing in
two or three frames, a held follow-through, then a settle. Hips and
shoulders drive every swing.
"""
import math

from common import (P, ZERO, NEUTRAL, PROPS, RIG, merge, matrix, clip, fk, lean, hold, reach, leg_at, sole_height,
                    grip_frame, vadd, vsub, vscale, dot, _apply, _mul, _transpose, _euler, _unit,
                    LINEAR, CUBIC, IN, OUT_, INOUT, IDLE, ACTION, ACTION2, UPPER)


# --- building blocks ---------------------------------------------------------------

def bdir(yaw, pitch):
    """Unit direction: yaw 0 straight ahead (-Z), + to the left; pitch + up."""
    y, p = math.radians(yaw), math.radians(pitch)
    return (-math.sin(y) * math.cos(p), math.sin(p), -math.cos(y) * math.cos(p))


def shoulder(side, pelvis, chest):
    parts = fk(lean(pelvis, chest))
    R, p = parts["UpperTorso"]
    return vadd(p, _apply(R, RIG["joints"][side + "UpperArm"]["c0"]))


def foot(side, pelvis, f, g):
    x, z, yaw, turn, lift, pitch = (tuple(f) + (0.0, 0.0, 0.0, 0.0))[:6]
    ankle = (x, sole_height(pitch) + lift, z)
    try:
        return leg_at(side, pelvis, ankle, turn, g, (pitch, yaw, 0.0))
    except ValueError:
        # out of reach: let the foot come up toward the hip until it reaches
        for k in range(1, 12):
            try:
                return leg_at(side, pelvis, (x, ankle[1] + 0.05 * k, z), turn, g, (pitch, yaw, 0.0))
            except ValueError:
                continue
        raise


# --- arms that keep the wrist straight --------------------------------------------
# common.hold points the item exactly but lets the arm solver pick any forearm
# direction, so a blade can end up at 90+ degrees to the forearm. Here the
# elbow is put first: it must sit an upper arm from the shoulder and a
# forearm behind the wrist, which leaves a circle of places; the one that
# lines the forearm up best with the item (nudged toward `flare`, outward and
# down, where elbows naturally sit) is taken, and the four arm angles are
# fitted to that elbow and wrist. The hand then turns the little that's left.

import make_clips as _mc  # noqa: E402
from common import _solve4, mirror, point_hand  # noqa: E402

LU = math.hypot(_mc.RIG_UPPER_ARM[0], _mc.RIG_UPPER_ARM[1])
LF = _mc.RIG_FOREARM
GRIP_BACK = 0.289  # the grip point past the wrist, along the hand
ARM_MISS = []  # studs: how far the fitted elbow+wrist ended from the asked ones


def _points(total, pelvis, q):
    waist = _mc._pelvis_point(pelvis, _mc.RIG_WAIST)
    S = vadd(waist, _apply(matrix(*total), _mc.RIG_SHOULDER))
    Ru = matrix(q[0], q[3], q[1])
    E = vadd(S, _apply(Ru, _mc.RIG_UPPER_ARM))
    W = vadd(E, _apply(_mul(Ru, matrix(q[2], 0.0, 0.0)), (0.0, -LF, 0.0)))
    return S, E, W


def _fit(total, pelvis, E, W, start):
    q = list(start)
    for _ in range(40):
        _, e, w = _points(total, pelvis, q)
        res = vsub(E, e) + vsub(W, w)
        err = math.sqrt(sum(r * r for r in res))
        if err < 1e-4:
            break
        J = []
        for k in range(4):
            n = list(q)
            n[k] += 1e-3
            _, e2, w2 = _points(total, pelvis, n)
            J.append([v / 1e-3 for v in vsub(e2, e) + vsub(w2, w)])
        A = [[sum(J[a][i] * J[b][i] for i in range(6)) + (1e-4 if a == b else 0.0) for b in range(4)] for a in range(4)]
        y = [sum(J[a][i] * res[i] for i in range(6)) for a in range(4)]
        dq = _solve4(A, y)
        big = max(abs(v) for v in dq) or 1.0
        s = min(1.0, 20.0 / big)
        q = [q[k] + s * dq[k] for k in range(4)]
        q[2] = max(2.0, min(150.0, q[2]))
    _, e, w = _points(total, pelvis, q)
    return q, math.sqrt(sum(r * r for r in vsub(E, e) + vsub(W, w)))


def aligned(side, pelvis, chest, grip, f, up, guess, flare=(0.45, -1.0, 0.35)):
    """Arm + hand: the grip point on `grip`, the grip's -Z along `f`, its +Y
    toward `up`, forearm lined up with `f` as nearly as the arm allows.
    Returns (entries, shape)."""
    real = (pelvis, chest, f, up)
    if side == "Left":
        pelvis = (pelvis[0], -pelvis[1], -pelvis[2], -pelvis[3], pelvis[4], pelvis[5])
        chest = (chest[0], -chest[1], -chest[2])
        grip, f = (-grip[0], grip[1], grip[2]), (None if f is None else (-f[0], f[1], f[2]))
    free = f is None  # an empty hand: it just carries on the forearm's line; `grip` is then the wrist
    f = None if free else _unit(f)
    total = _mc.whole_chest(pelvis, chest)
    S, _, _ = _points(total, pelvis, (0.0, 0.0, 0.0, 0.0))
    W = list(grip) if free else vsub(grip, vscale(f, GRIP_BACK))
    axis = vsub(W, S)
    c = math.sqrt(dot(axis, axis))
    # the R15 upper arm's elbow sits off its own axis, so the arm never quite
    # straightens: shoulder-to-wrist runs from about 0.64 (bent 150) to 1.657
    reach_max = math.hypot(_mc.RIG_UPPER_ARM[0], -_mc.RIG_UPPER_ARM[1] + LF) - 0.02
    c2 = max(0.7, min(reach_max, c))
    n = _unit(axis)
    W = vadd(S, vscale(n, c2))
    a = (c2 * c2 + LU * LU - LF * LF) / (2 * c2)
    r = math.sqrt(max(0.0, LU * LU - a * a))
    fp = [0.0, 0.0, 0.0] if free else vsub(f, vscale(n, dot(f, n)))
    hp = vsub(flare, vscale(n, dot(flare, n)))
    d = vadd(vscale(_unit(fp), -1.0) if dot(fp, fp) > 1e-8 else [0.0, 0.0, 0.0],
             vscale(_unit(hp), 0.35) if dot(hp, hp) > 1e-8 else [0.0, 0.0, 0.0])
    d = _unit(d) if dot(d, d) > 1e-8 else _unit(hp)
    E = vadd(vadd(S, vscale(n, a)), vscale(d, r))
    best = None
    for st in (tuple(guess) + (0.0,) * (4 - len(guess)), (60.0, 0.0, 60.0, 0.0), (10.0, 30.0, 90.0, -30.0),
               (90.0, -40.0, 30.0, 40.0), (140.0, 10.0, 60.0, 0.0)):
        q, err = _fit(total, pelvis, E, W, st[:4])
        if best is None or err < best[1]:
            best = (q, err)
        if err < 1e-3:
            break
    q = best[0]
    ARM_MISS.append(best[1])
    upper = _euler(_mul(_transpose(matrix(*total)), matrix(q[0], q[3], q[1])))
    entries = {"RightUpperArm": P(rx=upper[0], ry=upper[1], rz=upper[2]), "RightLowerArm": P(rx=q[2])}
    if side == "Left":
        entries = mirror(entries)
    pel_r, chest_r, f_r, up_r = real
    if free:
        hand = {}
        return merge(entries, hand), tuple(q)
    hand = point_hand(merge(lean(pel_r, chest_r), entries), side, f_r, up_r)
    return merge(entries, hand), tuple(q)


def _empty_hand(side, s, key, pel, chest, g, gk):
    """An empty hand: wrist offset `key` from its shoulder; its line along
    s[key+'d'] (yaw, pitch) when given, else straight out from the shoulder."""
    sh = shoulder(side, pel, chest)
    W = vadd(sh, s[key])
    if key + "d" in s:
        f = bdir(*s[key + "d"])
        up = (0.0, 0.0, -1.0) if abs(f[1]) > 0.9 else (0.0, 1.0, 0.0)
        arm, g[gk] = aligned(side, pel, chest, vadd(W, vscale(f, GRIP_BACK)), f, up, g[gk])
    else:
        arm, g[gk] = aligned(side, pel, chest, W, None, None, g[gk])
    extra = s.get("rh" if side == "Right" else "lh", (0.0, 0.0, 0.0))
    return merge(arm, {side + "Hand": P(*extra)})


def build(s, g):
    pel, chest = tuple(s["pel"]), tuple(s["chest"])
    out = merge(lean(pel, chest), {"Head": P(*s.get("hd", (0, 0, 0)))},
                foot("Right", pel, s["rf"], g), foot("Left", pel, s["lf"], g))
    sh_r = shoulder("Right", pel, chest)
    if "grip" in s:
        arm, g["r"] = aligned("Right", pel, chest, vadd(sh_r, s["grip"]), bdir(*s["bl"]), s["up"], g["r"])
    else:
        arm = _empty_hand("Right", s, "rw", pel, chest, g, "r")
    out = merge(out, arm)
    return merge(out, _empty_hand("Left", s, "lw", pel, chest, g, "l"))


def guesses():
    return {"right": (20.0, 4.0, -40.0), "left": (20.0, 4.0, -40.0),
            "r": (40.0, 10.0, 60.0, 0.0), "l": (20.0, 10.0, 30.0, 0.0)}


def lerp(a, b, u):
    """Every field of state a toward b."""
    out = {}
    for k in set(a) | set(b):
        va, vb = a.get(k, b.get(k)), b.get(k, a.get(k))
        if isinstance(va, (tuple, list)):
            out[k] = tuple(x + (y - x) * u for x, y in zip(va, vb))
        else:
            out[k] = va
    return out


def with_(s, **kw):
    out = dict(s)
    out.update(kw)
    return out


def swing_states(a, b, n, curve=None):
    """n+1 states from a to b (both included), the blade's spine trailing its
    motion. `curve` bends the grip's path: an extra offset added at the
    middle of the swing (studs, root space)."""
    out = []
    for i in range(n + 1):
        u = i / n
        s = lerp(a, b, u)
        if curve:
            k = math.sin(math.pi * u)
            s["grip" if "grip" in s else "rw"] = tuple(v + c * k for v, c in zip(s["grip" if "grip" in s else "rw"], curve))
        if "bl" in s:
            e = 0.02
            d0 = bdir(*lerp(a, b, max(0.0, u - e))["bl"])
            d1 = bdir(*lerp(a, b, min(1.0, u + e))["bl"])
            back = vsub(d0, d1)
            if math.sqrt(dot(back, back)) > 1e-6:
                s["up"] = tuple(_unit(back))
        out.append(s)
    return out


def keys_of(spec):
    """spec: [(t, state, style, direction)] -> clip keys, guesses carried."""
    g = guesses()
    return [(round(t, 4), build(s, g), st, d) for t, s, st, d in spec]


def swing(spec, t0, t1, a, b, n=4, curve=None):
    """Append a fast LINEAR sweep from a (at t0) to b (at t1). Returns b as
    it was sampled (its spine set by the motion), for holding."""
    states = swing_states(a, b, n, curve)
    for i, s in enumerate(states):
        spec.append((t0 + (t1 - t0) * i / n, s, LINEAR, IN))
    return states[-1]


def stow_from(pose, side, part, flip=None):
    """A stow spot (part, pos, rot) that puts an item exactly where `side`'s
    grip holds it in `pose` (optionally turned by `flip`, rx ry rz)."""
    parts = fk(pose)
    Rg, pg = grip_frame(parts, side)
    if flip:
        Rg = _mul(Rg, matrix(*flip))
    Rp, pp = parts[part]
    pos = _apply(_transpose(Rp), vsub(pg, pp))
    rot = _euler(_mul(_transpose(Rp), Rg))
    return (part, tuple(round(v, 4) for v in pos), tuple(round(v, 3) for v in rot))


def at_point(s, point):
    """State s with its right grip placed on `point` (root space)."""
    sh = shoulder("Right", tuple(s["pel"]), tuple(s["chest"]))
    return with_(s, grip=tuple(vsub(point, sh)))


def ahead(s, dist, dy=0.0, side=0.0):
    """An offset from the shoulder `dist` along the way the chest faces (hips
    plus chest turn), `dy` up, `side` to the chest's right."""
    yaw = s["pel"][1] + s["chest"][1]
    f = bdir(yaw, 0.0)
    r = (math.cos(math.radians(yaw)), 0.0, -math.sin(math.radians(yaw)))
    return tuple(f[i] * dist + r[i] * side + (dy if i == 1 else 0.0) for i in range(3))


def tip_of(keys, t, side, local):
    """Root-space position of a point in `side`'s grip space at the key at t
    (for hit events: the blade's tip, the fist)."""
    from common import grip_point
    pose = min(keys, key=lambda k: abs(k[0] - t))[1]
    return tuple(round(v, 2) for v in grip_point(fk(pose), side, local))


FIST = (0.0, 0.0, -0.25)  # the front of a closed hand, in its grip space


# --- the Bowie knife: reverse grip -------------------------------------------------
# A big Bowie, drawn chunky so it reads against the blocky arms. In the
# reverse grip it juts out of the little-finger side, KNIFE_TILT degrees off
# the forearm's line toward the grip's -Y: on R15 the forearm is a full stud
# thick, so a blade lying back along it is buried inside it. The fist leads
# and the steel trails it. The game model must match.

def _tipped(boxes, rx):
    out = []
    R = matrix(rx, 0.0, 0.0)
    for size, centre, rot, colour in boxes:
        out.append((size, tuple(_apply(R, centre)), (rot[0] + rx, rot[1], rot[2]), colour))
    return out


KNIFE_TILT = 65.0
_BOWIE = [((0.16, 0.24, 0.48), (0, 0, 0.0), (0, 0, 0), (112, 66, 36)),
          ((0.44, 0.12, 0.08), (0, 0.02, 0.27), (0, 0, 0), (222, 170, 58)),
          ((0.08, 0.3, 1.0), (0, 0.0, 0.8), (0, 0, 0), (196, 204, 214)),
          ((0.08, 0.17, 0.3), (0, -0.06, 1.38), (28, 0, 0), (196, 204, 214))]
PROPS["knife_rev"] = dict(PROPS["knife_rev"])
PROPS["knife_rev"]["boxes"] = [_BOWIE[0]] + _tipped(_BOWIE[1:], KNIFE_TILT)
PROPS["knife_rev"]["tip"] = tuple(_apply(matrix(KNIFE_TILT, 0.0, 0.0), (0, -0.08, 1.5)))
KNIFE_TIP = tuple(_apply(matrix(KNIFE_TILT, 0.0, 0.0), (0, -0.04, 0.75)))  # mid-blade: where a reverse-grip cut lands

KNIFE = dict(
    pel=(0.0, -25.0, 0.0, 0.0, -0.5, 0.0), chest=(-10.0, 6.0, 0.0), hd=(10.0, 19.0, -2.0),
    rf=(0.85, 0.38, -32.0, 0.0), lf=(-0.62, -0.58, -14.0, -6.0),
    grip=(0.05, -0.5, -0.8), bl=(-8.0, 48.0), up=(0.0, 0.0, 1.0),
    lw=(0.5, -0.12, -1.15), lh=(-14.0, 0.0, -10.0),
)


def knife_idle():
    def at(b):
        s = with_(KNIFE, pel=(0.0, -25.0, 0.4 * b, 0.0, -0.5 - 0.03 * b, 0.0), chest=(-10.0 - 1.5 * b, 6.0, -0.4 * b),
                  hd=(10.0 + 0.6 * b, 19.0, -2.0))
        s["lw"] = (0.5, -0.12 + 0.03 * b, -1.15)
        return s
    return keys_of([(0.0, at(0), CUBIC, INOUT), (1.5, at(1), CUBIC, INOUT), (3.0, at(0), CUBIC, INOUT)])


clip("KnifeIdle", knife_idle(), loop=True, priority=IDLE, group="Knife", label="Idle",
     desc="Bowie knife in a reverse grip: low crouch, left side toward the target, knife fist low and forward by "
          "the right hip with the blade jutting back out of it, left hand open out in front as a guard. Breathing.",
     props=[("knife_rev", [(0.0, "R")])])


def knife_slash1():
    """Reverse-grip hook: the fist cocked back by the right hip, then whipped
    round to the left at chest height, the steel trailing it through the cut,
    and the arm held out along the way the chest now faces."""
    wind = with_(KNIFE, pel=(0.0, -38.0, 0.0, 0.0, -0.58, 0.06), chest=(-8.0, -20.0, 4.0), hd=(8.0, 50.0, 0.0),
                 bl=(-60.0, 30.0), lw=(0.45, 0.0, -1.0))
    wind = with_(wind, grip=(0.35, -0.35, 0.05))
    through = with_(KNIFE, pel=(0.0, 14.0, 0.0, 0.0, -0.62, -0.12), chest=(-16.0, 34.0, -4.0), hd=(10.0, -42.0, 0.0),
                    bl=(70.0, 8.0), lw=(0.6, -0.55, 0.0))
    through = with_(through, grip=ahead(through, 1.35, -0.25, 0.25))
    spec = [(0.0, KNIFE, CUBIC, OUT_), (0.09, wind, LINEAR, IN)]
    end = swing(spec, 0.10, 0.155, wind, through, 4, curve=(0.0, 0.15, -0.5))
    spec += [(0.3, end, CUBIC, INOUT), (0.5, KNIFE, CUBIC, INOUT)]
    return keys_of(spec)


def knife_slash2():
    """Backhand rising cut: a dip to the left with the fist down by the left
    knee, then it rips up and out to the right, the hips snapping back."""
    wind = with_(KNIFE, pel=(0.0, 8.0, 0.0, 0.0, -0.72, 0.0), chest=(-22.0, 30.0, 6.0), hd=(14.0, -25.0, 0.0),
                 bl=(80.0, -35.0), lw=(0.55, -0.55, 0.05))
    wind = with_(wind, grip=ahead(wind, 1.0, -0.95, -0.15))
    through = with_(KNIFE, pel=(0.0, -42.0, 0.0, 0.0, -0.46, 0.0), chest=(-4.0, -24.0, -6.0), hd=(2.0, 55.0, 0.0),
                    bl=(-70.0, 55.0), lw=(0.35, -0.1, -1.05))
    through = with_(through, grip=(0.55, 0.45, -0.85))
    spec = [(0.0, KNIFE, CUBIC, OUT_), (0.1, wind, LINEAR, IN)]
    end = swing(spec, 0.11, 0.165, wind, through, 4, curve=(0.1, -0.1, -0.5))
    spec += [(0.3, end, CUBIC, INOUT), (0.52, KNIFE, CUBIC, INOUT)]
    return keys_of(spec)


def knife_stab3():
    """The finisher: rise with the fist high (icepick), the left foot lunges,
    and the blade is driven down and forward, held, then the step comes back."""
    rise = with_(KNIFE, pel=(4.0, -18.0, 0.0, 0.0, -0.28, 0.1), chest=(8.0, 0.0, 0.0), hd=(-4.0, 14.0, 0.0),
                 grip=(-0.2, 0.85, -0.3), bl=(0.0, 85.0), up=(0.0, 0.0, 1.0), lw=(0.55, 0.15, -0.85),
                 lh=(-30.0, 0.0, -10.0))
    lunge = with_(KNIFE, pel=(-8.0, -12.0, 0.0, 0.0, -0.92, -0.55), chest=(-26.0, 10.0, 0.0), hd=(22.0, 8.0, 0.0),
                  rf=(0.85, 0.38, -32.0, 0.0, 0.0, -35.0), lf=(-0.5, -1.55, -8.0, -6.0),
                  grip=(-0.3, -0.55, -1.25), bl=(0.0, 30.0), up=(0.0, 0.0, 1.0), lw=(0.6, -0.65, 0.5),
                  lh=(0.0, 0.0, 0.0))
    spec = [(0.0, KNIFE, CUBIC, OUT_), (0.14, rise, LINEAR, IN),
            (0.18, with_(rise, pel=(5.0, -18.0, 0.0, 0.0, -0.26, 0.12)), LINEAR, IN)]
    mid = lerp(rise, lunge, 0.45)
    mid["lf"] = (-0.52, -1.1, -10.0, -6.0, 0.35, 0.0)  # the lead foot in the air
    spec.append((0.21, mid, LINEAR, IN))
    spec.append((0.25, lunge, CUBIC, OUT_))
    back = lerp(lunge, KNIFE, 0.5)
    back["lf"] = (-0.55, -1.05, -12.0, -6.0, 0.3, 0.0)
    spec += [(0.48, lunge, CUBIC, INOUT), (0.58, back, CUBIC, INOUT), (0.72, KNIFE, CUBIC, INOUT)]
    return keys_of(spec)


def knife_draw():
    """Hand back to the right hip where the knife rides handle up, out in a
    forward grip, flipped once end over end in the fingers into the reverse
    grip, and into the guard (upper body; worked out on level hips)."""
    base = with_(KNIFE, pel=(0.0, 0.0, 0.0, 0.0, -0.04, 0.0), rf=(0.5, 0.0, 0.0, 0.0), lf=(-0.5, 0.0, 0.0, 0.0))
    loose = with_(base, chest=(-2.0, 0.0, 0.0), hd=(2.0, 0.0, 0.0), grip=(0.45, -1.4, -0.35), bl=(0.0, -70.0),
                  up=(0.0, 0.0, -1.0), lw=(-0.45, -1.4, -0.3), lh=(0.0, 0.0, 0.0))
    # the hand aims back 25 degrees down, so the steel (KNIFE_TILT off the hand's line) hangs straight down the leg
    grab = with_(base, chest=(-12.0, -18.0, -6.0), hd=(6.0, 10.0, 0.0), bl=(180.0, -25.0), up=(0.0, -0.907, -0.423),
                 lw=(-0.4, -1.3, -0.4), lh=(0.0, 0.0, 0.0))
    grab = at_point(grab, (0.62, -0.72, 0.58))
    out = with_(base, chest=(-6.0, 6.0, 0.0), hd=(6.0, 6.0, 0.0), grip=(-0.3, -0.35, -0.95), bl=(0.0, 15.0),
                up=(0.0, 1.0, 0.0), lw=(0.45, -0.3, -1.0), lh=(-14.0, 0.0, -10.0))
    toss = with_(out, grip=(-0.3, -0.2, -0.95))
    guard = with_(KNIFE, pel=base["pel"], rf=base["rf"], lf=base["lf"])
    spec = [(0.0, loose, CUBIC, OUT_), (0.1, grab, CUBIC, OUT_), (0.2, out, LINEAR, IN), (0.25, toss, LINEAR, IN),
            (0.3, out, CUBIC, OUT_), (0.4, guard, CUBIC, INOUT)]
    keys = keys_of(spec)
    # the sheath sits wherever the hand closes on the handle; the knife is
    # held flipped (forward grip) until the spin
    PROPS["knife_rev"]["stow"] = stow_from(keys[1][1], "Right", "LowerTorso", flip=(180.0, 0.0, 0.0))
    return keys


clip("KnifeDraw", knife_draw(), loop=False, priority=ACTION2, only=UPPER, group="Knife", label="Draw",
     desc="Hand back to the sheath on the right hip, the knife out in a forward grip, flipped end over end in the "
          "fingers into the reverse grip (0.2-0.3 s), into the guard. Upper body.",
     props=[("knife_rev", [(0.0, "stow"), (0.1, "R@0,0,0,180,0,0"), (0.22, "R@0,0,0,225,0,0"),
                           (0.245, "R@0,0,0,270,0,0"), (0.27, "R@0,0,0,315,0,0"), (0.295, "R")])],
     lua="KnifeDraw: in the hand at 0.1 s (sheath -> hand, forward grip = grip turned 180 about X); "
         "flip to the reverse grip 0.2-0.3 s")

_k1, _k2, _k3 = knife_slash1(), knife_slash2(), knife_stab3()
KNIFE_PROPS = [("knife_rev", [(0.0, "R")])]
clip("KnifeSlash1", _k1, loop=False, priority=ACTION, group="Knife", label="Slash 1",
     desc="Combo 1: fist cocked back by the hip, then a reverse-grip hook whipped round to the left, hips and "
          "shoulders turning through it; held, then back to the guard.",
     props=KNIFE_PROPS, events=[(0.10, "swing", ("knife_rev", 0.155)),
                                (0.1275, "hit", tip_of(_k1, 0.1275, "Right", KNIFE_TIP))],
     lua="KnifeSlash1: hit 0.13 s")
clip("KnifeSlash2", _k2, loop=False, priority=ACTION, group="Knife", label="Slash 2",
     desc="Combo 2: a dip to the left, then a backhand cut ripped up and out to the right.",
     props=KNIFE_PROPS, events=[(0.11, "swing", ("knife_rev", 0.165)),
                                (0.1375, "hit", tip_of(_k2, 0.1375, "Right", KNIFE_TIP))],
     lua="KnifeSlash2: hit 0.14 s")
clip("KnifeStab3", _k3, loop=False, priority=ACTION, group="Knife", label="Stab 3",
     desc="Finisher: rise with the knife high, lunge on the left foot and drive it down and forward, hold, step "
          "back.",
     props=KNIFE_PROPS, events=[(0.21, "swing", ("knife_rev", 0.25)),
                                (0.25, "hit", tip_of(_k3, 0.25, "Right", KNIFE_TIP))],
     lua="KnifeStab3: hit 0.25 s (lunge: the left foot steps 1 stud ahead and back)")


# --- the cavalry saber ---------------------------------------------------------------

SABER_TIP = PROPS["saber"]["tip"]
SABER = dict(
    pel=(0.0, 18.0, 0.0, 0.0, -0.3, 0.0), chest=(-6.0, 4.0, 0.0), hd=(4.0, -20.0, 0.0),
    rf=(0.42, -0.55, 12.0, -2.0), lf=(-0.72, 0.38, 38.0, -12.0),
    grip=(0.05, -1.0, -0.55), bl=(8.0, -28.0), up=(0.0, 1.0, 0.0),
    lw=(0.55, -1.15, 0.7), lh=(0.0, 0.0, 0.0),
)


def saber_idle():
    def at(b):
        return with_(SABER, pel=(0.0, 18.0, 0.0, 0.0, -0.3 - 0.025 * b, 0.0), chest=(-6.0 - 1.5 * b, 4.0, 0.0),
                     hd=(4.0 + 0.5 * b, -20.0, 0.0), bl=(8.0, -28.0 + 2.0 * b))
    return keys_of([(0.0, at(0), CUBIC, INOUT), (1.6, at(1), CUBIC, INOUT), (3.2, at(0), CUBIC, INOUT)])


def saber_slash1():
    """Horizontal cut, right to left: the blade cocked back flat beside the
    right shoulder, the left hand out at the target, then the hips and
    shoulders whip round and the arm sweeps the blade through, held out to
    the left."""
    wind = with_(SABER, pel=(0.0, -12.0, 0.0, 0.0, -0.42, 0.06), chest=(-4.0, -38.0, 0.0), hd=(4.0, 45.0, 0.0),
                 grip=(0.35, 0.1, -0.3), bl=(-140.0, 8.0), lw=(0.45, -0.1, -1.05), lh=(-20.0, 0.0, 0.0))
    through = with_(SABER, pel=(0.0, 34.0, 0.0, 0.0, -0.55, -0.15), chest=(-14.0, 42.0, 0.0), hd=(8.0, -66.0, 0.0),
                    bl=(115.0, -6.0), lw=(0.4, -0.7, 0.5))
    through = with_(through, grip=ahead(through, 1.4, -0.2, 0.15))
    spec = [(0.0, SABER, CUBIC, OUT_), (0.1, wind, LINEAR, IN)]
    end = swing(spec, 0.11, 0.17, wind, through, 6, curve=(0.0, 0.0, -0.45))
    spec += [(0.33, end, CUBIC, INOUT), (0.56, SABER, CUBIC, INOUT)]
    return keys_of(spec)


def saber_slash2():
    """Rising backhand: the blade dropped low by the left hip, then ripped up
    diagonally to high on the right, the body uncoiling upward."""
    wind = with_(SABER, pel=(0.0, 34.0, 0.0, 0.0, -0.62, 0.0), chest=(-18.0, 34.0, 4.0), hd=(10.0, -52.0, 0.0),
                 bl=(125.0, -40.0), lw=(0.45, -0.55, 0.45))
    wind = with_(wind, grip=ahead(wind, 0.95, -1.0, -0.35))
    through = with_(SABER, pel=(0.0, -26.0, 0.0, 0.0, -0.32, 0.0), chest=(4.0, -34.0, -4.0), hd=(-6.0, 58.0, 0.0),
                    grip=(0.5, 0.55, -0.85), bl=(-65.0, 52.0), lw=(0.45, -0.2, -0.95), lh=(-20.0, 0.0, 0.0))
    spec = [(0.0, SABER, CUBIC, OUT_), (0.1, wind, LINEAR, IN)]
    end = swing(spec, 0.11, 0.17, wind, through, 6, curve=(0.1, 0.0, -0.5))
    spec += [(0.33, end, CUBIC, INOUT), (0.56, SABER, CUBIC, INOUT)]
    return keys_of(spec)


def saber_slash3():
    """The leaping chop: a deep crouch with the saber cocked behind the head,
    a hop with the blade high, then it crashes straight down into a low
    lunge, held, and the body rises back into the guard."""
    crouch = with_(SABER, pel=(6.0, 10.0, 0.0, 0.0, -0.85, 0.15), chest=(6.0, 8.0, 0.0), hd=(-8.0, -12.0, 0.0),
                   grip=(-0.25, 0.75, 0.05), bl=(0.0, 140.0), up=(0.0, -0.6, 0.8),
                   lw=(0.3, 0.55, -0.6), lh=(-20.0, 0.0, 0.0))
    air = with_(crouch, pel=(-4.0, 6.0, 0.0, 0.0, 0.22, -0.3), chest=(10.0, 6.0, 0.0), hd=(-10.0, -10.0, 0.0),
                rf=(0.42, -0.65, 12.0, -2.0, 0.55, -20.0), lf=(-0.6, 0.05, 30.0, -10.0, 0.45, -30.0),
                grip=(-0.2, 0.9, -0.15), bl=(0.0, 112.0), lw=(0.35, 0.75, -0.55))
    crash = with_(SABER, pel=(-10.0, 12.0, 0.0, 0.0, -1.05, -0.5), chest=(-30.0, 4.0, 0.0), hd=(24.0, -14.0, 0.0),
                  rf=(0.45, -1.4, 12.0, -2.0), lf=(-0.65, 0.55, 30.0, -10.0, 0.0, -40.0),
                  grip=(-0.35, -1.05, -1.05), bl=(0.0, -38.0), lw=(0.55, -0.9, 0.6))
    spec = [(0.0, SABER, CUBIC, OUT_), (0.16, crouch, LINEAR, IN), (0.2, crouch, CUBIC, OUT_), (0.3, air, LINEAR, IN)]
    end = swing(spec, 0.31, 0.38, air, crash, 4)
    spec += [(0.62, end, CUBIC, INOUT)]
    up = lerp(crash, SABER, 0.5)
    up["rf"] = (0.43, -1.0, 12.0, -2.0, 0.3, 0.0)
    spec += [(0.75, up, CUBIC, INOUT), (0.9, SABER, CUBIC, INOUT)]
    return keys_of(spec)


def saber_draw():
    """Iai cross draw: the shoulders wind left and the right hand crosses to
    the hilt by the left front of the belt; the blade is ripped out in one
    flat cut sweeping out to the right; held; then a wrist roll brings it
    round and down into the low guard (upper body; on level hips)."""
    base = dict(pel=(0.0, 0.0, 0.0, 0.0, -0.04, 0.0), rf=(0.5, 0.0, 0.0, 0.0), lf=(-0.5, 0.0, 0.0, 0.0))
    loose = with_(SABER, **base, chest=(-2.0, 0.0, 0.0), hd=(2.0, 0.0, 0.0), grip=(0.45, -1.4, -0.35),
                  bl=(0.0, -70.0), up=(0.0, 0.0, -1.0), lw=(-0.45, -1.4, -0.3))
    grab = with_(SABER, **base, chest=(-22.0, 42.0, 6.0), hd=(14.0, -34.0, 0.0), bl=(148.0, -30.0),
                 up=(0.0, 1.0, 0.0), lw=(0.25, -1.05, -0.45), lh=(0.0, 0.0, 0.0))
    grab = at_point(grab, (-0.35, -0.62, -0.66))
    cut = with_(SABER, **base, chest=(-6.0, -36.0, 0.0), hd=(0.0, 30.0, 0.0), grip=(1.0, -0.15, -0.8),
                bl=(-95.0, 4.0), lw=(0.35, -0.9, 0.35))
    guard = with_(SABER, **base)
    spec = [(0.0, loose, CUBIC, OUT_), (0.13, grab, LINEAR, IN), (0.15, grab, LINEAR, IN)]
    end = swing(spec, 0.15, 0.22, grab, cut, 6, curve=(0.0, 0.1, -0.8))
    spec.append((0.32, end, CUBIC, INOUT))
    roll = with_(end, grip=(0.7, -0.6, -0.8), bl=(-60.0, -35.0))
    swing(spec, 0.32, 0.44, end, roll, 2)
    swing(spec, 0.44, 0.52, roll, guard, 2)
    spec.append((0.62, guard, CUBIC, INOUT))
    spec = [s for i, s in enumerate(spec) if i == 0 or s[0] > spec[i - 1][0]]  # drop repeated join keys
    keys = keys_of(spec)
    PROPS["saber"] = dict(PROPS["saber"])
    PROPS["saber"]["stow"] = stow_from(keys[1][1], "Right", "LowerTorso")
    return keys


SABER_PROPS = [("saber", [(0.0, "R")])]
_sd = saber_draw()
_s1, _s2, _s3 = saber_slash1(), saber_slash2(), saber_slash3()
clip("SaberIdle", saber_idle(), loop=True, priority=IDLE, group="Saber", label="Idle",
     desc="Cavalry saber held low at the right side, point forward and down, right foot ahead, left hand tucked "
          "behind the back. Breathing.", props=SABER_PROPS)
clip("SaberDraw", _sd, loop=False, priority=ACTION2, only=UPPER, group="Saber", label="Draw",
     desc="Iai-style cross draw: the right hand crosses to the hilt at the left front of the belt, the blade comes "
          "out in one flat cut swept out to the right, held, then rolled round into the low guard. Upper body.",
     props=[("saber", [(0.0, "stow"), (0.13, "R")])],
     events=[(0.15, "swing", ("saber", 0.22)), (0.197, "hit", tip_of(_sd, 0.1967, "Right", SABER_TIP))],
     lua="SaberDraw: in the hand at 0.13 s; the draw-cut 0.15-0.22 s (can hit)")
clip("SaberSlash1", _s1, loop=False, priority=ACTION, group="Saber", label="Slash 1",
     desc="Combo 1: blade cocked back flat by the right shoulder, left hand pointing at the target, then a "
          "horizontal cut whipped through right to left, held out to the left.",
     props=SABER_PROPS, events=[(0.11, "swing", ("saber", 0.17)), (0.14, "hit", tip_of(_s1, 0.14, "Right", SABER_TIP))],
     lua="SaberSlash1: hit 0.14 s")
clip("SaberSlash2", _s2, loop=False, priority=ACTION, group="Saber", label="Slash 2",
     desc="Combo 2: blade dropped by the left hip, then a rising backhand ripped up to high on the right.",
     props=SABER_PROPS, events=[(0.11, "swing", ("saber", 0.17)), (0.14, "hit", tip_of(_s2, 0.14, "Right", SABER_TIP))],
     lua="SaberSlash2: hit 0.14 s")
clip("SaberSlash3", _s3, loop=False, priority=ACTION, group="Saber", label="Slash 3",
     desc="Finisher: deep crouch with the saber cocked behind the head, a hop with it high, then a chop crashing "
          "straight down into a low lunge, held, rising back to the guard.",
     props=SABER_PROPS, events=[(0.31, "swing", ("saber", 0.38)), (0.3625, "hit", tip_of(_s3, 0.3625, "Right", SABER_TIP))],
     lua="SaberSlash3: hit 0.36 s (hips hop 0.22 up at 0.3 s; lunge right foot 0.85 ahead)")


# --- bare knuckles -------------------------------------------------------------------

GUARD = dict(
    pel=(0.0, -28.0, 0.0, 0.0, -0.32, 0.0), chest=(-8.0, 10.0, 0.0), hd=(10.0, 18.0, 0.0),
    rf=(0.72, 0.45, -36.0, 0.0), lf=(-0.48, -0.55, -20.0, -4.0),
    rw=(-0.55, 0.12, -0.6), rh=(0.0, 0.0, 0.0), lw=(0.32, 0.1, -0.95), lh=(0.0, 0.0, 0.0),
)


def fist_guard():
    def at(b):
        return with_(GUARD, pel=(0.0, -28.0, 0.0, 0.0, -0.32 - 0.09 * b, 0.0), chest=(-8.0 - 2.0 * b, 10.0, 0.0),
                     rw=(-0.55, 0.12 - 0.03 * b, -0.6), lw=(0.32, 0.1 - 0.05 * b, -0.95))
    return keys_of([(0.0, at(0), CUBIC, INOUT), (0.4, at(1), CUBIC, INOUT), (0.8, at(0), CUBIC, INOUT)])


def jab():
    load = with_(GUARD, pel=(0.0, -24.0, 0.0, 0.0, -0.34, 0.03), chest=(-8.0, 16.0, 0.0), lw=(0.28, 0.05, -0.75))
    out = with_(GUARD, pel=(0.0, -38.0, 0.0, 0.0, -0.38, -0.1), chest=(-12.0, -8.0, 0.0), hd=(12.0, 40.0, 0.0),
                lw=(0.25, 0.08, -1.56), rw=(-0.5, 0.08, -0.55))
    return keys_of([(0.0, GUARD, CUBIC, OUT_), (0.035, load, LINEAR, IN), (0.08, out, LINEAR, IN),
                    (0.15, out, CUBIC, INOUT), (0.35, GUARD, CUBIC, INOUT)])


def cross():
    load = with_(GUARD, pel=(0.0, -36.0, 0.0, 0.0, -0.36, 0.06), chest=(-8.0, 2.0, 0.0), rw=(-0.45, 0.1, -0.45))
    out = with_(GUARD, pel=(0.0, 6.0, 0.0, 0.0, -0.4, -0.12), chest=(-14.0, 34.0, 0.0), hd=(12.0, -36.0, 0.0),
                rf=(0.72, 0.45, -10.0, 10.0, 0.0, -28.0), rw=(-0.6, 0.08, -1.52), lw=(0.55, 0.1, -0.5))
    return keys_of([(0.0, GUARD, CUBIC, OUT_), (0.06, load, LINEAR, IN), (0.12, out, LINEAR, IN),
                    (0.22, out, CUBIC, INOUT), (0.45, GUARD, CUBIC, INOUT)])


def uppercut():
    dip = with_(GUARD, pel=(0.0, -20.0, -6.0, 0.0, -0.66, 0.0), chest=(-20.0, -12.0, -10.0), hd=(14.0, 30.0, 0.0),
                rw=(-0.2, -0.85, -0.45), lw=(0.4, 0.15, -0.8))
    drive = with_(GUARD, pel=(0.0, 12.0, 4.0, 0.0, -0.08, -0.05), chest=(6.0, 30.0, 6.0), hd=(-4.0, -40.0, 0.0),
                  rf=(0.72, 0.45, -14.0, 10.0, 0.0, -32.0), rw=(-0.55, 0.7, -0.8), rh=(-20.0, 0.0, 0.0),
                  lw=(0.55, -0.05, -0.55))
    return keys_of([(0.0, GUARD, CUBIC, OUT_), (0.12, dip, LINEAR, IN), (0.15, dip, LINEAR, IN),
                    (0.2, drive, LINEAR, IN), (0.34, drive, CUBIC, INOUT), (0.6, GUARD, CUBIC, INOUT)])


_j, _c, _u = jab(), cross(), uppercut()
clip("FistGuard", fist_guard(), loop=True, priority=IDLE, group="Fists", label="Guard",
     desc="Boxer's guard, left side forward: right fist by the chin, left fist out ahead, bouncing on the knees.")
clip("Jab", _j, loop=False, priority=ACTION, group="Fists", label="Jab",
     desc="Left jab: a flick of load, then snapped straight out with the left shoulder, held a beat, back.",
     events=[(0.08, "hit", tip_of(_j, 0.08, "Left", FIST))], lua="Jab: hit 0.08 s")
clip("Cross", _c, loop=False, priority=ACTION, group="Fists", label="Cross",
     desc="Right cross: weight loaded back, then the hips and shoulders turn the right fist straight through, back "
          "heel up, held, back.", events=[(0.12, "hit", tip_of(_c, 0.12, "Right", FIST))], lua="Cross: hit 0.12 s")
clip("Uppercut", _u, loop=False, priority=ACTION, group="Fists", label="Uppercut",
     desc="Uppercut: a dip with the right fist dropped low, then the legs drive up and the fist rips up past the "
          "face, held high, back.", events=[(0.2, "hit", tip_of(_u, 0.2, "Right", FIST))], lua="Uppercut: hit 0.2 s")


# --- thrown --------------------------------------------------------------------------

# a bigger throwing knife than common's, so it reads in the blocky hand
PROPS["throwing_knife"] = dict(PROPS["throwing_knife"])
PROPS["throwing_knife"]["boxes"] = [((0.12, 0.18, 0.36), (0, 0, 0.0), (0, 0, 0), (34, 34, 40)),
                                    ((0.06, 0.24, 0.85), (0, 0, -0.6), (0, 0, 0), (196, 204, 214))]
PROPS["throwing_knife"]["tip"] = (0, 0, -1.05)

DYN_TIP = PROPS["dynamite"]["tip"]
STAND = dict(
    pel=(0.0, 0.0, 0.0, 0.0, -0.06, 0.0), chest=(-2.0, 0.0, 0.0), hd=(2.0, 0.0, 0.0),
    rf=(0.5, 0.05, 0.0, 0.0), lf=(-0.5, -0.05, 0.0, 0.0),
    grip=(0.45, -1.4, -0.35), bl=(0.0, -70.0), up=(0.0, 0.0, -1.0), lw=(-0.45, -1.4, -0.3), lh=(0.0, 0.0, 0.0),
)


def dynamite_throw():
    """Pull a stick off the belt, thumb the fuse alight, wind up leaning back
    with the left arm pointing at the target and the lead foot up, step, and
    throw overhand with a big follow-through."""
    grab = with_(STAND, chest=(-8.0, -6.0, 0.0), hd=(14.0, -4.0, 0.0), bl=(0.0, -80.0), up=(0.0, 0.0, -1.0))
    grab = at_point(grab, (0.72, -0.72, -0.62))
    up = with_(STAND, chest=(-6.0, 6.0, 0.0), hd=(16.0, -4.0, 0.0), grip=(-0.45, -0.6, -0.95), bl=(8.0, 42.0),
               up=(0.0, 0.0, 1.0), lw=(0.75, -0.5, -0.8), lh=(-10.0, 0.0, 0.0))
    flick = with_(up, lw=(0.6, -0.28, -0.85), lh=(-30.0, 0.0, 0.0))
    wind = with_(STAND, pel=(6.0, -30.0, 0.0, 0.0, -0.14, 0.18), chest=(10.0, -16.0, 0.0), hd=(2.0, 44.0, 0.0),
                 rf=(0.5, 0.15, -20.0, 0.0), lf=(-0.5, -0.4, -10.0, -4.0, 0.28, 0.0),
                 grip=(0.25, 0.55, 0.5), bl=(0.0, 150.0), up=(0.0, 0.6, -0.8), lw=(0.35, 0.15, -1.45))
    plant = with_(wind, pel=(4.0, -24.0, 0.0, 0.0, -0.3, -0.12), lf=(-0.55, -1.0, -6.0, -4.0))
    release = with_(plant, pel=(-6.0, 14.0, 0.0, 0.0, -0.4, -0.32), chest=(-22.0, 26.0, 0.0), hd=(10.0, -30.0, 0.0),
                    grip=(-0.15, 0.55, -1.15), bl=(0.0, 40.0), lw=(0.45, -0.6, 0.3))
    follow = with_(release, pel=(-8.0, 22.0, 0.0, 0.0, -0.5, -0.42), chest=(-32.0, 34.0, 0.0), hd=(22.0, -34.0, 0.0),
                   rf=(0.42, 0.3, -6.0, 4.0, 0.0, -38.0), grip=(-0.95, -1.2, -0.55), bl=(60.0, -70.0),
                   lw=(0.3, -0.95, 0.6))
    end = with_(STAND, pel=(0.0, 6.0, 0.0, 0.0, -0.14, -0.3), chest=(-6.0, 6.0, 0.0), hd=(6.0, -8.0, 0.0),
                rf=(0.45, 0.3, -6.0, 4.0), lf=(-0.55, -1.0, -6.0, -4.0))
    spec = [(0.0, STAND, CUBIC, OUT_), (0.12, grab, CUBIC, OUT_), (0.24, up, CUBIC, OUT_), (0.3, flick, LINEAR, IN),
            (0.38, up, CUBIC, INOUT), (0.55, wind, LINEAR, IN), (0.62, plant, LINEAR, IN)]
    swing(spec, 0.62, 0.7, plant, release, 3)
    spec.append((0.86, follow, CUBIC, INOUT))
    spec.append((1.1, end, CUBIC, INOUT))
    spec = [s for i, s in enumerate(spec) if i == 0 or s[0] > spec[i - 1][0]]
    return keys_of(spec)


def knife_throw():
    """Snatch a throwing knife from the left side of the chest, the shoulders
    wound left, and whip it out side-arm, released straight ahead (upper
    body; on level hips)."""
    base = dict(pel=(0.0, 0.0, 0.0, 0.0, -0.04, 0.0), rf=(0.5, 0.0, 0.0, 0.0), lf=(-0.5, 0.0, 0.0, 0.0))
    loose = with_(STAND, **base)
    snatch = with_(STAND, **base, chest=(-6.0, 30.0, 0.0), hd=(8.0, -26.0, 0.0), bl=(65.0, 30.0), up=(0.0, 1.0, 0.0),
                   lw=(0.2, -1.1, 0.5))
    snatch = at_point(snatch, (-0.42, 0.32, -0.6))
    cocked = with_(snatch, chest=(-4.0, 40.0, 0.0), hd=(6.0, -36.0, 0.0), bl=(95.0, 5.0), up=(0.0, 1.0, 0.0))
    cocked = at_point(cocked, (-0.55, 0.55, -0.85))
    release = with_(STAND, **base, chest=(-10.0, -26.0, 0.0), hd=(6.0, 22.0, 0.0), grip=(0.15, -0.05, -1.4),
                    bl=(-5.0, 2.0), up=(0.0, 1.0, 0.0), lw=(0.3, -1.0, 0.55))
    follow = with_(release, chest=(-12.0, -36.0, 0.0), grip=(0.95, -0.25, -0.85), bl=(-70.0, -4.0))
    spec = [(0.0, loose, CUBIC, OUT_), (0.07, snatch, LINEAR, IN), (0.14, cocked, LINEAR, IN)]
    swing(spec, 0.14, 0.2, cocked, release, 3)
    spec += [(0.3, follow, CUBIC, OUT_), (0.45, loose, CUBIC, INOUT)]
    spec = [s for i, s in enumerate(spec) if i == 0 or s[0] > spec[i - 1][0]]
    return keys_of(spec)


_dt, _kt = dynamite_throw(), knife_throw()
clip("DynamiteThrow", _dt, loop=False, priority=ACTION, group="Thrown", label="Dynamite",
     desc="A stick pulled off the belt, the fuse thumbed alight, wind-up leaning back with the left arm pointing "
          "at the target and the lead foot up, a step, and an overhand throw with a big follow-through.",
     props=[("dynamite", [(0.0, "hide"), (0.12, "R"), (0.7, "hide")])],
     events=[(0.3, "spark", "dynamite"), (0.7, "throw", "dynamite")],
     lua="DynamiteThrow: in hand 0.12 s, fuse lit 0.30 s, released 0.70 s from "
         + str(tip_of(_dt, 0.7, "Right", DYN_TIP)) + " (the left foot steps 1 stud ahead)")
clip("KnifeThrow", _kt, loop=False, priority=ACTION2, only=UPPER, group="Thrown", label="Knife",
     desc="A throwing knife snatched from the left side of the chest with the shoulders wound left, then whipped "
          "out side-arm and released straight ahead. Upper body.",
     props=[("throwing_knife", [(0.0, "hide"), (0.07, "R"), (0.2, "hide")])],
     events=[(0.2, "throw", "throwing_knife")],
     lua="KnifeThrow: in hand 0.07 s, released 0.20 s")


