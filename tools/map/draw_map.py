"""Draw the Map page's pictures of the territory and write the table the game reads them from.

  python -E -P tools/map/draw_map.py draw <sample dir>
      writes art/ui/map/ from a sample made by sample_terrain.luau: the painted picture as TILES_ACROSS x
      TILES_ACROSS tiles (Roblox keeps a picture at 1024 px at most), the Dead Man's Zone overlay, and where
      that overlay sits (zone.json)
  python -E -P tools/map/draw_map.py luau
      writes Client/Ui/MapArt.luau from art/ui/map/uploaded.json ({"<picture stem>": asset id})

The look is the painted map of the Map page canvas (https://claude.ai/artifact/2JiwUJH8WtDAsbKcqECzJ5):
north up, lit from the north-west, roads, rail, Dustwater, forests and the edge ranges' peaks.
"""
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

REPO = Path(__file__).resolve().parents[2]
OUT = REPO / "art" / "ui" / "map"
UPLOADED = OUT / "uploaded.json"
ZONE_JSON = OUT / "zone.json"
LUAU = REPO / "src" / "StarterPlayer" / "StarterPlayerScripts" / "Client" / "Ui" / "MapArt.luau"

SIZE_PX = 2048
TILES_ACROSS = 2
TILE_PX = SIZE_PX // TILES_ACROSS
ZONE_PX = 512  # the overlay is drawn soft and small: it shows from about 130 to 650 px wide
ZONE_PAD = 8  # px kept clear round the outline
ZONE_COLOUR = (255, 97, 89)
ZONE_FILL_ALPHA = 30
ZONE_LINE_PX, ZONE_DASH_PX, ZONE_GAP_PX = 4, 16, 11
SUPER = 2  # line work is drawn this much larger, then scaled down
SEED = 1881

# Dustwater's Main Street and track, studs (Shared/Tables/WorldMap Towns.Dustwater and TownGrid.RAILWAY).
STREET = (-156, 218, 68)
RAIL = (100, 1024, -150)


def load_sample(folder):
    """The terrain sample every drawing step reads."""
    global INFO, N, X0, Z0, STUDS, HEIGHTS, MATERIALS, NAMES, RNG
    INFO = json.loads((folder / "info.json").read_text(encoding="utf-8"))
    N, X0, Z0, STUDS = INFO["n"], INFO["x0"], INFO["z0"], INFO["size"]
    HEIGHTS = np.fromfile(folder / "heights.bin", "<i2").reshape(N, N).astype(np.float32) / 8
    MATERIALS = np.fromfile(folder / "materials.bin", "u1").reshape(N, N)
    NAMES = INFO["materials"]
    RNG = np.random.default_rng(SEED)


def mask(name):
    return MATERIALS == NAMES.index(name) if name in NAMES else np.zeros(MATERIALS.shape, bool)


def blur(array, sigma):
    """Separable Gaussian blur of a float array (PIL cannot blur float images)."""
    reach = max(1, int(sigma * 3))
    kernel = np.exp(-0.5 * (np.arange(-reach, reach + 1) / sigma) ** 2).astype(np.float32)
    kernel /= kernel.sum()
    out = array.astype(np.float32)
    for axis in (0, 1):
        padded = np.pad(out, [(reach, reach) if a == axis else (0, 0) for a in (0, 1)], mode="edge")
        summed = np.zeros_like(out)
        for i, weight in enumerate(kernel):
            summed += weight * padded.take(range(i, i + out.shape[axis]), axis=axis)
        out = summed
    return out


def resize(array, size=SIZE_PX):
    return np.asarray(Image.fromarray(array.astype(np.float32), "F").resize((size, size), Image.BICUBIC))


def smooth_classes(names, softness):
    """The sample's dithered materials as clean shapes: each material's blurred share, the largest wins."""
    shares = []
    for name in names:
        share = mask(name)
        if name == "Sand":
            share = share | mask("Pavement") | mask("Asphalt")  # road beds read as the ground round them
        shares.append(resize(blur(share.astype(np.float32), softness)))
    return np.argmax(np.stack(shares), axis=0)


