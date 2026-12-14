--!strict
--[[
	FoundPlaces: the places a player has discovered (Tables/Places), as a save
	section. Pure rules for Server Progression/Discovery.

	  FoundPlaces.fresh()                    a section with nothing found
	  FoundPlaces.repair(raw) -> (data, fixes)
	                                         a usable section from whatever was
	                                         saved, and what was dropped
	  FoundPlaces.unfoundAt(data, x, z) -> { Place }
	                                         places holding (x, z) not found yet
	  FoundPlaces.mark(data, id) -> boolean  true the first time only
	  FoundPlaces.has(data, id) -> boolean
	  FoundPlaces.mapRows(data) -> { MapRow }
	                                         the found places in map order, as the
	                                         Map tab's `places` rows
]]

local Places = require(script.Parent.Parent.Tables.Places)

export type Data = { found: { [string]: boolean } }
export type MapRow = { place: string, name: string, kind: string, found: boolean }

local FoundPlaces = {}

function FoundPlaces.fresh(): Data
	return { found = {} }
end

-- Ids this server doesn't list are kept: a place added by a newer server (or
-- renamed) must stay found through a rollback, or it would pay XP again.
function FoundPlaces.repair(raw: any): (Data, { string })
	if raw == nil then
		return FoundPlaces.fresh(), {}
	end
	if type(raw) ~= "table" or type(raw.found) ~= "table" then
		return FoundPlaces.fresh(), { "not a table: started over" }
	end
	local found, fixes = {}, {}
	for id, value in raw.found do
		if type(id) == "string" and value == true then
			found[id] = true
		else
			table.insert(fixes, `{tostring(id)}: dropped`)
		end
	end
	return { found = found }, fixes
end

function FoundPlaces.unfoundAt(data: Data, x: number, z: number): { Places.Place }
	local fresh = {}
	for _, place in Places.near(x, z) do
		if not data.found[place.id] and place.contains(x, z) then
			table.insert(fresh, place)
		end
	end
	return fresh
end

function FoundPlaces.mark(data: Data, id: string): boolean
	assert(Places.byId[id], `FoundPlaces.mark: no place '{id}' in Tables/Places`)
	if data.found[id] then
		return false
	end
	data.found[id] = true
	return true
end

function FoundPlaces.has(data: Data, id: string): boolean
	assert(Places.byId[id], `FoundPlaces.has: no place '{id}' in Tables/Places`)
	return data.found[id] == true
end

function FoundPlaces.mapRows(data: Data): { MapRow }
	local rows = {}
	for _, place in Places.list do
		if data.found[place.id] then
			table.insert(rows, { place = place.id, name = place.name, kind = place.kind, found = true })
		end
	end
	return rows
end

return FoundPlaces
