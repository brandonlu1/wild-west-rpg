"""
Deadeye, Genshin-style preview (user, 2026-12-01: "i still want you to use the
assumptions but right now its genuinely too cartoony. think of the style of
VFX in genshin impact. that is what i want to build"; then "rebuild it in
blender not in studio"). A style reference only: our own shapes and colours.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/vfx/deadeye_genshin.py -- <out folder>

The rules kept: anime direction, three tones (white-hot core, gold, amber),
no black outlines, everything moving, crisp cut-offs (no long soft fades),
pieces that switch every few frames rather than bounce. What makes it
Genshin-like rather than cartoony: clean sharp silhouettes that GLOW (each
piece is an additive emissive shader, the core hotter than the edge, and the
compositor's bloom), crisp geometric layers (a rotating sigil, crisp rings),
four-point glints and sparkles, a fast wind-up into a hard release, and an
ending that bursts into glints.

What the user asked for, all here: one big wind-up, a flash, the shot; things
flash and change; subtle shock rings, dust, wind lines and sparks; six glass
shields in front of the head like an arrowhead.

The figure, its kneel and the rifle are tools/vfx/deadeye_wind.py's (run
first, up to its effects); this switches the render to EEVEE.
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

TEX = {
    "glint": os.path.join(HERE, "out", "deadeye_genshin", "tex", "glint.png"),
    "sigil": os.path.join(HERE, "out", "deadeye_genshin", "tex", "sigil.png"),
    "ring": os.path.join(HERE, "out", "deadeye_genshin", "tex", "ring_crisp.png"),
    "glow": os.path.join(HERE, "out", "deadeye_real", "tex", "glow.png"),
}
WHITE, GOLD, AMBER = (255, 250, 236), (255, 196, 80), (240, 122, 34)
SAND = (214, 186, 140)
AIM = Vector((0, -1, 0))
STEP = 2  # rendered frames each pick holds (12 fps: a new shape every 1/6 s ... the game: every 2 to 3 of 60)

# ---------------------------------------------------------------- render: EEVEE, bloom, lit figure
scene.render.engine = "BLENDER_EEVEE"
scene.render.film_transparent = False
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


def lit_material(m, rgb):
    """The figure, rifle and ground: plain lit colour."""
    m.use_nodes = True
    p = m.node_tree.nodes.get("Principled BSDF")
    p.inputs["Base Color"].default_value = (*lin(rgb), 1)
    p.inputs["Roughness"].default_value = 0.75


for key, rgb in COLOURS.items():
    lit_material(MAT[key], rgb)


def bloom():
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
    glare.inputs["Threshold"].default_value = 1.4
    glare.inputs["Strength"].default_value = 0.45
    glare.inputs["Size"].default_value = 0.45
    out = g.nodes.new("NodeGroupOutput")
    g.links.new(rl.outputs["Image"], glare.inputs["Image"])
    g.links.new(glare.outputs["Image"], out.inputs[0])
    scene.compositing_node_group = g


bloom()


# ---------------------------------------------------------------- materials
IMAGES = {}


def image(key):
    if key not in IMAGES:
        IMAGES[key] = bpy.data.images.load(TEX[key])
    return IMAGES[key]


def energy(name, rgb, strength, tex=None, facing=None):
    """Additive glow: emission added over a fully clear surface. `tex`: an
    alpha texture shaping it (planes). `facing`: (edge, power) so a tube is
    hot in the middle and falls off to its edge, a crisp silhouette with a
    glowing body. The node `Strength` is driven per frame for the flicker."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.surface_render_method = "BLENDED"
    m.use_backface_culling = False
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    add = nt.nodes.new("ShaderNodeAddShader")
    clear = nt.nodes.new("ShaderNodeBsdfTransparent")
    emit = nt.nodes.new("ShaderNodeEmission")
    emit.inputs["Color"].default_value = (*lin(rgb), 1)
    gain = nt.nodes.new("ShaderNodeValue")
    gain.name = "Gain"
    gain.outputs[0].default_value = strength
    shape = gain.outputs[0]
    if tex:
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = image(tex)
        t.extension = "CLIP"
        mul = nt.nodes.new("ShaderNodeMath")
        mul.operation = "MULTIPLY"
        nt.links.new(t.outputs["Alpha"], mul.inputs[0])
        nt.links.new(shape, mul.inputs[1])
        shape = mul.outputs[0]
    if facing:
        lw = nt.nodes.new("ShaderNodeLayerWeight")
        lw.inputs["Blend"].default_value = facing[0]
        inv = nt.nodes.new("ShaderNodeMath")
        inv.operation = "SUBTRACT"
        inv.inputs[0].default_value = 1.0
        nt.links.new(lw.outputs["Facing"], inv.inputs[1])
        pw = nt.nodes.new("ShaderNodeMath")
        pw.operation = "POWER"
        nt.links.new(inv.outputs[0], pw.inputs[0])
        pw.inputs[1].default_value = facing[1]
        mul = nt.nodes.new("ShaderNodeMath")
        mul.operation = "MULTIPLY"
        nt.links.new(pw.outputs[0], mul.inputs[0])
        nt.links.new(shape, mul.inputs[1])
        shape = mul.outputs[0]
    nt.links.new(shape, emit.inputs["Strength"])
    nt.links.new(clear.outputs[0], add.inputs[0])
    nt.links.new(emit.outputs[0], add.inputs[1])
    nt.links.new(add.outputs[0], out.inputs["Surface"])
    return m


