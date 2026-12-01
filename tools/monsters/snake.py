"""
Rattlesnakes, v3: rebuilt to the Giant Scorpion's standard (user,
2026-12-01: "make a rattlesnake as good as the scorpion"; the scorpion is
the only reference model). Same language as the scorpion: a strong monster
silhouette, detail from FORM (keels, plates, shields, fangs, scutes) and
colour blocking by piece, no painted textures.

  Head     a real rattlesnake head, after the user's three references
           (2026-12-01: a dorsal photo, a taxidermy western diamondback, a
           striking drawing; "this is how i want the head to look"): a spade
           / heart from above with big round jowls, a sharp pinch to the neck
           and a short blunt snout; deep, flat-topped, the gape line curving
           down at the back; brow shields (supraocular) rising to a hard
           ledge over small slit-pupil eyes; heat pits and nostrils; a dark
           band from the eye to the jaw corner; long hooked fangs at the
           front of the upper jaw; a long pale lower jaw built from the
           skull's own section (flush when shut, teeth hidden); no horns.
           Grown out of the body as ONE skin (user: "make it look smooth and
           connected to the body"; the body's section blends into the
           skull's across the neck)
  Body     long (28 segments) and thick (user: "i still want it to be
           thick"), neck to rattle as one skin; overlapping
           belly scutes and back ridges in the shape itself
  Pattern  the rattlesnake diamonds as raised plates: a dark diamond shield
           on each segment with a pale raised rim round it, then black and
           pale tail bands
  Rattle   seven interlocking lobed segments
  Giant    the boss: the same snake bigger and thicker, a bone spike on every
           other diamond and a bigger rattle

Contract (unchanged, so Client SnakeRenderer needs no changes): each body
lies straight, head at -z, spine joint k at (0, 1, k) (CHORD 1), joint 0 =
the back of the head. Bones: Seg1 (root), Head (joint 0 to the snout, child
of Seg1), Seg2..Seg16. One skinned `Body`; rigid MeshParts are built in
place in the rest pose and ride a bone; Jaw and Mouth swing on `hinge`;
Fangs are built down (open) and fold back about `fangRoot`; the Tongue is
built at the origin along -z. Colour roles: body, jaw, mouth, fang, tongue,
rattle, horn, armour (dark), rim (pale), eye (Neon).

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/snake.py -- <out folder> [render] [export] [snake] [giant]
  export writes <out>/Snake.glb, <out>/GiantSnake.glb and (with both)
  src/ReplicatedStorage/Shared/Tables/SnakeMesh.luau
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bmesh  # noqa: E402
import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import loftkit as lk  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
FLAGS = ARGS[1:]
DO_RENDER = "render" in FLAGS
DO_EXPORT = "export" in FLAGS
ONLY = [b for b in ("snake", "giant") if b in FLAGS] or ["snake", "giant"]
os.makedirs(OUT, exist_ok=True)
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "SnakeMesh.luau")

N = 28  # body segments (must equal Shared.Monsters.Snake.SEGMENTS)
TAIL_END = N + 0.45  # where the body tube ends, inside the rattle
Y = 1.0  # the spine's height in the rest pose

SNAKE = {
    "file": "Snake.glb",
    # Long and slim (user: "make the rattle snake longer, and less chode-like. it
    # should feel long and slither and be able to coil up"): thin neck, thickest
    # about a third of the way down, then a long taper to the rattle.
    "radius": None,  # filled by profile() below
    "neck": 0.45, "peak": 0.88, "tip": 0.2,  # thick (user: "i still want it to be thick"), still long
    "head": 1.25,        # head size factor (about the spine at the back of the head)
    "rattle": 1.0,
    "giant": False,
    "preview": {"body": (156, 122, 78), "armour": (88, 62, 44), "rim": (226, 208, 166), "jaw": (210, 190, 148),
                "mouth": (176, 70, 84), "fang": (240, 236, 224), "tongue": (50, 22, 28), "rattle": (190, 168, 124),
                "horn": (214, 200, 172), "eye": (255, 170, 40)},
}
GIANT = {
    "file": "GiantSnake.glb",
    "radius": None,
    "neck": 0.52, "peak": 1.02, "tip": 0.24,
    "head": 1.45,
    "rattle": 1.25,
    "giant": True,
    "preview": {"body": (128, 74, 44), "armour": (52, 40, 34), "rim": (190, 142, 98), "jaw": (156, 124, 98),
                "mouth": (150, 40, 48), "fang": (240, 236, 224), "tongue": (40, 16, 20), "rattle": (150, 130, 100),
                "horn": (214, 200, 172), "eye": (255, 40, 24)},
}
BODIES = {"snake": SNAKE, "giant": GIANT}


def profile(spec):
    """Each segment's radius: neck -> peak at 35% of the length -> long taper."""
    out = []
    for k in range(1, N + 1):
        u = (k - 0.5) / N
        if u < 0.35:
            w = math.sin(u / 0.35 * math.pi / 2) ** 1.4
            r = spec["neck"] + (spec["peak"] - spec["neck"]) * w
        else:
            w = (u - 0.35) / 0.65
            r = spec["peak"] + (spec["tip"] - spec["peak"]) * (w ** 1.6)
        out.append(round(r, 3))
    return out


