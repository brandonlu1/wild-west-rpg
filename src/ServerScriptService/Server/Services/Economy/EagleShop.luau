--!strict
--[[
	EagleShop (server)
	Everything sold for Eagles (Tables.EagleShop; rules in
	Shared/Economy/EagleGoods) and the Store tab: Eagle packs for Robux,
	passes, and the "For Eagles" list.

	Architecture: economy and monetization.
	Flow: UiBridge (Store tab, PurchaseConfirm) -> EagleShop -> Eagles (charge),
	the item's effect (XpBoosts, the cosmetics record, systems that register
	with EagleShop.sells); Store.BuyPack -> Purchases (Roblox's prompt)

	Buying: Store.Buy { item } checks the item is on sale, its effect can
	take it and the player can pay, then opens PurchaseConfirm with the price,
	its Robux cost in the smallest pack and a one-use token (OFFER_SECONDS).
	PurchaseConfirm.Yes { token } checks again, charges and delivers in one
	step that can't yield, so a double-sent Yes can't spend twice. An effect
	that refuses after the charge (it shouldn't: canBuy ran in the same step)
	gets the exact charge back. A paid random item tells Eagles so (earned
	Eagles only where PolicyService restricts them) and lists every outcome's
	odds in its name.

	Effects: XP Tonic and Round on the House are XpBoosts'; a cosmetic is
	recorded as owned in the save section "eagleShop" (shown once the looks
	systems exist). Other systems register theirs in init:
	  EagleShop.sells("BrandRoll", { canBuy = fn(player) -> ok, error?,
	                                 grant = fn(player) -> ok, error? })  -- neither may yield
	start() refuses to run if an on-sale row has no effect or a row not on
	sale has one: flip `onSale` in Tables.EagleShop with the effect.

	Robux prices come from Purchases.price (Roblox's, read in the background);
	"?" until Roblox has answered.

	For other services:
	  EagleShop.sells(key, effect)
	  EagleShop.ownsCosmetic(player, key) -> boolean

	To build:
	  [ ] The real Store screen reads each pack's Robux price on the client, so
	      price tests show each player their own price (Roblox's price
	      optimization docs); the placeholder shows the server's price
	  [ ] The Gazette prints the name of whoever bought a round
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EagleGoods = require(ReplicatedStorage.Shared.Economy.EagleGoods)
local EagleShopTable = require(ReplicatedStorage.Shared.Tables.EagleShop)
local EaglesTable = require(ReplicatedStorage.Shared.Tables.Eagles)
local Flows = require(ReplicatedStorage.Shared.Economy.Flows)
local PurchasesTable = require(ReplicatedStorage.Shared.Tables.Purchases)

local EagleShop = {}

EagleShop.Needs = { "Saves", "UiBridge", "Eagles", "Purchases", "XpBoosts" }

local SECTION = "eagleShop"
local OFFER_SECONDS = 120

export type Effect = {
	canBuy: ((Player) -> (boolean, string?))?,
	grant: (Player) -> (boolean, string?),
}
type Record = { cosmetics: { [string]: boolean } }
type Offer = { token: string, item: string, expires: number }

-- What a refusal says under the buttons.
local MESSAGES = {
	["not loaded"] = "Still loading. Try again in a moment.",
	["not enough"] = "Not enough Eagles.",
	["not enough earned"] = "Here this can only be bought with Eagles earned in play.",
	["full"] = "You can't hold more of that.",
	["not in a saloon"] = "Buy a round in the saloon.",
	["owned"] = "You already own that.",
}

local services -- every other service, by name (set in init)
local effects: { [string]: Effect } = {}
local records: { [Player]: Record } = {} -- the save's own table, edited in place
local offers: { [Player]: Offer } = {}

local function say(err: string?): string
	return if err then MESSAGES[err] or err else "Can't buy that."
end

local function newRecord(): Record
	return { cosmetics = {} }
end

-- Keeps every owned cosmetic, even one that left the table (nothing bought is lost).
local function repair(raw: any): (Record, { string })
	local record, fixes = newRecord(), {}
	local owned = if type(raw) == "table" and type(raw.cosmetics) == "table" then raw.cosmetics else {}
	for key, yes in owned do
		if type(key) == "string" and yes == true then
			record.cosmetics[key] = true
		else
			table.insert(fixes, `cosmetic {tostring(key)}: dropped`)
		end
	end
	return record, fixes
end

-- Everything that must hold before a charge; nothing here yields.
local function check(player: Player, item: EagleShopTable.Item): (boolean, string?)
	local effect = effects[item.key]
	if not item.onSale or effect == nil then
		return false, "Not sold here."
	end
	if effect.canBuy then
		local ok, err = effect.canBuy(player)
		if not ok then
			return false, say(err)
		end
	end
	if services.Eagles.balance(player) == nil then
		return false, say("not loaded")
	end
	if not services.Eagles.canAfford(player, item.eagles, item.random) then
		local earnedOnly = item.random and services.Eagles.randomRestricted(player)
		return false, say(if earnedOnly and (services.Eagles.balance(player) or 0) >= item.eagles then "not enough earned" else "not enough")
	end
	return true, nil
end

-- Charges and delivers in one step that can't yield.
local function buy(player: Player, item: EagleShopTable.Item): (boolean, string?)
	local ok, err = check(player, item)
	if not ok then
		return false, err
	end
	local split, chargeErr = services.Eagles.charge(player, item.eagles, Flows.buy(item.key), item.random)
	if split == nil then
		return false, say(chargeErr)
	end
	local ran, granted, grantErr = pcall(effects[item.key].grant, player)
	if not ran or not granted then
		services.Eagles.refund(player, split)
		local why = if ran then grantErr else tostring(granted)
		warn(`[EagleShop] {item.key} for {player.UserId} wasn't delivered, Eagles refunded: {why}`)
		return false, if ran then say(grantErr) else "Something went wrong. Your Eagles are back."
	end
	return true, nil
end

local function storeData(player: Player): { [string]: any }
	local pouchRobux = services.Purchases.price("product", EaglesTable.SMALLEST)
	local packs = {}
	for key, pack in EaglesTable.packs do
		local robux = services.Purchases.price("product", key)
		table.insert(packs, { product = key, name = PurchasesTable.products[key].name, eagles = pack.eagles, robux = robux or "?" })
	end
	table.sort(packs, function(a, b)
		return a.eagles < b.eagles
	end)
	local passes = {}
	for key, entry in PurchasesTable.passes do
		if entry.id > 0 then
			local robux = services.Purchases.price("pass", key)
			table.insert(passes, { pass = key, name = entry.name, robux = robux or "?", owned = services.Purchases.owns(player, key) })
		end
	end
	table.sort(passes, function(a, b)
		return a.name < b.name
	end)
	local record = records[player]
	local items = {}
	for _, row in EagleGoods.storeRows(pouchRobux) do
		if not (record and record.cosmetics[row.item]) then
			table.insert(items, row)
		end
	end
	return { eagles = services.Eagles.balance(player) or 0, packs = packs, passes = passes, items = items }
end

-- API ------------------------------------------------------------------------------

function EagleShop.sells(key: string, effect: Effect)
	assert(EagleGoods.find(key) ~= nil, `EagleShop.sells: no item '{key}' in Tables.EagleShop`)
	assert(effects[key] == nil, `EagleShop.sells: '{key}' already has an effect`)
	assert(type(effect) == "table" and type(effect.grant) == "function", `EagleShop.sells: '{key}' needs a grant function`)
	effects[key] = effect
end

function EagleShop.ownsCosmetic(player: Player, key: string): boolean
	local record = records[player]
	return record ~= nil and record.cosmetics[key] == true
end

-- Intents --------------------------------------------------------------------------

local function onOpen(player: Player): (boolean, string?)
	if services.Eagles.balance(player) == nil then
		return false, say("not loaded")
	end
	services.UiBridge.set(player, "Store", storeData(player))
	return true, nil
end

local function onBuy(player: Player, payload: { [string]: any }): (boolean, string?)
	local item = EagleGoods.find(payload.item)
	if item == nil then
		return false, "Not sold here."
	end
	local ok, err = check(player, item)
	if not ok then
		return false, err
	end
	local token = HttpService:GenerateGUID(false)
	offers[player] = { token = token, item = item.key, expires = os.clock() + OFFER_SECONDS }
	local pouchRobux = services.Purchases.price("product", EaglesTable.SMALLEST)
	services.UiBridge.open(player, "PurchaseConfirm", {
		item = EagleGoods.label(item),
		eagles = item.eagles,
		robux = EagleGoods.robuxEquivalent(item.eagles, pouchRobux),
		after = (services.Eagles.balance(player) or 0) - item.eagles,
		token = token,
	})
	return true, nil
end

local function onConfirm(player: Player, payload: { [string]: any }): (boolean, string?)
	local offer = offers[player]
	if offer == nil or offer.token ~= payload.token or os.clock() > offer.expires then
		return false, "That offer ran out. Try again."
	end
	offers[player] = nil -- one use, whatever happens next
	local item = EagleGoods.find(offer.item) :: EagleShopTable.Item
	local ok, err = buy(player, item)
	if not ok then
		return false, err
	end
	services.UiBridge.toast(player, `Bought: {item.name}`, "good") -- the popup closes itself on success
	if services.Eagles.balance(player) ~= nil then
		services.UiBridge.set(player, "Store", storeData(player)) -- new total, and an owned cosmetic leaves the list
	end
	return true, nil
end

local function onBuyPack(player: Player, payload: { [string]: any }): (boolean, string?)
	if EaglesTable.packs[payload.product] == nil then
		return false, "Not sold here."
	end
	return services.Purchases.prompt(player, "product", payload.product)
end

-- Lifecycle ------------------------------------------------------------------------

local function registerOwnEffects()
	EagleShop.sells("XpTonic", {
		canBuy = function(player)
			return services.XpBoosts.canAddTonic(player)
		end,
		grant = function(player)
			return services.XpBoosts.addTonic(player)
		end,
	})
	EagleShop.sells("RoundOnTheHouse", {
		canBuy = function(player)
			return services.XpBoosts.canRound(player)
		end,
		grant = function(player)
			return services.XpBoosts.roundFrom(player)
		end,
	})
	for _, item in EagleShopTable do
		if item.kind == "cosmetic" and item.onSale then
			EagleShop.sells(item.key, {
				canBuy = function(player)
					local record = records[player]
					if record == nil then
						return false, "not loaded"
					end
					if record.cosmetics[item.key] then
						return false, "owned"
					end
					return true, nil
				end,
				grant = function(player)
					local record = records[player]
					if record == nil then
						return false, "not loaded"
					end
					record.cosmetics[item.key] = true
					services.Saves.dirty(player)
					return true, nil
				end,
			})
		end
	end
end

-- The table and the effects must agree, or a player could pay for nothing.
local function checkTable()
	local problems = EagleGoods.problems(EagleShopTable)
	assert(#problems == 0, `EagleShop: Tables.EagleShop is wrong: {table.concat(problems, "; ")}`)
	for _, item in EagleShopTable do
		if item.onSale then
			assert(effects[item.key] ~= nil, `EagleShop: {item.key} is on sale but nothing delivers it`)
		else
			assert(effects[item.key] == nil, `EagleShop: {item.key} has an effect: set onSale in Tables.EagleShop`)
		end
	end
end

function EagleShop.init(registry)
	services = registry
	services.Saves.section(SECTION, newRecord)
	registerOwnEffects()
end

function EagleShop.start()
	checkTable()
	services.Saves.onLoaded(function(player, save)
		local record, fixes = repair(save[SECTION])
		save[SECTION] = record
		if #fixes > 0 then
			warn(`[EagleShop] repaired {player.UserId}'s record: {table.concat(fixes, "; ")}`)
			services.Saves.dirty(player)
		end
		records[player] = record
	end)
	services.UiBridge.on("Store.Open", onOpen)
	services.UiBridge.on("Store.Buy", onBuy)
	services.UiBridge.on("Store.BuyPack", onBuyPack)
	services.UiBridge.on("PurchaseConfirm.Yes", onConfirm)
	services.UiBridge.on("PurchaseConfirm.No", function(player, payload)
		local offer = offers[player]
		if offer and offer.token == payload.token then
			offers[player] = nil
		end
		return true, nil
	end)
	Players.PlayerRemoving:Connect(function(player)
		records[player] = nil
		offers[player] = nil
	end)
end

return EagleShop
