"""NPC-only 3D pieces, in the player gear's style (tools/gear/gear.py: chunky
low poly, smooth facets, one flat colour per piece, matte): a bowler hat and a
smith's hammer for the gunsmith. Built in Roblox axes (x right, y up, -z
ahead, studs) like the gear, each in the frame of the part it rides:

  head   origin on top of the R6 head (its classic mesh tops out 0.6 above
         the head's centre); the bowler's brim sits at forehead height
  hang   origin where the hammer's head rests in its loop; the handle hangs
         down -y, the head runs along x

Each builder returns {piece name: object}; the caller places and colours them.
"""
import math

import bmesh
import bpy
from mathutils import Vector

import loftkit as lk

SEGMENTS = 32
BOWLER_BRIM_Y = -0.36
BOWLER_SQUASH = (1.0, 1.08)  # the crown and brim run a little longer front to back


def lathe(bm, profile, segments=SEGMENTS, squash=(1.0, 1.0), lift=None, closed=False):
    """Spin (radius, y) points round the y axis. `squash` scales x and z (an
    oval); `lift(angle, radius)` adds height (a curled brim). A profile point
    on the axis (radius 0) closes that end with a fan. `closed` joins the last
    ring back to the first (a solid ring such as a brim)."""
    rings = []
    for r, y in profile:
        if r == 0:
            rings.append(bm.verts.new(lk.to_blender((0, y, 0))))
            continue
        ring = []
        for k in range(segments):
            a = 2 * math.pi * k / segments
            dy = lift(a, r) if lift else 0.0
            ring.append(bm.verts.new(lk.to_blender((r * math.cos(a) * squash[0], y + dy, r * math.sin(a) * squash[1]))))
        rings.append(ring)
    pairs = list(zip(rings, rings[1:])) + ([(rings[-1], rings[0])] if closed else [])
    for a, b in pairs:
        if isinstance(a, list) and isinstance(b, list):
            for k in range(segments):
                bm.faces.new((a[k], a[(k + 1) % segments], b[(k + 1) % segments], b[k]))
        else:
            ring, centre = (a, b) if isinstance(a, list) else (b, a)
            for k in range(segments):
                bm.faces.new((ring[k], ring[(k + 1) % segments], centre))


def box(bm, centre, size):
    m = bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=(size[0], size[2], size[1]), verts=m["verts"])
    bmesh.ops.translate(bm, vec=lk.to_blender(centre), verts=m["verts"])


def _across(axis):
    """Two unit vectors square to `axis` and to each other."""
    axis = Vector(axis).normalized()
    side = axis.cross(Vector((0, 1, 0)) if abs(axis.y) < 0.9 else Vector((1, 0, 0))).normalized()
    return side, axis.cross(side)


def cylinder(bm, a, b, r, segments=16):
    """A capped cylinder from point a to point b (Roblox axes)."""
    a, b = Vector(a), Vector(b)
    u, v = _across(b - a)
    rings = []
    for c in (a, b):
        rings.append([bm.verts.new(lk.to_blender(c + r * (math.cos(2 * math.pi * k / segments) * u +
                                                          math.sin(2 * math.pi * k / segments) * v)))
                      for k in range(segments)])
    ra, rb = rings
    for k in range(segments):
        bm.faces.new((ra[k], ra[(k + 1) % segments], rb[(k + 1) % segments], rb[k]))
    bm.faces.new(ra)
    bm.faces.new(list(reversed(rb)))