def to_px(x, z, scale=SIZE_PX):
    return (x - X0) / STUDS * scale, (z - Z0) / STUDS * scale


def noise_field(cells, strength):
    small = RNG.random((cells, cells)).astype(np.float32)
    return (resize(small) - 0.5) * strength


def slopes(height):
    step = STUDS / SIZE_PX
    gz, gx = np.gradient(height, step)
    return gx, gz


def line_layer(draw_fn):
    """A transparent layer drawn at SUPER size and scaled down, so lines come out smooth."""
    layer = Image.new("RGBA", (SIZE_PX * SUPER, SIZE_PX * SUPER), (0, 0, 0, 0))
    draw_fn(ImageDraw.Draw(layer), SIZE_PX * SUPER)
    return layer.resize((SIZE_PX, SIZE_PX), Image.LANCZOS)


def path_px(points, scale):
    return [to_px(x, z, scale) for x, z in points]


def wiggle(points, step, amount, seed):
    """A road's straight legs as a trail: resampled and nudged sideways."""
    rng = np.random.default_rng(seed)
    out = [points[0]]
    for (ax, az), (bx, bz) in zip(points, points[1:]):
        length = math.hypot(bx - ax, bz - az)
        count = max(2, int(length / step))
        nx, nz = -(bz - az) / length, (bx - ax) / length
        phase = rng.uniform(0, 6.28)
        for i in range(1, count + 1):
            t = i / count
            off = math.sin(t * length / 260 + phase) * amount * math.sin(math.pi * t)
            out.append((ax + (bx - ax) * t + nx * off, az + (bz - az) * t + nz * off))
    return out


def dashes(draw, points, colour, width, on, off):
    carried, drawing = 0.0, True
    for (ax, ay), (bx, by) in zip(points, points[1:]):
        length = math.hypot(bx - ax, by - ay)
        done = 0.0
        while done < length:
            step = min(length - done, (on if drawing else off) - carried)
            if drawing:
                t0, t1 = done / length, (done + step) / length
                draw.line([(ax + (bx - ax) * t0, ay + (by - ay) * t0), (ax + (bx - ax) * t1, ay + (by - ay) * t1)],
                          fill=colour, width=width)
            done += step
            carried += step
            if carried >= (on if drawing else off) - 1e-6:
                carried, drawing = 0.0, not drawing


def river_shapes(draw, scale, colour, grow):
    unit = scale / STUDS
    for river in INFO["rivers"]:
        points = path_px(river["pts"], scale)
        for i in range(len(points) - 1):
            width = max(2.0, (river["hw"][i] * 1.5 + grow) * unit)
            draw.line([points[i], points[i + 1]], fill=colour, width=int(width))
            x, y = points[i + 1]
            draw.ellipse([x - width / 2, y - width / 2, x + width / 2, y + width / 2], fill=colour)


def rail_and_street(draw, scale, ink, street):
    unit = scale / STUDS
    x0, y = to_px(STREET[0], STREET[2], scale)
    x1, _ = to_px(STREET[1], STREET[2], scale)
    draw.line([(x0, y), (x1, y)], fill=street, width=max(4, int(34 * unit)))
    x0, y = to_px(RAIL[0], RAIL[2], scale)
    x1, _ = to_px(RAIL[1], RAIL[2], scale)
    draw.line([(x0, y), (x1, y)], fill=ink, width=max(2, int(9 * unit)))
    for x in np.arange(x0, x1, 30 * unit):
        draw.line([(x, y - 17 * unit), (x, y + 17 * unit)], fill=ink, width=max(2, int(7 * unit)))


def town_roofs(draw, scale, fill, edge):
    """Dustwater's two rows, as a map symbol along Main Street."""
    unit = scale / STUDS
    for x in range(-140, 210, 62):
        for z in (16, 122):
            cx, cy = to_px(x, z, scale)
            draw.rectangle([cx - 24 * unit, cy - 17 * unit, cx + 24 * unit, cy + 17 * unit], fill=fill,
                           outline=edge, width=max(1, int(5 * unit)))


