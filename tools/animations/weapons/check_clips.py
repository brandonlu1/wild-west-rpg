"""Body checks for the weapon and tool clips, without Studio (2026-12-02).

  python -I check_clips.py Clip [Clip ...]

Each clip is sampled at 60 fps the way preview.py samples it (the base clip
under upper-body clips) and the rig's part boxes are tested:

  arms   the deepest an arm box (upper arm, lower arm, hand) goes into the
         torso or head boxes, in studs (separating-axis depth), with the time
         and the two parts. For an upper arm against the upper torso only its
         lower 62% counts: the top meets the torso at the shoulder joint.
  wrist  the worst wrist bend at the keys, as build.py prints it.
  slide  how far a planted foot slides (studs, both feet summed over the
         clip); a foot counts as planted when its sole is within 0.06 of the
         ground in both frames.
  sink   the lowest sole corner, below the ground when negative.

Tool clips load on their own (TOOLS_ONLY): only the named ones are solved,
though the pilot clips' elbow search still takes a minute or two each.
Other clips load every group.
"""
import os
import sys
import types

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

NAMES = [a for a in sys.argv[1:] if not a.startswith("-")]
os.environ.setdefault("TOOLS_ONLY", ",".join(NAMES))

from common import CLIPS, RIG, fk, wrist_bend, _apply  # noqa: E402
import make_clips as mc  # noqa: E402

import tools_clips  # noqa: E402,F401
if any(n not in {c["name"] for c in CLIPS} for n in NAMES):
    for group in ("longguns", "melee"):
        __import__(group)
sys.modules.setdefault("build", types.ModuleType("build"))  # preview imports build only to register clips
import preview  # noqa: E402

ARMS = [s + p for s in ("Right", "Left") for p in ("UpperArm", "LowerArm", "Hand")]
BODY = ["UpperTorso", "LowerTorso", "Head"]
FEET = ["RightFoot", "LeftFoot"]
GROUND = mc.RIG_GROUND
FPS = 60


def _box(parts, name, elbow_end=False):
    """(centre, axes, half sizes) of a part's box; with elbow_end, only the
    lower part of an upper arm (the top meets the torso at the shoulder joint)."""
    R, p = parts[name]
    half = [v / 2 for v in RIG["parts"][name]["size"]]
    axes = [[R[0][i], R[1][i], R[2][i]] for i in range(3)]
    if elbow_end:
        keep = 0.62 * half[1]
        p = [p[i] - (half[1] - keep) * axes[1][i] for i in range(3)]
        half = [half[0], keep, half[2]]
    return p, axes, half


def _cross(a, b):
    return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]


def _dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def depth(a, b):
    """How far two boxes overlap along their least-overlapping axis (0 when apart)."""
    pa, ax_a, ha = a
    pb, ax_b, hb = b
    d = [pb[i] - pa[i] for i in range(3)]
    best = None
    tests = ax_a + ax_b + [_cross(u, v) for u in ax_a for v in ax_b]
    for n in tests:
        ln = _dot(n, n) ** 0.5
        if ln < 1e-6:
            continue
        n = [v / ln for v in n]
        ra = sum(ha[i] * abs(_dot(ax_a[i], n)) for i in range(3))
        rb = sum(hb[i] * abs(_dot(ax_b[i], n)) for i in range(3))
        over = ra + rb - abs(_dot(d, n))
        if over <= 0:
            return 0.0
        best = over if best is None else min(best, over)
    return best or 0.0


def sole(parts, name):
    """(lowest corner y, centre) of a foot box."""
    p, axes, half = _box(parts, name)
    low = min(p[1] + sx * half[0] * axes[0][1] + sy * half[1] * axes[1][1] + sz * half[2] * axes[2][1]
              for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1))
    return low, p


def check(c):
    end = preview.length(c)
    n = max(1, int(round(end * FPS)))
    worst = (0.0, 0.0, "")
    slide, sink, last = 0.0, 1e9, None
    upper = c.get("only") is None
    for i in range(n + (0 if c["loop"] else 1)):
        t = end * i / n
        parts = fk(preview.to_pose(preview.layered(c, t)))
        for arm in ARMS:
            if c.get("only") is not None and arm not in c["only"]:
                continue
            for body in BODY:
                trim = arm.endswith("UpperArm") and body == "UpperTorso"
                dpt = depth(_box(parts, arm, trim), _box(parts, body))
                if dpt > worst[0]:
                    worst = (dpt, t, arm + "/" + body)
        if upper:
            now = {f: sole(parts, f) for f in FEET}
            for f in FEET:
                sink = min(sink, now[f][0] - GROUND)
                if last and now[f][0] - GROUND < 0.06 and last[f][0] - GROUND < 0.06:
                    a, b = now[f][1], last[f][1]
                    slide += ((a[0] - b[0]) ** 2 + (a[2] - b[2]) ** 2) ** 0.5
            last = now
    wrist = 0.0
    for _, pose, _, _ in c["keys"]:
        for side in ("Right", "Left"):
            if c["only"] is None or side + "Hand" in c["only"]:
                wrist = max(wrist, wrist_bend(pose, side))
    return worst, wrist, slide, (sink if upper else None)


if __name__ == "__main__":
    by_name = {c["name"]: c for c in CLIPS}
    for name in NAMES:
        (dpt, t, pair), wrist, slide, sink = check(by_name[name])
        where = "  at %.2f s %s" % (t, pair) if dpt > 0 else ""
        feet = "  slide %.2f  sink %+.2f" % (slide, sink) if sink is not None else "  (upper body)"
        print("%-16s arms %.2f%s  wrist %.0f%s" % (name, dpt, where, wrist, feet))
