--!strict
--[[
	Camps (server): the camp kit (design p5; T46). One camp a player: a bedroll
	to wake on and a cook fire. Pitching again moves it, and its owner can pack
	it up at the bedroll.

	Camps go in the wilds under open sky: never in town, and never under
	terrain (a cave, or the Judge's sealed hall, which has no way out on foot).

	While it stands its owner respawns at it (Movement.Warp, since their own
	device predicts where they are). It comes down when they leave, or when the
	kit leaves their bag (sold, vaulted, traded).

	The fire cooks nothing yet. Both are placeholder boxes (ART).

	Flow: Tools (onPlace) -> Camps -> Workspace.Camps
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Movement = require(ReplicatedStorage.Shared.Movement)
local PropSpot = require(ReplicatedStorage.Shared.Util.PropSpot)
local ToolTable = require(ReplicatedStorage.Shared.Tables.Tools)
local WorldMap = require(ReplicatedStorage.Shared.Tables.WorldMap)

local Camps = {}

Camps.Needs = { "Tools" }

local KEY = "CampKit"
local FIRE_PROP = "campfire" -- the piece that burns (the CampKitPitch clip)
local FLAME_PART = "campfire3" -- its flame (BoxProp numbers a prop's boxes in order)
local SKY_FROM = 3 -- studs over the ground the look for terrain overhead starts
local SKY_REACH = 1000
local WAKE_LIFT = 0.2 -- studs over standing height, so a waking root never starts in the ground
local LOAD_WAIT = 10 -- seconds a new character's parts may take
local STREAM_WAIT = 2 -- seconds a waking player waits for the camp's ground to stream in

type Camp = { model: Model, anchor: CFrame }

local services
local camps: { [Player]: Camp } = {}
local folder: Folder

local function packUp(player: Player)
	local camp = camps[player]
	if camp then
		camps[player] = nil
		camp.model:Destroy()
	end
end

-- The flame shines and lights the ground; no Fire or particles (no sparkles).
local function burn(fire: Model)
	local flame = fire:FindFirstChild(FLAME_PART)
	assert(flame and flame:IsA("BasePart"), `Camps: the fire prop has no {FLAME_PART}`)
	flame.Material = Enum.Material.Neon
	PropSpot.lamp(fire, FIRE_PROP, ToolTable[KEY].light :: ToolTable.Light)
end

-- Builds the camp piece by piece, as the pitch clip sets each one down.
local function pitch(player: Player, site: any)
	packUp(player)
	local model = Instance.new("Model")
	model.Name = `{player.Name}Camp`
	local camp = { model = model, anchor = site.anchor }
	camps[player] = camp
	local function setDown(index: number)
		if camps[player] ~= camp then
			return
		end
		local piece: Model = services.Tools.buildPiece(site, index)
		if site.pieces[index].prop == FIRE_PROP then
			burn(piece)
		end
		piece.Parent = model
		if index == 1 then
			local bedroll = piece:FindFirstChildWhichIsA("BasePart") :: BasePart
			services.Tools.ownerPrompt(player, bedroll, "Pack up", "Camp", function()
				packUp(player)
			end)
		end
	end
	setDown(1)
	for i = 2, #site.pieces do
		task.delay(site.pieces[i].at - site.pieces[1].at, setDown, i)
	end
	model.Parent = folder
end

local function underTerrain(position: Vector3): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace.Terrain }
	params.IgnoreWater = true
	return Workspace:Raycast(position + Vector3.new(0, SKY_FROM, 0), Vector3.new(0, SKY_REACH, 0), params) ~= nil
end

local function refusal(site: any): string?
	local position: Vector3 = site.anchor.Position
	if WorldMap.inDustwater(position.X, position.Z) then
		return "Camps go in the wilds, outside town"
	end
	if underTerrain(position) then
		return "Camps need open sky"
	end
	return nil
end

-- Moves a new body to its owner's camp.
local function wake(player: Player, character: Model)
	local camp = camps[player]
	if camp == nil then
		return
	end
	local humanoid = character:WaitForChild("Humanoid", LOAD_WAIT)
	local root = character:WaitForChild("HumanoidRootPart", LOAD_WAIT)
	while character.Parent == nil and player.Character == character and camps[player] == camp do
		task.wait()
	end
	RunService.Heartbeat:Wait() -- the spawn places the body first
	pcall(function()
		player:RequestStreamAroundAsync(camp.anchor.Position, STREAM_WAIT) -- a slow stream only shows the camp late
	end)
	if camps[player] ~= camp or player.Character ~= character then
		return
	end
	if humanoid == nil or not humanoid:IsA("Humanoid") or root == nil or not root:IsA("BasePart") then
		warn(`Camps: {player.Name}'s new body never loaded, so they were not moved to their camp`)
		return
	end
	local standing = Vector3.new(0, root.Size.Y / 2 + humanoid.HipHeight + WAKE_LIFT, 0)
	Movement.Warp.give(character, camp.anchor + standing)
end

function Camps.init(registry)
	services = registry
	services.Tools.onPlace(KEY, { refusal = refusal, setDown = pitch, clear = packUp })
end

function Camps.start()
	folder = Instance.new("Folder")
	folder.Name = "Camps"
	folder.Parent = Workspace
	local function join(player: Player)
		player.CharacterAdded:Connect(function(character)
			wake(player, character)
		end)
	end
	Players.PlayerAdded:Connect(join)
	for _, player in Players:GetPlayers() do
		join(player)
	end
end

return Camps
