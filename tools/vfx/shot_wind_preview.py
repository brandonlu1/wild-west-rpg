"""
Shot wind preview: what special bullets and arrows could look like, rendered
offline so the user can judge them on a page before anything is built in the
game (user, 2026-12-06: "what about special arrows and bullets? can i see how
those might look?").

Every effect follows the wind rules (Shared/Tables/SwingWind.luau) and the
2026-12-06 research (https://claude.ai/artifact/BAAw7uTky97mrcawao41Ba):
- thin tapered strokes with short lives
- pieces left in the world where the push happened
- fades in stages: the look, then a thin pale outline, then gone
- dark strokes for contrast
- no glow, no sparkles
- ground dust kept low and pushed outward

Ordinary shots stay quiet; wind is for heavy and charged ones.

Effects:
  normal         a revolver shot as the game draws it now, roughly
                 (EffectsHud.ShotArt: flash cuts, tracer, smoke, impact cut)
  heavy          a shotgun or buffalo-rifle blast: a cone of streaks and a
                 smoke ring pushed out of the muzzle, sand kicked forward
  shockwave      a charged shot: air drawn in, then rings left at the
                 muzzle and sand pushed out along the ground under the shot
  corkscrew      a charged shot: two air spirals (one dark) wrap the first
                 stretch of the path and unwind, small rings left behind
  arrow          a plain arrow: the string snaps, a thin trail follows it
  charged_arrow  a drawn-out arrow: air drawn in, rings at the bow, spirals
                 riding the arrow, rings left along its path
  gale_arrow     a wind arrow: a cone of streaks round it and sand pushed
                 out along the ground beneath it

The shooter is a blocky stand-in at the origin facing +Y (Blender axes, Z
up); the target post's face stands at TARGET_Y.

Run headless from the repo root:
  blender.exe --background --factory-startup --python tools/vfx/shot_wind_preview.py -- tools/vfx/out/shot_anim [effect ...]
Writes <out>/<effect>_<camera>_<frame>.png at 30 frames a second.
"""

import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Vector

FPS = 30
SECONDS = 1.6
FIRE = 0.6  # seconds: when every effect fires (charged ones draw air in first)
CHARGE = 0.5  # seconds of drawing in before a charged shot (Tartaglia's charge spiral, about 0.5 s)
BODY = Vector((0.3, 0.6, 3.3))  # where a charge spiral starts: round the shooting arm and chest
TARGET_Y = 26.0  # the target post's face
BULLET_SPEED = 240.0  # studs a second
ARROW_SPEED = 90.0
GALE_SPEED = 70.0
ARROW_DROP = 6.0  # studs a second squared: a plain arrow's fall
ARROW_LENGTH = 2.4
HOLD = 0.4  # share of a piece's life it keeps its look before thinning away

UP = Vector((0, 0, 1))
WAY = Vector((0, 1, 0))  # the shot's way
MUZZLE = Vector((0.6, 2.6, 3.45))
NOCK = Vector((0.6, 1.9, 3.5))  # the bow hand; a held arrow's tip sits just past it
REACH = TARGET_Y - MUZZLE.y  # a bullet's flight
HIT = Vector((MUZZLE.x, TARGET_Y - 0.8, MUZZLE.z))  # where a special shot's impact centres, just in front of the post

WHITE = (250, 250, 248)
PALE = (200, 214, 230)  # a stroke's colour as it thins to an outline
INK = (38, 32, 40)  # dark strokes: contrast on bright sand without glow
SMOKE = (226, 222, 214)
TRACER = (255, 236, 190)
SAND_LIGHT = (238, 218, 176)
SAND_SHADE = (184, 148, 102)
WOOD = (92, 64, 40)
FLAT = 0.35  # emission as a share of a stroke's own colour: flattens its shading (no bloom here)

ARGS = sys.argv[sys.argv.index("--") + 1:]
OUT = os.path.abspath(ARGS[0])
os.makedirs(OUT, exist_ok=True)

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


# ---------------------------------------------------------------- looks
def linear(rgb):
    return [(c / 255) ** 2.2 for c in rgb]


def mix(a, b, k):
    return tuple(x + (y - x) * k for x, y in zip(a, b))


