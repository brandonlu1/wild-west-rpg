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
	until Brand rolls exist). In Studio, to try another: give Workspace the
	string attribute "DevBrand" (for example "Deadeye"); BrandService hands it
	to every player's character at once and on every respawn.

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
	-- What kind of active power: "spin" (Dust Devil: rise, spin and spray
	-- shots all round), "beam" (Deadeye: kneel, charge, one beam ahead) or
	-- "barrage" (Hailstorm: a gatling sprays rounds up in a spiral, and they
	-- rain down round the shooter).
	kind: "spin" | "beam" | "barrage",
	cooldown: number, -- seconds from the end of one use to the next
	-- The active power, in two halves: before the shooting starts
	-- (riseSeconds: Dust Devil's rise, Deadeye's kneel, draw and charge) and
	-- from it on (fireSeconds: Dust Devil's spin, Deadeye's beam and recovery).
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
	-- Movement Config.Clips slots. A spin Brand has `rise` and `spin` (held
	-- poses, one per half); a beam Brand has `whole`, one clip for the whole
	-- power, started with it.
	clips: { [string]: string },
	-- Beam Brands only. The phases inside the two halves, in seconds:
	-- drawSeconds + chargeSeconds = riseSeconds, beamSeconds +
	-- recoverSeconds = fireSeconds. `radius` is the beam's reach (it stops
	-- at the first solid thing) and `width` its thickness for hits.
	drawSeconds: number?,
	chargeSeconds: number?,
	beamSeconds: number?,
	recoverSeconds: number?,
	width: number?,
	sniperIn: number?, -- seconds in that the rifle appears in the hand
	sniperOut: number?, -- and is put away
	cameraDistance: number?, -- your camera pulls back to this (default Config.BrandLook.cameraDistance)
	-- Barrage Brands only (Hailstorm). Phases: draw (drawSeconds), charge
	-- (chargeSeconds: the barrels spin up), fire (spraySeconds: a round goes
	-- up every shotEvery while the body turns at turnsPerSecond) and recover
	-- (recoverSeconds). Each round lands rainDelay seconds after it went up,
	-- somewhere between innerRadius and radius studs out from where the
	-- shooter stood, the way the gun pointed as it fired it (so the rain
	-- follows the spiral). It hits everyone within `splash` studs of where it
	-- lands (not the shooter) for `damage`, up to `cap` in all to any one
	-- target in one use. Brand.round works out each round for the server and
	-- every client alike.
	spraySeconds: number?,
	rainDelay: number?,
	innerRadius: number?,
	splash: number?,
	cap: number?,
	elevation: number?, -- degrees the gatling points above level while it sprays
	gatlingIn: number?, -- seconds in that the gatling appears in the hands
	gatlingOut: number?, -- and is put away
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
		kind = "spin",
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
	-- Legendary. User, 2026-12-01: "a sniper special move where the player
	-- crouches down, pulls out their sniper, and fires a big anime style
	-- energy beam in front of them, dealing massive damage to those hit".
	-- Named from the design's list of Brands. The timings must match the
	-- DeadeyeShot clip (make_clips.py DEADEYE_*).
	Deadeye = {
		key = "Deadeye",
		name = "Deadeye",
		rarity = "Legendary",
		text = "Drop to one knee, shoulder your rifle and fire a beam that tears through everyone in front of you.",
		kind = "beam",
		cooldown = 2, -- dev value, like Dust Devil's
		-- One big wind-up, then the flash and a beam that fades (user,
		-- 2026-12-01). The charge was 0.5 s at first: too short to read as big.
		riseSeconds = 1.35, -- kneel and draw 0.5, charge 0.85
		fireSeconds = 1.2, -- beam 0.7, recover 0.5
		drawSeconds = 0.5,
		chargeSeconds = 0.85,
		beamSeconds = 0.7,
		recoverSeconds = 0.5,
		sniperIn = 0.2,
		sniperOut = 2.35,
		hover = 0, -- stays on the ground
		drift = 0, -- planted
		turnsPerSecond = 0,
		shotEvery = 1.2, -- one shot: the beam (Brands.shots)
		radius = 180, -- the beam's reach, studs (90 at first; user, 2026-12-02: "make it twice as long", a sniper shot)
		width = 6, -- a target whose body is within 3 studs of the beam's line is hit
		damage = 100, -- once to each target the beam touches: a Gunslinger (120) is left on 20
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1, -- power 10: x1.9
		radiusPerPower = 0.01,
		maxPower = 100,
		clips = { whole = "deadeyeShot" },
		cameraDistance = 16, -- back over the shoulder, looking down the beam
	},
	-- Legendary. User, 2026-12-01: "like a gattling gun. so basically we would
	-- shoot the gattling gun in a spiral into the air, and the bullets would
	-- fall down and do AOE damage to everyone in a radius". Not one of the
	-- design's named Brands. The timings must match the HailstormShot clip
	-- (make_clips.py HAILSTORM_*).
	Hailstorm = {
		key = "Hailstorm",
		name = "Hailstorm",
		rarity = "Legendary",
		text = "Plant your feet and hose a gatling at the sky; the rounds come down as a storm on everyone around you.",
		kind = "barrage",
		cooldown = 2, -- dev value, like the others
		riseSeconds = 0.7, -- draw 0.4, spin-up 0.3
		fireSeconds = 1.9, -- spray 1.4, recover 0.5
		drawSeconds = 0.4,
		chargeSeconds = 0.3,
		spraySeconds = 1.4,
		recoverSeconds = 0.5,
		gatlingIn = 0.1,
		gatlingOut = 2.5,
		hover = 0, -- stays on the ground
		drift = 0, -- planted
		turnsPerSecond = 0.75, -- just over one full turn while spraying, so the rain rings the shooter
		shotEvery = 0.04, -- 35 rounds
		elevation = 62,
		rainDelay = 1.0, -- the rain falls from 1.7 s to 3.1 s, after the shooter can move again
		radius = 22, -- Dust Devil's reach; the warning ring is drawn here
		innerRadius = 4, -- nothing lands this close: the shooter's own spot is safe
		splash = 5.5,
		damage = 16, -- per round, to each target within `splash`
		cap = 80, -- most one target takes from one use (power 1): a Gunslinger (120) survives on 40
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1, -- power 10: x1.9 (the cap grows the same)
		radiusPerPower = 0.02,
		maxPower = 100,
		clips = { whole = "hailstormShot" },
		cameraDistance = 30, -- far enough to see the whole circle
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

-- How many shots one use fires (a barrage: rounds sprayed up).
function module.shots(brand: Brand): number
	if brand.kind == "barrage" then
		return math.floor((brand.spraySeconds or 0) / brand.shotEvery + 1e-6)
	end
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
