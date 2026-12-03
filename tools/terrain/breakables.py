"""
Breakable rocks for the Wild West RPG, in the painted desert style.

User 2026-12-03: "a single boulder that would be thrown by the scorpion. lets
also have an animation for the boulder breaking, both the single boulder and
the boulders we have in the game."

  ThrowRock        about 4.5 x 3.5 x 4: one chunky painted boulder for the
                   Mother Scorpion to dig up and throw (the game fits it to
                   the throw radius). Origin at its centre of mass: it flies.
  ThrowRock_P1..   the same rock broken into pieces, same origin.
  Boulder_P1..     the desert Boulder (Rocks.glb, unchanged) broken into
                   pieces, with the Boulder's own origin on the ground, so
                   they drop in exactly where a placed Boulder stands.

How the pieces are made: along the painted cracks (user 2026-12-03: "make it
break where the cracks are"). The paint draws its cracks on the edges of a
stretched 3D Voronoi pattern, shown only where a noise mask lets them and only
on the sides. Those cells are read back out of Blender (the same texture code,
evaluated in geometry nodes), and every cell wall is scored by how many studs
of painted crack it carries on the rock's surface. Then, longest painted crack
first, the piece that crack sits on is split in two along the crack's own flat
plane (exact Manifold intersects), the way a real crack runs on straight
through the stone, until the set has its piece count. So every break starts at
a painted crack and carries straight on. A half that comes out as two islands
becomes two pieces. The faces a break opens are marked 'fresh' and painted as
clean, lighter sandstone with a fine grain; the outside keeps the rock's own
paint (the same shader in the same object space), so the pieces match the
whole rock. One shared 512 colour map per set of pieces (no normal map: they
are on screen for two seconds, in motion).

The break previews (render), on Roblox gravity (196.2 studs/s2): at the
break frame every piece is given a burst velocity and spin, flies under Roblox gravity and bounces
and slides on the sand on its lowest corner (a small Python debris sim,
pieces never hit each other), dust puffs and a sand ring go off, the pieces
settle, lie a moment and sink. Just before the burst the cracks open: the
pieces part a little along them for a few frames. Pieces near the hit fly
hardest; pieces far from it mostly slump and topple. The game would do the
same on each client with unanchored copies of the pieces.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/terrain/breakables.py -- <out.glb> [render] [stills] [analyse]
  render: preview stills and the two break clips (frames; encode with Blender's FFmpeg)
  stills: with render, stop after the stills (no clips)
  analyse: only measure the painted cracks and plan the cuts, no bake or export
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rocklib import *  # noqa: E402,F401,F403
from mathutils import Euler  # noqa: E402

PIECE_MAP = 512
FPS = 30
GRAVITY = 196.2  # Roblox's default Workspace.Gravity (the game does not change it)
ROCKS_GLB = os.path.join(os.path.dirname(os.path.dirname(HERE)), "art", "rocks", "Rocks.glb")


def throw_rock():
    E = ellipsoid_planes
    # one chunky block: two blocks left a thin slit where they met
    return [Block(E((2.3, 1.8, 2.05), 16, 703, (0.84, 1.0), jitter=0.42, chips=5), (0, 1.45, 0), (8, 25, -6))]


SETS = (
    # name, shape, ground cut, pieces wanted, paint (cell, amount, sand_from, seed) -- the Boulder's are rocks.py's own
    # pieces: (fewest, most); crack: studs of painted crack a cell wall needs to stay a break line
    # (the thrown rock paints more cracks than the desert rocks: it is made to break along them)
    dict(name="ThrowRock", make=throw_rock, cut=False, pieces=(4, 8), crack=0.45, cell=(1.3, 2.6, 1.3), amount=1.0,
         sand_from=0.7, seed=31, intact=True),
    dict(name="Boulder", make=boulder, cut=True, pieces=(5, 12), crack=0.5, cell=(1.8, 3.6, 1.8), amount=0.65,
         sand_from=0.55, seed=11, intact=False),
)


def rbx(points):
    """Blender coordinates (n, 3) -> Roblox axes."""
    return np.stack((-points[:, 0], points[:, 2], points[:, 1]), axis=1)


def centre_of_mass(obj):
    """Volume centroid (Blender coordinates) of a closed triangulated mesh."""
    me = obj.data
    co = np.array([v.co[:] for v in me.vertices])
    total, acc = 0.0, np.zeros(3)
    for p in me.polygons:
        a, b, c = (co[i] for i in p.vertices[:3])
        v = np.dot(a, np.cross(b, c)) / 6.0
        total += v
        acc += v * (a + b + c) / 4.0
    return Vector(acc / total)


def islands(bm):
    """Groups of face indices joined by edges."""
    seen, groups = set(), []
    for f in bm.faces:
        if f.index in seen:
            continue
        stack, group = [f], []
        seen.add(f.index)
        while stack:
            g = stack.pop()
            group.append(g.index)
            for e in g.edges:
                for h in e.link_faces:
                    if h.index not in seen:
                        seen.add(h.index)
                        stack.append(h)
        groups.append(group)
    return groups


def gn_eval(points, kind, setup, out_name, vector):
    """Evaluate one texture node at `points` (fed straight into its Vector
    input) in a geometry-node tree: the same texture code as the paint's
    shader nodes, so the numbers are the painted rock's."""
    me = bpy.data.meshes.new("probe")
    me.vertices.add(len(points))
    me.vertices.foreach_set("co", np.asarray(points, dtype=np.float32).ravel())
    obj = bpy.data.objects.new("probe", me)
    scene.collection.objects.link(obj)
    ng = bpy.data.node_groups.new("probe", "GeometryNodeTree")
    ng.interface.new_socket(name="Geometry", in_out="INPUT", socket_type="NodeSocketGeometry")
    ng.interface.new_socket(name="Geometry", in_out="OUTPUT", socket_type="NodeSocketGeometry")
    gi, go = ng.nodes.new("NodeGroupInput"), ng.nodes.new("NodeGroupOutput")
    pos = ng.nodes.new("GeometryNodeInputPosition")
    tex = ng.nodes.new(kind)
    setup(tex)
    ng.links.new(pos.outputs["Position"], tex.inputs["Vector"])
    st = ng.nodes.new("GeometryNodeStoreNamedAttribute")
    st.data_type, st.domain = ("FLOAT_VECTOR" if vector else "FLOAT"), "POINT"
    st.inputs["Name"].default_value = "probe"
    ng.links.new(gi.outputs[0], st.inputs["Geometry"])
    ng.links.new(next(o for o in tex.outputs if out_name in (o.name, o.identifier) and o.enabled),
                 next(i for i in st.inputs if i.name == "Value" and i.enabled))
    ng.links.new(st.outputs["Geometry"], go.inputs[0])
    obj.modifiers.new("probe", "NODES").node_group = ng
    dg = bpy.context.evaluated_depsgraph_get()
    res = bpy.data.meshes.new_from_object(obj.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
    arr = np.zeros(len(points) * (3 if vector else 1), dtype=np.float32)
    res.attributes["probe"].data.foreach_get("vector" if vector else "value", arr)
    bpy.data.objects.remove(obj)
    for m in (me, res):
        bpy.data.meshes.remove(m)
    bpy.data.node_groups.remove(ng)
    return arr.reshape(-1, 3).astype(float) if vector else arr.astype(float)


def smooth(e0, e1, x):
    """The paint's smoothstep (Map Range SMOOTHSTEP; e0 > e1 falls)."""
    lo, hi = min(e0, e1), max(e0, e1)
    t = np.clip((x - lo) / (hi - lo), 0.0, 1.0)
    v = t * t * (3 - 2 * t)
    return 1 - v if e0 > e1 else v


def crack_walls(rock, s):
    """The rock's painted cracks, as cell walls. Returns a list of (studs of
    painted crack, plane (Roblox normal, d), where the paint shows it
    (Blender point)), longest first, and the painted samples (Roblox points,
    weights) to measure how many of them a set of cuts opens."""
    cx, cy, cz = s["cell"]
    D = np.array((1 / cx, 1 / cz, 1 / cy))
    off = np.array((s["seed"] * 3.17, s["seed"] * 1.31, s["seed"] * 2.03))
    V = np.array([v.co[:] for v in rock.data.vertices])
    Tri = np.array([p.vertices[:] for p in rock.data.polygons])
    lo, hi = V.min(axis=0), V.max(axis=0)

    # 1. the crack cells' centres: ask the paint's Voronoi (F1 Position) all over the rock
    qlo, qhi = (lo + off) * D - 1.5, (hi + off) * D + 1.5
    grid = np.stack(np.meshgrid(*[np.arange(a, b, 0.2) for a, b in zip(qlo, qhi)], indexing="ij"), -1).reshape(-1, 3)

    def vor(t):
        t.voronoi_dimensions, t.feature, t.distance = "3D", "F1", "EUCLIDEAN"
        t.inputs["Scale"].default_value = 1.0
        t.inputs["Randomness"].default_value = 1.0

    found = np.unique(np.round(gn_eval(grid, "ShaderNodeTexVoronoi", vor, "Position", True), 3), axis=0)
    sites = []
    for f in found:
        if all(np.abs(f - g).max() > 2e-3 for g in sites):
            sites.append(f)
    F = np.array(sites)

    def label(q):
        """nearest site, and the distance to (and site across) its nearest wall,
        measured as the paint's DISTANCE_TO_EDGE measures it"""
        I, J, E = [], [], []
        for c in range(0, len(q), 4000):
            qq = q[c:c + 4000]
            i = ((qq[:, None] - F[None]) ** 2).sum(-1).argmin(axis=1)
            fi = F[i]
            diff = F[None] - fi[:, None]
            L = np.linalg.norm(diff, axis=-1)
            e = (((fi[:, None] + F[None]) / 2 - qq[:, None]) * diff).sum(-1) / np.maximum(L, 1e-9)
            e[L < 1e-6] = np.inf
            j = e.argmin(axis=1)
            I.append(i)
            J.append(j)
            E.append(e[np.arange(len(qq)), j])
        return np.concatenate(I), np.concatenate(J), np.concatenate(E)

    # 2. the surface: where the paint draws a crack line, and how much of it shows (mask x sides)
    rng = np.random.default_rng(5)
    A, B, C = V[Tri[:, 0]], V[Tri[:, 1]], V[Tri[:, 2]]
    cr = np.cross(B - A, C - A)
    area = np.linalg.norm(cr, axis=1) / 2
    Nz = np.abs(cr[:, 2]) / np.maximum(2 * area, 1e-12)
    n = 150000
    k = rng.choice(len(Tri), n, p=area / area.sum())
    r1, r2 = np.sqrt(rng.random(n)), rng.random(n)
    X = A[k] * (1 - r1)[:, None] + B[k] * (r1 * (1 - r2))[:, None] + C[k] * (r1 * r2)[:, None]
    P = X + off
    si, sj, se = label(P * D)

    def noise(t):
        t.inputs["Scale"].default_value = 1.0
        t.inputs["Detail"].default_value = 2.0
        t.inputs["Roughness"].default_value = 0.5

    amt = s["amount"]
    shows = smooth(0.62 - 0.2 * amt, 0.7 - 0.2 * amt, gn_eval(P * 0.32, "ShaderNodeTexNoise", noise, "Fac", False))
    shows *= smooth(0.8, 0.5, Nz[k])
    band = se * min(cx, cz) < 0.035
    # samples -> studs of line: the band is about 2 x 0.035 studs wide
    to_len = area.sum() / n / 0.07
    wall_n, wall_v = {}, {}
    for i, j, v in zip(si[band], sj[band], shows[band]):
        key = (min(i, j), max(i, j))
        wall_n[key] = wall_n.get(key, 0) + 1
        wall_v[key] = wall_v.get(key, 0.0) + v

    # 3. each wall: studs of painted crack on it, its plane, and where the crack shows
    rows = []
    painted = band & (shows > 0.05)
    keys = np.minimum(si, sj) * 100000 + np.maximum(si, sj)
    for key in np.unique(keys[painted]):
        on = painted & (keys == key)
        w = shows[on]
        studs = float(w.sum() * to_len)
        i, j = int(key // 100000), int(key % 100000)
        nv, d = crack_planes(F, D, off, i, [j])[0]
        rows.append((studs, (nv, d), Vector(tuple((X[on] * w[:, None]).sum(axis=0) / w.sum()))))
    rows.sort(key=lambda r: -r[0])
    sk.log(f"{rock.name}: {len(F)} crack cells around it; painted crack on its walls (studs): "
           + ", ".join(f"{r[0]:.2f}" for r in rows[:16]))
    return rows, (rbx(X[painted]), shows[painted])


def crack_planes(F, D, off, i, others):
    """The walls of crack cell i against `others`, as (normal, d) planes in
    Roblox axes (inside: normal . p <= d), in the rock's own coordinates."""
    planes = []
    for k in others:
        u = D * (F[k] - F[i])
        L = float(np.linalg.norm(u))
        rhs = float((F[k] @ F[k] - F[i] @ F[i]) / 2 - off @ u)
        nb = u / L
        planes.append((Vector((-nb[0], nb[2], nb[1])), rhs / L))
    return planes


def fracture(rock, blocks, s, name):
    """Split `rock` (closed) along its painted cracks: longest crack first,
    the piece it sits on is cut in two on the crack's plane. Returns one
    joined object with FACE attributes 'fresh' (1 on faces the break opened)
    and 'piece'."""
    walls, (cracks_r, cracks_w) = crack_walls(rock, s)
    lo, hi = box_of(rock)
    box = float(np.abs(np.concatenate((lo, hi))).max()) + 2.0
    rock_vol = volume(rock)
    least = 0.012 * rock_vol  # a chip may be small, not a sliver
    fewest, most = s["pieces"]
    whole = rock.copy()
    whole.data = rock.data.copy()
    whole.name = f"{name}_piece"
    scene.collection.objects.link(whole)
    pieces, cuts = [whole], []
    for studs, (nv, d), at in walls:
        if len(pieces) >= most or (studs < s["crack"] and len(pieces) >= fewest):
            break
        holder = min(pieces, key=lambda o: (o.closest_point_on_mesh(at)[1] - at).length)
        halves = []
        for sign in (1.0, -1.0):
            blk = Block([(nv * sign, d * sign)], (0, 0, 0), box=box)
            side = mesh_object(f"{name}_side", blk.bm)
            blk.bm.free()
            half = holder.copy()
            half.data = holder.data.copy()
            half.name = f"{name}_piece"
            scene.collection.objects.link(half)
            mod = half.modifiers.new("side", "BOOLEAN")
            mod.operation, mod.solver, mod.object = "INTERSECT", "MANIFOLD", side
            apply_all(half)
            bpy.data.objects.remove(side)
            halves.append(half)
        thick = []
        for h, sign in zip(halves, (1.0, -1.0)):
            proj = rbx(np.array([v.co[:] for v in h.data.vertices])) @ np.array(tuple(nv)) if len(h.data.vertices) else []
            thick.append(float(sign * (d - min(proj)) if sign > 0 else max(proj) - d) if len(proj) else 0.0)
        if min(abs(volume(h)) for h in halves) < least or min(thick) < 0.5:
            for h in halves:
                bpy.data.objects.remove(h)
            continue
        pieces.remove(holder)
        bpy.data.objects.remove(holder)
        pieces.extend(halves)
        cuts.append((np.array(tuple(nv)), d))
    opened = np.zeros(len(cracks_r), dtype=bool)
    for nv, d in cuts:
        opened |= np.abs(cracks_r @ nv - d) < 0.06
    share = float(cracks_w[opened].sum() / max(cracks_w.sum(), 1e-9))
    sk.log(f"{name}: {len(cuts)} cuts along painted cracks, {share:.0%} of the painted cracks open")
    STATS.setdefault("_cracks", {})[name] = {"cuts": len(cuts), "paintedCracksOpened": round(share, 3)}
    parts = []
    for piece in pieces:
        bm = bmesh.new()
        bm.from_mesh(piece.data)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        bm.faces.ensure_lookup_table()
        bm.faces.index_update()
        N = np.array([tuple(f.normal) for f in bm.faces]).reshape(-1, 3)
        C = np.array([tuple(f.calc_center_median()) for f in bm.faces]).reshape(-1, 3)
        Nr, Cr = rbx(N), rbx(C)
        fresh = np.zeros(len(bm.faces))
        for nv, d in cuts:
            on = (np.abs(Cr @ nv - d) < 2e-3) & (np.abs(Nr @ nv) > 0.99)
            fresh[on] = 1.0
        groups_f = islands(bm)
        layer = bm.faces.layers.float.new("fresh")
        for f in bm.faces:
            f[layer] = fresh[f.index]
        for group in groups_f:
            sub = bm.copy()
            sub.faces.ensure_lookup_table()
            sub.faces.index_update()
            keep = set(group)
            bmesh.ops.delete(sub, geom=[f for f in sub.faces if f.index not in keep], context="FACES")
            bmesh.ops.delete(sub, geom=[v for v in sub.verts if not v.link_faces], context="VERTS")
            if len(sub.faces) < 4 or abs(sub.calc_volume(signed=True)) < 0.05:
                sub.free()
                continue
            parts.append(sub)
        bm.free()
        bpy.data.objects.remove(piece)
    # one object: every piece, tagged with its index
    joined = bmesh.new()
    joined.faces.layers.float.new("fresh")
    joined.faces.layers.int.new("piece")
    vols = []
    for k, sub in enumerate(parts):
        vols.append(abs(sub.calc_volume(signed=True)))
        me = bpy.data.meshes.new("tmp")
        sub.to_mesh(me)
        sub.free()
        before = len(joined.faces)
        joined.from_mesh(me)
        joined.faces.ensure_lookup_table()
        pl = joined.faces.layers.int["piece"]
        for f in joined.faces[before:]:
            f[pl] = k
        bpy.data.meshes.remove(me)
    obj = mesh_object(name + "Bits", joined)
    joined.free()
    for a in ("facet", "lh"):  # carried over from the whole rock; tag() writes them fresh
        if a in obj.data.attributes:
            obj.data.attributes.remove(obj.data.attributes[a])
    for p in obj.data.polygons:
        p.use_smooth = False
    fresh_share = np.array([a.value for a in obj.data.attributes["fresh"].data]).mean()
    sk.log(f"{name}: {len(parts)} pieces, volume {sum(vols):.1f} of {rock_vol:.1f}, "
           f"{lk.triangles(obj)} triangles, {fresh_share:.0%} of faces fresh")
    return obj, len(parts)


def break_lines(bits):
    """Where the pieces part on the rock's surface: edges between a piece's
    outside and a face the break opened (Blender coordinates)."""
    bm = bmesh.new()
    bm.from_mesh(bits.data)
    fl = bm.faces.layers.float["fresh"]
    segs = []
    for e in bm.edges:
        f = e.link_faces
        if len(f) == 2 and (f[0][fl] > 0.5) != (f[1][fl] > 0.5):
            segs.append((e.verts[0].co.copy(), e.verts[1].co.copy()))
    bm.free()
    return segs


def line_tubes(name, segs, r=0.035, colour=(255, 214, 60)):
    """Thin glowing tubes along segments (for the 'where it breaks' stills)."""
    bm = bmesh.new()
    for a, b in segs:
        d = b - a
        if d.length < 1e-5:
            continue
        z = d.normalized()
        x = z.orthogonal().normalized()
        y = z.cross(x)
        ring = [[bm.verts.new(c + (x * math.cos(t) + y * math.sin(t)) * r) for t in (0.0, 2.094, 4.189)] for c in (a, b)]
        for k in range(3):
            bm.faces.new((ring[0][k], ring[0][(k + 1) % 3], ring[1][(k + 1) % 3], ring[1][k]))
    obj = mesh_object(name, bm)
    bm.free()
    m = bpy.data.materials.new(name)
    g = Graph(m)
    bsdf = g.nodes["Principled BSDF"]
    lin = (*[c ** 2.2 for c in rgb(colour)], 1)
    bsdf.inputs["Base Color"].default_value = lin
    bsdf.inputs["Emission Color"].default_value = lin
    bsdf.inputs["Emission Strength"].default_value = 3.0
    obj.data.materials.append(m)
    obj.visible_shadow = False
    return obj


def split_pieces(obj, count, name):
    """The baked bits object -> one object per piece (UVs and material kept)."""
    out = []
    for k in range(count):
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        pl = bm.faces.layers.int["piece"]
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f[pl] != k], context="FACES")
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        me = bpy.data.meshes.new(f"{name}_P{k + 1}")
        bm.to_mesh(me)
        bm.free()
        for a in ("piece", "fresh", "facet", "lh"):
            if a in me.attributes:
                me.attributes.remove(me.attributes[a])
        me.materials.append(obj.data.materials[0])
        o = bpy.data.objects.new(me.name, me)
        scene.collection.objects.link(o)
        out.append(o)
    return out


