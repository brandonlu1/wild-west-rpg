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
	(1 when missing) from the mastery of the Brand on Q (OwnedBrands,
	Shared.Brands.Mastery). In Studio, to try a value until the next mastery
	change: game.Players.<name>:SetAttribute("Power", 10)

	Which Brand a character carries is the string attribute "Brand" on the
	character, set on the server (OwnedBrands: the Brand on Q, a tester's
	pick, or the LOANER). In Studio, to try another: give Workspace the
	string attribute "DevBrand" (for example "Deadeye"); it goes to every
	player's character at once and on every respawn.

	An active Brand's timings are read inside the movement simulation
	(Shared.Movement.Brand) on the server and the predicting client, so both
	agree on when it rises, spins and lands. Its damage is worked out only on
	the server (BrandService).

	Two lists: `list` (Brands.get) holds the Brands that are built and
	playable, with every number their power needs; `pool` (Brands.entry)
	holds every Brand of the design at every rarity, playable or not, for
	ownership, rolls and screens. A Brand joins `list` when its power is
	built (its art is ART work).
]]

export type Rarity = "Common" | "Rare" | "Epic" | "Legendary"

export type Brand = {
	key: string,
	name: string,
	rarity: Rarity,
	text: string,
	-- What kind of active power: "spin" (Dust Devil: rise, spin and spray
	-- shots all round) or "beam" (Deadeye: kneel, charge, one beam ahead).
	kind: "spin" | "beam",
	-- Seconds from the end of one use to the next when the player isn't
	-- fighting; fighting takes some of it off (CHARGE).
	cooldown: number,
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
}

-- An ultimate's rest when not fighting (the dev value was 2 s). A whole Dust
-- Devil fells a Gunslinger, so it comes about once a minute and a half idle,
-- or about every 30 to 40 s in a steady fight (CHARGE).
local LEGENDARY_COOLDOWN = 90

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
		cooldown = LEGENDARY_COOLDOWN,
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
		cooldown = LEGENDARY_COOLDOWN,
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
}


-- Every Brand of the design, playable or not (design p3, p6: Common and Rare
-- are small passives, Epic an active power, Legendary a signature power
-- with its own look and sound). One a player owns is in their save
-- (OwnedBrands); only a playable one can sit on Q.
export type Entry = {
	key: string,
	name: string,
	rarity: Rarity,
	text: string,
	effect: "passive" | "active", -- Common and Rare: passive; Epic and Legendary: a power on Q
	playable: boolean, -- built and usable in game (a row of `list`)
}

-- The ones not built yet, waiting on their powers and art. Names are the
-- design's where it gives one (Dead Man's Hand, p3), the rest first drafts.
local COMING: { Entry } = {
	{ key = "Quickhand", name = "Quickhand", rarity = "Common", effect = "passive", playable = false,
		text = "Reloads go 10% faster." },
	{ key = "LongWind", name = "Long Wind", rarity = "Common", effect = "passive", playable = false,
		text = "Sprinting lasts 10% longer." },
	{ key = "LightStep", name = "Light Step", rarity = "Common", effect = "passive", playable = false,
		text = "Dashes and rolls come back 10% sooner." },
	{ key = "HardHide", name = "Hard Hide", rarity = "Common", effect = "passive", playable = false,
		text = "Take 5% less damage from blows." },
	{ key = "TrailSense", name = "Trail Sense", rarity = "Common", effect = "passive", playable = false,
		text = "Run 5% faster when you're not in a fight." },
	{ key = "KeenEye", name = "Keen Eye", rarity = "Common", effect = "passive", playable = false,
		text = "Headshots hit 10% harder." },
	{ key = "HairTrigger", name = "Hair Trigger", rarity = "Rare", effect = "passive", playable = false,
		text = "Reloads go 15% faster, and the first shot after one hits 10% harder." },
	{ key = "SecondWind", name = "Second Wind", rarity = "Rare", effect = "passive", playable = false,
		text = "Below a third of your health, you heal a little every second." },
	{ key = "RattlersBlood", name = "Rattler's Blood", rarity = "Rare", effect = "passive", playable = false,
		text = "Poison wears off twice as fast, and every tenth shot poisons." },
	{ key = "GhostStep", name = "Ghost Step", rarity = "Rare", effect = "passive", playable = false,
		text = "Dashes come back 20% sooner, and a dash shakes off a slow." },
	{ key = "IronHide", name = "Iron Hide", rarity = "Rare", effect = "passive", playable = false,
		text = "Take 10% less damage from blows, and stuns end 20% sooner." },
	{ key = "Thunderclap", name = "Thunderclap", rarity = "Epic", effect = "active", playable = false,
		text = "Slam the ground and stun everyone close for a moment." },
	{ key = "HellfireRounds", name = "Hellfire Rounds", rarity = "Epic", effect = "active", playable = false,
		text = "Your next six shots set what they hit burning." },
	{ key = "Mirage", name = "Mirage", rarity = "Epic", effect = "active", playable = false,
		text = "Leave a double of dust behind to draw fire, and slip away." },
	{ key = "IronSkin", name = "Iron Skin", rarity = "Epic", effect = "active", playable = false,
		text = "Starsteel spreads over your skin: take half damage for four seconds." },
	{ key = "Cyclone", name = "Cyclone", rarity = "Epic", effect = "active", playable = false,
		text = "A whirlwind that lifts and throws everyone in front of you." },
	{ key = "DeadMansHand", name = "Dead Man's Hand", rarity = "Legendary", effect = "active", playable = false,
		text = "Throw five starsteel cards; each that lands marks its target, and the last sets every mark off." },
	{ key = "Starfall", name = "Starfall", rarity = "Legendary", effect = "active", playable = false,
		text = "Call a shower of starsteel down on the ground ahead." },
}