for _spec in BODIES.values():
    _spec["radius"] = profile(_spec)

HEAD_LEN = 2.3  # short and deep, like the references     # at head factor 1
HINGE = (0, 0.64, -0.35)  # the back of the jaw, on the (curved) gape line
FANG_ROOT = (0, 0.86, -HEAD_LEN + 0.42)  # the fangs hang from the front of the upper jaw
MOUTH_TIP = (0, 0.88, -HEAD_LEN + 0.12)


def head_pt(p, g):
    """Scale a head point about the back of the head (0, Y, 0)."""
    return (p[0] * g, Y + (p[1] - Y) * g, p[2] * g)


# ---------------------------------------------------------------- the body section (Roblox axes)
def radius_at(spec, z):
    r = spec["radius"]
    keys = [{"t": -0.4, "r": r[0] * 0.92}, {"t": 0.5, "r": r[0]}]
    keys += [{"t": k - 0.5, "r": r[k - 1]} for k in range(2, N + 1)]
    keys += [{"t": TAIL_END, "r": r[-1] * 0.6}]
    return lk.catmull(keys, z, "r")


SKIN_BLEND = (-0.15, 1.5)  # z range (scale 1) where the skull's section turns into the body's


def body_section(spec, z):
    r = radius_at(spec, z)
    return {"cx": 0.0, "cy": 0.0, "rx": 1.15 * r, "top": 0.9 * r, "bot": 0.78 * r, "p": 2.5,
            "keel": 0.05 * r, "keelAt": 0.55, "keelW": 0.12, "crest": 0.04 * r}


def skull_section(spec, z):
    """The skull's section at z, at the kind's head size (cy is an offset from the spine)."""
    g = spec["head"]
    t = (SKULL_Z[0] - z / g) / (SKULL_Z[0] - SKULL_Z[1])
    f = lk._section([{**lk.DEFAULTS, **k} for k in SKULL_KEYS], min(max(t, 0.0), 1.0))
    return {"cx": 0.0, "cy": (f["cy"] - Y) * g, "rx": f["rx"] * g, "top": f["top"] * g, "bot": f["bot"] * g,
            "p": f["p"], "keel": f["keel"] * g, "keelAt": f["keelAt"], "keelW": f["keelW"], "crest": f["crest"] * g}


def skull_weight(z):
    """1 on the head, 0 on the body, a smooth S across the neck."""
    a, b = SKIN_BLEND
    u = min(max((z - a) / (b - a), 0.0), 1.0)
    return 1 - u * u * (3 - 2 * u)


def section(spec, z):
    w = skull_weight(z)
    body = body_section(spec, z)
    if w <= 0:
        return body
    head = skull_section(spec, z)
    return {k: head[k] * w + body[k] * (1 - w) for k in body}


def body_point(spec, z, th, scale=1.0):
    """Point on the body surface at length z and angle th (0 = +x, pi/2 =
    the back), with the belly scutes: each 0.3 studs the belly steps, the
    back edge of a scute overlapping the next."""
    f = section(spec, z)
    x, y = lk._ring_point(f, th)
    if math.sin(th) < 0 and skull_weight(z) < 0.5:  # belly scutes, body only
        saw = (z / 0.3) % 1.0
        w = max(0.0, 1 - (x / (0.8 * f["rx"])) ** 2)
        y *= 1 - 0.06 * saw * w
    return Vector((x * scale, Y + f["cy"] + y * scale, z))


def body_normal(spec, z, th):
    f = section(spec, z)
    x, y = lk._ring_point(f, th)
    h = f["top"] if math.sin(th) > 0 else f["bot"]
    return Vector((x / max(f["rx"] ** 2, 1e-6), y / max(h * h, 1e-6), 0)).normalized()


def build_body(spec):
    bm = bmesh.new()
    # One skin from the snout to the rattle: 16 rings a stud over the head and
    # neck, 7 along the body (keeps it under Roblox's 20k triangles).
    g = spec["head"]
    z0, z1, n = -HEAD_LEN * g + 0.03, TAIL_END, 32
    zs, z = [], z0
    while z < z1:
        zs.append(z)
        z += 1 / 16 if z < SKIN_BLEND[1] else 1 / 7
    zs.append(z1)
    rings = []
    for z in zs:
        rings.append([bm.verts.new(lk.to_blender(body_point(spec, z, 2 * math.pi * k / n))) for k in range(n)])
    for a, b in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    for ring, z in ((rings[0], z0), (rings[-1], z1)):
        c = bm.verts.new(lk.to_blender((0, Y + section(spec, z)["cy"], z)))
        for k in range(n):
            bm.faces.new((ring[k], ring[(k + 1) % n], c))
    return lk.finish("Body", bm)


