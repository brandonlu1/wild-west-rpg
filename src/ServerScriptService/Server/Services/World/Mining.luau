--[[
	Mining: the ore veins on the walls of the caves in Shared/Tables/WorldMap
	(Hollow Mesa first) and the swings that break them.

	User, 2026-12-04: "build a cave entrance, players will be able to go into
	the cave to mine for ores and stuff". Design doc p4: "each pan or swing
	asks for a well-timed tap; never auto-mining".

	Veins: made at start, `veins` per chamber, each stuck to the wall where a
	ray from the chamber's middle meets the terrain, standing out of it. Plain
	parts until the OreVein art (art/rocks/Mountains.glb) is uploaded. A vein
	(tag OreVein) carries Ore (its Items id), Hits, and a ProximityPrompt (G,
	d-pad right or a tap; E is the roll).
	Swings (T48: the server judges them): the prompt takes the pick out of the
	bag (Tools.takeOut, which says why not: no pick, a gun out) and opens the
	swinger's timing bar here (Shared/Mining/SwingBar: start time, a seed for
	the windows, Sure Swing's share), sent with MiningBar 'open' for their
	device (MiningController) to draw. Each MiningSwing (seed, swing, press
	time) must be the bar's next swing; the server checks the pick is in the
	hands, reach and pace, and judges the press against its own bar, the
	press's time kept within the swinger's lag allowance, then answers
	MiningBar 'judged'. The swinger's good hits (Shared/Progression/MiningSkills,
	fewer with Hard Rock) break the vein and the ore goes into the bag
	(Inventory.grant; a full bag keeps it in overflow) with a kill's worth of
	XP (Experience.award "mining", design p4) and Mining XP (Professions). A broken vein hides,
	sets BrokeAt, and grows back after its ore's regrow time.

	Mining tree (T34, the approved skill tree page; rules in MiningSkills): Hard
	Rock, Sure Swing (the bar's share) and Rich Seams are all decided here.

	Needs the cave carved first: tools/terrain/caves.luau leaves the floor
	height on Workspace.Caves.<key> (attribute Floor). Without it a cave gets
	no veins and a warning says why.

	Architecture: the world (server side).
	Flow: prompt -> Tools (the pick out) -> MiningBar -> MiningController -> MiningSwing -> Mining -> Inventory, Experience, Professions
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Items = require(ReplicatedStorage.Shared.Tables.Items)
local MiningSkills = require(ReplicatedStorage.Shared.Progression.MiningSkills)
local Net = require(ReplicatedStorage.Shared.Net)
local SwingBar = require(ReplicatedStorage.Shared.Mining.SwingBar)
local ToolRules = require(ReplicatedStorage.Shared.Tools.Rules)
local WorldMap = require(ReplicatedStorage.Shared.Tables.WorldMap)

local Mining = {}

Mining.Needs = { "Inventory", "UiBridge", "Experience", "Professions", "Skills", "Tools" }

local TAG = "OreVein"
local PROMPT_KEY = Enum.KeyCode.G -- the default, E, is the roll
local PROMPT_PAD = Enum.KeyCode.DPadRight -- the default, X, is the crouch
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

-- A swinger's open timing bar: what their device draws and what their swings are judged by.
type Session = {
	vein: Vein,
	bar: SwingBar.Bar,
	swings: number, -- swings judged so far; the next must be swings + 1
}

local services
local sessions: { [Player]: Session } = {} -- dropped when the vein breaks, the body goes, Sure Swing changes
local lastPaceAt: { [Player]: number } = {} -- across bars, so switching veins doesn't skip the pace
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

-- The gold window's share of this swinger's bar now (Sure Swing).
local function shareOf(player: Player): number
	return MiningSkills.window(services.Skills.statBonus(player, MiningSkills.SURE_SWING_STAT))
end

local function sendBar(player: Player, session: Session)
	local bar = session.bar
	Net.toPlayer("MiningBar", player, "open", session.vein.model, bar.seed, bar.startedAt, bar.share, session.swings)
end

local function openSession(player: Player, vein: Vein): Session
	local session: Session = {
		vein = vein,
		bar = { startedAt = Workspace:GetServerTimeNow(), seed = roll:NextInteger(0, SwingBar.SEEDS - 1), share = shareOf(player) },
		swings = 0,
	}
	sessions[player] = session
	return session
end

-- A use of the vein's prompt: the pick out, and the swinger's bar opened, or sent
-- again unchanged (the prompt's key is also a swing while the bar is open).
local function onPrompt(player: Player, vein: Vein)
	if vein.broken or not services.Tools.takeOut(player, ToolRules.PICK) then
		return
	end
	local session = sessions[player]
	if session == nil or session.vein ~= vein then
		session = openSession(player, vein)
	end
	sendBar(player, session)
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
	prompt.KeyboardKeyCode = PROMPT_KEY
	prompt.GamepadKeyCode = PROMPT_PAD
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = rock
	model:SetAttribute("Ore", ore)
	model:SetAttribute("Hits", 0)
	CollectionService:AddTag(model, TAG)
	model.Parent = parent
	local vein: Vein = { model = model, ore = ore, parts = parts, prompt = prompt, hits = 0, broken = false }
	prompt.Triggered:Connect(function(player: Player)
		onPrompt(player, vein)
	end)
	return vein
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
	vein.model:SetAttribute("BrokeAt", Workspace:GetServerTimeNow()) -- every swinger's device closes its bar
	for swinger, session in sessions do
		if session.vein == vein then
			sessions[swinger] = nil
		end
	end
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

-- One judged swing: false for a miss, or when the swinger can't swing now.
local function judgeSwing(player: Player, session: Session, claimed: number): boolean
	local vein = session.vein
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if root == nil or humanoid == nil or humanoid.Health <= 0 or (root.Position - vein.parts[1].Position).Magnitude > REACH then
		return false
	end
	if services.Tools.inHand(player) ~= ToolRules.PICK then
		return false
	end
	local good, paceAt = SwingBar.judge(session.bar, session.swings, claimed, Workspace:GetServerTimeNow(), player:GetNetworkPing(), lastPaceAt[player])
	if paceAt == nil then
		return false -- too soon after the last, or not a time at all
	end
	lastPaceAt[player] = paceAt
	services.Professions.markWorking(player, "mining") -- the HUD badge swaps to Mining while swinging
	if not good then
		return false
	end
	vein.hits += 1
	vein.model:SetAttribute("Hits", vein.hits)
	if vein.hits >= MiningSkills.goodHits(vein.ore, services.Skills.statBonus(player, MiningSkills.HARD_ROCK_STAT)) then
		crack(vein, player)
	end
	return true
end

local function onSwing(player: Player, seed: any, swing: any, claimed: any)
	local session = sessions[player]
	if session == nil or seed ~= session.bar.seed then
		return -- a bar the server closed (vein broke, respec): the device closes its own too
	end
	if typeof(swing) ~= "number" or typeof(claimed) ~= "number" then
		return
	end
	if swing ~= session.swings + 1 then
		-- Out of step (a reopen crossed a swing in flight): a fresh bar, which the device adopts.
		-- Counting on from the device's number would let it skip to a friendlier window, and
		-- the fresh bar costs a swing's pace, so new windows never come faster than swings.
		local paceAt = SwingBar.paceAt(claimed, Workspace:GetServerTimeNow(), lastPaceAt[player])
		if paceAt == nil then
			return
		end
		lastPaceAt[player] = paceAt
		sendBar(player, openSession(player, session.vein))
		return
	end
	session.swings = swing
	Net.toPlayer("MiningBar", player, "judged", seed, swing, judgeSwing(player, session, claimed))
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
			buildVein(chamber.ore, wallFrame(hit.Position, hit.Normal), parent)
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

-- The swinger's Mining tree bonuses, for their device's bar and pips. A bar
-- whose window Sure Swing no longer gives closes; the device closes its own.
local function publish(player: Player)
	MiningSkills.write(player, function(stat: string): number
		return services.Skills.statBonus(player, stat)
	end)
	local session = sessions[player]
	if session and session.bar.share ~= shareOf(player) then
		sessions[player] = nil
	end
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
	local function watch(player: Player)
		player.CharacterRemoving:Connect(function()
			sessions[player] = nil -- died or respawned: the device closes its bar with the old body
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		sessions[player] = nil
		lastPaceAt[player] = nil
	end)
end

return Mining
