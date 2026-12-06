"""Rebuilds only the terrain chunks under the model mesas (WorldMap.Mesas with a model), so the
voxel mesas there go back to natural ground without rebuilding the whole map. Drives
wild-west-rpg-tools/territory_run.py, one call per run of neighbouring chunks.

    python -X utf8 rebuild_mesa_chunks.py [--dry]

Reads the mesa list from src/ReplicatedStorage/Shared/Tables/WorldMap.luau (the same table the
place and territory.luau read), so sync that file into Studio first.
"""
import math
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
RUNNER = Path(r"C:\Users\brand\Documents\Projects\wild-west-rpg-tools\territory_run.py")
SIZE, CX, CZ = 12288, 1380, -692  # territory.luau
X0, Z0 = CX - SIZE / 2, CZ - SIZE / 2
CHUNK_STUDS, CHUNKS_A_SIDE = 256, 48
STAMP_REACH = 1.6  # territory.luau's mesa stamp reached 1.6 x a mesa's half size
CHUNKS_PER_CALL = 4
PLAN_PIXELS = 1400


def from_plan(px, py):
    spp = SIZE / PLAN_PIXELS
    return CX + (px - PLAN_PIXELS / 2) * spp, CZ + (py - PLAN_PIXELS / 2) * spp


def model_mesas():
    """(name, x, z, halfX, halfZ) of every WorldMap.Mesas entry with a model."""
    src = (REPO / "src/ReplicatedStorage/Shared/Tables/WorldMap.luau").read_text(encoding="utf-8")
    block = src[src.index("WorldMap.Mesas = {"):src.index("WorldMap.MesaVersions")]
    out = []
    for name, kind, args in re.findall(r"(\w+) = (mesa|planMesa)\(([^)]*)\)", block):
        parts = [p.strip() for p in args.split(",")]
        if kind == "mesa" and len(parts) < 6:
            continue  # no model: a voxel mesa (Hollow Mesa), left as it is
        if kind == "planMesa":
            x, z = from_plan(float(parts[0]), float(parts[1]))
        else:
            x, z = float(parts[0]), float(parts[1])
        out.append((name, x, z, float(parts[2]), float(parts[3])))
    return out


def chunk_runs(mesas):
    chunks = set()
    for _, x, z, hx, hz in mesas:
        c0 = math.floor((x - hx * STAMP_REACH - X0) / CHUNK_STUDS)
        c1 = math.floor((x + hx * STAMP_REACH - X0) / CHUNK_STUDS)
        r0 = math.floor((z - hz * STAMP_REACH - Z0) / CHUNK_STUDS)
        r1 = math.floor((z + hz * STAMP_REACH - Z0) / CHUNK_STUDS)
        for r in range(max(r0, 0), min(r1, CHUNKS_A_SIDE - 1) + 1):
            for c in range(max(c0, 0), min(c1, CHUNKS_A_SIDE - 1) + 1):
                chunks.add(r * CHUNKS_A_SIDE + c)
    if 0 in chunks:
        raise RuntimeError("chunk 0 would clear the whole terrain (territory_run.py clears on chunk 0)")
    runs, ordered = [], sorted(chunks)
    for k in ordered:
        if runs and k == runs[-1][1]:
            runs[-1][1] = k + 1
        else:
            runs.append([k, k + 1])
    return runs


def main():
    mesas = model_mesas()
    runs = chunk_runs(mesas)
    print(f"{len(mesas)} model mesas, {sum(b - a for a, b in runs)} chunks in {len(runs)} runs")
    if "--dry" in sys.argv:
        print(runs)
        return
    for first, stop in runs:
        cmd = [sys.executable, "-X", "utf8", str(RUNNER), str(REPO / "tools/terrain/territory.luau"), "build",
               str(CHUNKS_PER_CALL), str(first), str(stop)]
        run = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
        tail = (run.stdout + run.stderr).strip().splitlines()[-2:]
        print(f"chunks {first}..{stop - 1}: exit {run.returncode}", " | ".join(tail), flush=True)
        if run.returncode != 0:
            raise RuntimeError(f"rebuild stopped at chunks {first}..{stop - 1}")


if __name__ == "__main__":
    main()
