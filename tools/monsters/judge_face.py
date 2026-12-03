"""The Judge's face and ear textures, made from the user's own pictures
(user, 2026-12-02: "i downloaded lal the faces. i dont want them to be
distored or anything, just paste them in theface section, make the face
section flat too (no nose). also for the"hurt face" remove the black border.
also for the ears remove the black line by the base, so it looks like the
ears are connected to something"). My earlier drawn faces are in git history
(f4e4b74).

Inputs, kept exactly as the user gave them, in art/monsters/judge/src/:
  calm.png grin.png hurt.png   faces on transparent backgrounds
  ears.png                     both ears, on a checkerboard painted into the picture
Outputs, in art/monsters/judge/:
  face_calm.png face_grin.png face_hurt.png   the head texture per expression (1024)
  ears.png                                     both ears plus a skin strip (1024)
  judge_faces.json                             skin colour, how wide the faces are at each
                                               height, the ear outlines (read by judge.py)

Faces are pasted, never warped. All three use one scale, and each is moved so
the midpoint of its two red irises lands at EYE, so swapping faces keeps the
eyes still. Changes to the pictures: the hurt face loses its black sticker
border and is evened to the calm face's skin, and faint stray specks are
dropped. The head's skin colour is the calm face's skin, so the faces blend
into the head with no edge.

Ears: the checkerboard is cut away (a flood fill from the picture's edge,
stopped by the black outline). The outline along each ear's front edge, the
side that joins the head, is then removed. judge.py builds each ear as a thin
slab cut to that outline, front edge on the head.

Run with normal Python + Pillow + numpy (Blender's Python has no Pillow):
  python tools/monsters/judge_face.py
"""
import json
import math
import os

HERE = os.path.dirname(os.path.abspath(__file__))
ART = os.path.normpath(os.path.join(HERE, "..", "..", "art", "monsters", "judge"))
SRC = os.path.join(ART, "src")
JSON_NAME = "judge_faces.json"

# The head texture covers this box in head space (Roblox axes, R6 size: x right,
# y up from the bottom of the head). judge.py projects it straight from the
# front onto the flat face; parts of the head turned away use SKIN_CORNER.
TEX = {"x0": -0.85, "x1": 0.85, "y0": -0.05, "y1": 1.65, "size": 1024}
SKIN_CORNER = (0.004, 0.996)
EXPRESSIONS = ("calm", "grin", "hurt")
# Smaller faces, so the chin below the mouth shows as bare skin (user,
# 2026-12-02: "make his face smaller too since his chin is supposed to be
# big"). Was 1.0 (the calm face 1 head unit tall) with the eyes at 0.84.
FACE_SCALE = 0.9  # v4: "make his face slightly bigger" (was 0.8)
UNITS_PER_PX = FACE_SCALE / 1215  # the calm picture is 1,215 px from forehead tip to chin
EYE = (0.0, 0.87)          # where the midpoint of the irises lands (head units)
HURT_BORDER_PX = 15        # the hurt face's black border is ~13 px; peeling deeper bites into the face

EAR_ATLAS = 1024
EAR_CELL_H = 900           # both ears are scaled to fit this height
EAR_SKIN_UV = (0.5, 0.03)  # the skin strip under the ears: ear backs and edges
BASE_ROWS = (0.12, 0.86)   # the part of each ear's height that joins the head
DARK = 110                 # brightness below which a pixel counts as outline

# Softer shadows (user, 2026-12-02: "make the black on his face less dark ...
# a gray instead of an intense black"). The pictures' shading lifts toward
# grey: the big black fills (nose bridge, sockets, mouth) to SHADOW_GREY,
# thin outlines only to LINE_GREY so the features stay crisp, the pupils
# stay black. 0 = black left as drawn.
SHADOW_GREY = 100
LINE_GREY = 34
LINE_PX = 11               # dark shapes thinner than about twice this (source px) count as lines
PUPIL_KEEP = 1.7           # pupils kept black within this many iris radii of an iris centre
MOUTH_PX = 40              # dark pixels this close to a tooth are the mouth: kept at LINE_GREY
LIFT_CURVE = 2.0           # how fast the lift dies away toward the light tones (1 = linear)

