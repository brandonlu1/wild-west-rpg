--!strict
--[[
	Format: how the game prints numbers, in one place so the HUD and the menu
	pages agree.

	  Format.commas(12500)      "12,500"
	  Format.metres(studs)      a distance: "42 m", "1,240 m"
	  Format.METRES_PER_STUD
]]

local Format = {}

Format.METRES_PER_STUD = 0.28 -- Roblox's own conversion
local FINE_METRES = 100 -- distances under this show to the metre, longer ones to ten

function Format.commas(n: number): string
	if n < 0 then
		return "-" .. Format.commas(-n)
	end
	local digits = tostring(math.floor(n))
	local out = ""
	for i = #digits, 1, -3 do
		local chunk = string.sub(digits, math.max(1, i - 2), i)
		out = if out == "" then chunk else chunk .. "," .. out
	end
	return out
end

function Format.metres(studs: number): string
	local metres = studs * Format.METRES_PER_STUD
	local rounded = if metres < FINE_METRES then math.floor(metres + 0.5) else math.floor(metres / 10 + 0.5) * 10
	return `{Format.commas(rounded)} m`
end

return table.freeze(Format)
