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
    "twin_holsters": {"HolsterRight": "belt", "HolsterLeft": "belt"},
    "hair_bun": {"HairBun": "hair"},
    "hair_braid": {"HairBraid": "hair"},
    "sunbonnet": {"Sunbonnet": "bonnet"},
    "mask": {"BandanaMask": "mask"},
    "arm_bandana": {"ArmBandana": "mask"},
    "bible": {"Bible": "book", "BibleCross": "brass"},
    "shotgun": {"ShotgunWood": "wood", "ShotgunSteel": "gunmetal"},
    "conductor_cap": {"ConductorCap": "cap", "CapBand": "cap_band", "CapBadge": "brass"},
    "headband": {"Headband": "headband"},
    "scout_hair": {"ScoutHair": "hair", "BraidWraps": "headband"},
    "weaver_hair": {"WeaverHair": "hair", "HairTie": "yarn"},
    "lariat": {"LariatCoil": "rope"},
    "goggles": {"Goggles": "goggle_strap", "GogglesGlass": "glass"},
    "miner_candle": {"CandleHolder": "steel", "Candle": "wax", "CandleFlame": "flame"},
    "pickaxe": {"PickHandle": "wood", "PickHead": "steel"},
    # The trades batch (2026-12-05).
    "top_hat": {"TopHat": "felt", "TopHatBand": "band"},
    "weeper": {"TopHatWeeper": "crepe"},
    "kepi": {"Kepi": "kepi", "KepiVisor": "visor_leather", "KepiBadge": "brass"},
    "sombrero": {"Sombrero": "felt", "SombreroTrim": "trim_silver"},
    "fur_cap": {"FurCap": "fur", "FurTail": "fur", "FurTailRings": "fur_dark"},
    "knit_cap": {"KnitCap": "wool", "KnitCuff": "wool_cuff"},
    "newsboy_cap": {"NewsCap": "cap_cloth"},
    "doctor_bag": {"DoctorBag": "bag", "BagFrame": "brass"},
    "axe": {"AxeHandle": "wood", "AxeHead": "steel"},
    "shovel": {"ShovelHandle": "wood", "ShovelBlade": "steel"},
    "gold_pan": {"GoldPan": "iron", "PanGold": "gold"},
    "camera": {"CameraWood": "camera_wood", "CameraBellows": "bellows", "CameraBrass": "brass"},
    "ladle": {"Ladle": "steel"},
}

