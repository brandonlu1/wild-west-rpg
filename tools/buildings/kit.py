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
BLEACH = '#a19a8e'   # sun-bleached grey that every exposed board drifts toward


def wood(name, axis, tones, paint=None, cover=0.55, rough=0.86, dirt=True):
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
    tone = mth(t, 'MULTIPLY_ADD', r, 0.6, mth(t, 'MULTIPLY', g1, 0.4))
    col = ramp(t, tone, tones)
    bl = tex_noise(t, mapping(t, v, tuple(c * 0.25 for c in sc)), 1.0, 5, 0.6, 0.5)
    bleach = ramp(t, mth(t, 'MULTIPLY_ADD', r, 0.35, mth(t, 'MULTIPLY', bl, 0.65)), [(0, grey(0.0)), (0.42, grey(0.15)), (0.7, grey(0.75))])
    col = mix(t, bleach, col, lin(BLEACH))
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
    S(br, 'Color1').default_value = lin('#6e3427')
    S(br, 'Color2').default_value = lin('#8c4c3a')
    S(br, 'Mortar').default_value = lin('#a39478')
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
    )

# ------------------------------------------------------------------ geometry builder


class B:
    """Collects boxes, lathes, prisms and raw faces into one object (one kit piece)."""

    def __init__(s, name):
        s.name = name
        s.V, s.F, s.FM, s.FR, s.mats = [], [], [], [], []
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

    def raw(s, verts, faces, mat, r=None):
        r = rng.random() if r is None else r
        base = len(s.V)
        for v in verts:
            s.V.append(tuple(s.M @ Vector(v)))
        i = s.mi(mat)
        for f in faces:
            s.F.append([base + k for k in f])
            s.FM.append(i)
            s.FR.append(r)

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
        bv = min(bev, 0.3 * min(sx, sy, sz))
        if bv > 0.004:
            bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bv, segments=1, affect='EDGES', profile=0.5)
        if rot:
            bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Euler(rot, 'XYZ').to_matrix())
        bmesh.ops.translate(bm, verts=bm.verts, vec=((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2))
        bm.verts.index_update()
        s.raw([v.co.copy() for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces], mat, r)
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

    def lathe(s, c, prof, mat, seg=10, axis='Z', r=None):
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
        s.raw([R @ v + Vector(c) for v in verts], faces, mat, r)

    def prism(s, pts, plane, d0, d1, mat, r=None):
        """Extrude a 2D outline. plane 'xz': (u,v)->(u,d,v); 'yz': (u,v)->(d,u,v)."""
        n = len(pts)
        def P(u, v, d):
            return (u, d, v) if plane == 'xz' else (d, u, v)
        verts = [P(u, v, d0) for u, v in pts] + [P(u, v, d1) for u, v in pts]
        faces = [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))]
        for i in range(n):
            j = (i + 1) % n
            faces.append((i, j, n + j, n + i))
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
        a = me.attributes.new('rand', 'FLOAT', 'FACE')
        a.data.foreach_set('value', s.FR)
        me.update()
        ob = bpy.data.objects.new(s.name, me)
        COLL.objects.link(ob)
        return ob


PIECES = []      # (object, group) for the stats table


def piece(name, group):
    b = B(name)
    b.group = group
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


def wall_lap(b, x0, x1, zb, top, holes, m, row=0.85):
    """Horizontal lapped boards, staggered butt joints, bottom edge kicked out."""
    tf = topfn(top)
    z = zb + 0.12
    while True:
        z1 = z + row + 0.1
        xs = [x0 + i * 0.25 for i in range(int((x1 - x0) / 0.25) + 1)]
        runs, cur = [], None
        for x in xs:
            ok = tf(x) >= z + row * 0.6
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
                p = s0
                while p < s1 - 0.05:
                    q = min(s1, p + rng.uniform(4.5, 9.0))
                    if s1 - q < 1.5:
                        q = s1
                    zt = min(z1, min(tf(p + 0.1), tf((p + q) / 2), tf(q - 0.1)))
                    b.box(p + 0.015, 0.0, z, q - 0.015, 0.17, zt, m, 0.03, rot=(-0.05 + rng.gauss(0, 0.008), 0, rng.gauss(0, 0.002)))
                    p = q
        z += row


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


def wall(b, style, x0, x1, zb, top, holes, mats):
    if style == 'bb':
        wall_bb(b, x0, x1, zb, top, holes, mats['wall'], mats.get('batten'))
    elif style == 'lap':
        wall_lap(b, x0, x1, zb, top, holes, mats['wall'])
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


def casing_stone(b, h, m, sill=True):
    x0, x1, z0, z1 = h
    b.box(x0 - 0.65, -0.18, z1, x1 + 0.65, 0.2, z1 + 1.05, m, 0.05)
    xc = (x0 + x1) / 2
    b.box(xc - 0.45, -0.28, z1 - 0.1, xc + 0.45, 0.2, z1 + 1.3, m, 0.05)
    if sill:
        b.box(x0 - 0.45, -0.42, z0 - 0.4, x1 + 0.45, 0.2, z0, m, 0.05)


def casing(b, style, h, mats, sill=True):
    {'bb': casing_wood, 'lap': casing_wood, 'stucco': casing_timber, 'brick': casing_stone}[style](b, h, mats['trim'], sill)

