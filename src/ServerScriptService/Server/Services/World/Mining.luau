--[[
	Mining: the ore veins on the walls of the caves in Shared/Tables/WorldMap
	(Hollow Mesa first) and the swings that break them.

	User, 2026-12-04: "build a cave entrance, players will be able to go into
	the cave to mine for ores and stuff". Design doc p4: "each pan or swing
	asks for a well-timed tap; never auto-mining".

	Veins: made at start, `veins` per chamber, each stuck to the wall where a
	ray from the chamber's middle meets the terrain, standing out of it. Plain
	parts until the OreVein art (art/rocks/Mountains.glb) is uploaded. A vein
	(tag OreVein) carries Ore (its Items id), Hits, and a ProximityPrompt.
	Swings: the prompt takes the pick out of the bag (Tools.takeOut, which
	says why not: no pick, a gun out) and, once it is in the hands, opens the
	timing bar on the swinger's device (MiningController), which sends
	MiningSwing (vein, good) per swing. The server checks the pick is in the
	hands, reach, pace (one swing per SWING_SECONDS) and that the vein is
	whole; the swinger's good hits (Shared/Progression/MiningSkills, fewer
	with Hard Rock) break it and the ore goes into the bag
	(Inventory.grant; a full bag keeps it in overflow) with a kill's worth of
	XP (Experience.award "mining", design p4) and Mining XP (Professions). A broken vein hides,
	sets BrokeAt, and grows back after its ore's regrow time.

	Mining tree (T34, the approved skill tree page; rules in MiningSkills): Hard
	Rock and Rich Seams are decided here; Sure Swing widens the timing window on
	the swinger's device, which judges the timing (a cheat-proof timing is a
	later mining rework).

	Needs the cave carved first: tools/terrain/caves.luau leaves the floor
	height on Workspace.Caves.<key> (attribute Floor). Without it a cave gets
	no veins and a warning says why.

	Architecture: the world (server side).
	Flow: prompt -> Tools (the pick out) -> MiningController -> MiningSwing -> Mining -> Inventory, Experience, Professions
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Items = require(ReplicatedStorage.Shared.Tables.Items)
local MiningSkills = require(ReplicatedStorage.Shared.Progression.MiningSkills)
local Net = require(ReplicatedStorage.Shared.Net)
local ToolRules = require(ReplicatedStorage.Shared.Tools.Rules)
local WorldMap = require(ReplicatedStorage.Shared.Tables.WorldMap)

local Mining = {}

Mining.Needs = { "Inventory", "UiBridge", "Experience", "Professions", "Skills", "Tools" }

local TAG = "OreVein"
local SWING_SECONDS = 0.75 -- the fastest anyone may swing; the pick's hit lands 0.6 s into its clip
local REACH = 14 -- studs from a player's root to a vein's middle
local WALL_PROBE = 4 -- studs over the floor the ray to the wall runs
local MIN_WALL = 4 -- a wall closer than this to the chamber's middle is a bump, not a wall
local ROCK_COLOUR = Color3.fromRGB(150, 92, 62) -- the cave's sandstone

-- What each vein gives (ore, Mining XP) and how long it takes to come back (seconds)
local ORES = {
	CopperOre = { colour = Color3.fromRGB(196, 112, 64), yield = { 2, 3 }, xp = 10, regrow = 90 },
	SilverOre = { colour = Color3.fromRGB(214, 218, 226), yield = { 1, 2 }, xp = 20, regrow = 150 },
	GoldOre = { colour = Color3.fromRGB(236, 190, 70), yield = { 1, 1 }, xp = 40, regrow = 240 },
}

type Vein = {
	model: Model,
	ore: string,
	parts: { BasePart },
	prompt: ProximityPrompt,
	hits: number,
	broken: boolean,
}

local services
local veins: { [Model]: Vein } = {}
local lastSwing: { [Player]: number } = {}
local roll = Random.new()

local onlyTerrain = RaycastParams.new()
onlyTerrain.FilterType = Enum.RaycastFilterType.Include
onlyTerrain.FilterDescendantsInstances = { Workspace.Terrain }