# No shading at all (user, 2026-12-02: "remove all teh shadow in his face, so
# the gray plarts are white"): SHADING "none" keeps only the line art (thin
# dark lines), the eyes (red irises, pink whites, pupils), the teeth and the
# dark inside of the mouth; every shade tone and every big dark fill becomes
# skin. "grey" is the softer v3 look (soften), "full" the pictures as drawn.
# No shading outlines either (user, 2026-12-03: "is it possible to remove the
# outlines from the shading as well?"): SHADING "lines" drops every shadow
# fill whole, its outline too, and keeps only what was drawn as a line
# (lids, creases, mouth, smile lines), small marks standing on their own
# (the nostrils), the eyes, the teeth and the inside of the mouth. "none"
# (v4) turned each shadow fill into an outline of itself.
# The shading back, faint (user, 2026-12-03: "what if we make the shading
# light gray and pretty faint instead of gettign rid of it? it looks really
# weird right now"): SHADING "faint" is the "lines" line art over the
# pictures' own shading turned to light grey: skin darkened in step with
# the source, at most SHADE_STRENGTH (the black fills; the lavender about a
# third of that), fading out over SHADE_EDGE_PX toward each picture's edge
# so its outline never shows on the head.
SHADING = "faint"
SHADE_STRENGTH = 0.15      # "faint": the darkest shading is this much darker than skin (0.2 reads mid grey on the lit head)
SHADE_EDGE_PX = 40         # source px over which the shading fades out toward the picture's edge
FILL_PX = 21               # "lines": dark shapes thicker than about twice this (source px) are shadow fills
FILL_GROW = 7              # each fill is cut this far past its edge, so no rim of it is left
LINE_MIN_AREA = 500        # what is left of a line after the cut: pieces smaller than this (px) go
LINE_MIN_LEN = 80          # and pieces shorter than this (px): the stubby chips where a fill narrowed
BLOB_AREA = (300, 6000)    # a dark shape of this size not joined to anything (a nostril) stays whole
INK_DARK = 120             # brightness below which a pixel is part of a dark shape (lavender, 144-176, is not)
INK_PX = 9                 # ink outline width, source px
INK_GREY = 28              # the ink's brightness
SOLID_PX = 12              # a dark shape whose middle (past the outline) is thinner than ~2x this stays solid
MOUTH_INK_PX = 16          # dark pixels this close to a tooth are the inside of the mouth: solid


# ---------------------------------------------------------------- small image tools (numpy)
def _np():
    import numpy as np
    return np


def dilate(m):
    np = _np()
    H, W = m.shape
    p = np.pad(m, 1)
    out = m.copy()
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            if dx or dy:
                out |= p[1 + dy:1 + dy + H, 1 + dx:1 + dx + W]
    return out


def erode(m):
    return ~dilate(~m)


def grow(m, steps, shrink=False):
    """Dilate (or erode) by `steps`, alternating square and cross steps: an
    octagon, so a shape cut with it ends round, not square."""
    np = _np()
    m = ~m if shrink else m.copy()
    H, W = m.shape
    for i in range(steps):
        p = np.pad(m, 1)
        out = m.copy()
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if (dx or dy) and (i % 2 == 0 or dx == 0 or dy == 0):
                    out |= p[1 + dy:1 + dy + H, 1 + dx:1 + dx + W]
        m = out
    return ~m if shrink else m


def drop_small(mask, min_area, min_len=0):
    """The mask's 8-connected pieces with at least `min_area` px and a bounding
    box at least `min_len` px long on one side."""
    from collections import deque
    np = _np()
    H, W = mask.shape
    seen = np.zeros_like(mask)
    keep = np.zeros_like(mask)
    ys, xs = np.nonzero(mask)
    for y0, x0 in zip(ys.tolist(), xs.tolist()):
        if seen[y0, x0]:
            continue
        piece = []
        q = deque([(y0, x0)])
        seen[y0, x0] = True
        while q:
            y, x = q.popleft()
            piece.append((y, x))
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    yy, xx = y + dy, x + dx
                    if 0 <= yy < H and 0 <= xx < W and mask[yy, xx] and not seen[yy, xx]:
                        seen[yy, xx] = True
                        q.append((yy, xx))
        py, px = zip(*piece)
        if len(piece) >= min_area and max(max(py) - min(py), max(px) - min(px)) >= min_len:
            keep[list(py), list(px)] = True
    return keep


