"""Round 4 style test: anime guns that feel earned.

A full pistol ladder (Common, Rare, Epic, Legendary) shows how much more a gun gets
as it climbs, plus a Legendary rifle and a Legendary shotgun. Commons and Rares
restyle their round 3 builds; the Legendary revolver is built from scratch on anime
proportions (a heavy shroud, an oversized cylinder, glow channels, wings).
"""
import math

import animekit as ak
import gunkit3 as kit
import guns_pistols3 as p3
import guns_rifles3
import guns_shotguns3

RARITY_RANK = {"Common": 0, "Rare": 1, "Epic": 2, "Legendary": 3}
_BASE = {e["key"]: e for m in (p3, guns_rifles3, guns_shotguns3) for e in m.GUNS}


def entry(key, rarity, look, build, name=None, cls="Pistol"):
    base = _BASE.get(key, {})
    return {**base, "key": key, "name": name or base.get("name", key), "cls": base.get("cls", cls),
            "rarity": rarity, "rarity_rank": RARITY_RANK[rarity], "look": look, "build": build}


def band_ring(g, name, role, y, z, r_in, r_out, length):
    """A ring round a barrel at y, its section rounded at the edges."""
    e = min(0.004, length / 4)
    g.lathe(name, role, [(r_in, 0.0), (r_out - e, 0.0), (r_out, e), (r_out, length - e), (r_out - e, length),
                         (r_in, length)], (0, y, z), seg=32, bevel=0)


def blade_pts(root, length, angle, width, bend=0.0, start=0.0, steps=14):
    """A pointed blade (a feather, a fin) from `root` toward `angle` degrees above -Y:
    a rounded root, widest a third of the way, a sharp tip, its spine bowed by `bend`."""
    a = math.radians(angle)
    d = kit.Vector((-math.cos(a), math.sin(a)))
    up = kit.Vector((math.sin(a), math.cos(a)))
    top, bottom = [], []
    for k in range(steps + 1):
        t = start + (1 - start) * k / steps
        spine = kit.Vector(root) + d * length * t + up * bend * math.sin(math.pi * t)
        w = width * math.sin(math.pi * min(t, 0.999) ** 0.6) * (1 - t) ** 0.25 + 1e-4
        top.append(spine + up * w * 0.55)
        bottom.append(spine - up * w * 0.45)
    return [(p.x, p.y) for p in top + list(reversed(bottom))]


def wing(g, name, root, x, feathers, flare, gem_role="GemStar", spine="GlowStar"):
    """A wing spread out from a side face: gold feather blades fanned in one plane
    tilted `flare` degrees out from upright, a glowing line down each spine, a gem at
    the root. feathers: (length, angle, width) each, angle measured back from -Y."""
    for k, (length, angle, width) in enumerate(feathers):
        bend = 0.015 + 0.008 * k
        for part, role, t, scale, start in (("", "Gold", 0.012, 1.0, 0.0), ("Spine", spine, 0.016, 0.16, 0.12)):
            pts = blade_pts(root, length * (0.8 if part else 1.0), angle, width * scale, bend, start)
            bm = p3.bm_slab(pts, t, x + 0.004 * k)
            ak.flared(bm, flare, (x, root[1]))
            g.part(f"{name}{k}{part}", role, bm, bevel=0.003 if not part else 0, mirror=True)
    ak.gem(g, name + "Gem", gem_role, (x + 0.012, root[0], root[1]), 0.028, (1, 0, 0), mirror=True)


# The ladder ------------------------------------------------------------------------------

def peacekeeper(g):
    """Common: the plain frontier revolver, as round 3 built it."""
    _BASE["Peacekeeper"]["build"](g)


