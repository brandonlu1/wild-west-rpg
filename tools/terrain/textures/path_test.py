"""Builds a synthetic test patch that lays roads the way the terrain generator would (the review's
road recipe), on Roblox's 4-stud voxel grid, as a region file for preview_scene.py.

The recipe (subtle, user 2026-12-05: no strips): a DirtRoad bed, Hardpan where the road crosses
sand (the look the user liked); the half-width wanders with noise; a narrower, paler Footpath
branch; beds sunk a little below the ground; a few stones along the edges. Roblox's own material
blending softens every border, so there is no separate edge band.

    python path_test.py <out.json> [--desert] [--lake]

--desert: all sand with the Hardpan road and no footpath (the ground for cliff and mountain demos).
--lake: also a lake to the east, its water a little below the shore (the coastline demo).
"""
import json
import math
import sys

import numpy as np

VOXEL = 4  # studs, Roblox terrain resolution
SIZE = 768
N = SIZE // VOXEL
ROAD_HALF, ROAD_WANDER = 9.0, 2.5  # studs; the live generator's ROAD_HALF is 9
PATH_HALF, PATH_WANDER = 3.5, 1.0
ROAD_SINK, PATH_SINK = 0.8, 0.5  # studs below the surrounding ground
STONES = 18
SEED = 7
LAKE = (230.0, 0.0, 200.0, 330.0)  # centre x, z and radii, studs (--lake)
LAKE_DROP = 3.0  # water surface this far under the lowest shore


def value_noise(x, y, scale, seed):
    """Smooth value noise in world studs (not tiled; the patch is one-off)."""
    rng = np.random.default_rng(seed)
    gx, gy = x / scale, y / scale
    x0, y0 = np.floor(gx).astype(int), np.floor(gy).astype(int)
    fx, fy = gx - x0, gy - y0
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    table = rng.random((512, 512))

    def g(i, j):
        return table[i % 512, j % 512]
    top = g(x0, y0) * (1 - fx) + g(x0 + 1, y0) * fx
    bottom = g(x0, y0 + 1) * (1 - fx) + g(x0 + 1, y0 + 1) * fx
    return top * (1 - fy) + bottom * fy


def road_x(z):
    # winds north-south, its southern end swinging east into the sand so the Hardpan bed shows
    return -40 + 60 * np.sin(z / 170.0) + 1.1 * np.maximum(0, z - 80)


def main():
    out_path = sys.argv[1]
    desert = "--desert" in sys.argv[2:]
    coords = (np.arange(N) + 0.5) * VOXEL - SIZE / 2
    X, Z = np.meshgrid(coords, coords)  # [row along z, column along x]

    heights = 14 * value_noise(X + 900, Z + 900, 180, SEED) + 5 * value_noise(X, Z, 60, SEED + 1) + 0.02 * Z
    materials = np.full(X.shape, "Grass", dtype=object)
    materials[value_noise(X, Z, 90, SEED + 2) > 0.62] = "LeafyGrass"
    on_sand = np.ones(X.shape, bool) if desert else X > 150 + 60 * (value_noise(X, Z, 120, SEED + 3) - 0.5)
    materials[on_sand] = "Sand"

    road_dist = np.abs(X - road_x(Z))
    road_half = ROAD_HALF + ROAD_WANDER * (value_noise(Z, Z * 0, 40, SEED + 4) - 0.5) * 2
    road_bed = road_dist <= road_half

    path_bed = np.zeros(X.shape, bool)
    path_dist = np.full(X.shape, np.inf)
    if not desert:  # footpath branching off the road towards the north-west
        z0 = -60.0
        pts = np.array([[road_x(z0), z0], [-150, -150], [-230, -260], [-300, -400]])
        for (ax, az), (bx, bz) in zip(pts[:-1], pts[1:]):
            vx, vz = bx - ax, bz - az
            t = np.clip(((X - ax) * vx + (Z - az) * vz) / (vx * vx + vz * vz), 0, 1)
            path_dist = np.minimum(path_dist, np.hypot(X - (ax + vx * t), Z - (az + vz * t)))
        path_half = PATH_HALF + PATH_WANDER * (value_noise(X, Z, 25, SEED + 6) - 0.5) * 2
        path_bed = (path_dist <= path_half) & ~road_bed

    materials[path_bed] = "Footpath"
    materials[road_bed & ~on_sand] = "DirtRoad"
    materials[road_bed & on_sand] = "Hardpan"
    heights = heights - PATH_SINK * path_bed - ROAD_SINK * road_bed
    if "--lake" in sys.argv[2:]:
        lx, lz, rx, rz = LAKE
        in_lake = ((X - lx) / rx) ** 2 + ((Z - lz) / rz) ** 2 <= 1
        heights = np.where(in_lake, heights.min() - LAKE_DROP, heights)
        materials[in_lake] = "Water"

    # a few stones just outside the beds, as the props pass would scatter them
    rng = np.random.default_rng(SEED + 8)
    shoulder = ((road_dist > road_half) & (road_dist <= road_half + VOXEL)) | \
               ((path_dist > PATH_HALF) & (path_dist <= PATH_HALF + VOXEL) & ~road_bed)
    cells = np.argwhere(shoulder)
    stones = []
    for j, i in cells[rng.choice(len(cells), size=min(STONES, len(cells)), replace=False)]:
        stones.append({"x": float(X[j, i] + rng.uniform(-1.5, 1.5)), "z": float(Z[j, i] + rng.uniform(-1.5, 1.5)),
                       "radius": float(rng.uniform(0.5, 1.4)), "yaw": float(rng.uniform(0, math.tau))})

    json.dump({"centre": [0.0, 0.0], "size": SIZE, "n": N, "heights": heights.round(2).tolist(),
               "materials": materials.tolist(), "stones": stones}, open(out_path, "w"))
    counts = {m: int((materials == m).sum()) for m in sorted(set(materials.ravel()))}
    print("wrote", out_path, counts)


if __name__ == "__main__":
    main()
