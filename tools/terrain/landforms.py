"""Anime-RPG landform models for the Wild West map: tiered mesas, hoodoo spires and mountain peaks
with crisp planar faces instead of Roblox terrain's smooth voxel blobs (user, 2026-12-05: make the
mesas and mountains "actually look like something in genshin or other anime RPGs").

Walls are rings of irregular vertical columns (the Genshin cliff look); tiers step back on flat
ledges; a scree skirt meets the ground. Colour is painted per corner as a smooth gradient: warm
lit tops, a light rim under every top edge, walls cooling to a blue-violet foot, so they read as
anime cliffs under Roblox's own lighting. No snow: the highest rock stays warm tan.

Inside Blender: import landforms; landforms.build(spec) -> object with its base at z = 0
(Blender units = studs). spec = {"kind": "mesa"|"spire"|"peak", "seed", "half": [hx, hz],
"height", "palette": "sandstone"|"granite"}.
"""
import math
import random

import bmesh
import bpy
from mathutils import Vector, noise

PALETTES = {
    "sandstone": {  # red-orange desert mesas and hoodoos
        "cap": ("#e2ad74", "#f3cf9a"),  # top surfaces: edge, middle
        "rim": "#ffd9aa",  # light band under each top edge
        "wall": ("#f29d66", "#d3714c", "#94505f"),  # wall top, middle, foot (cool violet-red)
        "talus": ("#cd8b5f", "#e8c08f"),  # scree skirt: against the wall, at the ground
    },
    "granite": {  # the edge ranges: warm tan-grey rock, dry grass on gentle slopes; never near white (no snow)
        "cap": ("#8f9c55", "#b2b872"),
        "rim": "#d2b994",
        "wall": ("#b09a7e", "#8f7f6c", "#5f5870"),
        "talus": ("#968672", "#bba98e"),
    },
}
RIM_BAND = 0.08  # share of each tier's wall height painted as the light rim
COLUMN_JITTER = 0.06  # brightness spread between neighbouring columns
TALUS_HEIGHT = 0.07  # share of the height the scree skirt climbs
TALUS_REACH = 1.22  # how far out the skirt spreads, as a multiple of the outline
BASE_SINK = 3.0  # studs the model reaches below its base, so it never floats on uneven ground


def lin(hex_colour):
    h = hex_colour.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return Vector([v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c])


def mix(a, b, t):
    return a.lerp(b, max(0.0, min(1.0, t)))


def smoothstep(a, b, v):
    t = max(0.0, min(1.0, (v - a) / (b - a)))
    return t * t * (3 - 2 * t)


def wall_colour(pal, g):
    """g = height / total height."""
    top, mid, foot = (lin(c) for c in pal["wall"])
    return mix(mix(foot, mid, smoothstep(0.0, 0.45, g)), top, smoothstep(0.45, 1.0, g))


def outline(seed, hx, hz, spacing, zigzag):
    """Points round a boxy, wobbly outline (the shape territory.luau's mesaLift uses), every other
    point pushed in or out so the wall breaks into vertical columns."""
    rng = random.Random(seed)
    perimeter = 2 * math.pi * math.sqrt((hx * hx + hz * hz) / 2)
    count = max(18, int(perimeter / spacing))
    pts = []
    for k in range(count):
        a = 2 * math.pi * (k + rng.uniform(-0.3, 0.3)) / count
        c, s = math.cos(a), math.sin(a)
        r = (abs(c) ** 3 + abs(s) ** 3) ** (-1 / 3)
        wob = 1 + 0.10 * noise.noise(Vector((c * 1.3 + seed, s * 1.3, 0.5))) + 0.05 * noise.noise(Vector((c * 4, s * 4 + seed, 1.5)))
        col = zigzag * (1 if k % 2 else -1) * rng.uniform(0.4, 1.0)
        pts.append(((r * wob * hx + col) * c, (r * wob * hz + col) * s))
    return pts


class Painter:
    """Builds faces in a bmesh and paints each corner."""

    def __init__(self, name):
        self.bm = bmesh.new()
        self.layer = self.bm.loops.layers.float_color.new("Col")
        self.name = name

    def ring(self, pts, scale, z):
        return [self.bm.verts.new((x * scale, y * scale, z)) for x, y in pts]

    def face(self, verts, colours):
        f = self.bm.faces.new(verts)
        for loop, col in zip(f.loops, colours):
            loop[self.layer] = (col.x, col.y, col.z, 1.0)
        return f

    def finish(self, triangulate=False):
        if triangulate:
            bmesh.ops.triangulate(self.bm, faces=self.bm.faces[:])
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces[:])
        mesh = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(mesh)
        self.bm.free()
        for poly in mesh.polygons:
            poly.use_smooth = False  # flat facets: the planes are the look
        obj = bpy.data.objects.new(self.name, mesh)
        obj.data.materials.append(landform_material())
        return obj


