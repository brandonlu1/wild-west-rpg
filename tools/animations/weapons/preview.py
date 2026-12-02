"""Previews for the weapon clips, without Studio.

  python -I preview.py sheets [Clip ...]   contact sheets (PNG) in previews/
  python -I preview.py json <out.json>     every clip as data for the review page

Sampling follows Roblox: each joint goes from one keyframe to the next with
the earlier keyframe's easing (Constant jumps to the next pose), rotations
slerp, positions lerp; joints a clip gives weight 0 come from the clip under
it (`base`). The pictures are flat-shaded boxes, two tones like the game's
cel look: a 3/4 front view and a side view per moment.
"""
import json
import math
import os
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import build  # noqa: E402  (registers every clip)
from common import (CLIPS, PROPS, JOINTS_ALL, fk, grip_frame, matrix, _mul, _apply, _transpose, vadd,  # noqa: E402
                    CONSTANT, LINEAR, IN, OUT_, INOUT, ZERO, RIG)
import make_clips as mc  # noqa: E402

OUT = os.path.join(HERE, "previews")
BY_NAME = {c["name"]: c for c in CLIPS}
# existing clips that can sit underneath
for name, keys, loop, priority, only in mc.CLIPS:
    if name in ("AnimeIdle", "GunslingerIdle", "AnimeWalk"):
        BY_NAME.setdefault(name, dict(name=name, keys=keys, loop=loop, priority=priority, only=only, props=[],
                                      events=[], base=None))


# --- sampling -----------------------------------------------------------------

def ease(style, direction, u):
    if style == LINEAR:
        return u
    if style == CONSTANT:
        return 1.0  # measured: Constant jumps straight to the next keyframe's pose
    if direction == IN:
        return u ** 3
    if direction == OUT_:
        return 1 - (1 - u) ** 3
    return 4 * u ** 3 if u < 0.5 else 1 - (-2 * u + 2) ** 3 / 2


def quat(R):
    t = R[0][0] + R[1][1] + R[2][2]
    if t > 0:
        s = math.sqrt(t + 1.0) * 2
        return ((R[2][1] - R[1][2]) / s, (R[0][2] - R[2][0]) / s, (R[1][0] - R[0][1]) / s, 0.25 * s)
    if R[0][0] > R[1][1] and R[0][0] > R[2][2]:
        s = math.sqrt(1.0 + R[0][0] - R[1][1] - R[2][2]) * 2
        return (0.25 * s, (R[0][1] + R[1][0]) / s, (R[0][2] + R[2][0]) / s, (R[2][1] - R[1][2]) / s)
    if R[1][1] > R[2][2]:
        s = math.sqrt(1.0 + R[1][1] - R[0][0] - R[2][2]) * 2
        return ((R[0][1] + R[1][0]) / s, 0.25 * s, (R[1][2] + R[2][1]) / s, (R[0][2] - R[2][0]) / s)
    s = math.sqrt(1.0 + R[2][2] - R[0][0] - R[1][1]) * 2
    return ((R[0][2] + R[2][0]) / s, (R[1][2] + R[2][1]) / s, 0.25 * s, (R[1][0] - R[0][1]) / s)


def slerp(a, b, u):
    d = sum(a[i] * b[i] for i in range(4))
    if d < 0:
        b, d = tuple(-c for c in b), -d
    if d > 0.9995:
        q = tuple(a[i] + (b[i] - a[i]) * u for i in range(4))
    else:
        th = math.acos(d)
        s = math.sin(th)
        q = tuple((math.sin((1 - u) * th) * a[i] + math.sin(u * th) * b[i]) / s for i in range(4))
    n = math.sqrt(sum(c * c for c in q))
    return tuple(c / n for c in q)