local RARITIES: { Rarity } = { "Common", "Rare", "Epic", "Legendary" }

local pool: { [string]: Entry } = {}
local poolOrder: { string } = {}
do
	local function add(entry: Entry)
		assert(pool[entry.key] == nil, `Brands: '{entry.key}' is in the pool twice`)
		assert(table.find(RARITIES, entry.rarity), `Brands: '{entry.key}' has no rarity '{entry.rarity}'`)
		pool[entry.key] = entry
	end
	for key, brand in Brands do
		assert(brand.key == key, `Brands: row '{key}' says its key is '{brand.key}'`)
		add({ key = key, name = brand.name, rarity = brand.rarity, text = brand.text, effect = "active", playable = true })
	end
	for _, entry in COMING do
		assert(not entry.playable and Brands[entry.key] == nil, `Brands: '{entry.key}' is built; move it out of COMING`)
		add(entry)
	end
	for key in pool do
		table.insert(poolOrder, key)
	end
	-- Rarity first, then name: screens list them this way.
	table.sort(poolOrder, function(a, b)
		local ra, rb = table.find(RARITIES, pool[a].rarity) :: number, table.find(RARITIES, pool[b].rarity) :: number
		if ra ~= rb then
			return ra < rb
		end
		return pool[a].name < pool[b].name
	end)
end

local module = {}
module.list = Brands
module.pool = pool
module.POOL_ORDER = poolOrder
module.RARITIES = RARITIES

-- The order the Legendary test panel lists them in (Client LegendaryTester).
module.ORDER = { "DustDevil", "Deadeye" }

-- Fighting brings the ultimate back sooner. Damage dealt with anything but a
-- Brand since the last use began takes time off its cooldown, up to `most`
-- of it; the rest only time takes off. In a steady pistol fight (about 27
-- damage a second) a Legendary is back in about 38 s, never under 30.
module.CHARGE = {
	perDamage = 0.05, -- seconds off per point of damage dealt
	most = 2 / 3, -- share of the cooldown fighting can take off
}

-- High noon, the law's hour (design p3): no Brand can start between these
-- hours of the day clock (Shared.Util.DayClock). A use under way finishes.
module.QUIET = { from = 12, to = 13 }

-- Mastery: each Brand a player owns levels through use (Shared.Brands.Mastery).
-- Every hit on a creature that pays XP earns xpPerDamage of the Brand's
-- damage at power 1 (a whole Dust Devil on one target: 13; Deadeye: 10).
-- Level L to L+1 takes firstLevelXp + levelXpStep * (L - 1); maxLevel takes
-- 13,050 in all, about 6 to 8 hours of fighting with it. Power, which scales
-- the Brand's damage and reach, goes from 1 at level 1 to powerAtMax.
module.MASTERY = {
	maxLevel = 30,
	firstLevelXp = 100,
	levelXpStep = 25,
	xpPerDamage = 0.1,
	powerAtMax = 10, -- Dust Devil: x1.9 damage, x1.18 reach
}

-- Brand slots: one on Q; the Second Brand Slot pass (design p6) adds one to
-- swap to, outside a fight.
module.SLOTS = { base = 1, withPass = 2 }

-- Seconds since the player last dealt or took damage before a swap is allowed.
module.OUT_OF_FIGHT_SECONDS = 5

-- Until the first-Brand quest (Act 1, p3) and rolls are live, a player with
-- no playable Brand of their own on Q carries this one. It isn't theirs:
-- never saved, no mastery, Power 1. nil turns the loan off.
module.LOANER = "DustDevil" :: string?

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

-- Any Brand of the pool a key names, playable or not, or nil.
function module.entry(key: any): Entry?
	if type(key) ~= "string" then
		return nil
	end
	return pool[key]
end

-- Is the hour of the day (0 to 24) inside high noon, when no Brand starts?
function module.quietAt(hour: number): boolean
	return hour >= module.QUIET.from and hour < module.QUIET.to
end

-- Seconds the whole active power lasts (rise and spin).
function module.seconds(brand: Brand): number
	return brand.riseSeconds + brand.fireSeconds
end

-- Seconds from the start until the use is over: the cooldown counts from
-- here. Both kinds are over when the pose is (Brands.seconds).
function module.lasts(brand: Brand): number
	return module.seconds(brand)
end

-- How many shots one use fires: one every shotEvery through the fire half
-- (Dust Devil 22; Deadeye's beam is the one).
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
