"""Chooses where each town's ground lies and how it is levelled, from the natural land, and writes the
result into WorldMap.Towns (the block between "town_sites.py: begin" and "end").

    python -X utf8 tools/terrain/town_sites.py [--dry]

User, 2026-12-06: towns lie on the land as "town flats", not platforms ("as long as its flat and looks
natural, then go ahead"). For each design site (PLANNED, from the territory render's town pads):
  - samples the natural ground round it through territory.luau's sample mode (towns left out);
  - moves it at most MOVE_MAX studs to the flattest dry spot (least cut and fill, no water);
  - fits a plane to the natural ground round that spot, its tilt clamped to MAX_GRADE.
Holds the team's studio lock while it samples (read-only: nothing is written to the place). Sync
WorldMap.luau into Studio afterwards and rebuild the terrain. Dustwater is built, so it is not here.
"""
import math
import re
import subprocess
import sys
from pathlib import Path

import numpy as np

REPO = Path(__file__).resolve().parents[2]
WORLDMAP = REPO / "src/ReplicatedStorage/Shared/Tables/WorldMap.luau"
RUNNER = r"C:\Users\brand\Documents\Projects\wild-west-rpg-tools\territory_run.py"
LOCK = ["bash", "C:/Users/brand/wild-west-team/bin/lock.sh"]
LOCK_OWNER = "town-sites"

SIZE, CX, CZ, PLAN = 12288, 1380, -692, 1400  # WorldMap's frame
LAUNCH_SIZE = 4096  # territory.luau L(): the launch region's plan scale
HALF, STEP = 1000, 8  # sampled square round each design site
B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
SAMPLE_FLOOR, SAMPLE_PER_STUD = 200, 2  # territory.luau sample()
WATER_LETTER = "M"  # PREVIEW_MATS: WATER is the 13th

MAX_GRADE = 0.02  # a town reads flat underfoot; each building's lot is levelled on its own
FIT_OUT = 300  # studs past the town's edge the level still weighs the land, fading
MOVE_MAX, MOVE_STEP = 300, 50  # studs a site may move, and the search grid
MOVE_COST = 0.012  # studs of average cut and fill one stud of moving is worth: prefer the design's spot
WATER_COST = 60  # studs of cut and fill a town ground fully under water is worth
WET_MARGIN = 60  # studs round the town's ground that must be dry too


def plan(px, py):
    s = SIZE / PLAN
    return CX + (px - PLAN / 2) * s, CZ + (py - PLAN / 2) * s


def launch(px, py):
    s = LAUNCH_SIZE / PLAN
    return CX + (px - PLAN / 2) * s, CZ + (py - PLAN / 2) * s


# key, name, design site (x, z), radius: territory.luau's town pads before 2026-12-06
PLANNED = [
    ("Longhorn", "Longhorn", plan(238, 672), 240),
    ("Elkhorn", "Elkhorn", plan(210, 322), 220),
    ("BootHill", "Boot Hill", plan(686, 196), 230),
    ("Bonanza", "Bonanza", plan(1078, 266), 220),
    ("MeridianCity", "Meridian City", plan(952, 672), 300),
    ("SanLazaro", "San Lazaro", plan(616, 1260), 250),
    ("Perdition", "Perdition", plan(215, 1190), 200),
    ("FortRansom", "Fort Ransom", plan(1022, 1162), 240),
    ("Waystation", "Waystation", (-95, 800), 110),
    ("RelayStation", "Relay station", launch(1134, 742), 120),
]


def sample_natural(x, z, out):
    mode = f"_G.TerritorySample = {{ x = {x:.0f}, z = {z:.0f}, half = {HALF}, step = {STEP}, natural = true }}"
    run = subprocess.run([sys.executable, "-X", "utf8", RUNNER, str(REPO / "tools/terrain/territory.luau"), "lua", mode, str(out)],
                         capture_output=True, text=True, encoding="utf-8", errors="replace")
    if run.returncode != 0:
        raise RuntimeError((run.stdout + run.stderr)[-800:])
    head, heights, mats = out.read_text(encoding="utf-8").splitlines()[:3]
    _, x0, z0, n, step = head.split()
    x0, z0, n, step = float(x0), float(z0), int(n), float(step)
    idx = {c: i for i, c in enumerate(B64)}
    q = np.array([idx[heights[k]] * 64 + idx[heights[k + 1]] for k in range(0, len(heights), 2)], dtype=np.float64)
    h = (q / SAMPLE_PER_STUD - SAMPLE_FLOOR).reshape(n, n)
    wet = (np.array(list(mats)) == WATER_LETTER).reshape(n, n)
    xs, zs = x0 + (np.arange(n) + 0.5) * step, z0 + (np.arange(n) + 0.5) * step
    X, Z = np.meshgrid(xs, zs)
    return X, Z, h, wet