# ------------------------------------------------------------------ inserts: windows and doors


def interior(b, h, depth=3.0):
    x0, x1, z0, z1 = h
    b.open_box(x0, x1, 0.6, depth, z0, z1, MAT['dark'])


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
    interior(b, h)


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
    interior(b, h)


def door_frame(b, h, mf):
    x0, x1, z0, z1 = h
    b.box(x0, 0.0, z0, x0 + 0.25, 0.6, z1, mf, 0.02)
    b.box(x1 - 0.25, 0.0, z0, x1, 0.6, z1, mf, 0.02)
    b.box(x0, 0.0, z1 - 0.25, x1, 0.6, z1, mf, 0.02)
    b.box(x0 - 0.1, -0.15, z0 - 0.12, x1 + 0.1, 0.6, z0 + 0.02, MAT['brown_h'], 0.03)


def strap(b, x0, z, length, y, side=1):
    b.box(x0, y - 0.08, z - 0.13, x0 + side * length, y, z + 0.13, MAT['iron'], 0.02)
    b.lathe((x0 + side * length, y - 0.04, z), [(0.0, -0.04), (0.2, -0.04), (0.2, 0.04), (0.0, 0.04)], MAT['iron'], 10, 'Y')
    for k in range(3):
        b.lathe((x0 + side * (0.4 + k * length / 3.2), y - 0.1, z), [(0.0, 0.0), (0.06, 0.0), (0.05, 0.05), (0.0, 0.07)], MAT['iron'], 6, 'Y')


def door_plank(b, h, mf, mleaf):
    x0, x1, z0, z1 = h
    door_frame(b, h, mf)
    lx0, lx1 = x0 + 0.25, x1 - 0.25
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
    interior(b, h)


def batwings(b, h, mf, mleaf):
    x0, x1, z0, z1 = h
    door_frame(b, h, mf)
    interior(b, h, 4.0)
    xm = (x0 + x1) / 2
    for a, c, side in ((x0 + 0.3, xm - 0.04, 1), (xm + 0.04, x1 - 0.3, -1)):
        lo, hi = z0 + 1.9, z0 + 6.3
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


def door_iron(b, h, mf):
    x0, x1, z0, z1 = h
    door_frame(b, h, mf)
    xm = (x0 + x1) / 2
    for a, c in ((x0 + 0.25, xm - 0.03), (xm + 0.03, x1 - 0.25)):
        b.box(a, 0.25, z0 + 0.03, c, 0.45, z1 - 0.25, MAT['iron'], 0.03)
        for (p0, q0, p1, q1) in ((a, z0, a + 0.35, z1 - 0.25), (c - 0.35, z0, c, z1 - 0.25), (a, z1 - 0.6, c, z1 - 0.25), (a, z0 + 0.03, c, z0 + 0.4), (a, z0 + 4.0, c, z0 + 4.35)):
            b.box(p0, 0.17, q0, p1, 0.26, q1, MAT['iron'], 0.02)
        for zz in [z0 + 0.25 + k * 0.6 for k in range(int((z1 - z0 - 0.6) / 0.6))]:
            for xx in (a + 0.17, c - 0.17):
                b.lathe((xx, 0.17, zz), [(0, 0), (0.07, 0), (0.05, -0.05), (0, -0.06)], MAT['iron'], 6, 'Y')
        b.lathe(((c if a < xm else a) + (-0.55 if a < xm else 0.55), 0.12, z0 + 4.6), [(0.3, -0.04), (0.38, 0), (0.3, 0.04), (0.22, 0)], MAT['brass'], 12, 'Y')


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


def window_barred(b, h, mf):
    x0, x1, z0, z1 = h
    interior(b, h, 2.4)
    n = int((x1 - x0) / 0.45)
    for i in range(1, n):
        x = x0 + (x1 - x0) * i / n
        b.lathe((x, 0.3, z0 - 0.1), [(0.0, 0.0), (0.075, 0.0), (0.075, z1 - z0 + 0.2), (0.0, z1 - z0 + 0.2)], MAT['iron'], 8)
    for z in (z0 + (z1 - z0) * 0.3, z0 + (z1 - z0) * 0.7):
        b.box(x0, 0.18, z - 0.1, x1, 0.24, z + 0.1, MAT['iron'], 0.01)


def shutters(b, h, open_=True):
    x0, x1, z0, z1 = h
    w = (x1 - x0) / 2 - 0.15
    for a in ((x0 - w - 0.1, x0 - 0.1), (x1 + 0.1, x1 + w + 0.1)):
        p, q = a
        b.box(p, -0.32, z0, q, -0.22, z1, MAT['iron'], 0.02)
        for (p0, q0, p1, q1) in ((p, z0, p + 0.25, z1), (q - 0.25, z0, q, z1), (p, z0, q, z0 + 0.25), (p, z1 - 0.25, q, z1), (p, (z0 + z1) / 2 - 0.12, q, (z0 + z1) / 2 + 0.12)):
            b.box(p0, -0.38, q0, p1, -0.3, q1, MAT['iron'], 0.01)
        for zz in (z0 + 1.0, z1 - 1.0):
            b.box(p - 0.1, -0.24, zz - 0.15, q + 0.1, 0.0, zz + 0.15, MAT['iron'], 0.01)


