"""
Deadeye, anime beam preview (user, 2026-12-01, from a reference screenshot of
an in-game Roblox beam: "it uses flat colors instead. its cartoony but still
realistic"). Our own design, matched to the reference's look:

  flat colour   every piece is one solid colour (white, pale yellow, yellow)
                with a crisp edge: no gradients inside shapes. A light bloom
                on top gives the glow round the white core.
  realistic     from density and chaos, not shading: dozens of thin wavy
                filaments streaming along the beam, crescents wrapping round
                it in 3D, a ragged crackling burst at the muzzle, teardrop
                sparks flying off along their velocity, a few dark debris
                bits, everything a different size and moving.

Kept from the user's asks: one big wind-up, a flash, the shot ending; pieces
flash and change (new shapes every few frames) rather than bounce; six glass
shields ahead of the head as an arrowhead (subtler now).

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/vfx/deadeye_anime_beam.py -- <out folder> [view:frame]

The figure, its kneel and the rifle are tools/vfx/deadeye_wind.py's.
"""

import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
_src = open(os.path.join(HERE, "deadeye_wind.py"), encoding="utf-8").read()
exec(compile(_src[: _src.index("# ---------------------------------------------------------------- wind pieces")],
             "deadeye_wind.py", "exec"))

import bmesh  # noqa: E402
import math  # noqa: E402
import random  # noqa: E402
from mathutils import Matrix, Quaternion, Vector  # noqa: E402

WHITE, PALE, YELLOW = (255, 254, 246), (255, 240, 160), (255, 212, 58)
if os.environ.get("DEADEYE_PALETTE") == "red":
    PALE = (255, 190, 190)
DEBRIS = (40, 34, 30)
AIM = Vector((0, -1, 0))
STEP = 2  # rendered frames a random pick holds: shapes switch, they don't ease

# ---------------------------------------------------------------- render: EEVEE, light bloom, a baseplate-grey ground
scene.render.engine = "BLENDER_EEVEE"
scene.view_settings.view_transform = "Standard"
scene.render.use_compositing = True
world.use_nodes = True
bg = world.node_tree.nodes.get("Background")
bg.inputs["Color"].default_value = (*lin((150, 196, 230)), 1)
bg.inputs["Strength"].default_value = 0.9
sun = bpy.data.lights.new("Sun", "SUN")
sun.energy = 2.6
sun_o = link(bpy.data.objects.new("Sun", sun))
sun_o.rotation_euler = (math.radians(50), 0, math.radians(35))
COLOURS["ground"] = (128, 132, 138)  # like a Roblox baseplate
for key, rgb in COLOURS.items():
    m = MAT[key]
    m.use_nodes = True
    p = m.node_tree.nodes.get("Principled BSDF")
    p.inputs["Base Color"].default_value = (*lin(rgb), 1)
    p.inputs["Roughness"].default_value = 0.8

g = bpy.data.node_groups.new("Bloom", "CompositorNodeTree")
g.interface.new_socket("Image", in_out="OUTPUT", socket_type="NodeSocketColor")
rl = g.nodes.new("CompositorNodeRLayers")
glare = g.nodes.new("CompositorNodeGlare")
for value in ("Bloom", "BLOOM"):
    try:
        glare.inputs["Type"].default_value = value
        break
    except Exception:
        pass
glare.inputs["Threshold"].default_value = 1.0  # the hot parts glow
glare.inputs["Strength"].default_value = 0.6
glare.inputs["Size"].default_value = 0.5
out_node = g.nodes.new("NodeGroupOutput")
g.links.new(rl.outputs["Image"], glare.inputs["Image"])
g.links.new(glare.outputs["Image"], out_node.inputs[0])
scene.compositing_node_group = g