-- the vein's frame on the wall: +Y out of the rock face
local function wallFrame(position: Vector3, normal: Vector3): CFrame
	if math.abs(normal.Y) > 0.95 then
		return CFrame.new(position)
	end
	return CFrame.lookAt(position, position + normal) * CFrame.Angles(-math.pi / 2, 0, 0)
end

local function part(name: string, size: Vector3, frame: CFrame, colour: Color3, material: Enum.Material, solid: boolean): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = solid
	p.Size = size
	p.CFrame = frame
	p.Color = colour
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	return p
end

-- A placeholder vein: a rock knob with ore nuggets on its face.
local function buildVein(ore: string, frame: CFrame, parent: Instance): Vein
	local info = ORES[ore]
	local model = Instance.new("Model")
	model.Name = "OreVein"
	local rock = part("Rock", Vector3.new(5, 2.4, 4), frame * CFrame.new(0, 0.6, 0), ROCK_COLOUR, Enum.Material.Sandstone, true)
	rock.Parent = model
	local parts = { rock }
	for k = 1, 3 do
		local spot = CFrame.new(roll:NextNumber(-1.6, 1.6), 1.9, roll:NextNumber(-1.2, 1.2))
		local turn = CFrame.Angles(roll:NextNumber(-0.6, 0.6), roll:NextNumber(0, 2 * math.pi), roll:NextNumber(-0.6, 0.6))
		local size = roll:NextNumber(0.7, 1.2)
		local nugget = part("Ore" .. k, Vector3.new(size, size * 1.3, size * 0.9), frame * spot * turn, info.colour, Enum.Material.Metal, false)
		nugget.Parent = model
		table.insert(parts, nugget)
	end
	model.PrimaryPart = rock
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Mine"
	prompt.ObjectText = Items[ore].name
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Triggered:Connect(function(player: Player)
		services.Tools.takeOut(player, ToolRules.PICK)
	end)
	prompt.Parent = rock
	model:SetAttribute("Ore", ore)
	model:SetAttribute("Hits", 0)
	CollectionService:AddTag(model, TAG)
	model.Parent = parent
	return { model = model, ore = ore, parts = parts, prompt = prompt, hits = 0, broken = false }
end

local function show(vein: Vein, on: boolean)
	for _, p in vein.parts do
		p.Transparency = if on then 0 else 1
		if p.Name == "Rock" then
			p.CanCollide = on
		end
	end
	vein.prompt.Enabled = on
end

local function regrow(vein: Vein)
	vein.hits = 0
	vein.broken = false
	show(vein, true)
	vein.model:SetAttribute("Hits", 0)
	vein.model:SetAttribute("BrokeAt", nil)
end

local function crack(vein: Vein, player: Player)
	local info = ORES[vein.ore]
	local count = roll:NextInteger(info.yield[1], info.yield[2])
	if MiningSkills.extraOre(services.Skills.statBonus(player, MiningSkills.RICH_SEAMS_STAT), roll:NextNumber()) then
		count += 1 -- Rich Seams
	end
	local result, err = services.Inventory.grant(player, vein.ore, count, "mining")
	if not result then
		-- Not granted (overflow full, save not in): the vein stays whole; the next good swing tries again.
		if err == "overflow full" then
			services.UiBridge.toast(player, "No room for the ore", "bad")
		elseif err ~= "not loaded" then
			warn(string.format("Mining: %s's %d %s not granted: %s", player.Name, count, vein.ore, tostring(err)))
		end
		vein.hits -= 1 -- only this swing is undone; the others' good hits on the shared vein stay
		vein.model:SetAttribute("Hits", vein.hits)
		return
	end
	vein.broken = true
	show(vein, false)
	vein.model:SetAttribute("BrokeAt", Workspace:GetServerTimeNow())
	local xp, why = services.Experience.award(player, "mining")
	if xp == nil then
		warn(string.format("Mining: %s's XP not granted: %s", player.Name, tostring(why)))
	end
	local gained, reason = services.Professions.award(player, "mining", info.xp)
	if gained == nil then
		warn(string.format("Mining: %s's Mining XP not granted: %s", player.Name, tostring(reason)))
	end
	services.UiBridge.toast(player, string.format("+%d %s", count, Items[vein.ore].name), "good")
	if result.overflowed > 0 then
		services.UiBridge.toast(player, "Bag full: the rest waits until you make room", "bad")
	end
	task.delay(info.regrow, regrow, vein)
