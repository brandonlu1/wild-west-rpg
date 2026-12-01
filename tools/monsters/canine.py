"""
Coyotes and wolves (user, 2026-12-01: "redo the wolf models ... make a more
realistic blender model", then "make them fuzzy texture or something. redo
all of it", with a desert monster wolf picture for the Dire Wolf).

Two bodies, each ONE smooth skinned mesh with the same armature (the game
moves the bones by code, Client CanineRenderer) plus rigid pieces that ride
a bone. The game scales and tints a body per kind (Shared/Monsters/Canine).

  wolf  (Coyote and Wolf)  a lean wolf with a fur ruff, cheek tufts, chest
        bib, brush tail and feathered legs
  dire  (Dire Wolf)  a hunched desert monster wolf: shoulders above the
        hips, a huge shaggy mane, a starved tucked waist with ribs showing,
        a long head with a heavy brow, swept-back ears, rows of teeth, big
        claws and a ridge of bone spikes

  Body        lofted anatomy + fur tufts, fused by voxel remesh, smoothed,
              decimated; skinned to the armature by automatic weights
  Fur         one texture for both bodies, painted over the part colour
              (SurfaceAppearance Overlay: alpha 0 shows the kind's coat):
              hair strands running along the body, a darker saddle, a paler
              belly and throat; plus a strand normal map. UVs come from the
              lofts (u along each tube, tiled every UV_STUDS; v around it,
              belly 0, back 0.5), copied onto the fused mesh
  Armature    Hips (root), Spine, Chest, Neck, Head, Tail1-3, per side
              FrontUpper, FrontLower, FrontPaw, HindUpper, HindLower, Hock,
              HindPaw (".R" / ".L"); bone +Y runs head to tail

Measured in Studio (2026-12-01): a skinned .glb arrives as Body (MeshPart)
+ RootPart (holds the Bone tree) + rigid MeshParts; the mesh follows
Bone.Transform, and only while Body and RootPart are one assembly.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/monsters/canine.py -- <out folder> [render] [export] [wolf] [dire]
  export writes <out>/Canine.glb, <out>/DireWolf.glb and
  src/ReplicatedStorage/Shared/Tables/CanineMesh.luau (needs both bodies)
"""

import bpy
import bmesh
import math
import os
import random
import sys
import tempfile
import numpy as np
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else os.path.join(os.getcwd(), "out")
FLAGS = ARGS[1:]
DO_RENDER = "render" in FLAGS
DO_EXPORT = "export" in FLAGS
ONLY = [b for b in ("coyote", "wolf", "dire") if b in FLAGS] or ["coyote", "wolf", "dire"]
os.makedirs(OUT, exist_ok=True)
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TABLE = os.path.join(REPO, "src", "ReplicatedStorage", "Shared", "Tables", "CanineMesh.luau")
FILES = {"coyote": "Coyote.glb", "wolf": "Canine.glb", "dire": "DireWolf.glb"}

UV_STUDS = 2.4  # studs of body length per repeat of the fur texture
TEX = 1024


def to_blender(p):
    return Vector((-p[0], p[2], p[1]))


def to_roblox(v):
    return (-v[0], v[2], v[1])


# ---------------------------------------------------------------- the two bodies (Roblox axes, scale 1, ground y 0, -z ahead)
# Loft stations: (centre, half width, height above, depth below).
# Tufts: (path, t from, t to, angle from, angle to (degrees: 90 top, -90
# bottom, 0 the +x side), count, length lo/hi, base radius lo/hi, out, flow, droop)

WOLF = {
    "joints": {
        "nose": (0, 4.12, -4.6), "muzzle": (0, 4.2, -4.05), "stop": (0, 4.32, -3.6), "skull": (0, 4.4, -3.2),
        "neckTop": (0, 4.3, -2.82), "neckMid": (0, 3.85, -2.3), "withers": (0, 3.4, -1.6), "ribs": (0, 3.38, -0.55),
        "loin": (0, 3.62, 0.6), "croup": (0, 3.68, 1.6), "tailRoot": (0, 3.78, 2.28), "tail1": (0, 3.35, 3.2),
        "tail2": (0, 2.65, 4.0), "tailTip": (0, 1.95, 4.62),
    },
    "side": {
        "shoulder": (0.5, 3.45, -1.5), "elbow": (0.55, 2.1, -1.3), "wrist": (0.55, 0.55, -1.5), "paw": (0.55, 0.18, -1.72),
        "toe": (0.55, 0.11, -1.95), "hip": (0.55, 3.5, 1.7), "knee": (0.6, 2.3, 1.2), "hock": (0.6, 1.05, 2.15),
        "hpaw": (0.6, 0.18, 1.85), "htoe": (0.6, 0.11, 1.62),
    },
    "spine": [
        ((0, 4.12, -4.62), 0.08, 0.06, 0.06),
        ((0, 4.15, -4.48), 0.22, 0.17, 0.16),
        ((0, 4.2, -4.05), 0.29, 0.24, 0.22),
        ((0, 4.32, -3.6), 0.4, 0.33, 0.25),
        ((0, 4.4, -3.2), 0.53, 0.41, 0.34),
        ((0, 4.33, -2.85), 0.56, 0.46, 0.48),
        ((0, 4.05, -2.45), 0.64, 0.56, 0.68),
        ((0, 3.75, -2.0), 0.76, 0.68, 0.92),
        ((0, 3.38, -1.35), 0.7, 0.88, 1.08),
        ((0, 3.38, -0.45), 0.68, 0.84, 0.95),
        ((0, 3.6, 0.6), 0.5, 0.52, 0.45),
        ((0, 3.62, 1.45), 0.62, 0.56, 0.62),
        ((0, 3.6, 2.15), 0.5, 0.45, 0.55),
        ((0, 3.62, 2.5), 0.24, 0.22, 0.24),
    ],
    "tail": [
        ((0, 3.62, 2.35), 0.2, 0.2, 0.2),
        ((0, 3.3, 3.2), 0.36, 0.38, 0.34),
        ((0, 2.7, 3.95), 0.42, 0.42, 0.4),
        ((0, 2.15, 4.45), 0.28, 0.28, 0.26),
        ((0, 1.9, 4.65), 0.06, 0.06, 0.06),
    ],
    "front": [
        ((0.26, 3.72, -1.45), 0.28, 0.4, 0.4),
        ((0.47, 3.25, -1.42), 0.32, 0.36, 0.36),
        ((0.52, 2.9, -1.4), 0.31, 0.33, 0.33),
        ((0.55, 2.1, -1.3), 0.21, 0.21, 0.21),
        ((0.55, 1.2, -1.42), 0.17, 0.17, 0.17),
        ((0.55, 0.55, -1.5), 0.135, 0.135, 0.135),
        ((0.55, 0.2, -1.66), 0.18, 0.11, 0.1),
        ((0.55, 0.13, -1.95), 0.15, 0.08, 0.06),
    ],
    "hind": [
        ((0.26, 3.68, 1.75), 0.32, 0.45, 0.45),
        ((0.5, 3.25, 1.62), 0.4, 0.42, 0.42),
        ((0.58, 2.9, 1.5), 0.36, 0.36, 0.36),
        ((0.6, 2.3, 1.22), 0.22, 0.22, 0.22),
        ((0.6, 1.65, 1.7), 0.17, 0.17, 0.17),
        ((0.6, 1.05, 2.15), 0.145, 0.145, 0.145),
        ((0.6, 0.5, 2.0), 0.135, 0.135, 0.135),
        ((0.6, 0.2, 1.82), 0.18, 0.11, 0.1),
        ((0.6, 0.13, 1.58), 0.15, 0.08, 0.06),
    ],
    "ear": [
        ((0.28, 4.62, -3.0), 0.18, 0.1, 0.1),
        ((0.31, 4.95, -2.94), 0.12, 0.07, 0.07),
        ((0.34, 5.3, -2.88), 0.02, 0.02, 0.02),
    ],
    "extra": [],
    "tufts": [
        # the ruff: around the neck, sweeping back
        ("spine", 5.0, 7.9, -40, 220, 150, (0.34, 0.58), (0.1, 0.14), 0.7, 0.9, 0.15),
        # cheeks
        ("spine", 4.1, 5.0, -40, 15, 18, (0.2, 0.3), (0.07, 0.1), 0.9, 0.8, 0.1),
        ("spine", 4.1, 5.0, 165, 220, 18, (0.2, 0.3), (0.07, 0.1), 0.9, 0.8, 0.1),
        # chest bib, hanging down
        ("spine", 6.6, 8.4, -135, -45, 34, (0.25, 0.4), (0.08, 0.12), 0.8, 0.3, 0.7),
        # the back and flanks: short
        ("spine", 7.8, 11.8, 25, 155, 70, (0.14, 0.24), (0.07, 0.1), 0.6, 1.0, 0.1),
        # belly fringe
        ("spine", 8.4, 10.3, -125, -55, 26, (0.18, 0.3), (0.07, 0.1), 0.7, 0.6, 0.6),
        # the brush tail
        ("tail", 0.6, 3.6, -180, 180, 80, (0.2, 0.36), (0.08, 0.12), 0.8, 0.9, 0.15),
        # feathering behind the forearms and at the hocks
        ("front", 2.2, 4.2, -125, -55, 12, (0.14, 0.22), (0.06, 0.08), 0.8, 0.9, 0.2),
        ("hind", 4.2, 5.6, -125, -55, 8, (0.14, 0.2), (0.06, 0.08), 0.8, 0.9, 0.2),
        ("hind", 0.6, 2.4, 30, 150, 14, (0.16, 0.26), (0.07, 0.1), 0.7, 0.9, 0.2),
    ],
    "hinge": (0, 4.14, -3.0),
    "triangles": 14000,
}

