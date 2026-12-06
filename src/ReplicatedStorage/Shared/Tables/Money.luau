--!strict
--[[
	Money: the numbers behind Dollars, the everyday money (design p6: "earned
	everywhere and spent on guns, upgrades, horses and respecs"). Prices at
	the counters live in Tables.Vendors; the rules in Shared.Economy.

	The design names no dollar amounts, so these are first guesses to tune
	in playtests (2026-12-06). A creature pays like its XP does (p4): the
	same worth per rank, scaled by its level.

	  STARTING_DOLLARS  a new player's purse: enough for a gold pan
	  MOST_DOLLARS      the most a purse holds (a sanity bound, never reached in play)
	  KILL_BASE         dollars a level-0 creature would pay
	  KILL_PER_LEVEL    dollars more for each level of the creature
	  RANK_WORTH        kills' worth by rank, as p4's XP table (elite 4, boss 40)
]]

local Money = {
	STARTING_DOLLARS = 50,
	MOST_DOLLARS = 1_000_000_000,
	KILL_BASE = 2,
	KILL_PER_LEVEL = 0.5,
	RANK_WORTH = {
		mob = 1,
		elite = 4,
		boss = 40,
	} :: { [string]: number },
}

return Money