# ---------------------------------------------------------------- materials: flat
def flat(name, rgb, strength=1.0):
    """One solid colour, unlit, crisp: emission at about 1 shows the colour
    exactly; a little over 1 lets the bloom catch it."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.use_backface_culling = False
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    e = nt.nodes.new("ShaderNodeEmission")
    e.inputs["Color"].default_value = (*lin(rgb), 1)
    e.inputs["Strength"].default_value = strength
    nt.links.new(e.outputs[0], out.inputs["Surface"])
    return m


def veil(name, rgb, opacity, strength=1.0):
    """A flat colour you can see through: the pale yellow body over the white
    core (an opaque shell would hide the core). Still one flat colour."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.surface_render_method = "BLENDED"
    m.use_backface_culling = False
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    clear = nt.nodes.new("ShaderNodeBsdfTransparent")
    e = nt.nodes.new("ShaderNodeEmission")
    e.inputs["Color"].default_value = (*lin(rgb), 1)
    e.inputs["Strength"].default_value = strength
    mix = nt.nodes.new("ShaderNodeMixShader")
    mix.inputs["Fac"].default_value = opacity
    nt.links.new(clear.outputs[0], mix.inputs[1])
    nt.links.new(e.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs["Surface"])
    return m


def glass(name):
    """The shields: faint see-through panes with a pale yellow rim."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.surface_render_method = "BLENDED"
    m.use_backface_culling = False
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    clear = nt.nodes.new("ShaderNodeBsdfTransparent")
    tint = nt.nodes.new("ShaderNodeEmission")
    tint.inputs["Color"].default_value = (*lin(PALE), 1)
    tint.inputs["Strength"].default_value = 1.0
    fres = nt.nodes.new("ShaderNodeLayerWeight")
    fres.inputs["Blend"].default_value = 0.2
    edge = nt.nodes.new("ShaderNodeMath")
    edge.operation = "GREATER_THAN"  # a crisp rim, not a gradient
    edge.inputs[1].default_value = 0.55
    nt.links.new(fres.outputs["Fresnel"], edge.inputs[0])
    mix = nt.nodes.new("ShaderNodeMixShader")
    body = nt.nodes.new("ShaderNodeMath")
    body.operation = "MAXIMUM"
    body.inputs[1].default_value = 0.18  # the pane itself: faint
    nt.links.new(edge.outputs[0], body.inputs[0])
    nt.links.new(body.outputs[0], mix.inputs["Fac"])
    nt.links.new(clear.outputs[0], mix.inputs[1])
    nt.links.new(tint.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs["Surface"])
    return m


M = {
    "white": flat("White", WHITE, 2.2),  # past the bloom threshold: the core glows
    "pale": flat("Pale", PALE, 1.0),
    "paleVeil": veil("PaleVeil", PALE, 0.5),
    "yellow": flat("Yellow", YELLOW, 1.0),
    "debris": flat("Debris", DEBRIS, 1.0),
    "glass": glass("Glass"),
}



# ---------------------------------------------------------------- blended colour (user, 2026-12-01: "maybe for this
# beam we don't only have three tones, and instead we blend colors ... more realistic genshin looking")
# Crisp silhouettes, smooth colour ramps inside, and additive light, so where
# pieces overlap they get hotter. `coord` picks what the ramp runs along:
#   "facing"  middle of the piece (facing the camera) to its rim
#   "length"  a piece's local -Y: 0 at its start (muzzle / head) to 1 at its end
#   "arc"     a crescent's thick middle (0) to its pointed tips (1)
# Colour sets: DEADEYE_PALETTE=red (crimson, proposed 2026-12-01) or the
# default gold. HOT is the white-hot core; the rest run out to the rims/tips.
PALETTES = {
    "gold": dict(HOT=(255, 255, 246), WARM=(255, 238, 150), GOLDEN=(255, 196, 64), EMBER=(255, 132, 36)),
    "red": dict(HOT=(255, 246, 240), WARM=(255, 96, 70), GOLDEN=(226, 18, 36), EMBER=(140, 4, 24), gain=1.6, cover=True, coreGain=2.6),
}
_pal = PALETTES[os.environ.get("DEADEYE_PALETTE", "gold")]
HOT, WARM, GOLDEN, EMBER = _pal["HOT"], _pal["WARM"], _pal["GOLDEN"], _pal["EMBER"]


def blend(name, stops, coord, strength, opacity=1.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.surface_render_method = "BLENDED"
    m.use_backface_culling = False
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    if coord == "facing":
        lw = nt.nodes.new("ShaderNodeLayerWeight")
        lw.inputs["Blend"].default_value = 0.5
        inv = nt.nodes.new("ShaderNodeMath")
        inv.operation = "SUBTRACT"
        inv.inputs[0].default_value = 1.0
        nt.links.new(lw.outputs["Facing"], inv.inputs[1])
        fac = inv.outputs[0]
    else:
        tc = nt.nodes.new("ShaderNodeTexCoord")
        sep = nt.nodes.new("ShaderNodeSeparateXYZ")
        nt.links.new(tc.outputs["Object"], sep.inputs[0])
        mth = nt.nodes.new("ShaderNodeMath")
        if coord == "length":
            mth.operation = "MULTIPLY"
            mth.inputs[1].default_value = -1.0
            nt.links.new(sep.outputs["Y"], mth.inputs[0])
        else:  # arc: x = 1 in the middle, about -0.2 at the tips
            mth.operation = "SUBTRACT"
            mth.inputs[0].default_value = 1.0
            nt.links.new(sep.outputs["X"], mth.inputs[1])
        fac = mth.outputs[0]
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    cr = ramp.color_ramp
    cr.interpolation = "EASE"
    while len(cr.elements) > 1:
        cr.elements.remove(cr.elements[-1])
    cr.elements[0].position = stops[0][0]
    cr.elements[0].color = (*lin(stops[0][1]), 1)
    for pos, rgb in stops[1:]:
        e = cr.elements.new(pos)
        e.color = (*lin(rgb), 1)
    nt.links.new(fac, ramp.inputs["Fac"])
    e = nt.nodes.new("ShaderNodeEmission")
    if name not in ("BCore", "BBurst"):  # dark reds give little light: push the coloured pieces harder
        strength *= _pal.get("gain", 1.0)
    else:
        strength *= _pal.get("coreGain", 1.0)  # the white-hot core has to shine through the shell
    e.inputs["Strength"].default_value = strength * opacity
    nt.links.new(ramp.outputs["Color"], e.inputs["Color"])
    clear = nt.nodes.new("ShaderNodeBsdfTransparent")
    hot = name in ("BCore", "BBurst")
    if _pal.get("cover") and not hot:
        # deep colours: cover what's behind (alpha over) so a dark red stays
        # crimson instead of washing to pink over a bright sky
        e.inputs["Strength"].default_value = 1.0
        m.use_transparency_overlap = False  # one layer per piece: no stripes where its own faces overlap
        mix = nt.nodes.new("ShaderNodeMixShader")
        if coord == "facing":
            # a glow shell: faint where you look straight through it to the
            # core, solid at the rim
            pw = nt.nodes.new("ShaderNodeMath")
            pw.operation = "POWER"
            pw.inputs[1].default_value = 1.4
            nt.links.new(fac, pw.inputs[0])
            al = nt.nodes.new("ShaderNodeMapRange")
            al.inputs["To Min"].default_value = 0.12
            al.inputs["To Max"].default_value = 0.95
            nt.links.new(pw.outputs[0], al.inputs["Value"])
            nt.links.new(al.outputs["Result"], mix.inputs["Fac"])
        else:
            mix.inputs["Fac"].default_value = min(1.0, 0.35 + opacity)
        nt.links.new(clear.outputs[0], mix.inputs[1])
        nt.links.new(e.outputs[0], mix.inputs[2])
        nt.links.new(mix.outputs[0], out.inputs["Surface"])
        return m
    add = nt.nodes.new("ShaderNodeAddShader")  # additive: overlaps get hotter
    nt.links.new(clear.outputs[0], add.inputs[0])
    nt.links.new(e.outputs[0], add.inputs[1])
    nt.links.new(add.outputs[0], out.inputs["Surface"])
    return m


B = {
    "core": blend("BCore", [(0.0, HOT), (0.45, HOT), (1.0, WARM)], "facing", 1.5),
    "body": blend("BBody", [(0.0, WARM), (0.45, GOLDEN), (1.0, EMBER)], "facing", 0.85, 0.6),
    "burst": blend("BBurst", [(0.0, HOT), (0.5, WARM), (1.0, GOLDEN)], "facing", 1.4),
    "burstRim": blend("BBurstRim", [(0.0, WARM), (0.5, GOLDEN), (1.0, EMBER)], "facing", 0.85, 0.55),
    "crescent": blend("BCrescent", [(0.0, HOT), (0.12, WARM), (0.5, GOLDEN), (1.0, EMBER)], "arc", 0.95),
    "filament": blend("BFilament", [(0.0, HOT), (0.1, WARM), (0.45, GOLDEN), (1.0, EMBER)], "length", 0.95),
    "spark": blend("BSpark", [(0.0, HOT), (0.3, WARM), (1.0, EMBER)], "length", 1.2),
    "bolt": blend("BBolt", [(0.0, HOT), (0.5, WARM), (1.0, GOLDEN)], "length", 1.3),
}


# ---------------------------------------------------------------- meshes
def finish(bm, name, mat):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    o = link(bpy.data.objects.new(name, me))
    o.rotation_mode = "QUATERNION"
    o.hide_render = True
    return o


def wobbly_tube(name, mat, seed, rough, sides=18, rings=40):
    """A tube along -Y from 0 to -1, radius about 1, its surface rippled so the
    edge isn't a clean cylinder. Several variants are made and swapped."""
    r = random.Random(seed)
    waves = [(r.uniform(3, 9), r.uniform(0, 6), r.uniform(1, 3), r.uniform(0, 6)) for _ in range(3)]
    bm = bmesh.new()
    grid = []
    for i in range(rings + 1):
        v = i / rings
        row = []
        for j in range(sides):
            a = j / sides * math.tau
            k = 1.0
            for freq, ph, around, ph2 in waves:
                k += rough * math.sin(v * freq * math.tau + ph) * math.sin(a * around + ph2) / 3
            row.append(bm.verts.new((math.cos(a) * k, -v, math.sin(a) * k)))
        grid.append(row)
    for i in range(rings):
        for j in range(sides):
            n = (j + 1) % sides
            bm.faces.new((grid[i][j], grid[i][n], grid[i + 1][n], grid[i + 1][j]))
    bm.faces.new(grid[0])
    bm.faces.new(list(reversed(grid[-1])))
    return finish(bm, name, mat)


