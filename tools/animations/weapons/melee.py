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


FOOT_MISS = []  # (studs raised, side, pelvis): a foot that couldn't reach where it was put


def foot(side, pelvis, f, g, true_sole=False):
    """`true_sole`: pitch the foot about its own toe line rather than the
    root's X axis (which rolls a turned foot onto one edge, into the floor)."""
    x, z, yaw, turn, lift, pitch = (tuple(f) + (0.0, 0.0, 0.0, 0.0))[:6]
    ankle = (x, sole_height(pitch) + lift, z)
    sole = (pitch, yaw, 0.0)
    if true_sole:
        sole = tuple(_euler(_mul(matrix(0.0, yaw, 0.0), matrix(pitch, 0.0, 0.0))))
    try:
        return leg_at(side, pelvis, ankle, turn, g, sole)
    except ValueError:
        pass
    # the solver starts from the last key's leg and can stall; start it fresh
    fresh = guesses()
    try:
        out = leg_at(side, pelvis, ankle, turn, fresh, sole)
        g[side.lower()] = fresh[side.lower()]
        return out
    except ValueError:
        # out of reach (too far, or too close for the knee to fold): slide the
        # ankle along the hip-to-ankle line, nearest first, and log how far
        R, p = fk(lean(pelvis, (0.0, 0.0, 0.0)))["LowerTorso"]
        hip = vadd(p, _apply(R, RIG["joints"][side + "UpperLeg"]["c0"]))
        d = vsub(ankle, hip)
        for k in range(1, 30):
            for sgn in (-1.0, 1.0):
                at = vadd(hip, vscale(d, 1.0 + sgn * 0.01 * k))
                try:
                    out = leg_at(side, pelvis, at, turn, g, sole)
                except ValueError:
                    continue
                miss = math.sqrt(dot(vsub(at, ankle), vsub(at, ankle)))
                FOOT_MISS.append((round(miss, 3), side, tuple(round(v, 2) for v in pelvis), "short" if sgn < 0 else "long"))
                return out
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
    reach_max = math.hypot(_mc.RIG_UPPER_ARM[0], -_mc.RIG_UPPER_ARM[1] + LF) - 0.005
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
                foot("Right", pel, s["rf"], g, s.get("true_sole", False)),
                foot("Left", pel, s["lf"], g, s.get("true_sole", False)))
    sh_r = shoulder("Right", pel, chest)
    if "arm" in s:  # the blade carries on the arm's line: yaw, pitch, shoulder-to-wrist
        f = bdir(s["arm"][0], s["arm"][1])
        wrist = vadd(sh_r, vscale(f, s["arm"][2]))
        arm, g["r"] = aligned("Right", pel, chest, vadd(wrist, vscale(f, GRIP_BACK)), f, s["up"], g["r"])
        if "lw_r" in s:
            s = with_(s, lw=tuple(vsub(vadd(wrist, s["lw_r"]), shoulder("Left", pel, chest))))
    elif "grip" in s:
        arm, g["r"] = aligned("Right", pel, chest, vadd(sh_r, s["grip"]), bdir(*s["bl"]), s["up"], g["r"])
    else:
        arm = _empty_hand("Right", s, "rw", pel, chest, g, "r")
    out = merge(out, arm)
    if "lw_at" in s:
        s = with_(s, lw=tuple(vsub(s["lw_at"], shoulder("Left", pel, chest))))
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
            n = max(len(va), len(vb))  # a short foot tuple means lift and pitch 0: pad, don't drop
            va, vb = tuple(va) + (0.0,) * (n - len(va)), tuple(vb) + (0.0,) * (n - len(vb))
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


# --- the Bowie knife: forward grip, full-reach cuts ----------------------------------
# A big Bowie in a forward grip: the blade comes out of the top of the fist
# and carries on the arm's line, so a locked-out arm and the steel make one
# lever about 3.4 studs from the shoulder to the point. (The reverse grip
# laid the steel back along a stud-thick forearm and every cut read small.)
# Each cut is carried by the hips and shoulders turning hard: a coil, a
# snap through a wide arc into the arm-straight contact pose, a few frames
# held there, a follow-through, then back to the guard.

_BOWIE = [((0.16, 0.24, 0.48), (0, 0, 0.0), (0, 0, 0), (112, 66, 36)),            # handle, in the fist
          ((0.44, 0.12, 0.08), (0, 0.02, -0.27), (0, 0, 0), (222, 170, 58)),      # brass guard
          ((0.08, 0.3, 1.0), (0, 0.0, -0.8), (0, 0, 0), (196, 204, 214)),         # blade
          ((0.08, 0.17, 0.3), (0, -0.06, -1.38), (-28, 0, 0), (196, 204, 214))]   # clip point
PROPS["knife"] = dict(PROPS["knife"], boxes=_BOWIE, tip=(0, -0.08, -1.5))
KNIFE_TIP = (0.0, 0.0, -1.15)  # the outer blade, where a cut lands
REACH = 1.645  # shoulder to wrist with the elbow all but locked (about 13 degrees; the R15 arm tops out at 1.657)


def F(x, z, yaw=0.0, turn=0.0, lift=0.0, pitch=0.0):
    """A foot: ankle x, z (root space), toe yaw, thigh turn, lift, pitch."""
    return (x, z, yaw, turn, lift, pitch)


def arc(spec, t0, t1, a, b, n, step=None, lift=0.18):
    """A fast LINEAR cut from a (at t0) to b (at t1). The arm's yaw, pitch
    and reach are what blend, so the hand travels a true arc at full
    stretch, not the chord. The spine trails the cut. `step` names a foot
    that comes off the ground mid-way (a step). Returns the states."""
    out = []
    for i in range(n + 1):
        u = i / n
        s = lerp(a, b, u)
        d0 = bdir(*lerp(a, b, max(0.0, u - 0.03))["arm"][:2])
        d1 = bdir(*lerp(a, b, min(1.0, u + 0.03))["arm"][:2])
        back = vsub(d0, d1)
        if math.sqrt(dot(back, back)) > 1e-4:
            s["up"] = tuple(_unit(back))
        if step and 0 < i < n:
            f = list(s[step])
            f[4] += lift * math.sin(math.pi * u)
            s[step] = tuple(f)
        if i or not spec or spec[-1][0] < t0 - 1e-6:
            spec.append((t0 + (t1 - t0) * u, s, LINEAR, IN))
        out.append(s)
    return out


