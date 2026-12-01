--!strict
--[[
	Brands: the starsteel powers, once per Brand ("Shared tables" in the
	architecture). The design calls them the rolled power at the heart of the
	game (Common and Rare: passives; Epic: an active power with its own button;
	Legendary: a signature power with its own look and sound).

	Brands are the player's ultimate (user, 2026-11-30: "like ultimate smash
	abilities in super smash bros"). The active ones sit on the Brand input
	(Q). How hard one hits grows with the player's power: Brands.scaled().

	Power is the number attribute "Power" on the Player, set on the server
	(1 when missing). Nothing raises it yet; whatever does later (level, Brand
	mastery, gear) only has to set that attribute. In Studio, to try it:
	  game.Players.<name>:SetAttribute("Power", 10)

	Which Brand a character carries is the string attribute "Brand" on the
	character, also set on the server (BrandService gives everyone Dust Devil
	until Brand rolls exist).

	An active Brand's timings are read inside the movement simulation
	(Shared.Movement.Brand) on the server and the predicting client, so both
	agree on when it rises, spins and lands. Its damage is worked out only on
	the server (BrandService).
]]

export type Brand = {
	key: string,
	name: string,
	rarity: "Common" | "Rare" | "Epic" | "Legendary",
	text: string,
	cooldown: number, -- seconds from the end of one use to the next
	-- The active power, in phases: rise into the air, then spin and fire.
	riseSeconds: number,
	fireSeconds: number,
	hover: number, -- studs above where it started
	drift: number, -- studs a second the player can steer while floating (0: held in place)
	turnsPerSecond: number, -- how fast the body spins while firing
	shotEvery: number, -- seconds between shots, the pistols taking turns (right first)
	-- Each shot hits everyone in `radius` studs with a clear line to them.
	-- Measured across the ground from under the character; clients draw the
	-- border at the same distance.
	radius: number,
	damage: number, -- per shot, to each target, at power 1
	finisher: string, -- the hit weight of the last shot (FeelTuning.weights); the rest are "Gunshot"
	hitsPlayers: boolean, -- other players get hit too (no PvP zone rules exist yet)
	-- Growth with power, per point above 1.
	damagePerPower: number, -- share of `damage` added
	radiusPerPower: number, -- share of `radius` added
	maxPower: number, -- power above this counts as this
	clips: { rise: string, spin: string }, -- Movement Config.Clips slots
}

local Brands: { [string]: Brand } = {
	-- Legendary. The first Brand built (user, 2026-11-30: the player floats up
	-- and spins in a circle firing both pistols, and everyone in the radius is
	-- hit). Named from the design's list of Brands.
	DustDevil = {
		key = "DustDevil",
		name = "Dust Devil",
		rarity = "Legendary",
		text = "Rise into the air and spin like a whirlwind, both pistols blazing at everyone around you.",
		cooldown = 2, -- dev value (user, 2026-11-30); a real ultimate wants far longer
		riseSeconds = 0.3,
		fireSeconds = 2.2,
		hover = 4.5,
		drift = 4,
		turnsPerSecond = 1.5,
		shotEvery = 0.1, -- 22 shots, 11 from each pistol
		radius = 22,
		damage = 6, -- 132 over the whole spin at power 1: a Gunslinger (120) caught for all of it drops
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1, -- power 10: x1.9
		radiusPerPower = 0.02, -- power 10: x1.18
		maxPower = 100,
		clips = { rise = "dustDevilRise", spin = "dustDevilSpin" },
	},
}

local module = {}
module.list = Brands

-- The CollectionService tag the server puts on every NPC model that can use
-- a Brand (players' characters need none). Clients draw a Brand's effects
-- for players' characters and for every model with this tag. Such a model
-- carries the same attributes a character does ("Brand", "BrandStart", ...)
-- and its own "Power".
module.USER_TAG = "BrandUser"

-- The Brand a key names, or nil.
function module.get(key: any): Brand?
	if type(key) ~= "string" then
		return nil
	end
	return Brands[key]
end

-- Seconds the whole active power lasts (rise and spin).
function module.seconds(brand: Brand): number
	return brand.riseSeconds + brand.fireSeconds
end

-- How many shots one use fires.
function module.shots(brand: Brand): number
	return math.floor(brand.fireSeconds / brand.shotEvery + 1e-6)
end

-- Damage per shot and radius for a player's power (nil or below 1 counts as 1).
function module.scaled(brand: Brand, power: any): { damage: number, radius: number }
	local p = if type(power) == "number" and power == power then math.clamp(power, 1, brand.maxPower) else 1
	local above = p - 1
	return {
		damage = brand.damage * (1 + brand.damagePerPower * above),
		radius = brand.radius * (1 + brand.radiusPerPower * above),
	}
end

return module
