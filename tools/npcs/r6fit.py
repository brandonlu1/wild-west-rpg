"""Where every 3D piece an NPC wears sits on the R6 body: the player gear (Gear.glb,
built for R15 parts) fitted to R6, the NPC-only props (props.py) and the hair kit.
The preview (preview.py) and the game export (export.py) both place pieces from here,
so what the review page shows is what the game builds. Needs Blender.

R6 layout (Roblox axes, feet on y = 0): the head's middle at (0, 4.5, 0), the torso's
at (0, 3, 0), the arms' at (+-1.5, 3, 0), the legs' at (+-0.5, 1, 0).

R6 fits for the player gear (Tables.GearMesh is built for R15 parts):
  head      top of the head, scaled evenly by its width (1.198 / 1.161)
  foot      bottom of each leg; the R6 leg's 1x1 footprint matches the R15 foot
  lowerLeg  0.312 up each leg (the R15 foot's height); the shaft's height is
            scaled by BOOT_SHAFT_Y so the boot stops near the R6 knee, as the
            drawn boot does
  waist     0.16 above the torso's bottom, so the gun belt covers the drawn one
  hip       the leg's top front-outer corner, as gear.py's preview
"""
import math
import os
from dataclasses import dataclass

import bmesh
import bpy
from mathutils import Matrix, Vector

import loftkit as lk
import props
import roster as R

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", ".."))
GEAR_GLB = os.path.join(REPO, "art", "gear", "Gear.glb")

HEAD_CENTRE = (0.0, 4.5, 0.0)
HEAD_R = props.CLASSIC_HEAD_R
HEAD_WIDTH = 2 * 0.5989
HEAD_TOP = (HEAD_CENTRE[0], HEAD_CENTRE[1] + HEAD_R, HEAD_CENTRE[2])
SHOULDER_Y, HIP_Y = 3.5, 2.0
PART_CENTRES = {"Head": HEAD_CENTRE, "Torso": (0.0, 3.0, 0.0), "RightArm": (1.5, 3.0, 0.0),
                "LeftArm": (-1.5, 3.0, 0.0), "RightLeg": (0.5, 1.0, 0.0), "LeftLeg": (-0.5, 1.0, 0.0)}

# GearMesh frames (R15 reference sizes) and their R6 fits.
GEAR_REF = {"head": (1.159, 1.182, 1.161), "foot": (1.009, 0.312, 1.001), "lowerLeg": (0.993, 1.301, 0.973),
            "waist": (1.991, 0.401, 1.004)}
GEAR_AT = {  # Tables.GearMesh pieces: frame and box centre in it
    "Hat": ("head", (0, -0.0717, 0)), "HatBand": ("head", (0, -0.325, 0)),
    "BootVamp": ("foot", (0, 0.375, -0.1225)), "BootSole": ("foot", (0, 0.015, -0.1275)),
    "Spur": ("foot", (0, 0.21, 0.5666)), "BootShaft": ("lowerLeg", (0, 0.475, 0.0009)),
    "BootTrim": ("lowerLeg", (0, 0.865, 0.0009)), "GunBelt": ("waist", (0, 0.06, 0)),
    "Buckle": ("waist", (0, 0.06, -0.5815)), "HolsterRight": ("hip", (0.125, -0.435, -0.13)),
    "HolsterLeft": ("hip", (0.125, -0.435, 0.13)),
}
HOLSTER_SIDE = {"HolsterRight": (1, "RightLeg"), "HolsterLeft": (-1, "LeftLeg")}
BOOT_SHAFT_Y = 0.68
FOOT_HEIGHT = 0.312
WAIST_Y = 2.16
HOLSTER_CANT = 22  # Tables.GearMesh holster.cant
HOLSTER_GUN = (0.15, 0.05, 0.0)  # Tables.GearMesh holster.gun

