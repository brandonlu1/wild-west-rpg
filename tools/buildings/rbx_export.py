"""Roblox export for the Dustwater kit. Run through kit.py:

  blender --background --factory-startup --python tools/buildings/kit.py -- art/buildings export [preview] [check] [bld=A,B]

bld= exports only the named buildings (the manifest keeps the others); check stops after the overlap check.
The texture carrier is written every run with every tile, so a new carrier upload covers all buildings.

1. Bakes the Blender look into one shared texture atlas: wood strips that wrap seamlessly along the grain
   (several tones per finish), flat swatches for paint, iron and letters. Stucco and flagstone get their own
   tiling textures. Colour, normal, roughness and metalness maps go to <out>/tex.
2. Gives every face atlas UVs, splits each kit piece by surface (atlas, stucco, stone, glass), drops
   zero-area faces, and doubles single sheets (corrugated tin) so they show from both sides.
3. Checks every building for z-fighting: two same-facing surfaces in one plane that overlap.
4. Writes <out>/<Building>.glb and <out>/manifest.json (per mesh: collision role, size, place; invisible
   colliders; door and stairwell probes; the hidden furniture grids).
"""
import bpy, bmesh, math, os, json, time
import numpy as np
from mathutils import Vector

ATLAS = 1024
BAND, GUT = 40, 4                  # one wood strip: 40 px tall, 4 px kept clear top and bottom
SW = 32                            # swatch size
SWROW = ATLAS - 3 * SW             # swatches fill the top 96 rows
OVER = 0.2                         # extra length baked, then cross-faded so each strip wraps without a seam
TILE_PX = 512
BUILDINGS = ('Gunsmith', 'Saloon', 'Bank', 'Jail', 'GeneralStore', 'Tailor', 'Saddlery', 'Hotel', 'House', 'Barn',
             'Forge', 'Chapel', 'Depot', 'Halt', 'Track', 'Train')   # round 9 (12-03); `bld=Forge,Chapel` exports only those

FAMILY = {'WoodSilverV': 'silver', 'WoodSilverH': 'silver', 'Deck': 'deck', 'BrownV': 'brown', 'BrownH': 'brown',
          'BrownY': 'brown', 'DoorDark': 'dark', 'SaloonH': 'saloon', 'SaloonY': 'saloon', 'SaloonV': 'saloon',
          'LightH': 'light', 'LightY': 'light', 'SignDark': 'signdark', 'Tin': 'tin',
          # round 7 (the atlas has no room for another strip): trim in these finishes borrows the nearest strip
          'SunEvenH': 'brown', 'SunEvenY': 'brown', 'WoodSilverY': 'silver',
          # round 9 trim: the chapel's whitewash on the pale strip, its taupe trim and door on the grey one
          'ChapelWhiteH': 'light', 'ChapelWhiteY': 'light', 'ChapelTrimV': 'silver', 'ChapelTrimH': 'silver',
          'ChapelTrimY': 'silver', 'ChapelDoor': 'silver'}
ORDER = [('saloon', 3), ('light', 3), ('silver', 4), ('brown', 4), ('deck', 4), ('dark', 2), ('signdark', 1), ('tin', 2)]
NVAR = dict(ORDER)
SWATCH = {   # flat colour (sRGB), roughness, metalness
    'Ink': ('#1f1710', 0.75, 0.0), 'SignCream': ('#d7c7a0', 0.7, 0.0), 'RedInk': ('#8a2a1b', 0.7, 0.0),
    'Iron': ('#2c2826', 0.6, 0.75), 'Brass': ('#9c7a3c', 0.3, 1.0), 'Gold': ('#b28a3a', 0.35, 0.9),
    'Interior': ('#1c1713', 0.95, 0.0), 'Water': ('#1c2216', 0.08, 0.0), 'Lace': ('#e9e4d8', 0.9, 0.0),
    'Hay': ('#b99a55', 0.95, 0.0),
    # round 7, appended so the first ten keep their slots (the old buildings' UVs stay valid with the new atlas)
    'Leather': ('#55361f', 0.68, 0.0), 'LeatherDark': ('#2f1d10', 0.7, 0.0),
    'PaintWhiteV': ('#bdb4a3', 0.8, 0.0), 'PaintWhiteH': ('#bdb4a3', 0.8, 0.0),
    'BarnRedV': ('#6e2b20', 0.8, 0.0), 'BarnRedH': ('#6e2b20', 0.8, 0.0),
    # round 9, appended after round 7's
    'Coal': ('#1c1a18', 0.85, 0.0), 'CinderFloor': ('#5a4f44', 0.95, 0.0), 'Ballast': ('#7b7064', 0.95, 0.0),
    'RailTop': ('#8e8c87', 0.32, 1.0), 'LocoBlack': ('#1e1d1c', 0.5, 0.35), 'CarRoof': ('#3b3733', 0.85, 0.0),
    'Bronze': ('#6f5530', 0.38, 1.0), 'Rope': ('#9a8460', 0.95, 0.0), 'RussiaIron': ('#565c60', 0.66, 0.3),
    'LocoMaroon': ('#561c18', 0.5, 0.0),
}
TILES = {   # tiling textures: studs per repeat along u and v, pixels
    'Stucco': (12.0, 12.0, 512, 512), 'Stone': (8.0, 8.0, 512, 512),
    'SidingSaloon': (24.0, 12.0, 1024, 512), 'SidingLight': (24.0, 12.0, 1024, 512), 'SidingSilver': (24.0, 12.0, 1024, 512),
    'BattenSilver': (12.0, 24.0, 512, 1024), 'PlankDeck': (12.0, 24.0, 512, 1024), 'TinRoof': (5.04, 10.08, 256, 512),
    'SidingSun': (24.0, 12.0, 1024, 512), 'BattenRed': (12.0, 24.0, 512, 1024),
    # round 9: the chapel's whitewashed lap boards (12 rows of 1.05), its rusty sheet tin, the train's car sides
    'SidingChapel': (24.0, 12.6, 1024, 512), 'SheetTin': (12.0, 12.0, 512, 512), 'CarMaroon': (12.0, 12.0, 512, 512),
    'CarPlank': (12.0, 12.0, 512, 512), 'CarVarnish': (12.0, 12.0, 512, 512), 'Brick': (8.0, 8.0, 512, 512),
}
PROC_TILES = ('Stucco', 'Stone', 'SheetTin', 'CarMaroon', 'CarPlank', 'CarVarnish', 'Brick')   # baked straight off a flat face
TILE_GROUPS = {k.lower() for k in TILES}
SUFFIX = {'atlas': '', 'glass': '_Glass', 'neon': '_Neon', **{k.lower(): '_' + k for k in TILES}}
FLAT = False   # set by run(): flat walls collide through their own boxes


def _rows():
    rows, r = {}, 0
    for fam, n in ORDER:
        rows[fam] = [r + k * BAND for k in range(n)]
        r += n * BAND
    assert r <= SWROW, r
    return rows


