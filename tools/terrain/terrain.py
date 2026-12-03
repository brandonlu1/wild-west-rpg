"""
Desert terrain props for the Wild West RPG, anime look (user 2026-12-03:
"start designing the terrain assets ... in the style of genshin impact ...
cactus, boulder (3 variants)", then "anime style!"). One glb, one MeshPart per
object (named after the object). No textures: zero texture memory.

ROCKS MOVED: the user rejected this file's boulders ("our boulders look
NOTHING alike these", with Genshin rock pictures, 2026-12-03). The new
hand-painted rocks are tools/terrain/rocks.py -> art/rocks/Rocks.glb. By
default this script now builds and exports only the Cactus; pass `v1rocks`
to rebuild the old boulders for comparison.

  Cactus        a saguaro about 10 studs tall: an 8-ribbed trunk with a
                domed crown, two arms that elbow up, cream spine tufts along
                every rib, white blossoms on the crown and one arm tip.
  BoulderRound  the classic cover boulder, about 7.5 x 5 x 6: one big
                chunky mass with two lumps, wide flat planes with chamfered
                edges, sandstone strata, a dark groove and one crack.
  BoulderSlab   a low layered ledge, about 10 x 3.5 x 7: three stacked
                sandstone layers, each smaller and offset, the overhangs
                dark underneath, sand settled on the ledges. Waist-high
                cover a player can climb.
  BoulderSpire  a tall leaning standing stone, about 6 x 8.5 x 4.5, with
                a slanted top, a crack down the front and a fallen chunk
                and a pebble at its foot.

Every object's origin is the centre of its footprint at ground level (y 0);
each sinks SINK studs below that so it sits in the sand. Roblox centres a
MeshPart on its box, so the game places one at
ground + (0, size.Y / 2 - SINK, 0) (the sizes are printed and written to
art/terrain/terrain.json).

The anime look (Genshin-style painted bands, hard cut-offs): every face
takes ONE flat tone, so bands meet in crisp lines. The tone comes only from
how much the face points UP or DOWN and from its height (never from a sun
direction), so a prop turned to any yaw in the world still reads right, and
Roblox's own sun adds the directional light on top:
  rock:   sand on high flat tops, LIT on up-facing planes, pale EDGE light
          on the chamfers along upper edges, alternating strata bands on
          the sides, SHADE low down and under overhangs, DEEP in cracks,
          grooves and hard undersides.
  cactus: a pale stripe down every rib crest, mid green flanks, dark
          grooves, a light crown, a dark band where it meets the sand.

How a rock is built: a few convex chunks (a box cut by planes tangent to an
ellipsoid), each chunk's outer edges rounded in 3 flat steps (the step width
fitted per edge so it never folds), the chunks boolean-unioned (Manifold
solver, result checked by volume), cut flat at the ground, a tapering crack
cut down one face, then sliced at the strata heights. The union and crack
solvers drop face tags, so rounded strips and crack walls are found again by
distance to the pieces they came from. Shading: smooth with face-area
weighted normals (big planes flat-lit, rounded edges soft); colours stay one
flat tone per face.

Colour is mesh vertex colours (attribute "Col", stored sRGB, per face
corner) like tools/vfx/boulder.py: the game leaves these parts WHITE
(Color3 1,1,1) and the vertex colours show; any part Color multiplies them.
Draw them matte (SmoothPlastic or Fabric). No outlines: Genshin outlines its
characters and monsters, not the landscape.

Authored in ROBLOX axes (studs, +Y up, -Z ahead) and written into Blender
as (-X, Z, Y) (tools/monsters/loftkit.py), exported glTF +Y up.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/terrain/terrain.py -- <out.glb> [render]

  render  also writes art/terrain/previews/*.jpg (line-up, one close-up per
          prop, a small desert scene, the cactus from above)
"""

import json
import math
import os
import random
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "monsters"))
import loftkit as lk  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
GLB = os.path.abspath(ARGS[0]) if ARGS else os.path.join(os.getcwd(), "Terrain.glb")
OUT = os.path.dirname(GLB)
PREVIEWS = os.path.join(OUT, "previews")
DO_RENDER = "render" in ARGS[1:]
V1_ROCKS = "v1rocks" in ARGS[1:]  # the rejected flat-band boulders, for comparison only
os.makedirs(OUT, exist_ok=True)

SINK = 0.35  # studs below ground level

# ---------------------------------------------------------------- palette (sRGB)
# warm desert sandstone, painted Genshin style: luminous lights, warm shadows
SAND = (246, 224, 176)       # settled sand on high flat tops
EDGE = (255, 236, 194)       # light caught on the rounded upper edges
LIT = (238, 184, 126)        # up-facing planes
MID = (216, 148, 98)         # sides, strata band A
MID2 = (194, 118, 82)        # sides, strata band B (redder)
TOPBAND = (230, 170, 114)    # the weathered top band of the sides
SHADE = (160, 96, 78)        # the contact band, gently under
DEEP = (108, 62, 62)         # cracks, hard undersides

C_CREST = (176, 210, 116)    # the pale stripe down each rib
C_MID = (104, 166, 90)       # rib flanks
C_GROOVE = (62, 122, 80)     # between ribs
C_TOP = (196, 226, 132)      # the crown and arm tips, facing up
C_BASE = (48, 96, 70)        # where it meets the sand
C_SPINE = (252, 242, 208)    # spine tufts
C_PETAL = (255, 252, 242)    # blossoms
C_PETAL_IN = (236, 220, 196)  # petal undersides
C_HEART = (255, 196, 70)     # blossom centres

DUMMY = (120, 132, 156)
GROUND = (226, 196, 146)

M_R2B = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0))).to_4x4()  # Roblox -> Blender (-x, z, y)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
TB = lk.to_blender


def R(v):
    return Vector(lk.to_roblox(v))


def link(name, bm):
    me = bpy.data.meshes.new(name)  # the glTF importer names the MeshPart after the mesh
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    scene.collection.objects.link(o)
    return o