def turned(s, deg):
    """State s with the hips (and so the feet and arm) turned `deg` more
    about the vertical through the root."""
    a = math.radians(deg)
    c, sn = math.cos(a), math.sin(a)
    out = dict(s)
    p = list(s["pel"])
    p[1] += deg
    p[3], p[5] = p[3] * c + p[5] * sn, -p[3] * sn + p[5] * c
    out["pel"] = tuple(p)
    for k in ("rf", "lf"):
        x, z, yaw, turn, lift, pitch = s[k]
        out[k] = (x * c + z * sn, -x * sn + z * c, yaw + deg, turn, lift, pitch)
    if "arm" in s:
        out["arm"] = (s["arm"][0] + deg,) + tuple(s["arm"][1:])
    if "lw_at" in s:
        x, y, z = s["lw_at"]
        out["lw_at"] = (x * c + z * sn, y, -x * sn + z * c)
    return out


def arm_to(s, point):
    """State s with the right arm aimed so its grip lands on `point` (root
    space), the blade carrying on the same line."""
    sh = shoulder("Right", tuple(s["pel"]), tuple(s["chest"]))
    d = vsub(point, sh)
    L = math.sqrt(dot(d, d))
    yaw = math.degrees(math.atan2(-d[0], -d[2]))
    pitch = math.degrees(math.asin(d[1] / L))
    return with_(s, arm=(yaw, pitch, L - GRIP_BACK))


KNIFE = dict(
    pel=(0.0, -30.0, 0.0, 0.0, -0.62, 0.05), chest=(-12.0, 12.0, 0.0), hd=(10.0, 18.0, -2.0),
    rf=F(0.95, 0.55, -40.0), lf=F(-0.7, -0.78, -12.0, -6.0),
    arm=(-12.0, -22.0, 1.42), up=(0.0, 1.0, 0.0),
    lw=(0.42, 0.22, -0.92), lh=(-14.0, 0.0, -10.0),
)


def knife_idle():
    def at(b):
        return with_(KNIFE, pel=(0.0, -30.0, 0.0, 0.0, -0.62 - 0.035 * b, 0.05), chest=(-12.0 - 1.5 * b, 12.0, 0.0),
                     hd=(10.0 + 0.8 * b, 18.0, -2.0), arm=(-12.0, -22.0 - 2.0 * b, 1.42))
    return keys_of([(0.0, at(0), CUBIC, INOUT), (1.5, at(1), CUBIC, INOUT), (3.0, at(0), CUBIC, INOUT)])


def knife_slash1():
    """Combo 1, right to left: coiled hard to the right with the arm cocked
    out behind, then the hips and shoulders unwind and the locked arm sweeps
    the blade in a flat arc across to the far left as the left foot lunges."""
    wind = with_(KNIFE, pel=(0.0, -55.0, 0.0, 0.1, -0.66, 0.15), chest=(-6.0, -32.0, 4.0), hd=(8.0, 70.0, 0.0),
                 arm=(-122.0, 8.0, 1.35), lw=(0.1, 0.12, -1.15), lh=(-20.0, 0.0, 0.0))
    cocked = with_(wind, arm=(-128.0, 10.0, 1.42))
    hit = with_(KNIFE, pel=(-4.0, 32.0, 0.0, -0.1, -0.95, -0.5), chest=(-16.0, 32.0, -4.0), hd=(12.0, -55.0, 0.0),
                rf=F(0.95, 0.75, -30.0, 0.0, 0.0, -30.0), lf=F(-0.8, -1.55, 5.0, -6.0),
                arm=(100.0, -6.0, REACH), lw=(0.85, -0.55, 0.45), lh=(0.0, 0.0, 0.0))
    spec = [(0.0, KNIFE, CUBIC, OUT_), (0.08, wind, CUBIC, OUT_), (0.1, cocked, LINEAR, IN)]
    end = arc(spec, 0.1, 0.16, cocked, hit, 6, step="lf")[-1]
    held = with_(end, arm=(104.0, -7.0, REACH))
    follow = with_(end, pel=(-6.0, 40.0, 0.0, -0.1, -0.98, -0.52), chest=(-18.0, 38.0, -6.0), hd=(14.0, -62.0, 0.0),
                   arm=(122.0, -20.0, 1.5))
    spec += [(0.21, held, LINEAR, IN), (0.3, follow, CUBIC, OUT_), (0.52, KNIFE, CUBIC, INOUT)]
    return keys_of(spec)


def knife_slash2():
    """Combo 2, the return: coiled to the left with the arm folded across
    the body low, then a rising backhand ripped all the way out to the far
    right at full stretch, the right foot stepping wide."""
    wind = with_(KNIFE, pel=(0.0, 35.0, 0.0, -0.1, -0.72, -0.1), chest=(-16.0, 32.0, 6.0), hd=(10.0, -60.0, 0.0),
                 arm=(112.0, -28.0, 1.2), lw=(0.35, -0.5, 0.4), lh=(0.0, 0.0, 0.0))
    cocked = with_(wind, arm=(118.0, -30.0, 1.25))
    hit = with_(KNIFE, pel=(0.0, -58.0, 0.0, 0.2, -0.8, 0.0), chest=(-8.0, -36.0, -6.0), hd=(4.0, 75.0, 0.0),
                rf=F(1.45, -0.15, -80.0), lf=F(-0.6, -0.75, -45.0),
                arm=(-112.0, 22.0, REACH), lw=(-0.95, -0.4, -0.55), lh=(0.0, 0.0, -20.0))
    spec = [(0.0, KNIFE, CUBIC, OUT_), (0.08, wind, CUBIC, OUT_), (0.1, cocked, LINEAR, IN)]
    end = arc(spec, 0.1, 0.16, cocked, hit, 6, step="rf")[-1]
    held = with_(end, arm=(-116.0, 24.0, REACH))
    follow = with_(end, pel=(0.0, -64.0, 0.0, 0.2, -0.82, 0.0), chest=(-6.0, -40.0, -8.0), hd=(4.0, 80.0, 0.0),
                   arm=(-132.0, 34.0, 1.5))
    spec += [(0.21, held, LINEAR, IN), (0.3, follow, CUBIC, OUT_), (0.54, KNIFE, CUBIC, INOUT)]
    return keys_of(spec)