def window_shuttered(b, h, mf):
    window_sash(b, h, mf, (1, 2))
    shutters(b, h)


# ------------------------------------------------------------------ story modules
# A module is one 4- or 8-stud bay of one story: its wall, its opening, its casing.

OPEN = {   # opening rectangle relative to the module: (x offset from centre, half width, z0, z1) from the story floor
    'window': (1.8, 4.2, 10.2), 'shop': (3.2, 2.4, 9.0), 'door': (3.0, 0.0, 9.0), 'barred': (2.0, 5.2, 9.6),
    'shutter': (2.0, 2.6, 10.4), 'tall': (1.8, 3.4, 10.4),
}


def module(name, group, style, kind, mats, x0, w, zb, floor, top, variant=None, lace=False):
    """Build one story module as two pieces: the wall (with casing) and its insert."""
    bw = piece(name, group)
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
        bi = piece(name + '_' + (variant or kind), group)
        mf = mats['trim']
        if kind == 'window':
            window_sash(bi, hole, mf, lace=lace)
        elif kind == 'tall':
            window_sash(bi, hole, mf, (1, 2), lace=lace)
        elif kind == 'shop':
            window_shop(bi, hole, mf)
        elif kind == 'barred':
            window_barred(bi, hole, mf)
        elif kind == 'shutter':
            window_shuttered(bi, hole, mf)
        elif kind == 'door':
            v = variant or 'plank'
            if v == 'plank':
                door_plank(bi, hole, mf, MAT['dark_v'])
            elif v == 'glazed':
                door_glazed(bi, hole, mf, mats.get('door', MAT['green_v']))
            elif v == 'batwing':
                batwings(bi, hole, mf, mats.get('door', MAT['brown_v']))
            elif v == 'iron':
                door_iron(bi, hole, mf)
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
    for a, c in board_layout(x0, x1, [], 0.65, 0.92):
        y0 = -depth + rng.uniform(0.0, 0.12)
        if rng.random() < 0.07:
            y0 += rng.uniform(0.3, 1.2)
        b.box(a + 0.03, y0, DECK - 0.2 + rng.gauss(0, 0.015), c - 0.03, -0.02, DECK + rng.gauss(0, 0.015), MAT['deck'], 0.035,
              rot=(rng.gauss(0, 0.004), rng.gauss(0, 0.01), 0))
    b.box(x0, -depth - 0.12, 0.0, x1, -depth + 0.2, DECK - 0.2, MAT['brown_h'], 0.04)
    for yy in (-depth + 1.5, -1.5):
        b.box(x0, yy - 0.3, 0.0, x1, yy + 0.3, DECK - 0.2, MAT['brown_h'], 0.03)
    for sx0, sx1 in steps:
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


def porch(b, x0, x1, depth, posts, beam_z=11.0, wall_z=12.7, roof='tin', brace='diag'):
    yb = -depth + 0.4
    for px in posts:
        post(b, px, yb, DECK, beam_z, MAT['brown_v'])
        for side in (-1, 1):
            if (side < 0 and px - 1.0 < x0) or (side > 0 and px + 1.0 > x1):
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
    x = x0 + 0.2
    while x < x1:
        b.beam((x, 0.0, wall_z - 0.25), (x, eave_y + 0.2, z_eave - 0.25), 0.28, 0.5, MAT['brown_y'])
        x += 2.0
    b.box(x0, -0.35, wall_z - 1.1, x1, 0.0, wall_z - 0.5, MAT['brown_h'], 0.04)   # ledger
    if roof == 'tin':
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
    b.raw(verts, [(2 * i, 2 * i + 2, 2 * i + 3, 2 * i + 1) for i in range(steps)], m)


BALUSTER = [(0.17, 0), (0.17, 0.22), (0.1, 0.3), (0.12, 0.55), (0.2, 0.95), (0.2, 1.15), (0.1, 1.6), (0.085, 2.05), (0.13, 2.3), (0.11, 2.5), (0.17, 2.55), (0.17, 2.7)]
FINIAL = [(0.0, 0.0), (0.22, 0.0), (0.22, 0.12), (0.12, 0.2), (0.14, 0.32), (0.3, 0.5), (0.32, 0.66), (0.26, 0.82), (0.12, 0.95), (0.0, 1.0)]