def lawmans_breaktop(g):
    """Rare, the marshal's gun: nickel with navy enamel shields, gold furniture, a gold
    sheriff's star with a sapphire on each side and on the grips."""
    _BASE["LawmansBreaktop"]["build"](g)
    ak.recolor(g, {"BackStrap": "Gold", "FrontStrap": "Gold", "Guard": "Gold", "Latch": "Gold", "Trigger": "Gold",
                   "Hinge": "Gold", "Lanyard": "Gold", "LanyardStud": "Gold", "Hammer": "Nickel",
                   "HammerPad": "Nickel"})
    ak.fin(g, "Shield", "NavyEnamel", [(0.1, 0.36), (0.1, 0.13), (0.05, 0.1), (-0.03, 0.12), (-0.055, 0.24),
                                       (-0.03, 0.34)], 0.006, x=0.073, mirror=True, bevel=0.002)
    ak.star_badge(g, "Star", "Gold", (0.025, 0.235), 0.05, 0.078, gem_role="GemSapphire")
    ak.star_badge(g, "GripStar", "Gold", (-0.1, -0.12), 0.045, 0.086, gem_role="GemSapphire")
    band_ring(g, "BandBreech", "Gold", 0.47, 0.32, 0.05, 0.061, 0.03)
    band_ring(g, "BandEnamel", "NavyEnamel", 0.78, 0.32, 0.05, 0.058, 0.09)
    band_ring(g, "BandMuzzle", "Gold", 1.22, 0.32, 0.05, 0.061, 0.03)


def big_iron(g):
    """Epic, the outlaw king's horse pistol: black chrome and gold, a crimson dorsal
    blade edged in gold with a crimson glow down it, crimson fire in the chambers, a
    crimson enamel panel with a ruby on each side of the frame."""
    _BASE["BigIron"]["build"](g)
    ak.recolor(g, {"BarrelOct": "BlackChrome", "BarrelCollar": "Gold", "Barrel": "BlackChrome", "Lug": "BlackChrome",
                   "Arbor": "BlackChrome", "Cylinder": "BlackChrome", "Frame": "BlackChrome",
                   "BottomStrap": "BlackChrome", "Hammer": "Gold", "HammerPad": "Gold", "Lever": "BlackChrome",
                   "LeverKnob": "Gold", "Rammer": "BlackChrome", "RammerHead": "Gold", "Grip": "BloodwoodGrip",
                   "BackStrap": "Gold", "FrontStrap": "Gold", "Guard": "Gold", "CylinderCh*": "GlowCrimson",
                   "NippleCap*": "Gold"})
    ak.drop(g, "Scroll0R", "Scroll0L", "FrameScrew0R", "FrameScrew0L", "FrameScrew0SlotR", "FrameScrew0SlotL")
    # The dorsal blade: steep at the breech, a long falling spine with two notches.
    blade = [(0.47, 0.378, "c"), (0.55, 0.47), (0.6, 0.535, "c"), (0.66, 0.49), (0.74, 0.465, "c"), (0.76, 0.448, "c"),
             (0.79, 0.452, "c"), (0.98, 0.43, "c"), (1.0, 0.415, "c"), (1.03, 0.418, "c"), (1.24, 0.397),
             (1.38, 0.38, "c")]
    pts = kit.spline(blade, sub=4)
    g.part("CrestEdge", "Gold", p3.bm_slab(offset_pts(pts, 0.012), 0.012), bevel=0.003)
    g.part("Crest", "CrimsonEnamel", p3.bm_slab(pts, 0.024), bevel=0.004)
    g.band("CrestGlow", "GlowCrimson", [(0.58, 0.47), (0.75, 0.44), (1.0, 0.405), (1.3, 0.387)], 0.011, 0.034,
           bevel=0)
    for k, y in enumerate((0.165, 0.355)):
        ak.halo(g, f"CylGlow{k}", "GlowCrimson", (0, y, 0.232), (0, 1, 0), 0.147, 0.005)
    inlay(g, "FramePanel", [(0.045, 0.355, "c"), (0.045, 0.13, "c"), (0.0, 0.105), (-0.048, 0.13), (-0.068, 0.22),
                            (-0.058, 0.3), (-0.02, 0.355, "c")], 0.08, panel="CrimsonEnamel")
    ak.gem(g, "FrameRuby", "GemRuby", (0.087, -0.01, 0.235), 0.032, (1, 0, 0), mirror=True)
    ak.gem(g, "GripRuby", "GemRuby", (0.09, -0.115, -0.125), 0.03, (1, 0, 0), mirror=True)


# The Legendary revolver, from scratch -----------------------------------------------------

