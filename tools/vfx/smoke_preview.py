"""
Smoke and dust preview: the game's smoke and dust as they look now, next to
the new flipbook looks, drawn the way Roblox draws particles (camera-facing
cards stepping through a 4x4 flipbook while they grow, drift and fade), so
the user can compare them on a page (user, 2026-12-06: "they are SUPER
cartoony right now").

Scenes, the commonest kinds in the game (inventory 2026-12-06):
  pistol     a revolver shot's smoke. Now: ShotArt's drawn cream puffs
             (ink outline, cel shadow) that swell and shrink away
  rifle      a rifle or shotgun blast. Now: LongGunArt's solid grey balls
  slam       a boss slamming into sand. Now: RockArt.impact's flat outlined
             sand discs and hard sand ring
  footsteps  a boss running. Now: LegendFx's three-tone cel puffs at each step
Looks: now, and soft, billow, wisp (tools/vfx/smoke_flipbook.py), all
moving the same proposed way: bigger and longer-lived than now, fading out
instead of shrinking, smoke drifting up, dust rolling out low.

Run headless from the repo root after `python tools/vfx/smoke_flipbook.py`
(all looks) and `python tools/vfx/smoke_flipbook.py before`:
  blender.exe --background --factory-startup --python tools/vfx/smoke_preview.py -- tools/vfx/out/smoke_anim [scene ...]
Writes <out>/<scene>_<look>_<frame>.png at 30 frames a second.
"""

import math
import os
import random
import sys

import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
TEX = os.path.join(HERE, "out", "smoke")
ARGS = sys.argv[sys.argv.index("--") + 1:]
OUT = os.path.abspath(ARGS[0])
os.makedirs(OUT, exist_ok=True)

FPS = 30
SECONDS = 2.0
START = 0.25  # when each scene's event happens
GRID = 4
CELLS = GRID * GRID
LOOKS = ("now", "soft", "billow", "wisp")
UP = Vector((0, 0, 1))
MUZZLE = Vector((0.6, 2.6, 3.45))
FORWARD = Vector((0, 1, 0))
SLAM_AT = Vector((0, 10, 0))
SMOKE = (222, 219, 212)
SAND = (238, 222, 192)  # dust is the ground's colour made lighter and greyer, or on sand it vanishes
CEL_SAND = (214, 182, 132)  # LegendFx's SAND body tone

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
try:
    scene.render.engine = "BLENDER_EEVEE"
except TypeError:
    scene.render.engine = "BLENDER_EEVEE_NEXT"
scene.render.resolution_x, scene.render.resolution_y = 640, 400
scene.view_settings.view_transform = "Standard"
try:
    scene.eevee.taa_render_samples = 16
except AttributeError:
    pass
world = bpy.data.worlds.new("Sky")
world.use_nodes = True
next(n for n in world.node_tree.nodes if n.type == "BACKGROUND").inputs["Color"].default_value = (0.42, 0.55, 0.72, 1)
scene.world = world
sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
sun.data.energy = 3.5
sun.rotation_euler = (math.radians(50), 0, math.radians(35))
scene.collection.objects.link(sun)


def linear(rgb):
    return [(c / 255) ** 2.2 for c in rgb]


def blended(m):
    for attr, value in (("surface_render_method", "BLENDED"), ("blend_method", "BLEND")):
        try:
            setattr(m, attr, value)
        except (AttributeError, TypeError):
            pass


def solid(name, rgb, alpha=1.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*linear(rgb), 1)
    bsdf.inputs["Roughness"].default_value = 0.6
    bsdf.inputs["Alpha"].default_value = alpha
    blended(m)
    return m, bsdf


def block(name, centre, size, rgb):
    bpy.ops.mesh.primitive_cube_add(size=1, location=centre)
    o = bpy.context.active_object
    o.name = name
    o.scale = size
    o.data.materials.append(solid(name, rgb)[0])
    return o