def material(name, rgb, flat=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = 1.0
    for key in ("Specular IOR Level", "Specular"):
        if key in bsdf.inputs:
            bsdf.inputs[key].default_value = 0.0
            break
    if flat:
        bsdf.inputs["Emission Strength"].default_value = flat
    for attr, value in (("surface_render_method", "BLENDED"), ("blend_method", "BLEND")):
        try:
            setattr(m, attr, value)
        except (AttributeError, TypeError):
            pass
    paint(bsdf, rgb, 1.0)
    return m, bsdf


def paint(bsdf, rgb, alpha):
    colour = (*linear(rgb), 1)
    bsdf.inputs["Base Color"].default_value = colour
    key = "Emission Color" if "Emission Color" in bsdf.inputs else "Emission"
    bsdf.inputs[key].default_value = colour
    bsdf.inputs["Alpha"].default_value = alpha


def block(name, centre, size, rgb):
    bpy.ops.mesh.primitive_cube_add(size=1, location=centre)
    o = bpy.context.active_object
    o.name = name
    o.scale = size
    o.data.materials.append(material(name, rgb)[0])
    return o


LIVE = []  # every moving piece of the effect being rendered


class Shape:
    """A mesh rebuilt every frame (strokes, rings, arrows), with its own material."""

    def __init__(self, name, rgb, flat=FLAT):
        self.me = bpy.data.meshes.new(name)
        self.ob = bpy.data.objects.new(name, self.me)
        scene.collection.objects.link(self.ob)
        self.mat, self.bsdf = material(name, rgb, flat)
        self.me.materials.append(self.mat)
        self.ob.hide_render = True
        self.rgb = rgb
        LIVE.append(self)

    def show(self, mesh, alpha=1.0, rgb=None):
        verts, faces = mesh
        me = self.me
        me.clear_geometry()
        if not verts or alpha <= 0.004:
            self.ob.hide_render = True
            return
        me.from_pydata(verts, [], faces)
        if not me.materials:
            me.materials.append(self.mat)
        for p in me.polygons:
            p.use_smooth = True
        me.update()
        paint(self.bsdf, rgb or self.rgb, alpha)
        self.ob.hide_render = False

    def hide(self):
        self.ob.hide_render = True


class Puff:
    """A drawn smoke or dust puff: a smooth ball moved, scaled and faded."""

    def __init__(self, name, rgb):
        me = bpy.data.meshes.new(name)
        bm = bmesh.new()
        try:
            bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0)
        except TypeError:
            bmesh.ops.create_icosphere(bm, subdivisions=2, diameter=1.0)
        bm.to_mesh(me)
        bm.free()
        for p in me.polygons:
            p.use_smooth = True
        self.ob = bpy.data.objects.new(name, me)
        scene.collection.objects.link(self.ob)
        self.mat, self.bsdf = material(name, rgb, 0.2)
        me.materials.append(self.mat)
        self.ob.hide_render = True
        self.rgb = rgb
        LIVE.append(self)

    def show(self, centre, size, alpha=1.0, squash=1.0):
        if size <= 0.01 or alpha <= 0.004:
            self.ob.hide_render = True
            return
        self.ob.location = centre
        self.ob.scale = (size, size, size * squash)
        paint(self.bsdf, self.rgb, alpha)
        self.ob.hide_render = False

    def hide(self):
        self.ob.hide_render = True


# ---------------------------------------------------------------- geometry
def ease(x):
    x = min(max(x, 0.0), 1.0)
    return 1 - (1 - x) ** 3


def fade(f):
    return 1.0 if f < HOLD else max(0.0, 1 - (f - HOLD) / (1 - HOLD))


def taper(u):
    """Thin at both ends, full in the middle: a brush stroke."""
    return math.sin(math.pi * min(max(u, 0.0), 1.0)) ** 0.6


def basis(axis):
    axis = axis.normalized()
    helper = UP if abs(axis.dot(UP)) < 0.95 else Vector((1, 0, 0))
    n = axis.cross(helper).normalized()
    return n, axis.cross(n)


def tube(points, radii, sides=8):
    k = len(points)
    if k < 2:
        return [], []
    verts, faces = [], []
    for i, (p, r) in enumerate(zip(points, radii)):
        tangent = points[min(i + 1, k - 1)] - points[max(i - 1, 0)]
        n, b = basis(tangent if tangent.length > 1e-6 else WAY)
        for s in range(sides):
            a = 2 * math.pi * s / sides
            verts.append(p + (n * math.cos(a) + b * math.sin(a)) * max(r, 1e-4))
    for i in range(k - 1):
        for s in range(sides):
            a0, a1 = i * sides + s, i * sides + (s + 1) % sides
            faces.append((a0, a1, a1 + sides, a0 + sides))
    return verts, faces


def arc(centre, axis, radius, start, span, n):
    a, b = basis(axis)
    return [centre + (a * math.cos(start + span * i / (n - 1)) + b * math.sin(start + span * i / (n - 1))) * radius
            for i in range(n)]


def line(a, b, n=12):
    return [a + (b - a) * (i / (n - 1)) for i in range(n)]