GEAR_COLOURS: dict[str, RGB] = {
    "band": (70, 44, 30), "boot": (66, 40, 26), "sole": (30, 22, 17), "steel": (150, 154, 162),
    "trim": (42, 27, 19), "belt": (50, 32, 21), "brass": (214, 170, 90), "wood": (132, 88, 52),
    "straw": (214, 184, 118), "ribbon": (140, 52, 40), "visor": (58, 112, 78), "hair": (58, 40, 30),
    "towel": (232, 228, 214), "bonnet": (220, 210, 186), "book": (28, 24, 24), "gunmetal": (70, 72, 78),
    "cap": (36, 44, 66), "cap_band": (22, 20, 22), "headband": (58, 78, 120), "yarn": (236, 230, 214),
    "rope": (190, 164, 118), "goggle_strap": (60, 42, 30), "glass": (170, 120, 50), "wax": (236, 228, 206),
    "flame": (255, 190, 80),
    "crepe": (24, 22, 24), "kepi": (38, 46, 82), "visor_leather": (22, 20, 22), "trim_silver": (196, 198, 204),
    "fur": (118, 86, 58), "fur_dark": (52, 38, 28), "wool": (150, 44, 38), "wool_cuff": (128, 36, 32),
    "cap_cloth": (96, 92, 84), "bag": (40, 28, 22), "iron": (62, 62, 66), "gold": (236, 186, 70),
    "camera_wood": (140, 92, 54), "bellows": (26, 24, 24),
}
GANG_RED: RGB = (150, 40, 34)  # outfits.GANG_RED, on the outlaws' hat bands and masks
GEAR_COLOURS["mask"] = GANG_RED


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
    # Outlaws for the quest: all wear the gang's red.
    # Bandits: the gang's bandana over the face (3D mask; the face picture keeps a drawn
    # one for when the 3D pieces drop away at distance), round the neck, or on the arm.
    "bandit": Npc("bandit", "bandit", "tan", COWHAND_GEAR + ("mask",), {"felt": (92, 76, 60), "band": GANG_RED}),
    "bandit_b": Npc("bandit_b", "bandit_scar", "brown", COWHAND_GEAR, {"felt": (58, 48, 40), "band": GANG_RED}),
    "bandit_c": Npc("bandit_c", "bandit_patch", "ruddy", COWHAND_GEAR + ("arm_bandana",),
                    {"felt": (104, 96, 86), "band": GANG_RED}),
    "gunslinger": Npc("gunslinger", "gunslinger", "fair", ("flat_hat", "boots", "gunbelt", "twin_holsters"),
                      {"felt": (28, 26, 26), "band": (170, 172, 178), "belt": (30, 24, 20)}),
    "gunslinger_b": Npc("gunslinger_b", "gunslinger", "tan", ("flat_hat", "boots", "gunbelt", "twin_holsters"),
                        {"felt": (110, 84, 60), "band": GANG_RED}),
    "gangster": Npc("gangster", "gangster", "ruddy", ("bowler",), {"felt": (30, 28, 28), "band": GANG_RED}),
    "gangster_b": Npc("gangster_b", "gangster", "deep", ("bowler",), {"felt": (70, 56, 44), "band": GANG_RED}),
    # Women of the town and the trail.
    "waitress": Npc("waitress", "waitress", "fair", ("hair_bun",), {"hair": (120, 72, 40)}),
    "waitress_b": Npc("waitress_b", "waitress", "brown", ("hair_bun",), {"hair": (30, 22, 18)}),
    "pioneer": Npc("pioneer", "pioneer", "ruddy", ("sunbonnet",), {"bonnet": (92, 112, 150)}),
    "pioneer_b": Npc("pioneer_b", "pioneer", "tan", ("sunbonnet",), {"bonnet": (214, 200, 170)}),
    "teacher": Npc("teacher", "teacher", "tan", ("hair_bun",), {"hair": (70, 50, 38)}),
    "cowgirl": Npc("cowgirl", "cowgirl", "fair", ("cattleman", "boots", "hair_braid"),
                   {"felt": (150, 110, 70), "band": (90, 50, 30), "hair": (160, 90, 40)}),
    # The chapel, the jail, the railway, and two Native people of the territory.
    "preacher": Npc("preacher", "preacher", "fair", ("flat_hat", "bible"), {"felt": (26, 24, 24), "band": (40, 36, 34)}),
    "deputy": Npc("deputy", "deputy", "brown", ("cattleman", "boots", "gunbelt", "holster", "shotgun"),
                  {"felt": (120, 92, 64), "band": (60, 40, 28)}),
    "conductor": Npc("conductor", "conductor", "ruddy", ("conductor_cap",)),
    "scout": Npc("scout", "scout", "tan", ("headband", "scout_hair"), {"hair": (24, 20, 18)}),
    "weaver": Npc("weaver", "weaver", "brown", ("weaver_hair",), {"hair": (22, 18, 16)}),
    # Working men stripped to the waist for hot work: shirtless because of the job.
    "horse_breaker": Npc("horse_breaker", "breaker", "brown", ("headband", "scout_hair", "lariat"),
                         {"hair": (24, 20, 18), "headband": (150, 110, 50)}),
    "forge_smith": Npc("forge_smith", "forgeman", "deep", ("hair", "goggles", "hammer"), {"hair": (20, 18, 16)}),
    "miner": Npc("miner", "miner", "ruddy", ("straw_hat", "miner_candle", "pickaxe"),
                 {"straw": (84, 64, 46), "ribbon": (50, 40, 32)}),
    # The trades batch (user, 2026-12-05: "lets make models for all of these"). Shopkeepers
    # for the town screens first.
    "doctor": Npc("doctor", "doctor", "fair", ("bowler", "doctor_bag"), {"felt": (34, 32, 34), "band": (20, 18, 18)}),
    "banker": Npc("banker", "banker", "ruddy", ("top_hat",), {"felt": (24, 22, 24), "band": (14, 12, 14)}),
    "tailor": Npc("tailor", "tailor", "tan", ("hair_bun",), {"hair": (40, 30, 24)}),
    "stable_master": Npc("stable_master", "stableman", "ruddy", ("cattleman", "boots"),
                         {"felt": (110, 84, 60), "band": (50, 36, 26)}),
    "hotel_clerk": Npc("hotel_clerk", "hotelier", "fair", ("hair_parted",), {"hair": (78, 58, 42)}),
    "assayer": Npc("assayer", "assayer", "fair", ("hair", "goggles"), {"hair": (120, 100, 80)}),
    "trapper": Npc("trapper", "trapper", "tan", ("fur_cap",)),
    "fence": Npc("fence", "fence", "ruddy", ("top_hat",), {"felt": (92, 70, 52), "band": (60, 46, 34)}),
    "stage_driver": Npc("stage_driver", "driver", "tan", ("flat_hat", "boots"), {"felt": (130, 108, 80), "band": (60, 44, 30)}),
    "undertaker": Npc("undertaker", "undertaker", "fair", ("top_hat", "weeper"), {"felt": (22, 20, 22), "band": (14, 12, 14)}),
    # Locals of the themed towns (Boot Hill, Fort Ransom, San Lazaro, Elkhorn, Bonanza, Perdition,
    # Meridian City). The trooper is a Buffalo Soldier of the 10th Cavalry.
    "gravedigger": Npc("gravedigger", "gravedigger", "ruddy", ("newsboy_cap", "shovel"), {"cap_cloth": (84, 82, 78)}),
    "trooper": Npc("trooper", "trooper", "deep", ("kepi", "boots", "gunbelt", "holster"),
                   {"belt": (28, 24, 22), "boot": (30, 26, 24), "trim": (20, 18, 18)}),
    "officer": Npc("officer", "officer", "fair", ("kepi", "boots"),
                   {"kepi": (30, 36, 64), "boot": (24, 20, 18), "trim": (16, 14, 14), "brass": (222, 184, 90)}),
    "padre": Npc("padre", "padre", "tan", ("hair",), {"hair": (150, 144, 136)}),
    "vaquero": Npc("vaquero", "vaquero", "brown", ("sombrero", "boots"), {"felt": (150, 118, 82)}),
    "lumberjack": Npc("lumberjack", "lumberjack", "fair", ("knit_cap", "axe"),
                      {"wool": (62, 60, 58), "wool_cuff": (176, 38, 34)}),
    "prospector": Npc("prospector", "prospector", "ruddy", ("flat_hat", "gold_pan"),
                      {"felt": (104, 86, 64), "band": (70, 56, 40)}),
    "card_sharp": Npc("card_sharp", "cardsharp", "fair", ("hair_parted",), {"hair": (24, 20, 18)}),
    "piano_player": Npc("piano_player", "pianist", "brown", ("bowler",), {"felt": (96, 72, 52), "band": (40, 30, 24)}),
    "newsboy": Npc("newsboy", "newsboy", "fair", ("newsboy_cap",), {"cap_cloth": (110, 98, 80)}),
    "photographer": Npc("photographer", "photographer", "fair", ("hair_braid", "camera"), {"hair": (96, 60, 36)}),
    "rail_worker": Npc("rail_worker", "railman", "deep", ("newsboy_cap", "shovel"), {"cap_cloth": (56, 68, 98)}),
    # The caravan crew. The wagon master's coil is the lariat mesh in dark leather: a bullwhip.
    "wagon_master": Npc("wagon_master", "wagonmaster", "tan", ("cattleman", "boots", "lariat"),
                        {"felt": (84, 64, 48), "band": (40, 30, 24), "rope": (60, 40, 28)}),
    "cook": Npc("cook", "cook", "ruddy", ("hair", "ladle"), {"hair": (170, 164, 156), "steel": (64, 64, 70)}),
    # More outlaws for the quest, the gang leader at its end; all in the gang's red.
    "gang_leader": Npc("gang_leader", "boss", "fair", ("cattleman", "boots", "gunbelt", "twin_holsters"),
                       {"felt": (26, 24, 24), "band": GANG_RED, "belt": (30, 24, 20), "boot": (26, 22, 20),
                        "trim": (18, 16, 16)}),
    "rustler": Npc("rustler", "rustler", "tan", ("cattleman", "boots", "lariat"), {"felt": (150, 120, 84), "band": GANG_RED}),
    "claim_jumper": Npc("claim_jumper", "jumper", "ruddy", ("flat_hat", "shotgun"), {"felt": (90, 84, 76), "band": GANG_RED}),
    "train_robber": Npc("train_robber", "robber", "brown", ("flat_hat", "mask", "boots", "gunbelt", "holster"),
                        {"felt": (34, 30, 28), "band": GANG_RED}),
}
