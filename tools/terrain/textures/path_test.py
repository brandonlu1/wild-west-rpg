"""Builds a synthetic test patch that lays roads the way the terrain generator would (the review's
road recipe), on Roblox's 4-stud voxel grid, as a region file for preview_scene.py.

The recipe: a DirtRoad bed (Hardpan where the road crosses sand) whose half-width wanders with
noise; a one-voxel PathEdge band against grass, broken in places so the edge reads ragged; a
Footpath branch, narrower and paler; beds sunk a little below the grass; stones along the edges.

    python path_test.py <out.json>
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
EDGE_BAND = VOXEL  # one voxel of PathEdge outside the bed
ROAD_SINK, PATH_SINK, EDGE_SINK = 0.8, 0.5, 0.25  # studs below the surrounding ground
EDGE_KEEP_ROAD, EDGE_KEEP_PATH = 0.7, 0.5  # share of edge cells painted; the rest stay grass
STONES = 46
SEED = 7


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
    coords = (np.arange(N) + 0.5) * VOXEL - SIZE / 2
    X, Z = np.meshgrid(coords, coords)  # [row along z, column along x]

    heights = 14 * value_noise(X + 900, Z + 900, 180, SEED) + 5 * value_noise(X, Z, 60, SEED + 1) + 0.02 * Z
    materials = np.full(X.shape, "Grass", dtype=object)
    materials[value_noise(X, Z, 90, SEED + 2) > 0.62] = "LeafyGrass"
    desert_edge = 150 + 60 * (value_noise(X, Z, 120, SEED + 3) - 0.5)
    on_sand = X > desert_edge
    materials[on_sand] = "Sand"

    # wagon road: north-south, wandering width, Hardpan where it crosses sand
    road_dist = np.abs(X - road_x(Z))
    road_half = ROAD_HALF + ROAD_WANDER * (value_noise(Z, Z * 0, 40, SEED + 4) - 0.5) * 2
    road_bed = road_dist <= road_half
    road_edge = (road_dist > road_half) & (road_dist <= road_half + EDGE_BAND) & ~on_sand
    road_edge &= value_noise(X, Z, 10, SEED + 5) < EDGE_KEEP_ROAD

    # footpath: branches off the road heading north-west
    z0 = -60.0
    pts = np.array([[road_x(z0), z0], [-150, -150], [-230, -260], [-300, -400]])
    path_dist = np.full(X.shape, np.inf)
    for (ax, az), (bx, bz) in zip(pts[:-1], pts[1:]):
        vx, vz = bx - ax, bz - az
        t = np.clip(((X - ax) * vx + (Z - az) * vz) / (vx * vx + vz * vz), 0, 1)
        path_dist = np.minimum(path_dist, np.hypot(X - (ax + vx * t), Z - (az + vz * t)))
    path_half = PATH_HALF + PATH_WANDER * (value_noise(X, Z, 25, SEED + 6) - 0.5) * 2
    path_bed = (path_dist <= path_half) & ~road_bed
    path_edge = (path_dist > path_half) & (path_dist <= path_half + EDGE_BAND) & ~road_bed & ~on_sand
    path_edge &= value_noise(X + 50, Z, 8, SEED + 7) < EDGE_KEEP_PATH

    materials[road_edge | path_edge] = "PathEdge"
    materials[path_bed] = "Footpath"
    materials[road_bed & ~on_sand] = "DirtRoad"
    materials[road_bed & on_sand] = "Hardpan"
    heights = heights - EDGE_SINK * (road_edge | path_edge) - PATH_SINK * path_bed - ROAD_SINK * road_bed

    # stones along the edges, as the props pass would scatter them
    rng = np.random.default_rng(SEED + 8)
    edge_cells = np.argwhere(road_edge | path_edge)
    stones = []
    for j, i in edge_cells[rng.choice(len(edge_cells), size=min(STONES, len(edge_cells)), replace=False)]:
        stones.append({"x": float(X[j, i] + rng.uniform(-1.5, 1.5)), "z": float(Z[j, i] + rng.uniform(-1.5, 1.5)),
                       "radius": float(rng.uniform(0.5, 1.6)), "yaw": float(rng.uniform(0, math.tau))})

    json.dump({"centre": [0.0, 0.0], "size": SIZE, "n": N, "heights": heights.round(2).tolist(),
               "materials": materials.tolist(), "stones": stones}, open(out_path, "w"))
    counts = {m: int((materials == m).sum()) for m in sorted(set(materials.ravel()))}
    print("wrote", out_path, counts)


if __name__ == "__main__":
    main()
