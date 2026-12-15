"""Item pictures for the UI: each item's render, cut for upload, and the table the game reads them from.

The popups show an item's real model big and in the middle (user, 2026-12-14), on the "Popups, restyled from the
shell" canvas: https://claude.ai/artifact/3bFq7GzCpsjUaiPfuXtDg4.

  blender -b --factory-startup -P tools/items/render_items.py -- --out <renders dir>
      renders <key>.png per item on a clear background
  python -E -P tools/items/item_art.py cut <renders dir>
      writes art/items/<key>.png: trimmed to the item, at most LONGEST px, with a soft drop shadow under it
  python -E -P tools/items/item_art.py luau
      writes Client/Ui/ItemArt.luau from art/items/uploaded.json ({"<key>": asset id})

Keys are Tables/Items keys; luau refuses any other. The shadow is drawn into the picture because Roblox can't blur
an image, and the item stays centred in its picture so a stage can centre it by its box.
"""
import json
import math
import re
import sys
from pathlib import Path

from PIL import Image, ImageFilter

REPO = Path(__file__).resolve().parents[2]
OUT = REPO / "art" / "items"
UPLOADED = OUT / "uploaded.json"
ITEMS = REPO / "src" / "ReplicatedStorage" / "Shared" / "Tables" / "Items.luau"
LUAU = REPO / "src" / "StarterPlayer" / "StarterPlayerScripts" / "Client" / "Ui" / "ItemArt.luau"

LONGEST = 640  # px: sharp at about 1.5x the biggest stage's picture box (432 x 200)
MARGIN = 0.04  # of the item's longer side, so soft edges aren't clipped
ALPHA_FLOOR = 8  # alpha below this counts as empty when finding the item's edges
SHADOW_DROP = 0.03  # of the longer side: how far the shadow falls below the item
SHADOW_BLUR = 0.02  # of the longer side: the blur's sigma
SHADOW_ALPHA = 0.5  # the mock's drop-shadow(0 12px 14px rgba(0, 0, 0, .5))
ITEM_KEY = re.compile(r"^\t([A-Za-z][A-Za-z0-9]*) = \{", re.MULTILINE)


def trimmed(picture):
    solid = picture.getchannel("A").point(lambda a: 255 if a >= ALPHA_FLOOR else 0)
    box = solid.getbbox()
    if box is None:
        raise SystemExit("an empty render")
    pad = round(max(box[2] - box[0], box[3] - box[1]) * MARGIN)
    return picture.crop((max(0, box[0] - pad), max(0, box[1] - pad), min(picture.width, box[2] + pad),
                         min(picture.height, box[3] + pad)))


def shadowed(picture):
    """The item over a blurred copy of its shape, dropped a little; padded evenly so the item stays centred."""
    longest = max(picture.size)
    drop = round(longest * SHADOW_DROP)
    sigma = longest * SHADOW_BLUR
    pad = math.ceil(3 * sigma) + drop
    size = (picture.width + 2 * pad, picture.height + 2 * pad)
    shape = Image.new("RGBA", picture.size, (0, 0, 0, 255))
    shape.putalpha(picture.getchannel("A").point(lambda a: round(a * SHADOW_ALPHA)))
    shadow = Image.new("RGBA", size, (0, 0, 0, 0))
    shadow.paste(shape, (pad, pad + drop))
    shadow = shadow.filter(ImageFilter.GaussianBlur(sigma))
    out = Image.new("RGBA", size, (0, 0, 0, 0))
    out.paste(picture, (pad, pad))
    return Image.alpha_composite(shadow, out)


def cut(renders):
    renders = Path(renders)
    keys = item_keys()
    OUT.mkdir(parents=True, exist_ok=True)
    pictures = sorted(renders.glob("*.png"))
    if not pictures:
        raise SystemExit(f"no renders in {renders}")
    for path in pictures:
        if path.stem not in keys:
            raise SystemExit(f"{path.name}: not a Tables/Items key")
        picture = trimmed(Image.open(path).convert("RGBA"))
        scale = min(1.0, LONGEST / max(picture.size))
        if scale < 1:
            picture = picture.resize((round(picture.width * scale), round(picture.height * scale)), Image.LANCZOS)
        picture = shadowed(picture)
        picture.save(OUT / path.name, optimize=True)
        print(f"{path.stem}: {picture.width}x{picture.height}")


def item_keys():
    return set(ITEM_KEY.findall(ITEMS.read_text(encoding="utf-8")))


def luau():
    uploaded = json.loads(UPLOADED.read_text(encoding="utf-8"))
    keys = item_keys()
    unknown = sorted(set(uploaded) - keys)
    if unknown:
        raise SystemExit(f"not Tables/Items keys: {unknown}")
    missing = sorted(key for key in uploaded if not (OUT / f"{key}.png").exists())
    if missing:
        raise SystemExit(f"uploaded but not in art/items: {missing}")
    rows = "".join(f'\t{key} = "rbxassetid://{int(uploaded[key])}",\n' for key in sorted(uploaded))
    LUAU.write_text(
        "--!strict\n"
        "-- Written by tools/items/item_art.py (luau) from art/items/uploaded.json: change that tool, not this file.\n"
        "--[[\n"
        "\tItemArt: each item's render (its real model, drawn by\n"
        "\ttools/items/render_items.py), by Tables/Items key. Popups show it big on\n"
        "\ta stage or in a tile; an item without one shows its line icon\n"
        "\t(Ui.ItemIcons).\n\n"
        "\t  ItemArt.of(key) -> string?   the image, or nil\n"
        "]]\n\n"
        "local ItemArt = {}\n\n"
        f"local IMAGES: {{ [string]: string }} = {{\n{rows}}}\n\n"
        "function ItemArt.of(key: string): string?\n"
        "\treturn IMAGES[key]\n"
        "end\n\n"
        "return table.freeze(ItemArt)\n",
        encoding="utf-8", newline="\n")
    print(f"wrote {LUAU.relative_to(REPO)} ({len(uploaded)} items)")


def main(args):
    if args[:1] == ["cut"] and len(args) == 2:
        cut(args[1])
    elif args == ["luau"]:
        luau()
    else:
        raise SystemExit(__doc__)


main(sys.argv[1:])