ROWS = _rows()
SWSLOT = {name: (i % (ATLAS // SW), i // (ATLAS // SW)) for i, name in enumerate(SWATCH)}


def swatch_uv(name):
    c, r = SWSLOT[name]
    return ((c * SW + SW / 2) / ATLAS, (SWROW + r * SW + SW / 2) / ATLAS)


def srgb(h):
    h = h.lstrip('#')
    return [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]

# ------------------------------------------------------------------ baking


def setup_cycles(samples=16):
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    prefs = bpy.context.preferences.addons['cycles'].preferences
    try:
        prefs.compute_device_type = 'CUDA'
        prefs.get_devices()
        for d in prefs.devices:
            d.use = d.type != 'CPU'
        sc.cycles.device = 'GPU'
    except Exception:
        pass
    sc.cycles.samples = samples


def bake_plane(name, x0, x1, z0, z1, y, uv, mat, r=0.5):
    me = bpy.data.meshes.new(name)
    me.from_pydata([(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)], [], [(0, 1, 2, 3)])
    me.materials.append(mat)
    uvl = me.uv_layers.new(name='UVMap')
    u0, v0, u1, v1 = uv
    for li, q in enumerate(((u0, v0), (u1, v0), (u1, v1), (u0, v1))):
        uvl.data[li].uv = q
    a = me.attributes.new('rand', 'FLOAT', 'FACE')
    a.data[0].value = r
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def new_img(name, w, h, noncolor):
    img = bpy.data.images.new(name, width=w, height=h, alpha=False)
    if noncolor:
        img.colorspace_settings.name = 'Non-Color'
    return img


def bake(objs, img, kind):
    for ob in objs:
        for m in ob.data.materials:
            nt = m.node_tree
            node = nt.nodes.get('BakeTarget')
            if node is None:
                node = nt.nodes.new('ShaderNodeTexImage')
                node.name = 'BakeTarget'
            node.image = img
            for n in nt.nodes:
                n.select = False
            node.select = True
            nt.nodes.active = node
    bpy.ops.object.select_all(action='DESELECT')
    for ob in objs:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    kw = dict(type=kind, margin=4, use_clear=True, target='IMAGE_TEXTURES')
    if kind == 'DIFFUSE':
        kw['pass_filter'] = {'COLOR'}
    if kind == 'NORMAL':
        kw['normal_space'] = 'TANGENT'
    bpy.ops.object.bake(**kw)


def pixels(img):
    w, h = img.size
    a = np.empty(w * h * 4, np.float32)
    img.pixels.foreach_get(a)
    return a.reshape(h, w, 4)


def save_png(arr, path, noncolor):
    h, w = arr.shape[:2]
    img = new_img(os.path.basename(path), w, h, noncolor)
    img.pixels.foreach_set(np.ascontiguousarray(np.clip(arr, 0.0, 1.0), dtype=np.float32).ravel())
    img.filepath_raw = path
    img.file_format = 'PNG'
    img.save()
    return img


def wrap_x(S, W):
    """Cross-fade the extra length back over the start, so the result repeats with no seam."""
    O = S.shape[1] - W
    out = S[:, :W].copy()
    t = (np.arange(O, dtype=np.float32) / O)[None, :, None]
    out[:, :O] = S[:, W:W + O] * (1 - t) + S[:, :O] * t
    return out


def wrap2(S, W, H=None):
    return wrap_x(wrap_x(S, W).transpose(1, 0, 2), H or W).transpose(1, 0, 2)


def renorm(nm):
    v = nm[..., :3] * 2 - 1
    v /= np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-6)
    out = nm.copy()
    out[..., :3] = v * 0.5 + 0.5
    return out


def bake_all(K, tex):
    LW = K['LW']
    w = K['wood']
    fam_mat = {
        'saloon': w('BakeSaloon', 'X', K['SALOONT'], vary=0.12, streaks=0.45, dirt=False),
        'light': w('BakeLight', 'X', K['LIGHTT'], vary=0.15, streaks=0.3, dirt=False),
        'silver': w('BakeSilver', 'X', K['SILVER'], dirt=False),
        'brown': w('BakeBrown', 'X', K['BROWN'], dirt=False),
        'deck': w('BakeDeck', 'X', K['DECKT'], dirt=False),
        'dark': w('BakeDark', 'X', K['DARK'], dirt=False),
        'signdark': w('BakeSignDark', 'X', K['DARK'], '#2a2a24', 0.72, dirt=False),
        'tin': K['tin_mat'](),
    }
    TW = int(round(ATLAS * (1 + OVER)))
    L = TW / ATLAS * LW
    H = BAND * LW / ATLAS
    planes = []
    for fam, n in ORDER:
        for k in range(n):
            r0 = ROWS[fam][k]
            z0 = 40.0 + 3.0 * len(planes)
            planes.append(bake_plane(f'Bake_{fam}_{k}', 3000.0, 3000.0 + L, z0, z0 + H, 3000.0,
                                     (0.0, r0 / ATLAS, 1.0, (r0 + BAND) / ATLAS), fam_mat[fam], (k + 0.5) / n))
    got = {}
    for kind, noncolor in (('DIFFUSE', False), ('NORMAL', True), ('ROUGHNESS', True)):
        img = new_img('Strips_' + kind, TW, ATLAS, noncolor)
        t = time.time()
        bake(planes, img, kind)
        got[kind] = pixels(img)
        print(f'BAKED strips {kind} in {time.time() - t:.1f}s')
    col = np.ones((ATLAS, ATLAS, 4), np.float32)
    nrm = np.zeros_like(col)
    nrm[...] = (0.5, 0.5, 1.0, 1.0)
    rgh = np.ones_like(col) * 0.85
    rgh[..., 3] = 1.0
    met = np.zeros_like(col)
    met[..., 3] = 1.0
    for fam, n in ORDER:
        for k in range(n):
            r0 = ROWS[fam][k]
            sl = slice(r0, r0 + BAND)
            col[sl, :, :3] = wrap_x(got['DIFFUSE'][sl], ATLAS)[..., :3]
            nrm[sl] = renorm(wrap_x(got['NORMAL'][sl], ATLAS))
            rgh[sl, :, :3] = wrap_x(got['ROUGHNESS'][sl], ATLAS)[..., :1]
            if fam == 'tin':
                met[sl, :, :3] = 0.6
    for name, (hexc, ro, me) in SWATCH.items():
        c, r = SWSLOT[name]
        ys, xs = slice(SWROW + r * SW, SWROW + (r + 1) * SW), slice(c * SW, (c + 1) * SW)
        col[ys, xs, :3] = srgb(hexc)
        rgh[ys, xs, :3] = ro
        met[ys, xs, :3] = me
    col[..., 3] = 1.0
    out = {}
    for nm, arr, nc in (('atlas_color', col, False), ('atlas_normal', nrm, True), ('atlas_rough', rgh, True), ('atlas_metal', met, True)):
        out[nm] = save_png(arr, os.path.join(tex, nm + '.png'), nc)
    # tiling textures
    TT = int(round(TILE_PX * (1 + OVER)))
    MAT = K['MAT']
    proc = {'Stucco': lambda: K['stucco_mat'](),
            'Stone': lambda: K['plain']('BakeStone', '#b8a786', 0.85, bump=0.35, scale=2.0, var='#9c8b6c'),
            'SheetTin': lambda: K['sheet_tin_mat'](bake=True),
            'CarMaroon': lambda: MAT['car_maroon'], 'CarPlank': lambda: MAT['car_plank'], 'CarVarnish': lambda: MAT['car_brown'],
            'Brick': lambda: brick_for_bake(K)}
    for i, name in enumerate(PROC_TILES):
        Lt = TILES[name][0]
        m = proc[name]()
        S = Lt * (1 + OVER)
        ob = bake_plane('Bake_' + name, 5000.0 + 100 * i, 5000.0 + 100 * i + S, 50.0, 50.0 + S, 5000.0, (0.0, 0.0, 1.0, 1.0), m)
        for kind, noncolor in (('DIFFUSE', False), ('NORMAL', True)):
            img = new_img(f'{name}_{kind}', TT, TT, noncolor)
            bake([ob], img, kind)
            arr = wrap2(pixels(img), TILE_PX)
            if kind == 'NORMAL':
                arr = renorm(arr)
            arr[..., 3] = 1.0
            key = f'{name.lower()}_{"color" if kind == "DIFFUSE" else "normal"}'
            out[key] = save_png(arr, os.path.join(tex, key + '.png'), noncolor)
    if K.get('FLAT'):
        out.update(bake_board_tiles(K, tex))
    for ob in bpy.data.objects:
        if ob.name.startswith(('Bake_', 'TileSrc_')):
            ob.hide_render = True
    return out


def bake_target(name, U, V, at, frame):
    """A quad of U x V studs in front of a board patch, baked selected-to-active.
    wall: faces -y at y = -0.8 (u = x, v = z); floor: faces up at z = 0.8 (u = x, v = y)."""
    if frame == 'wall':
        P = [(0, -0.8, 0), (U, -0.8, 0), (U, -0.8, V), (0, -0.8, V)]
    else:
        P = [(0, 0, 0.8), (U, 0, 0.8), (U, V, 0.8), (0, V, 0.8)]
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(Vector(q) + at) for q in P], [], [(0, 1, 2, 3)])
    uvl = me.uv_layers.new(name='UVMap')
    for li, q in enumerate(((0, 0), (1, 0), (1, 1), (0, 1))):
        uvl.data[li].uv = q
    me.materials.append(exp_mat(name + 'Mat', (0.5, 0.5, 0.5)))
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    for a in ('visible_camera', 'visible_diffuse', 'visible_glossy', 'visible_transmission', 'visible_volume_scatter', 'visible_shadow'):
        setattr(ob, a, False)   # never shades or shadows the patch it is baked from
    return ob