# ---------------------------------------------------------------- pieces
# Each returns update(t), which draws the piece at time t (seconds).
def ring(name, centre, axis, t0, life, size, thick, rgb=WHITE, alpha=1.0, span=0.88, start=0.0, turn=0.6):
    """A brushed ring left in the world: an open arc tapered at both ends,
    growing from size[0] to size[1] (radius) and thinning from thick[0] to
    thick[1]; it holds its look, then pales and thins away."""
    shape = Shape(name, rgb)
    n = 56

    def update(t):
        f = (t - t0) / life
        if f < 0 or f >= 1:
            shape.hide()
            return
        e = ease(f)
        radius, width = size[0] + (size[1] - size[0]) * e, thick[0] + (thick[1] - thick[0]) * e
        pts = arc(centre, axis, radius, start + turn * e, 2 * math.pi * span, n)
        tint = rgb if rgb == INK else mix(rgb, PALE, max(0.0, (f - HOLD) / (1 - HOLD)))
        shape.show(tube(pts, [width * taper(i / (n - 1)) for i in range(n)], 6), alpha * fade(f), tint)

    return update


def streak(name, origin, direction, t0, life, length, thick, rgb=WHITE, alpha=1.0):
    """A straight thin stroke shot out of origin: its head runs out fast, then
    its tail catches up, so it slides on and shortens, as reference streaks do."""
    shape = Shape(name, rgb)
    direction = direction.normalized()
    n = 14

    def update(t):
        f = (t - t0) / life
        if f < 0 or f >= 1:
            shape.hide()
            return
        head = length * ease(f / 0.45)
        tail = length * ease((f - 0.2) / 0.8)
        if head - tail < 0.05:
            shape.hide()
            return
        pts = line(origin + direction * tail, origin + direction * head, n)
        radii = [thick * 1.6 * (u ** 0.8) * (1 - u) ** 0.2 for u in (i / (n - 1) for i in range(n))]
        shape.show(tube(pts, radii, 6), alpha * fade(f))

    return update


def puff(name, start, velocity, t0, life, size, rgb, alpha=1.0, squash=1.0, rise=0.0):
    """A drawn puff: pops out, swells as it drifts and slows, then shrinks
    away rather than fading (shrinking is what reads as drawn smoke)."""
    p = Puff(name, rgb)

    def update(t):
        f = (t - t0) / life
        if f < 0 or f >= 1:
            p.hide()
            return
        e = ease(f)
        s = size[0] + (size[1] - size[0]) * ease(f / 0.5)
        if f > 0.6:
            s *= 1 - (f - 0.6) / 0.4
        p.show(start + velocity * (life * 0.6 * e) + UP * (rise * e), s, alpha, squash)

    return update


def flash(name, t0, scale=1.0):
    """The muzzle flash as ShotArt draws it: a long thin white cut along the
    barrel crossed by a short one, three poses, then cut off."""
    along, across = Shape(name + "Along", WHITE), Shape(name + "Across", WHITE)
    poses = ((0.7, 0.10, 0.45), (1.1, 0.07, 0.35), (1.5, 0.03, 0.2))  # length, thickness, cross length

    def update(t):
        i = int((t - t0) * FPS + 1e-6)
        if t < t0 or i >= len(poses):
            along.hide()
            across.hide()
            return
        length, width, cross = (v * scale for v in poses[i])
        centre = MUZZLE + WAY * (length * 0.5)
        along.show(tube(line(centre - WAY * length / 2, centre + WAY * length / 2), [width * taper(k / 11) for k in range(12)], 6))
        across.show(tube(line(centre - UP * cross / 2, centre + UP * cross / 2), [width * taper(k / 11) for k in range(12)], 6))

    return update


def tracer(name, t0, speed, length, thick, rgb=TRACER, start=MUZZLE, way=WAY, reach=REACH):
    """The bullet's streak: a point at the front, tapering back; it runs into
    the target and its tail follows it in."""
    shape = Shape(name, rgb)
    n = 16

    def update(t):
        s = speed * (t - t0)
        tail = max(0.0, s - length)
        if s <= 0 or tail >= reach:
            shape.hide()
            return
        head = min(s, reach)
        pts = line(start + way * tail, start + way * head, n)
        shape.show(tube(pts, [thick * (u ** 0.8) * min(1.0, (1 - u) * 8 + 0.15) for u in (i / (n - 1) for i in range(n))], 6))

    return update


def impact_cut(name, t0, scale=1.0, tilt=35.0):
    """The hit as ShotArt draws it: a thin white sliver across the target,
    three poses over six frames, then cut off."""
    shape = Shape(name, WHITE)
    centre = Vector((MUZZLE.x, TARGET_Y - 0.08, MUZZLE.z))
    d = Vector((math.cos(math.radians(tilt)), 0, math.sin(math.radians(tilt))))
    poses = ((1.2, 0.12), (2.0, 0.08), (2.6, 0.02))

    def update(t):
        i = int((t - t0) * FPS / 2 + 1e-6)
        if t < t0 or i >= len(poses):
            shape.hide()
            return
        length, width = poses[i][0] * scale, poses[i][1] * scale
        shape.show(tube(line(centre - d * length / 2, centre + d * length / 2), [width * taper(k / 11) for k in range(12)], 6))

    return update


