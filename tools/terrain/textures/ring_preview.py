"""Preview of the planned cliff ring round Hollow Mesa (a voxel mesa kept for its cave): on a
sampled live region, finds the mesa's face at each angle, stands tall cliff modules just outside
it facing out, and leaves a gap where the cave's tunnel comes through; plus the model mesas
around it. Writes a model set for render_previews.py.

    python -X utf8 ring_preview.py <region.json> <models.json> <kit.glb>
"""
import json
import math
import sys

import numpy as np

CENTRE = (-902.0, -1745.0)  # WorldMap.Caves.HollowMesa.mesa
MOUTH = (-902.0, -1445.0)  # where the cave's floor is read, out on the slope
FACE_DROP = 8.0  # the upper face: where the ground first falls this far below the top (the mouth's shelf is lower)
SMOOTH = 6  # samples either side the face's radius is averaged over, so the ring does not zigzag
WALL_PROBE = 60.0  # studs out from the face where the ground the cliff stands on is read
OUT = 6.0  # studs the cliff line stands out from the voxel face
MODULE_STEP = 88.0
MOUTH_GAP = 120.0  # studs either side of the tunnel kept open
CLASSES = ((100.0, 80.0, ""), (65.0, 48.0, "Mid"), (35.0, 22.0, "Low"))
STRETCH = (0.8, 1.35)
MESAS = [  # the model mesas in the region (WorldMap.Mesas): x, z, halfX, halfZ, height, yaw
    (-536, -2051, 103, 278, 120, 90), (-83, -2022, 175, 307, 140, 90), (-69, -1256, 190, 161, 100, 0)]
RED_MESA = (180.0, 150.0, 120.0)  # the review mesa's cliff line: halfX, halfZ, height (mountains.py)


def main():
    region_path, models_path, kit = sys.argv[1:4]
    region = json.load(open(region_path))
    h = np.array(region["heights"], dtype=float)
    n, size = region["n"], region["size"]
    cx, cz = region["centre"]
    step = size / n

    def ground(x, z):
        i = int(np.clip((x - (cx - size / 2)) / step, 0, n - 1))
        j = int(np.clip((z - (cz - size / 2)) / step, 0, n - 1))
        return h[j, i]

    top = ground(*CENTRE)
    radii = []
    for k in range(720):
        a = 2 * math.pi * k / 720
        dx, dz = math.cos(a), math.sin(a)
        r = 40.0
        while r < 600 and ground(CENTRE[0] + dx * r, CENTRE[1] + dz * r) > top - FACE_DROP:
            r += 2.0
        radii.append(r)
    radii = np.convolve(np.r_[radii[-SMOOTH:], radii, radii[:SMOOTH]], np.ones(2 * SMOOTH + 1) / (2 * SMOOTH + 1), "valid")
    ring = []
    for k, r in enumerate(radii):
        a = 2 * math.pi * k / 720
        dx, dz = math.cos(a), math.sin(a)
        below = ground(CENTRE[0] + dx * (r + WALL_PROBE), CENTRE[1] + dz * (r + WALL_PROBE))  # the ground the cliff stands on
        ring.append((CENTRE[0] + dx * (r + OUT), CENTRE[1] + dz * (r + OUT), dx, dz, below))
    mouth_a = math.atan2(MOUTH[1] - CENTRE[1], MOUTH[0] - CENTRE[0])

    # modules every MODULE_STEP along the ring, facing out, sized to the face behind them
    models, s, length = [], 0.0, 0.0
    seg = [math.hypot(ring[(k + 1) % 720][0] - ring[k][0], ring[(k + 1) % 720][1] - ring[k][1]) for k in range(720)]
    length = sum(seg)
    k, walked, placed = 0, 0.0, []
    while s < length:
        while walked + seg[k] < s:
            walked += seg[k]
            k += 1
        x, z, dx, dz, plains = ring[k]
        a = math.atan2(dz, dx)
        wall = top - plains
        gap = abs((a - mouth_a + math.pi) % (2 * math.pi) - math.pi) * math.hypot(x - CENTRE[0], z - CENTRE[1])
        cls = next((c for c in CLASSES if wall >= c[1]), None)
        if cls and gap > MOUTH_GAP:
            yaw = math.atan2(-dx, -dz) + math.pi  # a module faces its -Z: here, outward
            stretch = min(STRETCH[1], max(STRETCH[0], wall / cls[0]))
            placed.append({"kind": "asset", "glb": kit, "piece": "CliffWall" + cls[2], "x": x, "z": z, "yaw": yaw,
                           "scale": [1.0, stretch, 1.0]})
        s += MODULE_STEP
    models += placed
    for x, z, hx, hz, height, yaw in MESAS:
        quarter = (yaw // 90) % 2 == 1
        ax, az = (hz, hx) if quarter else (hx, hz)
        models.append({"kind": "asset", "glb": kit, "piece": "RedMesa", "x": x, "z": z, "yaw": math.radians(yaw),
                       "scale": [ax / RED_MESA[0], height / RED_MESA[2], az / RED_MESA[1]]})
    json.dump(models, open(models_path, "w"))
    print(f"ring: {len(placed)} modules round a {length:.0f}-stud face, top {top:.0f}")


if __name__ == "__main__":
    main()
