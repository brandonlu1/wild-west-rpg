"""Sidearm lineup (round 5): distinct, recognisable gun types, each with its own job,
where the coveted versions are great guns in coveted finishes.

This module holds the two revolvers: the Schofield (from the user's reference photo,
a nickel engraved No. 3 with ivory grips) and Last Rites (an original, ominous
revolver). The Desert Eagle-style pistol, the sawed-off and the single-shot live in
guns_deagle.py, guns_sawbones.py and guns_loneshot.py.
"""
import math

import animekit as ak
import gunkit3 as kit
import guns_pistols3 as p3

kit.FINISHES.update({
    # Antique silver: darker than nickel, so it reads as old metal on black iron.
    "DarkSilver": dict(color="7A7D84", metal=1.0, rough=0.3),
    "IronEngraved": dict(color="34363C", metal=1.0, rough=0.34, engrave=True),
    # Black horn: dark, faintly translucent-looking streaks, polished.
    "Horn": dict(color="1C1814", metal=0.0, rough=0.28, mottle=("15120F", "241E19", "2E2620", "181411"),
                 mottle_scale=10.0, coat=0.7),
})

BORE_Z = p3.BORE_Z


# The Schofield ---------------------------------------------------------------------------

SCHOFIELD_HAMMER = [(0.055, 0.3), (0.045, 0.37), (0.015, 0.415), (-0.045, 0.452), (-0.115, 0.488, "c"),
                    (-0.152, 0.482, "c"), (-0.1, 0.448), (-0.045, 0.405), (-0.025, 0.33), (-0.005, 0.25),
                    (0.035, 0.24)]
# The No. 3 grip: long, raked back, flaring to a wide flat butt.
SCHOFIELD_GRIP = [(-0.022, 0.13), (-0.048, 0.01), (-0.082, -0.11), (-0.122, -0.215), (-0.166, -0.292),
                  (-0.21, -0.335)]
SCHOFIELD_WIDTHS = [0.066, 0.07, 0.076, 0.081, 0.085, 0.085]
SCHOFIELD_BACK = [0.06, 0.064, 0.068, 0.073, 0.076, 0.072]
SCHOFIELD_FRONT = [0.058, 0.062, 0.066, 0.07, 0.072, 0.066]