def draw_in(name, centre, axis, t0, t1, count, radius, rng):
    """Air drawn in before a charged shot (Tartaglia's charge): thin arcs
    wrapping the arm and chest round `axis`, spiralling in and sliding
    forward until they collapse into `centre`, gone the moment it fires."""
    shapes = [Shape(f"{name}{i}", INK if i == count - 1 else WHITE) for i in range(count)]
    phases = [rng.uniform(0, 2 * math.pi) for _ in range(count)]
    n = 28

    def update(t):
        f = (t - t0) / (t1 - t0)
        for i, shape in enumerate(shapes):
            g = f * 1.3 - i * 0.1
            if t >= t1 or g < 0 or g >= 1:
                shape.hide()
                continue
            e = ease(g)
            r = 0.25 + (radius - 0.25) * (1 - e)
            pts = arc(BODY.lerp(centre, e), axis, r, phases[i] - 4.0 * g, 2.0, n)
            shape.show(tube(pts, [0.05 * taper(k / (n - 1)) for k in range(n)], 6), min(1.0, g * 4))

    return update


def impact_swirl(prefix, centre, t0, rng, scale=1.0, core=True):
    """A special shot's impact, the biggest piece (Type Soul's Quincy hits): a
    spray of streaks thrown on through the target the way the shot went, a
    dark core with a white rim, then thin crescents swirling out round it to
    about 3x the character and thin lines running out; gone in about 0.6 s."""
    pieces = []
    for i in range(8):  # the spray, on through the target
        d = (WAY + Vector((rng.uniform(-0.35, 0.35), 0, rng.uniform(-0.3, 0.35)))).normalized()
        pieces.append(streak(f"{prefix}Spray{i}", centre + d * 0.3, d, t0, 0.22, rng.uniform(2.5, 4.5) * scale, 0.04 * scale))
    if core:
        pieces.append(puff(f"{prefix}Core", centre, Vector((0, 0, 0)), t0 + 1 / FPS, 0.35, (0.3 * scale, 0.9 * scale), INK))
        pieces.append(ring(f"{prefix}Rim", centre - WAY * 0.6, WAY, t0 + 1 / FPS, 0.2, (1.2 * scale, 1.8 * scale), (0.14 * scale, 0.04 * scale),
                           span=0.97))
    for i in range(3):  # crescents swirling out round the core, one dark
        axis = (WAY + Vector((rng.uniform(-0.3, 0.3), 0, rng.uniform(-0.3, 0.3)))).normalized()
        pieces.append(ring(f"{prefix}Swirl{i}", centre - WAY * (0.3 + 0.3 * i), axis, t0 + (2 + i) / FPS, 0.5,
                           (1.5 * scale, (4.5 + i) * scale), (0.12 * scale, 0.02 * scale), INK if i == 1 else WHITE,
                           span=0.32, start=rng.uniform(0, 6.28), turn=2.8))
    a, b = basis(WAY)
    for i in range(8):  # thin lines running out across the shot
        angle = 2 * math.pi * i / 8 + rng.uniform(-0.2, 0.2)
        d = a * math.cos(angle) + b * math.sin(angle)
        pieces.append(streak(f"{prefix}Ray{i}", centre + d * 1.2 * scale - WAY * 0.4, d, t0 + 2 / FPS, 0.25,
                             rng.uniform(2.0, 3.5) * scale, 0.03 * scale))
    return pieces


def corkscrew(name, phase, rgb, t0, speed, reach=14.0, radius=0.55, pitch=4.0, unwind=0.35):
    """An air spiral wrapping the first stretch of a bullet's path, drawn out
    behind the bullet; once the bullet is past, it widens, thins and goes."""
    shape = Shape(name, rgb)
    a, b = basis(WAY)
    done = t0 + reach / speed
    n = 140

    def update(t):
        s = min(speed * (t - t0), reach)
        g = max(0.0, (t - done) / unwind)
        if s <= 0.4 or g >= 1:
            shape.hide()
            return
        r = radius * (1 + 1.2 * ease(g))
        width = 0.07 * (1 - 0.75 * ease(g))
        pts = []
        for i in range(n):
            si = 0.4 + (s - 0.4) * i / (n - 1)
            angle = phase + 2 * math.pi * si / pitch
            pts.append(MUZZLE + WAY * si + (a * math.cos(angle) + b * math.sin(angle)) * r * min(1.0, si / 1.5))
        tint = rgb if rgb == INK else mix(rgb, PALE, ease(g))
        shape.show(tube(pts, [width * taper(i / (n - 1)) for i in range(n)], 6), 1 - g, tint)

    return update


