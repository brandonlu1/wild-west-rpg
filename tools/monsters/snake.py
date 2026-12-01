"""
Rattlesnakes, v3: rebuilt to the Giant Scorpion's standard (user,
2026-12-01: "make a rattlesnake as good as the scorpion"; the scorpion is
the only reference model). Same language as the scorpion: a strong monster
silhouette, detail from FORM (keels, plates, horns, fangs, scutes) and
colour blocking by piece, no painted textures.

  Head     the weapon, like the scorpion's pincers: a massive flat-topped
           triangular viper skull with bulging jowls and heavy brow keels,
           swept-back horns over the eyes, glowing eyes, heat pits and
           nostrils, a pale upper lip, a dark eye stripe, a toothed jaw and
           long hooked fangs that fold away
  Body     thin neck, heavy squared body with a flat belly; overlapping
           belly scutes and back ridges in the shape itself
  Pattern  the rattlesnake diamonds as raised plates: a dark diamond shield
           on each segment with a pale raised rim round it, then black and
           pale tail bands
  Rattle   seven interlocking lobed segments
  Giant    the boss: the same snake bigger, plus a horn crown, cheek spikes,
           a bone spike on every diamond and a bigger rattle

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
    "neck": 0.3, "peak": 0.62, "tip": 0.15,
    "head": 1.1,         # head size factor (about the spine at the back of the head)
    "rattle": 1.0,
    "giant": False,
    "preview": {"body": (156, 122, 78), "armour": (88, 62, 44), "rim": (226, 208, 166), "jaw": (210, 190, 148),
                "mouth": (176, 70, 84), "fang": (240, 236, 224), "tongue": (50, 22, 28), "rattle": (190, 168, 124),
                "horn": (214, 200, 172), "eye": (255, 170, 40)},
}
GIANT = {
    "file": "GiantSnake.glb",
    "radius": None,
    "neck": 0.36, "peak": 0.74, "tip": 0.18,
    "head": 1.3,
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

HEAD_LEN = 2.6     # at head factor 1
HINGE = (0, 0.72, 0.25)
FANG_ROOT = (0, 0.84, -1.95)
MOUTH_TIP = (0, 0.86, -2.45)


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


def section(spec, z):
    r = radius_at(spec, z)
    return {"cx": 0.0, "cy": 0.0, "rx": 1.15 * r, "top": 0.9 * r, "bot": 0.78 * r, "p": 2.5,
            "keel": 0.05 * r, "keelAt": 0.55, "keelW": 0.12, "crest": 0.04 * r}


def body_point(spec, z, th, scale=1.0):
    """Point on the body surface at length z and angle th (0 = +x, pi/2 =
    the back), with the belly scutes: each 0.3 studs the belly steps, the
    back edge of a scute overlapping the next."""
    f = section(spec, z)
    x, y = lk._ring_point(f, th)
    if math.sin(th) < 0:
        saw = (z / 0.3) % 1.0
        w = max(0.0, 1 - (x / (0.8 * f["rx"])) ** 2)
        y *= 1 - 0.06 * saw * w
    return Vector((x * scale, Y + y * scale, z))


def body_normal(spec, z, th):
    f = section(spec, z)
    x, y = lk._ring_point(f, th)
    h = f["top"] if math.sin(th) > 0 else f["bot"]
    return Vector((x / max(f["rx"] ** 2, 1e-6), y / max(h * h, 1e-6), 0)).normalized()


def build_body(spec):
    bm = bmesh.new()
    z0, z1, n = -0.4, TAIL_END, 26
    steps = int((z1 - z0) * 8)  # 8 rings a stud keeps the long body under 20k triangles
    rings = []
    for s in range(steps + 1):
        z = z0 + (z1 - z0) * s / steps
        rings.append([bm.verts.new(lk.to_blender(body_point(spec, z, 2 * math.pi * k / n))) for k in range(n)])
    for a, b in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    for ring, z in ((rings[0], z0), (rings[-1], z1)):
        c = bm.verts.new(lk.to_blender((0, Y, z)))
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
# t is along z from the neck (0.8) to the snout; the back tapers smoothly into
# the thin neck instead of ending in a cap, the jowls flare at t ~0.27.
SKULL_KEYS = [
    {"t": 0.0, "rx": 0.3, "top": 0.22, "bot": 0.22, "cy": 1.02, "p": 2.2},
    {"t": 0.11, "rx": 0.62, "top": 0.3, "bot": 0.3, "cy": 1.08, "p": 2.5},
    {"t": 0.27, "rx": 1.12, "top": 0.4, "bot": 0.33, "cy": 1.13, "p": 2.9},
    {"t": 0.42, "rx": 1.1, "top": 0.42, "bot": 0.32, "cy": 1.14, "p": 3.0, "keel": 0.1, "keelAt": 0.6, "keelW": 0.14},
    {"t": 0.6, "rx": 0.92, "top": 0.4, "bot": 0.3, "cy": 1.12, "p": 3.0, "keel": 0.14, "keelAt": 0.62, "keelW": 0.14},
    {"t": 0.78, "rx": 0.7, "top": 0.33, "bot": 0.27, "cy": 1.08, "p": 2.8, "keel": 0.07, "keelAt": 0.6, "keelW": 0.14},
    {"t": 0.93, "rx": 0.42, "top": 0.24, "bot": 0.22, "cy": 1.04, "p": 2.6},
    {"t": 1.0, "rx": 0.16, "top": 0.12, "bot": 0.12, "cy": 1.0},
]
JAW_Z = (0.35, -2.45)
JAW_KEYS = [
    {"t": 0.0, "rx": 0.55, "top": 0.13, "bot": 0.17, "cy": 0.7, "p": 2.6},
    {"t": 0.2, "rx": 0.95, "top": 0.13, "bot": 0.19, "cy": 0.7, "p": 2.6},
    {"t": 0.45, "rx": 0.88, "top": 0.13, "bot": 0.17, "cy": 0.7, "p": 2.6},
    {"t": 0.7, "rx": 0.65, "top": 0.12, "bot": 0.15, "cy": 0.71, "p": 2.4},
    {"t": 0.9, "rx": 0.4, "top": 0.11, "bot": 0.13, "cy": 0.72},
    {"t": 1.0, "rx": 0.16, "top": 0.08, "bot": 0.08, "cy": 0.73},
]


def skull_point(t, th, out=0.0):
    p, n = lk.surface(SKULL_KEYS, *SKULL_Z, t, th)
    return p + n * out, n


def skull(bm, giant):
    lk.loft(bm, SKULL_KEYS, *SKULL_Z, samples=36, n=40)
    for side in (1, -1):  # heavy brow ledges overhanging the eyes (the supraocular shields)
        lk.loft(bm, [
            {"t": 0.0, "cx": 0.6 * side, "cy": 1.36, "rx": 0.12, "top": 0.06, "bot": 0.05},
            {"t": 0.4, "cx": 0.78 * side, "cy": 1.42, "rx": 0.3, "top": 0.12, "bot": 0.07, "p": 2.4},
            {"t": 0.75, "cx": 0.7 * side, "cy": 1.38, "rx": 0.26, "top": 0.1, "bot": 0.06, "p": 2.4},
            {"t": 1.0, "cx": 0.5 * side, "cy": 1.3, "rx": 0.1, "top": 0.05, "bot": 0.04},
        ], -0.85, -1.95, samples=12, n=18)
    if giant:
        # cheek spikes at the back of the jaws
        for side in (1, -1):
            for t, th, ln in ((0.211, 0.0, 0.55), (0.3, -0.15, 0.42)):
                p, n = skull_point(t, th if side == 1 else math.pi - th)
                lk.horn(bm, p - n * 0.05, n + Vector((0, -0.1, 0.8)), ln, 0.1, bend=(0, 0, 0.12), samples=5, n=7)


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


def lips(bm):
    keys = skull_section_keys(0.45, -2.55, 12, lambda f: {
        "rx": f["rx"] + 0.02, "cy": f["cy"] - f["bot"] + 0.045, "top": 0.07, "bot": 0.05, "p": 2.6})
    lk.loft(bm, keys, 0.45, -2.55, samples=30, n=36)


def stripe(bm):
    for side in (1, -1):
        pts = []
        for t, th in ((0.641, 0.32), (0.551, 0.12), (0.426, -0.05), (0.282, -0.22), (0.193, -0.3)):
            p, n = skull_point(t, th if side == 1 else math.pi - th, 0.004)
            pts.append(p)
        widths = (0.03, 0.08, 0.09, 0.08, 0.03)
        lk.path_loft(bm, [(tuple(p), 0.018, w, w) for p, w in zip(pts, widths)], n=10, rings_per_station=4)


def pits(bm):
    for side in (1, -1):
        for t, th, r in ((0.821, 0.05, 0.07), (0.946, 0.55, 0.045)):  # heat pit, nostril
            p, n = skull_point(t, th if side == 1 else math.pi - th)
            lk.ball(bm, p - n * 0.025, r, segs=10)


def pupils(bm):
    for side in (1, -1):
        p, n = skull_point(0.641, 0.3 if side == 1 else math.pi - 0.3)
        centre = p - n * 0.05 + n * 0.14
        m = bmesh.ops.create_uvsphere(bm, u_segments=10, v_segments=8, radius=1.0)
        out = Vector(n).normalized()
        up = Vector((0, 1, 0))
        side_v = up.cross(out).normalized()
        for v in m["verts"]:
            c = lk.to_roblox(v.co)
            q = out * (c[0] * 0.025) + up * (c[1] * 0.11) + side_v * (c[2] * 0.035)
            v.co = lk.to_blender(centre + q)


def eyes(bm):
    for side in (1, -1):
        p, n = skull_point(0.641, 0.3 if side == 1 else math.pi - 0.3)
        lk.ball(bm, p - n * 0.05, 0.15, segs=14)


def horns(bm, giant):
    for side in (1, -1):
        p, n = skull_point(0.551, 1.15 if side == 1 else math.pi - 1.15, -0.04)
        lk.horn(bm, p, (0.45 * side, 1.0, 0.75), 0.8, 0.15, bend=(0.12 * side, -0.05, 0.35), samples=10, n=10)
        p, n = skull_point(0.444, 1.25 if side == 1 else math.pi - 1.25, -0.03)
        lk.horn(bm, p, (0.35 * side, 1.0, 0.9), 0.4, 0.09, bend=(0, 0, 0.12), samples=6, n=8)
        if giant:  # the crown: two big swept horns behind the brows
            p, n = skull_point(0.246, 1.2 if side == 1 else math.pi - 1.2, -0.05)
            lk.horn(bm, p, (0.5 * side, 0.7, 1.0), 1.25, 0.2, bend=(0.2 * side, 0.25, 0.3), samples=12, n=10)


def jaw(bm):
    lk.loft(bm, JAW_KEYS, *JAW_Z, samples=26, n=30)
    for side in (1, -1):  # a row of small hooked teeth along each side
        for t in (0.35, 0.47, 0.59, 0.7, 0.8):
            p, n = lk.surface(JAW_KEYS, *JAW_Z, t, math.pi / 2)
            f = lk._section([{**lk.DEFAULTS, **k} for k in JAW_KEYS], t)
            base = Vector((side * f["rx"] * 0.78, f["cy"] + f["top"] * 0.6, p.z))
            lk.horn(bm, base, (0, 1, 0.25), 0.16, 0.035, samples=3, n=6)


def mouth(bm):
    keys = [{**k, "rx": k["rx"] * 0.82, "cy": 0.835, "top": 0.018, "bot": 0.018, "p": 2.2} for k in JAW_KEYS]
    lk.loft(bm, keys, 0.2, -2.25, samples=20, n=24)


def palate(bm):
    keys = skull_section_keys(0.25, -2.3, 10, lambda f: {
        "rx": f["rx"] * 0.8, "cy": 0.86, "top": 0.018, "bot": 0.018, "p": 2.2})
    lk.loft(bm, keys, 0.25, -2.3, samples=20, n=24)


def fangs(bm):
    for side in (1, -1):
        lk.horn(bm, (0.3 * side, 0.86, -1.95), (0, -1, -0.3), 0.72, 0.08, bend=(0, 0.04, 0.24), samples=10, n=10)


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
    reach["Head"] = 0.55
    unweighted = lk.weigh_by_distance(body, rig, reach)
    assert unweighted == 0, f"{which}: {unweighted} unweighted vertices"

    pieces = []  # (name, bone, role, builder)
    pieces += [
        ("Skull", "Head", "body", scaled(lambda bm: skull(bm, giant), g)),
        ("Lips", "Head", "jaw", scaled(lips, g)),
        ("Stripe", "Head", "armour", scaled(stripe, g)),
        ("Pits", "Head", "tongue", scaled(lambda bm: (pits(bm), pupils(bm)), g)),
        ("Eyes", "Head", "eye", scaled(eyes, g)),
        ("Horns", "Head", "horn", scaled(lambda bm: horns(bm, giant), g)),
        ("Jaw", "Head", "jaw", scaled(jaw, g)),
        ("Mouth", "Head", "mouth", scaled(mouth, g)),
        ("Palate", "Head", "mouth", scaled(palate, g)),
        ("Fangs", "Head", "fang", scaled(fangs, g)),
        ("Tongue", "Head", "tongue", scaled(tongue, g, pivot=(0, 0, 0))),  # contract: built at the origin
        ("Rattle", f"Seg{N}", "rattle", lambda bm: rattle(bm, spec["rattle"])),
    ]
    for k in range(2, N - 2):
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
    for vname, loc, look, lens in (("slither34", (span * 0.75, span * 0.55, -span * 0.45), (0, 0.8, 11), 35),):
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
	bands, the head is the Skull piece.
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
