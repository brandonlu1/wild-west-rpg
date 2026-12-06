"""Rebuilds only the terrain chunks round chosen landforms, without rebuilding the whole map. Drives
wild-west-rpg-tools/territory_run.py, one call per run of neighbouring chunks.

    python -X utf8 rebuild_chunks.py mesas|canyons [--dry]

mesas: under every WorldMap.Mesas entry with a model (the voxel mesas there go back to natural ground).
canyons: along every WorldMap.Canyons centre line, out past its walls.

Reads the mesa list from src/ReplicatedStorage/Shared/Tables/WorldMap.luau (the same table the
place and territory.luau read), so sync that file into Studio first. Each chunk is emptied before
it is rebuilt. Run tools/terrain/caves.luau afterwards: rebuilt chunks fill any cave in them
(Hollow Mesa's tunnels reach into NorthWestWest's chunks).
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
CANYON_BEYOND_CLIFF = 70  # studs past a canyon's cliff line territory.luau still carves (CANYON_WALL + margin)
CANYON_SAMPLE = 64  # studs between the points a canyon's chunks are gathered from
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
            continue  # no model: a voxel mesa, left as it is
        if not all(re.fullmatch(r"-?[\d.]+", q) for q in parts[:4]):
            print(f"{name}: sized from another table ({parts[0]}, ...); rebuild its chunks with a full build")
            continue
        if kind == "planMesa":
            x, z = from_plan(float(parts[0]), float(parts[1]))
        else:
            x, z = float(parts[0]), float(parts[1])
        out.append((name, x, z, float(parts[2]), float(parts[3])))
    return out


def canyons():
    """(name, [(x, z)], cliffAt) of every WorldMap.Canyons entry."""
    src = (REPO / "src/ReplicatedStorage/Shared/Tables/WorldMap.luau").read_text(encoding="utf-8")
    start = src.index("WorldMap.Canyons = {")
    block = src[start:src.index("\nreturn WorldMap", start)]  # helpers above also "return WorldMap..."
    out = []
    for name, body in re.findall(r"\n\s+(\w+) = \{\s*\n(.*?)\} :: Canyon", block, re.S):  # \s also takes a CRLF's \r
        path = re.search(r"path = \{(.*?)\},\s*\n", body, re.S).group(1)
        pts = [(float(x), float(z)) for x, z in re.findall(r"\{\s*(-?[\d.]+),\s*(-?[\d.]+)\s*\}", path)]
        out.append((name, pts, float(re.search(r"cliffAt = ([\d.]+)", body).group(1))))
    if not out:
        raise RuntimeError("no canyons parsed from WorldMap.Canyons")
    return out


def add_box(chunks, x0, z0, x1, z1):
    c0, c1 = math.floor((x0 - X0) / CHUNK_STUDS), math.floor((x1 - X0) / CHUNK_STUDS)
    r0, r1 = math.floor((z0 - Z0) / CHUNK_STUDS), math.floor((z1 - Z0) / CHUNK_STUDS)
    for r in range(max(r0, 0), min(r1, CHUNKS_A_SIDE - 1) + 1):
        for c in range(max(c0, 0), min(c1, CHUNKS_A_SIDE - 1) + 1):
            chunks.add(r * CHUNKS_A_SIDE + c)


def mesa_chunks():
    chunks = set()
    for _, x, z, hx, hz in model_mesas():
        add_box(chunks, x - hx * STAMP_REACH, z - hz * STAMP_REACH, x + hx * STAMP_REACH, z + hz * STAMP_REACH)
    return chunks


def canyon_chunks():
    chunks = set()
    for _, pts, cliff_at in canyons():
        reach = cliff_at + CANYON_BEYOND_CLIFF
        for (ax, az), (bx, bz) in zip(pts, pts[1:]):
            steps = max(1, math.ceil(math.hypot(bx - ax, bz - az) / CANYON_SAMPLE))
            for k in range(steps + 1):
                x, z = ax + (bx - ax) * k / steps, az + (bz - az) * k / steps
                add_box(chunks, x - reach, z - reach, x + reach, z + reach)
    return chunks


def chunk_runs(chunks):
    if 0 in chunks:
        raise RuntimeError("chunk 0 would clear the whole terrain (territory_run.py clears on chunk 0)")
    runs, ordered = [], sorted(chunks)
    for k in ordered:
        if runs and k == runs[-1][1]:
            runs[-1][1] = k + 1
        else:
            runs.append([k, k + 1])
    return runs


CLEAR_BOTTOM, CLEAR_TOP = -400, 1200  # studs, beyond the map's lowest bed and highest peak


def clear_chunks(studio, first, stop):
    """Empties chunks first .. stop - 1 to air, full height. territory.luau writes a chunk as a shell
    from its lowest point up to its new surface and only clears on a full build, so the old voxel
    mesas above the new surface would otherwise stay (seen 2026-12-06: all 13 survived a rebuild)."""
    for k in range(first, stop):
        row, col = divmod(k, CHUNKS_A_SIDE)
        x0, z0 = X0 + col * CHUNK_STUDS, Z0 + row * CHUNK_STUDS
        studio.luau(f"workspace.Terrain:FillRegion(Region3.new(Vector3.new({x0}, {CLEAR_BOTTOM}, {z0}), "
                    f"Vector3.new({x0 + CHUNK_STUDS}, {CLEAR_TOP}, {z0 + CHUNK_STUDS})), 4, Enum.Material.Air) return 'ok'")


TARGETS = {"mesas": mesa_chunks, "canyons": canyon_chunks}


def main():
    target = sys.argv[1] if len(sys.argv) > 1 else ""
    if target not in TARGETS:
        raise SystemExit(f"usage: rebuild_chunks.py {'|'.join(TARGETS)} [--dry]")
    runs = chunk_runs(TARGETS[target]())
    print(f"{target}: {sum(b - a for a, b in runs)} chunks in {len(runs)} runs")
    if "--dry" in sys.argv:
        print(runs)
        return
    sys.path.insert(0, str(RUNNER.parent))
    from territory_run import Studio  # noqa: E402 (the tools folder's MCP helper)
    studio = Studio()
    for first, stop in runs:
        clear_chunks(studio, first, stop)
        cmd = [sys.executable, "-X", "utf8", str(RUNNER), str(REPO / "tools/terrain/territory.luau"), "build",
               str(CHUNKS_PER_CALL), str(first), str(stop)]
        run = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
        tail = (run.stdout + run.stderr).strip().splitlines()[-2:]
        print(f"chunks {first}..{stop - 1}: exit {run.returncode}", " | ".join(tail), flush=True)
        if run.returncode != 0:
            raise RuntimeError(f"rebuild stopped at chunks {first}..{stop - 1}")


if __name__ == "__main__":
    main()
