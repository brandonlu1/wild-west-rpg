"""
Deadeye, light-wave version: a preview of the user's design (2026-12-01):
"we start with a light wave picture. things need to flash, change, adapt,
etc. so it all looks natural and alive. make every piece of the wave switch
to a new shape every few frames, so it flashes, not bounces. add subtle
effects around it: shock rings, dust, wind lines, and sparks. build six
glass shields in 3D with a script and blender, and put them in front of the
head like an arrow head".

Run (from the repo root), after drawing the pictures:
  powershell -File tools/vfx/draw_light_wave.ps1 tools/vfx/out/deadeye_lightwave/art
  blender.exe --background --factory-startup --python tools/vfx/deadeye_lightwave.py -- <out folder>

  The beam    drawn pictures (tools/vfx/draw_light_wave.ps1) on flat planes
              that face the camera, turning about the shot line like a
              Roblox Beam with FaceCamera: the wave body repeating along the
              line and the head at its end. Every frame shows a different
              picture (here 12 a second; in game a swap every 2 to 3 frames),
              so the wave flashes from shape to shape instead of bouncing.
  The charge  drawn charge-ball pictures swapping at the muzzle, growing.
  Shields     six glass panels (hexagonal, bevelled, built here as a mesh) in
              a cone in front of the head like an arrowhead, riding with it;
              every frame each snaps to a slightly different angle and size.
  Extras      thin shock rings popping at the muzzle and along the beam, wind
              lines streaking along it, sparks breaking off, dust kicked up
              by the shooter and under the beam. Kept small.

Flat colour, no outlines. Rendered with EEVEE and emission-only materials (the
pictures need see-through backgrounds, which Workbench doesn't show), so every
colour is flat. The figure, kneel and rifle are tools/vfx/deadeye_wind.py's
(run first, up to its effects). Timings are the game's.
"""

import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
_src = open(os.path.join(HERE, "deadeye_wind.py"), encoding="utf-8").read()
exec(compile(_src[: _src.index("# ---------------------------------------------------------------- wind pieces")],
             "deadeye_wind.py", "exec"))

import bmesh  # noqa: E402

ART = os.path.join(os.path.dirname(OUT.rstrip("/\\")), "art") if os.path.basename(OUT.rstrip("/\\")) != "art" else OUT
ART = os.path.join(OUT, "..", "art") if not os.path.isdir(os.path.join(OUT, "art")) else os.path.join(OUT, "art")
ART = os.path.normpath(os.path.join(OUT, "art"))

# ---------------------------------------------------------------- flat EEVEE
for engine in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
    try:
        scene.render.engine = engine
        break
    except TypeError:
        continue
scene.eevee.taa_render_samples = 16
scene.render.film_transparent = False
scene.world.use_nodes = True
bg = scene.world.node_tree.nodes.get("Background")
bg.inputs[0].default_value = (*lin((150, 200, 232)), 1)
bg.inputs[1].default_value = 1.0


def emission(m, rgb=None, image=None, alpha=1.0):
    """Turns material `m` into flat emission: a colour or a picture (with its
    own see-through background), optionally see-through overall."""
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs["Strength"].default_value = 1.0
    shader = em.outputs[0]
    if image is not None:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = image
        tex.extension = "REPEAT"
        nt.links.new(tex.outputs["Color"], em.inputs["Color"])
        mix = nt.nodes.new("ShaderNodeMixShader")
        clear = nt.nodes.new("ShaderNodeBsdfTransparent")
        nt.links.new(tex.outputs["Alpha"], mix.inputs[0])
        nt.links.new(clear.outputs[0], mix.inputs[1])
        nt.links.new(shader, mix.inputs[2])
        shader = mix.outputs[0]
    else:
        em.inputs["Color"].default_value = (*lin(rgb), 1)
        if alpha < 1:
            mix = nt.nodes.new("ShaderNodeMixShader")
            clear = nt.nodes.new("ShaderNodeBsdfTransparent")
            mix.inputs[0].default_value = alpha
            nt.links.new(clear.outputs[0], mix.inputs[1])
            nt.links.new(shader, mix.inputs[2])
            shader = mix.outputs[0]
    nt.links.new(shader, out.inputs["Surface"])
    try:
        m.surface_render_method = "BLENDED"
    except AttributeError:
        m.blend_method = "BLEND"
    return m


ENERGY = {"light": (255, 250, 232), "mid": (255, 196, 80), "dark": (232, 120, 32)}
for name, m in MAT.items():
    rgb = ENERGY.get(name) or COLOURS[name]
    emission(m, rgb)