def box3(a):
    np = _np()
    H, W = a.shape
    p = np.pad(a, 1, mode="edge")
    return sum(p[1 + dy:1 + dy + H, 1 + dx:1 + dx + W] for dy in (-1, 0, 1) for dx in (-1, 0, 1)) / 9


def bleed(rgb, mask, steps):
    """Spread the colours at a mask's edge outward, so edge texels never sample the background."""
    np = _np()
    rgb = rgb.copy()
    have = mask.copy()
    H, W = mask.shape
    for _ in range(steps):
        p_rgb = np.pad(rgb * have[..., None], ((1, 1), (1, 1), (0, 0)))
        p_have = np.pad(have, 1).astype(np.float32)
        acc = np.zeros_like(rgb)
        cnt = np.zeros((H, W), np.float32)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if dx or dy:
                    acc += p_rgb[1 + dy:1 + dy + H, 1 + dx:1 + dx + W]
                    cnt += p_have[1 + dy:1 + dy + H, 1 + dx:1 + dx + W]
        new = (~have) & (cnt > 0)
        rgb[new] = acc[new] / cnt[new][:, None]
        have |= new
    return rgb, have


def lum(rgb):
    return rgb.mean(axis=2)


def light_median(rgb, a):
    np = _np()
    sat = rgb.max(axis=2) - rgb.min(axis=2)
    m = (a > 200) & (lum(rgb) > 215) & (sat < 30)
    return np.median(rgb[m], axis=0)


# ---------------------------------------------------------------- faces
def load_face(name):
    np = _np()
    from PIL import Image
    im = np.asarray(Image.open(os.path.join(SRC, name + ".png")).convert("RGBA")).astype(np.float32)
    rgb, a = im[..., :3].copy(), im[..., 3].copy()
    a = np.where(a < 40, 0.0, np.where(a > 200, 255.0, a))  # drop faint specks; the face itself is ~253
    return rgb, a


def peel_border(rgb, a, depth):
    """Remove a black outline running round the picture's edge: peel dark pixels
    touching the outside, at most `depth` deep, then the grey seam behind them."""
    np = _np()
    L = lum(rgb)
    gone = a < 128
    for _ in range(depth):
        ring = dilate(gone) & ~gone & (L < DARK)
        if not ring.any():
            break
        gone |= ring
    for _ in range(2):  # only the grey seam, never further into dark parts of the face
        gone |= dilate(gone) & ~gone & (L >= DARK) & (L < 200)
    return box3(np.where(gone, 0.0, 255.0))


def iris_points(rgb, a):
    """Centres of the two red irises (source px)."""
    np = _np()
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    ys_all = np.nonzero(a > 128)[0]
    top, bot = ys_all.min(), ys_all.max()
    red = (a > 128) & (r > 170) & (g < 110) & (b < 120)  # the irises; not the pink of the eye whites
    red[int(top + 0.55 * (bot - top)):] = False  # eyes are in the upper half
    ys, xs = np.nonzero(red)
    mid = np.median(xs)
    left, right = xs < mid, xs >= mid
    pl = (float(xs[left].mean()), float(ys[left].mean()))
    pr = (float(xs[right].mean()), float(ys[right].mean()))
    return pl, pr


