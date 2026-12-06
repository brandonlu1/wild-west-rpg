"""Renders review spots with preview_scene.py and joins them into one sheet.

    python render_previews.py <review dir> <textures subdir> <renders subdir> [quick] [only=spot,spot]

<review dir> holds regions/<region>.json, the textures subdir (textures.py output) and
anime_sky.png (sky.py); renders land in <review dir>/<renders subdir>/.
"""
import json
import math
import random
import subprocess
import sys
from pathlib import Path

from PIL import Image

BLENDER = r"C:\Program Files\Blender Foundation\Blender 5.1\blender.exe"
SCENE_SCRIPT = Path(__file__).with_name("preview_scene.py")

# live regions: centre x, z in Roblox world studs, sampled by sample_region.py
LIVE_REGIONS = {
    "hollow_mesa": (-902, -1400),
    "crater_salt": (2300, -1000),
    "north_range": (4200, -5200),
    "red_rock": (5980, -4000),
    "red_fork": (-3150, 0),
    "hollow_mesa_live": (-902, -1400),  # sampled 2026-12-06, after the voxel mesas round it became models  # the Red Fork through cattle country; river_shore_preview.py styles it (red_fork_styled)
}
REGION_SIZE, REGION_SAMPLES = 3072, 768  # 4 studs a sample, the voxel size
SYNTHETIC_REGIONS = {"path_test": "", "desert_test": " --desert", "lake_test": " --desert --lake",
                     "beach_test": " --lake --beach --no-road"}  # path_test.py flags


def mesa_over_voxels(seed, x, z, hx, hz, height):
    """A model mesa standing where territory.luau's voxel mesa (MESAS entry) is, a little wider so it
    covers it; the preview raises it to clear the voxel top."""
    return {"kind": "mesa", "seed": seed, "half": [hx * 1.08, hz * 1.08], "height": height,
            "palette": "sandstone", "x": x, "z": z, "yaw": 0.0, "cover_voxels": True}


def asset_mesa(x, z, level_half, scale, yaw=0.0):
    """The RedMesa rock-kit asset (mountains.py) standing where a live voxel mesa is (centre and
    level_half measured from the live terrain); the ground under it is levelled first."""
    return {"kind": "asset", "glb": "landform/RedMesa.glb", "x": x, "z": z, "yaw": yaw, "scale": scale,
            "level_half": level_half}


KIT = "landform/CliffKit.glb"  # mountains.py only=CliffWall,...,GranitePeak,RedMesa export
HEIGHTS_KIT = "landform/CliffHeights.glb"  # mountains.py only=CliffWall,CliffWallMid,...,CliffEndRightLow,BeachStones export
SAND_KIT = "landform/Kit2.glb"  # every piece with the smooth sand slopes, both peaks (round-2 review)
PEAKS_KIT = "landform/PeaksFix.glb"  # both peaks with the ledge sand cut at its ledge (in Kit2 it stuck out as plates)
CANYON_HALF = 140.0  # studs from the canyon road to each wall: their aprons need ~80 each
MODULE_STEP = 88.0  # studs between wall modules (their cliff line is 96, so neighbours overlap and seams hide)


def road_x(z):
    """path_test.py's road, the canyon floor in the demo."""
    return -40 + 60 * math.sin(z / 170.0) + 1.1 * max(0.0, z - 80)


CHAIN_JITTER = (0.85, 1.2, 6.0, 0.1)  # height scale range, in/out studs, yaw radians: a chain must not read as a wall


