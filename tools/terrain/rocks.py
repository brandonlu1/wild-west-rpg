"""
Desert rocks v2 for the Wild West RPG, Genshin-style hand-painted look.

User 2026-12-03, on v1 (tools/terrain/terrain.py, flat colour bands): "wtf
our boulders look NOTHING alike these", with five Genshin rock pictures. What
those pictures share, and what this script builds: rocks made of chiselled
angular BLOCKS (stacked plates, leaning slabs, a column with boulders at its
foot, a flat-topped mesa with a layered rim), dark crevices where the blocks
meet, and HAND-PAINTED colour: soft gradients, lighter and warmer on top,
deeper at the foot, dark seams and cracks, thin light strokes along the upper
edges, brushy mottling. Original shapes; only the style is taken.

  Boulder  about 9 x 4.5 x 7: a big flat-topped chunk, a second chunk
           against its back, a slab leaning on its side, shards. Cover.
  Mesa     about 11 x 4.5 x 8.5: a flat-topped pedestal: a fissured stem
           narrowing to the ground under two layered cap plates, a fallen
           piece of the cap and a pebble. Climbable.
  Spire    about 7.5 x 8.5 x 5.5: a faceted column broken into three
           segments, boulders and a slab at its foot, shards. Landmark.

How (all by script, Blender 5.2 headless):
  1 BLOCKS  each block is convex: a box cut by planes (ellipsoid-tangent for
            chunks, a tapered prism for the mesa stem and the column)
  2 UNION   the Manifold boolean joins them exactly: flat faces, crisp edges,
            a few hundred triangles. That IS the game mesh. Cut level at
            -SINK, checked closed and outward (signed volume)
  3 TAGS    every face learns its block and facet: a tone per facet (the
            painted facet-to-facet variation) and, per corner, how high it
            sits in its block (each block lit from above)
  4 PAINT   a Cycles shader paints every TEXEL: height gradient, ochre tops,
            sand on high flat tops, the facet tone, mottling, local ambient
            occlusion for the dark seams, Voronoi edges for cracks (with a
            dent), the Bevel node for the light on upper edges and for
            softly rounded edges. Nothing depends on a sun direction, so a
            rock reads right at any yaw under Roblox's sun
  5 BAKE    colour (1024) and normal (1024, tangent, OpenGL) baked onto the
            mesh itself. Roblox turns the glb's textured material into a
            SurfaceAppearance on import

Origin: the centre of the footprint at ground level; each rock sinks SINK
below it. Roblox centres a MeshPart on its box, so place one at
ground + (0, boxCentreAboveGround, 0) from art/rocks/rocks.json.

Authored in ROBLOX axes (studs, +Y up, -Z ahead), written into Blender as
(-X, Z, Y) (tools/monsters/loftkit.py), exported glTF +Y up.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/terrain/rocks.py -- <out.glb> [render]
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

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "monsters"))
import loftkit as lk  # noqa: E402
import sculptkit as sk  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
GLB = os.path.abspath(ARGS[0]) if ARGS else os.path.join(os.getcwd(), "Rocks.glb")
OUT = os.path.dirname(GLB)
TEX = os.path.join(OUT, "textures")
PREVIEWS = os.path.join(OUT, "previews")
DO_RENDER = "render" in ARGS[1:]
os.makedirs(TEX, exist_ok=True)

SINK = 0.35
MAP = 1024
BAKE_SAMPLES = 16

# ---------------------------------------------------------------- palette (sRGB 0..255)
DEEP_BASE = (120, 60, 46)    # the foot, in the sand's shade
SIDE_LOW = (156, 80, 54)     # lower sides, terracotta
SIDE_HIGH = (198, 116, 72)   # upper sides
TOP = (222, 166, 102)        # up-facing faces, ochre
SAND = (232, 196, 132)       # high flat tops, sand settled on them
SEAM = (86, 42, 38)          # crevices between blocks, cracks
EDGE = (248, 212, 158)       # light caught on upper edges

M_R2B = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0))).to_4x4()
TB = lk.to_blender

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def rgb(c):
    return tuple(x / 255.0 for x in c)


# ================================================================ 1 blocks
def ellipsoid_planes(half, count, seed, spread=(0.88, 1.0), flat_top=None, flat_bottom=None, jitter=0.2, chips=0):
    """Planes (normal, offset) tangent-ish to an ellipsoid: a chiselled chunk.
    `jitter` breaks up the even spacing of the faces, `chips` adds small
    faces knocked off at random corners."""
    rnd = random.Random(seed)
    hx, hy, hz = half
    out = []
    golden = math.pi * (3 - math.sqrt(5))
    off = rnd.uniform(0, 2 * math.pi)
    for i in range(count):
        y = 1 - 2 * (i + 0.5) / count
        r = math.sqrt(max(0.0, 1 - y * y))
        n = Vector((r * math.cos(off + i * golden), y, r * math.sin(off + i * golden)))
        n += Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-1, 1))) * jitter
        n.normalize()
        h = math.sqrt((hx * n.x) ** 2 + (hy * n.y) ** 2 + (hz * n.z) ** 2)
        out.append((n, h * rnd.uniform(*spread)))
    for _ in range(chips):
        n = Vector((rnd.uniform(-1, 1), rnd.uniform(-0.3, 1), rnd.uniform(-1, 1))).normalized()
        h = math.sqrt((hx * n.x) ** 2 + (hy * n.y) ** 2 + (hz * n.z) ** 2)
        out.append((n, h * rnd.uniform(0.8, 0.86)))
    if flat_top is not None:
        out.append((Vector((rnd.uniform(-0.04, 0.04), 1, rnd.uniform(-0.04, 0.04))).normalized(), hy * flat_top))
    if flat_bottom is not None:
        out.append((Vector((0, -1, 0)), hy * flat_bottom))
    return out


def prism_planes(rx, rz, count, seed, flare, top, bottom, top_tilt=(0, 0), bottom_tilt=(0, 0)):
    """A many-sided prism, `flare` > 0 widening upward (a mesa stem), < 0
    narrowing (a column). Tilts lean the top / bottom cut (x, z slope)."""
    rnd = random.Random(seed)
    out = []
    a0 = rnd.uniform(0, 2 * math.pi)
    for k in range(count):
        a = a0 + 2 * math.pi * (k + rnd.uniform(-0.18, 0.18)) / count
        c, s = math.cos(a), math.sin(a)
        n = Vector((c, -flare * rnd.uniform(0.7, 1.3), s)).normalized()
        rad = math.sqrt((rx * c) ** 2 + (rz * s) ** 2) * rnd.uniform(0.94, 1.02)
        out.append((n, rad * Vector((c, 0, s)).normalized().dot(n)))
    tn = Vector((top_tilt[0], 1, top_tilt[1])).normalized()
    bn = Vector((bottom_tilt[0], -1, bottom_tilt[1])).normalized()
    out.append((tn, top * tn.y))
    out.append((bn, bottom * bn.y))
    return out


class Block:
    """A convex block: planes in its own axes, then turned and moved (Roblox
    axes). Keeps its world planes (only those that make a face) and its
    height range, for tagging faces after the union."""

    def __init__(self, planes, centre, rot=(0, 0, 0), box=8.0):
        self.rot = (Matrix.Rotation(math.radians(rot[1]), 3, "Y") @ Matrix.Rotation(math.radians(rot[0]), 3, "X")
                    @ Matrix.Rotation(math.radians(rot[2]), 3, "Z"))
        self.centre = Vector(centre)
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=2 * box)
        for n, d in planes:
            geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
            res = bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-6, plane_co=n * d, plane_no=n, clear_outer=True)
            edges = [e for e in res["geom_cut"] if isinstance(e, bmesh.types.BMEdge) and e.is_valid and e.is_boundary]
            if edges:
                try:
                    bmesh.ops.edgeloop_fill(bm, edges=edges)
                except RuntimeError:
                    bmesh.ops.holes_fill(bm, edges=edges, sides=0)
        live = [sum(1 for v in bm.verts if abs(n.dot(v.co) - d) < 1e-4) >= 3 for n, d in planes]
        m = Matrix.Translation(self.centre) @ self.rot.to_4x4()
        bmesh.ops.transform(bm, matrix=M_R2B @ m, verts=bm.verts)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        zs = [v.co.z for v in bm.verts]
        self.ylo, self.yhi = min(zs), max(zs)
        self.bm = bm
        keep = [i for i, ok in enumerate(live) if ok]
        self.n = np.array([tuple(self.rot @ planes[i][0]) for i in keep])
        self.d = np.array([planes[i][1] for i in keep]) + self.n @ np.array(tuple(self.centre))

    def depth(self, P):
        """max over faces of (n.p - d): < 0 inside, ~0 on the surface."""
        return (P @ self.n.T - self.d).max(axis=1)


# ================================================================ 2 union
def mesh_object(name, bm):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    o = bpy.data.objects.new(name, me)
    scene.collection.objects.link(o)
    return o


def volume(obj):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    v = bm.calc_volume(signed=True)
    bm.free()
    return v


def apply_all(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(obj.evaluated_get(dg))
    old = obj.data
    obj.modifiers.clear()
    obj.data = me
    bpy.data.meshes.remove(old)


def union(name, blocks):
    objs = [mesh_object(f"{name}_part{i}" if i else name, b.bm) for i, b in enumerate(blocks)]
    for b in blocks:
        b.bm.free()
    vols = [volume(o) for o in objs]
    base = objs[0]
    for solver in ("MANIFOLD", "EXACT"):
        backup = base.data.copy()
        for o in objs[1:]:
            m = base.modifiers.new(o.name, "BOOLEAN")
            m.operation, m.solver, m.object = "UNION", solver, o
        apply_all(base)
        vol = volume(base)
        good = max(vols) * 0.97 <= vol <= sum(vols) * 1.03
        sk.log(f"{name}: union ({solver}) volume {vol:.1f}, blocks {sum(vols):.1f} {'ok' if good else 'REJECTED'}")
        if good:
            bpy.data.meshes.remove(backup)
            break
        bad = base.data
        base.data = backup
        bpy.data.meshes.remove(bad)
    else:
        raise RuntimeError(f"{name}: no boolean solver gave a sound union")
    for o in objs[1:]:
        bpy.data.objects.remove(o)
    base.data.name = name

    # level cut at -SINK, closed again, normals outward
    bm = bmesh.new()
    bm.from_mesh(base.data)
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    res = bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-6, plane_co=TB((0, -SINK, 0)), plane_no=TB((0, -1, 0)),
                                 clear_outer=True)
    edges = [e for e in res["geom_cut"] if isinstance(e, bmesh.types.BMEdge) and e.is_valid and e.is_boundary]
    if edges:
        try:
            bmesh.ops.edgeloop_fill(bm, edges=edges)
        except RuntimeError:
            bmesh.ops.holes_fill(bm, edges=edges, sides=0)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-5)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bm.calc_volume(signed=True) < 0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    open_edges = sum(1 for e in bm.edges if not e.is_manifold)
    bm.to_mesh(base.data)
    bm.free()
    for p in base.data.polygons:
        p.use_smooth = False
    sk.log(f"{name}: {lk.triangles(base)} triangles, volume {volume(base):.1f}, open edges {open_edges}")
    return base


# ================================================================ 3 tags
def tag(obj, blocks, seed):
    """FACE 'facet': a tone per block facet (and per block). CORNER 'lh': the
    height within the face's block, 0 at its foot, 1 at its top."""
    me = obj.data
    nf = len(me.polygons)
    C = np.empty(nf * 3)
    me.polygons.foreach_get("center", C)
    C = C.reshape(-1, 3)
    C = np.stack((-C[:, 0], C[:, 2], C[:, 1]), axis=1)
    D = np.stack([b.depth(C) for b in blocks], axis=1)
    own = D.argmin(axis=1)
    rng = np.random.default_rng(seed)
    block_tone = rng.uniform(0.93, 1.06, len(blocks))
    facet = np.empty(nf)
    for bi, b in enumerate(blocks):
        idx = np.where(own == bi)[0]
        if not len(idx):
            continue
        S = C[idx] @ b.n.T - b.d
        pl = S.argmax(axis=1)
        on = np.abs(S[np.arange(len(idx)), pl]) < 0.02
        for j, f in enumerate(idx):
            k = int(pl[j]) if on[j] else -1
            facet[f] = block_tone[bi] * np.random.default_rng([seed, bi, k + 1]).uniform(0.92, 1.08)
    a = me.attributes.new("facet", "FLOAT", "FACE")
    a.data.foreach_set("value", facet.astype(np.float32))

    nl = len(me.loops)
    lv = np.empty(nl, dtype=np.int64)
    me.loops.foreach_get("vertex_index", lv)
    co = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("co", co)
    y = co.reshape(-1, 3)[:, 2][lv]
    tot = np.empty(nf, dtype=np.int64)
    me.polygons.foreach_get("loop_total", tot)
    lown = np.repeat(own, tot)
    lo = np.array([b.ylo for b in blocks])[lown]
    hi = np.array([b.yhi for b in blocks])[lown]
    lh = np.clip((y - lo) / np.maximum(hi - lo, 1e-3), 0, 1)
    a = me.attributes.new("lh", "FLOAT", "CORNER")
    a.data.foreach_set("value", lh.astype(np.float32))