def balcony(b, x0, x1, depth, posts, floor=STORY):
    yb = -depth + 0.4
    for px in posts:
        post(b, px, yb, DECK, floor + 3.6, MAT['brown_v'])
        b.lathe((px, yb, floor + 3.6), FINIAL, MAT['brown_v'], 12)
        for side in (-1, 1):
            if (side < 0 and px - 1.0 < x0) or (side > 0 and px + 1.0 > x1):
                continue
            bracket_curved(b, px + side * 0.36, yb, floor - 1.05, side, MAT['brown_v'], 1.5)
    b.box(x0 - 0.3, yb - 0.42, floor - 1.05, x1 + 0.3, yb + 0.42, floor - 0.1, MAT['brown_h'], 0.06)
    x = x0 + 0.4
    while x < x1:
        b.box(x - 0.18, -depth + 0.4, floor - 1.0, x + 0.18, -0.1, floor - 0.3, MAT['brown_y'], 0.03)
        x += 2.0
    for a, c in board_layout(x0 - 0.2, x1 + 0.2, [], 0.65, 0.92):
        b.box(a + 0.03, -depth + 0.05, floor - 0.3, c - 0.03, -0.02, floor + 0.02 + rng.gauss(0, 0.01), MAT['deck'], 0.03)
    b.box(x0 - 0.3, -depth - 0.12, floor - 1.1, x1 + 0.3, -depth + 0.1, floor + 0.15, MAT['brown_h'], 0.04)
    ps = sorted(posts)
    for p, q in zip(ps, ps[1:]):
        a, c = p + 0.36, q - 0.36
        b.box(a, yb - 0.25, floor + 2.75, c, yb + 0.25, floor + 3.15, MAT['brown_h'], 0.06)
        b.box(a, yb - 0.2, floor + 0.15, c, yb + 0.2, floor + 0.45, MAT['brown_h'], 0.04)
        n = max(1, int((c - a) / 0.62))
        for k in range(n):
            xx = a + (c - a) * (k + 0.5) / n
            b.lathe((xx, yb, floor + 0.45), [(r * 0.9, hh * 0.85) for r, hh in BALUSTER], MAT['brown_v'], 8)

# ------------------------------------------------------------------ roofs and side walls


def gable_roof(b, x0, x1, y0, y1, eave_z, pitch_deg, m=None):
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
        while y < y1:
            w = min(2.6, y1 - y)
            corrugated(b, (xr, y, ridge + 0.05), (0, w + 0.12, 0), (xe - xr, 0, ze - ridge), m)
            y += 2.6
        b.beam((xe, y0, ze - 0.3), (xe, y1, ze - 0.3), 0.18, 0.6, MAT['brown_h'])
    b.box(xr - 0.45, y0, ridge - 0.1, xr + 0.45, y1, ridge + 0.32, MAT['tin'], 0.1)
    return ridge


def side_wall(name, group, style, mats, X, W, D, zb, top, windows=()):
    """Side walls reuse the wall pieces, turned 90 degrees."""
    out = []
    for side, ox, rz in ((-1, X, -PI / 2), (1, X + W, PI / 2)):
        b = piece(f'{name}_Side{"L" if side < 0 else "R"}', group)
        with b.at(ox, D if side < 0 else 0.0, 0, rz=rz):
            holes = [(w0, w1, z0, z1) for (w0, w1, z0, z1) in windows]
            wall(b, style, 0.0, D, zb, top, holes, mats)
            for h in holes:
                casing(b, style, h, mats)
                window_sash(b, h, mats['trim'], (2, 2))
            corner(b, 0.0 if side > 0 else D, zb, top, mats['trim'], -1 if side > 0 else 1)
        out.append(b)
    return out

# ------------------------------------------------------------------ props


def barrel(b, x, y, z=0.0, h=2.8, r=0.95):
    prof = [(0.0, 0.0)] + [(r * (0.9 + 0.12 * math.sin(PI * k / 8)), h * k / 8) for k in range(9)] + [(r * 0.86, h - 0.05), (0.0, h - 0.12)]
    b.lathe((x, y, z), prof, MAT['brown_v'], 16)
    for f in (0.12, 0.32, 0.68, 0.88):
        rr = r * (0.9 + 0.12 * math.sin(PI * f)) + 0.02
        b.lathe((x, y, z + h * f - 0.08), [(rr, 0.0), (rr + 0.03, 0.03), (rr + 0.03, 0.13), (rr, 0.16)], MAT['iron'], 16)


def crate(b, x, y, z=0.0, s=2.2):
    b.box(x, y, z, x + s, y + s, z + s, MAT['brown_h'], 0.06)
    for k in range(4):
        zz = z + 0.1 + k * (s - 0.2) / 4
        b.box(x - 0.06, y - 0.06, zz, x + s + 0.06, y + s + 0.06, zz + (s - 0.2) / 4 - 0.08, MAT['wood_h'], 0.03)
    for xx in (x - 0.1, x + s - 0.3):
        b.box(xx, y - 0.1, z, xx + 0.4, y + s + 0.1, z + s, MAT['brown_v'], 0.04)


def trough(b, x, y):
    L, W, H = 6.0, 1.8, 1.6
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
    b.box(x, y, 1.6 + DECK, x + L, y + 1.2, 1.85 + DECK, MAT['brown_h'], 0.04)
    for xx in (x + 0.3, x + L - 0.6):
        b.box(xx, y + 0.1, DECK, xx + 0.3, y + 1.1, 1.6 + DECK, MAT['brown_v'], 0.03)


def lantern(b, x, y, z):
    b.box(x - 0.05, y, z + 0.6, x + 0.05, y + 0.9, z + 0.7, MAT['iron'], 0.0)
    b.lathe((x, y - 0.1, z - 0.4), [(0.0, 0.0), (0.28, 0.0), (0.3, 0.12), (0.22, 0.2), (0.25, 0.7), (0.3, 0.75), (0.18, 0.95), (0.05, 1.05), (0.0, 1.1)], MAT['iron'], 8)
    b.lathe((x, y - 0.1, z - 0.15), [(0.0, 0.0), (0.2, 0.0), (0.2, 0.55), (0.0, 0.55)], MAT['glass'], 8)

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
        b = piece(f'{name}_Parapet_{k}', group)
        zb = stories[-1][0] + STORY
        tf = topfn(top)
        wall(b, style, X + x0, X + x1, zb, (lambda xx, tf=tf, X=X: tf(xx - X)), [], mats)
    return objs


