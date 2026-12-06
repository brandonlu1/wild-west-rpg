"""
Shared kit for the painted desert props (tools/terrain): blocks, the exact
union, face tags, the paint shader, the bake, tiling, and the rock shapes.
Used by rocks.py (the rocks), breakables.py (the thrown boulder and the
pre-broken pieces) and plants.py (cactus and shrubs). Importing it reads the
same command line as the script that imports it: <out.glb> [args].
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
# the rock colours as one set; paint_material takes another for granite or lava rock
DESERT = dict(deep=DEEP_BASE, low=SIDE_LOW, high=SIDE_HIGH, top=TOP, sand=SAND, seam=SEAM, edge=EDGE)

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

    def __init__(self, planes, centre, rot=(0, 0, 0), box=None):
        if box is None:
            box = max(8.0, 2.5 * max(abs(d) for _, d in planes))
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


def union(name, blocks, cut=True):
    """Exact union of convex blocks, cut level at -SINK (cut=False: a rock that
    flies, kept whole), closed, triangulated, normals outward."""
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
    if cut:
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
    left = [e for e in bm.edges if e.is_boundary]  # a cut through many small loops (smooth sand) can leave some open
    if left:
        bmesh.ops.holes_fill(bm, edges=left, sides=0)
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
    smooth = np.array([getattr(b, "smooth", False) for b in blocks])  # cliffkit.SandApron: soft sand, not facets
    for bi, b in enumerate(blocks):
        idx = np.where(own == bi)[0]
        if not len(idx):
            continue
        if smooth[bi]:
            facet[idx] = block_tone[bi]  # one tone: per-face tones would draw the triangles
            continue
        S = C[idx] @ b.n.T - b.d
        pl = S.argmax(axis=1)
        on = np.abs(S[np.arange(len(idx)), pl]) < 0.02
        for j, f in enumerate(idx):
            k = int(pl[j]) if on[j] else -1
            facet[f] = block_tone[bi] * np.random.default_rng([seed, bi, k + 1]).uniform(0.92, 1.08)
    a = me.attributes.new("facet", "FLOAT", "FACE")
    a.data.foreach_set("value", facet.astype(np.float32))
    me.polygons.foreach_set("use_smooth", smooth[own])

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


FRESH_LOW = (190, 112, 72)   # a fresh break: unweathered sandstone, lighter and warmer
FRESH_HIGH = (226, 156, 104)


def paint_material(name, height, sand_from, crack_cell, crack_amount, seed, S=1.0, strata=0.0, fresh=False,
                   pattern_S=None, palette=None):
    """S scales every brush size (studs) for big pieces; pattern_S (default S)
    scales only where the noise patterns fall (which cracks show, mottling,
    sand), so broken pieces can paint with a wider brush and still put their
    cracks exactly where the whole rock has them. strata > 0 paints
    horizontal rock bands that tall, on the sides. fresh=True reads the FACE
    attribute 'fresh' (1 on the faces a break opened): those get clean,
    lighter stone with a fine grain, no cracks and no sand. palette: the
    colour set (DESERT unless given)."""
    pal = palette or DESERT
    m = bpy.data.materials.new(name + "_paint")
    g = Graph(m)
    P = S if pattern_S is None else pattern_S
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
    line = g.ss(0.035 * S, 0.0, g.math("MULTIPLY", vor.outputs["Distance"], min(cx, cz)))
    mask = g.ss(0.62 - 0.2 * crack_amount, 0.7 - 0.2 * crack_amount, g.noise(g.vec("SCALE", p, scale=0.32 / P), 1.0))
    side = g.ss(0.8, 0.5, g.math("ABSOLUTE", nz))
    crack = g.math("MULTIPLY", g.math("MULTIPLY", line, mask), side)
    if fresh:
        weathered = g.math("SUBTRACT", 1.0, g.attr("fresh"))
        crack = g.math("MULTIPLY", crack, weathered)

    # rounded edges and the light on them; local occlusion for seams
    bev = g.node("ShaderNodeBevel", samples=12)
    bev.inputs["Radius"].default_value = 0.07 * S
    geo = g.node("ShaderNodeNewGeometry")
    bend = g.vec("DOT_PRODUCT", bev.outputs["Normal"], geo.outputs["Normal"])
    edge = g.ss(0.995, 0.93, bend)
    _, _, bz = g.split(bev.outputs["Normal"])
    ao = g.node("ShaderNodeAmbientOcclusion", samples=16, only_local=True)
    ao.inputs["Distance"].default_value = 0.6 * S
    ao_v = ao.outputs["AO"]
    cavity = g.ss(0.95, 0.5, ao_v)
    edge = g.math("MULTIPLY", g.math("MULTIPLY", edge, g.ss(0.8, 0.95, ao_v)), g.ss(-0.2, 0.35, bz))
    edge = g.math("MULTIPLY", edge, g.math("SUBTRACT", 1.0, crack))
    if fresh:
        # a break face lies flush on its neighbour's while baking: no occlusion or edge light there
        cavity = g.math("MULTIPLY", cavity, weathered)
        edge = g.math("MULTIPLY", edge, weathered)

    # colour, in sRGB numbers (a gamma node turns it linear at the end)
    col = g.lerp(rgb(pal["low"]), rgb(pal["high"]), g.ss(0.12, 0.85, h))
    col = g.lerp(col, rgb(pal["deep"]), g.ss(0.16, 0.0, h))
    col = g.lerp(col, rgb(pal["top"]), g.ss(0.45, 0.8, nz))
    sandy = g.math("MULTIPLY", g.ss(0.8, 0.93, nz), g.ss(sand_from, sand_from + 0.18, h))
    sandy = g.math("MULTIPLY", sandy, g.ss(0.38, 0.55, g.noise(g.vec("SCALE", p, scale=0.7 / P), 1.0, 3.0)))
    if fresh:
        sandy = g.math("MULTIPLY", sandy, weathered)
    col = g.lerp(col, rgb(pal["sand"]), sandy)
    shade = g.math("MULTIPLY", g.attr("facet"), g.math("ADD", 0.9, g.math("MULTIPLY", g.attr("lh"), 0.16)))
    m1 = g.math("SUBTRACT", g.noise(p, 0.45 / P, 2.0), 0.5)
    m2 = g.math("SUBTRACT", g.noise(g.vec("MULTIPLY", p, (1.6, 1.6, 0.7)), 1.0 / P, 3.0, 0.6), 0.5)
    shade = g.math("MULTIPLY", shade, g.math("ADD", 1.0, g.math("ADD", g.math("MULTIPLY", m1, 0.22), g.math("MULTIPLY", m2, 0.14))))
    if strata > 0:
        # irregular bands: noise that changes fast going up, slowly sideways (so bands
        # of uneven width that wander), two tones, sides only
        bands = g.noise(g.vec("MULTIPLY", p, (0.018, 0.018, 1.0 / strata)), 1.0, 1.0, 0.5)
        band = g.ss(0.44, 0.56, bands)
        shade = g.math("MULTIPLY", shade, g.math("ADD", 1.0, g.math("MULTIPLY", g.math("MULTIPLY", g.math("SUBTRACT", band, 0.5), side), 0.13)))
    col = g.vec("SCALE", col, scale=shade)
    if fresh:
        grain = g.noise(g.vec("SCALE", p, scale=1.0), 9.0 / S, 2.0, 0.7)
        inner = g.lerp(rgb(FRESH_LOW), rgb(FRESH_HIGH), g.ss(0.15, 0.95, h))
        inner = g.vec("SCALE", inner, scale=g.math("ADD", 0.88, g.math("MULTIPLY", grain, 0.24)))
        col = g.lerp(col, inner, g.attr("fresh"))
    dark = g.math("MINIMUM", g.math("ADD", g.math("MULTIPLY", cavity, 0.8), g.math("MULTIPLY", crack, 0.92)), 1.0)
    col = g.lerp(col, rgb(pal["seam"]), dark)
    col = g.lerp(col, rgb(pal["edge"]), g.math("MULTIPLY", edge, 0.85))
    gam = g.node("ShaderNodeGamma")
    g.feed(col, gam.inputs["Color"])
    gam.inputs["Gamma"].default_value = 2.2
    g.feed(gam.outputs["Color"], bsdf.inputs["Base Color"])

    # surface: rounded edges, cracks pressed in
    bump = g.node("ShaderNodeBump", invert=True)
    bump.inputs["Strength"].default_value = 1.0
    bump.inputs["Distance"].default_value = 0.05 * S
    g.feed(crack, bump.inputs["Height"])
    if fresh:
        flat = g.vec("ADD", g.vec("SCALE", bev.outputs["Normal"], scale=weathered),
                     g.vec("SCALE", geo.outputs["Normal"], scale=g.attr("fresh")))
        g.feed(flat, bump.inputs["Normal"])
    else:
        g.feed(bev.outputs["Normal"], bump.inputs["Normal"])
    g.feed(bump.outputs["Normal"], bsdf.inputs["Normal"])
    bsdf.inputs["Roughness"].default_value = 0.92
    return m


# ================================================================ 5 bake
def bake(obj, paint, high=None, size=None, normal=True):
    """Bake `paint` onto obj's own surface, or (with `high`) from the full
    painted mesh onto obj, a tile cut from it: the shader then sees the whole
    rock (occlusion, edges) and the paint runs across the tile joins."""
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = BAKE_SAMPLES
    if high is None:
        obj.data.materials.clear()
        obj.data.materials.append(paint)
        nt = paint.node_tree
    else:
        high.data.materials.clear()
        high.data.materials.append(paint)
        target = bpy.data.materials.new(obj.name + "_target")
        target.use_nodes = True
        obj.data.materials.clear()
        obj.data.materials.append(target)
        nt = target.node_tree
    size = size or MAP
    passes = (("Color", True), ("Normal", False)) if normal else (("Color", True),)
    images = {}
    for suffix, colour in passes:
        img = bpy.data.images.new(f"{obj.name}_{suffix}", size, size, alpha=False)
        if not colour:
            img.colorspace_settings.name = "Non-Color"
        img.filepath_raw = os.path.join(TEX, f"{obj.name}_{suffix}.png")
        img.file_format = "PNG"
        node = nt.nodes.new("ShaderNodeTexImage")
        node.image = img
        images[suffix] = (img, node)
    for o in scene.objects:
        o.select_set(o is obj or o is high)
    bpy.context.view_layer.objects.active = obj
    reach = {} if high is None else {"use_selected_to_active": True, "cage_extrusion": 0.08, "max_ray_distance": 0.3}
    for suffix, kind, kw in (("Color", "DIFFUSE", {"pass_filter": {"COLOR"}}), ("Normal", "NORMAL", {"normal_space": "TANGENT"})):
        if suffix not in images:
            continue
        img, node = images[suffix]
        for n in nt.nodes:
            n.select = False
        node.select = True
        nt.nodes.active = node
        bpy.ops.object.bake(type=kind, **({"use_selected_to_active": False} | reach), margin=12, **kw)
        img.save()
        sk.log(f"{obj.name}: baked {suffix.lower()}")

    # the game material: just the two maps
    m = bpy.data.materials.new(obj.name)
    g = Graph(m)
    bsdf = g.nodes["Principled BSDF"]
    tex_c = g.node("ShaderNodeTexImage")
    tex_c.image = images["Color"][0]
    g.feed(tex_c.outputs["Color"], bsdf.inputs["Base Color"])
    if "Normal" in images:
        tex_n = g.node("ShaderNodeTexImage")
        tex_n.image = images["Normal"][0]
        nmap = g.node("ShaderNodeNormalMap")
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


# ================================================================ big-piece helpers
def drop_bottom(obj):
    """Delete the level cap under the sand: never seen, would take texture space."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    floor = TB((0, -SINK, 0)).z + 1e-3
    gone = [f for f in bm.faces if f.normal.z < -0.99 and all(v.co.z < floor for v in f.verts)]
    bmesh.ops.delete(bm, geom=gone, context="FACES")
    bm.to_mesh(obj.data)
    bm.free()
    sk.log(f"{obj.name}: dropped {len(gone)} faces under the sand")