def bake_sel(hp, tgt, img, kind):
    nt = tgt.data.materials[0].node_tree
    node = nt.nodes.get('BakeTarget')
    if node is None:
        node = nt.nodes.new('ShaderNodeTexImage')
        node.name = 'BakeTarget'
    node.image = img
    for n in nt.nodes:
        n.select = False
    node.select = True
    nt.nodes.active = node
    bpy.ops.object.select_all(action='DESELECT')
    for o in hp:
        o.select_set(True)
    tgt.select_set(True)
    bpy.context.view_layer.objects.active = tgt
    kw = dict(type=kind, margin=0, use_clear=True, target='IMAGE_TEXTURES', use_selected_to_active=True,
              cage_extrusion=0.0, max_ray_distance=1.6)
    if kind == 'DIFFUSE':
        kw['pass_filter'] = {'COLOR'}
    if kind == 'NORMAL':
        kw['normal_space'] = 'TANGENT'
    bpy.ops.object.bake(**kw)


def brick_for_bake(K):
    """The kit's brick with bricks exactly 1 x 1/3 stud (0.98 x 0.34 in the renders), so 8 studs hold whole bricks
    and whole pairs of rows: the 8-stud tile repeats with its mortar lines meeting."""
    m = K['brick_mat']()
    for n in m.node_tree.nodes:
        if n.type == 'TEX_BRICK':
            n.inputs['Brick Width'].default_value = 1.0
            n.inputs['Row Height'].default_value = 1.0 / 3.0
    return m


def bake_board_tiles(K, tex):
    """Siding, board-and-batten, deck planks and corrugated tin as tiling textures for the flat export: a patch
    of real boards baked onto a flat face (colour, normal, roughness, and the shadow in every groove).
    Board patches are tiled by copies (the patch repeats exactly); the tin sheet is baked long and cross-faded."""
    w, MAT = K['wood'], K['MAT']
    spec = {   # builder, frame
        'SidingSaloon': (lambda Lu, Lv: K['tile_lap']('SidingSaloon', w('TileSaloon', 'X', K['SALOONT'], vary=0.12, streaks=0.45, dirt=False),
                                                     (60.0, 60.0), Lu, Lv, 14), 'wall'),
        'SidingLight': (lambda Lu, Lv: K['tile_lap']('SidingLight', w('TileLight', 'X', K['LIGHTT'], vary=0.15, streaks=0.3, dirt=False),
                                                    (60.0, 60.0), Lu, Lv, 14), 'wall'),
        'SidingSilver': (lambda Lu, Lv: K['tile_lap']('SidingSilver', w('TileSilverH', 'X', K['SILVER'], dirt=False), (4.5, 9.0), Lu, Lv, 14), 'wall'),
        'BattenSilver': (lambda Lu, Lv: K['tile_batten']('BattenSilver', w('TileSilverV', 'Z', K['SILVER'], dirt=False), Lu, Lv), 'wall'),
        'PlankDeck': (lambda Lu, Lv: K['tile_deck']('PlankDeck', w('TileDeck', 'Y', K['DECKT'], dirt=False), Lu, Lv), 'floor'),
        'TinRoof': (lambda Lu, Lv: K['tile_tin']('TinRoof', K['tin_mat'](), Lu * (1 + OVER), Lv * (1 + OVER)), 'floor'),
        'SidingSun': (lambda Lu, Lv: K['tile_lap']('SidingSun', w('TileSun', 'X', K['SUNBURNT'], vary=0.12, streaks=0.35, dirt=False),
                                                  (60.0, 60.0), Lu, Lv, 14), 'wall'),
        'BattenRed': (lambda Lu, Lv: K['tile_batten']('BattenRed', w('TileRedV', 'Z', K['SILVER'], K['BARN_RED'], K['BARN_COVER'], dirt=False,
                                                                     vary=0.35, streaks=0.4), Lu, Lv), 'wall'),
        'SidingChapel': (lambda Lu, Lv: K['tile_lap']('SidingChapel', w('TileChapel', 'X', K['SILVER'], K['WASH'], 0.5, vary=0.45, streaks=0.4),
                                                     (7.0, 14.0), Lu, Lv, 12), 'wall'),
    }
    sc = bpy.context.scene
    if sc.world is None:
        sc.world = bpy.data.worlds.new('World')
    sc.world.light_settings.distance = 0.5   # ambient occlusion reach: the grooves between boards
    out = {}
    for i, (name, (build, frame)) in enumerate(spec.items()):
        Lu, Lv, W, H = TILES[name]
        t = time.time()
        at = Vector((6000.0 + 200.0 * i, 0.0, 100.0))
        ob = build(Lu, Lv).build()
        ob.location = at
        hp = [ob]
        wrap = name == 'TinRoof'
        if wrap:
            U, V, pw, ph = Lu * (1 + OVER), Lv * (1 + OVER), int(round(W * (1 + OVER))), int(round(H * (1 + OVER)))
        else:
            U, V, pw, ph = Lu, Lv, W, H
            for du in (-1, 0, 1):
                for dv in (-1, 0, 1):
                    if du or dv:
                        c = bpy.data.objects.new(f'{ob.name}_{du}_{dv}', ob.data)
                        bpy.context.scene.collection.objects.link(c)
                        c.location = at + (Vector((du * Lu, 0, dv * Lv)) if frame == 'wall' else Vector((du * Lu, dv * Lv, 0)))
                        hp.append(c)
            back = K['B']('TileSrc_' + name + '_Back')   # what shows through the joints
            if frame == 'wall':
                back.box(-Lu, 0.16, -Lv, 2 * Lu, 0.34, 2 * Lv, MAT['dark'], 0.0)
            else:
                back.box(-Lu, -Lv, -0.42, 2 * Lu, 2 * Lv, -0.2, MAT['dark'], 0.0)
            bo = back.build()
            bo.location = at
            hp.append(bo)
        tgt = bake_target('Bake_' + name, U, V, at, frame)
        got = {}
        for kind, nc, samples in (('DIFFUSE', False, 16), ('NORMAL', True, 16), ('ROUGHNESS', True, 16), ('AO', True, 96)):
            sc.cycles.samples = samples
            img = new_img(f'Tile{name}_{kind}', pw, ph, nc)
            bake_sel(hp, tgt, img, kind)
            got[kind] = pixels(img)
        sc.cycles.samples = 16
        if wrap:
            got = {k: wrap2(v, W, H) for k, v in got.items()}
        ao = got['AO'][..., :1]
        col = got['DIFFUSE'].copy()
        col[..., :3] *= 1.0 - 0.55 * (1.0 - ao)
        nrm = renorm(got['NORMAL'])
        rgh = got['ROUGHNESS'].copy()
        rgh[..., :3] = rgh[..., :1]
        key = name.lower()
        maps = [('color', col, False), ('normal', nrm, True), ('rough', rgh, True)]
        if name == 'TinRoof':
            met = np.full_like(col, 0.6)
            maps.append(('metal', met, True))
        for suf, arr, nc in maps:
            arr[..., 3] = 1.0
            out[f'{key}_{suf}'] = save_png(arr, os.path.join(tex, f'{key}_{suf}.png'), nc)
        print(f'BAKED tile {name} {W}x{H} in {time.time() - t:.0f}s, ao {float(ao.mean()):.2f}, colour {float(col[..., :3].mean()):.2f}')
    return out