DIRE = {
    "joints": {
        "nose": (0, 3.97, -5.0), "muzzle": (0, 4.06, -4.4), "stop": (0, 4.25, -3.85), "skull": (0, 4.42, -3.4),
        "neckTop": (0, 4.38, -3.0), "neckMid": (0, 4.2, -2.4), "withers": (0, 3.95, -1.6), "ribs": (0, 3.6, -0.4),
        "loin": (0, 3.55, 0.6), "croup": (0, 3.5, 1.45), "tailRoot": (0, 3.55, 2.25), "tail1": (0, 3.05, 3.1),
        "tail2": (0, 2.35, 3.8), "tailTip": (0, 1.65, 4.35),
    },
    "side": {
        "shoulder": (0.55, 3.7, -1.4), "elbow": (0.6, 2.2, -1.2), "wrist": (0.6, 0.6, -1.45), "paw": (0.62, 0.22, -1.65),
        "toe": (0.62, 0.14, -1.98), "hip": (0.55, 3.4, 1.6), "knee": (0.64, 2.25, 1.05), "hock": (0.64, 1.05, 2.0),
        "hpaw": (0.64, 0.22, 1.72), "htoe": (0.64, 0.14, 1.45),
    },
    "spine": [
        ((0, 3.97, -5.05), 0.09, 0.07, 0.07),
        ((0, 4.0, -4.9), 0.2, 0.17, 0.16),
        ((0, 4.08, -4.35), 0.27, 0.22, 0.22),
        ((0, 4.25, -3.85), 0.38, 0.33, 0.26),
        ((0, 4.42, -3.4), 0.52, 0.42, 0.36),
        ((0, 4.38, -3.0), 0.55, 0.46, 0.5),
        ((0, 4.2, -2.5), 0.66, 0.6, 0.75),
        ((0, 4.0, -1.9), 0.85, 0.8, 1.05),
        ((0, 3.65, -1.2), 0.78, 0.95, 1.2),
        ((0, 3.55, -0.35), 0.7, 0.8, 0.95),
        ((0, 3.55, 0.6), 0.44, 0.48, 0.32),
        ((0, 3.5, 1.4), 0.58, 0.55, 0.55),
        ((0, 3.45, 2.05), 0.46, 0.42, 0.5),
        ((0, 3.5, 2.4), 0.2, 0.2, 0.22),
    ],
    "tail": [
        ((0, 3.55, 2.15), 0.2, 0.2, 0.2),
        ((0, 3.15, 3.0), 0.3, 0.32, 0.3),
        ((0, 2.45, 3.75), 0.33, 0.33, 0.31),
        ((0, 1.95, 4.2), 0.22, 0.22, 0.2),
        ((0, 1.62, 4.38), 0.05, 0.05, 0.05),
    ],
    "front": [
        ((0.28, 3.92, -1.4), 0.34, 0.45, 0.45),
        ((0.52, 3.4, -1.35), 0.38, 0.4, 0.4),
        ((0.57, 3.0, -1.3), 0.32, 0.34, 0.34),
        ((0.6, 2.2, -1.2), 0.21, 0.21, 0.21),
        ((0.6, 1.3, -1.35), 0.16, 0.16, 0.16),
        ((0.6, 0.6, -1.45), 0.13, 0.13, 0.13),
        ((0.62, 0.22, -1.65), 0.21, 0.12, 0.11),
        ((0.62, 0.14, -1.98), 0.18, 0.09, 0.07),
    ],
    "hind": [
        ((0.28, 3.56, 1.6), 0.36, 0.48, 0.48),
        ((0.52, 3.15, 1.5), 0.42, 0.42, 0.42),
        ((0.6, 2.85, 1.35), 0.36, 0.36, 0.36),
        ((0.64, 2.25, 1.05), 0.2, 0.2, 0.2),
        ((0.64, 1.65, 1.55), 0.15, 0.15, 0.15),
        ((0.64, 1.05, 2.0), 0.13, 0.13, 0.13),
        ((0.64, 0.5, 1.88), 0.12, 0.12, 0.12),
        ((0.64, 0.22, 1.72), 0.2, 0.12, 0.11),
        ((0.64, 0.14, 1.45), 0.17, 0.09, 0.07),
    ],
    "ear": [
        ((0.3, 4.7, -3.15), 0.2, 0.1, 0.1),
        ((0.38, 4.98, -2.86), 0.13, 0.07, 0.07),
        ((0.46, 5.2, -2.42), 0.02, 0.02, 0.02),
    ],
    # heavy brows over the eyes
    "extra": [
        [((0.18, 4.6, -3.85), 0.1, 0.05, 0.05), ((0.3, 4.64, -3.6), 0.13, 0.07, 0.06), ((0.4, 4.6, -3.35), 0.08, 0.05, 0.05)],
        [((-0.18, 4.6, -3.85), 0.1, 0.05, 0.05), ((-0.3, 4.64, -3.6), 0.13, 0.07, 0.06), ((-0.4, 4.6, -3.35), 0.08, 0.05, 0.05)],
    ],
    "ribs": [-1.0, -0.72, -0.44, -0.16, 0.12],
    "tufts": [
        # the mane: long and shaggy, neck and shoulders
        ("spine", 5.0, 8.4, -50, 230, 190, (0.45, 0.85), (0.11, 0.16), 0.75, 0.85, 0.2),
        # cheeks and jowls
        ("spine", 4.0, 5.2, -60, 20, 24, (0.25, 0.42), (0.08, 0.11), 0.9, 0.8, 0.25),
        ("spine", 4.0, 5.2, 160, 240, 24, (0.25, 0.42), (0.08, 0.11), 0.9, 0.8, 0.25),
        # a shaggy ridge down the back
        ("spine", 8.2, 12.2, 55, 125, 60, (0.25, 0.45), (0.08, 0.12), 0.7, 0.9, 0.05),
        # a ragged fringe under the chest
        ("spine", 7.4, 9.4, -135, -45, 40, (0.3, 0.55), (0.09, 0.13), 0.7, 0.35, 0.8),
        # haunches
        ("hind", 0.5, 2.5, 20, 160, 26, (0.2, 0.34), (0.08, 0.11), 0.7, 0.9, 0.2),
        # the ragged tail
        ("tail", 0.5, 3.7, -180, 180, 70, (0.22, 0.45), (0.08, 0.12), 0.8, 0.9, 0.25),
        # elbows, forearms, hocks
        ("front", 1.8, 4.4, -130, -50, 22, (0.2, 0.34), (0.07, 0.1), 0.8, 0.85, 0.3),
        ("hind", 4.2, 5.8, -130, -50, 12, (0.18, 0.28), (0.07, 0.09), 0.8, 0.9, 0.2),
    ],
    "hinge": (0, 3.98, -3.15),
    "triangles": 18000,
}

