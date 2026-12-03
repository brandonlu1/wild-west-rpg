"""The Judge, v2: a plain Roblox R6 body scaled up, dressed in custom
accessories, with a custom head (user, 2026-12-02: "lowkey i think we just
use an R6 model as itself, scale it really big, give it some clothes as
custom accessory or something, and then mak a custom head that looks like
the judge holden shape ... its jaw section would be bigger and its chin
would stick out a little"; then "go" on my picks: a sculpted nose, a calm
smile by default with a big grin swapped in for big moments, bare feet,
faces drawn by me). v1 (a linen-coat block figure) is commit 33ca660.

References the user gave, used for proportions and ideas only: a painted
Holden (pear-shaped head, heavy jaw and jowls running into a thick neck,
chin forward, dark eye sockets, a huge grin) and a 3D Holden on ArtStation
for the outfit (wide flat hat, open leather duster with a shoulder cape and
turned-back cuffs, patterned waistcoat with a watch chain, cream shirt,
cloth sash, patched trousers, bare feet, a book in his hand).

Layout (Roblox axes: x right, y up, -z ahead; R6 size, then SCALE):
  R6 body   Head (custom mesh) on the Neck; Torso 2x2x1; arms and legs
            1x2x1, joined at Roblox's R6 Motor6D points. The hands are the
            ends of the arm blocks, as on any R6. The leg blocks are hidden
            (Transparency 1 in game; they still carry the animation) so each
            foot can be a real foot (user, 2026-12-02: "lets give him a custom
            feet asset that has his toes, instead of sticking his toes on a
            regular rectangle roblox foot ... it doens't have to be crazy
            detailed").
  Clothes   rigid accessories, each riding ONE body part so it moves with
            it: hat on the Head; duster body, shoulder cape, collar,
            waistcoat, shirt and sash on the Torso; a duster sleeve with a
            turned-back cuff on each arm; trousers, a bare foot (heel,
            instep, ball and five toes fused into one surface) and one half
            of the duster's skirt on each leg (the coat is open at the
            front, which hides the split). The ledger rides the right arm.
  Head      v5: square in front, a flat face with hard corners and a jaw no
            wider than the temples (user, 2026-12-02: "make his head more
            square ... square in the front, so he looks kinda chad"); round at
            the back. (v4 was round and pear-shaped with wide jowls: "it looks
            like he is really fat".) A broad square chin juts out in front
            below the mouth ("lets actually make the bottom chin part of the
            head jut out in front of the head").
  Face      the user's own face pictures (calm, grin, hurt), front-projected
            like a Roblox face decal: from the front each looks exactly as
            pasted, and it curves round the head at the sides. No nose. The
            chin's underside and every part turned away use plain skin. Make
            the textures first with `python tools/monsters/judge_face.py`. In
            game an expression is a swap of the head MeshPart's TextureID.
  Ears      the user's ears picture, each ear a thin slab cut to its outline,
            on the Head. The front edge, where the outline was taken off,
            sits on the side of the head so the ear looks joined to it.
  Fiddle    a real violin (user, 2026-12-02: "make sure the fiddle he plays
            is a real asset, and the animation makes it look like he is
            actually playing"): body with ribs and arched plates, neck,
            pegbox and scroll, ebony fingerboard, tailpiece, chinrest and
            pegs, f-holes, bridge, four strings; FIDDLE_SCALE times a real
            one so it reads on him. It rides the LEFT ARM (it lowers with the
            hand), placed by tools/animations/judge_clips.py (fiddle_in_arm).
  Bow       stick, hair and frog under "BowJoint" on the right arm: in game
            its own Motor6D (Bow_Stick renamed JudgeBow), turned by the
            fiddle clips so the hair strokes across the strings.
  Hall look the book's last dance has him "huge and pale and hairless",
            the dome of his skull bare: for the hall half the duster, cape,
            waistcoat, shirt, sleeves and hat come off (OUTFIT_ONE) and a
            bare square torso and bare arms show (OUTFIT_TWO); the sash,
            trousers and feet stay. (He is naked in the book; this is the
            Roblox-safe version.) JudgeMesh tags rows `outfit` and `prop`.

Run (Blender 5.2, headless):
  blender --background --factory-startup --python tools/monsters/judge.py -- <outdir> [render] [only=front,hero,...]
  (an ABSOLUTE <outdir>; views include phase2, bald (bald_front/_34/_side/
  _back34: the bare head up close), fiddle (fiddle_0/3/5 and _top: points
  along the bow stroke) and point; "export" writes judge.glb and
  Shared.Tables.JudgeMesh; "poses=<json>" renders a key pose per clip)
"""
import json
import math
import os
import sys

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "animations"))
import judge_clips as clips  # noqa: E402  (where the fiddle and the bow sit; pure Python)
import judge_face as face  # noqa: E402  (only its TEX box; Pillow is not needed here)
import loftkit as lk  # noqa: E402  (fuse, decimate_to)

SCALE = 2.6  # Model:ScaleTo in game: 14.0 studs to the crown, 14.8 to the hat top (a player is ~5.2)
FACES = face.ART
_data_path = os.path.join(FACES, face.JSON_NAME)
if not os.path.exists(_data_path):
    raise SystemExit(f"missing {_data_path}: run python tools/monsters/judge_face.py first")
with open(_data_path, encoding="utf-8") as _f:
    DATA = json.load(_f)  # skin colour, face widths per height, ear outlines

# ---------------------------------------------------------------- axes and colours
C3 = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0)))  # Roblox (x, y, z) -> Blender (-x, z, y)
C4 = C3.to_4x4()


def B(p):
    return C3 @ Vector(p)


PAL = {  # sRGB, what the game's Part.Color would be
    "skin": (238, 234, 229),
    "duster": (66, 50, 39),
    "cape": (74, 56, 43),
    "edge": (140, 90, 52),       # worn leather edges
    "vest": (80, 72, 64),
    "button": (50, 43, 38),
    "chain": (196, 160, 82),
    "shirt": (214, 201, 172),
    "sash": (176, 147, 106),
    "trousers": (76, 69, 62),
    "patch": (118, 106, 90),
    "hat": (46, 39, 34),
    "band": (82, 66, 52),
    "ledger": (98, 46, 32),
    "pages": (222, 204, 166),
    "fiddle": (150, 70, 34),      # varnished spruce and maple, reddish
    "fiddleNeck": (112, 58, 32),  # neck, pegbox and scroll
    "ebony": (28, 24, 22),        # fingerboard, tailpiece, chinrest, pegs, f-holes, the frog
    "bridge": (222, 196, 150),
    "strings": (206, 204, 196),
    "bowStick": (70, 40, 26),
    "bowHair": (238, 232, 216),
    "dummy": (150, 150, 156),
    "dummyLegs": (96, 98, 106),
    "dummyHat": (122, 82, 50),
}
PAL["skin"] = tuple(DATA["skin"])  # the faces' own skin, so they blend into the head and body

# ---------------------------------------------------------------- materials (Workbench shows the active image node)
_mats = {}


def _solid_image(key):
    r, g, b = PAL[key]
    img = bpy.data.images.new(f"col_{key}", 4, 4)
    img.pixels = [r / 255, g / 255, b / 255, 1.0] * 16  # byte image: stored as sRGB
    return img