def chain(piece, line, toward, height_scale=1.0, seed=1, ends=("CliffEndRight", "CliffEndLeft"), taper=(True, True), glb=KIT):
    """Wall modules every MODULE_STEP along a polyline in plan, each turned so its cliff faces the
    point toward(x, z) returns, varied in height, set and angle, tapering at its ends. This is how
    a canyon, cliff edge or coastline is laid in game. ends: (dies away toward -X, toward +X), or None.
    taper: (first end, last end); a chain that steps into a chain of another height does not taper there."""
    rng = random.Random(seed)
    seg_len = [math.hypot(x1 - x0, z1 - z0) for (x0, z0), (x1, z1) in zip(line, line[1:])]
    total, out, s = sum(seg_len), [], MODULE_STEP / 2
    while s < total:
        i, rest = 0, s
        while rest > seg_len[i]:
            rest -= seg_len[i]
            i += 1
        (x0, z0), (x1, z1) = line[i], line[i + 1]
        t = rest / seg_len[i]
        tx, tz = (x1 - x0) / seg_len[i], (z1 - z0) / seg_len[i]
        x, z = x0 + (x1 - x0) * t, z0 + (z1 - z0) * t
        nx, nz = tz, -tx
        ax, az = toward(x, z)
        if nx * (ax - x) + nz * (az - z) < 0:
            nx, nz = -nx, -nz
        lo, hi, shift, turn = CHAIN_JITTER
        offset = rng.uniform(-shift, shift)
        # a module faces its -Z: Roblox yaw a turns -Z to (-sin a, -cos a) and +X to (cos a, -sin a)
        yaw = math.atan2(-nx, -nz) + rng.uniform(-turn, turn)
        out.append({"kind": "asset", "glb": glb, "piece": piece, "x": x + nx * offset, "z": z + nz * offset, "yaw": yaw,
                    "scale": [1.0, height_scale * rng.uniform(lo, hi), 1.0], "along": (tx, tz)})
        s += MODULE_STEP
    if ends and len(out) > 2:
        for spec, backward in [end for end, keep in zip(((out[0], True), (out[-1], False)), taper) if keep]:
            plus_x_forward = math.cos(spec["yaw"]) * spec["along"][0] - math.sin(spec["yaw"]) * spec["along"][1] > 0
            dies_plus_x = plus_x_forward != backward  # the low end points out of the chain
            spec["piece"] = ends[1] if dies_plus_x else ends[0]
    for spec in out:
        del spec["along"]
    return out


def lake_shore(a0, a1, steps=24):
    lx, lz, rx, rz = 230.0, 0.0, 200.0, 330.0  # path_test.py LAKE
    return [(lx + rx * math.cos(a), lz + rz * math.sin(a)) for a in (a0 + (a1 - a0) * i / steps for i in range(steps + 1))]


SHORE_INSET = 10.0  # studs a shore cliff's face stands out in the water, so its back mass hides the bank


def lake_shore_deg(a0, a1, out=0.0):
    """path_test.py's lake shore from a0 to a1 degrees, `out` studs beyond it (negative: in the water)."""
    steps = max(4, round(abs(a1 - a0) / 4))
    return [shore_point(a0 + (a1 - a0) * i / steps, out) for i in range(steps + 1)]


def shore_point(a_deg, out):
    """A point `out` studs beyond the lake's shore (negative: into the water) at angle a_deg."""
    lx, lz, rx, rz = 230.0, 0.0, 200.0, 330.0  # path_test.py LAKE
    a = math.radians(a_deg)
    nx, nz = math.cos(a) / rx, math.sin(a) / rz
    n = math.hypot(nx, nz)
    return lx + rx * math.cos(a) + nx / n * out, lz + rz * math.sin(a) + nz / n * out


def toward_lake(x, z):
    return 230.0, 0.0


def beach_stones(seed, a0=240.0, a1=330.0):
    """BeachStones clusters along path_test.py's beach, most near the waterline, a few higher up."""
    rng, out, a = random.Random(seed), [], a0
    while a < a1:
        x, z = shore_point(a, rng.uniform(2.0, 14.0) if rng.random() < 0.7 else rng.uniform(30.0, 70.0))
        out.append({"kind": "asset", "glb": HEIGHTS_KIT, "piece": "BeachStones", "x": x, "z": z, "yaw": rng.uniform(0, math.tau),
                    "scale": [rng.uniform(0.8, 1.5)] * 3})
        a += rng.uniform(5.0, 11.0)
    return out