SPIN_T0, SPIN_T1 = 0.16, 0.38       # arm out, sweeping a full circle
PLUNGE_T0, PLUNGE_T1 = 0.44, 0.5    # over the top and down into the ground


def knife_slash3():
    """The finisher: a deep crouch coiled right, a jump with a full turn and
    more in the air, the locked arm held straight out so the blade sweeps a
    circle round the body, then it comes up over the head and is driven
    straight down into the ground in front as the body lands in a crouch on
    one knee with the left hand planted. Held, then up to the guard."""
    crouch = with_(KNIFE, pel=(6.0, -45.0, 0.0, 0.0, -1.0, 0.1), chest=(-20.0, -15.0, 0.0), hd=(16.0, 50.0, 0.0),
                   rf=F(0.8, 0.45, -50.0), lf=F(-0.75, -0.6, -30.0, -6.0),
                   arm=(40.0, -35.0, 1.05), up=(0.0, 1.0, 0.0), lw=(0.55, -0.35, -0.6), lh=(0.0, 0.0, 0.0))

    def air(face, y, tuck, arm_pitch=-6.0, reach=REACH):
        """In the air with the chest facing `face`, hips `y` up, feet tucked
        `tuck` under, the arm straight out from the right side."""
        s = dict(KNIFE, pel=(0.0, 0.0, 0.0, 0.0, y, 0.0), chest=(-8.0, -15.0, 0.0), hd=(6.0, 15.0, 0.0),
                 rf=F(0.5, 0.35, 0.0, 0.0, y + tuck, -25.0), lf=F(-0.5, -0.25, 0.0, -6.0, y + tuck + 0.15, -10.0),
                 arm=(-15.0 - 90.0, arm_pitch, reach), lw=(-0.2, 0.25, 0.75), lh=(0.0, 0.0, 0.0))
        s = turned(s, face + 15.0)
        s["up"] = tuple(bdir(face - 180.0, 0.0))  # the spine trails the turn
        return s

    spec = [(0.0, KNIFE, CUBIC, OUT_), (0.1, crouch, CUBIC, OUT_)]
    spec.append((0.14, air(-60.0, -0.15, 0.05, -20.0, 1.3), LINEAR, IN))
    n = 8
    heights = [0.25, 0.5, 0.68, 0.78, 0.8, 0.76, 0.66, 0.55, 0.42]
    for i in range(n + 1):
        u = i / n
        spec.append((SPIN_T0 + (SPIN_T1 - SPIN_T0) * u, air(-60.0 + 330.0 * u, heights[i], 0.55), LINEAR, IN))
    # up over the head while the turn finishes and the body starts down
    top = with_(air(320.0, 0.3, 0.45), chest=(10.0, -10.0, 0.0), hd=(-6.0, 10.0, 0.0), arm=(345.0, 78.0, 1.45),
                up=(0.0, 0.0, 1.0), lw=(-0.25, 0.4, -0.8))
    spec.append((PLUNGE_T0, top, CUBIC, IN))
    land = with_(KNIFE, pel=(-10.0, 352.0, 0.0, 0.0, -1.22, -0.35), chest=(-32.0, 8.0, 0.0), hd=(24.0, -4.0, 0.0),
                 rf=F(0.55, 0.85, 350.0, 0.0, 0.0, -55.0), lf=F(-0.6, -1.2, 350.0, -6.0),
                 arm=(365.0, -64.0, REACH), lw_at=(-1.05, -2.95, -0.75), lh=(0.0, 0.0, 0.0))
    land_end = arc(spec, PLUNGE_T0, PLUNGE_T1, top, land, 3)[-1]
    sink = with_(land_end, pel=(-12.0, 352.0, 0.0, 0.0, -1.28, -0.37))
    rise = lerp(land_end, turned(KNIFE, 360.0), 0.45)
    rise["rf"] = F(0.75, 0.7, 340.0, 0.0, 0.08, -20.0)
    rise.pop("lw_at", None)
    rise["lw"] = (0.3, -0.6, -0.5)
    spec += [(0.64, sink, CUBIC, OUT_), (0.82, sink, CUBIC, INOUT), (0.96, rise, CUBIC, INOUT),
             (1.12, turned(KNIFE, 360.0), CUBIC, INOUT)]
    return keys_of(spec)


AIR_T0, AIR_T1 = 0.1, 0.17


def knife_air_stab():
    """Already in the air: both hands take the knife up over the head, the
    body arching, then it plunges over the top and straight down below the
    feet with the knees tucked up, and holds there for the fall."""
    two = (-0.32, 0.0, 0.05)   # the left wrist beside the right: both hands on the knife
    raise_ = dict(KNIFE, pel=(12.0, 0.0, 0.0, 0.0, 0.0, 0.0), chest=(12.0, 0.0, 0.0), hd=(-12.0, 0.0, 0.0),
                  rf=F(0.45, 0.55, 0.0, 0.0, 0.7, -35.0), lf=F(-0.45, 0.3, 0.0, -6.0, 0.95, -25.0),
                  arm=(0.0, 82.0, 1.45), up=(0.0, 0.0, 1.0), lw_r=two, lh=(0.0, 0.0, 0.0))
    peak = with_(raise_, arm=(0.0, 86.0, 1.5), chest=(15.0, 0.0, 0.0))
    plunge = dict(KNIFE, pel=(-22.0, 0.0, 0.0, 0.0, 0.15, 0.0), chest=(-26.0, 0.0, 0.0), hd=(28.0, 0.0, 0.0),
                  rf=F(0.45, -0.35, 0.0, 0.0, 1.25, 10.0), lf=F(-0.45, -0.15, 0.0, -6.0, 1.1, 0.0),
                  arm=(0.0, -86.0, REACH), up=(0.0, 0.0, -1.0), lw_r=two, lh=(0.0, 0.0, 0.0))
    spec = [(0.0, raise_, CUBIC, OUT_), (0.08, peak, LINEAR, IN), (AIR_T0, peak, LINEAR, IN)]
    arc(spec, AIR_T0, AIR_T1, peak, plunge, 4)
    spec.append((0.45, with_(plunge, pel=(-24.0, 0.0, 0.0, 0.0, 0.12, 0.0)), CUBIC, INOUT))
    return keys_of(spec)