# ------------------------------------------------------------------ splitting pieces into Roblox meshes


def classify(mname):
    base = mname.split('.')[0]
    if base in FAMILY:
        return 'atlas', ('fam', FAMILY[base])
    if base in SWATCH:
        return 'atlas', ('sw', base)
    if base in TILES:
        return base.lower(), ('tile', base)
    if base == 'Glass':
        return 'glass', ('glass',)
    if base == 'Ember':   # the forge fire: Neon in the game
        return 'neon', ('neon',)
    raise KeyError(f'no Roblox surface for material {mname}')


def newell(P):
    n = np.zeros(3)
    for i in range(len(P)):
        a, c = P[i], P[(i + 1) % len(P)]
        n += ((a[1] - c[1]) * (a[2] + c[2]), (a[2] - c[2]) * (a[0] + c[0]), (a[0] - c[0]) * (a[1] + c[1]))
    ln = np.linalg.norm(n)
    return n / ln if ln > 1e-12 else np.array((0.0, 0.0, 1.0))


def face_uvs(kind, P, q, r, LW):
    n = len(P)
    if kind[0] == 'fam':
        fam = kind[1]
        k = min(NVAR[fam] - 1, int(r * NVAR[fam]))
        r0 = ROWS[fam][k]
        q = q if q is not None else [(0.0, 0.5)] * n
        return [(u / LW, (r0 + GUT + v * (BAND - 2 * GUT)) / ATLAS) for u, v in q]
    if kind[0] in ('sw', 'tile'):
        nm = newell(P)
        # tiles: u runs along the face's level line (walls, roof slopes: boards and tin ridges keep their way),
        # v up the face; flat floors take u = x, v = y. Swatches only need some direction.
        T = np.array((1.0, 0.0, 0.0)) if abs(nm[2]) > (0.999 if kind[0] == 'tile' else 0.7) else np.cross((0.0, 0.0, 1.0), nm)
        T /= np.linalg.norm(T)
        Bt = np.cross(nm, T)
        uv = [(float(p @ T), float(p @ Bt)) for p in P]
        if kind[0] == 'tile':
            Lu, Lv = TILES[kind[1]][:2]
            return [(u / Lu, v / Lv) for u, v in uv]
        # a flat swatch: a small real patch inside the colour square (never one point, or the normal map has no direction)
        cu, cv = swatch_uv(kind[1])
        u0, v0 = min(q[0] for q in uv), min(q[1] for q in uv)
        sp = max(max(q[0] for q in uv) - u0, max(q[1] for q in uv) - v0, 1e-6)
        k = 0.6 * SW / ATLAS / sp
        return [(cu + (u - u0) * k - 0.3 * SW / ATLAS, cv + (v - v0) * k - 0.3 * SW / ATLAS) for u, v in uv]
    return [(0.0, 0.0)] * n


def attr(me, name, domain_len, width):
    a = me.attributes.get(name)
    if a is None:
        return None
    arr = np.zeros(domain_len * width, np.float32 if a.data_type != 'INT' else np.int32)
    a.data.foreach_get('vector' if width == 2 else 'value', arr)
    return arr.reshape(-1, width) if width > 1 else arr


def split_piece(ob, name, role, EXPM, LW):
    me = ob.data
    nP = len(me.polygons)
    if nP == 0:
        return []
    mi = np.zeros(nP, np.int32)
    me.polygons.foreach_get('material_index', mi)
    ls = np.zeros(nP, np.int32)
    me.polygons.foreach_get('loop_start', ls)
    lt = np.zeros(nP, np.int32)
    me.polygons.foreach_get('loop_total', lt)
    lv = np.zeros(len(me.loops), np.int32)
    me.loops.foreach_get('vertex_index', lv)
    co = np.zeros(len(me.vertices) * 3, np.float32)
    me.vertices.foreach_get('co', co)
    co = co.reshape(-1, 3).astype(np.float64)
    rnd = attr(me, 'rand', nP, 1)
    rnd = rnd if rnd is not None else np.zeros(nP)
    uvp = attr(me, 'uvp', len(me.loops), 2)
    two = attr(me, 'twoside', nP, 1)
    two = two if two is not None else np.zeros(nP, np.int32)
    smooth = np.zeros(nP, bool)   # round parts (boiler, domes, bell) stay smooth-shaded in the game
    try:
        me.polygons.foreach_get('use_smooth', smooth)
    except (AttributeError, TypeError, RuntimeError):
        sh = me.attributes.get('sharp_face')
        if sh is not None:
            sharp = np.zeros(nP, bool)
            sh.data.foreach_get('value', sharp)
            smooth = ~sharp
    cls = [classify(m.name) for m in me.materials]
    groups = {}
    for f in range(nP):
        groups.setdefault(cls[mi[f]][0], []).append(f)
    out = []
    for grp, faces in groups.items():
        bm = bmesh.new()
        uvl = bm.loops.layers.uv.new('UVMap')
        tw = bm.faces.layers.int.new('two')
        vmap = {}
        for f in faces:
            idx = lv[ls[f]:ls[f] + lt[f]]
            if len(set(idx.tolist())) < 3:
                continue
            vs = []
            for i in idx:
                v = vmap.get(int(i))
                if v is None:
                    v = vmap[int(i)] = bm.verts.new(co[i])
                vs.append(v)
            try:
                bf = bm.faces.new(vs)
            except ValueError:
                continue
            q = uvp[ls[f]:ls[f] + lt[f]].tolist() if uvp is not None else None
            for loop, uv in zip(bf.loops, face_uvs(cls[mi[f]][1], co[idx], q, float(rnd[f]), LW)):
                loop[uvl].uv = uv
            bf[tw] = int(two[f])
            bf.smooth = bool(smooth[f])
        bmesh.ops.dissolve_degenerate(bm, dist=1e-5, edges=bm.edges[:])
        for bf in [f for f in bm.faces if f[tw]]:   # sheets seen from both sides: a reversed copy
            loops = list(reversed(bf.loops))
            nf = bm.faces.new([bm.verts.new(l.vert.co) for l in loops])
            nf.smooth = bf.smooth
            for l, src in zip(nf.loops, loops):
                l[uvl].uv = src[uvl].uv.copy()
        if not bm.faces:
            bm.free()
            continue
        nm = name + SUFFIX[grp]
        mesh = bpy.data.meshes.new(nm)
        bm.to_mesh(mesh)
        bm.free()
        mesh.materials.append(EXPM[grp])
        o = bpy.data.objects.new(nm, mesh)
        bpy.context.scene.collection.objects.link(o)
        assert o.name == nm and mesh.name == nm, (o.name, mesh.name)
        out.append((o, 'none' if grp in ('glass', 'neon') else role, grp))
    return out