MAT["sand"] = emission(bpy.data.materials.new("sand"), (222, 190, 140))
MAT["glass"] = emission(bpy.data.materials.new("glass"), (255, 238, 196), alpha=0.5)
MAT["glassEdge"] = emission(bpy.data.materials.new("glassEdge"), (255, 250, 232), alpha=0.85)


def picture_mats(prefix, count):
    mats = []
    for i in range(1, count + 1):
        img = bpy.data.images.load(os.path.join(ART, f"{prefix}_{i}.png"))
        mats.append(emission(bpy.data.materials.new(f"{prefix}{i}"), image=img))
    return mats


WAVES = picture_mats("wave", 8)
HEADS = picture_mats("head", 4)
CHARGES = picture_mats("charge", 5)


def quad(name, mats):
    """A unit plane, x 0..1 along its length, y -0.5..0.5 across, with UVs."""
    me = bpy.data.meshes.new(name)
    me.from_pydata([(0, -0.5, 0), (1, -0.5, 0), (1, 0.5, 0), (0, 0.5, 0)], [], [(0, 1, 2, 3)])
    uv = me.uv_layers.new()
    for li, (u, v) in zip(range(4), ((0, 0), (1, 0), (1, 1), (0, 1))):
        uv.data[li].uv = (u, v)
    me.materials.append(mats[0])
    o = link(bpy.data.objects.new(name, me))
    o.rotation_mode = "QUATERNION"
    return o


band = quad("Band", WAVES)
head = quad("Head", HEADS)
charge = quad("Charge", CHARGES)


def set_repeat(o, repeats):
    uv = o.data.uv_layers.active
    for li, (u, v) in zip(range(4), ((0, 0), (repeats, 0), (repeats, 1), (0, 1))):
        uv.data[li].uv = (u, v)


def along(o, start, aim, length, height, cam_pos):
    """Lays a quad along `aim` from `start`, `length` long and `height` across,
    turned about the line to face the camera (a Roblox Beam with FaceCamera)."""
    mid = start + aim * (length / 2)
    to_cam = cam_pos - mid
    z = (to_cam - aim * to_cam.dot(aim)).normalized()
    y = z.cross(aim).normalized()
    m = Matrix((aim, y, z)).transposed().to_4x4()
    o.matrix_world = Matrix.Translation(start) @ m @ Matrix.Diagonal((length, height, 1, 1))


def billboard(o, centre, size, cam, spin=0.0):
    rot = cam.matrix_world.to_3x3() @ Matrix.Rotation(spin, 3, "Z")
    o.matrix_world = Matrix.Translation(centre) @ rot.to_4x4() @ Matrix.Translation((-size / 2, 0, 0)) @ Matrix.Diagonal((size, size, 1, 1))


# ---------------------------------------------------------------- the six shields
def shield_mesh(name):
    """A bevelled hexagonal glass panel, radius 1, facing +Z, thickness 0.12:
    a back face, a smaller front face and the bevel between."""
    bm = bmesh.new()
    back = [bm.verts.new((math.cos(a), math.sin(a), 0)) for a in (i * math.pi / 3 for i in range(6))]
    front = [bm.verts.new((0.78 * math.cos(a), 0.78 * math.sin(a), 0.12)) for a in (i * math.pi / 3 for i in range(6))]
    bm.faces.new(list(reversed(back)))
    bm.faces.new(front)
    for i in range(6):
        j = (i + 1) % 6
        bm.faces.new((back[i], back[j], front[j], front[i]))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(MAT["glass"])
    o = link(bpy.data.objects.new(name, me))
    return o


shields = [shield_mesh(f"Shield{i}") for i in range(6)]
SHIELD_SIZE = 1.7  # studs across a panel's corners, halved
CONE_TILT = math.radians(38)  # how far each panel leans in toward the tip

# ---------------------------------------------------------------- extras
def torus(name, mat, minor=0.06):
    bm = bmesh.new()
    n, m = 40, 6
    rings = []
    for i in range(n):
        a = 2 * math.pi * i / n
        c = Vector((math.cos(a), math.sin(a), 0))
        rings.append([bm.verts.new(c + c * minor * math.cos(2 * math.pi * j / m) + Vector((0, 0, minor * math.sin(2 * math.pi * j / m)))) for j in range(m)])
    for i in range(n):
        for j in range(m):
            bm.faces.new((rings[i][j], rings[(i + 1) % n][j], rings[(i + 1) % n][(j + 1) % m], rings[i][(j + 1) % m]))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(MAT[mat])
    o = link(bpy.data.objects.new(name, me))
    o.rotation_mode = "QUATERNION"
    return o