def gunsmith(X):
    W, D = 32.0, 30.0
    g = 'Gunsmith'
    mats = dict(wall=MAT['wood_v'], batten=MAT['wood_v'], trim=MAT['brown_v'])
    mods = [('plain', 4, None, False), ('shop', 8, None, False), ('door', 8, 'plank', False), ('shop', 8, None, False), ('plain', 4, None, False)]
    tops = [(0, 4, 18.5), (4, 12, 20.0), (12, 20, 22.0), (20, 28, 20.0), (28, 32, 18.5)]
    facade(g, g, X, 'bb', mats, [(0.0, mods)], tops, lambda zb: DECK)
    t = piece(f'{g}_Trim', g)
    cornice(t, [(X + a, z) for a, z in stepped(tops)], MAT['wood_h'], MAT['wood_h'], brackets=False, frieze=0.0)
    belt(t, X, X + W, STORY, MAT['wood_h'])
    for x in (X, X + W):
        corner(t, x, 0.0, 18.5, MAT['brown_v'], -1 if x == X else 1)
    sign_board(t, X + 5.5, X + 26.5, 15.4, 18.0, 'GUNSMITH', 'ROCKEB.TTF', MAT['cream'], MAT['ink'], MAT['brown_h'])
    p = piece(f'{g}_Porch', g)
    porch(p, X, X + W, 8.0, [X + 0.4, X + 11.0, X + 21.0, X + W - 0.4], 11.0, 12.6, 'tin', 'diag')
    bw = piece(f'{g}_Boardwalk', g)
    boardwalk(bw, X, X + W, 8.0, [(X + 13, X + 19)])
    for s in side_wall(g, g, 'bb', mats, X, W, D, 0.0, STORY, [(9.0, 12.6, 4.2, 10.2)]):
        pass
    r = piece(f'{g}_Roof', g)
    gable_roof(r, X, X + W, 0.4, D + 0.8, STORY, 24)
    pr = piece(f'{g}_Props', 'Props')
    barrel(pr, X + 2.2, -6.5, DECK)
    barrel(pr, X + 4.4, -6.9, DECK)
    crate(pr, X + 28.0, -4.0, DECK)
    lantern(pr, X + 12.2, -0.3, 10.3)
    lantern(pr, X + 19.8, -0.3, 10.3)
    hs = piece(f'{g}_HangingSign', g)
    hs.box(X + 23.6, -7.6, 7.8, X + 30.2, -7.45, 10.0, MAT['cream'], 0.05)
    hs.box(X + 23.4, -7.68, 7.6, X + 30.4, -7.38, 7.8, MAT['brown_h'], 0.03)
    for xx in (X + 24.2, X + 29.6):
        hs.box(xx - 0.03, -7.55, 10.0, xx + 0.03, -7.5, 11.0, MAT['iron'], 0.0)
    text_mesh(f'{g}_HangingSign_Text', 'GUNS & AMMUNITION', 'ROCKEB.TTF', 1.1, (X + 26.9, -7.6, 8.9), MAT['red_ink'], 0.02, 6.0)


def saloon(X):
    W, D = 48.0, 34.0
    g = 'Saloon'
    mats = dict(wall=MAT['red_h'], trim=MAT['white_v'], door=MAT['brown_v'])
    low = [('plain', 4, None, False), ('shop', 8, None, False), ('shop', 8, None, False), ('door', 8, 'batwing', False),
           ('shop', 8, None, False), ('shop', 8, None, False), ('plain', 4, None, False)]
    up = [('plain', 4, None, False), ('window', 8, None, True), ('window', 8, None, True), ('door', 8, 'glazed', False),
          ('window', 8, None, True), ('window', 8, None, True), ('plain', 4, None, False)]
    arch = lambda x: 32.5 + 2.0 * max(0.0, 1 - ((x - 24.0) / 8.0) ** 2)
    tops = [(0, 4, 30.5), (4, 16, 31.5), (16, 32, arch), (32, 44, 31.5), (44, 48, 30.5)]
    facade(g, g, X, 'lap', mats, [(0.0, low), (STORY, up)], [], lambda zb: DECK if zb == 0 else STORY + 0.02)
    pmats = dict(wall=MAT['red_v'], batten=MAT['red_v'], trim=MAT['white_v'])
    for k, (a, c, top) in enumerate(tops):
        b = piece(f'{g}_Parapet_{k}', g)
        tf = topfn(top)
        wall(b, 'bb', X + a, X + c, 2 * STORY, (lambda xx, tf=tf: tf(xx - X)), [], pmats)
    t = piece(f'{g}_Trim', g)
    outline = [(X + 0, 30.5), (X + 4, 30.5), (X + 4, 31.5), (X + 16, 31.5)]
    outline += [(X + 16 + 16 * k / 16, arch(16 + 16 * k / 16)) for k in range(17)]
    outline += [(X + 32, 31.5), (X + 44, 31.5), (X + 44, 30.5), (X + 48, 30.5)]
    cornice(t, outline, MAT['white_h'], MAT['white_h'], brackets=True, frieze=1.0)
    belt(t, X, X + W, 2 * STORY, MAT['white_h'])
    for x in (X, X + W):
        corner(t, x, 0.0, 30.5, MAT['white_v'], -1 if x == X else 1)
    sign_board(t, X + 17.5, X + 30.5, 29.0, 32.0, 'SALOON', 'PLAYBILL.TTF', MAT['cream'], MAT['red_ink'], MAT['white_h'], letter=0.8)
    posts = [X + 0.4, X + 12, X + 20, X + 28, X + 36, X + W - 0.4]
    p = piece(f'{g}_Balcony', g)
    balcony(p, X, X + W, 8.0, posts)
    bw = piece(f'{g}_Boardwalk', g)
    boardwalk(bw, X, X + W, 8.0, [(X + 21, X + 27)])
    side_wall(g, g, 'lap', mats, X, W, D, 0.0, 2 * STORY, [(10, 13.6, 4.2, 10.2), (10, 13.6, STORY + 4.2, STORY + 10.2), (22, 25.6, STORY + 4.2, STORY + 10.2)])
    r = piece(f'{g}_Roof', g)
    gable_roof(r, X, X + W, 0.4, D + 0.8, 2 * STORY, 12)
    pr = piece(f'{g}_Props', 'Props')
    hitch_rail(pr, X + 4.0, -12.5)
    hitch_rail(pr, X + 34.0, -12.5)
    trough(pr, X + 15.5, -14.2)
    barrel(pr, X + 44.5, -6.4, DECK)
    bench(pr, X + 5.0, -2.0)
    lantern(pr, X + 19.6, -0.3, 10.4)
    lantern(pr, X + 28.4, -0.3, 10.4)