def schofield(g):
    """Rare: the S&W No. 3 Schofield top-break, as in the reference photo: nickel, the
    frame and barrel lug engraved, ivory grips. Its tells: the stirrup latch standing on
    the frame in front of the hammer, the long ribbed barrel, the stepped lug under it,
    the hinge at the frame's front bottom, the long raked grip."""
    z = BORE_Z
    muzzle = 1.46
    cyl_r, cy0, cy1 = 0.118, 0.12, 0.34
    cyl_z = z - 0.63 * cyl_r
    hinge = (0.405, 0.098)
    g.barrel("Barrel", "Nickel", 0.43, muzzle, 0.05, z)
    g.box("Rib", "Nickel", (0, (0.45 + muzzle - 0.012) / 2, z + 0.056), (0.026, muzzle - 0.012 - 0.45, 0.024),
          bevel=0.006, segs=2)
    p3.slab(g, "FrontSight", "Nickel", [(muzzle - 0.1, z + 0.066, "c"), (muzzle - 0.025, z + 0.066, "c"),
                                        (muzzle - 0.035, z + 0.09), (muzzle - 0.065, z + 0.1),
                                        (muzzle - 0.09, z + 0.085)], 0.014, bevel=0.003)
    # The barrel assembly drops from the breech to the hinge; the lug runs two thirds of
    # the barrel, steps up near its front and curves into the barrel.
    p3.slab(g, "Breech", "Nickel", [
        (cy1 + 0.003, 0.404, "c"), (0.43, 0.404), (0.46, 0.393), (0.475, 0.37), (0.482, 0.335), (0.488, 0.29),
        (0.48, 0.22), (0.46, 0.16), (0.445, 0.118), (0.425, 0.08), (0.395, 0.068), (0.37, 0.085), (0.358, 0.125, "c"),
        (cy1 + 0.003, 0.125, "c")], 0.11, bevel=0.012, segs=3)
    p3.slab(g, "Lug", "NickelEngraved", [
        (0.46, 0.312, "c"), (0.99, 0.312, "c"), (1.03, 0.29), (1.0, 0.258), (0.95, 0.248, "c"), (0.9, 0.246, "c"),
        (0.88, 0.228, "c"), (0.56, 0.226, "c"), (0.5, 0.2), (0.47, 0.17, "c")], 0.084, bevel=0.01)
    p3.slab(g, "TopStrap", "Nickel", [(cy1 + 0.02, 0.404, "c"), (0.085, 0.404), (0.065, 0.398), (0.057, 0.386),
                                      (0.065, 0.372), (0.085, 0.369, "c"), (cy1 + 0.02, 0.369, "c")], 0.086,
            bevel=0.008)
    g.cyl("Hinge", "Nickel", (-0.062, hinge[0], hinge[1]), (0.062, hinge[0], hinge[1]), 0.027, seg=18, bevel=0.004)
    g.screw("HingeScrew", (0.062, hinge[0], hinge[1]), r=0.014, role="Nickel", mirror=True)
    p3.light_cylinder(g, "Cylinder", "NickelEngraved", cy0, cy1, cyl_r, cyl_z)
    body = p3.slab(g, "Frame", "NickelEngraved", [
        (0.38, 0.122), (0.37, 0.088), (0.32, 0.072), (0.2, 0.07), (0.13, 0.068), (0.06, 0.055), (0.0, 0.05),
        (-0.1, 0.045), (-0.09, 0.1), (-0.078, 0.17), (-0.066, 0.25), (-0.048, 0.33), (-0.02, 0.385), (0.015, 0.405),
        (0.05, 0.402), (0.07, 0.372, "c"), (cy0 - 0.003, 0.372, "c"), (cy0 - 0.003, 0.12, "c"), (0.36, 0.12, "c")],
        0.14, bevel=0.014, segs=3)
    g.cut(body, kit.bm_box((0, -0.03, 0.36), (0.054, 0.1, 0.2)))
    # The stirrup latch: tall, its thumb piece curling back toward the hammer.
    latch = p3.slab(g, "Latch", "Nickel", [
        (0.04, 0.37, "c"), (0.1, 0.37, "c"), (0.1, 0.405), (0.088, 0.418), (0.06, 0.425), (0.042, 0.446),
        (0.024, 0.452), (0.016, 0.44), (0.03, 0.42), (0.036, 0.4)], 0.1, bevel=0.006)
    g.cut(latch, kit.bm_box((0, 0.07, 0.425), (0.012, 0.08, 0.016)))
    g.screw("LatchScrew", (0.05, 0.072, 0.39), r=0.009, role="Nickel", mirror=True)
    for i, (y, zz) in enumerate(((-0.012, 0.25), (0.05, 0.1), (0.31, 0.095))):
        g.screw(f"FrameScrew{i}", (0.071, y, zz), r=0.014, role="Nickel", mirror=True)
    p3.slab(g, "Hammer", "Nickel", SCHOFIELD_HAMMER, 0.05, bevel=0.007)
    g.box("HammerPad", "Nickel", (0, -0.122, 0.48), (0.062, 0.048, 0.018), rot=(-14, 0, 0), bevel=0.007, segs=2)
    p3.sa_trigger(g, "Nickel")
    p3.band_guard(g, "Nickel")
    p3.strapped_grip(g, "Ivory", "Nickel", SCHOFIELD_GRIP, SCHOFIELD_WIDTHS, SCHOFIELD_BACK, SCHOFIELD_FRONT)
    p3.butt_cap(g, "ButtCap", "Nickel", SCHOFIELD_GRIP, SCHOFIELD_WIDTHS, SCHOFIELD_BACK, SCHOFIELD_FRONT,
                length=0.014)
    gy, gz = SCHOFIELD_GRIP[2]
    g.screw("GripScrew", (0.078, gy - 0.004, gz), r=0.014, role="Nickel", mirror=True)


# Last Rites ------------------------------------------------------------------------------