IMAGES = {}


def image(name):
    if name not in IMAGES:
        IMAGES[name] = bpy.data.images.load(os.path.join(TEX, name + ".png"), check_existing=True)
    return IMAGES[name]


LIVE = []
CARD_MESH = None


class Card:
    """A particle: a camera-facing square showing one cell of a texture
    (grid 4 for a flipbook, 1 for a single picture), tinted and faded. Its
    own material carries its cell, tint and fade, as a Roblox particle does."""

    def __init__(self, name, texture, grid):
        global CARD_MESH
        if CARD_MESH is None:
            CARD_MESH = bpy.data.meshes.new("Card")
            CARD_MESH.from_pydata([(-0.5, -0.5, 0), (0.5, -0.5, 0), (0.5, 0.5, 0), (-0.5, 0.5, 0)], [], [(0, 1, 2, 3)])
            uv = CARD_MESH.uv_layers.new(name="UVMap")
            for loop, co in zip(CARD_MESH.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
                uv.data[loop.index].uv = co
            CARD_MESH.materials.append(None)  # one slot, which each card fills from its object
        self.ob = bpy.data.objects.new(name, CARD_MESH)
        self.ob.visible_shadow = False  # Roblox particles cast no shadow
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        nt = m.node_tree
        nt.nodes.clear()
        coord = nt.nodes.new("ShaderNodeTexCoord")
        scale = nt.nodes.new("ShaderNodeVectorMath")
        scale.operation = "MULTIPLY"
        scale.inputs[1].default_value = (1 / grid, 1 / grid, 1)
        shift = nt.nodes.new("ShaderNodeVectorMath")
        shift.operation = "ADD"
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = image(texture)
        tex.extension = "CLIP"
        tint = nt.nodes.new("ShaderNodeRGB")
        mul = nt.nodes.new("ShaderNodeMixRGB")
        mul.blend_type = "MULTIPLY"
        mul.inputs["Fac"].default_value = 1.0
        fade = nt.nodes.new("ShaderNodeValue")
        alpha = nt.nodes.new("ShaderNodeMath")
        alpha.operation = "MULTIPLY"
        emit = nt.nodes.new("ShaderNodeEmission")
        clear = nt.nodes.new("ShaderNodeBsdfTransparent")
        mix = nt.nodes.new("ShaderNodeMixShader")
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        nt.links.new(coord.outputs["UV"], scale.inputs[0])
        nt.links.new(scale.outputs[0], shift.inputs[0])
        nt.links.new(shift.outputs[0], tex.inputs["Vector"])
        nt.links.new(tex.outputs["Color"], mul.inputs["Color1"])
        nt.links.new(tint.outputs[0], mul.inputs["Color2"])
        nt.links.new(mul.outputs[0], emit.inputs["Color"])
        nt.links.new(tex.outputs["Alpha"], alpha.inputs[0])
        nt.links.new(fade.outputs[0], alpha.inputs[1])
        nt.links.new(alpha.outputs[0], mix.inputs["Fac"])
        nt.links.new(clear.outputs[0], mix.inputs[1])
        nt.links.new(emit.outputs[0], mix.inputs[2])
        nt.links.new(mix.outputs[0], out.inputs["Surface"])
        blended(m)
        self.ob.material_slots[0].link = "OBJECT"  # the mesh is shared; each card's material rides on the object
        self.ob.material_slots[0].material = m
        scene.collection.objects.link(self.ob)
        self.grid, self.shift, self.tint, self.fade = grid, shift, tint, fade
        self.ob.hide_render = True
        LIVE.append(self)

    def show(self, where, width, height, angle, cell, rgb, alpha, cam_rot):
        if alpha <= 0.003 or width <= 0.01:
            self.ob.hide_render = True
            return
        row, col = divmod(cell, self.grid)
        self.shift.inputs[1].default_value = (col / self.grid, (self.grid - 1 - row) / self.grid, 0)  # Roblox reads rows top first
        self.tint.outputs[0].default_value = (*linear(rgb), 1)
        self.fade.outputs[0].default_value = alpha
        self.ob.matrix_world = Matrix.Translation(where) @ cam_rot @ Matrix.Rotation(angle, 4, "Z") @ Matrix.Diagonal((width, height, 1, 1))
        self.ob.hide_render = False

    def hide(self):
        self.ob.hide_render = True


class Ball:
    """LongGunArt's and the Armadillo's smoke today: a solid ball part."""

    def __init__(self, name, rgb):
        bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=12, radius=0.5)
        self.ob = bpy.context.active_object
        self.ob.name = name
        for p in self.ob.data.polygons:
            p.use_smooth = True
        m, self.bsdf = solid(name, rgb)
        self.ob.data.materials.append(m)
        self.ob.hide_render = True
        LIVE.append(self)

    def show(self, where, size, alpha):
        if alpha <= 0.003 or size <= 0.01:
            self.ob.hide_render = True
            return
        self.ob.location = where
        self.ob.scale = (size, size, size)
        self.bsdf.inputs["Alpha"].default_value = alpha
        self.ob.hide_render = False

    def hide(self):
        self.ob.hide_render = True


