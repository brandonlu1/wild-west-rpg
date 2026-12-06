"""Preview of the planned river style on a sampled live region (sample_region.py): the sand shore
territory.luau would lay along each bank, and the beach stones and rock outcrops
place_landforms.luau would set on it, for the review page before anything changes in Studio.

    python -X utf8 river_shore_preview.py <region.json> <styled_region.json> <models.json> <kit.glb>

Writes the region with its shores turned to sand, and a model set (render_previews.py reads a
model set from a file) of BeachStones along the waterline and CliffWallLow outcrops where a bank
climbs steeply.
"""
import json
import math
import sys

import numpy as np
from scipy.ndimage import distance_transform_edt, gaussian_filter

SHORE = (10.0, 18.0)  # studs of sand from the water: least, plus up to this much more (soft noise)
SHOREABLE = {"Grass", "LeafyGrass", "Ground", "Sand"}  # a rock or salt bank stays as it is
STONE_EVERY = 30.0  # studs of waterline between chances of a stone cluster
STONE_CHANCE = 0.45
OUTCROP_RISE = 20.0  # studs a bank must climb within OUTCROP_PROBE of the water for a rock outcrop
OUTCROP_PROBE = 50.0
OUTCROP_SPACING = 160.0  # studs between outcrops
SEED = 11


def main():
    region_path, out_path, models_path, kit = sys.argv[1:5]
    region = json.load(open(region_path))
    h = np.array(region["heights"], dtype=float)
    m = np.array(region["materials"], dtype=object)
    n, size = region["n"], region["size"]
    cx, cz = region["centre"]
    step = size / n
    rng = np.random.default_rng(SEED)

    water = m == "Water"
    dist = distance_transform_edt(~water) * step  # studs to the nearest water
    soft = gaussian_filter(rng.random(h.shape), sigma=70 / step)
    soft = (soft - soft.min()) / max(soft.max() - soft.min(), 1e-9)
    width = SHORE[0] + SHORE[1] * soft
    shoreable = np.isin(m, list(SHOREABLE))
    sand = (~water) & (dist <= width) & shoreable
    m[sand] = "Sand"

    def world(j, i):
        return cx - size / 2 + (i + 0.5) * step, cz - size / 2 + (j + 0.5) * step

    # the waterline: dry cells next to water, walked in order of a coarse grid so spacing holds
    edge = (~water) & (dist <= step * 1.5) & (m == "Sand")
    js, iss = np.nonzero(edge)
    order = rng.permutation(len(js))
    models, taken = [], []
    gy, gx = np.gradient(dist)
    for k in order:
        j, i = js[k], iss[k]
        x, z = world(j, i)
        if any(math.hypot(x - tx, z - tz) < STONE_EVERY for tx, tz in taken):
            continue
        taken.append((x, z))
        if rng.random() > STONE_CHANCE:
            continue
        out = np.array([gx[j, i], gy[j, i]])  # away from the water
        out = out / (np.linalg.norm(out) + 1e-9)
        r = rng.uniform(2, 10)
        models.append({"kind": "asset", "glb": kit, "piece": "BeachStones", "x": x + out[0] * r, "z": z + out[1] * r,
                       "yaw": float(rng.uniform(0, math.tau)), "scale": [float(rng.uniform(0.8, 1.5))] * 3})

    # rock outcrops where a bank climbs steeply from the water
    outcrops = []
    for k in order:
        j, i = js[k], iss[k]
        x, z = world(j, i)
        out = np.array([gx[j, i], gy[j, i]])
        out = out / (np.linalg.norm(out) + 1e-9)
        pi = int(round(i + out[0] * OUTCROP_PROBE / step))
        pj = int(round(j + out[1] * OUTCROP_PROBE / step))
        if not (0 <= pi < n and 0 <= pj < n) or h[pj, pi] - h[j, i] < OUTCROP_RISE:
            continue
        if any(math.hypot(x - ox, z - oz) < OUTCROP_SPACING for ox, oz in outcrops):
            continue
        outcrops.append((x, z))
        at = (x + out[0] * 24, z + out[1] * 24)  # the cliff line up the bank; its sand runs down to the water
        yaw = math.atan2(out[0], out[1])  # a module faces its -Z: here, the water
        models.append({"kind": "asset", "glb": kit, "piece": "CliffWallLow", "x": at[0], "z": at[1], "yaw": yaw,
                       "scale": [1.0, float(rng.uniform(0.9, 1.15)), 1.0]})

    region["materials"] = m.tolist()
    json.dump(region, open(out_path, "w"))
    json.dump(models, open(models_path, "w"))
    print(f"sand shore cells {int(sand.sum())}, stones {sum(1 for s in models if s['piece'] == 'BeachStones')}, "
          f"outcrops {len(outcrops)}")


if __name__ == "__main__":
    main()