# ---------------------------------------------------------------- plates (conformal shells on the back)
def plate(bm, spec, z0, z1, half_angle, thick, sink=0.03, nt=14, nu=12):
    """A raised shell hugging the back between z0 and z1. half_angle(t) is
    how far round the body it reaches either side of the spine (a diamond:
    0 at both ends, widest in the middle)."""
    outer, inner = [], []
    for i in range(nt + 1):
        t = i / nt
        z = z0 + (z1 - z0) * t
        a = max(half_angle(t), 0.015)
        ro, ri = [], []
        for j in range(nu + 1):
            u = j / nu
            th = math.pi / 2 - a + 2 * a * u
            p = body_point(spec, z, th)
            nrm = body_normal(spec, z, th)
            dome = thick * (0.55 + 0.45 * math.sin(math.pi * u))
            ro.append(bm.verts.new(lk.to_blender(p + nrm * dome)))
            ri.append(bm.verts.new(lk.to_blender(p - nrm * sink)))
        outer.append(ro)
        inner.append(ri)
    for i in range(nt):
        for j in range(nu):
            bm.faces.new((outer[i][j], outer[i][j + 1], outer[i + 1][j + 1], outer[i + 1][j]))
            bm.faces.new((inner[i][j], inner[i + 1][j], inner[i + 1][j + 1], inner[i][j + 1]))
    for i in range(nt):  # the two long edges
        bm.faces.new((outer[i][0], outer[i + 1][0], inner[i + 1][0], inner[i][0]))
        bm.faces.new((outer[i][nu], inner[i][nu], inner[i + 1][nu], outer[i + 1][nu]))
    for i, flip in ((0, False), (nt, True)):  # the two ends
        for j in range(nu):
            q = (outer[i][j], inner[i][j], inner[i][j + 1], outer[i][j + 1])
            bm.faces.new(q[::-1] if flip else q)


def band(bm, spec, z0, z1, grow=1.06, n=30, steps=8):
    rings = []
    for s in range(steps + 1):
        z = z0 + (z1 - z0) * s / steps
        rings.append([bm.verts.new(lk.to_blender(body_point(spec, z, 2 * math.pi * k / n, grow))) for k in range(n)])
    for a, b in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    for ring, z in ((rings[0], z0), (rings[-1], z1)):
        c = bm.verts.new(lk.to_blender((0, Y, z)))
        for k in range(n):
            bm.faces.new((ring[k], ring[(k + 1) % n], c))


def diamond(t, wide):
    return wide * (1 - abs(2 * t - 1)) ** 0.9


# ---------------------------------------------------------------- the head (built at factor 1, scaled by `g`)
SKULL_Z = (0.8, -HEAD_LEN)
# The head after the user's references (2026-12-01: a dorsal photo of a
# rattlesnake head, a taxidermy western diamondback, a striking drawing): from
# above a broad spade / heart, big rounded jowls at the back, a strong pinch to
# the neck, narrowing to a short BLUNT rounded snout; flat on top; deep at the
# jowls; no horns. t runs along z from the neck (0.8) to the snout tip.
SKULL_KEYS = [  # heart-shaped from above: round lobes, a sharp pinch to the neck; deep muzzle; the gape line curves down at the back
    {"t": 0.0, "rx": 0.34, "top": 0.26, "bot": 0.26, "cy": 1.02, "p": 2.2},
    {"t": 0.08, "rx": 0.9, "top": 0.42, "bot": 0.4, "cy": 1.04, "p": 2.4},
    {"t": 0.2, "rx": 1.2, "top": 0.54, "bot": 0.5, "cy": 1.06, "p": 2.5},
    {"t": 0.32, "rx": 1.22, "top": 0.56, "bot": 0.47, "cy": 1.1, "p": 2.6},
    {"t": 0.48, "rx": 1.04, "top": 0.55, "bot": 0.42, "cy": 1.13, "p": 2.9, "crest": 0.02},
    {"t": 0.64, "rx": 0.84, "top": 0.52, "bot": 0.37, "cy": 1.14, "p": 3.0, "keel": 0.03, "keelAt": 0.6, "keelW": 0.2},
    {"t": 0.8, "rx": 0.64, "top": 0.45, "bot": 0.32, "cy": 1.11, "p": 3.0, "keel": 0.03, "keelAt": 0.6, "keelW": 0.2},
    {"t": 0.92, "rx": 0.5, "top": 0.36, "bot": 0.27, "cy": 1.07, "p": 2.8},
    {"t": 0.98, "rx": 0.32, "top": 0.22, "bot": 0.18, "cy": 1.05, "p": 2.4},
    {"t": 1.0, "rx": 0.14, "top": 0.09, "bot": 0.08, "cy": 1.04, "p": 2.2},
]
EYE_T, EYE_TH, EYE_R = 0.7, 0.28, 0.12  # small, at the side, tucked under the brow shield


def skull_point(t, th, out=0.0):
    p, n = lk.surface(SKULL_KEYS, *SKULL_Z, t, th)
    return p + n * out, n


# The skull itself is part of the skinned Body (one smooth skin from the snout
# to the rattle, user: "make it look smooth and connected to the body"); its
# shape is SKULL_KEYS, which the body's section blends into across the neck.