def evaluated_copy(obj):
    """Apply every modifier: the object keeps a new plain mesh."""
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(obj.evaluated_get(dg))
    old = obj.data
    obj.modifiers.clear()
    obj.data = me
    bpy.data.meshes.remove(old)
    print(f"  {obj.name}: {len(me.vertices)} verts, {sum(len(p.vertices) - 2 for p in me.polygons)} tris after modifiers")
    return obj


def to_bm(obj):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    return bm


def from_bm(obj, bm):
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()


def cut(bm, co, no):
    """Keep the side of the plane the normal points away from; cap the hole."""
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    res = bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-6, plane_co=co, plane_no=no, clear_outer=True)
    edges = [e for e in res["geom_cut"] if isinstance(e, bmesh.types.BMEdge) and e.is_valid and e.is_boundary]
    if edges:
        try:
            bmesh.ops.edgeloop_fill(bm, edges=edges)
        except RuntimeError:
            bmesh.ops.holes_fill(bm, edges=edges, sides=0)


def materials(obj, n=3):
    for i in range(n):
        m = bpy.data.materials.get(f"tag{i}") or bpy.data.materials.new(f"tag{i}")
        obj.data.materials.append(m)


def paint(obj, rule, smooth=None):
    """rule(face) -> rgb, the face from a bmesh in BLENDER axes (normal,
    centre, material index). Stored sRGB 0..1 in a FLOAT_COLOR corner
    attribute "Col"; tag materials removed so the glb is one plain mesh."""
    bm = to_bm(obj)
    bm.faces.ensure_lookup_table()
    tones = [rule(f) for f in bm.faces]
    bm.free()
    me = obj.data
    attr = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    cols = np.zeros((len(me.loops), 4), dtype=np.float32)
    for p in me.polygons:
        c = tones[p.index]
        for li in p.loop_indices:
            cols[li] = (c[0] / 255, c[1] / 255, c[2] / 255, 1.0)
    attr.data.foreach_set("color", cols.ravel())
    me.color_attributes.active_color = attr
    me.color_attributes.render_color_index = list(me.color_attributes).index(attr)
    for p in me.polygons:
        p.material_index = 0
        p.use_smooth = bool(smooth and smooth(p.index))
    me.materials.clear()
    for a in [a.name for a in me.attributes if a.name not in ("position", "Col") and not a.name.startswith(".")]:
        if a in ("sharp_face", "material_index"):
            continue
        try:
            me.attributes.remove(me.attributes[a])
        except (RuntimeError, KeyError):
            pass


def weighted_normals(obj):
    """Smooth shading with face-area weighted normals: big planes stay
    flat-lit, the rounded edge steps shade as soft curves (exported as the
    glb's normals)."""
    for p in obj.data.polygons:
        p.use_smooth = True
    mod = obj.modifiers.new("Weighted", "WEIGHTED_NORMAL")
    mod.mode = "FACE_AREA"
    mod.weight = 50
    mod.keep_sharp = False
    evaluated_copy(obj)


def tris(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def bounds(obj):
    pts = [R(v.co) for v in obj.data.vertices]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi


# ================================================================ rocks
def polytope(half, centre, seed, planes=16, spread=(0.86, 1.0), rot=(0, 0, 0), extra=()):
    """A chunky convex rock: a box cut by `planes` planes tangent-ish to an
    ellipsoid of half sizes `half` (Roblox axes). Then turned by `rot`
    (degrees about x, y, z), moved to `centre`, cut flat at the ground.
    `extra`: (normal, offset) planes in the chunk's own axes (flat tops)."""
    rnd = random.Random(seed)
    hx, hy, hz = half
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=2.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * hx * 1.25, v.co.y * hy * 1.25, v.co.z * hz * 1.25))
    golden = math.pi * (3 - math.sqrt(5))
    off = rnd.uniform(0, 2 * math.pi)
    for i in range(planes):
        y = 1 - 2 * (i + 0.5) / planes
        r = math.sqrt(max(0.0, 1 - y * y))
        ph = off + i * golden
        n = Vector((r * math.cos(ph), y, r * math.sin(ph)))
        n += Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-1, 1))) * 0.22
        n.normalize()
        h = math.sqrt((hx * n.x) ** 2 + (hy * n.y) ** 2 + (hz * n.z) ** 2)
        cut(bm, n * (h * rnd.uniform(*spread)), n)
    for n, d in extra:
        n = Vector(n).normalized()
        cut(bm, n * d, n)
    m = Matrix.Translation(Vector(centre)) @ (Matrix.Rotation(math.radians(rot[1]), 4, "Y")
                                             @ Matrix.Rotation(math.radians(rot[0]), 4, "X")
                                             @ Matrix.Rotation(math.radians(rot[2]), 4, "Z"))
    bmesh.ops.transform(bm, matrix=m, verts=bm.verts)
    bmesh.ops.transform(bm, matrix=M_R2B, verts=bm.verts)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def union(name, chunks, rim):
    """Round each convex chunk's edges (`rim` studs, see bevel), then
    boolean-union them into one object. Rounding convex pieces one at a time
    cannot fold over itself; the joins between chunks stay crisp."""
    objs = []
    strips = []  # the rounded edge strips of every chunk, to re-tag after the union
    for i, bm in enumerate(chunks):
        o = link(f"{name}_r{i}", bm)
        bevel(o, rim)
        fresh = to_bm(o)
        sv = [v.co.copy() for v in fresh.verts]
        sp = [[v.index for v in f.verts] for f in fresh.faces if f.material_index == 1]
        if sp:
            strips.append(BVHTree.FromPolygons(sv, sp))
        bpy.data.objects.remove(o)
        o = link(f"{name}_{i}" if i else name, fresh)
        ensure_tags(o)
        objs.append(o)
    base = objs[0]
    vols = []
    for o in objs:
        chk = to_bm(o)
        vols.append(signed_volume(chk))
        chk.free()
    backup = base.data.copy()
    for o in objs[1:]:
        o.hide_render = True
    for solver in ("MANIFOLD", "EXACT", "FLOAT"):
        for o in objs[1:]:
            mod = base.modifiers.new(o.name, "BOOLEAN")
            mod.operation = "UNION"
            try:
                mod.solver = solver
            except TypeError:
                break
            mod.object = o
        if not base.modifiers:
            continue
        evaluated_copy(base)
        chk = to_bm(base)
        vol = signed_volume(chk)
        chk.free()
        good = max(vols) * 0.97 <= vol <= sum(vols) * 1.03
        print(f"  {name}: union with {solver}: volume {vol:.2f} (chunks {', '.join(f'{v:.1f}' for v in vols)}) {'ok' if good else 'REJECTED'}")
        if good:
            break
        base.modifiers.clear()
        base.data = backup.copy()
    for o in objs[1:]:
        bpy.data.objects.remove(o)
    # the union solver drops face tags: faces lying on a rounded strip are strips again
    rb = to_bm(base)
    n = 0
    for f in rb.faces:
        c = f.calc_center_median()
        on = any((h := t.find_nearest(c))[0] is not None and h[3] < 2e-3 for t in strips)
        f.material_index = 1 if on else 0
        n += on
    from_bm(base, rb)
    print(f"  {name}: {n} strip faces re-tagged")
    # flat at the ground, once for the whole union (coplanar chunk bottoms
    # left the boolean non-manifold)
    bm = to_bm(base)
    cut(bm, TB((0, -SINK, 0)), TB((0, -1, 0)))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if signed_volume(bm) < 0:  # the cap fill can leave it inside out
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    print(f"  {name}: {sum(1 for e in bm.edges if not e.is_manifold)} non-manifold edges after the ground cut")
    from_bm(base, bm)
    base.data.name = name
    return base