def streak(name, mat):
    me = bpy.data.meshes.new(name)
    me.from_pydata([(0, -0.5, 0), (1, 0, 0), (0, 0.5, 0), (-1, 0, 0)], [], [(0, 1, 2, 3)])  # a long thin diamond
    me.materials.append(MAT[mat])
    o = link(bpy.data.objects.new(name, me))
    o.rotation_mode = "QUATERNION"
    return o


rings = [torus(f"Ring{i}", ("mid", "light")[i % 2]) for i in range(5)]
winds = [streak(f"Wind{i}", "light") for i in range(8)]
sparks = [streak(f"Spark{i}", ("light", "mid")[i % 2]) for i in range(8)]
dusts = [comet(f"Dust{i}", 1.8, "sand", axial=False) for i in range(6)]
for o in dusts:
    o.data.materials[0] = MAT["sand"]
    o.rotation_mode = "XYZ"

ALL = [band, head, charge, *shields, *rings, *winds, *sparks, *dusts]
AIM = Vector((0, -1, 0))
HB = 7.6  # studs across the wave picture (its amber edge ~2.85 out from the line; hits reach 3)
TILE = HB * 4  # the 1024x256 picture repeats every 4 heights along the beam
RACE = 0.15  # seconds for the head to reach full length
REACH = 90


def hide(o, yes=True):
    o.hide_render = yes


FOCUS = {"at": Vector()}  # where the head view looks: the charge, then the beam's head