def skull_section_keys(z0, z1, count, fn):
    """Keys for a loft from z0 to z1 that follow the skull's own section,
    sampled at the same z (fn(section) -> key fields)."""
    full = [{**lk.DEFAULTS, **k} for k in SKULL_KEYS]
    keys = []
    for i in range(count + 1):
        t = i / count
        z = z0 + (z1 - z0) * t
        f = lk._section(full, (SKULL_Z[0] - z) / (SKULL_Z[0] - SKULL_Z[1]))
        keys.append({"t": t, **fn(f)})
    return keys


def brows(bm):
    """The two big supraocular shields: raised plates hugging the top front
    corners of the skull, their lower edge overhanging the eye (the angry brow
    in the references). Oval from above, domed, sunk into the skin."""
    t0, t1, nt, nu = 0.56, 0.84, 16, 14
    for side in (1, -1):
        outer, inner = [], []
        for i in range(nt + 1):
            v = i / nt
            t = t0 + (t1 - t0) * v
            oval = max(max(1 - abs(2 * v - 1) ** 3, 0.0) ** 0.5, 0.2)  # squarish from above
            half = 0.36 * oval
            centre = EYE_TH + 0.2 + half  # its lower edge sits just above the eye and overhangs it
            ro, ri = [], []
            for j in range(nu + 1):
                u = j / nu  # 0 = the edge over the eye, 1 = toward the middle of the head
                th = centre - half + 2 * half * u
                th = th if side == 1 else math.pi - th
                pt, nrm = skull_point(t, th)
                # A ridge: flush with the skin toward the middle of the head and at
                # both ends, rising to a hard ledge over the eye.
                lift = 0.11 * (1 - u) ** 1.5 * math.sin(math.pi * v) ** 0.6
                ro.append(bm.verts.new(lk.to_blender(pt + nrm * lift)))
                ri.append(bm.verts.new(lk.to_blender(pt - nrm * 0.03)))
            outer.append(ro)
            inner.append(ri)
        for i in range(nt):
            for j in range(nu):
                bm.faces.new((outer[i][j], outer[i][j + 1], outer[i + 1][j + 1], outer[i + 1][j]))
                bm.faces.new((inner[i][j], inner[i + 1][j], inner[i + 1][j + 1], inner[i][j + 1]))
        for i in range(nt):
            bm.faces.new((outer[i][0], outer[i + 1][0], inner[i + 1][0], inner[i][0]))
            bm.faces.new((outer[i][nu], inner[i][nu], inner[i + 1][nu], outer[i + 1][nu]))
        for i, flip in ((0, False), (nt, True)):
            for j in range(nu):
                q = (outer[i][j], inner[i][j], inner[i][j + 1], outer[i][j + 1])
                bm.faces.new(q[::-1] if flip else q)


def stripe(bm):
    """The dark band from behind the eye back and down to the corner of the jaw."""
    for side in (1, -1):
        pts = []
        for t, th in ((0.68, 0.22), (0.58, 0.08), (0.47, -0.05), (0.37, -0.17), (0.29, -0.25)):
            p, n = skull_point(t, th if side == 1 else math.pi - th, 0.002)
            pts.append(p)
        widths = (0.02, 0.07, 0.085, 0.07, 0.02)
        lk.path_loft(bm, [(tuple(p), 0.01, w, w) for p, w in zip(pts, widths)], n=10, rings_per_station=4)


def pits(bm):
    for side in (1, -1):
        for t, th, r in ((0.85, 0.02, 0.06), (0.955, 0.5, 0.04)):  # heat pit (low, between eye and nostril), nostril
            p, n = skull_point(t, th if side == 1 else math.pi - th)
            lk.ball(bm, p - n * 0.022, r, segs=10)


def pupils(bm):
    for side in (1, -1):
        p, n = skull_point(EYE_T, EYE_TH if side == 1 else math.pi - EYE_TH)
        centre = p - n * 0.04 + n * (EYE_R - 0.008)
        m = bmesh.ops.create_uvsphere(bm, u_segments=10, v_segments=8, radius=1.0)
        out = Vector(n).normalized()
        up = Vector((0, 1, 0))
        side_v = up.cross(out).normalized()
        for v in m["verts"]:
            c = lk.to_roblox(v.co)
            q = out * (c[0] * 0.02) + up * (c[1] * 0.09) + side_v * (c[2] * 0.028)
            v.co = lk.to_blender(centre + q)


def eyes(bm):
    for side in (1, -1):
        p, n = skull_point(EYE_T, EYE_TH if side == 1 else math.pi - EYE_TH)
        lk.ball(bm, p - n * 0.04, EYE_R, segs=14)


# The lower jaw completes the head: built from the skull's own section, so its
# top edge is the mouth line and it is as wide as the skull there; a rounded
# underside, thinning to nothing at the back so it melts into the throat.
JAW_RANGE = (-0.35, -HEAD_LEN + 0.1)  # starts where the skin is all head (SKIN_BLEND), so nothing pokes out of the neck


