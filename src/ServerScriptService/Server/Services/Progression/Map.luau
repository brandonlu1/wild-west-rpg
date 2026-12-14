--!strict
--[[
	Map (server)
	The Map tab and the waypoint it pins on the HUD compass (design p4, p9).

	Architecture: progression (server side).
	Flow: UiIntents -> UiBridge -> Map -> Saves, UiBridge (Map tab, Compass)

	A player pins one place they have found (Discovery); it stays, through
	rejoins too, until they clear it or get there. Every CHECK_SECONDS the
	server checks those with a pin against their place's area (the same one a
	discovery uses); nothing runs on devices for this.

	The save section "waypoint" is { place = id? } (Shared/Progression/Waypoint,
	which holds the rules).

	Answers Map.Open, Map.Waypoint { place } and Map.ClearWaypoint.

	To build:
	  [ ] Read positions from the position service (T17) once it exists, as
	      Discovery will, instead of polling here
	  [ ] The tab's region and live events (F19, F20); the page leaves them out
	      until then
	  [ ] Fast travel (Map.FastTravel)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FoundPlaces = require(ReplicatedStorage.Shared.Progression.FoundPlaces)
local Waypoint = require(ReplicatedStorage.Shared.Progression.Waypoint)

local Map = {}

Map.Needs = { "Saves", "UiBridge", "Discovery" }

local SECTION = "waypoint"
-- The same pace as discovery: a train crosses the smallest place in about 5 s.
local CHECK_SECONDS = 1

local services

-- The tab's rows and the pinned place's id (none when nothing is pinned).
local function pushMap(player: Player)
	local save = services.Saves.get(player)
	local found = services.Discovery.found(player)
	if save == nil or found == nil then
		return
	end
	local place = Waypoint.target(save[SECTION], found)
	services.UiBridge.set(player, "Map", {
		places = FoundPlaces.mapRows(found),
		waypoint = if place then place.id else nil,
	})
end

local function pushCompass(player: Player)
	local save = services.Saves.get(player)
	local found = services.Discovery.found(player)
	if save and found then
		services.UiBridge.set(player, "Compass", Waypoint.compass(save[SECTION], found))
	end
end

-- After the pin changes: both places that show it.
local function pushPin(player: Player)
	pushMap(player)
	pushCompass(player)
end

-- Clears the pin of a player who is standing in its place.
local function checkArrival(player: Player, save: any): boolean
	local found = services.Discovery.found(player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if found == nil or root == nil or not root:IsA("BasePart") then
		return false
	end
	local position = root.Position
	if not Waypoint.arrive(save[SECTION], found, position.X, position.Z) then
		return false
	end
	services.Saves.dirty(player)
	return true
end

local function check(player: Player)
	local save = services.Saves.get(player)
	if save == nil or save[SECTION].place == nil or not services.Saves.canWrite(player) then
		return
	end
	if checkArrival(player, save) then
		pushPin(player)
	end
end

local function checkEveryone()
	for _, player in Players:GetPlayers() do
		local ok, err = pcall(check, player)
		if not ok then
			warn(`[Map] checking {player.UserId} failed: {err}`)
		end
	end
end

local function onLoaded(player: Player, save: any)
	local data, fixes = Waypoint.repair(save[SECTION])
	save[SECTION] = data
	if #fixes > 0 then
		warn(`[Map] repaired {player.UserId}'s waypoint: {table.concat(fixes, "; ")}`)
		services.Saves.dirty(player)
	end
	if save[SECTION].place then
		pushCompass(player) -- a saved pin is back on the compass as they rejoin
	end
end

-- A Map button: the handler runs only for a loaded save that can still change.
local function onButton(intent: string, handler: (Player, any, { [string]: any }) -> (boolean?, string?))
	services.UiBridge.on(intent, function(player, payload)
		local save = services.Saves.get(player)
		if save == nil or not services.Saves.canWrite(player) then
			return false, "not loaded"
		end
		return handler(player, save, payload)
	end)
end

function Map.init(registry)
	services = registry
	services.Saves.section(SECTION, Waypoint.fresh)
	services.Saves.onLoaded(onLoaded)
	services.Discovery.onFound(pushMap)
end

function Map.start()
	onButton("Map.Open", function(player)
		pushMap(player)
		return true
	end)

	onButton("Map.Waypoint", function(player, save, payload)
		local found = services.Discovery.found(player)
		if found == nil or not Waypoint.set(save[SECTION], found, payload.place) then
			return false, "bad request"
		end
		services.Saves.dirty(player)
		checkArrival(player, save) -- picking the place you're in is arriving
		pushPin(player)
		return true
	end)

	onButton("Map.ClearWaypoint", function(player, save)
		if Waypoint.clear(save[SECTION]) then
			services.Saves.dirty(player)
			pushPin(player)
		end
		return true
	end)

	task.spawn(function()
		while true do
			task.wait(CHECK_SECONDS)
			checkEveryone()
		end
	end)
end

return Map