# A shore whose cliffs step down (tall, mid, low: user 2026-12-06 "different height cliffs") and end on a beach.
SHORE_STEPS = (  # piece, end pieces, from and to degrees round the lake (path_test.py BEACH starts at 228), taper
    ("CliffWall", ("CliffEndRight", "CliffEndLeft"), 84.0, 150.0, (True, False)),
    ("CliffWallMid", ("CliffEndRightMid", "CliffEndLeftMid"), 150.0, 192.0, (False, False)),
    ("CliffWallLow", ("CliffEndRightLow", "CliffEndLeftLow"), 192.0, 236.0, (False, True)),
)


MODEL_SETS = {
    "river_shore": "models/red_fork_shore.json",
    "hollow_ring": "models/hollow_ring.json",
    "granite_range": [
        {"kind": "asset", "glb": PEAKS_KIT, "piece": "GranitePeak", "x": -190, "z": -280, "yaw": 0.4, "scale": [1.3] * 3},
        {"kind": "asset", "glb": PEAKS_KIT, "piece": "GranitePeak", "x": 210, "z": -330, "yaw": 2.1, "scale": [1.45] * 3},
    ],
    "red_range": [
        {"kind": "asset", "glb": PEAKS_KIT, "piece": "RedPeak", "x": -190, "z": -280, "yaw": 0.9, "scale": [1.3] * 3},
        {"kind": "asset", "glb": PEAKS_KIT, "piece": "RedPeak", "x": 210, "z": -330, "yaw": 2.6, "scale": [1.45] * 3},
    ],
    "sundown": chain("CliffWall", [(x, -170.0 + 22 * math.sin(x / 95)) for x in range(-380, 400, 20)], lambda x, z: (x, 400.0),
                     1.15, seed=7, glb=SAND_KIT, ends=("CliffEndRight", "CliffEndLeft")),
    "shore": [spec for k, (piece, ends, a0, a1, taper) in enumerate(SHORE_STEPS)
              for spec in chain(piece, lake_shore_deg(a0, a1, -SHORE_INSET), toward_lake, seed=40 + k, ends=ends, taper=taper,
                                glb=HEIGHTS_KIT)]
    + beach_stones(7),
    "canyon": chain("CliffWall", [(road_x(z) - CANYON_HALF, z) for z in range(380, -400, -20)], lambda x, z: (road_x(z), z), seed=2)
    + chain("CliffWall", [(road_x(z) + CANYON_HALF, z) for z in range(380, -400, -20)], lambda x, z: (road_x(z), z), 1.15, seed=3),
    "coast": chain("CliffWall", lake_shore(math.radians(110), math.radians(250)), lambda x, z: (230.0, 0.0), seed=4),
    "mountains": [
        {"kind": "asset", "glb": KIT, "piece": "GranitePeak", "x": -150, "z": -300, "yaw": 0.4, "level_half": [230, 210]},
        {"kind": "asset", "glb": KIT, "piece": "GranitePeak", "x": 170, "z": -380, "yaw": 2.1, "scale": [1.2, 1.25, 1.2],
         "level_half": [270, 250]},
    ] + chain("GraniteWall", [(x, -60.0 + 25 * math.sin(x / 90)) for x in range(-380, 400, 20)], lambda x, z: (x, 400.0), 0.8, seed=5, ends=None),
    # RedMesa is about 546 x 486 x 125 studs with its apron; scaled toward each live mesa's footprint and top
    "hollow_mesa_assets": [
        asset_mesa(-1026, -1606, [358, 336], [1.3, 1.12, 1.38]),
        asset_mesa(-544, -2048, [100, 254], [0.95, 1.09, 0.55], math.pi / 2),
        asset_mesa(-80, -2026, [176, 304], [1.1, 1.25, 0.75], math.pi / 2),
        asset_mesa(-72, -1252, [192, 158], [0.72, 0.9, 0.66]),
    ],
    # territory.luau MESAS inside the Hollow Mesa region, Hollow Mesa itself first (WorldMap.Caves)
    "hollow_mesa": [
        mesa_over_voxels(1, -902, -1745, 230, 200, 110),
        mesa_over_voxels(2, -536, -2051, 103, 278, 120),
        mesa_over_voxels(3, -83, -2022, 175, 307, 140),
        mesa_over_voxels(4, -69, -1256, 190, 161, 100),
    ],
    "lineup": [
        {"kind": "mesa", "seed": 11, "half": [150, 110], "height": 95, "palette": "sandstone", "x": -170, "z": -180, "yaw": 0.3},
        {"kind": "spire", "seed": 21, "half": [18, 16], "height": 80, "palette": "sandstone", "x": 60, "z": -80, "yaw": 0.0},
        {"kind": "spire", "seed": 22, "half": [14, 13], "height": 58, "palette": "sandstone", "x": 100, "z": -110, "yaw": 1.0},
        {"kind": "spire", "seed": 23, "half": [12, 12], "height": 42, "palette": "sandstone", "x": 30, "z": -125, "yaw": 2.0},
        {"kind": "peak", "seed": 31, "half": [210, 180], "height": 240, "palette": "granite", "x": 150, "z": -380, "yaw": 0.0},
        {"kind": "peak", "seed": 32, "half": [160, 140], "height": 180, "palette": "granite", "x": -90, "z": -440, "yaw": 0.0},
    ],
}