def jaw_depth(u):
    """How deep the jaw hangs below the mouth line, u = 0 (back) .. 1 (chin)."""
    rise = min(u / 0.22, 1.0)
    rise = rise * rise * (3 - 2 * rise)
    return (0.03 + 0.24 * rise) * (1 - 0.55 * u)


def jaw_keys():
    keys = skull_section_keys(JAW_RANGE[0], JAW_RANGE[1], 14, lambda f: {
        "rx": f["rx"] * 0.985, "cy": f["cy"] - f["bot"], "top": 0.07, "p": 2.3})  # top tucks up inside the skull: no gap
    for k in keys:
        k["bot"] = jaw_depth(k["t"])
    return keys


def jaw(bm):
    keys = jaw_keys()
    lk.loft(bm, keys, *JAW_RANGE, samples=30, n=36)
    full = [{**lk.DEFAULTS, **k} for k in keys]
    for side in (1, -1):  # a row of small hooked teeth along each side, inside the lip
        for t in (0.32, 0.44, 0.56, 0.67, 0.77):
            f = lk._section(full, t)
            z = JAW_RANGE[0] + (JAW_RANGE[1] - JAW_RANGE[0]) * t
            base = Vector((side * f["rx"] * 0.6, f["cy"] + f["top"] * 0.4, z))  # inward: hidden while the mouth is shut
            lk.horn(bm, base, (0, 1, 0.25), 0.12, 0.03, samples=3, n=6)


def mouth(bm):
    keys = jaw_keys()
    keys = [{**k, "rx": k["rx"] * 0.8, "cy": k["cy"] + 0.075, "top": 0.012, "bot": 0.012, "p": 2.2} for k in keys]
    lk.loft(bm, keys, *JAW_RANGE, samples=20, n=24)


def palate(bm):
    keys = skull_section_keys(JAW_RANGE[0], JAW_RANGE[1] + 0.1, 10, lambda f: {
        "rx": f["rx"] * 0.82, "cy": f["cy"] - f["bot"] + 0.02, "top": 0.012, "bot": 0.012, "p": 2.2})
    lk.loft(bm, keys, JAW_RANGE[0], JAW_RANGE[1] + 0.1, samples=20, n=24)


def fangs(bm):
    """Long hooked fangs at the very front of the upper jaw (the references'
    dominant feature): down, then curving back."""
    for side in (1, -1):
        lk.horn(bm, (0.27 * side, FANG_ROOT[1], FANG_ROOT[2]), (0, -1, -0.12), 0.98, 0.09, bend=(0, 0.06, 0.36), samples=12, n=10)


def tongue(bm):
    lk.loft(bm, [{"t": 0, "rx": 0.055, "top": 0.03, "bot": 0.03}, {"t": 1, "rx": 0.045, "top": 0.025, "bot": 0.025}],
            0.0, -0.5, samples=4, n=8)
    for side in (1, -1):
        lk.horn(bm, (0.025 * side, 0, -0.48), (0.35 * side, 0, -1), 0.24, 0.028, samples=4, n=6)


def rattle(bm, size):
    z = N - 0.05
    for i in range(7):
        s = size * (1 - 0.06 * i)
        L = 0.3 * s
        lk.loft(bm, [
            {"t": 0.0, "rx": 0.2 * s, "top": 0.13 * s, "bot": 0.13 * s, "cy": Y},
            {"t": 0.3, "rx": 0.38 * s, "top": 0.24 * s, "bot": 0.22 * s, "cy": Y, "crest": 0.05 * s, "keel": 0.03 * s, "keelAt": 0.6},
            {"t": 0.7, "rx": 0.36 * s, "top": 0.22 * s, "bot": 0.2 * s, "cy": Y, "crest": 0.05 * s, "keel": 0.03 * s, "keelAt": 0.6},
            {"t": 1.0, "rx": 0.16 * s, "top": 0.1 * s, "bot": 0.1 * s, "cy": Y},
        ], z, z + L, samples=10, n=24)
        z += L * 0.72


# ---------------------------------------------------------------- assembly
def scaled(build, g, pivot=(0, Y, 0)):
    """Wrap a head-piece builder so its vertices scale about `pivot` (the back
    of the head; the tongue scales about the origin, where it is built)."""
    def run(bm):
        before = set(bm.verts)
        build(bm)
        pivot_b = lk.to_blender(pivot)
        for v in bm.verts:
            if v not in before:
                v.co = pivot_b + (v.co - pivot_b) * g
    return run