COYOTE = {
    "joints": {
        "nose": (0, 4.0, -4.75), "muzzle": (0, 4.08, -4.2), "stop": (0, 4.25, -3.7), "skull": (0, 4.38, -3.3),
        "neckTop": (0, 4.25, -2.92), "neckMid": (0, 3.85, -2.35), "withers": (0, 3.45, -1.6), "ribs": (0, 3.4, -0.55),
        "loin": (0, 3.6, 0.6), "croup": (0, 3.62, 1.5), "tailRoot": (0, 3.6, 2.25), "tail1": (0, 2.95, 2.95),
        "tail2": (0, 2.15, 3.5), "tailTip": (0, 1.4, 3.85),
    },
    "side": {
        "shoulder": (0.42, 3.42, -1.5), "elbow": (0.46, 2.1, -1.32), "wrist": (0.46, 0.55, -1.5), "paw": (0.46, 0.16, -1.68),
        "toe": (0.46, 0.1, -1.9), "hip": (0.46, 3.45, 1.6), "knee": (0.5, 2.3, 1.15), "hock": (0.5, 1.05, 2.05),
        "hpaw": (0.5, 0.16, 1.8), "htoe": (0.5, 0.1, 1.58),
    },
    "spine": [
        ((0, 4.0, -4.78), 0.06, 0.05, 0.05),
        ((0, 4.03, -4.62), 0.14, 0.11, 0.1),
        ((0, 4.1, -4.15), 0.19, 0.16, 0.15),
        ((0, 4.22, -3.7), 0.29, 0.25, 0.19),
        ((0, 4.35, -3.3), 0.42, 0.33, 0.29),
        ((0, 4.28, -2.95), 0.42, 0.37, 0.39),
        ((0, 3.98, -2.45), 0.45, 0.43, 0.53),
        ((0, 3.7, -2.0), 0.53, 0.5, 0.72),
        ((0, 3.4, -1.35), 0.55, 0.7, 0.92),
        ((0, 3.4, -0.45), 0.53, 0.66, 0.8),
        ((0, 3.58, 0.6), 0.37, 0.41, 0.33),
        ((0, 3.6, 1.4), 0.49, 0.47, 0.5),
        ((0, 3.56, 2.05), 0.4, 0.37, 0.44),
        ((0, 3.58, 2.4), 0.18, 0.17, 0.18),
    ],
    "tail": [
        ((0, 3.58, 2.3), 0.17, 0.17, 0.17),
        ((0, 3.05, 2.9), 0.32, 0.32, 0.3),
        ((0, 2.3, 3.42), 0.37, 0.37, 0.35),
        ((0, 1.65, 3.78), 0.25, 0.25, 0.23),
        ((0, 1.36, 3.9), 0.05, 0.05, 0.05),
    ],
    "front": [
        ((0.22, 3.65, -1.45), 0.22, 0.34, 0.34),
        ((0.4, 3.2, -1.42), 0.26, 0.3, 0.3),
        ((0.44, 2.85, -1.4), 0.22, 0.24, 0.24),
        ((0.46, 2.1, -1.32), 0.15, 0.15, 0.15),
        ((0.46, 1.2, -1.42), 0.11, 0.11, 0.11),
        ((0.46, 0.55, -1.5), 0.09, 0.09, 0.09),
        ((0.46, 0.18, -1.63), 0.14, 0.09, 0.08),
        ((0.46, 0.11, -1.88), 0.12, 0.07, 0.05),
    ],
    "hind": [
        ((0.22, 3.6, 1.6), 0.26, 0.4, 0.4),
        ((0.42, 3.2, 1.52), 0.34, 0.38, 0.38),
        ((0.48, 2.85, 1.42), 0.3, 0.3, 0.3),
        ((0.5, 2.3, 1.15), 0.16, 0.16, 0.16),
        ((0.5, 1.65, 1.6), 0.11, 0.11, 0.11),
        ((0.5, 1.05, 2.05), 0.1, 0.1, 0.1),
        ((0.5, 0.5, 1.93), 0.09, 0.09, 0.09),
        ((0.5, 0.18, 1.77), 0.14, 0.09, 0.08),
        ((0.5, 0.11, 1.55), 0.12, 0.07, 0.05),
    ],
    # tall, wide ears
    "ear": [
        ((0.23, 4.55, -3.05), 0.23, 0.1, 0.1),
        ((0.3, 5.02, -2.98), 0.17, 0.07, 0.07),
        ((0.37, 5.55, -2.9), 0.02, 0.02, 0.02),
    ],
    "extra": [],
    "tufts": [
        # a scruffy collar
        ("spine", 5.3, 7.6, -40, 220, 70, (0.2, 0.34), (0.07, 0.1), 0.75, 0.9, 0.2),
        # cheek tufts
        ("spine", 4.0, 5.0, -45, 15, 14, (0.18, 0.28), (0.06, 0.09), 0.9, 0.8, 0.15),
        ("spine", 4.0, 5.0, 165, 225, 14, (0.18, 0.28), (0.06, 0.09), 0.9, 0.8, 0.15),
        # scruff along the back
        ("spine", 7.8, 12.0, 40, 140, 60, (0.12, 0.22), (0.06, 0.09), 0.6, 1.0, 0.1),
        # a ragged belly
        ("spine", 8.4, 10.3, -125, -55, 22, (0.15, 0.26), (0.06, 0.09), 0.7, 0.6, 0.6),
        # the low brush tail
        ("tail", 0.6, 3.7, -180, 180, 80, (0.2, 0.34), (0.07, 0.11), 0.8, 0.9, 0.2),
        # haunches
        ("hind", 0.6, 2.4, 30, 150, 12, (0.14, 0.22), (0.06, 0.08), 0.7, 0.9, 0.2),
    ],
    "hinge": (0, 4.02, -3.05),
    "triangles": 12000,
}