def knife_draw():
    """Hand back to the sheath on the right hip (handle up, blade down the
    thigh), the knife ripped out and up in one rising arc out to the front
    right at full stretch, held a beat, then down into the guard (upper
    body; worked out on level hips)."""
    base = dict(pel=(0.0, 0.0, 0.0, 0.0, -0.04, 0.0), rf=F(0.5, 0.0), lf=F(-0.5, 0.0))
    loose = with_(KNIFE, **base, chest=(-2.0, 0.0, 0.0), hd=(2.0, 0.0, 0.0), arm=(0.0, -82.0, 1.45),
                  up=(0.0, 0.0, -1.0), lw=(-0.45, -1.4, -0.3), lh=(0.0, 0.0, 0.0))
    grab = with_(KNIFE, **base, chest=(-10.0, -16.0, -6.0), hd=(6.0, 10.0, 0.0), up=(0.0, 0.0, -1.0),
                 lw=(-0.4, -1.3, -0.4), lh=(0.0, 0.0, 0.0))
    grab = arm_to(grab, (0.72, -0.72, 0.45))
    flash = with_(KNIFE, **base, chest=(-2.0, -14.0, 0.0), hd=(-4.0, 12.0, 0.0), arm=(320.0, 32.0, REACH),
                  lw=(0.35, -0.55, 0.35), lh=(0.0, 0.0, 0.0))
    guard = with_(KNIFE, **base, arm=(348.0, -22.0, 1.42))
    spec = [(0.0, loose, CUBIC, OUT_), (0.1, grab, LINEAR, IN), (0.12, grab, LINEAR, IN)]
    arc(spec, 0.12, 0.19, grab, flash, 4)
    spec += [(0.27, with_(spec[-1][1], arm=(322.0, 34.0, REACH)), CUBIC, INOUT), (0.4, guard, CUBIC, INOUT)]
    keys = keys_of(spec)
    PROPS["knife"]["stow"] = stow_from(keys[1][1], "Right", "LowerTorso")
    return keys


KNIFE_PROPS = [("knife", [(0.0, "R")])]
clip("KnifeIdle", knife_idle(), loop=True, priority=IDLE, group="Knife", label="Idle",
     desc="Bowie knife in a forward grip: low wide stance, left foot ahead, the knife arm out in front with the "
          "point aimed low at the target, the left hand up open by the chin. Breathing.", props=KNIFE_PROPS)
clip("KnifeDraw", knife_draw(), loop=False, priority=ACTION2, only=UPPER, group="Knife", label="Draw",
     desc="Hand back to the sheath on the right hip, the knife ripped out and up in one rising arc out to the front "
          "right at full stretch, held a beat, then down into the guard. Upper body.",
     props=[("knife", [(0.0, "stow"), (0.1, "R")])],
     lua="KnifeDraw: in the hand at 0.1 s; the rising flourish 0.12-0.19 s (no hit)")


def _hit(keys, t):
    return tip_of(keys, t, "Right", KNIFE_TIP)


def _front(keys, t0, t1):
    """The key inside a sweep where the blade points most nearly straight ahead."""
    best = None
    for t, pose, _, _ in keys:
        if t0 - 1e-6 <= t <= t1 + 1e-6:
            a = grip_frame(fk(pose), "Right")[1]
            b = tip_of([(t, pose)], t, "Right", KNIFE_TIP)
            ahead_by = a[2] - b[2]  # how far the blade runs toward -Z
            if best is None or ahead_by > best[0]:
                best = (ahead_by, t)
    return best[1]


_k1, _k2, _k3, _ka = knife_slash1(), knife_slash2(), knife_slash3(), knife_air_stab()
_h1, _h2, _h3 = _front(_k1, 0.1, 0.16), _front(_k2, 0.1, 0.16), _front(_k3, SPIN_T0, SPIN_T1)
clip("KnifeSlash1", _k1, loop=False, priority=ACTION, group="Knife", label="Slash 1",
     desc="Combo 1: coiled hard right with the arm cocked out behind, then the hips and shoulders unwind and the "
          "locked arm sweeps the blade flat across to the far left as the left foot lunges; held, follow-through, "
          "back to the guard.",
     props=KNIFE_PROPS, events=[(0.1, "swing", ("knife", 0.16)), (_h1, "hit", _hit(_k1, _h1))],
     lua="KnifeSlash1: hit %.3f s, chains from 0.24 s" % _h1)
clip("KnifeSlash2", _k2, loop=False, priority=ACTION, group="Knife", label="Slash 2",
     desc="Combo 2, the return: coiled left with the arm folded low across the body, then a rising backhand "
          "ripped out to the far right at full stretch, the right foot stepping wide; held, follow-through.",
     props=KNIFE_PROPS, events=[(0.1, "swing", ("knife", 0.16)), (_h2, "hit", _hit(_k2, _h2))],
     lua="KnifeSlash2: hit %.3f s, chains from 0.24 s" % _h2)
clip("KnifeSlash3", _k3, loop=False, priority=ACTION, group="Knife", label="Slash 3",
     desc="Finisher: deep crouch, a jump with a full turn in the air, the locked arm out so the blade sweeps a "
          "circle round the body, then up over the head and driven straight down into the ground as the body "
          "lands on one knee with the left hand planted; held, then up to the guard.",
     props=KNIFE_PROPS,
     events=[(SPIN_T0, "swing", ("knife", SPIN_T1)), (_h3, "hit", _hit(_k3, _h3)),
             (PLUNGE_T0, "swing", ("knife", PLUNGE_T1)), (PLUNGE_T1, "hit", _hit(_k3, PLUNGE_T1))],
     lua="KnifeSlash3: spin 0.16-0.38 s (hit %.3f s in front; the blade circles the body, so a radius check "
         "suits it), stab into the ground 0.50 s; feet off the ground 0.14-0.47 s; holds the landing to 0.82 s"
         % _h3)
clip("KnifeAirStab", _ka, loop=False, priority=ACTION, group="Knife", label="Air stab",
     desc="In the air: both hands take the knife up over the head, the body arched, then it plunges over the "
          "top and straight down below the feet with the knees tucked up; holds that pose for the fall.",
     props=KNIFE_PROPS,
     events=[(AIR_T0, "swing", ("knife", AIR_T1)), (AIR_T1, "hit", _hit(_ka, AIR_T1))],
     lua="KnifeAirStab: plunge pose from 0.17 s, held to 0.45 s: freeze it there (AdjustSpeed 0) until the "
         "landing, then deal the hit where the point lands")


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
                rf=(0.42, -0.65, 12.0, -2.0, 0.8, -20.0), lf=(-0.6, 0.05, 30.0, -10.0, 0.47, -30.0),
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
# A cocky boxer up on the balls of the feet. Every punch is thrown from the
# floor: a load, a two- or three-frame snap into a locked arm (shoulder to
# wrist at full reach, the forearm on the punch's line), a held contact,
# then back to the guard. The hands are empty: `rw`/`lw` are the wrists'
# offsets from their shoulders and `rwd`/`lwd` the forearms' lines.