def split_tiles(rock, name, nx, nz):
    """Cut the rock into nx x nz tiles (Roblox x, z) with the same origin; the
    cuts stay open (inside the rock, never seen)."""
    P = np.array([lk.to_roblox(v.co) for v in rock.data.vertices])
    xs = np.linspace(P[:, 0].min(), P[:, 0].max(), nx + 1)
    zs = np.linspace(P[:, 2].min(), P[:, 2].max(), nz + 1)
    tiles = []
    for i in range(nx):
        for j in range(nz):
            bm = bmesh.new()
            bm.from_mesh(rock.data)
            cuts = []
            if i > 0:
                cuts.append(((xs[i], 0, 0), (-1, 0, 0)))
            if i < nx - 1:
                cuts.append(((xs[i + 1], 0, 0), (1, 0, 0)))
            if j > 0:
                cuts.append(((0, 0, zs[j]), (0, 0, -1)))
            if j < nz - 1:
                cuts.append(((0, 0, zs[j + 1]), (0, 0, 1)))
            for co, no in cuts:
                geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
                bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-6, plane_co=TB(co), plane_no=TB(no), clear_outer=True)
            bmesh.ops.triangulate(bm, faces=bm.faces)
            bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
            t = mesh_object(f"{name}_{len(tiles) + 1}", bm)
            bm.free()
            for poly in t.data.polygons:
                poly.use_smooth = False
            tiles.append(t)
            sk.log(f"{t.name}: {lk.triangles(t)} triangles")
    return tiles


