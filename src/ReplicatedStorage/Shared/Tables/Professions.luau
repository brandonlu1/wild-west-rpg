--!strict
--[[
	Professions: activities with a level of their own, earned only by doing
	them (page "Skill Trees V1"). Each feeds its own skill tree's points
	(Tables/SkillTrees). The rules are Shared/Progression/ProfessionLevels.
]]

export type Id = "mining" | "crafting"

local Professions = {}

Professions.LIST = { "mining", "crafting" } :: { Id }
Professions.CAP = 20
Professions.XP_STEP = 100 -- XP from level n to n + 1 is XP_STEP x n: about 10 hours of steady mining to 20

return Professions
