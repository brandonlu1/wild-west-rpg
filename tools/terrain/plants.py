"""
Desert plants for the Wild West RPG, painted to sit with the rocks
(tools/terrain/rocks.py): soft gradients, light caught on ridges and tops,
painted details instead of geometry, smooth shading.

User 2026-12-03: "lets build the cactus next ... Lets also do... shrubs? like
little desert shrubs."

  Saguaro        about 15 studs tall: a ribbed column, two arms and a bud,
                 cream blossoms on the tips. The landmark cactus.
  SaguaroYoung   about 7 studs: one ribbed column, no arms yet.
  BarrelCactus   about 2.7 studs: a squat ribbed barrel, a crown of coral
                 flowers, a pup at its side.
  SageBush       about 4 x 2.6 studs: soft grey-green leaf clumps, a few
                 lilac specks.
  DryBrush       about 5 x 3 studs: a dome of bare twigs with sparse olive
                 tufts. Big enough for a rattlesnake to hide in.
  GrassTuft      about 2.5 x 1.8 studs: golden blades fanning out.

Every plant is one mesh with one baked colour map (no normal map: the shape
and smooth shading carry the light). Spines, leaf strokes and flower specks
are painted, not modelled. Parts overlap inside one mesh instead of being
booleaned together; faces buried inside another part are deleted. Origin on
the ground at the foot; the foot goes SINK below the ground like the rocks.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/terrain/plants.py -- <out.glb> [render] [only=A,B]
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from plantlib import *  # noqa: E402,F401,F403

ONLY = next((a[5:].split(",") for a in ARGS[1:] if a.startswith("only=")), None)


# ---------------------------------------------------------------- the plants
def saguaro():
    m = Mesh()
    lean = Vector((0.25, 0, 0.12))
    trunk = thin(spline([(0, -SINK, 0), (0, 4, 0), Vector((0, 9, 0)) + lean * 0.4, Vector((0, 13.4, 0)) + lean], 0.5))
    tip, tdir, tr = ribbed(m, trunk, lambda f: 1.28 + 0.1 * math.sin(math.pi * min(1, f * 1.6)) - 0.12 * f, 12, 0.15,
                           dome=0.8, twist=0.12)
    arms = (
        # control points (Roblox axes), radius at the root and the tip
        ([(0.3, 5.4, 0.1), (1.6, 5.2, 0.25), (2.55, 5.65, 0.35), (2.95, 6.7, 0.4), (3.05, 8.2, 0.42), (3.0, 10.4, 0.4)],
         0.86, 0.8),
        ([(-0.3, 7.4, -0.15), (-1.55, 7.15, -0.55), (-2.35, 7.7, -0.8), (-2.65, 8.8, -0.9), (-2.7, 10.4, -0.92),
          (-2.6, 12.0, -0.9)], 0.78, 0.72),
        ([(0.1, 9.7, -0.3), (0.55, 9.65, -1.35), (0.75, 10.3, -1.95), (0.8, 11.0, -2.1)], 0.5, 0.48),
    )
    tips = [(tip, tdir, tr)]
    for pts, r0, r1 in arms:
        path = thin(spline(pts, 0.35), 6.0, 1.2)
        tips.append(ribbed(m, path, lambda f, a=r0, b=r1: a + (b - a) * f, 10, 0.15, dome=0.85, twist=0.1))
    rnd = random.Random(5)
    for i, (tp, td, r) in enumerate(tips[:3]):
        for k in range(3 if i == 0 else 2):
            a = td.orthogonal().normalized()
            th = 2 * math.pi * k / (3 if i == 0 else 2) + rnd.uniform(0, 1)
            side = (a * math.cos(th) + td.cross(a) * math.sin(th))
            at = tp - td * (r * 0.28) + side * (r * 0.7)
            flower(m, at, (td * 1.0 + side * 0.65), 0.46, 5, PETALS, seed=10 * i + k)
    return m.finish("Saguaro")


def saguaro_young():
    m = Mesh()
    path = thin(spline([(0, -SINK, 0), (0, 3, 0), (0.18, 6.3, 0.1)], 0.5))
    ribbed(m, path, lambda f: 0.98 + 0.06 * math.sin(math.pi * f) - 0.08 * f, 12, 0.15, dome=0.9, twist=0.15)
    return m.finish("SaguaroYoung")


def barrel_cactus():
    m = Mesh()
    path = thin(spline([(0, -SINK, 0), (0, 0.8, 0), (0, 1.75, 0)], 0.3), 5.0, 0.6)
    tip, td, r = ribbed(m, path, lambda f: 1.02 + 0.2 * math.sin(math.pi * min(1, f * 1.25)), 16, 0.13, dome=0.5,
                        twist=0.25)
    pup = thin(spline([(1.05, -SINK, 0.55), (1.2, 0.2, 0.65), (1.28, 0.6, 0.7)], 0.25), 5.0, 0.5)
    ribbed(m, pup, lambda f: 0.5 + 0.06 * math.sin(math.pi * f), 12, 0.13, dome=0.6, twist=0.2)
    for k in range(6):
        th = 2 * math.pi * k / 6 + 0.3
        side = Vector((math.cos(th), 0, math.sin(th)))
        at = tip - td * 0.12 + side * 0.6
        flower(m, at, td + side * 0.5, 0.26, 6, PETALS, seed=40 + k)
    return m.finish("BarrelCactus")


def sage_bush():
    """A low dome of leafy clumps with a few yellow daisies standing above it
    on short stalks (a desert shrub in bloom), stems showing at the foot."""
    m = Mesh()
    rnd = random.Random(61)
    spots = [((0, 1.0, 0), 0.85)]
    for k in range(6):
        th = 2 * math.pi * k / 6 + rnd.uniform(-0.2, 0.2)
        rr = rnd.uniform(1.15, 1.4)
        spots.append(((math.cos(th) * rr, rnd.uniform(0.5, 0.65), math.sin(th) * rr * 0.9), rnd.uniform(0.6, 0.72)))
    for k in range(3):
        th = 2 * math.pi * k / 3 + 0.5
        spots.append(((math.cos(th) * 0.6, rnd.uniform(1.35, 1.5), math.sin(th) * 0.55), rnd.uniform(0.52, 0.6)))
    for i, (c, r) in enumerate(spots):
        leafy(m, c, (r * 0.92, r * 0.74, r * 0.92), 60 + i, leaves=28, core_subdiv=1, tone=rnd.random())
    for k in range(6):
        th = 2 * math.pi * k / 6 + 0.4
        out = Vector((math.cos(th), 0, math.sin(th)))
        stalk(m, [Vector((0, -SINK, 0)) + out * 0.15, Vector((0, 0.15, 0)) + out * 0.9, Vector((0, 0.4, 0)) + out * 1.4],
              0.08, 0.045, part=STEM, tone=k / 6)
    for k in range(6):
        th = 2 * math.pi * k / 6 + rnd.uniform(-0.3, 0.3)
        rr = rnd.uniform(0.4, 1.3)
        foot = Vector((math.cos(th) * rr, 1.0, math.sin(th) * rr * 0.9))
        top = foot + Vector((math.cos(th) * 0.25, rnd.uniform(1.15, 1.45), math.sin(th) * 0.25))
        stalk(m, [foot, (foot + top) / 2 + Vector((0.05, 0, 0)), top], 0.035, 0.025, part=STEM, cap=False)
        flower(m, top - Vector((0, 0.05, 0)), Vector((math.cos(th) * 0.4, 1, math.sin(th) * 0.4)), 0.24, 7, PETALS,
               seed=70 + k)
    return m.finish("SageBush")


def dry_brush():
    """A low, wide, dense tangle of bare twigs on a woody body that shows above
    the sand (user 2026-12-03: "a body that shows above the ground"; the
    design's rattlesnakes hide in brush): a stubby trunk with roots flaring
    into the sand, four gnarled limbs reaching out low, and the twigs
    (three levels of branching, a few small olive tufts) growing out of those.
    Low enough to step over, thick enough to hide a snake."""
    m = Mesh()
    rnd = random.Random(77)

    def twig(start, direction, length, r0, depth, tone):
        pts = [Vector(start)]
        d = Vector(direction).normalized()
        segs = 3 if depth == 0 else 2
        for s_ in range(segs):
            d = (d + Vector((rnd.uniform(-0.3, 0.3), rnd.uniform(-0.08, 0.12), rnd.uniform(-0.3, 0.3)))).normalized()
            pts.append(pts[-1] + d * (length / segs))
        stalk(m, pts, r0, r0 * 0.4, sides=3, part=STEM, tone=tone, t0=0.3 if depth == 0 else 0.5)
        if depth < 2:
            for k in range(3 if depth == 0 else 2):
                at = rnd.uniform(0.35, 0.85)
                i = min(int(at * segs), segs - 1)
                base = pts[i] + (pts[i + 1] - pts[i]) * (at * segs - i)
                side = Vector((rnd.uniform(-1, 1), rnd.uniform(0.1, 0.7), rnd.uniform(-1, 1)))
                twig(base, (d + side * 0.9).normalized(), length * rnd.uniform(0.45, 0.65), r0 * 0.6, depth + 1, tone)
        elif rnd.random() < 0.5:
            leafy(m, pts[-1], (0.17, 0.13, 0.17), rnd.randint(0, 999), leaves=6, leaf=(0.2, 0.13, 0.04), core_subdiv=1,
                  tone=rnd.random())

    # the body: a short thick trunk, leaning a little, roots into the sand
    fork = Vector((0.08, 0.52, -0.03))
    stalk(m, [Vector((0, -SINK, 0)), Vector((0.03, 0.12, 0.02)), Vector((0.06, 0.34, -0.01)), fork], 0.3, 0.23,
          sides=6, part=STEM, tone=0.3, t0=0.0, t1=0.25)
    for k in range(5):
        th = 2 * math.pi * k / 5 + 0.3 + rnd.uniform(-0.25, 0.25)
        out = Vector((math.cos(th), 0, math.sin(th)))
        stalk(m, [Vector((0, 0.16, 0)) + out * 0.08, out * 0.45 + Vector((0, 0.02, 0)), out * 0.78 + Vector((0, -SINK, 0))],
              0.15, 0.07, sides=5, part=STEM, tone=0.2, t0=0.0, t1=0.15)
    # four gnarled limbs reaching out low from the top of the trunk; the twigs grow from them
    limbs = []
    for k in range(4):
        th = 2 * math.pi * k / 4 + 0.4 + rnd.uniform(-0.2, 0.2)
        out = Vector((math.cos(th), 0, math.sin(th)))
        end = fork + out * rnd.uniform(0.55, 0.7) + Vector((0, rnd.uniform(0.12, 0.24), 0))
        mid = (fork + end) / 2 + Vector((0, 0.1, 0)) + out.cross(Vector((0, 1, 0))) * rnd.uniform(-0.1, 0.1)
        stalk(m, [fork + Vector((0, -0.08, 0)), mid, end], 0.18, 0.11, sides=5, part=STEM, tone=k / 4, t0=0.2, t1=0.35)
        limbs.append((end, th))
    # low, wide twigs: a dense cover a snake can sit under
    for k in range(11):
        end, lth = limbs[k % 4]
        th = lth + (k // 4 - 1) * 0.6 + rnd.uniform(-0.2, 0.2)
        tilt = rnd.uniform(1.7, 3.0)
        start = end + Vector((rnd.uniform(-0.05, 0.05), rnd.uniform(-0.05, 0.0), rnd.uniform(-0.05, 0.05)))
        twig(start, Vector((math.cos(th) * tilt, 1.0, math.sin(th) * tilt)), rnd.uniform(1.9, 2.4), 0.09, 0, k / 11)
    return m.finish("DryBrush")


def grass_tuft():
    m = Mesh()
    rnd = random.Random(91)
    for k in range(18):
        th = 2 * math.pi * k / 18 + rnd.uniform(-0.2, 0.2)
        out = Vector((math.cos(th), 0, math.sin(th)))
        lean = rnd.uniform(0.25, 0.75)
        h = rnd.uniform(1.1, 1.9)
        base = out * rnd.uniform(0.05, 0.3) + Vector((0, -SINK, 0))
        pts = [base + out * (lean * h * (s / 4) ** 1.7) + Vector((0, h * (s / 4) - 0.25 * (s / 4) ** 2 * lean * h, 0))
               for s in range(5)]
        stalk(m, pts, (0.09, 0.025), (0.015, 0.01), sides=3, part=STEM, tone=rnd.random(),
              hint=Vector((-math.sin(th), 0, math.cos(th))))
    return m.finish("GrassTuft")


# ---------------------------------------------------------------- paint
def plant_material(name, kind):
    """kind: 'cactus' | 'barrel' | 'sage' | 'brush' | 'grass'."""
    m = bpy.data.materials.new(name + "_paint")
    g = Graph(m)
    bsdf = g.nodes["Principled BSDF"]
    tc = g.node("ShaderNodeTexCoord")
    pos, nrm = tc.outputs["Object"], tc.outputs["Normal"]
    _, _, z = g.split(pos)
    _, _, nz = g.split(nrm)
    part = g.attr("part")

    def is_part(v):
        n = g.node("ShaderNodeMath", operation="COMPARE")
        g.feed(part, n.inputs[0])
        n.inputs[1].default_value = v
        n.inputs[2].default_value = 0.4
        return n.outputs[0]

    ao = g.node("ShaderNodeAmbientOcclusion", samples=16, only_local=True)
    ao.inputs["Distance"].default_value = 0.9
    cavity = g.ss(0.95, 0.45, ao.outputs["AO"])
    up = g.ss(0.2, 0.95, nz)

    if kind in ("cactus", "barrel"):
        P = CACTUS if kind == "cactus" else BARREL
        rib = g.attr("rib")
        along = g.attr("along")
        col = g.lerp(rgb(P["deep"]), rgb(P["mid"]), g.ss(0.0, 0.6, rib))
        col = g.lerp(col, rgb(P["light"]), g.ss(0.72, 1.0, rib))
        col = g.lerp(col, rgb(P["top"]), g.math("MULTIPLY", up, 0.75))
        # soft painted mottling, then the corky foot and the sand dust
        mot = g.math("SUBTRACT", g.noise(pos, 0.9, 2.0), 0.5)
        col = g.vec("SCALE", col, scale=g.math("ADD", 1.0, g.math("MULTIPLY", mot, 0.18)))
        col = g.lerp(col, rgb(P["cork"]), g.ss(0.9, 0.1, z))
        col = g.lerp(col, rgb(SAND), g.ss(0.25, -0.25, z))
        # spines: light dots along every crest
        step = 1.9 if kind == "cactus" else 4.2
        fr = g.math("FRACT", g.math("MULTIPLY", along, step))
        dot = g.math("MULTIPLY", g.ss(0.17, 0.06, g.math("ABSOLUTE", g.math("SUBTRACT", fr, 0.5))), g.ss(0.9, 0.985, rib))
        col = g.lerp(col, rgb(P["spine"]), g.math("MULTIPLY", dot, 0.95))
        col = g.lerp(col, rgb(P["deep"]), g.math("MULTIPLY", cavity, 0.7))
        bloom = rgb(PETAL) if kind == "cactus" else rgb(CORAL)
        t = g.attr("t")
        petal = g.lerp(g.vec("SCALE", bloom, scale=0.82), bloom, g.ss(0.0, 0.8, t))
        col = g.lerp(col, petal, is_part(PETALS))
        col = g.lerp(col, rgb(POLLEN), is_part(CENTRE))
    elif kind == "sage":
        t = g.attr("t")
        tone = g.attr("tone")
        col = g.lerp(rgb(SAGE["deep"]), rgb(SAGE["mid"]), g.ss(0.0, 0.6, t))
        col = g.lerp(col, rgb(SAGE["light"]), g.math("MULTIPLY", g.ss(0.4, 1.0, t), g.math("ADD", 0.35, g.math("MULTIPLY", up, 0.6))))
        mot = g.math("SUBTRACT", g.noise(pos, 1.3, 2.0), 0.5)
        col = g.vec("SCALE", col, scale=g.math("ADD", 0.94, g.math("ADD", g.math("MULTIPLY", mot, 0.14),
                                                                   g.math("MULTIPLY", tone, 0.1))))
        col = g.lerp(col, rgb(SAGE["deep"]), g.math("MULTIPLY", cavity, 0.7))
        twig = g.lerp(rgb(TWIG["dark"]), rgb(TWIG["light"]), t)
        col = g.lerp(col, twig, is_part(STEM))
        petal = g.lerp(g.vec("SCALE", rgb(SAGE["speck"]), scale=0.85), rgb(SAGE["speck"]), g.ss(0.0, 0.8, t))
        col = g.lerp(col, petal, is_part(PETALS))
        col = g.lerp(col, rgb((196, 120, 52)), is_part(CENTRE))
    elif kind == "brush":
        t = g.attr("t")
        twig = g.lerp(rgb(TWIG["dark"]), rgb(TWIG["light"]), g.ss(0.0, 1.0, t))
        twig = g.lerp(twig, rgb(TWIG["bleach"]), g.math("MULTIPLY", up, 0.6))
        twig = g.lerp(twig, rgb(TWIG["dark"]), g.ss(0.4, -0.2, z))
        leaf = g.lerp(rgb(OLIVE["deep"]), rgb(OLIVE["light"]), g.math("ADD", g.math("MULTIPLY", t, 0.6),
                                                                    g.math("MULTIPLY", g.attr("tone"), 0.3)))
        col = g.lerp(twig, leaf, is_part(LEAF))
        col = g.lerp(col, rgb(TWIG["dark"]), g.math("MULTIPLY", cavity, 0.5))
    else:  # grass
        t = g.attr("t")
        col = g.lerp(rgb(GRASS["low"]), rgb(GRASS["mid"]), g.ss(0.0, 0.45, t))
        col = g.lerp(col, rgb(GRASS["tip"]), g.ss(0.5, 1.0, t))
        col = g.vec("SCALE", col, scale=g.math("ADD", 0.9, g.math("MULTIPLY", g.attr("tone"), 0.2)))
    gam = g.node("ShaderNodeGamma")
    g.feed(col, gam.inputs["Color"])
    gam.inputs["Gamma"].default_value = 2.2
    g.feed(gam.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.85
    return m


PLANTS = (
    # name, builder, paint, map size
    ("Saguaro", saguaro, "cactus", 1024),
    ("SaguaroYoung", saguaro_young, "cactus", 512),
    ("BarrelCactus", barrel_cactus, "barrel", 512),
    ("SageBush", sage_bush, "sage", 512),
    ("DryBrush", dry_brush, "brush", 256),
    ("GrassTuft", grass_tuft, "grass", 128),
)

STATS, OBJ = {}, {}
for name, build, kind, size in PLANTS:
    if ONLY and name not in ONLY:
        continue
    obj = build()
    paint = plant_material(name, kind)
    sk.unwrap(obj, margin=0.01)
    bake(obj, paint, size=size, normal=False)
    co = np.array([v.co[:] for v in obj.data.vertices])
    P = np.stack((-co[:, 0], co[:, 2], co[:, 1]), axis=1)
    lo, hi = P.min(axis=0), P.max(axis=0)
    STATS[name] = {"size": [round(float(x), 3) for x in hi - lo], "boxCentreAboveGround": round(float((lo[1] + hi[1]) / 2), 3),
                   "sink": SINK, "triangles": lk.triangles(obj), "mapSize": size, "maps": [f"{name}_Color.png"]}
    print(name, STATS[name])
    OBJ[name] = obj

if not ONLY:
    for o in scene.objects:
        o.select_set(o.name in OBJ and OBJ[o.name] is o)
    bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=True, export_image_format="AUTO")
    print("exported", GLB)
    with open(os.path.join(OUT, "plants.json"), "w") as fh:
        json.dump(STATS, fh, indent=2)


# ================================================================ previews
ROCKS_GLB = os.path.join(os.path.dirname(os.path.dirname(HERE)), "art", "rocks", "Rocks.glb")


def import_rocks(names):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=ROCKS_GLB)
    got = {}
    for o in [o for o in bpy.data.objects if o not in before]:
        base = o.name.split(".")[0]
        if o.type == "MESH" and base in names and base not in got:
            o.parent = None
            got[base] = o
        else:
            bpy.data.objects.remove(o)
    return got


def copy(o, at, yaw=0.0, scale=1.0):
    c = o.copy()
    scene.collection.objects.link(c)
    c.location = TB(at)
    c.rotation_euler = (0, 0, math.radians(yaw))
    c.scale = (scale,) * 3
    c.hide_render = False
    return c


if DO_RENDER:
    dm = stage()
    for o in OBJ.values():
        o.hide_render = True
    shown = []

    def show(name, at, yaw=0.0, scale=1.0):
        if name in OBJ:
            shown.append(copy(OBJ[name], at, yaw, scale))

    def clear():
        for o in shown:
            bpy.data.objects.remove(o)
        shown.clear()

    # the line-up with the player stand-in
    dm.location = TB((-5.2, 0, -1.5))
    for name, x in (("Saguaro", -10.5), ("SaguaroYoung", -2.5), ("BarrelCactus", 1.8), ("SageBush", 6.2),
                    ("DryBrush", 12.0), ("GrassTuft", 16.6)):
        show(name, (x, 0, 0), 15)
    shoot("plants_lineup", (3.0, 9.0, -36.0), (3.0, 5.5, 0), 34, (1800, 760))
    clear()

    # close-ups
    if "Saguaro" in OBJ:
        dm.location = TB((4.2, 0, -1.0))
        show("Saguaro", (0, 0, 0), 15)
        shoot("plants_Saguaro", (5.0, 7.5, -19.0), (0.6, 7.0, 0), 40, (1000, 1200))
        shoot("plants_Saguaro_top", (3.5, 15.5, -6.5), (0.4, 12.6, 0), 45, (1200, 900))
        clear()
    dm.location = TB((-3.5, 0, 1.5))
    show("BarrelCactus", (0, 0, 0), 30)
    show("SageBush", (4.2, 0, 1.2), 0)
    show("GrassTuft", (1.6, 0, -1.6), 0)
    show("SaguaroYoung", (-1.4, 0, 3.2), 0)
    shoot("plants_small", (3.0, 4.4, -9.0), (1.2, 1.3, 0.6), 40, (1500, 900))
    clear()
    dm.location = TB((-3.6, 0, 0.5))
    show("DryBrush", (0, 0, 0), 0)
    show("GrassTuft", (2.8, 0, -1.4), 60)
    shoot("plants_DryBrush", (3.4, 2.4, -10.8), (0.2, 1.0, 0), 38, (1500, 900))
    clear()

    # a desert corner with the rocks already in the game
    if not ONLY:
        rocks = import_rocks({"Boulder", "Spire"})
        for o in rocks.values():
            o.hide_render = True
        dm.location = TB((0.6, 0, 5.5))
        for name, at, yaw, sc in (("Saguaro", (9, 0, 14), 40, 1.0), ("Saguaro", (-16, 0, 26), 200, 1.15),
                                  ("SaguaroYoung", (-5, 0, 9), 0, 1.0), ("BarrelCactus", (3.5, 0, 2.5), 10, 1.0),
                                  ("BarrelCactus", (-8.5, 0, 4.0), 80, 0.8), ("SageBush", (-3.5, 0, 3.5), 0, 1.0),
                                  ("SageBush", (13, 0, 8), 120, 1.2), ("DryBrush", (6, 0, 6), 30, 1.0),
                                  ("GrassTuft", (1.2, 0, 1.0), 0, 1.0), ("GrassTuft", (-1.8, 0, 6.5), 90, 1.2),
                                  ("GrassTuft", (8.5, 0, 2.0), 30, 0.9), ("GrassTuft", (-10.5, 0, 9.0), 0, 1.1)):
            show(name, at, yaw, sc)
        shown.append(copy(rocks["Boulder"], (-11, 0, 14), 30, 1.0))
        shown.append(copy(rocks["Spire"], (17, 0, 24), -20, 1.3))
        shoot("plants_scene", (0, 5.5, -14), (0, 4.2, 10), 30, (1800, 900))
    print("plant previews done")