def dust_line(prefix, t_fire, speed, s_from, s_to, step, rng, x=MUZZLE.x, y0=MUZZLE.y):
    """Sand pushed out along the ground under a passing shot, like a boat's
    wake: flat sand streaks running out to both sides at a slant, and a few
    small low puffs (ground effects stay low and go out)."""
    updates, s, k = [], s_from, 0
    while s <= s_to:
        t0 = t_fire + s / speed
        for side in (-1, 1):
            origin = Vector((x + side * 0.3, y0 + s, 0.1))
            slant = Vector((side * 0.8, 0.6, 0))
            updates.append(streak(f"{prefix}{k}", origin, slant, t0, rng.uniform(0.35, 0.5), rng.uniform(1.2, 2.0), 0.045, SAND_SHADE))
            if k % 3 == 0:
                updates.append(puff(f"{prefix}Puff{k}", origin, slant * rng.uniform(2.0, 3.0), t0, 0.5, (0.12, 0.35), SAND_LIGHT,
                                    alpha=0.9, squash=0.6))
            k += 1
        s += step
    return updates


def smoke(prefix, t0, rng, count, size, push):
    """Gun smoke: puffs popping out of the muzzle, drifting on and up."""
    return [puff(f"{prefix}{i}", MUZZLE + WAY * rng.uniform(0.2, 0.6),
                 WAY * rng.uniform(push * 0.6, push) + Vector((rng.uniform(-0.6, 0.6), 0, 0)),
                 t0 + i * 0.03, rng.uniform(0.55, 0.75), (size * 0.4, size * rng.uniform(0.8, 1.1)), SMOKE, rise=rng.uniform(0.4, 0.9))
            for i in range(count)]


def recoil_dust(prefix, t0, rng):
    """A little sand scuffed back from the feet by the kick of a big gun."""
    return [puff(f"{prefix}{i}", Vector((side * 0.5, -0.5, 0.2)), Vector((side * 1.2, -rng.uniform(1.5, 2.5), 0.0)),
                 t0, 0.6, (0.12, 0.35), SAND_LIGHT, squash=0.5) for i, side in enumerate((-1, 1))]


# ---------------------------------------------------------------- props
ground = block("Ground", (0, 10, -0.1), (200, 200, 0.2), (214, 186, 140))
block("Torso", (0, 0, 3.0), (2, 1, 2), (52, 60, 78))
block("Head", (0, 0, 4.55), (1.1, 1.1, 1.1), (200, 160, 120))
block("Legs", (0, 0, 1.0), (1.8, 0.9, 2.0), (40, 44, 58))
block("Arm", (0.6, 0.9, 3.5), (0.5, 1.8, 0.5), (52, 60, 78))
block("Post", (MUZZLE.x, TARGET_Y + 0.5, 2.8), (1.4, 1.0, 5.6), (120, 86, 52))
gun = block("Gun", (0.6, 2.1, 3.5), (0.25, 1.0, 0.32), (48, 46, 50))


def archer(prefix, t_release, speed, drop, rng):
    """The bow, its string and the arrow: the string is drawn back to the
    arrow's end, snaps forward past straight on release and settles; the
    arrow flies, falls a little and sticks in the post. Returns (updates,
    where), where(t) gives the arrow's tip and heading, or None before it flies."""
    bow, string, arrow, fletch = (Shape(prefix + n, c, 0.0) for n, c in
                                  (("Bow", WOOD), ("String", (230, 226, 214)), ("Arrow", WOOD), ("Fletch", (240, 236, 226))))
    tips = [NOCK + UP * 1.7 * v - WAY * 0.45 * v * v for v in (-1, 1)]
    flight = (TARGET_Y + 0.6) - (NOCK.y + 0.5)
    t_hit = t_release + flight / speed

    def where(t):
        if t < t_release:
            return NOCK + WAY * 0.5, WAY
        tt = min(t, t_hit) - t_release
        tip = NOCK + WAY * (0.5 + speed * tt) - UP * (0.5 * drop * tt * tt)
        return tip, (WAY * speed - UP * drop * tt).normalized()

    def update(t):
        pts = [NOCK + UP * 1.7 * v - WAY * 0.45 * v * v for v in (i / 15 * 2 - 1 for i in range(16))]
        bow.show(tube(pts, [0.07] * 16, 6))
        tip, heading = where(t)
        tail = tip - heading * ARROW_LENGTH
        if t < t_release:
            pull = tail
        else:
            k = (t - t_release) * FPS
            pull = Vector((NOCK.x, tips[0].y + (0.25 if k < 2 else 0.0), NOCK.z))  # overshoots forward, then settles
        string.show(tube([tips[0], pull, tips[1]], [0.02] * 3, 4))
        n = 12
        radii = [0.0, 0.09, 0.05] + [0.035] * (n - 3)
        arrow.show(tube(line(tip, tail, n), radii, 6))
        fletch.show(tube(line(tail + heading * 0.55, tail + heading * 0.05, 6), [0.0, 0.1, 0.1, 0.1, 0.08, 0.0], 4))

    return [update], where, t_hit


