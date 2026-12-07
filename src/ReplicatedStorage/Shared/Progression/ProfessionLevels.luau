--!strict
--[[
	ProfessionLevels: a profession's level from its XP (Tables/Professions),
	as plain functions shared by Server Professions and the tests. Progress
	is { level, xp }: xp counts up into the current level.

	  ProfessionLevels.fresh()                 level 1, no XP
	  ProfessionLevels.toNext(level)           XP from this level to the next
	  ProfessionLevels.add(progress, amount)   new progress, levels gained
	  ProfessionLevels.repair(raw)             valid progress from whatever a save holds
	  ProfessionLevels.repairAll(raw)          every profession's progress from a saved section, and what was fixed
	  ProfessionLevels.withinReach(from, points, reach)   whether any point is within reach
]]

local Professions = require(script.Parent.Parent.Tables.Professions)
local Whole = require(script.Parent.Parent.Util.Whole)

export type Progress = { level: number, xp: number }

local ProfessionLevels = {}

function ProfessionLevels.fresh(): Progress
	return { level = 1, xp = 0 }
end

function ProfessionLevels.toNext(level: number): number
	return Professions.XP_STEP * level
end

function ProfessionLevels.add(progress: Progress, amount: number): (Progress, number)
	assert(amount >= 0 and amount % 1 == 0, `ProfessionLevels.add: {amount} isn't a whole number of XP`)
	local level, xp = progress.level, progress.xp + amount
	while level < Professions.CAP and xp >= ProfessionLevels.toNext(level) do
		xp -= ProfessionLevels.toNext(level)
		level += 1
	end
	if level >= Professions.CAP then
		xp = 0 -- nothing past the cap
	end
	return { level = level, xp = xp }, level - progress.level
end

-- Clamps a saved progress and rolls XP past the bar (a retuned curve) into levels.
function ProfessionLevels.repair(raw: any): Progress
	if type(raw) ~= "table" then
		return ProfessionLevels.fresh()
	end
	local progress = { level = Whole.of(raw.level, 1, Professions.CAP), xp = Whole.of(raw.xp, 0, Whole.MAX) }
	return (ProfessionLevels.add(progress, 0))
end

-- The whole saved section: one progress per profession; a renamed one
-- (Professions.RENAMED) hands its progress to its heir unless the heir has
-- its own; anything else unknown is dropped and reported.
function ProfessionLevels.repairAll(raw: any): ({ [string]: Progress }, { string })
	local section = if type(raw) == "table" then raw else {}
	local all, fixes = {}, {}
	for _, id in Professions.LIST do
		all[id] = ProfessionLevels.repair(section[id])
	end
	for old, heir in Professions.RENAMED do
		if section[old] ~= nil then
			if section[heir] == nil then
				all[heir] = ProfessionLevels.repair(section[old])
				table.insert(fixes, `{old} progress moved to {heir}`)
			else
				table.insert(fixes, `{old} progress dropped: {heir} has its own`)
			end
		end
	end
	for id in section do
		if all[id] == nil and Professions.RENAMED[id] == nil then
			table.insert(fixes, `unknown profession {tostring(id)} dropped`)
		end
	end
	return all, fixes
end

function ProfessionLevels.withinReach(from: Vector3, points: { Vector3 }, reach: number): boolean
	for _, point in points do
		if (point - from).Magnitude <= reach then
			return true
		end
	end
	return false
end

return ProfessionLevels
