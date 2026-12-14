--!strict
--[[
	Economy.Odds: chances as players see them, by Roblox's paid random item
	rules (create.roblox.com/docs/production/monetization/paid-random-items).
	A long decimal may be rounded, but to four or more places below its first
	non-zero digit, so a chance above 0 never shows as 0%. A screen whose
	shown chances are rounded carries ROUNDED.

	  Odds.percent(value)  -> "55%", "9.1667%", "0.66667%"  (value: a percent, 0 to 100)
	  Odds.list(chances)   -> "Epic 98%, Legendary 2%": each { outcome, percent } above 0
	  Odds.ROUNDED         Roblox's line for rounded chances
]]

local Odds = {}

-- The first non-zero digit and the four places below it.
local SIGNIFICANT_DIGITS = 5
local EXPONENT_FORMAT = `%.{SIGNIFICANT_DIGITS - 1}e`

Odds.ROUNDED = "Probabilities are rounded; total of displayed individual probabilities may not equal 100%."

function Odds.percent(value: number): string
	if not (type(value) == "number" and value >= 0 and value <= 100) then
		error(`Odds.percent: {tostring(value)} is not a percent`, 2)
	end
	if value == 0 then
		return "0%"
	end
	-- %e rounds before it picks the exponent, so 9.99999 counts as 10.000.
	local exponent = assert(tonumber(string.match(string.format(EXPONENT_FORMAT, value), "e([-+]%d+)$")))
	local places = math.max(0, SIGNIFICANT_DIGITS - 1 - exponent)
	local digits = string.format(`%.{places}f`, value)
	if places > 0 then
		digits = string.gsub(digits, "%.?0+$", "")
	end
	return `{digits}%`
end

function Odds.list(chances: { { outcome: string, percent: number } }): string
	local parts = {}
	for _, chance in chances do
		if chance.percent > 0 then
			table.insert(parts, `{chance.outcome} {Odds.percent(chance.percent)}`)
		end
	end
	return table.concat(parts, ", ")
end

return Odds
