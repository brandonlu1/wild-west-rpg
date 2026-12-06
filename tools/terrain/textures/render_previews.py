"""Renders review spots with preview_scene.py and joins them into one sheet.

    python render_previews.py <review dir> <textures subdir> <renders subdir> [quick] [look=genshin|valheim] [only=spot,spot]

<review dir> holds regions/<region>.json and the textures subdir (textures.py output); renders land in
<review dir>/<renders subdir>/.
"""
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

# spot: (region, camera x,above,z, look-at x,above,z)
SPOTS = {
    "road_player": ("path_test", "83,8,150", "-61,3,-60"),
    "road_overview": ("path_test", "170,70,260", "-60,0,-80"),
    "hollow_mesa": ("hollow_mesa", "-790,14,-1120", "-902,50,-1745"),
    "crater_salt": ("crater_salt", "2250,18,-350", "2419,40,-1250"),
    "north_range": ("north_range", "4700,25,-4450", "4300,150,-5700"),
    "red_rock": ("red_rock", "5700,30,-3700", "6700,100,-4200"),
}


def how_to_make(region, path):
    if region in LIVE_REGIONS:
        x, z = LIVE_REGIONS[region]
        return f"python -X utf8 sample_region.py {x} {z} {REGION_SIZE} {REGION_SAMPLES} {path}"
    return f"python path_test.py {path}"


def main():
    review = Path(sys.argv[1]).resolve()
    textures, renders = review / sys.argv[2], review / sys.argv[3]
    flags = sys.argv[4:]
    quick = "quick" in flags
    look = next((f for f in flags if f.startswith("look=")), "look=genshin")
    only = next((f.split("=", 1)[1].split(",") for f in flags if f.startswith("only=")), list(SPOTS))
    unknown = [s for s in only if s not in SPOTS]
    if unknown:
        raise ValueError(f"unknown spots {unknown}; have {list(SPOTS)}")
    renders.mkdir(exist_ok=True)
    outputs = []
    for spot in only:
        region_name, cam, look_at = SPOTS[spot]
        region = review / "regions" / f"{region_name}.json"
        if not region.exists():
            raise FileNotFoundError(f"no region {region_name}; make it with: {how_to_make(region_name, region)}")
        out = renders / f"{spot}{'_quick' if quick else ''}.png"
        cmd = [BLENDER, "--background", "--factory-startup", "--python", str(SCENE_SCRIPT), "--",
               str(region), str(textures), str(out), cam, look_at, look] + (["quick"] if quick else [])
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