def scatter(where, spacing):
    """Jittered grid points (picture px) that land on a boolean map."""
    for row, y in enumerate(np.arange(spacing / 2, SIZE_PX, spacing)):
        for x in np.arange(spacing / 2 + (row % 2) * spacing / 2, SIZE_PX, spacing):
            px = x + RNG.uniform(-0.34, 0.34) * spacing
            py = y + RNG.uniform(-0.34, 0.34) * spacing
            if 0 <= px < SIZE_PX and 0 <= py < SIZE_PX and where[int(py), int(px)]:
                yield px, py


def peak_shapes():
    """The kit peaks on the edge ranges (WorldMap.Peaks), back to front, each with its own ragged outline."""
    for index, peak in enumerate(sorted(INFO["peaks"], key=lambda p: p["z"])):
        rng = np.random.default_rng(index + 7)
        half = 250 * peak["scale"] / STUDS * SIZE_PX
        cx, cy = to_px(peak["x"], peak["z"])
        cy += rng.uniform(-0.18, 0.18) * half
        side = rng.choice((-1, 1))  # where the lower second summit stands
        lean = rng.uniform(-0.2, 0.2)
        tall = rng.uniform(0.85, 1.2)
        # (x, y) in half widths, left foot to right foot; the summit is point 3
        outline = [(-1.15, 0.42), (-0.82, 0.02), (-0.55, -0.12), (lean, -1.02 * tall), (0.3 + lean, -0.52 * tall),
                   (0.62, -0.5 * tall), (0.86, -0.04), (1.15, 0.42)]
        outline = [(x + rng.uniform(-0.07, 0.07), y + rng.uniform(-0.07, 0.07)) for x, y in outline]
        if side < 0:
            outline = [(-x, y) for x, y in reversed(outline)]
        summit = min(range(len(outline)), key=lambda i: outline[i][1])
        points = [(cx + x * half, cy + y * half) for x, y in outline]
        ridge = [points[summit]]  # the zigzag crest that splits the lit face from the shaded one
        top_x, top_y = outline[summit]
        for step, sway in ((0.3, -0.12), (0.55, 0.14), (0.78, -0.02), (1.0, 0.1)):
            ridge.append((cx + (top_x + sway) * half, cy + (top_y + (0.46 - top_y) * step) * half))
        yield points, summit, ridge, half, peak["model"] != "GranitePeak"


# ------------------------------------------------------------------ painted

PAINT = {
    "Sand": (224, 196, 142), "Sandstone": (190, 112, 76), "Grass": (150, 165, 92), "LeafyGrass": (112, 143, 84),
    "Rock": (142, 130, 122), "Slate": (106, 99, 106), "Basalt": (78, 66, 80), "Salt": (240, 235, 222),
    "Mud": (112, 88, 78), "Ground": (188, 152, 108),
}
PAINT_WATER = (66, 138, 156)