def tween(spec, t0, t1, a, b, n, step=None, lift=0.15, curve=None):
    """Append a LINEAR run of n+1 states from a (at t0) to b (at t1):
    `curve` reshapes the blend (u -> w), `step` names a foot that comes off
    the ground mid-way. Returns the last state."""
    s = a
    for i in range(n + 1):
        u = i / n
        s = lerp(a, b, curve(u) if curve else u)
        if step and 0 < i < n:
            f = list(s[step])
            f[4] += lift * math.sin(math.pi * u)
            s[step] = tuple(f)
        if i or not spec or spec[-1][0] < t0 - 1e-6:
            spec.append((t0 + (t1 - t0) * u, s, LINEAR, IN))
    return s


def smooth01(u):
    return u * u * (3.0 - 2.0 * u)


def ball(bx, bz, yaw, lift=0.0, pitch=0.0, turn=0.0):
    """A foot that rises and pivots on its toes: the ankle set back from the
    middle of the toe edge (bx, bz) against the way the toes point, by as
    much as the pitched sole reaches (so a heel coming up leaves the toes
    where they were)."""
    y, k = math.radians(yaw), 0.5 * math.cos(math.radians(pitch))
    return F(bx + k * math.sin(y), bz + k * math.cos(y), yaw, turn, lift, pitch)


def fist_dir(s, side, yaw, pitch, reach=1.62):
    """State s with `side`'s arm thrown out along (yaw, pitch), the forearm
    on the same line."""
    k = "rw" if side == "Right" else "lw"
    return with_(s, **{k: tuple(vscale(bdir(yaw, pitch), reach)), k + "d": (yaw, pitch)})


def fist_at(s, side, target, reach=1.62, pitch=None):
    """State s with `side`'s arm locked out toward `target` (root space), or
    only aimed at it sideways when `pitch` is given."""
    d = _unit(vsub(target, shoulder(side, tuple(s["pel"]), tuple(s["chest"]))))
    p = math.degrees(math.asin(d[1])) if pitch is None else pitch
    return fist_dir(s, side, math.degrees(math.atan2(-d[0], -d[2])), p, reach)


JAB_PITCH, CROSS_PITCH = 16.0, 18.0  # straight punches: a little up from the low shoulders
BOX = dict(
    pel=(-4.0, -32.0, 0.0, 0.0, -0.36, 0.0), chest=(-10.0, 12.0, 0.0), hd=(12.0, 20.0, 0.0),
    rf=ball(1.07, 0.18, -45.0, 0.0, -22.0), lf=ball(-0.28, -1.08, -20.0, 0.0, -12.0, -4.0),
    rw=(-0.5, 0.2, -0.55), rwd=(25.0, 62.0), rh=(0.0, 0.0, 0.0),
    lw=(0.3, 0.15, -0.95), lwd=(-10.0, 45.0), lh=(0.0, 0.0, 0.0), true_sole=True,
)
GUARD_LEN = 1.0


def fist_guard():
    """Two bounces a loop up on the balls of the feet: the knees give and
    the heels kiss down, then up onto the toes again; the shoulders roll one
    way on the first bounce and the other way on the second, the lead fist
    pawing out and back. 16 linear keys so it never stops."""
    spec = []
    n = 20
    for i in range(n + 1):
        ph = i / n
        b = 0.5 - 0.5 * math.cos(4.0 * math.pi * ph)   # 0 up on the toes, 1 down in the knees
        r = math.sin(2.0 * math.pi * ph)                # the shoulder roll: one way, then the other
        up = 1.0 - b
        hop = 0.07 * max(0.0, (up - 0.75) / 0.25)       # the toes just leave the floor at the top
        s = with_(BOX,
                  pel=(-5.0 - 4.0 * b, -32.0 + 8.0 * r, 4.0 * r, 0.06 * r, -0.26 - 0.34 * b + hop, 0.0),
                  chest=(-12.0 - 6.0 * b, 12.0 + 16.0 * r, -12.0 * r), hd=(14.0 + 6.0 * b, 20.0 - 22.0 * r, 8.0 * r),
                  rf=ball(1.07, 0.18, -45.0, hop, -10.0 - 20.0 * up), lf=ball(-0.28, -1.08, -20.0, hop, -4.0 - 16.0 * up, -4.0),
                  rw=(-0.5, 0.2 - 0.1 * b, -0.55 + 0.08 * r), lw=(0.3, 0.15 - 0.15 * b, -0.95 - 0.25 * r))
        spec.append((GUARD_LEN * ph, s, LINEAR, IN))
    return keys_of(spec)


JAB_HIT = 0.13


def jab():
    """Step-jab: a flick of load (lead hand drawn back a touch, hips set),
    then the lead foot steps in as the left shoulder snaps forward, the
    hips turn in and the arm locks out at the chin; held two frames, then
    the foot steps back out into the guard."""
    load = with_(BOX, pel=(-2.0, -26.0, 1.0, 0.03, -0.42, 0.06), chest=(-8.0, 22.0, 3.0), hd=(10.0, 8.0, 0.0),
                 lw=(0.25, 0.08, -0.7), lwd=(-10.0, 35.0))
    out = with_(BOX, pel=(-6.0, -48.0, -3.0, -0.05, -0.46, -0.34), chest=(-16.0, -24.0, 6.0), hd=(16.0, 64.0, -6.0),
                lf=F(-0.5, -1.15, -20.0, -4.0, 0.0, -4.0), rf=ball(1.07, 0.18, -45.0, 0.0, -36.0),
                rw=(-0.6, 0.24, -0.45))
    out = fist_at(out, "Left", (0.0, 0.0, -4.0), pitch=JAB_PITCH)
    held = with_(out, chest=(-18.0, -27.0, 7.0))
    held = fist_at(held, "Left", (-0.05, 0.0, -4.0), pitch=JAB_PITCH - 1.0)
    spec = [(0.0, BOX, CUBIC, OUT_), (0.05, load, LINEAR, IN)]
    tween(spec, 0.05, JAB_HIT, load, out, 4, step="lf", lift=0.2, curve=lambda u: u ** 1.4)
    spec.append((0.19, held, LINEAR, IN))
    tween(spec, 0.19, 0.42, held, BOX, 4, step="lf", lift=0.16, curve=smooth01)
    return keys_of(spec)


