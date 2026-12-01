"""
Deadeye, blast version: a preview of Deadeye's effects as a classic anime
charge-ball and energy-beam blast (user, 2026-12-01, a style reference only:
"think of it as like a 'kamehameha' from dragonball Z"). Our own design and
colours.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/vfx/deadeye_blast.py -- <out folder>

Built like the Dust Devil dome (the look the user likes): real 3D shapes as
meshes, flat fill in three tones, no outlines, every piece always moving, and
every motion one a MeshPart can do from code (turn, move, scale). The stand-in
figure, its kneel and the rifle are tools/vfx/deadeye_wind.py's (run first,
up to its effects).

Tones (energy): cream core 255,250,232, gold 255,196,80, deep amber 232,120,32.

Why crowns and rings, not nested shells: with flat opaque fills a solid outer
shell hides everything inside it from every side, so the ball and the beam
are a cream core with the gold and the amber wrapped round it as spikes and
rings that leave the core showing.

  Charge  a lumpy cream ball forms at the muzzle, grows and throbs faster,
          with a gold crown and an amber crown of spikes turning round it on
          different axes; jagged gold and cream energy arcs flicker round it,
          each living a frame in a new place; amber crescents on the ground
          blow away from the shooter. Biggest just before the shot.
  Fire    one all-cream flash frame; then the beam: a thick cream column
          (radius 2.8; hits reach 3) with a rounded bulbous head that races
          out to full length in about a fifth of a second, gold and amber
          surge rings riding down it and swelling as they go, the whole beam
          shaking slightly; the ball stays at the muzzle feeding it.
  End     the amber rings go first, then the gold, then the core narrows to
          nothing; the head shrinks away and the ball collapses.
"""

import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
_src = open(os.path.join(HERE, "deadeye_wind.py"), encoding="utf-8").read()
exec(compile(_src[: _src.index("# ---------------------------------------------------------------- wind pieces")],
             "deadeye_wind.py", "exec"))

import bmesh  # noqa: E402

# Energy tones on the same three material names the figure script made.
ENERGY = {"light": (255, 250, 232), "mid": (255, 196, 80), "dark": (232, 120, 32)}
for name, rgb in ENERGY.items():
    MAT[name].diffuse_color = (*lin(rgb), 1.0)
TONES = ("light", "mid", "dark")

rnd = random.Random(9)
AIM = Vector((0, -1, 0))
pieces = []


def add(o, kind, **kw):
    o.rotation_mode = "XYZ"
    d = dict(obj=o, tone=o.data.materials[0].name, kind=kind, **kw)
    pieces.append(d)
    return d


def finish(bm, name, tone):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(MAT[tone])
    return link(bpy.data.objects.new(name, me))


def lumpy_ball(name, tone, seed, lump=0.12):
    """A unit sphere with soft lumps, so it reads as energy, not a marble."""
    r = random.Random(seed)
    waves = [(Vector((r.uniform(-1, 1), r.uniform(-1, 1), r.uniform(-1, 1))).normalized(), r.uniform(2, 4), r.uniform(0, 6)) for _ in range(4)]
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1.0)
    for v in bm.verts:
        n = v.co.normalized()
        bump = sum(math.sin(f * n.dot(d) * math.pi + p) for d, f, p in waves) / len(waves)
        v.co = n * (1 + lump * bump)
    return finish(bm, name, tone)


def crown(name, tone, spikes, length, base, seed):
    """Cones from the middle outward in every direction, a unit-size crown."""
    r = random.Random(seed)
    bm = bmesh.new()
    golden = math.pi * (3 - math.sqrt(5))
    for i in range(spikes):
        y = 1 - 2 * (i + 0.5) / spikes
        rad = math.sqrt(1 - y * y)
        a = golden * i + r.uniform(-0.2, 0.2)
        d = Vector((rad * math.cos(a), y, rad * math.sin(a))).normalized()
        ln = length * r.uniform(0.8, 1.15)
        geom = bmesh.ops.create_cone(bm, cap_ends=True, segments=6, radius1=base, radius2=0.0, depth=ln)
        rot = Vector((0, 0, 1)).rotation_difference(d).to_matrix().to_4x4()
        bmesh.ops.transform(bm, matrix=Matrix.Translation(d * (ln / 2)) @ rot, verts=geom["verts"])
    return finish(bm, name, tone)


