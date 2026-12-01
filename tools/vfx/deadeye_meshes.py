"""
Deadeye's 3D pieces for the game (user, 2026-12-01: "i thought we were gonna
make the beam and effects 3D through blender?"). The shapes of the approved
gold preview (tools/vfx/deadeye_anime_beam.py), exported as one glb for a
Model asset, like the Dust Devil dome. The game colours and moves them:

  Tube0..2      wobbly tubes along -Y from 0 to -1, radius about 1: the beam.
                The game nests them (white Neon core inside see-through warm,
                gold and ember shells) so it blends from any side.
  Burst0..3     ragged bursts, radius about 1 (the muzzle and the head), nested
                the same way.
  Crescent0..1  crescent arcs round the Y axis (radius 1, about 200 degrees),
                UV u = 0 at the thick middle .. 1 at the tips.
  Filament0..2  thin wavy streaks along -Y, length 1, crossed so they read from
                any side, UV u = 0 at the head .. 1 at the tail.
  ramp.png      the gradient the crescents and filaments wear along u:
                white-hot, warm yellow, gold, ember.

Thin pieces get a little thickness (Solidify) so they show from both sides.

Run (from the repo root):
  blender.exe --background --factory-startup --python tools/vfx/deadeye_meshes.py -- <out folder>
"""

import math
import os
import random
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "deadeye_meshes")
os.makedirs(OUT, exist_ok=True)
THICK = 0.04

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
objects = []


def make(bm, name, thick=0.0):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    scene.collection.objects.link(o)
    if thick:
        mod = o.modifiers.new("Thick", "SOLIDIFY")
        mod.thickness = thick
        mod.offset = 0
    objects.append(o)
    return o


def wobbly_tube(name, seed, rough=0.1, sides=20, rings=48):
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
    bm.faces.new(list(reversed(grid[0])))
    bm.faces.new(grid[-1])
    return make(bm, name)


def ragged(name, seed, spikes=0.6):
    r = random.Random(seed)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1.0)
    for v in bm.verts:
        roll = r.random()
        k = 1 - 0.12 * r.random() + spikes * (0.35 * r.random() ** 2 + (0.9 * r.random() if roll < 0.08 else 0))
        v.co = v.co * k
    return make(bm, name)


def crescent(name, span, width, n=40):
    """In the XZ plane, round the Y axis; u: 0 middle .. 1 tips."""
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new()
    inner, outer, us = [], [], []
    for i in range(n + 1):
        u = i / n
        a = math.pi / 2 - span / 2 + span * u  # its middle at +Z (up)
        w = width * math.sin(math.pi * u) ** 0.8
        d = Vector((math.cos(a), 0, math.sin(a)))
        inner.append(bm.verts.new(tuple(d * (1 - w / 2))))
        outer.append(bm.verts.new(tuple(d * (1 + w / 2))))
        us.append(abs(u - 0.5) * 2)
    for i in range(n):
        f = bm.faces.new((inner[i], outer[i], outer[i + 1], inner[i + 1]))
        for loop, (uu, vv) in zip(f.loops, ((us[i], 0), (us[i], 1), (us[i + 1], 1), (us[i + 1], 0))):
            loop[uv].uv = (uu, vv)
    return make(bm, name, THICK)


def filament(name, seed, n=28):
    """Two crossed tapered ribbons along -Y, length 1; u: 0 head .. 1 tail."""
    r = random.Random(seed)
    amp, freq, ph = r.uniform(0.02, 0.05), r.uniform(1.5, 3.5), r.uniform(0, 6)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new()
    for axis in (Vector((1, 0, 0)), Vector((0, 0, 1))):
        left, right = [], []
        for i in range(n + 1):
            u = i / n
            side = Vector((amp * math.sin(u * freq * math.tau + ph), 0, amp * math.cos(u * freq * math.tau + ph)))
            w = 0.5 * math.sin(math.pi * min(1, u * 1.15)) ** 0.6 * (1 - 0.6 * u)
            c = Vector((0, -u, 0)) + side
            left.append(bm.verts.new(tuple(c + axis * w)))
            right.append(bm.verts.new(tuple(c - axis * w)))
        for i in range(n):
            f = bm.faces.new((left[i], right[i], right[i + 1], left[i + 1]))
            u0, u1 = i / n, (i + 1) / n
            for loop, co in zip(f.loops, ((u0, 0), (u0, 1), (u1, 1), (u1, 0))):
                loop[uv].uv = co
    return make(bm, name, THICK)


for i in range(3):
    wobbly_tube(f"Tube{i}", 10 + i)
for i in range(4):
    ragged(f"Burst{i}", 30 + i)
crescent("Crescent0", math.radians(200), 0.16)
crescent("Crescent1", math.radians(160), 0.2)
for i in range(3):
    filament(f"Filament{i}", 50 + i)

for o in scene.objects:
    o.select_set(o in objects)
glb = os.path.join(OUT, "DeadeyeMeshes.glb")
bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_yup=True, export_apply=True)

# the gradient strip: u across
w = 256
u = (np.arange(w) + 0.5) / w
stops = [(0.0, (255, 255, 246)), (0.15, (255, 238, 150)), (0.55, (255, 196, 64)), (1.0, (255, 132, 36))]
rgb = np.zeros((w, 3))
for (p0, c0), (p1, c1) in zip(stops, stops[1:]):
    m = (u >= p0) & (u <= p1)
    t = (u[m] - p0) / (p1 - p0)
    t = t * t * (3 - 2 * t)
    rgb[m] = (np.array(c0) + (np.array(c1) - np.array(c0)) * t[:, None]) / 255
h = 8
px = np.concatenate([np.tile(rgb[None], (h, 1, 1)), np.ones((h, w, 1))], axis=-1)
img = bpy.data.images.new("ramp", w, h, alpha=True)
img.pixels.foreach_set(px.astype(np.float32).ravel())
img.filepath_raw = os.path.join(OUT, "ramp.png")
img.file_format = "PNG"
img.save()
print(f"exported {len(objects)} pieces to {glb}")