def material(key, image=None):
    name = key if image is None else f"tex_{key}"
    if name in _mats:
        return _mats[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = image if image is not None else _solid_image(key)
    tex.interpolation = "Linear"
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    nt.nodes.active = tex
    _mats[name] = m
    return m


def face_image(expr):
    path = os.path.abspath(os.path.join(FACES, f"face_{expr}.png"))
    if not os.path.exists(path):
        raise SystemExit(f"missing {path}: run python tools/monsters/judge_face.py first")
    return bpy.data.images.load(path, check_existing=True)


def ears_image():
    return bpy.data.images.load(os.path.abspath(os.path.join(FACES, DATA["ears"]["texture"])), check_existing=True)


# ---------------------------------------------------------------- primitives (Roblox axes)
def T(x=0.0, y=0.0, z=0.0):
    return Matrix.Translation((x, y, z))


def Rot(rx=0.0, ry=0.0, rz=0.0):
    return Euler((math.radians(rx), math.radians(ry), math.radians(rz)), "XYZ").to_matrix().to_4x4()


def _box(size, bevel, segs):
    t = bmesh.new()
    bmesh.ops.create_cube(t, size=1.0)
    for v in t.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    if bevel > 0:
        bmesh.ops.bevel(t, geom=list(t.verts) + list(t.edges), offset=min(bevel, min(size) * 0.45),
                        offset_type="OFFSET", segments=segs, profile=0.5, affect="EDGES", clamp_overlap=True)
    return t


def _rev(prof, segs, closed):
    """Revolve a (radius, y) profile about the y axis; r = 0 closes an end."""
    t = bmesh.new()
    rings = []
    for r, y in prof:
        if r <= 1e-6:
            rings.append([t.verts.new((0, y, 0))])
        else:
            rings.append([t.verts.new((r * math.cos(2 * math.pi * k / segs), y, r * math.sin(2 * math.pi * k / segs)))
                          for k in range(segs)])
    pairs = list(zip(rings, rings[1:]))
    if closed:
        pairs.append((rings[-1], rings[0]))
    for a, c in pairs:
        if len(a) == 1 and len(c) == 1:
            continue
        if len(a) == 1:
            for k in range(segs):
                t.faces.new((a[0], c[(k + 1) % segs], c[k]))
        elif len(c) == 1:
            for k in range(segs):
                t.faces.new((a[k], a[(k + 1) % segs], c[0]))
        else:
            for k in range(segs):
                t.faces.new((a[k], a[(k + 1) % segs], c[(k + 1) % segs], c[k]))
    if not closed:
        for ring in (rings[0], rings[-1]):
            if len(ring) > 1:
                t.faces.new(ring)
    return t


def _slab(pts, thick):
    """A 2D outline (x, y) given thickness along z."""
    t = bmesh.new()
    f = [t.verts.new((x, y, -thick / 2)) for x, y in pts]
    b = [t.verts.new((x, y, thick / 2)) for x, y in pts]
    t.faces.new(f)
    t.faces.new(list(reversed(b)))
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        t.faces.new((f[i], f[j], b[j], b[i]))
    return t


def _tube(pts, r, segs=6):
    t = bmesh.new()
    pts = [Vector(p) for p in pts]
    rings = []
    for i, p in enumerate(pts):
        tan = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        ref = Vector((0, 0, 1)) if abs(tan.z) < 0.9 else Vector((1, 0, 0))
        side = ref.cross(tan).normalized()
        up = tan.cross(side)
        rings.append([t.verts.new(p + side * (r * math.cos(2 * math.pi * k / segs)) + up * (r * math.sin(2 * math.pi * k / segs)))
                      for k in range(segs)])
    for a, c in zip(rings, rings[1:]):
        for k in range(segs):
            t.faces.new((a[k], a[(k + 1) % segs], c[(k + 1) % segs], c[k]))
    t.faces.new(rings[0])
    t.faces.new(list(reversed(rings[-1])))
    return t


def _shell(path, y0, y1, th, closed=False, flare=0.0, centre=(0.0, 0.0), flare_top=0.0):
    """A wall of thickness th along a 2D path (x, z) from height y0 down to
    y1 (y0 > y1), pushed outward from `centre`; the bottom spreads by
    `flare` studs (the top by `flare_top`). Coats, capes, sashes."""
    cx, cz = centre
    n = len(path)

    def offset(i):
        p = Vector(path[i])
        a = Vector(path[i - 1]) if (i > 0 or closed) else None
        b = Vector(path[(i + 1) % n]) if (i < n - 1 or closed) else None
        ns = []
        for u, v in ((a, p), (p, b)):
            if u is None or v is None:
                continue
            d = (v - u).normalized()
            nn = Vector((d.y, -d.x))
            if nn.dot(p - Vector((cx, cz))) < 0:
                nn = -nn
            ns.append(nn)
        m = (ns[0] + ns[-1]).normalized()
        k = 1 / max(0.35, m.dot(ns[0]))
        return m * k

    t = bmesh.new()
    rings = []  # per path point: [inner top, outer top, outer bottom, inner bottom]
    for i in range(n):
        p = Vector(path[i])
        o = offset(i)
        out = (p - Vector((cx, cz))).normalized()
        fl, f0 = out * flare, out * flare_top
        it, ot = p + f0, p + o * th + f0
        ib, ob = p + fl, p + o * th + fl
        rings.append([t.verts.new((it.x, y0, it.y)), t.verts.new((ot.x, y0, ot.y)),
                      t.verts.new((ob.x, y1, ob.y)), t.verts.new((ib.x, y1, ib.y))])
    segs = range(n) if closed else range(n - 1)
    for i in segs:
        a, b = rings[i], rings[(i + 1) % n]
        for k in range(4):
            t.faces.new((a[k], a[(k + 1) % 4], b[(k + 1) % 4], b[k]))
    if not closed:
        t.faces.new(rings[0])
        t.faces.new(list(reversed(rings[-1])))
    return t


def ellipse(rx, ry, n=16):
    return [(rx * math.cos(2 * math.pi * k / n), ry * math.sin(2 * math.pi * k / n)) for k in range(n)]


def rounded_outline(hw, hd, r, n=6):
    """A closed rounded rectangle (x, z) of half width hw, half depth hd, corner radius r."""
    pts = []
    for cx, cz, a0 in ((hw - r, hd - r, 0), (-hw + r, hd - r, 90), (-hw + r, -hd + r, 180), (hw - r, -hd + r, 270)):
        for k in range(n + 1):
            a = math.radians(a0 + 90 * k / n)
            pts.append((cx + r * math.cos(a), cz + r * math.sin(a)))
    return pts


def rounded_path(hw, hd, r, open_half, n=6):
    """The same rounded rectangle as an open path: from the front at x = -open_half,
    round the left side, the back and the right side, to the front at x = +open_half."""
    ring = rounded_outline(hw, hd, r, n)  # corners: back-right, back-left, front-left, front-right
    k = n + 1
    path = [(-open_half, -hd)]
    for c in (2, 1, 0, 3):                # each corner walked backwards = clockwise from the front-left
        path += ring[c * k:(c + 1) * k][::-1]
    path.append((open_half, -hd))
    return path


def superellipse_profile(R, H, n_top, n_bot, steps=16):
    pts = []
    for i in range(steps + 1):
        th = -math.pi / 2 + math.pi * i / steps
        c, s = math.cos(th), math.sin(th)
        n = n_top if s > 0 else n_bot
        pts.append((R * abs(c) ** (2 / n), (H / 2) * math.copysign(abs(s) ** (2 / n), s)))
    return pts


def _link(name, bm, colour=None, image=None, parent=None, smooth_angle=30):
    me = bpy.data.meshes.new(name)  # the glTF importer names the MeshPart after the mesh
    bm.to_mesh(me)
    bm.free()
    if not me.uv_layers:
        me.uv_layers.new(name="UVMap")
    for p in me.polygons:
        p.use_smooth = True
    try:
        me.set_sharp_from_angle(angle=math.radians(smooth_angle))
    except Exception:
        pass
    me.materials.append(material(colour if image is None else name, image))
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    return obj


class Piece:
    """One solid-colour mesh (several primitives) in its parent joint's space."""

    def __init__(self, name, colour):
        self.name = name
        self.colour = colour
        self.bm = bmesh.new()

    def add(self, t, M):
        bmesh.ops.transform(t, matrix=M, verts=t.verts)
        me = bpy.data.meshes.new("_tmp")
        t.to_mesh(me)
        t.free()
        self.bm.from_mesh(me)
        bpy.data.meshes.remove(me)
        return self

    def box(self, size, at=(0, 0, 0), rot=(0, 0, 0), bevel=0.04, segs=2):
        return self.add(_box(size, bevel, segs), T(*at) @ Rot(*rot))

    def rev(self, prof, at=(0, 0, 0), rot=(0, 0, 0), segs=32, closed=False, scale=(1, 1, 1)):
        return self.add(_rev(prof, segs, closed), T(*at) @ Rot(*rot) @ Matrix.Diagonal((*scale, 1)))

    def slab(self, pts, thick, at=(0, 0, 0), rot=(0, 0, 0)):
        return self.add(_slab(pts, thick), T(*at) @ Rot(*rot))

    def tube(self, pts, r, segs=6):
        return self.add(_tube(pts, r, segs), Matrix())

    def shell(self, path, y0, y1, th, closed=False, flare=0.0, centre=(0, 0), at=(0, 0, 0), flare_top=0.0):
        return self.add(_shell(path, y0, y1, th, closed, flare, centre, flare_top), T(*at))

    def done(self, parent):
        b = self.bm
        bmesh.ops.transform(b, matrix=C4, verts=b.verts)
        bmesh.ops.remove_doubles(b, verts=b.verts, dist=1e-5)
        bmesh.ops.recalc_face_normals(b, faces=b.faces)
        return _link(self.name, b, colour=self.colour, parent=parent)


def empty(name, parent=None, at=(0, 0, 0)):
    e = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(e)
    e.parent = parent
    e.matrix_basis = Matrix.Translation(B(at))
    return e


def pose(e, at, rot=(0, 0, 0)):
    e.matrix_basis = Matrix.Translation(B(at)) @ (C4 @ Rot(*rot) @ C4.inverted())


# ---------------------------------------------------------------- R6 body (torso space, R6 size)
JOINTS = {  # Roblox R6 Motor6D C0 points on the Torso
    "Neck": (0, 1, 0),
    "Right Shoulder": (1, 0.5, 0),
    "Left Shoulder": (-1, 0.5, 0),
    "Right Hip": (1, -1, 0),
    "Left Hip": (-1, -1, 0),
}
TORSO_Y = 3.0

# ---------------------------------------------------------------- the head (head space: y up from its base on the torso)
# v7 (user, 2026-12-03: "can we make his chin more chiseled and his head shape
# jsut more chad like in general? lets htink of a completely new head type
# that looks more polished"): a new kind of head. Not stacked rings any more
# but a box-modelled cage, smoothed (Catmull-Clark, HEAD_SUBDIV levels) with
# creased edges, the way polished stylized game heads are made: flat planes
# meeting in crisp, rounded edges.
# v8 (user, 2026-12-03: "make his head shape simpler, and alos keep the chin
# jutting out style"; "i dont like the chin dimple"): straight sides from the
# jaw to the brow (no hollow cheeks, no cheekbones, the jaw no wider than the
# head), no cleft; the jutting chin, the L jawline and the crown are kept.
#   front: a flat face plate (the faces sit on it), straight sides, square
#          jaw corners, a broad, square chin jutting out in front
#   side:  the jaw's lower edge one crisp diagonal from the chin up to the
#          corner under the ear, the chin standing out in front of the face,
#          the forehead sloping back into a round skull; a thick neck below
# Each CAGE row is one loop round the head: 9 points from the front centre
# (c0) round his right side (+x) to the back centre (c8), mirrored for the
# left; (x, y, z) in head space (y up from the base on the torso, front -z).
# The smoothing pulls the surface inside the cage, most where it is round.
# v6 (commit 5d53b25) and earlier were ring heads (a curved trapezoid, a pear).
CAGE = [
    # r0 the neck's base, on the torso
    [(0, 0, -0.36), (0.2, 0, -0.35), (0.34, 0, -0.3), (0.43, 0, -0.19), (0.47, 0, -0.05),
     (0.47, 0, 0.1), (0.43, 0, 0.25), (0.28, 0, 0.36), (0, 0, 0.4)],
    # r1 the neck's top: under the chin's flat underside, the jaw and the nape
    [(0, 0.05, -0.42), (0.2, 0.05, -0.41), (0.35, 0.05, -0.36), (0.45, 0.08, -0.22), (0.5, 0.13, -0.06),
     (0.5, 0.16, 0.1), (0.45, 0.22, 0.27), (0.3, 0.25, 0.38), (0, 0.26, 0.42)],
    # r2 the jaw's lower edge, in profile an L: the chin's bottom edge, then
    # the jawline running back almost level to a low jaw corner under the ear
    [(0, 0.06, -0.775), (0.2, 0.06, -0.77), (0.37, 0.07, -0.74), (0.56, 0.11, -0.49), (0.65, 0.16, -0.19),
     (0.66, 0.2, 0.04), (0.6, 0.3, 0.3), (0.4, 0.34, 0.5), (0, 0.35, 0.55)],
    # r3 the chin's top (its front stands straight up from the bottom edge,
    # out in front of the face) and the jaw's flat sides, no wider than the head
    [(0, 0.28, -0.785), (0.2, 0.28, -0.78), (0.39, 0.29, -0.75), (0.6, 0.33, -0.47), (0.66, 0.4, -0.16),
     (0.66, 0.45, 0.08), (0.61, 0.5, 0.38), (0.42, 0.52, 0.58), (0, 0.52, 0.63)],
    # r4 to r6 (v8): one straight wall, the face plate flat, no hollow cheeks
    # and no cheekbones
    [(0, 0.48, -0.72), (0.25, 0.48, -0.72), (0.45, 0.49, -0.67), (0.6, 0.53, -0.46), (0.66, 0.58, -0.15),
     (0.66, 0.6, 0.12), (0.61, 0.62, 0.4), (0.43, 0.63, 0.6), (0, 0.63, 0.65)],
    [(0, 0.8, -0.72), (0.27, 0.8, -0.72), (0.46, 0.8, -0.67), (0.61, 0.8, -0.45), (0.66, 0.8, -0.15),
     (0.66, 0.8, 0.12), (0.61, 0.8, 0.4), (0.43, 0.8, 0.6), (0, 0.8, 0.65)],
    [(0, 1.05, -0.72), (0.27, 1.05, -0.72), (0.46, 1.05, -0.67), (0.6, 1.05, -0.45), (0.65, 1.05, -0.14),
     (0.65, 1.05, 0.12), (0.6, 1.05, 0.41), (0.43, 1.05, 0.61), (0, 1.05, 0.66)],
    # r7 a high forehead, nearly upright (the hat's brim crosses here)
    [(0, 1.32, -0.68), (0.26, 1.32, -0.67), (0.46, 1.32, -0.62), (0.56, 1.32, -0.39), (0.59, 1.32, -0.13),
     (0.59, 1.32, 0.12), (0.55, 1.32, 0.39), (0.39, 1.32, 0.59), (0, 1.32, 0.64)],
    # r8 the skull's top edge: broad and fairly flat, not a dome
    [(0, 1.5, -0.55), (0.22, 1.5, -0.54), (0.37, 1.5, -0.5), (0.46, 1.5, -0.32), (0.49, 1.5, -0.1),
     (0.49, 1.5, 0.1), (0.45, 1.5, 0.32), (0.32, 1.5, 0.5), (0, 1.5, 0.54)],
]
DOME_LIFT = 0.06          # the crown's middle above r8 (the top cap)
JAW_ROW = 2
# Edge sharpness, 0 (as round as the smoothing makes it) to 1 (a hard edge).
# v9 (user, 2026-12-03: "lets make his face less sharp too, make the edges
# more rounded"): every crease softened (v8: 1.0, 0.95, 0.9, 0.8, 0.5) and
# the face plate's corners (c2, c3 of r4 to r6) pulled in a little.
CHIN_EDGE_CREASE = 0.55   # the chin's bottom edge, c0 to c2
JAW_CREASE = 0.5          # the jawline, c2 to c5
CHIN_CREASE = 0.45        # the chin's corners, c2 from the jaw edge up to r3
RAMUS_CREASE = 0.35       # the jaw's back edge, c5 from the jaw edge up to r3
PLANE_CREASE = 0.0        # where the face plate turns into the sides, c3 from r3 to r6
HEAD_SUBDIV = 3
HEAD_TRIS = 9000          # decimated to about this after smoothing
HAT_WIDE = 1.08          # the hat's crown and band, wider for the v7 skull (0.665 radius before)
# No chin cleft (user, 2026-12-03: "i dont like the chin dimple thing you gave
# him"); v7 pressed one into the chin (CLEFT = depth 0.014, half width 0.06,
# heights 0.08 to 0.22).


def _smooth(table, y):
    """Monotone cubic (Fritsch-Carlson) through the table: no ripples, no overshoot."""
    if y <= table[0][0]:
        return table[0][1]
    if y >= table[-1][0]:
        return table[-1][1]
    ys = [a for a, _ in table]
    vs = [b for _, b in table]
    n = len(table)
    d = [(vs[i + 1] - vs[i]) / (ys[i + 1] - ys[i]) for i in range(n - 1)]
    m = [d[0]] + [0.0 if d[i - 1] * d[i] <= 0 else (d[i - 1] + d[i]) / 2 for i in range(1, n - 1)] + [0.0]
    for i in range(n - 1):
        if abs(d[i]) < 1e-12:
            m[i] = m[i + 1] = 0.0
            continue
        a, b = m[i] / d[i], m[i + 1] / d[i]
        h = a * a + b * b
        if h > 9:
            t = 3 / math.sqrt(h)
            m[i], m[i + 1] = t * a * d[i], t * b * d[i]
    for i in range(n - 1):
        if y <= ys[i + 1]:
            hgt = ys[i + 1] - ys[i]
            t = (y - ys[i]) / hgt
            h00, h10 = 2 * t ** 3 - 3 * t * t + 1, t ** 3 - 2 * t * t + t
            h01, h11 = -2 * t ** 3 + 3 * t * t, t ** 3 - t * t
            return h00 * vs[i] + h10 * hgt * m[i] + h01 * vs[i + 1] + h11 * hgt * m[i + 1]
    return vs[-1]


_HEAD_BVH = None  # the head's surface in head space (build_head_mesh), for head_side_x


def head_side_x(y, z):
    """The head's half width at height y and depth z (its side surface): a ray
    from the right, against the built head."""
    hit = _HEAD_BVH.ray_cast(Vector((2.0, y, z)), Vector((-1.0, 0.0, 0.0)))[0]
    return hit.x if hit is not None else 0.6


def _cage_loop(row):
    """CAGE row as 16 points round the head: k 0 front centre, 1..7 his right
    side, 8 the back centre, 9..15 his left side."""
    half = [Vector(q) for q in CAGE[row]]
    return half + [Vector((-q.x, q.y, q.z)) for q in half[7:0:-1]]


def _cap(t, loop, lift):
    """Close a 16-vertex loop with a 4 x 4 grid of quads (corners at k 2, 6,
    10, 14), the inside points a Coons patch raised by `lift` in the middle."""
    A = [loop[k] for k in (14, 15, 0, 1, 2)]    # front, left to right (j 0)
    B = [loop[k] for k in (2, 3, 4, 5, 6)]      # right side, front to back (i 4)
    C = [loop[k] for k in (10, 9, 8, 7, 6)]     # back, left to right (j 4)
    D = [loop[k] for k in (14, 13, 12, 11, 10)]  # left side, front to back (i 0)
    g = {}
    for i in range(5):
        for j in range(5):
            if j == 0:
                g[i, j] = A[i]
            elif j == 4:
                g[i, j] = C[i]
            elif i == 0:
                g[i, j] = D[j]
            elif i == 4:
                g[i, j] = B[j]
            else:
                u, v = i / 4, j / 4
                a, c, d, b = A[i].co, C[i].co, D[j].co, B[j].co
                q = ((1 - v) * a + v * c + (1 - u) * d + u * b
                     - ((1 - u) * (1 - v) * A[0].co + u * (1 - v) * A[4].co
                        + (1 - u) * v * C[0].co + u * v * C[4].co))
                q.y += lift * math.sin(math.pi * u) * math.sin(math.pi * v)
                g[i, j] = t.verts.new(q)
    for i in range(4):
        for j in range(4):
            t.faces.new((g[i, j], g[i + 1, j], g[i + 1, j + 1], g[i, j + 1]))


def _through(t, mods):
    """`t` run through Blender modifiers [(type, {settings})]: a new bmesh."""
    me = bpy.data.meshes.new("HeadWork")
    t.to_mesh(me)
    t.free()
    obj = bpy.data.objects.new("HeadWork", me)
    bpy.context.scene.collection.objects.link(obj)
    for kind, settings in mods:
        m = obj.modifiers.new(kind, kind)
        for k, v in settings.items():
            setattr(m, k, v)
    ev = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    out = bpy.data.meshes.new_from_object(ev)
    r = bmesh.new()
    r.from_mesh(out)
    bpy.data.objects.remove(obj)
    bpy.data.meshes.remove(me)
    bpy.data.meshes.remove(out)
    return r


def build_head_mesh():
    """The head (v8): the CAGE smoothed with creases, front-projected UVs."""
    global _HEAD_BVH
    from mathutils.bvhtree import BVHTree
    t = bmesh.new()
    loops = [[t.verts.new(q) for q in _cage_loop(r)] for r in range(len(CAGE))]
    for a, c in zip(loops, loops[1:]):
        for k in range(16):
            t.faces.new((a[k], a[(k + 1) % 16], c[(k + 1) % 16], c[k]))
    _cap(t, loops[-1], DOME_LIFT)
    _cap(t, loops[0], 0.0)
    bmesh.ops.recalc_face_normals(t, faces=t.faces)
    crease = t.edges.layers.float.get("crease_edge") or t.edges.layers.float.new("crease_edge")
    jaw = loops[JAW_ROW]
    for k in range(16):                                 # the jaw's lower edge, c0..c5 both sides
        outer = k + 1 if k < 8 else 16 - k              # the edge's outer column
        if outer <= 5:
            t.edges.get((jaw[k], jaw[(k + 1) % 16]))[crease] = CHIN_EDGE_CREASE if outer <= 2 else JAW_CREASE
    for k, value in ((2, CHIN_CREASE), (14, CHIN_CREASE), (5, RAMUS_CREASE), (11, RAMUS_CREASE)):
        t.edges.get((jaw[k], loops[JAW_ROW + 1][k]))[crease] = value
    for k in (3, 13):
        for r in range(3, 6):
            t.edges.get((loops[r][k], loops[r + 1][k]))[crease] = PLANE_CREASE
    t = _through(t, [("SUBSURF", {"levels": HEAD_SUBDIV, "render_levels": HEAD_SUBDIV, "use_creases": True})])
    tris = sum(len(f.verts) - 2 for f in t.faces)
    t = _through(t, [("DECIMATE", {"ratio": min(1.0, HEAD_TRIS / tris)})])
    bmesh.ops.triangulate(t, faces=[f for f in t.faces if len(f.verts) > 4])
    bmesh.ops.recalc_face_normals(t, faces=t.faces)
    _HEAD_BVH = BVHTree.FromBMesh(t)

    # front projection of the face box; faces turned away get plain skin
    uv = t.loops.layers.uv.new("UVMap")
    X = face.TEX
    for fc in t.faces:
        fc.normal_update()
        away = fc.normal.z > 0.05 or fc.normal.y < -0.6  # the back (+z), and under the jaw
        for lp in fc.loops:
            if away:
                lp[uv].uv = face.SKIN_CORNER
            else:
                q = lp.vert.co
                lp[uv].uv = ((q.x - X["x0"]) / (X["x1"] - X["x0"]), (q.y - X["y0"]) / (X["y1"] - X["y0"]))
    bmesh.ops.transform(t, matrix=C4, verts=t.verts)
    return t


EAR_H = 0.42    # an ear's height, about eye level down to the bottom of the nose
EAR_Y0 = 0.5    # its lowest point
EAR_Z = 0.02    # how far back its front edge meets the side of the head
EAR_OUT = 20.0  # degrees it stands out from the head, hinged on that front edge
EAR_T = 0.035   # thickness


def build_ear(p, key):
    """One ear: a thin slab cut to the outline in judge_faces.json. Each point
    keeps its distance from the ear's joining edge (no stretching), wrapped
    along the side of the head and swung out by EAR_OUT behind that edge."""
    e = DATA["ears"][key]
    s = 1 if key == "right" else -1                         # his right ear is on +x
    k = EAR_H / e["h_px"]                                   # head units per atlas px
    base = sorted(e["base"])                                # (y px, x px) along the joining edge
    toward_face = 1 if e["base_side"] == "right" else -1    # +1: picture x grows toward his face
    out = math.radians(EAR_OUT)

    def base_x(py):
        if py <= base[0][0]:
            return base[0][1]
        for (y0, x0), (y1, x1) in zip(base, base[1:]):
            if py <= y1:
                return x0 + (x1 - x0) * (py - y0) / max(y1 - y0, 1e-9)
        return base[-1][1]

    def place(px, py, inset):
        y = EAR_Y0 + (e["h_px"] - py) * k
        t = (base_x(py) - px) * toward_face * k  # > 0: behind the joining edge
        z = EAR_Z + (t * math.cos(out) if t > 0 else t)
        x = head_side_x(y, z) + max(t, 0.0) * math.sin(out) + 0.003 - inset
        return (s * x, y, z)

    poly = e["poly"]
    t = bmesh.new()
    front = [t.verts.new(place(px, py, 0.0)) for px, py, _, _ in poly]
    back = [t.verts.new(place(px, py, EAR_T)) for px, py, _, _ in poly]
    ff = t.faces.new(front)
    t.faces.new(list(reversed(back)))
    n = len(poly)
    for i in range(n):
        t.faces.new((front[i], front[(i + 1) % n], back[(i + 1) % n], back[i]))
    bmesh.ops.recalc_face_normals(t, faces=t.faces)
    uv = t.loops.layers.uv.new("UVMap")
    skin = tuple(DATA["ears"]["skin_uv"])
    pic = {v: (poly[i][2], poly[i][3]) for i, v in enumerate(front)}
    for fc in t.faces:
        for lp in fc.loops:
            lp[uv].uv = pic[lp.vert] if fc is ff else skin  # back and edges: plain skin
    bmesh.ops.triangulate(t, faces=list(t.faces), quad_method="BEAUTY", ngon_method="BEAUTY")
    bmesh.ops.transform(t, matrix=C4, verts=t.verts)
    side = "Right" if s > 0 else "Left"
    return _link(f"Head_Ear{side}", t, image=ears_image(), parent=p, smooth_angle=40)


def build_head(p, expr="calm"):
    head = _link("Head", build_head_mesh(), image=face_image(expr), parent=p, smooth_angle=80)
    build_ear(p, "right")
    build_ear(p, "left")
    hat = Piece("Head_Hat", "hat")
    y0 = 1.26  # v7: higher, so more forehead shows and the long head reads tall (1.16 before)
    wide = HAT_WIDE
    hat.rev([(0, 0), (1.26, 0), (1.34, 0.06), (1.35, 0.09), (1.27, 0.075), (0.7, 0.06), (0, 0.06)],
            at=(0, y0, 0.01), segs=48, scale=(1.05, 1, 1.05))
    hat.rev([(0, 0.03), (0.665, 0.03), (0.655, 0.36), (0.63, 0.47), (0.58, 0.51), (0.3, 0.515), (0, 0.51)],
            at=(0, y0, 0.01), segs=40, scale=(wide, 1, wide))
    hat.done(p)
    band = Piece("Head_HatBand", "band")
    band.rev([(0.655, 0.06), (0.68, 0.06), (0.675, 0.15), (0.65, 0.15)], at=(0, y0, 0.01), segs=40, closed=True,
             scale=(wide, 1, wide))
    band.done(p)
    return head


def set_expression(head, expr):
    node = head.data.materials[0].node_tree.nodes.active
    node.image = face_image(expr)


# ---------------------------------------------------------------- clothes
COAT_OPEN = 0.52  # half width of the duster's open front


def build_torso(p):
    Piece("Torso", "skin").box((2, 2, 1), bevel=0.02).done(p)

    duster = Piece("Torso_Duster", "duster")
    o = COAT_OPEN
    duster.shell([(-o, -0.56), (-1.04, -0.56), (-1.04, 0.56), (1.04, 0.56), (1.04, -0.56), (o, -0.56)],
                 1.0, -1.0, 0.06)
    for s in (1, -1):  # big lapels lying back on the coat front
        duster.slab([(s * o, 1.02), (s * 0.95, 1.04), (s * 0.84, 0.72), (s * 0.98, 0.62), (s * (o + 0.02), 0.08)],
                    0.05, at=(0, 0, -0.66))
    # the turned-up collar: one curved band round the back and sides of the jowls, flaring out at the top
    duster.shell([(-0.8, -0.18), (-0.84, 0.2), (-0.62, 0.62), (0, 0.72), (0.62, 0.62), (0.84, 0.2), (0.8, -0.18)],
                 0.98, 1.44, 0.09, flare=0.1)
    duster.done(p)

    cape = Piece("Torso_Cape", "cape")  # a short shoulder cape over the arms' tops
    cape_path = rounded_path(2.08, 0.62, 0.34, 0.56)
    cape.shell(cape_path, 1.08, 0.3, 0.07, flare=0.12)
    cape.slab(rounded_outline(2.1, 0.64, 0.36), 0.06, at=(0, 1.03, 0.0), rot=(90, 0, 0))  # thin: the chin shows
    cape.done(p)
    edge = Piece("Torso_WornEdges", "edge")
    edge.shell(cape_path, 0.36, 0.3, 0.085, flare=0.12)
    for s in (1, -1):  # the duster's front edges
        edge.box((0.05, 2.0, 0.07), at=(s * (o + 0.02), 0.0, -0.6), bevel=0.0)
    edge.done(p)

    vest = Piece("Torso_Waistcoat", "vest")
    vest.slab([(-0.56, 0.96), (-0.3, 0.96), (0, 0.3), (0.3, 0.96), (0.56, 0.96), (0.56, -0.5), (0.3, -0.66),
               (0.03, -0.5), (-0.03, -0.5), (-0.3, -0.66), (-0.56, -0.5)], 0.04, at=(0, 0, -0.535))
    vest.done(p)
    buttons = Piece("Torso_Buttons", "button")
    disc = [(0, 0), (0.04, 0), (0.04, 0.03), (0, 0.035)]
    for y in (0.2, 0.03, -0.14, -0.31):
        buttons.rev(disc, at=(0.03, y, -0.555), rot=(-90, 0, 0), segs=12)
    buttons.done(p)
    chain = Piece("Torso_WatchChain", "chain")
    chain.tube([(0.03, -0.14, -0.565), (-0.1, -0.22, -0.565), (-0.24, -0.24, -0.565), (-0.38, -0.18, -0.565)], 0.014)
    chain.done(p)

    shirt = Piece("Torso_Shirt", "shirt")
    shirt.slab([(-0.3, 0.98), (0.3, 0.98), (0, 0.3)], 0.02, at=(0, 0, -0.515))
    shirt.box((1.1, 0.28, 0.03), at=(0, -0.62, -0.515), bevel=0.0)  # untucked tails between vest and sash
    for s in (1, -1):  # collar points
        shirt.slab([(0, 0), (s * 0.26, 0.04), (s * 0.16, -0.16)], 0.04, at=(s * 0.04, 1.0, -0.56))
    shirt.done(p)

    sash = Piece("Torso_Sash", "sash")
    sash.shell([(-1.0, -0.5), (-1.0, 0.5), (1.0, 0.5), (1.0, -0.5)], -0.7, -1.0, 0.08, closed=True)
    sash.rev([(0, -0.07), (0.1, -0.06), (0.14, 0), (0.1, 0.06), (0, 0.07)], at=(-0.3, -0.86, -0.6),
             rot=(90, 0, 0), segs=14, scale=(1.5, 1, 0.55))                               # a flat knot
    for dx, tilt, ln in ((-0.07, 16, 0.4), (0.07, -14, 0.32)):                            # two cloth tails, splayed
        sash.slab([(-0.08, 0), (0.08, 0), (0.12, -ln), (0.0, -ln + 0.06), (-0.12, -ln)], 0.03,
                  at=(-0.3 + dx, -0.9, -0.625), rot=(0, 0, tilt))
    sash.done(p)


# Elbows and knees (2026-12-03, user: "his run should be a swing bent arm
# running stomping ... the jump and slam should feel like he is powerful"):
# each arm and leg is split there, the lower half on an empty the clips bend
# (tools/animations/judge_clips.py BENDS; in game a Motor6D from the R6 limb to
# an invisible part, JudgeMesh.joints). A cylinder across the joint (hinge)
# fills the corner a bend opens; at rest it sits inside the two halves.
ELBOW_Y = clips.ELBOW_Y  # from the shoulder joint
KNEE_Y = clips.KNEE_Y    # from the hip joint
BEND_PART = {key: part for key, (part, _, _) in clips.BENDS.items()}  # "Right Elbow" -> "JudgeRightForearm"


def onto(obj, joint, via=None):
    """A piece built in its limb's space, moved onto the limb's elbow or knee
    empty (a child of the limb's own joint) without moving it at rest. `via`:
    the joint's own parent empty when that is a child of the limb's joint too
    (a coat tail under its coat back)."""
    obj.parent = joint
    rest = joint.matrix_basis if via is None else via.matrix_basis @ joint.matrix_basis
    obj.matrix_parent_inverse = rest.inverted()
    return obj


def hinge(name, colour, at, r, length):
    """A rounded cylinder across the limb (along X) through a bend's pivot."""
    h, e = length / 2, min(0.05, r * 0.1)
    prof = [(0, -h), (r - e, -h), (r, -h + e), (r, h - e), (r - e, h), (0, h)]
    return Piece(name, colour).rev(prof, at=at, rot=(0, 0, 90), segs=28)


def build_arm(p, s, ledger=False):
    """s = 1 right arm, -1 left. R6: the joint is at the arm's inner top edge.
    The sleeve, the elbow and the forearm with the cuff and the fist; the R6
    block is hidden in game now (the fist is the hand)."""
    side = "Right" if s > 0 else "Left"
    cx = s * 0.5
    elbow = empty(f"{side} Elbow", p, (cx, ELBOW_Y, 0))
    arm = Piece(f"{side} Arm", "skin").box((1, 2, 1), at=(cx, -0.5, 0), bevel=0.02).done(p)
    arm.hide_render = True
    top = 0.55
    Piece(f"{side}Arm_Sleeve", "duster").box((1.14, top - ELBOW_Y, 1.14), at=(cx, (top + ELBOW_Y) / 2, 0),
                                             bevel=0.06).done(p)
    hinge(f"{side}Arm_Elbow", "duster", (cx, ELBOW_Y, 0), 0.565, 1.12).done(p)
    low = [Piece(f"{side}Arm_Forearm", "duster").box((1.14, 0.5, 1.14), at=(cx, ELBOW_Y - 0.1, 0), bevel=0.06).done(p),
           Piece(f"{side}Arm_Cuff", "cape").box((1.26, 0.3, 1.26), at=(cx, -0.99, 0), bevel=0.05).done(p),
           Piece(f"{side}Arm_CuffEdge", "edge").box((1.27, 0.05, 1.27), at=(cx, -1.125, 0), bevel=0.0).done(p)]
    fist = Piece(f"{side}Arm_Fist", "skin")
    fist.box((0.94, 0.5, 0.96), at=(cx, -1.26, 0), bevel=0.16, segs=3)
    fist.box((0.24, 0.34, 0.26), at=(cx - s * 0.3, -1.16, -0.4), rot=(-12, 0, 0), bevel=0.1, segs=2)  # the thumb
    low.append(fist.done(p))
    if ledger:
        low.append(Piece("Ledger", "ledger").box((0.26, 0.86, 0.66), at=(cx, -1.72, -0.02), rot=(6, 0, 0),
                                                 bevel=0.03).done(p))
        low.append(Piece("Ledger_Pages", "pages").box((0.2, 0.8, 0.64), at=(cx, -1.72, -0.035), rot=(6, 0, 0),
                                                      bevel=0.0).done(p))
    for o in low:
        onto(o, elbow)
    return elbow


HEM = 1.68  # the trousers end this far below the hip, so the ankle and the top of the foot show
SOLE = -2.0  # the bottom of the R6 leg: the ground
# (inward offset, width, height, length, how far forward) per toe, big toe first; inward = toward his other foot
# The toes sit lower than the ball of the foot and come out from under it.
TOES = ((0.30, 0.12, 0.075, 0.15, -0.66), (0.09, 0.075, 0.06, 0.12, -0.65), (-0.075, 0.068, 0.055, 0.11, -0.62),
        (-0.225, 0.062, 0.05, 0.10, -0.58), (-0.36, 0.056, 0.045, 0.09, -0.53))
FOOT_TRIS = 2400


def build_foot(p, s, cx, name):
    """A bare foot in leg space: ankle, heel, instep sloping down to the ball,
    and five toes, overlapped then fused into one smooth surface with a flat
    sole on the ground. Simple on purpose (user: "it doens't have to be crazy
    detailed")."""
    ball = superellipse_profile(1.0, 2.0, 2, 2, steps=12)  # a unit sphere's profile, scaled per part
    x = lambda inward: cx - s * inward
    f = Piece(name, "skin")
    f.rev([(0.0, -1.9), (0.8, -1.88), (1.0, -1.8), (1.0, -1.45), (0.0, -1.45)], at=(x(0.0), 0, 0.1),
          scale=(0.27, 1, 0.26), segs=20)  # ankle, rounded off inside the heel
    f.rev(ball, at=(x(0.0), -1.86, 0.24), scale=(0.28, 0.16, 0.28), segs=20)              # heel
    f.rev(ball, at=(x(0.03), -1.86, -0.12), rot=(-14, 0, 0), scale=(0.36, 0.2, 0.46), segs=20)  # instep, dipping forward
    f.rev(ball, at=(x(0.05), -1.9, -0.44), scale=(0.44, 0.12, 0.22), segs=20)             # ball of the foot
    for inward, w, h, ln, z in TOES:
        f.rev(ball, at=(x(inward), SOLE + h * 0.8, z), scale=(w, h, ln), segs=14)
    obj = f.done(p)
    lk.fuse(obj, voxel=0.015, smooth=0.5, iterations=8)
    lk.decimate_to(obj, FOOT_TRIS)
    m = obj.modifiers.new("Relax", "SMOOTH")  # even out what thinning crumpled
    m.factor, m.iterations = 0.4, 4
    lk.apply_mod(obj, m)
    for v in obj.data.vertices:  # flat sole; Blender z is Roblox y
        v.co.z = max(v.co.z, SOLE)
    lk.clean(obj)
    if not obj.data.uv_layers:
        obj.data.uv_layers.new(name="UVMap")  # all at 0,0: the skin colour
    for a in ("sharp_edge", "sharp_face"):  # smooth all over, no facets
        if a in obj.data.attributes:
            obj.data.attributes.remove(obj.data.attributes[a])
    return obj


def build_leg(p, s, patch=False):
    """s = 1 right leg, -1 left. R6: the joint is at the leg's outer top edge,
    so the leg runs from x = 0 (outer) to x = -s (inner)."""
    side = "Right" if s > 0 else "Left"
    cx = -s * 0.5
    knee = empty(f"{side} Knee", p, (cx, KNEE_Y, 0))
    leg = Piece(f"{side} Leg", "skin").box((1, 2, 1), at=(cx, -1, 0), bevel=0.02).done(p)
    leg.hide_render = True  # the R6 leg is Transparency 1 in game: the trousers and the foot show
    # The thigh, the knee, and the shin with the patch and the foot (2026-12-03).
    Piece(f"{side}Leg_Trousers", "trousers").box((1.08, -KNEE_Y, 1.08), at=(cx, KNEE_Y / 2, 0), bevel=0.05).done(p)
    hinge(f"{side}Leg_Knee", "trousers", (cx, KNEE_Y, 0), 0.535, 1.06).done(p)
    low = [Piece(f"{side}Leg_Shin", "trousers").box((1.08, HEM + KNEE_Y + 0.15, 1.08),
                                                    at=(cx, (KNEE_Y + 0.15 - HEM) / 2, 0), bevel=0.05).done(p)]
    if patch:
        low.append(Piece(f"{side}Leg_KneePatch", "patch").slab(
            [(cx - 0.22, -0.9), (cx + 0.2, -0.88), (cx + 0.21, -1.28), (cx - 0.2, -1.26)], 0.03,
            at=(0, 0, -0.555)).done(p))
    low.append(build_foot(p, s, cx, f"{side}Leg_Foot"))
    for o in low:
        onto(o, knee)
    return knee


# The duster's tails (2026-12-03, user: "his coat is kinda weird cuz it
# disconnects when he bends", then "instead of warping to his body, it should
# fly behind as if he's super fast"). They hang from his waist now, not from
# his legs: per side a flap down the outer side (hinged at its front top
# corner, so it swings back and flares out without leaving the front edge)
# and a tail down the back, cut in two at COAT_MID so it can curl. Each is on
# its own joint (JudgeMesh.joints with `coat` = "side", "back" or "tail"),
# which the game (JudgeRenderer/Coat) swings back into the wind he makes as he
# moves. At rest they hang just where the old skirt did.
COAT_TOP, COAT_MID, COAT_HEM = -0.95, -1.85, -2.74  # torso space, R6 size
COAT_FLARE = 0.12  # the hem spreads this far out from each leg's middle
COAT_KINDS = ("Side", "Back", "Tail")
COAT_PART = {f"{side} Coat {kind}": f"JudgeCoat{side}{kind}" for side in ("Right", "Left") for kind in COAT_KINDS}
REST_COAT = {}  # each coat joint's empty at rest (build_judge)


def build_coat(p):
    """p: the torso joint (torso space). Returns the coat joints' empties."""
    made = {}
    mid_flare = COAT_FLARE * (COAT_TOP - COAT_MID) / (COAT_TOP - COAT_HEM)
    for s, side in ((1, "Right"), (-1, "Left")):
        centre = (s * 0.5, 0)  # the leg's middle: the flare spreads from it, as the old skirt did
        flap_joint = empty(f"{side} Coat Side", p, (s * 1.08, COAT_TOP, -0.6))
        flap = Piece(f"{side}Coat_Side", "duster")
        flap.shell([(s * 0.58, -0.6), (s * 1.08, -0.6), (s * 1.08, 0.6)], COAT_TOP, COAT_HEM, 0.06,
                   flare=COAT_FLARE, centre=centre)
        onto(flap.done(p), flap_joint)
        edge = Piece(f"{side}Coat_SideEdge", "edge").box((0.05, 1.8, 0.07), at=(s * 0.56, -1.85, -0.63), bevel=0.0)
        onto(edge.done(p), flap_joint)
        back_joint = empty(f"{side} Coat Back", p, (s * 0.54, COAT_TOP, 0.6))
        back = Piece(f"{side}Coat_Back", "duster")
        back.shell([(s * 1.08, 0.6), (0.0, 0.6)], COAT_TOP, COAT_MID, 0.06, flare=mid_flare, centre=centre)
        onto(back.done(p), back_joint)
        tail_joint = empty(f"{side} Coat Tail", back_joint, (0.0, COAT_MID - COAT_TOP, mid_flare))
        tail = Piece(f"{side}Coat_Tail", "duster")
        tail.shell([(s * 1.08, 0.6), (0.0, 0.6)], COAT_MID, COAT_HEM, 0.06, flare=COAT_FLARE, centre=centre,
                   flare_top=mid_flare)
        onto(tail.done(p), tail_joint, via=back_joint)
        for e in (flap_joint, back_joint, tail_joint):
            made[e.name] = e
    return made


# ---------------------------------------------------------------- the fiddle and the bow
# Where they sit comes from tools/animations/judge_clips.py (FIDDLE_*, BOW_*),
# so the clips and the pieces agree. Fiddle space (FS): origin at the tail end
# of the back plate, -Z along the strings toward the scroll, +Y out of the
# top. Bow space: the frog at the origin, the hair along -Z, the stick on +Y.
F = clips.FIDDLE


def _mat(R, t=(0.0, 0.0, 0.0)):
    return Matrix(((R[0][0], R[0][1], R[0][2], t[0]), (R[1][0], R[1][1], R[1][2], t[1]),
                   (R[2][0], R[2][1], R[2][2], t[2]), (0, 0, 0, 1)))


def _hexa(c):
    """A solid from 8 corners: bottom 4 then top 4, each counter-clockwise from above."""
    t = bmesh.new()
    v = [t.verts.new(p) for p in c]
    for f in ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)):
        t.faces.new([v[i] for i in f])
    return t


