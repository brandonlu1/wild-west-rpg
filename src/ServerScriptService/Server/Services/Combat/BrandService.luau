--[[
	BrandService (server)
	The damage of a Brand, the ultimate (Shared.Tables.Brands), for players
	and for NPCs that use one.

	Architecture: A shot is fired.
	Flow: Shared.Movement.Brand (simulation) -> BrandService -> DamageChain
	Network: sends Results "brandShot" (which targets each shot reached)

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
	  - players lose health directly. A player's Brand hits other players if
	    the Brand says so (Brands.hitsPlayers): there are no PvP zone rules
	    yet, so that is the one thing in the game that lets a player hurt a
	    player, anywhere. An NPC's Brand always hits players, like its
	    bullets. Players get no hit feedback yet (they aren't Entities records).
	  - damage and radius grow with the shooter's power: the "Power" number
	    attribute, on the Player for a player and on the model for an NPC
	    (Brands.scaled). This service sets a player's to 1 on joining;
	    nothing raises it yet. An NPC's damage is also multiplied by the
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

	Hailstorm (a barrage Brand) instead rains its rounds down, each as it
	lands (Movement.Brand.rounds: when and where, the same arithmetic clients
	draw from, so nothing is sent):
	  - each round hits everyone within the Brand's `splash` studs of where
	    it lands (across the ground, and up to SPLASH_TALL studs above or
	    below it) for its `damage`, never the shooter; no line of sight (it
	    falls from the sky). The last round lands with the finisher weight.
	  - one target takes at most `cap` from one use (scaled with power like
	    the damage), so the storm can't one-shot.
	  - the rain keeps falling after the shooter can move again; rounds still
	    in the air when the shooter is knocked out never land.

	  BrandService.addNpc(model, record, scale)   an NPC model that can use a
	      Brand: its Entities record, and what its damage is multiplied by.
	      The model carries the "Brand" attribute (and "Power", if not 1).
	  BrandService.removeNpc(model)

	Until Brand rolls exist, every player's character is given DEFAULT_BRAND,
	or the Brand of the weapon they took from the weapon stand
	(BrandService.choose, called by WeaponStand; kept through respawns in the
	player's "BrandChoice" attribute).
	In Studio only, a string attribute "DevBrand" on Workspace (a key in
	Tables.Brands, e.g. "Deadeye") is given instead, to every character at
	once and on every respawn; clear it to go back.

	To build:
	  [ ] Brand rolls, ownership and mastery (Inventory, Saves); high noon switches Brands off
	  [ ] PvP zone rules for player targets (DamageChain steps)
	  [ ] A real cooldown and a charge meter instead of the 2-second dev cooldown
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Net = require(ReplicatedStorage.Shared.Net)

local BrandService = {}

BrandService.Needs = { "DamageChain", "Entities", "PlayerHitboxes" }

local DEFAULT_BRAND = "DustDevil"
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
-- (a beam) who it has already hit, and (a barrage) its rounds and how much
-- each target has taken.
type Use = {
	started: number,
	fired: number,
	struck: { [any]: boolean },
	rounds: { any }?,
	taken: { [any]: number },
}
local uses: { [Model]: Use } = setmetatable({}, { __mode = "k" }) :: any

-- A barrage round hits up to this many studs above or below where it lands.
local SPLASH_TALL = 8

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
			})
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
					humanoid:TakeDamage(damage)
					table.insert(reached, point)
				end
			end
		end
	end

	-- Clients draw the spin's own spray of shots from the model's attributes;
	-- this adds a tracer to each target a shot really reached. A player's
	-- names the player; an NPC's sends its model.
	if #reached > 0 then
		Net.toAll("Results", {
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
			})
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
					humanoid:TakeDamage(damage)
				end
			end
		end
	end
end

-- The ground where a barrage round comes down: looked for from above `at`
-- (bodies and hitboxes don't count), or `at` itself if there is none.
local function groundAt(at: Vector3): Vector3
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
	local hit = Workspace:Raycast(at + Vector3.new(0, 20, 0), Vector3.new(0, -60, 0), params)
	return if hit then hit.Position else at
end

-- One barrage round lands at `at`: everyone within the splash, up to the cap.
local function rainOn(user: User, brand: Brands.Brand, use: Use, at: Vector3, last: boolean)
	local owner: Instance = user.player or user.model
	local scaled = Brands.scaled(brand, owner:GetAttribute("Power"))
	local grown = scaled.damage / brand.damage -- the cap grows with the damage
	local damage = scaled.damage * user.scale
	local cap = (brand.cap or math.huge) * grown * user.scale
	local splash = brand.splash or 5
	local point = groundAt(at)

	local function near(position: Vector3): boolean
		local offset = position - point
		return math.abs(offset.Y) <= SPLASH_TALL and Vector3.new(offset.X, 0, offset.Z).Magnitude <= splash
	end
	-- How much of this round `target` still has room to take.
	local function share(target: any): number
		return math.min(damage, cap - (use.taken[target] or 0))
	end

	for _, record in services.Entities.within(point, splash + SPLASH_TALL) do
		if record == user.record then
			continue -- an NPC's own body
		end
		local amount = share(record)
		if amount > 0 and near(record.root.Position) then
			use.taken[record] = (use.taken[record] or 0) + amount
			services.DamageChain.hit({
				target = record,
				zone = "Body",
				damage = amount,
				weight = if last then brand.finisher else "Gunshot",
				position = record.root.CFrame:PointToWorldSpace(BODY),
				direction = Vector3.new(0, -1, 0),
				shooter = user.player,
			})
		end
	end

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
				and near(otherRoot.Position)
			then
				local amount = share(other)
				if amount > 0 then
					use.taken[other] = (use.taken[other] or 0) + amount
					humanoid:TakeDamage(amount)
				end
			end
		end
	end
end

-- A barrage: every round that has come down since last time.
local function rain(user: User, brand: Brands.Brand, use: Use, started: number, now: number)
	local model = user.model
	if use.rounds == nil then
		local owner: Instance = user.player or model
		local scale = Brands.scaled(brand, owner:GetAttribute("Power")).radius / brand.radius
		use.rounds = Movement.Brand.rounds(model, scale)
		-- Rounds that should already have landed when this use is first seen
		-- (a knock-out moves BrandStart back to end the use at once) never do.
		for _, round in use.rounds :: { any } do
			if now - started >= round.landsAt then
				use.fired += 1
			end
		end
	end
	local rounds = use.rounds :: { any }
	while use.fired < #rounds and now - started >= rounds[use.fired + 1].landsAt do
		use.fired += 1
		rainOn(user, brand, use, rounds[use.fired].ground, use.fired == #rounds)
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
		use = { started = started, fired = 0, struck = {}, rounds = nil, taken = {} }
		uses[model] = use
	end

	if brand.kind == "barrage" then
		rain(user, brand, use :: Use, started, now)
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

local function update()
	local now = time()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character then
			deal({ model = character, player = player, record = nil, scale = 1 }, now)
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

-- Studio only: Workspace's "DevBrand" attribute, if it names a Brand.
local function devBrand(): string?
	if not RunService:IsStudio() then
		return nil
	end
	local key = Workspace:GetAttribute("DevBrand")
	return if Brands.get(key) then key :: string else nil
end

-- The Brand a player's character should carry: Studio's DevBrand, else the
-- one they took from the weapon stand (the player's "BrandChoice"
-- attribute), else the default.
local function brandFor(player: Player): string
	local chosen = player:GetAttribute("BrandChoice")
	return devBrand() or (if Brands.get(chosen) then chosen :: string else DEFAULT_BRAND)
end

-- Gives the character its Brand, but never swaps one under way: then it
-- waits for that one to end.
local function equip(player: Player)
	local character = player.Character
	if character == nil then
		return
	end
	local key = brandFor(player)
	if character:GetAttribute("Brand") == key then
		return
	end
	if Movement.Brand.isActive(character, time()) then
		task.delay(0.25, equip, player)
		return
	end
	character:SetAttribute("Brand", key)
end

-- The weapon stand (WeaponStand): `key` becomes this player's Brand now
-- (once any Brand under way ends) and on every respawn.
function BrandService.choose(player: Player, key: string)
	if Brands.get(key) == nil then
		return
	end
	player:SetAttribute("BrandChoice", key)
	equip(player)
end

function BrandService.start()
	local function watch(player: Player)
		if player:GetAttribute("Power") == nil then
			player:SetAttribute("Power", 1)
		end
		local function give(character: Model)
			character:SetAttribute("Brand", brandFor(player))
		end
		player.CharacterAdded:Connect(give)
		if player.Character then
			give(player.Character)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	-- Changing DevBrand mid-play swaps every character's Brand (clearing it
	-- goes back to each player's own pick).
	Workspace:GetAttributeChangedSignal("DevBrand"):Connect(function()
		for _, player in Players:GetPlayers() do
			equip(player)
		end
	end)
	RunService.Heartbeat:Connect(update)
end

return BrandService
