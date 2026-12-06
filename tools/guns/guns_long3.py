"""Long guns, round 3: rifles and shotguns, detailed and polished (gunkit3).

Grip space as the game's long guns use it (tools/animations/weapons/longguns.py):
the right hand at the origin on the stock's wrist, the butt 0.8 behind it, the
sights about 0.22 above it, the forend from 0.55 to 1.25 ahead (the left hand at
0.62), the loading gate on the right of the receiver.
"""
import gunkit3 as kit

RARITY_RANK = {"Common": 0, "Rare": 1, "Epic": 2, "Legendary": 3}


def entry(key, name, cls, tier, rarity, theme, inspiration, signature, build):
    return {"key": key, "name": name, "cls": cls, "tier": tier, "rarity": rarity,
            "rarity_rank": RARITY_RANK[rarity], "theme": theme, "inspiration": inspiration,
            "signature": signature, "build": build}


def trailboss_repeater(g):
    """The frontier lever rifle: octagon barrel, case-hardened receiver, magazine tube
    under the barrel, buckhorn rear sight, big lever loop, crescent butt."""
    z = 0.22
    g.barrel("Barrel", "Blued", 0.5, 2.45, 0.042, z, sides=8)
    top = z + 0.045
    g.outline("FrontSight", "Blued", [(2.33, top - 0.006, "c"), (2.4, top - 0.006, "c"), (2.4, top + 0.025),
                                      (2.37, top + 0.035)], 0.018, bevel=0.003)
    g.outline("RearSight", "Blued", [(0.92, top - 0.006, "c"), (0.99, top - 0.006, "c"), (0.99, top + 0.036),
                                     (0.977, top + 0.046), (0.966, top + 0.024), (0.944, top + 0.024),
                                     (0.933, top + 0.046), (0.92, top + 0.036)], 0.05, sub=1, bevel=0.003)
    mz = z - 0.08
    g.cyl("Magazine", "Blued", (0, 0.5, mz), (0, 2.22, mz), 0.03, seg=18, bevel=0.003)
    g.lathe("MagCap", "Blued", [(0.0, 0.0), (0.033, 0.0), (0.033, 0.03), (0.026, 0.05), (0.0, 0.052)],
            (0, 2.22, mz), seg=18, bevel=0)
    g.outline("FrontBand", "Blued", [(2.16, top + 0.012), (2.21, top + 0.012), (2.21, mz - 0.045),
                                     (2.16, mz - 0.045)], 0.1, bevel=0.012, segs=3)
    # Forend round the barrel and magazine, a metal cap at its tip.
    fz = (top + mz - 0.04) / 2
    g.loft("Forend", "Walnut", [((0, 0.53, fz), 0.054, 0.055, 0.06, 2.4), ((0, 0.9, fz), 0.056, 0.055, 0.062, 2.4),
                                ((0, 1.25, fz), 0.054, 0.052, 0.058, 2.4)], n=18, per=2, bevel=0.0, smooth=50)
    g.loft("ForendCap", "Blued", [((0, 1.25, fz), 0.058, 0.056, 0.062, 2.4), ((0, 1.29, fz), 0.056, 0.054, 0.06, 2.4)],
           n=18, per=1, bevel=0.004)
    # Receiver: flat sides, a sloping tang into the wrist, the ejection port on top.
    rcv = g.outline("Receiver", "CaseHard", [
        (0.53, z + 0.045, "c"), (0.53, z - 0.18, "c"), (0.48, z - 0.205), (0.15, z - 0.205), (0.08, z - 0.195),
        (0.03, z - 0.16), (0.0, z - 0.1), (0.0, z - 0.02), (0.04, z + 0.015), (0.15, z + 0.03),
        (0.45, z + 0.045, "c")], 0.11, bevel=0.012, segs=3)
    g.cut(rcv, kit.bm_box((0, 0.33, z + 0.05), (0.05, 0.2, 0.03)))
    g.outline("Gate", "Blued", [(0.36, z - 0.08), (0.36, z - 0.14), (0.24, z - 0.14), (0.22, z - 0.11),
                                (0.24, z - 0.08)], 0.01, x=0.058, bevel=0.003)
    for i, (y, zz) in enumerate(((0.13, z - 0.06), (0.45, z - 0.15), (0.09, z - 0.16))):
        g.screw(f"Screw{i}", (0.055, y, zz), r=0.012, mirror=True)
    g.lathe("SaddleRing", "Blued", [(0.03, -0.006), (0.038, -0.006), (0.038, 0.006), (0.03, 0.006)],
            (-0.063, 0.2, z - 0.07), (1, 0, 0), seg=18, bevel=0)
    g.outline("Hammer", "CaseHard", [(0.06, z - 0.02), (0.055, z + 0.04), (0.03, z + 0.07), (-0.02, z + 0.09, "c"),
                                     (-0.038, z + 0.08, "c"), (0.0, z + 0.05), (0.02, z + 0.01), (0.02, z - 0.03)],
              0.04, bevel=0.005)
    # The lever: a loop for the fingers behind the trigger.
    g.band("Lever", "Blued", [(0.47, z - 0.2), (0.32, z - 0.215), (0.16, z - 0.22), (0.09, z - 0.25),
                              (0.05, z - 0.3), (0.0, z - 0.34), (-0.08, z - 0.36), (-0.15, z - 0.34),
                              (-0.17, z - 0.29), (-0.12, z - 0.26), (-0.04, z - 0.24), (0.0, z - 0.22)],
           0.028, 0.045, bevel=0.007)
    g.outline("Trigger", "Blued", [(0.07, z - 0.2), (0.075, z - 0.24), (0.06, z - 0.28), (0.045, z - 0.275),
                                   (0.05, z - 0.24), (0.05, z - 0.2)], 0.024, bevel=0.004)
    g.stock("Stock", "Walnut", 0.02, -0.8, z + 0.0, z - 0.04, z - 0.42, z - 0.21, w_wrist=0.046, w_butt=0.068,
            plate="CaseHard")