CROSS_HIT = 0.17


def cross():
    """Right cross: the weight sinks back onto the rear leg with the hips
    turned away, then the rear foot pivots up onto its ball, the hips whip
    round about 70 degrees with the chest on top, and the right arm locks
    out past the lead hand with the whole body leaning in behind it; held,
    then back to the guard."""
    load = with_(BOX, pel=(-2.0, -46.0, 2.0, 0.08, -0.46, 0.12), chest=(-6.0, 4.0, 5.0), hd=(10.0, 40.0, 0.0),
                 rf=ball(1.07, 0.18, -45.0, 0.0, -8.0), rw=(-0.38, 0.18, -0.4), rwd=(30.0, 50.0))
    out = with_(BOX, pel=(-8.0, 24.0, -5.0, -0.1, -0.5, -0.4), chest=(-16.0, 34.0, -8.0), hd=(20.0, -56.0, 0.0),
                rf=ball(1.07, 0.18, 5.0, 0.0, -48.0), lf=ball(-0.28, -1.08, -20.0, 0.0, -2.0, -4.0),
                lw=(0.5, 0.3, -0.38), lwd=(-25.0, 68.0))
    out = fist_at(out, "Right", (-0.1, 0.0, -4.0), pitch=CROSS_PITCH)
    held = with_(out, pel=(-10.0, 27.0, -6.0, -0.12, -0.53, -0.44), chest=(-18.0, 36.0, -9.0))
    held = fist_at(held, "Right", (-0.15, 0.0, -4.0), pitch=CROSS_PITCH - 1.0)
    spec = [(0.0, BOX, CUBIC, OUT_), (0.08, load, LINEAR, IN)]
    tween(spec, 0.08, CROSS_HIT, load, out, 4, curve=lambda u: u ** 1.3)
    spec.append((0.25, held, LINEAR, IN))
    tween(spec, 0.25, 0.55, held, BOX, 5, curve=smooth01)
    return keys_of(spec)


UPPER_T0, UPPER_T1 = 0.21, 0.31   # the drive up from the squat
UPPER_HIT = 0.265


def uppercut():
    """Squash and stretch: a deep dip, hips sunk and turned away, the right
    shoulder dropped and the right fist down by the knee; held a beat; then
    the legs explode, the heels come off the floor, the hips whip round and
    the body stretches tall, the locked arm driving the fist up past the
    head; held up there, a squash as the heels come down, back to the
    guard."""
    flat_r, flat_l = ball(1.07, 0.18, -45.0), ball(-0.28, -1.08, -20.0, 0.0, 0.0, -4.0)
    dip = with_(BOX, pel=(-16.0, -46.0, -12.0, 0.12, -0.92, 0.08), chest=(-24.0, -16.0, -12.0), hd=(24.0, 52.0, 6.0),
                rf=flat_r, lf=flat_l, rw=(-0.05, -1.0, -0.45), rwd=(20.0, 10.0), rh=(0.0, 0.0, 0.0),
                lw=(0.22, 0.28, -0.72), lwd=(-15.0, 62.0))
    sunk = with_(dip, pel=(-18.0, -48.0, -13.0, 0.13, -0.98, 0.1), chest=(-26.0, -18.0, -13.0))
    contact = with_(BOX, pel=(-4.0, -12.0, -2.0, 0.02, -0.4, -0.06), chest=(-8.0, 10.0, -2.0), hd=(14.0, 4.0, 0.0),
                    rf=ball(1.07, 0.18, -38.0, 0.0, -22.0), lf=ball(-0.28, -1.08, -20.0, 0.0, -14.0, -4.0),
                    lw=(0.4, 0.15, -0.4), lwd=(-25.0, 66.0))
    contact = fist_at(contact, "Right", (0.05, 1.25, -1.95), 1.55)
    top = with_(BOX, pel=(4.0, 12.0, 8.0, -0.05, -0.05, -0.12), chest=(8.0, 24.0, 14.0), hd=(12.0, -32.0, 0.0),
                rf=ball(1.07, 0.18, -30.0, 0.0, -42.0), lf=ball(-0.28, -1.08, -20.0, 0.0, -36.0, -4.0),
                lw=(0.45, 0.0, -0.35), lwd=(-30.0, 70.0))
    top = fist_dir(top, "Right", -6.0, 76.0)
    tall = with_(top, pel=(5.0, 14.0, 9.0, -0.06, -0.03, -0.13), chest=(11.0, 26.0, 16.0), hd=(16.0, -34.0, 0.0))
    tall = fist_dir(tall, "Right", -8.0, 82.0)
    land = with_(BOX, pel=(-8.0, -20.0, 0.0, 0.0, -0.56, -0.04), chest=(-14.0, 18.0, 0.0), hd=(16.0, 6.0, 0.0),
                 rf=ball(1.07, 0.18, -45.0, 0.0, -4.0), lf=ball(-0.28, -1.08, -20.0, 0.0, 0.0, -4.0))
    spec = [(0.0, BOX, CUBIC, OUT_), (0.15, dip, LINEAR, IN), (UPPER_T0, sunk, LINEAR, IN)]
    tween(spec, UPPER_T0, UPPER_HIT, sunk, contact, 3, curve=lambda u: u ** 1.3)
    tween(spec, UPPER_HIT, UPPER_T1, contact, top, 2)
    spec.append((0.42, tall, LINEAR, IN))
    tween(spec, 0.42, 0.58, tall, land, 3, curve=smooth01)
    spec.append((0.84, BOX, CUBIC, INOUT))
    return keys_of(spec)


_j, _c, _u = jab(), cross(), uppercut()
clip("FistGuard", fist_guard(), loop=True, priority=IDLE, group="Fists", label="Guard",
     desc="Cocky boxer's guard, left side forward, up on the balls of the feet: two bounces a loop with real give "
          "in the knees, the shoulders rolling one way then the other, the lead fist pawing.")
