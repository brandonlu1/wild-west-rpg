--[[
	DemoArena: the demo key's server half. User, 2026-12-03: "lets also make
	a space for demoing mobs and boss fights. maybe assign it a letter in the
	keyboard. that teleports us to an arena".

	The client (Controllers/DemoWarpKey, key B) sends DemoWarp(index); this
	moves that player to Shared.Tables.DemoStations[index]: `keep` studs out
	from the station's middle, on a map home's approach side or else the side
	away from the spawn, standing on the terrain and facing the middle. Studio
	or the game's owner only, the same check as the Legendary test panel
	(OwnedBrands, BrandPick).

	The move goes through Movement.Warp (a server PivotTo does not move a
	client that predicts its own character), after streaming the spot in,
	like the Judge's warp into his hall. A rider is put out of the saddle
	first; the Horses service tidies the horse up.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local DemoStations = require(ReplicatedStorage.Shared.Tables.DemoStations)
local HomeGround = require(ReplicatedStorage.Shared.Util.HomeGround)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Net = require(ReplicatedStorage.Shared.Net)
local Tester = require(ReplicatedStorage.Shared.Util.Tester)

local DemoArena = {}
DemoArena.Needs = {}

local busy: { [Player]: boolean } = {}

local allowed = Tester.is

local function spawnFrame(): CFrame
	local spawn = Workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	return if spawn then spawn.CFrame else CFrame.new()
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- A station's middle, and the way out from it to stand: a home's approach side, else away from the spawn.
local function middleAndOut(station: DemoStations.Station, frame: CFrame): (Vector3, Vector3)
	if station.home then
		local middle = HomeGround.centre(station.home)
		return middle, flat(HomeGround.approach(station.home) - middle)
	end
	local middle = frame:PointToWorldSpace(station.offset :: Vector3)
	return middle, flat(middle - frame.Position)
end

-- Where to stand for a station, and the point to face (both on the ground's level).
function DemoArena.spot(index: number): (Vector3, Vector3)
	local station = DemoStations[index]
	local frame = spawnFrame()
	local middle, out = middleAndOut(station, frame)
	out = if out.Magnitude > 1 then out.Unit else frame.LookVector * -1 -- the spawn itself: step back from it
	local stand = middle + out * station.keep
	local look = if station.keep > 0 then middle else stand + frame.LookVector * 10

	local y = HomeGround.at(stand.X, stand.Z, "demo station " .. station.name).Y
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
