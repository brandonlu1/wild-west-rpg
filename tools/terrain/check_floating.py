"""Lists floating pieces in rock-kit exports: loose parts of a mesh that neither belong to its main
body nor reach the ground. The exact union merges every touching block, so anything left loose
and above ground is a rock hanging in the air (user, 2026-12-05: "our mesa has floating rocks").

  blender.exe --background --factory-startup --python tools/terrain/check_floating.py -- <file.glb> [ground studs]

Prints one line per floating piece and exits 1 if there are any.
"""
import sys

import bmesh
import bpy

ARGS = sys.argv[sys.argv.index("--") + 1:]
GLB = ARGS[0]
GROUND = float(ARGS[1]) if len(ARGS) > 1 else 0.5  # a piece whose lowest point is below this touches the ground
WELD = 0.01  # studs

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)
floating = []
# One model at a time, all its baked tiles welded together: a block cut by a tile seam is still one rock.
models = {}
for obj in [o for o in bpy.data.objects if o.type == "MESH"]:
    models.setdefault(obj.name.rsplit("_", 1)[0] if obj.name.rsplit("_", 1)[-1].isdigit() else obj.name, []).append(obj)
for name, objs in models.items():
    bm = bmesh.new()
    for obj in objs:
        part = obj.data.copy()
        part.transform(obj.matrix_world)
        bm.from_mesh(part)
        bpy.data.meshes.remove(part)
    # glTF stores flat-shaded faces with their own copies of shared corners; weld them back first
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=WELD)
    bm.verts.index_update()  # appended tiles repeat vertex indices; the walk below keys on them
    bm.verts.ensure_lookup_table()
    seen, parts = set(), []
    for start in bm.verts:
        if start.index in seen:
            continue
        stack, part = [start], []
        while stack:
            v = stack.pop()
            if v.index in seen:
                continue
            seen.add(v.index)
            part.append(v.co.copy())
            stack.extend(e.other_vert(v) for e in v.link_edges)
        parts.append(part)
    parts.sort(key=len, reverse=True)
    for part in parts[1:]:  # the biggest part is the body
        low = min(co.z for co in part)  # Blender z = Roblox up
        if low > GROUND:
            centre = sum(part, part[0] * 0) / len(part)
            floating.append((name, len(part), low, centre))
    bm.free()

for name, verts, low, centre in floating:
    print(f"FLOATING {name}: {verts} verts, lowest {low:.1f} studs up, near ({centre.x:.0f}, {centre.y:.0f}, {centre.z:.0f})")
print(f"floating pieces: {len(floating)}")
sys.exit(1 if floating else 0)
