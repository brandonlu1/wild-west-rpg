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
-- tag: the station's CollectionService tag, also its screen's id; bench: a trade bench (Work and Skills tabs)
export type Info = { station: string, tag: string, bench: boolean }

local Professions = {}

Professions.LIST = { "mining", "gunsmithing", "leatherworking", "apothecary" } :: { Id }
Professions.INFO = {
	mining = { station = "claim board", tag = "ClaimBoard", bench = false },
	gunsmithing = { station = "gunsmith's bench", tag = "GunsmithBench", bench = true },
	leatherworking = { station = "tailor's table", tag = "TailorTable", bench = true },
	apothecary = { station = "doctor's counter", tag = "DoctorCounter", bench = true },
} :: { [Id]: Info }
for _, id in Professions.LIST do
	assert(Professions.INFO[id], `Professions: {id} has no INFO row`)
end

Professions.CAP = 20
Professions.XP_STEP = 100 -- XP from level n to n + 1 is XP_STEP x n: about 10 hours of steady mining to 20
Professions.STATION_REACH = 12 -- studs from a station to the player's root
Professions.WORK_LINGER = 6 -- seconds "working" lasts after the last swing or leaving the station

return Professions