def merge_none(parts, bn, EXPM, limit=18000):
    """Flat export: everything of one building that does not collide is joined into one mesh per surface
    (all trim, all glass, all saloon siding...), so the game draws a handful of meshes, not a hundred."""
    keep, groups = [], {}
    for o, role, grp in parts:
        if role == 'none':
            groups.setdefault(grp, []).append(o)
        else:
            keep.append((o, role, grp))
    for grp, objs in groups.items():
        chunks, cur, n = [], [], 0
        for o in objs:
            o.data.calc_loop_triangles()
            t = len(o.data.loop_triangles)
            if cur and n + t > limit:
                chunks.append(cur)
                cur, n = [], 0
            cur.append(o)
            n += t
        chunks.append(cur)
        label = {'atlas': 'Detail', 'glass': 'Glass', 'neon': 'Neon'}.get(grp, SUFFIX.get(grp, '_' + grp)[1:])
        for k, chunk in enumerate(chunks):
            bm = bmesh.new()
            uvl = bm.loops.layers.uv.new('UVMap')
            for o in chunk:
                me = o.data
                src_uv = me.uv_layers['UVMap'].data
                vs = [bm.verts.new(v.co) for v in me.vertices]
                for poly in me.polygons:
                    try:
                        f = bm.faces.new([vs[i] for i in poly.vertices])
                    except ValueError:
                        continue
                    f.smooth = poly.use_smooth
                    for loop, li in zip(f.loops, poly.loop_indices):
                        loop[uvl].uv = src_uv[li].uv.copy()
            nm = f'{bn}_{label}' + (str(k + 1) if len(chunks) > 1 else '')
            mesh = bpy.data.meshes.new(nm)
            bm.to_mesh(mesh)
            bm.free()
            mesh.materials.append(EXPM[grp])
            ob = bpy.data.objects.new(nm, mesh)
            bpy.context.scene.collection.objects.link(ob)
            assert ob.name == nm, ob.name
            keep.append((ob, 'none', grp))
            for o in chunk:
                bpy.data.objects.remove(o)
    return keep


def role_of(name, role):
    if name.startswith('Train_') and not role:
        return 'none'   # the train collides through the boxes the kit records (no mesh collision on a moving model)
    if role:
        if FLAT and role in ('wall', 'parapet', 'window'):
            return 'none'   # flat walls and windows collide through the boxes the kit records
        return {'wall': 'precise', 'parapet': 'box', 'window': 'box', 'door': 'none', 'none': 'none', 'solo': 'box'}[role]
    for suf, r in (('_Trim', 'none'), ('_PorchSide', 'none'), ('_Porch', 'none'), ('_Boardwalk', 'none'),
                   ('_Balcony', 'none'), ('_Props', 'none'), ('_Roof', 'hull'), ('_Stairs', 'hull'), ('_CellsTop', 'box')):
        if name.endswith(suf):
            return r
    if '_Floor' in name:
        return 'box'
    return 'precise'

# ------------------------------------------------------------------ z-fighting check


def _clip(poly, A):
    """Clip convex polygon poly by convex CCW triangle A (Sutherland-Hodgman)."""
    out = poly
    for i in range(3):
        a, c = A[i], A[(i + 1) % 3]
        ex, ey = c[0] - a[0], c[1] - a[1]
        inp, out = out, []
        if not inp:
            break
        for j in range(len(inp)):
            p, q = inp[j], inp[(j + 1) % len(inp)]
            sp = ex * (p[1] - a[1]) - ey * (p[0] - a[0])
            sq = ex * (q[1] - a[1]) - ey * (q[0] - a[0])
            if sp >= 0:
                out.append(p)
            if (sp >= 0) != (sq >= 0):
                t = sp / (sp - sq)
                out.append((p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t))
    return out


def _area(poly):
    return 0.5 * sum(poly[i][0] * poly[(i + 1) % len(poly)][1] - poly[(i + 1) % len(poly)][0] * poly[i][1] for i in range(len(poly)))


def _ccw(t):
    return t if _area(t) >= 0 else [t[0], t[2], t[1]]


def _frame(nv):
    T = np.cross(nv, (0.0, 0.0, 1.0)) if abs(nv[2]) < 0.9 else np.cross(nv, (1.0, 0.0, 0.0))
    T /= np.linalg.norm(T)
    return T, np.cross(nv, T)