def build(which):
    spec = BODIES[which]
    g = spec["head"]
    giant = spec["giant"]
    lk.reset_scene()
    scene = bpy.context.scene

    body = build_body(spec)
    body.color = lk.rgb(*spec["preview"]["body"])

    joints = {"snout": head_pt((0, Y, -HEAD_LEN), g)}
    for k in range(N + 1):
        joints[f"j{k}"] = (0, Y, float(k))
    bones = [("Seg1", "j0", "j1", None), ("Head", "j0", "snout", "Seg1")]
    bones += [(f"Seg{k}", f"j{k - 1}", f"j{k}", f"Seg{k - 1}") for k in range(2, N + 1)]
    rig = lk.armature("Rig", bones, joints)
    reach = {f"Seg{k}": spec["radius"][k - 1] * 1.2 for k in range(1, N + 1)}
    reach["Head"] = 1.2 * g
    unweighted = lk.weigh_by_distance(body, rig, reach)
    assert unweighted == 0, f"{which}: {unweighted} unweighted vertices"
    # The head's skin moves with the Head bone alone, so the eyes, horns, lips
    # and jaw (rigid on that bone) stay on it; the neck bends across SKIN_BLEND.
    head_group = body.vertex_groups["Head"]
    for v in body.data.vertices:
        if lk.to_roblox(v.co)[2] < SKIN_BLEND[0]:
            for ge in list(v.groups):
                gi = ge.group
                if body.vertex_groups[gi].name != "Head":
                    body.vertex_groups[gi].remove([v.index])
            head_group.add([v.index], 1.0, "REPLACE")

    pieces = []  # (name, bone, role, builder)
    pieces += [
        ("Stripe", "Head", "armour", scaled(stripe, g)),
        ("Pits", "Head", "tongue", scaled(lambda bm: (pits(bm), pupils(bm)), g)),
        ("Eyes", "Head", "eye", scaled(eyes, g)),
        ("Brows", "Head", "body", scaled(brows, g)),
        ("Jaw", "Head", "jaw", scaled(jaw, g)),
        ("Mouth", "Head", "mouth", scaled(mouth, g)),
        ("Palate", "Head", "mouth", scaled(palate, g)),
        ("Fangs", "Head", "fang", scaled(fangs, g)),
        ("Tongue", "Head", "tongue", scaled(tongue, g, pivot=(0, 0, 0))),  # contract: built at the origin
        ("Rattle", f"Seg{N}", "rattle", lambda bm: rattle(bm, spec["rattle"])),
    ]
    for k in range(3, N - 2):
        r = spec["radius"][k - 1]
        zc = k - 0.5
        pieces.append((f"Rim{k}", f"Seg{k}", "rim",
                       lambda bm, zc=zc: plate(bm, spec, zc - 0.5, zc + 0.5, lambda t: diamond(t, 0.92), 0.035)))
        pieces.append((f"Diamond{k}", f"Seg{k}", "armour",
                       lambda bm, zc=zc: plate(bm, spec, zc - 0.4, zc + 0.4, lambda t: diamond(t, 0.7), 0.075)))
        if giant and 3 <= k <= N - 5 and k % 2 == 1:  # every other diamond
            def spike(bm, zc=zc, r=r):
                p = body_point(spec, zc, math.pi / 2)
                lk.horn(bm, p + Vector((0, 0.04, 0)), (0, 1, 0.55), 0.55 * r + 0.15, 0.13 * r + 0.04,
                        bend=(0, -0.05, 0.18), samples=7, n=8)
            pieces.append((f"Spike{k}", f"Seg{k}", "horn", spike))
    for k, role in ((N - 2, "armour"), (N - 1, "rim"), (N, "armour")):
        pieces.append((f"Band{k}", f"Seg{k}", role, lambda bm, k=k: band(bm, spec, k - 0.92, k - 0.08)))

    rigid = []
    for name, bone, role, fn in pieces:
        bm = bmesh.new()
        fn(bm)
        obj = lk.finish(name, bm)
        obj.color = lk.rgb(*spec["preview"].get(role, spec["preview"]["body"]))
        rigid.append((name, bone, role, obj))
    tris = lk.triangles(body)
    print(f"{which}: body {tris} triangles, unweighted {unweighted}, {len(rigid)} rigid pieces, "
          f"rigid triangles {sum(lk.triangles(r[3]) for r in rigid)}")
    for name, _, _, obj in rigid:
        assert lk.triangles(obj) < 20000, name

    if DO_EXPORT:
        lk.export_glb(os.path.join(OUT, spec["file"]), [body, rig] + [r[3] for r in rigid], apply_modifiers=False)

    rows = []
    for name, bone, role, obj in rigid:
        vs = [lk.to_roblox(v.co) for v in obj.data.vertices]
        lo = [min(p[i] for p in vs) for i in range(3)]
        hi = [max(p[i] for p in vs) for i in range(3)]
        rows.append(f'\t\t\t{name} = {{ bone = "{bone}", role = "{role}", at = {vec([(lo[i] + hi[i]) / 2 for i in range(3)])}, size = {vec([hi[i] - lo[i] for i in range(3)])} }},')
    text = f'''	{which} = {{
		headLength = {num(HEAD_LEN * g)},
		hinge = {vec(head_pt(HINGE, g))},
		fangRoot = {vec(head_pt(FANG_ROOT, g))}, -- the fangs fold back about this (x axis) while the mouth is shut
		mouthTip = {vec(head_pt(MOUTH_TIP, g))}, -- where the tongue comes out
		radius = {{ {", ".join(num(x) for x in spec["radius"])} }},
		rigid = {{
{chr(10).join(rows)}
		}},
	}},'''

    if DO_RENDER:
        render(which, spec, body, rig, rigid, g)
    return text, bones