def bank(X):
    W, D = 40.0, 32.0
    g = 'Bank'
    mats = dict(wall=MAT['brick'], trim=MAT['stone'])
    low = [('shutter', 8, None, False), ('shutter', 8, None, False), ('door', 8, 'iron', False), ('shutter', 8, None, False), ('shutter', 8, None, False)]
    up = [('shutter', 8, None, False), ('shutter', 8, None, False), ('tall', 8, None, True), ('shutter', 8, None, False), ('shutter', 8, None, False)]
    ped = lambda x: 30.0 + 3.0 * max(0.0, 1 - abs(x - 20.0) / 6.0)
    facade(g, g, X, 'brick', mats, [(0.0, low), (STORY, up)], [(0, 14, 30.0), (14, 26, ped), (26, 40, 30.0)], lambda zb: DECK if zb == 0 else zb)
    t = piece(f'{g}_Trim', g)
    outline = [(X + 0, 30.0), (X + 14, 30.0), (X + 20, 33.0), (X + 26, 30.0), (X + 40, 30.0)]
    cornice(t, outline, MAT['cornice_dark'], MAT['cornice_dark'], brackets=True, frieze=1.4)
    for z in (STORY, 2 * STORY):
        t.box(X - 0.2, -0.35, z - 0.35, X + W + 0.2, 0.1, z + 0.35, MAT['stone'], 0.05)
    for x, side in ((X, 1), (X + W, -1)):   # stone quoins
        z = 0.0
        k = 0
        while z < 29.5:
            w = 1.6 if k % 2 else 2.4
            a, c = (x, x + side * w)
            t.box(min(a, c) - (0.05 if side > 0 else -0.05), -0.22, z + 0.03, max(a, c), 0.2, z + 1.0, MAT['stone'], 0.05)
            z += 1.05
            k += 1
    sign_board(t, X + 5.0, X + 35.0, 28.55, 29.75, 'DUSTWATER BANK & EXPRESS CO.', 'ROCKEB.TTF', MAT['sign_dark'], MAT['gold'], MAT['cornice_dark'], letter=0.55)
    text_mesh(f'{g}_Year_Text', '1879', 'ROCKEB.TTF', 1.1, (X + 20.0, -0.02, 30.9), MAT['stone'], 0.05, 4.0)
    bc = piece(f'{g}_IronBalcony', g)   # cast-iron balcony over the door
    bx0, bx1, by = X + 15.0, X + 25.0, -2.6
    bc.box(bx0, by, STORY + 0.4, bx1, 0.0, STORY + 0.7, MAT['iron'], 0.03)
    for xx in (bx0, bx1):
        bc.box(xx - 0.12, by, STORY + 0.7, xx + 0.12, by + 0.24, STORY + 4.0, MAT['iron'], 0.02)
        bc.box(xx - 0.06, by + 0.1, STORY - 2.2, xx + 0.06, 0.0, STORY + 0.4, MAT['iron'], 0.0, rot=(-0.6, 0, 0))
    bc.box(bx0, by, STORY + 3.8, bx1, by + 0.24, STORY + 4.05, MAT['iron'], 0.02)
    bc.box(bx0, by, STORY + 1.0, bx1, by + 0.18, STORY + 1.15, MAT['iron'], 0.0)
    xx = bx0 + 0.45
    while xx < bx1 - 0.3:
        bc.lathe((xx, by + 0.12, STORY + 0.7), [(0.0, 0.0), (0.05, 0.0), (0.05, 3.1), (0.0, 3.1)], MAT['iron'], 6)
        bc.lathe((xx + 0.28, by + 0.12, STORY + 2.4), [(0.0, -0.3), (0.2, -0.3), (0.26, 0.0), (0.2, 0.3), (0.0, 0.3)], MAT['iron'], 8, 'Y')
        xx += 0.56
    bw = piece(f'{g}_Boardwalk', g)
    boardwalk(bw, X, X + W, 7.0, [(X + 16, X + 24)])
    side_wall(g, g, 'brick', mats, X, W, D, 0.0, 2 * STORY + 1.5, [(10, 14, 3.6, 11.4), (10, 14, STORY + 3.6, STORY + 11.4)])
    r = piece(f'{g}_Roof', g)
    r.box(X + 0.6, 0.6, 2 * STORY + 0.5, X + W - 0.6, D - 0.6, 2 * STORY + 0.8, MAT['dark'], 0.0)
    pr = piece(f'{g}_Props', 'Props')
    hitch_rail(pr, X + 2.0, -10.8)
    lantern(pr, X + 15.5, -0.4, 10.6)
    lantern(pr, X + 24.5, -0.4, 10.6)