BODIES = {"coyote": COYOTE, "wolf": WOLF, "dire": DIRE}


def joints_of(body):
    j = {k: v for k, v in body["joints"].items()}
    for name, p in body["side"].items():
        j[name + ".R"] = p
        j[name + ".L"] = (-p[0], p[1], p[2])
    ear = body["ear"]
    j["earBase.R"], j["earTip.R"] = ear[0][0], ear[-1][0]
    j["earBase.L"] = (-ear[0][0][0], ear[0][0][1], ear[0][0][2])
    j["earTip.L"] = (-ear[-1][0][0], ear[-1][0][1], ear[-1][0][2])
    return j


BONES = [
    ("Hips", "croup", "loin", None),
    ("Spine", "loin", "ribs", "Hips"),
    ("Chest", "ribs", "withers", "Spine"),
    ("Neck", "withers", "neckTop", "Chest"),
    ("Head", "neckTop", "nose", "Neck"),
    ("Tail1", "tailRoot", "tail1", "Hips"),
    ("Tail2", "tail1", "tail2", "Tail1"),
    ("Tail3", "tail2", "tailTip", "Tail2"),
]
for _s in (".R", ".L"):
    BONES += [
        ("FrontUpper" + _s, "shoulder" + _s, "elbow" + _s, "Chest"),
        ("FrontLower" + _s, "elbow" + _s, "wrist" + _s, "FrontUpper" + _s),
        ("FrontPaw" + _s, "wrist" + _s, "toe" + _s, "FrontLower" + _s),
        ("HindUpper" + _s, "hip" + _s, "knee" + _s, "Hips"),
        ("HindLower" + _s, "knee" + _s, "hock" + _s, "HindUpper" + _s),
        ("Hock" + _s, "hock" + _s, "hpaw" + _s, "HindLower" + _s),
        ("HindPaw" + _s, "hpaw" + _s, "htoe" + _s, "Hock" + _s),
    ]


def mirror(stations):
    return [((-c[0], c[1], c[2]), rx, top, bot) for c, rx, top, bot in stations]


# ---------------------------------------------------------------- loft geometry
def station(stations, t):
    t = max(0.0, min(len(stations) - 1.0, t))
    i = min(int(t), len(stations) - 2)
    f = t - i
    (ca, ra, ta, ba), (cb, rb, tb, bb) = stations[i], stations[i + 1]
    c = Vector(ca).lerp(Vector(cb), f)
    return c, ra + (rb - ra) * f, ta + (tb - ta) * f, ba + (bb - ba) * f


FRAMES = {}
FRAME_STEP = 0.02


def tangent(stations, t):
    a = station(stations, t - 0.08)[0]
    b = station(stations, t + 0.08)[0]
    return (b - a).normalized()


def frame(stations, t):
    """The cross-section's axes at t: parallel-transported along the path from
    its start, so they never flip (a flip pinches the tube to nothing)."""
    key = tuple(stations)
    table = FRAMES.get(key)
    if table is None:
        table = []
        tan = tangent(stations, 0)
        hint = Vector((0, 1, 0)) if abs(tan.y) < 0.8 else Vector((0, 0, -1))
        side = hint.cross(tan).normalized()
        if abs(tan.y) < 0.8 and tan.cross(side).y < 0:
            side = -side
        steps = int((len(stations) - 1) / FRAME_STEP) + 1
        for k in range(steps + 1):
            tan = tangent(stations, k * FRAME_STEP)
            side = (side - tan * side.dot(tan)).normalized()
            table.append((tan, side, tan.cross(side).normalized()))
        FRAMES[key] = table
    k = max(0, min(len(table) - 1, round(t / FRAME_STEP)))
    return table[k]


def surface(stations, t, theta):
    """Point, outward normal and the path's direction at (t, angle)."""
    c, rx, top, bot = station(stations, t)
    tan, side, up = frame(stations, t)
    ct, st = math.cos(theta), math.sin(theta)
    h = top if st > 0 else bot
    p = c + side * (rx * ct) + up * (h * st)
    n = (side * (ct / max(rx, 1e-3)) + up * (st / max(h, 1e-3))).normalized()
    return p, n, tan


def loft_uv(bm, uv, stations, n=24, rings_per_station=1):
    """A closed tube through `stations`, with UVs: u = studs along / UV_STUDS,
    v around (belly 0, back 0.5)."""
    count = (len(stations) - 1) * rings_per_station + 1
    ts = [k / rings_per_station for k in range(count)]
    us, walked, last = [], 0.0, None
    for t in ts:
        c = station(stations, t)[0]
        if last is not None:
            walked += (c - last).length
        us.append(walked / UV_STUDS)
        last = c
    rings = []
    for t in ts:
        rings.append([bm.verts.new(to_blender(surface(stations, t, -math.pi / 2 + 2 * math.pi * k / n)[0])) for k in range(n)])
    for i in range(count - 1):
        ra, rb = rings[i], rings[i + 1]
        for k in range(n):
            f = bm.faces.new((ra[k], ra[(k + 1) % n], rb[(k + 1) % n], rb[k]))
            v0, v1 = k / n, (k + 1) / n
            for loop, co in zip(f.loops, ((us[i], v0), (us[i], v1), (us[i + 1], v1), (us[i + 1], v0))):
                loop[uv].uv = co
    for ring, t, u in ((rings[0], ts[0], us[0]), (rings[-1], ts[-1], us[-1])):
        cap = bm.verts.new(to_blender(station(stations, t)[0]))
        for k in range(n):
            f = bm.faces.new((ring[k], ring[(k + 1) % n], cap))
            for loop, co in zip(f.loops, ((u, k / n), (u, (k + 1) / n), (u, 0.5))):
                loop[uv].uv = co