def _taper(z0, z1, w0, w1, y0a, y1a, y0b, y1b):
    """A bar along -Z from `along` z0 to z1 (FS), half widths w0 -> w1, from
    height y0 to y1 at each end."""
    a, b = -z0, -z1
    return _hexa([(-w0, y0a, a), (w0, y0a, a), (w1, y0b, b), (-w1, y0b, b),
                  (-w0, y1a, a), (w0, y1a, a), (w1, y1b, b), (-w1, y1b, b)])


def _layers(rings, cap_bottom=True, cap_top=True):
    """Closed rings of the same count, bottom to top, joined; the ends fanned
    from their middles (the outlines are star-shaped from there)."""
    t = bmesh.new()
    vs = [[t.verts.new(p) for p in r] for r in rings]
    n = len(rings[0])
    for a, c in zip(vs, vs[1:]):
        for k in range(n):
            t.faces.new((a[k], a[(k + 1) % n], c[(k + 1) % n], c[k]))
    for ring, top in ((vs[0], False), (vs[-1], True)):
        if (top and not cap_top) or (not top and not cap_bottom):
            continue
        mid = t.verts.new(tuple(sum(v.co[i] for v in ring) / n for i in range(3)))
        for k in range(n):
            f = (ring[k], ring[(k + 1) % n], mid) if top else (ring[(k + 1) % n], ring[k], mid)
            t.faces.new(f)
    return t