def riders(prefix, where, t_release, t_hit, count, rng):
    """Spirals riding a charged arrow: thin lines wrapping it from just behind
    the tip back along its path, widening toward the back and turning; when
    it hits they stay where they were and fade."""
    shapes = [Shape(f"{prefix}{i}", INK if i == count - 1 else WHITE) for i in range(count)]
    phases = [2 * math.pi * i / count for i in range(count)]
    n = 60
    length, after = 5.0, 0.3

    def update(t):
        if t < t_release or t >= t_hit + after:
            for s in shapes:
                s.hide()
            return
        tip, heading = where(min(t, t_hit))
        a, b = basis(heading)
        spin = 14.0 * min(t, t_hit)
        grown = min(1.0, (t - t_release) * 8)
        g = max(0.0, (t - t_hit) / after)
        for i, shape in enumerate(shapes):
            pts = []
            for k in range(n):
                u = k / (n - 1)
                d = 0.4 + length * grown * u
                angle = phases[i] + spin + 2 * math.pi * d / 2.5
                r = (0.25 + 0.45 * u) * (1 + 0.8 * ease(g))
                pts.append(tip - heading * d + (a * math.cos(angle) + b * math.sin(angle)) * r)
            tint = shape.rgb if shape.rgb == INK else mix(WHITE, PALE, g)
            shape.show(tube(pts, [0.045 * taper(k / (n - 1)) for k in range(n)], 6), 1 - g, tint)

    return update


def cone(prefix, where, t_release, t_hit, count):
    """A gale arrow's cone: straight streaks round the arrow pointing back,
    flaring out behind it; when it hits they slide on a little and fade."""
    shapes = [Shape(f"{prefix}{i}", INK if i == 2 else WHITE) for i in range(count)]
    after = 0.3

    def update(t):
        if t < t_release or t >= t_hit + after:
            for s in shapes:
                s.hide()
            return
        tip, heading = where(min(t, t_hit))
        a, b = basis(heading)
        grown = min(1.0, (t - t_release) * 10)
        g = max(0.0, (t - t_hit) / after)
        tip = tip + heading * (1.5 * ease(g))
        for i, shape in enumerate(shapes):
            angle = 2 * math.pi * i / count + 3.0 * t
            radial = a * math.cos(angle) + b * math.sin(angle)
            front = tip - heading * 0.6 + radial * 0.15
            back = tip - heading * (0.6 + 4.0 * grown) + radial * (0.15 + 0.8 * grown)
            pts = line(front, back, 12)
            shape.show(tube(pts, [0.05 * (1 - u) ** 0.7 * min(1.0, u * 10 + 0.2) for u in (k / 11 for k in range(12))], 6), 1 - g)

    return update


# ---------------------------------------------------------------- effects
def bullet_impact(prefix, t_hit, scale=1.0):
    return [impact_cut(prefix + "Cut", t_hit, scale)]


def effect_normal(rng):
    t_hit = FIRE + REACH / BULLET_SPEED
    return [flash("Flash", FIRE), tracer("Tracer", FIRE, BULLET_SPEED, 7.0, 0.06),
            *smoke("Smoke", FIRE + 0.03, rng, 3, 0.35, 2.0), *bullet_impact("Hit", t_hit)]


def effect_heavy(rng):
    t_hit = FIRE + REACH / BULLET_SPEED
    pieces = [flash("Flash", FIRE, 1.6), *smoke("Smoke", FIRE + 0.03, rng, 5, 0.55, 3.5), *recoil_dust("Kick", FIRE, rng)]
    for i in range(7):  # the blast: streaks shot out of the muzzle in a cone, one dark
        d = (WAY + Vector((rng.uniform(-0.2, 0.2), 0, rng.uniform(-0.12, 0.14)))).normalized()
        pieces.append(streak(f"Blast{i}", MUZZLE + d * 0.4, d, FIRE + rng.uniform(0, 0.03), 0.26, rng.uniform(3.5, 5.5), 0.055,
                             INK if i == 3 else WHITE))
    pieces.append(ring("SmokeRing", MUZZLE + WAY * 1.6, WAY, FIRE + 0.02, 0.55, (0.3, 1.5), (0.13, 0.03), SMOKE, span=0.95, turn=1.2))
    for i in range(6):  # pellets: short tracers spreading a little
        d = (WAY + Vector((rng.uniform(-0.07, 0.07), 0, rng.uniform(-0.05, 0.05)))).normalized()
        pieces.append(tracer(f"Pellet{i}", FIRE, BULLET_SPEED * 0.9, 3.0, 0.035, start=MUZZLE, way=d, reach=REACH / d.y))
    for i in range(6):  # sand kicked forward and out under the muzzle, low
        side = -1 if i % 2 else 1
        pieces.append(puff(f"Sand{i}", Vector((MUZZLE.x + side * 0.4, MUZZLE.y + 1.0 + i * 0.6, 0.25)),
                           Vector((side * rng.uniform(1.5, 3.0), rng.uniform(3.0, 5.0), 0.05)), FIRE + 0.02 + i * 0.01,
                           rng.uniform(0.6, 0.8), (0.1, rng.uniform(0.3, 0.45)), SAND_LIGHT if i % 3 else SAND_SHADE, squash=0.5))
    pieces.append(impact_cut("HitA", t_hit, 1.2))
    pieces.append(impact_cut("HitB", t_hit + 1 / FPS, 0.8, tilt=-25.0))
    return pieces