def fit_level(X, Z, h, wet, cx, cz, r):
    """Weighted plane through the dry natural ground round (cx, cz), its tilt clamped to MAX_GRADE.
    Returns (level at the middle, slope x, slope z, average cut and fill on the town's ground)."""
    d = np.hypot(X - cx, Z - cz) - r
    w = np.clip(1 - d / FIT_OUT, 0, 1) * ~wet
    if w.sum() < 10:
        raise ValueError(f"no dry ground round ({cx:.0f}, {cz:.0f}) to level a town on")
    keep = w > 0
    sw = np.sqrt(w[keep])
    A = np.stack([np.ones(keep.sum()), X[keep] - cx, Z[keep] - cz], axis=1)
    level, sx, sz = np.linalg.lstsq(A * sw[:, None], h[keep] * sw, rcond=None)[0]
    grade = math.hypot(sx, sz)
    if grade > MAX_GRADE:
        sx, sz = sx * MAX_GRADE / grade, sz * MAX_GRADE / grade
        level = float(np.sum(w * (h - sx * (X - cx) - sz * (Z - cz))) / np.sum(w))
    core = d < 0
    cut_fill = float(np.mean(np.abs(h[core] - (level + sx * (X[core] - cx) + sz * (Z[core] - cz)))))
    return float(level), float(sx), float(sz), cut_fill


def best_site(X, Z, h, wet, px, pz, r):
    reach = min(MOVE_MAX, HALF - r - FIT_OUT)
    best = None
    for dx in np.arange(-reach, reach + 1, MOVE_STEP):
        for dz in np.arange(-reach, reach + 1, MOVE_STEP):
            moved = math.hypot(dx, dz)
            if moved > reach:
                continue
            cx, cz = px + dx, pz + dz
            *_, cut_fill = fit_level(X, Z, h, wet, cx, cz, r)
            wet_share = float(np.mean(wet[np.hypot(X - cx, Z - cz) < r + WET_MARGIN]))
            cost = cut_fill + WATER_COST * wet_share + MOVE_COST * moved
            if best is None or cost < best[0]:
                best = (cost, cx, cz)
    return best[1], best[2]


def main():
    dry = "--dry" in sys.argv
    scratch = REPO / ".review/towns/site_sample.txt"
    scratch.parent.mkdir(parents=True, exist_ok=True)
    if subprocess.run(LOCK + ["acquire", "studio", LOCK_OWNER, "town_sites.py: sampling natural ground (read-only)"]).returncode != 0:
        sys.exit("studio lock is busy; try again when it is free")
    rows = []
    try:
        for key, name, (px, pz), r in PLANNED:
            X, Z, h, wet = sample_natural(px, pz, scratch)
            cx, cz = best_site(X, Z, h, wet, px, pz, r)
            level, sx, sz, cut_fill = fit_level(X, Z, h, wet, cx, cz, r)
            rows.append((key, name, round(cx), round(cz), r, level, sx, sz))
            print(f"{name:14s} moved {math.hypot(cx - px, cz - pz):4.0f}  level {level:6.1f}  tilt {math.hypot(sx, sz) * 100:3.1f}%"
                  f"  cut and fill {cut_fill:4.1f}", flush=True)
    finally:
        subprocess.run(LOCK + ["release", "studio", LOCK_OWNER])
        scratch.unlink(missing_ok=True)
    write_block(rows, dry)


def write_block(rows, dry=False):
    """rows: (key, name, x, z, radius, level, slope x, slope z) into WorldMap.Towns between the markers."""
    block = "".join(f'\t{key} = town("{name}", {cx}, {cz}, {r}, {level:.1f}, {sx:.4f}, {sz:.4f}),\n'
                    for key, name, cx, cz, r, level, sx, sz in rows)
    src = WORLDMAP.read_text(encoding="utf-8")
    newline = "\r\n" if "\r\n" in src else "\n"
    pattern = re.compile(r"(\t-- town_sites\.py: begin\r?\n)(.*?)(\t-- town_sites\.py: end)", re.S)
    if not pattern.search(src):
        raise SystemExit("WorldMap.luau has no town_sites.py markers")
    out = pattern.sub(lambda m: m.group(1) + block.replace("\n", newline) + m.group(3), src)
    if dry:
        print(block)
    else:
        WORLDMAP.write_text(out, encoding="utf-8", newline="")
        print(f"wrote {len(rows)} towns into {WORLDMAP.relative_to(REPO)}")


if __name__ == "__main__":
    main()