# A violin's outline: half width along the body (share of its length from the tail).
FIDDLE_PLAN = [(0.0, 0.0), (0.02, 0.13), (0.06, 0.205), (0.12, 0.25), (0.2, 0.27), (0.3, 0.262), (0.38, 0.23),
               (0.44, 0.19), (0.47, 0.165), (0.52, 0.145), (0.58, 0.152), (0.62, 0.175), (0.66, 0.2), (0.74, 0.22),
               (0.84, 0.208), (0.92, 0.165), (0.97, 0.1), (1.0, 0.0)]


def _plan_half(u):
    for (u0, w0), (u1, w1) in zip(FIDDLE_PLAN, FIDDLE_PLAN[1:]):
        if u <= u1:
            s = (u - u0) / (u1 - u0)
            s = s * s * (3 - 2 * s)
            return w0 + (w1 - w0) * s
    return 0.0


def _fiddle_outline(inset, n=64):
    """The body outline in FS (x, z), pulled in by `inset` all round."""
    L = F["body"]
    pts = []
    for k in range(n):
        th = 2 * math.pi * k / n
        u = (1 - math.cos(th)) / 2          # tail (0) -> scroll end (1) -> tail
        side = 1 if th < math.pi else -1
        half = max(0.0, _plan_half(u) - inset)
        along = inset + u * (L - 2 * inset)
        pts.append((side * half, -along))
    return pts