OATH_Z = 0.34        # bore height
OATH_TOP = 0.44      # top strap and shroud top
OATH_FRONT = 0.455   # the frame's front face, where the shroud starts
OATH_MUZZLE = 1.56
OATH_LUG = 0.25      # the underlug's bottom: barrel and lug about 0.8 of the cylinder's height
OATH_CYL = dict(r=0.142, y0=0.1, y1=0.39)
OATH_COLLAR = (OATH_MUZZLE - 0.245, OATH_MUZZLE - 0.175)  # gold collar, the wings' root
OATH_PANEL_X = 0.065  # the shroud's side face


def offset_pts(pts, d):
    """A closed outline moved `d` outward along its normals (inward if d < 0). The
    winding, not the centroid, says which side is out, so notched outlines work."""
    area = sum(pts[k - 1][0] * p[1] - p[0] * pts[k - 1][1] for k, p in enumerate(pts))
    turn = 1.0 if area > 0 else -1.0
    out = []
    for k, (y, z) in enumerate(pts):
        py, pz = pts[k - 1]
        ny, nz = pts[(k + 1) % len(pts)]
        ty, tz = ny - py, nz - pz
        n = math.hypot(ty, tz) or 1.0
        out.append((y + turn * tz / n * d, z - turn * ty / n * d))
    return out


def inlay(g, name, ctrl, x, panel="Lapis", piping="Gold", grow=0.008):
    """An enamel panel laid on a side face with gold piping round it: the piping is
    the same outline grown by `grow`, set just behind the panel. Returns the panel's
    outer face (x)."""
    pts = kit.spline(ctrl, sub=4)
    grown = offset_pts(pts, grow)
    g.part(name + "Piping", piping, p3.bm_slab(grown, 0.004, x + 0.0005), bevel=0.0015, mirror=True)
    g.part(name, panel, p3.bm_slab(pts, 0.006, x + 0.0015), bevel=0.002, mirror=True)
    return x + 0.0045


def oath_shroud(g):
    """The barrel: a platinum shroud with a full-length underlug, lapis panels piped in
    gold with an engraved oath and a starsteel line on each, a gold vent rib with
    starsteel showing through its windows, a gold collar and crown at the muzzle."""
    z, top, front, muzzle, lug = OATH_Z, OATH_TOP, OATH_FRONT, OATH_MUZZLE, OATH_LUG
    # The muzzle face is upright round the bore, then the underlug sweeps back up
    # under it like a blade's point.
    shroud = p3.slab(g, "Shroud", "Platinum", [
        (front - 0.01, top, "c"), (muzzle - 0.03, top, "c"), (muzzle, top - 0.025, "c"), (muzzle, z - 0.045, "c"),
        (muzzle - 0.035, z - 0.07), (muzzle - 0.09, lug + 0.008), (muzzle - 0.15, lug, "c"), (0.8, lug, "c"),
        (0.66, lug + 0.01), (0.54, lug + 0.018), (front - 0.01, lug + 0.022, "c")], 2 * OATH_PANEL_X, bevel=0.016,
        segs=1)
    g.cut(shroud, kit.bm_cyl((0, muzzle - 0.4, z), (0, muzzle + 0.05, z), 0.033, seg=20))
    g.cyl("ShroudBore", "Bore", (0, muzzle - 0.38, z), (0, muzzle - 0.34, z), 0.033, seg=16, bevel=0)
    # The side panels taper toward the muzzle like a blade; the oath and a starsteel line ride on them.
    face = inlay(g, "Panel", [(0.5, top - 0.02, "c"), (1.1, top - 0.02), (1.27, 0.352, "c"), (1.1, lug + 0.032),
                              (0.64, lug + 0.026), (0.5, lug + 0.03, "c")], OATH_PANEL_X)
    p3.slab(g, "Channel", "GlowStar", [(0.56, 0.298, "c"), (0.56, 0.316, "c"), (1.16, 0.31), (1.25, 0.305, "c"),
                                       (1.16, 0.3)], 0.003, x=face + 0.0015, mirror=True, bevel=0)
    ak.inscription(g, "Oath", "GlowGold", "KEEP THE OATH", (0.84, 0.368), 0.042, face)
    p3.washer(g, "Crown", "Gold", (0, muzzle + 0.004, z), (0, 1, 0), 0.034, 0.056, 0.016)
    c0, c1 = OATH_COLLAR
    p3.slab(g, "Collar", "Gold", [(c0, top + 0.008, "c"), (c1, top + 0.008, "c"), (c1, lug - 0.008, "c"),
                                  (c0, lug - 0.008, "c")], 2 * OATH_PANEL_X + 0.016, bevel=0.008, segs=1)
    rib = p3.slab(g, "Rib", "Gold", [(0.47, top - 0.002, "c"), (muzzle - 0.03, top - 0.002, "c"),
                                     (muzzle - 0.03, top + 0.04, "c"), (0.47, top + 0.04, "c")], 0.036, bevel=0.006,
                  segs=1)
    g.cut(rib, *[kit.bm_box((0, 0.56 + k * 0.106, top + 0.017), (0.1, 0.064, 0.026)) for k in range(9)])
    g.box("RibGlow", "GlowStar", (0, (0.5 + muzzle - 0.06) / 2, top + 0.008), (0.02, muzzle - 0.06 - 0.5, 0.01),
          bevel=0)
    p3.slab(g, "FrontSight", "Gold", [(muzzle - 0.1, top + 0.04, "c"), (muzzle - 0.035, top + 0.04, "c"),
                                      (muzzle - 0.04, top + 0.078), (muzzle - 0.07, top + 0.084)], 0.016, bevel=0.003)
    g.tip = (muzzle, z)


