--!strict
--[[
	Whole: the clamp every save repair uses on a number it reads back.

	  Whole.of(value, low, high)  a whole number in [low, high]; anything else
	                              (a wrong type, NaN) is low
	  Whole.MAX                   the largest whole number a save's doubles hold exactly
]]

local Whole = {}

Whole.MAX = 2 ^ 53

function Whole.of(value: any, low: number, high: number): number
	if type(value) ~= "number" or value ~= value then
		return low
	end
	return math.clamp(math.floor(value), low, high)
end

return Whole
