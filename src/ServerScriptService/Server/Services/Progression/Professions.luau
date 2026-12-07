--!strict
--[[
	Professions (server)
	Mining and Crafting levels, earned only by doing them (Tables/Professions,
	rules in Shared/Progression/ProfessionLevels). Each level from 2 is a point
	in that profession's skill tree (Server Skills).

	Architecture: progression (server side).
	Flow: Mining (and later Crafting) -> Professions -> Saves; Professions -> Skills

	The save section "professions" is { mining = { level, xp }, crafting = { level, xp } }.

	  Professions.award(player, id, amount)   -> levels gained, or nil, "not loaded"
	  Professions.level(player, id)           -> the level, or nil until the save is in
	  Professions.onLevelChanged(fn(player, id, level))

	To build:
	  [ ] Crafting XP once crafting exists; a level-up toast once the UI is back
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ProfessionLevels = require(ReplicatedStorage.Shared.Progression.ProfessionLevels)
local ProfessionsTable = require(ReplicatedStorage.Shared.Tables.Professions)

local Professions = {}

Professions.Needs = { "Saves" }

local SECTION = "professions"

local services
local levelListeners: { (Player, string, number) -> () } = {}

local function fresh()
	local all = {}
	for _, id in ProfessionsTable.LIST do
		all[id] = ProfessionLevels.fresh()
	end
	return all
end

local function known(id: string)
	assert(table.find(ProfessionsTable.LIST, id :: any), `Professions: no profession '{tostring(id)}'`)
end

function Professions.award(player: Player, id: string, amount: number): (number?, string?)
	known(id)
	local save = services.Saves.get(player)
	if save == nil then
		return nil, "not loaded"
	end
	local progress, gained = ProfessionLevels.add(save[SECTION][id], amount)
	save[SECTION][id] = progress
	services.Saves.dirty(player)
	if gained > 0 then
		for _, fn in levelListeners do
			task.spawn(fn, player, id, progress.level)
		end
	end
	return gained
end

function Professions.level(player: Player, id: string): number?
	known(id)
	local save = services.Saves.get(player)
	return save and save[SECTION][id].level
end

function Professions.onLevelChanged(fn: (Player, string, number) -> ())
	table.insert(levelListeners, fn)
end

function Professions.init(registry)
	services = registry
	services.Saves.section(SECTION, fresh)
	services.Saves.onLoaded(function(_player, save)
		local raw = if type(save[SECTION]) == "table" then save[SECTION] else {}
		local repaired = {}
		for _, id in ProfessionsTable.LIST do
			repaired[id] = ProfessionLevels.repair(raw[id])
		end
		save[SECTION] = repaired
	end)
end

function Professions.start() end

return Professions