BELLY = 0.8  # Client SnakeRenderer: the spine sits this many radii above the ground
NECK = 3     # Shared.Monsters.Snake.NECK


def coil_path(radius, count, chord=1.0):
    """The defensive coil: `count` joint positions (Roblox axes, base frame,
    ground level) along a flat spiral round the neck's base, each `chord`
    apart along the curve. Mirrors Client SnakeRenderer coilPoints (same
    numbers), so the preview is the game's coil."""
    pitch = 2.6 * max(radius) + 0.12  # loops never touch: wider than the body
    r0 = 1.3
    pts, theta, walked, target = [], 0.0, 0.0, chord
    while len(pts) < count:
        r = r0 + pitch * theta / (2 * math.pi)
        dtheta = 0.02
        walked += math.sqrt(r * r + (pitch / (2 * math.pi)) ** 2) * dtheta
        theta += dtheta
        if walked >= target:
            r = r0 + pitch * theta / (2 * math.pi)
            pts.append((r * math.sin(theta), 0.0, r * math.cos(theta)))
            target += chord
    return pts


def hinge_world(rig, hinge_rest):
    """Where the jaw hinge is now (Blender), following the posed Head bone."""
    head = rig.pose.bones["Head"]
    rest = rig.data.bones["Head"].matrix_local
    return (rig.matrix_world @ head.matrix @ rest.inverted()) @ hinge_rest


def head_axis(rig):
    """The Head bone's current across-the-head axis (Blender) to open the jaw about."""
    head = rig.pose.bones["Head"]
    rest = rig.data.bones["Head"].matrix_local
    m = (head.matrix @ rest.inverted()).to_3x3()
    return (m @ Vector((-1, 0, 0))).normalized() * -1