# ================================================================ 4 paint (a Cycles shader, baked per texel)
class Graph:
    """Small helper for building shader node graphs by code. Inputs may be
    sockets, numbers or 3-tuples."""

    def __init__(self, mat):
        mat.use_nodes = True
        self.nt = mat.node_tree
        self.nodes = self.nt.nodes

    def feed(self, value, socket):
        if isinstance(value, (int, float)):
            socket.default_value = value
        elif isinstance(value, tuple):
            n = len(socket.default_value)
            socket.default_value = (tuple(value) + (1.0,))[:n] if n == 4 else tuple(value)[:n]
        else:
            self.nt.links.new(value, socket)

    def node(self, kind, **props):
        n = self.nodes.new(kind)
        for k, v in props.items():
            setattr(n, k, v)
        return n

    def math(self, op, a, b=0.0):
        n = self.node("ShaderNodeMath", operation=op)
        self.feed(a, n.inputs[0])
        self.feed(b, n.inputs[1])
        return n.outputs[0]

    def ss(self, e0, e1, x):
        """smoothstep from e0 to e1 (e0 > e1 gives the falling step)."""
        n = self.node("ShaderNodeMapRange", interpolation_type="SMOOTHSTEP", clamp=True)
        self.feed(x, n.inputs[0])
        lo, hi, a, b = (e0, e1, 0.0, 1.0) if e0 < e1 else (e1, e0, 1.0, 0.0)
        n.inputs[1].default_value, n.inputs[2].default_value = lo, hi
        n.inputs[3].default_value, n.inputs[4].default_value = a, b
        return n.outputs[0]

    def vec(self, op, a, b=None, scale=None):
        n = self.node("ShaderNodeVectorMath", operation=op)
        self.feed(a, n.inputs[0])
        if b is not None:
            self.feed(b, n.inputs[1])
        if scale is not None:
            self.feed(scale, n.inputs["Scale"])
        return n.outputs["Value"] if op == "DOT_PRODUCT" else n.outputs["Vector"]

    def lerp(self, a, b, t):
        return self.vec("ADD", a, self.vec("SCALE", self.vec("SUBTRACT", b, a), scale=t))

    def noise(self, vector, scale, detail=2.0, rough=0.5):
        n = self.node("ShaderNodeTexNoise")
        self.feed(vector, n.inputs["Vector"])
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail
        n.inputs["Roughness"].default_value = rough
        return n.outputs["Fac"]

    def attr(self, name):
        return self.node("ShaderNodeAttribute", attribute_name=name).outputs["Fac"]

    def split(self, v):
        n = self.node("ShaderNodeSeparateXYZ")
        self.feed(v, n.inputs[0])
        return n.outputs["X"], n.outputs["Y"], n.outputs["Z"]