def arc_bolt(name, tone, seed):
    """A jagged energy arc: a zigzag ribbon about 2 studs long, two faces."""
    r = random.Random(seed)
    pts = [Vector((0, 0, 0))]
    for i in range(1, 7):
        pts.append(Vector((i * 0.33, r.uniform(-0.25, 0.25), r.uniform(-0.12, 0.12))))
    front, back = [], []
    for i, p in enumerate(pts):
        w = 0.14 * math.sin(math.pi * (i / (len(pts) - 1))) + 0.02
        front += [p + Vector((0, 0, w)), p - Vector((0, 0, w))]
        back += [v + Vector((0, 0.02, 0)) for v in front[-2:]]
    bm = bmesh.new()
    vs = [bm.verts.new(v) for v in front + back]
    m = len(front)
    for i in range(len(pts) - 1):
        bm.faces.new((vs[2 * i], vs[2 * i + 1], vs[2 * i + 3], vs[2 * i + 2]))
        bm.faces.new((vs[m + 2 * i], vs[m + 2 * i + 2], vs[m + 2 * i + 3], vs[m + 2 * i + 1]))
    return finish(bm, name, tone)


def column(name, tone):
    """The beam's body: a unit-radius tube one stud long along -Y from the origin."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=24, radius1=1, radius2=1, depth=1)
    rot = Matrix.Rotation(math.pi / 2, 4, "X")
    for v in bm.verts:
        v.co = rot @ v.co + Vector((0, -0.5, 0))
    return finish(bm, name, tone)


def surge_ring(name, tone, seed):
    """A lumpy ring round the beam's line (about Y), unit radius."""
    r = random.Random(seed)
    bm = bmesh.new()
    n, m = 32, 8
    verts = []
    for i in range(n):
        a = 2 * math.pi * i / n
        lump = 1 + 0.08 * math.sin(3 * a + r.uniform(0, 6))
        centre = Vector((math.cos(a), 0, math.sin(a))) * lump
        ring = []
        for j in range(m):
            b = 2 * math.pi * j / m
            off = Vector((math.cos(a), 0, math.sin(a))) * math.cos(b) * 0.16 + Vector((0, 1, 0)) * math.sin(b) * 0.3
            ring.append(bm.verts.new(centre + off))
        verts.append(ring)
    for i in range(n):
        for j in range(m):
            bm.faces.new((verts[i][j], verts[(i + 1) % n][j], verts[(i + 1) % n][(j + 1) % m], verts[i][(j + 1) % m]))
    return finish(bm, name, tone)


# ball
ball = add(lumpy_ball("ballCore", "light", 1), "ballCore")
ball_gold = add(crown("ballGold", "mid", 14, 1.7, 0.26, 2), "ballGold")
ball_amber = add(crown("ballAmber", "dark", 9, 2.2, 0.2, 3), "ballAmber")
# arcs: a few at a time, a new place each frame
arcs = [add(arc_bolt(f"arc{i}", ("light", "mid")[i % 2], 10 + i), "arc") for i in range(5)]
# ground crescents blown out (comet() from deadeye_wind.py)
ground = []
for j in range(6):
    o = comet(f"ground{j}", rnd.uniform(1.6, 2.3), ("dark", "mid")[j % 2], axial=False)
    ground.append(add(o, "ground", delay=j * 0.12, life=0.5, start=1.5, end=rnd.uniform(8, 11),
                      turn0=j * 2 * math.pi / 6 + rnd.uniform(-0.3, 0.3)))
# beam
core = add(column("core", "light"), "core")
head = add(lumpy_ball("head", "light", 4, lump=0.15), "head")
head_gold = add(crown("headGold", "mid", 16, 1.6, 0.24, 5), "headGold")
head_amber = add(crown("headAmber", "dark", 10, 2.0, 0.2, 6), "headAmber")
SURGES = 18  # (12 left only three on screen side-on)
surges = [add(surge_ring(f"surge{i}", ("mid", "dark")[i % 2], 20 + i), "surge", slot=i) for i in range(SURGES)]

BALL_R = 1.5  # studs at full charge
CORE_R = 2.8
HEAD_R = 3.4
RACE = 0.2  # seconds for the head to reach full length
SURGE_SPEED = 110.0


def place(p, at, rot=(0, 0, 0), scale=(1, 1, 1)):
    o = p["obj"]
    if min(abs(s) for s in scale) <= 0.02:
        o.hide_render = True
        return
    o.hide_render = False
    o.location = at
    o.rotation_euler = rot
    o.scale = scale


def thin(k, a, b):
    """0 before a, 1 after b, eased."""
    return smooth((k - a) / (b - a))