def build_fiddle(p):
    """The fiddle on the left arm (joint space), at the spot FIDDLE_LEFT puts it."""
    R, t = clips.fiddle_in_arm()
    k = clips.FIDDLE_SCALE
    M = _mat(R, t) @ Matrix.Diagonal((k, k, k, 1))
    body = Piece("Fiddle_Body", "fiddle")
    rings = []
    for inset, y in ((0.09, -0.022), (0.035, -0.008), (0.0, 0.012), (0.0, 0.094), (0.035, 0.116), (0.09, 0.133)):
        rings.append([(x, y, z) for x, z in _fiddle_outline(inset)])
    body.add(_layers(rings), M)
    body.done(p)

    neck = Piece("Fiddle_Neck", "fiddleNeck")
    neck.add(_taper(F["body"] - 0.06, F["nut"] + 0.02, 0.06, 0.05, 0.06, 0.17, 0.09, 0.165), M)  # the neck
    neck.add(_taper(F["nut"], F["scroll"] - 0.08, 0.045, 0.04, 0.09, 0.18, 0.07, 0.16), M)        # the pegbox
    scroll = superellipse_profile(1.0, 2.0, 2, 2, steps=10)
    for r, w in ((0.07, 0.05), (0.045, 0.07)):  # the scroll: a disc and the curl standing out of it
        neck.add(_rev(scroll, 16, False), M @ T(0, 0.125, -(F["scroll"] - 0.06)) @ Rot(0, 0, 90)
                 @ Matrix.Diagonal((r, w, r, 1)))
    neck.done(p)

    black = Piece("Fiddle_Ebony", "ebony")
    black.add(_taper(F["board_from"], F["nut"], 0.065, 0.04, 0.16, 0.2, 0.15, 0.185), M)  # fingerboard
    black.add(_taper(0.02, 0.27, 0.06, 0.085, 0.12, 0.15, 0.13, 0.16), M)                   # tailpiece
    head = clips.vsub((0.0, 1.55, -0.35), clips.FIDDLE_TAIL)  # which side his chin is on, in FS
    Rf, _ = clips.fiddle_matrix()
    chin_x = 1 if clips.vdot(head, (Rf[0][0], Rf[1][0], Rf[2][0])) > 0 else -1
    pad = superellipse_profile(1.0, 2.0, 2, 2, steps=8)
    black.add(_rev(pad, 16, False), M @ T(chin_x * 0.14, 0.13, -0.1) @ Matrix.Diagonal((0.1, 0.035, 0.08, 1)))  # chinrest
    for k, along in enumerate((F["nut"] + 0.04, F["nut"] + 0.08, F["nut"] + 0.12, F["nut"] + 0.16)):  # pegs
        s = 1 if k % 2 == 0 else -1
        black.add(_rev([(0.0, 0.0), (0.012, 0.0), (0.012, 0.13), (0.03, 0.14), (0.03, 0.17), (0.0, 0.17)], 8, False),
                  M @ T(0, 0.13, -along) @ Rot(0, 0, -90 * s))
    for s in (1, -1):  # f-holes: a slim S of slots either side of the bridge
        for i in range(7):
            u = i / 6
            along = F["bridge"] - 0.1 + 0.2 * u
            x = s * (0.1 + 0.025 * math.sin(u * math.pi * 2))
            black.add(_box((0.014, 0.012, 0.034), 0.0, 1), M @ T(x, 0.128, -along) @ Rot(0, s * 20 * math.cos(u * math.pi * 2), 0))
    black.done(p)

    bridge = Piece("Fiddle_Bridge", "bridge")
    bridge.add(_hexa([(-0.07, 0.125, 0.006), (0.07, 0.125, 0.006), (0.07, 0.125, -0.006), (-0.07, 0.125, -0.006),
                      (-0.055, 0.218, 0.004), (0.055, 0.218, 0.004), (0.055, 0.218, -0.004), (-0.055, 0.218, -0.004)]),
               M @ T(0, 0, -F["bridge"]))
    bridge.done(p)

    strings = Piece("Fiddle_Strings", "strings")
    for i, (xb, xn) in enumerate(((-0.05, -0.024), (-0.017, -0.008), (0.017, 0.008), (0.05, 0.024))):
        pts = [(xb * 0.7, 0.155, -0.26), (xb, 0.222, -F["bridge"]), (xn, 0.188, -F["nut"]), (xn * 0.5, 0.15, -(F["nut"] + 0.05))]
        strings.add(_tube([tuple(M @ Vector(q)) for q in pts], 0.0075, segs=4), Matrix())
    strings.done(p)


