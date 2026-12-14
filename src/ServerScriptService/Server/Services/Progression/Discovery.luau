--!strict
--[[
	Discovery (server)
	Remembers which places each player has found (Tables/Places) and pays
	discovery XP, 5 kills' worth (design p4), the first time they reach one.

	Architecture: progression (server side).
	Flow: player positions (polled) -> Discovery -> Saves, Experience, UiBridge

	Every CHECK_SECONDS the server reads each loaded player's root position
	and asks for the unfound places there: a dozen cheap shape tests, with
	no work on devices and nothing sent until a place is found.
	A first visit marks the place and pays Experience.award(player,
	"discovery") in the same save, so a place never pays twice.

	The save section "discovery" is { found = { [placeId] = true } }
	(Shared/Progression/FoundPlaces).

	Answers Map.Open (and pushes again after a find) with the places found,
	in map order. A stand-in: places are the only Map data built so far, so
	Map.Open moves to a Map service once the tab's region, waypoints and
	events exist (they show "-" until then).

	To build:
	  [ ] A "Discovered" title card or toast (needs a UI mock first)
	  [ ] Read positions from the position service (T17) once it exists, and skip
	      moves it flags as impossible: a teleporting exploiter can collect every
	      place once (bounded: each place pays one time)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FoundPlaces = require(ReplicatedStorage.Shared.Progression.FoundPlaces)

local Discovery = {}

Discovery.Needs = { "Saves", "Experience", "UiBridge" }

local SECTION = "discovery"
-- A train (the fastest thing, 60 studs/s) crosses the smallest place in about 5 s.
local CHECK_SECONDS = 1

local services

local function pushMap(player: Player, data: FoundPlaces.Data)
	services.UiBridge.set(player, "Map", { places = FoundPlaces.mapRows(data) })
end

local function check(player: Player)
	local save = services.Saves.get(player)
	if save == nil or not services.Saves.canWrite(player) then
		return -- not loaded, or leaving: a find now might not land
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return
	end
	local data: FoundPlaces.Data = save[SECTION]
	local position = root.Position
	local unfound = FoundPlaces.unfoundAt(data, position.X, position.Z)
	if #unfound == 0 then
		return
	end
	for _, place in unfound do
		FoundPlaces.mark(data, place.id)
		services.Experience.award(player, "discovery")
	end
	services.Saves.dirty(player)
	pushMap(player, data)
end

local function checkEveryone()
	for _, player in Players:GetPlayers() do
		local ok, err = pcall(check, player)
		if not ok then
			warn(`[Discovery] checking {player.UserId} failed: {err}`)
		end
	end
end

local function onLoaded(player: Player, save: any)
	local data, fixes = FoundPlaces.repair(save[SECTION])
	save[SECTION] = data
	if #fixes > 0 then
		warn(`[Discovery] repaired {player.UserId}'s discoveries: {table.concat(fixes, "; ")}`)
		services.Saves.dirty(player)
	end
end

function Discovery.init(registry)
	services = registry
	services.Saves.section(SECTION, FoundPlaces.fresh)
	services.Saves.onLoaded(onLoaded)
end

function Discovery.start()
	services.UiBridge.on("Map.Open", function(player)
		local save = services.Saves.get(player)
		if save == nil then
			return false, "not loaded"
		end
		pushMap(player, save[SECTION])
		return true
	end)

	task.spawn(function()
		while true do
			task.wait(CHECK_SECONDS)
			checkEveryone()
		end
	end)
end

return Discovery