def effects(t, frame, cam):
    muzzle = pose(t)
    FOCUS["at"] = muzzle + AIM * 0.4
    cam_pos = cam.matrix_world.translation
    for o in ALL:
        hide(o)
    c = t - DRAW
    f = t - FIRE_AT
    charging = 0 <= c < CHARGE
    firing = 0 <= f < BEAM
    rng = random.Random(frame * 131 + 17)  # a new pick every frame: shapes switch, they don't ease
    spot = muzzle + AIM * 0.4

    # charge: a different drawn ball every frame, growing; a shock ring pops now and then
    if charging:
        u = c / CHARGE
        size = lerp(0.8, 4.2, ease_out(u / 0.9)) * rng.uniform(0.9, 1.1)
        charge.data.materials[0] = CHARGES[frame % len(CHARGES)]
        billboard(charge, spot, size, cam, spin=rng.uniform(0, 6.3))
        hide(charge, False)
        for i, at in enumerate((0.35, 0.62, 0.82)):
            a = (c - at * CHARGE) / 0.15
            if 0 <= a < 1:
                ring = rings[i]
                ring.matrix_world = Matrix.Translation(spot) @ AIM.to_track_quat("Z", "Y").to_matrix().to_4x4() @ Matrix.Diagonal((lerp(1.5, 4.5, a),) * 3 + (1,))
                hide(ring, False)
        # dust pushed away from the shooter as it builds
        for i, d in enumerate(dusts[:3]):
            a = ((c - i * 0.2) % 0.6) / 0.6
            if c >= i * 0.2 and u > 0.3:
                d.location = (0, 0, 0.06)
                d.rotation_euler = (0, 0, i * 2.1 + a)
                r = lerp(1.5, 6, ease_out(a)) * (1 - max(0, a - 0.7) / 0.3)
                d.scale = (r, r, 1)
                hide(d, r < 0.05)

    if firing:
        k = f / BEAM
        length = REACH * ease_out(f / RACE)
        # thinning in snaps, not a smooth slide: from 60% of the shot the
        # height drops a step each frame
        thin = 0.0 if k < 0.6 else min(1.0, math.ceil((k - 0.6) / 0.4 * 6) / 6)
        height = HB * (1 - thin) * rng.uniform(0.94, 1.06)
        if height > 0.2:
            band.data.materials[0] = WAVES[frame % len(WAVES)]
            set_repeat(band, max(length / TILE, 0.05))
            along(band, spot, AIM, length, height, cam_pos)
            hide(band, False)
            head.data.materials[0] = HEADS[frame % len(HEADS)]
            hs = height * 1.28
            along(head, spot + AIM * (length - hs * 0.47), AIM, hs, hs, cam_pos)
            hide(head, False)
        # the burst on the frame it fires: the charge picture, huge
        if f < 1 / FPS:
            charge.data.materials[0] = CHARGES[(frame + 2) % len(CHARGES)]
            billboard(charge, spot, 9.0, cam, spin=rng.uniform(0, 6.3))
            hide(charge, False)

        # shields: a cone of six glass panels in front of the head, each
        # snapping to a slightly different angle and size every frame; they
        # scatter outward and shrink as the beam thins
        tip = spot + AIM * (length + height * 0.35)
        FOCUS["at"] = tip
        scatter = thin
        for i, s in enumerate(shields):
            if height <= 0.2 and scatter >= 1:
                continue
            a = i * math.pi / 3 + rng.uniform(-0.12, 0.12)
            out = Vector((math.cos(a), 0, math.sin(a)))
            tilt = CONE_TILT + rng.uniform(-0.1, 0.1)
            # the panel's face points outward, leaned toward the tip
            normal = (out * math.cos(tilt) + AIM * math.sin(tilt)).normalized()
            centre = tip - AIM * 1.6 + out * (1.5 + 4 * scatter)
            size = SHIELD_SIZE * rng.uniform(0.88, 1.12) * (1 - scatter)
            if size < 0.05:
                continue
            rot = normal.to_track_quat("Z", "Y").to_matrix().to_4x4()
            s.matrix_world = Matrix.Translation(centre) @ rot @ Matrix.Diagonal((size, size, size, 1))
            hide(s, False)

        if height > 0.2:
            # shock rings popping along the beam
            for i in range(2):
                ring = rings[3 + i]
                d = rng.uniform(4, max(5, length - 4))
                r = HB * rng.uniform(0.55, 0.8)
                ring.matrix_world = Matrix.Translation(spot + AIM * d) @ AIM.to_track_quat("Z", "Y").to_matrix().to_4x4() @ Matrix.Diagonal((r, r, r, 1))
                hide(ring, False)
            # wind lines streaking along it
            for i, w in enumerate(winds):
                a = i * 2 * math.pi / len(winds) + 0.4
                off = Vector((math.cos(a), 0, math.sin(a))) * (HB * 0.62 + 0.6 * (i % 2))
                d = (i * 11 + 160 * f) % max(length, 1)
                centre = spot + AIM * d + off
                rot = AIM.to_track_quat("X", "Z").to_matrix().to_4x4()
                w.matrix_world = Matrix.Translation(centre) @ rot @ Matrix.Diagonal((3.2, 0.09, 1, 1))
                hide(w, False)
            # sparks breaking off
            for i, sp in enumerate(sparks[:5]):
                d = rng.uniform(3, max(4, length - 3))
                a = rng.uniform(0, 6.28)
                out = Vector((math.cos(a), 0, math.sin(a)))
                centre = spot + AIM * d + out * HB * rng.uniform(0.5, 0.9)
                rot = (out + AIM * 0.4).normalized().to_track_quat("X", "Z").to_matrix().to_4x4()
                sp.matrix_world = Matrix.Translation(centre) @ rot @ Matrix.Diagonal((0.7, 0.18, 1, 1))
                hide(sp, False)
            # dust kicked up under the beam
            for i, dst in enumerate(dusts[3:]):
                d = 6 + i * 9 + 30 * f
                dst.location = (0, -d, 0.06)
                dst.rotation_euler = (0, 0, i * 1.7 + f * 6)
                r = 2.5 * rng.uniform(0.85, 1.15)
                dst.scale = (r, r, 1)
                hide(dst, False)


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
    # follows the charge and then the beam's head side-on, close enough to see
    # the shields (the head is 90 studs out within a fifth of a second)
    "head": camera("HeadCam", (14, 0, 6), (0, 0, 3), 30),
}

frames = int(round(TOTAL * FPS))
for name, cam in cams.items():
    scene.camera = cam
    for i in range(frames):
        bpy.context.view_layer.update()
        if name == "head":
            effects(i / FPS, i, cam)  # once to find the head
            at = FOCUS["at"].copy()
            cam.location = at + Vector((13, 2.5, 3.5))
            cam.rotation_quaternion = (at + Vector((0, 1.5, 0)) - cam.location).to_track_quat("-Z", "Y")
            bpy.context.view_layer.update()
        effects(i / FPS, i, cam)
        scene.render.filepath = os.path.join(OUT, f"{name}_{i:03d}.png")
        bpy.ops.render.render(write_still=True)
print(f"rendered {frames} frames x {len(cams)} cameras to {OUT}; engine {scene.render.engine}")