def _bow_space():
    """Bow space -> the right shoulder's joint space, at rest (no clip)."""
    centre = Vector((0.5, -0.5, 0.0))  # the arm block's middle from the joint
    return T(*(centre + Vector(clips.BOW_GRIP))) @ _mat(clips.BOW_C0)


def build_bow(p):
    """The bow under its own joint (an empty at the frog) on the right arm."""
    joint = bpy.data.objects.new("BowJoint", None)
    bpy.context.scene.collection.objects.link(joint)
    joint.parent = p
    joint.matrix_basis = C4 @ _bow_space() @ C4.inverted()
    L = clips.BOW_LENGTH
    stick = Piece("Bow_Stick", "bowStick")
    n = 14
    for i in range(n):  # tapered, cambered toward the hair in the middle
        u0, u1 = i / n, (i + 1) / n
        z0, z1 = 0.1 - u0 * (L + 0.1), 0.1 - u1 * (L + 0.1)
        y = lambda u: 0.085 - 0.03 * math.sin(math.pi * min(1, u * 1.05))
        r = 0.032 - 0.014 * u0
        stick.add(_tube([(0, y(u0), z0), (0, y(u1), z1)], r, segs=8), Matrix())
    stick.add(_hexa([(-0.022, 0.0, -L + 0.06), (0.022, 0.0, -L + 0.06), (0.018, 0.0, -L - 0.02), (-0.018, 0.0, -L - 0.02),
                     (-0.022, 0.1, -L + 0.06), (0.022, 0.1, -L + 0.06), (0.018, 0.08, -L - 0.03), (-0.018, 0.08, -L - 0.03)]),
              Matrix())  # the tip head
    stick.done(joint)
    hair = Piece("Bow_Hair", "bowHair")
    hair.box((0.05, 0.01, L - 0.14), at=(0, 0.004, -(L - 0.14) / 2 - 0.06), bevel=0.0)
    hair.done(joint)
    frog = Piece("Bow_Frog", "ebony")
    frog.add(_hexa([(-0.03, -0.012, 0.07), (0.03, -0.012, 0.07), (0.03, -0.012, -0.1), (-0.03, -0.012, -0.1),
                    (-0.03, 0.07, 0.08), (0.03, 0.07, 0.08), (0.03, 0.07, -0.06), (-0.03, 0.07, -0.06)]), Matrix())
    frog.add(_rev([(0.0, 0.0), (0.03, 0.0), (0.03, 0.06), (0.0, 0.06)], 10, False), T(0, 0.085, 0.1) @ Rot(90, 0, 0))
    frog.done(joint)
    return joint


# ---------------------------------------------------------------- the second half's look
# The book's last dance (Blood Meridian, the closing scene): "huge and pale and
# hairless", "the lunar dome of his skull" bare under the lamps, dancing on
# light, nimble feet and fiddling at once. He is naked in the book; here
# (Roblox) he strips to the waist: the duster, the cape, the waistcoat, the
# shirt and the hat come off for the hall, the sash and the trousers stay.
OUTFIT_ONE = {"Torso_Duster", "Torso_Cape", "Torso_WornEdges", "Torso_Waistcoat", "Torso_Buttons",
              "Torso_WatchChain", "Torso_Shirt", "RightArm_Sleeve", "RightArm_Cuff", "RightArm_CuffEdge",
              "LeftArm_Sleeve", "LeftArm_Cuff", "LeftArm_CuffEdge", "Head_Hat", "Head_HatBand",
              "RightCoat_Side", "RightCoat_SideEdge", "RightCoat_Back", "RightCoat_Tail",
              "LeftCoat_Side", "LeftCoat_SideEdge", "LeftCoat_Back", "LeftCoat_Tail",
              "RightArm_Elbow", "RightArm_Forearm", "LeftArm_Elbow", "LeftArm_Forearm"}
OUTFIT_TWO = {"Torso_Bare", "RightArm_Bare", "LeftArm_Bare", "RightArm_BareElbow", "RightArm_BareForearm",
              "LeftArm_BareElbow", "LeftArm_BareForearm"}


def build_bare_torso(p):
    """A heavy, smooth, hairless torso over the R6 block: broad chest, rounded
    shoulders into the arms, a full belly (the book's "enormous infant")."""
    # Square like the head (a block with rounded corners, PE), the R6 block
    # hidden under it in the hall; a hard chest, a heavy middle.
    W = [(-1.0, 1.02), (-0.5, 1.04), (0.2, 1.06), (0.7, 1.07), (0.88, 1.04), (0.97, 0.92), (1.0, 0.7)]
    FR = [(-1.0, 0.54), (-0.4, 0.57), (0.1, 0.56), (0.5, 0.58), (0.86, 0.55), (1.0, 0.45)]
    BK = [(-1.0, 0.54), (0.0, 0.55), (0.6, 0.57), (0.9, 0.53), (1.0, 0.44)]
    PE = [(-1.0, 4.6), (0.6, 4.8), (0.9, 3.6), (1.0, 2.6)]
    ys = [-1.0 + i * 0.05 for i in range(41)]
    n = 48
    rings = []
    for y in ys:
        w, fr, bk, pe = _smooth(W, y), _smooth(FR, y), _smooth(BK, y), _smooth(PE, y)
        ring = []
        for k in range(n):
            a = -math.pi + 2 * math.pi * k / n
            c, s = math.cos(a), math.sin(a)
            x = w * math.copysign(abs(c) ** (2 / pe), c)
            depth = fr if s < 0 else bk
            z = depth * math.copysign(abs(s) ** (2 / pe), s)
            if z < 0:
                share = (-z / fr) ** 2
                # two flat slabs of chest with a firm lower edge, a groove between
                pec = sum(0.05 * math.exp(-((x - sx) / 0.36) ** 4 - ((y - 0.45) / 0.22) ** 4) for sx in (-0.45, 0.45))
                belly = 0.035 * math.exp(-(x / 0.6) ** 4 - ((y + 0.42) / 0.34) ** 2)
                z -= (pec + belly) * share
            ring.append((x, y, z))
        rings.append(ring)
    bare = Piece("Torso_Bare", "skin")
    bare.add(_layers(rings), Matrix())
    return bare.done(p)


def build_bare_arm(p, s, elbow):
    """The hall's bare arm, split at the elbow like the sleeve (the fist is
    build_arm's, in both looks)."""
    side = "Right" if s > 0 else "Left"
    cx, top = s * 0.5, 0.52
    Piece(f"{side}Arm_Bare", "skin").box((1.06, top - ELBOW_Y, 1.06), at=(cx, (top + ELBOW_Y) / 2, 0), bevel=0.22,
                                         segs=3).done(p)
    hinge(f"{side}Arm_BareElbow", "skin", (cx, ELBOW_Y, 0), 0.525, 1.04).done(p)
    onto(Piece(f"{side}Arm_BareForearm", "skin").box((1.06, 0.62, 1.06), at=(cx, ELBOW_Y - 0.16, 0), bevel=0.14,
                                                     segs=2).done(p), elbow)


def build_dummy(at):
    """A player-sized R6 stand-in (not scaled) for the size comparison."""
    root = empty("Dummy", None, at)
    for name, colour, size, c in (
            ("Dummy_Torso", "dummy", (2, 2, 1), (0, 3, 0)),
            ("Dummy_RArm", "dummy", (1, 2, 1), (1.5, 3, 0)),
            ("Dummy_LArm", "dummy", (1, 2, 1), (-1.5, 3, 0)),
            ("Dummy_RLeg", "dummyLegs", (1, 2, 1), (0.5, 1, 0)),
            ("Dummy_LLeg", "dummyLegs", (1, 2, 1), (-0.5, 1, 0))):
        Piece(name, colour).box(size, at=c, bevel=0.04).done(root)
    Piece("Dummy_Head", "dummy").rev(superellipse_profile(0.6, 1.2, 4, 4), at=(0, 4.6, 0), segs=32).done(root)
    hat = Piece("Dummy_Hat", "dummyHat")
    hat.rev([(0, 0), (1.0, 0), (1.06, 0.08), (0.95, 0.06), (0, 0.06)], at=(0, 5.0, 0), segs=32)
    hat.rev([(0, 0), (0.55, 0), (0.5, 0.45), (0, 0.38)], at=(0, 5.0, 0), segs=32)
    hat.done(root)
    return root