def visible(o, on):
    for x in (o, *o.children):
        x.hide_render = not on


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


def ellipse_r(a, rx, rz):
    """Radius of the rx x rz ellipse toward angle a."""
    return 1 / math.sqrt((math.cos(a) / rx) ** 2 + (math.sin(a) / rz) ** 2)


def big_mesa():
    rnd = random.Random(401)
    E = ellipsoid_planes
    RX, RZ = 36.0, 27.0
    out = [Block(prism_planes(RX, RZ, 13, 401, flare=-0.12, top=17, bottom=-19), (0, 18, 0))]
    # buttress columns: the fluted cliff, some full height, some lower (steps)
    for k in range(10):
        a = 2 * math.pi * k / 10 + rnd.uniform(-0.15, 0.15)
        r = ellipse_r(a, RX, RZ) * rnd.uniform(0.93, 1.0)
        top = rnd.uniform(24, 34)
        w = rnd.uniform(5.0, 8.0)
        out.append(Block(prism_planes(w, w * rnd.uniform(0.6, 0.85), rnd.randint(6, 8), 410 + k, flare=-0.1,
                                      top=top / 2, bottom=-top / 2 - 1),
                         (r * math.cos(a), top / 2 - 0.5, r * math.sin(a)),
                         (rnd.uniform(-3, 3), -math.degrees(a) - 90 + rnd.uniform(-20, 20), rnd.uniform(-3, 3))))
    # caprock in two tiers
    out.append(Block(E((38.5, 2.4, 29.5), 18, 420, (0.95, 1.0), flat_top=0.8, flat_bottom=0.8, chips=3), (0.5, 35.6, 0.3), (0, 6, 0)))
    out.append(Block(E((31.0, 2.2, 23.0), 16, 421, (0.94, 1.0), flat_top=0.8, flat_bottom=0.8, chips=2), (-4.5, 38.6, 3.0), (0, -9, 0)))
    # talus: boulders round the foot
    for k in range(18):
        a = 2 * math.pi * (k + rnd.uniform(-0.4, 0.4)) / 18
        r = ellipse_r(a, RX, RZ) + rnd.uniform(1.5, 6.0)
        sz = rnd.uniform(2.5, 6.5)
        out.append(Block(E((sz * 1.05, sz * 0.8, sz * 0.92), rnd.randint(10, 13), 440 + k, (0.86, 1.0), jitter=0.36, chips=2),
                         (r * math.cos(a), sz * 0.45, r * math.sin(a)),
                         (rnd.uniform(-15, 15), rnd.uniform(0, 360), rnd.uniform(-15, 15))))
    # slabs fallen against the cliff
    for k in range(4):
        a = 2 * math.pi * (k + 0.5) / 4 + rnd.uniform(-0.3, 0.3)
        r = ellipse_r(a, RX, RZ) + 2.0
        h = rnd.uniform(7, 11)
        out.append(Block(E((1.4, h, h * 0.7), 10, 450 + k, (0.9, 1.0), jitter=0.3),
                         (r * math.cos(a), h * 0.8, r * math.sin(a)), (0, -math.degrees(a), rnd.uniform(12, 20))))
    return out