def paint_material(name, height, sand_from, crack_cell, crack_amount, seed):
    m = bpy.data.materials.new(name + "_paint")
    g = Graph(m)
    bsdf = g.nodes["Principled BSDF"]
    tc = g.node("ShaderNodeTexCoord")
    pos, nrm = tc.outputs["Object"], tc.outputs["Normal"]
    _, _, z = g.split(pos)
    _, _, nz = g.split(nrm)
    h = g.math("DIVIDE", g.math("ADD", z, SINK), height + SINK)
    off = (seed * 3.17, seed * 1.31, seed * 2.03)
    p = g.vec("ADD", pos, off)

    # cracks: Voronoi cell edges, cells stretched upright, only on the sides and where a mask lets them
    cx, cy, cz = crack_cell
    vor = g.node("ShaderNodeTexVoronoi", feature="DISTANCE_TO_EDGE", voronoi_dimensions="3D")
    g.feed(g.vec("MULTIPLY", p, (1 / cx, 1 / cz, 1 / cy)), vor.inputs["Vector"])
    vor.inputs["Scale"].default_value = 1.0
    line = g.ss(0.035, 0.0, g.math("MULTIPLY", vor.outputs["Distance"], min(cx, cz)))
    mask = g.ss(0.62 - 0.2 * crack_amount, 0.7 - 0.2 * crack_amount, g.noise(g.vec("SCALE", p, scale=0.32), 1.0))
    side = g.ss(0.8, 0.5, g.math("ABSOLUTE", nz))
    crack = g.math("MULTIPLY", g.math("MULTIPLY", line, mask), side)

    # rounded edges and the light on them; local occlusion for seams
    bev = g.node("ShaderNodeBevel", samples=12)
    bev.inputs["Radius"].default_value = 0.07
    geo = g.node("ShaderNodeNewGeometry")
    bend = g.vec("DOT_PRODUCT", bev.outputs["Normal"], geo.outputs["Normal"])
    edge = g.ss(0.995, 0.93, bend)
    _, _, bz = g.split(bev.outputs["Normal"])
    ao = g.node("ShaderNodeAmbientOcclusion", samples=16, only_local=True)
    ao.inputs["Distance"].default_value = 0.6
    ao_v = ao.outputs["AO"]
    cavity = g.ss(0.95, 0.5, ao_v)
    edge = g.math("MULTIPLY", g.math("MULTIPLY", edge, g.ss(0.8, 0.95, ao_v)), g.ss(-0.2, 0.35, bz))
    edge = g.math("MULTIPLY", edge, g.math("SUBTRACT", 1.0, crack))

    # colour, in sRGB numbers (a gamma node turns it linear at the end)
    col = g.lerp(rgb(SIDE_LOW), rgb(SIDE_HIGH), g.ss(0.12, 0.85, h))
    col = g.lerp(col, rgb(DEEP_BASE), g.ss(0.16, 0.0, h))
    col = g.lerp(col, rgb(TOP), g.ss(0.45, 0.8, nz))
    sandy = g.math("MULTIPLY", g.ss(0.8, 0.93, nz), g.ss(sand_from, sand_from + 0.18, h))
    sandy = g.math("MULTIPLY", sandy, g.ss(0.38, 0.55, g.noise(g.vec("SCALE", p, scale=0.7), 1.0, 3.0)))
    col = g.lerp(col, rgb(SAND), sandy)
    shade = g.math("MULTIPLY", g.attr("facet"), g.math("ADD", 0.9, g.math("MULTIPLY", g.attr("lh"), 0.16)))
    m1 = g.math("SUBTRACT", g.noise(p, 0.45, 2.0), 0.5)
    m2 = g.math("SUBTRACT", g.noise(g.vec("MULTIPLY", p, (1.6, 1.6, 0.7)), 1.0, 3.0, 0.6), 0.5)
    shade = g.math("MULTIPLY", shade, g.math("ADD", 1.0, g.math("ADD", g.math("MULTIPLY", m1, 0.22), g.math("MULTIPLY", m2, 0.14))))
    col = g.vec("SCALE", col, scale=shade)
    dark = g.math("MINIMUM", g.math("ADD", g.math("MULTIPLY", cavity, 0.8), g.math("MULTIPLY", crack, 0.92)), 1.0)
    col = g.lerp(col, rgb(SEAM), dark)
    col = g.lerp(col, rgb(EDGE), g.math("MULTIPLY", edge, 0.85))
    gam = g.node("ShaderNodeGamma")
    g.feed(col, gam.inputs["Color"])
    gam.inputs["Gamma"].default_value = 2.2
    g.feed(gam.outputs["Color"], bsdf.inputs["Base Color"])

    # surface: rounded edges, cracks pressed in
    bump = g.node("ShaderNodeBump", invert=True)
    bump.inputs["Strength"].default_value = 1.0
    bump.inputs["Distance"].default_value = 0.05
    g.feed(crack, bump.inputs["Height"])
    g.feed(bev.outputs["Normal"], bump.inputs["Normal"])
    g.feed(bump.outputs["Normal"], bsdf.inputs["Normal"])
    bsdf.inputs["Roughness"].default_value = 0.92
    return m


