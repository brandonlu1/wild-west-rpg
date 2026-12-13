--!strict
--[[
	Economy.Gifting: the price rule for Gift a Pass (design p6), as plain
	functions. Roblox prices by region (GetUsersPriceLevelsAsync: 1 to 1000,
	1000 = full price), so a gift only goes to someone who would pay no more
	than its buyer did. Anything that can't be read refuses.

	  Gifting.priceLevels(answer)  -> userId -> level, from Roblox's answer
	  Gifting.priceAllows(buyerNow?, buyerPaid?, friend?) -> boolean
	    buyerPaid is the buyer's level when they bought the gift (nil unknown);
	    the lower of the two counts
]]

local Gifting = {}

function Gifting.priceLevels(answer: any): { [number]: number }
	local levels = {}
	for _, row in if type(answer) == "table" then answer else {} do
		local userId = type(row) == "table" and tonumber(row.UserId)
		local level = type(row) == "table" and tonumber(row.PriceLevel)
		if userId and level then
			levels[userId] = level
		end
	end
	return levels
end

function Gifting.priceAllows(buyerNow: number?, buyerPaid: number?, friend: number?): boolean
	if buyerNow == nil or friend == nil then
		return false
	end
	return math.min(buyerNow, buyerPaid or buyerNow) >= friend
end

return Gifting