def glass(name):
    """The shields: a faint gold-tinted see-through body and a hot gold edge
    (Fresnel), so each reads as a crystal pane, not a cartoon tile."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.surface_render_method = "BLENDED"
    m.use_backface_culling = False
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    mix = nt.nodes.new("ShaderNodeMixShader")
    clear = nt.nodes.new("ShaderNodeBsdfTransparent")
    body = nt.nodes.new("ShaderNodeBsdfPrincipled")
    body.inputs["Base Color"].default_value = (*lin((255, 236, 196)), 1)
    body.inputs["Roughness"].default_value = 0.08
    body.inputs["Metallic"].default_value = 0.2
    mix.inputs["Fac"].default_value = 0.28
    nt.links.new(clear.outputs[0], mix.inputs[1])
    nt.links.new(body.outputs[0], mix.inputs[2])
    edge = nt.nodes.new("ShaderNodeEmission")
    edge.inputs["Color"].default_value = (*lin(GOLD), 1)
    fres = nt.nodes.new("ShaderNodeLayerWeight")
    fres.inputs["Blend"].default_value = 0.35
    gain = nt.nodes.new("ShaderNodeMath")
    gain.operation = "MULTIPLY"
    gain.name = "Gain"
    gain.inputs[1].default_value = 2.4
    nt.links.new(fres.outputs["Fresnel"], gain.inputs[0])
    nt.links.new(gain.outputs[0], edge.inputs["Strength"])
    add = nt.nodes.new("ShaderNodeAddShader")
    nt.links.new(mix.outputs[0], add.inputs[0])
    nt.links.new(edge.outputs[0], add.inputs[1])
    nt.links.new(add.outputs[0], out.inputs["Surface"])
    return m


def soft(name, rgb, tex, opacity):
    """Dust: a lit, see-through puff (not a glow), its shape from `tex`'s
    alpha. Its `Gain` is the opacity."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.surface_render_method = "BLENDED"
    m.use_backface_culling = False
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    body = nt.nodes.new("ShaderNodeBsdfDiffuse")
    body.inputs["Color"].default_value = (*lin(rgb), 1)
    clear = nt.nodes.new("ShaderNodeBsdfTransparent")
    mix = nt.nodes.new("ShaderNodeMixShader")
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = image(tex)
    t.extension = "CLIP"
    gain = nt.nodes.new("ShaderNodeMath")
    gain.operation = "MULTIPLY"
    gain.name = "Gain"
    gain.inputs[1].default_value = opacity
    nt.links.new(t.outputs["Alpha"], gain.inputs[0])
    nt.links.new(gain.outputs[0], mix.inputs["Fac"])
    nt.links.new(clear.outputs[0], mix.inputs[1])
    nt.links.new(body.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs["Surface"])
    return m


def set_gain(m, value):
    node = m.node_tree.nodes.get("Gain")
    if node.type == "VALUE":
        node.outputs[0].default_value = value
    else:
        node.inputs[1].default_value = value


# ---------------------------------------------------------------- meshes
def finish_mesh(bm, name, mat):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    o = link(bpy.data.objects.new(name, me))
    o.rotation_mode = "QUATERNION"
    o.hide_render = True
    return o


