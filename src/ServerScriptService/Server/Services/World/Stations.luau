--!strict
--[[
	Stations (server)
	The trade stations in the world and what the player sees of the trades:
	a claim board out front of every cave mouth (Mining) and the gunsmith's
	bench beside the gunsmith (Gunsmithing). Each has a prompt (G, or the
	D-pad right; E is the roll) that opens its screen (Shared/Screens/Town,
	drawn by the client's StationScreens), where that profession's skill
	points are spent (Server Skills). A profession's level up shows the
	"MINING 8" card with the points it has to spend.

	Architecture: progression (server side).
	Flow: prompt -> Stations -> Skills + Professions -> UiBridge.open;
	Learn -> Stations -> Skills.addRank -> Skills.onChanged -> fresh screen

	A visit works like a Vendors counter's: a station only takes intents
	from a player the server opened it for, while they stay within reach
	(Professions.atStation); closing it or losing the character ends it.
	Opening one marks its profession worked (Professions.markWorking), so
	the HUD badge swaps to it. A station is any model with its profession's
	tag (Professions.INFO) and a prompt; these props are part-built
	placeholders, placed at start (never as place edits).

	Intents (Shared/Screens/Town):
	  ClaimBoard.Learn { skill }   GunsmithBench.Learn { skill }   one more rank
	  ClaimBoard.Close {}          GunsmithBench.Close {}
	Answers: ok, or "not at the station", "not this tree", "not loaded", or
	Skills' codes ("not enough points", "level too low", "needs a skill"...).

	  Stations.open(player, station) -> ok, error?   a station's screen (a tagged part or model)

	To build:
	  [ ] The props' art (claim board, gunsmith's bench)
	  [ ] The bench's Work tab once crafting exists
	  [ ] Leatherworking's tailor's table and Apothecary's doctor's counter
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local ProfessionsTable = require(ReplicatedStorage.Shared.Tables.Professions)
local Screens = require(ReplicatedStorage.Shared.Screens)
local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
local TownGrid = require(ReplicatedStorage.Shared.Tables.TownGrid)
local WorldMap = require(ReplicatedStorage.Shared.Tables.WorldMap)

local Stations = {}

Stations.Needs = { "UiBridge", "Skills", "Professions" }

-- The professions with a station so far; each station's screen and tag share one id (Professions.INFO tag).
local PLACED: { ProfessionsTable.Id } = { "mining", "gunsmithing" }
local PROMPT_REACH = 8 -- studs; inside Professions.STATION_REACH so the server's check agrees
local BOARD_OUT = 14 -- studs from the cave mouth's point out along the approach
local BOARD_ASIDE = 8 -- studs to the side, clear of the tunnel's path
local GROUND_PROBE = 80 -- studs above the mouth's floor a ground ray starts
local BENCH_TILE = { col = 1, row = 5 } -- the Gunsmith's ground floor, beside the gunsmith (col 4, row 5)
local WOOD = Color3.fromHex("8A5A36")
local DARK_WOOD = Color3.fromHex("5A3A22")
local PAPER = Color3.fromHex("F1E4C8")
local IRON = Color3.fromHex("4A4440")

type Visit = { trade: ProfessionsTable.Id, station: PVInstance }

local services
local visits: { [Player]: Visit } = {}

local function screenOf(trade: ProfessionsTable.Id): string
	return ProfessionsTable.INFO[trade].tag
end

-- The profession whose station this model is, by its tag.
local function tradeOf(station: Instance): ProfessionsTable.Id?
	for _, trade in PLACED do
		if CollectionService:HasTag(station, ProfessionsTable.INFO[trade].tag) then
			return trade
		end
	end
	return nil
end

-- The badge (name, level, XP), free points and skill rows; opening also starts the tree's undo window.
local function viewOf(player: Player, visit: Visit, opening: boolean): { [string]: any }?
	local badge = services.Professions.badge(player, visit.trade)
	local tree = if opening
		then services.Skills.openStation(player, visit.trade)
		else services.Skills.stationView(player, visit.trade)
	if badge == nil or tree == nil then
		return nil
	end
	badge.points = tree.points
	badge.skills = tree.skills
	badge.station = services.Professions.stationPosition(visit.station) -- the screen closes itself once the player walks off
	return badge
end

local function refresh(player: Player)
	local visit = visits[player]
	local view = visit and viewOf(player, visit, false)
	if visit and view then
		services.UiBridge.set(player, screenOf(visit.trade), view)
	end
end

local function endVisit(player: Player, tellClient: boolean)
	local visit = visits[player]
	visits[player] = nil
	if visit and tellClient then
		services.UiBridge.close(player, screenOf(visit.trade))
	end
end

function Stations.open(player: Player, station: PVInstance): (boolean, string?)
	local trade = tradeOf(station)
	assert(trade, `Stations.open: {station:GetFullName()} isn't a station`)
	if not services.Professions.atStation(player, trade) then
		return false, "not at the station"
	end
	-- the prompt again while it's open: fresh data, and ranks just bought keep their undo
	local current = visits[player]
	if current and current.station == station then
		refresh(player)
		return true
	end
	local visit = { trade = trade, station = station }
	local view = viewOf(player, visit, true)
	if view == nil then
		return false, "not loaded"
	end
	visits[player] = visit
	services.Professions.markWorking(player, trade)
	services.UiBridge.open(player, screenOf(trade), view)
	return true
end

-- The open visit for this screen, if the player is still at it.
local function visitOn(player: Player, screen: string): Visit?
	local visit = visits[player]
	if visit == nil or screenOf(visit.trade) ~= screen then
		return nil
	end
	if not services.Professions.atStation(player, visit.trade) then
		endVisit(player, true)
		return nil
	end
	return visit
end

local function announceLevel(player: Player, trade: string, level: number)
	local name = SkillTrees.trees[trade :: SkillTrees.TreeId].name
	local tree = services.Skills.stationView(player, trade)
	local free = if tree then tree.points else 0
	services.UiBridge.moment(player, `{string.upper(name)} {level}`, `{free} {string.lower(name)} point{if free == 1 then "" else "s"} to spend`)
end

-- Props ---------------------------------------------------------------------

local function block(model: Model, name: string, size: Vector3, at: CFrame, colour: Color3, material: Enum.Material?): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Size = size
	part.CFrame = at
	part.Color = colour
	part.Material = material or Enum.Material.Wood
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = model
	return part
end

-- A post-and-board notice board with three claim papers pinned on its face (local -Z).
local function claimBoardProp(base: CFrame): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = "ClaimBoard"
	for _, side in { -1, 1 } do
		block(model, "Post", Vector3.new(0.6, 7.6, 0.6), base * CFrame.new(side * 2.9, 3.8, 0), DARK_WOOD)
	end
	local board = block(model, "Board", Vector3.new(6.6, 3.6, 0.3), base * CFrame.new(0, 5, 0), WOOD)
	block(model, "Cap", Vector3.new(7.4, 0.3, 1.1), base * CFrame.new(0, 7.75, 0), DARK_WOOD)
	for i, spot in { Vector3.new(-1.9, 5.3, 0), Vector3.new(0.1, 4.8, 0), Vector3.new(2, 5.4, 0) } do
		local tilt = CFrame.Angles(0, 0, math.rad((i - 2) * 4))
		block(model, "Claim", Vector3.new(1.5, 1.9, 0.05), base * CFrame.new(spot.X, spot.Y, -0.18) * tilt, PAPER, Enum.Material.SmoothPlastic)
	end
	return model, board
end

-- A workbench facing the room (local -Z), a vise at one end.
local function benchProp(base: CFrame): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = "GunsmithBench"
	local top = block(model, "Top", Vector3.new(6, 0.4, 2.6), base * CFrame.new(0, 3.1, 0), WOOD)
	for _, x in { -2.6, 2.6 } do
		for _, z in { -1, 1 } do
			block(model, "Leg", Vector3.new(0.4, 2.9, 0.4), base * CFrame.new(x, 1.45, z), DARK_WOOD)
		end
	end
	block(model, "Shelf", Vector3.new(5.6, 0.25, 2.2), base * CFrame.new(0, 0.9, 0), DARK_WOOD)
	block(model, "Vise", Vector3.new(0.9, 0.8, 0.8), base * CFrame.new(2.2, 3.7, -0.6), IRON, Enum.Material.Metal)
	block(model, "Rack", Vector3.new(6, 2.4, 0.2), base * CFrame.new(0, 4.5, 1.2), DARK_WOOD)
	return model, top
end

local function place(model: Model, primary: BasePart, trade: ProfessionsTable.Id, holder: Folder)
	local info = ProfessionsTable.INFO[trade]
	model.PrimaryPart = primary
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Use"
	prompt.ObjectText = string.upper(string.sub(info.station, 1, 1)) .. string.sub(info.station, 2)
	prompt.KeyboardKeyCode = Enum.KeyCode.G -- E is the roll
	prompt.GamepadKeyCode = Enum.KeyCode.DPadRight
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = PROMPT_REACH
	prompt.RequiresLineOfSight = false
	prompt.Parent = primary
	CollectionService:AddTag(model, info.tag)
	model.Parent = holder
end

-- The ground under a point: terrain first, else the height given.
local function groundAt(x: number, z: number, fromY: number, fallbackY: number): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace.Terrain }
	local hit = Workspace:Raycast(Vector3.new(x, fromY, z), Vector3.new(0, -2 * GROUND_PROBE, 0), params)
	return if hit then hit.Position.Y else fallbackY
end

local function placeClaimBoards(holder: Folder)
	local caves = Workspace:FindFirstChild("Caves")
	for key, cave in WorldMap.Caves do
		local folder = caves and caves:FindFirstChild(key)
		local floorY = folder and folder:GetAttribute("Floor")
		if typeof(floorY) ~= "number" then
			warn(`[Stations] cave {key} isn't carved (no Floor attribute); it gets no claim board`)
			continue
		end
		-- out: from the tunnel's second point to its first, the way out of the mouth
		local first, second = cave.path[1], cave.path[2]
		local out = Vector3.new(first.x - second.x, 0, first.z - second.z).Unit
		local aside = Vector3.new(-out.Z, 0, out.X)
		local spot = Vector3.new(cave.mouth.x, 0, cave.mouth.z) + out * BOARD_OUT + aside * BOARD_ASIDE
		local y = groundAt(spot.X, spot.Z, floorY + GROUND_PROBE, floorY)
		local at = Vector3.new(spot.X, y, spot.Z)
		-- its papers face out, toward a player walking up to the mouth
		local model, board = claimBoardProp(CFrame.lookAt(at, at + out))
		model.Name = `ClaimBoard{key}`
		place(model, board, "mining", holder)
	end
end

local function placeBench(holder: Folder)
	local at = TownGrid.tileCentre("Gunsmith", "Ground", BENCH_TILE.col, BENCH_TILE.row)
	local street = TownGrid.tileCentre("Gunsmith", "Ground", BENCH_TILE.col, 0)
	local model, top = benchProp(CFrame.lookAt(at, Vector3.new(street.X, at.Y, street.Z)))
	place(model, top, "gunsmithing", holder)
end

-- Lifecycle -------------------------------------------------------------------

function Stations.init(registry)
	services = registry
	for _, trade in PLACED do
		local screen = screenOf(trade)
		assert(Screens.get(screen), `Stations: no screen '{screen}' for {trade}`)
		services.UiBridge.on(`{screen}.Learn`, function(player, payload)
			local visit = visitOn(player, screen)
			if visit == nil then
				return false, "not at the station"
			end
			local node = SkillTrees.nodes[payload.skill]
			if node == nil or node.tree ~= visit.trade then
				return false, "not this tree"
			end
			-- the fresh screen follows from Skills.onChanged
			return services.Skills.addRank(player, payload.skill)
		end)
		services.UiBridge.on(`{screen}.Close`, function(player)
			if visits[player] and screenOf(visits[player].trade) == screen then
				endVisit(player, false)
			end
			return true
		end)
	end
	services.Skills.onChanged(refresh)
	services.Professions.onLevelChanged(function(player, trade, level)
		announceLevel(player, trade, level)
		refresh(player)
	end)
end

local function onPrompt(prompt: ProximityPrompt, player: Player)
	-- the station is the tagged part the prompt sits on, or the model round it
	local station: Instance? = prompt.Parent
	while station and station ~= Workspace and tradeOf(station) == nil do
		station = station.Parent
	end
	if station == nil or not station:IsA("PVInstance") or tradeOf(station) == nil then
		return
	end
	local ok, err = Stations.open(player, station)
	if not ok then
		services.UiBridge.toast(player, if err == "not loaded" then "Still loading your save." else "Step closer.", "bad")
	end
end

function Stations.start()
	ProximityPromptService.PromptTriggered:Connect(onPrompt)
	local holder = Instance.new("Folder")
	holder.Name = "Stations"
	placeClaimBoards(holder)
	placeBench(holder)
	holder.Parent = Workspace

	local function watch(player: Player)
		player.CharacterRemoving:Connect(function()
			endVisit(player, true)
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		visits[player] = nil
	end)
end

return Stations
