"""Who the preview dresses: each NPC's drawn outfit (outfits.py), face
(faces.py), skin, and the few 3D pieces it wears on top. Pure data, no
Blender, so the game's NPC table can be generated from it later.

3D pieces come from two sets: the player gear (tools/gear/gear.py, already in
game: cattleman hat, boots, gun belt, thigh holster) fitted to R6, and the
NPC-only props (props.py: bowler, hammer). Colours are what the game would set
on each piece.
"""
from dataclasses import dataclass, field

RGB = tuple[int, int, int]

SKINS: dict[str, RGB] = {
    "fair": (234, 196, 160),
    "ruddy": (222, 166, 128),
    "tan": (200, 148, 106),
    "brown": (150, 102, 70),
    "deep": (100, 68, 48),
}

# Piece sets. Each maps a piece name to its colour slot.
SETS: dict[str, dict[str, str]] = {
    "cattleman": {"Hat": "felt", "HatBand": "band"},
    "boots": {"BootVamp": "boot", "BootSole": "sole", "Spur": "steel", "BootShaft": "boot", "BootTrim": "trim"},
    "gunbelt": {"GunBelt": "belt", "Buckle": "brass"},
    "holster": {"HolsterRight": "belt"},
    "bowler": {"Bowler": "felt", "BowlerBand": "band"},
    "hammer": {"HammerHandle": "wood", "HammerHead": "steel"},
    "flat_hat": {"FlatHat": "felt", "FlatHatBand": "band"},
    "straw_hat": {"StrawHat": "straw", "StrawHatBand": "ribbon"},
    "eyeshade": {"Eyeshade": "visor"},
    "hair": {"HairCap": "hair"},
    "hair_parted": {"HairParted": "hair"},
    "towel": {"BarTowel": "towel"},
}

GEAR_COLOURS: dict[str, RGB] = {
    "band": (70, 44, 30), "boot": (66, 40, 26), "sole": (30, 22, 17), "steel": (150, 154, 162),
    "trim": (42, 27, 19), "belt": (50, 32, 21), "brass": (214, 170, 90), "wood": (132, 88, 52),
    "straw": (214, 184, 118), "ribbon": (140, 52, 40), "visor": (58, 112, 78), "hair": (58, 40, 30),
    "towel": (232, 228, 214),
}


@dataclass(frozen=True)
class Npc:
    outfit: str
    face: str
    skin: str
    sets: tuple[str, ...]
    colours: dict = field(default_factory=dict)  # overrides of GEAR_COLOURS (e.g. hat felt)

    def colour(self, slot: str) -> RGB:
        return self.colours.get(slot) or GEAR_COLOURS[slot]


COWHAND_GEAR = ("cattleman", "boots", "gunbelt", "holster")
SMITH_GEAR = ("bowler", "hammer")

NPCS: dict[str, Npc] = {
    "drover": Npc("drover", "drover", "tan", COWHAND_GEAR, {"felt": (176, 138, 92)}),
    "trailhand": Npc("trailhand", "kid", "fair", COWHAND_GEAR, {"felt": (48, 42, 38), "band": (120, 34, 30)}),
    "wrangler": Npc("wrangler", "grizzled", "ruddy", ("cattleman", "boots"), {"felt": (124, 114, 100)}),
    "duster": Npc("duster", "drover", "brown", COWHAND_GEAR, {"felt": (196, 168, 120), "band": (40, 30, 24)}),
    "gunsmith": Npc("gunsmith", "gunsmith", "fair", SMITH_GEAR, {"felt": (44, 40, 38), "band": (24, 22, 22)}),
    "gunsmith_b": Npc("gunsmith_b", "grizzled", "deep", SMITH_GEAR, {"felt": (92, 64, 44)}),
    "drover_kid": Npc("duster", "kid", "deep", COWHAND_GEAR, {"felt": (60, 50, 44)}),
    "trail_old": Npc("trailhand", "grizzled", "tan", ("cattleman", "boots", "gunbelt", "holster"),
                     {"felt": (150, 120, 86)}),
    # Town roles (user, 2026-12-04: sheriff, general store clerk, saddler, farmer, bartender).
    "sheriff": Npc("sheriff", "sheriff", "tan", COWHAND_GEAR, {"felt": (34, 30, 28), "band": (96, 90, 84)}),
    "sheriff_b": Npc("sheriff_b", "sheriff", "brown", COWHAND_GEAR, {"felt": (120, 96, 72), "band": (40, 30, 24)}),
    "clerk": Npc("clerk", "clerk", "fair", ("hair", "eyeshade"), {"hair": (70, 48, 32)}),
    "clerk_b": Npc("clerk_b", "clerk", "deep", ("hair", "eyeshade"), {"hair": (24, 20, 18), "visor": (46, 92, 70)}),
    "saddler": Npc("saddler", "saddler", "ruddy", ("flat_hat",), {"felt": (96, 70, 48), "band": (40, 30, 24)}),
    "saddler_b": Npc("saddler_b", "grizzled", "tan", ("flat_hat",), {"felt": (52, 46, 42), "band": (110, 80, 52)}),
    "farmer": Npc("farmer", "farmer", "ruddy", ("straw_hat",)),
    "farmer_b": Npc("farmer_b", "kid", "brown", ("straw_hat",), {"straw": (196, 166, 104), "ribbon": (52, 70, 96)}),
    "bartender": Npc("bartender", "bartender", "fair", ("hair_parted", "towel"), {"hair": (30, 24, 20)}),
    "bartender_b": Npc("bartender_b", "bartender", "tan", ("hair_parted", "towel"), {"hair": (88, 60, 40)}),
}
