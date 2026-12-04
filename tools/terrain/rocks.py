"""
Desert rocks v2 for the Wild West RPG, Genshin-style hand-painted look.

User 2026-12-03, on v1 (tools/terrain/terrain.py, flat colour bands): "wtf
our boulders look NOTHING alike these", with five Genshin rock pictures. What
those pictures share, and what this script builds: rocks made of chiselled
angular BLOCKS (leaning slabs, a column with boulders at its foot), dark
crevices where the blocks
meet, and HAND-PAINTED colour: soft gradients, lighter and warmer on top,
deeper at the foot, dark seams and cracks, thin light strokes along the upper
edges, brushy mottling. Original shapes; only the style is taken.

  Boulder  about 9 x 4.5 x 7: a big flat-topped chunk, a second chunk
           against its back, a slab leaning on its side, shards. Cover.
  Spire    about 7.5 x 8.5 x 5.5: a faceted column broken into three
           segments, boulders and a slab at its foot, shards. Landmark.

Landscape scale (user 2026-12-03: "a version of the mesa but it will be BIG,
like an actual terrain or landscape. maybe other BIG piles of boulder"):
  BigMesa      about 90 x 40 x 70: fluted cliffs (a core and buttress
               columns), a two-tier caprock, painted strata bands, a talus
               skirt of boulders and slabs fallen against the cliff.
               Split into 2 x 2 tiles (BigMesa_1..4), each with its own maps,
               all painted from the one full mesh so the paint runs across.
  BoulderPile  about 40 x 14 x 32: a climbable heap of Boulder-style chunks.
  RockArch     about 30 x 22 x 16: two huge slabs leaning together under a
               capstone; players walk through underneath.
The paint scales with them (`S`: edge strokes, cracks, mottling, occlusion
reach), and their bottoms under the sand are dropped (no texture spent).

In the game (2026-12-03): Rocks.glb is the Model asset 85216237533917
("Desert Rocks"); tools/terrain/place_rocks.luau loads it into
ServerStorage.RockKit and places Workspace.DesertRocks. A rebuild here
changes nothing in game until the new glb is uploaded (a new asset or a new
version of that one) and ROCKS_ASSET is updated, RockKit deleted and the
placement run again.

How (all by script, Blender 5.2 headless):
  1 BLOCKS  each block is convex: a box cut by planes (ellipsoid-tangent for
            chunks, a tapered prism for the column)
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

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rocklib import *  # noqa: E402,F401,F403  (the shared kit: palette, blocks, paint, bake, shapes)

ROCKS = (
    # crack cell (x, y, z studs), crack amount, sand from (fraction of height), S paint scale, strata band height
    dict(name="Boulder", make=boulder, cell=(1.8, 3.6, 1.8), amount=0.65, sand_from=0.55, seed=11),
    dict(name="Spire", make=spire, cell=(1.8, 3.2, 1.8), amount=0.5, sand_from=0.5, seed=13),
    dict(name="BigMesa", make=big_mesa, cell=(7.0, 20.0, 7.0), amount=0.6, sand_from=0.8, seed=21, S=4.0, strata=3.4,
         tiles=(2, 2), open_bottom=True),
    dict(name="BoulderPile", make=boulder_pile, cell=(5.0, 9.0, 5.0), amount=0.4, sand_from=0.5, seed=22, S=2.5,
         open_bottom=True),
    dict(name="RockArch", make=rock_arch, cell=(3.5, 9.0, 3.5), amount=0.55, sand_from=0.55, seed=23, S=2.5,
         open_bottom=True),
)
ONLY = next((a.split("=", 1)[1].split(",") for a in ARGS[1:] if a.startswith("only=")), None)

ROCK_OBJS, OBJ, STATS, BOUNDS, EXPORT, TILES = [], {}, {}, {}, [], {}
for r in ROCKS:
    name = r["name"]
    if ONLY and name not in ONLY:
        continue
    blocks = r["make"]()
    rock = union(name, blocks)
    if r.get("open_bottom"):
        drop_bottom(rock)
    tag(rock, blocks, r["seed"])
    pts = np.array([lk.to_roblox(v.co) for v in rock.data.vertices])
    lo, hi = pts.min(axis=0), pts.max(axis=0)
    BOUNDS[name] = (lo, hi)
    paint = paint_material(name, float(hi[1]), r["sand_from"], r["cell"], r["amount"], r["seed"],
                           S=r.get("S", 1.0), strata=r.get("strata", 0.0))
    stat = {"size": [round(float(x), 2) for x in hi - lo], "sink": SINK,
            "boxCentreAboveGround": round(float(hi[1] + lo[1]) / 2, 3), "mapSize": MAP}
    if r.get("tiles"):
        rock.name = rock.data.name = name + "_full"
        tiles = split_tiles(rock, name, *r["tiles"])
        stat["tiles"] = {}
        for t in tiles:
            sk.unwrap(t, margin=0.01)
            bake(t, paint, high=rock)
            tp = np.array([lk.to_roblox(v.co) for v in t.data.vertices])
            stat["tiles"][t.name] = {"triangles": lk.triangles(t),
                                     "boxCentre": [round(float(x), 3) for x in (tp.min(axis=0) + tp.max(axis=0)) / 2],
                                     "maps": [f"{t.name}_Color.png", f"{t.name}_Normal.png"]}
            t.hide_render = True
        stat["triangles"] = sum(v["triangles"] for v in stat["tiles"].values())
        rock.hide_render = True
        rock.hide_set(True)
        TILES[name] = tiles
        EXPORT.extend(tiles)
        obj = None
    else:
        sk.unwrap(rock, margin=0.01)
        bake(rock, paint)
        rock.hide_render = True
        stat["triangles"] = lk.triangles(rock)
        stat["maps"] = [f"{name}_Color.png", f"{name}_Normal.png"]
        EXPORT.append(rock)
        obj = rock
    STATS[name] = stat
    if obj is not None:
        ROCK_OBJS.append(obj)
        OBJ[name] = obj
    print(f"{name}: {stat}")

if not ONLY:
    for o in scene.objects:
        o.select_set(o in EXPORT)
    bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
                              export_image_format="AUTO")
    print("exported", GLB)
    with open(os.path.join(OUT, "rocks.json"), "w") as fh:
        json.dump(STATS, fh, indent=2)

# tiled pieces move as one in the renders
for name, tiles in TILES.items():
    holder = bpy.data.objects.new(name, None)
    scene.collection.objects.link(holder)
    for t in tiles:
        t.parent = holder
    ROCK_OBJS.append(holder)
    OBJ[name] = holder


# ================================================================ review renders
def put(o, at, yaw=0.0, scale=1.0, copy=False):
    if copy:
        o = o.copy()
        scene.collection.objects.link(o)
    o.location = TB(at)
    o.rotation_euler[2] = math.radians(yaw)
    o.scale = (scale, scale, scale)
    o.hide_render = False
    return o


COPIES = []


def place(o, at, yaw=0.0, scale=1.0, copy=False):
    o = put(o, at, yaw, scale, copy)
    visible(o, True)
    if copy:
        COPIES.append(o)
    return o


def only(*objs):
    for x in ROCK_OBJS + COPIES:
        visible(x, x in objs)


if DO_RENDER:
    dm = stage()

    small = "Boulder" in OBJ and "Spire" in OBJ
    if small:
        bld, spr = OBJ["Boulder"], OBJ["Spire"]
        only(bld, spr)
        place(bld, (6.5, 0, 0))
        put(dm, (-1.0, 0, -1), -15)
        place(spr, (-8.0, 0, 0))
        shoot("rocks_lineup", (-0.5, 8, -34), (-0.5, 3.2, 0), 36, (1800, 760))

    for name, w, h in (("Boulder", 9.3, 4.5), ("Spire", 7.7, 8.5)):
        if name not in OBJ:
            continue
        o = OBJ[name]
        only(o)
        place(o, (0, 0, 0))
        put(dm, (-(w / 2 + 1.8), 0, 2.2), 160)
        s = max(w, h)
        shoot(f"rocks_{o.name}", (s * 0.95, h * 0.55 + s * 0.3, -s * 1.9), (-0.5, h * 0.45, 0.4), 38)
        put(dm, (w / 2 + 1.8, 0, -2.2), -20)
        shoot(f"rocks_{o.name}_back", (-s * 1.05, h * 0.5 + s * 0.32, s * 1.85), (0.4, h * 0.45, -0.4), 38, (1200, 900))
        put(dm, (-(w / 2 + 6), 0, 6), 160)
        shoot(f"rocks_{o.name}_close", (s * 0.42, h * 0.75 + s * 0.1, -s * 0.9), (0, h * 0.5, 0), 40, (1200, 900))

    if small:
        only(bld, spr)
        place(bld, (-6, 0, 3), 40)
        place(bld, (7, 0, -4), 200, 0.55, copy=True)
        place(bld, (9, 0, 7), -25, 0.85, copy=True)
        place(spr, (-2, 0, 13), 130)
        place(spr, (-14, 0, 6), 250, 0.6, copy=True)
        place(bld, (-1, 0, -7), 75, 0.4, copy=True)
        put(dm, (1.8, 0, -1.5), 200)
        shoot("rocks_scene", (7, 8.5, -27), (0.5, 3.2, 4), 34, (1800, 900))

    # ---- landscape pieces: hero, back, and a player's-eye close-up
    BIG = [n for n in ("BigMesa", "BoulderPile", "RockArch") if n in OBJ]
    for name in BIG:
        o = OBJ[name]
        lo, hi = BOUNDS[name]
        w, h, d = hi - lo
        cx, cz = (lo[0] + hi[0]) / 2, (lo[2] + hi[2]) / 2
        span = max(w, d)
        only(o)
        place(o, (0, 0, 0))
        front = (cx - w * 0.12, 0, lo[2] - 3)
        put(dm, front, 160)
        shoot(f"rocks_{name}", (cx + w * 0.7, h * 0.5 + span * 0.2, cz - span * 1.25), (cx, h * 0.38, cz), 30)
        shoot(f"rocks_{name}_close", (front[0] + 7, 6.0, front[2] - 13), (front[0] - 2.5, 5.0, front[2] + 8), 32, (1200, 900))
        put(dm, (cx + w * 0.12, 0, hi[2] + 3), -20)
        shoot(f"rocks_{name}_back", (cx - w * 0.75, h * 0.5 + span * 0.2, cz + span * 1.25), (cx, h * 0.38, cz), 30, (1200, 900))

    if len(BIG) == 3:
        # line-up of the big three with a player
        only(*[OBJ[n] for n in BIG])
        x = 0.0
        for name in ("BoulderPile", "RockArch"):
            lo, hi = BOUNDS[name]
            place(OBJ[name], (x - lo[0], 0, 0))
            x += hi[0] - lo[0] + 6
        put(dm, (x + 1, 0, -4), 180)
        x += 8
        lo, hi = BOUNDS["BigMesa"]
        place(OBJ["BigMesa"], (x - lo[0], 0, 0))
        x += hi[0] - lo[0]
        dist = x * 0.55 / math.tan(math.radians(27))
        shoot("rocks_big_lineup", (x / 2, 22, -dist), (x / 2, 14, 0), 35, (1800, 760))

        # a desert view: the mesa behind, the piles, the small rocks in front
        only(*ROCK_OBJS)
        place(OBJ["BigMesa"], (0, 0, 72), 15)
        place(OBJ["BoulderPile"], (-30, 0, 14), 30)
        place(OBJ["RockArch"], (30, 0, 20), -25)
        if small:
            place(bld, (-8, 0, -8), 40)
            place(bld, (12, 0, -12), 200, 0.6, copy=True)
            place(spr, (19, 0, 2), 130)
        put(dm, (1.5, 0, -15), 200)
        shoot("rocks_landscape", (2, 9, -52), (2, 13, 40), 28, (1800, 900))