def box_of(obj):
    P = rbx(np.array([v.co[:] for v in obj.data.vertices]))
    lo, hi = P.min(axis=0), P.max(axis=0)
    return lo, hi


def r3(v):
    return [round(float(x), 3) for x in v]


# ================================================================ build
STATS, EXPORT, BUILT = {}, [], {}
for s in SETS:
    name = s["name"]
    blocks = s["make"]()
    rock = union(name, blocks, cut=s["cut"])
    tag(rock, blocks, s["seed"])
    if "analyse" in ARGS:
        fracture(rock, blocks, s, name)
        continue
    lo, hi = box_of(rock)
    top = float(hi[1])
    bits, count = fracture(rock, blocks, s, name)
    tag(bits, blocks, s["seed"])
    lines = break_lines(bits)
    stat = {"pieces": {}, "pieceMap": PIECE_MAP}
    if s["intact"]:
        paint = paint_material(name, top, s["sand_from"], s["cell"], s["amount"], s["seed"])
        sk.unwrap(rock, margin=0.01)
        bake(rock, paint, size=PIECE_MAP)
        stat.update(size=r3(hi - lo), triangles=lk.triangles(rock), maps=[f"{name}_Color.png", f"{name}_Normal.png"])
    # pieces: a wider brush (S) so edge light and cracks stay solid lines on a small shared map, the
    # whole rock's patterns (pattern_S 1: its cracks, in the same places), and colour only (no normal
    # map): they are on screen for two seconds, in motion
    paint_bits = paint_material(name + "Bits", top, s["sand_from"], s["cell"], s["amount"], s["seed"], S=1.7,
                                fresh=True, pattern_S=1.0)
    sk.unwrap(bits, margin=0.01)
    bake(bits, paint_bits, size=PIECE_MAP, normal=False)
    pieces = split_pieces(bits, count, name)
    # the thrown rock flies: its origin (and its pieces') moves to its centre of mass
    origin = Vector((0, 0, 0))
    if not s["cut"]:
        origin = centre_of_mass(rock)
        for o in (rock, *pieces):
            o.data.transform(Matrix.Translation(-origin))
        lines = [(a - origin, b - origin) for a, b in lines]
        stat["restingCentreAboveGround"] = round(float(origin.z), 3)
    for o in pieces:
        plo, phi = box_of(o)
        bm = bmesh.new()
        bm.from_mesh(o.data)
        vol = abs(bm.calc_volume(signed=True))
        bm.free()
        stat["pieces"][o.name] = {"boxCentre": r3((plo + phi) / 2), "size": r3(phi - plo), "volume": round(vol, 3),
                                  "triangles": lk.triangles(o)}
    stat["pieceMaps"] = [f"{name}Bits_Color.png"]
    stat["pieceTriangles"] = sum(p["triangles"] for p in stat["pieces"].values())
    STATS[name] = stat
    bits.hide_render = True
    bits.hide_set(True)
    if s["intact"]:
        EXPORT.append(rock)
    else:
        rock.hide_render = True
        rock.hide_set(True)
    EXPORT.extend(pieces)
    BUILT[name] = (rock, pieces, origin, lines)
    print(f"{name}: {json.dumps({k: v for k, v in stat.items() if k != 'pieces'})}")