def ragged(name, mat, seed, spikes=0.6):
    """A ragged, crackling burst: a fine icosphere with many small jagged
    points and a few long ones, so it reads fuzzy, not folded."""
    r = random.Random(seed)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1.0)
    for v in bm.verts:
        roll = r.random()
        k = 1 - 0.12 * r.random() + spikes * (0.35 * r.random() ** 2 + (0.9 * r.random() if roll < 0.08 else 0))
        v.co = v.co * k
    return finish(bm, name, mat)


def crescent(name, mat, span=math.radians(200), width=0.32, n=36):
    """A flat crescent round the Y axis (in the XZ plane), radius 1, tapered
    to points at both ends, thick in the middle."""
    bm = bmesh.new()
    inner, outer = [], []
    for i in range(n + 1):
        u = i / n
        a = -span / 2 + span * u
        w = width * math.sin(math.pi * u) ** 0.8
        d = Vector((math.cos(a), 0, math.sin(a)))
        inner.append(bm.verts.new(tuple(d * (1 - w / 2))))
        outer.append(bm.verts.new(tuple(d * (1 + w / 2))))
    for i in range(n):
        bm.faces.new((inner[i], outer[i], outer[i + 1], inner[i + 1]))
    return finish(bm, name, mat)


def filament(name, mat, seed, n=24):
    """A thin wavy ribbon along -Y, length 1, tapered at both ends: crossed
    twice so it reads from any side."""
    r = random.Random(seed)
    amp, freq, ph = r.uniform(0.02, 0.06), r.uniform(1.5, 3.5), r.uniform(0, 6)
    bm = bmesh.new()
    for axis in (Vector((1, 0, 0)), Vector((0, 0, 1))):
        left, right = [], []
        for i in range(n + 1):
            u = i / n
            side = Vector((amp * math.sin(u * freq * math.tau + ph), 0, amp * math.cos(u * freq * math.tau + ph)))
            w = 0.5 * math.sin(math.pi * u) ** 0.6
            c = Vector((0, -u, 0)) + side
            left.append(bm.verts.new(tuple(c + axis * w)))
            right.append(bm.verts.new(tuple(c - axis * w)))
        for i in range(n):
            bm.faces.new((left[i], right[i], right[i + 1], left[i + 1]))
    return finish(bm, name, mat)