def t_at_z(stations, z):
    best, best_d = 0.0, 1e9
    for k in range(int((len(stations) - 1) * 50) + 1):
        t = k / 50
        d = abs(station(stations, t)[0].z - z)
        if d < best_d:
            best, best_d = t, d
    return best


def cone(bm, base, direction, length, radius, samples=4, n=6, bend=(0, 0, 0)):
    d = Vector(direction).normalized()
    ref = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
    u = d.cross(ref).normalized()
    w = d.cross(u).normalized()
    rings = []
    for s in range(samples + 1):
        t = s / samples
        centre = Vector(base) + d * length * t + Vector(bend) * t * t
        r = radius * (1 - t) ** 0.85 + 0.004
        rings.append([bm.verts.new(to_blender(centre + (u * math.cos(2 * math.pi * k / n) + w * math.sin(2 * math.pi * k / n)) * r)) for k in range(n)])
    for ra, rb in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((ra[k], ra[(k + 1) % n], rb[(k + 1) % n], rb[k]))
    cap = bm.verts.new(to_blender(Vector(base) - d * radius * 0.3))
    for k in range(n):
        bm.faces.new((rings[0][k], rings[0][(k + 1) % n], cap))


# ---------------------------------------------------------------- the fur texture
def blur(a, r):
    out = a.copy()
    for _ in range(r):
        out = (out + np.roll(out, 1, 0) + np.roll(out, -1, 0) + np.roll(out, 1, 1) + np.roll(out, -1, 1)) / 5
    return out


def fur_images():
    rng = np.random.default_rng(11)
    H = W = TEX
    tone = np.zeros((H, W), np.float32)  # + lighter, - darker
    height = np.zeros((H, W), np.float32)
    count = 16000
    x0 = rng.uniform(0, W, count)
    y0 = rng.uniform(0, H, count)
    length = rng.uniform(22, 80, count)
    angle = rng.normal(0, 0.16, count)
    sign = np.where(rng.uniform(0, 1, count) < 0.62, -1.0, 1.0)
    power = rng.uniform(0.5, 1.0, count)
    steps = np.linspace(0, 1, 40)
    xs = (x0[:, None] + np.cos(angle)[:, None] * length[:, None] * steps[None, :])
    ys = (y0[:, None] + np.sin(angle)[:, None] * length[:, None] * steps[None, :])
    w = (1 - steps[None, :]) ** 0.6 * power[:, None]
    xi = np.mod(np.round(xs).astype(np.int64), W)
    yi = np.mod(np.round(ys).astype(np.int64), H)
    np.add.at(tone, (yi.ravel(), xi.ravel()), (w * sign[:, None]).ravel())
    np.add.at(height, (yi.ravel(), xi.ravel()), w.ravel())
    yi2 = np.mod(yi + 1, H)
    np.add.at(tone, (yi2.ravel(), xi.ravel()), (0.5 * w * sign[:, None]).ravel())
    np.add.at(height, (yi2.ravel(), xi.ravel()), (0.5 * w).ravel())
    tone = blur(tone, 1)
    height = blur(height, 2)

    v = (np.arange(H) + 0.5) / H
    saddle = np.exp(-((v - 0.5) / 0.17) ** 2)[:, None] * np.ones((1, W))
    belly = np.exp(-(np.minimum(v, 1 - v) / 0.15) ** 2)[:, None] * np.ones((1, W))
    rgb = np.zeros((H, W, 3), np.float32)
    alpha = np.zeros((H, W), np.float32)

    def over(colour, a):
        nonlocal rgb, alpha
        a = np.clip(a, 0, 1)
        out_a = a + alpha * (1 - a)
        safe = np.maximum(out_a, 1e-6)
        rgb = (np.asarray(colour, np.float32)[None, None, :] * a[..., None] + rgb * (alpha * (1 - a))[..., None]) / safe[..., None]
        alpha = out_a

    over((1, 0.97, 0.92), belly * 0.5)
    over((0.05, 0.04, 0.03), saddle * 0.42)
    over((0.03, 0.02, 0.02), np.clip(-tone, 0, None) * 0.55)
    over((1, 0.98, 0.94), np.clip(tone, 0, None) * 0.5)

    gy, gx = np.gradient(height)
    strength = 2.2
    nrm = np.dstack((-gx * strength, -gy * strength, np.ones_like(height)))
    nrm /= np.linalg.norm(nrm, axis=2, keepdims=True)

    def image(name, pixels, colour):
        img = bpy.data.images.new(name, W, H, alpha=True)
        if not colour:
            img.colorspace_settings.name = "Non-Color"
        img.pixels.foreach_set(pixels.astype(np.float32).ravel())
        img.filepath_raw = os.path.join(tempfile.gettempdir(), name + ".png")
        img.file_format = "PNG"
        img.save()
        return img

    colour = image("FurColor", np.dstack((rgb, alpha)), True)
    normal = image("FurNormal", np.dstack(((nrm + 1) / 2, np.ones_like(height))), False)
    return colour, normal


# ---------------------------------------------------------------- scene
def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.resolution_x, scene.render.resolution_y = 1280, 720
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.new("Sky")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.62, 0.72, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.8
    scene.world = world
    return scene


def activate(scene, obj):
    for o in scene.objects:
        o.select_set(False)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def apply(scene, obj, mod):
    activate(scene, obj)
    bpy.ops.object.modifier_apply(modifier=mod.name)


def fur_material(colour, normal):
    m = bpy.data.materials.new("Fur")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tc = nt.nodes.new("ShaderNodeTexImage")
    tc.image = colour
    tn = nt.nodes.new("ShaderNodeTexImage")
    tn.image = normal
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    nt.links.new(tc.outputs["Color"], bsdf.inputs["Base Color"])
    # Alpha stays in the image only: an opaque glTF material imports as
    # SurfaceAppearance AlphaMode Overlay (alpha blends over the part colour);
    # a linked Alpha imports as Transparency (see-through). Measured 2026-12-01.
    bsdf.inputs["Roughness"].default_value = 0.95
    return m