if "analyse" in ARGS:
    raise SystemExit(0)
for o in scene.objects:
    o.select_set(o in EXPORT)
bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
                          export_image_format="AUTO")
print("exported", GLB, [o.name for o in EXPORT])
with open(os.path.join(OUT, "breakables.json"), "w") as fh:
    json.dump(STATS, fh, indent=2)


# ================================================================ previews
def import_boulder():
    """The intact desert Boulder exactly as the game has it (Rocks.glb)."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=ROCKS_GLB)
    new = [o for o in bpy.data.objects if o not in before]
    keep = None
    for o in new:
        if o.name.startswith("Boulder") and not o.name.startswith("BoulderPile") and o.type == "MESH":
            keep = o
    for o in new:
        if o is not keep:
            bpy.data.objects.remove(o)
    keep.name = "BoulderWhole"
    return keep


def dust_material():
    m = bpy.data.materials.new("Dust")
    g = Graph(m)
    bsdf = g.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*[c ** 2.2 for c in rgb((206, 176, 134))], 1)
    bsdf.inputs["Roughness"].default_value = 1.0
    info = g.node("ShaderNodeObjectInfo")
    g.feed(info.outputs["Alpha"], bsdf.inputs["Alpha"])
    for attr, val in (("surface_render_method", "DITHERED"), ("blend_method", "HASHED")):
        try:
            setattr(m, attr, val)
        except (AttributeError, TypeError):
            pass
    return m


DUST = None


def keyed(o, frame, loc=None, scale=None, alpha=None):
    if loc is not None:
        o.location = TB(loc)
        o.keyframe_insert("location", frame=frame)
    if scale is not None:
        o.scale = (scale, scale, scale * 0.75)
        o.keyframe_insert("scale", frame=frame)
    if alpha is not None:
        o.color = (1, 1, 1, alpha)
        o.keyframe_insert("color", frame=frame)


def dust(at, frame, count, spread, size, seed, rise=1.5):
    """Puffs that billow out from `at` and fade, plus a sand ring on the ground."""
    global DUST
    DUST = DUST or dust_material()
    rnd = random.Random(seed)
    made = []
    for k in range(count):
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0)
        for v in bm.verts:
            v.co *= 1.0 + rnd.uniform(-0.12, 0.12)
        me = bpy.data.meshes.new("Puff")
        bm.to_mesh(me)
        bm.free()
        for p in me.polygons:
            p.use_smooth = True
        me.materials.append(DUST)
        o = bpy.data.objects.new(f"Puff{seed}_{k}", me)
        scene.collection.objects.link(o)
        o.visible_shadow = False
        a = 2 * math.pi * (k + rnd.uniform(-0.3, 0.3)) / count
        d = spread * rnd.uniform(0.6, 1.1)
        start = (at[0] + math.cos(a) * 0.4, at[1] + 0.3, at[2] + math.sin(a) * 0.4)
        end = (at[0] + math.cos(a) * d, at[1] + rise * rnd.uniform(0.4, 1.0), at[2] + math.sin(a) * d)
        grow = size * rnd.uniform(0.8, 1.25)
        f0 = frame + rnd.randint(0, 3)
        keyed(o, f0 - 1, loc=start, scale=0.01, alpha=0.0)
        keyed(o, f0, loc=start, scale=0.3 * grow, alpha=0.7)
        keyed(o, f0 + 8, loc=tuple(s + (e - s) * 0.75 for s, e in zip(start, end)), scale=0.85 * grow, alpha=0.45)
        keyed(o, f0 + 20, loc=end, scale=grow, alpha=0.0)
        made.append(o)
    # the ring: a flat torus that runs out over the sand
    bm = bmesh.new()
    torus = bpy.data.meshes.new("RingMesh")
    bmesh.ops.create_circle(bm, cap_ends=False, radius=1.0, segments=48)
    ring_edges = bm.edges[:]
    ext = bmesh.ops.extrude_edge_only(bm, edges=ring_edges)
    for v in [e for e in ext["geom"] if isinstance(e, bmesh.types.BMVert)]:
        v.co *= 1.18
    bm.to_mesh(torus)
    bm.free()
    torus.materials.append(DUST)
    o = bpy.data.objects.new(f"Ring{seed}", torus)
    scene.collection.objects.link(o)
    o.visible_shadow = False
    o.location = TB((at[0], 0.05, at[2]))
    o.keyframe_insert("location", frame=frame)
    for f, sc, al in ((frame - 1, 0.01, 0.0), (frame, 0.5, 0.85), (frame + 7, spread * 0.8, 0.6), (frame + 14, spread * 1.1, 0.0)):
        o.scale = (sc, sc, 1)
        o.keyframe_insert("scale", frame=f)
        o.color = (1, 1, 1, al)
        o.keyframe_insert("color", frame=f)
    made.append(o)
    return made


def support_point(pts):
    """Contact points (x, y relative to the centre of mass) -> None if the
    centre of mass is over the patch they span (the piece stands), else the
    patch's nearest point to it (the piece tips over that)."""
    pts = sorted(set((round(x, 4), round(y, 4)) for x, y in pts))
    if len(pts) >= 3:
        def turn(o, a, b):
            return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
        lower, upper = [], []
        for q in pts:
            while len(lower) >= 2 and turn(lower[-2], lower[-1], q) <= 0:
                lower.pop()
            lower.append(q)
        for q in reversed(pts):
            while len(upper) >= 2 and turn(upper[-2], upper[-1], q) <= 0:
                upper.pop()
            upper.append(q)
        hull = lower[:-1] + upper[:-1]
        if len(hull) >= 3 and all(turn(hull[i], hull[(i + 1) % len(hull)], (0.0, 0.0)) > 0 for i in range(len(hull))):
            return None
    else:
        hull = pts
    best, best_d = None, 1e9
    for i in range(len(hull)):
        a, b = Vector((*hull[i], 0)), Vector((*hull[(i + 1) % len(hull)], 0))
        ab = b - a
        t = 0.0 if ab.length_squared < 1e-12 else max(0.0, min(1.0, -a.dot(ab) / ab.length_squared))
        q = a + ab * t
        if q.length < best_d:
            best, best_d = q, q.length
    return best