def zfight(parts, tol_d=0.015, tol_dot=0.9995, min_area=2e-3, cell=2.0):
    """Pairs of triangles that face the same way, lie in one plane (within tol_d studs) and overlap.
    Each hit: (part a, triangle a, part b, triangle b, overlap area, centre, normal of a)."""
    tris, own, loc = [], [], []
    for oi, (o, role, grp) in enumerate(parts):
        me = o.data
        me.calc_loop_triangles()
        nt = len(me.loop_triangles)
        if not nt:
            continue
        tv = np.zeros(nt * 3, np.int32)
        me.loop_triangles.foreach_get('vertices', tv)
        co = np.zeros(len(me.vertices) * 3, np.float32)
        me.vertices.foreach_get('co', co)
        co = co.reshape(-1, 3).astype(np.float64)
        tris.append(co[tv.reshape(-1, 3)])
        own.append(np.full(nt, oi))
        loc.append(np.arange(nt))
    tri, own, loc = np.concatenate(tris), np.concatenate(own), np.concatenate(loc)
    nc = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    ar = np.linalg.norm(nc, axis=1) / 2
    keep = ar > 1e-5
    tri, own, loc, nc, ar = tri[keep], own[keep], loc[keep], nc[keep], ar[keep]
    n = nc / (2 * ar)[:, None]
    d = np.einsum('ij,ij->i', n, tri[:, 0])
    cen = tri.mean(axis=1)
    key = np.round(n * 25).astype(np.int64)
    buckets = {}
    for i, k in enumerate(map(tuple, key)):
        buckets.setdefault(k, []).append(i)
    seen, hits = set(), []
    for k, idx in buckets.items():
        ext = list(idx)
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for dz in (-1, 0, 1):
                    kk = (k[0] + dx, k[1] + dy, k[2] + dz)
                    if kk != k and kk in buckets:
                        ext += buckets[kk]
        n0 = np.array(k, float)
        n0 /= max(np.linalg.norm(n0), 1e-9)
        T0, B0 = _frame(n0)
        P0 = np.stack([T0, B0]).T
        center = set(idx)
        grid = {}
        for i in ext:
            p2 = tri[i] @ P0
            x0, y0 = p2.min(axis=0)
            x1, y1 = p2.max(axis=0)
            dk = int(math.floor(d[i] / 0.05))
            for cx in range(int(math.floor(x0 / cell)), int(math.floor(x1 / cell)) + 1):
                for cy in range(int(math.floor(y0 / cell)), int(math.floor(y1 / cell)) + 1):
                    grid.setdefault((dk, cx, cy), []).append(i)
        for (dk, cx, cy), lst in grid.items():
            if not any(i in center for i in lst):
                continue
            others = lst + grid.get((dk + 1, cx, cy), [])
            for a in lst:
                for b in others:
                    if a == b:
                        continue
                    pr = (min(a, b), max(a, b))
                    if pr in seen:
                        continue
                    seen.add(pr)
                    if n[a] @ n[b] < tol_dot:
                        continue
                    if abs(n[a] @ cen[b] - d[a]) > tol_d or abs(n[b] @ cen[a] - d[b]) > tol_d:
                        continue
                    Ta, Ba = _frame(n[a])
                    A = _ccw([(float(p @ Ta), float(p @ Ba)) for p in tri[a]])
                    Bp = _ccw([(float(p @ Ta), float(p @ Ba)) for p in tri[b]])
                    poly = _clip(Bp, A)
                    if len(poly) >= 3:
                        s = _area(poly)
                        if s > min_area:
                            hits.append((int(own[a]), int(loc[a]), int(own[b]), int(loc[b]), round(s, 4),
                                         [round(float(c), 2) for c in (cen[a] + cen[b]) / 2], [round(float(c), 3) for c in n[a]]))
    hits.sort(key=lambda h: -h[4])
    return hits


def prio(part):
    """Which of two fighting surfaces gives way: glass first, then props and letters, trim and porches,
    window inserts, roofs and stairs; walls, parapets and floors last."""
    o, role, grp = part
    name = o.name
    if grp == 'glass':
        return 0
    if '_Props' in name or '_Text' in name:
        return 1
    if grp in TILE_GROUPS:
        return 5   # walls, floors, decks and roofs
    if role == 'none':
        return 2
    if role == 'box' and not any(s in name for s in ('_Floor', '_Parapet', '_CellsTop')):
        return 3
    if role == 'hull':
        return 4
    return 5


class Topo:
    """Per part: which island (one kit primitive) each face belongs to, and each face's vertices."""
    def __init__(s, o):
        me = o.data
        nP = len(me.polygons)
        ls = np.zeros(nP, np.int32)
        me.polygons.foreach_get('loop_start', ls)
        lt = np.zeros(nP, np.int32)
        me.polygons.foreach_get('loop_total', lt)
        lv = np.zeros(len(me.loops), np.int32)
        me.loops.foreach_get('vertex_index', lv)
        s.fv = [lv[a:a + b] for a, b in zip(ls, lt)]
        par = list(range(len(me.vertices)))

        def find(x):
            while par[x] != x:
                par[x] = par[par[x]]
                x = par[x]
            return x
        for f in s.fv:
            r0 = find(int(f[0]))
            for v in f[1:]:
                r = find(int(v))
                if r != r0:
                    par[r] = r0
        s.isl = np.array([find(int(f[0])) for f in s.fv])
        s.members = {}
        for i, k in enumerate(s.isl):
            s.members.setdefault(int(k), []).append(i)

    def refresh(s, o):
        me = o.data
        me.calc_loop_triangles()
        nt = len(me.loop_triangles)
        s.tp = np.zeros(nt, np.int32)
        me.loop_triangles.foreach_get('polygon_index', s.tp)
        nP = len(me.polygons)
        pn = np.zeros(nP * 3, np.float32)
        me.polygons.foreach_get('normal', pn)
        s.pn = pn.reshape(-1, 3).astype(np.float64)
        pc = np.zeros(nP * 3, np.float32)
        me.polygons.foreach_get('center', pc)
        s.pc = pc.reshape(-1, 3).astype(np.float64)
        co = np.zeros(len(me.vertices) * 3, np.float32)
        me.vertices.foreach_get('co', co)
        s.co = co.reshape(-1, 3).astype(np.float64)

    def size(s, isl):
        iv = np.unique(np.concatenate([s.fv[i] for i in s.members[isl]]))
        return float(np.ptp(s.co[iv], axis=0).sum())


def resolve(parts, delta=0.03, passes=8):
    """Pull the weaker of each pair of fighting faces back into its own body by delta (or shift a thin
    piece whole), until no two same-facing surfaces share a plane. Returns (what is left, faces moved)."""
    topo = [Topo(o) for o, r, g in parts]
    moved_total = 0
    tries = {}   # (part, island): times moved; a piece moved twice already makes the other side give way
    for it in range(passes):
        for t, (o, r, g) in zip(topo, parts):
            t.refresh(o)
        hits = zfight(parts)
        print(f'   pass {it}: {len(hits)} fighting pairs')
        if not hits:
            return hits, moved_total
        done, touched = set(), set()
        for pa, la, pb, lb, area, c, nrm in hits:
            sides = []
            for p, l in ((pa, la), (pb, lb)):
                t = topo[p]
                f = int(t.tp[l])
                n0 = t.pn[f]
                d0 = float(n0 @ t.pc[f])
                isl = int(t.isl[f])
                sides.append((p, f, isl, n0, d0, (p, isl, tuple(np.round(n0 * 50).astype(int)), round(d0 * 20))))
            if sides[0][5] in done or sides[1][5] in done:
                continue
            ra, rb = prio(parts[pa]), prio(parts[pb])
            if ra != rb:
                first = 0 if ra < rb else 1
            else:   # same rank: the smaller primitive gives way
                first = 0 if topo[pa].size(sides[0][2]) <= topo[pb].size(sides[1][2]) else 1
            if tries.get(sides[first][:3:2], 0) >= 2:
                first = 1 - first
            p, f, isl, n0, d0, key = sides[first]
            tries[(p, isl)] = tries.get((p, isl), 0) + 1
            t = topo[p]
            mem = t.members[isl]
            iv = np.unique(np.concatenate([t.fv[i] for i in mem]))
            ext = t.co[iv] @ n0
            if float(ext.max() - ext.min()) < 2.5 * delta:   # thin (glass, a sheet, a letter): move all of it back
                verts = iv
            else:                                            # a solid: only its faces in this plane move in
                reg = [i for i in mem if t.pn[i] @ n0 > 0.9995 and abs(float(n0 @ t.pc[i]) - d0) < 0.02]
                verts = np.unique(np.concatenate([t.fv[i] for i in reg]))
            step = delta * (1.0, 1.5, 2.2, 3.0)[min(3, tries[(p, isl)] - 1)]   # a piece moved again goes further, so two never chase
            me = parts[p][0].data
            sh = Vector(n0 * step)
            for v in verts:
                me.vertices[int(v)].co -= sh
            t.co[verts] -= n0 * step
            done.add(key)
            touched.add(p)
            moved_total += 1
        for p in touched:
            parts[p][0].data.update()
    for t, (o, r, g) in zip(topo, parts):
        t.refresh(o)
    hits = zfight(parts)
    print(f'   after {passes} passes: {len(hits)} fighting pairs left')
    return hits, moved_total