def preview_material(m, coat):
    """For renders only: the texture over the coat colour, as Roblox's Overlay shows it."""
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tc = [n for n in nt.nodes if n.type == "TEX_IMAGE" and n.image.name.startswith("FurColor")][0]
    for link in list(bsdf.inputs["Alpha"].links) + list(bsdf.inputs["Base Color"].links):
        nt.links.remove(link)
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.inputs["A"].default_value = (*coat, 1)
    nt.links.new(tc.outputs["Alpha"], mix.inputs["Factor"])
    nt.links.new(tc.outputs["Color"], mix.inputs["B"])
    nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])


def build_body(scene, spec, fur):
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    paths = {"spine": spec["spine"], "tail": spec["tail"], "front": spec["front"], "hind": spec["hind"]}
    loft_uv(bm, uv, spec["spine"], n=32, rings_per_station=3)
    loft_uv(bm, uv, spec["tail"], n=20, rings_per_station=3)
    for side in (1, -1):
        for key in ("front", "hind", "ear"):
            stations = spec[key] if side == 1 else mirror(spec[key])
            loft_uv(bm, uv, stations, n=18 if key != "ear" else 10, rings_per_station=3)
    for stations in spec["extra"]:
        loft_uv(bm, uv, stations, n=12, rings_per_station=2)
    # Ribs showing through the flanks (the Dire Wolf).
    for z in spec.get("ribs", []):
        t = t_at_z(spec["spine"], z)
        for sgn in (1, -1):
            pts = []
            for k in range(7):
                theta = math.radians(55 - 110 * k / 6)
                theta = theta if sgn == 1 else math.pi - theta
                p, n, _ = surface(spec["spine"], t, theta)
                pts.append(((p + n * 0.01).x, (p + n * 0.01).y, (p + n * 0.01).z))
            loft_uv(bm, uv, [(q, 0.045, 0.045, 0.045) for q in pts], n=8)
    mesh = bpy.data.meshes.new("Source")
    bm.to_mesh(mesh)
    bm.free()
    source = bpy.data.objects.new("Source", mesh)
    scene.collection.objects.link(source)
    source.hide_render = True

    body_mesh = mesh.copy()
    body_mesh.name = "Body"  # the glTF importer names the MeshPart after the mesh
    body = bpy.data.objects.new("Body", body_mesh)
    scene.collection.objects.link(body)
    m = body.modifiers.new("Fuse", "REMESH")
    m.mode, m.voxel_size = "VOXEL", 0.04
    apply(scene, body, m)
    m = body.modifiers.new("Smooth", "SMOOTH")
    m.factor, m.iterations = 0.6, 6
    apply(scene, body, m)

    # Fur tufts, then fuse again (a finer grid keeps their points).
    rnd = random.Random(5)
    bm = bmesh.new()
    bm.from_mesh(body.data)
    for path, t0, t1, a0, a1, count, (l0, l1), (r0, r1), out, flow, droop in spec["tufts"]:
        sides = (1, -1) if path in ("front", "hind") else (1,)
        for sgn in sides:
            stations = paths[path] if sgn == 1 else mirror(paths[path])
            for _ in range(count // len(sides)):
                t = rnd.uniform(t0, t1)
                theta = math.radians(rnd.uniform(a0, a1))
                if sgn == -1:
                    theta = math.pi - theta
                p, n, tan = surface(stations, t, theta)
                d = n * out + tan * flow + Vector((0, -1, 0)) * droop
                d += Vector((rnd.uniform(-0.15, 0.15), rnd.uniform(-0.1, 0.1), rnd.uniform(-0.15, 0.15)))
                length = rnd.uniform(l0, l1)
                cone(bm, p - n * 0.05, d, length, rnd.uniform(r0, r1), bend=tuple(Vector((0, -1, 0)) * length * 0.25 * droop))
    bm.to_mesh(body.data)
    bm.free()
    m = body.modifiers.new("Fuse2", "REMESH")
    m.mode, m.voxel_size = "VOXEL", 0.032
    apply(scene, body, m)
    m = body.modifiers.new("Settle", "SMOOTH")
    m.factor, m.iterations = 0.5, 2
    apply(scene, body, m)

    # UVs from the lofts.
    body.data.uv_layers.new(name="UVMap")
    m = body.modifiers.new("UVs", "DATA_TRANSFER")
    m.object = source
    m.use_loop_data = True
    m.data_types_loops = {"UV"}
    m.loop_mapping = "POLYINTERP_NEAREST"
    apply(scene, body, m)

    tris = sum(len(p.vertices) - 2 for p in body.data.polygons)
    m = body.modifiers.new("Thin", "DECIMATE")
    m.ratio = min(1.0, spec["triangles"] / max(tris, 1))
    apply(scene, body, m)
    for poly in body.data.polygons:
        poly.use_smooth = True
    body.data.materials.append(fur)
    bpy.data.objects.remove(source)
    return body


def build_rig(scene, body, joints):
    arm = bpy.data.armatures.new("Rig")
    rig = bpy.data.objects.new("Rig", arm)
    scene.collection.objects.link(rig)
    activate(scene, rig)
    bpy.ops.object.mode_set(mode="EDIT")
    made = {}
    for name, a, b, parent in BONES:
        bone = arm.edit_bones.new(name)
        bone.head = to_blender(joints[a])
        bone.tail = to_blender(joints[b])
        if parent:
            bone.parent = made[parent]
        made[name] = bone
    bpy.ops.object.mode_set(mode="OBJECT")
    for o in scene.objects:
        o.select_set(False)
    body.select_set(True)
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    # Blender's bone heat fails on the fused, tufted body (every vertex left
    # unweighted, so the glb had no skin; 2026-12-01): weigh by distance.
    bpy.ops.object.parent_set(type="ARMATURE_NAME")
    weigh(body, rig)
    return rig


# How thick the body is around each bone (studs, scale 1): a vertex's
# distance to a bone is measured in these, so thick bones reach further.
BONE_REACH = {
    "Hips": 0.75, "Spine": 0.7, "Chest": 0.95, "Neck": 0.65, "Head": 0.45,
    "Tail1": 0.35, "Tail2": 0.4, "Tail3": 0.3,
    "FrontUpper": 0.38, "FrontLower": 0.18, "FrontPaw": 0.18,
    "HindUpper": 0.45, "HindLower": 0.22, "Hock": 0.15, "HindPaw": 0.17,
}


def weigh(body, rig):
    co = np.array([v.co[:] for v in body.data.vertices])
    names = [b.name for b in rig.data.bones]
    weights = np.zeros((len(co), len(names)))
    for i, bone in enumerate(rig.data.bones):
        a = np.array(bone.head_local[:])
        b = np.array(bone.tail_local[:])
        ab = b - a
        t = np.clip(((co - a) @ ab) / max(ab @ ab, 1e-9), 0, 1)
        d = np.linalg.norm(co - (a + t[:, None] * ab), axis=1)
        reach = BONE_REACH[bone.name.split(".")[0]]
        weights[:, i] = 1 / ((d / reach) ** 4 + 1e-6)
    keep = np.argsort(-weights, axis=1)[:, :4]
    groups = {name: body.vertex_groups.get(name) or body.vertex_groups.new(name=name) for name in names}
    for v in range(len(co)):
        chosen = keep[v]
        w = weights[v, chosen]
        w = w / w.sum()
        for i, wi in zip(chosen, w):
            if wi > 0.01:
                groups[names[i]].add([v], float(wi), "REPLACE")


# ---------------------------------------------------------------- rigid pieces (built in place, Roblox axes)
def ring_loft(bm, rings_def, n=16):
    rings = []
    for centre, rx, ry in rings_def:
        c = Vector(centre)
        rings.append([bm.verts.new(to_blender(c + Vector((rx * math.cos(2 * math.pi * k / n), ry * math.sin(2 * math.pi * k / n), 0)))) for k in range(n)])
    for a, b in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    for ring, (centre, _, _) in ((rings[0], rings_def[0]), (rings[-1], rings_def[-1])):
        cap = bm.verts.new(to_blender(Vector(centre)))
        for k in range(n):
            bm.faces.new((ring[k], ring[(k + 1) % n], cap))


def ball(bm, centre, r, segs=10):
    m = bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=max(6, segs // 2), radius=r)
    bmesh.ops.translate(bm, verts=m["verts"], vec=to_blender(centre))


def tooth_row(bm, x0, x1, y, z0, z1, count, up, length, radius):
    for k in range(count):
        f = k / max(count - 1, 1)
        for sgn in (1, -1):
            cone(bm, (sgn * (x0 + (x1 - x0) * f), y, z0 + (z1 - z0) * f), (0, up, -0.1), length * (0.8 + 0.4 * (k % 2)), radius, samples=3, n=5)


def wolf_rigid():
    def jaw(bm):
        ring_loft(bm, [((0, 4.12, -3.05), 0.37, 0.17), ((0, 4.02, -3.55), 0.33, 0.15), ((0, 3.97, -4.05), 0.24, 0.12), ((0, 3.98, -4.45), 0.1, 0.07)])

    def lower_teeth(bm):
        tooth_row(bm, 0.22, 0.1, 4.05, -3.5, -4.3, 5, 1, 0.12, 0.035)
        for sgn in (-1, 1):
            cone(bm, (sgn * 0.14, 4.03, -4.36), (0, 1, -0.1), 0.24, 0.055)

    def teeth(bm):
        # a snarl: the upper row and long canines
        tooth_row(bm, 0.25, 0.13, 4.13, -3.5, -4.3, 5, -1, 0.13, 0.04)
        for sgn in (-1, 1):
            cone(bm, (sgn * 0.17, 4.13, -4.36), (0, -1, -0.12), 0.36, 0.065, bend=(0, 0, 0.06))

    def eyes(bm):
        for sgn in (-1, 1):
            ball(bm, (sgn * 0.33, 4.5, -3.47), 0.075, segs=8)

    return [("Jaw", "Head", "pale", jaw), ("LowerTeeth", "Head", "tooth", lower_teeth), ("Teeth", "Head", "tooth", teeth), ("Eyes", "Head", "eye", eyes)]


def coyote_rigid():
    def jaw(bm):
        ring_loft(bm, [((0, 4.02, -3.1), 0.3, 0.14), ((0, 3.92, -3.65), 0.25, 0.12), ((0, 3.87, -4.2), 0.17, 0.09), ((0, 3.88, -4.62), 0.07, 0.05)])

    def teeth(bm):
        for sgn in (-1, 1):
            cone(bm, (sgn * 0.12, 4.02, -4.5), (0, -1, -0.12), 0.24, 0.045, bend=(0, 0, 0.04))
            cone(bm, (sgn * 0.1, 3.92, -4.45), (0, 1, -0.1), 0.16, 0.035)

    def eyes(bm):
        for sgn in (-1, 1):
            ball(bm, (sgn * 0.28, 4.45, -3.55), 0.065, segs=8)

    def tail_tip(bm):
        # the black tip of the brush
        for k in range(9):
            a = 2 * math.pi * k / 9
            cone(bm, (0, 1.6, 3.74), (math.cos(a) * 0.5, -0.9 + math.sin(a) * 0.5, 0.45), 0.42, 0.13, samples=4, n=6)
        ring_loft(bm, [((0, 1.75, 3.65), 0.2, 0.2), ((0, 1.5, 3.82), 0.24, 0.24), ((0, 1.3, 3.93), 0.08, 0.08)], n=10)

    return [("Jaw", "Head", "pale", jaw), ("Teeth", "Head", "tooth", teeth), ("Eyes", "Head", "eye", eyes), ("TailTip", "Tail3", "tip", tail_tip)]


def dire_rigid():
    def jaw(bm):
        ring_loft(bm, [((0, 3.98, -3.15), 0.36, 0.18), ((0, 3.86, -3.7), 0.31, 0.15), ((0, 3.8, -4.3), 0.24, 0.12), ((0, 3.82, -4.85), 0.1, 0.07)])

    def teeth(bm):
        # the upper row and long canines (ride the head)
        tooth_row(bm, 0.24, 0.12, 4.02, -3.75, -4.7, 6, -1, 0.17, 0.045)
        for sgn in (-1, 1):
            cone(bm, (sgn * 0.17, 4.0, -4.72), (0, -1, -0.15), 0.5, 0.075, bend=(0, 0, 0.08))

    def lower_teeth(bm):
        # the lower row and canines (swing with the jaw)
        tooth_row(bm, 0.22, 0.1, 3.93, -3.7, -4.6, 6, 1, 0.15, 0.04)
        for sgn in (-1, 1):
            cone(bm, (sgn * 0.14, 3.9, -4.68), (0, 1, -0.1), 0.34, 0.06)

    def eyes(bm):
        for sgn in (-1, 1):
            ball(bm, (sgn * 0.38, 4.45, -3.68), 0.085, segs=8)

    def spikes(bm):
        for k, (z, y, h) in enumerate([(-2.3, 4.78, 0.7), (-1.85, 4.82, 0.95), (-1.4, 4.66, 1.0), (-0.95, 4.5, 0.85), (-0.5, 4.36, 0.7), (-0.05, 4.2, 0.55), (0.4, 4.05, 0.45), (0.85, 4.0, 0.38)]):
            cone(bm, (0, y - 0.12, z), (0, 1, 0.55), h, 0.16 - k * 0.008, samples=6, n=8, bend=(0, -0.06, 0.25))

    def claws(prefix, toe):
        def build(bm):
            x, y, z = toe
            for k, dx in enumerate((-0.14, -0.05, 0.05, 0.14)):
                cone(bm, (x + dx, y + 0.06, z + 0.06), (0, -0.35, -1), 0.26, 0.04, samples=4, n=5, bend=(0, -0.12, 0))
        return build

    j = joints_of(DIRE)
    pieces = [("Jaw", "Head", "pale", jaw), ("Teeth", "Head", "tooth", teeth), ("LowerTeeth", "Head", "tooth", lower_teeth), ("Eyes", "Head", "eye", eyes), ("BackSpikes", "Chest", "bone", spikes)]
    for side in (".R", ".L"):
        pieces.append(("ClawsFront" + side[1], "FrontPaw" + side, "claw", claws("F", j["toe" + side])))
        pieces.append(("ClawsHind" + side[1], "HindPaw" + side, "claw", claws("H", j["htoe" + side])))
    return pieces


def make_rigid(scene, name, build):
    bm = bmesh.new()
    build(bm)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(obj)
    mat = bpy.data.materials.new(name + "Mat")
    obj.data.materials.append(mat)
    return obj


ROLE = {"tip": (0.12, 0.1, 0.09), "pale": (0.77, 0.75, 0.72), "tooth": (0.94, 0.92, 0.88), "eye": (1, 0.84, 0.24), "bone": (0.84, 0.78, 0.67), "claw": (0.2, 0.18, 0.16)}
COAT = {"coyote": (0.7, 0.53, 0.35), "wolf": (0.48, 0.47, 0.46), "dire": (0.49, 0.36, 0.24)}


# ---------------------------------------------------------------- renders + export
def camera(scene, name, loc, look_at, lens):
    cd = bpy.data.cameras.new(name)
    cd.lens = lens
    c = bpy.data.objects.new(name, cd)
    scene.collection.objects.link(c)
    c.location = loc
    c.rotation_mode = "QUATERNION"
    c.rotation_quaternion = (Vector(look_at) - Vector(loc)).to_track_quat("-Z", "Y")
    return c


def render(scene, which, body, rigid):
    scene.render.engine = "BLENDER_EEVEE"
    preview_material(body.data.materials[0], COAT[which])
    for obj, role in rigid:
        mat = obj.data.materials[0]
        mat.use_nodes = True
        mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*ROLE[role], 1)
        if role == "eye":
            mat.node_tree.nodes["Principled BSDF"].inputs["Emission Color"].default_value = (*ROLE[role], 1)
            mat.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = 3
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.5
    sun.rotation_euler = (math.radians(50), 0, math.radians(35))
    scene.collection.objects.link(sun)
    g = bpy.data.meshes.new("Ground")
    gbm = bmesh.new()
    bmesh.ops.create_grid(gbm, x_segments=1, y_segments=1, size=20)
    gbm.to_mesh(g)
    ground = bpy.data.objects.new("Ground", g)
    gm = bpy.data.materials.new("Sand")
    gm.use_nodes = True
    gm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.8, 0.66, 0.46, 1)
    g.materials.append(gm)
    scene.collection.objects.link(ground)
    views = {
        "front34": camera(scene, "Front34", to_blender((7, 5.5, -8)), to_blender((0, 2.9, -0.8)), 40),
        "side": camera(scene, "Side", to_blender((13, 3.2, -0.2)), to_blender((0, 2.7, -0.2)), 40),
        "face": camera(scene, "Face", to_blender((2.2, 4.7, -7.4)), to_blender((0, 4.2, -3.9)), 45),
    }
    for name, cam in views.items():
        scene.camera = cam
        scene.render.filepath = os.path.join(OUT, f"{which}_{name}.png")
        bpy.ops.render.render(write_still=True)
    print(f"rendered {which}")