def ease_out(x):
    x = min(max(x, 0.0), 1.0)
    return 1 - (1 - x) ** 3


def drift(p0, v0, drag, accel, age):
    """Where a particle is `age` seconds after leaving p0 at v0, slowed by
    drag (as ParticleEmitter.Drag) and pushed by a steady acceleration."""
    k = (1 - math.exp(-drag * age)) / drag if drag > 0 else age
    return p0 + v0 * k + accel * (0.5 * age * age)


def puff(name, texture, grid, t0, life, p0, v0, size, rgb, cam_rot, drag=2.5, accel=Vector((0, 0, 0)), squash=1.0,
         spin=0.0, angle=0.0, fade_from=0.45, shrink=False, opacity=1.0):
    """A particle with the proposed motion: grows fast then slows, steps
    through its flipbook over its life, holds at `opacity` and fades out from
    `fade_from` (or, for today's looks, shrinks away instead)."""
    card = Card(name, texture, grid)

    def update(t):
        age = t - t0
        f = age / life
        if f < 0 or f >= 1:
            card.hide()
            return
        if shrink:  # today's drawn puffs: swell to full over a third of the life, then shrink to nothing, never fading
            s = size[1] * (0.4 + 0.6 * min(1.0, f / 0.3)) * (1 if f < 0.3 else max(0.0, 1 - (f - 0.3) / 0.7))
            alpha = 1.0
        else:
            s = size[0] + (size[1] - size[0]) * ease_out(f)
            alpha = opacity * min(1.0, f / 0.1) * (1 - max(0.0, (f - fade_from) / (1 - fade_from)) ** 1.2)
        cell = min(CELLS - 1, int(f * CELLS)) if grid > 1 else 0
        card.show(drift(p0, v0, drag, accel, age), s * squash, s, angle + spin * age, cell, rgb, alpha, cam_rot)

    return update


def ball(name, t0, life, p0, travel, size, rgb):
    """LongGunArt's smoke today: a grey ball tweened (Quad Out) bigger,
    along and up, and from 0.35 transparent to gone."""
    b = Ball(name, rgb)

    def update(t):
        f = (t - t0) / life
        if f < 0 or f >= 1:
            b.hide()
            return
        e = 1 - (1 - f) ** 2
        b.show(p0 + travel * e, size[0] + (size[1] - size[0]) * e, 0.65 * (1 - e))

    return update


