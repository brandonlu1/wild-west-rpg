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

	  BrandService.addNpc(model, record, scale)   an NPC model that can use a
	      Brand: its Entities record, and what its damage is multiplied by.
	      The model carries the "Brand" attribute (and "Power", if not 1).
	  BrandService.removeNpc(model)

	Until Brand rolls exist, every player's character is given DEFAULT_BRAND.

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
-- One per model: the use being dealt out, and how many of its shots are done.
local uses: { [Model]: { started: number, fired: number } } = setmetatable({}, { __mode = "k" }) :: any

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
		use = { started = started, fired = 0 }
		uses[model] = use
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

function BrandService.start()
	local function watch(player: Player)
		if player:GetAttribute("Power") == nil then
			player:SetAttribute("Power", 1)
		end
		local function give(character: Model)
			if character:GetAttribute("Brand") == nil then
				character:SetAttribute("Brand", DEFAULT_BRAND)
			end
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
	RunService.Heartbeat:Connect(update)
end

return BrandService
