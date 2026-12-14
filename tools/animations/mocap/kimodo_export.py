"""Turns one Kimodo sample (.npz, SOMA 77 joints) into the compact JSON convert.py reads.

Usage (any python with numpy, e.g. the Kimodo venv):
    python kimodo_export.py <sample.npz> <name> [first_frame last_frame]

Writes tools/animations/mocap/<name>.json. Kept: the joints the R15 conversion aims parts
with, the world rotation of the four limb roots (their twist when a limb is straight), the
smoothed root path and the foot contacts. Axes are Roblox's: Kimodo is Y up with +Z
forward and +X to the body's left, so (x, y, z) becomes (-x, y, -z), a half turn about
Y. Lengths stay in meters; convert.py scales them to the R15 rig.
"""
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
FPS = 30  # every Kimodo SOMA model

# npz index of each joint kept (the .bvh lists a Root first, so its numbers are one higher)
JOINTS = {
    "Hips": 0, "Spine1": 1, "Spine2": 2, "Chest": 3, "Neck1": 4, "Head": 6, "HeadEnd": 7,
    "LeftEye": 9, "RightEye": 10,
    "LeftShoulder": 11, "LeftArm": 12, "LeftForeArm": 13, "LeftHand": 14,
    "LeftHandIndex1": 19, "LeftHandMiddle1": 24, "LeftHandPinky1": 34,
    "RightShoulder": 39, "RightArm": 40, "RightForeArm": 41, "RightHand": 42,
    "RightHandIndex1": 47, "RightHandMiddle1": 52, "RightHandPinky1": 62,
    "LeftLeg": 67, "LeftShin": 68, "LeftFoot": 69, "LeftToeBase": 70,
    "RightLeg": 72, "RightShin": 73, "RightFoot": 74, "RightToeBase": 75,
}
LIMB_ROOTS = ("LeftArm", "RightArm", "LeftLeg", "RightLeg")
TO_ROBLOX = np.diag([-1.0, 1.0, -1.0])


def main():
    if len(sys.argv) not in (3, 5):
        raise SystemExit(__doc__)
    path, name = sys.argv[1], sys.argv[2]
    data = np.load(path)
    count = data["posed_joints"].shape[0]
    first, last = (int(sys.argv[3]), int(sys.argv[4])) if len(sys.argv) == 5 else (0, count - 1)
    if not 0 <= first < last < count:
        raise SystemExit(f"frames {first}..{last} are outside 0..{count - 1}")
    span = slice(first, last + 1)

    positions = data["posed_joints"][span] @ TO_ROBLOX
    rotations = TO_ROBLOX @ data["global_rot_mats"][span] @ TO_ROBLOX
    root = data["smooth_root_pos"][span] @ TO_ROBLOX

    out = {
        "source": os.path.basename(path),
        "frames": [first, last],
        "fps": FPS,
        "joints": list(JOINTS),
        "positions": [[[round(float(v), 4) for v in positions[f, i]] for i in JOINTS.values()]
                      for f in range(positions.shape[0])],
        "limbRoots": {bone: [[round(float(v), 5) for v in rotations[f, JOINTS[bone]].reshape(9)]
                             for f in range(rotations.shape[0])] for bone in LIMB_ROOTS},
        "root": [[round(float(v), 4) for v in p] for p in root],
        "contacts": data["foot_contacts"][span].any(axis=1).astype(int).tolist(),
    }
    target = os.path.join(HERE, f"{name}.json")
    with open(target, "w", encoding="utf-8", newline="\n") as f:
        json.dump(out, f, separators=(",", ":"))
    print(f"{target}: {last - first + 1} frames")


if __name__ == "__main__":
    main()