def painted():
    names = [n for n in PAINT if n in NAMES]
    classes = smooth_classes(names, 2.4)
    rgb = np.array([PAINT[n] for n in names], np.float32)[classes]
    height = resize(blur(HEIGHTS, 1.1))
    gx, gz = slopes(height)
    light = np.clip((gx + gz) * 0.55, -0.75, 0.75)  # lit from the north-west
    cel = np.round(light * 5) / 5 * 0.55 + light * 0.45  # banded, like cel shading
    warm = np.clip(cel, 0, None)[..., None]
    cool = np.clip(-cel, 0, None)[..., None]
    rgb = rgb + warm * (np.array([255, 238, 196], np.float32) - rgb) * 0.75
    rgb = rgb + cool * (np.array([58, 42, 74], np.float32) - rgb) * 0.8
    rgb *= (1 + np.clip((height - 20) / 900, -0.08, 0.16))[..., None]  # higher ground a touch brighter
    cliff = np.clip((np.hypot(gx, gz) - 0.85) * 1.2, 0, 1)
    rgb += (cliff * 0.55)[..., None] * (np.array([86, 46, 44], np.float32) - rgb)
    rgb += (noise_field(48, 16) + noise_field(400, 9))[..., None]  # brush mottling
    picture = Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8))

    water = resize(blur(mask("Water").astype(np.float32), 0.8))
    water_mask = Image.fromarray(((water > 0.42) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(0.8))
    rivers = line_layer(lambda d, s: river_shapes(d, s, (255, 255, 255, 255), 0))
    water_mask = ImageChops.lighter(water_mask, rivers.getchannel("A"))
    shore = water_mask.filter(ImageFilter.MaxFilter(7))
    picture.paste((236, 214, 158), mask=ImageChops.subtract(shore, water_mask))
    deep = water_mask.filter(ImageFilter.GaussianBlur(9))
    water_rgb = np.array(PAINT_WATER, np.float32) + (1 - np.asarray(deep, np.float32) / 255)[..., None] * 70
    picture.paste(Image.fromarray(np.clip(water_rgb, 0, 255).astype(np.uint8)), mask=water_mask)

    wet = np.asarray(shore) > 0

    def props(draw, scale):
        k = scale / SIZE_PX
        for i, road in enumerate(INFO["roads"]):
            points = path_px(wiggle(road, 130, 55, i), scale)
            draw.line(points, fill=(246, 222, 166, 190), width=int(7 * k), joint="curve")
            dashes(draw, points, (118, 76, 46, 255), int(3 * k), 13 * k, 9 * k)
        town_roofs(draw, scale, (176, 92, 62, 255), (74, 40, 34, 255))
        rail_and_street(draw, scale, (66, 44, 40, 255), (214, 176, 122, 255))
        forest = np.array([names[c] == "LeafyGrass" for c in range(len(names))])[classes]
        forest &= (~wet) & (np.hypot(gx, gz) < 0.7)
        for px, py in scatter(forest, 25):
            r = RNG.uniform(6.5, 9.5)
            x, y, r = px * k, py * k, r * k
            draw.ellipse([x - r * 0.5, y + r * 0.1, x + r * 1.5, y + r * 1.1], fill=(30, 40, 44, 90))
            for lift, half, colour in ((0.55, 1.0, (52, 96, 74, 255)), (-0.25, 0.8, (68, 116, 80, 255)),
                                       (-0.95, 0.58, (98, 144, 88, 255))):
                cy = y + lift * r
                draw.polygon([(x, cy - r * 1.05), (x + r * half, cy + r * 0.35), (x - r * half, cy + r * 0.35)],
                             fill=colour)
        for points, summit, ridge, half, red in peak_shapes():
            points = [(x * k, y * k) for x, y in points]
            ridge = [(x * k, y * k) for x, y in ridge]
            lit = (214, 134, 92, 255) if red else (172, 162, 160, 255)
            shade = (138, 70, 64, 255) if red else (104, 96, 114, 255)
            left, right, floor = points[0][0], points[-1][0], points[0][1]
            draw.ellipse([left, floor - half * k * 0.22, right + half * k * 0.3, floor + half * k * 0.2],
                         fill=(30, 26, 44, 70))
            draw.polygon(points[:summit + 1] + ridge[1:], fill=lit)
            draw.polygon(points[summit:] + ridge[:0:-1], fill=shade)
            cap = points[summit]
            drop = [((points[n][0] - cap[0]) * t + cap[0], (points[n][1] - cap[1]) * t + cap[1])
                    for n, t in ((summit - 1, 0.34), (summit + 1, 0.55))]
            draw.polygon([cap, drop[1], ridge[1], drop[0]],
                         fill=(240, 188, 140, 255) if red else (232, 230, 236, 255))
            draw.line(points, fill=(70, 46, 56, 230), width=max(2, int(1.8 * k)), joint="curve")

    layer = line_layer(props)
    picture.paste(layer, mask=layer)
    return picture


# ------------------------------------------------------------------ zone overlay


def zone_overlay():
    """The Dead Man's Zone: a red wash inside a dashed outline, and the studs the picture covers."""
    edge = INFO["zoneEdge"]
    xs, zs = [p[0] for p in edge], [p[1] for p in edge]
    middle_x, middle_z = (min(xs) + max(xs)) / 2, (min(zs) + max(zs)) / 2
    half = max(max(xs) - min(xs), max(zs) - min(zs)) / 2 * ZONE_PX / (ZONE_PX - 2 * ZONE_PAD)
    x0, z0 = middle_x - half, middle_z - half
    scale = ZONE_PX * SUPER / (2 * half)
    points = [((x - x0) * scale, (z - z0) * scale) for x, z in edge]
    # the colour under the clear pixels too, so filtering never fringes the edge dark
    layer = Image.new("RGBA", (ZONE_PX * SUPER, ZONE_PX * SUPER), ZONE_COLOUR + (0,))
    draw = ImageDraw.Draw(layer)
    draw.polygon(points, fill=ZONE_COLOUR + (ZONE_FILL_ALPHA,))
    dashes(draw, points + points[:1], ZONE_COLOUR + (255,), ZONE_LINE_PX * SUPER, ZONE_DASH_PX * SUPER,
           ZONE_GAP_PX * SUPER)
    picture = layer.resize((ZONE_PX, ZONE_PX), Image.LANCZOS)
    return picture, {"x0": x0, "z0": z0, "x1": x0 + 2 * half, "z1": z0 + 2 * half}


# ------------------------------------------------------------------ commands


def tile_stems():
    return [f"painted_{row}_{column}" for row in range(TILES_ACROSS) for column in range(TILES_ACROSS)]


def draw(folder):
    load_sample(folder)
    OUT.mkdir(parents=True, exist_ok=True)
    picture = painted()
    for stem, index in zip(tile_stems(), range(TILES_ACROSS ** 2)):
        row, column = divmod(index, TILES_ACROSS)
        box = (column * TILE_PX, row * TILE_PX, (column + 1) * TILE_PX, (row + 1) * TILE_PX)
        picture.crop(box).save(OUT / f"{stem}.jpg", quality=88, optimize=True)
    zone, covers = zone_overlay()
    zone.save(OUT / "zone.png", optimize=True)
    ZONE_JSON.write_text(json.dumps(covers, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(f"wrote {OUT.relative_to(REPO)}: {TILES_ACROSS ** 2} tiles and the zone overlay")


def luau():
    ids = json.loads(UPLOADED.read_text(encoding="utf-8"))
    covers = json.loads(ZONE_JSON.read_text(encoding="utf-8"))
    missing = [name for name in tile_stems() + ["zone"] if not str(ids.get(name, "")).isdigit()]
    if missing:
        raise SystemExit(f"draw_map: {UPLOADED.name} has no asset id for {', '.join(missing)}")
    tiles = "".join(f'\t\t"rbxassetid://{ids[stem]}",\n' for stem in tile_stems())
    text = (
        "--!strict\n"
        "-- Written by tools/map/draw_map.py (luau) from art/ui/map/uploaded.json: change that tool, not this file.\n"
        "-- The Map page's pictures: the whole territory in tiles (north up, row by row), and the Dead Man's Zone\n"
        "-- overlay with the studs it covers.\n"
        "\n"
        "return {\n"
        f"\ttilesAcross = {TILES_ACROSS},\n"
        "\ttiles = {\n"
        f"{tiles}"
        "\t},\n"
        "\tzone = {\n"
        f'\t\timage = "rbxassetid://{ids["zone"]}",\n'
        + "".join(f"\t\t{key} = {round(covers[key])},\n" for key in ("x0", "z0", "x1", "z1"))
        + "\t},\n"
        "}\n"
    )
    LUAU.write_text(text, encoding="utf-8", newline="\n")
    print(f"wrote {LUAU.relative_to(REPO)}")


def main(args):
    if len(args) == 2 and args[0] == "draw":
        draw(Path(args[1]))
    elif args == ["luau"]:
        luau()
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