def teardrop(name, mat):
    """A spark: a teardrop along -Y (head at 0, tail to -1), crossed twice."""
    bm = bmesh.new()
    for axis in (Vector((1, 0, 0)), Vector((0, 0, 1))):
        pts = []
        for i in range(17):
            u = i / 16
            w = 0.5 * math.sin(math.pi * min(1, u * 1.6)) * (1 - u) ** 0.7 if u > 0 else 0
            pts.append((u, w))
        left = [bm.verts.new(tuple(Vector((0, -u, 0)) + axis * w)) for u, w in pts]
        right = [bm.verts.new(tuple(Vector((0, -u, 0)) - axis * w)) for u, w in pts]
        for i in range(16):
            bm.faces.new((left[i], right[i], right[i + 1], left[i + 1]))
    return finish(bm, name, mat)


def bolt(name, mat, seed):
    """A crackle: a jagged zig-zag line, length about 1 along -Y."""
    r = random.Random(seed)
    pts = [Vector((0, 0, 0))]
    for i in range(1, 6):
        pts.append(Vector((r.uniform(-0.18, 0.18), -i / 5, r.uniform(-0.18, 0.18))))
    bm = bmesh.new()
    for a, b in zip(pts, pts[1:]):
        d = (b - a).normalized()
        side = d.cross(Vector((0, 0, 1))).normalized() * 0.035
        bm.faces.new([bm.verts.new(tuple(p)) for p in (a + side, b + side, b - side, a - side)])
    return finish(bm, name, mat)