# ------------------------------------------------------------------ export


REFS = ((0.0, -60.0, 0.5), (200.0, -60.0, 0.5))   # kit coordinates of the two reference markers
CUBE_F = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]


def _cube(verts, faces, c, axes, half):
    """Append an outward-facing box: centre c, unit axes, half sizes."""
    b = len(verts)
    for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        verts.append(tuple(c + axes[0] * sx * half[0] + axes[1] * sy * half[1] - axes[2] * half[2]))
    for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        verts.append(tuple(c + axes[0] * sx * half[0] + axes[1] * sy * half[1] + axes[2] * half[2]))
    faces += [tuple(b + i for i in f) for f in CUBE_F]


def helper_mesh(name, verts, faces, mat):
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.materials.append(mat)
    me.update()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    assert o.name == name and me.name == name and len(name) < 63, name
    return o


def is_axis(R):
    return all(max(abs(c) for c in col) > 0.9999 for col in R)


def helpers(bn, cols, probes, grids, mat):
    """Colliders, doorway checks and the furniture grid as tagged meshes, so they travel in the glb.
    Studio reads the tag in [brackets]: collider (an axis box) / colliderR (a turned box) / probe / grid."""
    out = []
    for k, d in enumerate(cols):
        v, f = [], []
        R = [np.array(c) for c in d['R']]
        _cube(v, f, np.array(d['c']), R, [x / 2 for x in d['s']])
        out.append(helper_mesh(f'{bn}_Col{k:03d} [{"collider" if is_axis(d["R"]) else "colliderR"}]', v, f, mat))
    for k, d in enumerate(probes):
        v, f = [], []
        _cube(v, f, np.array(d['c']), [np.array(c) for c in d['R']], [x / 2 for x in d['s']])
        out.append(helper_mesh(f'{bn}_Probe{k:02d} [probe]', v, f, mat))
    X, Y, Z = np.eye(3)
    for k, at in enumerate(REFS):   # two markers far apart: Studio undoes the importer's move and turn with them
        v, f = [], []
        _cube(v, f, np.array(at), (X, Y, Z), (0.5, 0.5, 0.5))
        out.append(helper_mesh(f'{bn}_Ref{k} [ref]', v, f, mat))
    for g in grids:
        v, f = [], []
        T = 4.0
        W, D = g['cols'] * T, g['rows'] * T
        z = g['z'] + 0.04
        for c in range(g['cols'] + 1):
            _cube(v, f, np.array((g['x'] + c * T, g['y'] + D / 2, z)), (X, Y, Z), (0.05, D / 2, 0.01))
        for r in range(g['rows'] + 1):
            _cube(v, f, np.array((g['x'] + W / 2, g['y'] + r * T, z)), (X, Y, Z), (W / 2, 0.05, 0.01))
        for c, r in g['blocked']:   # a square mark in each tile the stairs take
            _cube(v, f, np.array((g['x'] + (c + 0.5) * T, g['y'] + (r + 0.5) * T, z)), (X, Y, Z), (1.0, 1.0, 0.01))
        out.append(helper_mesh(f'{bn}_Grid{g["floor"]} [grid]', v, f, mat))
    return out



def exp_mat(name, rgb):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (*rgb, 1.0)
    return m


def bbox(o):
    co = np.zeros(len(o.data.vertices) * 3, np.float32)
    o.data.vertices.foreach_get('co', co)
    co = co.reshape(-1, 3)
    mn, mx = co.min(axis=0), co.max(axis=0)
    return [round(float(c), 4) for c in (mn + mx) / 2], [round(float(c), 4) for c in mx - mn]


def export_glb(objs, path):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True, export_apply=False,
                              export_texcoords=True, export_normals=True, export_materials='EXPORT', export_yup=True)


def run(K, out):
    global FLAT
    FLAT = bool(K.get('FLAT'))
    t0 = time.time()
    tex = os.path.join(out, 'tex')
    os.makedirs(tex, exist_ok=True)
    LW = K['LW']
    src = {}
    for b in K['PIECES']:
        if b.group in ('Scale', 'Kit', 'KitBase'):
            continue
        ob = b.build()
        ob.name = ob.data.name = 'SRC_' + b.name
        src[b.name] = (ob, b)
    texts = [o for o in bpy.data.objects if o.type == 'MESH' and o.name.split('.')[0].endswith('_Text')]
    for o in texts:
        o.name = o.data.name = 'SRC_' + o.name.replace('.', '_')
    print(f'built {len(src)} pieces in {time.time() - t0:.0f}s')
    used, bad = set(), set()   # every material must have a Roblox surface before the slow bake starts
    for o in [v[0] for v in src.values()] + texts:
        for m in o.data.materials:
            used.add(m.name)
            try:
                classify(m.name)
            except KeyError:
                bad.add(m.name)
    print('materials used:', sorted(used))
    if bad:
        raise SystemExit(f'no Roblox surface for: {sorted(bad)}')
    check = 'check' in K['argv']   # overlap check only: no bake, no files but the z-fight lists
    if not check:
        setup_cycles()
        imgs = bake_all(K, tex)
    EXPM = {'atlas': exp_mat('RbxAtlas', (0.8, 0.8, 0.8)), 'glass': exp_mat('RbxGlass', (0.02, 0.03, 0.035)),
            'neon': exp_mat('RbxNeon', (1.0, 0.45, 0.1))}
    EXPM.update({k.lower(): exp_mat('Rbx' + k, (0.7, 0.7, 0.7)) for k in TILES})
    HELPM = exp_mat('RbxHelper', (1.0, 0.2, 0.6))
    manifest = {}
    allparts = []
    only = next((a[4:].split(',') for a in K['argv'] if a.startswith('bld=')), None)
    done = []
    for bn in BUILDINGS:
        if only and bn not in only:
            continue
        done.append(bn)
        parts = []
        for name, (ob, b) in src.items():
            if name.split('_')[0] == bn:
                parts += split_piece(ob, name, role_of(name, b.role), EXPM, LW)
        for o in texts:
            name = o.name[4:]
            if name.split('_')[0] == bn:
                parts += split_piece(o, name, 'none', EXPM, LW)
        t = time.time()
        print(f'{bn}: {len(parts)} meshes, {sum(len(o.data.polygons) for o, _, _ in parts)} faces')
        hits, moved = resolve(parts)
        print(f'{bn}: {moved} faces pulled back, {len(hits)} fighting pairs left ({time.time() - t:.0f}s)')
        hits = [(parts[a][0].name, parts[b][0].name, ar, c, nn) for a, la, b, lb, ar, c, nn in hits]
        for h in hits[:12]:
            print('   ZFIGHT', h)
        with open(os.path.join(out, f'zfight_{bn}.json'), 'w') as f:
            json.dump(hits, f)
        if check:
            continue
        if FLAT:
            n0 = len(parts)
            parts = merge_none(parts, bn, EXPM)
            print(f'{bn}: {n0} meshes merged to {len(parts)}')
        meshes = {}
        for o, role, grp in parts:
            c, sz = bbox(o)
            o.data.calc_loop_triangles()
            tris = len(o.data.loop_triangles)
            assert tris < 20000, (o.name, tris)
            tag = f'{o.name} [{role} {grp}]'   # Studio reads collision and surface from the tag
            assert len(tag) < 63, tag
            o.name = o.data.name = tag
            meshes[tag] = dict(role=role, group=grp, c=c, s=sz, tris=tris)
        cols = [d for name, (ob, b) in src.items() if name.split('_')[0] == bn for d in b.COL]
        probes = [d for name, (ob, b) in src.items() if name.split('_')[0] == bn for d in b.PROBES]
        grids = [g for g in K['GRIDS'] if g['building'] == bn]
        extra = helpers(bn, cols, probes, grids, HELPM)
        export_glb([p[0] for p in parts] + extra, os.path.join(out, bn + '.glb'))
        manifest[bn] = dict(meshes=meshes, colliders=cols, probes=probes, grids=grids, zfight_count=len(hits))
        allparts += parts
    if check:
        return
    texture_carrier(imgs, out)
    mp = os.path.join(out, 'manifest.json')
    if only and os.path.exists(mp):   # keep the buildings this run did not export
        with open(mp) as f:
            manifest = dict(json.load(f), **manifest)
    with open(mp, 'w') as f:
        json.dump(manifest, f, indent=1)
    print(f'EXPORTED in {time.time() - t0:.0f}s')
    if 'preview' in K['argv']:
        preview(K, allparts, imgs, out, done)