def jail(X):
    W, D = 32.0, 28.0
    g = 'Jail'
    mats = dict(wall=MAT['stucco'], trim=MAT['brown_v'])
    mods = [('plain', 4, None, False), ('barred', 8, None, False), ('door', 8, 'heavy', False), ('barred', 8, None, False), ('plain', 4, None, False)]
    tops = [(0, 12, 17.5), (12, 20, 19.0), (20, 32, 17.5)]
    jtop = lambda xx: 19.0 if 12.0 <= xx - X < 20.0 else 17.5
    x = 0.0
    for k, (kind, w, v, lace) in enumerate(mods):
        module(f'{g}_S0_{k}_{kind}', g, 'stucco', kind, mats, X + x, w, 0.0, 0.35, jtop, v, lace)
        x += w
    t = piece(f'{g}_Trim', g)
    for a, c, top in tops:
        t.box(X + a - (0.3 if a == 0 else 0.0), -0.55, top - 0.1, X + c + (0.3 if c == W else 0.0), 0.6, top + 0.55, MAT['brown_h'], 0.1, rot=(0, rng.gauss(0, 0.004), 0))
    t.box(X + 11.7, -0.55, 17.4, X + 12.3, 0.6, 19.6, MAT['brown_v'], 0.08)
    t.box(X + 19.7, -0.55, 17.4, X + 20.3, 0.6, 19.6, MAT['brown_v'], 0.08)
    for k in range(9):   # vigas: round roof beam ends
        xx = X + 2.0 + k * 3.5
        t.lathe((xx, 0.3, 15.4 + rng.uniform(-0.08, 0.08)), [(0.0, 0.0), (0.42, 0.0), (0.46, 1.6), (0.0, 1.75)], MAT['brown_h'], 10, 'Y')
    sign_board(t, X + 12.4, X + 19.6, 11.0, 13.4, 'TOWN JAIL', 'ROCKEB.TTF', MAT['cream'], MAT['red_ink'], MAT['brown_h'], y=-0.5, letter=0.5)
    st = piece(f'{g}_Step', g)
    for k, (a, c) in enumerate(((X + 12.0, X + 20.0),)):
        st.box(a, -2.2, 0.0, c, 0.0, 0.35, MAT['stone'], 0.12)
    side_wall(g, g, 'stucco', mats, X, W, D, 0.0, 17.5, [(12, 16, 5.0, 9.5)])
    pr = piece(f'{g}_Props', 'Props')
    for k in range(3):
        pr.lathe((X + 27.5 + k * 0.9, -1.0, 0.0), [(0.0, 0.0), (0.6, 0.0), (0.7, 0.9), (0.55, 1.4), (0.0, 1.45)], MAT['hay'], 10)
    barrel(pr, X + 3.0, -1.8)
    bench(pr, X + 4.8, -2.2, 4.0)

# ------------------------------------------------------------------ kit sheet (the pieces on their own)