# Where the NPC-only props ride: their frame's origin and the part they move with.
PROP_RIDES = {
    "bowler": (HEAD_TOP, "Head"),
    "flat_hat": (HEAD_TOP, "Head"),
    "straw_hat": (HEAD_TOP, "Head"),
    "eyeshade": (HEAD_TOP, "Head"),
    "sunbonnet": (HEAD_TOP, "Head"),
    "mask": (HEAD_TOP, "Head"),
    "arm_bandana": ((0.0, 0.0, 0.0), "LeftArm"),  # built in the body's own frame
    "bible": ((0.0, 0.0, 0.0), "LeftArm"),
    "shotgun": ((0.0, 0.0, 0.0), "Torso"),
    "conductor_cap": (HEAD_TOP, "Head"),
    "headband": (HEAD_TOP, "Head"),
    "scout_hair": (HEAD_TOP, "Head"),
    "weaver_hair": (HEAD_TOP, "Head"),
    "lariat": ((0.0, 0.0, 0.0), "LeftLeg"),
    "goggles": (HEAD_TOP, "Head"),
    "miner_candle": (HEAD_TOP, "Head"),
    "pickaxe": ((0.0, 0.0, 0.0), "Torso"),
    "hammer": ((-0.6, 1.84, -0.58), "LeftLeg"),  # on the apron's loop over the left thigh
    "towel": ((0.0, 0.0, 0.0), "Torso"),
    "top_hat": (HEAD_TOP, "Head"),
    "weeper": (HEAD_TOP, "Head"),
    "kepi": (HEAD_TOP, "Head"),
    "sombrero": (HEAD_TOP, "Head"),
    "fur_cap": (HEAD_TOP, "Head"),
    "knit_cap": (HEAD_TOP, "Head"),
    "newsboy_cap": (HEAD_TOP, "Head"),
    "doctor_bag": ((0.0, 0.0, 0.0), "LeftArm"),  # the held and slung tools are built in the body's own frame
    "axe": ((0.0, 0.0, 0.0), "Torso"),
    "shovel": ((0.0, 0.0, 0.0), "Torso"),
    "gold_pan": ((0.0, 0.0, 0.0), "LeftArm"),
    "camera": ((0.0, 0.0, 0.0), "RightArm"),
    "news_bag": ((0.0, 0.0, 0.0), "Torso"),
    "ladle": ((0.0, 0.0, 0.0), "RightArm"),
}

TO_B = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0)))  # Roblox <-> Blender axes (its own inverse)
HIP_AXES = Matrix(((0, 0, 1), (0, 1, 0), (-1, 0, 0)))  # columns: hip x, y, z in body space

# How a piece is finished: matte like all the gear, metal for the holstered gun's steel,
# a soft sheen for hair.
MATTE, METAL, SHEEN = "matte", "metal", "sheen"


@dataclass
class Placement:
    """One piece on the R6 body: its unique name, its mesh, where it sits (a Blender
    matrix in the body's frame, rest pose), the body part it moves with, its colour slot
    (roster.GEAR_COLOURS / Npc.colours, or "hair") and its finish."""
    name: str
    mesh: object
    matrix: Matrix
    rider: str
    slot: str
    finish: str = MATTE


def B(p):
    return lk.to_blender(p)


def scale_b(s):
    """A Roblox-axes scale as a Blender matrix."""
    return Matrix.Diagonal((s[0], s[2], s[1], 1.0))


GEAR = {}


def load_gear():
    """The player gear meshes, each re-centred on its box (Roblox centres a MeshPart on its box)."""
    if GEAR:
        return
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=GEAR_GLB)
    for obj in set(bpy.data.objects) - before:
        if obj.type != "MESH":
            continue
        obj.data.transform(obj.matrix_world)
        xs = [v.co for v in obj.data.vertices]
        mid = (Vector((min(v.x for v in xs), min(v.y for v in xs), min(v.z for v in xs))) +
               Vector((max(v.x for v in xs), max(v.y for v in xs), max(v.z for v in xs)))) / 2
        obj.data.transform(Matrix.Translation(-mid))
        obj.data.use_fake_user = True  # outlives the imported object, removed below
        GEAR[obj.name.split(".")[0]] = obj.data
    for obj in set(bpy.data.objects) - before:
        bpy.data.objects.remove(obj)


def hip_matrix(side_sign, leg_centre):
    origin = Vector(leg_centre) + Vector((side_sign * 0.5, 1.0, -0.5))
    cant = Matrix.Rotation(math.radians(-side_sign * HOLSTER_CANT), 3, "X")
    return Matrix.Translation(B(origin)) @ (TO_B @ HIP_AXES @ cant @ TO_B).to_4x4()


def frame_matrix(frame, leg_x=0.5):
    """A gear frame on the R6 body: origin and scale."""
    if frame == "head":
        s = HEAD_WIDTH / GEAR_REF["head"][2]
        return Matrix.Translation(B(HEAD_TOP)) @ scale_b((s, s, s))
    if frame == "foot":
        sx, sz = 1 / GEAR_REF["foot"][0], 1 / GEAR_REF["foot"][2]
        return Matrix.Translation(B((leg_x, 0, 0))) @ scale_b((sx, (sx + sz) / 2, sz))
    if frame == "lowerLeg":
        ref = GEAR_REF["lowerLeg"]
        return Matrix.Translation(B((leg_x, FOOT_HEIGHT, 0))) @ scale_b((1 / ref[0], BOOT_SHAFT_Y, 1 / ref[2]))
    if frame == "waist":
        ref = GEAR_REF["waist"]
        sx, sz = 2 / ref[0], 1 / ref[2]
        return Matrix.Translation(B((0, WAIST_Y, 0))) @ scale_b((sx, (sx + sz) / 2, sz))
    raise ValueError(f"no R6 fit for frame {frame!r}")