def soften(rgb, a, irises):
    """Lift the black shading to grey: the darkest pixels become `floor` and
    the lift dies away toward the light tones (LIFT_CURVE), so skin and the
    mid shading stay as drawn. Big dark fills get SHADOW_GREY, thin lines
    and the mouth round the teeth LINE_GREY, the pupils stay black."""
    np = _np()
    L = lum(rgb)
    inside = a > 128
    dark = inside & (L < DARK)
    big = dark.copy()
    for _ in range(LINE_PX):
        big = erode(big)
    for _ in range(LINE_PX):
        big = dilate(big)
    big &= dark
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    teeth = inside & (r > 190) & (g > 160) & (b < 160) & (r - b > 45)
    mouth = teeth.copy()
    for _ in range(MOUTH_PX):
        mouth = dilate(mouth)
    big &= ~mouth
    w = big.astype(np.float32)
    for _ in range(2):
        w = box3(w)
    w *= big  # never spread onto the lines round a fill
    floor = LINE_GREY + (SHADOW_GREY - LINE_GREY) * w
    # The pupils: dark pixels close to an iris centre stay as drawn.
    H, W = L.shape
    yy, xx = np.mgrid[0:H, 0:W]
    red = inside & (r > 170) & (g < 110) & (b < 120)
    iris_r = math.sqrt(red.sum() / 2 / math.pi) if red.any() else 12.0
    for cx, cy in irises:
        near = (xx - cx) ** 2 + (yy - cy) ** 2 < (iris_r * PUPIL_KEEP) ** 2
        floor[near] = 0.0
    out = rgb + floor[..., None] * (1.0 - rgb / 255.0) ** LIFT_CURVE
    return np.where(inside[..., None], out, rgb)


def deshade(rgb, a, irises, skin):
    """Line art only: every dark shape becomes its ink outline, INK_PX wide
    (shapes thinner than twice that, like lines and nostrils, stay solid);
    the lavender shading and the inside of the big shadow fills become skin.
    The eyes (whites, irises, pupils), the teeth and the dark inside of the
    mouth keep their drawn colours."""
    np = _np()
    L = lum(rgb)
    inside = a > 128
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    region = inside & (L < INK_DARK)
    for _ in range(2):                      # opening: drop specks
        region = erode(region)
    for _ in range(2):
        region = dilate(region)
    for _ in range(2):                      # closing: fill pinholes
        region = dilate(region)
    for _ in range(2):
        region = erode(region)
    region &= inside
    # distance into the shape, outside the picture counting as shape so the
    # picture's own edge never gets a line
    solid = region | ~inside
    core = solid.copy()
    for _ in range(INK_PX):
        core = erode(core)
    ink = region & ~core
    # shapes whose middle is narrow (nostrils, thick strokes) stay solid:
    # what is left of a core after an opening of SOLID_PX is a real fill
    big = core.copy()
    for _ in range(SOLID_PX):
        big = erode(big)
    for _ in range(SOLID_PX + 2):
        big = dilate(big)
    ink |= region & core & ~big
    teeth = inside & (r > 190) & (g > 160) & (b < 160) & (r - b > 45)
    mouth = teeth.copy()
    for _ in range(MOUTH_INK_PX):
        mouth = dilate(mouth)
    red = inside & (r > 170) & (g < 110) & (b < 120)
    whites = inside & (L > 150) & (r - b > 12) & ~teeth
    H, W = L.shape
    yy, xx = np.mgrid[0:H, 0:W]
    iris_r = math.sqrt(red.sum() / 2 / math.pi) if red.any() else 12.0
    eyes = np.zeros_like(inside)
    for cx, cy in irises:
        eyes |= (xx - cx) ** 2 + (yy - cy) ** 2 < (iris_r * PUPIL_KEEP) ** 2
    ink |= region & mouth                   # the inside of the mouth stays dark
    k = ink.astype(np.float32)
    k = box3(box3(k))                       # soft edges
    out = skin[None, None, :] * (1.0 - k[..., None]) + np.array([INK_GREY] * 3, np.float32) * k[..., None]
    keep = teeth | red | whites | (eyes & (L < INK_DARK))
    for _ in range(1):
        keep = dilate(keep) & inside & ~region | keep
    out = np.where(keep[..., None], rgb, out)
    return np.where(inside[..., None], out, rgb)