def build_judge(at=(0, 0, 0)):
    root = empty("Judge", None, at)
    root.matrix_basis = Matrix.Translation(B(at)) @ Matrix.Scale(SCALE, 4)
    torso = empty("TorsoJoint", root, (0, TORSO_Y, 0))
    j = {name: empty(name, torso, pt) for name, pt in JOINTS.items()}
    build_torso(torso)
    head = build_head(j["Neck"])
    j["Right Elbow"] = build_arm(j["Right Shoulder"], 1, ledger=True)
    j["Left Elbow"] = build_arm(j["Left Shoulder"], -1)
    j["Right Knee"] = build_leg(j["Right Hip"], 1, patch=True)
    j["Left Knee"] = build_leg(j["Left Hip"], -1)
    build_bare_torso(torso)
    build_bare_arm(j["Right Shoulder"], 1, j["Right Elbow"])
    build_bare_arm(j["Left Shoulder"], -1, j["Left Elbow"])
    for key in BEND_PART:
        REST_BEND[key] = j[key].matrix_basis.copy()
    j.update(build_coat(torso))
    for key in COAT_PART:
        REST_COAT[key] = j[key].matrix_basis.copy()
    build_fiddle(j["Left Shoulder"])
    j["Bow"] = build_bow(j["Right Shoulder"])
    # The fiddle and the bow ride the forearms, so they stay in his fists when
    # his elbows bend (in the hall he carries them while he walks, runs and leaps).
    for o in list(j["Left Shoulder"].children):
        if o.name.startswith("Fiddle_"):
            onto(o, j["Left Elbow"])
    onto(j["Bow"], j["Right Elbow"])
    show_outfit(1, props=False)
    return root, j, head


def show_outfit(phase, props):
    """Renders only: the first half's clothes or the second half's bare look,
    with or without the fiddle and the bow."""
    for o in bpy.context.scene.objects:
        if o.type != "MESH":
            continue
        if o.name in OUTFIT_ONE:
            o.hide_render = phase != 1
        elif o.name in OUTFIT_TWO:
            o.hide_render = phase != 2
        elif o.name.startswith(("Fiddle_", "Bow_")):
            o.hide_render = not props
        elif o.name.startswith("Ledger"):
            o.hide_render = phase != 1
        elif o.name == "Torso":
            o.hide_render = phase != 1  # the game hides the R6 blocks under the bare look too
        elif o.name in ("Right Arm", "Left Arm"):
            o.hide_render = True  # the fists are the hands now


def pose_like(j, pose, bow=None):
    """Renders only: a judge_clips pose (its own angle convention) on the
    joints, the bow joint turned by `bow` (a Transform) if given."""
    solved = clips.solve(pose)
    torso = bpy.data.objects["TorsoJoint"]
    conj = lambda R: C4 @ Matrix(R).to_4x4() @ C4.inverted()
    R, d = solved["Torso"]
    torso.matrix_basis = Matrix.Translation(B((d[0], TORSO_Y + d[1], d[2]))) @ conj(R)
    for name, joint in clips.JOINT_OF.items():
        j[joint].matrix_basis = Matrix.Translation(B(JOINTS[joint])) @ conj(solved[name][0])
    for key in BEND_PART:
        j[key].matrix_basis = REST_BEND[key] @ conj(clips.bend(key, pose))
    for key in COAT_PART:
        j[key].matrix_basis = REST_COAT[key]
    rest = C4 @ _bow_space() @ C4.inverted()
    j["Bow"].matrix_basis = rest @ (conj(bow) if bow is not None else Matrix())


REST_BEND = {}  # each elbow's and knee's empty at rest (build_judge)

POSES = {
    "rest": {},
    "hero": {"Neck": (-4, -10, 3), "Right Shoulder": (6, 0, 2), "Left Shoulder": (-4, 0, -4),
             "Right Hip": (-3, 0, 0), "Left Hip": (4, 0, 0)},
}


def apply_pose(j, name):
    for joint, pt in JOINTS.items():
        pose(j[joint], pt, POSES[name].get(joint, (0, 0, 0)))
    for key in BEND_PART:
        j[key].matrix_basis = REST_BEND[key]
    for key in COAT_PART:
        j[key].matrix_basis = REST_COAT[key]


# ---------------------------------------------------------------- scene and renders
EXPOSURE = float(os.environ.get("JUDGE_EXPOSURE", "1.2"))


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.render.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.exposure = EXPOSURE
    sc.display.render_aa = "16"
    sh = sc.display.shading
    sh.light = "STUDIO"
    sh.color_type = "TEXTURE"
    sh.show_shadows = True
    sh.shadow_intensity = 0.35
    sh.show_cavity = True
    sh.cavity_type = "SCREEN"
    sh.curvature_ridge_factor = 0.6
    sh.curvature_valley_factor = 1.0
    sh.show_specular_highlight = False
    sh.show_object_outline = True
    sh.object_outline_color = (0.06, 0.05, 0.045)
    sc.display.light_direction = Vector((0.45, -0.55, 0.7)).normalized()
    world = bpy.data.worlds.new("Sky")
    k = 2 ** -EXPOSURE
    world.color = tuple(((c / 255 + 0.055) / 1.055) ** 2.4 * k for c in (226, 219, 204))
    sc.world = world
    return sc


def ground(size=300):
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=size)
    PAL["ground"] = (255, 236, 196)  # seen at a low angle, the studio light darkens it to sand
    return _link("Ground", bm, colour="ground")


def camera(name, loc, look, lens=50, ortho=None):
    cd = bpy.data.cameras.new(name)
    cd.clip_end = 1000
    if ortho:
        cd.type = "ORTHO"
        cd.ortho_scale = ortho
    else:
        cd.lens = lens
    c = bpy.data.objects.new(name, cd)
    bpy.context.scene.collection.objects.link(c)
    c.location = B(loc)
    c.rotation_mode = "QUATERNION"
    c.rotation_quaternion = (B(look) - B(loc)).to_track_quat("-Z", "Y")
    return c


def render(out, name, cam, res):
    sc = bpy.context.scene
    sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.filepath = os.path.join(out, f"judge_{name}.png")
    bpy.ops.render.render(write_still=True)
    print("rendered", sc.render.filepath)