def oath_frame(g):
    """Platinum frame with a lapis panel and a gold star core on each side, a platinum
    cylinder with starsteel in its chambers and flutes."""
    top, front = OATH_TOP, OATH_FRONT
    r, y0, y1 = OATH_CYL["r"], OATH_CYL["y0"], OATH_CYL["y1"]
    cz = OATH_Z - 0.63 * r
    # The rear sweeps down and back over the grip's top so frame and grip read as one.
    body = p3.slab(g, "Frame", "Platinum", [
        (front, top, "c"), (front, 0.17, "c"), (front - 0.03, 0.12), (0.36, 0.085), (0.2, 0.068), (0.1, 0.064),
        (0.03, 0.06), (0.0, 0.056), (-0.06, 0.064), (-0.094, 0.1), (-0.098, 0.18), (-0.085, 0.27), (-0.055, 0.35),
        (-0.015, 0.405), (0.03, 0.432), (0.08, top, "c")], 0.16, bevel=0.016, segs=1)
    window = [(y0 - 0.002, cz + r + 0.002, "c"), (y1 - 0.03, cz + r + 0.002), (y1 + 0.002, cz + r - 0.03),
              (y1 + 0.002, cz - r + 0.03), (y1 - 0.03, cz - r - 0.002), (y0 - 0.002, cz - r - 0.002, "c")]
    g.cut(body, p3.hole(window), kit.bm_box((0, -0.005, 0.38), (0.064, 0.1, 0.2)),
          kit.bm_box((0, 0.25, top), (0.014, 0.36, 0.016)))
    inlay(g, "FramePanel", [(0.075, 0.405, "c"), (0.075, 0.1, "c"), (0.02, 0.085), (-0.05, 0.105), (-0.078, 0.19),
                            (-0.068, 0.29), (-0.035, 0.37), (0.01, 0.405, "c")], 0.08)
    for i, (y, zz) in enumerate(((0.425, 0.145), (0.24, 0.088))):
        g.screw(f"FrameScrew{i}", (0.08, y, zz), r=0.013, role="Gold", mirror=True)
    g.revolver_cylinder("Cylinder", "Platinum", y0, y1, r, cz, shots=6, chamber_at=0.63, glow="GlowStar")
    length = y1 - y0
    for k in range(6):
        a = math.pi / 2 + 2 * math.pi * k / 6 + math.pi / 6
        fx, fz = math.cos(a) * r * 0.86, cz + math.sin(a) * r * 0.86
        g.cyl(f"FluteGlow{k}", "GlowStar", (fx, y0 + length * 0.2, fz), (fx, y1 - length * 0.14, fz), 0.006, seg=8,
              bevel=0)
    p3.washer(g, "CylBand", "Gold", (0, y0 + 0.022, cz), (0, 1, 0), r - 0.01, r + 0.004, 0.022)
    ak.star_badge(g, "Core", "Gold", (0.0, 0.25), 0.066, 0.0895, gem_role="GemStar")
    p3.sa_hammer(g, "Gold", dz=0.035)
    p3.sa_trigger(g, "Gold")
    p3.band_guard(g, "Gold")


