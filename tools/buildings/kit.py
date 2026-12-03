"""Dustwater exterior kit: reusable Western building pieces, four sample fronts, review renders.

Run from the repo root:
  "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" --background --factory-startup ^
      --python tools/buildings/kit.py -- <outdir> [quick] [only=street,gunsmith,...]

Units: 1 Blender unit = 1 stud. x runs along the street, fronts face -y (the street), z is up.
Sizes follow the design doc: stories 14 studs, doors 6x9, lots 24/32/40/48 wide.
Every piece is built from the same few helpers (boards, battens, lap siding, stucco, brick,
casings, sashes, doors, cornices, porches, boardwalks), so a building is a list of pieces.
Materials are Blender procedurals for review; for Roblox they get baked into one shared sheet.
"""
import bpy, bmesh, math, random, sys, os, json
from mathutils import Vector, Matrix, Euler, noise

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
OUT = os.path.abspath(argv[0]) if argv else os.path.abspath('renders')
QUICK = 'quick' in argv
ONLY = sum([a[5:].split(',') for a in argv if a.startswith('only=')], [])
os.makedirs(OUT, exist_ok=True)
FONTS = 'C:/Windows/Fonts/'
STORY = 14.0
DECK = 1.0          # boardwalk / porch floor height
rng = random.Random(1879)
PI = math.pi
OPEN_DOORS = False   # the Roblox export builds every door swung open into the room

# ------------------------------------------------------------------ scene
bpy.ops.wm.read_factory_settings(use_empty=True)
SC = bpy.context.scene
COLL = SC.collection


def lin(h):
    h = h.lstrip('#')
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple((x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4) for x in c) + (1.0,)


def grey(v):
    return (v, v, v, 1.0)

# ------------------------------------------------------------------ shader helpers


class NT:
    def __init__(s, mat):
        s.nt = mat.node_tree
        s.N = s.nt.nodes
        s.L = s.nt.links

    def n(s, t, **kw):
        node = s.N.new(t)
        for k, v in kw.items():
            setattr(node, k, v)
        return node

    def ln(s, a, b):
        s.L.new(a, b)


def S(node, key, out=False):
    socks = node.outputs if out else node.inputs
    for x in socks:
        if x.identifier == key:
            return x
    for x in socks:
        if x.name == key and x.enabled:
            return x
    raise KeyError(key)


def setin(t, sock, v):
    if isinstance(v, (int, float)):
        sock.default_value = v
    elif isinstance(v, tuple):
        sock.default_value = v
    else:
        t.ln(v, sock)


def mth(t, op, a, b=None, c=None):
    m = t.n('ShaderNodeMath', operation=op)
    for i, v in enumerate((a, b, c)):
        if v is not None:
            setin(t, m.inputs[i], v)
    return m.outputs[0]


def mix(t, fac, a, b, blend='MIX'):
    m = t.n('ShaderNodeMix')
    m.data_type = 'RGBA'
    m.blend_type = blend
    setin(t, S(m, 'Factor_Float'), fac)
    setin(t, S(m, 'A_Color'), a)
    setin(t, S(m, 'B_Color'), b)
    return S(m, 'Result_Color', True)


def ramp(t, fac, stops, interp='LINEAR'):
    r = t.n('ShaderNodeValToRGB')
    cr = r.color_ramp
    cr.interpolation = interp
    cr.elements[0].position = stops[0][0]
    cr.elements[1].position = stops[-1][0]
    for p, _ in stops[1:-1]:
        cr.elements.new(p)
    for e, (p, c) in zip(cr.elements, stops):
        e.color = lin(c) if isinstance(c, str) else c
    setin(t, S(r, 'Fac'), fac)
    return S(r, 'Color', True)


def tex_noise(t, vec, scale, detail=4.0, rough=0.5, dist=0.0):
    n = t.n('ShaderNodeTexNoise')
    n.noise_dimensions = '3D'
    if vec is not None:
        t.ln(vec, S(n, 'Vector'))
    S(n, 'Scale').default_value = scale
    S(n, 'Detail').default_value = detail
    S(n, 'Roughness').default_value = rough
    S(n, 'Distortion').default_value = dist
    return S(n, 'Fac', True)


def mapping(t, vec, scale=(1, 1, 1), loc=(0, 0, 0)):
    m = t.n('ShaderNodeMapping')
    t.ln(vec, S(m, 'Vector'))
    S(m, 'Scale').default_value = scale
    S(m, 'Location').default_value = loc
    return S(m, 'Vector', True)


def new_mat(name):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    return m, NT(m)


def principled(t, color, rough, height=None, bstr=0.3, bdist=0.02, metal=0.0, spec=0.5):
    bs = t.N['Principled BSDF']
    setin(t, S(bs, 'Base Color'), color)
    setin(t, S(bs, 'Roughness'), rough)
    setin(t, S(bs, 'Metallic'), metal)
    S(bs, 'Specular IOR Level').default_value = spec
    if height is not None:
        bp = t.n('ShaderNodeBump')
        S(bp, 'Strength').default_value = bstr
        S(bp, 'Distance').default_value = bdist
        t.ln(height, S(bp, 'Height'))
        t.ln(S(bp, 'Normal', True), S(bs, 'Normal'))
    return bs


def obj_coords(t):
    tc = t.n('ShaderNodeTexCoord')
    return S(tc, 'Object', True)


def rand_attr(t):
    at = t.n('ShaderNodeAttribute', attribute_name='rand')
    return S(at, 'Fac', True)


def ground_dirt(t, vec, col, top=2.5, low=0.62):
    sep = t.n('ShaderNodeSeparateXYZ')
    t.ln(vec, sep.inputs[0])
    f = mth(t, 'MULTIPLY_ADD', mth(t, 'MINIMUM', mth(t, 'MAXIMUM', mth(t, 'DIVIDE', S(sep, 'Z', True), top), 0.0), 1.0), 1.0 - low, low)
    return mix(t, 1.0, col, (1, 1, 1, 1), 'MULTIPLY') if f is None else mix(t, 1.0, col, f, 'MULTIPLY')

# ------------------------------------------------------------------ materials


SILVER = [(0, '#3f362e'), (0.3, '#665a4d'), (0.62, '#8c8273'), (1, '#ada597')]
BROWN = [(0, '#33271d'), (0.35, '#54443a'), (0.7, '#75614c'), (1, '#917c63')]
DARK = [(0, '#1f160f'), (0.5, '#35281d'), (1, '#4d3a2a')]
DECKT = [(0, '#433830'), (0.4, '#665849'), (0.75, '#857a6b'), (1, '#9d9283')]
LIGHTT = [(0, '#7a6650'), (0.35, '#9a8468'), (0.7, '#b49e80'), (1, '#c9b597')]   # pale sun-bleached boards (the bank)
SALOONT = [(0, '#3f2d20'), (0.35, '#5c4331'), (0.7, '#795b41'), (1, '#937357')]   # the saloon pictures: one even weathered brown
SUNBURNT = [(0, '#3d281c'), (0.35, '#553928'), (0.7, '#6a4631'), (1, '#7d553b')]   # Bodie's warm sun-browned boards
BLEACH = '#a19a8e'   # sun-bleached grey that every exposed board drifts toward
BARN_RED, BARN_COVER = '#7a2a1f', 0.5   # the barn: faded barn red over grey boards; about half the paint is left


def wood(name, axis, tones, paint=None, cover=0.55, rough=0.86, dirt=True, vary=0.6, streaks=0.0):
    """vary: how far each board's tone drifts from its neighbours (0.6 = patchy, 0.12 = one even weathered wall).
    streaks: strength of vertical rain and sun streaks down the boards."""
    m, t = new_mat(name)
    obj = obj_coords(t)
    r = rand_attr(t)
    comb = t.n('ShaderNodeCombineXYZ')
    for i, k in enumerate((37.1, 53.7, 71.3)):
        t.ln(mth(t, 'MULTIPLY', r, k), comb.inputs[i])
    va = t.n('ShaderNodeVectorMath', operation='ADD')
    t.ln(obj, va.inputs[0])
    t.ln(comb.outputs[0], va.inputs[1])
    v = va.outputs[0]
    sc = {'Z': (4.5, 4.5, 0.16), 'X': (0.16, 4.5, 4.5), 'Y': (4.5, 0.16, 4.5)}[axis]
    g1 = tex_noise(t, mapping(t, v, sc), 1.0, 8, 0.62, 2.2)
    g2 = tex_noise(t, mapping(t, v, tuple(c * 7 for c in sc)), 1.0, 3, 0.5, 0.3)
    tone = mth(t, 'MULTIPLY_ADD', r, vary, mth(t, 'MULTIPLY', g1, 1.0 - vary))
    col = ramp(t, tone, tones)
    bl = tex_noise(t, mapping(t, v, tuple(c * 0.25 for c in sc)), 1.0, 5, 0.6, 0.5)
    bv = 0.35 * vary / 0.6
    bleach = ramp(t, mth(t, 'MULTIPLY_ADD', r, bv, mth(t, 'MULTIPLY', bl, 1.0 - bv)), [(0, grey(0.0)), (0.42, grey(0.15)), (0.7, grey(0.75))])
    col = mix(t, bleach, col, lin(BLEACH))
    if streaks:
        stn = tex_noise(t, mapping(t, v, (2.2, 2.2, 0.09)), 1.0, 5, 0.6, 0.3)   # stretched up and down
        col = mix(t, mth(t, 'MULTIPLY', ramp(t, stn, [(0, grey(0)), (0.48, grey(0)), (0.68, grey(1))]), streaks), col, lin('#4a3e34'))
        stl = tex_noise(t, mapping(t, v, (1.3, 1.3, 0.06)), 1.0, 4, 0.55, 0.2)
        col = mix(t, mth(t, 'MULTIPLY', ramp(t, stl, [(0, grey(0)), (0.55, grey(0)), (0.72, grey(1))]), streaks * 0.6), col, lin(BLEACH))
    lines1 = ramp(t, mth(t, 'ABSOLUTE', mth(t, 'SUBTRACT', g1, 0.5)), [(0, grey(0.32)), (0.03, grey(1.0))])
    lines2 = ramp(t, mth(t, 'ABSOLUTE', mth(t, 'SUBTRACT', g2, 0.5)), [(0, grey(0.55)), (0.045, grey(1.0))])
    cracks = ramp(t, mth(t, 'ABSOLUTE', mth(t, 'SUBTRACT', tex_noise(t, mapping(t, v, tuple(c * 2.5 for c in sc)), 1.0, 2, 0.4, 0.2), 0.5)), [(0, grey(0.15)), (0.012, grey(1.0))])
    col = mix(t, 1.0, col, lines1, 'MULTIPLY')
    col = mix(t, 1.0, col, lines2, 'MULTIPLY')
    col = mix(t, 1.0, col, cracks, 'MULTIPLY')
    roughs = rough
    height = mth(t, 'MULTIPLY_ADD', g2, 0.5, mth(t, 'MULTIPLY_ADD', g1, 0.3, mth(t, 'MULTIPLY', cracks, 0.35)))
    if paint:
        pn = tex_noise(t, mapping(t, v, tuple(c * 0.12 if c < 1 else c * 0.18 for c in sc)), 1.0, 6, 0.6, 0.4)
        pv = mth(t, 'MULTIPLY_ADD', g2, 0.6, mth(t, 'MULTIPLY', pn, 0.4))   # wear follows the grain
        mask = ramp(t, pv, [(0, grey(1)), (cover, grey(0))], 'CONSTANT')
        pc = mix(t, 1.0, lin(paint), mth(t, 'MULTIPLY_ADD', g1, 0.3, 0.82), 'MULTIPLY')
        col = mix(t, mask, col, pc)
        roughs = mth(t, 'MULTIPLY_ADD', mask, -0.24, rough)
        height = mth(t, 'MULTIPLY_ADD', mask, 0.35, height)
    if dirt:
        col = ground_dirt(t, obj, col)
    principled(t, col, roughs, height, 0.6, 0.035, spec=0.3)
    return m


def plain(name, color, rough=0.6, metal=0.0, bump=0.15, scale=3.0, spec=0.5, var=None):
    m, t = new_mat(name)
    v = obj_coords(t)
    n = tex_noise(t, v, scale, 6, 0.6)
    col = lin(color)
    if var:
        col = mix(t, n, lin(var), lin(color))
    principled(t, col, rough, n if bump else None, bump, 0.02, metal, spec)
    return m


def ghost_mat(name, color, keep=0.8):
    """Old sign paint straight on the wall: flaking along the grain so the boards show through."""
    m, t = new_mat(name)
    v = obj_coords(t)
    n1 = tex_noise(t, mapping(t, v, (0.25, 1.0, 7.0)), 1.0, 7, 0.66, 0.5)
    n2 = tex_noise(t, v, 10.0, 5, 0.6)
    a = ramp(t, mth(t, 'MULTIPLY_ADD', n2, 0.4, mth(t, 'MULTIPLY', n1, 0.6)), [(0, grey(0)), (0.43, grey(0)), (0.5, grey(keep * 0.75)), (0.62, grey(keep))])
    bs = principled(t, lin(color), 0.92, None, spec=0.2)
    t.ln(a, S(bs, 'Alpha'))
    return m


def iron_mat():
    m, t = new_mat('Iron')
    v = obj_coords(t)
    n = tex_noise(t, v, 2.5, 8, 0.65)
    rust = ramp(t, n, [(0, grey(0)), (0.58, grey(0)), (0.66, grey(1))])
    col = mix(t, rust, lin('#262321'), lin('#5c3a22'))
    rough = mth(t, 'MULTIPLY_ADD', rust, 0.3, 0.55)
    principled(t, col, rough, n, 0.25, 0.02, metal=0.75)
    return m


def tin_mat():
    m, t = new_mat('Tin')
    v = obj_coords(t)
    n = tex_noise(t, mapping(t, v, (0.5, 0.5, 2.5)), 1.0, 8, 0.62, 0.6)
    st = tex_noise(t, mapping(t, v, (6, 6, 0.4)), 1.0, 4, 0.5)
    rv = mth(t, 'MULTIPLY_ADD', st, 0.35, mth(t, 'MULTIPLY', n, 0.65))
    rust = ramp(t, rv, [(0, grey(0)), (0.5, grey(0)), (0.62, grey(1))])
    col = mix(t, rust, lin('#8b8e8e'), lin('#6a3a1f'))
    col = mix(t, mth(t, 'MULTIPLY', st, 0.5), col, lin('#5a5d5f'))
    rough = mth(t, 'MULTIPLY_ADD', rust, 0.45, 0.38)
    metal = mth(t, 'MULTIPLY_ADD', rust, -0.65, 0.85)
    principled(t, col, rough, n, 0.2, 0.02, metal=metal)
    return m


def brick_mat():
    m, t = new_mat('Brick')
    v = obj_coords(t)
    sep = t.n('ShaderNodeSeparateXYZ')
    t.ln(v, sep.inputs[0])
    comb = t.n('ShaderNodeCombineXYZ')
    t.ln(mth(t, 'ADD', S(sep, 'X', True), S(sep, 'Y', True)), comb.inputs[0])
    t.ln(S(sep, 'Z', True), comb.inputs[1])
    br = t.n('ShaderNodeTexBrick')
    t.ln(comb.outputs[0], S(br, 'Vector'))
    S(br, 'Color1').default_value = lin('#643a2f')
    S(br, 'Color2').default_value = lin('#7a4a3c')
    S(br, 'Mortar').default_value = lin('#948670')
    S(br, 'Scale').default_value = 1.0
    S(br, 'Mortar Size').default_value = 0.045
    S(br, 'Mortar Smooth').default_value = 0.2
    S(br, 'Bias').default_value = 0.0
    S(br, 'Brick Width').default_value = 0.98
    S(br, 'Row Height').default_value = 0.34
    n = tex_noise(t, v, 4.0, 8, 0.6)
    col = mix(t, 1.0, S(br, 'Color', True), mth(t, 'MULTIPLY_ADD', n, 0.6, 0.7), 'MULTIPLY')
    soot = tex_noise(t, mapping(t, v, (0.6, 0.6, 0.12)), 1.0, 6, 0.6, 0.4)
    col = mix(t, mth(t, 'MULTIPLY', ramp(t, soot, [(0, grey(0)), (0.5, grey(0)), (0.75, grey(1))]), 0.45), col, lin('#4a3a30'))
    col = ground_dirt(t, v, col, 3.0, 0.7)
    height = mth(t, 'MULTIPLY_ADD', mth(t, 'SUBTRACT', 1.0, S(br, 'Fac', True)), 0.8, mth(t, 'MULTIPLY', n, 0.2))
    principled(t, col, 0.82, height, 0.55, 0.04, spec=0.3)
    return m


def stucco_mat():
    m, t = new_mat('Stucco')
    v = obj_coords(t)
    n1 = tex_noise(t, v, 0.6, 8, 0.65, 0.5)
    n2 = tex_noise(t, v, 9.0, 4, 0.5)
    col = ramp(t, n1, [(0.3, '#b3a690'), (0.55, '#cfc4b0'), (0.75, '#ddd4c3')])
    patch = ramp(t, tex_noise(t, v, 0.3, 6, 0.6, 1.0), [(0, grey(0)), (0.64, grey(0)), (0.67, grey(0.8))])
    col = mix(t, patch, col, lin('#a08a70'))
    streak = tex_noise(t, mapping(t, v, (1.2, 1.2, 0.08)), 1.0, 6, 0.6, 0.3)
    col = mix(t, mth(t, 'MULTIPLY', ramp(t, streak, [(0, grey(0)), (0.45, grey(0)), (0.7, grey(1))]), 0.4), col, lin('#8a7a66'))
    vor = t.n('ShaderNodeTexVoronoi')
    vor.feature = 'DISTANCE_TO_EDGE'
    t.ln(mapping(t, v, (0.4, 0.4, 0.4)), S(vor, 'Vector'))
    crack = ramp(t, S(vor, 'Distance', True), [(0, grey(0.45)), (0.012, grey(1.0))])
    col = mix(t, 1.0, col, crack, 'MULTIPLY')
    sep = t.n('ShaderNodeSeparateXYZ')
    t.ln(v, sep.inputs[0])
    d = mth(t, 'MINIMUM', mth(t, 'MAXIMUM', mth(t, 'DIVIDE', S(sep, 'Z', True), 4.0), 0.0), 1.0)
    col = mix(t, mth(t, 'MULTIPLY', mth(t, 'SUBTRACT', 1.0, d), 0.75), col, lin('#866548'))
    height = mth(t, 'MULTIPLY_ADD', n2, 0.35, mth(t, 'MULTIPLY_ADD', n1, 0.55, mth(t, 'MULTIPLY', crack, 0.3)))
    principled(t, col, 0.93, height, 0.7, 0.06, spec=0.25)
    return m


def glass_mat():
    m, t = new_mat('Glass')
    v = obj_coords(t)
    n = tex_noise(t, v, 2.0, 6, 0.6)
    rough = mth(t, 'MULTIPLY_ADD', ramp(t, n, [(0, grey(0)), (0.55, grey(0)), (0.75, grey(1))]), 0.35, 0.03)
    principled(t, lin('#0d1215'), rough, None, spec=1.0)
    return m


def sand_mat():
    m, t = new_mat('Sand')
    v = obj_coords(t)
    n1 = tex_noise(t, v, 0.05, 6, 0.6)
    n2 = tex_noise(t, v, 3.0, 8, 0.7)
    col = mix(t, n1, lin('#c5a77a'), lin('#dcc59c'))
    col = mix(t, mth(t, 'MULTIPLY', n2, 0.35), col, lin('#b39368'))
    principled(t, col, 0.95, n2, 0.4, 0.05, spec=0.2)
    return m


def lace_mat():
    m, t = new_mat('Lace')
    v = obj_coords(t)
    vor = t.n('ShaderNodeTexVoronoi')
    t.ln(mapping(t, v, (5, 5, 5)), S(vor, 'Vector'))
    a = ramp(t, S(vor, 'Distance', True), [(0, grey(0.35)), (0.3, grey(1))])
    bs = principled(t, lin('#e9e4d8'), 0.9)
    t.ln(a, S(bs, 'Alpha'))
    return m


MAT = {}


def build_materials():
    MAT.update(
        wood_v=wood('WoodSilverV', 'Z', SILVER), wood_h=wood('WoodSilverH', 'X', SILVER),
        deck=wood('Deck', 'Y', DECKT), brown_v=wood('BrownV', 'Z', BROWN), brown_h=wood('BrownH', 'X', BROWN),
        brown_y=wood('BrownY', 'Y', BROWN), dark_v=wood('DoorDark', 'Z', DARK),
        sun_h=wood('SunH', 'X', SUNBURNT), sun_v=wood('SunV', 'Z', SUNBURNT),
        sal_h=wood('SaloonH', 'X', SALOONT, vary=0.12, streaks=0.45), sal_y=wood('SaloonY', 'Y', SALOONT, vary=0.12, streaks=0.45),
        sal_v=wood('SaloonV', 'Z', SALOONT, vary=0.12, streaks=0.45),
        light_h=wood('LightH', 'X', LIGHTT, vary=0.15, streaks=0.3), light_y=wood('LightY', 'Y', LIGHTT, vary=0.15, streaks=0.3), shingle=wood('Shingle', 'X', BROWN),
        ghost=ghost_mat('SignPaint', '#ddd3bd'), ghost_dark=ghost_mat('SignPaintDark', '#2b211a', 0.9),
        figure=plain('Figure', '#7b8794', 0.6, bump=0),
        red_h=wood('PaintRedH', 'X', SILVER, '#6c271d', 0.6), red_v=wood('PaintRedV', 'Z', SILVER, '#6c271d', 0.6),
        white_v=wood('PaintWhiteV', 'Z', SILVER, '#cfc8b8', 0.62),
        white_h=wood('PaintWhiteH', 'X', SILVER, '#cfc8b8', 0.62),
        cream=wood('SignCream', 'X', SILVER, '#d7c7a0', 0.7, dirt=False),
        sign_dark=wood('SignDark', 'X', DARK, '#2a2a24', 0.72, dirt=False),
        green_v=wood('PaintGreenV', 'Z', BROWN, '#3c5340', 0.6),
        cornice_dark=wood('CorniceDark', 'X', DARK, '#2d2823', 0.7, dirt=False),
        ink=plain('Ink', '#1f1710', 0.75, bump=0), red_ink=plain('RedInk', '#8a2a1b', 0.7, bump=0),
        gold=plain('Gold', '#b28a3a', 0.35, metal=0.9, bump=0),
        iron=iron_mat(), tin=tin_mat(), glass=glass_mat(), dark=plain('Interior', '#120e0b', 0.95, bump=0),
        lace=lace_mat(), brick=brick_mat(), stucco=stucco_mat(), sand=sand_mat(),
        stone=plain('Stone', '#b8a786', 0.85, bump=0.35, scale=2.0, var='#9c8b6c'),
        water=plain('Water', '#1c2216', 0.08, bump=0, spec=1.0), brass=plain('Brass', '#9c7a3c', 0.3, metal=1.0, bump=0),
        hay=plain('Hay', '#b99a55', 0.95, bump=0.5, scale=14, var='#8f733a'),
        t_saloon=plain('SidingSaloon', '#5c4331', 0.85, bump=0), t_light=plain('SidingLight', '#9a8468', 0.85, bump=0),
        t_silver=plain('SidingSilver', '#665a4d', 0.85, bump=0), t_batten=plain('BattenSilver', '#665a4d', 0.85, bump=0),
        t_deck=plain('PlankDeck', '#665849', 0.85, bump=0), t_tin=plain('TinRoof', '#8b8e8e', 0.5, bump=0),
    )

# ------------------------------------------------------------------ Roblox export data
EXPORT = 'export' in argv   # build for Roblox instead of rendering: textures baked, doors open, colliders recorded
TILE = 4.0                  # furniture grid, the barbershop game's ShopGrid.TILE (reference only, hidden in game)
LW = 24.0                   # studs of board covered by one pass across the texture atlas
AXES = (Vector((1.0, 0.0, 0.0)), Vector((0.0, 1.0, 0.0)), Vector((0.0, 0.0, 1.0)))
GRIDS = []                  # one hidden furniture grid per floor
FLAT = EXPORT and 'detailed' not in argv   # export: walls, floors, decks and roofs are flat slabs; the boards are
                                           # in tiling textures (rbx_export bakes them from real boards), so the game
                                           # draws and collides a few big faces instead of thousands of boards
TILE_FOR = {'SaloonH': 't_saloon', 'SaloonY': 't_saloon', 'SaloonV': 't_saloon', 'LightH': 't_light', 'LightY': 't_light',
            'WoodSilverH': 't_silver', 'WoodSilverV': 't_batten', 'Stucco': 'stucco',
            'SunEvenH': 't_sun', 'SunEvenY': 't_sun', 'WoodSilverY': 't_silver', 'BarnRedV': 't_barnred', 'BarnRedH': 't_barnred',
            'ChapelWhiteH': 't_chapel', 'ChapelWhiteY': 't_chapel'}   # round 9


def uv_params(V, faces, G=None, A2=None):
    """Per corner (u in studs along the grain, v 0..1 across the face), turned into atlas UVs on export.
    V: the primitive's own vertex positions; the grain runs along G (default: its longest extent)."""
    if G is None:
        lo = [min(v[i] for v in V) for i in range(3)]
        hi = [max(v[i] for v in V) for i in range(3)]
        order = sorted(range(3), key=lambda i: hi[i] - lo[i], reverse=True)
        G, A2 = AXES[order[0]], AXES[order[1]]
    out = []
    for f in faces:
        P = [V[k] for k in f]
        n = Vector((0.0, 0.0, 0.0))
        for i in range(len(P)):
            a, c = P[i], P[(i + 1) % len(P)]
            n += Vector(((a.y - c.y) * (a.z + c.z), (a.z - c.z) * (a.x + c.x), (a.x - c.x) * (a.y + c.y)))
        if n.length < 1e-12:
            out.append([(0.0, 0.5)] * len(P))
            continue
        n.normalize()
        T = A2 if abs(n.dot(G)) > 0.75 else G
        T = T - n * n.dot(T)
        if T.length < 1e-9:
            T = n.orthogonal()
        T.normalize()
        Bt = n.cross(T)
        us = [q.dot(T) for q in P]
        vs = [q.dot(Bt) for q in P]
        lo_, sp = min(vs), max(vs) - min(vs)
        out.append([(u, (v - lo_) / sp if sp > 1e-6 else 0.5) for u, v in zip(us, vs)])
    return out


def _obox(b, x0, y0, z0, x1, y1, z1):
    c = b.M @ Vector(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2))
    R = b.M.to_3x3()
    return dict(c=list(c), R=[list(R.col[i]) for i in range(3)], s=[abs(x1 - x0), abs(y1 - y0), abs(z1 - z0)])


def _shifted(d, dy):
    return dict(d, c=[d['c'][0], d['c'][1] + dy, d['c'][2]])


def solid(b, x0, y0, z0, x1, y1, z1):
    """An invisible collision box for the game (porch decks, posts, roofs, rails, props). Not drawn."""
    if EXPORT:
        b.COL.append(_obox(b, x0, y0, z0, x1, y1, z1))


def solid_beam(b, p, q, w, h, up=(0, 0, 1)):
    """A collision box from p to q, w wide and h thick (a sloped porch roof)."""
    if not EXPORT:
        return
    p, q = Vector(p), Vector(q)
    d = q - p
    xa = d.normalized()
    za = Vector(up) - xa * xa.dot(Vector(up))
    za.normalize()
    ya = za.cross(xa)
    old = b.M
    b.M = old @ Matrix.Translation(p) @ Matrix((xa, ya, za)).transposed().to_4x4()
    solid(b, 0.0, -w / 2, -h / 2, d.length, w / 2, h / 2)
    b.M = old


def probe(b, x0, y0, z0, x1, y1, z1):
    """A box checked in Studio after the build: nothing that collides may be inside it."""
    if EXPORT:
        b.PROBES.append(_obox(b, x0, y0, z0, x1, y1, z1))


def door_probe(b, h):
    x0, x1, z0, z1 = h
    probe(b, x0 + 0.7, -1.5, z0 + 0.6, x1 - 0.7, 1.8, z0 + 6.0)   # a player walking through, either side


def tiles_over(X, Y, x0, x1, y0, y1):
    return [(c, r) for c in range(int((x0 - X) // TILE), int(math.ceil((x1 - X) / TILE)))
            for r in range(int((y0 - Y) // TILE), int(math.ceil((y1 - Y) / TILE)))]


def grid(building, floor, x, y, z, w, d, ceiling, blocked=()):
    """A floor's furniture grid: whole 4-stud tiles from the outer corner (x, y), floor top z. Reference only."""
    assert abs(w / TILE - round(w / TILE)) < 1e-6 and abs(d / TILE - round(d / TILE)) < 1e-6, (building, w, d)
    cols, rows = round(w / TILE), round(d / TILE)
    # a stair can run past the floor's edge (the hotel's top step ends in the dining room): keep only this floor's tiles
    blocked = sorted({(c, r) for c, r in blocked if 0 <= c < cols and 0 <= r < rows})
    GRIDS.append(dict(building=building, floor=floor, x=x, y=y, z=z, cols=cols, rows=rows,
                      ceiling=ceiling, blocked=[list(t) for t in blocked]))

# ------------------------------------------------------------------ geometry builder


class B:
    """Collects boxes, lathes, prisms and raw faces into one object (one kit piece)."""

    def __init__(s, name):
        s.name = name
        s.V, s.F, s.FM, s.FR, s.mats = [], [], [], [], []
        s.UVP, s.FS, s.COL, s.PROBES = [], [], [], []   # export only: texture params, two-sided faces, colliders, checks
        s.SM = []   # per face: shade smooth (round parts)
        s.role = None
        s.M = Matrix.Identity(4)

    def mi(s, mat):
        if mat not in s.mats:
            s.mats.append(mat)
        return s.mats.index(mat)

    class _At:
        def __init__(s, b, M):
            s.b, s.M = b, M

        def __enter__(s):
            s.old = s.b.M
            s.b.M = s.b.M @ s.M
            return s.b

        def __exit__(s, *a):
            s.b.M = s.old

    def at(s, x=0, y=0, z=0, rz=0.0, ry=0.0, rx=0.0):
        return B._At(s, Matrix.Translation((x, y, z)) @ Euler((rx, ry, rz), 'XYZ').to_matrix().to_4x4())

    def hinge(s, x, y, rz):
        """Turn what is built inside about a vertical hinge line at (x, y): doors built open."""
        return B._At(s, Matrix.Translation((x, y, 0)) @ Matrix.Rotation(rz, 4, 'Z') @ Matrix.Translation((-x, -y, 0)))

    def raw(s, verts, faces, mat, r=None, uvp=None, twoside=False, smooth=False):
        r = rng.random() if r is None else r
        base = len(s.V)
        for v in verts:
            s.V.append(tuple(s.M @ Vector(v)))
        i = s.mi(mat)
        if EXPORT and uvp is None:
            uvp = uv_params([Vector(v) for v in verts], faces)
        uo = (r * 7919.31) % 1.0 * LW   # each board starts somewhere else along its strip
        for k, f in enumerate(faces):
            s.F.append([base + q for q in f])
            s.FM.append(i)
            s.FR.append(r)
            if EXPORT:
                s.UVP.append([(u + uo, v) for u, v in uvp[k]])
                s.FS.append(1 if twoside else 0)
        for k in range(len(faces)):
            s.SM.append(bool(smooth[k]) if isinstance(smooth, (list, tuple)) else bool(smooth))

    def box(s, x0, y0, z0, x1, y1, z1, mat, bev=0.035, r=None, rot=None):
        x0, x1 = min(x0, x1), max(x0, x1)
        y0, y1 = min(y0, y1), max(y0, y1)
        z0, z1 = min(z0, z1), max(z0, z1)
        sx, sy, sz = x1 - x0, y1 - y0, z1 - z0
        if min(sx, sy, sz) < 1e-4:
            return
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=(sx, sy, sz), verts=bm.verts)
        if FLAT and min(sx, sy, sz) < 0.5:
            bev = 0.0   # flat export: thin trim is a plain box (12 triangles, not 44); posts and beams keep the bevel
        bv = min(bev, 0.3 * min(sx, sy, sz))
        if bv > 0.004:
            bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bv, segments=1, affect='EDGES', profile=0.5)
        bm.verts.index_update()
        fl = [[v.index for v in f.verts] for f in bm.faces]
        ctr = Vector(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2))
        uvp = None
        if EXPORT:   # texture coordinates follow the board itself, before its little lean
            order = sorted(range(3), key=lambda i: (sx, sy, sz)[i], reverse=True)
            uvp = uv_params([v.co + ctr for v in bm.verts], fl, AXES[order[0]], AXES[order[1]])
        if rot:
            bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Euler(rot, 'XYZ').to_matrix())
        bmesh.ops.translate(bm, verts=bm.verts, vec=ctr)
        s.raw([v.co.copy() for v in bm.verts], fl, mat, r, uvp)
        bm.free()

    def beam(s, p, q, w, h, mat, bev=0.04, up=(0, 0, 1)):
        """A box from point p to point q with cross-section w (sideways) x h (along 'up')."""
        p, q = Vector(p), Vector(q)
        d = q - p
        L = d.length
        xa = d.normalized()
        za = Vector(up) - xa * xa.dot(Vector(up))
        if za.length < 1e-4:
            za = Vector((0, 1, 0)) - xa * xa.dot(Vector((0, 1, 0)))
        za.normalize()
        ya = za.cross(xa)
        R = Matrix((xa, ya, za)).transposed().to_4x4()
        with s.at() as _:
            old = s.M
            s.M = old @ Matrix.Translation(p) @ R
            s.box(0, -w / 2, -h / 2, L, w / 2, h / 2, mat, bev)
            s.M = old

    def lathe(s, c, prof, mat, seg=10, axis='Z', r=None, smooth=False):
        if smooth:
            s.lathe_smooth(c, prof, mat, seg, axis, r)
            return
        verts, faces = [], []
        for rad, h in prof:
            for k in range(seg):
                a = 2 * PI * k / seg
                verts.append(Vector((rad * math.cos(a), rad * math.sin(a), h)))
        n = len(prof)
        for i in range(n - 1):
            for k in range(seg):
                faces.append((i * seg + k, i * seg + (k + 1) % seg, (i + 1) * seg + (k + 1) % seg, (i + 1) * seg + k))
        if prof[0][0] > 0:
            faces.append(tuple(reversed(range(seg))))
        if prof[-1][0] > 0:
            faces.append(tuple(range((n - 1) * seg, n * seg)))
        R = Matrix.Identity(3)
        if axis == 'X':
            R = Matrix.Rotation(PI / 2, 3, 'Y')
        elif axis == 'Y':
            R = Matrix.Rotation(-PI / 2, 3, 'X')
        s.raw([R @ v + Vector(c) for v in verts], faces, mat, r, uv_params(verts, faces, AXES[2], AXES[0]) if EXPORT else None)

    def lathe_smooth(s, c, prof, mat, seg, axis, r):
        """A lathe shaded smooth round its axis, crisp where the profile turns by more than 35 degrees (each run
        between such corners gets its own vertices) and flat end caps."""
        r = rng.random() if r is None else r
        runs, cur = [], [prof[0]]
        for i in range(1, len(prof)):
            cur.append(prof[i])
            if i < len(prof) - 1:
                ax, ay = prof[i][0] - prof[i - 1][0], prof[i][1] - prof[i - 1][1]
                bx, by = prof[i + 1][0] - prof[i][0], prof[i + 1][1] - prof[i][1]
                la, lb = math.hypot(ax, ay), math.hypot(bx, by)
                if la > 1e-6 and lb > 1e-6 and (ax * bx + ay * by) / (la * lb) < math.cos(math.radians(35)):
                    runs.append(cur)
                    cur = [prof[i]]
        runs.append(cur)
        R = Matrix.Identity(3)
        if axis == 'X':
            R = Matrix.Rotation(PI / 2, 3, 'Y')
        elif axis == 'Y':
            R = Matrix.Rotation(-PI / 2, 3, 'X')
        C = Vector(c)

        def ring_(rad, h):
            return [Vector((rad * math.cos(2 * PI * k / seg), rad * math.sin(2 * PI * k / seg), h)) for k in range(seg)]
        for run in runs:
            verts = [v for rad, h in run for v in ring_(rad, h)]
            faces = [(i * seg + k, i * seg + (k + 1) % seg, (i + 1) * seg + (k + 1) % seg, (i + 1) * seg + k)
                     for i in range(len(run) - 1) for k in range(seg)]
            s.raw([R @ v + C for v in verts], faces, mat, r, uv_params(verts, faces, AXES[2], AXES[0]) if EXPORT else None, smooth=True)
        for (rad, h), rev in ((prof[0], True), (prof[-1], False)):
            if rad > 0:
                verts = ring_(rad, h)
                f = [tuple(reversed(range(seg))) if rev else tuple(range(seg))]
                s.raw([R @ v + C for v in verts], f, mat, r, uv_params(verts, f, AXES[2], AXES[0]) if EXPORT else None)

    def prism(s, pts, plane, d0, d1, mat, r=None):
        """Extrude a 2D outline. plane 'xz': (u,v)->(u,d,v); 'yz': (u,v)->(d,u,v). Faces always point outward."""
        n = len(pts)
        def P(u, v, d):
            return (u, d, v) if plane == 'xz' else (d, u, v)
        area = sum(pts[i][0] * pts[(i + 1) % n][1] - pts[(i + 1) % n][0] * pts[i][1] for i in range(n))
        hand = -1 if plane == 'xz' else 1        # (u, v, d) -> world is left-handed for 'xz'
        verts = [P(u, v, d0) for u, v in pts] + [P(u, v, d1) for u, v in pts]
        faces = [tuple(reversed(range(n))), tuple(range(n, 2 * n))]
        for i in range(n):
            j = (i + 1) % n
            faces.append((i, j, n + j, n + i))
        if hand * (1 if area > 0 else -1) * (1 if d1 > d0 else -1) < 0:
            faces = [tuple(reversed(f)) for f in faces]
        s.raw(verts, faces, mat, r)

    def open_box(s, x0, x1, y0, y1, z0, z1, mat):
        v = [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0), (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)]
        s.raw(v, [(3, 2, 6, 7), (0, 3, 7, 4), (1, 5, 6, 2), (4, 7, 6, 5), (0, 1, 2, 3)], mat, 0.5)

    def build(s):
        me = bpy.data.meshes.new(s.name)
        me.from_pydata(s.V, [], s.F)
        for m in s.mats:
            me.materials.append(m)
        me.polygons.foreach_set('material_index', s.FM)
        if any(s.SM):
            try:
                me.polygons.foreach_set('use_smooth', s.SM)
            except (AttributeError, TypeError):
                sh = me.attributes.get('sharp_face') or me.attributes.new('sharp_face', 'BOOLEAN', 'FACE')
                sh.data.foreach_set('value', [not q for q in s.SM])
        a = me.attributes.new('rand', 'FLOAT', 'FACE')
        a.data.foreach_set('value', s.FR)
        if EXPORT:
            uv = me.attributes.new('uvp', 'FLOAT2', 'CORNER')
            uv.data.foreach_set('vector', [c for f in s.UVP for q in f for c in q])
            tw = me.attributes.new('twoside', 'INT', 'FACE')
            tw.data.foreach_set('value', s.FS)
        me.update()
        ob = bpy.data.objects.new(s.name, me)
        COLL.objects.link(ob)
        return ob


PIECES = []      # (object, group) for the stats table


def piece(name, group, role=None):
    b = B(name)
    b.group = group
    b.role = role
    PIECES.append(b)
    return b

# ------------------------------------------------------------------ walls


def minus(a, b, cuts):
    segs = [(a, b)]
    for c0, c1 in sorted(cuts):
        new = []
        for s0, s1 in segs:
            if c1 <= s0 or c0 >= s1:
                new.append((s0, s1))
                continue
            if c0 > s0:
                new.append((s0, c0))
            if c1 < s1:
                new.append((c1, s1))
        segs = new
    return [x for x in segs if x[1] - x[0] > 0.05]


def topfn(top):
    return top if callable(top) else (lambda x, t=top: t)


def board_layout(x0, x1, breaks, wmin=0.85, wmax=1.3):
    pts = sorted(set([x0, x1] + [p for p in breaks if x0 + 0.05 < p < x1 - 0.05]))
    out = []
    for a, c in zip(pts, pts[1:]):
        span = c - a
        n = max(1, round(span / 1.05))
        ws = [rng.uniform(wmin, wmax) for _ in range(n)]
        k = span / sum(ws)
        x = a
        for w in ws:
            out.append((x, x + w * k))
            x += w * k
    return out


def wall_bb(b, x0, x1, zb, top, holes, mb, mbat=None, left_batten=True):
    """Vertical boards with battens over the seams (board-and-batten)."""
    mbat = mbat or mb
    tf = topfn(top)
    boards = board_layout(x0, x1, [h[0] for h in holes] + [h[1] for h in holes])
    for a, c in boards:
        zt = tf((a + c) / 2) + rng.uniform(-0.04, 0.06)
        segs = [(zb + rng.uniform(0.05, 0.22), zt)]
        for h0, h1, hz0, hz1 in holes:
            if a >= h0 - 1e-6 and c <= h1 + 1e-6:
                segs = [s for seg in segs for s in minus(seg[0], seg[1], [(hz0, hz1)])]
        for s0, s1 in segs:
            b.box(a + 0.02, 0.0, s0, c - 0.02, 0.2, s1, mb, 0.03, rot=(rng.gauss(0, 0.004), rng.gauss(0, 0.003), 0))
    seams = [x for (_, x) in boards[:-1]] + ([x0] if left_batten else [])
    for x in seams:
        zt = min(tf(x - 0.3), tf(x + 0.3)) - 0.05
        cuts = [(hz0 - 0.4, hz1 + 1.0) for h0, h1, hz0, hz1 in holes if h0 - 0.6 <= x <= h1 + 0.6]
        for s0, s1 in minus(zb + 0.12, zt, cuts):
            b.box(x - 0.14, -0.12, s0, x + 0.14, 0.0, s1, mbat, 0.03, rot=(0, rng.gauss(0, 0.003), 0))


def wall_lap(b, x0, x1, zb, top, holes, m, row=0.85, run=(4.5, 9.0)):
    """Horizontal lapped boards, staggered butt joints, bottom edge kicked out. run: board lengths
    (the saloon's run the whole bay). Under a sloped or curved top the top boards are cut to the curve,
    so the edge follows it cleanly with no trim over it."""
    tf = topfn(top)
    z = zb + 0.12
    while True:
        z1 = z + row + 0.1
        xs = [x0 + i * 0.25 for i in range(int((x1 - x0) / 0.25) + 1)]
        runs, cur = [], None
        for x in xs:
            ok = tf(x) >= z + 0.2
            if ok and cur is None:
                cur = [x, x]
            elif ok:
                cur[1] = x
            elif cur:
                runs.append(cur)
                cur = None
        if cur:
            runs.append(cur)
        if not runs:
            break
        for ra, rb in runs:
            cuts = [(h0, h1) for h0, h1, hz0, hz1 in holes if z < hz1 and z1 > hz0]
            for s0, s1 in minus(ra, rb, cuts):
                # where the top dips into this row the boards are cut to it; elsewhere they keep their full length
                spans, a, full = [], s0, tf(s0 + 0.01) >= z1
                for x in [s0 + 0.25 * i for i in range(1, int((s1 - s0) / 0.25) + 1)] + [s1]:
                    f = tf(min(x, s1 - 0.01)) >= z1
                    if f != full:
                        spans.append((a, x, full))
                        a, full = x, f
                spans.append((a, s1, full))
                for a, c, full in spans:
                    hs = [tf(a + (c - a) * k / 8) for k in range(9)]
                    flat = full or max(hs) - min(hs) < 0.03
                    p = a
                    while p < c - 0.05:
                        q = min(c, p + rng.uniform(*run))
                        if c - q < 1.5:
                            q = c
                        if flat:
                            zt = min(z1, tf((p + q) / 2))
                            b.box(p + 0.015, 0.0, z, q - 0.015, 0.17, zt, m, 0.03, rot=(-0.05 + rng.gauss(0, 0.008), 0, rng.gauss(0, 0.002)))
                        else:
                            sloped_board(b, p + 0.015, q - 0.015, z, z1, tf, m, 0.0, 0.17, -0.05 + rng.gauss(0, 0.008))
                        p = q
        z += row
    backing(b, x0, x1, zb, tf, holes, m, 0.16, 0.21)


def sloped_board(b, p, q, z, z1, tf, m, y0, y1, tilt=0.0, step=0.5):
    """A board whose top edge follows a sloped or curved wall top (no cap board over it)."""
    xs = [p] + [k * step for k in range(int(p / step) + 1, int(q / step) + 1) if p + 0.05 < k * step < q - 0.05] + [q]
    tops = [max(z + 0.04, min(z1, tf(x))) for x in xs]
    if max(tops) - z < 0.12:
        return
    zc = (z + z1) / 2
    yc = (y0 + y1) / 2
    pts = [(xs[0], z - zc), (xs[-1], z - zc)] + [(x, t - zc) for x, t in reversed(list(zip(xs, tops)))]
    pts = [pts[0]] + pts[1:]
    with b.at(0.0, yc, zc, rx=tilt):
        b.prism(pts, 'xz', y0 - yc, y1 - yc, m)


def backing(b, x0, x1, zb, tf, holes, m, y0, y1, step=2.0):
    """Boards behind the face, cut around openings: no see-through gaps, and a solid inside for walk-in shells.
    Under a sloped or curved top the top piece follows it."""
    pts = sorted(set([x0, x1] + [e for hh in holes for e in hh[:2] if x0 < e < x1] +
                     [x0 + step * k for k in range(1, int((x1 - x0) / step) + 1) if x0 + step * k < x1 - 0.05]))
    for a, c in zip(pts, pts[1:]):
        hs = [tf(a + 0.01 + (c - a - 0.02) * k / 6) for k in range(7)]
        zt = min(hs) - 0.08
        cuts = [(hz0, hz1) for h0, h1, hz0, hz1 in holes if h0 < c - 1e-3 and h1 > a + 1e-3]
        for s0, s1 in minus(zb + 0.1, zt, cuts):
            b.box(a, y0, s0, c, y1, s1, m, 0.0)
        if max(hs) - min(hs) > 0.03 and not any(hz1 > zt for h0, h1, hz0, hz1 in holes if h0 < c - 1e-3 and h1 > a + 1e-3):
            sloped_board(b, a, c, zt, max(hs), lambda x: tf(x) - 0.08, m, y0, y1, 0.0, 0.25)


def wall_stucco(b, x0, x1, zb, top, holes, m, res=0.5):
    tf = topfn(top)
    nx = max(1, round((x1 - x0) / res))
    zt_max = max(tf(x0 + (x1 - x0) * i / nx) for i in range(nx + 1))
    nz = max(1, round((zt_max - zb) / res))
    seed = rng.random() * 100
    verts, faces = [], []
    for j in range(nz + 1):
        for i in range(nx + 1):
            x = x0 + (x1 - x0) * i / nx
            z = min(zb + (zt_max - zb) * j / nz, tf(x))
            y = -0.07 * noise.noise(Vector((x * 0.3, z * 0.3, seed))) - 0.025 * noise.noise(Vector((x * 1.6, z * 1.6, seed + 7)))
            if i in (0, nx):
                y *= 0.3
            verts.append((x, y - 0.05, z))
    for j in range(nz):
        for i in range(nx):
            cx = x0 + (x1 - x0) * (i + 0.5) / nx
            cz = zb + (zt_max - zb) * (j + 0.5) / nz
            if cz > tf(cx):
                continue
            if any(h0 < cx < h1 and hz0 < cz < hz1 for h0, h1, hz0, hz1 in holes):
                continue
            a = j * (nx + 1) + i
            faces.append((a, a + 1, a + nx + 2, a + nx + 1))
    b.raw(verts, faces, m, 0.3)
    for h0, h1, hz0, hz1 in holes:   # thick reveals
        b.box(h0 - 0.05, -0.05, hz0, h0, 0.9, hz1, m, 0.0)
        b.box(h1, -0.05, hz0, h1 + 0.05, 0.9, hz1, m, 0.0)
        b.box(h0, -0.05, hz1, h1, 0.9, hz1 + 0.05, m, 0.0)
    backing(b, x0, x1, zb, tf, holes, m, 0.05, 0.6)


def wall_brick(b, x0, x1, zb, top, holes, m):
    tf = topfn(top)
    if callable(top) and len({round(tf(x0 + (x1 - x0) * f), 3) for f in (0.01, 0.5, 0.99)}) > 1:
        n = max(1, int((x1 - x0) / 0.5))
        for i in range(n):   # a shaped top (pediment) is built in narrow strips under the cornice
            a, c = x0 + (x1 - x0) * i / n, x0 + (x1 - x0) * (i + 1) / n
            wall_brick(b, a, c, zb, tf((a + c) / 2), [h for h in holes if h[0] < c and h[1] > a], m)
        return
    zt = tf((x0 + x1) / 2)
    edges = sorted(set([zb, zt] + [z for h in holes for z in (h[2], h[3]) if zb < z < zt]))
    for a, c in zip(edges, edges[1:]):
        cuts = [(h0, h1) for h0, h1, hz0, hz1 in holes if hz0 < c and hz1 > a]
        for s0, s1 in minus(x0, x1, cuts):
            b.box(s0, -0.02, a, s1, 0.6, c, m, 0.0, r=0.5)
    for h0, h1, hz0, hz1 in holes:
        b.box(h0 - 0.02, 0.0, hz0, h0 + 0.02, 0.8, hz1, m, 0.0)
        b.box(h1 - 0.02, 0.0, hz0, h1 + 0.02, 0.8, hz1, m, 0.0)


def simplify(pts, tol=0.01):
    """Drop outline points that sit on the line between their neighbours."""
    out = [pts[0]]
    for i in range(1, len(pts) - 1):
        (ax, az), (px, pz), (cx, cz) = out[-1], pts[i], pts[i + 1]
        dx, dz = cx - ax, cz - az
        L = math.hypot(dx, dz)
        if L < 1e-9 or abs((px - ax) * dz - (pz - az) * dx) / L > tol:
            out.append(pts[i])
    out.append(pts[-1])
    return out


def wall_flat(b, x0, x1, zb, top, holes, m, y1=0.3):
    """Export: the wall as a few flat slabs round its openings (front face at y = 0, inside face at y1). The boards
    are in the tiling texture. A shaped top (gable, arch) is one slab cut to the curve. Every plain slab also
    gets a collision box, so the wall itself needs no mesh collision."""
    tf = topfn(top)
    xs = sorted(set([x0, x1] + [e for h in holes for e in h[:2] if x0 + 1e-3 < e < x1 - 1e-3]))
    for a, c in zip(xs, xs[1:]):
        cuts = [(hz0, hz1) for h0, h1, hz0, hz1 in holes if h0 < c - 1e-3 and h1 > a + 1e-3]
        n = max(2, int((c - a) / 0.25))
        samp = [a + (c - a) * k / n for k in range(n + 1)]
        hs = [tf(x) for x in samp]
        shaped = max(hs) - min(hs) > 0.03
        segs = minus(zb, max(hs), cuts)
        for i, (s0, s1) in enumerate(segs):
            if shaped and s1 > min(hs) + 1e-3:
                pts = simplify([(a, s0), (c, s0)] + [(x, h) for x, h in reversed(list(zip(samp, hs)))])
                b.prism(pts, 'xz', 0.0, y1, m)
                if min(hs) - s0 > 0.2:
                    solid(b, a, 0.0, s0, c, y1, min(hs))
            else:
                b.box(a, 0.0, s0, c, y1, s1, m, 0.0)
                solid(b, a, 0.0, s0, c, y1, s1)


def window_solid(b, style, h):
    """Flat export: a collision box filling a window opening (the window itself does not collide)."""
    if FLAT:
        solid(b, h[0], 0.0, h[2], h[1], 0.6 if style == 'stucco' else 0.3, h[3])


def wall(b, style, x0, x1, zb, top, holes, mats):
    if FLAT:
        wall_flat(b, x0, x1, zb, top, holes, MAT[TILE_FOR[mats['wall'].name]], 0.6 if style == 'stucco' else 0.3)
        return
    if style == 'bb':
        wall_bb(b, x0, x1, zb, top, holes, mats['wall'], mats.get('batten'))
    elif style == 'lap':
        wall_lap(b, x0, x1, zb, top, holes, mats['wall'], run=mats.get('run', (4.5, 9.0)))
    elif style == 'stucco':
        wall_stucco(b, x0, x1, zb, top, holes, mats['wall'])
    elif style == 'brick':
        wall_brick(b, x0, x1, zb, top, holes, mats['wall'])

# ------------------------------------------------------------------ trims around openings


def casing_wood(b, h, m, sill=True):
    x0, x1, z0, z1 = h
    zb = z0 if sill else z0 - 0.02
    b.box(x0 - 0.55, -0.26, zb, x0, 0.03, z1, m, 0.04)
    b.box(x1, -0.26, zb, x1 + 0.55, 0.03, z1, m, 0.04)
    b.box(x0 - 0.7, -0.28, z1, x1 + 0.7, 0.03, z1 + 0.8, m, 0.04)
    b.box(x0 - 0.9, -0.48, z1 + 0.8, x1 + 0.9, 0.05, z1 + 1.02, m, 0.04)
    if sill:
        b.box(x0 - 0.85, -0.6, z0 - 0.24, x1 + 0.85, 0.05, z0, m, 0.04, rot=(-0.06, 0, 0))
        b.box(x0 - 0.45, -0.2, z0 - 0.85, x1 + 0.45, 0.02, z0 - 0.24, m, 0.03)


def casing_timber(b, h, m, sill=True):
    x0, x1, z0, z1 = h
    b.box(x0 - 0.9, -0.45, z1, x1 + 0.9, 0.35, z1 + 0.95, m, 0.08, rot=(0, rng.gauss(0, 0.01), 0))
    b.box(x0 - 0.5, -0.32, z0 - (0.0 if sill else 0.02), x0, 0.35, z1, m, 0.07)
    b.box(x1, -0.32, z0, x1 + 0.5, 0.35, z1, m, 0.07)
    if sill:
        b.box(x0 - 0.7, -0.5, z0 - 0.55, x1 + 0.7, 0.35, z0, m, 0.07)


def casing_brick(b, h, m, sill=True):
    """Plain brick: a slightly proud brick course over the opening and a wooden sill, nothing else."""
    x0, x1, z0, z1 = h
    b.box(x0 - 0.5, -0.1, z1, x1 + 0.5, 0.3, z1 + 0.95, MAT['brick'], 0.02)
    if sill:
        b.box(x0 - 0.3, -0.42, z0 - 0.3, x1 + 0.3, 0.3, z0, m, 0.04, rot=(-0.06, 0, 0))


def casing(b, style, h, mats, sill=True):
    {'bb': casing_wood, 'lap': casing_wood, 'stucco': casing_timber, 'brick': casing_brick}[style](b, h, mats['trim'], sill)

# ------------------------------------------------------------------ inserts: windows and doors


def sash(b, x0, x1, z0, z1, y, mf, cols, rows, bottom=0.22):
    t = 0.2
    b.box(x0, y, z0, x0 + t, y + 0.13, z1, mf, 0.025)
    b.box(x1 - t, y, z0, x1, y + 0.13, z1, mf, 0.025)
    b.box(x0 + t, y, z1 - t, x1 - t, y + 0.13, z1, mf, 0.025)
    b.box(x0 + t, y, z0, x1 - t, y + 0.13, z0 + bottom, mf, 0.025)
    gx0, gx1, gz0, gz1 = x0 + t, x1 - t, z0 + bottom, z1 - t
    b.box(gx0, y + 0.06, gz0, gx1, y + 0.08, gz1, MAT['glass'], 0.0)
    for i in range(1, cols):
        x = gx0 + (gx1 - gx0) * i / cols
        b.box(x - 0.045, y + 0.015, gz0, x + 0.045, y + 0.115, gz1, mf, 0.015)
    for j in range(1, rows):
        z = gz0 + (gz1 - gz0) * j / rows
        b.box(gx0, y + 0.015, z - 0.045, gx1, y + 0.115, z + 0.045, mf, 0.015)


def curtain(b, x0, x1, z0, z1, y=0.75):
    n = int((x1 - x0) / 0.3) + 1
    verts = []
    for i in range(n + 1):
        x = x0 + (x1 - x0) * i / n
        yy = y + (0.09 if i % 2 else 0.0)
        verts += [(x, yy, z0), (x, yy, z1)]
    b.raw(verts, [(2 * i, 2 * i + 2, 2 * i + 3, 2 * i + 1) for i in range(n)], MAT['lace'])


def window_sash(b, h, mf, lites=(2, 3), lace=False):
    x0, x1, z0, z1 = h
    for xx in (x0, x1 - 0.25):
        b.box(xx, 0.0, z0, xx + 0.25, 0.55, z1, mf, 0.02)
    b.box(x0, 0.0, z1 - 0.25, x1, 0.55, z1, mf, 0.02)
    b.box(x0, -0.05, z0, x1, 0.55, z0 + 0.2, mf, 0.02)
    zm = (z0 + z1) / 2
    sash(b, x0 + 0.25, x1 - 0.25, z0 + 0.2, zm + 0.07, 0.2, mf, lites[0], lites[1], 0.3)
    sash(b, x0 + 0.25, x1 - 0.25, zm - 0.07, z1 - 0.25, 0.34, mf, lites[0], lites[1])
    if lace:
        curtain(b, x0 + 0.3, x1 - 0.3, z0 + 0.3, z1 - 0.35)


def window_shop(b, h, mf, cols=4, rows=3):
    x0, x1, z0, z1 = h
    t = 0.32
    b.box(x0, -0.05, z0, x0 + t, 0.4, z1, mf, 0.03)
    b.box(x1 - t, -0.05, z0, x1, 0.4, z1, mf, 0.03)
    b.box(x0, -0.05, z1 - t, x1, 0.4, z1, mf, 0.03)
    b.box(x0, -0.05, z0, x1, 0.4, z0 + 0.4, mf, 0.03)
    gx0, gx1, gz0, gz1 = x0 + t, x1 - t, z0 + 0.4, z1 - t
    b.box(gx0, 0.2, gz0, gx1, 0.22, gz1, MAT['glass'], 0.0)
    for i in range(1, cols):
        x = gx0 + (gx1 - gx0) * i / cols
        b.box(x - 0.06, 0.08, gz0, x + 0.06, 0.2, gz1, mf, 0.02)
    for j in range(1, rows):
        z = gz0 + (gz1 - gz0) * j / rows
        b.box(gx0, 0.08, z - 0.06, gx1, 0.2, z + 0.06, mf, 0.02)


def door_frame(b, h, mf):
    x0, x1, z0, z1 = h
    b.box(x0, 0.0, z0, x0 + 0.25, 0.6, z1, mf, 0.02)
    b.box(x1 - 0.25, 0.0, z0, x1, 0.6, z1, mf, 0.02)
    b.box(x0, 0.0, z1 - 0.25, x1, 0.6, z1, mf, 0.02)
    b.box(x0 - 0.1, -0.15, z0 - 0.12, x1 + 0.1, 0.6, z0 + 0.08, MAT['brown_h'], 0.03)   # raised sill, never flush with a floor


def strap(b, x0, z, length, y, side=1):
    b.box(x0, y - 0.08, z - 0.13, x0 + side * length, y, z + 0.13, MAT['iron'], 0.02)
    b.lathe((x0 + side * length, y - 0.04, z), [(0.0, -0.04), (0.2, -0.04), (0.2, 0.04), (0.0, 0.04)], MAT['iron'], 10, 'Y')
    for k in range(3):
        b.lathe((x0 + side * (0.4 + k * length / 3.2), y - 0.1, z), [(0.0, 0.0), (0.06, 0.0), (0.05, 0.05), (0.0, 0.07)], MAT['iron'], 6, 'Y')


def door_plank(b, h, mf, mleaf):
    x0, x1, z0, z1 = h
    door_frame(b, h, mf)
    lx0, lx1 = x0 + 0.25, x1 - 0.25
    with b.hinge(lx0, 0.45, PI / 2 if OPEN_DOORS else 0.0):   # built open for the game, so players walk in
        for a, c in board_layout(lx0, lx1, [], 0.9, 1.25):
            b.box(a + 0.02, 0.25, z0 + 0.03, c - 0.02, 0.45, z1 - 0.25, mleaf, 0.03)
        for z in (z0 + 1.6, z1 - 1.9):
            strap(b, lx0 + 0.1, z, 2.6, 0.25)
        b.lathe((lx1 - 0.55, 0.12, z0 + 4.3), [(0.0, -0.15), (0.13, -0.15), (0.13, 0.0), (0.0, 0.0)], MAT['iron'], 10, 'Y')
        b.box(lx1 - 0.75, 0.15, z0 + 4.1, lx1 - 0.35, 0.25, z0 + 4.9, MAT['iron'], 0.02)


def door_glazed(b, h, mf, mleaf, lites=(2, 3)):
    x0, x1, z0, z1 = h
    door_frame(b, h, mf)
    lx0, lx1, top = x0 + 0.25, x1 - 0.25, z1 - 0.25
    y0, y1 = 0.22, 0.45
    with b.hinge(lx0, y1, PI / 2 if OPEN_DOORS else 0.0):
        glazed_leaf(b, lx0, lx1, top, z0, y0, y1, mleaf, lites)


def glazed_leaf(b, lx0, lx1, top, z0, y0, y1, mleaf, lites):
    b.box(lx0, y0, z0, lx0 + 0.55, y1, top, mleaf, 0.03)
    b.box(lx1 - 0.55, y0, z0, lx1, y1, top, mleaf, 0.03)
    b.box(lx0 + 0.55, y0, top - 0.55, lx1 - 0.55, y1, top, mleaf, 0.03)
    b.box(lx0 + 0.55, y0, z0 + 3.6, lx1 - 0.55, y1, z0 + 4.3, mleaf, 0.03)
    b.box(lx0 + 0.55, y0, z0, lx1 - 0.55, y1, z0 + 0.9, mleaf, 0.03)
    xm = (lx0 + lx1) / 2
    b.box(xm - 0.25, y0, z0 + 0.9, xm + 0.25, y1, z0 + 3.6, mleaf, 0.03)
    for a, c in ((lx0 + 0.55, xm - 0.25), (xm + 0.25, lx1 - 0.55)):
        b.box(a, y0 + 0.08, z0 + 0.9, c, y1, z0 + 3.6, mleaf, 0.03)
        b.box(a + 0.25, y0 - 0.02, z0 + 1.15, c - 0.25, y1, z0 + 3.35, mleaf, 0.12)
    gx0, gx1, gz0, gz1 = lx0 + 0.55, lx1 - 0.55, z0 + 4.3, top - 0.55
    b.box(gx0, y0 + 0.1, gz0, gx1, y0 + 0.12, gz1, MAT['glass'], 0.0)
    for i in range(1, lites[0]):
        x = gx0 + (gx1 - gx0) * i / lites[0]
        b.box(x - 0.05, y0 + 0.03, gz0, x + 0.05, y0 + 0.11, gz1, mleaf, 0.015)
    for j in range(1, lites[1]):
        z = gz0 + (gz1 - gz0) * j / lites[1]
        b.box(gx0, y0 + 0.03, z - 0.05, gx1, y0 + 0.11, z + 0.05, mleaf, 0.015)
    curtain(b, gx0, gx1, gz0, gz1, 0.62)
    b.lathe((lx1 - 0.45, y0, z0 + 4.0), [(0.0, 0.0), (0.06, 0.0), (0.06, -0.18), (0.16, -0.22), (0.14, -0.36), (0.0, -0.38)], MAT['brass'], 10, 'Y')


def batwings(b, h, mf, mleaf):
    x0, x1, z0, z1 = h
    door_frame(b, h, mf)
    xm = (x0 + x1) / 2
    for a, c, side in ((x0 + 0.3, xm - 0.04, 1), (xm + 0.04, x1 - 0.3, -1)):
        lo, hi = z0 + 1.4, z0 + 4.9   # knee to shoulder on a 5.2-stud player, so heads show over them
        with b.hinge(a if side == 1 else c, 0.08, (side * PI / 2) if OPEN_DOORS else 0.0):
            batwing_leaf(b, a, c, side, lo, hi, mleaf)


def batwing_leaf(b, a, c, side, lo, hi, mleaf):
    if True:
        b.box(a, -0.12, lo, a + 0.3, 0.08, hi + (0.5 if side == 1 else 0.0), mleaf, 0.03)
        b.box(c - 0.3, -0.12, lo, c, 0.08, hi + (0.0 if side == 1 else 0.5), mleaf, 0.03)
        b.box(a, -0.12, lo, c, 0.08, lo + 0.45, mleaf, 0.03)
        n = 7
        for k in range(n):   # curved top rail in steps
            u0, u1 = a + (c - a) * k / n, a + (c - a) * (k + 1) / n
            f = (k + 0.5) / n
            lift = 0.5 * ((1 - f) if side == 1 else f) ** 2
            b.box(u0, -0.12, hi - 0.4 + lift, u1 + 0.01, 0.08, hi + lift, mleaf, 0.02)
        z = lo + 0.55
        while z < hi - 0.5:
            b.box(a + 0.3, -0.05, z, c - 0.3, 0.02, z + 0.3, mleaf, 0.01, rot=(0.6, 0, 0))
            z += 0.32
        for zz in (lo + 0.8, hi - 0.6):
            b.box(a if side == 1 else c - 0.02, -0.16, zz, (a + 0.02) if side == 1 else c, 0.0, zz + 0.4, MAT['iron'], 0.0)


def door_heavy(b, h, mf):
    x0, x1, z0, z1 = h
    door_plank(b, h, mf, MAT['dark_v'])
    for z in (z0 + 1.2, (z0 + z1) / 2, z1 - 1.5):
        b.box(x0 + 0.3, 0.12, z - 0.18, x1 - 0.3, 0.22, z + 0.18, MAT['iron'], 0.02)
        for k in range(7):
            xx = x0 + 0.6 + k * (x1 - x0 - 1.2) / 6
            b.lathe((xx, 0.12, z), [(0, 0), (0.07, 0), (0.05, -0.05), (0, -0.06)], MAT['iron'], 6, 'Y')
    xm = (x0 + x1) / 2
    b.box(xm - 0.7, 0.1, z1 - 3.6, xm + 0.7, 0.22, z1 - 2.4, MAT['iron'], 0.02)
    for k in range(4):
        xx = xm - 0.5 + k / 3
        b.box(xx - 0.05, 0.04, z1 - 3.5, xx + 0.05, 0.12, z1 - 2.5, MAT['iron'], 0.0)


def bars(b, h, y, gap=0.45):
    """Round iron bars across an opening, two flat cross straps."""
    x0, x1, z0, z1 = h
    n = max(2, int((x1 - x0) / gap))
    for i in range(1, n):
        x = x0 + (x1 - x0) * i / n
        b.lathe((x, y, z0 - 0.1), [(0.0, 0.0), (0.075, 0.0), (0.075, z1 - z0 + 0.2), (0.0, z1 - z0 + 0.2)], MAT['iron'], 6 if FLAT else 8)
    for z in (z0 + (z1 - z0) * 0.3, z0 + (z1 - z0) * 0.7):
        b.box(x0, y - 0.12, z - 0.1, x1, y - 0.06, z + 0.1, MAT['iron'], 0.01)


def window_barred(b, h, mf):
    bars(b, h, 0.3)


# ------------------------------------------------------------------ story modules
# A module is one 4- or 8-stud bay of one story: its wall, its opening, its casing.

OPEN = {   # opening rectangle relative to the module: (x offset from centre, half width, z0, z1) from the story floor
    'window': (1.8, 4.2, 10.2), 'shop': (3.2, 2.4, 9.0), 'door': (3.0, 0.0, 9.0), 'barred': (2.0, 5.2, 9.6),
    'tall': (1.8, 3.4, 10.4),
}


def module(name, group, style, kind, mats, x0, w, zb, floor, top, variant=None, lace=False):
    """Build one story module as two pieces: the wall (with casing) and its insert."""
    bw = piece(name, group, 'wall')
    hole = None
    if kind in OPEN:
        hw, a, c = OPEN[kind]
        xc = x0 + w / 2
        base = floor if kind in ('door', 'shop') else zb
        hole = (xc - hw, xc + hw, base + a, base + c)
    holes = [hole] if hole else []
    wall(bw, style, x0, x0 + w, zb, top, holes, mats)
    if hole:
        casing(bw, style, hole, mats, sill=kind not in ('door',))
        if kind != 'door':
            window_solid(bw, style, hole)
        if kind == 'door':
            door_probe(bw, hole)
        bi = piece(name + '_' + (variant or kind), group, 'door' if kind == 'door' else 'window')
        mf = mats['trim']
        if kind == 'window':
            window_sash(bi, hole, mf, lace=lace)
        elif kind == 'tall':
            window_sash(bi, hole, mf, (1, 2), lace=lace)
        elif kind == 'shop':
            window_shop(bi, hole, mf)
        elif kind == 'barred':
            window_barred(bi, hole, mf)
        if kind in ('window', 'tall') and variant == 'bars':
            bars(bi, hole, 0.1, 0.5)
        if kind == 'door':
            v = variant or 'plank'
            if v == 'plank':
                door_plank(bi, hole, mf, MAT['dark_v'])
            elif v == 'glazed':
                door_glazed(bi, hole, mf, mats.get('door', MAT['green_v']))
            elif v == 'batwing':
                batwings(bi, hole, mf, mats.get('door', MAT['brown_v']))
            elif v == 'heavy':
                door_heavy(bi, hole, mf)
    return bw


def belt(b, x0, x1, z, m, deep=0.32):
    b.box(x0, -deep, z - 0.45, x1, 0.02, z + 0.45, m, 0.04)
    b.box(x0, -deep - 0.18, z + 0.45, x1, 0.02, z + 0.62, m, 0.03)


def corner(b, x, z0, z1, m, side):
    b.box(x - 0.35 if side < 0 else x - 0.25, -0.3, z0, x + 0.25 if side < 0 else x + 0.35, 0.25, z1, m, 0.04)

# ------------------------------------------------------------------ false fronts and cornices


def cornice(b, pts, mcap, mfr, brackets=True, cap_y=(-0.65, 0.35), frieze=1.1):
    for (px, pz), (qx, qz) in zip(pts, pts[1:]):
        dx, dz = qx - px, qz - pz
        L = math.hypot(dx, dz)
        if L < 1e-3:
            continue
        ang = math.atan2(dz, dx)
        with b.at(px, 0, pz, ry=-ang):
            b.box(-0.22, cap_y[0], 0.0, L + 0.22, cap_y[1], 0.36, mcap, 0.05)
            b.box(-0.1, cap_y[0] + 0.12, -0.18, L + 0.1, cap_y[1], 0.0, mcap, 0.03)
            if abs(dz) < 1e-3 and L > 1.0 and frieze:
                b.box(0.0, -0.3, -0.18 - frieze, L, 0.02, -0.18, mfr, 0.03)
                if brackets:
                    n = max(1, int(L / 1.9))
                    for k in range(n + 1):
                        u = 0.35 + (L - 0.7) * k / n
                        prof = [(0.0, 0.0), (-0.62, 0.0), (-0.62, -0.15), (-0.2, -0.45), (-0.1, -0.9), (0.0, -1.0)]
                        b.prism([(y, z - 0.18) for y, z in prof], 'yz', u - 0.15, u + 0.15, mcap)


def sign_board(bb, x0, x1, z0, z1, text, font, mboard, mink, mframe, y=-0.42, letter=0.62, depth=0.035):
    rows = max(2, round((z1 - z0) / 0.9))
    for k in range(rows):
        a = z0 + (z1 - z0) * k / rows
        c = z0 + (z1 - z0) * (k + 1) / rows
        bb.box(x0, y, a + 0.01, x1, y + 0.18, c - 0.01, mboard, 0.03)
    for (p0, q0, p1, q1) in ((x0 - 0.22, z0 - 0.22, x1 + 0.22, z0), (x0 - 0.22, z1, x1 + 0.22, z1 + 0.22), (x0 - 0.22, z0, x0, z1), (x1, z0, x1 + 0.22, z1)):
        bb.box(p0, y - 0.08, q0, p1, y + 0.2, q1, mframe, 0.03)
    if text:
        text_mesh(bb.name + '_Text', text, font, (z1 - z0) * letter, ((x0 + x1) / 2, y, (z0 + z1) / 2), mink, depth, (x1 - x0) * 0.88)


def wall_letters(bb, x0, x1, z0, z1, text, font, mink, face_y, letter=0.62, thick=0.14):
    """Cut-out letters straight on the boards, no sign board behind them. face_y: the most forward point of the
    wall there; the letters stand 0.02 in front of it, so nothing touches or overlaps."""
    if FLAT:
        face_y = 0.0   # flat walls: no battens or kicked-out boards stand forward
    o = text_mesh(bb.name + '_Text', text, font, (z1 - z0) * letter, ((x0 + x1) / 2, face_y, (z0 + z1) / 2), mink, 0.05, (x1 - x0) * 0.88)
    ys = [v.co.y for v in o.data.vertices]
    lo, hi = min(ys), max(ys)
    back = face_y - 0.02
    for v in o.data.vertices:
        v.co.y = back - (hi - v.co.y) * thick / (hi - lo)
    return o


FONT_CACHE = {}


def text_mesh(name, body, font, height, center, mat, depth, maxw):
    if font not in FONT_CACHE:
        FONT_CACHE[font] = bpy.data.fonts.load(FONTS + font, check_existing=True)
    cu = bpy.data.curves.new(name, 'FONT')
    cu.body = body
    cu.font = FONT_CACHE[font]
    cu.size = 1.0
    cu.align_x = 'CENTER'
    cu.extrude = depth
    cu.resolution_u = 4
    ob = bpy.data.objects.new(name + '_tmp', cu)
    COLL.objects.link(ob)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    bpy.data.objects.remove(ob)
    xs = [v.co.x for v in me.vertices]
    ys = [v.co.y for v in me.vertices]
    w, h = max(xs) - min(xs), max(ys) - min(ys)
    s = height / h
    if w * s > maxw:
        s = maxw / w
    cx, cy = (max(xs) + min(xs)) / 2, (max(ys) + min(ys)) / 2
    me.transform(Matrix.Translation(Vector(center) + Vector((0, -depth - 0.005, 0))) @ Matrix.Rotation(PI / 2, 4, 'X') @ Matrix.Scale(s, 4) @ Matrix.Translation((-cx, -cy, 0)))
    me.materials.append(mat)
    o = bpy.data.objects.new(name, me)
    COLL.objects.link(o)
    return o

# ------------------------------------------------------------------ porches, balconies, boardwalks


def boardwalk(b, x0, x1, depth, steps=()):
    """Deck planks run from the wall to the street; a rim board along the front."""
    if FLAT:
        b.box(x0, -depth, DECK - 0.2, x1, -0.02, DECK, MAT['t_deck'], 0.0)
        b.box(x0, -depth - 0.12, 0.0, x1, -depth + 0.2, DECK - 0.2, MAT['brown_h'], 0.04)
        solid(b, x0, -depth - 0.12, 0.0, x1, 0.0, DECK)
        for sx0, sx1 in steps:
            solid(b, sx0, -depth - 1.6, 0.0, sx1, -depth - 0.1, DECK / 2)
            b.box(sx0, -depth - 1.6, DECK / 2 - 0.18, sx1, -depth - 0.1, DECK / 2, MAT['t_deck'], 0.0)
            b.box(sx0, -depth - 1.6, 0.0, sx1, -depth - 1.3, DECK / 2 - 0.18, MAT['brown_h'], 0.03)
        return
    for a, c in board_layout(x0, x1, [], 0.65, 0.92):
        y0 = -depth + rng.uniform(0.0, 0.12)
        if rng.random() < 0.07:
            y0 += rng.uniform(0.3, 1.2)
        b.box(a + 0.03, y0, DECK - 0.2 + rng.gauss(0, 0.015), c - 0.03, -0.02, DECK + rng.gauss(0, 0.015), MAT['deck'], 0.035,
              rot=(rng.gauss(0, 0.004), rng.gauss(0, 0.01), 0))
    b.box(x0, -depth - 0.12, 0.0, x1, -depth + 0.2, DECK - 0.2, MAT['brown_h'], 0.04)
    solid(b, x0, -depth - 0.12, 0.0, x1, 0.0, DECK)
    for yy in (-depth + 1.5, -1.5):
        b.box(x0, yy - 0.3, 0.0, x1, yy + 0.3, DECK - 0.2, MAT['brown_h'], 0.03)
    for sx0, sx1 in steps:
        solid(b, sx0, -depth - 1.6, 0.0, sx1, -depth - 0.1, DECK / 2)
        for a, c in board_layout(sx0, sx1, [], 0.7, 0.95):
            b.box(a + 0.03, -depth - 1.6, DECK / 2 - 0.18, c - 0.03, -depth - 0.1, DECK / 2, MAT['deck'], 0.035, rot=(0, rng.gauss(0, 0.01), 0))
        b.box(sx0, -depth - 1.6, 0.0, sx1, -depth - 1.3, DECK / 2 - 0.18, MAT['brown_h'], 0.03)


def post(b, x, y, z0, z1, m, size=0.72):
    lean = (rng.gauss(0, 0.006), rng.gauss(0, 0.006), rng.gauss(0, 0.02))
    b.box(x - size / 2, y - size / 2, z0, x + size / 2, y + size / 2, z1, m, 0.09, rot=lean)


def bracket_curved(b, x, y, z, side, m, L=1.7):
    pts = [(0.0, 0.0), (L, 0.0), (L, -0.28)]
    r = L - 0.28
    for k in range(1, 8):
        a = PI / 2 + (PI / 2) * k / 8
        pts.append((L + r * math.cos(a), -L + r * math.sin(a)))
    pts += [(0.28, -L), (0.0, -L)]
    b.prism([(x + side * u, z + v) for u, v in pts], 'xz', y - 0.17, y + 0.17, m)


def porch(b, x0, x1, depth, posts, beam_z=11.0, wall_z=12.7, roof='tin', brace='diag', post_size=0.72):
    yb = -depth + 0.4
    for px in posts:
        post(b, px, yb, DECK, beam_z, MAT['brown_v'], post_size)
        solid(b, px - post_size / 2, yb - post_size / 2, DECK, px + post_size / 2, yb + post_size / 2, beam_z)
        for side in (-1, 1):
            if brace == 'none' or (side < 0 and px - 1.0 < x0) or (side > 0 and px + 1.0 > x1):
                continue
            if brace == 'curved':
                bracket_curved(b, px + side * 0.36, yb, beam_z, side, MAT['brown_v'])
            else:
                b.beam((px + side * 0.3, yb, beam_z - 1.9), (px + side * 2.1, yb, beam_z - 0.05), 0.3, 0.38, MAT['brown_h'], up=(0, 1, 0))
    b.box(x0 - 0.3, yb - 0.42, beam_z, x1 + 0.3, yb + 0.42, beam_z + 0.95, MAT['brown_h'], 0.06)
    top_front = beam_z + 0.95
    eave_y = -depth - 0.9
    slope = (wall_z - top_front) / (0 - yb)
    z_eave = top_front - slope * (yb - eave_y)
    solid_beam(b, ((x0 + x1) / 2, 0.0, wall_z + 0.15), ((x0 + x1) / 2, eave_y, z_eave + 0.15), x1 - x0 + 0.8, 0.3)
    x = x0 + 0.2
    while x < x1:
        b.beam((x, 0.0, wall_z - 0.25), (x, eave_y + 0.2, z_eave - 0.25), 0.28, 0.5, MAT['brown_y'])
        x += 2.0
    b.box(x0, -0.35, wall_z - 1.1, x1, 0.0, wall_z - 0.5, MAT['brown_h'], 0.04)   # ledger
    if FLAT:
        b.beam(((x0 + x1) / 2, 0.15, wall_z + 0.09), ((x0 + x1) / 2, eave_y, z_eave + 0.09), x1 - x0 + 0.8, 0.12,
               MAT['t_tin'] if roof == 'tin' else MAT['t_deck'], 0.0)
    elif roof == 'tin':
        sheet = 2.6
        x = x0 - 0.4
        while x < x1 + 0.4:
            w = min(sheet, x1 + 0.4 - x)
            dz = rng.uniform(0, 0.03)
            corrugated(b, (x, 0.15, wall_z + 0.03 + dz), (w + 0.15, 0, 0), (0, eave_y - 0.15, z_eave - wall_z), MAT['tin'])
            x += sheet
    else:
        for a, c in board_layout(x0 - 0.4, x1 + 0.4, [], 0.8, 1.2):
            b.beam(((a + c) / 2, 0.1, wall_z + 0.12), ((a + c) / 2, eave_y, z_eave + 0.12), c - a - 0.06, 0.16, MAT['brown_y'], 0.03)


def corrugated(b, p0, u, v, m, pitch=0.42, amp=0.075):
    p0, u, v = Vector(p0), Vector(u), Vector(v)
    U = u.length
    uu = u.normalized()
    n = uu.cross(v.normalized()).normalized()
    if n.z < 0:
        n = -n
    steps = max(2, int(U / pitch * 6))
    verts = []
    for i in range(steps + 1):
        t = U * i / steps
        off = n * amp * math.sin(2 * PI * t / pitch)
        verts.append(p0 + uu * t + off)
        verts.append(p0 + uu * t + off + v)
    faces = [(2 * i, 2 * i + 2, 2 * i + 3, 2 * i + 1) for i in range(steps)]
    uvp = None
    if EXPORT:
        vn = v.normalized()
        vuv = [(q.dot(vn), (k // 2) / steps) for k, q in enumerate(verts)]
        uvp = [[vuv[k] for k in f] for f in faces]
    b.raw(verts, faces, m, uvp=uvp, twoside=True)


# ------------------------------------------------------------------ roofs and side walls


def shingle_roof(b, x0, x1, y0, y1, eave_z, pitch_deg, exp=0.72):
    """Gable roof (ridge front to back) of split wood shingles. Each shingle is a tilted quad plus its butt
    edge, so courses overlap like the real thing; a board sheathing underneath closes the gaps."""
    p = math.radians(pitch_deg)
    tp = math.tan(p)
    half = (x1 - x0) / 2
    xr = x0 + half
    ridge = eave_z + tp * half
    over = 1.1
    for side in (-1, 1):
        E = Vector((xr + side * (half + over), 0.0, eave_z - tp * over))
        R = Vector((xr, 0.0, ridge))
        u = R - E
        L = u.length
        u.normalize()
        n = Vector((side * math.sin(p), 0.0, math.cos(p)))
        Y = Vector((0.0, 1.0, 0.0))

        def P(s, y, h):
            return E + u * s + Y * y + n * h

        quad = [P(0, y0, 0), P(0, y1, 0), P(L, y1, 0), P(L, y0, 0)]
        b.raw(quad, [(0, 1, 2, 3) if side > 0 else (3, 2, 1, 0)], MAT['brown_y'])
        s = 0.0
        while s < L - 0.3:
            st = min(L, s + exp * 2.4)
            y = y0 - 0.12
            while y < y1 + 0.1:
                w = rng.uniform(0.55, 1.25)
                ya, yb = y + 0.025, min(y + w, y1 + 0.12) - 0.025
                sb = max(0.0, s + rng.uniform(-0.05, 0.05))
                hb = 0.13 + rng.uniform(-0.02, 0.035)
                v = [P(sb, ya, hb), P(sb, yb, hb), P(st, yb, 0.01), P(st, ya, 0.01), P(sb, ya, 0.0), P(sb, yb, 0.0)]
                f = [(0, 1, 2, 3), (4, 5, 1, 0)]
                b.raw(v, f if side > 0 else [tuple(reversed(q)) for q in f], MAT['shingle'])
                y += w
            s += exp
        b.beam(E + Vector((0, y0, -0.35)), E + Vector((0, y1, -0.35)), 0.2, 0.7, MAT['brown_h'])   # eave fascia
        with b.at(xr, 0.0, ridge + 0.15, ry=side * p):
            b.box(min(0.0, side * 1.0), y0 - 0.15, 0.0, max(0.0, side * 1.0), y1 + 0.15, 0.13, MAT['shingle'], 0.03)
    return ridge


def rake_boards(b, xr, half, eave_z, ridge, y, pitch_deg, m):
    """Fascia boards up the gable edges of a front-gable roof."""
    tp = math.tan(math.radians(pitch_deg))
    for side in (-1, 1):
        xe, ze = xr + side * (half + 1.1), eave_z - tp * 1.1
        b.beam((xe, y, ze - 0.3), (xr, y, ridge - 0.3), 0.22, 1.0, m)


def stovepipe(b, x, y, z0, h=7.0):
    b.lathe((x, y, z0), [(0.0, 0.0), (0.42, 0.0), (0.42, h), (0.0, h)], MAT['iron'], 12)
    b.lathe((x, y, z0 + h), [(0.0, 0.0), (0.5, 0.0), (0.5, 0.15), (0.95, 0.65), (0.0, 0.95)], MAT['iron'], 12)
    b.lathe((x, y, z0 - 0.1), [(0.0, 0.0), (0.9, 0.0), (0.42, 0.6), (0.0, 0.6)], MAT['tin'], 12)


def boxed_cap(b, x0, x1, z, m, proj=1.0):
    """Bodie-style false-front top: frieze board, boxed soffit, crown board and drip."""
    b.box(x0, -0.34, z - 1.25, x1, 0.02, z - 0.3, m, 0.04)
    b.box(x0 - 0.35, -proj, z - 0.42, x1 + 0.35, 0.02, z - 0.05, m, 0.04)
    b.box(x0 - 0.55, -proj - 0.2, z - 0.05, x1 + 0.55, 0.12, z + 0.32, m, 0.05)
    b.box(x0 - 0.45, -proj - 0.1, z + 0.32, x1 + 0.45, 0.05, z + 0.42, m, 0.03)


def boxed_front(b, X, segs, m):
    """Caps on every step of a false front, and a board up each exposed step edge."""
    for a, c, top in segs:
        boxed_cap(b, X + a, X + c, top, m)
    for (a, c, t), (a2, c2, t2) in zip(segs, segs[1:]):
        lo, hi = sorted((t, t2))
        x = X + c
        side = 1 if t2 > t else -1   # the board sits on the face of the taller step
        corner(b, x, lo - 0.3, hi - 0.4, m, -side)


def arch_fn(a0, a1, spring, crown):
    """Segment of a circle from a0 to a1 (measured from the building's left corner), springing at
    `spring` and rising to `crown` in the middle."""
    half, rise = (a1 - a0) / 2, crown - spring
    R = (half * half + rise * rise) / (2 * rise)
    return lambda xl: spring + math.sqrt(max(0.0, R * R - (xl - a0 - half) ** 2)) - (R - rise)


def painted(name, text, x, z, height, maxw, y=-0.05, font='ROCKEB.TTF', m=None):
    """Sign paint straight on the boards or brick (a decal in game). No shadow: it is paint."""
    o = text_mesh(name, text, font, height, (x, y, z), m or MAT['ghost'], 0.004, maxw)
    o.visible_shadow = False
    return o


def gable_roof(b, x0, x1, y0, y1, eave_z, pitch_deg, m=None, trim=None):
    m = m or MAT['tin']
    half = (x1 - x0) / 2
    rise = math.tan(math.radians(pitch_deg)) * half
    xr = x0 + half
    ridge = eave_z + rise
    over = 0.9
    for side in (-1, 1):
        xe = xr + side * (half + over)
        ze = eave_z - math.tan(math.radians(pitch_deg)) * over
        y = y0
        if FLAT:
            ym = (y0 + y1 + 0.12) / 2
            b.beam((xr, ym, ridge + 0.11), (xe, ym, ze + 0.11), y1 - y0 + 0.12, 0.12, MAT['t_tin'], 0.0)
            y = y1
        while y < y1:
            w = min(2.6, y1 - y)
            corrugated(b, (xr, y, ridge + 0.05), (0, w + 0.12, 0), (xe - xr, 0, ze - ridge), m)
            y += 2.6
        b.beam((xe, y0, ze - 0.3), (xe, y1, ze - 0.3), 0.18, 0.6, trim or MAT['brown_h'])
    b.box(xr - 0.45, y0, ridge - 0.1, xr + 0.45, y1, ridge + 0.32, MAT['tin'], 0.1)
    return ridge


def side_wall(name, group, style, mats, X, W, D, zb, top, windows=(), insert='sash', right=None, doors=(), sides=(-1, 1), floor=None,
              corners=(-1, 1)):
    """Side walls reuse the wall pieces, turned 90 degrees. Openings are measured from the street front (y)
    on both sides. right: other windows for the right wall; doors: (side, y0, y1) open doorways."""
    out = []
    z0d = floor if floor is not None else zb + DECK
    for side, ox, rz in ((-1, X, -PI / 2), (1, X + W, PI / 2)):
        if side not in sides:
            continue
        b = piece(f'{name}_Side{"L" if side < 0 else "R"}', group, 'wall')
        wins = list(right) if (side > 0 and right is not None) else list(windows)
        loc = (lambda p, q: (D - q, D - p)) if side < 0 else (lambda p, q: (p, q))
        with b.at(ox, D if side < 0 else 0.0, 0, rz=rz):
            holes = [loc(w0, w1) + (z0, z1) for (w0, w1, z0, z1) in wins]
            dh = [loc(y0, y1) + (z0d, z0d + 9.0) for s_, y0, y1 in doors if s_ == side]
            # flat export: the side wall stops at the inside of the front and rear walls, so no faces share a plane
            # at the corners (pulling one back there opened a hairline slit along the wall top)
            t = (0.6 if style == 'stucco' else 0.3) if FLAT else 0.0
            wall(b, style, t, D - t, zb, top, holes + dh, mats)
            for h in holes:
                casing(b, style, h, mats)
                window_solid(b, style, h)
                if insert == 'barred':
                    window_barred(b, h, mats['trim'])
                else:
                    window_sash(b, h, mats['trim'], (2, 2))
            for h in dh:
                casing(b, style, h, mats, sill=False)
                door_frame(b, h, mats['trim'])
                door_probe(b, h)
            if side in corners:   # a shaped top (gable end) stops the corner board at the eave
                corner(b, 0.0 if side > 0 else D, zb, topfn(top)(0.0), mats['trim'], -1 if side > 0 else 1)
        out.append(b)
    return out


def rear_wall(name, group, style, mats, X, W, D, zb, top, windows=(), doors=()):
    """The back wall, so every building is a closed shell you can walk into.
    top: a number or f(x measured from the building's left corner); openings measured the same way."""
    b = piece(f'{name}_Rear', group, 'wall')
    tf = topfn(top)
    with b.at(X + W, D, 0, rz=PI):
        holes = [(W - w1, W - w0, z0, z1) for (w0, w1, z0, z1) in windows]
        dh = [(W - x1, W - x0, zb + DECK, zb + DECK + 9.0) for x0, x1 in doors]
        wall(b, style, 0.0, W, zb, lambda xl: tf(W - xl), holes + dh, mats)
        for h in holes:
            casing(b, style, h, mats)
            window_solid(b, style, h)
            window_sash(b, h, mats['trim'], (2, 2))
        for h in dh:
            casing(b, style, h, mats, sill=False)
            door_frame(b, h, mats['trim'])
            door_probe(b, h)
    return b


def gable_top(W, eave, pitch_deg):
    tp = math.tan(math.radians(pitch_deg))
    return lambda xr: eave + tp * (W / 2 - abs(xr - W / 2))


def gambrel_top(W, eave, kx, low_deg, up_deg):
    """The barn outline: steep lower slopes up to the knuckles kx in from each wall, shallow upper slopes to the ridge."""
    tl, tu = math.tan(math.radians(low_deg)), math.tan(math.radians(up_deg))
    def top(xr):
        d = min(xr, W - xr)
        return eave + (tl * d if d <= kx else tl * kx + tu * (d - kx))
    return top


def gambrel_roof(b, x0, x1, y0, y1, eave_z, kx, low_deg, up_deg, trim, over=0.6):
    """A gambrel (barn) roof, ridge along y: tin sheets on four slopes. The flat export gets one tiled slab per slope.
    Each slope also gets a thin collision box, because the roof mesh itself must not collide: as one hull it would
    fill the hayloft under it. Returns (knuckle z, ridge z)."""
    W = x1 - x0
    tl, tu = math.tan(math.radians(low_deg)), math.tan(math.radians(up_deg))
    zk = eave_z + tl * kx
    ridge = zk + tu * (W / 2 - kx)
    xr = x0 + W / 2
    ym = (y0 + y1) / 2
    for side in (-1, 1):
        xk = xr + side * (W / 2 - kx)
        xe = xr + side * (W / 2 + over)
        ze = eave_z - tl * over
        for (pa, pb) in (((xr, ridge), (xk, zk)), ((xk, zk), (xe, ze))):
            if FLAT:
                b.beam((pa[0], ym + 0.06, pa[1] + 0.11), (pb[0], ym + 0.06, pb[1] + 0.11), y1 - y0 + 0.12, 0.12, MAT['t_tin'], 0.0)
            else:
                y = y0
                while y < y1:
                    w = min(2.6, y1 - y)
                    corrugated(b, (pa[0], y, pa[1] + 0.05), (0, w + 0.12, 0), (pb[0] - pa[0], 0, pb[1] - pa[1]), MAT['tin'])
                    y += 2.6
            solid_beam(b, (pa[0], ym, pa[1] - 0.15), (pb[0], ym, pb[1] - 0.15), y1 - y0, 0.25)
        b.beam((xk, y0, zk + 0.02), (xk, y1, zk + 0.02), 0.34, 0.26, MAT['tin'], 0.05)   # flashing over the knuckle
        b.beam((xe, y0, ze - 0.3), (xe, y1, ze - 0.3), 0.18, 0.6, trim)
    b.box(xr - 0.45, y0, ridge - 0.1, xr + 0.45, y1, ridge + 0.32, MAT['tin'], 0.1)
    return zk, ridge


def floor_planks(b, x0, x1, y0, y1, z, cut=None, m=None):
    """Plank floor with its top at z, boards running front to back; cut = (x0, x1, y0, y1) left open (stairwell)."""
    m = m or MAT['deck']
    if FLAT:
        rects = [(x0, x1, y0, y1)]
        if cut:
            rects = [(x0, cut[0], y0, y1), (cut[1], x1, y0, y1), (cut[0], cut[1], y0, cut[2]), (cut[0], cut[1], cut[3], y1)]
        for a, c, p, q in rects:
            if c - a > 0.05 and q - p > 0.05:
                b.box(a, p, z - 0.4, c, q, z, MAT['t_deck'], 0.0)
        return
    for a, c in board_layout(x0, x1, [cut[0], cut[1]] if cut else [], 0.8, 1.15):
        spans = [(y0, y1)]
        if cut and a >= cut[0] - 1e-6 and c <= cut[1] + 1e-6:
            spans = minus(y0, y1, [(cut[2], cut[3])])
        for s0, s1 in spans:
            b.box(a + 0.02, s0, z - 0.4, c - 0.02, s1, z + max(-0.012, min(0.012, rng.gauss(0, 0.01))), m, 0.0)


def stairs(b, x0, x1, y0, z0, z1, run=1.05):
    """A straight stair climbing toward +y: treads, risers and two stringers. Returns where it ends."""
    n = max(2, math.ceil((z1 - z0) / 0.7))
    rise = (z1 - z0) / n
    for i in range(n):
        ya, zt = y0 + i * run, z0 + (i + 1) * rise
        b.box(x0 + 0.3, ya, zt - 0.22, x1 - 0.3, ya + run + 0.08, zt, MAT['deck'], 0.02)
        b.box(x0 + 0.3, ya, zt - rise, x1 - 0.3, ya + 0.12, zt - 0.22, MAT['brown_h'], 0.0)
    for x in (x0 + 0.15, x1 - 0.15):
        b.beam((x, y0, z0 - 0.35), (x, y0 + n * run, z1 - 0.35), 0.3, 1.1, MAT['brown_h'])
    return y0 + n * run


def railing(b, x0, x1, y, z, gaps=(), h=3.2):
    """Plain porch rail: posts, a top rail and a mid rail; gaps (x0, x1) left open for steps."""
    for a, c in minus(x0, x1, list(gaps)):
        solid(b, a, y - 0.2, z, c, y + 0.2, z + h)
        b.box(a, y - 0.2, z + h - 0.3, c, y + 0.2, z + h, MAT['brown_h'], 0.04)
        b.box(a, y - 0.12, z + h * 0.45, c, y + 0.12, z + h * 0.45 + 0.28, MAT['brown_h'], 0.03)
        n = max(1, round((c - a) / 4.0))
        for k in range(n + 1):
            xx = a + (c - a) * k / n
            b.box(xx - 0.2, y - 0.2, z, xx + 0.2, y + 0.2, z + h, MAT['brown_v'], 0.04)


def balcony(b, x0, x1, depth, z, posts, rail=False):
    """A deck over the porch roof (the corner saloon in your references), with a plain rail on three sides
    when rail is set (off for now: no outside railings). The porch posts carry on up to it; sloped side
    boards close the gap down to the porch roof."""
    floor_planks(b, x0, x1, -depth, 0.0, z)
    solid(b, x0, -depth, z - 0.4, x1, 0.0, z)
    yb = -depth + 0.4
    for px in posts:
        b.box(px - 0.36, yb - 0.36, 11.95, px + 0.36, yb + 0.36, z - 0.4, MAT['brown_v'], 0.06)
    b.box(x0 - 0.1, -depth - 0.15, 11.95, x1 + 0.1, -depth + 0.25, z - 0.38, MAT['brown_h'], 0.04)   # front fascia
    for x in (x0, x1):
        b.prism([(-depth, 11.95), (0.0, 12.45), (0.0, z - 0.38), (-depth, z - 0.38)], 'yz', x - 0.15, x + 0.15, MAT['brown_h'])
    if not rail:
        return
    railing(b, x0 + 0.2, x1 - 0.2, -depth + 0.2, z)
    for x in (x0 + 0.2, x1 - 0.2):
        with b.at(x, 0.0, 0.0, rz=PI / 2):   # side rails back to the wall
            railing(b, -depth + 0.2, -0.3, 0.0, z)


def figure(b, x, y, z=0.0, rz=0.0):
    """Stand-in player at R15 size (5.2 studs tall), only for judging scale in the renders; not a kit piece."""
    m = MAT['figure']
    with b.at(x, y, z, rz=rz):
        for sx in (-0.5, 0.5):
            b.box(sx - 0.46, -0.48, 0.0, sx + 0.46, 0.48, 2.0, m, 0.14)
        b.box(-1.0, -0.5, 2.0, 1.0, 0.5, 4.0, m, 0.18)
        for sx in (-1.5, 1.5):
            b.box(sx - 0.46, -0.46, 2.1, sx + 0.46, 0.46, 4.0, m, 0.14)
        b.lathe((0, 0, 4.02), [(0.0, 0.0), (0.42, 0.0), (0.6, 0.25), (0.62, 0.6), (0.56, 0.95), (0.35, 1.13), (0.0, 1.18)], m, 14)

# ------------------------------------------------------------------ props


def barrel(b, x, y, z=0.0, h=2.8, r=0.95):
    solid(b, x - r, y - r, z, x + r, y + r, z + h)
    prof = [(0.0, 0.0)] + [(r * (0.9 + 0.12 * math.sin(PI * k / 8)), h * k / 8) for k in range(9)] + [(r * 0.86, h - 0.05), (0.0, h - 0.12)]
    b.lathe((x, y, z), prof, MAT['brown_v'], 16)
    for f in (0.12, 0.32, 0.68, 0.88):
        rr = r * (0.9 + 0.12 * math.sin(PI * f)) + 0.02
        b.lathe((x, y, z + h * f - 0.08), [(rr, 0.0), (rr + 0.03, 0.03), (rr + 0.03, 0.13), (rr, 0.16)], MAT['iron'], 16)


def crate(b, x, y, z=0.0, s=2.2):
    solid(b, x - 0.1, y - 0.1, z, x + s + 0.1, y + s + 0.1, z + s)
    b.box(x, y, z, x + s, y + s, z + s, MAT['brown_h'], 0.06)
    for k in range(4):
        zz = z + 0.1 + k * (s - 0.2) / 4
        b.box(x - 0.06, y - 0.06, zz, x + s + 0.06, y + s + 0.06, zz + (s - 0.2) / 4 - 0.08, MAT['wood_h'], 0.03)
    for xx in (x - 0.1, x + s - 0.3):
        b.box(xx, y - 0.1, z, xx + 0.4, y + s + 0.1, z + s, MAT['brown_v'], 0.04)


def trough(b, x, y):
    L, W, H = 6.0, 1.8, 1.6
    solid(b, x - 0.15, y - 0.12, 0.0, x + L + 0.15, y + W + 0.12, H + 0.1)
    b.box(x, y, 0.0, x + L, y + 0.22, H, MAT['wood_h'], 0.04)
    b.box(x, y + W - 0.22, 0.0, x + L, y + W, H, MAT['wood_h'], 0.04)
    b.box(x - 0.15, y - 0.1, 0.0, x + 0.15, y + W + 0.1, H + 0.1, MAT['brown_v'], 0.04)
    b.box(x + L - 0.15, y - 0.1, 0.0, x + L + 0.15, y + W + 0.1, H + 0.1, MAT['brown_v'], 0.04)
    b.box(x + 0.15, y + 0.22, 0.25, x + L - 0.15, y + W - 0.22, 1.25, MAT['water'], 0.0)
    for xx in (x + 0.8, x + L - 1.1):
        b.box(xx, y - 0.12, 0.0, xx + 0.3, y + W + 0.12, 0.35, MAT['brown_h'], 0.03)


def hitch_rail(b, x, y, L=9.0):
    for xx in (x, x + L):
        post(b, xx, y, 0.0, 3.4, MAT['brown_v'], 0.6)
    b.lathe((x - 0.5, y, 3.15), [(0.0, 0.0), (0.24, 0.0), (0.27, L * 0.5), (0.24, L + 1.0), (0.0, L + 1.0)], MAT['brown_h'], 10, 'X')


def bench(b, x, y, L=5.0):
    solid(b, x, y, DECK, x + L, y + 1.2, 1.85 + DECK)
    b.box(x, y, 1.6 + DECK, x + L, y + 1.2, 1.85 + DECK, MAT['brown_h'], 0.04)
    for xx in (x + 0.3, x + L - 0.6):
        b.box(xx, y + 0.1, DECK, xx + 0.3, y + 1.1, 1.6 + DECK, MAT['brown_v'], 0.03)


def lantern(b, x, y, z):
    b.box(x - 0.05, y, z + 0.6, x + 0.05, y + 0.9, z + 0.7, MAT['iron'], 0.0)
    b.lathe((x, y - 0.1, z - 0.4), [(0.0, 0.0), (0.28, 0.0), (0.3, 0.12), (0.22, 0.2), (0.25, 0.7), (0.3, 0.75), (0.18, 0.95), (0.05, 1.05), (0.0, 1.1)], MAT['iron'], 8)
    b.lathe((x, y - 0.1, z - 0.15), [(0.0, 0.0), (0.2, 0.0), (0.2, 0.55), (0.0, 0.55)], MAT['glass'], 8)

def saddle_stand(b, x, y, z=0.0, rz=0.0):
    """A saddle on a sawhorse: the saddlery's sign of trade out on its porch."""
    with b.at(x, y, z, rz=rz):
        solid(b, -1.7, -1.0, 0.0, 1.7, 1.0, 3.7)
        for sx in (-1, 1):
            for sy in (-1, 1):
                b.beam((sx * 1.2, sy * 0.12, 2.5), (sx * 1.35, sy * 0.6, 0.0), 0.2, 0.2, MAT['brown_v'], 0.03)
        b.box(-1.6, -0.18, 2.45, 1.6, 0.18, 2.75, MAT['brown_h'], 0.04)                  # sawhorse beam
        b.box(-1.2, -0.75, 2.75, 1.15, 0.75, 2.85, MAT['leather_dark'], 0.02)            # blanket
        prof = [(-1.15, 2.85), (1.1, 2.85), (1.15, 3.05), (0.98, 3.45), (0.8, 3.4), (0.45, 3.12), (-0.35, 3.12),
                (-0.72, 3.28), (-0.9, 3.52), (-1.1, 3.38)]
        b.prism(prof, 'xz', -0.6, 0.6, MAT['leather'])                                    # seat, cantle and pommel
        b.lathe((-0.98, 0.0, 3.4), [(0.0, 0.0), (0.11, 0.0), (0.09, 0.3), (0.2, 0.36), (0.18, 0.44), (0.0, 0.44)],
                MAT['leather_dark'], 10)                                                   # horn
        for sy in (-1, 1):
            a, c = sorted((sy * 0.78, sy * 0.88))
            b.prism([(-0.52, 1.32), (0.36, 1.32), (0.22, 2.95), (-0.38, 2.95)], 'xz', a, c, MAT['leather'])   # fender, wider at the foot
            a, c = sorted((sy * 0.8, sy * 1.0))
            b.box(-0.46, a, 0.92, 0.3, c, 1.04, MAT['leather_dark'], 0.02)               # stirrup: tread
            for x0 in (-0.46, 0.2):
                b.box(x0, a, 1.04, x0 + 0.1, c, 1.32, MAT['leather_dark'], 0.0)          # and its two sides


# ------------------------------------------------------------------ buildings


def stepped(segs):
    """segs: [(x0, x1, top)] -> cornice outline with vertical steps."""
    pts = []
    for x0, x1, t in segs:
        if pts and abs(pts[-1][1] - t) > 1e-3:
            pts.append((x0, t))
        elif not pts:
            pts.append((x0, t))
        pts.append((x1, t))
    return pts


def facade(name, group, X, style, mats, stories, parapets, floor_of):
    """stories: list of (zb, [(kind, w, variant, lace)]). parapets: [(x0, x1, top or fn)]."""
    objs = []
    for si, (zb, mods) in enumerate(stories):
        x = 0.0
        for k, (kind, w, variant, lace) in enumerate(mods):
            with_top = zb + STORY
            b = module(f'{name}_S{si}_{k}_{kind}', group, style, kind, mats, X + x, w, zb, floor_of(zb), with_top, variant, lace)
            objs.append(b)
            x += w
    for k, (x0, x1, top) in enumerate(parapets):
        b = piece(f'{name}_Parapet_{k}', group, 'parapet')
        zb = stories[-1][0] + STORY
        tf = topfn(top)
        wall(b, style, X + x0, X + x1, zb, (lambda xx, tf=tf, X=X: tf(xx - X)), [], mats)
    return objs


def gunsmith(X):
    W, D = 32.0, 32.0   # whole 4-stud tiles: 8 x 8
    g = 'Gunsmith'
    grid(g, 'Ground', X, 0.0, DECK, W, D, STORY)
    mats = dict(wall=MAT['wood_v'], batten=MAT['wood_v'], trim=MAT['brown_v'])
    mods = [('plain', 4, None, False), ('shop', 8, None, False), ('door', 8, 'plank', False), ('shop', 8, None, False), ('plain', 4, None, False)]
    tops = [(0, 4, 18.5), (4, 12, 20.0), (12, 20, 22.0), (20, 28, 20.0), (28, 32, 18.5)]
    facade(g, g, X, 'bb', mats, [(0.0, mods)], tops, lambda zb: DECK)
    t = piece(f'{g}_Trim', g)
    cornice(t, [(X + a, z) for a, z in stepped(tops)], MAT['wood_h'], MAT['wood_h'], brackets=False, frieze=0.0)
    belt(t, X, X + W, STORY, MAT['wood_h'])
    for x in (X, X + W):
        corner(t, x, 0.0, 18.5, MAT['brown_v'], -1 if x == X else 1)
    wall_letters(t, X + 5.5, X + 26.5, 15.4, 18.0, 'GUNSMITH', 'ROCKEB.TTF', MAT['ink'], -0.15, letter=0.85)   # battens stand out to -0.12
    p = piece(f'{g}_Porch', g)
    porch(p, X, X + W, 8.0, [X + 0.4, X + 11.0, X + 21.0, X + W - 0.4], 11.0, 12.6, 'tin', 'diag')
    bw = piece(f'{g}_Boardwalk', g)
    boardwalk(bw, X, X + W, 8.0, [(X + 13, X + 19)])
    side_wall(g, g, 'bb', mats, X, W, D, 0.0, STORY, [(9.0, 12.6, 4.2, 10.2)])
    rear_wall(g, g, 'bb', mats, X, W, D, 0.0, gable_top(W, STORY, 24), [(14.2, 17.8, 4.2, 10.2)])
    r = piece(f'{g}_Roof', g)
    gable_roof(r, X, X + W, 0.4, D + 0.8, STORY, 24)
    fl = piece(f'{g}_Floor', g)
    floor_planks(fl, X + 0.25, X + W - 0.25, 0.25, D - 0.25, DECK)
    pr = piece(f'{g}_Props', 'Props')
    barrel(pr, X + 2.2, -6.5, DECK)
    barrel(pr, X + 4.4, -6.9, DECK)
    crate(pr, X + 28.0, -4.0, DECK)
    lantern(pr, X + 12.2, -0.3, 10.3)
    lantern(pr, X + 19.8, -0.3, 10.3)
    sc = piece(f'{g}_People', 'Scale')
    figure(sc, X + 16.0, -2.8, DECK, 0.15)
    figure(sc, X + 7.0, -5.2, DECK, -0.7)


SALOON_CUT = ('Saloon_S1', 'Saloon_U_', 'Saloon_Parapet', 'Saloon_Roof', 'Saloon_Floor2', 'Saloon_Trim', 'Saloon_Porch', 'Saloon_Balcony')


def saloon(X):
    """Two stories, the town's gathering hall (from your references: the corner saloon with a wraparound
    porch, the Joshua Tree Saloon). 56 x 56 studs: the ground floor is one open hall for a crowd, with a
    stair to the upper floor."""
    W, D = 56.0, 56.0
    g = 'Saloon'
    run = (60.0, 60.0)   # boards run the whole bay, as in your pictures
    mats = dict(wall=MAT['sal_h'], trim=MAT['sal_v'], door=MAT['brown_v'], run=run)
    smats = dict(mats, wall=MAT['sal_y'])   # side walls: the grain runs along y
    low = [('shop', 8, None, False)] * 3 + [('door', 8, 'batwing', False)] + [('shop', 8, None, False)] * 3
    up = [('window', 8, None, False)] * 3 + [('door', 8, 'glazed', False)] + [('window', 8, None, False)] * 3
    SH, A0, A1 = 30.0, 6.0, 50.0          # flat shoulders, then the rounded top from A0 to A1
    arch = arch_fn(A0, A1, 31.0, 36.5)
    tops = [(0, A0, SH), (A0, A1, arch), (A1, W, SH)]
    facade(g, g, X, 'lap', mats, [(0.0, low), (STORY, up)], tops, lambda zb: DECK if zb == 0 else zb + 0.3)
    t = piece(f'{g}_Trim', g)
    belt(t, X, X + W, STORY, MAT['sal_h'])
    SX0, SX1, SZ0, SZ1 = X + 17.0, X + 39.0, 27.4, 33.6     # the SALOON board: bigger and lower (round 5)
    for k in range(1, 7):   # trim boards between the upper bays, stopping under the board
        x = X + 8.0 * k
        zt = SZ0 - 0.32 if SX0 - 0.6 < x < SX1 + 0.6 else 2 * STORY + 1.0
        t.box(x - 0.32, -0.3, STORY + 0.65, x + 0.32, 0.05, zt, MAT['sal_v'], 0.04)
    for x in (X, X + W):
        corner(t, x, 0.0, SH - 0.3, MAT['sal_v'], -1 if x == X else 1)
    sign_board(t, SX0, SX1, SZ0, SZ1, 'SALOON', 'ROCKEB.TTF', MAT['sign_dark'], MAT['cream'], MAT['brown_h'], letter=0.6)
    p = piece(f'{g}_Porch', g)
    posts = [X - 7.6] + [X + 8.0 * k for k in range(7)] + [X + W - 0.4]
    porch(p, X - 8.0, X + W, 8.0, posts, 11.0, 12.2, 'plank', 'diag')   # nearly flat, so the wrap-around corner meets cleanly
    boardwalk(p, X - 8.0, X + W, 8.0, [(X + 25, X + 31)])
    L = 32.0   # the porch wraps 32 studs down the left side, past a side door
    sp = piece(f'{g}_PorchSide', g)
    with sp.at(X, L, 0, rz=-PI / 2):
        porch(sp, 0.0, L, 8.0, [0.4, 8.0, 16.0, 24.0, L - 0.4], 11.0, 12.2, 'plank', 'diag')
        boardwalk(sp, 0.0, L, 8.0, [(L - 20.0, L - 14.0)])
    bal = piece(f'{g}_Balcony', g)   # over the entrance, reached through the upper door
    balcony(bal, X + 16.0, X + 40.0, 8.0, STORY + 0.3, [X + 16.0, X + 24.0, X + 32.0, X + 40.0])
    side_wall(f'{g}_G', g, 'lap', smats, X, W, D, 0.0, STORY, [(4, 7.6, 4.2, 10.2), (26, 29.6, 4.2, 10.2), (36, 39.6, 4.2, 10.2), (46, 49.6, 4.2, 10.2)],
              right=[(6, 9.6, 4.2, 10.2), (18, 21.6, 4.2, 10.2)], doors=[(-1, 14.0, 20.0)])
    side_wall(f'{g}_U', g, 'lap', smats, X, W, D, STORY, 2 * STORY, [(8 + 12 * k, 11.6 + 12 * k, STORY + 4.2, STORY + 10.2) for k in range(4)])
    rear_wall(f'{g}_G', g, 'lap', mats, X, W, D, 0.0, STORY, [(10, 13.6, 4.2, 10.2), (40, 43.6, 4.2, 10.2)], doors=[(25.0, 31.0)])
    rear_wall(f'{g}_U', g, 'lap', mats, X, W, D, STORY, gable_top(W, 2 * STORY, 8), [(10, 13.6, STORY + 4.2, STORY + 10.2), (42, 45.6, STORY + 4.2, STORY + 10.2)])
    r = piece(f'{g}_Roof', g)
    gable_roof(r, X, X + W, 0.4, D + 0.8, 2 * STORY, 8)
    stovepipe(r, X + 44.0, 30.0, 2 * STORY + math.tan(math.radians(8)) * 12.0 - 0.2, 7.0)
    f1 = piece(f'{g}_Floor1', g)
    floor_planks(f1, X + 0.25, X + W - 0.25, 0.25, D - 0.25, DECK)
    st = piece(f'{g}_Stairs', g)   # along the right wall at the back, up to a landing by the rear wall
    top_y = stairs(st, X + W - 6.9, X + W - 0.4, D - 25.0, DECK, STORY + 0.3)
    cx0, cx1, cy0 = X + W - 7.2, X + W - 0.25, D - 26.0   # the upper floor in three slabs round the stairwell,
    floor_planks(piece(f'{g}_Floor2', g), X + 0.25, cx0, 0.25, D - 0.25, STORY + 0.3)   # so each collides as a plain box
    floor_planks(piece(f'{g}_Floor2Front', g), cx0, cx1, 0.25, cy0, STORY + 0.3)
    floor_planks(piece(f'{g}_Floor2Back', g), cx0, cx1, top_y, D - 0.25, STORY + 0.3)
    probe(st, X + W - 6.4, top_y - 6.0, 13.0, X + W - 1.0, top_y - 4.0, 15.6)   # head room up the stairwell
    stair_tiles = tiles_over(X, 0.0, X + W - 6.9, X + W - 0.4, D - 25.0, top_y)
    grid(g, 'Ground', X, 0.0, DECK, W, D, STORY, stair_tiles)
    grid(g, 'Upper', X, 0.0, STORY + 0.3, W, D, 2 * STORY, stair_tiles)
    pr = piece(f'{g}_Props', 'Props')
    trough(pr, X + 15.5, -14.2)
    barrel(pr, X + 52.5, -6.4, DECK)
    bench(pr, X + 5.0, -2.0)
    bench(pr, X + 44.0, -2.0)
    lantern(pr, X + 23.6, -0.3, 10.4)
    lantern(pr, X + 32.4, -0.3, 10.4)
    sc = piece(f'{g}_People', 'Scale')
    for x, y, rz in ((X + 27.0, -3.0, 0.2), (X + 12.0, -5.5, -0.7), (X + 46.0, -3.4, 0.9), (X - 4.0, 9.0, 1.6), (X + 30.5, -11.5, 2.6)):
        figure(sc, x, y, DECK if y > -8 else 0.0, rz)
    crowd = piece(f'{g}_Crowd', 'Scale')   # 30 players in the hall, to show it holds a crowd
    for i in range(6):
        for j in range(6):
            x = X + 5.0 + i * 9.0 + rng.uniform(-2.2, 2.2)
            y = 6.0 + j * 8.6 + rng.uniform(-2.2, 2.2)
            if x > X + W - 10 and y > D - 28:
                continue   # keep the stair clear
            figure(crowd, x, y, DECK, rng.uniform(-PI, PI))


def bank(X, finish='light'):
    """Bank and vault: one tall story behind a stepped false front with a big framed sign, a braced porch
    with a rail and steps, barred windows (your Fab and iStock references). finish: 'light' (pale boards,
    your pick), 'red' (painted boards like the Fab picture) or 'brick'."""
    W, D = 40.0, 40.0   # 10 x 10 tiles
    g = 'Bank' if finish == 'light' else 'Bank' + finish.title()
    grid(g, 'Ground', X, 0.0, DECK, W, D, STORY)
    wood = finish != 'brick'
    if finish == 'light':
        style, mats = 'lap', dict(wall=MAT['light_h'], trim=MAT['brown_v'], door=MAT['brown_v'], run=(60.0, 60.0))
    elif finish == 'red':
        style, mats = 'lap', dict(wall=MAT['red_h'], trim=MAT['brown_v'], door=MAT['brown_v'])
    else:
        style, mats = 'brick', dict(wall=MAT['brick'], trim=MAT['brown_v'], door=MAT['brown_v'])
    smats = dict(mats, wall=MAT['light_y']) if finish == 'light' else mats
    mods = [('tall', 8, 'bars', False)] * 2 + [('door', 8, 'glazed', False)] + [('tall', 8, 'bars', False)] * 2
    tops = [(0, 9, 21.0), (9, 31, 24.5), (31, 40, 21.0)]
    facade(g, g, X, style, mats, [(0.0, mods)], tops, lambda zb: DECK)
    t = piece(f'{g}_Trim', g)
    if wood:
        boxed_front(t, X, tops, MAT['brown_h'])
        for x in (X, X + W):
            corner(t, x, 0.0, 20.7, MAT['brown_v'], -1 if x == X else 1)
        belt(t, X, X + W, STORY, MAT['brown_h'])
    else:
        for a, c, top in tops:
            ea, ec = (0.15 if a == 0 else 0.0), (0.15 if c == W else 0.0)
            t.box(X + a - ea, -0.22, top - 1.35, X + c + ec, 0.62, top - 0.85, MAT['brick'], 0.02)   # corbelled course
            t.box(X + a - ea, -0.12, top, X + c + ec, 0.7, top + 0.3, MAT['brick'], 0.03)            # brick coping
    wall_letters(t, X + 10.5, X + 29.5, 16.4, 21.6, 'BANK', 'ROCKEB.TTF', MAT['ink'], -0.06)   # dark letters read on the pale boards
    p = piece(f'{g}_Porch', g)
    porch(p, X, X + W, 8.0, [X + 0.4, X + 9.0, X + 16.0, X + 24.0, X + 31.0, X + W - 0.4], 11.0, 12.6, 'tin', 'diag')
    boardwalk(p, X, X + W, 8.0, [(X + 16.5, X + 23.5)])
    side_top = STORY if wood else STORY + 1.0
    side_wall(g, g, style, smats, X, W, D, 0.0, side_top, [(12, 15.6, 4.4, 11.4), (26, 29.6, 4.4, 11.4)])
    rear_wall(g, g, style, mats, X, W, D, 0.0, gable_top(W, STORY, 14) if wood else side_top, [(8, 11.6, 4.4, 11.4), (28.4, 32, 4.4, 11.4)], doors=[(17.0, 23.0)])
    r = piece(f'{g}_Roof', g)
    if wood:
        gable_roof(r, X, X + W, 0.4, D + 0.8, STORY, 14)
    else:
        r.box(X + 0.6, 0.6, STORY + 0.3, X + W - 0.6, D - 0.6, STORY + 0.6, MAT['dark'], 0.0)
    stovepipe(r, X + 31.0, 24.0, STORY + (0.6 if not wood else math.tan(math.radians(14)) * 9.0 - 0.2), 7.0)
    fl = piece(f'{g}_Floor', g)
    floor_planks(fl, X + 0.3, X + W - 0.3, 0.3, D - 0.3, DECK)
    pr = piece(f'{g}_Props', 'Props')
    lantern(pr, X + 15.5, -0.4, 10.4)
    lantern(pr, X + 24.5, -0.4, 10.4)
    sc = piece(f'{g}_People', 'Scale')
    figure(sc, X + 20.0, -3.2, DECK, 0.0)
    figure(sc, X + 30.0, -4.5, DECK, 0.9)


def jail(X):
    """Sheriff's office in front (wooden false front, framed sign, a small porch with a bench) with a
    whitewashed cell block beside it (your Pixels and Utah ghost-town references)."""
    W, D = 24.0, 32.0   # whole 4-stud tiles: 6 x 8
    g = 'Jail'
    grid(g, 'Office', X, 0.0, DECK, W, D, STORY)
    mats = dict(wall=MAT['wood_h'], trim=MAT['brown_v'])
    mods = [('plain', 4, None, False), ('shop', 8, None, False), ('door', 8, 'plank', False), ('plain', 4, None, False)]
    tops = [(0, W, 21.0)]
    facade(g, g, X, 'lap', mats, [(0.0, mods)], tops, lambda zb: DECK)
    t = piece(f'{g}_Trim', g)
    boxed_front(t, X, tops, MAT['brown_h'])
    for x in (X, X + W):
        corner(t, x, 0.0, 20.7, MAT['brown_v'], -1 if x == X else 1)
    wall_letters(t, X + 2.6, X + 21.4, 15.0, 19.2, 'SHERIFF', 'ROCKEB.TTF', MAT['ink'], -0.06, letter=0.6)
    p = piece(f'{g}_Porch', g)
    porch(p, X, X + W, 7.0, [X + 0.4, X + 12.0, X + W - 0.4], 10.6, 12.4, 'plank', 'none', 0.6)
    boardwalk(p, X, X + W, 7.0, [(X + 13.5, X + 18.5)])
    side_wall(g, g, 'lap', mats, X, W, D, 0.0, STORY, [(10, 13.6, 4.2, 10.2)], right=[], doors=[(1, 16.0, 22.0)])
    rear_wall(g, g, 'lap', mats, X, W, D, 0.0, gable_top(W, STORY, 18), [(10.2, 13.8, 4.2, 10.2)])
    r = piece(f'{g}_Roof', g)
    gable_roof(r, X, X + W, 0.4, D + 0.8, STORY, 18)
    stovepipe(r, X + 7.0, 20.0, STORY + math.tan(math.radians(18)) * 7.0 - 0.2, 6.0)
    fl = piece(f'{g}_Floor', g)
    floor_planks(fl, X + 0.25, X + W - 0.25, 0.25, D - 0.25, DECK)
    # the cell block: whitewashed, flat-topped, set back 6 studs, reached through the office's right wall
    Xc, Wc, Yc, Hc = X + W, 16.0, 8.0, 15.0   # set back 8 so the cells are 4 x 6 tiles
    grid(g, 'Cells', Xc, Yc, DECK, Wc, D - Yc, Hc)
    cm = dict(wall=MAT['stucco'], trim=MAT['brown_v'])
    n0 = len(PIECES)
    for k in range(2):
        module(f'{g}_Cells_{k}_barred', g, 'stucco', 'barred', cm, Xc + 8.0 * k, 8.0, 0.0, DECK, Hc)
    side_wall(f'{g}_Cells', g, 'stucco', cm, Xc, Wc, D - Yc, 0.0, Hc, right=[(8, 12, 5.2, 9.6)], insert='barred', sides=(1,))
    rear_wall(f'{g}_Cells', g, 'stucco', cm, Xc, Wc, D - Yc, 0.0, Hc)
    ct = piece(f'{g}_CellsTop', g)
    ct.box(Xc - 0.1, -0.55, Hc - 0.1, Xc + Wc + 0.5, 0.7, Hc + 0.55, MAT['brown_h'], 0.1)   # timber cap
    ct.box(Xc + 0.4, 0.6, Hc - 0.9, Xc + Wc - 0.4, D - Yc - 0.4, Hc - 0.6, MAT['dark'], 0.0)   # flat roof
    ct.box(Xc + 0.3, 0.6, 0.0, Xc + Wc - 0.4, D - Yc - 0.4, DECK, MAT['stone'], 0.05)        # flagstone floor
    for b in PIECES[n0:]:
        b.V = [(v[0], v[1] + Yc, v[2]) for v in b.V]
        b.COL = [_shifted(d, Yc) for d in b.COL]
        b.PROBES = [_shifted(d, Yc) for d in b.PROBES]
    pr = piece(f'{g}_Props', 'Props')
    bench(pr, X + 5.0, -2.0, 4.5)
    barrel(pr, X + 21.5, -2.4, DECK)
    sc = piece(f'{g}_People', 'Scale')
    figure(sc, X + 16.0, -3.0, DECK, 0.1)
    figure(sc, X + 8.5, -4.6, DECK, -0.8)

def new_materials():
    """Round 6 materials, made after the first four buildings so their boards stay exactly as approved."""
    MAT.update(
        sun_even_h=wood('SunEvenH', 'X', SUNBURNT, vary=0.12, streaks=0.35),
        sun_even_y=wood('SunEvenY', 'Y', SUNBURNT, vary=0.12, streaks=0.35),
        leather=plain('Leather', '#55361f', 0.68, bump=0.12, scale=6.0, var='#462c19'),   # worn, not orange
        leather_dark=plain('LeatherDark', '#2f1d10', 0.7, bump=0.05),
        wood_y=wood('WoodSilverY', 'Y', SILVER),   # grey lap boards on side walls (the house)
        barn_red_v=wood('BarnRedV', 'Z', SILVER, BARN_RED, BARN_COVER, vary=0.35, streaks=0.4),
        barn_red_h=wood('BarnRedH', 'X', SILVER, BARN_RED, BARN_COVER, vary=0.35, streaks=0.2),
        t_sun=plain('SidingSun', '#553928', 0.85, bump=0), t_barnred=plain('BattenRed', '#6b3a2e', 0.85, bump=0),
    )


# ------------------------------------------------------------------ fit-out (renders only)
# Stand-in furniture at real size, so the renders show each room holds what it is for: aisles, counters, beds,
# stalls. Group 'Scale', like the grey figures, so rbx_export leaves it out; the game furnishes rooms on the grid.
# Sizes follow the camera: it sits up to 12 studs behind the player (zoom 4 to 12), so a shop floor wants about
# 24 studs clear across, and aisles and halls at least 8 (two players pass and the camera can follow).

GOODS = ('brown_h', 'cream', 'tin', 'leather', 'sign_dark', 'red_ink', 'hay', 'green_v', 'iron')


def fit_goods(b, x0, y0, x1, y1, z, h):
    """Boxes, tins and sacks in a row along the longer side of (x0..x1, y0..y1), up to h tall."""
    along_x = (x1 - x0) >= (y1 - y0)
    L = (x1 - x0) if along_x else (y1 - y0)
    t = 0.15
    while True:
        w = rng.uniform(0.5, 1.1)
        if t + w > L - 0.15:
            break
        hh = rng.uniform(0.45, max(0.5, h))
        m = MAT[rng.choice(GOODS)]
        if along_x:
            p = (y1 - y0) * 0.12
            b.box(x0 + t, y0 + p, z, x0 + t + w, y1 - p, z + hh, m, 0.0)
        else:
            p = (x1 - x0) * 0.12
            b.box(x0 + p, y0 + t, z, x1 - p, y0 + t + w, z + hh, m, 0.0)
        t += w + rng.uniform(0.05, 0.3)


def fit_shelves(b, x0, y0, x1, y1, z, h=9.0, levels=4):
    """A shelf unit: end boards, a board at each level, goods on them. Against a wall, or free-standing (an aisle)."""
    ax = (x1 - x0) >= (y1 - y0)
    for a, c in (((x0, x0 + 0.25), (x1 - 0.25, x1)) if ax else ((y0, y0 + 0.25), (y1 - 0.25, y1))):
        if ax:
            b.box(a, y0, z, c, y1, z + h, MAT['brown_v'], 0.02)
        else:
            b.box(x0, a, z, x1, c, z + h, MAT['brown_v'], 0.02)
    ix0, iy0, ix1, iy1 = (x0 + 0.25, y0, x1 - 0.25, y1) if ax else (x0, y0 + 0.25, x1, y1 - 0.25)
    step = (h - 0.5) / levels
    for k in range(levels + 1):
        zz = z + 0.35 + k * step
        b.box(ix0, iy0, zz - 0.15, ix1, iy1, zz, MAT['brown_h'], 0.0)
        if k < levels:
            fit_goods(b, ix0, iy0, ix1, iy1, zz, step - 0.45)


def fit_counter(b, x0, y0, x1, y1, z, h=3.6):
    b.box(x0 + 0.15, y0 + 0.15, z, x1 - 0.15, y1 - 0.15, z + h - 0.25, MAT['brown_v'], 0.03)
    b.box(x0, y0, z + h - 0.25, x1, y1, z + h, MAT['brown_h'], 0.03)


def fit_table(b, x0, y0, x1, y1, z, h=3.0):
    b.box(x0, y0, z + h - 0.25, x1, y1, z + h, MAT['brown_h'], 0.03)
    for x in (x0 + 0.2, x1 - 0.5):
        for y in (y0 + 0.2, y1 - 0.5):
            b.box(x, y, z, x + 0.3, y + 0.3, z + h - 0.25, MAT['brown_v'], 0.0)


def fit_chair(b, x, y, z, rz=0.0):
    """A plain chair, seat at 2 (where an R15 sits); it faces -y unless turned."""
    with b.at(x, y, z, rz=rz):
        b.box(-0.8, -0.8, 1.75, 0.8, 0.8, 2.0, MAT['brown_h'], 0.03)
        for sx in (-0.7, 0.45):
            for sy in (-0.7, 0.45):
                b.box(sx, sy, 0.0, sx + 0.25, sy + 0.25, 1.75, MAT['brown_v'], 0.0)
        b.box(-0.8, 0.55, 2.0, 0.8, 0.8, 4.3, MAT['brown_v'], 0.03)


def fit_dining(b, x, y, z):
    """A table for four with its chairs, centred on (x, y)."""
    fit_table(b, x - 3.0, y - 2.0, x + 3.0, y + 2.0, z)
    for sx in (-1.5, 1.5):
        fit_chair(b, x + sx, y - 2.9, z, PI)
        fit_chair(b, x + sx, y + 2.9, z)


def fit_bed(b, x, y, z, rz=0.0):
    """A bed 4.4 x 7.6, head at +y (turn it with rz)."""
    with b.at(x, y, z, rz=rz):
        b.box(-2.2, -3.8, 0.0, 2.2, 3.6, 1.3, MAT['brown_h'], 0.05)
        b.box(-2.0, -3.6, 1.3, 2.0, 3.5, 2.0, MAT['cream'], 0.08)
        b.box(-2.06, -3.66, 1.75, 2.06, 1.4, 2.15, MAT['red_ink'], 0.06)
        b.box(-1.5, 2.1, 2.0, 1.5, 3.2, 2.5, MAT['cream'], 0.12)
        b.box(-2.3, 3.6, 0.0, 2.3, 3.9, 4.4, MAT['brown_v'], 0.04)


def fit_cabinet(b, x0, y0, x1, y1, z, h=7.5):
    """Wardrobe, cupboard, chest or sideboard: a closed box with a top board."""
    b.box(x0, y0, z, x1, y1, z + h, MAT['brown_v'], 0.05)
    b.box(x0 - 0.1, y0 - 0.1, z + h, x1 + 0.1, y1 + 0.1, z + h + 0.3, MAT['brown_h'], 0.04)


def fit_stove(b, x, y, z, ztop):
    """Cast-iron stove, its pipe up to ztop (the ceiling or the roof)."""
    b.box(x - 1.2, y - 1.0, z + 0.6, x + 1.2, y + 1.0, z + 2.8, MAT['iron'], 0.08)
    for sx in (-0.95, 0.95):
        for sy in (-0.75, 0.75):
            b.box(x + sx - 0.12, y + sy - 0.12, z, x + sx + 0.12, y + sy + 0.12, z + 0.6, MAT['iron'], 0.0)
    b.lathe((x + 0.5, y + 0.3, z + 2.8), [(0.0, 0.0), (0.3, 0.0), (0.3, ztop - z - 2.8), (0.0, ztop - z - 2.8)], MAT['iron'], 10)


def fit_rack(b, x0, x1, y, z, h=5.6):
    """Clothes rail along x with garments on it (the tailor's)."""
    for x in (x0, x1 - 0.25):
        b.box(x, y - 0.7, z, x + 0.25, y + 0.7, z + 0.2, MAT['brown_h'], 0.0)
        b.box(x, y - 0.12, z, x + 0.25, y + 0.12, z + h, MAT['brown_v'], 0.0)
    b.box(x0, y - 0.07, z + h - 0.3, x1, y + 0.07, z + h - 0.15, MAT['iron'], 0.0)
    t = x0 + 0.5
    while t < x1 - 0.8:
        m = MAT[rng.choice(('cream', 'red_ink', 'sign_dark', 'leather', 'green_v', 'brown_h', 'light_h'))]
        L = rng.uniform(2.4, 3.9)
        b.box(t, y - 0.75, z + h - 0.35 - L, t + 0.26, y + 0.75, z + h - 0.35, m, 0.02)
        t += rng.uniform(0.32, 0.5)


def fit_mirror(b, x, y, z, rz=0.0):
    """Standing mirror, the glass on its -y face."""
    with b.at(x, y, z, rz=rz):
        b.box(-1.3, -0.5, 0.0, 1.3, 0.5, 0.25, MAT['brown_h'], 0.03)
        b.box(-1.25, -0.1, 0.25, 1.25, 0.1, 7.2, MAT['brown_v'], 0.04)
        b.box(-1.0, -0.14, 0.6, 1.0, -0.1, 6.9, MAT['glass'], 0.0)


def fit_booth(b, w, d, z, h=8.0):
    """Fitting booth in local space: back along y = 0, sides out to y = -d, the open front at y = -d with a
    curtain half drawn. Place it with b.at(..., rz) so the back stands against a wall."""
    b.box(0.0, -d, z, 0.25, 0.0, z + h, MAT['brown_v'], 0.03)
    b.box(w - 0.25, -d, z, w, 0.0, z + h, MAT['brown_v'], 0.03)
    b.box(0.25, -0.25, z, w - 0.25, 0.0, z + h, MAT['brown_v'], 0.03)
    b.box(0.25, -d - 0.05, z + h - 0.3, w - 0.25, -d + 0.05, z + h - 0.18, MAT['iron'], 0.0)
    b.box(0.25, -d, z + 0.5, 0.25 + 0.45 * w, -d + 0.14, z + h - 0.3, MAT['red_ink'], 0.02)


def fit_pegrail(b, x0, x1, y, z, face=-1):
    """Tack wall: a peg rail with bridles and coiled rope, on a wall along x at y; face = the room's side."""
    a, c = sorted((y, y + 0.25 * face))
    b.box(x0, a, z + 6.6, x1, c, z + 7.0, MAT['brown_h'], 0.02)
    a2, c2 = sorted((y + 0.25 * face, y + 0.5 * face))
    t = x0 + 0.8
    while t < x1 - 0.8:
        if rng.random() < 0.65:
            b.box(t - 0.12, a2, z + 3.1, t + 0.12, c2, z + 6.8, MAT['leather_dark'], 0.0)   # bridle
            b.box(t - 0.4, a2, z + 3.5, t + 0.4, c2, z + 3.9, MAT['leather_dark'], 0.0)
        else:
            b.box(t - 0.55, a2, z + 4.5, t + 0.55, c2, z + 6.7, MAT['hay'], 0.15)          # coiled rope
        t += rng.uniform(1.0, 1.5)


def fit_bales(b, x0, y0, x1, y1, z, layers=2):
    """Hay bales stacked in rows (a hayloft)."""
    for k in range(layers):
        y = y0
        while y + 1.6 <= y1:
            x = x0 + (0.0 if k % 2 == 0 else 1.0)
            while x + 3.0 <= x1:
                if rng.random() < 0.85 - 0.25 * k:
                    b.box(x, y, z + k * 1.4, x + 3.0, y + 1.6, z + (k + 1) * 1.4, MAT['hay'], 0.12)
                x += 3.1
            y += 1.7


def fit_horse(b, x, y, z=0.0, rz=0.0):
    """Stand-in horse at the game's size (withers 6.0, about 9.5 nose to tail): only for judging stalls and doors."""
    m = MAT['figure']
    with b.at(x, y, z, rz=rz):   # faces -y
        b.box(-1.2, -3.0, 3.6, 1.2, 3.0, 6.0, m, 0.5)
        for sx in (-0.75, 0.75):
            for sy in (-2.3, 2.3):
                b.box(sx - 0.3, sy - 0.3, 0.0, sx + 0.3, sy + 0.3, 4.0, m, 0.1)
        b.beam((0.0, -2.6, 5.3), (0.0, -4.2, 7.9), 1.2, 1.5, m)
        b.beam((0.0, -4.0, 8.2), (0.0, -5.9, 7.0), 0.9, 1.0, m)
        b.beam((0.0, 3.0, 5.6), (0.0, 3.8, 3.0), 0.5, 0.6, m)


def inner_wall(name, g, along, c, a0, a1, zb, top, mats, doors=()):
    """An inside wall, 0.3 thick on the + side of its line: along 'x' at y = c, or along 'y' at x = c, from a0 to
    a1. doors: (s0, s1) open doorways 9 tall, in the same coordinate as a0..a1."""
    b = piece(name, g, 'wall')
    if along == 'x':
        with b.at(0.0, c, 0.0):
            holes = [(s0, s1, zb, zb + 9.0) for s0, s1 in doors]
            wall(b, 'lap', a0, a1, zb, top, holes, mats)
            for h in holes:
                door_frame(b, h, mats['trim'])
                door_probe(b, h)
    else:
        with b.at(c, a1, 0.0, rz=-PI / 2):   # local x runs from a1 back to a0 along y
            holes = [(a1 - s1, a1 - s0, zb, zb + 9.0) for s0, s1 in doors]
            wall(b, 'lap', 0.0, a1 - a0, zb, top, holes, mats)
            for h in holes:
                door_frame(b, h, mats['trim'])
                door_probe(b, h)
    return b


# ------------------------------------------------------------------ round 6/7 buildings


def general_store(X):
    """General store: supplies and tools (pan, pick, lasso, lantern), selling loot. The busiest shop, so the
    biggest of the new ones: 48 x 48 (12 x 12 tiles), one tall story of warm sun-browned boards behind a square
    false front. Inside: shelves up both walls and behind the counter, two free-standing aisle runs (head high, so
    the camera sees over them), the counter across the back with the loading door behind it. The side and back
    windows sit high, above the 10-stud wall shelves."""
    W, D = 48.0, 48.0
    g = 'GeneralStore'
    grid(g, 'Ground', X, 0.0, DECK, W, D, STORY)
    mats = dict(wall=MAT['sun_even_h'], trim=MAT['brown_v'], door=MAT['brown_v'], run=(60.0, 60.0))
    smats = dict(mats, wall=MAT['sun_even_y'])
    shop, plain4 = ('shop', 8, None, False), ('plain', 4, None, False)
    mods = [plain4, shop, shop, ('door', 8, 'glazed', False), shop, shop, plain4]
    tops = [(0, W, 24.0)]
    facade(g, g, X, 'lap', mats, [(0.0, mods)], tops, lambda zb: DECK)
    t = piece(f'{g}_Trim', g)
    boxed_front(t, X, tops, MAT['brown_h'])
    for x in (X, X + W):
        corner(t, x, 0.0, 23.7, MAT['brown_v'], -1 if x == X else 1)
    belt(t, X, X + W, STORY, MAT['brown_h'])
    wall_letters(t, X + 4.0, X + 44.0, 16.2, 21.8, 'GENERAL STORE', 'ROCKEB.TTF', MAT['cream'], -0.06)
    p = piece(f'{g}_Porch', g)
    porch(p, X, X + W, 8.0, [X + 0.4, X + 12.0, X + 20.0, X + 28.0, X + 36.0, X + W - 0.4], 11.0, 12.6, 'tin', 'diag')
    boardwalk(p, X, X + W, 8.0, [(X + 20.5, X + 27.5)])
    hi = lambda a: (a, a + 3.6, 10.4, 13.0)   # high windows, above the wall shelves
    side_wall(g, g, 'lap', smats, X, W, D, 0.0, STORY, [hi(10), hi(22), hi(34)], right=[hi(10), hi(22)], doors=[(1, 37.0, 43.0)])
    rear_wall(g, g, 'lap', mats, X, W, D, 0.0, gable_top(W, STORY, 14), [hi(8), hi(36.4)], doors=[(21.0, 27.0)])
    r = piece(f'{g}_Roof', g)
    gable_roof(r, X, X + W, 0.4, D + 0.8, STORY, 14)
    stovepipe(r, X + 36.0, 40.0, STORY + math.tan(math.radians(14)) * 12.0 - 0.2, 6.0)
    floor_planks(piece(f'{g}_Floor', g), X + 0.25, X + W - 0.25, 0.25, D - 0.25, DECK)
    pr = piece(f'{g}_Props', 'Props')
    barrel(pr, X + 2.2, -6.4, DECK)
    barrel(pr, X + 4.4, -6.7, DECK)
    crate(pr, X + 38.4, -5.8, DECK)
    crate(pr, X + 40.8, -5.6, DECK)
    crate(pr, X + 39.5, -5.7, DECK + 2.2, 2.0)
    lantern(pr, X + 19.4, -0.3, 10.3)
    lantern(pr, X + 28.6, -0.3, 10.3)
    f = piece(f'{g}_Fit', 'Scale')
    z = DECK
    fit_shelves(f, X + 0.4, 5.0, X + 2.8, 44.0, z, 10.0, 5)             # left wall
    fit_shelves(f, X + W - 2.8, 5.0, X + W - 0.4, 34.5, z, 10.0, 5)     # right wall, up to the loading door
    fit_shelves(f, X + 12.0, 9.0, X + 15.0, 31.0, z, 6.0, 3)            # the two aisle runs
    fit_shelves(f, X + 33.0, 9.0, X + 36.0, 31.0, z, 6.0, 3)
    fit_counter(f, X + 10.0, 36.0, X + 38.0, 38.6, z)
    fit_shelves(f, X + 3.0, D - 2.8, X + 20.0, D - 0.4, z, 10.0, 5)     # behind the counter, either side of the back door
    fit_shelves(f, X + 28.0, D - 2.8, X + 45.0, D - 0.4, z, 10.0, 5)
    barrel(f, X + 5.0, 2.6, z)
    barrel(f, X + 7.2, 2.4, z)
    crate(f, X + 39.6, 1.6, z)
    crate(f, X + 42.0, 1.8, z)
    sc = piece(f'{g}_People', 'Scale')
    for x, y, rz in ((X + 24.0, -3.0, 0.1), (X + 9.0, -5.0, -0.6), (X + 24.0, 41.5, 0.0), (X + 20.0, 33.4, PI),
                     (X + 27.5, 33.8, PI + 0.3), (X + 7.4, 18.0, 1.6), (X + 40.6, 24.0, -1.4), (X + 24.0, 13.0, 0.3),
                     (X + 21.5, 23.0, 2.8), (X + 30.0, 6.0, -0.4)):
        figure(sc, x, y, DECK, rz)


def tailor(X):
    """Tailor & Hatter: outfits, hats and dyes. A front-gable building with no false front (the steep roof shows
    to the street, a new outline for the town), pale boards like the bank, rake boards up the gable, a plank
    porch. Inside: clothes racks, two fitting booths with curtains, a mirror, the counter and hat shelves."""
    W, D, PITCH = 32.0, 40.0, 35   # 8 x 10 tiles
    g = 'Tailor'
    grid(g, 'Ground', X, 0.0, DECK, W, D, STORY)
    mats = dict(wall=MAT['light_h'], trim=MAT['brown_v'], door=MAT['brown_v'], run=(60.0, 60.0))
    smats = dict(mats, wall=MAT['light_y'])
    gtop = gable_top(W, STORY, PITCH)
    mods = [('plain', 4, None, False), ('shop', 8, None, False), ('door', 8, 'glazed', False), ('shop', 8, None, False), ('plain', 4, None, False)]
    facade(g, g, X, 'lap', mats, [(0.0, mods)], [(0, W, gtop)], lambda zb: DECK)
    t = piece(f'{g}_Trim', g)
    belt(t, X, X + W, STORY, MAT['brown_h'])
    for x in (X, X + W):
        corner(t, x, 0.0, STORY, MAT['brown_v'], -1 if x == X else 1)
    ridge = STORY + math.tan(math.radians(PITCH)) * W / 2
    rake_boards(t, X + W / 2, W / 2, STORY, ridge, -0.95, PITCH, MAT['brown_h'])
    # two lines, so the name reads from the street: the gable narrows toward the top
    wall_letters(t, X + 9.0, X + 23.0, 17.2, 19.8, 'TAILOR', 'ROCKEB.TTF', MAT['ink'], -0.06, letter=0.92)
    wall_letters(piece(f'{g}_Trim2', g), X + 7.0, X + 25.0, 14.75, 16.85, '& HATTER', 'ROCKEB.TTF', MAT['ink'], -0.06, letter=0.85)
    p = piece(f'{g}_Porch', g)
    porch(p, X, X + W, 8.0, [X + 0.4, X + 12.0, X + 20.0, X + W - 0.4], 11.0, 12.6, 'plank', 'diag')
    boardwalk(p, X, X + W, 8.0, [(X + 12.5, X + 19.5)])
    side_wall(g, g, 'lap', smats, X, W, D, 0.0, STORY, [(10, 13.6, 4.2, 10.2), (26, 29.6, 4.2, 10.2)], right=[(28.0, 31.6, 4.2, 10.2)])
    rear_wall(g, g, 'lap', mats, X, W, D, 0.0, gtop, [], doors=[(13.0, 19.0)])   # hat shelves fill the back wall
    r = piece(f'{g}_Roof', g)
    gable_roof(r, X, X + W, -0.9, D + 0.9, STORY, PITCH)
    stovepipe(r, X + 8.0, 30.0, STORY + math.tan(math.radians(PITCH)) * 8.0 - 0.2, 5.0)
    floor_planks(piece(f'{g}_Floor', g), X + 0.25, X + W - 0.25, 0.25, D - 0.25, DECK)
    pr = piece(f'{g}_Props', 'Props')
    bench(pr, X + 23.0, -2.0, 4.5)
    lantern(pr, X + 12.2, -0.3, 10.3)
    lantern(pr, X + 19.8, -0.3, 10.3)
    f = piece(f'{g}_Fit', 'Scale')
    z = DECK
    for y in (11.0, 18.5, 26.0):
        fit_rack(f, X + 3.0, X + 12.5, y, z)
    for yb in (17.0, 24.5):   # two fitting booths on the right wall, curtains toward the room
        with f.at(X + W - 0.4, yb, 0.0, rz=-PI / 2):
            fit_booth(f, 6.5, 6.0, z)
    fit_mirror(f, X + W - 3.6, 29.0, z)
    fit_counter(f, X + 8.0, 30.0, X + 24.0, 32.6, z)
    fit_shelves(f, X + 1.0, D - 2.6, X + 12.0, D - 0.4, z, 9.0, 4)
    fit_shelves(f, X + 20.0, D - 2.6, X + 31.0, D - 0.4, z, 9.0, 4)
    sc = piece(f'{g}_People', 'Scale')
    for x, y, rz in ((X + 16.0, -3.2, 0.2), (X + 26.0, -5.4, 1.1), (X + 16.0, 35.5, 0.0), (X + 16.0, 27.4, PI),
                     (X + 7.6, 14.8, 1.5), (X + 21.0, 21.0, -1.2), (X + 28.4, 25.6, 0.4)):
        figure(sc, x, y, DECK, rz)


def saddlery(X):
    """Saddlery beside the stables: saddles, bridles and horse gear (horse cosmetics get their own shop). Grey
    board-and-batten like the gunsmith, a square false front, a saddle on a sawhorse out front. 32 wide (it was 24),
    so saddles stand along both walls and the floor between them stays 27 studs across."""
    W, D = 32.0, 40.0   # 8 x 10 tiles
    g = 'Saddlery'
    grid(g, 'Ground', X, 0.0, DECK, W, D, STORY)
    mats = dict(wall=MAT['wood_v'], batten=MAT['wood_v'], trim=MAT['brown_v'])
    mods = [('plain', 4, None, False), ('shop', 8, None, False), ('door', 8, 'plank', False), ('shop', 8, None, False), ('plain', 4, None, False)]
    tops = [(0, W, 22.0)]
    facade(g, g, X, 'bb', mats, [(0.0, mods)], tops, lambda zb: DECK)
    t = piece(f'{g}_Trim', g)
    boxed_front(t, X, tops, MAT['brown_h'])
    for x in (X, X + W):
        corner(t, x, 0.0, 21.7, MAT['brown_v'], -1 if x == X else 1)
    belt(t, X, X + W, STORY, MAT['brown_h'])   # covers the seam where the wall meets the false front
    wall_letters(t, X + 4.0, X + 28.0, 15.8, 20.0, 'SADDLERY', 'ROCKEB.TTF', MAT['ink'], -0.15, letter=0.8)
    p = piece(f'{g}_Porch', g)
    porch(p, X, X + W, 7.0, [X + 0.4, X + 12.0, X + 20.0, X + W - 0.4], 10.6, 12.4, 'plank', 'diag')
    boardwalk(p, X, X + W, 7.0, [(X + 12.5, X + 19.5)])
    side_wall(g, g, 'bb', mats, X, W, D, 0.0, STORY, [(12, 15.6, 4.2, 10.2), (28, 31.6, 4.2, 10.2)])
    rear_wall(g, g, 'bb', mats, X, W, D, 0.0, gable_top(W, STORY, 24), [], doors=[(24.0, 30.0)])   # to the stable yard
    r = piece(f'{g}_Roof', g)
    gable_roof(r, X, X + W, 0.4, D + 0.8, STORY, 24)
    stovepipe(r, X + 8.0, 28.0, STORY + math.tan(math.radians(24)) * 8.0 - 0.2, 5.0)
    floor_planks(piece(f'{g}_Floor', g), X + 0.25, X + W - 0.25, 0.25, D - 0.25, DECK)
    pr = piece(f'{g}_Props', 'Props')
    saddle_stand(pr, X + 4.2, -3.6, DECK, 0.15)
    barrel(pr, X + 29.6, -5.0, DECK)
    lantern(pr, X + 11.4, -0.3, 10.3)
    lantern(pr, X + 20.6, -0.3, 10.3)
    f = piece(f'{g}_Fit', 'Scale')
    z = DECK
    for y in (7.0, 12.5, 18.0, 23.5):
        saddle_stand(f, X + 1.7, y, z, PI / 2)        # saddles along both walls
        saddle_stand(f, X + W - 1.7, y, z, PI / 2)
    saddle_stand(f, X + 16.0, 16.0, z)               # and one out on the floor
    fit_counter(f, X + 8.0, 29.0, X + 24.0, 31.6, z)
    fit_pegrail(f, X + 1.0, X + 22.5, D - 0.4, z, -1)              # bridles and rope on the back wall
    fit_shelves(f, X + W - 2.8, 26.5, X + W - 0.4, 36.5, z, 9.0, 4)
    sc = piece(f'{g}_People', 'Scale')
    for x, y, rz in ((X + 9.0, -4.6, -0.5), (X + 16.0, 34.5, 0.0), (X + 16.0, 26.6, PI), (X + 6.4, 15.0, 1.4),
                     (X + 25.4, 10.0, -1.6), (X + 12.0, 21.5, 2.4)):
        figure(sc, x, y, DECK, rz)


def hotel(X):
    """Hotel: two stories behind a tall square false front, the boards of the saloon. Ground floor: the lobby with
    a waiting area round the stove, the reception desk facing the door, the stair straight ahead, and a dining
    room behind. Upper floor: a hall across the building at the top of the stair, two big front suites and three
    rooms off it. Five rooms in all; each door could later lead to a player's own copy of the room, so the
    building never needs more. 48 x 52 (12 x 13 tiles)."""
    W, D = 48.0, 52.0
    g = 'Hotel'
    F2 = STORY + 0.3                # upper floor top
    HALL0, HALL1 = 28.0, 36.0       # the upper hall runs across the building between these
    mats = dict(wall=MAT['sal_h'], trim=MAT['sal_v'], door=MAT['brown_v'], run=(60.0, 60.0))
    smats = dict(mats, wall=MAT['sal_y'])
    shop, win, plain4 = ('shop', 8, None, False), ('window', 8, None, False), ('plain', 4, None, False)
    low = [plain4, shop, shop, ('door', 8, 'glazed', False), shop, shop, plain4]
    up = [plain4, win, win, win, win, win, plain4]   # the middle window lights the stair
    tops = [(0, W, 35.5)]
    facade(g, g, X, 'lap', mats, [(0.0, low), (STORY, up)], tops, lambda zb: DECK if zb == 0 else zb + 0.3)
    t = piece(f'{g}_Trim', g)
    boxed_front(t, X, tops, MAT['brown_h'])
    for x in (X, X + W):
        corner(t, x, 0.0, 35.2, MAT['sal_v'], -1 if x == X else 1)
    belt(t, X, X + W, STORY, MAT['sal_h'])
    wall_letters(t, X + 9.0, X + 39.0, 29.0, 34.0, 'HOTEL', 'ROCKEB.TTF', MAT['cream'], -0.06, letter=0.72)
    p = piece(f'{g}_Porch', g)
    porch(p, X, X + W, 8.0, [X + 0.4, X + 12.0, X + 20.0, X + 28.0, X + 36.0, X + W - 0.4], 11.0, 12.6, 'plank', 'diag')
    boardwalk(p, X, X + W, 8.0, [(X + 20.5, X + 27.5)])
    lw = lambda a, z0=0.0: (a, a + 3.6, z0 + 4.2, z0 + 10.2)
    side_wall(f'{g}_G', g, 'lap', smats, X, W, D, 0.0, STORY, [lw(10), lw(20), lw(36), lw(44)], right=[lw(6), lw(36), lw(44)])
    side_wall(f'{g}_U', g, 'lap', smats, X, W, D, STORY, 2 * STORY, [lw(8, STORY), lw(18, STORY), lw(30.2, STORY), lw(42, STORY)])
    rear_wall(f'{g}_G', g, 'lap', mats, X, W, D, 0.0, STORY, [lw(6), lw(38.4)], doors=[(21.0, 27.0)])
    rear_wall(f'{g}_U', g, 'lap', mats, X, W, D, STORY, gable_top(W, 2 * STORY, 14), [lw(16 * k + 6.2, STORY) for k in range(3)])
    r = piece(f'{g}_Roof', g)
    gable_roof(r, X, X + W, 0.4, D + 0.8, 2 * STORY, 14)
    stovepipe(r, X + 4.5, 23.3, 2 * STORY + math.tan(math.radians(14)) * 4.5 - 0.2, 5.0)
    # floors, the stair straight ahead from the door, the walls inside
    floor_planks(piece(f'{g}_Floor1', g), X + 0.25, X + W - 0.25, 0.25, D - 0.25, DECK)
    st = piece(f'{g}_Stairs', g)
    top_y = stairs(st, X + 20.75, X + 27.25, 8.0, DECK, F2)
    floor_planks(piece(f'{g}_Floor2', g), X + 0.25, X + W - 0.25, 0.25, D - 0.25, F2, cut=(X + 20.3, X + 27.7, 0.0, top_y))
    ce = piece(f'{g}_Ceiling', g)   # closes the rooms under the roof
    ce.box(X + 0.25, 0.25, 2 * STORY, X + W - 0.25, D - 0.25, 2 * STORY + 0.3, MAT['brown_y'], 0.0)
    inner_wall(f'{g}_GWallDining', g, 'x', HALL0, X + 0.3, X + W - 0.3, DECK, STORY - 0.15, mats, doors=[(X + 7.0, X + 13.0), (X + 37.0, X + 43.0)])
    U0, U1 = F2, 2 * STORY
    inner_wall(f'{g}_UWallStairL', g, 'y', X + 20.0, 0.3, HALL0, U0, U1, smats)
    inner_wall(f'{g}_UWallStairR', g, 'y', X + 27.7, 0.3, HALL0, U0, U1, smats)
    # the suites' back walls stand on the street side of the tile line, so the hall is a full 8 clear
    inner_wall(f'{g}_UWallSuite1', g, 'x', HALL0 - 0.3, X + 0.3, X + 20.0, U0, U1, mats, doors=[(X + 13.0, X + 19.0)])
    inner_wall(f'{g}_UWallSuite2', g, 'x', HALL0 - 0.3, X + 28.0, X + W - 0.3, U0, U1, mats, doors=[(X + 29.0, X + 35.0)])
    inner_wall(f'{g}_UWallRooms', g, 'x', HALL1, X + 0.3, X + W - 0.3, U0, U1, mats, doors=[(X + 16 * k + 9.0, X + 16 * k + 15.0) for k in range(3)])
    for k in (1, 2):
        inner_wall(f'{g}_UWallRoom{k}', g, 'y', X + 16.0 * k, HALL1 + 0.3, D - 0.3, U0, U1, smats)
    stair = tiles_over(X, 0.0, X + 20.75, X + 27.25, 8.0, top_y)
    grid(g, 'Lobby', X, 0.0, DECK, W, HALL0, STORY, stair)
    grid(g, 'Dining', X, HALL0, DECK, W, D - HALL0, STORY)
    grid(g, 'Suite1', X, 0.0, F2, 20.0, HALL0, 2 * STORY)
    grid(g, 'Suite2', X + 28.0, 0.0, F2, 20.0, HALL0, 2 * STORY)
    grid(g, 'Hall', X, HALL0, F2, W, HALL1 - HALL0, 2 * STORY)
    for k in range(3):
        grid(g, f'Room{k + 1}', X + 16.0 * k, HALL1, F2, 16.0, D - HALL1, 2 * STORY)
    pr = piece(f'{g}_Props', 'Props')
    barrel(pr, X + 1.8, -6.2, DECK)
    bench(pr, X + 4.0, -2.0, 6.0)
    bench(pr, X + 38.0, -2.0, 6.0)
    lantern(pr, X + 19.4, -0.3, 10.3)
    lantern(pr, X + 28.6, -0.3, 10.3)
    # ground floor: waiting area, reception, dining room
    f = piece(f'{g}_Fit', 'Scale')
    z = DECK
    bench(f, X + 3.0, 6.0, 9.0)
    bench(f, X + 3.0, 16.4, 9.0)
    fit_table(f, X + 4.5, 9.2, X + 10.5, 13.2, z, 2.2)
    fit_chair(f, X + 14.2, 11.2, z, -PI / 2)
    fit_stove(f, X + 4.0, 23.0, z, STORY - 0.1)
    fit_counter(f, X + 32.0, 18.0, X + 46.0, 20.6, z)     # the reception desk, facing the door
    fit_counter(f, X + 32.0, 20.6, X + 34.6, 25.0, z)     # and its return
    f.box(X + 38.0, 18.5, z + 3.6, X + 40.2, 20.0, z + 3.8, MAT['sign_dark'], 0.02)   # the register
    f.box(X + 47.3, 21.5, z + 4.5, X + 47.7, 27.0, z + 8.6, MAT['brown_h'], 0.02)     # key board
    for i in range(5):
        for j in range(2):
            f.box(X + 47.1, 22.2 + i * 1.0, z + 5.4 + j * 1.8, X + 47.3, 22.5 + i * 1.0, z + 6.3 + j * 1.8, MAT['brass'], 0.0)
    for x, y in ((X + 8.0, 38.0), (X + 8.0, 46.5), (X + 24.0, 42.0), (X + 40.0, 38.0), (X + 40.0, 46.5)):
        fit_dining(f, x, y, z)
    fit_cabinet(f, X + 0.4, 29.5, X + 2.4, 34.5, z, 3.6)   # sideboard
    sc = piece(f'{g}_People', 'Scale')
    for x, y, rz in ((X + 24.0, -3.0, 0.1), (X + 12.0, -5.2, -0.6), (X + 24.0, 3.5, 0.0), (X + 38.5, 14.0, PI),
                     (X + 41.0, 14.5, PI + 0.4), (X + 40.0, 23.5, 0.0), (X + 16.5, 9.0, 1.2), (X + 24.0, 47.5, 2.0)):
        figure(sc, x, y, DECK, rz)
    # upper floor: suites and rooms
    fu = piece(f'{g}_FitU', 'Scale')
    for sx, xo in ((1, X), (-1, X + W)):   # the two suites mirror each other
        fit_bed(fu, xo + sx * 5.0, 23.2, F2)
        a, c = sorted((xo + sx * 0.4, xo + sx * 2.4))
        fit_cabinet(fu, a, 12.5, c, 16.5, F2)                                      # wardrobe
        a, c = sorted((xo + sx * 6.0, xo + sx * 10.0))
        fit_table(fu, a, 3.0, c, 6.0, F2)
        fit_chair(fu, xo + sx * 8.0, 7.2, F2)
        a, c = sorted((xo + sx * 10.5, xo + sx * 13.0))
        fit_cabinet(fu, a, 25.0, c, 27.6, F2, 3.4)                                 # washstand
    for k in range(3):
        x0 = X + 16.0 * k
        fit_bed(fu, x0 + 4.5, 47.4, F2)
        fit_cabinet(fu, x0 + 2.6, 41.0, x0 + 6.4, 42.6, F2, 2.0)                   # chest at the bed's foot
        fit_table(fu, x0 + 10.0, 46.0, x0 + 13.5, 49.0, F2, 2.8)
        fit_chair(fu, x0 + 11.8, 44.6, F2, PI)
    su = piece(f'{g}_PeopleU', 'Scale')
    for x, y, rz in ((X + 24.0, 31.0, 0.0), (X + 40.0, 32.0, -1.5), (X + 9.0, 15.0, 0.8), (X + 24.0, 44.0, 2.4)):
        figure(su, x, y, F2, rz)


def house(X):
    """Filler house, a real home and not just a front: one story of grey lap boards under a side-gable roof, a
    porch across the front. Inside: the front room (stove, table, dry sink, cupboard), a bedroom, and a pantry with
    the back door. 32 x 40 (8 x 10 tiles)."""
    W, D, PITCH = 32.0, 40.0, 26
    g = 'House'
    mats = dict(wall=MAT['wood_h'], trim=MAT['brown_v'], door=MAT['brown_v'], run=(60.0, 60.0))
    smats = dict(mats, wall=MAT['wood_y'])
    win = ('window', 8, None, False)
    mods = [('plain', 4, None, False), win, ('door', 8, 'plank', False), win, ('plain', 4, None, False)]
    facade(g, g, X, 'lap', mats, [(0.0, mods)], [], lambda zb: DECK)
    t = piece(f'{g}_Trim', g)
    for x in (X, X + W):
        corner(t, x, 0.0, STORY, MAT['brown_v'], -1 if x == X else 1)
    p = piece(f'{g}_Porch', g)
    porch(p, X, X + W, 7.0, [X + 0.4, X + 12.0, X + 20.0, X + W - 0.4], 10.6, 12.4, 'plank', 'diag')
    boardwalk(p, X, X + W, 7.0, [(X + 12.5, X + 19.5)])
    w = lambda a: (a, a + 3.6, 4.2, 10.2)
    side_wall(g, g, 'lap', smats, X, W, D, 0.0, gable_top(D, STORY, PITCH), [w(10), w(30)], right=[w(10)])
    rear_wall(g, g, 'lap', mats, X, W, D, 0.0, STORY, [w(8)], doors=[(23.0, 29.0)])
    r = piece(f'{g}_Roof', g)
    with r.at(X + W + 0.6, 0.0, 0.0, rz=PI / 2):   # side gables: the ridge runs along the street
        gable_roof(r, 0.0, D, 0.0, W + 1.2, STORY, PITCH)
    zr = lambda y: STORY + math.tan(math.radians(PITCH)) * min(y, D - y)
    stovepipe(r, X + 27.5, 17.3, zr(17.3) - 0.2, 4.0)
    floor_planks(piece(f'{g}_Floor', g), X + 0.25, X + W - 0.25, 0.25, D - 0.25, DECK)
    inner_wall(f'{g}_WallBack', g, 'x', 24.0, X + 0.3, X + W - 0.3, DECK, STORY, mats, doors=[(X + 6.0, X + 12.0), (X + 23.0, X + 29.0)])
    inner_wall(f'{g}_WallBed', g, 'y', X + 20.0, 24.3, D - 0.3, DECK, STORY, smats)
    grid(g, 'Front', X, 0.0, DECK, W, 24.0, STORY)
    grid(g, 'Bedroom', X, 24.0, DECK, 20.0, D - 24.0, STORY)
    grid(g, 'Pantry', X + 20.0, 24.0, DECK, W - 20.0, D - 24.0, STORY)
    pr = piece(f'{g}_Props', 'Props')
    bench(pr, X + 22.5, -2.0, 4.5)
    barrel(pr, X + 2.2, -5.4, DECK)
    f = piece(f'{g}_Fit', 'Scale')
    z = DECK
    fit_dining(f, X + 10.0, 14.0, z)
    fit_stove(f, X + 27.0, 17.0, z, zr(17.3) - 0.3)
    fit_counter(f, X + 14.0, 21.2, X + 20.0, 23.8, z, 3.4)    # dry sink
    fit_cabinet(f, X + 29.6, 1.5, X + 31.6, 6.0, z, 7.0)      # cupboard
    fit_chair(f, X + 4.0, 4.2, z, PI * 0.75)
    fit_bed(f, X + 5.0, 35.4, z)
    fit_cabinet(f, X + 15.5, 35.5, X + 19.6, 39.5, z)          # wardrobe
    fit_cabinet(f, X + 3.0, 29.4, X + 7.0, 31.0, z, 2.2)       # chest at the bed's foot
    fit_shelves(f, X + W - 2.6, 25.5, X + W - 0.4, 34.5, z, 8.0, 4)   # pantry shelves
    barrel(f, X + 21.8, 26.6, z)
    sc = piece(f'{g}_People', 'Scale')
    for x, y, rz in ((X + 16.0, -3.0, 0.2), (X + 10.0, 8.6, 0.5), (X + 24.0, 12.0, -1.0), (X + 9.0, 28.0, 2.6)):
        figure(sc, x, y, DECK, rz)


def barn(X):
    """Barn behind Main Street, red and run down: a gambrel roof over a big hayloft, faded barn-red boards peeling to
    grey wood, white trim, white X-braced doors slid open at both ends (16 x 14 at the front, 12 x 13 at the back:
    a rider fits through either), a hay door under a hood with its pulley, a louvred cupola on the ridge, a few
    boards gone or hanging loose, patched tin. Inside: four 12 x 12 stalls a side either side of the aisle, lofts
    over the stalls and a ladder up. The floor sits nearly at the ground so horses walk straight in. 40 x 48
    (10 x 12 tiles)."""
    W, D, EAVE = 40.0, 48.0, 14.0
    KX, LOW, UP = 7.0, 60.0, 24.0          # knuckle 7 in from the walls; 60 degree lower slopes, 24 degree upper
    g = 'Barn'
    FL, LOFT = 0.3, 12.6
    red, white, whiteh = MAT['barn_red_v'], MAT['white_v'], MAT['white_h']
    leaf_m = MAT['t_barnred'] if FLAT else red   # big painted surfaces take the wall's board texture in the game
    mats = dict(wall=red, batten=red, trim=white)
    gtop = gambrel_top(W, EAVE, KX, LOW, UP)
    tl, tu = math.tan(math.radians(LOW)), math.tan(math.radians(UP))
    ZK = EAVE + tl * KX
    RIDGE = ZK + tu * (W / 2 - KX)

    def leaf(b, x0, x1, z0, z1, y):
        """A painted door leaf with a white frame, a middle rail and an X in each half; its face at y (outside -y)."""
        b.box(x0, y - 0.3, z0, x1, y, z1, leaf_m, 0.0)
        solid(b, x0, y - 0.3, z0, x1, y, z1)
        f, a, c = 0.55, y - 0.5, y - 0.3
        zm = (z0 + z1) / 2
        b.box(x0, a, z0, x0 + f, c, z1, white, 0.02)
        b.box(x1 - f, a, z0, x1, c, z1, white, 0.02)
        for zz in (z0, zm - f / 2, z1 - f):
            b.box(x0 + f, a, zz, x1 - f, c, zz + f, whiteh, 0.02)
        for za, zb_ in ((z0 + f, zm - f / 2), (zm + f / 2, z1 - f)):
            b.beam((x0 + f, y - 0.39, za), (x1 - f, y - 0.39, zb_), 0.45, 0.16, whiteh, up=(0, 1, 0))
            b.beam((x1 - f, y - 0.36, za), (x0 + f, y - 0.36, zb_), 0.45, 0.08, whiteh, up=(0, 1, 0))

    def end(name, front):
        """A gable end: the wall, the big doorway with two leaves slid open on an iron track, the white rake boards."""
        b = piece(f'{g}_{name}', g, 'wall')
        dr = piece(f'{g}_{name}Doors', g, 'door')
        tr = piece(f'{g}_{name}Trim', g, 'none')
        frame = (lambda p: p.at(X, 0.0, 0.0)) if front else (lambda p: p.at(X + W, D, 0.0, rz=PI))
        bw, bh = (16.0, 14.0) if front else (12.0, 13.0)
        x0d = (W - bw) / 2
        big = (x0d, x0d + bw, FL, FL + bh)
        hay = (16.5, 23.5, 19.5, 26.5)
        win = (18.2, 21.8, 20.0, 23.0)
        gone = [(6.3, 7.2, 3.0, 7.6)] if not front else [(37.6, 38.5, 4.0, 8.6)]   # a board gone
        with frame(b):
            wall(b, 'bb', 0.0, W, -0.7, gtop, [big, hay if front else win] + gone, mats)
            casing(b, 'bb', big, mats, sill=False)
            door_frame(b, big, mats['trim'])
            door_probe(b, big)
            if front:
                casing(b, 'bb', hay, mats, sill=False)
            else:
                casing(b, 'bb', win, mats)
                window_solid(b, 'bb', win)
                window_sash(b, win, mats['trim'], (2, 2))
            for e, s in ((0.0, -1), (W, 1)):
                corner(b, e, -0.7, EAVE, white, s)
        with frame(dr):
            lw = bw / 2 + 0.2
            z1 = FL + bh + 0.4
            for x0 in (x0d - lw - 0.4, x0d + bw + 0.4):
                leaf(dr, x0, x0 + lw, FL + 0.2, z1, -0.6)
                for hx in (x0 + 0.9, x0 + lw - 1.2):   # hangers up to the track
                    dr.box(hx, -1.2, z1 - 0.9, hx + 0.3, -1.12, z1 + 0.3, MAT['iron'], 0.0)
            dr.box(x0d - lw - 0.9, -1.4, z1 + 0.1, x0d + bw + lw + 0.9, -1.1, z1 + 0.5, MAT['iron'], 0.02)   # the track
            if front:
                leaf(dr, *hay, 0.25)   # the hay door, shut
        with frame(tr):
            pts = [(-0.8, EAVE - tl * 0.8), (KX, ZK), (W / 2, RIDGE)]
            for side in (-1, 1):
                P = [(p if side < 0 else W - p, z) for p, z in pts]
                if front:   # the hood covers the top of the front gable
                    P[2] = (13.1 if side < 0 else W - 13.1, ZK + tu * (13.1 - KX))
                for (ax, az), (bx, bz) in zip(P, P[1:]):
                    tr.beam((ax, -0.95, az - 0.3), (bx, -0.95, bz - 0.3), 0.22, 1.0, white)

    end('Front', True)
    end('Back', False)
    # side walls: a window per stall, a few boards gone, one hanging loose by each gap
    sw = [(4.2, 7.8, 7.0, 10.0), (16.2, 19.8, 7.0, 10.0), (28.2, 31.8, 7.0, 10.0), (40.2, 43.8, 7.0, 10.0)]
    gone = {-1: [(10.6, 11.5, 8.6, 13.2), (33.6, 34.5, 1.4, 5.2)], 1: [(21.9, 22.8, 8.2, 12.9)]}
    for side, ox, rz in ((-1, X, -PI / 2), (1, X + W, PI / 2)):
        b = piece(f'{g}_Side{"L" if side < 0 else "R"}', g, 'wall')
        loc = (lambda p, q: (D - q, D - p)) if side < 0 else (lambda p, q: (p, q))
        with b.at(ox, D if side < 0 else 0.0, 0.0, rz=rz):
            wins = [loc(a, c) + (z0, z1) for a, c, z0, z1 in sw]
            gaps = [loc(a, c) + (z0, z1) for a, c, z0, z1 in gone[side]]
            t = 0.3 if FLAT else 0.0
            wall(b, 'bb', t, D - t, -0.7, EAVE, wins + gaps, mats)
            for h in wins:
                casing(b, 'bb', h, mats)
                window_solid(b, 'bb', h)
                window_sash(b, h, mats['trim'], (2, 2))
            for e, s in ((0.0, -1), (D, 1)):
                corner(b, e, -0.7, EAVE - 0.05, white, s)
            a, c, z0, z1 = gaps[0]
            b.box(c + 0.15, -0.52, z0 - 1.0, c + 1.1, -0.4, z1 - 0.6, red, 0.0, rot=(0, 0.22, 0))   # loose board
    # the roof, two patched sheets, the hood over the hay door with its beam, pulley and rope, the cupola
    r = piece(f'{g}_Roof', g, 'none')
    gambrel_roof(r, X, X + W, -0.9, D + 0.9, EAVE, KX, LOW, UP, whiteh)
    zl = lambda d: EAVE + tl * d + 0.32          # just above the lower slope, d in from the wall
    zu = lambda d: ZK + tu * (d - KX) + 0.32     # just above the upper slope
    r.beam((X + 5.4, 30.0, zl(5.4)), (X + 1.4, 30.0, zl(1.4)), 3.4, 0.06, MAT['tin'], 0.0)
    r.beam((X + W - 9.0, 13.2, zu(9.0)), (X + W - 13.5, 13.2, zu(13.5)), 2.8, 0.06, MAT['tin'], 0.0)
    hd = piece(f'{g}_Hood', g, 'none')
    zh = gtop(14.0)   # the hood carries the upper slopes out over the hay door
    gable_roof(hd, X + 14.0, X + 26.0, -4.4, -1.02, zh, UP, trim=whiteh)
    rake_boards(hd, X + 20.0, 6.0, zh, RIDGE, -4.55, UP, white)
    hd.box(X + 19.55, -4.6, RIDGE - 3.3, X + 20.45, 0.0, RIDGE - 2.5, MAT['brown_h'], 0.04)
    hd.lathe((X + 19.8, -3.8, RIDGE - 4.6), [(0.0, 0.0), (0.45, 0.0), (0.45, 0.4), (0.0, 0.4)], MAT['brown_h'], 12, 'X')
    hd.box(X + 19.93, -3.85, RIDGE - 4.3, X + 20.07, -3.75, RIDGE - 3.3, MAT['iron'], 0.0)
    hd.box(X + 19.95, -4.3, 16.5, X + 20.05, -4.2, RIDGE - 4.6, MAT['hay'], 0.0)
    cu = piece(f'{g}_Cupola', g, 'none')
    cx, cy, h = X + W / 2, D / 2, 2.2
    zb = RIDGE - tu * h - 0.3   # the base sits down into the roof
    cu.box(cx - h, cy - h, zb, cx + h, cy + h, RIDGE + 3.0, leaf_m, 0.0)
    for sx in (-1, 1):
        for sy in (-1, 1):
            px, py = cx + sx * (h - 0.2), cy + sy * (h - 0.2)
            cu.box(px - 0.32, py - 0.32, zb + 0.1, px + 0.32, py + 0.32, RIDGE + 2.95, white, 0.02)
    for k in range(4):   # a louvre on every side
        with cu.at(cx, cy, 0.0, rz=k * PI / 2):
            cu.box(-1.5, -h - 0.06, RIDGE + 0.6, 1.5, -h, RIDGE + 2.7, MAT['dark'], 0.0)
            for j in range(4):
                zc = RIDGE + 0.9 + j * 0.55
                cu.box(-1.5, -h - 0.3, zc - 0.07, 1.5, -h - 0.1, zc + 0.07, whiteh, 0.0, rot=(0.6, 0, 0))
    cu.box(cx - h - 0.2, cy - h - 0.2, RIDGE + 3.0, cx + h + 0.2, cy + h + 0.2, RIDGE + 3.4, whiteh, 0.02)
    gable_roof(cu, cx - h - 0.3, cx + h + 0.3, cy - h - 0.6, cy + h + 0.6, RIDGE + 3.4, 32, trim=whiteh)
    tz = math.tan(math.radians(32)) * (h + 0.3)
    cu.prism([(cx - h - 0.3, RIDGE + 3.4), (cx + h + 0.3, RIDGE + 3.4), (cx, RIDGE + 3.4 + tz)], 'xz', cy - h - 0.2, cy + h + 0.2, leaf_m)
    # inside: floor, stalls, posts, lofts, ladder
    floor_planks(piece(f'{g}_Floor', g), X + 0.3, X + W - 0.3, 0.3, D - 0.3, FL)
    s = piece(f'{g}_Stalls', g, 'none')
    for xa, xb, xf in ((X + 0.3, X + 12.0, X + 12.0), (X + 28.0, X + W - 0.3, X + 27.7)):
        for y in (12.0, 24.0, 36.0):   # plank walls between the stalls
            s.box(xa, y - 0.15, FL, xb, y + 0.15, FL + 6.0, MAT['brown_h'], 0.03)
            solid(s, xa, y - 0.15, FL, xb, y + 0.15, FL + 6.0)
        for y0 in (0.0, 12.0, 24.0, 36.0):   # stall fronts on the aisle, a 5-wide way in to each
            for a, c in ((y0 + 0.3, y0 + 3.5), (y0 + 8.5, y0 + 11.7 if y0 < 36.0 else D - 0.3)):
                s.box(xf, a, FL, xf + 0.3, c, FL + 5.0, MAT['brown_h'], 0.03)
                solid(s, xf, a, FL, xf + 0.3, c, FL + 5.0)
    for xc in (X + 12.15, X + 27.85):   # posts and edge beams carry the lofts
        for y in (0.7, 12.0, 24.0, 36.0, D - 0.7):
            s.box(xc - 0.4, y - 0.4, FL, xc + 0.4, y + 0.4, LOFT - 0.4, MAT['brown_v'], 0.05)
            solid(s, xc - 0.4, y - 0.4, FL, xc + 0.4, y + 0.4, LOFT - 0.4)
        s.box(xc - 0.4, 0.3, LOFT - 1.3, xc + 0.4, D - 0.3, LOFT - 0.4, MAT['brown_h'], 0.04)
    lo = piece(f'{g}_Loft', g, 'none')
    for a, c in ((X + 0.3, X + 12.55), (X + 27.45, X + W - 0.3)):
        floor_planks(lo, a, c, 0.3, D - 0.3, LOFT)
        solid(lo, a, 0.3, LOFT - 0.4, c, D - 0.3, LOFT)
        for y in range(4, int(D), 4):   # joists
            lo.box(a, y - 0.25, LOFT - 1.0, c, y + 0.25, LOFT - 0.4, MAT['brown_h'], 0.02)
    ld = piece(f'{g}_Ladder', g, 'none')   # every rung collides on its own with gaps between: a ladder players climb
    for y in (37.0, 39.0):
        ld.box(X + 12.6, y, FL, X + 12.9, y + 0.25, LOFT + 3.0, MAT['brown_v'], 0.02)
    zz = FL + 1.0
    while zz < LOFT + 2.6:
        ld.box(X + 12.65, 37.0, zz, X + 12.85, 39.25, zz + 0.18, MAT['brown_h'], 0.0)
        solid(ld, X + 12.6, 37.25, zz, X + 12.9, 39.0, zz + 0.18)
        zz += 1.0
    for k in range(4):
        grid(g, f'StallL{k + 1}', X, 12.0 * k, FL, 12.0, 12.0, LOFT - 0.4)
        grid(g, f'StallR{k + 1}', X + 28.0, 12.0 * k, FL, 12.0, 12.0, LOFT - 0.4)
    grid(g, 'Aisle', X + 12.0, 0.0, FL, 16.0, D, RIDGE)
    grid(g, 'LoftL', X, 0.0, LOFT, 12.0, D, ZK)
    grid(g, 'LoftR', X + 28.0, 0.0, LOFT, 12.0, D, ZK)
    pr = piece(f'{g}_Props', 'Props')
    trough(pr, X + 1.0, -6.6)
    hitch_rail(pr, X + 30.0, -7.6, 8.0)
    for x0, z0 in ((X + 30.4, 0.0), (X + 33.5, 0.0), (X + 31.9, 1.4)):   # bales by the door
        pr.box(x0, -3.6, z0, x0 + 3.0, -2.0, z0 + 1.4, MAT['hay'], 0.12)
    f = piece(f'{g}_Fit', 'Scale')
    for y0 in (12.0, 24.0, 36.0):   # straw bedding in the stalls
        f.box(X + 0.8, y0 + 0.6, FL, X + 11.4, y0 + 11.4, FL + 0.25, MAT['hay'], 0.1)
        f.box(X + 28.6, y0 - 11.4, FL, X + 39.2, y0 - 0.6, FL + 0.25, MAT['hay'], 0.1)
    fit_horse(f, X + 6.2, 6.0, FL, PI / 2)            # heads over the stall fronts, into the aisle
    fit_horse(f, X + 6.2, 30.0, FL, PI / 2)
    fit_horse(f, X + W - 6.2, 18.0, FL, -PI / 2)
    fit_horse(f, X + 20.0, 10.0, FL)                  # a rider coming in through the doors
    fl = piece(f'{g}_FitLoft', 'Scale')
    fit_bales(fl, X + 2.4, 1.0, X + 11.6, 20.0, LOFT, 2)    # clear of the low roof at the walls
    fit_bales(fl, X + 28.4, 26.0, X + 37.6, 47.0, LOFT, 3)
    figure(fl, X + 6.0, 30.0, LOFT, 0.6)               # someone up in the loft (hidden with it)
    sc = piece(f'{g}_People', 'Scale')
    figure(sc, X + 20.0, 10.6, FL + 4.4, 0.0)          # the rider
    for x, y, z, rz in ((X + 22.0, -4.6, 0.0, 0.3), (X + 15.0, 41.0, FL, 1.2), (X + 22.0, 30.0, FL, -2.0)):
        figure(sc, x, y, z, rz)


# ------------------------------------------------------------------ round 9: Brand Forge, Noon Bell Chapel, the railway
# Renders only for now (12-03). Before any of it goes to Roblox: the chapel's whitewash needs its own tiling texture,
# and the train is a moving model (its own export, not a building).

GAUGE = 7.0        # rail centre to rail centre (a 4 ft 8 in track at the train's 1.5 studs a foot)
ZR = 1.95          # rail top above the ground
TRACK_Y = -19.5    # a station's track centre line, measured out from the back edge of its platform
SEG = 50.4         # the game's track segment: 18 ties, one telegraph pole; copies laid end to end keep both spacings
WASH = '#d4c79f'   # the chapel's cream whitewash, as in the user's picture


def sheet_tin_mat(bake=False):
    """Flat sheet tin gone rusty (the chapel's roofs): more rust than the corrugated tin, a warmer grey.
    bake: no metalness, so the export's colour bake sees the whole colour (a metal's diffuse colour bakes dark)."""
    m, t = new_mat('SheetTin')
    v = obj_coords(t)
    n = tex_noise(t, mapping(t, v, (0.6, 0.6, 2.0)), 1.0, 8, 0.62, 0.6)
    st = tex_noise(t, mapping(t, v, (7, 7, 0.25)), 1.0, 4, 0.5)
    rv = mth(t, 'MULTIPLY_ADD', st, 0.6, mth(t, 'MULTIPLY', n, 0.4))
    rust = ramp(t, rv, [(0, grey(0)), (0.5, grey(0)), (0.62, grey(1))])
    col = mix(t, rust, lin('#6f6b62'), lin('#8c5124'))
    col = mix(t, mth(t, 'MULTIPLY', st, 0.45), col, lin('#5e5a52'))
    rough = mth(t, 'MULTIPLY_ADD', rust, 0.4, 0.45)
    metal = mth(t, 'MULTIPLY_ADD', rust, -0.6, 0.75)
    principled(t, col, rough, n, 0.2, 0.02, metal=0.0 if bake else metal)
    return m


def round9_materials():
    """Forge fire, railway paint and the chapel's whitewash, made after round 8 so nothing approved changes."""
    m, t = new_mat('Ember')
    n = tex_noise(t, obj_coords(t), 5.0, 4, 0.6)
    col = mix(t, n, lin('#ff4a0a'), lin('#ffb03a'))
    bs = principled(t, col, 0.85, None)
    setin(t, S(bs, 'Emission Color'), col)
    S(bs, 'Emission Strength').default_value = 5.0
    wash = WASH
    MAT.update(
        ember=m,
        coal=plain('Coal', '#1c1a18', 0.8, bump=0.6, scale=9.0, var='#0e0d0c'),
        cinder=plain('CinderFloor', '#5a4f44', 0.95, bump=0.5, scale=4.0, var='#3f3730'),   # the smithy's packed floor
        ballast=plain('Ballast', '#7b7064', 0.95, bump=0.6, scale=14.0, var='#5a5148'),
        rail_top=plain('RailTop', '#8e8c87', 0.32, metal=1.0, bump=0),
        loco_black=plain('LocoBlack', '#1e1d1c', 0.5, metal=0.35, bump=0.04, var='#2a2622'),
        car_roof=plain('CarRoof', '#3b3733', 0.85, bump=0.1),
        bronze=plain('Bronze', '#6f5530', 0.38, metal=1.0, bump=0.05, var='#4f3c22'),
        rope=plain('Rope', '#9a8460', 0.95, bump=0.2, scale=20.0),
        # the chapel (user's picture): cream whitewash peeling off grey boards, taupe trim, rusty sheet tin
        chap_h=wood('ChapelWhiteH', 'X', SILVER, wash, 0.5, vary=0.45, streaks=0.4),
        chap_y=wood('ChapelWhiteY', 'Y', SILVER, wash, 0.5, vary=0.45, streaks=0.4),
        chap_trim=wood('ChapelTrimV', 'Z', SILVER, '#6b6150', 0.82, vary=0.3),
        chap_trim_h=wood('ChapelTrimH', 'X', SILVER, '#6b6150', 0.82, vary=0.3),
        chap_trim_y=wood('ChapelTrimY', 'Y', SILVER, '#6b6150', 0.82, vary=0.3),
        chap_door=wood('ChapelDoor', 'Z', SILVER, '#575047', 0.88, vary=0.2),
        tin_sheet=sheet_tin_mat(),
        t_chapel=plain('SidingChapel', '#b5ab8c', 0.85, bump=0),   # export: the chapel's walls take this tile
        # the train (user's three pictures): sheet-iron boiler, maroon panels, brown wood, black running gear
        car_brown=wood('CarVarnish', 'Z', SALOONT, None, 0.55, dirt=False, vary=0.1, streaks=0.15),
        car_maroon=wood('CarMaroon', 'Z', BROWN, '#58201b', 0.92, dirt=False, vary=0.1, streaks=0.15),
        car_plank=wood('CarPlank', 'Z', SALOONT, None, 0.5, vary=0.35, streaks=0.3),
        russia=plain('RussiaIron', '#565c60', 0.66, metal=0.3, bump=0.04, var='#575d62'),
        maroon=plain('LocoMaroon', '#561c18', 0.5, bump=0.03, var='#46160f'),
    )


# ---- small shared pieces

def plank_leaf(b, x0, x1, z0, z1, y, m, mb):
    """A board door leaf, its outside face at y (outside is -y): three ledges and a brace on that face."""
    b.box(x0, y, z0, x1, y + 0.25, z1, m, 0.02)
    solid(b, x0, y, z0, x1, y + 0.25, z1)
    zm = (z0 + z1) / 2
    for zz in (z0 + 0.8, zm - 0.35, z1 - 1.5):
        b.box(x0 + 0.3, y - 0.2, zz, x1 - 0.3, y, zz + 0.7, mb, 0.03)
    b.beam((x0 + 0.6, y - 0.12, z0 + 1.5), (x1 - 0.6, y - 0.12, zm - 0.35), 0.6, 0.16, mb, up=(0, 1, 0))


def tin_slope(b, p0, along, down, m=None):
    """One roof slope of corrugated tin: the high edge runs from p0 to p0 + along, the slope drops by `down` to the
    eave. The flat export gets one tiled slab. A thin collision box goes under it either way."""
    m = m or MAT['tin']
    p0, A, Dn = Vector(p0), Vector(along), Vector(down)
    L = A.length
    a = A.normalized()
    mid = p0 + A / 2
    if FLAT:
        b.beam(mid + Vector((0, 0, 0.11)), mid + Dn + Vector((0, 0, 0.11)), L + 0.12, 0.12, MAT['t_tin'], 0.0)
    else:
        t = 0.0
        while t < L - 1e-6:
            w = min(2.6, L - t)
            corrugated(b, p0 + a * t + Vector((0, 0, 0.05)), a * (w + 0.12), Dn, m)
            t += 2.6
    solid_beam(b, mid - Vector((0, 0, 0.15)), mid + Dn - Vector((0, 0, 0.15)), L, 0.25)


def frustum(b, r0, z0, r1, z1, m):
    """A box narrowing from rectangle r0 = (x0, y0, x1, y1) at z0 to r1 at z1 (a forge hood)."""
    (a0, b0, c0, d0), (a1, b1, c1, d1) = r0, r1
    V = [(a0, b0, z0), (c0, b0, z0), (c0, d0, z0), (a0, d0, z0), (a1, b1, z1), (c1, b1, z1), (c1, d1, z1), (a1, d1, z1)]
    b.raw(V, [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], m)


def pyramid(b, x0, y0, x1, y1, z0, apex, m):
    """A four-sided spire from the rectangle at z0 up to the apex point."""
    V = [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0), tuple(apex)]
    b.raw(V, [(0, 3, 2, 1), (0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4)], m)


def ring(b, c, r0, r1, t, m, seg=24, axis='Y'):
    """A flat ring round an axle (a tyre, a bell wheel): radii r0..r1, t thick from c along the axis (X, Y or Z)."""
    cx, cy, cz = c
    V, F = [], []
    for k in range(seg):
        a = 2 * PI * k / seg
        ca, sa = math.cos(a), math.sin(a)
        for rr, tt in ((r0, 0.0), (r1, 0.0), (r1, t), (r0, t)):
            if axis == 'Y':
                V.append((cx + rr * ca, cy + tt, cz + rr * sa))
            elif axis == 'X':
                V.append((cx + tt, cy + rr * ca, cz + rr * sa))
            else:
                V.append((cx + rr * ca, cy + rr * sa, cz + tt))
    for k in range(seg):
        j = (k + 1) % seg
        for q in range(4):
            q2 = (q + 1) % 4
            f = (4 * k + q, 4 * j + q, 4 * j + q2, 4 * k + q2)
            F.append(tuple(reversed(f)) if axis == 'Y' else f)   # outward either way
    b.raw(V, F, m)


def disc(b, c, r, t, m, seg=16, axis='Y'):
    """A solid disc (a wheel, a hub, an axle), t thick from c along the axis."""
    b.lathe(c, [(0.0, 0.0), (r, 0.0), (r, t), (0.0, t)], m, seg, axis)


def pipe(b, pts, r, m, seg=8):
    """A round pipe through the points (bends where they turn), shaded smooth, capped at both ends."""
    P = [Vector(q) for q in pts]
    n = len(P)
    T = []
    for i in range(n):
        if i == 0:
            t = P[1] - P[0]
        elif i == n - 1:
            t = P[-1] - P[-2]
        else:
            t = (P[i + 1] - P[i]).normalized() + (P[i] - P[i - 1]).normalized()
        T.append(t.normalized())
    ref = Vector((0, 0, 1)) if abs(T[0].z) < 0.9 else Vector((1, 0, 0))
    nr = (ref - T[0] * ref.dot(T[0])).normalized()
    V = []
    for i in range(n):
        nr = (nr - T[i] * nr.dot(T[i])).normalized()   # carried along the bends, so the pipe doesn't twist
        bi = T[i].cross(nr)
        for k in range(seg):
            a = 2 * PI * k / seg
            V.append(P[i] + (nr * math.cos(a) + bi * math.sin(a)) * r)
    F = [(i * seg + k, i * seg + (k + 1) % seg, (i + 1) * seg + (k + 1) % seg, (i + 1) * seg + k) for i in range(n - 1) for k in range(seg)]
    sm = [True] * len(F) + [False, False]
    F += [tuple(reversed(range(seg))), tuple(range((n - 1) * seg, n * seg))]
    b.raw(V, F, m, smooth=sm)


def spoked(b, x, y, r, m, n=10):
    """An axle with two small spoked wheels (the leading truck): tyres on the rails, flanges inside, hubs outside."""
    zc = ZR + r
    t = 0.6
    for s in (-1, 1):
        yc = y + s * GAUGE / 2
        y0 = yc - t / 2
        ring(b, (x, y0, zc), r - 0.35, r, t, m, 24)
        disc(b, (x, y0 + 0.05, zc), 0.55, t - 0.1, m, 10)
        for k in range(n):
            a = 2 * PI * k / n
            b.beam((x + 0.45 * math.cos(a), yc, zc + 0.45 * math.sin(a)), (x + (r - 0.3) * math.cos(a), yc, zc + (r - 0.3) * math.sin(a)),
                   0.2, 0.3, m, 0.0, up=(0, 1, 0))
        ring(b, (x, y0 - 0.2 if s > 0 else y0 + t, zc), r - 0.45, r + 0.25, 0.2, m, 24)
        disc(b, (x, y0 + t if s > 0 else y0 - 0.3, zc), 0.4, 0.3, MAT['iron'], 10)
    disc(b, (x, y - GAUGE / 2, zc), 0.3, GAUGE, MAT['iron'], 8)


def letters(name, text, center, height, maxw, m, rz=0.0, font='ROCKEB.TTF', depth=0.05):
    """Raised letters standing in front of a face whose plane passes through center; they face -y, turned by rz
    about the centre (PI faces +y, -PI/2 faces -x)."""
    o = text_mesh(name, text, font, height, (0.0, 0.0, 0.0), m, depth, maxw)
    o.data.transform(Matrix.Translation(Vector(center)) @ Matrix.Rotation(rz, 4, 'Z'))
    return o


def ladder(b, x, y0, y1, z0, z1):
    """A ladder flat against a wall along y (rails at y0 and y1, x its middle) from z0 up past z1 (rails run 3 more
    to hold on to at the top). Every rung collides on its own, with gaps between, so players climb it."""
    for y in (y0, y1 - 0.25):
        b.box(x - 0.15, y, z0, x + 0.15, y + 0.25, z1 + 3.0, MAT['brown_v'], 0.02)
    zz = z0 + 1.0
    while zz < z1 + 0.2:
        b.box(x - 0.1, y0, zz, x + 0.1, y1, zz + 0.18, MAT['brown_h'], 0.0)
        solid(b, x - 0.15, y0 + 0.25, zz, x + 0.15, y1 - 0.25, zz + 0.18)
        zz += 1.0


def louvre(b, h, m=None):
    """Slats across an opening (a tower vent): dark behind, boards tilted to shed the rain."""
    x0, x1, z0, z1 = h
    m = m or MAT['brown_h']
    b.box(x0, 0.25, z0, x1, 0.32, z1, MAT['dark'], 0.0)
    n = max(3, int((z1 - z0) / 0.55))
    for k in range(n):
        zc = z0 + (k + 0.5) * (z1 - z0) / n
        b.box(x0, -0.1, zc - 0.07, x1, 0.22, zc + 0.07, m, 0.0, rot=(0.6, 0, 0))


def fit_pew(b, x0, x1, y, z, face=1, back=4.3):
    """A plank bench with a back, x0..x1 long: the seat (top 2.0 above the floor, where an R15 sits) is 1.6 deep on
    the `face` side of y and the back stands along y. face = +1: people sit facing +y."""
    a, c = sorted((y, y + face * 1.6))
    b.box(x0, a, z + 1.75, x1, c, z + 2.0, MAT['brown_h'], 0.03)
    a2, c2 = sorted((y - face * 0.05, y + face * 0.2))
    b.box(x0, a2, z + 2.0, x1, c2, z + back, MAT['brown_h'], 0.03)
    for xx in (x0, x1 - 0.25):
        b.box(xx, min(a, a2), z, xx + 0.25, max(c, c2), z + 2.6, MAT['brown_v'], 0.02)


def fit_blades(b, x0, x1, y, z, face=-1):
    """Weapon wall: two rails with sabers, Bowie knives and hatchets hung on them; face = the room's side of y."""
    a, c = sorted((y, y + 0.25 * face))
    for zz in (z + 4.2, z + 7.2):
        b.box(x0, a, zz, x1, c, zz + 0.35, MAT['brown_h'], 0.02)
    a2, c2 = sorted((y + 0.25 * face, y + 0.4 * face))
    t, k = x0 + 0.8, 0
    while t < x1 - 0.8:
        if k % 3 == 0:     # saber, hilt up on the top rail
            b.box(t - 0.09, a2, z + 3.4, t + 0.09, c2, z + 7.0, MAT['iron'], 0.0)
            b.box(t - 0.35, a2, z + 7.0, t + 0.35, c2, z + 7.15, MAT['brass'], 0.0)
            b.box(t - 0.1, a2, z + 7.15, t + 0.1, c2, z + 7.9, MAT['leather_dark'], 0.0)
        elif k % 3 == 1:   # Bowie knife on the lower rail
            b.box(t - 0.15, a2, z + 2.9, t + 0.15, c2, z + 4.2, MAT['iron'], 0.0)
            b.box(t - 0.3, a2, z + 4.2, t + 0.3, c2, z + 4.3, MAT['brass'], 0.0)
            b.box(t - 0.12, a2, z + 4.3, t + 0.12, c2, z + 4.95, MAT['brown_v'], 0.0)
        else:              # hatchet
            b.box(t - 0.08, a2, z + 3.4, t + 0.08, c2, z + 5.6, MAT['brown_v'], 0.0)
            b.box(t - 0.08, a2, z + 3.2, t + 0.55, c2, z + 3.8, MAT['iron'], 0.0)
        t += rng.uniform(1.1, 1.5)
        k += 1


def inner_wall_y(name, g, x, a0, a1, zb, top, mats, holes, style='bb'):
    """An inside wall along y at x (0.3 thick on its +x side) from y a0 to a1. holes (y0, y1, z0, z1): one that
    reaches the floor is a doorway with a frame, the rest get a casing (a ticket window)."""
    b = piece(name, g, 'wall')
    with b.at(x, a1, 0.0, rz=-PI / 2):   # local x runs from a1 back to a0 along y
        hs = [(a1 - s1, a1 - s0, z0, z1) for s0, s1, z0, z1 in holes]
        wall(b, style, 0.0, a1 - a0, zb, top, hs, mats)
        for h in hs:
            if h[2] <= zb + DECK + 0.01:
                door_frame(b, h, mats['trim'])
                door_probe(b, h)
            else:
                casing(b, style, h, mats)
    return b


# ---- the Brand Forge


def forge(X):
    """Brand Forge, the town's metalworks (an L on a 40 x 40 lot). The smithy hall, 24 x 40: grey board-and-batten
    with its big doors swung open to the street and BRAND FORGE across the gable, a vent along the ridge for the
    heat, a brick hearth at the back under a tall chimney (seen from the square; a Legendary roll can send
    starlight up it). Inside: the hearth and its bellows, the anvil where Brands are struck, a quench trough, a
    grinding wheel, racks of branding irons and bar iron, a packed cinder floor at the street's level. Beside it the
    weaponsmith's shop, 16 x 28, under a square false front: blades on the walls, a counter, a glass case, a door
    through to the hall. A coal heap in the yard behind the shop."""
    g = 'Forge'
    HW, HD, HE, HP = 24.0, 40.0, 16.0, 30
    FL = 0.3
    SX, SW, SD = X + HW, 16.0, 28.0
    hm = dict(wall=MAT['wood_v'], batten=MAT['wood_v'], trim=MAT['brown_v'])
    sm = dict(wall=MAT['sun_even_h'], trim=MAT['brown_v'], door=MAT['brown_v'])
    smy = dict(sm, wall=MAT['sun_even_y'])
    gtop = gable_top(HW, HE, HP)
    tp = math.tan(math.radians(HP))
    RIDGE = HE + tp * HW / 2
    # the hall front: a gable end with the big doorway, the doors swung out, the name across the gable
    big = (5.0, 19.0, FL, FL + 12.5)
    b = piece(f'{g}_Front', g, 'wall')
    with b.at(X, 0.0, 0.0):
        wall(b, 'bb', 0.0, HW, -0.5, gtop, [big], hm)
        casing(b, 'bb', big, hm, sill=False)
        door_frame(b, big, hm['trim'])
        door_probe(b, big)
        for e, s in ((0.0, -1), (HW, 1)):
            corner(b, e, -0.5, HE, hm['trim'], s)
    dr = piece(f'{g}_Doors', g, 'door')
    for hx, x0, x1, rz in ((X + 5.0, X + 5.0, X + 12.0, -1.75), (X + 19.0, X + 12.0, X + 19.0, 1.75)):
        with dr.hinge(hx, -0.3, rz):
            plank_leaf(dr, x0 + 0.05, x1 - 0.05, FL + 0.1, FL + 12.3, -0.3, MAT['dark_v'], MAT['brown_h'])
    t = piece(f'{g}_Trim', g)
    wall_letters(t, X + 1.5, X + 22.5, 13.9, 17.2, 'BRAND FORGE', 'ROCKEB.TTF', MAT['ink'], -0.15, letter=0.78)
    for side in (-1, 1):   # rake boards up the gable
        xe = X + HW / 2 + side * (HW / 2 + 0.9)
        t.beam((xe, -0.35, HE - tp * 0.9 - 0.3), (X + HW / 2, -0.35, RIDGE - 0.3), 0.22, 1.0, MAT['brown_h'])
    w = lambda a: (a, a + 3.6, 4.6, 10.6)
    side_wall(g, g, 'bb', hm, X, HW, HD, -0.5, HE, [w(12.0), w(24.0)], right=[w(31.0)], doors=[(1, 9.0, 15.0)], floor=DECK)
    rear_wall(g, g, 'bb', hm, X, HW, HD, -0.5, gtop, [(2.8, 6.4, 4.6, 10.6)])
    r = piece(f'{g}_Roof', g)
    gable_roof(r, X, X + HW, 0.4, HD + 0.8, HE, HP)
    # the vent along the ridge: louvred sides under its own little roof
    mo = piece(f'{g}_Monitor', g)
    xr = X + HW / 2
    zb = RIDGE - tp * 2.5 - 0.3
    for side in (-1, 1):
        xs = xr + side * 2.5
        a, c = sorted((xs, xs - side * 0.15))
        mo.box(a, 4.0, zb, c, 26.0, RIDGE + 1.6, MAT['dark'], 0.0)
        for k in range(4):
            zc = RIDGE - 0.45 + k * 0.52
            mo.box(xs - 0.12, 4.0, zc - 0.07, xs + 0.12, 26.0, zc + 0.07, MAT['brown_h'], 0.0)
            mo.box(xs + side * 0.05 - 0.1, 4.0, zc - 0.25, xs + side * 0.05 + 0.1, 26.0, zc + 0.25, MAT['brown_h'], 0.0,
                   rot=(0, side * 0.75, 0))
    for y in (4.0, 25.75):
        mo.box(xr - 2.5, y, zb, xr + 2.5, y + 0.25, RIDGE + 1.6, MAT['wood_v'], 0.0)
    gable_roof(mo, xr - 2.6, xr + 2.6, 3.4, 26.6, RIDGE + 1.6, HP)
    # the hearth: fieldstone with a brick top, a fire pot of coals, a brick hood narrowing to the flue
    h = piece(f'{g}_Hearth', g)
    hx0, hx1, hy0, hy1 = X + 8.0, X + 16.0, 33.5, 39.7
    h.box(hx0, hy0, FL - 0.1, hx1, hy1, FL + 1.8, MAT['stone'], 0.08)
    h.box(hx0 - 0.15, hy0 - 0.15, FL + 1.8, hx1 + 0.15, hy1, FL + 2.4, MAT['brick'], 0.05)
    solid(h, hx0, hy0, FL, hx1, hy1, FL + 2.4)
    h.box(X + 10.4, 34.6, FL + 2.3, X + 13.6, 37.6, FL + 2.5, MAT['coal'], 0.06)
    h.box(X + 10.9, 35.0, FL + 2.4, X + 13.1, 37.2, FL + 2.75, MAT['ember'], 0.1)
    for xx in (hx0 + 0.2, hx1 - 1.4):   # the hood stands on two brick piers at the back corners
        h.box(xx, hy1 - 2.2, FL + 2.4, xx + 1.2, hy1, FL + 7.2, MAT['brick'], 0.04)
    h.box(hx0 + 1.4, hy1 - 0.5, FL + 2.4, hx1 - 1.4, hy1, FL + 7.2, MAT['brick'], 0.02)   # brick behind the fire
    frustum(h, (hx0 + 0.2, hy0 + 0.8, hx1 - 0.2, hy1), FL + 7.2, (X + 10.0, 35.5, X + 14.0, hy1), FL + 11.0, MAT['brick'])
    st = piece(f'{g}_Stack', g)
    st.box(X + 10.0, 35.5, FL + 11.0, X + 14.0, 39.5, 37.0, MAT['brick'], 0.04)
    st.box(X + 9.6, 35.1, 37.0, X + 14.4, 39.9, 37.8, MAT['brick'], 0.04)   # corbelled cap
    st.box(X + 10.4, 35.9, 37.8, X + 13.6, 39.1, 37.86, MAT['dark'], 0.0)    # soot round the flue
    solid(st, X + 10.0, 35.5, FL + 11.0, X + 14.0, 39.5, 37.8)
    fl = piece(f'{g}_Floor', g)
    fl.box(X + 0.3, 0.3, FL - 0.4, X + HW - 0.3, HD - 0.3, FL, MAT['cinder'], 0.0)
    for x0, z1 in ((X + 21.9, FL + 0.35), (X + 22.8, DECK)):   # two steps up to the shop's floor
        fl.box(x0, 9.0, FL, X + 23.7, 15.0, z1, MAT['deck'], 0.02)
        solid(fl, x0, 9.0, FL, X + 23.7, 15.0, z1)
    # the weaponsmith's shop: square false front, shed roof down from under the hall's eave
    mods = [('shop', 8, None, False), ('door', 8, 'glazed', False)]
    facade(f'{g}_Shop', g, SX, 'lap', sm, [(0.0, mods)], [(0, SW, 21.0)], lambda zb: DECK)
    boxed_front(t, SX, [(0, SW, 21.0)], MAT['brown_h'])
    corner(t, SX + SW, 0.0, 20.7, MAT['brown_v'], 1)
    corner(t, SX, HE + 0.05, 20.7, MAT['brown_v'], -1)
    belt(t, SX, SX + SW, STORY, MAT['brown_h'])
    wall_letters(t, SX + 1.0, SX + SW - 1.0, 15.3, 19.9, 'WEAPONS', 'ROCKEB.TTF', MAT['ink'], -0.06, letter=0.62)
    slope = 2.4 / 16.6
    side_wall(f'{g}_Shop', g, 'lap', smy, SX, SW, SD, 0.0, 12.9, right=[(10.0, 13.6, 4.4, 10.4)], sides=(1,))
    rear_wall(f'{g}_Shop', g, 'lap', sm, SX, SW, SD, 0.0, lambda xl: 15.0 - slope * xl, [], doors=[(9.0, 15.0)])
    sr = piece(f'{g}_ShopRoof', g)
    tin_slope(sr, (SX + 0.3, 0.35, 15.25), (0.0, SD + 0.45, 0.0), (SW + 0.6, 0.0, -2.4))
    sr.beam((SX + SW + 0.6, 0.35, 12.55), (SX + SW + 0.6, SD + 0.8, 12.55), 0.18, 0.6, MAT['brown_h'])
    floor_planks(piece(f'{g}_FloorShop', g), SX + 0.25, SX + SW - 0.25, 0.25, SD - 0.25, DECK)
    p = piece(f'{g}_Porch', g)
    porch(p, SX, SX + SW, 7.0, [SX + 0.4, SX + 8.0, SX + SW - 0.4], 10.6, 12.4, 'plank', 'diag', 0.6)
    boardwalk(p, SX, SX + SW, 7.0, [(SX + 9.0, SX + 15.0)])
    grid(g, 'Hall', X, 0.0, FL, HW, HD, HE, tiles_over(X, 0.0, hx0, hx1, hy0, hy1) + tiles_over(X, 0.0, X + 1.0, X + 7.6, 33.5, 38.5))
    grid(g, 'Shop', SX, 0.0, DECK, SW, SD, 12.9)
    # the smith's gear (exported with the building: the anvil is where Brands are struck)
    pr = piece(f'{g}_Props', 'Props')
    ax, ay = X + 12.0, 25.0
    pr.lathe((ax, ay, FL), [(0.0, 0.0), (1.1, 0.0), (1.05, 1.15), (0.95, 1.25), (0.0, 1.25)], MAT['brown_v'], 12)   # stump
    solid(pr, ax - 1.1, ay - 1.1, FL, ax + 1.1, ay + 1.1, FL + 2.25)
    with pr.at(ax, ay, FL + 1.25):   # anvil, horn toward -x
        pr.box(-0.75, -0.6, 0.0, 0.75, 0.6, 0.25, MAT['iron'], 0.04)
        pr.box(-0.45, -0.38, 0.25, 0.45, 0.38, 0.6, MAT['iron'], 0.04)
        pr.box(-1.05, -0.5, 0.6, 0.85, 0.5, 1.0, MAT['iron'], 0.05)
        pr.box(0.85, -0.38, 0.7, 1.35, 0.38, 1.0, MAT['iron'], 0.04)
        pr.lathe((-2.1, 0.0, 0.82), [(0.0, 0.0), (0.05, 0.0), (0.36, 1.05), (0.0, 1.05)], MAT['iron'], 10, 'X')
    bx = X + 1.2
    for xx in (bx + 0.3, bx + 5.4):   # bellows on its frame, nozzle into the hearth's side
        for yy in (34.2, 37.6):
            pr.box(xx, yy, FL, xx + 0.3, yy + 0.3, FL + 2.3, MAT['brown_v'], 0.02)
    pr.prism([(bx, FL + 2.3), (bx + 6.2, FL + 3.1), (bx + 6.2, FL + 3.4), (bx, FL + 4.4)], 'xz', 34.1, 38.0, MAT['leather'])
    pr.beam((bx - 0.2, 36.05, FL + 4.5), (bx + 6.4, 36.05, FL + 3.45), 4.0, 0.2, MAT['brown_h'], 0.02)
    pr.lathe((bx + 6.2, 36.05, FL + 3.25), [(0.0, 0.0), (0.25, 0.0), (0.25, 1.0), (0.0, 1.0)], MAT['iron'], 10, 'X')
    pr.beam((bx + 0.4, 36.05, FL + 4.6), (bx - 0.6, 36.05, FL + 7.6), 0.25, 0.25, MAT['brown_v'], 0.02)   # lever
    solid(pr, bx, 34.1, FL, bx + 6.2, 38.0, FL + 4.5)
    trough(pr, X + 17.0, 30.5)
    gx, gy = X + 20.6, 20.5   # grinding wheel on its trough frame
    for sx in (-1.4, 1.1):
        for sy in (-0.75, 0.45):
            pr.box(gx + sx, gy + sy, FL, gx + sx + 0.3, gy + sy + 0.3, FL + 1.9, MAT['brown_v'], 0.02)
    pr.box(gx - 1.5, gy - 0.85, FL + 1.4, gx + 1.5, gy + 0.85, FL + 1.9, MAT['brown_h'], 0.03)
    disc(pr, (gx, gy - 0.3, FL + 2.75), 1.35, 0.6, MAT['stone'], 20)
    disc(pr, (gx, gy - 1.0, FL + 2.75), 0.12, 2.0, MAT['iron'], 8)
    pr.box(gx - 0.08, gy + 0.9, FL + 2.0, gx + 0.08, gy + 1.05, FL + 2.85, MAT['iron'], 0.0)   # crank
    solid(pr, gx - 1.6, gy - 0.9, FL, gx + 1.6, gy + 0.9, FL + 4.1)
    pr.box(X + 0.3, 21.0, FL + 6.6, X + 0.7, 31.0, FL + 7.1, MAT['brown_h'], 0.02)   # branding irons, hung by the hearth
    for k in range(9):
        yy = 21.8 + k * 1.05
        pr.box(X + 0.75, yy - 0.06, FL + 2.4, X + 0.87, yy + 0.06, FL + 7.0, MAT['iron'], 0.0)
        pr.box(X + 0.65, yy - 0.34, FL + 2.0, X + 0.97, yy + 0.34, FL + 2.45, MAT['iron'], 0.0)
    pr.lathe((SX + 6.0, SD + 6.0, 0.0), [(0.0, 0.0), (3.4, 0.0), (1.2, 2.2), (0.0, 2.45)], MAT['coal'], 12)   # coal heap
    barrel(pr, SX + 12.5, SD + 3.4, 0.0)
    barrel(pr, SX + 1.6, -5.4, DECK)
    lantern(pr, SX + 7.4, -0.3, 10.3)
    f = piece(f'{g}_Fit', 'Scale')
    fit_counter(f, X + 0.3, 4.0, X + 3.0, 12.0, FL, 3.0)   # workbench with a vice
    f.box(X + 2.4, 7.6, FL + 3.0, X + 3.3, 8.4, FL + 3.8, MAT['iron'], 0.03)
    for zz in (FL + 2.0, FL + 4.0, FL + 6.0):   # bar iron racked on the wall
        f.box(X + 0.3, 13.5, zz, X + 1.4, 19.5, zz + 0.2, MAT['brown_h'], 0.0)
        for k in range(5):
            f.box(X + 0.5 + k * 0.17, 13.2, zz + 0.2, X + 0.62 + k * 0.17, 19.8, zz + 0.32, MAT['iron'], 0.0)
    fit_counter(f, SX + 2.5, 16.5, SX + 14.5, 19.0, DECK)          # the weaponsmith's counter
    fit_blades(f, SX + 1.0, SX + 8.6, SD - 0.3, DECK, -1)          # blades on the back wall, beside the back door
    with f.at(SX + SW - 0.3, 3.0, 0.0, rz=PI / 2):                 # and down the right wall
        fit_blades(f, 0.0, 10.5, 0.0, DECK, 1)
    f.box(SX + 2.0, 3.2, DECK, SX + 7.0, 5.2, DECK + 2.6, MAT['brown_v'], 0.03)   # glass case by the window
    f.box(SX + 2.1, 3.3, DECK + 2.6, SX + 6.9, 5.1, DECK + 3.4, MAT['glass'], 0.0)
    sc = piece(f'{g}_People', 'Scale')
    for x, y, z, rz in ((X + 9.8, 25.4, FL, PI / 2), (X + 6.0, 22.0, FL, -0.6),
                        (X + 6.0, 6.0, FL, -0.4), (SX + 8.5, 21.0, DECK, PI), (SX + 7.0, 12.0, DECK, 0.3), (SX + 4.0, -3.6, DECK, -0.5)):
        figure(sc, x, y, z, rz)


# ---- the Noon Bell Chapel


def sheet_slope(b, p0, along, down, m=None, seam=3.0):
    """One roof slope of flat sheet tin (the chapel): the high edge runs from p0 to p0 + along, the slope drops by
    `down` to the eave; raised seams run down the slope every `seam` studs."""
    m = m or MAT['tin_sheet']
    p0, A, Dn = Vector(p0), Vector(along), Vector(down)
    L = A.length
    a = A.normalized()
    nrm = Dn.cross(A).normalized()
    if nrm.z < 0:
        nrm = -nrm
    mid = p0 + A / 2
    b.beam(mid + nrm * 0.06, mid + Dn + nrm * 0.06, L, 0.12, m, 0.0, up=tuple(nrm))
    t = seam / 2
    while t < L - 0.2:
        q = p0 + a * t + nrm * 0.16
        b.beam(q, q + Dn, 0.14, 0.1, m, 0.0, up=tuple(nrm))
        t += seam
    solid_beam(b, mid - Vector((0, 0, 0.15)), mid + Dn - Vector((0, 0, 0.15)), L, 0.25)


def lancet(b, x0, x1, zs, zsp, zap, mt):
    """A pointed (lancet) window for a rectangular hole x0..x1, zs..zap already cut in a wall (outside face y = 0,
    outside toward -y): dark trim fills the corners over the arch and bands it, side casings and a sill, a frame
    round the glass, and a mullion forking into two small arches (Y tracery), as in the user's chapel picture."""
    a = (x1 - x0) / 2
    xm = x0 + a
    h = zap - zsp
    R = (a * a + h * h) / (2 * a)   # each side is an arc about the far side's spring line
    cx = x0 + R

    def left(r, n=8):   # the left arc at radius r, from the spring up to the centre line
        te = math.acos(max(-1.0, min(1.0, (a - R) / r)))
        return [(cx + r * math.cos(PI + (te - PI) * k / n), zsp + r * math.sin(PI + (te - PI) * k / n)) for k in range(n + 1)]

    def mir(pts):
        return [(2 * xm - u, v) for u, v in pts]
    wb, fw = 0.5, 0.22
    sp = left(R) + [(x0, zap + 0.02)]
    band = left(R) + list(reversed(left(R + wb)))
    fr = left(R) + list(reversed(left(R - fw)))
    for q in (sp, mir(sp)):
        b.prism(q, 'xz', -0.04, 0.26, mt)
    for q in (band, mir(band)):
        b.prism(q, 'xz', -0.2, -0.02, mt)
    for q in (fr, mir(fr)):
        b.prism(q, 'xz', 0.04, 0.2, mt)
    for u0, u1 in ((x0 - wb, x0), (x1, x1 + wb)):
        b.box(u0, -0.2, zs, u1, 0.02, zsp, mt, 0.02)
    for u0, u1 in ((x0, x0 + fw), (x1 - fw, x1)):
        b.box(u0, 0.04, zs, u1, 0.2, zsp, mt, 0.0)
    b.box(x0 - wb - 0.2, -0.45, zs - 0.3, x1 + wb + 0.2, 0.05, zs, mt, 0.03, rot=(-0.06, 0, 0))
    b.box(x0, 0.04, zs, x1, 0.2, zs + 0.3, mt, 0.0)
    b.prism([(x0, zs), (x1, zs)] + mir(left(R)) + list(reversed(left(R)))[1:], 'xz', 0.1, 0.12, MAT['glass'])
    b.box(xm - 0.09, 0.05, zs + 0.3, xm + 0.09, 0.19, zsp + 0.05, mt, 0.0)   # mullion
    for la, lb in ((x0 + fw, xm - 0.09), (xm + 0.09, x1 - fw)):           # a small arch over each light
        a2, h2 = (lb - la) / 2, 0.5 * h
        R2 = (a2 * a2 + h2 * h2) / (2 * a2)
        te = math.acos(max(-1.0, min(1.0, (a2 - R2) / R2)))
        pts = [(la + R2 + R2 * math.cos(PI + (te - PI) * k / 6), zsp + R2 * math.sin(PI + (te - PI) * k / 6)) for k in range(7)]
        pts = pts + [(2 * (la + a2) - u, v) for u, v in reversed(pts[:-1])]
        for (u, v), (p_, q_) in zip(pts, pts[1:]):
            b.beam((u, 0.12, v), (p_, 0.12, q_), 0.14, 0.12, mt, 0.0, up=(0, 1, 0))
        zmid = zs + 0.3 + (zsp - zs - 0.3) * 0.5
        b.box(la, 0.07, zmid - 0.06, lb, 0.17, zmid + 0.06, mt, 0.0)


def chapel(X):
    """Noon Bell Chapel, after the user's reference picture (12-03): rough lap boards in peeling cream whitewash
    over a skirt of grey boards, the floor raised three steps, a gabled entry porch with a lamp each side of the
    door, pointed (lancet) windows in dark frames, wide taupe trim, rusty sheet-tin roofs with raised seams. The
    bell tower stands astride the ridge over the entrance: a boarded base, an open belfry with arched braces
    between four posts and the Noon Bell inside, a pyramid roof with a cross on top (the user asked for it), and a
    second cross on the front gable as in the picture. 28 x 44 (7 x 11 tiles), 56 to the top of the cross.
    Inside: the vestibule under a choir loft (the Noon Bell's table), the nave with pews either side of an 8-stud
    aisle, a raised platform with the pulpit and a reed organ, a stove. The way to the bell (a later boss is broken
    by ringing it at noon): a ladder up to the loft, a doorway into the tower, two ladders through hatches to the
    belfry. A notice board by the street with blank notices pinned on it."""
    g = 'Chapel'
    W, D, PITCH = 28.0, 44.0, 45
    FL = 2.6                       # the floor, three steps up from the street
    EAVE = FL + 14.0
    tp = math.tan(math.radians(PITCH))
    RIDGE = EAVE + tp * W / 2      # 30.6
    LF, LD = FL + 10.5, 16.0       # choir loft: floor and depth
    TX0, TX1, TY0, TY1 = 8.0, 20.0, 1.0, 13.0   # the tower (3 x 3 tiles), from the left front corner
    RR = 24.5                      # landing inside the tower
    TT = RIDGE + 5.0               # belfry floor (35.6)
    BT = TT + 8.5                  # top of the belfry posts (44.1)
    tx0, tx1, cx, cy = X + TX0, X + TX1, X + (TX0 + TX1) / 2, (TY0 + TY1) / 2
    trim, trim_h = MAT['chap_trim'], MAT['chap_trim_h']
    skirt = dict(wall=MAT['wood_v'], batten=MAT['wood_v'], trim=trim)
    gtop = gable_top(W, EAVE, PITCH)

    def lap(b, x0, x1, zb, top, holes, side=False):   # side: a wall running along y, its boards need the Y grain
        m = MAT['chap_y' if side else 'chap_h']
        if FLAT:
            wall(b, 'lap', x0, x1, zb, top, holes, dict(wall=m))
        else:
            wall_lap(b, x0, x1, zb, top, holes, m, row=1.05, run=(7.0, 14.0))
    sideways = lambda frame: len(frame) > 3 and abs(abs(frame[3]) - PI / 2) < 0.1
    short = lambda c, w=3.2: (c - w / 2, c + w / 2, FL + 3.2, FL + 7.4, FL + 9.4)   # x0, x1, sill, spring, apex
    tall = lambda c, w=3.6: (c - w / 2, c + w / 2, FL + 3.2, FL + 8.8, FL + 11.4)
    hole = lambda l: (l[0], l[1], l[2], l[4])

    def shell(name, frame, L, top, wins, doors=(), corners=True):
        """An outside wall in its own frame (outside face y = 0): the grey skirt, the water table, the boards,
        the lancets, corner boards (front and back walls only, so no two overlap)."""
        b = piece(f'{g}_{name}', g, 'wall')
        with b.at(*frame):
            wall(b, 'bb', 0.0, L, 0.0, FL - 0.3, [], skirt)
            sd_ = sideways(frame)
            b.box(-0.35, -0.3, FL - 0.55, L + 0.35, 0.05, FL - 0.15, MAT['chap_trim_y'] if sd_ else trim_h, 0.03)   # water table
            lap(b, 0.0, L, FL - 0.2, top, [hole(w) for w in wins] + list(doors), sd_)
            for w in wins:
                lancet(b, *w, trim)
            if corners:
                for e, sd in ((0.0, -1), (L, 1)):
                    corner(b, e, 0.0, topfn(top)(e), trim, sd)
        return b
    dh = (11.0, 17.0, FL, FL + 9.2)
    fr = shell('Front', (X, 0.0, 0.0), W, gtop, [short(4.0), short(24.0)], [dh])
    with fr.at(X, 0.0, 0.0):
        casing(fr, 'lap', dh, dict(trim=trim), sill=False)
        door_frame(fr, dh, trim)
        door_probe(fr, dh)
    shell('Rear', (X + W, D, 0.0, PI), W, gtop, [tall(7.0), tall(21.0)])
    sides = [short(8.0)] + [tall(c) for c in (22.0, 30.0, 38.0)]
    shell('SideL', (X, D, 0.0, -PI / 2), D, EAVE, [(D - l[1], D - l[0]) + l[2:] for l in sides], corners=False)
    shell('SideR', (X + W, 0.0, 0.0, PI / 2), D, EAVE, sides, corners=False)
    dl = piece(f'{g}_Door', g, 'door')   # one panelled door, as in the picture; opens inward for the game
    lx0, lx1, z0, z1 = X + 11.25, X + 16.75, FL + 0.05, FL + 8.95
    with dl.hinge(lx0, 0.45, PI / 2 if OPEN_DOORS else 0.0):
        dl.box(lx0, 0.25, z0, lx1, 0.45, z1, MAT['chap_door'], 0.03)
        xmd = (lx0 + lx1) / 2
        for px0, px1 in ((lx0 + 0.55, xmd - 0.3), (xmd + 0.3, lx1 - 0.55)):
            for pz0, pz1 in ((z0 + 0.8, z0 + 3.6), (z0 + 4.4, z1 - 0.7)):
                dl.box(px0, 0.17, pz0, px1, 0.25, pz1, MAT['chap_door'], 0.05)
        dl.lathe((lx1 - 0.6, 0.25, z0 + 4.0), [(0.0, -0.15), (0.14, -0.15), (0.14, 0.0), (0.0, 0.0)], MAT['iron'], 10, 'Y')
    # the entry porch: deck on its own skirt, three steps, two rough posts, a beam, its own gable and roof
    po = piece(f'{g}_Porch', g)
    PX0, PX1, PY = X + 8.0, X + 20.0, -7.0
    PE = FL + 10.2                  # top of the porch beam
    PR = PE + tp * 6.0              # porch ridge
    floor_planks(po, PX0, PX1, PY, 0.0, FL)
    for frame, L in (((PX0, PY, 0.0), PX1 - PX0), ((PX0, 0.0, 0.0, -PI / 2), -PY), ((PX1, PY, 0.0, PI / 2), -PY)):
        with po.at(*frame):
            wall(po, 'bb', 0.0, L, 0.0, FL - 0.3, [], skirt)
    po.box(PX0 - 0.2, PY - 0.25, FL - 0.55, PX1 + 0.2, PY + 0.1, FL - 0.1, trim_h, 0.03)   # rim board
    sx0, sx1 = PX0 + 1.2, PX1 - 1.2
    for k in range(1, 4):
        ya, yb, zt = PY - 1.2 * k, PY - 1.2 * (k - 1), FL - 0.65 * k
        po.box(sx0, ya, 0.0, sx1, yb, zt, MAT['deck'], 0.03)
        solid(po, sx0, ya, 0.0, sx1, yb, zt)
    for xx in (sx0 - 0.3, sx1 + 0.3):   # stringers
        po.beam((xx, PY + 0.1, FL - 0.2), (xx, PY - 3.7, -0.1), 0.3, 0.9, trim, 0.03)
    for xx in (PX0 + 0.45, PX1 - 0.45):
        post(po, xx, PY + 0.45, FL, PE - 0.8, trim, 0.8)
        solid(po, xx - 0.4, PY + 0.05, FL, xx + 0.4, PY + 0.85, PE - 0.8)
    po.box(PX0 - 0.1, PY - 0.05, PE - 0.8, PX1 + 0.1, PY + 0.75, PE, trim_h, 0.04)
    for xa in (PX0 + 0.05, PX1 - 0.85):
        po.box(xa, PY, PE - 0.8, xa + 0.8, 0.0, PE, trim, 0.04)
    with po.at(PX0, PY, 0.0):
        lap(po, 0.0, PX1 - PX0, PE - 0.1, lambda xl: PE + tp * (6.0 - abs(xl - 6.0)) - 0.05, [])
    pr_ = piece(f'{g}_PorchRoof', g)
    for sd in (-1, 1):
        xe = X + 14.0 + sd * 6.8
        sheet_slope(pr_, (X + 14.0, PY - 0.9, PR + 0.06), (0.0, 0.9 - PY, 0.0), (xe - X - 14.0, 0.0, -tp * 6.8))
        pr_.beam((xe, PY - 0.95, PE - 0.8 * tp - 0.35), (X + 14.0, PY - 0.95, PR - 0.35), 0.3, 1.0, trim_h)   # barge board
        pr_.beam((xe, PY - 0.9, PE - 0.8 * tp - 0.4), (xe, 0.0, PE - 0.8 * tp - 0.4), 0.2, 0.7, MAT['chap_trim_y'])   # fascia
    pr_.box(X + 13.65, PY - 0.9, PR - 0.05, X + 14.35, 0.0, PR + 0.3, MAT['tin_sheet'], 0.08)
    # the main roof, open round the tower
    r = piece(f'{g}_Roof', g)
    xr, ov = X + W / 2, 0.9
    ye0, ye1 = -ov, D + ov
    ze = EAVE - tp * ov
    for sd in (-1, 1):
        xe = xr + sd * (W / 2 + ov)
        for ya, yb in ((ye0, TY0), (TY1, ye1)):
            sheet_slope(r, (xr, ya, RIDGE + 0.06), (0.0, yb - ya, 0.0), (xe - xr, 0.0, -tp * (W / 2 + ov)))
        xt = tx0 if sd < 0 else tx1
        sheet_slope(r, (xt, TY0, EAVE + tp * TX0 + 0.06), (0.0, TY1 - TY0, 0.0), (xe - xt, 0.0, -tp * abs(xe - xt)))
        r.beam((xe, ye0, ze - 0.35), (xe, ye1, ze - 0.35), 0.22, 0.8, MAT['chap_trim_y'])   # fascia
        for yb_ in (ye0, ye1):                                                        # wide barge boards
            r.beam((xe, yb_, ze - 0.4), (xr, yb_, RIDGE - 0.4), 0.3, 1.2, trim_h)
    for ya, yb in ((ye0, TY0), (TY1, ye1)):
        r.box(xr - 0.4, ya, RIDGE - 0.05, xr + 0.4, yb, RIDGE + 0.3, MAT['tin_sheet'], 0.08)
    # the tower: a boarded shaft from the loft up through the roof, a doorway from the loft at the back
    tw = piece(f'{g}_Tower', g, 'wall')
    td = (TX1 - 16.5, TX1 - 11.5, LF, LF + 7.5)   # the doorway, in the back wall's frame
    for frame, holes in (((tx0, TY0, 0.0), []), ((tx1, TY1, 0.0, PI), [td]), ((tx0, TY1, 0.0, -PI / 2), []), ((tx1, TY0, 0.0, PI / 2), [])):
        with tw.at(*frame):
            lap(tw, 0.0, 12.0, LF, TT, holes, sideways(frame))
            for h_ in holes:
                door_frame(tw, h_, trim)
                door_probe(tw, h_)
            if len(frame) == 3 or frame[3] == PI:
                for e, sd in ((0.0, -1), (12.0, 1)):
                    corner(tw, e, LF, TT, trim, sd)
    for a_, b_, c_, d_ in ((tx0 - 0.35, TY0 - 0.35, tx1 + 0.35, TY0 + 0.05), (tx0 - 0.35, TY1 - 0.05, tx1 + 0.35, TY1 + 0.35),
                           (tx0 - 0.35, TY0 + 0.05, tx0 + 0.05, TY1 - 0.05), (tx1 - 0.05, TY0 + 0.05, tx1 + 0.35, TY1 - 0.05)):
        tw.box(a_, b_, TT - 0.5, c_, d_, TT + 0.2, trim_h, 0.03)   # cap round the base
    tf_ = piece(f'{g}_TowerFloors', g)
    floor_planks(tf_, tx0 + 0.3, tx1 - 0.3, TY0 + 0.3, TY1 - 0.3, RR, cut=(tx0 + 0.3, tx0 + 3.2, TY1 - 3.8, TY1 - 0.3))
    floor_planks(tf_, tx0 + 0.3, tx1 - 0.3, TY0 + 0.3, TY1 - 0.3, TT, cut=(tx1 - 3.2, tx1 - 0.3, TY1 - 3.8, TY1 - 0.3))
    tl = piece(f'{g}_TowerLadders', g)
    ladder(tl, tx0 + 0.6, TY1 - 3.4, TY1 - 0.8, LF, RR)
    ladder(tl, tx1 - 0.6, TY1 - 3.4, TY1 - 0.8, RR, TT)
    # the belfry: four posts, lintels, arched braces between the posts, a frieze; open sides as in the picture
    bf = piece(f'{g}_Belfry', g)
    for px, py in ((tx0, TY0), (tx1, TY0), (tx0, TY1), (tx1, TY1)):
        qx, qy = px + (0.5 if px == tx0 else -0.5), py + (0.5 if py == TY0 else -0.5)
        bf.box(qx - 0.5, qy - 0.5, TT + 0.2, qx + 0.5, qy + 0.5, BT, trim, 0.06)
    for a_, b_, c_, d_ in ((tx0, TY0, tx1, TY0 + 0.8), (tx0, TY1 - 0.8, tx1, TY1), (tx0, TY0, tx0 + 0.8, TY1), (tx1 - 0.8, TY0, tx1, TY1)):
        bf.box(a_, b_, BT - 1.1, c_, d_, BT, trim_h, 0.03)
    bf.box(tx0 - 0.25, TY0 - 0.25, BT, tx1 + 0.25, TY1 + 0.25, BT + 0.6, trim_h, 0.04)
    zA, zT = BT - 4.6, BT - 1.1

    def arch(P, u0, u1):   # quarter ellipses from each post up to the middle of the lintel, P(u, z) -> point
        um = (u0 + u1) / 2
        for sgn in (-1, 1):
            pts = [(um + sgn * (um - u0) * math.cos(t * PI / 16), zA + (zT - zA) * math.sin(t * PI / 16)) for t in range(9)]
            for (u, z), (u2, z2) in zip(pts, pts[1:]):
                bf.beam(P(u, z)[:3], P(u2, z2)[:3], 0.4, 0.5, trim, 0.02, up=P(u, z)[3])
        q = P(um, zT)
        bf.box(q[0] - 0.25, q[1] - 0.25, zT - 0.7, q[0] + 0.25, q[1] + 0.25, zT, trim, 0.03)   # the little drop
    arch(lambda u, z: (u, TY0 + 0.4, z, (0, 1, 0)), tx0 + 1.0, tx1 - 1.0)
    arch(lambda u, z: (u, TY1 - 0.4, z, (0, 1, 0)), tx0 + 1.0, tx1 - 1.0)
    arch(lambda u, z: (tx0 + 0.4, u, z, (1, 0, 0)), TY0 + 1.0, TY1 - 1.0)
    arch(lambda u, z: (tx1 - 0.4, u, z, (1, 0, 0)), TY0 + 1.0, TY1 - 1.0)
    # its pyramid roof of sheet tin, seams and hip caps, a soffit and fascia under the eaves
    br = piece(f'{g}_BelfryRoof', g)
    o, zr0, apex = 1.8, BT + 0.6, BT + 7.2
    pyramid(br, tx0 - o, TY0 - o, tx1 + o, TY1 + o, zr0, (cx, cy, apex), MAT['tin_sheet'])
    br.box(tx0 - o, TY0 - o, zr0 - 0.14, tx1 + o, TY1 + o, zr0 - 0.02, MAT['brown_h'], 0.0)
    cs = [(tx0 - o, TY0 - o), (tx1 + o, TY0 - o), (tx1 + o, TY1 + o), (tx0 - o, TY1 + o)]
    top_ = Vector((cx, cy, apex))
    for (ax, ay), (bx_, by_) in zip(cs, cs[1:] + cs[:1]):
        br.beam((ax, ay, zr0 + 0.08), (cx, cy, apex + 0.05), 0.32, 0.2, MAT['tin_sheet'], 0.0)
        for k in (1, 2, 3):
            f_ = k / 4
            e_ = Vector((ax + (bx_ - ax) * f_, ay + (by_ - ay) * f_, zr0))
            q = e_ + (top_ - e_) * 0.86
            br.beam(tuple(e_ + Vector((0, 0, 0.1))), tuple(q + Vector((0, 0, 0.1))), 0.12, 0.1, MAT['tin_sheet'], 0.0)
        a_, c_ = sorted((ax, bx_))
        b_, d_ = sorted((ay, by_))
        br.box(a_ - 0.12, b_ - 0.12, zr0 - 0.6, max(c_, a_ + 0.12) + 0.12, max(d_, b_ + 0.12) + 0.12, zr0 - 0.12, trim_h, 0.02)
    # the crosses: on the tower roof (the user asked for it) and on the front gable (as in the picture)
    cr = piece(f'{g}_Cross', g)
    for x_, y_, z_, hgt, arm, t_ in ((cx, cy, apex - 0.6, 6.2, 3.4, 0.55), (xr, -1.05, RIDGE - 0.2, 4.6, 2.6, 0.45)):
        cr.box(x_ - t_ / 2, y_ - t_ / 2, z_, x_ + t_ / 2, y_ + t_ / 2, z_ + hgt, trim, 0.04)
        za_ = z_ + hgt * 0.68
        cr.box(x_ - arm / 2, y_ - t_ / 2, za_ - t_ / 2, x_ + arm / 2, y_ + t_ / 2, za_ + t_ / 2, trim, 0.04)
    # the Noon Bell, hung from a beam across the belfry, its wheel and rope
    bl = piece(f'{g}_Bell', g)
    za = BT - 2.4   # the bell's axle
    bl.box(tx0 + 0.6, cy - 0.35, BT - 1.7, tx1 - 0.6, cy + 0.35, BT - 1.1, trim_h, 0.04)
    for xx in (cx - 1.1, cx + 1.1):
        bl.box(xx - 0.12, cy - 0.12, za, xx + 0.12, cy + 0.12, BT - 1.7, MAT['iron'], 0.0)
    disc(bl, (cx - 1.4, cy, za), 0.16, 2.8, MAT['iron'], 8, 'X')
    bl.box(cx - 1.1, cy - 0.5, za - 0.5, cx + 1.1, cy + 0.5, za + 0.4, MAT['brown_h'], 0.04)
    zl = za - 0.5 - 3.6
    bl.lathe((cx, cy, zl), [(0.0, 0.0), (2.1, 0.0), (2.16, 0.28), (1.9, 0.62), (1.52, 1.55), (1.34, 2.55), (1.3, 3.1),
                            (1.02, 3.45), (0.0, 3.6)], MAT['bronze'], 28)
    bl.lathe((cx, cy, zl + 0.15), [(0.0, 0.0), (0.35, 0.08), (0.45, 0.45), (0.35, 0.82), (0.0, 0.9)], MAT['iron'], 10)   # clapper
    wx = cx + 1.75
    ring(bl, (wx, cy, za), 1.5, 1.72, 0.22, MAT['brown_h'], 24, 'X')
    for k in range(4):
        an = PI / 4 + k * PI / 2
        bl.beam((wx + 0.11, cy, za), (wx + 0.11, cy + 1.55 * math.cos(an), za + 1.55 * math.sin(an)), 0.18, 0.18, MAT['brown_h'], 0.0)
    bl.box(wx + 0.04, cy + 1.62, TT + 1.0, wx + 0.18, cy + 1.76, za, MAT['rope'], 0.0)
    # floors, the choir loft over the vestibule, its ladder from the nave
    floor_planks(piece(f'{g}_Floor', g), X + 0.25, X + W - 0.25, 0.25, D - 0.25, FL)
    lo = piece(f'{g}_Loft', g)
    floor_planks(lo, X + 0.25, X + W - 0.25, 0.25, LD, LF)
    lo.box(X + 0.25, LD - 0.45, LF - 1.0, X + W - 0.25, LD, LF - 0.35, trim_h, 0.03)   # edge beam
    for xx in (X + 9.6, X + 18.4):
        post(lo, xx, LD - 0.35, FL, LF - 1.0, trim, 0.7)
    for a_, c_ in ((X + 0.3, X + 2.6), (X + 6.0, X + W - 0.3)):   # a knee wall along the edge, open where the ladder comes up
        lo.box(a_, LD - 0.25, LF, c_, LD, LF + 3.0, MAT['chap_y'], 0.02)
        lo.box(a_, LD - 0.4, LF + 3.0, c_, LD + 0.1, LF + 3.25, trim_h, 0.02)
    ld = piece(f'{g}_Ladder', g)
    with ld.at(X + 8.4, LD + 0.35, 0.0, rz=PI / 2):
        ladder(ld, 0.0, 2.8, 5.6, FL, LF)
    # the chancel, a plain cross on the back wall
    ch = piece(f'{g}_Chancel', g)
    zc = FL + 1.4
    ch.box(X + 0.3, 34.4, FL, X + W - 0.3, D - 0.3, zc, MAT['deck'], 0.03)
    solid(ch, X + 0.3, 34.4, FL, X + W - 0.3, D - 0.3, zc)
    ch.box(X + 9.0, 33.2, FL, X + 19.0, 34.4, FL + 0.7, MAT['deck'], 0.03)
    solid(ch, X + 9.0, 33.2, FL, X + 19.0, 34.4, FL + 0.7)
    ch.box(X + 13.7, D - 0.62, zc + 3.2, X + 14.3, D - 0.32, zc + 9.2, MAT['brown_v'], 0.02)
    ch.box(X + 12.2, D - 0.62, zc + 6.8, X + 15.8, D - 0.32, zc + 7.4, MAT['brown_h'], 0.02)
    # the notice board by the street: blank notices pinned on it (no lettering)
    nb = piece(f'{g}_Board', g)
    for xx in (X + 0.7, X + 6.7):
        nb.box(xx - 0.2, -9.42, 0.0, xx + 0.2, -9.02, 6.9, MAT['brown_v'], 0.03)
    sign_board(nb, X + 0.2, X + 7.2, 3.4, 6.6, None, 'ROCKEB.TTF', MAT['brown_h'], MAT['ink'], trim_h, y=-9.62)
    for u0, z0_, w_, h_, rt in ((0.6, 4.5, 1.5, 1.8, 0.05), (2.5, 3.8, 1.3, 1.5, -0.06), (4.4, 4.3, 1.6, 1.9, 0.03), (2.7, 5.5, 1.2, 0.85, 0.0)):
        nb.box(X + 0.2 + u0, -9.7, z0_, X + 0.2 + u0 + w_, -9.64, z0_ + h_, MAT['cream'], 0.0, rot=(0, rt, 0))
    # lamps either side of the door
    pr = piece(f'{g}_Props', 'Props')
    for xx in (X + 9.6, X + 18.4):
        lantern(pr, xx, -0.95, FL + 6.4)
    grid(g, 'Vestibule', X, 0.0, FL, W, LD, LF - 1.0)
    grid(g, 'Nave', X, LD, FL, W, D - LD, EAVE)
    grid(g, 'Loft', X, 0.0, LF, W, LD, EAVE, tiles_over(X, 0.0, tx0, tx1, TY0, TY1))
    grid(g, 'Belfry', tx0, TY0, TT, TX1 - TX0, TY1 - TY0, BT)
    f = piece(f'{g}_Fit', 'Scale')
    for y in (19.3, 23.0, 26.7, 30.4):
        fit_pew(f, X + 1.0, X + 9.8, y, FL, 1)
        fit_pew(f, X + 18.2, X + 27.0, y, FL, 1)
    f.prism([(X + 12.4, zc), (X + 15.6, zc), (X + 15.6, zc + 4.0), (X + 12.4, zc + 4.4)], 'xz', 37.0, 38.8, MAT['brown_v'])   # pulpit
    fit_cabinet(f, X + 2.0, 40.6, X + 6.4, 43.2, zc, 4.2)   # reed organ
    fit_chair(f, X + 4.2, 39.2, zc, PI)
    fit_stove(f, X + 25.0, 20.5, FL, EAVE + 2.6)
    fit_table(f, X + 21.8, 3.0, X + 26.0, 7.4, FL)   # the Noon Bell's table in the vestibule
    for k in range(4):
        f.box(X + 22.4 + k * 0.7, 4.0, FL + 3.0, X + 22.9 + k * 0.7, 4.5, FL + 3.6, MAT['brass'], 0.0)
    sc = piece(f'{g}_People', 'Scale')
    for x, y, z, rz in ((X + 14.0, 39.6, zc, PI), (X + 14.0, 25.0, FL, 0.2), (X + 5.0, 21.0, FL, 0.0), (X + 22.0, 28.5, FL, 0.0),
                        (X + 24.0, 8.6, FL, PI), (X + 12.0, -3.6, FL, 0.3), (X + 3.6, -5.0, 0.0, -0.4)):
        figure(sc, x, y, z, rz)
    figure(piece(f'{g}_PeopleLoft', 'Scale'), X + 15.0, 14.6, LF, 0.0)
    figure(piece(f'{g}_PeopleBelfry', 'Scale'), cx - 3.2, cy + 3.0, TT, 0.6)   # someone up at the bell


# ---- the railway: track, depot, relay halt, telegraph line


def track(b, x0, x1, y):
    """Straight track along x: a ballast bank, ties every 2.8, two rails GAUGE apart (rail top at ZR)."""
    b.prism([(y - 8.0, -0.3), (y + 8.0, -0.3), (y + 6.2, 0.55), (y - 6.2, 0.55)], 'yz', x0, x1, MAT['ballast'])
    x = x0 + 1.0
    while x < x1 - 0.6:
        b.box(x - 0.55, y - 5.4, 0.5, x + 0.55, y + 5.4, 1.22, MAT['brown_y'], 0.04, rot=(0, 0, rng.gauss(0, 0.012)))
        x += 2.8
    for s in (-1, 1):
        yc = y + s * GAUGE / 2
        b.box(x0, yc - 0.38, 1.22, x1, yc + 0.38, 1.36, MAT['iron'], 0.0)       # foot
        b.box(x0, yc - 0.09, 1.36, x1, yc + 0.09, 1.6, MAT['iron'], 0.0)        # web
        b.box(x0, yc - 0.24, 1.6, x1, yc + 0.24, ZR - 0.05, MAT['iron'], 0.0)   # head
        b.box(x0, yc - 0.2, ZR - 0.05, x1, yc + 0.2, ZR, MAT['rail_top'], 0.0)  # the bright running face


def telegraph_pole(b, x, y):
    b.lathe((x, y, 0.0), [(0.0, 0.0), (0.42, 0.0), (0.3, 23.2), (0.0, 23.3)], MAT['brown_v'], 10)
    b.box(x - 0.25, y - 3.3, 21.4, x + 0.25, y + 3.3, 21.9, MAT['brown_h'], 0.03)
    for dy in (-2.6, 2.6):
        b.lathe((x, y + dy, 21.9), [(0.0, 0.0), (0.16, 0.0), (0.22, 0.25), (0.14, 0.5), (0.0, 0.55)], MAT['glass'], 8)


def railway(x0, x1, y):
    """The line: track, and a telegraph line on poles every 50 studs along the far side with two wires."""
    track(piece('Track_Main', 'Track'), x0, x1, y)
    tp = piece('Track_Poles', 'Track')
    yp = y - 17.0
    xs = list(range(int(x0) + 10, int(x1), 50))
    for x in xs:
        telegraph_pole(tp, x, yp)
    for a, c in zip(xs, xs[1:]):
        for dy in (-2.6, 2.6):
            tp.beam((a, yp + dy, 22.3), (c, yp + dy, 22.3), 0.07, 0.07, MAT['iron'], 0.0)


def track_segment(x0, y):
    """Export: one SEG length of the line, with one telegraph pole and its wires on to the next pole (toward -x). The
    game lays copies end to end and drops the wires of the copy at the end of the line (they are their own mesh).
    Collision: the ballast bank, the ties and the rails as boxes (the mesh itself does not collide)."""
    b = piece('Track_Main', 'Track', 'none')
    track(b, x0, x0 + SEG, y)
    solid(b, x0, y - 7.0, -0.3, x0 + SEG, y + 7.0, 0.5)
    solid(b, x0, y - 5.4, 0.5, x0 + SEG, y + 5.4, 1.22)
    for sgn in (-1, 1):
        yc = y + sgn * GAUGE / 2
        solid(b, x0, yc - 0.38, 1.22, x0 + SEG, yc + 0.38, ZR)
    tp = piece('Track_Poles', 'Track', 'none')
    yp, xp = y - 17.0, x0 + 10.0
    telegraph_pole(tp, xp, yp)
    solid(tp, xp - 0.42, yp - 0.42, 0.0, xp + 0.42, yp + 0.42, 21.4)
    tw = piece('Track_Wires', 'Track', 'solo')
    for dy in (-2.6, 2.6):
        tw.beam((xp, yp + dy, 22.3), (xp - SEG, yp + dy, 22.3), 0.07, 0.07, MAT['iron'], 0.0)


def water_tower(b, x, y, ztank=15.0, r=6.5, h=9.0):
    """Railway water tank on a timber trestle: four splayed legs, X-bracing, a stave tank with iron hoops under a
    tin cone, the spout swung up toward the track (it drops over a tender's hatch)."""
    lx = r - 1.6
    leg = lambda sx, sy, z: (x + sx * (lx + 0.9 * (1 - z / ztank)), y + sy * (lx + 0.9 * (1 - z / ztank)), z)
    for sx in (-1, 1):
        for sy in (-1, 1):
            b.beam(leg(sx, sy, 0.0), leg(sx, sy, ztank), 1.0, 1.0, MAT['brown_v'], 0.06)
            solid(b, leg(sx, sy, 0)[0] - 0.6, leg(sx, sy, 0)[1] - 0.6, 0.0, leg(sx, sy, 0)[0] + 0.6, leg(sx, sy, 0)[1] + 0.6, ztank)
    faces = [((-1, -1), (1, -1)), ((1, -1), (1, 1)), ((1, 1), (-1, 1)), ((-1, 1), (-1, -1))]
    for A, Bq in faces:
        for z0, z1 in ((0.6, 7.6), (7.6, ztank - 0.6)):
            b.beam(leg(*A, z0), leg(*Bq, z1), 0.3, 0.45, MAT['brown_h'], 0.02)
            b.beam(leg(*Bq, z0), leg(*A, z1), 0.3, 0.45, MAT['brown_h'], 0.02)
        b.beam(leg(*A, 7.6), leg(*Bq, 7.6), 0.4, 0.5, MAT['brown_h'], 0.02)
    b.box(x - r - 0.4, y - r - 0.4, ztank - 0.7, x + r + 0.4, y + r + 0.4, ztank, MAT['brown_h'], 0.05)
    b.lathe((x, y, ztank), [(0.0, 0.0), (r, 0.0), (r, h), (0.0, h)], MAT['brown_v'], 32)
    for zz in (0.9, 3.2, 5.5, 7.8):
        b.lathe((x, y, ztank + zz), [(0.0, 0.0), (r + 0.06, 0.0), (r + 0.06, 0.25), (0.0, 0.25)], MAT['iron'], 32)
    b.lathe((x, y, ztank + h), [(0.0, 0.0), (r + 0.6, 0.0), (r + 0.6, 0.25), (0.35, 3.3), (0.0, 3.45)], MAT['tin'], 32)
    a = math.radians(48)
    p = Vector((x, y - r + 0.3, ztank + 1.6))
    q = p + Vector((0.0, -9.0 * math.cos(a), 9.0 * math.sin(a)))
    b.beam(p, q, 1.2, 1.2, MAT['tin'], 0.1)
    b.box(x - 0.05, q.y - 0.05, q.z, x + 0.05, q.y + 0.05, ztank + h + 0.5, MAT['iron'], 0.0)   # the chain


def baggage_cart(b, x, y, z=DECK, rz=0.0):
    """A four-wheel baggage cart with a trunk and a crate on it."""
    with b.at(x, y, z, rz=rz):
        b.box(-3.0, -1.4, 1.4, 3.0, 1.4, 1.7, MAT['brown_h'], 0.04)
        b.box(-3.0, -1.4, 1.7, -2.8, 1.4, 2.6, MAT['brown_h'], 0.03)
        for sx in (-2.0, 2.0):
            for sy in (-1, 1):
                disc(b, (sx, sy * 1.5 - 0.1, 0.75), 0.75, 0.2, MAT['iron'], 12)
        b.beam((3.0, 0.0, 1.55), (5.6, 0.0, 3.3), 0.25, 0.25, MAT['brown_h'], 0.02)
        b.box(-2.4, -1.1, 1.7, 0.2, 1.1, 3.4, MAT['leather'], 0.08)
        b.box(0.6, -1.0, 1.7, 2.6, 1.0, 3.0, MAT['brown_h'], 0.05)
        solid(b, -3.0, -1.5, 0.0, 3.0, 1.5, 3.4)


def platform(b, x0, x1, depth):
    """A station platform: the boardwalk deck at DECK from the back edge (y 0) out to -depth, a ramp at each end."""
    boardwalk(b, x0, x1, depth)
    for xa, xb, xz in ((x0 - 3.0, x0, x0), (x1, x1 + 3.0, x1)):
        b.prism([(xa, 0.0), (xb, 0.0), (xz, DECK)], 'xz', -depth, 0.0, MAT['deck'])
        solid_beam(b, (xa if xz == x0 else xb, -depth / 2, -0.1), (xz, -depth / 2, DECK - 0.1), depth, 0.2)


def post_sign(b, x0, x1, y, z0, z1, text):
    """A name board on two posts facing the track (-y), for riders looking out of the train."""
    for xx in (x0 + 0.5, x1 - 0.5):
        b.box(xx - 0.22, y + 0.25, DECK - 0.2, xx + 0.22, y + 0.7, z1 + 0.5, MAT['brown_v'], 0.03)
        solid(b, xx - 0.22, y + 0.25, DECK - 0.2, xx + 0.22, y + 0.7, z1 + 0.5)
    sign_board(b, x0, x1, z0, z1, text, 'ROCKEB.TTF', MAT['cream'], MAT['ink'], MAT['brown_h'], y=y, letter=0.62)


def depot(X, name='DUSTWATER'):
    """Dustwater's railway station, the hero landmark where players arrive: one long story of grey board-and-batten
    under a tin roof with deep eaves on knee braces, sheltering the platform 7 studs out. The waiting room with its
    benches and the ticket window (tickets and fast travel), the agent's office with the telegraph bay looking up
    and down the line (the daily-jobs window), the express room with its big sliding door. A long plank platform,
    name boards on both gables and on posts by the track, a train-order board over the bay, a water tower past the
    platform's end. 64 x 24 (16 x 6 tiles), 21 tall; the track centre runs 19.5 out from the front wall."""
    g = 'Depot'
    W, D, EAVE, PITCH = 64.0, 24.0, STORY, 30
    mats = dict(wall=MAT['wood_v'], batten=MAT['wood_v'], trim=MAT['brown_v'], door=MAT['brown_v'])
    tp = math.tan(math.radians(PITCH))
    RIDGE = EAVE + tp * D / 2
    roofz = lambda y: RIDGE - tp * abs(y - D / 2)
    # the platform side: waiting room by modules, the office round the bay, the express room
    mods = [('plain', 4, None, False), ('window', 8, None, False), ('door', 8, 'glazed', False), ('window', 8, None, False)]
    facade(g, g, X, 'bb', mats, [(0.0, mods)], [], lambda zb: DECK)
    bx0, bx1, BY = X + 29.6, X + 38.4, 3.5
    of = piece(f'{g}_Office', g, 'wall')
    wall(of, 'bb', X + 28.0, X + 40.0, 0.0, EAVE, [(bx0, bx1, DECK, 11.0)], mats)
    bay = piece(f'{g}_Bay', g, 'wall')
    with bay.at(0.0, -BY, 0.0):
        hs = [(bx0 + 0.7, bx0 + 4.1, 3.6, 9.6), (bx1 - 4.1, bx1 - 0.7, 3.6, 9.6)]
        wall(bay, 'bb', bx0, bx1, 0.0, 11.0, hs, mats)
        for hh in hs:
            casing(bay, 'bb', hh, mats)
            window_solid(bay, 'bb', hh)
            window_sash(bay, hh, mats['trim'], (2, 2))
        for e, s in ((bx0, -1), (bx1, 1)):
            corner(bay, e, 0.0, 11.0, mats['trim'], s)
    for ox, oy, rz in ((bx0, 0.0, -PI / 2), (bx1, -BY, PI / 2)):
        with bay.at(ox, oy, 0.0, rz=rz):
            hh = (0.6, 2.9, 3.6, 9.6)
            wall(bay, 'bb', 0.0, BY, 0.0, 11.0, [hh], mats)
            casing(bay, 'bb', hh, mats)
            window_solid(bay, 'bb', hh)
            window_sash(bay, hh, mats['trim'], (1, 2))
    bay.box(bx0 - 0.4, -BY - 0.4, 11.0, bx1 + 0.4, 0.0, 11.35, MAT['brown_h'], 0.03)
    ex = piece(f'{g}_Express', g, 'wall')
    fd = (X + 48.0, X + 56.0, DECK, DECK + 10.0)
    ew = (X + 42.2, X + 45.8, 4.2, 10.2)
    wall(ex, 'bb', X + 40.0, X + W, 0.0, EAVE, [fd, ew], mats)
    casing(ex, 'bb', fd, mats, sill=False)
    door_frame(ex, fd, mats['trim'])
    door_probe(ex, fd)
    casing(ex, 'bb', ew, mats)
    window_solid(ex, 'bb', ew)
    window_sash(ex, ew, mats['trim'], (2, 2))
    sl = piece(f'{g}_ExpressDoor', g, 'door')   # slid back along its track
    plank_leaf(sl, X + 56.1, X + 64.1, DECK + 0.1, DECK + 10.2, -0.75, MAT['brown_v'], MAT['brown_h'])
    sl.box(X + 47.0, -1.25, DECK + 10.4, X + 64.6, -0.9, DECK + 10.8, MAT['iron'], 0.02)
    t = piece(f'{g}_Trim', g)
    for x in (X, X + W):
        corner(t, x, 0.0, EAVE, MAT['brown_v'], -1 if x == X else 1)
    # gable ends, the road side, inside walls
    gw = [(10.2, 13.8, 4.2, 10.2)]
    side_wall(g, g, 'bb', mats, X, W, D, 0.0, gable_top(D, EAVE, PITCH), gw, right=gw)
    rear_wall(g, g, 'bb', mats, X, W, D, 0.0, EAVE, [(a, a + 3.6, 4.2, 10.2) for a in (3.0, 20.0, 31.0, 44.0, 57.0)], doors=[(10.0, 16.0)])
    inner_wall_y(f'{g}_WallTicket', g, X + 28.0, 0.3, D - 0.3, 0.0, EAVE, mats,
                 [(6.0, 10.0, DECK + 3.4, DECK + 7.0), (16.0, 22.0, DECK, DECK + 9.0)])
    inner_wall_y(f'{g}_WallExpress', g, X + 40.0, 0.3, D - 0.3, 0.0, EAVE, mats, [(15.0, 21.0, DECK, DECK + 9.0)])
    tw = piece(f'{g}_TicketWindow', g)
    tw.box(X + 26.8, 5.8, DECK + 3.2, X + 29.6, 10.2, DECK + 3.45, MAT['brown_h'], 0.03)   # the counter through the window
    with tw.at(X + 28.0, D - 0.3, 0.0, rz=-PI / 2):
        bars(tw, (D - 0.3 - 10.0, D - 0.3 - 6.0, DECK + 4.0, DECK + 7.0), 0.1, 0.55)
    floor_planks(piece(f'{g}_Floor', g), X + 0.25, X + W - 0.25, 0.25, D - 0.25, DECK)
    # the roof: deep eaves on the platform side, braces under them, exposed rafter tails
    r = piece(f'{g}_Roof', g)
    xa, xb = X - 2.0, X + W + 2.0
    FY, BYK = -7.0, D + 3.0   # how far the eaves reach
    tin_slope(r, (xa, D / 2, RIDGE), (xb - xa, 0.0, 0.0), (0.0, FY - D / 2, -tp * (D / 2 - FY)))
    tin_slope(r, (xa, D / 2, RIDGE), (xb - xa, 0.0, 0.0), (0.0, BYK - D / 2, -tp * (BYK - D / 2)))
    r.box(xa, D / 2 - 0.45, RIDGE - 0.1, xb, D / 2 + 0.45, RIDGE + 0.32, MAT['tin'], 0.1)
    for ye in (FY, BYK):
        r.beam((xa, ye, roofz(ye) - 0.35), (xb, ye, roofz(ye) - 0.35), 0.18, 0.7, MAT['brown_h'])   # fascia
    for xe in (xa, xb):   # barge boards
        for ye in (FY, BYK):
            r.beam((xe, D / 2, RIDGE - 0.25), (xe, ye, roofz(ye) - 0.25), 0.22, 0.8, MAT['brown_h'])
    x = X + 0.2
    while x < X + W:
        r.beam((x, 0.0, roofz(0.0) - 0.3), (x, FY + 0.2, roofz(FY + 0.2) - 0.3), 0.28, 0.5, MAT['brown_y'])
        x += 2.6
    for x in [X + 0.4] + [X + 8.0 * k for k in range(1, 8)] + [X + W - 0.4]:
        if bx0 - 0.5 < x < bx1 + 0.5:
            continue
        r.beam((x, -0.2, 8.6), (x, -4.8, roofz(-4.8) - 0.55), 0.32, 0.4, MAT['brown_h'], up=(1, 0, 0))   # knee brace
    # name boards on both gables (the letters face out of the ends)
    for gx, rz in ((X, -PI / 2), (X + W, PI / 2)):
        nb = piece(f'{g}_SignGable{"L" if rz < 0 else "R"}', g)
        with nb.at(gx, D / 2, 0.0, rz=rz):
            sign_board(nb, -5.5, 5.5, 14.8, 17.2, None, 'ROCKEB.TTF', MAT['cream'], MAT['ink'], MAT['brown_h'])
        out = Vector((math.cos(rz - PI / 2), math.sin(rz - PI / 2), 0.0))   # -y turned by rz
        letters(f'{nb.name}_Text', name, Vector((gx, D / 2, 16.0)) + out * 0.42, 1.5, 9.6, MAT['ink'], rz)
    # the platform, its signs, the train-order board, the water tower
    pl = piece(f'{g}_Platform', g)
    platform(pl, X - 16.0, X + W + 24.0, 13.0)
    ps = piece(f'{g}_SignPosts', g)
    post_sign(ps, X - 10.0, X + 2.0, -10.6, 5.0, 7.2, name)   # back from the edge: the cars overhang it
    post_sign(ps, X + W + 6.0, X + W + 18.0, -10.6, 5.0, 7.2, name)
    to = piece(f'{g}_OrderBoard', g)
    mx = (bx0 + bx1) / 2
    to.lathe((mx, -BY - 0.25, 11.35), [(0.0, 0.0), (0.24, 0.0), (0.2, 11.5), (0.0, 11.6)], MAT['iron'], 10)
    for s in (-1, 1):
        a, c = sorted((mx + s * 0.35, mx + s * 4.2))
        to.box(a, -BY - 0.45, 21.6, c, -BY - 0.3, 22.6, MAT['red_ink'], 0.02)
    wt = piece(f'{g}_WaterTower', g)
    water_tower(wt, X + W + 56.0, -4.0)
    pr = piece(f'{g}_Props', 'Props')
    bench(pr, X + 1.0, -1.6, 6.0)
    bench(pr, X + 20.5, -1.6, 6.0)
    bench(pr, X + 58.0, -1.6, 5.0)
    baggage_cart(pr, X + 52.0, -6.5, DECK, 0.1)
    for x0, y0 in ((X - 6.0, -4.0), (X - 3.4, -3.6)):
        crate(pr, x0, y0, DECK)
    for x in (X + 12.0, X + 45.0):
        lantern(pr, x, -0.3, 10.0)
    f = piece(f'{g}_Fit', 'Scale')
    for x0, x1 in ((X + 3.0, X + 12.0), (X + 16.0, X + 25.0)):   # back-to-back benches in the waiting room
        fit_pew(f, x0, x1, 12.0, DECK, -1)
        fit_pew(f, x0, x1, 12.3, DECK, 1)
    fit_stove(f, X + 8.2, 20.5, DECK, EAVE)
    fit_counter(f, X + 28.4, 4.0, X + 30.8, 12.0, DECK)              # ticket counter
    fit_table(f, bx0 + 0.6, -3.0, bx1 - 0.6, -1.0, DECK)              # the telegraph table in the bay
    f.box(X + 33.4, -2.4, DECK + 3.0, X + 34.6, -1.6, DECK + 3.5, MAT['brass'], 0.02)
    fit_chair(f, X + 34.0, 0.6, DECK)
    fit_shelves(f, X + 30.0, D - 2.8, X + 38.0, D - 0.4, DECK, 8.0, 4)   # pigeonholes
    for x0, y0 in ((X + 42.0, 18.0), (X + 44.6, 18.4), (X + 58.0, 16.0), (X + 58.0, 19.0), (X + 43.0, 3.0)):
        crate(f, x0, y0, DECK)
    sc = piece(f'{g}_People', 'Scale')
    for x, y, rz in ((X + 6.0, -6.0, 0.6), (X + 9.5, -9.5, 2.6), (X + 24.0, -5.0, -0.4), (X + 34.0, -1.6, PI), (X + 52.0, -9.8, 0.0),
                     (X + 8.0, 9.6, 0.0), (X + 20.0, 15.0, PI), (X + 26.0, 8.0, -PI / 2), (X + 50.0, 10.0, 0.4)):
        figure(sc, x, y, DECK, rz)


def halt(X, name='RELAY'):
    """A relay halt for the stations out on the line (Relay, Boot Hill and the rest): the depot's plank platform,
    48 long, a three-sided board shelter open toward the track with a bench and the name along its roof, and a name
    board on posts at the platform edge."""
    g = 'Halt'
    PL, PD = 48.0, 13.0
    mats = dict(wall=MAT['wood_v'], batten=MAT['wood_v'], trim=MAT['brown_v'])
    pl = piece(f'{g}_Platform', g)
    platform(pl, X, X + PL, PD)
    x0, x1, yf = X + 16.0, X + 32.0, -8.0
    zl, zh = 9.1, 10.7   # wall tops at the back and at the front, the roof 0.1 over them
    sh = piece(f'{g}_Shelter', g, 'wall')
    with sh.at(x1, 0.0, 0.0, rz=PI):   # back wall, its outside facing away from the track
        wall(sh, 'bb', 0.0, x1 - x0, DECK - 0.2, zl, [], mats)
    for ox, oy, rz, tf in ((x0, 0.0, -PI / 2, lambda xl: zl + (zh - zl) * xl / -yf), (x1, yf, PI / 2, lambda xl: zh - (zh - zl) * xl / -yf)):
        with sh.at(ox, oy, 0.0, rz=rz):
            wall(sh, 'bb', 0.0, -yf, DECK - 0.2, tf, [(2.6, 5.4, 4.6, 8.0)], mats)
            corner(sh, 0.0 if rz > 0 else -yf, DECK - 0.2, zh - 0.1, mats['trim'], -1 if rz > 0 else 1)
    for px in (x0 + 0.4, x1 - 0.4):
        post(sh, px, yf + 0.4, DECK, zh - 0.9, MAT['brown_v'], 0.6)
        solid(sh, px - 0.3, yf + 0.1, DECK, px + 0.3, yf + 0.7, zh - 0.9)
    sh.box(x0, yf, zh - 0.9, x1, yf + 0.8, zh - 0.1, MAT['brown_h'], 0.04)   # front beam
    r = piece(f'{g}_Roof', g)
    tin_slope(r, (x0 - 0.6, yf - 1.0, zh + 0.3), (x1 - x0 + 1.2, 0.0, 0.0), (0.0, -yf + 1.8, -0.2 * (-yf + 1.8)))
    sign_board(r, x0 + 1.5, x1 - 1.5, zh + 0.5, zh + 2.6, name, 'ROCKEB.TTF', MAT['cream'], MAT['ink'], MAT['brown_h'], y=yf - 1.2)
    for xx in (x0 + 2.0, x1 - 2.0):
        r.box(xx - 0.15, yf - 1.05, zh - 0.1, xx + 0.15, yf - 0.85, zh + 0.6, MAT['brown_v'], 0.02)
    ps = piece(f'{g}_SignPosts', g)
    post_sign(ps, X + 2.0, X + 12.0, -10.6, 5.0, 7.0, name)
    post_sign(ps, X + PL - 12.0, X + PL - 2.0, -10.6, 5.0, 7.0, name)
    pr = piece(f'{g}_Props', 'Props')
    bench(pr, x0 + 2.0, -1.8, 12.0)
    for x0_, y0 in ((X + 38.0, -4.0), (X + 40.4, -3.4)):
        crate(pr, x0_, y0, DECK)
    barrel(pr, X + 43.5, -2.2, DECK)
    sc = piece(f'{g}_People', 'Scale')
    for x, y, rz in ((X + 22.0, -3.8, 0.2), (X + 28.0, -10.0, -0.6), (X + 8.0, -8.0, 1.2)):
        figure(sc, x, y, DECK, rz)


# ---- the train (1.5 studs a foot: wide enough inside for players and the camera)


def wheelset(b, x, y, r, m):
    """One axle with two solid wheels: treads on the rails, flanges inside, hubs outside."""
    zc = ZR + r
    t = 0.7
    for s in (-1, 1):
        y0 = y + s * GAUGE / 2 - t / 2
        disc(b, (x, y0, zc), r, t, m, 20)
        ring(b, (x, y0 - 0.2 if s > 0 else y0 + t, zc), r - 0.5, r + 0.28, 0.2, m, 20)
        disc(b, (x, y0 + t if s > 0 else y0 - 0.3, zc), 0.6, 0.3, MAT['iron'], 10)
    disc(b, (x, y - GAUGE / 2, zc), 0.35, GAUGE, MAT['iron'], 8)


def drivers(b, x, y, r, m, phase, pin=None):
    """A pair of spoked driving wheels on their axle: tyres on the rails, 14 spokes, a counterweight opposite the
    crank, the crank pin standing out (pin: its length per side). phase: crank angle per side (-1, +1)."""
    zc = ZR + r
    t = 0.75
    for s in (-1, 1):
        yc = y + s * GAUGE / 2
        y0 = yc - t / 2
        ring(b, (x, y0, zc), r - 0.5, r, t, m, 32)
        disc(b, (x, y0 + 0.05, zc), 1.0, t - 0.1, m)
        for k in range(14):
            a = 2 * PI * k / 14
            b.beam((x + 0.9 * math.cos(a), yc, zc + 0.9 * math.sin(a)),
                   (x + (r - 0.4) * math.cos(a), yc, zc + (r - 0.4) * math.sin(a)), 0.3, 0.42, m, 0.0, up=(0, 1, 0))
        ph = phase[s]
        arc = lambda rr, a0, a1: [(x + rr * math.cos(a0 + (a1 - a0) * k / 8), zc + rr * math.sin(a0 + (a1 - a0) * k / 8)) for k in range(9)]
        b.prism(arc(r - 0.45, ph + PI - 0.75, ph + PI + 0.75) + arc(1.1, ph + PI + 0.75, ph + PI - 0.75), 'xz', yc - 0.24, yc + 0.24, m)
        px, pz = x + 2.2 * math.cos(ph), zc + 2.2 * math.sin(ph)
        L = (pin or {}).get(s, 0.75)
        disc(b, (px, y0 + t if s > 0 else y0 - L, pz), 0.38, L, MAT['iron'], 10)
        ring(b, (x, y0 - 0.22 if s > 0 else y0 + t, zc), r - 0.6, r + 0.32, 0.22, m, 32)
    disc(b, (x, y - GAUGE / 2, zc), 0.45, GAUGE, MAT['iron'], 10)


def truck(b, xc, y, r=2.0, wb=5.4, m=None):
    """A four-wheel arch-bar truck: two wheelsets, iron side frames outside the wheels, journal boxes, a bolster
    whose top is at ZR + r + 1.7."""
    m = m or MAT['loco_black']
    for dx in (-wb / 2, wb / 2):
        wheelset(b, xc + dx, y, r, m)
    zc = ZR + r
    for s in (-1, 1):
        a, c = sorted((y + s * (GAUGE / 2 + 0.8), y + s * (GAUGE / 2 + 1.1)))
        b.box(xc - wb / 2 - 1.3, a, zc - 0.45, xc + wb / 2 + 1.3, c, zc - 0.1, m, 0.03)
        b.box(xc - wb / 2 - 0.9, a, zc + 0.95, xc + wb / 2 + 0.9, c, zc + 1.3, m, 0.03)
        for dx in (-wb / 2, wb / 2):
            b.box(xc + dx - 0.55, a - 0.1, zc - 0.55, xc + dx + 0.55, c + 0.1, zc + 0.95, m, 0.05)
        b.box(xc - 0.7, a, zc - 0.45, xc + 0.7, c, zc + 1.3, m, 0.03)
    b.box(xc - 0.8, y - GAUGE / 2 - 0.8, zc + 1.0, xc + 0.8, y + GAUGE / 2 + 0.8, zc + 1.7, MAT['brown_h'], 0.05)


def loco(fx, y):
    """A 4-4-0 locomotive after the user's three reference trains (12-03), made more locomotive-like on their ask:
    a smooth grey boiler with black bands on a black frame, the smokebox with a dished door on two hinges and its
    dart, a ring of bolts and a hand rail; a big box headlamp on a bracket; a cone stack; rounded steam and sand
    domes, the brass bell and whistle; outside steam pipes, sand pipes to the rails, feed pipes to the check
    valves, an air pump; black cylinders with bright covers, valve rods, the reverse rod; spoked drivers and
    leading wheels; running boards sweeping down to the front deck, marker lamps, the coupler and the pilot. A
    brown wooden cab you can stand in, a gold-lined maroon panel each side, an arched roof with a vent and lamps.
    No lettering or numbers. Faces +x with the pilot's tip at fx. Returns the x of the cab's back, where the
    tender couples."""
    L = 49.5
    x0 = fx - L
    u = lambda v: x0 + v
    lo = piece('Train_Loco', 'Train')
    cab = piece('Train_LocoCab', 'Train')
    blk, brass, iron = MAT['loco_black'], MAT['brass'], MAT['iron']
    rus, mar = MAT['russia'], MAT['maroon']   # sheet-iron jacket, maroon firebox and cab panels
    ZB, RB = ZR + 10.5, 3.2        # boiler centre line and radius
    # export collision (the meshes do not collide): wheels and frames, boiler, smokebox and stack, the pilot
    solid(lo, u(0.5), y - 5.2, ZR - 1.9, u(44.0), y + 5.2, ZR + 5.6)
    solid(lo, u(10.0), y - RB, ZB - RB, u(40.0), y + RB, ZB + RB)
    solid(lo, u(40.0), y - RB - 0.3, ZB - RB - 0.3, u(45.2), y + RB + 0.3, ZB + RB + 0.3)
    solid(lo, u(38.5), y - 1.2, ZB + RB, u(41.5), y + 1.2, ZR + 21.0)
    solid(lo, u(44.0), y - 4.6, ZR - 1.5, u(L), y + 4.6, ZR + 3.0)
    RS = RB + 0.3                  # smokebox radius
    top = ZB + RB - 0.25           # where the domes sit
    for s in (-1, 1):   # frames
        a, c = sorted((y + s * 2.55, y + s * 2.95))
        lo.box(u(0.5), a, ZR + 2.6, u(44.0), c, ZR + 5.6, blk, 0.05)
    D1, D2, RD = 13.0, 23.0, 4.2
    phase = {-1: 0.0, 1: PI / 2}   # the two sides quartered
    drivers(lo, u(D1), y, RD, blk, phase, pin={-1: 1.3, 1: 1.3})
    drivers(lo, u(D2), y, RD, blk, phase)
    for xt in (33.5, 39.0):
        spoked(lo, u(xt), y, 1.9, blk)
    lo.box(u(32.4), y - 2.3, ZR + 2.35, u(40.1), y + 2.3, ZR + 2.9, blk, 0.04)   # leading truck frame
    # cylinders: black lagging, bright bands and covers, the valve chest and its rod, crosshead and rods
    ZC = ZR + 5.4
    for s in (-1, 1):
        yc = y + s * 4.85
        lo.lathe((u(32.8), yc, ZC), [(0.0, 0.0), (1.6, 0.0), (1.6, 5.8), (0.0, 5.8)], blk, 32, 'X', smooth=True)
        for v in (0.9, 4.65):
            lo.lathe((u(32.8 + v), yc, ZC), [(0.0, 0.0), (1.66, 0.0), (1.66, 0.25), (0.0, 0.25)], rus, 32, 'X', smooth=True)
        lo.lathe((u(38.6), yc, ZC), [(0.0, 0.0), (1.62, 0.0), (1.62, 0.22), (1.35, 0.42), (0.7, 0.58), (0.0, 0.62)], iron, 32, 'X', smooth=True)
        lo.lathe((u(32.55), yc, ZC), [(0.0, 0.0), (1.64, 0.0), (1.64, 0.25), (0.0, 0.25)], iron, 32, 'X', smooth=True)
        lo.lathe((u(32.1), yc, ZC), [(0.0, 0.0), (0.42, 0.0), (0.42, 0.45), (0.0, 0.45)], iron, 12, 'X', smooth=True)   # gland
        a, c = sorted((y + s * 4.0, y + s * 5.7))
        lo.box(u(33.3), a, ZC + 1.2, u(38.1), c, ZC + 2.4, blk, 0.06)                   # valve chest
        lo.box(u(33.1), a - 0.1, ZC + 2.4, u(38.3), c + 0.1, ZC + 2.6, iron, 0.03)         # its lid
        lo.box(u(29.6), yc - 0.1, ZC + 1.7, u(33.3), yc + 0.1, ZC + 1.9, iron, 0.0)         # valve rod
        lo.box(u(29.4), yc - 0.14, ZC + 1.6, u(29.8), yc + 0.14, ZR + 8.5, iron, 0.02)      # its hanger
        for dz in (-0.55, 0.55):
            lo.box(u(26.0), yc - 0.12, ZC + dz - 0.1, u(32.9), yc + 0.12, ZC + dz + 0.1, iron, 0.0)   # guides
        ph = phase[s]
        px, pz = u(D1) + 2.2 * math.cos(ph), ZR + RD + 2.2 * math.sin(ph)
        xh = px + math.sqrt(14.0 ** 2 - (ZC - pz) ** 2)
        lo.box(xh - 0.55, yc - 0.3, ZC - 0.45, xh + 0.55, yc + 0.3, ZC + 0.45, iron, 0.04)            # crosshead
        lo.box(xh, yc - 0.1, ZC - 0.1, u(32.8), yc + 0.1, ZC + 0.1, iron, 0.0)                         # piston rod
        lo.beam((xh, yc, ZC), (px, yc, pz), 0.6, 0.3, iron, 0.03, up=(0, 1, 0))                        # main rod
        lo.beam((px, y + s * 4.3, pz), (u(D2) + 2.2 * math.cos(ph), y + s * 4.3, pz), 0.5, 0.3, iron, 0.03, up=(0, 1, 0))
        # outside steam pipe from the smokebox, through the running board, into the valve chest
        pipe(lo, [(u(37.2), y + s * 3.0, ZB - 0.7), (u(36.9), y + s * 3.9, ZB - 1.3), (u(36.4), y + s * 4.6, ZR + 8.6),
                  (u(36.1), y + s * 4.8, ZC + 2.5)], 0.4, blk, 12)
        # sand pipe from the sand dome down the boiler, through the board, to the rail ahead of the front driver
        pipe(lo, [(u(19.8), y + s * 1.4, top + 0.1), (u(20.6), y + s * 2.4, ZB + 2.3), (u(23.5), y + s * 3.25, ZB + 0.75),
                  (u(26.5), y + s * 3.45, ZB - 1.0), (u(28.0), y + s * 3.5, ZR + 8.4), (u(28.1), y + s * 3.5, ZR + 0.8)], 0.12, iron)
        # feed pipe from the cab to the check valve on the boiler side
        pipe(lo, [(u(10.2), y + s * 3.1, ZB - 1.55), (u(20.3), y + s * 3.1, ZB - 1.55), (u(20.9), y + s * 3.25, ZB - 0.6),
                  (u(21.0), y + s * 3.3, ZB - 0.2)], 0.15, iron)
        a, c = sorted((y + s * 3.0, y + s * 3.55))
        lo.box(u(20.6), a, ZB - 0.35, u(21.4), c, ZB + 0.35, iron, 0.06)                       # check valve
        lo.lathe((u(21.0), y + s * 3.3, ZB + 0.35), [(0.0, 0.0), (0.3, 0.0), (0.25, 0.3), (0.0, 0.38)], brass, 10, smooth=True)
    lo.box(u(33.6), y - 3.4, ZR + 4.0, u(38.0), y + 3.4, ZB - 1.0, blk, 0.06)                          # saddle
    # boiler, bands, smokebox
    lo.lathe((u(9.8), y, ZB), [(0.0, 0.0), (RB, 0.0), (RB, 26.4), (0.0, 26.4)], rus, 48, 'X', smooth=True)
    lo.lathe((u(9.9), y, ZB), [(0.0, 0.0), (RB + 0.04, 0.0), (RB + 0.04, 3.6), (0.0, 3.6)], mar, 48, 'X', smooth=True)   # maroon by the cab
    for v in (14.0, 19.6, 25.0, 30.6):
        lo.lathe((u(v), y, ZB), [(0.0, 0.0), (RB + 0.07, 0.0), (RB + 0.07, 0.35), (0.0, 0.35)], blk, 48, 'X', smooth=True)
    lo.lathe((u(36.0), y, ZB), [(0.0, 0.0), (RS, 0.0), (RS, 7.4), (0.0, 7.4)], blk, 48, 'X', smooth=True)
    lo.box(u(8.4), y - 2.45, ZR + 3.0, u(15.6), y + 2.45, ZB - 0.5, mar, 0.06)                          # firebox
    # the smokebox front: a ring of bolts, the dished door on two hinges, its dart, a hand rail round it
    xf = u(43.4)
    lo.lathe((xf, y, ZB), [(0.0, 0.0), (RS + 0.05, 0.0), (RS + 0.05, 0.22), (0.0, 0.22)], blk, 48, 'X', smooth=True)
    dish = [(2.6, 0.0), (2.6, 0.2), (2.4, 0.38), (1.9, 0.56), (1.2, 0.7), (0.5, 0.77), (0.0, 0.79)]
    lo.lathe((xf + 0.2, y, ZB), [(0.0, 0.0)] + dish, blk, 48, 'X', smooth=True)
    for k in range(16):
        a = 2 * PI * (k + 0.5) / 16
        disc(lo, (xf + 0.22, y + 2.95 * math.cos(a), ZB + 2.95 * math.sin(a)), 0.13, 0.1, iron, 6, 'X')

    def face_x(rr):   # the front surface at radius rr from the centre
        if rr > 2.6:
            return xf + 0.22
        for (r1, d1), (r2, d2) in zip(dish[1:], dish[2:]):
            if r2 <= rr <= r1:
                return xf + 0.2 + d1 + (d2 - d1) * (r1 - rr) / (r1 - r2)
        return xf + 0.99
    for zz in (0.95, -0.95):
        pts = [(face_x(math.hypot(t, zz)) + 0.07, y + t, ZB + zz) for t in (-3.15, -2.4, -1.6, -0.8, 0.1)]
        for p0, p1 in zip(pts, pts[1:]):
            lo.beam(p0, p1, 0.36, 0.12, iron, 0.0, up=(1, 0, 0))                                   # hinge strap
        lo.lathe((xf + 0.4, y - 3.2, ZB + zz - 0.3), [(0.0, 0.0), (0.17, 0.0), (0.17, 0.6), (0.0, 0.6)], iron, 8, smooth=True)
    xd = xf + 0.99
    lo.lathe((xd, y, ZB), [(0.0, 0.0), (0.4, 0.0), (0.3, 0.35), (0.0, 0.42)], iron, 12, 'X', smooth=True)   # the dart
    lo.box(xd + 0.3, y - 0.95, ZB - 0.09, xd + 0.48, y + 0.95, ZB + 0.09, iron, 0.02)
    for yy in (-0.95, 0.95):
        disc(lo, (xd + 0.3, y + yy, ZB), 0.16, 0.25, iron, 8, 'X')
    arc = [(xf + 0.55, y + 3.05 * math.cos(math.radians(a)), ZB + 3.05 * math.sin(math.radians(a))) for a in range(28, 153, 8)]
    pipe(lo, arc, 0.08, iron, 6)                                                                     # hand rail
    for q in (arc[0], arc[-1]):
        lo.box(xf + 0.2, q[1] - 0.06, q[2] - 0.06, q[0], q[1] + 0.06, q[2] + 0.06, iron, 0.0)
    # domes, bell, whistle, stack
    lo.lathe((u(27.0), y, top), [(0.0, -1.0), (2.3, -1.0), (2.3, -0.05), (1.98, 0.3), (1.78, 0.5), (1.72, 1.5), (1.7, 2.15), (1.6, 2.6),
                                 (1.4, 2.95), (1.08, 3.2), (0.6, 3.35), (0.0, 3.4)], blk, 32, smooth=True)   # steam dome
    lo.lathe((u(19.0), y, top), [(0.0, -1.0), (1.9, -1.0), (1.9, -0.05), (1.62, 0.25), (1.46, 0.42), (1.42, 1.1), (1.4, 1.5), (1.3, 1.85),
                                 (1.1, 2.1), (0.8, 2.25), (0.4, 2.33), (0.0, 2.36)], blk, 28, smooth=True)   # sand dome
    for s in (-1, 1):   # the bell on its yoke
        lo.box(u(22.8), y + s * 1.05 - 0.1, top, u(23.2), y + s * 1.05 + 0.1, top + 2.7, brass, 0.0)
    lo.box(u(22.8), y - 1.15, top + 2.5, u(23.2), y + 1.15, top + 2.8, brass, 0.0)
    lo.lathe((u(23.0), y, top + 0.6), [(0.0, 0.0), (0.95, 0.0), (0.8, 0.3), (0.62, 1.1), (0.5, 1.6), (0.0, 1.75)], brass, 24, smooth=True)
    lo.lathe((u(11.2), y, top), [(0.0, 0.0), (0.3, 0.0), (0.25, 1.4), (0.38, 1.5), (0.38, 2.3), (0.22, 2.45), (0.0, 2.55)], brass, 16, smooth=True)
    lo.lathe((u(40.0), y, ZB + 3.0), [(0.0, 0.0), (1.05, 0.0), (1.0, 1.9), (1.25, 2.5), (2.2, 6.4), (2.3, 6.7), (0.0, 6.7)], rus, 32, smooth=True)   # cone stack
    lo.lathe((u(40.0), y, ZB + 3.0), [(0.0, 0.0), (1.55, 0.0), (1.55, 0.7), (1.3, 1.0), (1.2, 1.1), (0.0, 1.1)], blk, 32, smooth=True)
    lo.lathe((u(40.0), y, ZB + 9.6), [(0.0, 0.0), (2.42, 0.0), (2.42, 0.5), (2.15, 0.7), (0.0, 0.7)], blk, 32, smooth=True)
    # the headlamp: a big box lamp on a bracket over the smokebox front, a curved roof, a chimney, a brass-rimmed lens
    zl = ZB + 3.65
    lo.box(u(41.7), y - 1.05, ZB + 3.2, u(44.0), y + 1.05, zl, blk, 0.04)
    lo.box(u(42.1), y - 1.4, zl, u(45.1), y + 1.4, zl + 2.8, blk, 0.08)
    lo.prism([(y - 1.65, zl + 2.8), (y + 1.65, zl + 2.8), (y + 1.65, zl + 3.0), (y + 0.9, zl + 3.5), (y, zl + 3.68),
              (y - 0.9, zl + 3.5), (y - 1.65, zl + 3.0)], 'yz', u(41.9), u(45.35), blk)
    lo.lathe((u(42.9), y, zl + 3.5), [(0.0, 0.0), (0.32, 0.0), (0.3, 0.8), (0.5, 0.95), (0.45, 1.15), (0.0, 1.2)], blk, 12, smooth=True)
    lo.lathe((u(45.1), y, zl + 1.4), [(0.0, 0.0), (1.2, 0.0), (1.2, 0.22), (0.0, 0.22)], brass, 32, 'X', smooth=True)
    lo.lathe((u(45.32), y, zl + 1.4), [(0.0, 0.0), (0.98, 0.0), (0.98, 0.06), (0.0, 0.06)], MAT['glass'], 32, 'X')
    for s in (-1, 1):   # blank side glasses (no number)
        a, c = sorted((y + s * 1.4, y + s * 1.46))
        lo.box(u(42.6), a, zl + 0.6, u(44.6), c, zl + 2.2, MAT['glass'], 0.0)
    # running boards over the drivers with a valance, sweeping down to the front deck; hand rails along the boiler
    for s in (-1, 1):
        a, c = sorted((y + s * 3.3, y + s * 5.4))
        lo.box(u(9.8), a, ZR + 8.5, u(38.6), c, ZR + 8.75, blk, 0.02)
        a2, c2 = sorted((y + s * 5.28, y + s * 5.45))
        lo.box(u(9.8), a2, ZR + 7.85, u(38.6), c2, ZR + 8.5, blk, 0.0)
        lo.beam((u(38.55), y + s * 4.35, ZR + 8.62), (u(42.7), y + s * 4.35, ZR + 4.5), 2.1, 0.25, blk, 0.02)
        hy = y + s * 3.6
        lo.lathe((u(11.0), hy, ZB + 1.5), [(0.0, 0.0), (0.09, 0.0), (0.09, 31.0), (0.0, 31.0)], iron, 8, 'X', smooth=True)
        for v in (12.0, 20.0, 28.0, 35.0, 41.5):
            a, c = sorted((y + s * 2.8, hy))
            lo.box(u(v) - 0.06, a, ZB + 1.44, u(v) + 0.06, c, ZB + 1.56, iron, 0.0)
    lo.box(u(42.6), y - 4.9, ZR + 4.4, u(44.6), y + 4.9, ZR + 4.6, blk, 0.03)          # front deck
    # the air pump on the left side, standing on the running board, its steam pipe to the boiler
    px_, py_ = u(17.6), y - 4.6
    lo.lathe((px_, py_, ZR + 8.75), [(0.0, 0.0), (0.75, 0.0), (0.75, 1.3), (0.55, 1.45), (0.55, 2.0), (0.8, 2.15), (0.8, 3.6),
                                      (0.6, 3.85), (0.0, 3.95)], iron, 20, smooth=True)
    pipe(lo, [(px_, py_ + 0.4, ZB + 2.05), (px_ + 0.3, y - 3.4, ZB + 2.3), (px_ + 0.6, y - 2.4, ZB + 2.2)], 0.12, iron)
    # the reverse rod on the right side, from the cab along the running board to its lifting arm
    yr = y + 4.9
    lo.box(u(10.0), yr - 0.08, ZR + 9.35, u(29.6), yr + 0.08, ZR + 9.55, iron, 0.0)
    lo.box(u(29.4), yr - 0.12, ZR + 8.75, u(29.8), yr + 0.12, ZR + 9.6, iron, 0.02)
    # the front: beam, marker lamps, coupler, pilot
    lo.box(u(43.6), y - 4.9, ZR + 2.6, u(44.5), y + 4.9, ZR + 4.4, blk, 0.06)
    for s in (-1, 1):
        lx, ly = u(43.9), y + s * 4.4
        lo.lathe((lx, ly, ZR + 4.6), [(0.0, 0.0), (0.32, 0.0), (0.32, 0.2), (0.0, 0.2)], blk, 10)
        lo.lathe((lx, ly, ZR + 4.8), [(0.0, 0.0), (0.26, 0.0), (0.26, 0.6), (0.0, 0.6)], MAT['glass'], 10)
        lo.lathe((lx, ly, ZR + 5.4), [(0.0, 0.0), (0.34, 0.0), (0.2, 0.3), (0.08, 0.45), (0.0, 0.5)], blk, 10, smooth=True)
    lo.box(u(44.5), y - 0.45, ZR + 3.65, u(45.9), y + 0.45, ZR + 4.3, iron, 0.05)     # coupler
    ring(lo, (u(46.3), y, ZR + 3.75), 0.25, 0.45, 0.2, iron, 10, 'Z')                    # its link
    tip, zt, zb = u(L), ZR + 3.6, ZR + 0.45                                              # the pilot
    for s in (-1, 1):
        lo.beam((u(44.5), y + s * 4.7, zb), (tip, y, zb), 0.35, 0.35, blk, 0.03)
    for k in range(-5, 6):
        yy = 4.6 * k / 5
        xb = u(44.5) + (tip - u(44.5)) * (1 - abs(yy) / 4.7)
        lo.beam((u(44.6), y + yy, zt), (xb, y + yy, zb + 0.1), 0.3, 0.3, blk, 0.02)
    lo.box(u(-0.8), y - 0.35, ZR + 3.0, u(0.6), y + 0.35, ZR + 3.6, iron, 0.03)   # drawbar
    # the cab
    zf = ZR + 6.6
    ztop = ZR + 16.6
    cab.box(u(-0.6), y - 5.0, ZR + 6.1, u(10.0), y + 5.0, zf, MAT['deck'], 0.03)
    solid(cab, u(-0.6), y - 5.0, ZR + 6.1, u(10.0), y + 5.0, zf)
    wins = [(1.4, 4.4, ZR + 10.6, ZR + 14.4), (5.6, 8.6, ZR + 10.6, ZR + 14.4)]
    for s in (-1, 1):
        with cab.at(u(0.0) if s < 0 else u(10.0), y + s * 5.0, 0.0, rz=0.0 if s < 0 else PI):
            wall_flat(cab, 0.0, 10.0, ZR + 5.0, ztop, wins, MAT['car_brown'], 0.3)
            for hh in wins:
                window_sash(cab, hh, blk, (1, 1))
            cab.box(-0.1, -0.15, ZR + 9.8, 10.1, 0.0, ZR + 10.1, blk, 0.02)   # arm rest
            cab.box(0.9, -0.12, ZR + 5.6, 9.1, 0.0, ZR + 9.5, mar, 0.03)       # maroon panel, gold-lined, no number
            for p0, q0, p1, q1 in ((1.15, ZR + 5.85, 8.85, ZR + 5.95), (1.15, ZR + 9.15, 8.85, ZR + 9.25),
                                   (1.15, ZR + 5.85, 1.25, ZR + 9.25), (8.75, ZR + 5.85, 8.85, ZR + 9.25)):
                cab.box(p0, -0.16, q0, p1, -0.12, q1, MAT['gold'], 0.0)
    with cab.at(u(10.0), y - 5.0, 0.0, rz=PI / 2):   # the front, cut round the boiler
        holes = [(1.6, 8.4, ZR + 5.0, ZB + 1.5), (2.6, 7.4, ZB + 1.5, ZB + 2.8), (3.6, 6.4, ZB + 2.8, ZB + 3.35),
                 (0.4, 1.4, ZR + 11.6, ZR + 14.6), (8.6, 9.6, ZR + 11.6, ZR + 14.6)]
        wall_flat(cab, 0.0, 10.0, ZR + 5.0, ztop, holes, MAT['car_brown'], 0.3)
        for hh in holes[3:]:
            cab.box(hh[0], 0.1, hh[2], hh[1], 0.16, hh[3], MAT['glass'], 0.0)
    for s in (-1, 1):
        a, c = sorted((y + s * 4.75, y + s * 5.2))
        cab.box(u(-0.3), a, ZR + 5.0, u(0.25), c, ztop, blk, 0.03)   # back corner posts
    rf = [(y - 5.9, ztop), (y + 5.9, ztop), (y + 5.9, ztop + 0.25), (y + 4.6, ztop + 0.8), (y + 2.6, ztop + 1.25), (y, ztop + 1.42),
          (y - 2.6, ztop + 1.25), (y - 4.6, ztop + 0.8), (y - 5.9, ztop + 0.25)]
    cab.prism(rf, 'yz', u(-1.7), u(11.6), blk)                                     # arched roof, deep overhangs
    cab.box(u(3.6), y - 1.0, ztop + 1.2, u(6.4), y + 1.0, ztop + 1.9, blk, 0.06)    # roof vent
    cab.box(u(3.4), y - 1.2, ztop + 1.9, u(6.6), y + 1.2, ztop + 2.05, blk, 0.03)
    cab.box(u(8.25), y - 0.9, ZR + 7.2, u(8.4), y + 0.9, ZR + 9.0, brass, 0.02)   # firebox door
    for dy in (-1.2, 1.2):
        disc(cab, (u(9.8), y + dy, ZB + 1.0), 0.45, 0.2, brass, 12, 'X')         # gauges
    cab.beam((u(9.6), y - 0.6, ZB - 0.4), (u(6.8), y - 1.6, ZB - 1.4), 0.2, 0.2, iron, 0.0)   # throttle
    for s in (-1, 1):
        a, c = sorted((y + s * 3.0, y + s * 4.7))
        cab.box(u(2.5), a, zf, u(6.0), c, zf + 3.4, MAT['brown_h'], 0.04)   # seat boxes
        a, c = sorted((y + s * 4.5, y + s * 5.3))
        for k, zz in enumerate((ZR + 2.6, ZR + 4.4)):
            cab.box(u(-0.4), a, zz - 0.2, u(1.4), c, zz, iron, 0.0)   # steps up into the cab
    for s in (-1, 1):   # lamps on the cab roof's back corners
        lx, ly = u(-0.9), y + s * 5.2
        cab.box(lx - 0.3, ly - 0.3, ztop + 0.45, lx + 0.3, ly + 0.3, ztop + 0.65, iron, 0.02)
        cab.lathe((lx, ly, ztop + 0.65), [(0.0, 0.0), (0.28, 0.0), (0.3, 0.12), (0.22, 0.2), (0.25, 0.7), (0.3, 0.75), (0.18, 0.95),
                                          (0.05, 1.05), (0.0, 1.1)], iron, 10, smooth=True)
        cab.lathe((lx, ly, ztop + 0.9), [(0.0, 0.0), (0.2, 0.0), (0.2, 0.55), (0.0, 0.55)], MAT['glass'], 8)
    return x0


def tender(fx, y):
    """The tender: a maroon water tank wrapped round the coal, gold-lined panels on its sides (no lettering), a
    brown wooden sole, grab rails, on two trucks. fx is its front; returns its back."""
    L, BW = 30.0, 5.0
    x1, x0 = fx, fx - L
    td = piece('Train_Tender', 'Train')
    blk = MAT['loco_black']
    solid(td, x0, y - BW, ZR - 1.9, x1, y + BW, ZR + 3.9 + 6.6)   # export collision: the whole tender as one box
    truck(td, x0 + 6.0, y, 1.9)
    truck(td, x1 - 6.0, y, 1.9)
    zf = ZR + 3.9
    mar = MAT['maroon']
    td.box(x0, y - BW, ZR + 3.6, x1, y + BW, zf, MAT['car_brown'], 0.05)
    zt = zf + 6.6
    td.box(x0 + 0.2, y - BW + 0.1, zf, x1 - 0.4, y + BW - 0.1, zf + 3.0, mar, 0.08)
    td.box(x0 + 0.2, y - BW + 0.1, zf + 3.0, x0 + 18.0, y + BW - 0.1, zt, mar, 0.08)
    for s in (-1, 1):
        a, c = sorted((y + s * (BW - 0.1), y + s * (BW - 1.4)))
        td.box(x0 + 18.0, a, zf + 3.0, x1 - 0.4, c, zt, mar, 0.06)
        a, c = sorted((y + s * (BW - 0.1), y + s * (BW - 0.4)))
        td.box(x0 + 17.8, a, zt, x1 - 0.4, c, zt + 1.1, blk, 0.02)   # coal boards
    td.box(x1 - 0.6, y - 3.6, zf + 3.0, x1 - 0.4, y + 3.6, zf + 4.6, blk, 0.02)
    td.prism([(y - 3.6, zf + 2.9), (y + 3.6, zf + 2.9), (y + 2.6, zt + 0.9), (y + 0.6, zt + 1.5), (y - 1.6, zt + 1.1), (y - 2.6, zt + 0.8)],
             'yz', x0 + 18.0, x1 - 1.0, MAT['coal'])
    td.lathe((x0 + 8.0, y, zt), [(0.0, 0.0), (1.3, 0.0), (1.3, 0.5), (0.0, 0.5)], blk, 16)   # water hatch
    td.box(x0 + 1.0, y - 2.0, zt, x0 + 3.0, y + 2.0, zt + 1.4, MAT['brown_h'], 0.05)        # tool box
    td.box(x0 - 0.2, y - 0.35, ZR + 3.0, x0 + 0.8, y + 0.35, ZR + 3.6, MAT['iron'], 0.03)
    td.box(x1 - 0.4, y - 0.35, ZR + 3.0, x1 + 0.8, y + 0.35, ZR + 3.6, MAT['iron'], 0.03)
    td.box(x0 + 0.1, y - BW, zt, x0 + 18.1, y + BW, zt + 0.2, blk, 0.03)   # deck over the water tank
    for s in (-1, 1):   # three gold-lined panels a side, a grab rail along the top
        a, c = sorted((y + s * (BW - 0.1), y + s * (BW - 0.04)))
        for i in range(3):
            u0 = x0 + 1.0 + i * (L - 2.6) / 3 + 0.3
            u1 = x0 + 1.0 + (i + 1) * (L - 2.6) / 3 - 0.3
            for p0, q0, p1, q1 in ((u0, zf + 0.9, u1, zf + 1.0), (u0, zt - 1.0, u1, zt - 0.9), (u0, zf + 0.9, u0 + 0.1, zt - 0.9),
                                   (u1 - 0.1, zf + 0.9, u1, zt - 0.9)):
                td.box(p0, a, q0, p1, c, q1, MAT['gold'], 0.0)
        yr = y + s * (BW + 0.25)
        td.lathe((x0 + 1.0, yr, zt - 0.6), [(0.0, 0.0), (0.09, 0.0), (0.09, L - 3.0), (0.0, L - 3.0)], MAT['iron'], 6, 'X')
        for xx in (x0 + 1.2, x0 + L / 2, x1 - 2.2):
            a, c = sorted((y + s * (BW - 0.1), yr))
            td.box(xx - 0.06, a, zt - 0.66, xx + 0.06, c, zt - 0.54, MAT['iron'], 0.0)
    return x0


def car(fx, y, kind='coach'):
    """A car on two four-wheel trucks with a trussed underframe, open platforms with steps at both ends and a
    floor 5 above the rail, 10 inside to the eaves; no lettering. kind 'coach': 64-stud maroon body with gold-lined
    panels, a clerestory roof, lamps at the ends, forward-facing seats either side of a 5-stud aisle, a stove;
    'express': 52, a brown plank boxcar after the user's reference (X braces, an X-braced sliding door each side,
    small barred windows, an arched roof with a roof walk and a lookout box), the strongbox the gang is after,
    crates and mail. fx is its front end; returns its back."""
    g = 'Train'
    coach = kind == 'coach'
    Lb = 64.0 if coach else 52.0
    P, BW = 4.0, 7.0
    x1 = fx - P
    x0 = x1 - Lb
    zf = ZR + 5.0
    zw, ze = zf + 10.0, zf + 11.3
    zc = ze + 2.2
    zu = ZR + 3.7   # top of the bolsters
    side_m = MAT['car_maroon'] if coach else MAT['car_plank']
    blk = MAT['loco_black']
    nm = 'Coach' if coach else 'Express'
    body = piece(f'Train_{nm}', g)
    roof = piece(f'Train_CarRoof_{nm}', g)
    fit = piece(f'Train_Fit{nm}', 'Train' if EXPORT else 'Scale')   # seats and the strongbox go to the game
    truck(body, x0 + 8.0, y, 2.0)
    truck(body, x1 - 8.0, y, 2.0)
    body.box(x0, y - BW, zu, x1, y + BW, zf - 0.05, MAT['brown_h'], 0.04)   # underframe and floor
    body.box(x0 + 0.3, y - BW + 0.3, zf - 0.05, x1 - 0.3, y + BW - 0.3, zf, MAT['deck'], 0.0)
    solid(body, x0, y - BW, zu, x1, y + BW, zf)
    for s in (-1, 1):   # truss rods under the body, over two queen posts
        yy = y + s * 5.6
        q1, q2 = x0 + Lb / 3, x0 + 2 * Lb / 3
        pts = [(x0 + 1.0, zu + 0.4), (q1, zu - 2.0), (q2, zu - 2.0), (x1 - 1.0, zu + 0.4)]
        for (a, za), (c, zc_) in zip(pts, pts[1:]):
            body.beam((a, yy, za), (c, yy, zc_), 0.16, 0.16, MAT['iron'], 0.0)
        for q in (q1, q2):
            body.box(q - 0.2, yy - 0.2, zu - 2.05, q + 0.2, yy + 0.2, zu, MAT['brown_h'], 0.02)

    def prof(yy):   # the roof outline across the car, for the end walls
        if not coach:
            return zw + 1.3 * max(0.0, 1 - (yy / (BW + 0.5)) ** 2)
        a = abs(yy)
        if a >= 3.6:
            return zw + (ze - zw) * (BW + 0.4 - a) / (BW + 0.4 - 3.6)
        return zc + 0.55 * (1 - (yy / 4.1) ** 2)
    # the sides: windows (coach) or the big door and four small high windows (express), a letterboard
    if coach:
        holes = [(c - 1.3, c + 1.3, zf + 3.4, zf + 7.8) for c in [6.0 + 4.0 * k for k in range(14)]]
    else:
        holes = [(Lb / 2 - 4.0, Lb / 2 + 4.0, zf + 0.2, zf + 7.6)] + [(c - 1.1, c + 1.1, zf + 6.3, zf + 8.3) for c in (5.575, 16.125, Lb - 16.125, Lb - 5.575)]
    for s in (-1, 1):
        with body.at(x0 if s < 0 else x1, y + s * BW, 0.0, rz=0.0 if s < 0 else PI):
            wall_flat(body, 0.0, Lb, zu - 0.2, zw, holes, side_m, 0.3)
            for hh in (holes if coach else holes[1:]):
                sash(body, hh[0], hh[1], hh[2], hh[3], 0.12, blk, 1, 2)
                if not coach:
                    bars(body, hh, -0.08, 0.45)
            body.box(0.0, -0.15, zw - 0.35, Lb, 0.0, zw, blk, 0.02)                    # eave
            if coach:
                body.box(0.0, -0.12, zf + 3.1, Lb, 0.0, zf + 3.35, blk, 0.02)             # sill band
                body.box(0.3, -0.1, zf + 8.25, Lb - 0.3, 0.0, zf + 9.75, blk, 0.02)       # plain band over the windows
                k = 7   # gold-lined panels under the windows
                for i in range(k):
                    u0 = 0.8 + i * (Lb - 1.6) / k + 0.25
                    u1 = 0.8 + (i + 1) * (Lb - 1.6) / k - 0.25
                    for p0, q0, p1, q1 in ((u0, zf + 0.5, u1, zf + 0.6), (u0, zf + 2.6, u1, zf + 2.7), (u0, zf + 0.5, u0 + 0.1, zf + 2.7),
                                           (u1 - 0.1, zf + 0.5, u1, zf + 2.7)):
                        body.box(p0, -0.14, q0, p1, -0.1, q1, MAT['gold'], 0.0)
            else:   # boxcar: black frame posts, X braces under the high windows, the sliding door X-braced too
                for u in (0.0, 10.55, 21.1, 30.3, 40.85, Lb - 0.6):
                    body.box(u, -0.2, zu - 0.2, u + 0.6, 0.0, zw - 0.35, blk, 0.02)
                for u0, u1 in ((0.6, 10.55), (11.15, 21.1), (30.9, 40.85), (41.45, Lb - 0.6)):
                    for i, (pa, pb) in enumerate((((u0 + 0.3, zf + 0.3), (u1 - 0.3, zf + 5.7)), ((u0 + 0.3, zf + 5.7), (u1 - 0.3, zf + 0.3)))):
                        yb = -0.12 - 0.04 * i   # the second arm of the X lies over the first (no two faces in one plane)
                        body.beam((pa[0], yb, pa[1]), (pb[0], yb, pb[1]), 0.45, 0.2, MAT['brown_h'], 0.02, up=(0, 1, 0))
                    body.box(u0, -0.18, zf + 5.8, u1, -0.02, zf + 6.15, MAT['brown_h'], 0.02)
                dx0, dx1, dz0, dz1 = Lb / 2 - 4.3, Lb / 2 + 4.3, zf + 0.1, zf + 7.8
                body.box(dx0, -0.45, dz0, dx1, -0.15, dz1, side_m, 0.02)              # the sliding door, shut
                for p0, q0, p1, q1 in ((dx0, dz0, dx1, dz0 + 0.5), (dx0, dz1 - 0.5, dx1, dz1), (dx0, dz0, dx0 + 0.5, dz1), (dx1 - 0.5, dz0, dx1, dz1)):
                    body.box(p0, -0.6, q0, p1, -0.45, q1, MAT['brown_h'], 0.02)
                for i, (pa, pb) in enumerate((((dx0 + 0.5, dz0 + 0.5), (dx1 - 0.5, dz1 - 0.5)), ((dx0 + 0.5, dz1 - 0.5), (dx1 - 0.5, dz0 + 0.5)))):
                    yb = -0.53 - 0.04 * i
                    body.beam((pa[0], yb, pa[1]), (pb[0], yb, pb[1]), 0.5, 0.15, MAT['brown_h'], 0.02, up=(0, 1, 0))
                body.box(Lb / 2 - 9.0, -0.6, zf + 7.9, Lb / 2 + 9.0, -0.3, zf + 8.2, MAT['iron'], 0.0)   # its track
    # the ends: a glazed door each, platforms with steps at the corners, a hand rail, the brake wheel, drawbars
    for front in (True, False):
        xe = x1 if front else x0
        o = 1 if front else -1
        with body.at(xe, y - o * BW, 0.0, rz=o * PI / 2):
            tf = (lambda xl: prof(xl - BW)) if front else (lambda xl: prof(BW - xl))
            wall_flat(body, 0.0, 2 * BW, zu, tf, [(BW - 2.5, BW + 2.5, zf, zf + 9.0)], side_m, 0.3)
            body.box(BW - 2.5, 0.05, zf, BW + 2.5, 0.25, zf + 9.0, side_m, 0.02)
            body.box(BW - 1.7, -0.02, zf + 5.0, BW + 1.7, 0.05, zf + 8.2, MAT['glass'], 0.0)
            if coach:
                lantern(body, BW + 3.6, -0.95, zf + 6.2)
        xa, xb = (x1, x1 + P) if front else (x0 - P, x0)
        body.box(xa, y - 3.4, zu, xb, y + 3.4, zf, MAT['brown_h'], 0.03)
        solid(body, xa, y - 3.4, zu, xb, y + 3.4, zf)
        xo = xb if front else xa   # the outer edge
        for s in (-1, 1):
            for k in range(1, 5):   # steps down at the corner, outward
                a, c = sorted((y + s * (3.4 + 0.9 * (k - 1)), y + s * (3.4 + 0.9 * k)))
                body.box(xa + 0.3, a, zf - k - 0.15, xb - 0.3, c, zf - k, MAT['brown_h'], 0.02)
                solid(body, xa + 0.3, a, zf - k - 0.15, xb - 0.3, c, zf - k)
            for xx in (xa + 0.15, xb - 0.35):
                body.beam((xx + 0.1, y + s * 3.5, zf - 0.5), (xx + 0.1, y + s * 6.9, zf - 4.4), 0.2, 0.9, blk, 0.0)
            yy = y + s * 3.3
            body.box(xo - 0.15 * o - 0.12, yy - 0.12, zf, xo - 0.15 * o + 0.12, yy + 0.12, zf + 3.6, blk, 0.0)   # rail post
            a, c = sorted((xe, xo - 0.15 * o))
            body.box(a, yy - 0.08, zf + 3.4, c, yy + 0.08, zf + 3.6, blk, 0.0)
        bw_x = xo - 0.5 * o
        disc(body, (bw_x, y + 2.4, zf), 0.1, 4.0, MAT['iron'], 8, 'Z')
        ring(body, (bw_x, y + 2.4, zf + 4.0), 0.55, 0.8, 0.15, MAT['iron'], 16, 'Z')
        a, c = sorted((xo - 0.2 * o, xo + 0.8 * o))
        body.box(a, y - 0.35, ZR + 3.0, c, y + 0.35, ZR + 3.6, MAT['iron'], 0.03)
    # the roof: lower deck either side, the clerestory with its little windows, the arched top, all over the platforms
    ra, rb = x0 - P + 0.4, x1 + P - 0.4
    xm, Lr = (ra + rb) / 2, rb - ra
    if coach:
        for s in (-1, 1):
            roof.beam((xm, y + s * 3.5, ze + 0.05), (xm, y + s * (BW + 0.5), zw - 0.05), Lr, 0.22, MAT['car_roof'], 0.02)
            a, c = sorted((y + s * 3.6, y + s * 3.85))
            roof.box(ra + 0.6, a, ze - 0.1, rb - 0.6, c, zc, side_m, 0.0)
            a2, c2 = sorted((y + s * 3.85, y + s * 3.92))
            xx = x0 + 2.0
            while xx < x1 - 2.0:
                roof.box(xx - 0.7, a2, ze + 0.5, xx + 0.7, c2, zc - 0.5, MAT['glass'], 0.0)
                xx += 3.0
        for xx in (ra + 0.6, rb - 0.85):
            roof.box(xx, y - 3.6, ze - 0.1, xx + 0.25, y + 3.6, zc, side_m, 0.0)
        arc = [(-4.1, zc - 0.05), (-2.3, zc + 0.42), (0.0, zc + 0.6), (2.3, zc + 0.42), (4.1, zc - 0.05)]
    else:   # boxcar: one low arch, a roof walk, a lookout box near the front
        hw = BW + 0.5
        arc = [(t, zw + 0.05 + 1.35 * (1 - (t / hw) ** 2)) for t in [-hw + 2 * hw * k / 8 for k in range(9)]]
        roof.box(ra + 1.0, y - 0.9, zw + 1.45, rb - 1.0, y + 0.9, zw + 1.65, MAT['brown_h'], 0.02)
        roof.box(x1 - 14.0, y - 2.6, zw + 1.2, x1 - 8.0, y + 2.6, zw + 3.6, side_m, 0.04)
        roof.box(x1 - 14.3, y - 2.9, zw + 3.6, x1 - 7.7, y + 2.9, zw + 3.9, MAT['car_roof'], 0.04)
        for s in (-1, 1):
            a, c = sorted((y + s * 2.6, y + s * 2.66))
            roof.box(x1 - 12.8, a, zw + 2.2, x1 - 9.2, c, zw + 3.2, MAT['glass'], 0.0)
    for (ya, za), (yb, zb) in zip(arc, arc[1:]):
        roof.beam((xm, y + ya, za), (xm, y + yb, zb), Lr, 0.2, MAT['car_roof'], 0.0)
    solid(roof, ra, y - BW - 0.5, zw, rb, y + BW + 0.5, (zc + 0.6) if coach else (zw + 1.6))   # export: walk the roofs
    # inside
    if coach:
        xr = x0 + 5.0
        while xr < x1 - 3.0:
            for s in (-1, 1):
                with fit.at(xr, y + s * 4.6, 0.0, rz=PI / 2):
                    fit_pew(fit, -2.0, 2.0, 0.0, zf, -1, 4.0)
            xr += 4.2
        fit_stove(fit, x0 + 1.8, y + 5.0, zf, ze)
        barrel(fit, x0 + 1.8, y - 5.2, zf, 2.6, 0.8)
        for xx in (x0 + Lb / 4, x0 + Lb / 2, x0 + 3 * Lb / 4):
            lantern(fit, xx, y, ze - 1.4)
    else:
        sb = (x0 + 6.0, y + 2.6)   # the strongbox
        fit.box(sb[0], sb[1], zf, sb[0] + 3.0, sb[1] + 2.6, zf + 3.2, MAT['iron'], 0.08)
        disc(fit, (sb[0] + 1.5, sb[1] - 0.12, zf + 2.0), 0.4, 0.12, MAT['brass'], 14)
        fit.box(sb[0] + 0.3, sb[1] - 0.1, zf + 0.4, sb[0] + 2.7, sb[1], zf + 0.6, MAT['brass'], 0.0)
        for x_, y_ in ((x0 + 14.0, y + 3.4), (x0 + 16.4, y + 3.8), (x1 - 10.0, y - 6.2), (x1 - 12.6, y - 6.0), (x1 - 7.0, y + 3.6)):
            crate(fit, x_, y_, zf)
        for k in range(4):
            fit.lathe((x1 - 16.0 + k * 1.5, y + 4.6, zf), [(0.0, 0.0), (0.7, 0.0), (0.75, 1.2), (0.4, 2.0), (0.0, 2.1)], MAT['cream'], 10)
        fit_chair(fit, x0 + 12.0, y - 4.0, zf, -PI / 2)
    return x0 - P


def train(fx, y):
    """The Meridian Pacific train (no lettering on it): locomotive, tender, the express car and a coach.
    fx: the pilot's tip."""
    x = loco(fx, y)
    x = tender(x - 1.6, y)
    x = car(x - 1.6, y, 'express')
    x = car(x - 1.6, y, 'coach')
    sc = piece('Train_People', 'Scale')
    for xx, yy, zz, rz in ((fx - 44.5, y - 2.0, ZR + 6.6, -PI / 2), (fx - 70.0, y - 10.0, 0.0, 0.4)):
        figure(sc, xx, yy, zz, rz)
    return x


def station_scene():
    """Out of town (the review renders): Dustwater's depot with the train at its platform, a relay halt further
    down the line, the track and the telegraph line."""
    depot(720.0, 'DUSTWATER')
    halt(1010.0, 'RELAY')
    railway(680.0, 1160.0, TRACK_Y)
    train(906.3, TRACK_Y)


# ------------------------------------------------------------------ tiling textures (export)
# Patches of real boards that rbx_export bakes onto a flat face. Each patch repeats exactly: a board that runs
# past the patch edge carries on in the copy next to it, with the same grain, so the texture has no seam.
# 'wall' patches stand in the xz plane, faces toward -y (u = x, v = z); 'floor' patches lie flat, faces up (u = x, v = y).


def tile_lap(name, m, run, Lu, Lv, rows):
    """Lapped siding: rows along u, each board's bottom edge kicked out over the row below."""
    b = B('TileSrc_' + name)
    row = Lv / rows
    for i in range(rows):
        z = i * row
        x0 = rng.uniform(0.0, Lu)
        js, x = [x0], x0
        while True:
            x += rng.uniform(*run)
            if x > x0 + Lu - 1.5:
                break
            js.append(x)
        for p, q in zip(js, js[1:] + [x0 + Lu]):
            b.box(p + 0.015, 0.0, z, q - 0.015, 0.17, z + row + 0.1, m, 0.03, rot=(-0.05 + rng.gauss(0, 0.008), 0, rng.gauss(0, 0.002)))
    return b


def tile_batten(name, m, Lu, Lv):
    """Board-and-batten: tall boards with a batten over every seam; the end joints sit low, near the ground."""
    b = B('TileSrc_' + name)
    ws = [rng.uniform(0.85, 1.3) for _ in range(round(Lu / 1.05))]
    k = Lu / sum(ws)
    x = 0.0
    for w in ws:
        a, c = x, x + w * k
        x = c
        jz = rng.uniform(0.2, 1.6)
        b.box(a + 0.02, 0.0, jz, c - 0.02, 0.2, jz + Lv - 0.04, m, 0.03, rot=(rng.gauss(0, 0.004), rng.gauss(0, 0.003), 0))
        jz = rng.uniform(0.3, 1.8)
        b.box(a - 0.14, -0.12, jz, a + 0.14, 0.0, jz + Lv - 0.04, m, 0.03, rot=(0, rng.gauss(0, 0.003), 0))
    return b


def tile_deck(name, m, Lu, Lv):
    """Deck and floor planks lying flat, running along v, with butt joints here and there."""
    b = B('TileSrc_' + name)
    ws = [rng.uniform(0.8, 1.15) for _ in range(round(Lu / 0.97))]
    k = Lu / sum(ws)
    x = 0.0
    for w in ws:
        a, c = x, x + w * k
        x = c
        y0 = rng.uniform(0.0, Lv)
        js, y = [y0], y0
        while True:
            y += rng.uniform(6.0, 14.0)
            if y > y0 + Lv - 2.0:
                break
            js.append(y)
        for p, q in zip(js, js[1:] + [y0 + Lv]):
            top = max(-0.012, min(0.012, rng.gauss(0, 0.01)))
            b.box(a + 0.03, p + 0.02, -0.2, c - 0.03, q - 0.02, top, m, 0.035, rot=(rng.gauss(0, 0.004), rng.gauss(0, 0.006), 0))
    return b


def tile_tin(name, m, U, V, pitch=0.42, amp=0.075):
    """One corrugated sheet lying flat, ridges along v (down the roof), U x V plus a margin."""
    b = B('TileSrc_' + name)
    steps = int((U + 1.0) / pitch * 8)
    verts = []
    for i in range(steps + 1):
        x = -0.5 + (U + 1.0) * i / steps
        h = amp * math.sin(2 * PI * x / pitch)
        verts += [(x, -0.5, h), (x, V + 0.5, h)]
    b.raw(verts, [(2 * i, 2 * i + 2, 2 * i + 3, 2 * i + 1) for i in range(steps)], m)
    return b


# ------------------------------------------------------------------ kit sheet (the pieces on their own)


def kit_sheet(Y):
    wood = dict(wall=MAT['wood_v'], batten=MAT['wood_v'], trim=MAT['brown_v'])
    sun = dict(wall=MAT['sal_h'], trim=MAT['sal_v'], door=MAT['brown_v'], run=(60.0, 60.0))
    red = dict(wall=MAT['red_h'], trim=MAT['brown_v'], door=MAT['brown_v'])
    grey = dict(wall=MAT['wood_h'], trim=MAT['brown_v'])
    bri = dict(wall=MAT['brick'], trim=MAT['brown_v'], door=MAT['brown_v'])
    stu = dict(wall=MAT['stucco'], trim=MAT['brown_v'])
    rows = [
        ('Wall_BB_Plain', 'bb', 'plain', wood, None), ('Wall_BB_Window', 'bb', 'window', wood, None),
        ('Wall_BB_Shop', 'bb', 'shop', wood, None), ('Wall_BB_Door', 'bb', 'door', wood, 'plank'),
        ('Wall_Lap_Window', 'lap', 'window', sun, None), ('Wall_Lap_Shop', 'lap', 'shop', sun, None),
        ('Wall_Lap_Batwing', 'lap', 'door', sun, 'batwing'), ('Wall_LapGrey_Door', 'lap', 'door', grey, 'plank'),
        ('Wall_LapRed_Window', 'lap', 'tall', red, 'bars'),
        ('Wall_Brick_Plain', 'brick', 'plain', bri, None), ('Wall_Brick_Window', 'brick', 'tall', bri, 'bars'),
        ('Wall_Brick_Door', 'brick', 'door', bri, 'glazed'), ('Wall_Stucco_Barred', 'stucco', 'barred', stu, None),
    ]
    spans = {}
    x = 0.0
    for name, style, kind, mats, variant in rows:
        if style in ('brick', 'stucco') and 'wood' not in spans:
            spans['wood'] = (0.0, x - 3.0)
            x += 40.0
            start = x
        module('Kit_' + name, 'Kit', style, kind, mats, x, 8.0, 0.0, DECK, STORY, variant, False)
        x += 11.0
    spans['masonry'] = (start, x - 3.0)
    for b in PIECES:
        if b.name.startswith('Kit_Wall'):
            b.V = [(v[0], v[1] + Y, v[2]) for v in b.V]
    base = piece('Kit_Bases', 'KitBase')   # a floor under each piece so nothing floats
    for a, c in spans.values():
        x0 = a
        while x0 < c:
            base.box(x0 - 0.5, Y - 2.5, 0.0, x0 + 8.5, Y + 1.0, DECK, MAT['brown_h'], 0.05)
            x0 += 11.0
    return spans


def kit_parts(Y, x=0.0):
    for name, roof, brace, size, back in (('Kit_Porch_Tin_Diag', 'tin', 'diag', 0.72, 'wood_v'),
                                          ('Kit_Porch_Plank_Diag', 'plank', 'diag', 0.72, 'sal_h'),
                                          ('Kit_Porch_Plank_Plain', 'plank', 'none', 0.6, 'wood_h')):
        b = piece(name, 'Kit')
        with b.at(x, Y, 0):
            porch(b, 0, 8, 8.0, [0.4, 7.6], 11.0, 12.6, roof, brace, size)
            boardwalk(b, 0, 8, 8.0)
            b.box(0, 0, 0, 8, 0.4, 13.0, MAT[back], 0.05)
        x += 13
    b = piece('Kit_Railing', 'Kit')
    with b.at(x, Y, 0):
        boardwalk(b, 0, 10, 4.0)
        railing(b, 0.4, 9.6, -3.6, DECK, [(4.0, 6.0)])
    x += 14
    b = piece('Kit_FalseFront_Arched', 'Kit')
    with b.at(x, Y, 4.0):
        ka = arch_fn(2.0, 14.0, 4.5, 6.5)
        wall(b, 'lap', 0, 16, 0.0, lambda xx: ka(xx) if 2.0 <= xx <= 14.0 else 4.0, [], dict(wall=MAT['sal_h'], run=(60.0, 60.0)))
        b.box(-0.2, -0.3, -4.0, 16.2, 0.6, 0.0, MAT['brown_h'], 0.05)
    x += 20
    b = piece('Kit_FalseFront_Boxed', 'Kit')
    with b.at(x, Y, 4.0):
        segs = [(0, 4, 4.0), (4, 12, 6.0), (12, 16, 4.0)]
        for a, c, tt in segs:
            wall(b, 'lap', a, c, 0.0, tt, [], dict(wall=MAT['sal_h']))
        boxed_front(b, 0.0, segs, MAT['sal_h'])
        b.box(-0.2, -0.3, -4.0, 16.2, 0.6, 0.0, MAT['brown_h'], 0.05)
    x += 20
    b = piece('Kit_Parapet_Brick', 'Kit')
    with b.at(x, Y, 4.0):
        for a, c, tt in ((0, 5, 3.5), (5, 11, 5.0), (11, 16, 3.5)):
            wall(b, 'brick', a, c, 0.0, tt, [], dict(wall=MAT['brick']))
            b.box(a, -0.22, tt - 1.35, c, 0.62, tt - 0.85, MAT['brick'], 0.02)
            b.box(a, -0.12, tt, c, 0.7, tt + 0.3, MAT['brick'], 0.03)
        b.box(-0.2, -0.3, -4.0, 16.2, 0.6, 0.0, MAT['brick'], 0.0)
    x += 20
    b = piece('Kit_SignBoard', 'Kit')   # framed board; the lettering is a separate decal
    b.box(x + 1.0, Y + 0.0, 0.0, x + 1.5, Y + 0.5, 7.0, MAT['brown_v'], 0.05)
    b.box(x + 11.5, Y + 0.0, 0.0, x + 12.0, Y + 0.5, 7.0, MAT['brown_v'], 0.05)
    sign_board(b, x + 0.8, x + 12.2, 3.6, 7.6, 'DUSTWATER', 'ROCKEB.TTF', MAT['brown_h'], MAT['cream'], MAT['dark_v'], y=Y - 0.42, letter=0.5)
    x += 16
    b = piece('Kit_Stairs', 'Kit')
    with b.at(x, Y - 6.0, 0):
        stairs(b, 0.0, 6.0, 0.0, 0.0, 6.0)
    x += 10
    b = piece('Kit_Roof_Shingle', 'Kit')
    with b.at(x, Y, 0):
        tp = math.tan(math.radians(35))
        ridge = shingle_roof(b, 0, 12, -1.0, 9.0, 6.0, 35)
        wall(b, 'bb', 0, 12, 0.0, lambda xx: 6.0 + tp * (6.0 - abs(xx - 6.0)), [], dict(wall=MAT['brown_v']))
        rake_boards(b, 6.0, 6.0, 6.0, ridge, -1.1, 35, MAT['brown_h'])
        stovepipe(b, 8.5, 5.0, ridge - tp * 2.5 - 0.15, 3.5)
    x += 18
    b = piece('Kit_Props', 'Kit')
    with b.at(x, Y, 0):
        barrel(b, 1.0, -2.0)
        crate(b, 3.0, -3.0)
        trough(b, 7.0, -4.0)
        hitch_rail(b, 1.0, -7.5, 8.0)
        bench(b, 14.5, -4.0, 4.5)
        lantern(b, 13.0, -1.0, 4.0)
        stovepipe(b, 18.5, -1.0, 0.0, 4.0)
    x += 24
    sc = piece('Kit_People', 'Scale')
    figure(sc, x - 3.0, Y - 3.0, 0.0, 0.3)
    return x

# ------------------------------------------------------------------ lights, camera, render


def setup_render():
    sc = SC
    sc.render.engine = 'CYCLES'
    prefs = bpy.context.preferences.addons['cycles'].preferences
    for t in ('CUDA',):   # OptiX kernels fail to compile on the GTX 1060 here
        try:
            prefs.compute_device_type = t
            prefs.get_devices()
            for d in prefs.devices:
                d.use = d.type != 'CPU'
            sc.cycles.device = 'GPU'
            break
        except Exception:
            continue
    sc.cycles.samples = 24 if QUICK else 96
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 6
    sc.render.resolution_percentage = 50 if QUICK else 100
    try:
        sc.view_settings.view_transform = 'AgX'
        sc.view_settings.look = 'AgX - Medium High Contrast'
    except Exception:
        pass
    w = bpy.data.worlds.new('Sky')
    sc.world = w
    w.use_nodes = True
    t = NT(w)
    sky = t.n('ShaderNodeTexSky')
    sky.sky_type = 'SINGLE_SCATTERING'
    sky.sun_disc = False
    sky.sun_elevation = math.radians(38)
    sky.sun_rotation = math.radians(210)
    bg = t.N['Background']
    t.ln(S(sky, 'Color', True), S(bg, 'Color'))
    S(bg, 'Strength').default_value = 0.15
    sun = bpy.data.lights.new('Sun', 'SUN')
    sun.energy = 6.5
    sun.angle = math.radians(0.6)
    sun.color = (1.0, 0.92, 0.8)
    so = bpy.data.objects.new('Sun', sun)
    so.rotation_euler = (math.radians(50), 0, math.radians(-58))   # raking from the left so boards cast shadows
    COLL.objects.link(so)
    hills()
    me = bpy.data.meshes.new('Ground')
    me.from_pydata([(-1300, -1300, 0), (1500, -1300, 0), (1500, 1700, 0), (-1300, 1700, 0)], [], [(0, 1, 2, 3)])
    me.materials.append(MAT['sand'])
    g = bpy.data.objects.new('Ground', me)
    COLL.objects.link(g)
    cd = bpy.data.cameras.new('Cam')
    cam = bpy.data.objects.new('Cam', cd)
    COLL.objects.link(cam)
    sc.camera = cam
    return cam


def hills():
    """A low ring of desert ridges far away so the horizon isn't empty."""
    seg, verts, faces = 160, [], []
    cx, cy = 100.0, 300.0
    for k in range(seg):
        a = 2 * PI * k / seg
        r0, r1 = 1150.0, 1500.0
        h = 35 + 90 * max(0.0, noise.noise(Vector((math.cos(a) * 3, math.sin(a) * 3, 0.5))) + 0.35) + 25 * noise.noise(Vector((math.cos(a) * 11, math.sin(a) * 11, 2.0)))
        verts += [(cx + r0 * math.cos(a), cy + r0 * math.sin(a), -2.0), (cx + (r0 + 160) * math.cos(a), cy + (r0 + 160) * math.sin(a), max(4.0, h)),
                  (cx + r1 * math.cos(a), cy + r1 * math.sin(a), max(4.0, h * 0.8))]
    for k in range(seg):
        j = (k + 1) % seg
        faces += [(3 * k, 3 * j, 3 * j + 1, 3 * k + 1), (3 * k + 1, 3 * j + 1, 3 * j + 2, 3 * k + 2)]
    me = bpy.data.meshes.new('Hills')
    me.from_pydata(verts, [], faces)
    me.materials.append(plain('Hills', '#b79f86', 0.95, bump=0.0, scale=0.01, var='#a58f7a'))
    COLL.objects.link(bpy.data.objects.new('Hills', me))


def shoot(cam, name, loc, target, lens=35, res=(1600, 1000), ortho=None, hide=(), sun=None):
    """sun: (tilt from straight down, turn) in degrees for this shot only; the cutaways use a high sun so the
    walls don't shade half the floor."""
    if ONLY and name not in ONLY:
        return
    so = bpy.data.objects['Sun']
    keep = so.rotation_euler.copy()
    if sun:
        so.rotation_euler = (math.radians(sun[0]), 0, math.radians(sun[1]))
    cam.location = Vector(loc)
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
    cam.data.type = 'ORTHO' if ortho else 'PERSP'
    if ortho:
        cam.data.ortho_scale = ortho
    cam.data.lens = lens
    cam.data.clip_end = 2000
    for ob in bpy.data.objects:
        if ob.type == 'MESH':   # kit sheets on plain ground and out of the building shots; cutaways drop the named pieces
            kit = name.startswith('kit')
            ob.hide_render = (ob.name == 'Hills' and kit) or (ob.name.startswith('Kit_') and not kit) or any(ob.name.startswith(p) for p in hide)
    SC.render.resolution_x, SC.render.resolution_y = res
    SC.render.filepath = os.path.join(OUT, name + '.png')
    bpy.ops.render.render(write_still=True)
    so.rotation_euler = keep
    print('RENDERED', name)


def tri_count(ob):
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)


def main():
    global OPEN_DOORS
    build_materials()
    OPEN_DOORS = EXPORT
    # the four sample buildings in a row (lined up for review, not the town layout)
    gunsmith(0.0)
    saloon(46.0)
    bank(112.0)
    jail(162.0)
    # the six of round 7, approved for the game 12-03 (same row)
    new_materials()
    general_store(214.0)
    tailor(274.0)
    saddlery(318.0)
    hotel(362.0)
    house(422.0)
    barn(466.0)
    # round 9, approved for the game 12-03: the Brand Forge, the Noon Bell Chapel, the railway
    round9_materials()
    forge(540.0)
    chapel(600.0)
    if EXPORT:   # the railway as separate models: depot, halt and train where the review scene had them, one track segment
        depot(720.0, 'DUSTWATER')
        halt(1010.0, 'RELAY')
        train(906.3, TRACK_Y)
        track_segment(0.0, TRACK_Y)
    else:
        station_scene()
    if EXPORT:   # tools/buildings/rbx_export.py: textures, UVs, z-fight check, one .glb per building
        sys.dont_write_bytecode = True
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import rbx_export
        rbx_export.run(globals(), OUT)
        return
    KY, PX = 420.0, 300.0          # kit rows far behind the street; the parts row sits off to the side, out of the wall shots
    spans = kit_sheet(KY)
    parts_end = kit_parts(KY, PX)
    stats = {}
    for b in PIECES:
        ob = b.build()
        stats[b.name] = dict(group=b.group, tris=tri_count(ob))
    for ob in bpy.data.objects:
        if ob.type == 'MESH' and ob.name.endswith('_Text'):
            stats[ob.name] = dict(group=ob.name.split('_')[0], tris=tri_count(ob))
    with open(os.path.join(OUT, 'stats.json'), 'w') as f:
        json.dump(stats, f, indent=1)
    cam = setup_render()
    shoot(cam, 'street', (101, -140, 11.0), (101, 0, 15.0), 22, (1900, 760))
    shoot(cam, 'gunsmith', (-12, -40, 6.5), (16, 0, 11), 32)
    shoot(cam, 'saloon', (50, -72, 8.5), (74, 0, 16.5), 28)
    shoot(cam, 'saloon_cut', (34, -44, 66), (76, 30, 0), 28, hide=SALOON_CUT)
    shoot(cam, 'saloon_door', (64, -27, 5.5), (74, 0, 8.0), 34)
    shoot(cam, 'bank', (116, -50, 7), (132, 0, 13), 30)
    shoot(cam, 'jail', (184, -50, 6.5), (186, 0, 10.5), 30)
    shoot(cam, 'detail', (5.0, -19.0, 5.2), (13.5, -2.0, 6.6), 38)
    def inside(name, cx, cy, depth, hide, z0=0.0, lens=36.0):   # roof (and front) off, looking down into the rooms
        d = (depth + 8.0) / 0.9 * lens / 36.0 * 1.25            # frames the whole depth of the plan, with a margin
        shoot(cam, name, (cx - d * 0.12, cy - d * 0.5, z0 + d * 0.88), (cx, cy, z0), lens, hide=hide, sun=(14, -40))
    cut = lambda g, *more: tuple(f'{g}_{p}' for p in ('Roof', 'Parapet', 'Trim', 'Porch', 'S0') + more)
    shoot(cam, 'street_new', (312, -150, 12.0), (312, 0, 17.0), 22, (1900, 760))
    shoot(cam, 'backlot', (452, -100, 9.0), (466, 0, 12.0), 26)
    shoot(cam, 'general', (200, -62, 8.0), (240, 0, 12.5), 30)
    inside('general_inside', 238, 24, 48, cut('GeneralStore'))
    shoot(cam, 'general_aisle', (238, 3.0, 6.3), (238, 40, 4.5), 22, hide=('GeneralStore_Roof',))
    shoot(cam, 'tailor', (262, -46, 7.0), (290, 0, 14.0), 30)
    inside('tailor_inside', 290, 20, 40, cut('Tailor'))
    shoot(cam, 'saddlery', (306, -42, 6.5), (334, 0, 10.5), 32)
    inside('saddlery_inside', 334, 20, 40, cut('Saddlery'))
    shoot(cam, 'saddle', (319, -15, 5.0), (322.5, -3.6, 3.6), 45, (1200, 900))
    shoot(cam, 'hotel', (362, -92, 12.0), (390, 0, 17.0), 26)
    inside('hotel_ground', 386, 26, 52, cut('Hotel', 'S1', 'U', 'Floor2', 'Ceiling', 'FitU', 'PeopleU'))
    inside('hotel_upper', 386, 26, 52, cut('Hotel', 'S1', 'Ceiling'), z0=14.3)
    shoot(cam, 'house', (418, -44, 7.0), (440, 0, 9.5), 30)
    inside('house_inside', 438, 20, 40, cut('House'))
    shoot(cam, 'barn', (450, -58, 8.0), (488, 0, 14.0), 30)
    inside('barn_inside', 486, 24, 48, ('Barn_Roof', 'Barn_Front', 'Barn_Hood', 'Barn_Cupola', 'Barn_Loft', 'Barn_FitLoft'))
    shoot(cam, 'barn_aisle', (486, -9.0, 7.5), (486, 30, 7.0), 24, hide=('Barn_Roof', 'Barn_Hood', 'Barn_Cupola'))
    shoot(cam, 'barn_back', (540, 92, 12.0), (486, 24, 13.0), 30)
    # round 9
    shoot(cam, 'forge', (526, -62, 10.0), (562, 10, 15.0), 26)
    inside('forge_inside', 560, 20, 40, ('Forge_Roof', 'Forge_Monitor', 'Forge_Stack', 'Forge_Front', 'Forge_Doors', 'Forge_Trim',
                                         'Forge_Shop', 'Forge_Porch'))
    shoot(cam, 'forge_hearth', (559, 12.0, 7.5), (551.5, 36, 4.0), 24, hide=('Forge_Roof', 'Forge_Monitor'))
    shoot(cam, 'chapel', (578, -80, 16.0), (614, 10, 25.0), 26)
    inside('chapel_inside', 614, 22, 44, ('Chapel_Roof', 'Chapel_Front', 'Chapel_Tower', 'Chapel_Belfry', 'Chapel_Bell', 'Chapel_Cross', 'Chapel_BelfryRoof', 'Chapel_PorchRoof',
                                          'Chapel_Porch', 'Chapel_Door', 'Chapel_TowerFloors', 'Chapel_TowerLadders', 'Chapel_Loft', 'Chapel_Board', 'Chapel_PeopleBelfry',
                                          'Chapel_PeopleLoft'))
    shoot(cam, 'chapel_loft', (620, 41, 9.5), (612, 8, 14.0), 22, hide=('Chapel_Roof',))
    shoot(cam, 'chapel_belfry', (590, -22, 47.0), (614, 7, 39.5), 30)
    shoot(cam, 'station', (708, -128, 98.0), (772, -5, 3.0), 26, (1900, 900))
    shoot(cam, 'depot_front', (702, -78, 30.0), (756, -2, 6.0), 28, hide=('Train_', 'Track_Poles'))
    shoot(cam, 'depot', (698, -7.0, 6.2), (746, -0.5, 8.5), 22)
    shoot(cam, 'depot_inside', (752, -36, 62.0), (752, 11, 0.0), 30, hide=('Depot_Roof', 'Depot_S0', 'Depot_Office', 'Depot_Bay',
                                                                            'Depot_Express', 'Depot_Trim', 'Depot_OrderBoard', 'Depot_Sign', 'Train_'),
          sun=(14, -40))
    shoot(cam, 'train', (926, -60, 9.0), (878, -19.5, 10.0), 30)
    shoot(cam, 'train_side', (798, -180, 12.0), (798, 0, 12.0), 35, (2400, 560), ortho=232, hide=('Track_Poles', 'Depot'))
    shoot(cam, 'loco', (924, -50, 15.0), (884, -19.5, 10.5), 32, hide=('Track_Poles',))
    shoot(cam, 'loco_side', (880, -120, 12.0), (880, 0, 12.0), 35, (1800, 820), ortho=60, hide=('Track_Poles', 'Depot'))
    shoot(cam, 'cars_inside', (757, -44, 100.0), (757, -19.5, 4.0), 26, (1900, 760), hide=('Train_CarRoof',), sun=(14, -40))
    shoot(cam, 'halt', (1010, -62, 9.0), (1030, -6, 7.0), 28)
    def fit(name, a, c, y, zc, lens, res):
        cx = (a + c) / 2
        d = (c - a + 6) * lens / 36.0 * 1.04
        shoot(cam, name, (cx - d * 0.22, y - d, zc + d * 0.07), (cx, y, zc), lens, res)
    fit('kit_walls_wood', *spans['wood'], KY, 7.0, 70, (1900, 600))
    fit('kit_walls_masonry', *spans['masonry'], KY, 7.0, 70, (1900, 720))
    fit('kit_parts', PX - 2.0, parts_end, KY, 6.5, 62, (1900, 560))


main()
