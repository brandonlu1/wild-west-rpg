--[[
	DemoArena: the demo key's server half. User, 2026-12-03: "lets also make
	a space for demoing mobs and boss fights. maybe assign it a letter in the
	keyboard. that teleports us to an arena".

	The client (Controllers/DemoWarpKey, key B) sends DemoWarp(index); this
	moves that player to Shared.Tables.DemoStations[index]: `keep` studs out
	from the station's middle, on the side away from the spawn, standing on
	the terrain and facing the middle. Studio or the game's owner only, the
	same check as the Legendary test panel (BrandService, BrandPick).

	The move goes through Movement.Warp (a server PivotTo does not move a
	client that predicts its own character), after streaming the spot in,
	like the Judge's warp into his hall. A rider is put out of the saddle
	first; the Horses service tidies the horse up.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local DemoStations = require(ReplicatedStorage.Shared.Tables.DemoStations)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Net = require(ReplicatedStorage.Shared.Net)

local DemoArena = {}
DemoArena.Needs = {}

local busy: { [Player]: boolean } = {}

local function allowed(player: Player): boolean
	return RunService:IsStudio() or player.UserId == game.CreatorId
end

local function spawnFrame(): CFrame
	local spawn = Workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	return if spawn then spawn.CFrame else CFrame.new()
end

-- Where to stand for a station, and the point to face (both on the ground's level).
function DemoArena.spot(index: number): (Vector3, Vector3)
	local station = DemoStations[index]
	local frame = spawnFrame()
	local middle = frame:PointToWorldSpace(station.offset)
	local away = Vector3.new(middle.X - frame.Position.X, 0, middle.Z - frame.Position.Z)
	away = if away.Magnitude > 1 then away.Unit else frame.LookVector * -1 -- the spawn itself: step back from it
	local stand = middle + away * station.keep
	local look = if station.keep > 0 then middle else stand + frame.LookVector * 10

	-- the ground under it: terrain, or the spawn's height if there is none
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace.Terrain }
	local hit = Workspace:Raycast(Vector3.new(stand.X, frame.Position.Y + 400, stand.Z), Vector3.new(0, -800, 0), params)
	local y = if hit then hit.Position.Y else frame.Position.Y
	return Vector3.new(stand.X, y, stand.Z), Vector3.new(look.X, y, look.Z)
end

local function warp(player: Player, index: number)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (character and humanoid and root and root:IsA("BasePart") and humanoid.Health > 0) then
		return
	end
	local stand, look = DemoArena.spot(index)

	-- out of the saddle first (the weld would drag the horse along)
	local seat = humanoid.SeatPart
	if seat then
		local weld = seat:FindFirstChild("SeatWeld")
		if weld then
			weld:Destroy()
		end
		task.wait(0.2)
	end

	pcall(function()
		player:RequestStreamAroundAsync(stand, 2)
	end)
	if player.Character ~= character or humanoid.Health <= 0 then
		return
	end
	local at = stand + Vector3.new(0, root.Size.Y / 2 + humanoid.HipHeight + 0.2, 0)
	Movement.Warp.give(character, CFrame.lookAt(at, Vector3.new(look.X, at.Y, look.Z)))
end

function DemoArena.init(_registry) end

function DemoArena.start()
	Net.on("DemoWarp", function(player: Player, index: any)
		if not allowed(player) or busy[player] then
			return
		end
		if typeof(index) ~= "number" or index ~= math.floor(index) or DemoStations[index] == nil then
			return
		end
		busy[player] = true
		task.spawn(function()
			local ok, err = pcall(warp, player, index)
			if not ok then
				warn("DemoArena: " .. tostring(err))
			end
			busy[player] = nil
		end)
	end)
	Players.PlayerRemoving:Connect(function(player)
		busy[player] = nil
	end)
end

return DemoArena
