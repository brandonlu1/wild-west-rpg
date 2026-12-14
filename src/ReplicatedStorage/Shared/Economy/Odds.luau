--!strict
--[[
	Economy.Odds: chances as players see them, by Roblox's paid random item
	rules (create.roblox.com/docs/production/monetization/paid-random-items).
	A long decimal may be rounded, but to four or more places below its first
	non-zero digit, so a chance above 0 never shows as 0%. A screen whose
	shown chances are rounded carries ROUNDED.

	  Odds.percent(value)  -> "55%", "9.1667%", "0.66667%"  (value: a percent, 0 to 100)
	  Odds.ROUNDED         Roblox's line for rounded chances
]]

local Odds = {}

-- The first non-zero digit and the four places below it.
local SIGNIFICANT_DIGITS = 5

Odds.ROUNDED = "Probabilities are rounded; total of displayed individual probabilities may not equal 100%."

function Odds.percent(value: number): string
	assert(type(value) == "number" and value >= 0 and value <= 100, `Odds.percent: {tostring(value)} is not a percent`)
	if value == 0 then
		return "0%"
	end
	-- %e rounds before it picks the exponent, so 9.99999 counts as 10.000.
	local exponent = assert(tonumber(string.match(string.format(`%.{SIGNIFICANT_DIGITS - 1}e`, value), "e([-+]%d+)$")))
	local places = math.max(0, SIGNIFICANT_DIGITS - 1 - exponent)
	local digits = string.format(`%.{places}f`, value)
	if places > 0 then
		digits = string.gsub(string.gsub(digits, "0+$", ""), "%.$", "")
	end
	return `{digits}%`
end

return Odds