def hex_panel(name, mat):
    bm = bmesh.new()
    ring = [(math.cos(k * math.pi / 3), math.sin(k * math.pi / 3)) for k in range(6)]
    top = [bm.verts.new((x, 0.04, z)) for x, z in ring]
    bot = [bm.verts.new((x, -0.04, z)) for x, z in ring]
    bm.faces.new(top)
    bm.faces.new(list(reversed(bot)))
    for k in range(6):
        n = (k + 1) % 6
        bm.faces.new((top[k], top[n], bot[n], bot[k]))
    return finish(bm, name, mat)


def cube(name, mat):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    return finish(bm, name, mat)


# ---------------------------------------------------------------- the pieces (variants swap every STEP frames)
core_tubes = [wobbly_tube(f"Core{i}", B["core"], 10 + i, 0.08) for i in range(3)]
pale_tubes = [wobbly_tube(f"Pale{i}", B["body"], 20 + i, 0.16) for i in range(3)]
bursts = [ragged(f"Burst{i}", B["burst"], 30 + i) for i in range(4)]
burst_rims = [ragged(f"BurstRim{i}", B["burstRim"], 40 + i, 0.9) for i in range(4)]
crescents = [crescent(f"Crescent{i}", B["crescent"], span=math.radians(150 + 25 * (i % 4)),
                      width=0.13 + 0.03 * (i % 3)) for i in range(8)]