def faint_shading(rgb, a, skin):
    """Skin, darkened where the picture is shaded: in step with how dark the
    source is, up to SHADE_STRENGTH, fading out toward the picture's edge."""
    np = _np()
    L = lum(rgb)
    Ls = float(skin.mean())
    d = np.clip((Ls - L) / Ls, 0.0, 1.0)
    m = a > 128
    dist = np.zeros(L.shape, np.float32)
    for _ in range(SHADE_EDGE_PX):
        dist += m
        m = erode(m)
    fade = dist / SHADE_EDGE_PX
    fade = fade * fade * (3 - 2 * fade)
    return skin[None, None, :] * (1.0 - SHADE_STRENGTH * d * fade)[..., None]


def lines_only(rgb, a, irises, skin, base=None):
    """Line art without the shading's outlines: every dark shape thicker than
    about 2 x FILL_PX (a shadow fill) goes whole, cut FILL_GROW past its edge;
    the lines it leaves behind stay unless they are specks or stubby chips;
    small marks on their own (nostrils) stay whole. The eyes (whites, irises,
    pupils), the teeth and the dark inside of the mouth keep their drawn
    colours; everything else is `base` (plain skin if none)."""
    np = _np()
    L = lum(rgb)
    inside = a > 128
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    region = inside & (L < INK_DARK)
    for _ in range(2):                      # opening: drop specks
        region = erode(region)
    for _ in range(2):
        region = dilate(region)
    for _ in range(2):                      # closing: fill pinholes
        region = dilate(region)
    for _ in range(2):
        region = erode(region)
    region &= inside
    fill = grow(grow(region, FILL_PX, shrink=True), FILL_PX + FILL_GROW)
    ink = drop_small(region & ~fill, LINE_MIN_AREA, LINE_MIN_LEN)
    ink |= drop_small(region, BLOB_AREA[0]) & ~drop_small(region, BLOB_AREA[1])
    teeth = inside & (r > 190) & (g > 160) & (b < 160) & (r - b > 45)
    mouth = teeth.copy()
    for _ in range(MOUTH_INK_PX):
        mouth = dilate(mouth)
    ink |= region & mouth                   # the inside of the mouth stays dark
    red = inside & (r > 170) & (g < 110) & (b < 120)
    whites = inside & (L > 150) & (r - b > 12) & ~teeth
    H, W = L.shape
    yy, xx = np.mgrid[0:H, 0:W]
    iris_r = math.sqrt(red.sum() / 2 / math.pi) if red.any() else 12.0
    eyes = np.zeros_like(inside)
    for cx, cy in irises:
        eyes |= (xx - cx) ** 2 + (yy - cy) ** 2 < (iris_r * PUPIL_KEEP) ** 2
    k = box3(box3(ink.astype(np.float32)))  # soft edges
    under = skin[None, None, :] if base is None else base
    out = under * (1.0 - k[..., None]) + np.array([INK_GREY] * 3, np.float32) * k[..., None]
    keep = teeth | red | whites | (eyes & (L < INK_DARK))
    keep = dilate(keep) & inside & ~region | keep
    out = np.where(keep[..., None], rgb, out)
    # the picture's soft edge is skin too: its old shading colour showed as a
    # faint ring round where the picture ended
    return np.where(inside[..., None], out, skin[None, None, :])


def paste(rgb, a, skin, eye_px):
    """Paste one face onto a skin-coloured head texture. Returns the image and,
    for every 0.01 of height, how far the face reaches from the centre line."""
    np = _np()
    from PIL import Image
    S = TEX["size"]
    k = S / (TEX["x1"] - TEX["x0"])  # texture px per head unit
    H, W = a.shape
    w, h = round(W * UNITS_PER_PX * k), round(H * UNITS_PER_PX * k)
    rgba = Image.fromarray(np.dstack([rgb, a]).clip(0, 255).astype(np.uint8), "RGBA")
    small = rgba.convert("RGBa").resize((w, h), Image.LANCZOS).convert("RGBA")  # premultiplied: no dark fringe
    cx, cy = (EYE[0] - TEX["x0"]) * k, (TEX["y1"] - EYE[1]) * k
    ox, oy = round(cx - eye_px[0] * w / W), round(cy - eye_px[1] * h / H)
    canvas = Image.new("RGBA", (S, S), tuple(int(round(c)) for c in skin) + (255,))
    canvas.alpha_composite(small, (ox, oy))
    sa = np.asarray(small)[..., 3]
    reach = {}
    for row in range(h):
        xs = np.nonzero(sa[row] > 128)[0]
        if len(xs) == 0:
            continue
        y = TEX["y1"] - (oy + row + 0.5) / k
        hw = max(abs(TEX["x0"] + (ox + xs[0] + 0.5) / k), abs(TEX["x0"] + (ox + xs[-1] + 0.5) / k))
        key = round(y, 2)
        reach[key] = max(reach.get(key, 0.0), hw)
    box = {"top": TEX["y1"] - oy / k, "bottom": TEX["y1"] - (oy + h) / k,
           "left": TEX["x0"] + ox / k, "right": TEX["x0"] + (ox + w) / k}
    return canvas.convert("RGB"), reach, box