def sand_ring(name, t0, radius):
    """RockArt's sand ring today: a flat hard-edged disc widening to the
    radius in 0.22 s, then gone."""
    bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=1.0, depth=0.05, location=(SLAM_AT.x, SLAM_AT.y, 0.03))
    ob = bpy.context.active_object
    ob.name = name
    m, bsdf = solid(name, (238, 204, 150), 0.85)
    ob.data.materials.append(m)
    ob.hide_render = True

    class Ring:
        def hide(self):
            ob.hide_render = True

    LIVE.append(Ring())

    def update(t):
        f = (t - t0) / 0.22
        if f < 0 or f >= 1:
            ob.hide_render = True
            return
        r = radius * ease_out(f)
        ob.scale = (r, r, 1)
        ob.hide_render = False

    return update


# ---------------------------------------------------------------- props and cameras
block("Ground", (0, 10, -0.1), (200, 200, 0.2), (214, 186, 140))
shooter = [block("Torso", (0, 0, 3.0), (2, 1, 2), (52, 60, 78)), block("Head", (0, 0, 4.55), (1.1, 1.1, 1.1), (200, 160, 120)),
           block("Legs", (0, 0, 1.0), (1.8, 0.9, 2.0), (40, 44, 58)), block("Arm", (0.6, 0.9, 3.5), (0.5, 1.8, 0.5), (52, 60, 78)),
           block("Gun", (0.6, 2.1, 3.5), (0.25, 1.0, 0.32), (48, 46, 50))]
boss = block("Boss", (0, 10, 4), (3.0, 2.6, 4.2), (88, 70, 58))
runner = [block("RunnerBody", (0, 10, 5), (3.5, 2.2, 4.5), (88, 70, 58)), block("RunnerLegL", (0, 10, 1.4), (1.1, 1.1, 2.8), (60, 48, 40)),
          block("RunnerLegR", (0, 10, 1.4), (1.1, 1.1, 2.8), (60, 48, 40))]

CAMERAS = {
    "gun": (Vector((4.0, -3.0, 5.0)), Vector((0.6, 6.0, 3.2)), 32),
    "slam": (Vector((11.0, -2.0, 9.0)), Vector((0, 10.0, 1.0)), 30),
    "footsteps": (Vector((0.0, -8.0, 6.5)), Vector((0, 10.0, 2.2)), 28),
}
cams = {}
for key, (where_from, look_at, lens) in CAMERAS.items():
    cam = bpy.data.objects.new("Cam" + key, bpy.data.cameras.new("Cam" + key))
    cam.data.lens = lens
    scene.collection.objects.link(cam)
    cam.location = where_from
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = (look_at - where_from).to_track_quat("-Z", "Y")
    cams[key] = cam


def rot_of(cam):
    return cam.rotation_quaternion.to_matrix().to_4x4()


# ---------------------------------------------------------------- scenes
def pistol(look, rng, cam_rot):
    if look == "now":  # ShotArt: 3 drawn puffs, 0.55-0.9 studs, 0.5 s, forward 3.5/s and up 1.4/s, swell then shrink
        return [puff(f"P{i}", "smoke_puff", 1, START + i * 0.03, 0.5 * rng.uniform(0.8, 1.2), MUZZLE + FORWARD * 0.4,
                     FORWARD * 3.5 + UP * 1.4, (0.0, rng.uniform(0.55, 0.9)), (255, 255, 255), cam_rot, drag=4.0,
                     angle=rng.uniform(-3, 3), shrink=True) for i in range(3)]
    side = Vector((1, 0, 0))  # Red Dead's revolver: a few puffs streaming along the shot, gone in about 1.2 s, and one faint haze
    puffs = [puff(f"P{i}", look, GRID, START + i * 0.012, rng.uniform(1.1, 1.5), MUZZLE + FORWARD * 0.3,
                  FORWARD * rng.uniform(5, 7) + UP * rng.uniform(0.3, 0.8) + side * rng.uniform(-0.6, 0.6),
                  (0.6, rng.uniform(2.0, 2.8)), SMOKE, cam_rot, drag=2.6, accel=UP * 0.5, spin=rng.uniform(-0.4, 0.4),
                  angle=rng.uniform(-3, 3), opacity=0.7) for i in range(3)]
    return puffs + [puff("PHaze", look, GRID, START + 0.05, 1.7, MUZZLE + FORWARD * 1.5, FORWARD * 1.5 + UP * 0.3, (2.0, 4.0), SMOKE,
                         cam_rot, drag=1.0, accel=UP * 0.3, angle=rng.uniform(-3, 3), opacity=0.25)]


