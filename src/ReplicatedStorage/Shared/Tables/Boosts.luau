--!strict
--[[
	Boosts: XP boosts on top of the live XpScale (design p6). Bonuses add up:
	the XP Tonic with the 2x XP pass makes triple, and a round adds a quarter.
	They raise character XP (levels and Renown), not trade XP. The rules are
	Shared/Progression/Boosts, the service Server/Services/Progression/XpBoosts.

	  TONIC   double XP for an hour of play (it only runs down while you're in the
	          game); more tonics add hours, up to `mostSeconds` banked
	  PASS    the 2x XP game pass, while owned
	  ROUND   Round on the House: everyone in the saloon, for `seconds` of real time;
	          another round starts the time again rather than stacking
	  SALOONS buildings in Tables.TownGrid that count as a saloon
]]

return table.freeze({
	TONIC = table.freeze({ bonus = 1, seconds = 3600, mostSeconds = 10 * 3600 }),
	PASS = table.freeze({ bonus = 1 }),
	ROUND = table.freeze({ bonus = 0.25, seconds = 15 * 60 }),
	SALOONS = table.freeze({ "Saloon" }),
})