# spot: (region, camera x,above,z, look-at x,above,z, model set or None)
SPOTS = {
    "road_player": ("path_test", "83,8,150", "-61,3,-60", None),
    "road_overview": ("path_test", "170,70,260", "-60,0,-80", None),
    "lineup": ("desert_test", "20,10,250", "-10,70,-200", "lineup"),
    "hollow_mesa_voxel": ("hollow_mesa", "-790,14,-1120", "-902,50,-1745", None),
    "hollow_mesa": ("hollow_mesa", "-790,14,-1120", "-902,50,-1745", "hollow_mesa"),
    "crater_salt": ("crater_salt", "2250,18,-350", "2419,40,-1250", None),
    "hollow_mesa_assets": ("hollow_mesa", "-790,14,-1120", "-1000,60,-1606", "hollow_mesa_assets"),
    "mesa_overview": ("hollow_mesa", "-420,70,-760", "-850,40,-1750", "hollow_mesa_assets"),
    "mesa_top_aerial": ("hollow_mesa", "-700,420,-1250", "-1026,110,-1606", "hollow_mesa_assets"),
    "mesa_top_walk": ("hollow_mesa", "-950,152,-1540", "-1200,140,-1760", "hollow_mesa_assets"),  # a player's eye on the top
    "canyon_floor": ("desert_test", f"{road_x(300):.0f},8,300", f"{road_x(-200):.0f},45,-200", "canyon"),
    "canyon_above": ("desert_test", "260,170,380", "-40,20,-120", "canyon"),
    "coast": ("lake_test", "330,10,140", "60,45,-20", "coast"),
    "shore_heights": ("beach_test", "376,40,40", "90,30,0", "shore"),
    "beach": ("beach_test", "318,7,-338", "90,14,-170", "shore"),
    "granite_range": ("desert_test", "0,10,330", "0,130,-260", "granite_range"),
    "red_range": ("desert_test", "0,10,330", "0,130,-260", "red_range"),
    "sundown": ("desert_test", "60,8,180", "-60,50,-170", "sundown"),
    "hollow_ring": ("hollow_mesa_live", "-260,480,-1060", "-902,60,-1760", "hollow_ring"),
    "hollow_ring_near": ("hollow_mesa_live", "-450,12,-1660", "-902,67,-1760", "hollow_ring"),
    "river_before": ("red_fork", "-3410,12,860", "-3470,2,1180", None),
    "river_after": ("red_fork_styled", "-3410,12,860", "-3470,2,1180", "river_shore"),
    "river_above": ("red_fork_styled", "-3170,140,760", "-3450,0,1180", "river_shore"),
    "mountains": ("desert_test", "0,10,330", "0,90,-220", "mountains"),
}