def effects(t, frame):
    muzzle = pose(t)
    flash = FIRE_AT <= t < FIRE_AT + 1 / FPS
    for p in pieces:
        p["obj"].data.materials[0] = MAT["light" if flash else p["tone"]]
    c = t - DRAW
    f = t - FIRE_AT
    charging = 0 <= c < CHARGE
    firing = 0 <= f < BEAM
    k = f / BEAM if firing else 0.0
    spot = muzzle + AIM * 0.9
    shake = Vector((math.sin(frame * 12.9) * 0.12, 0, math.cos(frame * 7.3) * 0.12)) if firing else Vector()

    # the ball: grows through the charge, throbbing faster; full and steady
    # while it feeds the beam; collapses with the core at the end.
    if charging:
        u = c / CHARGE
        size = BALL_R * ease_out(u / 0.9) * (1 + 0.1 * math.sin(2 * math.pi * (5 * c + 7 * c * c)))
    elif firing:
        # bigger than the column, so it bulges out round the muzzle, feeding it
        size = (CORE_R + 0.6) * ease_out(f / 0.06) * (1 - thin(k, 0.6, 1.0)) * (1 + 0.05 * math.sin(f * 50))
    else:
        size = 0.0
    turn = t * 2 * math.pi
    place(ball, spot + shake, (turn * 0.3, turn * 0.5, 0), (size,) * 3)
    place(ball_gold, spot + shake, (turn * 0.9, turn * 0.4, turn * 0.2), (size * 1.0,) * 3)
    place(ball_amber, spot + shake, (-turn * 0.5, turn * 0.8, -turn * 0.6), (size * 1.0,) * 3)

    # arcs: while charging, a few round the ball, a new place every frame
    r = random.Random(frame * 31 + 7)
    for i, p in enumerate(arcs):
        if charging and i < 2 + int(3 * c / CHARGE) and size > 0.3:
            d = Vector((r.uniform(-1, 1), r.uniform(-1, 1), r.uniform(-1, 1))).normalized()
            at = spot + d * size * r.uniform(1.1, 1.6)
            place(p, at, (r.uniform(0, 6.3), r.uniform(0, 6.3), r.uniform(0, 6.3)), (size * 0.9,) * 3)
        else:
            p["obj"].hide_render = True

    # ground crescents blowing away from the shooter (charge and shot)
    feet = Vector((0, 0, 0.06))
    for p in ground:
        if not (0 <= c < CHARGE + BEAM):
            p["obj"].hide_render = True
            continue
        age = (c - p["delay"]) % 0.6
        s = 0.0 if c < p["delay"] else (ease_out(age / 0.08) if age < 0.08 else 1 - max(0.0, (age - 0.4) / 0.2))
        radius = lerp(p["start"], p["end"], ease_out(age / 0.6)) * max(s, 0)
        place(p, feet, (0, 0, p["turn0"] + 1.2 * age), (radius, radius, 1))

    # the beam
    if firing:
        length = 90 * ease_out(f / RACE)
        core_r = CORE_R * (1 - thin(k, 0.6, 1.0) ** 1.2) * (1 + 0.04 * math.sin(f * 70))
        place(core, spot + shake, (0, f * 3, 0), (core_r, length, core_r))
        head_at = spot + shake + AIM * length
        head_s = HEAD_R * (1 - thin(k, 0.6, 1.0)) * (1 + 0.06 * math.sin(f * 60))
        place(head, head_at, (f * 5, f * 7, 0), (head_s,) * 3)
        place(head_gold, head_at, (f * 9, -f * 6, f * 4), (head_s * 0.95,) * 3)
        place(head_amber, head_at, (-f * 7, f * 8, -f * 5), (head_s * 0.95,) * 3)
        for p in surges:
            gone = thin(k, 0.45, 0.7) if p["tone"] == "dark" else thin(k, 0.55, 0.85)
            along = (p["slot"] * 90 / SURGES + SURGE_SPEED * f) % 90
            if along > length - 2:
                p["obj"].hide_render = True
                continue
            swell = 1 + 0.25 * math.sin(along * 0.25 - f * 25)  # bulges travelling down the beam
            radius = (CORE_R + (0.35 if p["tone"] == "mid" else 0.75)) * swell * (1 - gone)
            width = (2.4 if p["tone"] == "mid" else 1.8) * (1 - gone)
            place(p, spot + shake + AIM * (along + 1.5), (0, f * 6 + p["slot"], 0), (radius, width, radius))
    else:
        for p in (core, head, head_gold, head_amber, *surges):
            p["obj"].hide_render = True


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
}

frames = int(round(TOTAL * FPS))
for name, cam in cams.items():
    scene.camera = cam
    for i in range(frames):
        effects(i / FPS, i)
        scene.render.filepath = os.path.join(OUT, f"{name}_{i:03d}.png")
        bpy.ops.render.render(write_still=True)
print(f"rendered {frames} frames x {len(cams)} cameras to {OUT}; {len(pieces)} pieces")