RITES_MUZZLE = 1.5
RITES_BARREL_R = 0.06  # apothem of the octagonal barrel: the side flats sit at x = 0.06
# The hammer's spur rakes back into a thorn.
RITES_HAMMER = [(0.06, 0.3), (0.05, 0.37), (0.02, 0.412), (-0.03, 0.452), (-0.09, 0.498), (-0.148, 0.532, "c"),
                (-0.118, 0.488), (-0.078, 0.442), (-0.038, 0.385), (-0.02, 0.32), (0.0, 0.25), (0.04, 0.24)]
# A Bisley-type grip: the back rises high behind the hammer and the butt hooks forward.
RITES_GRIP = [(-0.03, 0.13), (-0.052, 0.01), (-0.07, -0.11), (-0.08, -0.22), (-0.076, -0.305), (-0.058, -0.372)]
RITES_WIDTHS = [0.068, 0.072, 0.077, 0.081, 0.081, 0.075]
RITES_BACK = [0.068, 0.071, 0.075, 0.077, 0.073, 0.061]
RITES_FRONT = [0.058, 0.061, 0.065, 0.067, 0.065, 0.056]


def coffin_pts(cy, cz, w, h):
    """An upright coffin outline: narrow head, wide shoulders a third of the way down."""
    return [(cy - w * 0.32, cz + h / 2, "c"), (cy + w * 0.32, cz + h / 2, "c"), (cy + w / 2, cz + h * 0.22, "c"),
            (cy + w * 0.3, cz - h / 2, "c"), (cy - w * 0.3, cz - h / 2, "c"), (cy - w / 2, cz + h * 0.22, "c")]


