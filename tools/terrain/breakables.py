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

How the pieces are made: Voronoi cells. Seed points inside the rock; each
piece is the rock (exact Manifold intersect) cut down to the convex region
nearer its seed than any other seed. A cell that comes out as two islands
becomes two pieces. The faces a break opens are marked 'fresh' and painted as
clean, lighter sandstone with a fine grain; the outside keeps the rock's own
paint (the same shader in the same object space), so the pieces match the
whole rock. One shared 512 colour map per set of pieces (no normal map: they
are on screen for two seconds, in motion).

The break previews (render), on Roblox gravity (196.2 studs/s2): at the
break frame every piece is given a burst velocity and spin, flies under Roblox gravity and bounces
and slides on the sand on its lowest corner (a small Python debris sim,
pieces never hit each other), dust puffs and a sand ring go off, the pieces
settle, lie a moment and sink. The game would do the same on each client with
unanchored copies of the pieces.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/terrain/breakables.py -- <out.glb> [render]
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
    # name, shape, ground cut, pieces, paint (cell, amount, sand_from, seed) -- the Boulder's are rocks.py's own
    dict(name="ThrowRock", make=throw_rock, cut=False, pieces=7, gap=1.1, cell=(1.3, 2.6, 1.3), amount=0.5,
         sand_from=0.7, seed=31, intact=True),
    dict(name="Boulder", make=boulder, cut=True, pieces=10, gap=1.5, cell=(1.8, 3.6, 1.8), amount=0.65,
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


def fracture(rock, blocks, count, gap, seed, name):
    """Cut `rock` (closed) into Voronoi pieces. Returns one joined object with
    FACE attributes 'fresh' (1 on faces the break opened) and 'piece'."""
    rnd = np.random.default_rng(seed)
    P = rbx(np.array([v.co[:] for v in rock.data.vertices]))
    lo, hi = P.min(axis=0), P.max(axis=0)
    floor = -SINK + 0.15
    seeds, tries = [], 0
    while len(seeds) < count and tries < 50000:
        tries += 1
        q = lo + rnd.random(3) * (hi - lo)
        if q[1] < floor or min(b.depth(q[None])[0] for b in blocks) > -0.12:
            continue
        if all(np.linalg.norm(q - s) > gap for s in seeds):
            seeds.append(q)
    box = float(np.abs(np.concatenate((lo, hi))).max()) + 2.0
    rock_vol = volume(rock)
    parts = []
    for i, si in enumerate(seeds):
        planes = []
        for j, sj in enumerate(seeds):
            if i != j:
                n = Vector(sj - si).normalized()
                planes.append((n, n.dot(Vector((si + sj) / 2))))
        cell = Block(planes, (0, 0, 0), box=box)
        cell_obj = mesh_object(f"{name}_cell{i}", cell.bm)
        cell.bm.free()
        piece = rock.copy()
        piece.data = rock.data.copy()
        piece.name = f"{name}_cut{i}"
        scene.collection.objects.link(piece)
        mod = piece.modifiers.new("cell", "BOOLEAN")
        mod.operation, mod.solver, mod.object = "INTERSECT", "MANIFOLD", cell_obj
        apply_all(piece)
        bpy.data.objects.remove(cell_obj)
        bm = bmesh.new()
        bm.from_mesh(piece.data)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        bm.faces.ensure_lookup_table()
        bm.faces.index_update()
        N = np.array([tuple(f.normal) for f in bm.faces]).reshape(-1, 3)
        C = np.array([tuple(f.calc_center_median()) for f in bm.faces]).reshape(-1, 3)
        Nr, Cr = rbx(N), rbx(C)
        fresh = np.zeros(len(bm.faces))
        for n, d in planes:
            n = np.array(tuple(n))
            on = (np.abs(Cr @ n - d) < 2e-3) & (Nr @ n > 0.99)
            fresh[on] = 1.0
        groups = islands(bm)
        layer = bm.faces.layers.float.new("fresh")
        for f in bm.faces:
            f[layer] = fresh[f.index]
        for group in groups:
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
    sk.log(f"{name}: {len(parts)} pieces from {len(seeds)} seeds, volume {sum(vols):.1f} of {rock_vol:.1f}, "
           f"{lk.triangles(obj)} triangles, {fresh_share:.0%} of faces fresh")
    return obj, len(parts)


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
    lo, hi = box_of(rock)
    top = float(hi[1])
    bits, count = fracture(rock, blocks, s["pieces"], s["gap"], s["seed"] + 1000, name)
    tag(bits, blocks, s["seed"])
    stat = {"pieces": {}, "pieceMap": PIECE_MAP}
    if s["intact"]:
        paint = paint_material(name, top, s["sand_from"], s["cell"], s["amount"], s["seed"])
        sk.unwrap(rock, margin=0.01)
        bake(rock, paint, size=PIECE_MAP)
        stat.update(size=r3(hi - lo), triangles=lk.triangles(rock), maps=[f"{name}_Color.png", f"{name}_Normal.png"])
    # pieces: a wider brush (S) so edge light and cracks stay solid lines on a small shared map, and
    # colour only (no normal map): they are on screen for two seconds, in motion
    paint_bits = paint_material(name + "Bits", top, s["sand_from"], s["cell"], s["amount"], s["seed"], S=1.7,
                                fresh=True)
    sk.unwrap(bits, margin=0.01)
    bake(bits, paint_bits, size=PIECE_MAP, normal=False)
    pieces = split_pieces(bits, count, name)
    # the thrown rock flies: its origin (and its pieces') moves to its centre of mass
    origin = Vector((0, 0, 0))
    if not s["cut"]:
        origin = centre_of_mass(rock)
        for o in (rock, *pieces):
            o.data.transform(Matrix.Translation(-origin))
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
    BUILT[name] = (rock, pieces, origin)
    print(f"{name}: {json.dumps({k: v for k, v in stat.items() if k != 'pieces'})}")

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


def debris(pieces, base, frame, centre, v_in, push, up, spin, seed, end=120, sink_from=92, sink_len=18):
    """What the game would do on each client, in Python. Every piece starts
    where it sat in the whole rock (`base`, its world matrix) at `frame`, with
    the rock's own velocity v_in, a push out from `centre`, a lift and a spin.
    It flies under Roblox gravity, bounces and slides on the sand on its
    lowest corner (pieces never hit each other: in the game, a debris
    collision group that ignores itself), lies still, then sinks and shrinks.
    (Blender's rigid bodies launched the pieces far too hard when they were
    handed a starting speed, so the preview runs this instead.)"""
    rnd = random.Random(seed)
    sub = 6
    dt = 1.0 / FPS / sub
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
        vel = Vector(v_in) + out * push * rnd.uniform(0.6, 1.25) + Vector((0, 0, up * rnd.uniform(0.6, 1.2)))
        w = Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-1, 1))) * spin
        pos, R = com.copy(), Matrix.Identity(3)
        depth = max(o.dimensions) * 0.9 + 0.3
        for f in range(1, end + 1):
            if f > frame:
                for _ in range(sub):
                    vel.z -= GRAVITY * dt
                    pos += vel * dt
                    if w.length > 1e-6:
                        R = Matrix.Rotation(w.length * dt, 3, w.normalized()) @ R
                    low = min((R @ r).z for r in rel) + pos.z
                    if low < 0:
                        pos.z -= low
                        if vel.z < 0:  # a bounce: most of the drop and some of the slide and spin are lost
                            vel.z = -vel.z * 0.28 if vel.z < -14 else 0.0
                            vel.x, vel.y = vel.x * 0.62, vel.y * 0.62
                            w *= 0.55
                        k = max(0.0, 1 - 9 * dt)
                        vel.x, vel.y = vel.x * k, vel.y * k
                        w *= max(0.0, 1 - 7 * dt)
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
        o.keyframe_insert("hide_render", frame=frame - 1)
        o.hide_render = False
        o.keyframe_insert("hide_render", frame=frame)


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
    throw, throw_pieces, throw_origin = BUILT["ThrowRock"]
    _, boulder_pieces, _ = BUILT["Boulder"]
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

    END = 120

    # A: the desert Boulder bursts (hit from its front left), at the origin
    BREAK_A = 14
    for f, dx in ((BREAK_A - 5, 0.0), (BREAK_A - 3, 0.12), (BREAK_A - 2, -0.1), (BREAK_A - 1, 0.06)):
        whole.location = TB((dx, 0, 0))
        whole.keyframe_insert("location", frame=f)
    whole.hide_render = False
    whole.keyframe_insert("hide_render", frame=BREAK_A - 1)
    whole.hide_render = True
    whole.keyframe_insert("hide_render", frame=BREAK_A)
    debris(boulder_pieces, Matrix.Identity(4), BREAK_A, TB((-1.5, 1.2, -2.5)), (0, 0, 0), 15.0, 32.0, 9.0, 41, END)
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
    debris(throw_pieces, base_b, LAND_B, TB((land_b.x - 1.0, land_b.y + 0.8, land_b.z)), tuple(v_in), 12.0, 26.0, 10.0,
           42, END)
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