# The holstered revolver is a stand-in shaped like the Peacekeeper; in game the gunfighters'
# holsters carry whatever GunProp builds. Grip space, like GunProp: y up the grip, -z toward
# the muzzle.
def _revolver_wood(bm):
    path = [(0, 0.1, 0.02), (0, -0.05, 0.07), (0, -0.2, 0.13), (0, -0.33, 0.17), (0, -0.42, 0.19)]
    props.tube(bm, path, 0.085, lambda t: 0.075 + 0.02 * t)


def _revolver_steel(bm):
    props.box(bm, (0, 0.24, -0.06), (0.17, 0.26, 0.38))           # frame
    props.cylinder(bm, (0, 0.3, -0.27), (0, 0.3, 0.03), 0.135, 12)  # cylinder, faceted like its flutes
    props.cylinder(bm, (0, 0.37, -0.27), (0, 0.37, -1.15), 0.05)    # barrel, inside the holster
    props.box(bm, (0, 0.44, 0.13), (0.05, 0.12, 0.1))              # hammer spur
    props.tube(bm, [(0, 0.12, -0.12), (0, 0.03, -0.1), (0, 0.0, -0.02), (0, 0.04, 0.05), (0, 0.12, 0.06)],
               0.022, lambda t: 0.018, segments=8)                  # trigger guard
    props.box(bm, (0, 0.09, -0.01), (0.03, 0.09, 0.03))            # trigger


def _revolver(side_sign, hm, rider, side):
    """The holstered revolver: built in grip space, moved into the hip frame the way
    Tables.GearMesh holster.gun says, then onto the holster's frame."""
    def gun_to_hip(p):
        gx, gy, gz = HOLSTER_GUN
        return Vector((gx + side_sign * p[0], gy + p[2], -side_sign * p[1]))
    out = []
    for name, build, slot, finish in (("RevolverGrip", _revolver_wood, "gun_wood", MATTE),
                                      ("RevolverSteel", _revolver_steel, "gun_steel", METAL)):
        bm = bmesh.new()
        build(bm)
        for v in bm.verts:
            v.co = B(gun_to_hip(TO_B @ v.co))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        me = bpy.data.meshes.new(name)
        bm.to_mesh(me)
        bm.free()
        out.append(Placement(f"holster.{name}.{side}", me, hm.copy(), rider, slot, finish))
    return out


def _gear_placements(set_name):
    out = []
    for name, slot in R.SETS[set_name].items():
        frame, at = GEAR_AT[name]
        if frame == "hip":
            side_sign, rider = HOLSTER_SIDE[name]
            side = "R" if side_sign > 0 else "L"
            hm = hip_matrix(side_sign, PART_CENTRES[rider])
            out.append(Placement(f"{set_name}.{name}", GEAR[name], hm @ Matrix.Translation(B(at)), rider, slot))
            out += _revolver(side_sign, hm, rider, side)
            continue
        legs = (("RightLeg", 0.5, "R"), ("LeftLeg", -0.5, "L")) if frame in ("foot", "lowerLeg") else ((None, 0.5, ""),)
        for leg, leg_x, side in legs:
            key = f"{set_name}.{name}" + (f".{side}" if side else "")
            out.append(Placement(key, GEAR[name], frame_matrix(frame, leg_x) @ Matrix.Translation(B(at)),
                                 leg or ("Head" if frame == "head" else "Torso"), slot))
    return out


def set_placements(set_name):
    """Every piece of one set (roster.SETS) on the R6 body. Gear sets need load_gear() first."""
    if set_name in props.BUILDERS:
        origin, rider = PROP_RIDES[set_name]
        slots = R.SETS[set_name]
        out = []
        for name, obj in props.build(set_name).items():
            mesh = obj.data
            bpy.data.objects.remove(obj)
            out.append(Placement(f"{set_name}.{name}", mesh, Matrix.Translation(B(origin)), rider, slots[name]))
        return out
    return _gear_placements(set_name)


def cover_sets(sets):
    """The sets an NPC wears that trim its hair (props.HAIR_COVERS), in a fixed order."""
    return tuple(sorted(s for s in sets if s in props.HAIR_COVERS))


def hair_key(style, sets):
    """The name of one hair style as trimmed under what an NPC wears: style/cover+cover, or style/bare."""
    return f"{style}/{'+'.join(cover_sets(sets)) or 'bare'}"


def hair_placement(style, sets):
    """One hair style fitted under whatever `sets` put on the head."""
    obj = props.hair(style, [props.HAIR_COVERS[s] for s in cover_sets(sets)])
    mesh = obj.data
    bpy.data.objects.remove(obj)
    return Placement(f"hair.{hair_key(style, sets)}", mesh, Matrix.Translation(B(HEAD_TOP)), "Head", "hair", SHEEN)


def npc_placements(npc):
    """Every 3D piece one NPC wears, hair last."""
    out = []
    for set_name in npc.sets:
        out += set_placements(set_name)
    if npc.hair:
        out.append(hair_placement(npc.hair.style, npc.sets))
    return out