def qmat(q):
    x, y, z, w = q
    return [[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
            [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
            [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]


def length(c):
    return c["keys"][-1][0]


def sample(c, t):
    """{joint: (R, offset)} for clip c at time t."""
    keys = c["keys"]
    end = length(c)
    if c["loop"] and end > 0:
        t = t % end
    t = max(0.0, min(end, t))
    i = 0
    while i < len(keys) - 2 and keys[i + 1][0] <= t:
        i += 1
    a, b = keys[i], keys[min(i + 1, len(keys) - 1)]
    span = b[0] - a[0]
    u = 0.0 if span <= 0 else max(0.0, min(1.0, (t - a[0]) / span))
    out = {}
    for j in JOINTS_ALL:
        pa, pb = a[1].get(j, ZERO), b[1].get(j, ZERO)
        w = ease(a[2], a[3], u)
        R = qmat(slerp(quat(matrix(*pa[:3])), quat(matrix(*pb[:3])), w))
        out[j] = (R, [pa[3 + k] + (pb[3 + k] - pa[3 + k]) * w for k in range(3)])
    return out


def layered(c, t):
    """The clip over its base (joints it doesn't move come from the base)."""
    top = sample(c, t)
    if c.get("only") is not None:
        base = BY_NAME.get(c.get("base") or "AnimeIdle")
        under = sample(base, t) if base else {}
        for j in JOINTS_ALL:
            if j not in c["only"]:
                top[j] = under.get(j, (matrix(0, 0, 0), [0.0, 0.0, 0.0]))
    return top


def to_pose(sampled):
    """Back to the euler form fk() takes."""
    from common import _euler
    return {j: tuple(_euler(R)) + tuple(p) for j, (R, p) in sampled.items()}


# --- props ---------------------------------------------------------------------

def where_at(timeline, t):
    w = "hide"
    for at, place in timeline:
        if t + 1e-6 >= at:
            w = place
    return w


def prop_frame(parts, name, place):
    """(R, p) of a prop's grip origin in root space, or None when hidden."""
    if place in ("R", "L"):
        return grip_frame(parts, "Right" if place == "R" else "Left")
    if place[:2] in ("R@", "L@"):
        # held at an offset: the prop's origin = the hand's grip * offset
        x, y, z, rx, ry, rz = (float(v) for v in place[2:].split(","))
        R, p = grip_frame(parts, "Right" if place[0] == "R" else "Left")
        return _mul(R, matrix(rx, ry, rz)), vadd(p, _apply(R, (x, y, z)))
    if place == "stow":
        part, pos, rot = PROPS[name]["stow"]
        R, p = parts[part]
        return _mul(R, matrix(*rot)), vadd(p, _apply(R, pos))
    if place.startswith("ground:"):
        x, y, z, ry = (float(v) for v in place[7:].split(","))
        return matrix(0.0, ry, 0.0), [x, y, z]
    return None


def ring_boxes(radius, thick, colour, n=16):
    out = []
    for k in range(n):
        a = 2 * math.pi * k / n
        seg = 2 * math.pi * radius / n * 1.05
        out.append(((thick, thick, seg), (radius * math.sin(a), 0.0, -radius + radius * math.cos(a)),
                    (0.0, math.degrees(a) + 90.0, 0.0), colour))
    return out


def prop_boxes(name):
    p = PROPS[name]
    return ring_boxes(*p["ring"]) if "ring" in p else p["boxes"]


# --- drawing -------------------------------------------------------------------

COLOURS = {
    "Head": (236, 196, 150), "UpperTorso": (176, 72, 54), "LowerTorso": (70, 56, 46),
    "RightUpperArm": (196, 86, 64), "RightLowerArm": (196, 86, 64), "RightHand": (236, 196, 150),
    "LeftUpperArm": (140, 58, 44), "LeftLowerArm": (140, 58, 44), "LeftHand": (214, 172, 128),
    "RightUpperLeg": (70, 92, 130), "RightLowerLeg": (70, 92, 130), "RightFoot": (82, 50, 30),
    "LeftUpperLeg": (52, 70, 102), "LeftLowerLeg": (52, 70, 102), "LeftFoot": (66, 40, 24),
}
LIGHT = (0.45, 0.8, -0.4)


def box_faces(R, p, size, colour):
    hx, hy, hz = size[0] / 2, size[1] / 2, size[2] / 2
    corners = [[sx * hx, sy * hy, sz * hz] for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
    w = [vadd(p, _apply(R, c)) for c in corners]
    faces = [((0, 1, 3, 2), (-1, 0, 0)), ((4, 6, 7, 5), (1, 0, 0)), ((0, 4, 5, 1), (0, -1, 0)),
             ((2, 3, 7, 6), (0, 1, 0)), ((0, 2, 6, 4), (0, 0, -1)), ((1, 5, 7, 3), (0, 0, 1))]
    return [([w[i] for i in idx], _apply(R, n), colour) for idx, n in faces]


def scene(c, t):
    pose = to_pose(layered(c, t))
    parts = fk(pose)
    faces = []
    for name, (R, p) in parts.items():
        if name == "HumanoidRootPart":
            continue
        faces += box_faces(R, p, RIG["parts"][name]["size"], COLOURS[name])
    for prop, timeline in c.get("props", []):
        f = prop_frame(parts, prop, where_at(timeline, t))
        if f is None:
            continue
        R0, p0 = f
        for size, centre, rot, colour in prop_boxes(prop):
            faces += box_faces(_mul(R0, matrix(*rot)), vadd(p0, _apply(R0, centre)), size, colour)
    return faces, parts


class Canvas:
    def __init__(self, w, h, bg=(232, 220, 196)):
        self.w, self.h = w, h
        self.px = bytearray(bytes(bg) * (w * h))

    def poly(self, pts, colour):
        ys = [p[1] for p in pts]
        y0, y1 = max(0, int(math.ceil(min(ys)))), min(self.h - 1, int(math.floor(max(ys))))
        n = len(pts)
        col = bytes(colour)
        for y in range(y0, y1 + 1):
            xs = []
            for i in range(n):
                (ax, ay), (bx, by) = pts[i], pts[(i + 1) % n]
                if (ay <= y < by) or (by <= y < ay):
                    xs.append(ax + (y - ay) * (bx - ax) / (by - ay))
            if len(xs) < 2:
                continue
            xa, xb = max(0, int(math.ceil(min(xs)))), min(self.w - 1, int(math.floor(max(xs))))
            if xb >= xa:
                i0 = (y * self.w + xa) * 3
                self.px[i0:i0 + (xb - xa + 1) * 3] = col * (xb - xa + 1)

    def line(self, a, b, colour):
        steps = int(max(abs(b[0] - a[0]), abs(b[1] - a[1]))) + 1
        col = bytes(colour)
        for s in range(steps + 1):
            x = int(round(a[0] + (b[0] - a[0]) * s / steps))
            y = int(round(a[1] + (b[1] - a[1]) * s / steps))
            if 0 <= x < self.w and 0 <= y < self.h:
                i = (y * self.w + x) * 3
                self.px[i:i + 3] = col

    def blit(self, other, ox, oy):
        for y in range(other.h):
            if 0 <= oy + y < self.h:
                i = ((oy + y) * self.w + ox) * 3
                self.px[i:i + other.w * 3] = other.px[y * other.w * 3:(y + 1) * other.w * 3]

    def png(self, path):
        raw = b"".join(b"\x00" + bytes(self.px[y * self.w * 3:(y + 1) * self.w * 3]) for y in range(self.h))

        def chunk(tag, data):
            return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)
        with open(path, "wb") as f:
            f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", self.w, self.h, 8, 2, 0, 0, 0))
                    + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def view(yaw, pitch=12.0):
    a, b = math.radians(yaw), math.radians(pitch)
    look = [-math.sin(a) * math.cos(b), -math.sin(b), math.cos(a) * math.cos(b)]  # yaw 0: from the front
    up = [0.0, 1.0, 0.0]
    right = [look[1] * up[2] - look[2] * up[1], look[2] * up[0] - look[0] * up[2], look[0] * up[1] - look[1] * up[0]]
    n = math.sqrt(sum(c * c for c in right))
    right = [c / n for c in right]
    camup = [right[1] * look[2] - right[2] * look[1], right[2] * look[0] - right[0] * look[2],
             right[0] * look[1] - right[1] * look[0]]
    return look, right, camup


def draw(faces, yaw, w=230, h=300, scale=34.0, centre=(0.0, -0.6, 0.0)):
    look, right, camup = view(yaw)
    cv = Canvas(w, h)
    L = LIGHT
    ln = math.sqrt(sum(c * c for c in L))
    L = [c / ln for c in L]

    def proj(p):
        q = [p[i] - centre[i] for i in range(3)]
        return (w / 2 + sum(q[i] * right[i] for i in range(3)) * scale,
                h / 2 - sum(q[i] * camup[i] for i in range(3)) * scale,
                sum(q[i] * look[i] for i in range(3)))

    ground = mc.RIG_GROUND
    g = [proj((x, ground, z)) for x, z in ((-4, -4), (4, -4), (4, 4), (-4, 4))]
    cv.poly([(p[0], p[1]) for p in g], (206, 186, 150))
    drawn = []
    for pts, n, colour in faces:
        if sum(n[i] * look[i] for i in range(3)) >= 0:
            continue
        pp = [proj(p) for p in pts]
        depth = sum(p[2] for p in pp) / 4
        lit = sum(n[i] * L[i] for i in range(3))
        k = 1.0 if lit > 0.15 else 0.72
        drawn.append((depth, [(p[0], p[1]) for p in pp], tuple(min(255, int(c * k)) for c in colour)))
    drawn.sort(key=lambda d: -d[0])
    for _, pts, colour in drawn:
        cv.poly(pts, colour)
        for i in range(4):
            cv.line(pts[i], pts[(i + 1) % 4], (40, 30, 26))
    return cv


def moments(c, count=10):
    end = length(c)
    if end <= 0:
        return [0.0]
    times = sorted({round(k[0], 3) for k in c["keys"]} | {round(e[0], 3) for e in c.get("events", [])})
    if len(times) > count:
        times = [end * i / (count - 1) for i in range(count)]
        if c["loop"]:
            times = [end * i / count for i in range(count)]
    return times


def sheet(c, count=10):
    times = moments(c, count)
    w, h = 230, 300
    cv = Canvas(w * len(times), h * 2 + 4, (60, 50, 44))
    for i, t in enumerate(times):
        faces, _ = scene(c, t)
        cv.blit(draw(faces, 35.0), i * w, 0)
        cv.blit(draw(faces, 90.0), i * w, h + 4)
        # a tick for the time across the top: its length is t / end
        end = length(c) or 1
        for x in range(int((w - 8) * t / end)):
            cv.px[((2 * cv.w) + i * w + 4 + x) * 3:((2 * cv.w) + i * w + 5 + x) * 3] = bytes((200, 40, 40))
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, c["name"] + ".png")
    cv.png(path)
    return path, times


def export(path):
    data = {"rig": RIG, "props": {}, "clips": []}
    for name, p in PROPS.items():
        data["props"][name] = {"boxes": [[list(s), list(c), list(r), list(col)] for s, c, r, col in prop_boxes(name)],
                               "tip": list(p["tip"])}
        if "stow" in p:
            data["props"][name]["stow"] = [p["stow"][0], list(p["stow"][1]), list(p["stow"][2])]
    names = [c["name"] for c in CLIPS]
    for extra in ("AnimeIdle", "AnimeWalk"):
        names.append(extra)
    for name in names:
        c = BY_NAME[name]
        keys = []
        for t, poses, style, direction in c["keys"]:
            keys.append([round(t, 4), style, direction,
                         {j: [round(v, 4) for v in poses[j]] for j in JOINTS_ALL if j in poses
                          and any(abs(v) > 1e-6 for v in poses[j])}])
        data["clips"].append({
            "name": name, "loop": c["loop"], "priority": c["priority"],
            "only": sorted(c["only"]) if c.get("only") else None, "keys": keys,
            "group": c.get("group"), "label": c.get("label"), "desc": c.get("desc"),
            "props": [[p, [[round(t, 3), w] for t, w in tl]] for p, tl in c.get("props", [])],
            "events": [[round(e[0], 3), e[1], e[2]] for e in c.get("events", [])],
            "base": c.get("base"), "speed": c.get("speed"),
        })
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, separators=(",", ":"))
    return path


if __name__ == "__main__":
    if len(sys.argv) > 2 and sys.argv[1] == "json":
        print(export(sys.argv[2]))
    else:
        wanted = sys.argv[2:]
        for c in CLIPS:
            if wanted and c["name"] not in wanted:
                continue
            path, times = sheet(c)
            print(c["name"], " ".join(f"{t:.2f}" for t in times), "->", os.path.relpath(path, HERE))