def debris(pieces, base, frame, centre, v_in, push, up, spin, seed, end=120, sink_from=92, sink_len=18,
           reach=6.0, open_frames=0, open_dist=0.0, tip=3.0):
    """What the game would do on each client, in Python. The pieces appear
    where they sat in the whole rock (`base`, its world matrix) open_frames
    before `frame` and part along the cracks by open_dist (away from the
    rock's middle). At `frame` each one gets the rock's own velocity v_in, a
    push away from the hit at `centre` and a lift, both strongest next to the
    hit and fading to 30% at `reach` studs (far pieces mostly slump), a spin,
    and a tip outward (`tip` rad/s). On the sand, gravity turns a piece over
    the edge it rests on whenever its weight hangs outside its footing, and it
    rolls over that edge instead of skating, so standing slabs fall over.
    It flies under Roblox gravity, bounces and slides on the sand on its
    lowest corner (pieces never hit each other: in the game, a debris
    collision group that ignores itself), lies still, then sinks and shrinks.
    (Blender's rigid bodies launched the pieces far too hard when they were
    handed a starting speed, so the preview runs this instead.)"""
    rnd = random.Random(seed)
    sub = 6
    dt = 1.0 / FPS / sub
    every = [base @ v.co for o in pieces for v in o.data.vertices]
    middle = sum(every, Vector()) / len(every)
    start = frame - open_frames
    for o in pieces:
        o.rotation_mode = "QUATERNION"
        o.matrix_world = base
        m0 = o.matrix_world.copy()
        world = [m0 @ v.co for v in o.data.vertices]
        com = sum(world, Vector()) / len(world)
        rel = [q - com for q in world]
        out = com - Vector(centre)
        out.z = 0
        out = out.normalized() if out.length > 1e-4 else Vector((1, 0, 0))
        hit = max(0.3, 1.0 - (com - Vector(centre)).length / reach)
        vel = Vector(v_in) + out * push * hit * rnd.uniform(0.8, 1.2) + Vector((0, 0, up * hit * rnd.uniform(0.6, 1.1)))
        w = Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-1, 1))) * spin * (0.4 + 0.6 * hit)
        gap = com - middle
        flat = Vector((gap.x, gap.y, 0))
        if flat.length > 1e-4:
            w += Vector((0, 0, 1)).cross(flat.normalized()) * tip * rnd.uniform(0.7, 1.2)
        gap = gap.normalized() * open_dist if gap.length > 1e-4 else Vector((0, 0, 0))
        size2 = max(o.dimensions) ** 2 / 12
        pos, R = com.copy(), Matrix.Identity(3)
        depth = max(o.dimensions) * 0.9 + 0.3
        for f in range(1, end + 1):
            if f > frame:
                for _ in range(sub):
                    vel.z -= GRAVITY * dt
                    pos += vel * dt
                    if w.length > 1e-6:
                        R = Matrix.Rotation(w.length * dt, 3, w.normalized()) @ R
                    world = [R @ r for r in rel]
                    lowz = min(q.z for q in world)
                    low = lowz + pos.z
                    if low < 0.02:
                        if low < 0:
                            pos.z -= low
                        if vel.z < 0:  # a bounce: most of the drop and some of the slide and spin are lost
                            hard = vel.z < -14
                            vel.z = -vel.z * 0.28 if hard else 0.0
                            if hard:
                                vel.x, vel.y = vel.x * 0.62, vel.y * 0.62
                                w *= 0.55
                        touch = [q for q in world if q.z - lowz < 0.05]
                        edge = support_point([(q.x, q.y) for q in touch])
                        if edge is None:  # stands on its footing: settles
                            c = sum(touch, Vector()) / len(touch)
                            w *= max(0.0, 1 - 10 * dt)
                        else:  # weight hangs past the edge: gravity tips it over
                            c = Vector((edge.x, edge.y, lowz))
                            w += (-edge).cross(Vector((0, 0, -GRAVITY))) / (edge.length_squared + size2) * dt
                            w *= max(0.0, 1 - 2 * dt)
                        # it rolls on the sand instead of skating: the contact point stops
                        roll = -w.cross(c)
                        k = min(1.0, 20 * dt)
                        vel.x += (roll.x - vel.x) * k
                        vel.y += (roll.y - vel.y) * k
            elif f >= start and open_frames:
                pos = com + gap * ((f - start) / open_frames)
            M = Matrix.Translation(pos) @ R.to_4x4() @ Matrix.Translation(-com) @ m0
            loc, rot, sc = M.decompose()
            if f >= sink_from:
                t = min(1.0, (f - sink_from) / sink_len)
                e = t * t * (3 - 2 * t)
                loc.z -= depth * e
                sc = sc * (1 - 0.35 * e)
            o.location, o.rotation_quaternion, o.scale = loc, rot, sc
            o.keyframe_insert("location", frame=f)
            o.keyframe_insert("rotation_quaternion", frame=f)
            o.keyframe_insert("scale", frame=f)
        o.hide_render = True
        o.keyframe_insert("hide_render", frame=start - 1)
        o.hide_render = False
        o.keyframe_insert("hide_render", frame=start)