def num(x):
    return f"{x:.4f}".rstrip("0").rstrip(".") if abs(x) > 1e-9 else "0"


def vec(t):
    return f"Vector3.new({num(t[0])}, {num(t[1])}, {num(t[2])})"


def table_text(which, spec, joints, rigid_rows):
    jrows = "\n".join(f'\t\t\t["{n}"] = {vec(p)},' for n, p in joints.items())
    rrows = "\n".join(rigid_rows)
    return f'''	{which} = {{
		hinge = {vec(spec["hinge"])}, -- where the jaw swings
		joints = {{
{jrows}
		}},
		rigid = {{
{rrows}
		}},
	}},'''


def build(which):
    scene = reset_scene()
    spec = BODIES[which]
    joints = joints_of(spec)
    colour, normal = fur_images()
    fur = fur_material(colour, normal)
    body = build_body(scene, spec, fur)
    rig = build_rig(scene, body, joints)
    pieces = {"coyote": coyote_rigid, "wolf": wolf_rigid, "dire": dire_rigid}[which]()
    rigid = []
    rigid_rows = []
    for name, bone, role, fn in pieces:
        obj = make_rigid(scene, name, fn)
        rigid.append((obj, role))
        vs = [to_roblox(v.co) for v in obj.data.vertices]
        lo = [min(v[i] for v in vs) for i in range(3)]
        hi = [max(v[i] for v in vs) for i in range(3)]
        rigid_rows.append(f'\t\t\t{name} = {{ bone = "{bone}", role = "{role}", at = {vec([(lo[i] + hi[i]) / 2 for i in range(3)])} }},')
    tris = sum(len(p.vertices) - 2 for p in body.data.polygons)
    print(f"{which}: body {tris} triangles, {len(rigid)} rigid pieces")
    if DO_EXPORT:
        for o in scene.objects:
            o.select_set(False)
        for o in [body, rig] + [r[0] for r in rigid]:
            o.select_set(True)
        path = os.path.join(OUT, FILES[which])
        bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=False)
        print(f"exported {path}")
    if DO_RENDER:
        rig.hide_render = True
        render(scene, which, body, rigid)
    return table_text(which, spec, joints, rigid_rows)