# ---------------------------------------------------------------- ears
def cut_ears():
    """The ears picture as an ear mask: everything the flood from the edge can't reach."""
    np = _np()
    from PIL import Image, ImageDraw
    rgb = np.asarray(Image.open(os.path.join(SRC, "ears.png")).convert("RGB")).astype(np.float32)
    H, W, _ = rgb.shape
    L = lum(rgb)
    sat = rgb.max(axis=2) - rgb.min(axis=2)
    m = Image.fromarray((((L > 145) & (sat < 22)) * 255).astype(np.uint8)).copy()  # copy: Pillow 13 fills a numpy-backed image in vain
    border = [(x, 0) for x in range(W)] + [(x, H - 1) for x in range(W)] + \
             [(0, y) for y in range(H)] + [(W - 1, y) for y in range(H)]
    for xy in border:
        if m.getpixel(xy) == 255:
            ImageDraw.floodfill(m, xy, 128)
    ear = np.asarray(m) != 128
    ear = dilate(dilate(erode(erode(ear))))  # drop specks the flood couldn't reach
    return rgb, ear


def biggest_blob(mask):
    """Keep only the blob holding the mask's centre of mass (the ear), dropping specks."""
    np = _np()
    from PIL import Image, ImageDraw
    ys, xs = np.nonzero(mask)
    cy, cx = int(np.median(ys)), int(np.median(xs))
    if not mask[cy, cx]:  # step along the row to the nearest ear pixel
        row = np.nonzero(mask[cy])[0]
        cx = int(row[np.argmin(np.abs(row - cx))])
    img = Image.fromarray((mask * 255).astype(np.uint8)).copy()
    ImageDraw.floodfill(img, (cx, cy), 128)
    return np.asarray(img) == 128


def outline_thickness(mask, L, side):
    """Median run of outline pixels at the ear's free edge (the side opposite the base)."""
    np = _np()
    ys = np.nonzero(mask.any(axis=1))[0]
    runs = []
    for y in range(int(ys[0] + 0.35 * (ys[-1] - ys[0])), int(ys[0] + 0.65 * (ys[-1] - ys[0])), 4):
        xs = np.nonzero(mask[y])[0]
        x, step = (xs[0], 1) if side == "right" else (xs[-1], -1)
        n = 0
        while mask[y, x + n * step] and L[y, x + n * step] < DARK:
            n += 1
        runs.append(n)
    return int(np.median(runs))


def remove_base_line(mask, L, side, th):
    """Take the outline off the edge that joins the head. Returns that edge, (y, x) per row."""
    np = _np()
    ys = np.nonzero(mask.any(axis=1))[0]
    y0, y1 = ys[0], ys[-1]
    base = []
    for y in range(int(y0 + BASE_ROWS[0] * (y1 - y0)), int(y0 + BASE_ROWS[1] * (y1 - y0)) + 1):
        xs = np.nonzero(mask[y])[0]
        if len(xs) == 0:
            continue
        x, step = (xs[-1], -1) if side == "right" else (xs[0], 1)

        def strip(limit, test):
            nonlocal x
            n = 0
            while n < limit and mask[y, x] and test(L[y, x]):
                mask[y, x] = False
                x += step
                n += 1
        strip(3, lambda v: DARK <= v < 215)  # soft fringe outside the line
        strip(th + 4, lambda v: v < DARK)    # the line
        strip(3, lambda v: v < 200)          # soft seam inside it
        base.append((y, x))
    return base