def triangles(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


# ---------------------------------------------------------------- export for the game
# The game builds him on a real R6 rig, so the stand-in body boxes stay out.
# The ledger is a prop the fight shows only while he uses it.
STAND_INS = {"Torso", "Right Arm", "Left Arm", "Right Leg", "Left Leg", "Ledger", "Ledger_Pages"}
PART_OF = {"TorsoJoint": "Torso", "Neck": "Head", "Right Shoulder": "Right Arm", "Left Shoulder": "Left Arm",
           "Right Hip": "Right Leg", "Left Hip": "Left Leg", "BowJoint": "JudgeRightForearm", **BEND_PART,
           **COAT_PART}
PART_AT = {"Torso": (0, 3, 0), "Head": (0, 4.5, 0), "Right Arm": (1.5, 3, 0), "Left Arm": (-1.5, 3, 0),
           "Right Leg": (0.5, 1, 0), "Left Leg": (-0.5, 1, 0)}  # R6 part middles at rest, root on the ground
# (the forearm and shin parts are centred on their elbow or knee: export adds them from the empties)
LUAU = os.path.normpath(os.path.join(HERE, "..", "..", "src", "ReplicatedStorage", "Shared", "Tables",
                                     "JudgeMesh.luau"))


def export(root, out):
    """judge.glb (every piece, plain, no materials: the game colours them and
    swaps the face by TextureID) and Shared/Tables/JudgeMesh.luau (each
    piece's R6 part, its box middle from that part's middle, its size and
    colour, all at R6 size)."""
    root.matrix_basis = Matrix()
    bpy.context.view_layer.update()
    joints = []  # (part, from, c0, extra fields); a part always after the part it hangs from
    for key, part in BEND_PART.items():
        at = C3 @ bpy.data.objects[key].matrix_world.translation
        PART_AT[part] = tuple(round(at[i], 4) for i in range(3))
        limb = clips.BENDS[key][1]
        joints.append((part, limb, [PART_AT[part][i] - PART_AT[limb][i] for i in range(3)], ""))
    for side, s in (("Right", 1), ("Left", -1)):
        for kind in COAT_KINDS:
            key = f"{side} Coat {kind}"
            part = COAT_PART[key]
            at = C3 @ bpy.data.objects[key].matrix_world.translation
            PART_AT[part] = tuple(round(at[i], 4) for i in range(3))
            parent = "Torso" if kind != "Tail" else COAT_PART[f"{side} Coat Back"]
            length = (COAT_MID if kind == "Tail" else COAT_TOP) - COAT_HEM  # from this joint to the hem
            joints.append((part, parent, [PART_AT[part][i] - PART_AT[parent][i] for i in range(3)],
                           f', coat = "{kind.lower()}", side = {s}, length = {length:.4f}'))
    rows, objs = [], []
    for o in sorted(bpy.context.scene.objects, key=lambda o: o.name):
        if o.type != "MESH" or o.name in STAND_INS or o.parent is None or o.parent.name not in PART_OF:
            continue
        part = PART_OF[o.parent.name]
        pts = [C3 @ (o.matrix_world @ v.co) for v in o.data.vertices]  # back to Roblox axes
        lo = [min(p[i] for p in pts) for i in range(3)]
        hi = [max(p[i] for p in pts) for i in range(3)]
        mid = [(lo[i] + hi[i]) / 2 - PART_AT[part][i] for i in range(3)]
        size = [hi[i] - lo[i] for i in range(3)]
        mat = o.data.materials[0].name if o.data.materials else ""
        texture = "face" if o.name == "Head" else ("ears" if o.name.startswith("Head_Ear") else None)
        colour = PAL["skin"] if texture else PAL.get(mat, PAL["skin"])
        prop = "Fiddle" if o.name.startswith("Fiddle_") else ("Bow" if o.name.startswith("Bow_") else None)
        outfit = 1 if o.name in OUTFIT_ONE else (2 if o.name in OUTFIT_TWO else None)
        rows.append((o.data.name, part, mid, size, colour, texture, triangles(o), prop, outfit))
        o.data.materials.clear()
        objs.append(o)
    lk.export_glb(os.path.join(out, "judge.glb"), objs)
    f3 = lambda v: ", ".join(f"{x:.4f}" for x in v)
    lines = [
        "--!strict",
        "--[[",
        "\tJudgeMesh: where each of the Judge's Blender pieces (MonsterArt.judge) sits",
        "\ton his R6 body. GENERATED by tools/monsters/judge.py (\"export\"): do not",
        "\tedit by hand. R6 size (the game scales the dressed rig by Judge.SCALE).",
        "",
        "\tpart     the R6 body part it is welded to",
        "\tcframe   its box middle from that part's middle (Roblox centres a",
        "\t         MeshPart on its box)",
        "\tsize     its box",
        "\tcolor    Part.Color (sRGB 0-255)",
        "\ttexture  \"face\": the head (TextureID = one of JudgeArt.faces);",
        "\t         \"ears\": JudgeArt.ears",
        "\tprop     \"Fiddle\" or \"Bow\": shown only while he has it out",
        "\toutfit   1: the first half's clothes only; 2: the hall's bare look only",
        "",
        "\tbow      the bow's joint: a Motor6D from JudgeRightForearm to `piece`",
        "\t         (renamed JudgeBow, so the clips' pose of that name turns it),",
        "\t         C0 = `c0`; the other Bow pieces are welded to it",
        "\tjoints   his elbows and knees, and his coat's tails: an invisible part",
        "\t         named `part`, centred on the joint, on a Motor6D from the part",
        "\t         `from` (C0 = `c0`, C1 = identity), listed after its `from`; the",
        "\t         clips pose the bends by name, JudgeRenderer swings the coat, and",
        "\t         the pieces whose `part` it is are welded to it",
        "]]",
        "",
        "export type Piece = {",
        "\tpart: string,",
        "\tcframe: CFrame,",
        "\tsize: Vector3,",
        "\tcolor: { number },",
        "\ttexture: string?,",
        "\tprop: string?,",
        "\toutfit: number?,",
        "}",
        "",
        "local JudgeMesh = {}",
        "",
        "JudgeMesh.pieces = {",
    ]
    for name, part, mid, size, colour, texture, tris, prop, outfit in rows:
        tex = f', texture = "{texture}"' if texture else ""
        tex += f', prop = "{prop}"' if prop else ""
        tex += f", outfit = {outfit}" if outfit else ""
        lines.append(f'\t["{name}"] = {{ part = "{part}", cframe = CFrame.new({f3(mid)}), '
                     f'size = Vector3.new({f3(size)}), color = {{ {", ".join(str(int(c)) for c in colour)} }}{tex} }}, '
                     f'-- {tris} tris')
    R = clips.BOW_C0
    # BOW_GRIP is from the arm block's middle; the bow's joint is on the forearm part (the elbow).
    g = [clips.BOW_GRIP[i] - (PART_AT["JudgeRightForearm"][i] - PART_AT["Right Arm"][i]) for i in range(3)]
    rot = ", ".join(f"{R[i][j]:.4f}" for i in range(3) for j in range(3))
    lines += ["} :: { [string]: Piece }", "",
              "-- The frog in his right hand (from the right forearm part's middle, the elbow)",
              "-- and the bow's turn there with no clip playing: straight on down the arm.",
              f'JudgeMesh.bow = {{ piece = "Bow_Stick", c0 = CFrame.new({g[0]:.4f}, {g[1]:.4f}, {g[2]:.4f}, {rot}) }}',
              "",
              "-- Elbows and knees: each bend's part, its R6 limb, and the bend from that limb's middle.",
              "-- The coat's tails: `coat` (side, back or tail), `side` (1 his right, -1 his left), and",
              "-- `length` (R6 size, from the joint to the hem); the game swings them, no clip does.",
              "JudgeMesh.joints = {"]
    for part, limb, c0, extra in joints:
        lines.append(f'\t{{ part = "{part}", from = "{limb}", c0 = CFrame.new({f3(c0)}){extra} }},')
    lines += ["} :: { { part: string, from: string, c0: CFrame, coat: string?, side: number?, length: number? } }",
              "", "return JudgeMesh", ""]
    with open(LUAU, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(lines))
    print(f"wrote {LUAU}: {len(rows)} pieces")


def render_poses(path, j, head, out):
    """One picture per clip's key pose (tools/animations/judge_clips.py writes
    the json: torso-space rotations in Roblox axes, rows)."""
    with open(path, encoding="utf-8") as fh:
        entries = json.load(fh)
    for o in bpy.context.scene.objects:
        if o.name.startswith("Ledger"):
            o.hide_render = True
    torso = bpy.data.objects["TorsoJoint"]
    conj = lambda R: C4 @ Matrix(R).to_4x4() @ C4.inverted()
    top = (TORSO_Y + 1 + 1.16 + 0.515) * SCALE
    cam = camera("CamPose", (16, top * 0.55, -26), (0, top * 0.42, 0), lens=40)
    side = camera("CamSide", (34, top * 0.42, -1.5), (0, top * 0.42, -1.5), lens=45)  # his right side, level
    set_expression(head, "grin")
    for e in entries:
        pose = e["pose"]
        d = pose["root"]["d"]
        torso.matrix_basis = Matrix.Translation(B((d[0], TORSO_Y + d[1], d[2]))) @ conj(pose["root"]["R"])
        for joint, pt in JOINTS.items():
            j[joint].matrix_basis = Matrix.Translation(B(pt)) @ conj(pose[joint])
        for key in BEND_PART:  # older pose files have no bends: straight
            j[key].matrix_basis = REST_BEND[key] @ (conj(pose[key]) if key in pose else Matrix())
        coat = e.get("coat", {})  # the coat as the game would swing it (judge_clips coat_preview)
        for key in COAT_PART:
            j[key].matrix_basis = REST_COAT[key] @ (conj(coat[key]) if key in coat else Matrix())
        render(out, f"pose_{e['name']}", cam, (420, 520))
        if e.get("side"):
            render(out, f"side_{e['name']}", side, (420, 520))


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = argv[0] if argv else os.path.join(HERE, "out", "judge")
    os.makedirs(out, exist_ok=True)
    only = None
    for a in argv:
        if a.startswith("only="):
            only = set(a[5:].split(","))

    reset_scene()
    ground()
    root, j, head = build_judge()
    if "export" in argv:
        export(root, out)
        return
    for a in argv:
        if a.startswith("poses="):
            render_poses(a[6:], j, head, out)
            return
    dummy = build_dummy((-9.5, 0, -1.5))

    groups = {}
    for o in bpy.context.scene.objects:
        if o.type == "MESH" and not o.name.startswith(("Dummy", "Ground")):
            groups.setdefault(o.parent.name if o.parent else "-", []).append(o)
    total = 0
    for k, v in sorted(groups.items()):
        n = sum(triangles(o) for o in v)
        total += n
        print(f"{k}: {n} tris in {len(v)} pieces ({', '.join(o.name for o in v)})")
    print("total", total)

    if "render" not in argv:
        return
    want = lambda n: only is None or n in only
    top = (TORSO_Y + 1 + 1.16 + 0.515) * SCALE  # hat top
    mid = top * 0.5
    headY = (TORSO_Y + 1) * SCALE  # base of the head

    def show_dummy(v):
        for o in [dummy] + list(dummy.children):
            o.hide_render = not v

    apply_pose(j, "rest")
    show_dummy(False)
    sheet = top * 1.08
    if want("front"):
        render(out, "front", camera("CamFront", (0, mid + 4, -90), (0, mid, 0), ortho=sheet), (900, 1150))
    if want("side"):
        render(out, "side", camera("CamSide", (90, mid + 4, 0), (0, mid, 0), ortho=sheet), (900, 1150))
    if want("back"):
        render(out, "back", camera("CamBack", (0, mid + 4, 90), (0, mid, 0), ortho=sheet), (900, 1150))
    hc = headY + 0.66 * SCALE
    for expr in face.EXPRESSIONS:
        if want(f"face_{expr}"):
            set_expression(head, expr)
            render(out, f"face_{expr}", camera(f"CamFace_{expr}", (1.8, hc + 0.5, -9.6), (0, hc - 0.05, 0), lens=60),
                   (1000, 1000))
    set_expression(head, "calm")
    if want("profile"):
        render(out, "profile", camera("CamProfile", (9.6, hc + 0.3, -0.6), (0, hc - 0.05, -0.3), lens=60), (1000, 1000))
    if want("ears"):
        render(out, "ears", camera("CamEars", (7.4, hc + 0.9, -6.6), (0.3, hc - 0.1, 0), lens=60), (1000, 1000))
    if want("back34"):
        render(out, "back34", camera("CamBack34", (-7.0, hc + 1.2, 6.8), (-0.3, hc - 0.1, 0), lens=60), (1000, 1000))
    if want("feet"):
        render(out, "feet", camera("CamFeet", (5.2, 2.6, -8.2), (0.2, 0.5, -0.9), lens=55), (1000, 1000))
    if want("feet_side"):
        render(out, "feet_side", camera("CamFeetSide", (9.0, 0.9, -1.0), (0, 0.5, -0.9), lens=55), (1000, 1000))
    show_dummy(True)
    if want("scale"):
        render(out, "scale", camera("CamScale", (-3.4, mid + 3, -90), (-3.4, mid, 0), ortho=top * 1.12 * 1400 / 1100),
               (1400, 1100))
    if want("hero"):
        apply_pose(j, "hero")
        set_expression(head, "grin")
        render(out, "hero", camera("CamHero", (11, 2.8, -17.5), (-2.4, top * 0.5, 0), lens=28), (1200, 1120))
        set_expression(head, "calm")
    show_dummy(False)
    if want("phase2"):
        apply_pose(j, "rest")
        show_outfit(2, props=False)
        render(out, "phase2", camera("CamPhase2", (0, mid + 4, -90), (0, mid, 0), ortho=sheet), (900, 1150))
        render(out, "phase2_side", camera("CamPhase2S", (60, mid + 10, -60), (0, mid, 0), ortho=sheet), (900, 1150))
    # The bare head up close (the hall look): its shape with nothing on it.
    for name, at, size in (("bald_front", (0, 0.4, -9.5), 1), ("bald_34", (6.2, 1.2, -7.2), 1),
                           ("bald_side", (9.5, 0.4, 0), 1), ("bald_back34", (6.5, 1.6, 6.8), 1)):
        if want(name) or want("bald"):
            apply_pose(j, "rest")
            show_outfit(2, props=False)
            look = (0, hc - 0.1, 0)
            render(out, name, camera(f"Cam{name}", (at[0], look[1] + at[1], at[2]), look, lens=55), (900, 900))
    # The fiddling, at a few points of the stroke: the bow must cross the strings in each.
    chest = (TORSO_Y + 0.8) * SCALE
    for i in (0, 3, 5):
        name = f"fiddle_{i}"
        if want(name) or want("fiddle"):
            show_outfit(2, props=True)
            key = clips.FIDDLE_KEYS[i][1]
            pose_like(j, key, key["bow"])
            set_expression(head, "grin")
            render(out, name, camera(f"Cam{name}", (-3, chest + 6, -26), (-1.2, chest + 0.6, -2), lens=45), (900, 900))
            render(out, name + "_top", camera(f"Cam{name}T", (4, chest + 22, -14), (-1.2, chest + 1, -2), lens=45),
                   (900, 900))
            set_expression(head, "calm")
    if want("point"):
        show_outfit(2, props=True)
        pose_like(j, clips.FIDDLE_POINT, clips.I3)
        render(out, "point", camera("CamPoint", (14, chest + 4, -24), (0, chest, -2), lens=35), (900, 900))
    apply_pose(j, "rest")
    show_outfit(1, props=False)


main()