OATH_GRIP = [(-0.025, 0.12), (-0.045, 0.0), (-0.073, -0.125), (-0.105, -0.24), (-0.137, -0.325),
             (-0.171, -0.37)]
OATH_WIDTHS = [0.07, 0.075, 0.081, 0.086, 0.088, 0.084]
OATH_BACK = [0.064, 0.069, 0.073, 0.077, 0.077, 0.069]
OATH_FRONT_D = [0.062, 0.066, 0.07, 0.073, 0.073, 0.063]


def gunslingers_oath(g):
    """Legendary, the oath-keeper's gun: platinum, lapis and gold, starsteel running
    through it, its oath engraved down the barrel, gold wings spread from the muzzle
    collar, a lapis grip with a gold star."""
    oath_shroud(g)
    oath_frame(g)
    p3.strapped_grip(g, "Lapis", "Gold", OATH_GRIP, OATH_WIDTHS, OATH_BACK, OATH_FRONT_D)
    p3.butt_cap(g, "ButtCap", "Gold", OATH_GRIP, OATH_WIDTHS, OATH_BACK, OATH_FRONT_D, length=0.03)
    ak.star_badge(g, "GripStar", "Gold", (-0.093, -0.13), 0.05, 0.09, gem_role="GemStar")
    # Hermes' wings: rising up and back off the muzzle collar, only slightly flared, so
    # they shape the side silhouette and open into a V seen from above.
    wing(g, "Wing", (sum(OATH_COLLAR) / 2, OATH_TOP - 0.02), OATH_PANEL_X + 0.008,
         [(0.44, 20, 0.09), (0.38, 34, 0.084), (0.31, 48, 0.078), (0.24, 62, 0.07)], flare=14)


def glow_inset(g, name, outline_role, glow_role, ctrl, t, inset=0.008, x=0.0):
    """A gold shape with a glowing core: the core is the outline moved in by `inset`
    and thicker across X, so it shows on both faces inside a gold border."""
    pts = kit.spline(ctrl, sub=3)
    g.part(name, outline_role, p3.bm_slab(pts, t, x), bevel=0.003)
    g.part(name + "Glow", glow_role, p3.bm_slab(offset_pts(pts, -inset), t + 0.006, x), bevel=0)


STORM_BOLT = [(0.08, 0.23, "c"), (0.2, 0.23, "c"), (0.16, 0.165, "c"), (0.25, 0.165, "c"), (0.09, 0.062, "c"),
              (0.13, 0.14, "c"), (0.055, 0.14, "c")]
STORM_CREST = [(0.02, 0.262, "c"), (0.32, 0.34, "c"), (0.26, 0.344, "c"), (0.64, 0.44, "c"), (0.55, 0.44, "c"),
               (1.02, 0.53, "c"), (0.62, 0.36, "c"), (0.7, 0.356, "c"), (0.37, 0.282, "c"), (0.43, 0.276, "c"),
               (0.1, 0.258, "c")]


def stormcaller(g):
    """Legendary, the storm's rifle: midnight chrome and gold over blue-stained wood, a
    gold lightning crest with a starsteel core rising off the receiver, navy enamel
    panels with a starsteel bolt on each, floating starsteel rings round the barrel."""
    _BASE["Stormcaller"]["build"](g)
    ak.recolor(g, {"Barrel": "MidnightChrome", "Magazine": "MidnightChrome", "Lever": "Gold", "Hammer": "Gold",
                   "Stock": "Stormwood", "Forend": "Stormwood"})
    ak.drop(g, "MedallionR", "MedallionL", "StarR", "StarL", "SidePlateR", "SidePlateL", "RingBar", "SaddleRing",
            "Screw0R", "Screw0L", "Screw0SlotR", "Screw0SlotL", "Screw2R", "Screw2L", "Screw2SlotR", "Screw2SlotL",
            "RearSight", "RearSightSpring", "RearSightElevator")
    face = inlay(g, "Panel", [(0.035, 0.238, "c"), (0.27, 0.238), (0.335, 0.15, "c"), (0.27, 0.058),
                              (0.035, 0.058, "c")], 0.055, panel="NavyEnamel")
    g.part("PanelBolt", "GlowStar", p3.bm_slab(kit.spline(STORM_BOLT), 0.003, face + 0.0015), bevel=0, mirror=True)
    glow_inset(g, "Crest", "Gold", "GlowStar", STORM_CREST, 0.018)
    for k, y in enumerate((1.35, 1.7, 2.05)):
        ak.halo(g, f"Ring{k}", "GlowStar", (0, y, 0.22), (0, 1, 0), 0.085, 0.007)
        ak.halo(g, f"RingGold{k}", "Gold", (0, y - 0.025, 0.22), (0, 1, 0), 0.09, 0.005)