def how_to_make(region, path):
    if region in LIVE_REGIONS:
        x, z = LIVE_REGIONS[region]
        return f"python -X utf8 sample_region.py {x} {z} {REGION_SIZE} {REGION_SAMPLES} {path}"
    return f"python path_test.py {path}{SYNTHETIC_REGIONS[region]}"


def main():
    review = Path(sys.argv[1]).resolve()
    textures, renders = review / sys.argv[2], review / sys.argv[3]
    flags = sys.argv[4:]
    quick = "quick" in flags
    only = next((f.split("=", 1)[1].split(",") for f in flags if f.startswith("only=")), list(SPOTS))
    unknown = [s for s in only if s not in SPOTS]
    if unknown:
        raise ValueError(f"unknown spots {unknown}; have {list(SPOTS)}")
    sky = review / "anime_sky.png"
    if not sky.exists():
        raise FileNotFoundError(f"no painted sky; make it with: python sky.py {sky}")
    renders.mkdir(exist_ok=True)
    (review / "models").mkdir(exist_ok=True)
    outputs = []
    for spot in only:
        region_name, cam, look_at, model_set = SPOTS[spot]
        region = review / "regions" / f"{region_name}.json"
        if not region.exists():
            raise FileNotFoundError(f"no region {region_name}; make it with: {how_to_make(region_name, region)}")
        out = renders / f"{spot}{'_quick' if quick else ''}.png"
        cmd = [BLENDER, "--background", "--factory-startup", "--python", str(SCENE_SCRIPT), "--",
               str(region), str(textures), str(out), cam, look_at, f"sky={sky}"]
        if model_set:
            models = review / "models" / f"{model_set}.json"
            chosen = MODEL_SETS[model_set]
            if isinstance(chosen, str):  # a model set a preview tool wrote (river_shore_preview.py)
                chosen = json.loads((review / chosen).read_text())
            specs = [dict(s, glb=str(review / s["glb"])) if "glb" in s else s for s in chosen]
            missing = [s["glb"] for s in specs if "glb" in s and not Path(s["glb"]).exists()]
            if missing:
                raise FileNotFoundError(f"no asset {missing[0]}; make it with: blender.exe --background --factory-startup "
                                        f"--python tools/terrain/mountains.py -- {missing[0]} only=RedMesa export")
            models.write_text(json.dumps(specs))
            cmd.append(f"models={models}")
        if quick:
            cmd.append("quick")
        run = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
        lines = run.stdout.splitlines() + run.stderr.splitlines()
        problems = [ln for ln in lines if ("Traceback" in ln or "Error" in ln or "NO TEXTURE" in ln)
                    and "HIPEW" not in ln]  # Cycles probing for an AMD driver this PC doesn't have
        if run.returncode != 0 or not out.exists():
            raise RuntimeError(f"{spot} failed:\n" + "\n".join(problems or lines[-15:]))
        for ln in problems:
            print(f"{spot}: {ln}")
        outputs.append(out)
        print("rendered", out.name, flush=True)

    ims = [Image.open(p) for p in outputs]
    w, h = ims[0].size
    sheet = Image.new("RGB", (w * 2, h * ((len(ims) + 1) // 2)))
    for k, im in enumerate(ims):
        sheet.paste(im, ((k % 2) * w, (k // 2) * h))
    sheet.save(renders / f"sheet{'_quick' if quick else ''}.jpg", quality=85)
    print("sheet", sheet.size)


if __name__ == "__main__":
    main()
