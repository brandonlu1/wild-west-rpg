--!strict
--[[
	JobBoard (server)
	The town's job board on Station Square: jobs are taken there, and their pay
	is collected there. Its prompt opens the JobBoard screen, and the server
	only takes that screen's intents from a player it opened it for, while they
	stay within reach.

	Architecture: NPCs and quests.
	Flow: prompt -> JobBoard -> Quests -> UiBridge.open / set

	The board is a part-built placeholder, placed at start (never a place edit).

	Intents (Shared/Screens/Town): JobBoard.Take { quest }, JobBoard.GiveUp { quest },
	JobBoard.Collect { quest }, JobBoard.Close.

	To build:
	  [ ] The board's art
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local PromptKeys = require(ReplicatedStorage.Shared.Tables.PromptKeys)
local QuestTable = require(ReplicatedStorage.Shared.Tables.Quests)
local HomeGround = require(ReplicatedStorage.Shared.Util.HomeGround)

local JobBoard = {}

JobBoard.Needs = { "UiBridge", "Quests" }

local SCREEN = "JobBoard"
-- On Station Square, between the spawn and Main Street, its papers facing the street.
local SPOT = Vector3.new(-18, 0, 16)
local FACING = Vector3.zAxis
local PROMPT_REACH = 10 -- studs
local VISIT_REACH = 16 -- studs; past the prompt's reach so a step back doesn't shut it
local WOOD = Color3.fromHex("8A5A36")
local DARK_WOOD = Color3.fromHex("5A3A22")
local PAPER = Color3.fromHex("F1E4C8")

local services
local visitors: { [Player]: boolean } = {}
local board: BasePart

local function atBoard(player: Player): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return root ~= nil and root:IsA("BasePart") and (root.Position - board.Position).Magnitude <= VISIT_REACH
end

local function viewOf(player: Player): { [string]: any }?
	local jobs = services.Quests.board(player)
	if jobs == nil then
		return nil
	end
	local mine = 0
	for _, job in jobs do
		if job.status == "taken" or job.status == "collect" then
			mine += 1
		end
	end
	return { jobs = jobs, mine = mine, spot = board.Position, reach = VISIT_REACH }
end

local function endVisit(player: Player, tellClient: boolean)
	if visitors[player] then
		visitors[player] = nil
		if tellClient then
			services.UiBridge.close(player, SCREEN)
		end
	end
end

local function open(player: Player)
	local view = viewOf(player)
	if view == nil then
		services.UiBridge.toast(player, "Still loading your save.", "bad")
		return
	end
	visitors[player] = true
	services.UiBridge.open(player, SCREEN, view)
end

-- Runs a quest change for a player still standing at the board they opened.
local function onIntent(change: (Player, string) -> (boolean, string?))
	return function(player: Player, payload: { [string]: any }): (boolean, string?)
		if not visitors[player] or not atBoard(player) then
			endVisit(player, true)
			return false, "Step up to the job board."
		end
		local id = payload.quest
		local quest = QuestTable.list[id]
		if quest == nil or quest.board == nil then
			return false, "That job isn't on the board."
		end
		return change(player, id)
	end
end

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

-- A roofed notice board on two posts, six posters pinned on its face (local -Z).
local function place()
	local ground = HomeGround.at(SPOT.X, SPOT.Z, "the job board")
	local base = CFrame.lookAt(ground, ground + FACING)
	local model = Instance.new("Model")
	model.Name = "JobBoard"
	for _, side in { -1, 1 } do
		block(model, "Post", Vector3.new(0.7, 9, 0.7), base * CFrame.new(side * 4.6, 4.5, 0), DARK_WOOD)
		block(model, "Roof", Vector3.new(5.6, 0.3, 1.8), base * CFrame.new(side * 2.6, 9.3, 0) * CFrame.Angles(0, 0, math.rad(-side * 12)), DARK_WOOD)
	end
	board = block(model, "Board", Vector3.new(9, 5.2, 0.4), base * CFrame.new(0, 5.6, 0), WOOD)
	for i = 0, 5 do
		local at = base * CFrame.new(-2.7 + (i % 3) * 2.7, 6.8 - math.floor(i / 3) * 2.4, -0.23)
		local tilt = CFrame.Angles(0, 0, math.rad(((i * 7) % 9) - 4))
		block(model, "Poster", Vector3.new(1.9, 2, 0.05), at * tilt, PAPER, Enum.Material.SmoothPlastic)
	end
	model.PrimaryPart = board
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Read"
	prompt.ObjectText = "Job board"
	PromptKeys.apply(prompt)
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = PROMPT_REACH
	prompt.RequiresLineOfSight = false
	prompt.Parent = board
	ProximityPromptService.PromptTriggered:Connect(function(triggered, player)
		if triggered == prompt then
			open(player)
		end
	end)
	model.Parent = Workspace
end

function JobBoard.init(registry)
	services = registry
end

function JobBoard.start()
	place()
	local UiBridge = services.UiBridge
	UiBridge.on("JobBoard.Take", onIntent(services.Quests.take))
	UiBridge.on("JobBoard.GiveUp", onIntent(services.Quests.abandon))
	UiBridge.on("JobBoard.Collect", onIntent(function(player, id)
		return services.Quests.claim(player, id, QuestTable.BOARD)
	end))
	UiBridge.on("JobBoard.Close", function(player)
		endVisit(player, false)
		return true
	end)
	services.Quests.onChanged(function(player)
		local view = visitors[player] and viewOf(player)
		if view then
			services.UiBridge.set(player, SCREEN, view)
		end
	end)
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
		visitors[player] = nil
	end)
end

return JobBoard
