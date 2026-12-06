"""Exports what the game needs to build the townsfolk (Shared.Avatar.NpcBody).

  art/npcs/Npcs.glb      every 3D piece the roster's NPCs wear, placed on the R6 body by r6fit
                         (as the preview places them) and baked: one mesh per piece, centred on
                         its own box (Roblox centres a MeshPart on its box). Upload it as a Model
                         asset and put the id in Shared/Tables/NpcArt.
  Tables/NpcMesh.luau    each set's pieces and each hair cut: the mesh's name, the R6 part it
                         moves with, where its box centre sits from that part's centre, its size,
                         its colour slot and finish
  Tables/Townsfolk.luau  each NPC: shirt, pants and face image ids (art/npcs/uploaded.json),
                         skin, sets, the colour of every slot it uses, its hair; and the roster's
                         order. Written only once every image it needs has an id.

Run (Blender 5.1, headless, from the repo root):
  blender -b --factory-startup --python tools/npcs/export.py
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(REPO, "tools", "monsters"))

import bpy  # noqa: E402
from mathutils import Matrix  # noqa: E402

import loftkit as lk  # noqa: E402
import r6fit  # noqa: E402
import roster as R  # noqa: E402

GLB = os.path.join(REPO, "art", "npcs", "Npcs.glb")
UPLOADED = os.path.join(REPO, "art", "npcs", "uploaded.json")
TABLES = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables")
TRIANGLE_LIMIT = 20000  # Roblox refuses a mesh with more
ROBLOX_PART = {"Head": "Head", "Torso": "Torso", "RightArm": "Right Arm", "LeftArm": "Left Arm",
               "RightLeg": "Right Leg", "LeftLeg": "Left Leg"}
# Every piece's material, as gear.py's: a clear colour map over the part's own Color (the
# glb stays opaque, so Roblox makes an Overlay SurfaceAppearance) and a roughness/metal map.
FINISHES = {r6fit.MATTE: (1.0, 0.0), r6fit.METAL: (0.4, 0.7), r6fit.SHEEN: (0.55, 0.0)}


def finish_material(finish):
    rough, metal = FINISHES[finish]
    mat = bpy.data.materials.new(finish.capitalize())
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    clear = bpy.data.images.new(f"Clear_{finish}", 4, 4, alpha=True)
    clear.pixels = [1.0, 1.0, 1.0, 0.0] * 16
    maps = bpy.data.images.new(f"Rough_{finish}", 4, 4, alpha=False)
    maps.colorspace_settings.name = "Non-Color"
    maps.pixels = [1.0, rough, metal, 1.0] * 16  # G = roughness, B = metallic
    for img in (clear, maps):
        img.pack()
    tc = nt.nodes.new("ShaderNodeTexImage")
    tc.image = clear
    tr = nt.nodes.new("ShaderNodeTexImage")
    tr.image = maps
    split = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(tc.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tr.outputs["Color"], split.inputs["Color"])
    nt.links.new(split.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(split.outputs["Blue"], bsdf.inputs["Metallic"])
    return mat


def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 5e-5 else "0"


def vec(t):
    return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"


def rgb(c):
    return f"rgb({c[0]}, {c[1]}, {c[2]})"


def mesh_name(piece_name):
    """A piece's name as its MeshPart is called: letters, digits and underscores only, so the
    importer keeps it as it is (hair.short/cattleman -> hair_short_cattleman)."""
    return re.sub(r"[^A-Za-z0-9]+", "_", piece_name)


class Baker:
    """Bakes placements into stand-alone meshes, once each, and remembers where each goes."""

    def __init__(self):
        self.objects = {}
        self.rows = {}
        self.materials = {f: finish_material(f) for f in FINISHES}

    def bake(self, piece):
        if piece.name in self.rows:
            return self.rows[piece.name]
        name = mesh_name(piece.name)
        if name in self.objects:
            raise SystemExit(f"{piece.name}: its mesh name {name} is taken by another piece")
        mesh = piece.mesh.copy()
        mesh.name = name  # the glTF importer names the MeshPart after its mesh
        mesh.transform(piece.matrix)
        pts = [lk.to_roblox(v.co) for v in mesh.vertices]
        lo = [min(p[i] for p in pts) for i in range(3)]
        hi = [max(p[i] for p in pts) for i in range(3)]
        centre = [(lo[i] + hi[i]) / 2 for i in range(3)]
        mesh.transform(Matrix.Translation(-lk.to_blender(centre)))
        mesh.materials.clear()
        mesh.materials.append(self.materials[piece.finish])
        tris = sum(len(p.vertices) - 2 for p in mesh.polygons)
        if tris > TRIANGLE_LIMIT:
            raise SystemExit(f"{piece.name}: {tris} triangles, over Roblox's {TRIANGLE_LIMIT}")
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        self.objects[name] = obj
        part = r6fit.PART_CENTRES[piece.rider]
        self.rows[piece.name] = {
            "mesh": name, "part": ROBLOX_PART[piece.rider], "slot": piece.slot, "finish": piece.finish,
            "at": [centre[i] - part[i] for i in range(3)], "size": [hi[i] - lo[i] for i in range(3)], "tris": tris,
        }
        return self.rows[piece.name]


def piece_row(row):
    return (f'{{ mesh = "{row["mesh"]}", part = "{row["part"]}", at = {vec(row["at"])}, size = {vec(row["size"])}, '
            f'slot = "{row["slot"]}", finish = "{row["finish"]}" }}')


def write_mesh_table(sets, hair):
    lines = []
    for set_name, rows in sets.items():
        lines.append(f"\t\t{set_name} = {{")
        lines += [f"\t\t\t{piece_row(row)}," for row in rows]
        lines.append("\t\t},")
    hair_lines = [f'\t\t["{key}"] = {piece_row(row)},' for key, row in hair.items()]
    text = f'''--!strict
--[[
	NpcMesh: every 3D piece the townsfolk wear (tools/npcs/export.py), studs,
	Roblox axes (-z ahead). GENERATED by the export; don't edit by hand, change
	tools/npcs and export again.

	Each piece is a MeshPart in ReplicatedStorage.Art.npcs (Tables.NpcArt),
	made for the R6 body in its rest pose and centred on its own box.
	  sets[set]   the pieces of one roster set (tools/npcs/roster.py SETS)
	  hair[key]   one hair style as trimmed under what is worn over it:
	              "style/cover+cover", or "style/bare"
	A piece: mesh (its name in the art), part (the R6 body part it moves
	with), at (its box centre from that part's centre), size, slot (its colour
	in a look's colours, Tables.Townsfolk; "hair" is the look's hair colour),
	finish (matte, metal or sheen).
]]

export type Piece = {{ mesh: string, part: string, at: Vector3, size: Vector3, slot: string, finish: string }}

local NpcMesh = {{
	sets = {{
{chr(10).join(lines)}
	}} :: {{ [string]: {{ Piece }} }},
	hair = {{
{chr(10).join(hair_lines)}
	}} :: {{ [string]: Piece }},
}}

return NpcMesh
'''
    path = os.path.join(TABLES, "NpcMesh.luau")
    with open(path, "w", newline="\n") as fh:
        fh.write(text)
    print("wrote", path)


def image_id(uploaded, path):
    if path not in uploaded:
        raise KeyError(path)
    return uploaded[path]


def write_looks_table(sets):
    if not os.path.exists(UPLOADED):
        raise SystemExit(f"no {UPLOADED}: upload the outfits and faces first, then export again")
    with open(UPLOADED) as fh:
        uploaded = json.load(fh)
    missing = sorted({p for n in R.NPCS.values() for p in (f"outfits/{n.outfit}_shirt.png",
                                                           f"outfits/{n.outfit}_pants.png", f"faces/{n.face}.png")}
                     - set(uploaded))
    if missing:
        raise SystemExit(f"no image id yet for: {', '.join(missing)}")
    lines = []
    for key, npc in R.NPCS.items():
        slots = sorted({row["slot"] for s in npc.sets for row in sets[s]} - {"hair"})
        colours = ", ".join(f"{slot} = {rgb(npc.colour(slot))}" for slot in slots)
        sets_src = ", ".join(f'"{s}"' for s in npc.sets)
        hair = (f'{{ key = "{r6fit.hair_key(npc.hair.style, npc.sets)}", colour = {rgb(npc.hair.colour)} }}'
                if npc.hair else "nil")
        lines.append(
            f"\t{key} = {{\n"
            f"\t\tshirt = {image_id(uploaded, f'outfits/{npc.outfit}_shirt.png')}, "
            f"pants = {image_id(uploaded, f'outfits/{npc.outfit}_pants.png')}, "
            f"face = {image_id(uploaded, f'faces/{npc.face}.png')},\n"
            f"\t\tskin = {rgb(R.SKINS[npc.skin])},\n"
            f"\t\tsets = {{ {sets_src} }},\n"
            f"\t\tcolours = {{ {colours} }},\n"
            f"\t\thair = {hair},\n"
            f"\t}},")
    order = ", ".join(f'"{k}"' for k in R.NPCS)
    text = f'''--!strict
--[[
	Townsfolk: how every town NPC looks (tools/npcs/roster.py), for
	Shared.Avatar.NpcBody. GENERATED by tools/npcs/export.py; don't edit by
	hand, change the roster and export again.

	  shirt, pants  classic clothing images (tools/npcs/outfits.py, uploaded;
	                ids in art/npcs/uploaded.json)
	  face          the face decal (tools/npcs/faces.py, uploaded)
	  skin          the body colour (transparent clothing shows it)
	  sets          the 3D pieces worn (Tables.NpcMesh sets)
	  colours       the colour of every slot those pieces use
	  hair          Tables.NpcMesh hair key and colour, or nil (bald, or the
	                hair comes with a set)
	ORDER lists them as the roster does (the gallery's order).
]]

export type Look = {{
	shirt: number,
	pants: number,
	face: number,
	skin: Color3,
	sets: {{ string }},
	colours: {{ [string]: Color3 }},
	hair: {{ key: string, colour: Color3 }}?,
}}

local rgb = Color3.fromRGB

local Townsfolk = {{
	looks = {{
{chr(10).join(lines)}
	}} :: {{ [string]: Look }},
	ORDER = {{ {order} }},
}}

return Townsfolk
'''
    path = os.path.join(TABLES, "Townsfolk.luau")
    with open(path, "w", newline="\n") as fh:
        fh.write(text)
    print("wrote", path)


def main():
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj)
    r6fit.load_gear()
    baker = Baker()
    sets, hair = {}, {}
    for npc in R.NPCS.values():
        for set_name in npc.sets:
            if set_name not in sets:
                sets[set_name] = [baker.bake(p) for p in r6fit.set_placements(set_name)]
        if npc.hair:
            key = r6fit.hair_key(npc.hair.style, npc.sets)
            if key not in hair:
                hair[key] = baker.bake(r6fit.hair_placement(npc.hair.style, npc.sets))
    total = sum(row["tris"] for row in baker.rows.values())
    print(f"{len(baker.objects)} meshes, {total} triangles; {len(sets)} sets, {len(hair)} hair cuts")
    for obj in bpy.data.objects:
        obj.select_set(obj.name in baker.objects)
    os.makedirs(os.path.dirname(GLB), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=False)
    print("wrote", GLB)
    write_mesh_table(sets, hair)
    write_looks_table(sets)


main()