filaments = [filament(f"Filament{i}", B["filament"], 50 + i) for i in range(34)]
sparks = [teardrop(f"Spark{i}", B["spark"]) for i in range(48)]
bolts = [bolt(f"Bolt{i}", B["bolt"], 120 + i) for i in range(10)]
debris = [cube(f"Debris{i}", M["debris"]) for i in range(14)]
shields = [hex_panel(f"Shield{i}", M["glass"]) for i in range(6)]
ALL = [*core_tubes, *pale_tubes, *bursts, *burst_rims, *crescents, *filaments, *sparks, *bolts, *debris, *shields]
for _o in ALL:
    _o.visible_shadow = False  # light doesn't cast shadows


def put(o, at, quat=None, scale=(1, 1, 1)):
    o.hide_render = False
    o.location = at
    o.rotation_quaternion = quat if quat is not None else Quaternion()
    o.scale = scale


def pick(*keys):
    return random.Random(repr(keys))


def along(d):
    """Points a piece's -Y along `d`."""
    return d.normalized().to_track_quat("-Y", "Z")


def ring_quat(tilt, spin):
    """A crescent's plane: square to the beam, tipped by `tilt`, turned `spin`
    round the beam."""
    return Quaternion((0, 1, 0), spin) @ Quaternion((1, 0, 0), tilt)


# ---------------------------------------------------------------- flying bits
live = []  # sparks and debris: dict(obj, at, vel, born, life, size, kind)
pools = {"spark": sparks, "debris": debris}
nexts = {"spark": 0, "debris": 0}


def spawn(kind, at, vel, born, life, size):
    pool = pools[kind]
    o = pool[nexts[kind] % len(pool)]
    nexts[kind] += 1
    live[:] = [b for b in live if b["obj"] is not o]
    live.append(dict(obj=o, at=at.copy(), vel=vel, born=born, life=life, size=size, kind=kind))


def fly(t):
    for b in live:
        age = t - b["born"]
        if age < 0 or age >= b["life"]:
            continue
        drag = (1 - math.exp(-3 * age)) / 3
        at = b["at"] + b["vel"] * drag + Vector((0, 0, -9 * age * age))
        if b["kind"] == "spark":
            v = b["vel"] * math.exp(-3 * age) + Vector((0, 0, -18 * age))
            s = b["size"] * (1 - age / b["life"]) ** 0.4  # shrinks away: a cut-off, not a fade
            put(b["obj"], at, along(-v if v.length > 1e-3 else AIM), (s * 0.35, s, s * 0.35))
        else:
            s = b["size"]
            put(b["obj"], at, Quaternion((1, 1, 0), age * 9), (s, s, s))