def collapse_short(obj, min_len):
    """Merge edges shorter than `min_len` (outside cracks) so the rounded
    edges can be wide: the bevel clamps every rim to its shortest edge."""
    bm = to_bm(obj)
    for _ in range(6):
        short = [e for e in bm.edges if e.calc_length() < min_len
                 and all(f.material_index != 2 for f in e.link_faces)]
        if not short:
            break
        bmesh.ops.collapse(bm, edges=short[:1] if len(short) == 1 else short[: max(1, len(short) // 2)])
    bmesh.ops.dissolve_degenerate(bm, dist=1e-4, edges=bm.edges)
    from_bm(obj, bm)


def ensure_tags(obj):
    if len(obj.data.materials) < 3:
        obj.data.materials.clear()
        materials(obj)


def bevel(obj, width, angle=26, segments=3, clamp=False):
    """Round every hard edge (dihedral over `angle`) in `segments` flat
    steps, except the edges of crack faces. The steps get tag 1."""
    ensure_tags(obj)
    collapse_short(obj, width * 0.9)
    bm = to_bm(obj)
    bm.normal_update()
    w = bm.edges.layers.float.get("bevel_weight_edge") or bm.edges.layers.float.new("bevel_weight_edge")
    lim = math.radians(angle)
    hard = 0

    def room(f):
        """How far a rim can eat into face f: centre to nearest edge."""
        c = f.calc_center_median()
        best = 1e9
        for ed in f.edges:
            a, b = ed.verts[0].co, ed.verts[1].co
            ab = b - a
            t = max(0.0, min(1.0, (c - a).dot(ab) / max(ab.length_squared, 1e-12)))
            best = min(best, (a + ab * t - c).length)
        return best

    rooms = {f: room(f) for f in bm.faces}
    for e in bm.edges:
        fs = e.link_faces
        ok = (len(fs) == 2 and e.is_convex and fs[0].normal.angle(fs[1].normal, 0.0) > lim
              and fs[0].material_index != 2 and fs[1].material_index != 2)
        if ok:
            # each edge's rim scales down to fit the faces beside it
            fit = min(rooms[fs[0]], rooms[fs[1]], e.calc_length() * 0.5) / (width * 1.15)
            e[w] = max(0.15, min(1.0, fit))
        else:
            e[w] = 0.0
        hard += ok
    from_bm(obj, bm)
    mod = obj.modifiers.new("Bevel", "BEVEL")
    mod.width = width
    mod.segments = segments
    mod.profile = 0.5
    mod.limit_method = "WEIGHT"
    mod.material = 1
    mod.use_clamp_overlap = clamp
    evaluated_copy(obj)
    chk = to_bm(obj)
    bad = sum(1 for e in chk.edges if not e.is_manifold)
    vol = signed_volume(chk)
    chk.free()
    print(f"  {obj.name}: {hard} edges rounded, {bad} non-manifold edges after, volume {vol:.2f}")


def signed_volume(bm):
    bm.normal_update()
    vol = 0.0
    for f in bm.faces:
        vs = [l.vert.co for l in f.loops]
        for i in range(1, len(vs) - 1):
            vol += vs[0].dot(vs[i].cross(vs[i + 1])) / 6
    return vol


def crack(obj, az, y_top, y_bot, width, depth, seed, wander=0.12):
    """Cut a tapering V crack down the surface, from y_top to y_bot (Roblox
    heights) around azimuth `az` (degrees, 0 = -Z front, 90 = +X). The
    cut faces get tag 2 (DEEP)."""
    rnd = random.Random(seed)
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    tree = BVHTree.FromObject(obj, dg)
    steps = 7
    stations = []
    a = math.radians(az)
    for k in range(steps):
        t = k / (steps - 1)
        y = y_top + (y_bot - y_top) * t
        ak = a + (wander * (1 if k % 2 else -1) * rnd.uniform(0.5, 1.0) if 0 < k < steps - 1 else 0)
        d = Vector((math.sin(ak), 0, -math.cos(ak)))  # Roblox: 0 -> -Z
        origin = Vector((0, y, 0)) + d * 30
        hit, nrm, _, _ = tree.ray_cast(TB(origin), TB(-d), 60)
        if hit is None:
            continue
        stations.append((R(hit), R(nrm).normalized(), math.sin(math.pi * (k + 0.5) / steps) ** 0.7))
    if len(stations) < 3:
        print("crack skipped on", obj.name)
        return
    bm = bmesh.new()
    rings = []
    for p, n, taper in stations:
        side = Vector((0, 1, 0)).cross(n)
        if side.length < 1e-4:
            side = Vector((1, 0, 0))
        side.normalize()
        w = width * max(0.08, taper)
        dd = depth * max(0.25, taper)
        rings.append([bm.verts.new(TB(p + n * 0.35 + side * w)),
                      bm.verts.new(TB(p + n * 0.35 - side * w)),
                      bm.verts.new(TB(p - n * dd))])
    for r0, r1 in zip(rings, rings[1:]):
        for i in range(3):
            j = (i + 1) % 3
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
    bm.faces.new(rings[0][::-1])
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    vol = signed_volume(bm)
    if vol < 0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    print(f"  crack cutter volume {abs(vol):.3f} (flipped {vol < 0})")
    for f in bm.faces:
        f.material_index = 2
    cut_tree = BVHTree.FromBMesh(bm)
    cutter = link(obj.name + "_crack", bm)
    materials(cutter)
    cutter.hide_render = True
    ensure_tags(obj)
    chk = to_bm(obj)
    before = signed_volume(chk)
    sv = [v.co.copy() for v in chk.verts]
    sp = [[v.index for v in f.verts] for f in chk.faces if f.material_index == 1]
    strip_tree = BVHTree.FromPolygons(sv, sp) if sp else None
    chk.free()
    backup = obj.data.copy()
    for solver in ("MANIFOLD", "EXACT", "FLOAT"):
        mod = obj.modifiers.new("Crack", "BOOLEAN")
        mod.operation = "DIFFERENCE"
        mod.solver = solver
        mod.object = cutter
        if solver != "MANIFOLD":
            mod.material_mode = "INDEX"
        evaluated_copy(obj)
        chk = to_bm(obj)
        after = signed_volume(chk)
        chk.free()
        good = before * 0.9 <= after <= before + 1e-3
        print(f"  {obj.name}: crack with {solver}: volume {before:.2f} -> {after:.2f} {'ok' if good else 'REJECTED'}")
        if good:
            break
        obj.modifiers.clear()
        obj.data = backup.copy()
    else:
        print(f"  {obj.name}: crack skipped")
    # the solver drops face tags: the crack's walls are the faces lying on
    # the cutter (DEEP), the rounded strips are the faces lying on old strips
    rb = to_bm(obj)
    n = 0
    for f in rb.faces:
        c = f.calc_center_median()
        hit = cut_tree.find_nearest(c)
        if hit[0] is not None and hit[3] < 0.012:
            f.material_index = 2
            n += 1
            continue
        h = strip_tree.find_nearest(c) if strip_tree else (None,)
        f.material_index = 1 if h[0] is not None and h[3] < 2e-3 else 0
    from_bm(obj, rb)
    print(f"  {obj.name}: {n} crack faces")
    bpy.data.objects.remove(cutter)


def strata(obj, heights, groove=None, groove_w=0.07, groove_depth=0.16):
    """Slice the sides at `heights` (Roblox y) so the bands meet in crisp
    lines. `groove`: one height that becomes a dark V groove round the rock."""
    bm = to_bm(obj)
    cuts = sorted(set(heights) | ({groove - groove_w, groove, groove + groove_w} if groove is not None else set()))
    for y in cuts:
        geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
        bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-5, plane_co=TB((0, y, 0)), plane_no=TB((0, 1, 0)))
    if groove is not None:
        cz = TB((0, groove, 0)).z
        mid = [v for v in bm.verts if abs(v.co.z - cz) < 1e-4]
        cx = sum(v.co.x for v in bm.verts) / len(bm.verts)
        cy = sum(v.co.y for v in bm.verts) / len(bm.verts)
        for v in mid:
            d = Vector((v.co.x - cx, v.co.y - cy, 0))
            if d.length > 1e-4:
                v.co -= d.normalized() * groove_depth
        lo, hi = TB((0, groove - groove_w, 0)).z, TB((0, groove + groove_w, 0)).z
        bm.normal_update()
        for f in bm.faces:
            zc = f.calc_center_median().z
            if lo - 1e-4 < zc < hi + 1e-4 and abs(f.normal.z) < 0.995:
                f.material_index = 2
    bmesh.ops.triangulate(bm, faces=bm.faces, quad_method="BEAUTY", ngon_method="BEAUTY")
    bmesh.ops.dissolve_degenerate(bm, dist=1e-5, edges=bm.edges)
    from_bm(obj, bm)


def rock_rule(height, bands, sand_from=0.45):
    """The anime tone rule for rocks (Blender axes: up = +z). `bands`:
    strata heights, the first one the top of the contact band."""
    def rule(f):
        up = f.normal.z
        z = f.calc_center_median().z  # Roblox height
        if f.material_index == 2:
            return DEEP
        strip = f.material_index == 1
        if strip and up > 0.55:
            return EDGE
        if up > 0.86 and z > sand_from * height:
            return SAND
        if up > 0.42 and not strip:  # side-edge strips keep their band (no flicker)
            return LIT
        if up < -0.75:
            return DEEP
        if up < -0.14 or z < bands[0]:
            return SHADE
        k = sum(1 for b in bands if z > b)
        if k == len(bands):
            return TOPBAND
        return MID if k % 2 == 1 else MID2
    return rule


def boulder_round():
    chunks = [
        polytope((3.3, 2.5, 2.85), (0, 2.0, 0), seed=11, planes=11, spread=(0.92, 1.0)),
        polytope((2.0, 1.5, 1.9), (2.55, 1.1, 0.7), seed=12, planes=9, spread=(0.9, 1.0), rot=(0, 25, 6)),
        polytope((1.75, 1.75, 1.55), (-1.75, 1.3, 1.75), seed=13, planes=9, spread=(0.9, 1.0), rot=(4, -20, -5)),
    ]
    o = union("BoulderRound", chunks, rim=0.45)
    crack(o, az=-18, y_top=4.2, y_bot=1.3, width=0.17, depth=0.55, seed=5)
    bands = (0.55, 1.25, 2.05, 2.8, 3.65)
    strata(o, heights=bands)
    return o, bands


def boulder_slab():
    chunks = [
        polytope((4.9, 0.85, 3.5), (0, 0.45, 0), seed=21, planes=10, spread=(0.92, 1.0),
                 extra=(((0, 1, 0), 0.8), ((0, -1, 0), 0.85))),
        polytope((4.0, 0.72, 2.85), (0.7, 1.75, -0.35), seed=22, planes=10, spread=(0.92, 1.0), rot=(2.5, 14, -2),
                 extra=(((0.02, 1, 0), 0.66), ((0, -1, 0), 0.72))),
        polytope((2.4, 0.6, 1.9), (-0.9, 2.85, 0.5), seed=23, planes=9, spread=(0.9, 1.0), rot=(-3, -22, 3),
                 extra=(((0, 1, 0.05), 0.52), ((0, -1, 0), 0.6))),
    ]
    o = union("BoulderSlab", chunks, rim=0.3)
    bands = (0.5, 0.92, 1.62, 2.62)
    strata(o, heights=bands)
    return o, bands


def boulder_spire():
    chunks = [
        polytope((1.95, 4.5, 1.7), (0.1, 3.85, 0), seed=31, planes=11, spread=(0.9, 1.0), rot=(4, 12, -6),
                 extra=(((-0.45, 1, -0.2), 3.7),)),
        # a fallen chunk and a pebble, lying apart from the spire
        polytope((1.3, 0.9, 1.15), (3.55, 0.45, 1.1), seed=32, planes=9, spread=(0.9, 1.0), rot=(6, 30, 10)),
        polytope((0.62, 0.48, 0.58), (-2.6, 0.2, -1.5), seed=33, planes=8, rot=(10, 0, -12)),
    ]
    o = union("BoulderSpire", chunks, rim=0.38)
    crack(o, az=8, y_top=6.5, y_bot=2.3, width=0.16, depth=0.5, seed=7, wander=0.1)
    bands = (0.55, 1.45, 2.6, 3.5, 4.75, 5.65, 6.9)
    strata(o, heights=bands)
    return o, bands


# ================================================================ cactus
RIBS = 8
RIB_FRAC = (-0.075, 0.075, 0.28, 0.5, 0.72)  # crest, crest, flank, groove, flank (of one rib's width)
RIB_K = (1.0, 1.0, 0.93, 0.79, 0.93)          # radius factors
FACE_ROLE = ("crest", "flank", "groove", "groove", "flank")  # face j runs from vertex j to j+1
N_RING = RIBS * len(RIB_FRAC)


def ring_dirs(u, v):
    """Ring directions and radius factors for a frame (u, v), Roblox axes."""
    out = []
    for i in range(RIBS):
        for f, k in zip(RIB_FRAC, RIB_K):
            th = 2 * math.pi * (i + f) / RIBS
            out.append((u * math.cos(th) + v * math.sin(th), k))
    return out


def orient(f, ref):
    """Point an open shell's face away from `ref` (Blender axes)."""
    if f is None:
        return
    f.normal_update()
    if f.normal.dot(f.calc_center_median() - ref) < 0:
        f.normal_flip()


class Cactus:
    def __init__(self):
        self.bm = bmesh.new()
        self.role = self.bm.faces.layers.int.new("role")  # 0 body, 1 spine, 2 petal, 3 heart
        self.rib = self.bm.faces.layers.int.new("rib")    # body: 0 crest, 1 flank, 2 groove
        self.areoles = []
        self.heart = []

    def v(self, p):
        return self.bm.verts.new(TB(p))

    def face(self, vs, role=0, rib=0):
        try:
            f = self.bm.faces.new(vs)
        except ValueError:
            return None
        f[self.role] = role
        f[self.rib] = rib
        return f

    def tube(self, stations, cap_start=True, dome=None, spine_step=0.8, spine_from=0.0):
        """stations: (centre, tangent, radius) in Roblox axes; frames are
        parallel-transported from an up-ish start. dome: (rise, rings) to
        round the far end into a point where the ribs meet."""
        t0 = stations[0][1].normalized()
        u = Vector((0, 1, 0)) if abs(t0.y) < 0.9 else Vector((0, 0, -1))
        u = (u - t0 * u.dot(t0)).normalized()
        rings, frames = [], []
        for c, t, r in stations:
            t = t.normalized()
            u = (u - t * u.dot(t)).normalized()
            vv = t.cross(u)
            frames.append((c, t, u, vv, r))
            rings.append([self.v(c + d * (r * k)) for d, k in ring_dirs(u, vv)])
        if dome:
            rise, steps = dome
            c, t, u, vv, r = frames[-1]
            for s in range(1, steps + 1):
                ph = (math.pi / 2) * s / (steps + 0.45)
                cc = c + t * (rise * math.sin(ph))
                depth = math.cos(ph) ** 0.6  # the ribs fade toward the tip
                rr = r * math.cos(ph)
                ring = []
                for d, k in ring_dirs(u, vv):
                    kk = 1 - (1 - k) * depth
                    ring.append(self.v(cc + d * (rr * kk)))
                rings.append(ring)
                frames.append((cc, t, u, vv, rr))
            tip = self.v(c + t * (rise + 0.02))
        for a, b in zip(rings, rings[1:]):
            for j in range(N_RING):
                j1 = (j + 1) % N_RING
                role = FACE_ROLE[j % len(RIB_FRAC)]
                self.face((a[j], a[j1], b[j1], b[j]), 0, ("crest", "flank", "groove").index(role))
        if dome:
            last = rings[-1]
            for j in range(N_RING):
                j1 = (j + 1) % N_RING
                role = FACE_ROLE[j % len(RIB_FRAC)]
                self.face((last[j], last[j1], tip), 0, ("crest", "flank", "groove").index(role))
        if cap_start:
            first = rings[0]
            self.face(first[::-1], 0, 2)
        # areoles along every crest, staggered rib to rib
        dist = 0.0
        pts = [(f[0], f[2], f[3], f[4], f[1]) for f in frames]
        for (c0, u0, v0, r0, t0), (c1, u1, v1, r1, t1) in zip(pts, pts[1:]):
            seg = (c1 - c0).length
            dist_end = dist + seg
            for rib in range(RIBS):
                stagger = spine_step * 0.5 * (rib % 2)
                s = math.ceil((dist - stagger) / spine_step) * spine_step + stagger
                while s < dist_end:
                    if s >= spine_from:
                        a = (s - dist) / max(seg, 1e-6)
                        c = c0.lerp(c1, a)
                        uu = u0.lerp(u1, a).normalized()
                        vv = v0.lerp(v1, a).normalized()
                        rr = r0 + (r1 - r0) * a
                        th = 2 * math.pi * rib / RIBS
                        d = (uu * math.cos(th) + vv * math.sin(th)).normalized()
                        if rr > 0.18:
                            self.areoles.append((c + d * rr, d, t0.lerp(t1, a).normalized()))
                    s += spine_step
            dist = dist_end

    def spines(self):
        for p, d, t in self.areoles:
            side = d.cross(t).normalized()
            up = t
            base = p - d * 0.03
            tip = p + d * 0.15 + up * 0.06
            b = [self.v(base + side * 0.055), self.v(base + up * 0.055), self.v(base - side * 0.055),
                 self.v(base - up * 0.045)]
            tv = self.v(tip)
            ref = TB(base + (tip - base) * 0.3)
            for i in range(4):
                orient(self.face((b[i], b[(i + 1) % 4], tv), 1), ref)

    def blossom(self, c, axis, size=1.0):
        axis = axis.normalized()
        a = Vector((1, 0, 0)) if abs(axis.x) < 0.9 else Vector((0, 0, 1))
        a = (a - axis * a.dot(axis)).normalized()
        b = axis.cross(a)
        start = len(self.bm.faces)
        for k in range(6):
            ang = 2 * math.pi * k / 6
            d = a * math.cos(ang) + b * math.sin(ang)
            p = d.cross(axis)
            base = c + axis * 0.02 * size
            tip = c + (d * 0.36 + axis * 0.17) * size
            sp = c + (d * 0.19 + p * 0.12 + axis * 0.1) * size
            sm = c + (d * 0.19 - p * 0.12 + axis * 0.1) * size
            top = c + (d * 0.2 + axis * 0.15) * size
            bot = c + (d * 0.18 + axis * 0.05) * size
            vb, vt, vp, vm, vu, vl = (self.v(x) for x in (base, tip, sp, sm, top, bot))
            for f in ((vb, vp, vu), (vp, vt, vu), (vt, vm, vu), (vm, vb, vu)):
                self.face(f, 2, 0)
            for f in ((vb, vl, vp), (vp, vl, vt), (vt, vl, vm), (vm, vl, vb)):
                self.face(f, 2, 1)
        # the heart: a low six-sided dome
        ring = [self.v(c + (a * math.cos(2 * math.pi * k / 6) + b * math.sin(2 * math.pi * k / 6)) * 0.1 * size
                       + axis * 0.1 * size) for k in range(6)]
        low = [self.v(c + (a * math.cos(2 * math.pi * k / 6) + b * math.sin(2 * math.pi * k / 6)) * 0.08 * size)
               for k in range(6)]
        top = self.v(c + axis * 0.17 * size)
        for k in range(6):
            k1 = (k + 1) % 6
            self.heart.append(self.face((ring[k], ring[k1], top), 3))
            self.heart.append(self.face((low[k], low[k1], ring[k1], ring[k]), 3))
        ref = TB(c + axis * 0.05 * size)
        for f in self.heart:
            orient(f, ref)
        self.heart = []


def arm(cx, base_y, out_dir, reach, bend_r, top_y, r0, r1, drop=0.0):
    """A saguaro arm: out from inside the trunk, a quarter bend, straight up.
    Returns stations (centre, tangent, radius)."""
    o = Vector(out_dir).normalized()
    up = Vector((0, 1, 0))
    st = []
    start = Vector((cx, base_y, 0)) + o * 0.25
    p_bend = Vector((cx, base_y - drop, 0)) + o * reach
    st.append((start, o, r0 * 0.95))
    st.append((start.lerp(p_bend, 0.55), (p_bend - start), r0))
    centre = p_bend + up * bend_r
    for s in range(6):
        ang = (math.pi / 2) * s / 5
        p = centre - up * (bend_r * math.cos(ang)) + o * (bend_r * math.sin(ang))
        t = o * math.cos(ang) + up * math.sin(ang)
        st.append((p, t, r0 + (r1 - r0) * s / 5))
    col = centre + o * bend_r
    h = top_y - col.y
    for f in (0.4, 0.78, 1.0):
        st.append((col + up * (h * f) + o * (0.05 * math.sin(f * math.pi)), up, r1 * (1 - 0.05 * f)))
    return st


def cactus():
    cb = Cactus()
    rnd = random.Random(41)
    trunk = []
    ys = (-SINK, 0.2, 1.4, 2.8, 4.2, 5.6, 7.0, 8.1, 8.75)
    rs = (1.06, 1.06, 1.0, 0.97, 0.95, 0.94, 0.93, 0.91, 0.89)
    for y, r in zip(ys, rs):
        x = 0.1 * math.sin(y / 9.0 * math.pi)
        trunk.append((Vector((x, y, 0)), Vector((0.01 * math.cos(y / 9.0 * math.pi), 1, 0)), r * (1 + rnd.uniform(-0.015, 0.015))))
    cb.tube(trunk, cap_start=True, dome=(0.95, 4), spine_from=0.5)
    right = arm(0.0, 3.5, (1, 0, -0.18), 1.35, 1.05, 7.3, 0.6, 0.62, drop=0.1)
    cb.tube(right, cap_start=True, dome=(0.62, 3), spine_from=0.95)
    left = arm(0.0, 4.85, (-0.8, 0, 0.45), 1.1, 0.88, 7.85, 0.5, 0.54, drop=0.06)
    cb.tube(left, cap_start=True, dome=(0.52, 3), spine_from=0.85)
    cb.spines()
    crown = Vector((0.1 * math.sin(8.75 / 9 * math.pi), 8.75, 0))
    for ang, tilt in ((20, 0.55), (150, 0.62), (265, 0.5)):
        d = Vector((math.sin(math.radians(ang)), 0, -math.cos(math.radians(ang))))
        p = crown + d * 0.7 + Vector((0, 0.5, 0))
        cb.blossom(p, (d * tilt + Vector((0, 1, 0))), 1.0)
    rtip = right[-1][0] + Vector((0, 0.5, 0))
    cb.blossom(rtip + Vector((0.18, 0, -0.12)), Vector((0.35, 1, -0.25)), 0.85)
    bmesh.ops.remove_doubles(cb.bm, verts=cb.bm.verts, dist=1e-6)
    role, rib = cb.role, cb.rib
    bmesh.ops.recalc_face_normals(cb.bm, faces=[f for f in cb.bm.faces if f[role] in (0, 2)])
    bmesh.ops.triangulate(cb.bm, faces=cb.bm.faces, quad_method="BEAUTY", ngon_method="BEAUTY")
    cb.bm.normal_update()
    tones = []
    for f in cb.bm.faces:
        up = f.normal.z
        z = f.calc_center_median().z
        ro = f[role]
        if ro == 1:
            c = C_SPINE
        elif ro == 2:
            c = C_PETAL if f[rib] == 0 else C_PETAL_IN
        elif ro == 3:
            c = C_HEART
        elif z < 0.3:
            c = C_BASE
        elif f[rib] == 2:
            c = C_GROOVE if up < 0.75 else C_MID
        elif up > 0.6:
            c = C_TOP
        elif f[rib] == 0:
            c = C_CREST
        else:
            c = C_MID
        tones.append(c)
    body = [f[role] == 0 for f in cb.bm.faces]
    o = link("Cactus", cb.bm)
    pal = tones

    def rule(f):
        return pal[f.index]
    paint(o, rule, smooth=lambda i: body[i])
    return o


# ================================================================ build
PIECES = []
STATS = {}


def report(o, bands=None):
    lo, hi = bounds(o)
    size = hi - lo
    STATS[o.name] = {"triangles": tris(o), "size": [round(size.x, 2), round(size.y, 2), round(size.z, 2)],
                     "sink": SINK, "boxCentreAboveGround": round((hi.y + lo.y) / 2, 3)}
    print(f"{o.name}: {tris(o)} tris, size {size.x:.2f} x {size.y:.2f} x {size.z:.2f}")


for build in ((boulder_round, boulder_slab, boulder_spire) if V1_ROCKS else ()):
    o, bands = build()
    h = bounds(o)[1].y
    paint(o, rock_rule(h, bands))
    weighted_normals(o)
    PIECES.append(o)
    report(o)

cac = cactus()
PIECES.insert(0, cac)
report(cac)

for o in PIECES:
    o.data.name = o.name

for o in scene.objects:
    o.select_set(False)
for o in PIECES:
    o.select_set(True)
bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
                          export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True)
print("exported", GLB)
with open(os.path.join(OUT, "terrain.json"), "w") as fh:
    json.dump(STATS, fh, indent=2)


# ================================================================ review renders
def linearise(o):
    attr = o.data.color_attributes.get("Col")
    arr = np.zeros(len(attr.data) * 4, dtype=np.float32)
    attr.data.foreach_get("color", arr)
    c = arr.reshape(-1, 4)
    rgb = c[:, :3]
    c[:, :3] = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
    attr.data.foreach_set("color", arr)


def flat(o, rgb):
    me = o.data
    attr = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    c = [((x / 255 + 0.055) / 1.055) ** 2.4 for x in rgb]
    attr.data.foreach_set("color", np.tile(np.array([c[0], c[1], c[2], 1.0], dtype=np.float32), len(me.loops)))
    me.color_attributes.active_color = attr


def dummy(at, yaw=0.0):
    """A blocky 5.6-stud player stand-in for scale (R15 proportions)."""
    bm = bmesh.new()
    parts = (  # centre, half size (Roblox axes)
        ((0, 4.95, 0), (0.6, 0.6, 0.6)),     # head
        ((0, 3.3, 0), (1.0, 1.0, 0.5)),      # torso
        ((-1.5, 3.25, 0), (0.48, 1.05, 0.48)),
        ((1.5, 3.25, 0), (0.48, 1.05, 0.48)),
        ((-0.5, 1.15, 0), (0.48, 1.15, 0.48)),
        ((0.5, 1.15, 0), (0.48, 1.15, 0.48)),
    )
    for c, h in parts:
        res = bmesh.ops.create_cube(bm, size=2.0)
        for v in res["verts"]:
            v.co = TB((c[0] + v.co.x * h[0], c[1] + v.co.y * h[1], c[2] + v.co.z * h[2]))
    o = link("Dummy", bm)
    flat(o, DUMMY)
    o.location = TB(at)
    o.rotation_euler[2] = math.radians(yaw)
    return o


def put(o, at, yaw=0.0, scale=1.0, copy=False):
    if copy:
        o = o.copy()
        scene.collection.objects.link(o)
    o.location = TB(at)
    o.rotation_euler[2] = math.radians(yaw)
    o.scale = (scale, scale, scale)
    o.hide_render = False
    return o


def shoot(name, eye, look, lens, size=(1600, 900)):
    scene.render.resolution_x, scene.render.resolution_y = size
    scene.camera = lk.camera("Cam_" + name, eye, look, lens)
    scene.render.filepath = os.path.join(PREVIEWS, name)
    bpy.ops.render.render(write_still=True)
    print("rendered", scene.render.filepath)


def vc_material():
    m = bpy.data.materials.new("VertexColour")
    try:
        m.use_nodes = True
    except AttributeError:
        pass
    nt = m.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    attr = nt.nodes.new("ShaderNodeAttribute")
    attr.attribute_name = "Col"
    attr.attribute_type = "GEOMETRY"
    nt.links.new(attr.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 1.0
    bsdf.inputs["Specular IOR Level"].default_value = 0.0
    return m


def lights():
    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            scene.render.engine = eng
            break
        except TypeError:
            continue
    scene.eevee.taa_render_samples = 48
    scene.view_settings.view_transform = "Standard"
    sd = bpy.data.lights.new("Sun", "SUN")
    sd.energy = 2.6
    sd.angle = math.radians(1.5)
    sun = bpy.data.objects.new("Sun", sd)
    scene.collection.objects.link(sun)
    to_sun = TB((-0.42, 0.78, -0.46)).normalized()  # Roblox: high, from the front left
    sun.rotation_mode = "QUATERNION"
    sun.rotation_quaternion = to_sun.to_track_quat("Z", "Y")
    world = bpy.data.worlds.new("Sky")
    try:
        world.use_nodes = True
    except AttributeError:
        pass
    bg = world.node_tree.nodes.get("Background")
    bg.inputs[0].default_value = (0.50, 0.64, 0.82, 1)
    bg.inputs[1].default_value = 0.75
    scene.world = world


if DO_RENDER:
    os.makedirs(PREVIEWS, exist_ok=True)
    for o in PIECES:
        linearise(o)
    lights()
    scene.render.image_settings.file_format = "JPEG"  # flat colours: ~50 KB a picture
    scene.render.image_settings.quality = 90
    gb = bmesh.new()
    bmesh.ops.create_grid(gb, x_segments=1, y_segments=1, size=120)
    g = link("Ground", gb)
    flat(g, GROUND)
    dm = dummy((0, 0, 0))
    mat = vc_material()
    for o in (g, dm, *PIECES):
        o.data.materials.clear()
        o.data.materials.append(mat)
    cac = PIECES[0]
    if not V1_ROCKS:
        w, h = 5.2, 10.6
        s = max(w, h)
        put(cac, (0, 0, 0), 0)
        put(dm, (-(w / 2 + 1.8), 0, 2.2), 160)
        shoot("terrain_Cactus", (s * 1.05, h * 0.6 + s * 0.3, -s * 2.0), (-0.6, h * 0.42, 0.4), 40)
        put(dm, (w / 2 + 1.8, 0, -2.2), -20)
        shoot("terrain_Cactus_back", (-s * 1.1, h * 0.55 + s * 0.32, s * 1.95), (0.4, h * 0.42, -0.4), 40, (1200, 900))
        sys.exit(0)
    cac, rnd_, slab, spire = PIECES

    # 1. line-up with a player for scale
    put(cac, (15, 0, 0), 0)
    put(dm, (9.6, 0, -1), -15)
    put(rnd_, (2.6, 0, 0), 0)
    put(slab, (-8.2, 0, 0), 0)
    put(spire, (-18.6, 0, 0), 0)
    shoot("terrain_lineup", (-1.6, 11, -52), (-1.8, 3.4, 0), 36, (1800, 760))

    # 2. close-ups, each with the player beside it
    hide = [cac, rnd_, slab, spire]
    for o, w, h, eye_k in ((cac, 5.2, 10.6, 1.0), (rnd_, 7.6, 5.0, 1.15), (slab, 10.0, 3.6, 1.0), (spire, 6.0, 8.6, 1.05)):
        for x in hide:
            x.hide_render = x is not o
        put(o, (0, 0, 0), 0)
        put(dm, (-(w / 2 + 1.8), 0, 2.2), 160)
        s = max(w, h) * eye_k
        shoot(f"terrain_{o.name}", (s * 1.05, h * 0.6 + s * 0.3, -s * 2.0), (-0.6, h * 0.42, 0.4), 40)
        put(dm, (w / 2 + 1.8, 0, -2.2), -20)
        shoot(f"terrain_{o.name}_back", (-s * 1.1, h * 0.55 + s * 0.32, s * 1.95), (0.4, h * 0.42, -0.4), 40, (1200, 900))

    # 3. a small desert scene: the same meshes at several yaws and sizes
    for x in hide:
        x.hide_render = False
    put(cac, (1.5, 0, 7), 30)
    put(cac, (-13, 0, 15), 200, 0.8, copy=True)
    put(cac, (17, 0, 13), 110, 0.65, copy=True)
    put(rnd_, (-6.5, 0, 2.5), 40)
    put(rnd_, (6.5, 0, -3.5), 200, 0.55, copy=True)
    put(slab, (10.5, 0, 5.5), -25)
    put(spire, (-3.5, 0, 13.5), 130)
    put(spire, (-14, 0, 4), 250, 0.6, copy=True)
    put(slab, (-1, 0, -6), 75, 0.45, copy=True)
    put(dm, (1.8, 0, -1.5), 200)
    shoot("terrain_scene", (7, 8.5, -27), (0.5, 3.4, 5), 34, (1800, 900))
    shoot("terrain_scene_top", (2, 30, -16), (1, 0, 6), 30, (1600, 900))