def rifle(look, rng, cam_rot):
    if look == "now":  # LongGunArt: 6 grey balls, 0.4 growing to 1.3-2.4, forward 0.6-2.4 and up 0.4-1.4 over 1.0-1.7 s
        return [ball(f"B{i}", START, rng.uniform(1.0, 1.7), MUZZLE + FORWARD * 0.3,
                     FORWARD * rng.uniform(0.6, 2.4) + UP * rng.uniform(0.4, 1.4) + Vector((rng.uniform(-0.4, 0.4), 0, 0)),
                     (0.4, rng.uniform(1.3, 2.4)), (rng.randint(170, 212),) * 3) for i in range(6)]
    side = Vector((1, 0, 0))
    puffs = [puff(f"R{i}", look, GRID, START + i * 0.01, rng.uniform(1.4, 1.9), MUZZLE + FORWARD * 0.3,
                  FORWARD * rng.uniform(7, 11) + UP * rng.uniform(0.5, 1.0) + side * rng.uniform(-1.0, 1.0),
                  (1.0, rng.uniform(3.5, 4.5)), SMOKE, cam_rot, drag=2.2, accel=UP * 0.6, spin=rng.uniform(-0.3, 0.3),
                  angle=rng.uniform(-3, 3), opacity=0.75) for i in range(4)]
    return puffs + [puff("RHaze", look, GRID, START + 0.06, 1.9, MUZZLE + FORWARD * 2.5, FORWARD * 2.0 + UP * 0.4, (3.0, 6.0), SMOKE,
                         cam_rot, drag=1.0, accel=UP * 0.3, angle=rng.uniform(-3, 3), opacity=0.3)]


def slam_boss(t):
    """The boss stand-in drops onto the sand and lands at START."""
    f = min(1.0, max(0.0, (t - (START - 0.25)) / 0.25))
    boss.location = (SLAM_AT.x, SLAM_AT.y, 2.1 + 10.0 * (1 - f) ** 2)


def slam(look, rng, cam_rot):
    updates = [slam_boss]
    if look == "now":  # RockArt.impact: a hard sand ring and 12 flat outlined discs, 2-3.6 studs, 0.35-0.6 s
        updates.append(sand_ring("Ring", START, 8.0))
        for i in range(12):
            a = rng.uniform(0, 2 * math.pi)
            out = Vector((math.cos(a), math.sin(a), 0))
            updates.append(puff(f"D{i}", "disc", 1, START, rng.uniform(0.35, 0.6), SLAM_AT + out * 2.0 + UP * 0.6,
                                out * rng.uniform(2, 6) + UP * rng.uniform(1, 3), (0.0, rng.uniform(2.0, 3.6)), (255, 255, 255), cam_rot,
                                drag=0.5, shrink=True))
        return updates
    for i in range(14):  # dust rolling out low and slowing
        a = 2 * math.pi * i / 14 + rng.uniform(-0.15, 0.15)
        out = Vector((math.cos(a), math.sin(a), 0))
        updates.append(puff(f"S{i}", look, GRID, START + rng.uniform(0, 0.04), rng.uniform(1.3, 1.9), SLAM_AT + out * 1.8 + UP * 0.8,
                            out * rng.uniform(8, 12) + UP * rng.uniform(0.4, 1.4), (1.5, rng.uniform(4.0, 5.5)), SAND, cam_rot,
                            drag=2.6, accel=UP * 0.3, squash=1.35, spin=rng.uniform(-0.3, 0.3), angle=rng.uniform(-3, 3), opacity=0.8))
    for i in range(4):  # a few heavier clouds lifting off the hit itself
        updates.append(puff(f"C{i}", look, GRID, START + 0.03 * i, rng.uniform(1.6, 2.0),
                            SLAM_AT + Vector((rng.uniform(-1.5, 1.5), rng.uniform(-1.5, 1.5), 1.5)),
                            UP * rng.uniform(2.0, 3.0) + Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), 0)), (2.5, rng.uniform(5.0, 6.5)),
                            SAND, cam_rot, drag=1.8, spin=rng.uniform(-0.2, 0.2), angle=rng.uniform(-3, 3), opacity=0.7))
    return updates


