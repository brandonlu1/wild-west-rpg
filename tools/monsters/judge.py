"""The Judge: a giant R6-style boss (user, 2026-12-02: "lets build him with
R6 roblox model as the theme. he would be big, almost like a giant, and would
have a custom model made in blender").

Inspired by the judge of Blood Meridian, under our own name: a hairless, pale
giant with a small serene face, a linen frock coat (the suit made in one
afternoon, Ch. 13), a wide black hat, small hands and small feet, a rifle
with German-silver mounts slung on his back (Ch. 10) and his ledger in a coat
pocket (Ch. 11 and 13).

R6 theme: six blocks (Head, Torso, Left/Right Arm, Left/Right Leg) that turn
at the real R6 joint points (Neck, shoulders, hips; Roblox's R6 Motor6D C0 /
C1), so R6 animations and code-posed moves fit him. Each block is a group of
solid-colour pieces (the game would set Part.Color, like the scorpion).
Built at R6 size (5 studs to the crown) and drawn SCALE times bigger.

Authored in ROBLOX axes (x right, y up, -z ahead, studs); Blender gets
(-x, z, y). A character faces -z, so his RIGHT is +x.

Run (Blender 5.2, headless):
  blender --background --factory-startup --python tools/monsters/judge.py -- <outdir> [render] [only=front,hero,...]
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

SCALE = 2.2  # drawn this many times an R6 body: 11.6 studs to the crown, 12.4 to the hat top (a player is ~5.2)

# ---------------------------------------------------------------- axes and colours
C3 = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0)))  # Roblox (x, y, z) -> Blender (-x, z, y)
C4 = C3.to_4x4()


def B(p):
    return C3 @ Vector(p)


def _lin(c):
    c = c / 255
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def col(rgb):
    """sRGB 0-255 (what the game's Part.Color would be) -> Workbench linear."""
    return (_lin(rgb[0]), _lin(rgb[1]), _lin(rgb[2]), 1)


PAL = {
    "skin": (240, 233, 226),     # very pale; he "shone like the moon"
    "coat": (206, 190, 154),     # linen
    "trim": (184, 166, 128),     # lapels, cuffs, seams, pocket
    "vest": (72, 58, 50),
    "shirt": (246, 244, 237),
    "tie": (30, 27, 27),
    "brass": (196, 158, 78),
    "trousers": (164, 146, 112),
    "boot": (34, 29, 27),
    "hat": (40, 37, 36),
    "band": (88, 66, 49),
    "leather": (98, 61, 37),
    "page": (232, 221, 194),
    "wood": (118, 70, 37),
    "steel": (62, 64, 70),
    "silver": (205, 207, 212),   # German silver
    "eye": (22, 20, 22),
    "glint": (255, 255, 255),
    # scale stand-in (a player)
    "dummy": (150, 150, 156),
    "dummyLegs": (96, 98, 106),
    "dummyHat": (122, 82, 50),
}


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
    """Revolve a (radius, y) profile about the y axis. r = 0 points close the
    ends; closed=True joins the last ring back to the first (bands)."""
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


def ellipse(rx, ry, n=16):
    return [(rx * math.cos(2 * math.pi * k / n), ry * math.sin(2 * math.pi * k / n)) for k in range(n)]


def superellipse_profile(R, H, n_top, n_bot, steps=16):
    """(r, y) from the bottom pole to the top pole of a rounded cylinder
    (the R6 head shape), centred on y = 0."""
    pts = []
    for i in range(steps + 1):
        th = -math.pi / 2 + math.pi * i / steps
        c, s = math.cos(th), math.sin(th)
        n = n_top if s > 0 else n_bot
        pts.append((R * abs(c) ** (2 / n), (H / 2) * math.copysign(abs(s) ** (2 / n), s)))
    return pts


class Piece:
    """One solid-colour mesh (several primitives), built in its parent
    joint's space in Roblox axes."""

    def __init__(self, name, colour):
        self.name = name
        self.colour = colour
        self.bm = bmesh.new()
        self.smooth = False

    def add(self, t, M):
        bmesh.ops.transform(t, matrix=M, verts=t.verts)
        me = bpy.data.meshes.new("_tmp")
        t.to_mesh(me)
        t.free()
        self.bm.from_mesh(me)
        bpy.data.meshes.remove(me)
        return self

    def box(self, size, at=(0, 0, 0), rot=(0, 0, 0), bevel=0.05, segs=2):
        return self.add(_box(size, bevel, segs), T(*at) @ Rot(*rot))

    def rev(self, prof, at=(0, 0, 0), rot=(0, 0, 0), segs=32, closed=False, scale=(1, 1, 1)):
        self.smooth = True
        return self.add(_rev(prof, segs, closed), T(*at) @ Rot(*rot) @ Matrix.Diagonal((*scale, 1)))

    def slab(self, pts, thick, at=(0, 0, 0), rot=(0, 0, 0)):
        return self.add(_slab(pts, thick), T(*at) @ Rot(*rot))

    def tube(self, pts, r, segs=6):
        return self.add(_tube(pts, r, segs), Matrix())

    def done(self, parent):
        b = self.bm
        bmesh.ops.transform(b, matrix=C4, verts=b.verts)
        bmesh.ops.remove_doubles(b, verts=b.verts, dist=1e-5)
        bmesh.ops.recalc_face_normals(b, faces=b.faces)
        me = bpy.data.meshes.new(self.name)  # the glTF importer names the MeshPart after the mesh
        b.to_mesh(me)
        b.free()
        for p in me.polygons:
            p.use_smooth = True
        try:
            me.set_sharp_from_angle(angle=math.radians(40 if self.smooth else 30))
        except Exception:
            pass
        obj = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(obj)
        obj.parent = parent
        obj.color = col(PAL[self.colour])
        return obj


def empty(name, parent=None, at=(0, 0, 0)):
    e = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(e)
    e.parent = parent
    e.matrix_basis = Matrix.Translation(B(at))
    return e


def pose(e, at, rot=(0, 0, 0)):
    """Joint at `at` (parent space), turned by Euler `rot` degrees, Roblox axes."""
    e.matrix_basis = Matrix.Translation(B(at)) @ (C4 @ Rot(*rot) @ C4.inverted())


# ---------------------------------------------------------------- R6 joints (torso space, scale 1)
JOINTS = {  # Roblox R6 Motor6D C0 points on the Torso
    "Neck": (0, 1, 0),
    "Right Shoulder": (1, 0.5, 0),
    "Left Shoulder": (-1, 0.5, 0),
    "Right Hip": (1, -1, 0),
    "Left Hip": (-1, -1, 0),
}
TORSO_Y = 3.0  # torso centre above the ground at scale 1 (legs are 2 tall)

COAT_D = 1.1  # coat depth (the torso block is 1 deep; the coat sits round it)
FRONT = -COAT_D / 2

SLING = ((-0.8, 1.0), (0.95, -0.92))  # rifle sling: left shoulder to right hip (torso x, y)

HEAD_R, HEAD_H = 0.66, 1.28  # bigger than an R6 head (1.2): a great bald egg
HEAD_NT, HEAD_NB = 2.7, 4.2  # dome on top, straighter sides below
HEAD_ZS = 0.96  # a little shallower than wide


def head_radius(y):
    """Head radius at height y above the neck."""
    h = (y - HEAD_H / 2) / (HEAD_H / 2)
    n = HEAD_NT if h > 0 else HEAD_NB
    return HEAD_R * max(0.0, 1 - abs(h) ** n) ** (1 / n)


def on_face(x, y, lift=0.004):
    """Point on the front of the head and the yaw that faces its surface."""
    r = head_radius(y)
    z = -math.sqrt(max(r * r - x * x, 1e-6)) * HEAD_ZS - lift
    return (x, y, z), -math.degrees(math.asin(max(-1, min(1, x / r))))


def build_torso(p):
    coat = Piece("Torso_Coat", "coat")
    coat.box((2.04, 2.0, COAT_D), bevel=0.13, segs=3)
    coat.box((1.0, 0.14, 0.14), at=(0, 1.04, 0.38), bevel=0.05)  # low collar behind the neck
    coat.done(p)

    vest = Piece("Torso_Vest", "vest")
    vest.slab([(-0.44, 0.99), (0.44, 0.99), (0.21, -0.27), (-0.21, -0.27)], 0.04, at=(0, 0, FRONT - 0.012))
    vest.done(p)

    shirt = Piece("Torso_Shirt", "shirt")
    shirt.slab([(-0.22, 0.99), (0.22, 0.99), (0.0, 0.5)], 0.04, at=(0, 0, FRONT - 0.025))
    for s in (1, -1):  # collar wings
        shirt.slab([(0, 0.0), (s * 0.2, 0.02), (s * 0.13, -0.12)], 0.04, at=(s * 0.02, 0.98, FRONT - 0.04))
    shirt.done(p)

    trim = Piece("Torso_Trim", "trim")
    for s in (1, -1):  # notched lapels over the vest's edges
        trim.slab([(s * 0.42, 0.99), (s * 0.7, 0.95), (s * 0.6, 0.78), (s * 0.66, 0.72),
                   (s * 0.29, -0.13), (s * 0.2, -0.27)], 0.04, at=(0, 0, FRONT - 0.035))
        trim.box((0.46, 0.1, 0.05), at=(s * 0.62, -0.5, FRONT - 0.03), bevel=0.02)  # pocket flaps
    trim.box((0.035, 0.72, 0.03), at=(0, -0.63, FRONT - 0.01), bevel=0.0)  # closure seam below the vest
    trim.box((0.035, 0.7, 0.03), at=(0, -0.62, -FRONT + 0.01), bevel=0.0)  # back vent
    trim.done(p)

    tie = Piece("Torso_Tie", "tie")
    tie.box((0.07, 0.07, 0.05), at=(0, 0.9, FRONT - 0.055), bevel=0.015)  # knot
    for s in (1, -1):
        tie.slab([(0, 0.035), (s * 0.13, 0.07), (s * 0.13, -0.07), (0, -0.035)], 0.04, at=(0, 0.9, FRONT - 0.055))
        tie.box((0.03, 0.36, 0.025), at=(s * 0.04, 0.7, FRONT - 0.05), rot=(0, 0, s * 6), bevel=0.0)
    tie.done(p)

    brass = Piece("Torso_Buttons", "brass")
    disc = [(0, 0), (0.045, 0), (0.045, 0.03), (0, 0.035)]
    for y in (0.36, 0.17, -0.02):
        brass.rev(disc, at=(0, y, FRONT - 0.03), rot=(-90, 0, 0), segs=12)
    for s in (1, -1):
        brass.rev(disc, at=(s * 0.15, -0.42, FRONT - 0.005), rot=(-90, 0, 0), segs=12)
        brass.rev(disc, at=(s * 0.2, -0.3, -FRONT + 0.005), rot=(90, 0, 0), segs=12)  # back waist buttons
    # watch chain from the middle button to the left pocket
    brass.tube([(0, 0.17, FRONT - 0.04), (-0.08, 0.1, FRONT - 0.04), (-0.17, 0.08, FRONT - 0.04),
                (-0.26, 0.11, FRONT - 0.04)], 0.014)
    brass.done(p)

    # the ledger, standing in the left coat pocket
    book = Piece("Torso_Ledger", "leather")
    book.box((0.36, 0.5, 0.12), at=(-0.62, -0.33, FRONT - 0.07), rot=(0, 0, 8), bevel=0.02)
    book.done(p)
    page = Piece("Torso_LedgerPages", "page")
    page.box((0.31, 0.02, 0.095), at=(-0.6, -0.075, FRONT - 0.07), rot=(0, 0, 8), bevel=0.0)
    page.done(p)
    pocket = Piece("Torso_Pocket", "coat")
    pocket.box((0.5, 0.36, 0.05), at=(-0.62, -0.72, FRONT - 0.13), bevel=0.02)
    pocket.done(p)

    # rifle sling: left shoulder to right hip, front and back
    sling = Piece("Torso_Sling", "leather")
    for z in (FRONT - 0.09, -FRONT + 0.03):
        a, b = Vector(SLING[0]), Vector(SLING[1])
        d = b - a
        sling.box((d.length, 0.15, 0.04), at=((a.x + b.x) / 2, (a.y + b.y) / 2, z),
                  rot=(0, 0, math.degrees(math.atan2(d.y, d.x))), bevel=0.0)
    sling.box((0.15, 0.04, COAT_D + 0.12), at=(-0.8, 1.005, -0.03), bevel=0.0)
    sling.done(p)
    buckle = Piece("Torso_Buckle", "brass")
    buckle.box((0.2, 0.2, 0.05), at=(-0.27, 0.42, FRONT - 0.115), rot=(0, 0, -47.4), bevel=0.02)
    buckle.done(p)


def build_head(p):
    head = Piece("Head_Skin", "skin")
    head.rev(superellipse_profile(HEAD_R, HEAD_H, HEAD_NT, HEAD_NB, steps=20), at=(0, HEAD_H / 2, 0),
             segs=40, scale=(1, 1, HEAD_ZS))
    head.done(p)

    eye = Piece("Head_Eyes", "eye")
    for s in (1, -1):  # small eyes, no brows, no lashes
        at, yaw = on_face(s * 0.22, 0.72, 0.0)
        eye.slab(ellipse(0.042, 0.066), 0.03, at=at, rot=(0, yaw, 0))
    # a small closed smile, corners turned up
    n = 13
    for i in range(n):
        u = -1 + 2 * i / (n - 1)
        x = u * 0.15
        y = 0.43 + 0.028 * u * u
        at, yaw = on_face(x, y, 0.0)
        eye.box((0.032, 0.016, 0.03), at=at, rot=(0, yaw, math.degrees(math.atan(0.056 * u / 0.15))), bevel=0.0)
    eye.done(p)


    hat = Piece("Head_Hat", "hat")
    y0 = 1.02
    hat.rev([(0, 0), (1.24, 0), (1.33, 0.07), (1.34, 0.1), (1.26, 0.08), (0.7, 0.06), (0, 0.06)], at=(0, y0, 0), segs=48)
    hat.rev([(0, 0.03), (0.69, 0.03), (0.68, 0.4), (0.655, 0.55), (0.6, 0.6), (0.3, 0.61), (0, 0.6)], at=(0, y0, 0), segs=40)
    hat.done(p)
    band = Piece("Head_HatBand", "band")
    band.rev([(0.68, 0.06), (0.705, 0.06), (0.698, 0.19), (0.673, 0.19)], at=(0, y0, 0), segs=40, closed=True)
    band.done(p)


def build_arm(p, s):
    """s = 1 right arm, -1 left. Joint at the arm's inner top edge (R6):
    the arm runs x 0..s, y 0.5..-1.5."""
    side = "Right" if s > 0 else "Left"
    cx = s * 0.5
    sleeve = Piece(f"{side}Arm_Sleeve", "coat")
    sleeve.box((1.0, 1.42, 1.0), at=(cx, -0.21, 0), bevel=0.12, segs=3)
    sleeve.done(p)
    cuff = Piece(f"{side}Arm_Cuff", "trim")
    cuff.box((1.05, 0.17, 1.05), at=(cx, -0.85, 0), bevel=0.05)
    cuff.done(p)
    shirt = Piece(f"{side}Arm_ShirtCuff", "shirt")
    shirt.box((0.84, 0.11, 0.84), at=(cx, -0.98, 0), bevel=0.03)
    shirt.done(p)
    hand = Piece(f"{side}Arm_Hand", "skin")  # small hands
    hand.box((0.6, 0.46, 0.64), at=(cx, -1.27, 0.02), bevel=0.13, segs=3)
    hand.box((0.15, 0.27, 0.17), at=(cx - s * 0.24, -1.2, -0.26), rot=(0, 0, s * 12), bevel=0.06)  # thumb
    hand.done(p)


def build_leg(p, s):
    """s = 1 right leg, -1 left. Joint at the leg's outer top edge (R6):
    the leg runs x 0..-s, y 0..-2."""
    side = "Right" if s > 0 else "Left"
    cx = -s * 0.5
    legs = Piece(f"{side}Leg_Trousers", "trousers")
    legs.box((0.97, 1.7, 0.97), at=(cx, -0.85, 0), bevel=0.06)
    legs.box((0.99, 0.1, 0.99), at=(cx, -1.6, 0), bevel=0.03)  # hem over the boot
    legs.done(p)
    skirt = Piece(f"{side}Leg_CoatSkirt", "coat")  # the frock coat to the knee
    skirt.box((1.06, 1.06, 1.1), at=(cx, -0.5, 0), bevel=0.06)
    skirt.done(p)
    hem = Piece(f"{side}Leg_SkirtHem", "trim")
    hem.box((1.08, 0.07, 1.12), at=(cx, -1.0, 0), bevel=0.02)
    hem.done(p)
    boot = Piece(f"{side}Leg_Boot", "boot")  # small feet
    boot.box((0.66, 0.3, 0.66), at=(cx, -1.68, 0.02), bevel=0.05)  # shaft under the hem
    boot.box((0.72, 0.3, 0.98), at=(cx, -1.85, -0.1), bevel=0.11, segs=3)
    boot.box((0.6, 0.1, 0.3), at=(cx, -1.95, 0.24), bevel=0.02)  # heel
    boot.done(p)


def build_rifle(p):
    """Built along -z (muzzle ahead), the receiver at the origin, top = +y."""
    wood = Piece("Rifle_Wood", "wood")
    stock = [(0.25, 0.0), (0.25, -0.12), (0.5, -0.17), (1.45, -0.33), (1.47, -0.31), (1.47, 0.07),
             (1.42, 0.09), (0.55, 0.03), (0.35, 0.02)]
    wood.slab([(z, y) for z, y in stock], 0.16, rot=(0, -90, 0))  # outline (z, y) turned to lie along z
    wood.box((0.14, 0.11, 1.9), at=(0, -0.02, -0.7), bevel=0.03)  # forend
    wood.done(p)
    steel = Piece("Rifle_Steel", "steel")
    steel.rev([(0, 0), (0.055, 0), (0.05, 2.75), (0, 2.75)], at=(0, 0.07, 0.3), rot=(-90, 0, 0), segs=8)  # octagon barrel
    steel.box((0.15, 0.17, 0.42), at=(0, 0.03, 0.12), bevel=0.02)  # lock
    steel.box((0.05, 0.12, 0.05), at=(0.06, 0.15, 0.3), rot=(-25, 0, 0), bevel=0.0)  # hammer
    steel.done(p)
    silver = Piece("Rifle_Silver", "silver")
    silver.box((0.17, 0.42, 0.03), at=(0, -0.12, 1.475), bevel=0.01)  # butt plate
    silver.slab(ellipse(0.16, 0.06), 0.02, at=(0.085, -0.05, 0.95), rot=(0, 90, 0))  # cheek plate
    for z in (-0.65, -1.35):
        silver.box((0.17, 0.26, 0.06), at=(0, 0.02, z), bevel=0.015)  # barrel bands
    silver.box((0.15, 0.13, 0.08), at=(0, 0.0, -1.66), bevel=0.02)  # nose cap
    silver.box((0.03, 0.08, 0.25), at=(0, -0.13, 0.22), bevel=0.0)  # trigger guard
    silver.box((0.02, 0.05, 0.04), at=(0, 0.14, -2.38), bevel=0.0)  # front sight
    silver.done(p)


def build_dummy(at):
    """A player-sized R6 stand-in (not scaled) for the size comparison."""
    root = empty("Dummy", None, at)
    for name, colour, size, c in (
            ("Dummy_Torso", "dummy", (2, 2, 1), (0, 3, 0)),
            ("Dummy_RArm", "dummy", (1, 2, 1), (1.5, 3, 0)),
            ("Dummy_LArm", "dummy", (1, 2, 1), (-1.5, 3, 0)),
            ("Dummy_RLeg", "dummyLegs", (1, 2, 1), (0.5, 1, 0)),
            ("Dummy_LLeg", "dummyLegs", (1, 2, 1), (-0.5, 1, 0))):
        Piece(name, colour).box(size, at=c, bevel=0.06).done(root)
    Piece("Dummy_Head", "dummy").rev(superellipse_profile(0.6, 1.2, 4, 4), at=(0, 4.6, 0), segs=32).done(root)
    hat = Piece("Dummy_Hat", "dummyHat")
    hat.rev([(0, 0), (1.0, 0), (1.06, 0.08), (0.95, 0.06), (0, 0.06)], at=(0, 5.0, 0), segs=32)
    hat.rev([(0, 0), (0.55, 0), (0.5, 0.45), (0, 0.38)], at=(0, 5.0, 0), segs=32)
    hat.done(root)
    return root


# ---------------------------------------------------------------- the whole figure
def build_judge(at=(0, 0, 0), yaw=0.0):
    root = empty("Judge", None, at)
    root.matrix_basis = Matrix.Translation(B(at)) @ (C4 @ Rot(0, yaw, 0) @ C4.inverted()) @ Matrix.Scale(SCALE, 4)
    torso = empty("Torso", root, (0, TORSO_Y, 0))
    j = {name: empty(name, torso, pt) for name, pt in JOINTS.items()}
    build_torso(torso)
    build_head(j["Neck"])
    build_arm(j["Right Shoulder"], 1)
    build_arm(j["Left Shoulder"], -1)
    build_leg(j["Right Hip"], 1)
    build_leg(j["Left Hip"], -1)
    # the rifle on his back, muzzle up over the left shoulder
    rifle = empty("RifleMount", torso)
    a, b = SLING
    d = Vector((a[0] - b[0], a[1] - b[1], 0)).normalized()  # muzzle direction (torso space): along the sling
    up = Vector((0, 0, 1))  # the rifle lies flat on the back: its side to the coat
    fwd = -d  # the rifle's +z (toward the butt)
    yv = up.cross(fwd).normalized()
    xv = yv.cross(fwd)
    mid = Vector(((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, -FRONT + 0.12))
    origin = mid - d * 0.49
    M = Matrix((xv, yv, fwd)).transposed().to_4x4()
    M.translation = origin
    rifle.matrix_basis = C4 @ M @ C4.inverted()
    build_rifle(rifle)
    return root, torso, j


POSES = {
    "rest": {},
    "hero": {"Neck": (-5, -8, 4), "Right Shoulder": (8, 0, 3), "Left Shoulder": (-5, 0, -3),
             "Right Hip": (-4, 0, 0), "Left Hip": (5, 0, 0)},
}


def apply_pose(j, name):
    for joint, pt in JOINTS.items():
        pose(j[joint], pt, POSES[name].get(joint, (0, 0, 0)))


# ---------------------------------------------------------------- scene and renders
EXPOSURE = float(os.environ.get("JUDGE_EXPOSURE", "1.2"))  # studio light reads dim; this brings the part colours back
def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.render.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.exposure = EXPOSURE
    sc.display.render_aa = "16"
    sh = sc.display.shading
    sh.light = os.environ.get("JUDGE_LIGHT", "STUDIO")
    sh.color_type = "OBJECT"
    sh.show_shadows = True
    sh.shadow_intensity = 0.35
    sh.show_cavity = True
    sh.cavity_type = "SCREEN"  # world cavity drew a grid on the curved head and hands
    sh.curvature_ridge_factor = 0.6
    sh.curvature_valley_factor = 1.0
    sh.show_specular_highlight = False
    sh.show_object_outline = True
    sh.object_outline_color = (0.06, 0.05, 0.045)
    sc.display.light_direction = Vector((0.45, -0.55, 0.7)).normalized()
    world = bpy.data.worlds.new("Sky")
    k = 2 ** -EXPOSURE  # keep the backdrop its colour under the raised exposure
    world.color = tuple(c * k for c in col((226, 219, 204))[:3])
    sc.world = world
    return sc


def ground(colour=(255, 236, 196), size=200):  # seen at a low angle, the studio light darkens it to sand
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=size)
    me = bpy.data.meshes.new("Ground")
    bm.to_mesh(me)
    bm.free()
    g = bpy.data.objects.new("Ground", me)
    g.color = col(colour)
    bpy.context.scene.collection.objects.link(g)
    return g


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


def triangles(objs):
    n = 0
    for o in objs:
        if o.type == "MESH":
            n += sum(len(p.vertices) - 2 for p in o.data.polygons)
    return n


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = argv[0] if argv else os.path.join(os.path.dirname(__file__), "out", "judge")
    os.makedirs(out, exist_ok=True)
    only = None
    for a in argv:
        if a.startswith("only="):
            only = set(a[5:].split(","))

    reset_scene()
    ground()
    root, torso, j = build_judge()
    dummy = build_dummy((-7.2, 0, -1.5))

    # triangle budget per R6 part
    parts = {}
    for o in bpy.context.scene.objects:
        if o.type == "MESH" and o.name.split("_")[0] in ("Torso", "Head", "RightArm", "LeftArm", "RightLeg", "LeftLeg", "Rifle"):
            parts.setdefault(o.name.split("_")[0], []).append(o)
    for k, v in sorted(parts.items()):
        print(f"{k}: {triangles(v)} tris in {len(v)} pieces")

    if "render" not in argv:
        return
    top = (TORSO_Y + 1 + 1.02 + 0.61) * SCALE  # hat top
    want = lambda n: only is None or n in only

    apply_pose(j, "rest")
    dummy.hide_render = True
    for o in dummy.children:
        o.hide_render = True
    sheet = top * 1.08
    mid = top * 0.5
    if want("front"):
        render(out, "front", camera("CamFront", (0, mid + 4, -80), (0, mid, 0), ortho=sheet), (900, 1150))
    if want("side"):
        render(out, "side", camera("CamSide", (80, mid + 4, 0), (0, mid, 0), ortho=sheet), (900, 1150))
    if want("back"):
        render(out, "back", camera("CamBack", (0, mid + 4, 80), (0, mid, 0), ortho=sheet), (900, 1150))
    if want("head"):
        hy = (TORSO_Y + 1 + 0.75) * SCALE
        render(out, "head", camera("CamHead", (2.2, hy + 0.6, -7.5), (0, hy - 0.1, 0), lens=60), (1000, 1000))

    if want("hero") or want("scale"):
        for o in [dummy] + list(dummy.children):
            o.hide_render = False
    if want("scale"):
        render(out, "scale", camera("CamScale", (-2.6, mid + 3, -80), (-2.6, mid, 0), ortho=top * 1.12 * 1400 / 1100), (1400, 1100))
    if want("hero"):
        apply_pose(j, "hero")
        render(out, "hero", camera("CamHero", (9.5, 2.6, -15.5), (-2.2, top * 0.5, 0), lens=28), (1200, 1120))


main()