def boulder_pile():
    rnd = random.Random(501)
    E = ellipsoid_planes
    out = []

    def chunk(c, s, seed, flat=None):
        hx, hy, hz = s * rnd.uniform(0.9, 1.1), s * rnd.uniform(0.72, 0.92), s * rnd.uniform(0.8, 1.0)
        rot = (rnd.uniform(-12, 12), rnd.uniform(0, 360), rnd.uniform(-12, 12))
        out.append(Block(E((hx, hy, hz), rnd.randint(11, 14), seed, (0.86, 1.0), flat_top=flat, jitter=0.36, chips=3), c, rot))

    for k in range(8):  # the base ring
        a = 2 * math.pi * k / 8 + rnd.uniform(-0.2, 0.2)
        s = rnd.uniform(4.2, 6.2)
        r = rnd.uniform(9.5, 12.0)
        chunk((r * math.cos(a) * 1.15, s * 0.55, r * math.sin(a) * 0.9), s, 510 + k)
    for k in range(5):  # the middle
        a = 2 * math.pi * k / 5 + 0.4 + rnd.uniform(-0.25, 0.25)
        s = rnd.uniform(4.0, 5.4)
        r = rnd.uniform(4.5, 6.5)
        chunk((r * math.cos(a) * 1.1, 5.5 + s * 0.4, r * math.sin(a) * 0.9), s, 520 + k)
    chunk((rnd.uniform(-1.5, 1.5), 10.5, rnd.uniform(-1.5, 1.5)), 4.2, 530, flat=0.8)  # the top
    chunk((3.5, 9.0, -2.5), 3.2, 531)
    for k in range(7):  # shards round it
        a = 2 * math.pi * (k + rnd.uniform(-0.3, 0.3)) / 7
        s = rnd.uniform(0.8, 1.8)
        r = rnd.uniform(16.0, 19.0)
        chunk((r * math.cos(a) * 1.1, s * 0.25, r * math.sin(a) * 0.9), s, 540 + k)
    return out