def messenger_gun(g):
    """The coach double: side-by-side barrels with a rib, fences at the breech,
    side-lock plates, two hammers, two triggers, a straight walnut stock."""
    z = 0.2
    for side, x in (("R", 0.046), ("L", -0.046)):
        g.barrel("Barrel" + side, "Blued", 0.42, 1.88, 0.046, z, x=x)
    g.box("Rib", "Blued", (0, 1.15, z + 0.04), (0.03, 1.44, 0.02), bevel=0.005)
    g.box("UnderRib", "Blued", (0, 1.15, z - 0.04), (0.03, 1.44, 0.02), bevel=0.005)
    g.sphere("Bead", "Brass", (0, 1.84, z + 0.056), 0.011)
    for k, y in enumerate((0.75, 1.55)):
        g.lathe(f"Band{k}", "Brass", [(0.0, 0.0), (0.096, 0.0), (0.1, 0.006), (0.1, 0.024), (0.096, 0.03), (0.0, 0.03)],
                (0, y, z), seg=28, bevel=0)
    g.loft("Forend", "Walnut", [((0, 0.45, z - 0.06), 0.072, 0.03, 0.04, 2.4), ((0, 0.8, z - 0.06), 0.07, 0.03, 0.042, 2.4),
                                ((0, 0.98, z - 0.065), 0.05, 0.022, 0.025, 2.2)], n=18, per=2, bevel=0.0, smooth=50)
    act = g.outline("Action", "CaseHard", [
        (0.46, z + 0.05), (0.46, z - 0.12, "c"), (0.4, z - 0.14), (0.1, z - 0.145), (0.04, z - 0.12), (0.0, z - 0.06),
        (0.0, z + 0.04), (0.06, z + 0.07), (0.38, z + 0.065)], 0.17, bevel=0.014, segs=3)
    g.outline("LockPlate", "CaseHard", [(0.34, z + 0.04), (0.34, z - 0.09), (0.08, z - 0.1), (-0.12, z - 0.07),
                                        (-0.15, z - 0.035), (-0.12, z), (0.08, z + 0.035)], 0.012, x=0.088,
              bevel=0.004, mirror=True)
    for i, (y, zz) in enumerate(((0.28, z - 0.03), (0.0, z - 0.03))):
        g.screw(f"LockScrew{i}", (0.095, y, zz), r=0.012, mirror=True)
    # Two side hammers, their spurs curling back over the wrist.
    g.outline("Hammer", "CaseHard", [(0.12, z + 0.0), (0.12, z + 0.06), (0.1, z + 0.1), (0.06, z + 0.13, "c"),
                                     (0.035, z + 0.12, "c"), (0.07, z + 0.08), (0.08, z + 0.03), (0.08, z - 0.0)],
              0.035, x=0.065, bevel=0.005, mirror=True)
    g.outline("TopLever", "Blued", [(0.06, z + 0.075), (-0.1, z + 0.07), (-0.115, z + 0.055), (0.06, z + 0.055)],
              0.045, bevel=0.005)
    g.band("Guard", "Blued", [(0.34, z - 0.14), (0.25, z - 0.165), (0.18, z - 0.235), (0.1, z - 0.265),
                              (0.02, z - 0.255), (-0.04, z - 0.215), (-0.07, z - 0.17)], 0.024, 0.05, bevel=0.006)
    for i, y in enumerate((0.2, 0.13)):
        g.outline(f"Trigger{i}", "Blued", [(y, z - 0.14), (y + 0.006, z - 0.18), (y - 0.008, z - 0.215),
                                           (y - 0.024, z - 0.21), (y - 0.016, z - 0.18), (y - 0.018, z - 0.14)],
                  0.024, bevel=0.004)
    g.stock("Stock", "Walnut", 0.02, -0.8, z + 0.05, z + 0.0, z - 0.36, z - 0.14, w_wrist=0.05, w_butt=0.072,
            plate="Blued")


GUNS = [
    entry("TrailbossRepeater", "Trailboss Repeater", "Rifle", 1, "Common", "Frontier",
          "The 1873 lever repeater: RDR2's Lancaster, Rooster Cogburn's spin-cock",
          "Lever Rush: four quick shots", trailboss_repeater),
    entry("MessengerGun", "Messenger Gun", "Shotgun", 1, "Common", "Frontier",
          "The Wells Fargo coach gun: RDR2's double-barrel",
          "Both Barrels: a close blast that knocks enemies back", messenger_gun),
]
