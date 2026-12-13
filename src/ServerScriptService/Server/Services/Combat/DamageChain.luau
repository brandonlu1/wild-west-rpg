--[[
	DamageChain (server)
	Armor, perks, status and PvP rules; new features add a step.

	Architecture: A shot is fired.
	Flow: HitCheck or Projectiles -> DamageChain -> Results
	Network: sends Results (hits, damage and deaths; tracers for players nearby)

	Working so far: DamageChain.hit(hit) rolls the damage, takes it off the
	target (Entities), shoves the target back if the hit calls for it, and
	tells the clients within reach of the hit, and always the shooter's
	(Net.toNear), so they can show it (EffectsHud, Feel).

	  hit = { target (Entities record), zone ("Head" or "Body"), damage,
	          weight (a row of FeelTuning.weights, default "Gunshot"),
	          position, direction, shooter (Player?), source (Source?) }

	Knockback depends on Shared.Tables.FeelTuning.style. In "feel" it comes
	from the hit's weight: a normal gunshot has none, a knock-out is never
	lighter than a Medium hit (1.5 studs), and a boss takes half. In "backup"
	every hit shoves the target by its own Entities knockback, as before.
	Each hit sets the record's lastHitBy (the shooter, or nil) first, so its
	onHit(record, zone, amount, shooter) can tell who hit it (Server Npc/Judge's threat).

	The Results message for a hit:
	  { kind = "hit", target = Model, damage, crit, glance, weight, rank,
	    position, direction, health, maxHealth, shooter = UserId?, killed }

	A target with armour (its record's `armor`, Server Npc/Armadillo's shell)
	takes the damage it lets through, before the roll; `glance` is true when
	the armour turned most of it.

	Players: DamageChain.hurtPlayer(player, amount, kind?, by?) is the one way
	anything hurts a player (creatures, NPC bullets through PlayerHitboxes,
	Brands, venom puddles, status effect ticks). The character's `Armor`
	attribute (gear, Server Trading/Inventory) turns part of a "blow", not
	"venom" or "fire" (Shared/Combat/Armor); a ForceField (spawn
	protection) blocks it all and it returns 0.

	Status effects on creatures: DamageChain.effectTick(record, effect,
	amount, by) is a poison or burning tick (Server Combat/StatusEffects);
	armour doesn't turn it. Its onHit hears the zone EFFECT_ZONE, and the
	clients within reach of the target, and always `by`'s, get
	  { kind = "tick", target = Model, effect, damage, health, maxHealth,
	    shooter = UserId?, killed }
	(nothing draws "tick" yet; FeelTuning.numbers.colors has its colours).

	Fights: every hit by a player and every blow a player takes goes through
	here, so this is where other services learn of them:
	  DamageChain.onDealt(fn(by, dealt, source))   after a player's damage lands
	      on a record: `dealt` is what it really took off (no overkill), `source`
	      the hit's (DamageChain.SOURCE: a Brand's hits, effect ticks; else nil)
	  DamageChain.inFight(player) -> true for FIGHT_SECONDS after they last
	      dealt damage or took a blow (Brands are swapped only outside a fight)

	To build:
	  [ ] An ordered list of steps; each takes a hit and returns it changed or cancelled
	  [ ] Steps: PvP zone rules (Safe, Outlaw, Lawless), perks, Brands
	  [ ] Knock-outs vanish in a puff of dust and starlight (bloodless keeps the rating Mild)
	  [x] Tracers go only to players nearby (Net.toNear, T38)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Armor = require(ReplicatedStorage.Shared.Combat.Armor)
local FeelTuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)
local Net = require(ReplicatedStorage.Shared.Net)

local DamageChain = {}

DamageChain.Needs = { "Entities" }

DamageChain.EFFECT_ZONE = "Effect" -- the zone a creature's onHit hears for a status effect tick

-- What dealt a hit, for onDealt listeners.
export type Source = "brand" | "effect"
DamageChain.SOURCE = table.freeze({ brand = "brand" :: Source, effect = "effect" :: Source })

local VARIANCE = 0.08 -- each hit rolls this far either side of its damage, so the numbers aren't all the same
local GLANCE = 0.5 -- armour that lets through less than this share makes the hit a glance (devices draw a ricochet)

local services -- every other service, by name (set in init)
local roll = Random.new()

export type DealtListener = (by: Player, dealt: number, source: Source?) -> ()
local dealtListeners: { DealtListener } = {}
local FIGHT_SECONDS = 5 -- a player is in a fight this long after their last hit dealt or blow taken
local lastFought: { [Player]: number } = {}

function DamageChain.init(registry)
	services = registry
end

-- The player's Humanoid while they are alive, else nil.
function DamageChain.livingHumanoid(player: Player): Humanoid?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Health <= 0 then
		return nil
	end
	return humanoid
end

-- The character's gear armor (Server Progression/PlayerBody sets it); 0 when unset.
local function armorOf(character: Model): number
	local armor = character:GetAttribute("Armor")
	if armor == nil then
		return 0
	end
	if type(armor) ~= "number" then
		warn(`DamageChain: {character.Name}'s Armor attribute is a {typeof(armor)}, not a number; the blow lands with no armor`)
		return 0
	end
	return armor
end

-- A hit on a player of `kind` (default "blow", which their armor turns).
-- Returns the damage it did (0 if they aren't alive or are spawn-protected).
-- `by`: the player who dealt it, if one did (a Brand in PvP).
function DamageChain.hurtPlayer(player: Player, amount: number, kind: Armor.Kind?, by: Player?): number
	local humanoid = DamageChain.livingHumanoid(player)
	if humanoid == nil then
		return 0
	end
	local character = humanoid.Parent :: Model
	if character:FindFirstChildOfClass("ForceField") then
		return 0
	end
	local taken = Armor.taken(amount, armorOf(character), kind)
	if taken > 0 then
		humanoid:TakeDamage(taken)
		lastFought[player] = time()
		if by then
			lastFought[by] = time()
		end
	end
	return taken
end

function DamageChain.onDealt(fn: DealtListener)
	table.insert(dealtListeners, fn)
end

function DamageChain.inFight(player: Player): boolean
	local last = lastFought[player]
	return last ~= nil and time() - last < FIGHT_SECONDS
end

-- Takes `amount` off a record and lets its onHit and the onDealt
-- listeners hear where and who. Returns the health left.
local function land(target: any, zone: string, amount: number, by: Player?, source: Source?): number
	-- A bullet or a burn can land after its player left: nobody gets credit or a boss's threat.
	if by and by.Parent == nil then
		by = nil
	end
	target.lastHitBy = by -- before onHit, so it knows who (the Judge's threat)
	local before = target.health
	local health = services.Entities.damage(target, amount)
	if target.onHit then
		task.spawn(target.onHit, target, zone, amount, by)
	end
	if by then
		lastFought[by] = time()
		local dealt = math.max(0, before - health)
		for _, fn in dealtListeners do
			task.spawn(fn, by, dealt, source)
		end
	end
	return health
end

-- After the Results went out: a record at no health goes down.
local function downIfDead(target: any, health: number)
	if health <= 0 and target.onDeath then
		task.spawn(target.onDeath, target)
	end
end

-- A status effect's tick (`effect`, a Shared/Tables/StatusEffects key) on
-- an Entities record; `by` is the player who caused it, if any.
function DamageChain.effectTick(target: any, effect: string, amount: number, by: Player?)
	if amount <= 0 or not target.alive then
		return
	end
	local health = land(target, DamageChain.EFFECT_ZONE, amount, by, DamageChain.SOURCE.effect)
	Net.toNear("Results", { at = target.root.Position, also = by }, {
		kind = "tick",
		target = target.model,
		effect = effect,
		damage = amount,
		health = health,
		maxHealth = target.maxHealth,
		shooter = by and by.UserId or nil,
		killed = health <= 0,
	})
	downIfDead(target, health)
end

function DamageChain.hit(hit: {
	target: any,
	zone: string,
	damage: number,
	weight: string?,
	position: Vector3,
	direction: Vector3,
	shooter: Player?,
	source: Source?, -- what dealt it, for onDealt listeners
})
	local target = hit.target
	if not target.alive then
		return
	end
	local damage = if target.armor then target.armor(target, hit.zone, hit.damage) else hit.damage
	local glance = damage < hit.damage * GLANCE
	local amount = math.max(1, math.round(damage * (1 + roll:NextNumber(-VARIANCE, VARIANCE))))
	local health = land(target, hit.zone, amount, hit.shooter, hit.source)

	-- A shove along the shot, flat on the ground.
	local weight = hit.weight or "Gunshot"
	local shove = target.knockback -- "backup": every hit, the target's own amount
	if FeelTuning.style == "feel" then
		local row = FeelTuning.weights[weight] or FeelTuning.weights.Gunshot
		local studs = row.knockback
		if health <= 0 then
			studs = math.max(studs, FeelTuning.weights[FeelTuning.modifiers.knockout.atLeast].knockback)
		end
		if target.rank == "boss" then
			studs *= FeelTuning.modifiers.boss.knockback
		end
		shove = studs * FeelTuning.knockbackSpeedPerStud
	end
	if shove > 0 and not target.root.Anchored then
		local flat = Vector3.new(hit.direction.X, 0, hit.direction.Z)
		if flat.Magnitude > 1e-3 then
			target.root.AssemblyLinearVelocity += flat.Unit * shove
		end
	end

	Net.toNear("Results", { at = hit.position, also = hit.shooter }, {
		kind = "hit",
		target = target.model,
		damage = amount,
		crit = hit.zone == "Head",
		glance = glance,
		weight = weight,
		rank = target.rank,
		position = hit.position,
		direction = hit.direction,
		health = health,
		maxHealth = target.maxHealth,
		shooter = hit.shooter and hit.shooter.UserId or nil,
		killed = health <= 0,
	})
	downIfDead(target, health)
end

function DamageChain.start()
	Players.PlayerRemoving:Connect(function(player)
		lastFought[player] = nil
	end)
end

return DamageChain
