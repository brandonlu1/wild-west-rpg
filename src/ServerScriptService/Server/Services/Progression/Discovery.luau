--!strict
--[[
	Discovery (server)
	Remembers which places each player has found (Tables/Places) and pays
	discovery XP, 5 kills' worth (design p4), the first time they reach one.

	Architecture: progression (server side).
	Flow: player positions (polled) -> Discovery -> Saves, Experience, UiBridge

	Every CHECK_SECONDS the server reads each loaded player's root position
	and asks for the unfound places there: one grid cell and a few shape
	tests, with no work on devices and nothing sent until a place is found.
	A first visit marks the place and pays Experience.award(player,
	"discovery") in the same save, so a place never pays twice.

	The save section "discovery" is { found = { [placeId] = true } }
	(Shared/Progression/FoundPlaces).

	Owns the Map tab's data (Map.Open, and again on each find): the places
	found, in map order. Its region, waypoint and live events aren't built
	yet and show "-".

	  Discovery.hasFound(player, placeId) -> boolean?   nil until the save is in
	  Discovery.onDiscovered(fn(player, placeId))      after a find is saved and paid

	To build:
	  [ ] A "Discovered" title card or toast (needs a UI mock first)
	  [ ] Read positions from the position service (T17) once it exists
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FoundPlaces = require(ReplicatedStorage.Shared.Progression.FoundPlaces)
local Places = require(ReplicatedStorage.Shared.Tables.Places)

local Discovery = {}

Discovery.Needs = { "Saves", "Experience", "UiBridge" }

local SECTION = "discovery"
-- A train (the fastest thing, 60 studs/s) crosses the smallest place in about 5 s.
local CHECK_SECONDS = 1

local services
local discoveredListeners: { (Player, string) -> () } = {}

local function pushMap(player: Player, data: FoundPlaces.Data)
	services.UiBridge.set(player, "Map", { places = FoundPlaces.mapRows(data) })
end

local function discover(player: Player, data: FoundPlaces.Data, place: Places.Place)
	FoundPlaces.mark(data, place.id)
	services.Saves.dirty(player)
	services.Experience.award(player, "discovery")
	pushMap(player, data)
	for _, fn in discoveredListeners do
		task.spawn(fn, player, place.id)
	end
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
	local position = root.Position
	for _, place in FoundPlaces.unfoundAt(save[SECTION], position.X, position.Z) do
		discover(player, save[SECTION], place)
	end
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

function Discovery.hasFound(player: Player, placeId: string): boolean?
	local save = services.Saves.get(player)
	return if save then FoundPlaces.has(save[SECTION], placeId) else nil
end

function Discovery.onDiscovered(fn: (Player, string) -> ())
	table.insert(discoveredListeners, fn)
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