def plane(name, mat, size=1.0):
    """A square facing +Z, `size` across."""
    bm = bmesh.new()
    h = size / 2
    vs = [bm.verts.new(v) for v in ((-h, -h, 0), (h, -h, 0), (h, h, 0), (-h, h, 0))]
    face = bm.faces.new(vs)
    uv = bm.loops.layers.uv.new()
    for loop, co in zip(face.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
        loop[uv].uv = co
    return finish_mesh(bm, name, mat)


def tube(name, mat, sides=24):
    """A unit tube along -Y from 0 to -1, radius 1, with rounded caps."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=sides, radius1=1.0, radius2=1.0, depth=1.0)
    for v in bm.verts:
        x, y, z = v.co
        v.co = Vector((x, -(z + 0.5), y))  # the cone runs along Z: lay it along -Y from 0 to -1
    return finish_mesh(bm, name, mat)


def ball(name, mat, subdiv=3):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=1.0)
    return finish_mesh(bm, name, mat)


def sliver(name, mat):
    """A streak: two crossed diamonds along -Y, sharp at both ends, length 1,
    so it reads from any side."""
    bm = bmesh.new()
    for axis in (Vector((1, 0, 0)), Vector((0, 0, 1))):
        a = bm.verts.new((0, 0, 0))
        b = bm.verts.new(tuple(axis * 0.5 + Vector((0, -0.3, 0))))
        c = bm.verts.new((0, -1, 0))
        d = bm.verts.new(tuple(-axis * 0.5 + Vector((0, -0.3, 0))))
        bm.faces.new((a, b, c, d))
    return finish_mesh(bm, name, mat)


def hex_panel(name, mat):
    """A bevelled hexagonal pane, 2 studs across corner to corner, 0.12 thick, in XZ, facing +Y."""
    bm = bmesh.new()
    ring = []
    for k in range(6):
        a = k * math.pi / 3
        ring.append((math.cos(a), math.sin(a)))
    top = [bm.verts.new((x * 0.92, 0.06, z * 0.92)) for x, z in ring]
    mid_f = [bm.verts.new((x, 0.0, z)) for x, z in ring]
    bot = [bm.verts.new((x * 0.92, -0.06, z * 0.92)) for x, z in ring]
    bm.faces.new(top)
    bm.faces.new(list(reversed(bot)))
    for k in range(6):
        n = (k + 1) % 6
        bm.faces.new((top[k], top[n], mid_f[n], mid_f[k]))
        bm.faces.new((mid_f[k], mid_f[n], bot[n], bot[k]))
    return finish_mesh(bm, name, mat)


# ---------------------------------------------------------------- the pieces
M = {
    "sigil": energy("Sigil", GOLD, 1.8, tex="sigil"),
    "sigil2": energy("Sigil2", WHITE, 1.4, tex="sigil"),
    "core": energy("ChargeCore", WHITE, 4.0, facing=(0.5, 1.6)),
    "coreGlow": energy("ChargeGlow", GOLD, 1.2, tex="glow"),
    "streak": energy("Streak", WHITE, 3.0),
    "streakGold": energy("StreakGold", GOLD, 2.0),
    "flash": energy("Flash", WHITE, 5.0, tex="glint"),
    "ring": energy("Ring", GOLD, 2.0, tex="ring"),
    "beamCore": energy("BeamCore", WHITE, 3.2, facing=(0.45, 1.2)),
    "beamHalo": energy("BeamHalo", GOLD, 1.1, facing=(0.35, 2.4)),
    "beamHaze": energy("BeamHaze", AMBER, 0.45, facing=(0.25, 3.5)),
    "head": energy("Head", WHITE, 3.5, tex="glint"),
    "headGlow": energy("HeadGlow", GOLD, 1.2, tex="glow"),
    "spark": energy("Spark", WHITE, 3.5, tex="glint"),
    "sparkGold": energy("SparkGold", GOLD, 2.5, tex="glint"),
    "wind": energy("Wind", WHITE, 0.8),
    "dust": soft("Dust", SAND, "glow", 0.7),
    "glass": glass("Glass"),
}

sigils = [plane("SigilOuter", M["sigil"], 1.0), plane("SigilInner", M["sigil2"], 1.0)]
charge_core = ball("ChargeCore", M["core"])
charge_glow = plane("ChargeGlow", M["coreGlow"])
streaks = [sliver(f"Streak{i}", M["streak"] if i % 2 else M["streakGold"]) for i in range(12)]
flash = plane("Flash", M["flash"])
rings = [plane(f"Ring{i}", M["ring"]) for i in range(6)]
beam_core = tube("BeamCore", M["beamCore"])
beam_halo = tube("BeamHalo", M["beamHalo"])
beam_haze = tube("BeamHaze", M["beamHaze"])
head = plane("Head", M["head"])
head_glow = plane("HeadGlow", M["headGlow"])
shields = [hex_panel(f"Shield{i}", M["glass"]) for i in range(6)]
winds = [sliver(f"Wind{i}", M["wind"]) for i in range(8)]
sparks = [plane(f"Spark{i}", M["spark"] if i % 3 else M["sparkGold"]) for i in range(40)]
dusts = [plane(f"Dust{i}", M["dust"]) for i in range(16)]
ALL = [*sigils, charge_core, charge_glow, *streaks, flash, *rings, beam_core, beam_halo, beam_haze, head, head_glow,
       *shields, *winds, *sparks, *dusts]

CAM = None  # the camera being rendered (billboards face it)


def put(o, at, quat=None, scale=(1, 1, 1)):
    o.hide_render = False
    o.location = at
    o.rotation_quaternion = quat if quat is not None else Quaternion()
    o.scale = scale


def facing_cam(at, spin=0.0):
    q = (CAM.location - at).to_track_quat("Z", "Y")
    return q @ Quaternion((0, 0, 1), spin)


def across_aim(spin=0.0):
    """A plane square to the shot (its +Z along the aim)."""
    return AIM.to_track_quat("Z", "Y") @ Quaternion((0, 0, 1), spin)


def pick(*keys):
    """The same random numbers for STEP frames, then new ones."""
    return random.Random(repr(keys))  # a string seed: the same every run


# ---------------------------------------------------------------- spawned bits: sparks, dust, rings
class Burst:
    def __init__(self, pool):
        self.pool, self.live, self.next = pool, [], 0

    def spawn(self, **kw):
        o = self.pool[self.next % len(self.pool)]
        self.next += 1
        self.live = [b for b in self.live if b["obj"] is not o]
        self.live.append(dict(obj=o, **kw))


spark_fx, dust_fx, ring_fx = Burst(sparks), Burst(dusts), Burst(rings)


def run_bursts(t):
    for fx in (spark_fx, dust_fx, ring_fx):
        keep = []
        for b in fx.live:
            age = t - b["born"]
            if age < 0 or age >= b["life"]:
                b["obj"].hide_render = True
                if age < b["life"]:
                    keep.append(b)
                continue
            keep.append(b)
            u = age / b["life"]
            if fx is spark_fx:
                at = b["at"] + b["vel"] * age + Vector((0, 0, -14 * age * age))
                size = b["size"] * (1 - u) ** 0.5  # shrinks to a point: a cut-off, not a fade
                put(b["obj"], at, facing_cam(at, b["spin"] + age * 6), (size, size, size))
            elif fx is dust_fx:
                at = b["at"] + b["vel"] * (1 - (1 - u) ** 2) * b["life"]
                size = b["size"] * (0.6 + 0.9 * u)
                set_gain(M["dust"], 0.7 * (1 - u * u))
                put(b["obj"], at, facing_cam(at, b["spin"]), (size, size, size))
            else:
                size = b["from"] + (b["to"] - b["from"]) * (1 - (1 - u) ** 3)
                put(b["obj"], b["at"], across_aim(b["spin"]), (size, size, size))
        fx.live = keep


# ---------------------------------------------------------------- the move
def effects(t, frame):
    for o in ALL:
        o.hide_render = True
    muzzle = pose(t)
    at = muzzle + AIM * 0.3
    c = t - DRAW
    f = t - FIRE_AT
    charging = 0 <= c < CHARGE
    firing = 0 <= f < BEAM
    window = frame // STEP
    g = pick("glow", window)

    # -- the wind-up: a sigil that snaps bigger in three steps and turns, a
    # hot core growing, streaks drawn in, dust pushed out along the ground
    if charging:
        u = c / CHARGE
        stage = 1 + min(2, int(u * 3))  # snaps, not grows
        size = (2.2, 3.6, 5.2)[stage - 1] * g.uniform(0.96, 1.04)
        put(sigils[0], at, across_aim(t * 2.4), (size, size, size))
        put(sigils[1], at + AIM * 0.05, across_aim(-t * 3.6 + 0.4), (size * 0.62,) * 3)
        r = 0.25 + 0.55 * ease_in(u)
        put(charge_core, at, None, (r * g.uniform(0.9, 1.1),) * 3)
        glow = 2.4 + 5 * ease_in(u)
        put(charge_glow, at, facing_cam(at), (glow, glow, glow))
        set_gain(M["core"], 3 + 3 * u)
        # streaks: each lives a few frames, flying in to the muzzle
        n = 3 + int(9 * u)
        for i in range(n):
            s = pick("streak", window, i)
            d = Vector((s.uniform(-1, 1), s.uniform(-1, 1), s.uniform(-0.6, 1))).normalized()
            dist = s.uniform(2.5, 6.0) * (1 - ((frame % STEP) / STEP) * 0.6)
            length = s.uniform(1.0, 2.2)
            o = streaks[i]
            put(o, at + d * dist, (-d).to_track_quat("-Y", "Z"), (0.18, length, 0.18))
        if frame % 2 == 0 and u > 0.25:
            for k in range(2):
                s = pick("dust", frame, k)
                a = s.uniform(0, math.tau)
                base = Vector((math.cos(a) * 1.5, math.sin(a) * 1.5, 0.4))
                dust_fx.spawn(at=root.location * Vector((1, 1, 0)) + base, vel=base.normalized() * 6 + Vector((0, 0, 1.2)),
                              born=t, life=0.55, size=s.uniform(1.6, 2.6), spin=s.uniform(0, 6))

    # -- the release: a flash (a huge four-point glint), a crisp shock ring,
    # sparks and dust thrown out
    if 0 <= f < 2 / FPS:
        size = 9 if f < 1 / FPS else 14
        put(flash, at, facing_cam(at, 0.2 * frame), (size, size, size))
    if abs(f) < 0.5 / FPS:
        ring_fx.spawn(at=at, born=t, life=0.25, spin=0.0, **{"from": 2.0, "to": 12.0})
        for k in range(16):
            s = pick("spark0", k)
            v = (AIM * s.uniform(8, 26) + Vector((s.uniform(-9, 9), s.uniform(-9, 9), s.uniform(-2, 12))))
            spark_fx.spawn(at=at, vel=v, born=t, life=s.uniform(0.3, 0.55), size=s.uniform(0.5, 1.0), spin=s.uniform(0, 6))
        for k in range(8):
            s = pick("dust0", k)
            a = s.uniform(0, math.tau)
            base = Vector((math.cos(a), math.sin(a), 0.2))
            dust_fx.spawn(at=root.location * Vector((1, 1, 0)) + base * 2, vel=base * 10, born=t, life=0.7,
                          size=s.uniform(2.2, 3.4), spin=s.uniform(0, 6))

    # -- the beam: a white-hot core in a gold halo and a faint amber haze,
    # its head racing out, widths and brightness snapping to new values
    # every STEP frames; it holds, then narrows hard and bursts into glints
    if firing:
        k = f / BEAM
        length = REACH * ease_out(f / 0.12)
        hold = 0.7
        narrow = ease_in(max(0.0, (k - hold) / (1 - hold)))
        b = pick("beam", window)
        wf = b.uniform(0.92, 1.08)
        for o, radius, mat, base, cut in ((beam_haze, 2.9, "beamHaze", 0.45, 0.0), (beam_halo, 2.0, "beamHalo", 1.1, 0.15),
                                          (beam_core, 0.95, "beamCore", 3.2, 0.3)):
            left = max(0.0, 1 - narrow * (1.4 - cut))  # the outer layers go first
            if left <= 0.02:
                continue
            r = radius * wf * left
            put(o, at, None, (r, length, r))
            set_gain(M[mat], base * b.uniform(0.85, 1.15))
        tip = at + AIM * length
        if narrow < 0.95:
            hs = 7.5 * wf * (1 - narrow)
            put(head, tip, facing_cam(tip, frame * 0.35), (hs, hs, hs))
            put(head_glow, tip, facing_cam(tip), (hs * 1.8,) * 3)
            # the muzzle keeps burning while it fires
            put(charge_glow, at, facing_cam(at), (6 * (1 - narrow),) * 3)
            put(charge_core, at, None, (0.8 * (1 - narrow),) * 3)
        # the six glass shields: an arrowhead ahead of the head, snapping to
        # new angles every STEP frames, flung apart as the beam narrows
        right, up = Vector((1, 0, 0)), Vector((0, 0, 1))
        for i, o in enumerate(shields):
            s = pick("shield", window, i)
            turn = i * math.tau / 6 + s.uniform(-0.15, 0.15)
            lean = math.radians(40) + s.uniform(-0.12, 0.12)
            out = right * math.cos(turn) + up * math.sin(turn)
            normal = (out * math.cos(lean) + AIM * math.sin(lean)).normalized()
            slant = (AIM * math.cos(lean) - out * math.sin(lean)).normalized()
            scatter = narrow * 8
            centre = tip + AIM * 2.6 + out * (2.8 + scatter) + AIM * scatter * 0.5
            basis = Matrix((normal.cross(slant), normal, slant)).transposed()
            if narrow < 0.9:
                size = 1.45 * s.uniform(0.9, 1.1)
                put(o, centre, basis.to_quaternion(), (size, size, size))
        # thin crisp shock rings popping along the beam
        if frame % 2 == 0 and k < 0.75:
            s = pick("ring", frame)
            ring_fx.spawn(at=at + AIM * s.uniform(6, max(8, length - 6)), born=t, life=0.22, spin=s.uniform(0, 6),
                          **{"from": 3.0, "to": 9.5})
        # wind lines racing along it
        for i, o in enumerate(winds):
            if k > 0.75:
                break
            a = i * math.tau / len(winds) + 0.4
            off = Vector((math.cos(a), 0, math.sin(a))) * (4.2 + 0.6 * (i % 2))
            d = (i * 11 + 140 * f) % max(length - 10, 1)
            put(o, at + AIM * d + off, AIM.to_track_quat("-Y", "Z"), (0.12, 9, 0.12))
        # sparks breaking off along the beam, dust kicked up under it
        if k < 0.75:
            for j in range(3):
                s = pick("spark", frame, j)
                along = at + AIM * s.uniform(4, length - 2)
                out = Vector((s.uniform(-1, 1), 0, s.uniform(-0.4, 1))).normalized()
                spark_fx.spawn(at=along + out * 2.4, vel=out * s.uniform(5, 12) + AIM * 6, born=t,
                               life=s.uniform(0.25, 0.45), size=s.uniform(0.4, 0.8), spin=s.uniform(0, 6))
            if frame % 2 == 0:
                s = pick("dustU", frame)
                g0 = at + AIM * s.uniform(5, length)
                dust_fx.spawn(at=Vector((g0.x, g0.y, 0.4)), vel=Vector((s.uniform(-3, 3), 0, 2)), born=t, life=0.6,
                              size=s.uniform(2, 3), spin=s.uniform(0, 6))
        # the ending: as it narrows, the whole beam bursts into glints
        if abs(k - 0.82) < 0.5 / (FPS * BEAM):
            for j in range(26):
                s = pick("end", j)
                along = at + AIM * (length * (j + s.uniform(0, 1)) / 26)
                v = Vector((s.uniform(-6, 6), s.uniform(-2, 2), s.uniform(-2, 9)))
                spark_fx.spawn(at=along, vel=v, born=t, life=s.uniform(0.25, 0.45), size=s.uniform(0.7, 1.3),
                               spin=s.uniform(0, 6))

    run_bursts(t)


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
    "bystander": camera("Bystander", (24, -12, 6.5), (0, -14, 3.0), 24),
    "caster": camera("Caster", (1.2, 16, 7.0), (0.4, -20, 2.6), 26),
    # close on the head, where the six shields ride (too small to judge from the wide views)
    "head": camera("Head", (13, -76, 6.5), (0.4, -93, 2.8), 30),
}

frames = int(round(TOTAL * FPS))
only = ARGS[1] if len(ARGS) > 1 else None  # e.g. "bystander:18" renders one frame for a quick look
for name, cam in cams.items():
    if only and not only.startswith(name):
        continue
    CAM = cam
    scene.camera = cam
    for fx in (spark_fx, dust_fx, ring_fx):
        fx.live, fx.next = [], 0
    for i in range(frames):
        effects(i / FPS, i)
        if only and ":" in only and int(only.split(":")[1]) != i:
            continue
        scene.render.filepath = os.path.join(OUT, f"{name}_{i:03d}.png")
        bpy.ops.render.render(write_still=True)
print(f"rendered {frames} frames to {OUT}")
