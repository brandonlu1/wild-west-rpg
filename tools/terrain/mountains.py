"""
Mountain, malpais and cave rocks for the rebuilt Meridian map, painted like the
desert rocks (rocks.py, the shared kit rocklib.py): chiselled blocks joined by
an exact union, the baked paint with dark seams and lit edges.

User 2026-12-04: "make sure ... the mountains actually look like mountains
close up at the scale of player walking" and "if you need to build new
blender assets to do this, please do ... in the same style as the assets
already created (for terrain and nature)". Also "build a cave entrance,
players will be able to go into the cave to mine for ores".

  GraniteTor    about 14 x 10 x 12: rounded granite blocks stacked on a
                slab, for the Sawtooth Sierra and the granite highlands.
  GraniteCrag   about 13 x 19 x 9: upright jointed columns with fallen
                blocks at the foot; breaks a ridgeline's outline.
  RedLedge      about 32 x 10 x 17: red sandstone slabs stepping back in
                bands; ledges for the Red Rock Range and mesa slopes.
  Scree         about 26 x 2 x 19: a fan of angular granite rubble lying
                at a slope's foot.
  LavaRock      about 9 x 5 x 8: a black basalt boulder of jointed columns,
                for the malpais of the Dead Man's Zone.
  CaveMouth     about 36 x 27 x 14: two pillars and a lintel framing a
                20 x 18 opening, for the mouth of the Hollow Mesa cave.
  Hoodoo        about 13 x 32 x 12: one badland hoodoo, a flared skirt of
                soft rock, one column that swells and pinches, a neck and a
                harder caprock overhanging it (user 2026-12-04, on the
                terrain hoodoos in Studio: "can we build an asset for this?").
  HoodooCluster about 50 x 42 x 44: six hoodoos of different heights on a
                shared rubble mound.
  SierraPeak    about 300 x 300 x 300: a granite mountain (three tiers,
                a crown of spires, ridges, crags, ledges, talus) for the
                Sawtooth Sierra, baked in 3 x 3 tiles so it stays sharp.
  RedCliff      about 400 x 150 x 120: a red rock cliff wall of narrow
                flutes, three broken ledge bands, caprock, talus, for the
                Red Rock Range's foot and canyon walls; 4 x 1 tiles.
                User 2026-12-04 asked whether terrain can look like the
                painted assets: its surface can be repainted, but its shape is
                smooth 4-stud voxels, so cliffs and peaks are meshes like these.
  OreVein       about 6 x 3 x 5: a rock knob that sits on a cave wall,
                its +Y out of the wall. Its ore is a separate unpainted
                mesh, OreVeinOre, coloured in game per ore (copper, silver,
                gold), so one model serves every vein.

Granite and lava rock use their own palettes (rocklib DESERT is the red rock).
Origin: the centre of the footprint at ground level; each sinks SINK below it.

Run headless (from the repo root):
  blender.exe --background --factory-startup --python tools/terrain/mountains.py -- art/rocks/Mountains.glb [render] [only=A,B]
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rocklib import *  # noqa: E402,F401,F403
from cliffkit import CLIFF_HEIGHTS, beach_stones, corner_blocks, end_blocks, mesa_blocks, peak_blocks, wall_blocks  # noqa: E402

# ---------------------------------------------------------------- palettes (sRGB 0..255)
GRANITE = dict(deep=(88, 84, 82), low=(122, 118, 112), high=(166, 160, 150), top=(182, 176, 162),
               sand=(212, 200, 176), seam=(54, 50, 50), edge=(226, 220, 206))
# the cliff kit's granite: warm tan-grey with desert sand, since pale grey and white aprons read as snow
# (user rule: no snow); GRANITE stays for the approved small granite rocks
# darker and warmer than first built: Studio's daylight turned (168, 150, 128) highs near white (2026-12-06)
GRANITE_WARM = dict(deep=(84, 70, 60), low=(116, 98, 82), high=(146, 124, 102), top=(158, 136, 112),
                    sand=(206, 174, 128), seam=(54, 44, 40), edge=(190, 170, 142))
LAVA = dict(deep=(30, 27, 29), low=(48, 43, 45), high=(70, 62, 62), top=(98, 78, 68),
            sand=(128, 108, 94), seam=(18, 16, 18), edge=(122, 112, 108))
E = ellipsoid_planes


def granite_tor():
    rnd = random.Random(701)
    out = [
        Block(E((6.6, 2.4, 5.4), 18, 701, (0.92, 1.0), flat_top=0.85, flat_bottom=0.9, jitter=0.18), (0, 1.6, 0), (0, 10, 3)),
        Block(E((4.6, 2.6, 3.9), 18, 702, (0.93, 1.0), flat_bottom=0.85, jitter=0.16), (-0.8, 5.2, 0.4), (4, 35, -3)),
        Block(E((3.4, 2.2, 2.9), 16, 703, (0.93, 1.0), flat_bottom=0.85, jitter=0.16), (0.9, 8.3, -0.3), (-5, 70, 6)),
        Block(E((2.6, 2.0, 2.3), 15, 704, (0.92, 1.0), jitter=0.2), (4.6, 4.3, 1.8), (8, 20, 12)),
    ]
    for k in range(6):  # blocks that came off it
        a = 2 * math.pi * (k + rnd.uniform(-0.3, 0.3)) / 6
        s = rnd.uniform(0.8, 2.0)
        r = rnd.uniform(6.8, 8.5)
        out.append(Block(E((s * 1.1, s * 0.8, s), 12, 710 + k, (0.9, 1.0), jitter=0.25), (r * math.cos(a) * 1.1, s * 0.5, r * math.sin(a) * 0.9),
                         (rnd.uniform(-10, 10), rnd.uniform(0, 360), rnd.uniform(-10, 10))))
    return out


def granite_crag():
    rnd = random.Random(721)
    out = []
    # upright columns split along joints, tallest at the back, each leaning a little
    cols = [((-3.2, 0.8), 2.4, 15.5), ((0.0, 0.0), 2.8, 18.5), ((3.1, 0.9), 2.3, 13.0), ((-1.2, 3.0), 2.2, 11.0), ((1.9, -2.4), 1.9, 8.5)]
    for k, ((x, z), w, h) in enumerate(cols):
        out.append(Block(prism_planes(w, w * rnd.uniform(0.7, 0.9), rnd.randint(5, 7), 721 + k, flare=-0.08, top=h / 2, bottom=-h / 2 - 0.5,
                                      top_tilt=(rnd.uniform(-0.3, 0.3), rnd.uniform(-0.3, 0.3))),
                         (x, h / 2 - 0.3, z), (rnd.uniform(-4, 4), rnd.uniform(0, 360), rnd.uniform(-4, 4))))
    for k in range(7):  # the fallen blocks
        a = 2 * math.pi * (k + rnd.uniform(-0.3, 0.3)) / 7
        s = rnd.uniform(0.9, 2.2)
        r = rnd.uniform(5.0, 7.0)
        out.append(Block(E((s * 1.2, s * 0.8, s), 11, 730 + k, (0.88, 1.0), jitter=0.32, chips=1), (r * math.cos(a), s * 0.45, r * math.sin(a) * 0.8),
                         (rnd.uniform(-15, 15), rnd.uniform(0, 360), rnd.uniform(-15, 15))))
    return out


def red_ledge():
    rnd = random.Random(741)
    out = []
    # three bands of slab, each stepping back and a little shorter
    for k, (y, hx, hz, back) in enumerate(((1.6, 16.0, 8.0, 0.0), (4.6, 13.0, 6.8, 2.2), (7.4, 9.5, 5.2, 4.0))):
        out.append(Block(E((hx, 1.7, hz), 18, 741 + k, (0.94, 1.0), flat_top=0.82, flat_bottom=0.82, chips=3, jitter=0.2),
                         (rnd.uniform(-1, 1), y, back), (0, rnd.uniform(-6, 6), 0)))
    for k in range(5):  # broken-off slabs and blocks along the front
        s = rnd.uniform(1.2, 2.6)
        out.append(Block(E((s * 1.4, s * 0.7, s), 11, 750 + k, (0.88, 1.0), jitter=0.3, chips=1),
                         (rnd.uniform(-14, 14), s * 0.4, rnd.uniform(-11, -8.5)), (rnd.uniform(-12, 12), rnd.uniform(0, 360), rnd.uniform(-8, 8))))
    return out


def scree():
    rnd = random.Random(761)
    out = []
    for k in range(30):
        # denser and bigger toward the back, where it came off the slope
        u, v = rnd.uniform(-1, 1), rnd.random()
        s = 0.5 + 1.4 * v * rnd.uniform(0.6, 1.0)
        out.append(Block(E((s * 1.3, s * 0.55, s), 9, 761 + k, (0.85, 1.0), jitter=0.4, chips=1),
                         (u * (6 + 7 * v), s * 0.25, 8 - 16 * v), (rnd.uniform(-20, 20), rnd.uniform(0, 360), rnd.uniform(-20, 20))))
    return out


def lava_rock():
    rnd = random.Random(781)
    out = [Block(prism_planes(3.4, 2.8, 6, 781, flare=0.06, top=1.9, bottom=-2.4, top_tilt=(0.1, -0.05)), (0, 1.9, 0), (0, 15, 0)),
           Block(prism_planes(2.4, 2.0, 6, 782, flare=0.05, top=1.3, bottom=-1.6, top_tilt=(-0.12, 0.1)), (3.2, 1.2, 1.0), (4, 40, -6)),
           Block(E((1.9, 1.3, 1.6), 10, 783, (0.86, 1.0), jitter=0.4, chips=2), (-3.0, 0.8, 1.4), (10, 0, 12))]
    for k in range(4):
        s = rnd.uniform(0.5, 1.1)
        a = rnd.uniform(0, 2 * math.pi)
        out.append(Block(E((s, s * 0.7, s * 0.9), 8, 790 + k), (math.cos(a) * 4.8, s * 0.3, math.sin(a) * 3.8), (0, rnd.uniform(0, 360), 0)))
    return out


def cave_mouth():
    rnd = random.Random(801)
    out = [
        # the pillars: their inner faces stand 10 studs either side of the middle
        Block(E((5.2, 11.5, 6.4), 16, 801, (0.92, 1.0), flat_bottom=0.9, jitter=0.22, chips=2), (-15.0, 10.6, 0.0), (0, 6, -3)),
        Block(E((5.0, 10.8, 6.0), 16, 802, (0.92, 1.0), flat_bottom=0.9, jitter=0.22, chips=2), (15.2, 10.0, 0.4), (0, -8, 3)),
        # the lintel: its underside at about 18.5
        Block(E((17.5, 4.2, 7.0), 18, 803, (0.93, 1.0), flat_top=0.85, flat_bottom=0.9, chips=3, jitter=0.18), (0.3, 22.4, 0.2), (0, 3, -2)),
        Block(E((9.0, 3.0, 5.4), 14, 804, (0.9, 1.0), jitter=0.3, chips=2), (-4.0, 27.4, 1.0), (4, 20, 3)),
    ]
    for k in range(6):  # fallen rock either side of the way in
        side = -1 if k % 2 == 0 else 1
        s = rnd.uniform(1.4, 3.2)
        out.append(Block(E((s * 1.2, s * 0.8, s), 11, 810 + k, (0.88, 1.0), jitter=0.34, chips=1),
                         (side * rnd.uniform(20, 23), s * 0.45, rnd.uniform(-6, 5)), (rnd.uniform(-12, 12), rnd.uniform(0, 360), rnd.uniform(-12, 12))))
    return out


def ore_vein():
    return [
        Block(E((3.0, 1.5, 2.4), 14, 821, (0.88, 1.0), flat_bottom=0.9, jitter=0.34, chips=3), (0, 0.9, 0), (0, 20, 0)),
        Block(E((1.8, 1.2, 1.5), 12, 822, (0.88, 1.0), jitter=0.34, chips=2), (1.5, 1.6, 0.6), (8, 40, -6)),
        Block(E((1.4, 0.9, 1.2), 11, 823, (0.88, 1.0), jitter=0.34), (-1.7, 1.3, -0.7), (-6, 70, 8)),
    ]


def ore_crystals():
    """The ore in the vein: bright faceted nuggets poking out of the knob."""
    rnd = random.Random(831)
    spots = [(0.4, 2.2, 0.2), (1.6, 2.4, 0.8), (-1.2, 2.0, -0.4), (-0.4, 1.9, 1.2), (2.4, 1.6, -0.3), (-2.3, 1.4, 0.5), (0.9, 1.9, -1.3)]
    out = []
    for k, c in enumerate(spots):
        s = rnd.uniform(0.35, 0.7)
        out.append(Block(E((s, s * 1.3, s * 0.9), 8, 831 + k, (0.8, 1.0), jitter=0.45), c,
                         (rnd.uniform(-35, 35), rnd.uniform(0, 360), rnd.uniform(-35, 35))))
    return out


def hoodoo_blocks(x, z, height, width, seed, lean=(0.0, 0.0)):
    """One hoodoo standing at (x, z): a skirt, a column that swells and
    pinches, a neck and a caprock. The column is cut from one profile: every
    segment shares the same facets (same seed) and tapers from one radius to
    the next, so it reads as one rock, not stacked blocks (seen in v1).
    lean tilts it (studs sideways per stud up)."""
    rnd = random.Random(seed)
    out = []
    sides = rnd.randint(6, 8)
    turn = rnd.uniform(0, 360)

    def at(y):
        return (x + lean[0] * y, y, z + lean[1] * y)

    foot = height * 0.18
    out.append(Block(prism_planes(width * 0.95, width * 0.85, 8, seed, flare=-0.6, top=foot / 2, bottom=-foot / 2 - 1.5),
                     at(foot / 2 - 0.5), (0, turn, 0)))
    # the column's profile: (fraction of the height, radius as a share of the width)
    profile = [(0.16, 0.62), (0.3, rnd.uniform(0.4, 0.46)), (0.45, rnd.uniform(0.56, 0.64)),
               (0.6, rnd.uniform(0.36, 0.42)), (0.74, rnd.uniform(0.48, 0.55)), (0.86, 0.28)]
    for (f0, r0), (f1, r1) in zip(profile, profile[1:]):
        y0, y1 = height * f0, height * f1
        h = y1 - y0
        rx = width * (r0 + r1) / 2
        flare = (r1 - r0) * width / h
        out.append(Block(prism_planes(rx, rx * 0.9, sides, seed + 7, flare=flare, top=h / 2 + 0.15, bottom=-h / 2 - 0.15),
                         at((y0 + y1) / 2), (0, turn, 0)))
    y = height * 0.86
    cap = width * rnd.uniform(0.72, 0.95)
    out.append(Block(E((cap, height * 0.055, cap * 0.85), 14, seed + 30, (0.93, 1.0), flat_top=0.85, flat_bottom=0.85, chips=2),
                     at(y + height * 0.045), (rnd.uniform(-8, 8), rnd.uniform(0, 360), rnd.uniform(-8, 8))))
    return out


def hoodoo():
    rnd = random.Random(1101)
    out = hoodoo_blocks(0, 0, 32, 6.0, 1101, (0.02, -0.01))
    for k in range(6):  # pieces of caprock that fell
        a = 2 * math.pi * (k + rnd.uniform(-0.3, 0.3)) / 6
        sz = rnd.uniform(0.6, 1.6)
        out.append(Block(E((sz * 1.3, sz * 0.6, sz), 10, 1120 + k, (0.86, 1.0), jitter=0.35, chips=1),
                         (math.cos(a) * rnd.uniform(6, 8), sz * 0.3, math.sin(a) * rnd.uniform(5, 7)),
                         (rnd.uniform(-15, 15), rnd.uniform(0, 360), rnd.uniform(-15, 15))))
    return out


def hoodoo_cluster():
    rnd = random.Random(1201)
    out = [Block(E((22, 4.5, 18), 18, 1201, (0.9, 1.0), flat_bottom=0.9, jitter=0.3, chips=4), (0, 1.5, 0))]  # the mound they share
    stands = [(0, 0, 40, 7.0), (-11, 6, 30, 5.5), (10, 7, 26, 5.0), (-6, -9, 22, 4.6), (12, -7, 34, 6.0), (-17, -3, 18, 4.0)]
    for k, (x, z, h, w) in enumerate(stands):
        out += hoodoo_blocks(x, z, h, w, 1210 + k * 40, (rnd.uniform(-0.04, 0.04), rnd.uniform(-0.04, 0.04)))
    for k in range(14):  # rubble round the mound
        a = 2 * math.pi * (k + rnd.uniform(-0.4, 0.4)) / 14
        sz = rnd.uniform(0.8, 2.6)
        out.append(Block(E((sz * 1.3, sz * 0.6, sz), 10, 1500 + k, (0.86, 1.0), jitter=0.35, chips=1),
                         (math.cos(a) * rnd.uniform(20, 25), sz * 0.3, math.sin(a) * rnd.uniform(16, 21)),
                         (rnd.uniform(-15, 15), rnd.uniform(0, 360), rnd.uniform(-15, 15))))
    return out


def sierra_peak():
    rnd = random.Random(851)
    out = [
        # tiers, each sitting inside the one below (v1's summit overhung like a cap)
        Block(prism_planes(125, 100, 9, 851, flare=-0.3, top=40, bottom=-50), (0, 40, 0)),
        Block(prism_planes(88, 70, 8, 852, flare=-0.35, top=45, bottom=-45, top_tilt=(0.15, -0.1)), (6, 115, -4), (0, 20, 0)),
        Block(prism_planes(55, 44, 7, 853, flare=-0.4, top=40, bottom=-40, top_tilt=(0.25, 0.1)), (10, 185, -8), (0, 50, 0)),
    ]
    for k, (dx, dz, h, lean) in enumerate(((10, -8, 95, (6, -4)), (-22, 12, 70, (-10, 8)), (30, 18, 62, (12, 10)), (2, 30, 55, (4, 14)))):
        # the summit: a crown of leaning spires
        out.append(Block(prism_planes(14 - k * 1.5, 11 - k, 6, 855 + k, flare=-0.35, top=h / 2, bottom=-h / 2 - 8,
                                      top_tilt=(rnd.uniform(-0.6, 0.6), rnd.uniform(-0.6, 0.6))),
                         (dx, 205 + h / 2, dz), (lean[0], rnd.uniform(0, 360), lean[1])))
    for k in range(8):  # ridges running down from the shoulders
        a = 2 * math.pi * k / 8 + rnd.uniform(-0.25, 0.25)
        r = rnd.uniform(80, 110)
        h = rnd.uniform(70, 150)
        out.append(Block(prism_planes(rnd.uniform(14, 24), rnd.uniform(36, 56), 6, 860 + k, flare=-0.5, top=h / 2, bottom=-h / 2 - 10,
                                      top_tilt=(rnd.uniform(-0.5, 0.5), rnd.uniform(-0.5, 0.5))),
                         (r * math.cos(a), h / 2, r * math.sin(a)), (rnd.uniform(-8, 8), -math.degrees(a), rnd.uniform(-12, 12))))
    for k in range(10):  # crags standing off the tiers
        a = 2 * math.pi * (k + rnd.uniform(-0.3, 0.3)) / 10
        tier = k % 3
        r = (100, 72, 48)[tier] + rnd.uniform(-4, 6)
        y = (70, 140, 200)[tier] + rnd.uniform(-10, 10)
        h = rnd.uniform(22, 40)
        out.append(Block(prism_planes(rnd.uniform(6, 10), rnd.uniform(5, 8), 6, 870 + k, flare=-0.15, top=h / 2, bottom=-h / 2,
                                      top_tilt=(rnd.uniform(-0.4, 0.4), rnd.uniform(-0.4, 0.4))),
                         (r * math.cos(a), y, r * math.sin(a)), (rnd.uniform(-10, 10), rnd.uniform(0, 360), rnd.uniform(-10, 10))))
    for k in range(9):  # ledges sticking out of the tiers' sides
        a = 2 * math.pi * (k + rnd.uniform(-0.3, 0.3)) / 9
        tier = k % 3
        r = (118, 84, 54)[tier]
        y = (55, 125, 185)[tier] + rnd.uniform(-8, 8)
        out.append(Block(E((rnd.uniform(14, 24), 3.5, rnd.uniform(9, 14)), 12, 880 + k, (0.92, 1.0), flat_top=0.85, flat_bottom=0.85, chips=2),
                         (r * math.cos(a), y, r * math.sin(a)), (rnd.uniform(-6, 6), -math.degrees(a) + 90, rnd.uniform(-6, 6))))
    for k in range(20):  # talus round the foot
        a = 2 * math.pi * (k + rnd.uniform(-0.4, 0.4)) / 20
        r = rnd.uniform(122, 146)
        sz = rnd.uniform(5, 15)
        out.append(Block(E((sz * 1.2, sz * 0.8, sz), 11, 890 + k, (0.86, 1.0), jitter=0.35, chips=2),
                         (r * math.cos(a) * 1.1, sz * 0.4, r * math.sin(a) * 0.9),
                         (rnd.uniform(-15, 15), rnd.uniform(0, 360), rnd.uniform(-15, 15))))
    return out


def red_cliff():
    rnd = random.Random(901)
    out = []
    x, k = -195.0, 0
    while x < 195:  # narrow fluted buttresses side by side, every few a lower step or a set-back
        w = rnd.uniform(10, 18)
        h = rnd.uniform(78, 100) if k % 4 == 0 else rnd.uniform(110, 148)
        d = rnd.uniform(18, 30)
        z = rnd.uniform(-6, 6) + (8 if k % 5 == 2 else 0)
        out.append(Block(prism_planes(w / 2, d, rnd.randint(5, 7), 901 + k, flare=-0.05, top=h / 2, bottom=-h / 2 - 6,
                                      top_tilt=(rnd.uniform(-0.2, 0.2), rnd.uniform(-0.1, 0.1))),
                         (x + w / 2, h / 2 - 3, z), (rnd.uniform(-2, 2), rnd.uniform(-8, 8), rnd.uniform(-2, 2))))
        x += w * 0.82
        k += 1
    out.append(Block(prism_planes(200, 40, 10, 950, flare=0.0, top=60, bottom=-66), (0, 60, 34)))  # the mass behind, so it reads as one cliff
    for band, y in enumerate((36.0, 72.0, 106.0)):  # ledge bands along the face, broken into lengths
        xx = -190.0
        while xx < 185:
            length = rnd.uniform(26, 52)
            if rnd.random() > 0.25:
                out.append(Block(E((length / 2, rnd.uniform(2.2, 3.4), rnd.uniform(6, 9)), 12, 1000 + band * 40 + int(xx + 200) % 40,
                                   (0.92, 1.0), flat_top=0.85, flat_bottom=0.85, chips=2),
                                 (xx + length / 2, y + rnd.uniform(-4, 4), -rnd.uniform(14, 20)), (0, rnd.uniform(-5, 5), rnd.uniform(-3, 3))))
            xx += length + rnd.uniform(4, 14)
    for k in range(5):  # caprock ledges on top
        out.append(Block(E((48, 5, 30), 16, 960 + k, (0.94, 1.0), flat_top=0.85, flat_bottom=0.85, chips=3),
                         (-160 + k * 80 + rnd.uniform(-10, 10), 123, 14), (0, rnd.uniform(-8, 8), 0)))
    for k in range(28):  # talus along the foot (the front faces -Z)
        sz = rnd.uniform(3, 11)
        out.append(Block(E((sz * 1.2, sz * 0.8, sz), 11, 970 + k, (0.86, 1.0), jitter=0.35, chips=2),
                         (rnd.uniform(-185, 185), sz * 0.4, -rnd.uniform(30, 54)),
                         (rnd.uniform(-15, 15), rnd.uniform(0, 360), rnd.uniform(-15, 15))))
    return out


def red_mesa():
    return mesa_blocks(180, 150, 120, 1301)


# The versions every map mesa is stretched from: name -> (halfX, halfZ, height, seed, tiles).
# WorldMap.MesaVersions holds the same sizes for tools/terrain/place_mesas.luau: change both together.
# Export one file each: ... -- art/rocks/Mesas.glb only=MesaHuge,MesaWide,MesaLong,Butte,LowButte export each jpeg
MESA_VERSIONS = {
    "MesaHuge": (420, 340, 90, 1501, (3, 3)),
    "MesaWide": (230, 200, 120, 1511, (2, 2)),
    "MesaLong": (290, 120, 130, 1521, (3, 1)),
    "Butte": (150, 120, 75, 1531, (2, 2)),
    "LowButte": (260, 200, 65, 1541, (2, 2)),
}


SLIVER_VERTS = 10  # loose fragments this small above the ground are boolean leftovers, not rocks
SLIVER_GROUND = 0.5  # studs: a fragment reaching below this touches the ground and stays


def drop_slivers(rock):
    """Deletes tiny loose fragments the union leaves floating (seen on GranitePeak: 4 and 6 verts).
    A real floating rock is far bigger and still fails tools/terrain/check_floating.py."""
    bm = bmesh.new()
    bm.from_mesh(rock.data)
    seen, doomed = set(), []
    for start in bm.verts:
        if start in seen:
            continue
        part, stack = [], [start]
        while stack:
            v = stack.pop()
            if v in seen:
                continue
            seen.add(v)
            part.append(v)
            stack.extend(e.other_vert(v) for e in v.link_edges)
        if len(part) < SLIVER_VERTS and min(lk.to_roblox(v.co)[1] for v in part) > SLIVER_GROUND:
            doomed += part
    if doomed:
        bmesh.ops.delete(bm, geom=doomed, context="VERTS")
        bm.to_mesh(rock.data)
        print(f"{rock.name}: dropped {len(doomed)} sliver verts")
    bm.free()


ROCKS = (
    # crack cell (x, y, z studs), crack amount, sand from (fraction of height), S paint scale, strata band height
    dict(name="GraniteTor", make=granite_tor, cell=(2.4, 3.0, 2.4), amount=0.55, sand_from=0.75, seed=31, S=1.6, palette=GRANITE),
    dict(name="GraniteCrag", make=granite_crag, cell=(1.6, 5.0, 1.6), amount=0.7, sand_from=0.9, seed=32, S=1.6, palette=GRANITE),
    dict(name="RedLedge", make=red_ledge, cell=(4.0, 2.4, 4.0), amount=0.5, sand_from=0.6, seed=33, S=2.2, strata=1.4, open_bottom=True),
    dict(name="Scree", make=scree, cell=(1.4, 1.4, 1.4), amount=0.4, sand_from=0.95, seed=34, S=1.0, palette=GRANITE, open_bottom=True),
    dict(name="LavaRock", make=lava_rock, cell=(1.2, 2.0, 1.2), amount=0.8, sand_from=0.9, seed=35, S=1.0, palette=LAVA),
    dict(name="CaveMouth", make=cave_mouth, cell=(3.5, 8.0, 3.5), amount=0.6, sand_from=0.7, seed=36, S=2.5, strata=2.6, open_bottom=True),
    dict(name="Hoodoo", make=hoodoo, cell=(2.0, 4.0, 2.0), amount=0.45, sand_from=0.9, seed=40, S=1.4, strata=1.3),
    dict(name="HoodooCluster", make=hoodoo_cluster, cell=(2.4, 5.0, 2.4), amount=0.45, sand_from=0.9, seed=41, S=2.0, strata=1.6,
         open_bottom=True),
    dict(name="SierraPeak", make=sierra_peak, cell=(6.0, 14.0, 6.0), amount=0.5, sand_from=0.97, seed=38, S=3.5,
         palette=GRANITE, tiles=(3, 3), open_bottom=True),
    dict(name="RedCliff", make=red_cliff, cell=(5.0, 12.0, 5.0), amount=0.45, sand_from=0.85, seed=39, S=3.5, strata=4.0,
         tiles=(4, 1), open_bottom=True),
    dict(name="CliffWall", make=lambda: wall_blocks(1401), cell=(6.0, 14.0, 6.0), amount=0.3, sand_from=0.92, seed=43, S=3.0,
         open_bottom=True),
    dict(name="CliffCornerOut", make=lambda: corner_blocks(1411, True), cell=(6.0, 14.0, 6.0), amount=0.3, sand_from=0.92, seed=44,
         S=3.0, open_bottom=True),
    dict(name="CliffCornerIn", make=lambda: corner_blocks(1421, False), cell=(6.0, 14.0, 6.0), amount=0.3, sand_from=0.92, seed=45,
         S=3.0, open_bottom=True),
    # ends: Left dies away toward +X, Right toward -X (left and right as you face the cliff)
    dict(name="CliffEndLeft", make=lambda: end_blocks(1431, True), cell=(6.0, 14.0, 6.0), amount=0.3, sand_from=0.92, seed=46,
         S=3.0, open_bottom=True),
    dict(name="CliffEndRight", make=lambda: end_blocks(1432, False), cell=(6.0, 14.0, 6.0), amount=0.3, sand_from=0.92, seed=50,
         S=3.0, open_bottom=True),
    dict(name="GraniteWall", make=lambda: wall_blocks(1441), cell=(6.0, 14.0, 6.0), amount=0.35, sand_from=0.95, seed=47, S=3.0,
         palette=GRANITE_WARM, open_bottom=True),
    dict(name="GraniteCornerOut", make=lambda: corner_blocks(1451, True), cell=(6.0, 14.0, 6.0), amount=0.35, sand_from=0.95,
         seed=48, S=3.0, palette=GRANITE_WARM, open_bottom=True),
    dict(name="GranitePeak", make=lambda: peak_blocks(150, 130, 260, 1461), cell=(6.0, 14.0, 6.0), amount=0.35, sand_from=0.97,
         seed=49, S=3.5, palette=GRANITE_WARM, tiles=(3, 3), open_bottom=True),
    # the Red Rock Range's peak: the same build in the red sandstone of the mesas
    dict(name="RedPeak", make=lambda: peak_blocks(150, 130, 240, 1481), cell=(6.0, 14.0, 6.0), amount=0.35, sand_from=0.97,
         seed=51, S=3.5, tiles=(3, 3), open_bottom=True),
    dict(name="RedMesa", make=red_mesa, cell=(6.0, 14.0, 6.0), amount=0.3, sand_from=0.92, seed=42, S=3.5, strata=0.0,
         tiles=(3, 3), open_bottom=True),
    dict(name="OreVein", make=ore_vein, cell=(1.4, 1.4, 1.4), amount=0.6, sand_from=1.5, seed=37, S=0.8),
)
# the cliff kit at its lower heights (user 2026-12-06: "different height cliffs"): <piece><Mid|Low>
KIT_PAINT = dict(cell=(6.0, 14.0, 6.0), amount=0.3, sand_from=0.92, S=3.0, open_bottom=True)
for suffix, height in CLIFF_HEIGHTS.items():
    if not suffix:
        continue  # the 100-stud pieces are listed above
    base = 1600 if suffix == "Mid" else 1700
    ROCKS += (
        dict(name="CliffWall" + suffix, make=(lambda h=height, b=base: wall_blocks(b + 1, h)), seed=base % 97, **KIT_PAINT),
        dict(name="CliffCornerOut" + suffix, make=(lambda h=height, b=base: corner_blocks(b + 11, True, h)), seed=(base + 11) % 97, **KIT_PAINT),
        dict(name="CliffEndLeft" + suffix, make=(lambda h=height, b=base: end_blocks(b + 31, True, h)), seed=(base + 31) % 97, **KIT_PAINT),
        dict(name="CliffEndRight" + suffix, make=(lambda h=height, b=base: end_blocks(b + 32, False, h)), seed=(base + 32) % 97, **KIT_PAINT),
    )
ROCKS += (dict(name="BeachStones", make=lambda: beach_stones(1801), cell=(1.6, 1.6, 1.6), amount=0.12, sand_from=1.5, seed=18, S=1.0,
               palette=GRANITE_WARM, open_bottom=True),)  # water-worn grey, no sand top: not the cliffs' red blocks
ROCKS += tuple(
    dict(name=name, make=(lambda hx=hx, hz=hz, h=h, seed=seed: mesa_blocks(hx, hz, h, seed)), cell=(6.0, 14.0, 6.0),
         amount=0.3, sand_from=0.92, seed=seed % 97, S=3.5, tiles=tiles, open_bottom=True)
    for name, (hx, hz, h, seed, tiles) in MESA_VERSIONS.items())
ONLY = next((a.split("=", 1)[1].split(",") for a in ARGS[1:] if a.startswith("only=")), None)

OBJ, STATS, EXPORT, BIG = {}, {}, [], {}
for r in ROCKS:
    name = r["name"]
    if ONLY and name not in ONLY:
        continue
    blocks = r["make"]()
    rock = union(name, blocks)
    drop_slivers(rock)
    if r.get("open_bottom"):
        drop_bottom(rock)
    tag(rock, blocks, r["seed"])
    pts = np.array([lk.to_roblox(v.co) for v in rock.data.vertices])
    lo, hi = pts.min(axis=0), pts.max(axis=0)
    paint = paint_material(name, float(hi[1]), r["sand_from"], r["cell"], r["amount"], r["seed"],
                           S=r.get("S", 1.0), strata=r.get("strata", 0.0), palette=r.get("palette"))
    STATS[name] = {"size": [round(float(x), 2) for x in hi - lo], "sink": SINK,
                   "boxCentreAboveGround": round(float(hi[1] + lo[1]) / 2, 3), "mapSize": MAP}
    if r.get("tiles"):
        # a huge piece bakes per tile, so each 1024 map covers a tile, not the whole mountain
        rock.name = rock.data.name = name + "_full"
        tiles = split_tiles(rock, name, *r["tiles"])
        STATS[name]["tiles"] = {}
        for t in tiles:
            sk.unwrap(t, margin=0.01)
            bake(t, paint, high=rock)
            tp = np.array([lk.to_roblox(v.co) for v in t.data.vertices])
            STATS[name]["tiles"][t.name] = {"triangles": lk.triangles(t),
                                            "boxCentre": [round(float(x), 3) for x in (tp.min(axis=0) + tp.max(axis=0)) / 2],
                                            "maps": [f"{t.name}_Color.png", f"{t.name}_Normal.png"]}
            t.hide_render = True
        STATS[name]["triangles"] = sum(v["triangles"] for v in STATS[name]["tiles"].values())
        rock.hide_render = True
        rock.hide_set(True)
        BIG[name] = tiles
        EXPORT.extend(tiles)
        print(f"{name}: {STATS[name]['size']} {STATS[name]['triangles']} triangles in {len(tiles)} tiles")
        continue
    sk.unwrap(rock, margin=0.01)
    bake(rock, paint)
    rock.hide_render = True
    STATS[name]["triangles"] = lk.triangles(rock)
    STATS[name]["maps"] = [f"{name}_Color.png", f"{name}_Normal.png"]
    EXPORT.append(rock)
    OBJ[name] = rock
    print(f"{name}: {STATS[name]}")

if not ONLY or "OreVein" in ONLY:
    ore = union("OreVeinOre", ore_crystals())
    ore.data.materials.clear()
    ore.data.materials.append(sk.flat_material("OreMat", (236, 236, 236), 0.4))
    opts = np.array([lk.to_roblox(v.co) for v in ore.data.vertices])
    STATS["OreVeinOre"] = {"size": [round(float(x), 2) for x in opts.max(axis=0) - opts.min(axis=0)],
                           "boxCentre": [round(float(x), 3) for x in (opts.max(axis=0) + opts.min(axis=0)) / 2],
                           "triangles": lk.triangles(ore), "note": "unpainted: the game colours it per ore"}
    ore.hide_render = True
    EXPORT.append(ore)
    OBJ["OreVeinOre"] = ore

def export_glb(path, objects):
    for o in scene.objects:
        o.select_set(o in objects)
    # "jpeg": smaller files (Open Cloud takes at most 20 MB a file); the default keeps PNG
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
                              export_image_format="JPEG" if "jpeg" in ARGS[1:] else "AUTO")
    print("exported", path, f"{os.path.getsize(path) / 1e6:.1f} MB")


if not ONLY or "export" in ARGS[1:]:  # "export" with only=: write just those, to a review path, not over Mountains.glb
    if "each" in ARGS[1:]:  # one file per rock, <glb stem>_<name>.glb, each its own upload
        stem = os.path.splitext(GLB)[0]
        for r in ROCKS:
            pieces = [o for o in EXPORT if o.name == r["name"] or o.name.rsplit("_", 1)[0] == r["name"]]
            if pieces:
                export_glb(f"{stem}_{r['name']}.glb", pieces)
    else:
        export_glb(GLB, EXPORT)
    # stats beside the export, named after it (Mountains.glb -> mountains.json), so exports never overwrite each other's
    stats_path = os.path.join(OUT, os.path.splitext(os.path.basename(GLB))[0].lower() + ".json")
    merged = STATS
    if "each" in ARGS[1:] and os.path.exists(stats_path):  # one file a piece: re-exporting some must keep the rest's stats
        with open(stats_path) as fh:
            merged = {**json.load(fh), **STATS}
    with open(stats_path, "w") as fh:
        json.dump(merged, fh, indent=2)


# ================================================================ review renders
def put(name, at, yaw=0.0, scale=1.0, colour=None):
    c = OBJ[name].copy()
    scene.collection.objects.link(c)
    c.location = TB(at)
    c.rotation_euler = (0, 0, math.radians(yaw))
    c.scale = (scale,) * 3
    c.hide_render = False
    if colour:
        c.data = c.data.copy()
        c.data.materials.clear()
        c.data.materials.append(sk.flat_material(name + "Tint", colour, 0.35))
    return c


if DO_RENDER:
    dm = stage()
    shots = {
        "GraniteTor": ((0, 0, 0), (4.0, 9.0, -30.0), (0, 4.5, 0), 34),
        "GraniteCrag": ((0, 0, 0), (5.0, 10.0, -32.0), (0, 8.0, 0), 34),
        "RedLedge": ((0, 0, 0), (8.0, 12.0, -48.0), (0, 4.0, 0), 34),
        "Scree": ((0, 0, 0), (6.0, 14.0, -34.0), (0, 0.5, 0), 34),
        "LavaRock": ((0, 0, 0), (3.0, 6.0, -20.0), (0, 2.0, 0), 34),
        "CaveMouth": ((0, 0, 0), (8.0, 14.0, -62.0), (0, 12.0, 0), 34),
    }
    for name, (at, eye, look, lens) in shots.items():
        if name not in OBJ:
            continue
        dm.location = TB((at[0] - 6.0 if name != "CaveMouth" else 0.0, 0, at[2] - 4.0))
        o = put(name, at)
        shoot("mountains_" + name, eye, look, lens, (1400, 900))
        bpy.data.objects.remove(o)
    if "OreVein" in OBJ:
        dm.location = TB((-13.0, 0, 1.0))
        shown = []
        for k, (colour, x) in enumerate((((196, 112, 64), -7.0), ((214, 218, 226), 0.0), ((236, 190, 70), 7.0))):
            shown.append(put("OreVein", (x, 0, 0), 25 * k))
            shown.append(put("OreVeinOre", (x, 0, 0), 25 * k, colour=colour))
        shoot("mountains_OreVeins", (-3.0, 8.0, -21.0), (-3.0, 1.8, 0), 34, (1400, 800))
        for o in shown:
            bpy.data.objects.remove(o)
    if "Hoodoo" in OBJ and "HoodooCluster" in OBJ:
        dm.location = TB((-4.0, 0, -6.0))
        o = put("Hoodoo", (0, 0, 0))
        shoot("mountains_Hoodoo", (6.0, 12.0, -44.0), (0.0, 15.0, 0.0), 34, (1100, 1300))
        bpy.data.objects.remove(o)
        dm.location = TB((-8.0, 0, -26.0))
        o = put("HoodooCluster", (0, 0, 0))
        shoot("mountains_HoodooCluster", (14.0, 18.0, -78.0), (0.0, 16.0, 0.0), 34, (1500, 1000))
        bpy.data.objects.remove(o)
        # the badlands at a player's eye, like the Studio shot of the terrain hoodoos
        dm.location = TB((3.0, 0, -30.0))
        scene_objs = [put("HoodooCluster", (-18, 0, 20), 30), put("Hoodoo", (14, 0, 4), 0), put("Hoodoo", (30, 0, 40), 140, 1.3),
                      put("HoodooCluster", (46, 0, 90), 200, 1.2), put("Hoodoo", (-40, 0, 70), 80, 0.9), put("Hoodoo", (8, 0, 120), 260, 1.5)]
        dm.location = TB((-14.0, 0, -22.0))
        shoot("mountains_HoodooBadlands", (0.0, 6.0, -42.0), (4.0, 14.0, 40.0), 26, (1600, 900))
        for o in scene_objs:
            bpy.data.objects.remove(o)
    for name, tiles in BIG.items():
        for t in tiles:
            t.hide_render = False
        if name == "SierraPeak":
            dm.location = TB((-40.0, 0, -160.0))
            shoot("mountains_SierraPeak", (230.0, 110.0, -560.0), (0.0, 135.0, 0.0), 30, (1500, 1000))
            shoot("mountains_SierraPeak_foot", (-30.0, 6.0, -178.0), (10.0, 120.0, 0.0), 22, (1500, 1000))
        elif name in ("GranitePeak", "RedPeak"):
            dm.location = TB((-40.0, 0, -230.0))
            shoot(f"mountains_{name}", (300.0, 140.0, -620.0), (0.0, 120.0, 0.0), 30, (1600, 900))
            shoot(f"mountains_{name}_foot", (40.0, 6.0, -290.0), (0.0, 120.0, 0.0), 22, (1600, 900))
        elif name == "RedMesa":
            dm.location = TB((-30.0, 0, -200.0))
            shoot("mountains_RedMesa", (300.0, 120.0, -620.0), (0.0, 55.0, 0.0), 30, (1600, 900))
            shoot("mountains_RedMesa_foot", (40.0, 6.0, -330.0), (0.0, 70.0, 0.0), 22, (1600, 900))  # outside the apron
        else:
            dm.location = TB((-20.0, 0, -80.0))
            shoot("mountains_RedCliff", (90.0, 55.0, -380.0), (0.0, 70.0, 0.0), 30, (1600, 900))
            shoot("mountains_RedCliff_foot", (8.0, 6.0, -96.0), (0.0, 85.0, 0.0), 22, (1500, 1000))
        for t in tiles:
            t.hide_render = True
    kit_rows = (("cliffkit_sandstone", ("CliffEndRight", "CliffWall", "CliffCornerOut", "CliffCornerIn", "CliffEndLeft")),
                ("cliffkit_heights", ("CliffWall", "CliffWallMid", "CliffWallLow")),
                ("cliffkit_granite", ("GraniteWall", "GraniteCornerOut")))
    for shot, names in kit_rows:  # the cliff kit's modules side by side, 150 studs apart
        if all(n in OBJ for n in names):
            dm.location = TB((-40.0, 0, -130.0))
            shown = [put(n, ((k - (len(names) - 1) / 2) * 150.0, 0, 0)) for k, n in enumerate(names)]
            shoot(shot, (0.0, 170.0, -760.0), (0.0, 35.0, 0.0), 30, (1800, 900))
            for o in shown:
                bpy.data.objects.remove(o)
    if "BeachStones" in OBJ:  # ten studs across: too small for the kit row
        dm.location = TB((0.0, 0, -6.0))
        shown = [put("BeachStones", (0, 0, 0))]
        shoot("cliffkit_beachstones", (0.0, 9.0, -34.0), (0.0, 1.5, 0.0), 30, (1600, 900))
        for o in shown:
            bpy.data.objects.remove(o)
    if not ONLY:
        # a slope's worth together: crag on top, tors and ledge below, scree at the foot
        dm.location = TB((0.0, 0, -6.0))
        group = [put("GraniteCrag", (-14, 0, 22), 20), put("GraniteTor", (12, 0, 16), 60), put("Scree", (-2, 0, 8), 0),
                 put("RedLedge", (30, 0, 34), -15), put("LavaRock", (-24, 0, 6), 30)]
        shoot("mountains_lineup", (2.0, 13.0, -46.0), (2.0, 7.0, 14.0), 30, (1800, 900))