clip("Jab", _j, loop=False, priority=ACTION, group="Fists", label="Jab",
     desc="Step-jab: a flick of load, then the lead foot steps in as the left shoulder snaps forward and the arm "
          "locks out at the chin, the hips turned in; held, then the foot steps back out into the guard.",
     events=[(0.05, "swing", ("left_fist", JAB_HIT)), (JAB_HIT, "hit", tip_of(_j, JAB_HIT, "Left", FIST))],
     lua="Jab: hit %.2f s" % JAB_HIT)
clip("Cross", _c, loop=False, priority=ACTION, group="Fists", label="Cross",
     desc="Right cross: weight sunk back, then the rear foot pivots up on its ball, the hips and chest whip round "
          "about 70 degrees and the right arm locks out past the lead hand with the body leaning in; held, back.",
     events=[(0.08, "swing", ("right_fist", CROSS_HIT)), (CROSS_HIT, "hit", tip_of(_c, CROSS_HIT, "Right", FIST))],
     lua="Cross: hit %.2f s" % CROSS_HIT)
clip("Uppercut", _u, loop=False, priority=ACTION, group="Fists", label="Uppercut",
     desc="Uppercut: a deep squash with the right fist dropped by the knee, then the legs explode, the heels leave "
          "the floor and the body stretches tall as the locked arm drives the fist up past the head; held, a squash "
          "as the heels land, back to the guard.",
     events=[(UPPER_T0, "swing", ("right_fist", UPPER_T1)), (UPPER_HIT, "hit", tip_of(_u, UPPER_HIT, "Right", FIST))],
     lua="Uppercut: hit %.3f s" % UPPER_HIT)


# --- thrown --------------------------------------------------------------------------

# a bigger throwing knife than common's, so it reads in the blocky hand
PROPS["throwing_knife"] = dict(PROPS["throwing_knife"])
PROPS["throwing_knife"]["boxes"] = [((0.12, 0.18, 0.36), (0, 0, 0.0), (0, 0, 0), (34, 34, 40)),
                                    ((0.06, 0.24, 0.85), (0, 0, -0.6), (0, 0, 0), (196, 204, 214))]
PROPS["throwing_knife"]["tip"] = (0, 0, -1.05)

DYN_TIP = PROPS["dynamite"]["tip"]
# Thrown items ride on the arm's line (`arm` = yaw, pitch, shoulder to
# wrist), so a locked arm and the item make one lever. Pitch past 90 goes
# on over the top: -205 is behind and up, -270 straight up, -320 ahead and
# up, so one pitch number can carry the arm round a full windmill.
TOSS = dict(
    pel=(0.0, 0.0, 0.0, 0.0, -0.06, 0.0), chest=(-2.0, 0.0, 0.0), hd=(2.0, 0.0, 0.0),
    rf=F(0.5, 0.05), lf=F(-0.5, -0.05),
    arm=(0.0, -82.0, 1.45), up=(0.0, 0.0, -1.0), lw=(-0.45, -1.4, -0.3), lh=(0.0, 0.0, 0.0), true_sole=True,
)


def right_wrist(s):
    return vadd(shoulder("Right", tuple(s["pel"]), tuple(s["chest"])), vscale(bdir(*s["arm"][:2]), s["arm"][2]))


def left_on(s, point):
    """State s with the left wrist on `point` (root space)."""
    return with_(s, lw=tuple(vsub(point, shoulder("Left", tuple(s["pel"]), tuple(s["chest"])))))


DYN_SPARK = 0.27
DYN_T0, DYN_REL, DYN_T1 = 0.68, 0.77, 0.92   # cocked, released, followed through


def dynamite_throw():
    """A cartoon pitcher: a stick pulled off the belt and the fuse thumbed
    alight, then the set (the left knee pulled up high, hips turned right
    round so the back faces the target, both hands at the chest), the arm
    windmilling down and far back as the lead foot strides out long, the
    hips and chest whipping round as the locked arm comes over the top and
    lets go up and out, and a follow-through that folds the body over the
    front leg with the arm across to the left knee and the back foot kicked
    up off the ground. Then down, and the lead foot steps back."""
    grab = arm_to(with_(TOSS, chest=(-8.0, -6.0, 0.0), hd=(14.0, -4.0, 0.0)), (0.72, -0.72, -0.62))
    light = with_(TOSS, chest=(-8.0, 14.0, 0.0), hd=(24.0, -12.0, 0.0), arm=(30.0, 15.0, 1.2), up=(0.0, 1.0, 0.0))
    fuse = vadd(right_wrist(light), vscale(bdir(30.0, 15.0), 0.95))
    light = left_on(light, vadd(fuse, (0.0, -0.1, 0.18)))
    flick = with_(left_on(light, vadd(fuse, (0.18, 0.2, 0.25))), lh=(-30.0, 0.0, 0.0))
    sett = with_(TOSS, pel=(4.0, -74.0, 0.0, 0.25, -0.02, 0.05), chest=(10.0, -18.0, 0.0), hd=(8.0, 82.0, 0.0),
                 rf=ball(0.98, -0.08, -75.0), lf=F(0.25, -0.5, -70.0, -6.0, 0.95, -25.0), up=(0.0, 1.0, 0.0))
    sett = arm_to(sett, (0.85, 0.0, -0.05))
    sett = left_on(sett, vadd(right_wrist(sett), (0.05, 0.05, -0.3)))
    cock = with_(TOSS, pel=(6.0, -58.0, 4.0, 0.1, -0.62, -0.55), chest=(14.0, -26.0, 6.0), hd=(4.0, 80.0, 0.0),
                 rf=ball(0.98, -0.08, -75.0), lf=F(-0.35, -1.7, -25.0, -6.0), arm=(20.0, -205.0, REACH), up=(0.0, 1.0, 0.0),
                 lw=(0.1, 0.15, -1.55))
    rel = with_(TOSS, pel=(-12.0, 28.0, -4.0, -0.15, -0.6, -1.1), chest=(-26.0, 22.0, -6.0), hd=(22.0, -45.0, 0.0),
                rf=ball(0.98, -0.08, -15.0, 0.0, -50.0), lf=F(-0.35, -1.7, -25.0, -6.0), arm=(8.0, -322.0, REACH),
                lw=(0.55, -0.5, 0.35))
    follow = with_(rel, pel=(-10.0, 42.0, -6.0, -0.2, -0.6, -1.1), chest=(-22.0, 30.0, -8.0), hd=(22.0, -50.0, 0.0),
                   rf=F(0.6, 0.2, -10.0, 0.0, 0.75, -60.0), arm=(50.0, -415.0, 1.5), lw=(0.6, -0.9, 0.6))
    spec = [(0.0, TOSS, CUBIC, OUT_), (0.1, grab, CUBIC, OUT_), (0.22, light, LINEAR, IN), (DYN_SPARK, flick, CUBIC, OUT_),
            (0.31, light, CUBIC, INOUT)]
    # the back foot hops round to face across first, then the knee comes up
    turn = with_(lerp(light, sett, 0.45), rf=sett["rf"], lf=ball(-0.5, -0.55, -40.0, 0.0, -25.0, -6.0))
    tween(spec, 0.31, 0.4, light, turn, 3, step="rf", lift=0.12, curve=smooth01)
    spec.append((0.5, sett, CUBIC, OUT_))
    tween(spec, 0.5, DYN_T0, sett, cock, 4)
    arc(spec, DYN_T0, DYN_REL, cock, rel, 5)
    end = arc(spec, DYN_REL, DYN_T1, rel, follow, 3)[-1]
    hang = with_(end, pel=(-12.0, 44.0, -6.0, -0.22, -0.62, -1.12), rf=F(0.6, 0.25, -10.0, 0.0, 0.85, -65.0),
                 arm=(52.0, -420.0, 1.45))
    down = with_(TOSS, pel=(-6.0, 20.0, 0.0, -0.05, -0.42, -0.7), chest=(-10.0, 10.0, 0.0), hd=(10.0, -24.0, 0.0),
                 rf=F(0.5, 0.35, -15.0), lf=F(-0.35, -1.7, -25.0, -6.0), arm=(10.0, -80.0, 1.45),
                 up=(0.0, 0.0, -1.0), lw=(-0.2, -1.35, -0.2))
    spec += [(1.02, hang, CUBIC, INOUT), (1.14, down, CUBIC, INOUT)]
    tween(spec, 1.14, 1.36, down, with_(TOSS, rf=F(0.5, 0.35)), 4, step="lf", lift=0.2, curve=smooth01)
    return keys_of(spec)


