--!strict
--[[
	Discovery (server)
	Remembers which places each player has found (Tables/Places) and pays
	discovery XP, 5 kills' worth (design p4), the first time they reach one.

	Architecture: progression (server side).
	Flow: player positions (polled) -> Discovery -> Saves, Experience; Map, Metrics

	Every CHECK_SECONDS the server reads each loaded player's root position
	and asks for the unfound places there: a dozen cheap shape tests, with
	no work on devices and nothing sent until a place is found.
	A first visit marks the place and pays Experience.award(player,
	"discovery") in the same save, so a place never pays twice. It also
	shows the "Discovered" title card and sends the custom event PlaceFound
	with the place's id.

	The save section "discovery" is { found = { [placeId] = true } }
	(Shared/Progression/FoundPlaces).

	For other services:
	  Discovery.found(player)        their discoveries, or nil until loaded
	  Discovery.onFound(fn(player))  after they find a new place

	To build:
	  [ ] Read positions from the position service (T17) once it exists, and skip
	      moves it flags as impossible: a teleporting exploiter can collect every
	      place once (bounded: each place pays one time)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FoundPlaces = require(ReplicatedStorage.Shared.Progression.FoundPlaces)
local Words = require(ReplicatedStorage.Shared.Notices.Words)

local Discovery = {}

Discovery.Needs = { "Saves", "Experience", "Metrics", "UiBridge" }

local SECTION = "discovery"
-- A train (the fastest thing, 60 studs/s) crosses the smallest place in about 5 s.
local CHECK_SECONDS = 1
local FOUND_EVENT = "PlaceFound" -- one name for every place: Roblox allows 100

local services
local foundListeners: { (Player) -> () } = {}

function Discovery.found(player: Player): FoundPlaces.Data?
	local save = services.Saves.get(player)
	return if save then save[SECTION] else nil
end

function Discovery.onFound(listener: (Player) -> ())
	table.insert(foundListeners, listener)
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
		services.Metrics.custom(player, FOUND_EVENT, 1, place.id)
		services.UiBridge.moment(player, Words.discovered(place.name))
	end
	services.Saves.dirty(player)
	for _, listener in foundListeners do
		listener(player)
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

function Discovery.init(registry)
	services = registry
	services.Saves.section(SECTION, FoundPlaces.fresh)
	services.Saves.onLoaded(onLoaded)
end

function Discovery.start()
	task.spawn(function()
		while true do
			task.wait(CHECK_SECONDS)
			checkEveryone()
		end
	end)
end

return Discovery