end

local function onSwing(player: Player, model: any, good: any)
	if typeof(model) ~= "Instance" or typeof(good) ~= "boolean" then
		return
	end
	local vein = veins[model]
	if vein == nil or vein.broken then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if root == nil or humanoid == nil or humanoid.Health <= 0 or (root.Position - vein.parts[1].Position).Magnitude > REACH then
		return
	end
	if services.Tools.inHand(player) ~= ToolRules.PICK then
		return
	end
	local now = os.clock()
	if lastSwing[player] and now - lastSwing[player] < SWING_SECONDS then
		return
	end
	lastSwing[player] = now
	services.Professions.markWorking(player, "mining") -- the HUD badge swaps to Mining while swinging
	if not good then
		return
	end
	vein.hits += 1
	vein.model:SetAttribute("Hits", vein.hits)
	if vein.hits >= MiningSkills.goodHits(vein.ore, services.Skills.statBonus(player, MiningSkills.HARD_ROCK_STAT)) then
		crack(vein, player)
	end
end

-- Veins round one chamber's walls, evenly spaced, at the chamber's floor.
local function lineChamber(chamber: WorldMap.Chamber, floorY: number, parent: Instance): number
	local made = 0
	local probe = Vector3.new(chamber.x, floorY + chamber.rise + WALL_PROBE, chamber.z)
	local start = roll:NextNumber(0, 2 * math.pi)
	for k = 1, chamber.veins do
		local angle = start + 2 * math.pi * k / chamber.veins
		local ray = Vector3.new(math.cos(angle), 0, math.sin(angle)) * (chamber.radius * 2)
		local hit = Workspace:Raycast(probe, ray, onlyTerrain)
		if hit and (hit.Position - probe).Magnitude >= MIN_WALL then
			local vein = buildVein(chamber.ore, wallFrame(hit.Position, hit.Normal), parent)
			veins[vein.model] = vein
			made += 1
		end
	end
	return made
end

local function lineCave(key: string, cave: WorldMap.Cave)
	local caves = Workspace:FindFirstChild("Caves")
	local folder = caves and caves:FindFirstChild(key)
	local floorY = folder and folder:GetAttribute("Floor")
	if typeof(floorY) ~= "number" then
		warn(string.format("Mining: cave %s isn't carved (run tools/terrain/caves.luau); it has no veins", key))
		return
	end
	local old = folder:FindFirstChild("Veins")
	if old then
		old:Destroy()
	end
	local holder = Instance.new("Folder")
	holder.Name = "Veins"
	holder.Parent = folder
	for _, chamber in cave.chambers do
		assert(ORES[chamber.ore], "Mining: no ore info for " .. chamber.ore)
		local made = lineChamber(chamber, floorY, holder)
		if made < chamber.veins then
			warn(string.format("Mining: %s's %s found walls for %d of %d veins", key, chamber.name, made, chamber.veins))
		end
	end
end

-- The swinger's Mining tree bonuses, for their device's bar and pips.
local function publish(player: Player)
	MiningSkills.write(player, function(stat: string): number
		return services.Skills.statBonus(player, stat)
	end)
end

function Mining.init(registry)
	services = registry
	services.Skills.onChanged(publish) -- also fires when a player's save loads
end

function Mining.start()
	for key, cave in WorldMap.Caves do
		lineCave(key, cave)
	end
	Net.on("MiningSwing", onSwing)
	Players.PlayerRemoving:Connect(function(player)
		lastSwing[player] = nil
	end)
end

return Mining