KT_SNATCH, KT_T0, KT_REL = 0.1, 0.34, 0.42


def knife_throw():
    """A sharp snap from the chest (upper body; on level hips): a throwing
    knife snatched from the left side of the chest, the shoulders wound far
    round to the left with the knife cocked back over the left shoulder and
    the left arm pointing at the target, a beat of coil, then the chest
    whips round the other way and the locked arm slings the knife out
    side-arm, released straight ahead at full stretch; it follows through
    out to the right and settles."""
    base = dict(pel=(0.0, 0.0, 0.0, 0.0, -0.04, 0.0), rf=F(0.5, 0.0), lf=F(-0.5, 0.0))
    loose = with_(TOSS, **base)
    snatch = arm_to(with_(loose, chest=(-8.0, 32.0, 0.0), hd=(8.0, -28.0, 0.0), up=(0.0, 1.0, 0.0), lw=(0.2, -1.1, 0.5)),
                    (-0.5, 0.3, -0.8))
    cocked = with_(loose, chest=(0.0, 60.0, 10.0), hd=(4.0, -55.0, -6.0), arm=(112.0, 30.0, 1.15), up=(0.0, 1.0, 0.0),
                   lw=(0.1, 0.2, -1.5))
    deeper = with_(cocked, chest=(2.0, 66.0, 12.0), hd=(4.0, -60.0, -6.0), arm=(120.0, 34.0, 1.2))
    release = with_(loose, chest=(-24.0, -34.0, -8.0), hd=(18.0, 30.0, 0.0), arm=(0.0, 2.0, REACH), up=(0.0, 1.0, 0.0),
                    lw=(0.5, -0.45, 0.2))
    follow = with_(release, chest=(-28.0, -50.0, -10.0), hd=(20.0, 40.0, 0.0), arm=(-70.0, -8.0, REACH),
                   lw=(0.55, -0.6, 0.45))
    spec = [(0.0, loose, CUBIC, OUT_), (KT_SNATCH, snatch, CUBIC, OUT_), (0.24, cocked, LINEAR, IN), (KT_T0, deeper, LINEAR, IN)]
    arc(spec, KT_T0, KT_REL, deeper, release, 5)
    end = arc(spec, KT_REL, 0.5, release, follow, 3)[-1]
    spec += [(0.62, with_(end, arm=(-74.0, -10.0, REACH)), CUBIC, INOUT), (0.92, loose, CUBIC, INOUT)]
    return keys_of(spec)


_dt, _kt = dynamite_throw(), knife_throw()
clip("DynamiteThrow", _dt, loop=False, priority=ACTION, group="Thrown", label="Dynamite",
     desc="Cartoon pitcher: a stick off the belt and the fuse thumbed alight, then the set with the left knee up "
          "high and the back to the target, the arm windmilling far back as the lead foot strides out long, the "
          "hips whipping round as the locked arm comes over the top and lets go, a follow-through folded over the "
          "front leg with the back foot kicked up, then down and a step back.",
     props=[("dynamite", [(0.0, "hide"), (0.1, "R"), (DYN_REL, "hide")])],
     events=[(DYN_SPARK, "spark", "dynamite"), (DYN_T0, "swing", ("dynamite", DYN_REL)),
             (DYN_REL, "throw", "dynamite")],
     lua="DynamiteThrow: in hand 0.10 s, fuse lit %.2f s, released %.2f s from %s (the left foot strides 1.7 "
         "studs ahead 0.50-0.68 s and steps back by 1.36 s)" % (DYN_SPARK, DYN_REL, str(tip_of(_dt, DYN_REL, "Right", DYN_TIP))))
clip("KnifeThrow", _kt, loop=False, priority=ACTION2, only=UPPER, group="Thrown", label="Knife",
     desc="A throwing knife snatched from the left side of the chest, the shoulders wound far round with it cocked "
          "over the left shoulder and the left arm pointing at the target, then the chest whips round and the "
          "locked arm slings it out side-arm, released straight ahead at full stretch. Upper body.",
     props=[("throwing_knife", [(0.0, "hide"), (KT_SNATCH, "R"), (KT_REL, "hide")])],
     events=[(KT_T0, "swing", ("throwing_knife", KT_REL)), (KT_REL, "throw", "throwing_knife")],
     lua="KnifeThrow: in hand %.2f s, released %.2f s" % (KT_SNATCH, KT_REL))
