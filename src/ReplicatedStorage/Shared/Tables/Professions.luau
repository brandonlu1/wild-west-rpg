--!strict
--[[
	Professions: Mining and the trades, each with a level of its own, earned
	only by doing it (pages "Skill Trees V1" and "Trade Screens Mock", agreed
	with the user). Each feeds its own skill tree's points
	(Tables/SkillTrees), spent only at its station. The rules are
	Shared/Progression/ProfessionLevels.

	A station is any part or model in Workspace tagged with the trade's
	`tag`; standing within STATION_REACH of one is "at the station".
]]

export type Id = "mining" | "gunsmithing" | "leatherworking" | "apothecary"
export type Info = { name: string, station: string, tag: string }

local Professions = {}

Professions.LIST = { "mining", "gunsmithing", "leatherworking", "apothecary" } :: { Id }
Professions.INFO = {
	mining = { name = "Mining", station = "claim board", tag = "ClaimBoard" },
	gunsmithing = { name = "Gunsmithing", station = "gunsmith's bench", tag = "GunsmithBench" },
	leatherworking = { name = "Leatherworking", station = "tailor's table", tag = "TailorTable" },
	apothecary = { name = "Apothecary", station = "doctor's counter", tag = "DoctorCounter" },
} :: { [Id]: Info }

Professions.CAP = 20
Professions.XP_STEP = 100 -- XP from level n to n + 1 is XP_STEP x n: about 10 hours of steady mining to 20
Professions.STATION_REACH = 12 -- studs from a station to the player's root
Professions.WORK_LINGER = 6 -- seconds "working" lasts after the last swing or leaving the station

-- Older saves had one "crafting" trade before it split into the three; its progress carries to its heir.
Professions.RENAMED = { crafting = "gunsmithing" } :: { [string]: Id }

return Professions