def kit_sheet(Y):
    wood = dict(wall=MAT['wood_v'], batten=MAT['wood_v'], trim=MAT['brown_v'])
    red = dict(wall=MAT['red_h'], trim=MAT['white_v'], door=MAT['brown_v'])
    stu = dict(wall=MAT['stucco'], trim=MAT['brown_v'])
    bri = dict(wall=MAT['brick'], trim=MAT['stone'])
    rows = [
        ('Wall_BB_Plain', 'bb', 'plain', wood, None), ('Wall_BB_Window', 'bb', 'window', wood, None),
        ('Wall_BB_Shop', 'bb', 'shop', wood, None), ('Wall_BB_Door', 'bb', 'door', wood, 'plank'),
        ('Wall_Lap_Window', 'lap', 'window', red, None), ('Wall_Lap_Batwing', 'lap', 'door', red, 'batwing'),
        ('Wall_Lap_Glazed', 'lap', 'door', red, 'glazed'),
        ('Wall_Stucco_Barred', 'stucco', 'barred', stu, None), ('Wall_Stucco_Heavy', 'stucco', 'door', stu, 'heavy'),
        ('Wall_Brick_Shutter', 'brick', 'shutter', bri, None), ('Wall_Brick_Iron', 'brick', 'door', bri, 'iron'),
    ]
    spans = {}
    x = 0.0
    for name, style, kind, mats, variant in rows:
        if style == 'stucco' and 'wood' not in spans:
            spans['wood'] = (0.0, x - 3.0)
            x += 40.0
            start = x
        module('Kit_' + name, 'Kit', style, kind, mats, x, 8.0, 0.0, DECK, STORY, variant, kind == 'window')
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
    b = piece('Kit_Porch_Tin_Diag', 'Kit')
    with b.at(x, Y, 0):
        porch(b, 0, 8, 8.0, [0.4, 7.6], 11.0, 12.6, 'tin', 'diag')
        boardwalk(b, 0, 8, 8.0)
        b.box(0, 0, 0, 8, 0.4, 13.0, MAT['wood_v'], 0.05)
    x += 13
    b = piece('Kit_Porch_Plank_Curved', 'Kit')
    with b.at(x, Y, 0):
        porch(b, 0, 8, 8.0, [0.4, 7.6], 11.0, 12.6, 'plank', 'curved')
        boardwalk(b, 0, 8, 8.0, [(1, 7)])
        b.box(0, 0, 0, 8, 0.4, 13.0, MAT['wood_v'], 0.05)
    x += 13
    b = piece('Kit_Balcony', 'Kit')
    with b.at(x, Y, 0):
        balcony(b, 0, 8, 8.0, [0.4, 7.6])
        boardwalk(b, 0, 8, 8.0)
        b.box(0, 0, 0, 8, 0.4, 19.0, MAT['red_h'], 0.05)
    x += 13
    for name, style, mats, outline in (
        ('Kit_Parapet_Step', 'bb', dict(wall=MAT['wood_v'], trim=MAT['brown_v']), [(0, 4, 4.0), (4, 12, 6.0), (12, 16, 4.0)]),
        ('Kit_Parapet_Arch', 'bb', dict(wall=MAT['red_v'], trim=MAT['white_v']), None),
    ):
        b = piece(name, 'Kit')
        with b.at(x, Y, 4.0):
            if outline:
                for a, c, t in outline:
                    wall(b, style, a, c, 0.0, t, [], mats)
                cornice(b, stepped(outline), MAT['wood_h'], MAT['wood_h'], brackets=False, frieze=0.0)
            else:
                arch = lambda xx: 4.0 + 2.0 * max(0.0, 1 - ((xx - 8.0) / 8.0) ** 2)
                wall(b, style, 0, 16, 0.0, arch, [], mats)
                cornice(b, [(16 * k / 16, arch(16 * k / 16)) for k in range(17)], MAT['white_h'], MAT['white_h'], True, frieze=0.9)
            b.box(-0.2, -0.3, -4.0, 16.2, 0.6, 0.0, MAT['brown_h'], 0.05)
        x += 20
    b = piece('Kit_Props', 'Kit')
    with b.at(x, Y, 0):
        barrel(b, 1.0, -2.0)
        crate(b, 3.0, -3.0)
        trough(b, 7.0, -4.0)
        hitch_rail(b, 1.0, -7.5, 8.0)
        bench(b, 14.5, -4.0, 4.5)
        lantern(b, 13.0, -1.0, 4.0)
    x += 22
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


def shoot(cam, name, loc, target, lens=35, res=(1600, 1000), ortho=None):
    if ONLY and name not in ONLY:
        return
    cam.location = Vector(loc)
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
    cam.data.type = 'ORTHO' if ortho else 'PERSP'
    if ortho:
        cam.data.ortho_scale = ortho
    cam.data.lens = lens
    cam.data.clip_end = 2000
    h = bpy.data.objects.get('Hills')
    if h:
        h.hide_render = name.startswith('kit')   # kit sheets on plain ground
    SC.render.resolution_x, SC.render.resolution_y = res
    SC.render.filepath = os.path.join(OUT, name + '.png')
    bpy.ops.render.render(write_still=True)
    print('RENDERED', name)


def tri_count(ob):
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)


def main():
    build_materials()
    # street of four sample fronts (lined up for review, not the town layout)
    gunsmith(0.0)
    saloon(42.0)
    bank(100.0)
    jail(150.0)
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
    shoot(cam, 'street', (70, -122, 11), (91, 0, 14.5), 24, (1900, 860))
    shoot(cam, 'gunsmith', (-12, -40, 6.5), (16, 0, 11), 32)
    shoot(cam, 'saloon', (38, -62, 8), (66, 0, 17), 30)
    shoot(cam, 'bank', (98, -50, 7), (120, 0, 16), 32)
    shoot(cam, 'jail', (186, -36, 5.5), (164, 0, 9), 32)
    shoot(cam, 'detail', (5.0, -19.0, 5.2), (13.5, -2.0, 6.6), 38)
    def fit(name, a, c, y, zc, lens, res):
        cx = (a + c) / 2
        d = (c - a + 6) * lens / 36.0 * 1.04
        shoot(cam, name, (cx - d * 0.22, y - d, zc + d * 0.07), (cx, y, zc), lens, res)
    fit('kit_walls_wood', *spans['wood'], KY, 7.0, 70, (1900, 640))
    fit('kit_walls_masonry', *spans['masonry'], KY, 7.0, 70, (1600, 720))
    fit('kit_parts', PX - 2.0, parts_end, KY, 8.5, 50, (1900, 640))


main()