def trace(mask):
    """Outer boundary of a blob, in order (Moore neighbour tracing)."""
    np = _np()
    H, W = mask.shape
    ys, xs = np.nonzero(mask)
    i = np.lexsort((xs, ys))[0]
    sx, sy = int(xs[i]), int(ys[i])
    N = [(-1, 0), (-1, -1), (0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1)]

    def fg(x, y):
        return 0 <= x < W and 0 <= y < H and bool(mask[y, x])
    out = [(sx, sy)]
    cx, cy, b = sx, sy, 0
    first = None
    for _ in range(8 * mask.size):
        move = None
        for j in range(1, 9):
            d = (b + j) % 8
            nx, ny = cx + N[d][0], cy + N[d][1]
            if fg(nx, ny):
                pd = (b + j - 1) % 8
                b = N.index((cx + N[pd][0] - nx, cy + N[pd][1] - ny))
                move = (nx, ny)
                break
        if move is None:
            break
        if first is None:
            first = move
        elif (cx, cy) == (sx, sy) and move == first:
            break
        cx, cy = move
        out.append(move)
    if len(out) > 1 and out[-1] == (sx, sy):
        out.pop()
    return out


def simplify(pts, eps):
    """Douglas-Peucker on a closed outline."""
    def dp(chain):
        keep = [True] + [False] * (len(chain) - 2) + [True]
        stack = [(0, len(chain) - 1)]
        while stack:
            a, b = stack.pop()
            (ax, ay), (bx, by) = chain[a], chain[b]
            L = math.hypot(bx - ax, by - ay) or 1e-9
            best, bi = -1.0, -1
            for k in range(a + 1, b):
                px, py = chain[k]
                d = abs((bx - ax) * (ay - py) - (ax - px) * (by - ay)) / L
                if d > best:
                    best, bi = d, k
            if best > eps:
                keep[bi] = True
                stack += [(a, bi), (bi, b)]
        return [p for p, k in zip(chain, keep) if k]
    far = max(range(len(pts)), key=lambda k: (pts[k][0] - pts[0][0]) ** 2 + (pts[k][1] - pts[0][1]) ** 2)
    a = dp(pts[:far + 1])
    b = dp(pts[far:] + [pts[0]])
    return a[:-1] + b[:-1]