# ================================================================ 5 bake
def bake(obj, paint):
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = BAKE_SAMPLES
    obj.data.materials.clear()
    obj.data.materials.append(paint)
    nt = paint.node_tree
    images = {}
    for suffix, colour in (("Color", True), ("Normal", False)):
        img = bpy.data.images.new(f"{obj.name}_{suffix}", MAP, MAP, alpha=False)
        if not colour:
            img.colorspace_settings.name = "Non-Color"
        img.filepath_raw = os.path.join(TEX, f"{obj.name}_{suffix}.png")
        img.file_format = "PNG"
        node = nt.nodes.new("ShaderNodeTexImage")
        node.image = img
        images[suffix] = (img, node)
    for o in scene.objects:
        o.select_set(o is obj)
    bpy.context.view_layer.objects.active = obj
    for suffix, kind, kw in (("Color", "DIFFUSE", {"pass_filter": {"COLOR"}}), ("Normal", "NORMAL", {"normal_space": "TANGENT"})):
        img, node = images[suffix]
        for n in nt.nodes:
            n.select = False
        node.select = True
        nt.nodes.active = node
        bpy.ops.object.bake(type=kind, use_selected_to_active=False, margin=12, **kw)
        img.save()
        sk.log(f"{obj.name}: baked {suffix.lower()}")

    # the game material: just the two maps
    m = bpy.data.materials.new(obj.name)
    g = Graph(m)
    bsdf = g.nodes["Principled BSDF"]
    tex_c = g.node("ShaderNodeTexImage")
    tex_c.image = images["Color"][0]
    tex_n = g.node("ShaderNodeTexImage")
    tex_n.image = images["Normal"][0]
    nmap = g.node("ShaderNodeNormalMap")
    g.feed(tex_c.outputs["Color"], bsdf.inputs["Base Color"])
    g.feed(tex_n.outputs["Color"], nmap.inputs["Color"])
    g.feed(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    bsdf.inputs["Roughness"].default_value = 0.92
    bsdf.inputs["Metallic"].default_value = 0.0
    try:
        bsdf.inputs["Specular IOR Level"].default_value = 0.2
    except KeyError:
        pass
    obj.data.materials.clear()
    obj.data.materials.append(m)


# ================================================================ the rocks
def boulder():
    E = ellipsoid_planes
    return [
        Block(E((3.1, 2.4, 2.7), 14, 101, (0.86, 1.0), flat_top=0.82, jitter=0.38, chips=4), (0, 1.75, 0), (4, 20, -3)),
        Block(E((1.9, 1.6, 1.7), 11, 105, (0.88, 1.0), jitter=0.32, chips=2), (-2.6, 1.1, 1.4), (6, -30, -10)),
        Block(E((0.5, 1.7, 1.8), 10, 102, (0.92, 1.0)), (3.2, 1.35, 0.4), (0, 10, 18)),
        Block(E((0.75, 0.6, 0.65), 9, 106), (3.4, 0.25, -2.0), (10, 30, 20)),
        Block(E((0.5, 0.45, 0.5), 8, 107), (-3.7, 0.2, -0.7), (-12, 0, 15)),
        Block(E((0.45, 0.28, 0.4), 8, 108, flat_top=0.8), (1.1, 0.0, -3.3), (0, 40, 6)),
    ]


def mesa():
    E = ellipsoid_planes
    return [
        Block(prism_planes(2.9, 2.5, 9, 201, flare=0.3, top=1.75, bottom=-2.1), (0, 1.55, 0), (0, 0, 0)),
        Block(E((3.7, 0.42, 3.2), 14, 202, (0.94, 1.0), flat_top=0.78, flat_bottom=0.8), (0.1, 3.15, -0.05), (0, 8, 1)),
        Block(E((4.5, 0.5, 3.95), 15, 203, (0.94, 1.0), flat_top=0.76, flat_bottom=0.8), (-0.15, 3.66, 0.1), (1.5, -6, -1)),
        Block(E((1.1, 0.42, 0.9), 9, 204, (0.9, 1.0), flat_top=0.8), (4.7, 0.15, 1.7), (8, 35, 14)),
        Block(E((0.5, 0.35, 0.45), 8, 205), (-4.2, 0.1, -2.3), (0, 20, -10)),
    ]


def spire():
    E = ellipsoid_planes
    return [
        # the column: three segments of one faceted prism, fractured and nudged
        Block(prism_planes(1.95, 1.65, 7, 301, flare=-0.07, top=1.6, bottom=-2.2, top_tilt=(0.12, -0.05)), (0, 1.6, 0)),
        Block(prism_planes(1.75, 1.5, 7, 302, flare=-0.06, top=1.45, bottom=-1.55, top_tilt=(-0.1, 0.08),
                           bottom_tilt=(-0.12, 0.05)), (0.15, 4.65, -0.05), (2, 22, -3)),
        Block(prism_planes(1.55, 1.35, 7, 303, flare=-0.09, top=1.05, bottom=-1.0, top_tilt=(0.42, 0.18),
                           bottom_tilt=(0.1, -0.08)), (0.05, 6.95, 0.05), (-2, 48, 3)),
        # boulders and a slab leaning on its foot, shards
        Block(E((1.5, 1.25, 1.3), 11, 304), (1.95, 0.75, -0.95), (5, 20, -8)),
        Block(E((1.2, 1.0, 1.1), 10, 305), (-1.85, 0.6, 1.05), (0, -15, 6)),
        Block(E((0.45, 1.9, 1.3), 10, 306, (0.92, 1.0)), (-2.15, 1.7, -0.9), (0, -20, -15)),
        Block(E((0.55, 0.5, 0.5), 8, 307), (3.3, 0.2, 0.9), (10, 0, -12)),
        Block(E((0.4, 0.3, 0.4), 8, 308), (-3.2, 0.1, -2.4), (0, 30, 18)),
    ]


ROCKS = (
    # name, blocks, crack cell (x, y, z studs), crack amount, sand from (fraction of height), seed
    ("Boulder", boulder, (1.8, 3.6, 1.8), 0.65, 0.55, 11),
    ("Mesa", mesa, (1.3, 6.0, 1.3), 0.7, 0.6, 12),
    ("Spire", spire, (1.8, 3.2, 1.8), 0.5, 0.5, 13),
)

ROCK_OBJS, STATS = [], {}
for name, make, cell, amount, sand_from, seed in ROCKS:
    blocks = make()
    rock = union(name, blocks)
    tag(rock, blocks, seed)
    sk.unwrap(rock, margin=0.01)
    pts = np.array([lk.to_roblox(v.co) for v in rock.data.vertices])
    lo, hi = pts.min(axis=0), pts.max(axis=0)
    bake(rock, paint_material(name, float(hi[1]), sand_from, cell, amount, seed))
    rock.hide_render = True
    ROCK_OBJS.append(rock)
    STATS[name] = {"triangles": lk.triangles(rock), "size": [round(float(x), 2) for x in hi - lo], "sink": SINK,
                   "boxCentreAboveGround": round(float(hi[1] + lo[1]) / 2, 3),
                   "maps": [f"{name}_Color.png", f"{name}_Normal.png"], "mapSize": MAP}
    print(f"{name}: {STATS[name]}")

for o in scene.objects:
    o.select_set(o in ROCK_OBJS)
bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
                          export_image_format="AUTO")