# The riders: glow, gem, and which valley between the four barrels their fire runs down.
RIDERS = (("Conquest", "GlowWhite", "GemDiamond", (0.0, 0.254)),
          ("War", "GlowCrimson", "GemRuby", (0.074, 0.18)),
          ("Famine", "GlowViolet", "GemAmethyst", (-0.074, 0.18)),
          ("Death", "GlowPale", "GemPale", (0.0, 0.106)))
HORSEMEN_MUZZLE_FIRES = ((0.044, 0.224), (-0.044, 0.224), (-0.044, 0.136), (0.044, 0.136))


def four_horsemen(g):
    """Legendary, the riders' gun: black chrome and gold over bloodwood, a bone enamel
    panel on each side engraved AND HELL FOLLOWED in crimson fire over the four riders'
    stones, each rider's fire running down a valley between the barrels and burning
    in a muzzle, a gold crown on the muzzle."""
    _BASE["FourHorsemen"]["build"](g)
    ak.recolor(g, {"Barrel0": "BlackChrome", "Barrel1": "BlackChrome", "Barrel2": "BlackChrome",
                   "Barrel3": "BlackChrome", "Frame": "BlackChrome", "Shield": "BlackChrome", "Arm": "BlackChrome",
                   "Stock": "Bloodwood", "Forend": "Bloodwood"})
    ak.drop(g, "BoreGlow", "HorsemenR", "HorsemenL", "BorderR", "BorderL", "Screw1R", "Screw1L", "Screw1SlotR",
            "Screw1SlotL")
    # A coffin lying along the frame, head to the rear: jet enamel, so the verse burns.
    face = inlay(g, "Panel", [(0.045, 0.17, "c"), (0.11, 0.262, "c"), (0.385, 0.244, "c"), (0.42, 0.17, "c"),
                              (0.385, 0.096, "c"), (0.11, 0.078, "c")], 0.075, panel="JetEnamel")
    ak.inscription(g, "Verse", "GlowCrimson", "AND HELL FOLLOWED", (0.235, 0.198), 0.03, face)
    for k, (rider, glow, stone, (x, z)) in enumerate(RIDERS):
        ak.gem(g, f"{rider}Stone", stone, (face + 0.004, 0.15 + 0.062 * k, 0.135), 0.017, (1, 0, 0), mirror=True)
        g.cyl(f"{rider}Fire", glow, (x, 0.62, z), (x, 1.99, z), 0.012, seg=10, bevel=0)
        fx, fz = HORSEMEN_MUZZLE_FIRES[k]
        g.part(f"{rider}Muzzle", glow, kit.bm_cyl((fx, 2.06, fz), (fx, 2.098, fz), 0.026, seg=16), bevel=0)
    ak.crown(g, "Crown", "Gold", (0, 2.06, 0.18), 0.11, points=8, height=0.075)


GUNS = [
    entry("Peacekeeper", "Common", "Plain blued steel and walnut, as it comes", peacekeeper),
    entry("LawmansBreaktop", "Rare", "Nickel, navy enamel, gold sheriff's stars, sapphires", lawmans_breaktop),
    entry("BigIron", "Epic", "Black chrome and gold, a crimson dorsal blade with a glowing line, crimson fire, "
          "rubies", big_iron),
    entry("GunslingersOath", "Legendary", "Platinum, lapis and gold, starsteel through it, the oath engraved in "
          "light, Hermes' wings", gunslingers_oath),
    entry("Stormcaller", "Legendary", "Midnight chrome over storm-stained wood, a lightning crest, starsteel bolts "
          "and floating rings", stormcaller),
    entry("FourHorsemen", "Legendary", "Black chrome over bloodwood, AND HELL FOLLOWED in fire, four riders' stones "
          "and fires, a crown", four_horsemen),
]