def build_ears(skin, debug_dir=None):
    np = _np()
    from PIL import Image
    rgb, ear = cut_ears()
    H, W = ear.shape
    L = lum(rgb)
    halves = {"right": ear.copy(), "left": ear.copy()}  # his right ear is the picture's left one
    halves["right"][:, W // 2:] = False
    halves["left"][:, :W // 2] = False
    base_side = {"right": "right", "left": "left"}       # the picture's left ear joins the head on its right side
    crops, bases = {}, {}
    for key in halves:
        m = halves[key] = biggest_blob(halves[key])
        th = outline_thickness(m, L, base_side[key])
        bases[key] = remove_base_line(m, L, base_side[key], th)
        m &= dilate(erode(m))  # smooth the cut a touch
        ys, xs = np.nonzero(m)
        x0, x1, y0, y1 = xs.min() - 6, xs.max() + 7, ys.min() - 6, ys.max() + 7
        crops[key] = (x0, y0, x1, y1, th)
        halves[key] = m
    sc = min(EAR_CELL_H / max(c[3] - c[1] for c in crops.values()),
             (EAR_ATLAS // 2 - 16) / max(c[2] - c[0] for c in crops.values()))  # one scale for both, fits its half

    atlas = Image.new("RGB", (EAR_ATLAS, EAR_ATLAS), tuple(int(round(c)) for c in skin))
    out = {"texture": "ears.png", "skin_uv": list(EAR_SKIN_UV)}
    debug = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    for cell, key in enumerate(("right", "left")):
        x0, y0, x1, y1, th = crops[key]
        m = halves[key][y0:y1, x0:x1]
        col, near = bleed(rgb[y0:y1, x0:x1], m, 12)
        col[~near] = skin  # no checkerboard left anywhere in the texture
        w, h = round((x1 - x0) * sc), round((y1 - y0) * sc)
        ox = cell * (EAR_ATLAS // 2) + (EAR_ATLAS // 2 - w) // 2
        oy = 20
        col_img = Image.fromarray(col.clip(0, 255).astype(np.uint8), "RGB").resize((w, h), Image.LANCZOS)
        m_img = Image.fromarray((m * 255).astype(np.uint8), "L").resize((w, h), Image.LANCZOS)
        atlas.paste(col_img, (ox, oy))
        ms = np.asarray(m_img) > 127
        poly = simplify(trace(ms), 1.2)
        base = [((y - y0) * sc, (x - x0) * sc) for y, x in bases[key]]
        out[key] = {
            "base_side": base_side[key],
            "h_px": h,
            "w_px": w,
            "poly": [[float(x), float(y), (ox + x + 0.5) / EAR_ATLAS, 1 - (oy + y + 0.5) / EAR_ATLAS] for x, y in poly],
            "base": [[round(y, 2), round(x, 2)] for y, x in base[::4]],
            "outline_px": th,
        }
        if debug_dir:
            d = np.zeros((H, W, 4), np.uint8)
            d[..., :3] = rgb.clip(0, 255).astype(np.uint8)
            d[..., 3] = halves[key] * 255
            debug.alpha_composite(Image.fromarray(d, "RGBA"))
    atlas.save(os.path.join(ART, "ears.png"))
    if debug_dir:
        debug.save(os.path.join(debug_dir, "ears_cut.png"))
    return out


# ---------------------------------------------------------------- main
def main(debug_dir=None):
    faces = {n: load_face(n) for n in EXPRESSIONS}
    skin = light_median(*faces["calm"])
    rgb, a = faces["hurt"]
    a = peel_border(rgb, a, HURT_BORDER_PX)
    rgb = (rgb * (skin / light_median(rgb, a))).clip(0, 255)
    faces["hurt"] = (rgb, a)

    data = {"skin": [int(round(c)) for c in skin], "units_per_px": UNITS_PER_PX, "eye": list(EYE), "faces": {}}
    reach = {}
    for name, (rgb, a) in faces.items():
        pl, pr = iris_points(rgb, a)
        mid = ((pl[0] + pr[0]) / 2, (pl[1] + pr[1]) / 2)
        if SHADING == "faint":
            rgb = lines_only(rgb, a, (pl, pr), skin, faint_shading(rgb, a, skin))
        elif SHADING == "lines":
            rgb = lines_only(rgb, a, (pl, pr), skin)
        elif SHADING == "none":
            rgb = deshade(rgb, a, (pl, pr), skin)
        elif SHADING == "grey":
            rgb = soften(rgb, a, (pl, pr))
        img, r, box = paste(rgb, a, skin, mid)
        img.save(os.path.join(ART, f"face_{name}.png"))
        for y, hw in r.items():
            reach[y] = max(reach.get(y, 0.0), hw)
        data["faces"][name] = {"irises_px": [list(map(round, pl)), list(map(round, pr))],
                               "box": {k: round(v, 3) for k, v in box.items()}}
        print(f"{name}: irises {pl[0]:.0f},{pl[1]:.0f} / {pr[0]:.0f},{pr[1]:.0f}; "
              f"on the head y {box['bottom']:.3f}..{box['top']:.3f}, x {box['left']:.3f}..{box['right']:.3f}")
    data["face_halfwidth"] = [[y, round(reach[y], 4)] for y in sorted(reach)]
    data["ears"] = build_ears(skin, debug_dir)
    for key in ("right", "left"):
        e = data["ears"][key]
        print(f"ear {key}: {len(e['poly'])} outline points, outline {e['outline_px']} px, "
              f"{len(e['base'])} base samples, {e['w_px']}x{e['h_px']} px in the atlas")
    with open(os.path.join(ART, JSON_NAME), "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1)
    print("skin", data["skin"], "->", os.path.join(ART, JSON_NAME))


if __name__ == "__main__":
    import sys
    main(sys.argv[1] if len(sys.argv) > 1 else None)