print("exported", GLB)
with open(os.path.join(OUT, "rocks.json"), "w") as fh:
    json.dump(STATS, fh, indent=2)


# ================================================================ review renders
def dummy(at, yaw=0.0):
    bm = bmesh.new()
    for c, h in (((0, 4.95, 0), (0.6, 0.6, 0.6)), ((0, 3.3, 0), (1.0, 1.0, 0.5)), ((-1.5, 3.25, 0), (0.48, 1.05, 0.48)),
                 ((1.5, 3.25, 0), (0.48, 1.05, 0.48)), ((-0.5, 1.15, 0), (0.48, 1.15, 0.48)),
                 ((0.5, 1.15, 0), (0.48, 1.15, 0.48))):
        res = bmesh.ops.create_cube(bm, size=2.0)
        for v in res["verts"]:
            v.co = TB((c[0] + v.co.x * h[0], c[1] + v.co.y * h[1], c[2] + v.co.z * h[2]))
    me = bpy.data.meshes.new("Dummy")
    bm.to_mesh(me)
    bm.free()
    me.materials.append(sk.flat_material("DummyMat", (120, 132, 156), 0.8))
    o = bpy.data.objects.new("Dummy", me)
    scene.collection.objects.link(o)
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


if DO_RENDER:
    os.makedirs(PREVIEWS, exist_ok=True)
    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            scene.render.engine = eng
            break
        except TypeError:
            continue
    scene.eevee.taa_render_samples = 48
    scene.view_settings.view_transform = "Standard"
    scene.render.image_settings.file_format = "JPEG"
    scene.render.image_settings.quality = 90
    sd = bpy.data.lights.new("Sun", "SUN")
    sd.energy = 2.8
    sd.angle = math.radians(1.5)
    sun = bpy.data.objects.new("Sun", sd)
    scene.collection.objects.link(sun)
    sun.rotation_mode = "QUATERNION"
    sun.rotation_quaternion = TB((-0.42, 0.78, -0.46)).normalized().to_track_quat("Z", "Y")
    world = bpy.data.worlds.new("Sky")
    try:
        world.use_nodes = True
    except AttributeError:
        pass
    bg = world.node_tree.nodes.get("Background")
    bg.inputs[0].default_value = (0.50, 0.64, 0.82, 1)
    bg.inputs[1].default_value = 0.8
    scene.world = world
    gb = bmesh.new()
    bmesh.ops.create_grid(gb, x_segments=1, y_segments=1, size=120)
    gm = bpy.data.meshes.new("Ground")
    gb.to_mesh(gm)
    gb.free()
    gm.materials.append(sk.flat_material("GroundMat", (226, 196, 146), 0.95))
    g = bpy.data.objects.new("Ground", gm)
    scene.collection.objects.link(g)

    bld, msa, spr = ROCK_OBJS
    dm = dummy((0, 0, 0))
    put(bld, (11, 0, 0))
    put(dm, (5.0, 0, -1), -15)
    put(msa, (-1.5, 0, 0))
    put(spr, (-12.5, 0, 0))
    shoot("rocks_lineup", (-1.0, 10, -44), (-0.8, 3.2, 0), 36, (1800, 760))

    for o, w, h in ((bld, 9.3, 4.5), (msa, 10.8, 4.5), (spr, 7.7, 8.5)):
        for x in ROCK_OBJS:
            x.hide_render = x is not o
        put(o, (0, 0, 0))
        put(dm, (-(w / 2 + 1.8), 0, 2.2), 160)
        s = max(w, h)
        shoot(f"rocks_{o.name}", (s * 0.95, h * 0.55 + s * 0.3, -s * 1.9), (-0.5, h * 0.45, 0.4), 38)
        put(dm, (w / 2 + 1.8, 0, -2.2), -20)
        shoot(f"rocks_{o.name}_back", (-s * 1.05, h * 0.5 + s * 0.32, s * 1.85), (0.4, h * 0.45, -0.4), 38, (1200, 900))
        put(dm, (-(w / 2 + 6), 0, 6), 160)
        shoot(f"rocks_{o.name}_close", (s * 0.42, h * 0.75 + s * 0.1, -s * 0.9), (0, h * 0.5, 0), 40, (1200, 900))

    for x in ROCK_OBJS:
        x.hide_render = False
    put(bld, (-6, 0, 3), 40)
    put(bld, (7, 0, -4), 200, 0.55, copy=True)
    put(msa, (9, 0, 7), -25)
    put(spr, (-2, 0, 13), 130)
    put(spr, (-14, 0, 6), 250, 0.6, copy=True)
    put(msa, (-1, 0, -7), 75, 0.4, copy=True)
    put(dm, (1.8, 0, -1.5), 200)
    shoot("rocks_scene", (7, 8.5, -27), (0.5, 3.2, 4), 34, (1800, 900))