RUN_SPEED = 14.0  # studs a second
STEP = 0.2  # seconds between footfalls


def runner_at(t):
    return Vector((-13.0 + RUN_SPEED * t, 10.0, 0))


def run_body(t):
    p = runner_at(t)
    bob = 0.4 * abs(math.sin(math.pi * t / STEP))
    runner[0].location = (p.x, p.y, 5.0 + bob)
    swing = math.sin(math.pi * t / STEP)
    runner[1].location = (p.x + 0.9 * swing, p.y - 0.7, 1.4 + max(0.0, swing) * 0.6)
    runner[2].location = (p.x - 0.9 * swing, p.y + 0.7, 1.4 + max(0.0, -swing) * 0.6)


def footsteps(look, rng, cam_rot):
    updates = [run_body]
    n = int(SECONDS / STEP)
    for k in range(n):
        t0 = 0.1 + k * STEP
        foot = runner_at(t0) + Vector((0, 0.7 if k % 2 else -0.7, 0.5))
        if look == "now":  # LegendFx.puff: one cel puff per footfall, 0.7 s
            updates.append(puff(f"F{k}", "cel", GRID, t0, 0.7, foot + UP * 1.5, Vector((0, 0, 0)), (5.0, 5.0), CEL_SAND, cam_rot,
                                drag=1.0, fade_from=0.999, angle=rng.uniform(-0.26, 0.26)))
            continue
        for j in range(2):
            updates.append(puff(f"F{k}_{j}", look, GRID, t0 + 0.02 * j, rng.uniform(0.55, 0.7), foot,
                                Vector((-rng.uniform(2, 3), rng.uniform(-1, 1), rng.uniform(0.3, 0.8))), (1.2, rng.uniform(3.2, 3.8)),
                                SAND, cam_rot, drag=3.0, squash=1.3, spin=rng.uniform(-0.3, 0.3),
                                angle=rng.uniform(-3, 3), opacity=0.85))
    return updates


SCENES = {"pistol": (pistol, "gun"), "rifle": (rifle, "gun"), "slam": (slam, "slam"), "footsteps": (footsteps, "footsteps")}
CHOSEN = ARGS[1:] or list(SCENES)
for name in CHOSEN:
    assert name in SCENES, f"unknown scene {name!r}; scenes: {', '.join(SCENES)}"

for name in CHOSEN:
    make, cam_key = SCENES[name]
    cam = cams[cam_key]
    scene.camera = cam
    for o in shooter:
        o.hide_render = cam_key != "gun"
    boss.hide_render = name != "slam"
    for o in runner:
        o.hide_render = name != "footsteps"
    for look in LOOKS:
        updates = make(look, random.Random(4), rot_of(cam))
        for f in range(int(SECONDS * FPS)):
            t = f / FPS
            for update in updates:
                update(t)
            scene.render.filepath = os.path.join(OUT, f"{name}_{look}_{f:03d}.png")
            bpy.ops.render.render(write_still=True)
        for piece in LIVE:
            piece.hide()
        LIVE.clear()
        print("rendered", name, look, flush=True)
print("done", OUT)