def landform_material():
    mat = bpy.data.materials.get("Landform")
    if mat:
        return mat
    mat = bpy.data.materials.new("Landform")
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = 0.9
    attr = nodes.new("ShaderNodeAttribute")
    attr.attribute_name = "Col"
    links.new(attr.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


def tiered(spec, tiers, spacing, zigzag):
    """Mesa or spire: tiers = [(from, to, scale)] as shares of the height; walls between, ledges
    where the next tier steps in (or out, for a hoodoo's caprock)."""
    pal = PALETTES[spec["palette"]]
    hx, hz = spec["half"]
    height = spec["height"]
    rng = random.Random(spec["seed"] + 7)
    pts = outline(spec["seed"], hx, hz, spacing, zigzag)
    n = len(pts)
    p = Painter(spec["kind"].capitalize())
    jitter = [1 + rng.uniform(-COLUMN_JITTER, COLUMN_JITTER) for _ in range(n)]

    def wall(lower, upper, z0, z1, rim):
        for i in range(n):
            j = (i + 1) % n
            c0 = wall_colour(pal, z0 / height) * jitter[i]
            c1 = wall_colour(pal, z1 / height) * jitter[i]
            if rim:  # the thin row under the top edge brightens toward the edge
                c1 = mix(c1, lin(pal["rim"]), 0.7)
            p.face((lower[i], lower[j], upper[j], upper[i]), (c0, c0, c1, c1))

    talus_top = TALUS_HEIGHT * height
    ground = p.ring(pts, tiers[0][2] * TALUS_REACH, -BASE_SINK)
    foot = p.ring(pts, tiers[0][2], talus_top)
    t_wall, t_ground = (lin(c) for c in pal["talus"])
    for i in range(n):
        j = (i + 1) % n
        p.face((ground[i], ground[j], foot[j], foot[i]), (t_ground, t_ground, t_wall, t_wall))

    below = foot
    for k, (f0, f1, scale) in enumerate(tiers):
        z0, z1 = max(f0 * height, talus_top), f1 * height
        if k > 0:  # ledge from the tier below to this one
            start = p.ring(pts, scale, z0)
            cap_edge, cap_mid = (lin(c) for c in pal["cap"])
            for i in range(n):
                j = (i + 1) % n
                p.face((below[i], below[j], start[j], start[i]), (cap_edge, cap_edge, cap_mid, cap_mid))
            below = start
        z_rim = z1 - RIM_BAND * (z1 - z0)
        mid_ring = p.ring(pts, scale * 0.995, z_rim)
        top_ring = p.ring(pts, scale * 0.99, z1)
        wall(below, mid_ring, z0, z_rim, rim=False)
        wall(mid_ring, top_ring, z_rim, z1, rim=True)
        below = top_ring

    cap_edge, cap_mid = (lin(c) for c in pal["cap"])
    centre = p.bm.verts.new((0, 0, height + 0.02 * height))
    for i in range(n):
        j = (i + 1) % n
        p.face((below[i], below[j], centre), (cap_edge, cap_edge, cap_mid))
    bottom = p.bm.verts.new((0, 0, -BASE_SINK))
    for i in range(n):
        j = (i + 1) % n
        p.face((ground[j], ground[i], bottom), (t_ground,) * 3)
    return p.finish()


def peak(spec, rings=6, around=26):
    """A ridged mountain of flat triangular facets; dry grass on gentle low facets."""
    pal = PALETTES[spec["palette"]]
    hx, hz = spec["half"]
    height = spec["height"]
    rng = random.Random(spec["seed"])
    ridges, phase = rng.randint(4, 6), rng.uniform(0, math.tau)
    apex = (rng.uniform(-0.12, 0.12) * hx, rng.uniform(-0.12, 0.12) * hz)
    p = Painter("Peak")
    ring_verts = []
    for k in range(rings):
        f = k / rings
        shrink = (1 - f) ** 0.85
        z = height * (1 - (1 - f) ** 1.35) + rng.uniform(-0.02, 0.02) * height if k else -BASE_SINK
        row = []
        for i in range(around):
            a = math.tau * (i + rng.uniform(-0.25, 0.25)) / around
            ridge = 1 + 0.34 * math.cos(ridges * a + phase) * (0.5 + 0.5 * f)  # bold ridges and gullies
            wob = 1 + 0.16 * noise.noise(Vector((math.cos(a) * 2 + spec["seed"], math.sin(a) * 2, f * 3)))
            x = apex[0] * f + math.cos(a) * hx * shrink * ridge * wob
            y = apex[1] * f + math.sin(a) * hz * shrink * ridge * wob
            row.append(p.bm.verts.new((x, y, z)))
        ring_verts.append(row)
    top = p.bm.verts.new((apex[0], apex[1], height))
    grass_edge, grass_mid = (lin(c) for c in pal["cap"])
    rim = lin(pal["rim"])

    def colour(v, up):
        g = max(0.0, v.co.z) / height
        c = wall_colour(pal, g)
        if up > 0.78 and g < 0.5:  # gentle, low: dry grass
            c = mix(grass_edge, grass_mid, g * 2)
        elif up > 0.55 and g > 0.45:  # upward faces high up catch the light like a rim
            c = mix(c, rim, 0.45)
        return c

    def tri(a, b, c):
        normal = (b.co - a.co).cross(c.co - a.co).normalized()
        if normal.z < 0:
            a, b = b, a
            normal = -normal
        shade = 1 + rng.uniform(-COLUMN_JITTER, COLUMN_JITTER)
        p.face((a, b, c), tuple(colour(v, normal.z) * shade for v in (a, b, c)))

    for k in range(rings - 1):
        lo, hi = ring_verts[k], ring_verts[k + 1]
        for i in range(around):
            j = (i + 1) % around
            tri(lo[i], lo[j], hi[j])
            tri(lo[i], hi[j], hi[i])
    last = ring_verts[-1]
    for i in range(around):
        tri(last[i], last[(i + 1) % around], top)
    return p.finish()


def build(spec):
    kind = spec["kind"]
    if kind == "mesa":
        return tiered(spec, [(0.0, 0.58, 1.0), (0.58, 1.0, 0.9)], spacing=9, zigzag=2.4)
    if kind == "spire":
        return tiered(spec, [(0.0, 0.38, 1.0), (0.38, 0.82, 0.8), (0.82, 0.9, 0.72), (0.9, 1.0, 1.08)], spacing=5, zigzag=1.2)
    if kind == "peak":
        return peak(spec)
    raise ValueError(f"unknown landform kind {kind!r}")
