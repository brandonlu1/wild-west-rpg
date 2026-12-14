--!strict
--[[
	Gifts (server)
	Gift a Pass (design p6): any pass, bought for a friend in the same server.
	The money side (the gift product's receipt, the unsent gift, the pass landing
	on the friend) is Purchases'; this decides who may be given what.

	Architecture: economy and monetization.
	Flow: UiBridge (Store.GiftPass, GiftPass.Send) -> Gifts -> Purchases, UiBridge

	Store.GiftPass { pass } opens the list of friends here. GiftPass.Send
	{ friend, pass } checks friendship, that the friend hasn't paid for the pass
	and the regional price rule (Economy.Gifting), then sends a gift already
	bought, or shows the gift product's prompt and sends when its receipt lands.
	A check Roblox can't answer refuses. A gift that can't be sent stays with
	its buyer, who is told (and told again each time they join). One already
	committed to a friend whose save couldn't be written arrives later.
	Errors: Purchases.prompt's and .sendGift's, "unknown", "not offered",
	"no friends here", "not here", "not friends", "they already have it",
	"their regional price is higher", "couldn't check, try again", "busy"
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Gifting = require(ReplicatedStorage.Shared.Economy.Gifting)
local PurchasesTable = require(ReplicatedStorage.Shared.Tables.Purchases)

local Gifts = {}

Gifts.Needs = { "UiBridge", "Purchases" }

local CHOICE_SECONDS = 600 -- how long a picked friend still gets the gift when its receipt lands
local CANT_CHECK = "couldn't check, try again"
local ON_ITS_WAY = "it's on its way to them"

type Choice = { friend: Player, until_: number }

local services -- every other service, by name (set in init)
local choices: { [Player]: { [string]: Choice } } = {} -- buyer -> pass -> friend picked for a prompt
local working: { [Player]: boolean } = {} -- a gift of theirs is being checked

local function passOf(key: any): PurchasesTable.Pass?
	return if type(key) == "string" then PurchasesTable.passes[key] else nil
end

-- One gift check at a time per buyer: each one waits on Roblox.
local function exclusively(buyer: Player, run: () -> (boolean, string?)): (boolean, string?)
	if working[buyer] then
		return false, "busy"
	end
	working[buyer] = true
	local ran, ok, err = pcall(run)
	working[buyer] = nil
	if not ran then
		error(ok, 0)
	end
	return ok, err
end

local function isFriend(buyer: Player, other: Player): boolean?
	local ok, friends = pcall(function()
		return buyer:IsFriendsWithAsync(other.UserId)
	end)
	if not ok then
		warn(`[Gifts] couldn't check whether {buyer.UserId} and {other.UserId} are friends: {friends}`)
		return nil
	end
	return friends == true
end

local function friendsHere(buyer: Player): { { friend: string, name: string } }
	local rows: { { friend: string, name: string } } = {}
	for _, other in Players:GetPlayers() do
		if other ~= buyer and isFriend(buyer, other) then
			table.insert(rows, { friend = tostring(other.UserId), name = other.DisplayName })
		end
	end
	table.sort(rows, function(a, b)
		return a.name < b.name
	end)
	return rows
end

-- Why this friend can't be given this pass, or nil. Yields.
local function refusal(buyer: Player, friend: Player, pass: string): string?
	-- Already paid for and theirs: offering it again would charge twice.
	if services.Purchases.giftPending(buyer, friend.UserId, pass) then
		return ON_ITS_WAY
	end
	local friends = isFriend(buyer, friend)
	if friends == nil then
		return CANT_CHECK
	elseif not friends then
		return "not friends"
	end
	local levels = services.Purchases.priceLevels({ buyer.UserId, friend.UserId })
	if levels == nil or levels[buyer.UserId] == nil or levels[friend.UserId] == nil then
		return CANT_CHECK
	end
	local _, paidAt = services.Purchases.giftCredit(buyer, pass)
	if not Gifting.priceAllows(levels[buyer.UserId], paidAt, levels[friend.UserId]) then
		return "their regional price is higher"
	end
	-- Last, so there's the least time for them to buy it between this and the send.
	local paid = services.Purchases.paid(friend, pass)
	if paid == nil then
		return CANT_CHECK
	elseif paid then
		return "they already have it"
	end
	return nil
end

-- Tells both that a gift has arrived; its friend may have gone by then.
local function announce(buyer: Player, friend: Player?, pass: string)
	local name = PurchasesTable.passes[pass].name
	if friend then
		services.UiBridge.toast(friend, `{buyer.DisplayName} gave you {name}!`, "good")
		services.UiBridge.toast(buyer, `{name} sent to {friend.DisplayName}`, "good")
	else
		services.UiBridge.toast(buyer, `Your {name} gift arrived`, "good")
	end
end

local function send(buyer: Player, friend: Player, pass: string): (boolean, string?)
	local ok, err = services.Purchases.sendGift(buyer, friend, pass)
	if ok then
		announce(buyer, friend, pass)
	end
	return ok, err
end

local function onSend(buyer: Player, payload: any): (boolean, string?)
	local pass = payload.pass
	local entry = passOf(pass)
	if entry == nil then
		return false, "unknown"
	end
	local friend = Players:GetPlayerByUserId(tonumber(payload.friend) or 0)
	if friend == nil or friend == buyer then
		return false, "not here"
	end
	return exclusively(buyer, function()
		local problem = refusal(buyer, friend, pass)
		if problem then
			return false, problem
		end
		if buyer.Parent == nil then
			return false, "not here" -- left while Roblox answered
		end
		if services.Purchases.giftCredit(buyer, pass) > 0 then
			return send(buyer, friend, pass)
		end
		local shown, err = services.Purchases.prompt(buyer, "product", PurchasesTable.giftProduct(pass))
		if shown then
			-- Only for a prompt that opened: a refused pick mustn't redirect one already being paid.
			local picked = choices[buyer] or {}
			choices[buyer] = picked
			picked[pass] = { friend = friend, until_ = os.clock() + CHOICE_SECONDS }
		end
		return shown, err
	end)
end

local function onOpen(buyer: Player, payload: any): (boolean, string?)
	local pass = payload.pass
	local entry = passOf(pass)
	if entry == nil then
		return false, "unknown"
	end
	if entry.giftId <= 0 and services.Purchases.giftCredit(buyer, pass) == 0 then
		return false, "not offered"
	end
	return exclusively(buyer, function()
		local friends = friendsHere(buyer)
		if buyer.Parent == nil then
			return false, "not here" -- left while Roblox answered
		end
		if #friends == 0 then
			return false, "no friends here"
		end
		services.UiBridge.open(buyer, "GiftPass", { pass = pass, passName = entry.name, friends = friends })
		return true, nil
	end)
end

-- A gift product's receipt has landed, or the buyer joined with a gift unsent.
local function onGiftWaiting(buyer: Player, pass: string)
	local choice = choices[buyer] and choices[buyer][pass]
	if choice then
		choices[buyer][pass] = nil
		local friend = choice.friend
		if friend.Parent and os.clock() <= choice.until_ and services.Purchases.giftCredit(buyer, pass) > 0 then
			-- No check lock: a list they've opened meanwhile mustn't hold this back, and sendGift can't send twice.
			local why = refusal(buyer, friend, pass)
			local sent = false
			if why == nil then
				sent, why = send(buyer, friend, pass)
			end
			if sent then
				return
			end
			warn(`[Gifts] {buyer.UserId}'s {pass} gift waits: {why}`)
			if services.Purchases.giftPending(buyer, friend.UserId, pass) then
				services.UiBridge.toast(buyer, `{PurchasesTable.passes[pass].name} is on its way to {friend.DisplayName}`, "good")
				return
			end
		end
	end
	if services.Purchases.giftCredit(buyer, pass) > 0 then
		local name = PurchasesTable.passes[pass].name
		services.UiBridge.toast(buyer, `Your {name} gift is waiting: use Gift in the Store`, "good")
	end
end

-- Lifecycle ------------------------------------------------------------------------

function Gifts.init(registry)
	services = registry
end

function Gifts.start()
	services.UiBridge.on("Store.GiftPass", onOpen)
	services.UiBridge.on("GiftPass.Send", onSend)
	services.UiBridge.on("GiftPass.No", function()
		return true, nil -- closing the list changes nothing
	end)
	services.Purchases.onGiftWaiting(onGiftWaiting)
	services.Purchases.onGiftDelivered(function(buyer, friendId, pass)
		announce(buyer, Players:GetPlayerByUserId(friendId), pass)
	end)
	Players.PlayerRemoving:Connect(function(player)
		choices[player] = nil
		working[player] = nil
	end)
end

return Gifts
