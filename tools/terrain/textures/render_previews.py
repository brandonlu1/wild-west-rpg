"""Renders every review spot with preview_scene.py and joins them into one sheet.

    python render_previews.py <review dir> [quick]

<review dir> holds regions/<spot>.json (sample_region.py) and textures/ (textures.py);
renders land in <review dir>/renders/.
"""
import subprocess
import sys
from pathlib import Path

from PIL import Image

BLENDER = r"C:\Program Files\Blender Foundation\Blender 5.1\blender.exe"
SCENE_SCRIPT = Path(__file__).with_name("preview_scene.py")

# spot: (region centre x, z, camera x,above,z, look-at x,above,z), Roblox world studs
SPOTS = {
    "hollow_mesa": ((-902, -1400), "-790,14,-1120", "-902,50,-1745"),
    "crater_salt": ((2300, -1000), "2250,18,-350", "2419,40,-1250"),
    "north_range": ((4200, -5200), "4700,25,-4450", "4300,150,-5700"),
    "red_rock": ((5980, -4000), "5700,30,-3700", "6700,100,-4200"),
}
REGION_SIZE, REGION_SAMPLES = 3072, 768  # 4 studs a sample, the voxel size


def main():
    review = Path(sys.argv[1]).resolve()
    quick = "quick" in sys.argv[2:]
    suffix = "_quick" if quick else ""
    (review / "renders").mkdir(exist_ok=True)
    outputs = []
    for spot, ((centre_x, centre_z), cam, look) in SPOTS.items():
        region = review / "regions" / f"{spot}.json"
        if not region.exists():
            raise FileNotFoundError(f"no sample for {spot}; make it with: python -X utf8 sample_region.py "
                                    f"{centre_x} {centre_z} {REGION_SIZE} {REGION_SAMPLES} {region}")
        out = review / "renders" / f"{spot}{suffix}.png"
        cmd = [BLENDER, "--background", "--factory-startup", "--python", str(SCENE_SCRIPT), "--",
               str(review / "regions" / f"{spot}.json"), str(review / "textures"), str(out), cam, look]
        if quick:
            cmd.append("quick")
        run = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
        problems = [ln for ln in run.stdout.splitlines() + run.stderr.splitlines()
                    if "Traceback" in ln or "Error:" in ln or "NO TEXTURE" in ln]
        if run.returncode != 0 or not out.exists():
            raise RuntimeError(f"{spot} failed:\n" + "\n".join(problems or run.stderr.splitlines()[-15:]))
        for ln in problems:
            print(f"{spot}: {ln}")
        outputs.append(out)
        print("rendered", out.name, flush=True)

    ims = [Image.open(p) for p in outputs]
    w, h = ims[0].size
    sheet = Image.new("RGB", (w * 2, h * ((len(ims) + 1) // 2)))
    for k, im in enumerate(ims):
        sheet.paste(im, ((k % 2) * w, (k // 2) * h))
    sheet.save(review / "renders" / f"sheet{suffix}.jpg", quality=85)
    print("sheet", sheet.size)


if __name__ == "__main__":
    main()