def rock_arch():
    E = ellipsoid_planes
    return [
        # two slabs leaning together: a walk-through gap underneath, about 12 studs wide at the ground
        Block(E((2.8, 10.5, 7.0), 12, 601, (0.9, 1.0), jitter=0.3, chips=2), (-6.0, 9.2, 0), (0, 8, -17)),
        Block(E((2.5, 9.5, 6.5), 12, 602, (0.9, 1.0), jitter=0.3, chips=2), (6.0, 8.3, 0.8), (0, -10, 19)),
        Block(E((5.8, 3.3, 5.2), 14, 603, (0.86, 1.0), flat_top=0.8, jitter=0.36, chips=3), (0.2, 18.4, 0.4), (4, 30, -5)),
        Block(E((4.6, 3.6, 4.3), 12, 604, (0.86, 1.0), jitter=0.36, chips=3), (-10.5, 2.4, -3.0), (6, 40, 8)),
        Block(E((3.9, 3.1, 3.7), 12, 605, (0.86, 1.0), jitter=0.36, chips=2), (10.8, 2.0, -2.0), (-5, -25, 6)),
        Block(E((3.2, 2.6, 3.0), 11, 606, (0.86, 1.0), jitter=0.36, chips=2), (-8.0, 1.7, 6.5), (0, 10, -8)),
        Block(E((1.4, 1.0, 1.3), 9, 607), (4.5, 0.4, -7.5), (10, 20, 12)),
        Block(E((1.0, 0.8, 0.9), 8, 608), (-3.5, 0.3, 7.5), (0, 50, -10)),
        Block(E((0.7, 0.5, 0.6), 8, 609), (13.5, 0.2, 4.0), (12, 0, 0)),
    ]


# ================================================================ preview renders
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


def shoot(name, eye, look, lens, size=(1600, 900)):
    scene.render.resolution_x, scene.render.resolution_y = size
    scene.camera = lk.camera("Cam_" + name, eye, look, lens)
    scene.camera.data.clip_end = 5000
    scene.render.filepath = os.path.join(PREVIEWS, name)
    bpy.ops.render.render(write_still=True)
    print("rendered", scene.render.filepath)


def stage():
    """The preview set: EEVEE, Roblox's sun direction, a blue sky, sand,
    and the player stand-in at the origin (returned)."""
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
    bmesh.ops.create_grid(gb, x_segments=1, y_segments=1, size=900)
    gm = bpy.data.meshes.new("Ground")
    gb.to_mesh(gm)
    gb.free()
    gm.materials.append(sk.flat_material("GroundMat", (226, 196, 146), 0.95))
    g = bpy.data.objects.new("Ground", gm)
    scene.collection.objects.link(g)
    return dummy((0, 0, 0))
