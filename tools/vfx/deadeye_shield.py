"""
Deadeye's glass shield: one bevelled hexagonal panel (user, 2026-12-01:
"build six glass shields in 3D with a script and blender, and put them in
front of the head like an arrow head"). The game clones it six times.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/vfx/deadeye_shield.py -- <out folder>

Writes <out folder>/DeadeyeShield.glb: one mesh named "Shield", 2 studs across
its corners, 0.16 thick, flat back, a bevelled front with a raised rim round
the edge so the glass catches light along it. Built facing Blender +Z, which
Roblox's importer turns to +Y (Blender (x, y, z) arrives as Roblox (-x, z, y),
measured on the Dust Devil assets); DeadeyeArt orients it from there.
"""

import bmesh
import bpy
import math
import os
import sys

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
os.makedirs(OUT, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

bm = bmesh.new()


def hexagon(r, z):
    return [bm.verts.new((r * math.cos(a), r * math.sin(a), z)) for a in (i * math.pi / 3 + math.pi / 6 for i in range(6))]


back = hexagon(1.0, -0.08)  # the back face, full size
rim_out = hexagon(1.0, 0.04)  # the rim's outside edge
rim_top = hexagon(0.9, 0.08)  # the rim's top
rim_in = hexagon(0.8, 0.04)  # where the rim drops to the face
face = hexagon(0.78, 0.02)  # the glass face, a little below the rim

bm.faces.new(list(reversed(back)))
bm.faces.new(face)
for ring_a, ring_b in ((back, rim_out), (rim_out, rim_top), (rim_top, rim_in), (rim_in, face)):
    for i in range(6):
        j = (i + 1) % 6
        bm.faces.new((ring_a[i], ring_a[j], ring_b[j], ring_b[i]))

me = bpy.data.meshes.new("Shield")
bm.to_mesh(me)
bm.free()
mat = bpy.data.materials.new("Glass")
mat.diffuse_color = (1.0, 0.92, 0.75, 1.0)
me.materials.append(mat)
obj = bpy.data.objects.new("Shield", me)
scene.collection.objects.link(obj)
obj.select_set(True)

path = os.path.join(OUT, "DeadeyeShield.glb")
bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True)
print("exported", path)