def effect_shockwave(rng):
    t_hit = FIRE + REACH / BULLET_SPEED
    pieces = [draw_in("Draw", MUZZLE, WAY, FIRE - CHARGE, FIRE, 5, 2.4, rng), flash("Flash", FIRE, 1.8),
              tracer("Tracer", FIRE, BULLET_SPEED, 9.0, 0.1), *smoke("Smoke", FIRE + 0.03, rng, 3, 0.4, 2.5),
              *recoil_dust("Kick", FIRE, rng)]
    for i, (gap, colour) in enumerate(((0.6, WHITE), (2.2, INK), (3.8, WHITE))):  # rings left at the muzzle: pop, then thin away
        pieces.append(ring(f"Wave{i}", MUZZLE + WAY * gap, WAY, FIRE + i / FPS, 0.4, (1.6 - i * 0.2, 2.6 - i * 0.3), (0.11, 0.015), colour,
                           start=rng.uniform(0, 6.28)))
    pieces += dust_line("Dust", FIRE, BULLET_SPEED, 2.0, 12.0, 1.4, rng)
    pieces += [impact_cut("Hit", t_hit, 1.4), *impact_swirl("Impact", HIT, t_hit, rng)]
    return pieces


def effect_corkscrew(rng):
    t_hit = FIRE + REACH / BULLET_SPEED
    pieces = [draw_in("Draw", MUZZLE, WAY, FIRE - CHARGE, FIRE, 4, 2.0, rng), flash("Flash", FIRE, 1.4),
              tracer("Tracer", FIRE, BULLET_SPEED, 8.0, 0.08), *smoke("Smoke", FIRE + 0.03, rng, 3, 0.4, 2.5),
              corkscrew("SpiralA", 0.0, WHITE, FIRE, BULLET_SPEED), corkscrew("SpiralB", math.pi, INK, FIRE, BULLET_SPEED)]
    for i, s in enumerate((5.0, 10.0, 15.0, 20.0)):  # small rings left behind as it passes
        pieces.append(ring(f"Pass{i}", MUZZLE + WAY * s, WAY, FIRE + s / BULLET_SPEED, 0.22, (0.4, 1.5), (0.07, 0.01),
                           start=rng.uniform(0, 6.28)))
    pieces += [impact_cut("Hit", t_hit, 1.2), *impact_swirl("Impact", HIT, t_hit, rng, scale=0.8, core=False)]
    return pieces


def effect_arrow(rng):
    updates, where, t_hit = archer("Plain", FIRE, ARROW_SPEED, ARROW_DROP, rng)
    trail = Shape("Trail", (236, 234, 228))

    def draw_trail(t):  # a thin trail behind the flying arrow, its tail fading out
        if t < FIRE or t >= t_hit + 0.15:
            trail.hide()
            return
        tip, heading = where(min(t, t_hit))
        tail = tip - heading * ARROW_LENGTH
        length = min(4.0, ARROW_SPEED * (t - FIRE)) * (1 - max(0.0, (t - t_hit) / 0.15))
        if length < 0.1:
            trail.hide()
            return
        pts = line(tail - heading * length, tail, 12)
        trail.show(tube(pts, [0.03 * (k / 11) for k in range(12)], 5), 0.8)

    hit = [puff(f"Chip{i}", Vector((MUZZLE.x + side * 0.3, TARGET_Y - 0.2, NOCK.z)), Vector((side * 1.5, -1.2, 0.6)), t_hit, 0.35,
                (0.08, 0.2), (170, 130, 90)) for i, side in enumerate((-1, 1))]
    return updates + [draw_trail] + hit