def last_rites(g):
    """Legendary, an original ominous revolver: blackened iron with antique silver,
    black horn grips, pale graveyard fire in the chambers and ASHES TO ASHES burning along the
    octagonal barrel. A thorn hammer, a fang front sight, a Bisley grip hooking
    forward, a coffin plate with a dark stone."""
    z = BORE_Z
    muzzle = RITES_MUZZLE
    cyl_r, cy0, cy1 = 0.125, 0.1, 0.34
    cyl_z = z - 0.63 * cyl_r
    nose = 0.425
    g.barrel("Barrel", "BlackChrome", nose - 0.01, muzzle, RITES_BARREL_R, z, sides=8)
    ak.inscription(g, "Verse", "GlowPale", "ASHES TO ASHES", (0.86, z), 0.034, RITES_BARREL_R, depth=0.003)
    # The fang: a tall front sight curving forward like a canine.
    p3.slab(g, "Fang", "DarkSilver", [(muzzle - 0.12, z + 0.055, "c"), (muzzle - 0.02, z + 0.055, "c"),
                                      (muzzle - 0.018, z + 0.075), (muzzle - 0.03, z + 0.105),
                                      (muzzle - 0.045, z + 0.125, "c"), (muzzle - 0.06, z + 0.09),
                                      (muzzle - 0.09, z + 0.068)], 0.016, bevel=0.003)
    p3.washer(g, "MuzzleBand", "DarkSilver", (0, muzzle - 0.03, z), (0, 1, 0), RITES_BARREL_R - 0.004,
              RITES_BARREL_R + 0.012, 0.03)
    ej_x, ej_z, ej_end = 0.042, z - 0.07, 1.04
    g.cyl("Ejector", "BlackIron", (ej_x, nose + 0.01, ej_z), (ej_x, ej_end, ej_z), 0.025, seg=16, bevel=0.003)
    g.cyl("EjectorTip", "BlackIron", (ej_x, ej_end, ej_z), (ej_x, ej_end + 0.03, ej_z), 0.019, 0.014, seg=14,
          bevel=0.002)
    g.lathe("EjectorHead", "DarkSilver", [(0.0, 0.0), (0.022, 0.0), (0.024, 0.006), (0.024, 0.015), (0.018, 0.02),
                                          (0.0, 0.02)], (ej_x + 0.02, ej_end - 0.07, ej_z), (1, 0, 0), seg=16,
            bevel=0)
    g.screw("EjectorScrew", (ej_x + 0.026, nose + 0.05, ej_z), r=0.011, role="DarkSilver")
    g.revolver_cylinder("Cylinder", "IronEngraved", cy0, cy1, cyl_r, cyl_z, shots=6, chamber_at=0.63, glow="GlowPale")
    # Pale fire down the flutes, antique silver rims at both ends.
    length = cy1 - cy0
    for k in range(6):
        a = math.pi / 2 + 2 * math.pi * k / 6 + math.pi / 6
        fx, fz = math.cos(a) * cyl_r * 0.86, cyl_z + math.sin(a) * cyl_r * 0.86
        g.cyl(f"FluteFire{k}", "GlowPale", (fx, cy0 + length * 0.2, fz), (fx, cy1 - length * 0.14, fz), 0.005,
              seg=8, bevel=0)
    for name, y in (("RimRear", cy0 + 0.012), ("RimFront", cy1 - 0.012)):
        p3.washer(g, name, "DarkSilver", (0, y, cyl_z), (0, 1, 0), cyl_r - 0.012, cyl_r + 0.003, 0.016)
    g.cyl("BasePin", "DarkSilver", (0, cy1, cyl_z), (0, nose + 0.04, cyl_z), 0.016, seg=14, bevel=0.002)
    g.cyl("BasePinHead", "DarkSilver", (0, nose + 0.03, cyl_z), (0, nose + 0.055, cyl_z), 0.022, seg=16,
          bevel=0.003)
    # The frame: the single-action layout, its back rising higher into the Bisley grip.
    body = p3.slab(g, "Frame", "IronEngraved", [
        (nose - 0.015, 0.402), (nose, 0.385), (nose, 0.26), (nose - 0.025, 0.2), (nose - 0.07, 0.14),
        (nose - 0.12, 0.095), (0.15, 0.085), (0.09, 0.075), (0.05, 0.06), (0.0, 0.045), (-0.108, 0.045),
        (-0.1, 0.1), (-0.092, 0.17), (-0.082, 0.25), (-0.065, 0.34), (-0.035, 0.4), (0.01, 0.415), (0.06, 0.405),
        (0.09, 0.402, "c")], 0.15, bevel=0.014, segs=3)
    g.cut(body,
          kit.bm_box((0, (cy0 + cy1) / 2, cyl_z), (0.3, cy1 - cy0 + 0.004, 2 * cyl_r + 0.004)),
          kit.bm_box((0, -0.005, 0.38), (0.064, 0.1, 0.2)),
          kit.bm_box((0, 0.24, 0.404), (0.013, 0.3, 0.014)))
    p3.slab(g, "Gate", "IronEngraved", [(0.085, 0.3), (0.085, 0.18), (0.06, 0.16), (0.035, 0.18), (0.035, 0.29),
                                      (0.06, 0.31)], 0.012, x=0.078, bevel=0.004)
    for i, (y, zz) in enumerate(((nose - 0.035, 0.2), (0.0, 0.24), (0.06, 0.1))):
        g.screw(f"FrameScrew{i}", (0.076, y, zz), role="DarkSilver", mirror=True)
    p3.slab(g, "Hammer", "DarkSilver", RITES_HAMMER, 0.054, bevel=0.007)
    p3.sa_trigger(g, "DarkSilver")
    p3.band_guard(g, "DarkSilver")
    p3.strapped_grip(g, "Horn", "BlackIron", RITES_GRIP, RITES_WIDTHS, RITES_BACK, RITES_FRONT)
    p3.butt_cap(g, "ButtCap", "DarkSilver", RITES_GRIP, RITES_WIDTHS, RITES_BACK, RITES_FRONT, length=0.02)
    gy, gz = RITES_GRIP[2]
    p3.slab(g, "Coffin", "DarkSilver", coffin_pts(gy - 0.006, gz - 0.02, 0.05, 0.1), 0.008, x=0.08,
            mirror=True, bevel=0.002)
    ak.gem(g, "Stone", "GemPale", (0.086, gy - 0.006, gz - 0.008), 0.014, (1, 0, 0), bezel=None, mirror=True)


GUNS = [
    dict(key="Schofield", name="Schofield", cls="Pistol", rarity="Rare",
         look="Nickel top-break, engraved frame and lug, ivory grips", build=schofield),
    dict(key="LastRites", name="Last Rites", cls="Pistol", rarity="Legendary",
         look="Blackened iron and antique silver, black horn grips, pale grave-fire, ASHES TO ASHES", build=last_rites),
]