# ---------------------------------------------------------------- the move
def effects(t, frame):
    for o in ALL:
        o.hide_render = True
    muzzle = pose(t)
    at = muzzle + AIM * 0.35
    c, f = t - DRAW, t - FIRE_AT
    charging, firing = 0 <= c < CHARGE, 0 <= f < BEAM
    w = frame // STEP

    # -- the wind-up: a ragged white burst crackling and growing at the
    # muzzle, filaments drawn in, crescents snapping round it
    if charging:
        u = c / CHARGE
        p = pick("charge", w)
        size = 0.35 + 1.25 * u ** 1.5
        i = w % len(bursts)
        put(bursts[i], at, Quaternion((p.random(), p.random(), p.random(), 1)).normalized(), (size,) * 3)
        put(burst_rims[i], at, Quaternion((p.random(), p.random(), p.random(), 1)).normalized(), (size * 1.25,) * 3)
        for k in range(int(3 + 6 * u)):
            q = pick("bolt", w, k)
            d = Vector((q.uniform(-1, 1), q.uniform(-1, 1), q.uniform(-1, 1))).normalized()
            put(bolts[k], at + d * size * 0.6, along(d), (1, size * q.uniform(1.0, 2.2), 1))
        for k in range(int(4 + 14 * u)):
            q = pick("in", w, k)
            d = Vector((q.uniform(-1, 1), q.uniform(-0.5, 1), q.uniform(-1, 1))).normalized()
            dist = q.uniform(2.0, 5.5) * (1 - 0.5 * (frame % STEP) / STEP)
            put(filaments[k], at + d * dist, along(-d), (0.22, q.uniform(1.2, 2.6), 0.22))
        if u > 0.4:
            for k in range(2):
                q = pick("ccres", w, k)
                r = (1.2 + 1.6 * u) * q.uniform(0.9, 1.1)
                put(crescents[k], at, ring_quat(q.uniform(-0.6, 0.6), q.uniform(0, math.tau)), (r, 1, r))

    # -- the release: a huge ragged flash, sparks and debris thrown out
    if 0 <= f < 2 / FPS:
        size = 3.2 if f < 1 / FPS else 4.4
        put(bursts[frame % len(bursts)], at, None, (size,) * 3)
        put(burst_rims[frame % len(bursts)], at, None, (size * 1.2,) * 3)
    if abs(f) < 0.5 / FPS:
        for k in range(24):
            q = pick("spark0", k)
            v = AIM * q.uniform(6, 22) + Vector((q.uniform(-14, 14), q.uniform(-4, 4), q.uniform(-4, 14)))
            spawn("spark", at, v, t, q.uniform(0.3, 0.6), q.uniform(0.6, 1.4))
        for k in range(10):
            q = pick("deb0", k)
            v = Vector((q.uniform(-9, 9), q.uniform(-2, 8), q.uniform(2, 12)))
            spawn("debris", at + Vector((0, 0, -1)), v, t, q.uniform(0.4, 0.7), q.uniform(0.12, 0.28))

    # -- the beam: a flat white core in a pale yellow body, both rippled and
    # swapped for new shapes every STEP frames; filaments streaming along it;
    # crescents snapping round it; sparks flying off; then it pinches out
    if firing:
        k = f / BEAM
        length = REACH * (1 - (1 - min(1, f / 0.12)) ** 3)
        hold = 0.68
        pinch = max(0.0, (k - hold) / (1 - hold)) ** 1.5
        p = pick("beam", w)
        jitter = p.uniform(0.94, 1.06)
        i = w % 3
        core_r = 1.25 * jitter * (1 - pinch)
        pale_r = 2.05 * jitter * (1 - pinch * 1.15)
        if core_r > 0.04:
            put(core_tubes[i], at, None, (core_r, length, core_r))
        if pale_r > 0.04:
            put(pale_tubes[i], at, None, (pale_r, length, pale_r))
        # the ragged burst at the muzzle keeps feeding it
        if pinch < 0.9:
            b = (2.2 + 0.4 * p.random()) * (1 - pinch)
            put(bursts[(w + 1) % len(bursts)], at, Quaternion((p.random(), p.random(), p.random(), 1)).normalized(), (b,) * 3)
            put(burst_rims[(w + 2) % len(bursts)], at, Quaternion((p.random(), p.random(), p.random(), 1)).normalized(), (b * 1.2,) * 3)
            for n in range(4):
                q = pick("fbolt", w, n)
                d = Vector((q.uniform(-1, 1), q.uniform(-0.3, 1), q.uniform(-1, 1))).normalized()
                put(bolts[n], at + d * b * 0.7, along(d), (1, b * q.uniform(0.8, 1.6), 1))
        # filaments: thin wavy streaks streaming along at different radii
        for n, o in enumerate(filaments):
            if pinch > 0.85:
                break
            q = pick("fil", n)
            ang = q.uniform(0, math.tau)
            rad = q.uniform(1.7, 4.2) * (1 - pinch)  # out round the beam, where they show
            span = q.uniform(8, 26)
            speed = q.uniform(90, 160)
            d = (q.uniform(0, length) + speed * f) % max(length - span, 1)
            off = Vector((math.cos(ang), 0, math.sin(ang))) * rad
            if pick("filon", w, n).random() < 0.85:  # some blink out for a moment: flashes, not bounces
                put(o, at + AIM * d + off, None, (q.uniform(0.4, 0.9), span, q.uniform(0.4, 0.9)))
        # crescents: tilted arcs wrapping the beam, each living a few frames
        for n in range(5):
            q = pick("cres", w, n)
            if pinch > 0.7:
                break
            d = q.uniform(5, max(6, length - 4))
            r = q.uniform(4.2, 6.4) * (1 - pinch)  # big arcs, well beyond the beam
            put(crescents[2 + n], at + AIM * d, ring_quat(q.uniform(-0.9, 0.9), q.uniform(0, math.tau)), (r, 1, r))
        # sparks peeling off along it
        if pinch < 0.8:
            for n in range(3):
                q = pick("fspark", frame, n)
                d = q.uniform(2, length - 2)
                out = Vector((q.uniform(-1, 1), 0, q.uniform(-0.5, 1))).normalized()
                spawn("spark", at + AIM * d + out * pale_r, out * q.uniform(6, 14) + AIM * q.uniform(4, 12), t,
                      q.uniform(0.25, 0.45), q.uniform(0.5, 1.1))
        # six glass shields, subtle, as an arrowhead ahead of the head
        tip = at + AIM * length
        if pinch < 0.6:
            for n, o in enumerate(shields):
                q = pick("shield", w, n)
                turn = n * math.tau / 6 + q.uniform(-0.12, 0.12)
                lean = math.radians(40) + q.uniform(-0.1, 0.1)
                outd = Vector((math.cos(turn), 0, math.sin(turn)))
                normal = (outd * math.cos(lean) + AIM * math.sin(lean)).normalized()
                slant = (AIM * math.cos(lean) - outd * math.sin(lean)).normalized()
                centre = tip + AIM * 2.2 + outd * 2.4
                basis = Matrix((normal.cross(slant), normal, slant)).transposed()
                s = 1.15 * q.uniform(0.92, 1.08)
                put(o, centre, basis.to_quaternion(), (s, s, s))
        # the end: as it pinches out, it bursts into sparks along its length
        if abs(k - 0.8) < 0.5 / (FPS * BEAM):
            for n in range(30):
                q = pick("end", n)
                d = length * (n + q.uniform(0, 1)) / 30
                v = Vector((q.uniform(-8, 8), q.uniform(-3, 3), q.uniform(-3, 10)))
                spawn("spark", at + AIM * d, v, t, q.uniform(0.25, 0.45), q.uniform(0.6, 1.2))

    fly(t)


def camera(name, loc, look_at, lens):
    cd = bpy.data.cameras.new(name)
    cd.lens = lens
    cd.clip_end = 500
    cam = link(bpy.data.objects.new(name, cd))
    cam.location = loc
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = (Vector(look_at) - Vector(loc)).to_track_quat("-Z", "Y")
    return cam


cams = {
    # framed like the user's reference: the muzzle on the left, the beam running right
    "bystander": camera("Bystander", (-30, -24, 7.5), (0, -20, 2.6), 24),
    "caster": camera("Caster", (1.2, 16, 7.0), (0.4, -20, 2.6), 26),
    "head": camera("Head", (12, -74, 6.5), (0.4, -93, 2.8), 30),
}

frames = int(round(TOTAL * FPS))
only = ARGS[1] if len(ARGS) > 1 else None
for name, cam in cams.items():
    if only and not only.startswith(name):
        continue
    scene.camera = cam
    live.clear()
    for i in range(frames):
        effects(i / FPS, i)
        if only and ":" in only and int(only.split(":")[1]) != i:
            continue
        scene.render.filepath = os.path.join(OUT, f"{name}_{i:03d}.png")
        bpy.ops.render.render(write_still=True)
print(f"rendered {frames} frames to {OUT}")
