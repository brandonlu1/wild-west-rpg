--!strict
-- The line icon that stands for each item and empty slot until items have 3D previews
-- (the bag's slots, the pick-up feed).

local BY_SLOT: { [string]: string } = {
	Hat = "hat",
	Top = "shirt",
	Hands = "glove",
	Pants = "pants",
	Boots = "boot",
	Charm = "horseshoe",
	Bag = "inventory",
	Sidearm = "revolver",
	LongGun = "rifle",
	Blade = "knife",
	Throwable = "dynamite",
	Tool = "tool",
}

local BY_KEY: { [string]: string } = {
	MessengerGun = "shotgun",
	Lantern = "lantern",
	FieldTonic = "tonic",
	Saddlebags = "inventory",
	CopperOre = "ore",
	SilverOre = "ore",
	GoldOre = "ore",
	StarsteelShard = "shard",
	CoyoteTooth = "shard",
	CoyoteHide = "pelt",
	WolfPelt = "pelt",
	DireWolfPelt = "pelt",
	GiantRattlerSkin = "pelt",
	VenomGland = "bleed",
	ScorpionChitin = "shield",
	BroodChitin = "shield",
}

local OTHER = "parts" -- anything with no slot and no icon of its own

-- Same-shaped ores are told apart by colour.
local TINTS: { [string]: Color3 } = {
	CopperOre = Color3.fromHex("e89a68"),
	SilverOre = Color3.fromHex("dbe8f5"),
	GoldOre = Color3.fromHex("ffd35c"),
}

local ItemIcons = {}

function ItemIcons.slot(slot: string): string
	return BY_SLOT[slot] or OTHER
end

function ItemIcons.of(key: string, def: any?): (string, Color3?)
	local icon = BY_KEY[key] or (def and def.slot and BY_SLOT[def.slot]) or OTHER
	return icon, TINTS[key]
end

return ItemIcons