# ---------------------------------------------------------------- renders
def render(which, spec, body, rig, rigid, g):
    """Previews: the rest pose from the side, the snake coiled into an S with
    its head raised, and the head close up with the jaw open."""
    scene = bpy.context.scene
    tongue_obj = None
    for name, bone, role, obj in rigid:
        if name == "Tongue":
            tongue_obj = obj
            obj.location = lk.to_blender(head_pt(MOUTH_TIP, g))
            continue
        saved = obj.matrix_world.copy()
        obj.parent = rig
        obj.parent_type = "BONE"
        obj.parent_bone = bone
        bpy.context.view_layer.update()
        obj.matrix_world = saved
    tongue_obj.hide_render = True
    lk.ground((222, 190, 140), size=80)
    s = 1.0 if which == "snake" else 1.25
    for vname, loc, look, lens in (
        ("rest_side", (40, 4, 12.5), (0, 1.0, 12.5), 35),
        ("rest_top34", (22, 18, -8), (0, 1.0, 11), 35),
    ):
        scene.camera = lk.camera(f"Cam_{vname}", loc, look, lens)
        scene.render.filepath = os.path.join(OUT, f"{which}_{vname}.png")
        bpy.ops.render.render(write_still=True)

    # Poses laid the way Client SnakeRenderer lays them: joints 0..N, the body
    # along a path, the neck a curve up to the head.
    radius = spec["radius"]
    CALM = ((0, 1.0, -2.7), (0, -0.12, -1))
    ALERT = ((0, 3.4, -1.2), (0, -0.35, -1))

    def lift(p, k):
        return Vector(p) + Vector((0, radius[min(max(k, 1), N) - 1] * BELLY, 0))

    def neck(joints, head):
        at, d = Vector(head[0]), Vector(head[1]).normalized()
        p0 = joints[NECK]
        rise = min(max(at.y * 0.7, 0.2), 2.6)
        p1 = p0 + Vector((0, rise, 0)) + Vector((0, 0, -0.2))
        p2 = at - d * 1.0 - Vector((0, 0.2, 0))
        for k in range(NECK):
            t = 1 - k / NECK
            u = 1 - t
            joints[k] = p0 * u ** 3 + p1 * 3 * u * u * t + p2 * 3 * u * t * t + at * t ** 3
        return d

    def slither():
        joints = {}
        for k in range(NECK, N + 1):
            z = (k - NECK) * 1.0
            joints[k] = lift((0.9 * math.sin(z / 4.5 * 2 * math.pi), 0, z), k)
        return joints, neck(joints, CALM)

    def coiled():
        joints = {NECK: lift((0, 0, 0), NECK)}
        for k, p in enumerate(coil_path(radius, N - NECK), start=NECK + 1):
            joints[k] = lift(p, k)
        return joints, neck(joints, ALERT)

    def pose(joints, head_dir):
        pb = rig.pose.bones
        up = Vector((0, 0, 1))
        order = ["Seg1", "Head"] + [f"Seg{k}" for k in range(2, N + 1)]
        for name in order:
            if name == "Head":
                a, d = joints[0], head_dir
            else:
                k = int(name[3:])
                a, d = joints[k - 1], (joints[k] - joints[k - 1])
            y_axis = lk.to_blender(d).normalized()
            x_axis = y_axis.cross(up)
            x_axis = x_axis.normalized() if x_axis.length > 1e-6 else Vector((1, 0, 0))
            z_axis = x_axis.cross(y_axis)
            m = Matrix((x_axis, y_axis, z_axis)).transposed().to_4x4()
            m.translation = lk.to_blender(a)
            pb[name].matrix = m
            bpy.context.view_layer.update()

    hinge = lk.to_blender(head_pt(HINGE, g))
    span = 22 * s
    pose(*slither())
    for vname, loc, look, lens in (
        ("slither34", (span * 0.75, span * 0.55, -span * 0.45), (0, 0.8, 11), 35),
        ("neck34", (5 * s, 4 * s, -4 * s), (0, 1.0, 0.8), 35),
    ):
        scene.camera = lk.camera(f"Cam_{vname}", loc, look, lens)
        scene.render.filepath = os.path.join(OUT, f"{which}_{vname}.png")
        bpy.ops.render.render(write_still=True)
    pose(*coiled())
    for vname, loc, look, lens in (
        ("coil34", (11 * s, 9 * s, -11 * s), (0, 1.6, 0), 35),
        ("coiltop", (0.01, 22 * s, 0), (0, 0, 0), 35),
    ):
        scene.camera = lk.camera(f"Cam_{vname}", loc, look, lens)
        scene.render.filepath = os.path.join(OUT, f"{which}_{vname}.png")
        bpy.ops.render.render(write_still=True)
    head_at = Vector(ALERT[0])
    loc = head_at + Vector((5.6, 0.3, -1.0)) * g
    scene.camera = lk.camera("Cam_headclosed", tuple(loc), tuple(head_at + Vector((0, -0.4, -1.4 * g))), 40)
    scene.render.filepath = os.path.join(OUT, f"{which}_headclosed.png")
    bpy.ops.render.render(write_still=True)
    scene.camera = lk.camera("Cam_headtop", tuple(head_at + Vector((0.01, 7.5 * g, -1.6 * g))),
                             tuple(head_at + Vector((0, 0, -1.6 * g))), 40)
    scene.render.filepath = os.path.join(OUT, f"{which}_headtop.png")
    bpy.ops.render.render(write_still=True)
    for name, bone, role, obj in rigid:  # open the jaw for the close-ups
        if name in ("Jaw", "Mouth"):
            obj.matrix_world = (Matrix.Translation(obj.matrix_world.to_translation() * 0 + hinge_world(rig, hinge))
                                @ Matrix.Rotation(math.radians(30), 4, head_axis(rig))
                                @ Matrix.Translation(-hinge_world(rig, hinge))) @ obj.matrix_world
    bpy.context.view_layer.update()
    head_at = Vector(ALERT[0])
    for vname, off, lens in (("head34", (3.6, 1.6, -4.6), 40), ("headside", (5.6, 0.3, -1.0), 40)):
        loc = head_at + Vector(off) * g
        scene.camera = lk.camera(f"Cam_{vname}", tuple(loc), tuple(head_at + Vector((0, -0.4, -1.4 * g))), lens)
        scene.render.filepath = os.path.join(OUT, f"{which}_{vname}.png")
        bpy.ops.render.render(write_still=True)
    print(f"rendered {which}")


def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(t):
    return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"


texts = []
bone_list = None
for which in ONLY:
    text, bone_list = build(which)
    texts.append(text)

if DO_EXPORT and len(ONLY) == 2:
    bone_rows = "\n".join(f'\t\t["{n}"] = {{ from = "{a}", to = "{b}", parent = {(chr(34) + p + chr(34)) if p else "nil"} }},'
                          for n, a, b, p in bone_list)
    out = f'''--!strict
--[[
	SnakeMesh: the two Blender snake bodies at scale 1, lying straight
	(Roblox axes, studs; head at -z, spine joint k at z = k, joint 0 = the
	back of the head). GENERATED by tools/monsters/snake.py (export); don't
	edit by hand, change the script and export again.

	  snake  MonsterArt.snake       (Rattlesnake)
	  giant  MonsterArt.giantsnake  (Giant Rattlesnake)
	Each asset holds `Body` (one skinned MeshPart; its Bone tree is on
	`RootPart`) and rigid MeshParts that ride a bone (`rigid`: bone, colour
	role, box centre and size in the rest pose). Jaw and Mouth swing on
	`hinge`; the tongue grows out along -z from `mouthTip` (it is built at
	the origin). `radius`: each body segment's radius (keeps the belly on
	the ground). v3 (scorpion standard): no painted skin; the diamonds are
	raised plates (Diamond = armour colour, Rim = rim colour), the tail has
	bands, and the head is part of Body (one smooth skin from the snout to
	the rattle; its skin follows the Head bone alone, the neck bends).
]]

local SnakeMesh = {{
	bones = {{
{bone_rows}
	}},
{chr(10).join(texts)}
}}

return SnakeMesh
'''
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(out)
    print(f"wrote {TABLE}")