def textured(m, colour, normal, rough=None, metal=None):
    nt = m.node_tree
    bs = nt.nodes['Principled BSDF']
    def tex(img):
        n = nt.nodes.new('ShaderNodeTexImage')
        n.image = img
        return n
    nt.links.new(tex(colour).outputs['Color'], bs.inputs['Base Color'])
    nm = nt.nodes.new('ShaderNodeNormalMap')
    nt.links.new(tex(normal).outputs['Color'], nm.inputs['Color'])
    nt.links.new(nm.outputs['Normal'], bs.inputs['Normal'])
    if rough:
        sep = nt.nodes.new('ShaderNodeSeparateColor')
        nt.links.new(tex(rough).outputs['Color'], sep.inputs['Color'])
        nt.links.new(sep.outputs[0], bs.inputs['Roughness'])
    else:
        bs.inputs['Roughness'].default_value = 0.85
    if metal:
        sep = nt.nodes.new('ShaderNodeSeparateColor')
        nt.links.new(tex(metal).outputs['Color'], sep.inputs['Color'])
        nt.links.new(sep.outputs[0], bs.inputs['Metallic'])


def texture_carrier(imgs, out):
    """One small glb whose three quads carry the baked maps. Uploaded once; Studio copies its
    SurfaceAppearances onto every building part, so the atlas is not uploaded per building."""
    objs = []
    sets = [('Atlas', ('atlas_color', 'atlas_normal', 'atlas_rough', 'atlas_metal'))]
    for k in TILES:
        maps = tuple(f'{k.lower()}_{suf}' for suf in ('color', 'normal', 'rough', 'metal') if f'{k.lower()}_{suf}' in imgs)
        if maps:
            sets.append((k, maps))
    for i, (key, maps) in enumerate(sets):
        m = exp_mat('Tex' + key, (1.0, 1.0, 1.0))
        textured(m, *[imgs[k] for k in maps])
        me = bpy.data.meshes.new('Tex' + key)
        x = 3.0 * i
        me.from_pydata([(x, 0, 0), (x + 2, 0, 0), (x + 2, 0, 2), (x, 0, 2)], [], [(0, 1, 2, 3)])
        uvl = me.uv_layers.new(name='UVMap')
        for li, q in enumerate(((0, 0), (1, 0), (1, 1), (0, 1))):
            uvl.data[li].uv = q
        me.materials.append(m)
        o = bpy.data.objects.new('Tex' + key, me)
        bpy.context.scene.collection.objects.link(o)
        objs.append(o)
    export_glb(objs, os.path.join(out, 'DustwaterTextures.glb'))


def preview(K, parts, imgs, out, done=BUILDINGS):
    """Render the exported meshes with the baked textures (what Roblox will get), to check the UVs."""
    mats = {g: m for o, r, g in parts for m in o.data.materials}
    textured(mats['atlas'], imgs['atlas_color'], imgs['atlas_normal'], imgs['atlas_rough'], imgs['atlas_metal'])
    for g, m in mats.items():
        if g in TILE_GROUPS:
            textured(m, *[imgs[f'{g}_{suf}'] for suf in ('color', 'normal', 'rough', 'metal') if f'{g}_{suf}' in imgs])
    keep = {o.name for o, r, g in parts}   # only what Roblox gets (shoot() un-hides everything, so remove the rest)
    for o in list(bpy.data.objects):
        if o.type == 'MESH' and o.name not in keep and (o.name.startswith(('SRC_', 'Bake_', 'Tex', 'TileSrc_')) or '[' in o.name):
            bpy.data.objects.remove(o)
    for o in bpy.data.objects:
        if o.name.startswith(('SRC_', 'Bake_')):
            o.hide_render = True
    cam = K['setup_render']()
    sh = K['shoot']
    shots = [
        ('Saloon', 'rbx_street', (101, -140, 11.0), (101, 0, 15.0), 22, (1900, 760)),
        ('Saloon', 'rbx_saloon', (50, -72, 8.5), (74, 0, 16.5), 28),
        ('Gunsmith', 'rbx_close', (5.0, -19.0, 5.2), (13.5, -2.0, 6.6), 38),
        ('Saloon', 'rbx_inside', (60, 8, 6.5), (90, 40, 6.0), 26),
        ('Jail', 'rbx_jail', (184, -50, 6.5), (186, 0, 10.5), 30),
        ('Hotel', 'rbx_new', (312, -150, 12.0), (312, 0, 17.0), 22, (1900, 760)),
        ('Hotel', 'rbx_hotel', (362, -92, 12.0), (390, 0, 17.0), 26),
        ('Barn', 'rbx_barn', (450, -58, 8.0), (488, 0, 14.0), 30),
        # round 9 (the train, the depot and the halt stand where the review scene had them; the track segment is at x 0)
        ('Forge', 'rbx_forge', (548, -66, 9.0), (560, 0, 13.0), 30),
        ('Chapel', 'rbx_chapel', (578, -80, 16.0), (614, 10, 25.0), 26),
        ('Depot', 'rbx_depot', (700, -95, 12.0), (752, 0, 10.0), 26),
        ('Train', 'rbx_train', (924, -50, 15.0), (884, -19.5, 10.5), 32),
        ('Train', 'rbx_train_side', (798, -150, 12.0), (798, 0, 12.0), 35, (1900, 760)),
        ('Track', 'rbx_track', (-10, -60, 14.0), (25, -19.5, 3.0), 30),
        ('Halt', 'rbx_halt', (1000, -60, 9.0), (1034, -6, 5.0), 30),
    ]
    for bn, *args in shots:
        if bn in done:
            sh(cam, *args)