def effect_charged_arrow(rng):
    updates, where, t_hit = archer("Charged", FIRE, ARROW_SPEED * 1.3, ARROW_DROP * 0.3, rng)
    speed = ARROW_SPEED * 1.3
    pieces = updates + [draw_in("Draw", NOCK + WAY * 0.5, WAY, FIRE - CHARGE, FIRE, 4, 2.0, rng),
                        riders("Rider", where, FIRE, t_hit, 3, rng)]
    for i, (gap, colour) in enumerate(((1.0, WHITE), (2.6, INK))):  # rings at the bow on release (Venti's): pop, then thin away
        pieces.append(ring(f"Release{i}", NOCK + WAY * gap, WAY, FIRE + i / FPS, 0.4, (1.5 - i * 0.2, 2.2 - i * 0.3), (0.09, 0.015), colour,
                           start=rng.uniform(0, 6.28)))
    for i, s in enumerate((7.0, 14.0, 21.0)):  # rings left along the path
        pieces.append(ring(f"Pass{i}", NOCK + WAY * (0.5 + s), WAY, FIRE + s / speed, 0.25, (0.4, 1.6), (0.07, 0.01),
                           start=rng.uniform(0, 6.28)))
    pieces += impact_swirl("Impact", HIT, t_hit, rng)
    foot = Vector((MUZZLE.x, TARGET_Y - 0.6, 0.1))
    for i in range(8):  # sand at the post's foot, flat streaks running out low, a few small puffs
        angle = math.pi * (0.1 + 0.8 * i / 7) + math.pi  # fanned out on the shooter's side of the post
        out = Vector((math.cos(angle), math.sin(angle), 0))
        pieces.append(streak(f"HitDust{i}", foot + out * 0.4, out, t_hit + 0.02, 0.45, rng.uniform(1.4, 2.4), 0.05, SAND_SHADE))
        if i % 3 == 0:
            pieces.append(puff(f"HitPuff{i}", foot + out * 0.5, out * rng.uniform(2.0, 3.0), t_hit + 0.02, 0.5, (0.1, 0.35), SAND_LIGHT,
                               squash=0.5))
    return pieces


def effect_gale_arrow(rng):
    updates, where, t_hit = archer("Gale", FIRE, GALE_SPEED, 0.0, rng)
    pieces = updates + [draw_in("Draw", NOCK + WAY * 0.5, WAY, FIRE - CHARGE, FIRE, 4, 2.0, rng), cone("Cone", where, FIRE, t_hit, 6),
                        ring("Release", NOCK + WAY * 1.2, WAY, FIRE, 0.4, (1.4, 2.0), (0.09, 0.015), start=0.5)]
    pieces += impact_swirl("Impact", HIT, t_hit, rng, scale=0.7, core=False)
    pieces += dust_line("Dust", FIRE, GALE_SPEED, 2.0, TARGET_Y - NOCK.y - 2.0, 1.6, rng, x=NOCK.x, y0=NOCK.y + 0.5)
    pieces.append(ring("GroundRing", Vector((MUZZLE.x, TARGET_Y - 0.6, 0.15)), UP, t_hit, 0.45, (0.6, 3.6), (0.12, 0.02),
                       SAND_LIGHT, span=0.92, start=rng.uniform(0, 6.28)))
    return pieces


EFFECTS = {
    "normal": (effect_normal, "gun"),
    "heavy": (effect_heavy, "gun"),
    "shockwave": (effect_shockwave, "gun"),
    "corkscrew": (effect_corkscrew, "gun"),
    "arrow": (effect_arrow, "bow"),
    "charged_arrow": (effect_charged_arrow, "bow"),
    "gale_arrow": (effect_gale_arrow, "bow"),
}
CHOSEN = ARGS[1:] or list(EFFECTS)
for name in CHOSEN:
    assert name in EFFECTS, f"unknown effect {name!r}; effects: {', '.join(EFFECTS)}"

# Cameras: behind the shooter's right shoulder (the game's view), side on
# over the first stretch of the shot, and close on the impact (the biggest piece).
CAMERAS = {
    "behind": (Vector((5.5, -9.0, 9.0)), Vector((0.6, 14.0, 2.5))),
    "side": (Vector((17.0, 7.5, 3.8)), Vector((0.6, 7.5, 2.8))),
    "impact": (Vector((7.0, 17.5, 5.0)), Vector((0.6, 24.5, 3.0))),
}
cams = {}
for cam_name, (where_from, look_at) in CAMERAS.items():
    cam = bpy.data.objects.new("Cam" + cam_name, bpy.data.cameras.new("Cam" + cam_name))
    cam.data.lens = 30
    scene.collection.objects.link(cam)
    cam.location = where_from
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = (look_at - where_from).to_track_quat("-Z", "Y")
    cams[cam_name] = cam

for name in CHOSEN:
    make, holds = EFFECTS[name]
    gun.hide_render = holds != "gun"
    updates = make(random.Random(7))
    for cam_name, cam in cams.items():
        scene.camera = cam
        for f in range(int(SECONDS * FPS)):
            t = f / FPS
            for update in updates:
                update(t)
            scene.render.filepath = os.path.join(OUT, f"{name}_{cam_name}_{f:03d}.png")
            bpy.ops.render.render(write_still=True)
    for piece in LIVE:
        piece.hide()
    LIVE.clear()
    print("rendered", name, flush=True)
print("done", OUT)