def tube(bm, path, half_x, half_d, segments=12):
    """A capped tube along a path (Roblox axes) whose cross-section is an oval:
    `half_x` across x, `half_d(t)` the other way (t = 0..1 along the path)."""
    rings = []
    for i, p in enumerate(path):
        p = Vector(p)
        ahead = Vector(path[min(i + 1, len(path) - 1)]) - Vector(path[max(i - 1, 0)])
        other = ahead.normalized().cross(Vector((1, 0, 0))).normalized()
        t = i / (len(path) - 1)
        rings.append([bm.verts.new(lk.to_blender(p + Vector((half_x * math.cos(2 * math.pi * k / segments), 0, 0)) +
                                                 other * half_d(t) * math.sin(2 * math.pi * k / segments)))
                      for k in range(segments)])
    for ra, rb in zip(rings, rings[1:]):
        for k in range(segments):
            bm.faces.new((ra[k], ra[(k + 1) % segments], rb[(k + 1) % segments], rb[k]))
    bm.faces.new(rings[0])
    bm.faces.new(list(reversed(rings[-1])))


# ---------------------------------------------------------------- bowler (head frame)
def _bowler_crown(bm):
    y = BOWLER_BRIM_Y
    lathe(bm, [(0.64, y), (0.655, y + 0.16), (0.645, y + 0.31), (0.6, y + 0.43), (0.52, y + 0.52),
               (0.4, y + 0.585), (0.24, y + 0.62), (0.0, y + 0.632)], squash=BOWLER_SQUASH)


def _brim_lift(a, r):
    t = min(1.0, max(0.0, (r - 0.66) / 0.22)) ** 1.6
    return 0.13 * math.cos(a) ** 2 * t - 0.025 * math.sin(a) ** 2 * t


def _bowler_brim(bm):
    y = BOWLER_BRIM_Y
    lathe(bm, [(0.62, y + 0.02), (0.74, y + 0.015), (0.83, y + 0.02), (0.872, y + 0.035), (0.888, y + 0.0),
               (0.872, y - 0.03), (0.8, y - 0.035), (0.66, y - 0.03), (0.62, y - 0.025)],
          squash=(1.0, 1.1), lift=_brim_lift, closed=True)


def _bowler_band(bm):
    y = BOWLER_BRIM_Y
    lathe(bm, [(0.648, y + 0.005), (0.664, y + 0.005), (0.664, y + 0.11), (0.652, y + 0.11)],
          squash=BOWLER_SQUASH, closed=True)
    box(bm, (-0.668, y + 0.06, 0.12), (0.03, 0.08, 0.1))  # the little bow on the left


def bowler():
    crown = bmesh.new()
    _bowler_crown(crown)
    _bowler_brim(crown)
    band = bmesh.new()
    _bowler_band(band)
    return {"Bowler": lk.finish("Bowler", crown), "BowlerBand": lk.finish("BowlerBand", band)}


# ---------------------------------------------------------------- hammer (hang frame)
HANDLE_LENGTH = 0.82


def hammer():
    handle = bmesh.new()
    lathe(handle, [(0.0, -HANDLE_LENGTH), (0.05, -HANDLE_LENGTH), (0.062, -HANDLE_LENGTH + 0.05),
                   (0.055, -0.6), (0.044, -0.3), (0.036, -0.08), (0.042, 0.04), (0.0, 0.04)],
          segments=12, squash=(0.72, 1.0))
    head = bmesh.new()
    box(head, (0.02, 0.0, 0.0), (0.24, 0.12, 0.11))         # the cheek round the eye
    cylinder(head, (0.13, 0, 0), (0.22, 0, 0), 0.068)        # the striking face
    cylinder(head, (-0.14, 0, 0), (-0.08, 0, 0), 0.045)      # the neck to the peen
    lk.ball(head, (-0.175, 0.0, 0.0), 0.06, segs=12)          # the ball peen
    return {"HammerHandle": lk.finish("HammerHandle", handle), "HammerHead": lk.finish("HammerHead", head, smooth=False)}


BUILDERS = {"bowler": bowler, "hammer": hammer}


def build(set_name):
    """Fresh objects for one prop set, in their own frame."""
    objs = BUILDERS[set_name]()
    for o in objs.values():
        bpy.context.scene.collection.objects.unlink(o)
    return objs