def render_frames(tag, frames, eye, look, lens, size=(960, 540)):
    scene.render.resolution_x, scene.render.resolution_y = size
    scene.camera = lk.camera("Cam_" + tag, eye, look, lens)
    scene.camera.data.clip_end = 2000
    folder = os.path.join(PREVIEWS, "frames_" + tag)
    os.makedirs(folder, exist_ok=True)
    paths = []
    for f in frames:
        scene.frame_set(f)
        scene.render.filepath = os.path.join(folder, f"{f:04d}")
        bpy.ops.render.render(write_still=True)
        paths.append(scene.render.filepath + ".jpg")
    print("frames", folder, len(paths))
    return paths


if DO_RENDER:
    dm = stage()
    scene.render.fps = FPS
    throw, throw_pieces, throw_origin, throw_lines = BUILT["ThrowRock"]
    _, boulder_pieces, _, boulder_lines = BUILT["Boulder"]
    whole = import_boulder()

    # ---- stills: the thrown rock at game size next to the stand-in, and both sets pulled apart
    game_scale = 2.15 * 1.8 * 1.3 / max(STATS["ThrowRock"]["size"][0], STATS["ThrowRock"]["size"][2])
    for o in scene.objects:
        if o.type == "MESH" and o.name not in ("Ground", "Dummy"):
            o.hide_render = True
    dm.location = TB((4.5, 0, 0))
    throw.hide_render = False
    throw.location = TB((0, throw_origin.z * game_scale, 0))
    throw.scale = (game_scale,) * 3
    throw.rotation_euler[2] = math.radians(20)
    shoot("break_ThrowRock", (8.5, 4.6, -12.5), (2.2, 2.4, 0), 40, (1200, 900))
    throw.hide_render = True
    dm.hide_render = True

    # where it breaks: each whole rock as the game would show it, then the same view with the
    # lines its pieces part along drawn on (they should run through the painted cracks)
    throw.hide_render = False
    throw.location, throw.scale = TB((0, throw_origin.z, 0)), (1, 1, 1)
    throw.rotation_euler = (0, 0, 0)
    for tag_, eye, look in (("front", (4.6, 3.4, -6.4), (0, 1.25, 0)), ("back", (-4.6, 3.4, 6.4), (0, 1.25, 0))):
        shoot(f"cracks_ThrowRock_{tag_}", eye, look, 40, (1000, 800))
        tl = line_tubes("ThrowLines", throw_lines, r=0.025)
        tl.location = throw.location
        shoot(f"cracks_ThrowRock_{tag_}_lines", eye, look, 40, (1000, 800))
        bpy.data.objects.remove(tl)
    throw.hide_render = True
    whole.hide_render = False
    for tag_, eye, look in (("front", (7.0, 4.6, -8.6), (0, 1.5, 0)), ("back", (-7.0, 4.6, 8.6), (0, 1.5, 0))):
        shoot(f"cracks_Boulder_{tag_}", eye, look, 38, (1000, 800))
        bl = line_tubes("BoulderLines", boulder_lines)
        shoot(f"cracks_Boulder_{tag_}_lines", eye, look, 38, (1000, 800))
        bpy.data.objects.remove(bl)
    whole.hide_render = True

    def exploded(pieces, centre, lift, spread, yaw):
        for o in pieces:
            o.hide_render = False
            c = Vector(np.array([v.co[:] for v in o.data.vertices]).mean(axis=0))
            o.location = (c - Vector(centre)) * spread + Vector((0, 0, lift))
            o.rotation_euler[2] = math.radians(yaw)

    exploded(throw_pieces, (0, 0, 0), 3.0, 0.55, 20)
    shoot("break_ThrowRock_pieces", (6.5, 5.5, -10.5), (0, 3.0, 0), 50, (1200, 900))
    for o in throw_pieces:
        o.hide_render = True
        o.location = (0, 0, 0)
        o.rotation_euler[2] = 0
    exploded(boulder_pieces, TB((0, 1.6, 0)), 1.2, 0.45, 0)
    shoot("break_Boulder_pieces", (10.5, 8.0, -15.0), (0, 2.6, 0), 45, (1200, 900))
    for o in boulder_pieces:
        o.location = (0, 0, 0)
        o.rotation_euler[2] = 0
        o.hide_render = True

    if "stills" in ARGS:
        raise SystemExit(0)
    END = 120

    # A: the desert Boulder bursts (hit from its front left), at the origin
    BREAK_A, OPEN_A = 17, 3  # the cracks open over 3 frames, then the pieces go
    SPLIT_A = BREAK_A - OPEN_A
    for f, dx in ((SPLIT_A - 5, 0.0), (SPLIT_A - 3, 0.12), (SPLIT_A - 2, -0.1), (SPLIT_A - 1, 0.06)):
        whole.location = TB((dx, 0, 0))
        whole.keyframe_insert("location", frame=f)
    whole.hide_render = False
    whole.keyframe_insert("hide_render", frame=SPLIT_A - 1)
    whole.hide_render = True
    whole.keyframe_insert("hide_render", frame=SPLIT_A)
    debris(boulder_pieces, Matrix.Identity(4), BREAK_A, TB((-1.5, 1.2, -2.5)), (0, 0, 0), 18.0, 30.0, 9.0, 41, END,
           reach=6.5, open_frames=OPEN_A, open_dist=0.14)
    dust((0, 0.2, 0), BREAK_A, 9, 6.5, 1.35, 51, rise=2.2)

    # B: the thrown rock comes in on an arc (the game's throw gravity, 70) and smashes
    B = Vector((-200.0, 0.0, -200.0))  # Roblox axes
    G_THROW = 70.0
    LAND_B = 24
    start_b = B + Vector((-26.0, 9.0, 4.0))
    T = (LAND_B - 1) / FPS
    spin_at = lambda t: Euler((6.0 * t, 2.5 * t, 1.0 * t)).to_matrix()  # noqa: E731
    low = min((spin_at(T) @ (v.co * game_scale)).z for v in throw.data.vertices)
    land_b = B + Vector((0.0, -low + 0.05, 0.0))
    v0 = (land_b - start_b) / T + Vector((0, 0.5 * G_THROW * T, 0))
    throw.scale = (game_scale,) * 3
    throw.rotation_mode = "XYZ"
    for f in range(1, LAND_B + 1):
        t = (f - 1) / FPS
        throw.location = TB(tuple(start_b + v0 * t - Vector((0, 0.5 * G_THROW * t * t, 0))))
        throw.rotation_euler = (6.0 * t, 2.5 * t, 1.0 * t)
        throw.keyframe_insert("location", frame=f)
        throw.keyframe_insert("rotation_euler", frame=f)
    throw.hide_render = False
    throw.keyframe_insert("hide_render", frame=LAND_B - 1)
    throw.hide_render = True
    throw.keyframe_insert("hide_render", frame=LAND_B)
    v_land = v0 - Vector((0, G_THROW * (LAND_B - 1) / FPS, 0))
    scene.frame_set(LAND_B)
    base_b = throw.matrix_world.copy()
    v_in = TB((v_land.x * 0.35, 0.0, v_land.z * 0.35))
    debris(throw_pieces, base_b, LAND_B + 1, TB((land_b.x - 1.0, land_b.y + 0.8, land_b.z)), tuple(v_in), 14.0, 26.0,
           10.0, 42, END, reach=5.5, open_frames=1, open_dist=0.1)
    dust((land_b.x, 0.2, land_b.z), LAND_B, 8, 5.0, 1.1, 52, rise=1.8)


    scene.eevee.taa_render_samples = 24
    scene.render.image_settings.quality = 88
    dm.hide_render = True
    render_frames("Boulder", range(1, END + 1), (12.0, 5.0, -14.0), (0, 1.8, 0), 32)
    dm.hide_render = False
    dm.location = TB(tuple(B + Vector((7.0, 0, 6.0))))
    render_frames("ThrowRock", range(1, END + 1), tuple(B + Vector((4.0, 7.5, -27.0))),
                  tuple(B + Vector((0.5, 2.4, 0))), 28)
    print("break previews done")
