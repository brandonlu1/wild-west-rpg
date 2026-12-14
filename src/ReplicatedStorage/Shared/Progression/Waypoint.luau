--!strict
--[[
	Waypoint: the one place a player has pinned, as a save section. Pure rules
	for Server Progression/Map.

	  Waypoint.fresh()                        nothing pinned
	  Waypoint.repair(raw) -> (data, fixes)   a usable section from whatever was saved
	  Waypoint.target(data, found) -> Place?  the pinned place, if it can be shown
	  Waypoint.set(data, found, id) -> boolean  false unless `id` is a found place
	  Waypoint.clear(data) -> boolean         true if something was pinned
	  Waypoint.arrive(data, found, x, z) -> boolean
	                                          clears the pin when (x, z) is in its place
	  Waypoint.compass(data, found) -> Pin    the Compass hud bit; {} hides the pin
	  Waypoint.mapData(data, found) -> MapData  the Map tab's data

	`found` is the player's discoveries (FoundPlaces.Data): only those places
	can be pinned.
]]

local FoundPlaces = require(script.Parent.FoundPlaces)
local Places = require(script.Parent.Parent.Tables.Places)

export type Data = { place: string? }
export type Pin = { objective: string?, x: number?, z: number? }
export type MapData = { places: { FoundPlaces.MapRow }, waypoint: string }

local NO_WAYPOINT = "-" -- what the Map tab's placeholder shows for an empty value

local Waypoint = {}

function Waypoint.fresh(): Data
	return {}
end

-- An id this server doesn't list is kept (a newer server's place): it just
-- isn't shown until the player is back on one that knows it.
function Waypoint.repair(raw: any): (Data, { string })
	if raw == nil then
		return Waypoint.fresh(), {}
	end
	if type(raw) ~= "table" or (raw.place ~= nil and type(raw.place) ~= "string") then
		return Waypoint.fresh(), { "not a waypoint: cleared" }
	end
	return { place = raw.place }, {}
end

function Waypoint.target(data: Data, found: FoundPlaces.Data): Places.Place?
	local id = data.place
	if id == nil or not found.found[id] then
		return nil
	end
	return Places.byId[id]
end

function Waypoint.set(data: Data, found: FoundPlaces.Data, id: string): boolean
	if not found.found[id] or Places.byId[id] == nil then
		return false
	end
	data.place = id
	return true
end

function Waypoint.clear(data: Data): boolean
	local had = data.place ~= nil
	data.place = nil
	return had
end

function Waypoint.arrive(data: Data, found: FoundPlaces.Data, x: number, z: number): boolean
	local place = Waypoint.target(data, found)
	if place == nil or not place.contains(x, z) then
		return false
	end
	data.place = nil
	return true
end

function Waypoint.compass(data: Data, found: FoundPlaces.Data): Pin
	local place = Waypoint.target(data, found)
	if place == nil then
		return {}
	end
	return { objective = place.name, x = place.x, z = place.z }
end

function Waypoint.mapData(data: Data, found: FoundPlaces.Data): MapData
	local place = Waypoint.target(data, found)
	return { places = FoundPlaces.mapRows(found), waypoint = if place then place.name else NO_WAYPOINT }
end

return Waypoint
