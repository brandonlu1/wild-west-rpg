--[[
	BrandService (server)
	The damage of a Brand, the ultimate (Shared.Tables.Brands), for players
	and for NPCs that use one.

	Architecture: A shot is fired.
	Flow: Shared.Movement.Brand (simulation) -> BrandService -> DamageChain;
	      BrandService -> OwnedBrands (mastery)
	Network: sends Results "brandShot" (which targets each shot reached) to
	the players within reach and the shooter

	Whether and when a player's Brand goes off is decided in
	Shared.Movement.Brand, inside the simulation, from the player's own Brand
	input: the server's run of it is the truth, so nothing here is asked for
	by a client. An NPC's goes off when its own service says so (Gunslingers
	calls Movement.Brand.start). Either way this service watches the
	BrandStart attribute and, for Dust Devil, deals every shot of the spin as
	it comes due:

	  - everyone within the Brand's radius of the shooter, with nothing solid
	    between them, is hit by every shot (user, 2026-11-30: "everyone in the
	    radius would get hit"). No aim, no falloff, no headshots. The radius
	    is measured across the ground, the same circle clients draw as the
	    border, and reaches 14 studs up and down.
	  - NPCs (Entities) go through DamageChain like any hit, so they get the
	    numbers, flashes and health bars. The last shot lands with the
	    Brand's `finisher` weight. An NPC shooter never hits itself.
	  - players are hurt through DamageChain.hurtPlayer (their armor turns
	    part). A player's Brand hits other players if
	    the Brand says so (Brands.hitsPlayers): there are no PvP zone rules
	    yet, so that is the one thing in the game that lets a player hurt a
	    player, anywhere. An NPC's Brand always hits players, like its
	    bullets. Players get no hit feedback yet (they aren't Entities records).
	  - damage and radius grow with the shooter's power: the "Power" number
	    attribute, on the Player for a player and on the model for an NPC
	    (Brands.scaled). A player's comes from the mastery of the Brand they
	    carry (OwnedBrands). An NPC's damage is also multiplied by the
	    `scale` it registered with.

	Deadeye (a beam Brand) instead deals one beam, during its "fire" phase:
	  - the beam starts at the shooter (BEAM_FROM, beside the kneeling
	    shooter's rifle) and runs level along the yaw it began with
	    (Movement.Brand.aim), Brands.scaled radius studs, or less: it stops at
	    the first solid thing (characters, NPCs and hitboxes don't stop it).
	  - everyone whose body's middle comes within width/2 studs of that line,
	    any time during the phase, is hit once with the full damage, with the
	    finisher weight. Same player rules as Dust Devil. Clients draw the
	    same beam from the same attributes and raycast, so nothing is sent.

	  BrandService.addNpc(model, record, scale)   an NPC model that can use a
	      Brand: its Entities record, and what its damage is multiplied by.
	      The model carries the "Brand" attribute (and "Power", if not 1).
	  BrandService.removeNpc(model)

	Which Brand each character carries is OwnedBrands' call. This service
	keeps what follows from its hits:
	  - mastery: every hit of a player's Brand on a creature that pays XP
	    (Entities reward) earns the Brand Mastery.hitXp (OwnedBrands.addMastery)
	  - charge: every point of damage the player deals with anything else
	    earns Brands.CHARGE.perDamage seconds off the cooldown, kept in the
	    character's "BrandEarned" attribute (Shared.Movement.Brand reads it),
	    written at most CHARGE_FLUSH times a second
	  - respawns: a new character takes over the last one's cooldown and
	    charge, so a reset never brings a Brand back early (a reset during
	    a use ends it then, as a knock-out does)

	To build:
	  [ ] PvP zone rules for player targets (DamageChain steps)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Mastery = require(ReplicatedStorage.Shared.Brands.Mastery)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Net = require(ReplicatedStorage.Shared.Net)

local BrandService = {}

BrandService.Needs = { "DamageChain", "Entities", "PlayerHitboxes", "OwnedBrands" }

local BRAND_SOURCE = "brand" -- DamageChain hit source: a Brand's own hits earn no charge
local CHARGE_FLUSH = 4 -- most "BrandEarned" writes a second per character
local CHEST = Vector3.new(0, 0.5, 0) -- shots are measured and sighted from here on the shooter's root
local BODY = Vector3.new(0, -0.9, 0) -- the middle of a target's body hitbox, from its root
-- The radius is measured across the ground, so the border clients draw on
-- the ground at that radius (DustDevilArt) is exactly where the shots stop.
-- A target also has to be within this many studs above or below the shooter.
local TALL = 14

-- Whoever is using a Brand: a player's character, or an NPC's model.
type User = {
	model: Model,
	player: Player?, -- nil for an NPC
	record: any?, -- an NPC's Entities record
	scale: number, -- its damage is multiplied by this
}

local services -- every other service, by name (set in init)
local npcs: { [Model]: User } = {}
-- One per model: the use being dealt out, how many of its shots are done,
-- (a beam) who it has already hit, and whether it was over before this
-- service first saw it (a cooldown a new body took over), so never dealt.
type Use = {
	started: number,
	fired: number,
	struck: { [any]: boolean },
	past: boolean,
}
local uses: { [Model]: Use } = setmetatable({}, { __mode = "k" }) :: any

-- Charge earned but not yet written to the character, and when it last was.
local pendingCharge: { [Player]: number } = {}
local lastFlush: { [Player]: number } = {}

-- The longest use of any Brand: a new body whose Brand OwnedBrands hasn't
-- set yet is placed as if it carried this one, so it never lands mid-use.
local LONGEST_USE = 0
for _, brand in Brands.list do
	LONGEST_USE = math.max(LONGEST_USE, Brands.lasts(brand))
end
-- A new body's last use ends at least this long before it arrives, so a
-- respawn in the same frame is never a hair inside it (time() is per frame).
local CARRY_MARGIN = 0.1

-- A character's cooldown state as it left, for the next one: when its last
-- use ended (a use cut short by the body going ends then, as a knock-out
-- does) and the charge it hadn't spent. Weak keys: a leaving player's
-- CharacterRemoving can come after PlayerRemoving has cleared the entry.
type Carried = { endedAt: number?, earned: number }
local carried: { [Player]: Carried } = setmetatable({}, { __mode = "k" }) :: any

-- Where a beam's line starts, from the shooter's root, in its aim's frame
-- (right, up, ahead). Measured on the DeadeyeShot clip in Studio: while
-- charging the rifle's muzzle is 0.42 studs right, level with the root and
-- 5.4 studs ahead, so the line runs through it; it starts at the root so a
-- target right in front of the barrel is still hit. DeadeyeArt draws the
-- beam from the rifle's real muzzle along the same aim.
local BEAM_FROM = Vector3.new(0.42, 0, 0)

function BrandService.init(registry)
	services = registry
end

function BrandService.addNpc(model: Model, record: any, scale: number?)
	npcs[model] = { model = model, player = nil, record = record, scale = scale or 1 }
end

function BrandService.removeNpc(model: Model)
	npcs[model] = nil
	uses[model] = nil
end

-- Is there nothing solid between two points? Characters, NPC bodies and
-- hitboxes don't count: one target never shields another.
local function clear(from: Vector3, to: Vector3): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local skip = services.Entities.bodies()
	for _, character in services.PlayerHitboxes.characters() do
		table.insert(skip, character)
	end
	for _, name in { "Hitboxes", "PlayerHitboxes" } do
		local folder = Workspace:FindFirstChild(name)
		if folder then
			table.insert(skip, folder)
		end
	end
	params.FilterDescendantsInstances = skip
	return Workspace:Raycast(from, to - from, params) == nil
end

-- Is `position` inside the Brand's reach: within `radius` studs of `origin`
-- across the ground, and not more than TALL above or below it?
local function inReach(origin: Vector3, position: Vector3, radius: number): boolean
	local offset = position - origin
	return math.abs(offset.Y) <= TALL and Vector3.new(offset.X, 0, offset.Z).Magnitude <= radius
end

-- A player's Brand hit a creature: practice targets (no reward) teach nothing.
local function masteryFor(user: User, brand: Brands.Brand, record: any)
	if user.player and record.reward ~= nil then
		services.OwnedBrands.addMastery(user.player, brand.key, Mastery.hitXp(brand))
	end
end

-- One shot of the spin: everyone in range with a clear line is hit.
local function shoot(user: User, root: BasePart, brand: Brands.Brand, shot: number, last: boolean)
	local origin = root.Position + CHEST
	local owner: Instance = user.player or user.model
	local scaled = Brands.scaled(brand, owner:GetAttribute("Power"))
	local damage = scaled.damage * user.scale
	local reached: { Vector3 } = {}

	-- (Entities.within measures in a straight line: a wide net, then the real test.)
	for _, record in services.Entities.within(origin, scaled.radius + TALL) do
		if record == user.record then
			continue -- an NPC's own body
		end
		local point = record.root.CFrame:PointToWorldSpace(BODY)
		if inReach(origin, record.root.Position, scaled.radius) and clear(origin, point) then
			local away = point - origin
			services.DamageChain.hit({
				target = record,
				zone = "Body",
				damage = damage,
				weight = if last then brand.finisher else "Gunshot",
				position = point,
				direction = if away.Magnitude > 1e-3 then away.Unit else Vector3.new(0, 0, -1),
				shooter = user.player,
				source = BRAND_SOURCE,
			})
			masteryFor(user, brand, record)
			table.insert(reached, point)
		end
	end

	-- Players: an NPC's Brand always reaches them; a player's only if the Brand allows it.
	if user.player == nil or brand.hitsPlayers then
		for _, other in Players:GetPlayers() do
			local character = other.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local otherRoot = character and character:FindFirstChild("HumanoidRootPart")
			if
				other ~= user.player
				and humanoid
				and humanoid.Health > 0
				and otherRoot
				and otherRoot:IsA("BasePart")
				and inReach(origin, otherRoot.Position, scaled.radius)
			then
				local point = otherRoot.CFrame:PointToWorldSpace(BODY)
				if clear(origin, point) then
					services.DamageChain.hurtPlayer(other, damage)
					table.insert(reached, point)
				end
			end
		end
	end

	-- Clients draw the spin's own spray of shots from the model's attributes;
	-- this adds a tracer to each target a shot really reached. A player's
	-- names the player; an NPC's sends its model.
	if #reached > 0 then
		Net.toNear("Results", { at = origin, also = user.player }, {
			kind = "brandShot",
			shooter = if user.player then user.player.UserId else nil,
			model = if user.player then nil else user.model,
			shot = shot,
			targets = reached,
		})
	end
end

-- The beam's line this frame: where it starts, which way it runs, and how far
-- (it stops at the first solid thing). Shared arithmetic with DeadeyeArt.
function BrandService.beamLine(root: BasePart, aim: Vector3, reach: number): (Vector3, Vector3, number)
	local right = Vector3.new(-aim.Z, 0, aim.X)
	local from = root.Position + right * BEAM_FROM.X + Vector3.new(0, BEAM_FROM.Y, 0) + aim * BEAM_FROM.Z
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local skip = services.Entities.bodies()
	for _, character in services.PlayerHitboxes.characters() do
		table.insert(skip, character)
	end
	for _, name in { "Hitboxes", "PlayerHitboxes", "Effects" } do
		local folder = Workspace:FindFirstChild(name)
		if folder then
			table.insert(skip, folder)
		end
	end
	params.FilterDescendantsInstances = skip
	local hit = Workspace:Raycast(from, aim * reach, params)
	return from, aim, if hit then hit.Distance else reach
end

-- How far `point` is from the beam's line (and whether it is along it at all).
local function offBeam(from: Vector3, aim: Vector3, length: number, point: Vector3): number
	local along = (point - from):Dot(aim)
	if along < -2 or along > length then
		return math.huge
	end
	return (point - (from + aim * along)).Magnitude
end

-- A beam Brand's "fire" phase: everyone the beam touches, once each.
local function beam(user: User, root: BasePart, brand: Brands.Brand, struck: { [any]: boolean })
	local owner: Instance = user.player or user.model
	local scaled = Brands.scaled(brand, owner:GetAttribute("Power"))
	local damage = scaled.damage * user.scale
	local half = (brand.width or 6) / 2
	local from, aim, length = BrandService.beamLine(root, Movement.Brand.aim(user.model), scaled.radius)

	for _, record in services.Entities.within(from + aim * (length / 2), length / 2 + half + 4) do
		if record == user.record or struck[record] then
			continue
		end
		local point = record.root.CFrame:PointToWorldSpace(BODY)
		if offBeam(from, aim, length, point) <= half then
			struck[record] = true
			services.DamageChain.hit({
				target = record,
				zone = "Body",
				damage = damage,
				weight = brand.finisher,
				position = point,
				direction = aim,
				shooter = user.player,
				source = BRAND_SOURCE,
			})
			masteryFor(user, brand, record)
		end
	end

	if user.player == nil or brand.hitsPlayers then
		for _, other in Players:GetPlayers() do
			local character = other.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local otherRoot = character and character:FindFirstChild("HumanoidRootPart")
			if
				other ~= user.player
				and not struck[other]
				and humanoid
				and humanoid.Health > 0
				and otherRoot
				and otherRoot:IsA("BasePart")
			then
				local point = otherRoot.CFrame:PointToWorldSpace(BODY)
				if offBeam(from, aim, length, point) <= half then
					struck[other] = true
					services.DamageChain.hurtPlayer(other, damage)
				end
			end
		end
	end
end

-- Deals whatever shots of this user's Brand have come due.
local function deal(user: User, now: number)
	local model = user.model
	local brand = Movement.Brand.of(model)
	local started = Movement.Brand.startedAt(model)
	if brand == nil or started == nil then
		uses[model] = nil
		return
	end
	local use = uses[model]
	if use == nil or use.started ~= started then
		use = { started = started, fired = 0, struck = {}, past = now >= started + Brands.lasts(brand) }
		uses[model] = use
	end
	if use.past then
		return
	end

	if brand.kind == "beam" then
		if Movement.Brand.phase(model, now) ~= "fire" then
			return
		end
		local root = model:FindFirstChild("HumanoidRootPart")
		local alive
		if user.player then
			local humanoid = model:FindFirstChildOfClass("Humanoid")
			alive = humanoid ~= nil and humanoid.Health > 0
		else
			alive = user.record ~= nil and user.record.alive
		end
		if alive and root and root:IsA("BasePart") then
			beam(user, root, brand, use.struck)
		end
		return
	end
	local total = Brands.shots(brand)
	if use.fired >= total then
		return
	end

	local root = model:FindFirstChild("HumanoidRootPart")
	local alive
	if user.player then
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		alive = humanoid ~= nil and humanoid.Health > 0
	else
		alive = user.record ~= nil and user.record.alive
	end
	if not alive or root == nil or not root:IsA("BasePart") then
		use.fired = total -- knocked out mid-spin: the rest never fire
		return
	end

	-- The first shot goes off as the spin starts, then one every `shotEvery`.
	local spinning = now - started - brand.riseSeconds
	local due = if spinning < 0 then 0 else math.min(total, math.floor(spinning / brand.shotEvery) + 1)
	while use.fired < due do
		use.fired += 1
		shoot(user, root, brand, use.fired, use.fired == total)
	end
end

-- Writes the charge earned since the last write onto the character.
local function flushCharge(player: Player, now: number)
	local pending = pendingCharge[player]
	local character = player.Character
	if pending == nil or character == nil or now - (lastFlush[player] or -math.huge) < 1 / CHARGE_FLUSH then
		return
	end
	pendingCharge[player] = nil
	lastFlush[player] = now
	local earned = character:GetAttribute("BrandEarned")
	character:SetAttribute("BrandEarned", (if type(earned) == "number" then earned else 0) + pending)
end

local function earnCharge(by: Player, _target: any, dealt: number, source: string?)
	if source ~= BRAND_SOURCE and dealt > 0 then
		pendingCharge[by] = (pendingCharge[by] or 0) + dealt * Brands.CHARGE.perDamage
	end
end

local function update()
	local now = time()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character then
			deal({ model = character, player = player, record = nil, scale = 1 }, now)
			flushCharge(player, now)
		end
	end
	for model, user in npcs do
		if model.Parent == nil then
			npcs[model] = nil
		else
			deal(user, now)
		end
	end
end

-- The leaving character's cooldown and charge, as the next one will take them.
local function keepCooldown(player: Player, character: Model)
	if player.Parent == nil then
		return -- leaving the game: there is no next body
	end
	local earned = character:GetAttribute("BrandEarned")
	local spentAt = character:GetAttribute("BrandSpentAt")
	local charge = (if type(earned) == "number" then earned else 0) - (if type(spentAt) == "number" then spentAt else 0)
	local started = Movement.Brand.startedAt(character)
	local brand = Movement.Brand.of(character)
	local endedAt = if started and brand then math.min(started + Brands.lasts(brand), time()) else nil
	carried[player] = { endedAt = endedAt, earned = math.max(0, charge + (pendingCharge[player] or 0)) }
	pendingCharge[player] = nil
end

local function restoreCooldown(player: Player, character: Model)
	local kept = carried[player]
	carried[player] = nil
	if kept == nil then
		return
	end
	if kept.endedAt then
		local brand = Movement.Brand.of(character)
		local lasts = if brand then Brands.lasts(brand) else LONGEST_USE
		character:SetAttribute("BrandStart", math.min(kept.endedAt, time() - CARRY_MARGIN) - lasts)
	end
	character:SetAttribute("BrandEarned", if kept.earned > 0 then kept.earned else nil)
end

function BrandService.start()
	services.DamageChain.onDealt(earnCharge)
	local function watch(player: Player)
		player.CharacterRemoving:Connect(function(character)
			keepCooldown(player, character)
		end)
		player.CharacterAdded:Connect(function(character)
			restoreCooldown(player, character)
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		pendingCharge[player] = nil
		lastFlush[player] = nil
		carried[player] = nil
	end)
	RunService.Heartbeat:Connect(update)
end

return BrandService
