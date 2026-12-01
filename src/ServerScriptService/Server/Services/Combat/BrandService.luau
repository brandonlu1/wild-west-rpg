--[[
	BrandService (server)
	The damage of a Brand, the player's ultimate (Shared.Tables.Brands).

	Architecture: A shot is fired.
	Flow: Shared.Movement.Brand (simulation) -> BrandService -> DamageChain
	Network: sends Results "brandShot" (which targets each shot reached)

	Whether and when a Brand goes off is decided in Shared.Movement.Brand,
	inside the simulation, from the player's own Brand input: the server's
	run of it is the truth, so nothing here is asked for by a client. This
	service watches each character's BrandStart and, for Dust Devil, deals
	every shot of the spin as it comes due:

	  - everyone within the Brand's radius of the shooter, with nothing solid
	    between them, is hit by every shot (user, 2026-11-30: "everyone in the
	    radius would get hit"). No aim, no falloff, no headshots. The radius
	    is measured across the ground, the same circle clients draw as the
	    border, and reaches 14 studs up and down.
	  - NPCs (Entities) go through DamageChain like any hit, so they get the
	    numbers, flashes and health bars. The last shot lands with the
	    Brand's `finisher` weight.
	  - other players lose health directly (Brands.hitsPlayers). There are no
	    PvP zone rules yet, so this is the one thing in the game that lets a
	    player hurt a player, anywhere. They get no hit feedback yet (players
	    aren't Entities records).
	  - damage and radius grow with the shooter's power: the "Power" number
	    attribute on the Player (Brands.scaled). This service sets it to 1
	    when a player joins; nothing raises it yet.

	Until Brand rolls exist, every character is given DEFAULT_BRAND.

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

local services -- every other service, by name (set in init)
-- One per player: the use being dealt out, and how many of its shots are done.
local uses: { [Player]: { started: number, fired: number } } = {}

function BrandService.init(registry)
	services = registry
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
local function shoot(player: Player, root: BasePart, brand: Brands.Brand, shot: number, last: boolean)
	local origin = root.Position + CHEST
	local scaled = Brands.scaled(brand, player:GetAttribute("Power"))
	local reached: { Vector3 } = {}

	-- (Entities.within measures in a straight line: a wide net, then the real test.)
	for _, record in services.Entities.within(origin, scaled.radius + TALL) do
		local point = record.root.CFrame:PointToWorldSpace(BODY)
		if inReach(origin, record.root.Position, scaled.radius) and clear(origin, point) then
			local away = point - origin
			services.DamageChain.hit({
				target = record,
				zone = "Body",
				damage = scaled.damage,
				weight = if last then brand.finisher else "Gunshot",
				position = point,
				direction = if away.Magnitude > 1e-3 then away.Unit else Vector3.new(0, 0, -1),
				shooter = player,
			})
			table.insert(reached, point)
		end
	end

	if brand.hitsPlayers then
		for _, other in Players:GetPlayers() do
			local character = other.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local otherRoot = character and character:FindFirstChild("HumanoidRootPart")
			if
				other ~= player
				and humanoid
				and humanoid.Health > 0
				and otherRoot
				and otherRoot:IsA("BasePart")
				and inReach(origin, otherRoot.Position, scaled.radius)
			then
				local point = otherRoot.CFrame:PointToWorldSpace(BODY)
				if clear(origin, point) then
					humanoid:TakeDamage(scaled.damage)
					table.insert(reached, point)
				end
			end
		end
	end

	-- Clients draw the spin's own spray of shots from the character's
	-- attributes; this adds a tracer to each target a shot really reached.
	if #reached > 0 then
		Net.toAll("Results", { kind = "brandShot", shooter = player.UserId, shot = shot, targets = reached })
	end
end

local function update()
	local now = time()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local brand = character and Movement.Brand.of(character)
		local started = character and Movement.Brand.startedAt(character)
		if character == nil or brand == nil or started == nil then
			uses[player] = nil
			continue
		end
		local use = uses[player]
		if use == nil or use.started ~= started then
			use = { started = started, fired = 0 }
			uses[player] = use
		end
		local total = Brands.shots(brand)
		if use.fired >= total then
			continue
		end

		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local root = character:FindFirstChild("HumanoidRootPart")
		if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
			use.fired = total -- knocked out mid-spin: the rest never fire
			continue
		end

		-- The first shot goes off as the spin starts, then one every `shotEvery`.
		local spinning = now - started - brand.riseSeconds
		local due = if spinning < 0 then 0 else math.min(total, math.floor(spinning / brand.shotEvery) + 1)
		while use.fired < due do
			use.fired += 1
			shoot(player, root, brand, use.fired, use.fired == total)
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
	Players.PlayerRemoving:Connect(function(player)
		uses[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	RunService.Heartbeat:Connect(update)
end

return BrandService