texts = [build(which) for which in ONLY]

if DO_EXPORT and len(ONLY) == 3:
    bone_rows = "\n".join(f'\t\t["{n}"] = {{ from = "{a}", to = "{b}", parent = {(chr(34) + p + chr(34)) if p else "nil"} }},' for n, a, b, p in BONES)
    text = f'''--!strict
--[[
	CanineMesh: the two Blender canine bodies at scale 1 (Roblox axes, studs,
	ground at y 0, -z ahead). GENERATED by tools/monsters/canine.py (export);
	don't edit by hand, change the script and export again.

	  coyote  MonsterArt.coyote    (Coyote)
	  wolf    MonsterArt.canine    (Wolf)
	  dire    MonsterArt.direwolf  (Dire Wolf)
	Each asset holds `Body` (one skinned MeshPart; its Bone tree is on
	`RootPart`) and rigid MeshParts that ride a bone. `bones` are shared: each
	runs from joint `from` to joint `to` (+Y along it). `joints` are the
	standing pose; `rigid` gives each piece's bone, colour role and box centre.
]]

local CanineMesh = {{
	bones = {{
{bone_rows}
	}},
{chr(10).join(texts)}
}}

return CanineMesh
'''
    with open(TABLE, "w", newline="\n") as fh:
        fh.write(text)
    print(f"wrote {TABLE}")
