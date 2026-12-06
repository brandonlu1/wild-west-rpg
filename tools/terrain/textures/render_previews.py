"""Renders review spots with preview_scene.py and joins them into one sheet.

    python render_previews.py <review dir> <textures subdir> <renders subdir> [quick] [only=spot,spot]

<review dir> holds regions/<region>.json, the textures subdir (textures.py output) and
anime_sky.png (sky.py); renders land in <review dir>/<renders subdir>/.
"""
import json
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
}
REGION_SIZE, REGION_SAMPLES = 3072, 768  # 4 studs a sample, the voxel size
SYNTHETIC_REGIONS = {"path_test": "", "desert_test": " --desert"}  # path_test.py flags


def mesa_over_voxels(seed, x, z, hx, hz, height):
    """A model mesa standing where territory.luau's voxel mesa (MESAS entry) is, a little wider so it
    covers it; the preview raises it to clear the voxel top."""
    return {"kind": "mesa", "seed": seed, "half": [hx * 1.08, hz * 1.08], "height": height,
            "palette": "sandstone", "x": x, "z": z, "yaw": 0.0, "cover_voxels": True}


MODEL_SETS = {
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
            models.write_text(json.dumps(MODEL_SETS[model_set]))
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
