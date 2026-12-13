--!strict
--[[
	EagleShop (server)
	Everything sold for Eagles (Tables.EagleShop; rules in
	Shared/Economy/EagleGoods) and the Store tab: Eagle packs for Robux,
	passes, and the "For Eagles" list.

	Architecture: economy and monetization.
	Flow: UiBridge (Store tab, PurchaseConfirm) -> EagleShop -> Eagles (charge),
	the item's effect (XpBoosts, Inventory for cosmetics, systems that register
	with EagleShop.sells); Store.BuyPack -> Purchases (Roblox's prompt)

	Buying: Store.Buy { item } opens PurchaseConfirm with the price, its Robux
	cost in the smallest pack and a one-use token (OFFER_SECONDS).
	PurchaseConfirm.Yes { token } checks again, charges and delivers in one
	step that can't yield, so a double-sent Yes can't spend twice; an effect
	that refuses after the charge gets the exact charge back.

	Effects: XP Tonic and Round on the House are XpBoosts'; a cosmetic is its
	untradeable item from Tables.Items, put in the bag by Inventory (one each).
	Other systems register theirs in init (checkTable holds the table to them),
	one of two kinds:
	  EagleShop.sells(key, { canBuy = fn(player) -> ok, error?,
	                         grant = fn(player) -> ok, error? })  -- neither may yield
	  EagleShop.sells(key, { screen = fn(player) -> ok, error? })
	      bought on its own screen, which Store.Buy opens; that system charges
	      (Brand rolls show odds and pity there, the Brand Seal asks which Brand)

	For other services:
	  EagleShop.sells(key, effect)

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

EagleShop.Needs = { "UiBridge", "Eagles", "Purchases", "XpBoosts", "Inventory" }

local OFFER_SECONDS = 120

export type Effect = {
	canBuy: ((Player) -> (boolean, string?))?,
	grant: ((Player) -> (boolean, string?))?,
	screen: ((Player) -> (boolean, string?))?,
}
type Offer = { token: string, item: EagleShopTable.Item, expires: number }

-- What a refusal says under the buttons.
local MESSAGES = {
	["not loaded"] = "Still loading. Try again in a moment.",
	["not enough"] = "Not enough Eagles.",
	["not enough earned"] = "Here this can only be bought with Eagles earned in play.",
	["full"] = "You can't hold more of that.",
	["not in a saloon"] = "Buy a round in the saloon.",
	["owned"] = "You already own that.",
	["bag full"] = "Make room in your bag first.",
}

local services -- every other service, by name (set in init)
local effects: { [string]: Effect } = {}
local offers: { [Player]: Offer } = {}

local function say(err: string?): string
	return if err then MESSAGES[err] or err else "Can't buy that."
end

local function pouchRobux(): number?
	return services.Purchases.price("product", EaglesTable.SMALLEST)
end

-- A cosmetic counts as owned wherever its copy is: bag, worn or Vault.
local function ownsCosmetic(player: Player, item: EagleShopTable.Item): boolean
	return item.item ~= nil and services.Inventory.countOf(player, item.item) > 0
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
	local ok, err = services.Eagles.canAfford(player, item.eagles, item.random)
	if not ok then
		return false, say(err)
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
	local grant = assert(effects[item.key].grant, `EagleShop: {item.key} is bought on its own screen`)
	local ran, granted, grantErr = pcall(grant, player)
	if not ran or not granted then
		services.Eagles.refund(player, split)
		local why = if ran then grantErr else tostring(granted)
		warn(`[EagleShop] {item.key} for {player.UserId} wasn't delivered, Eagles refunded: {why}`)
		return false, if ran then say(grantErr) else "Something went wrong. Your Eagles are back."
	end
	return true, nil
end

local function storeData(player: Player): { [string]: any }
	local packs = {}
	for key, pack in EaglesTable.packs do
		local robux = services.Purchases.price("product", key)
		table.insert(packs, {
			product = key,
			name = PurchasesTable.products[key].name,
			eagles = pack.eagles,
			robux = robux or EagleGoods.UNKNOWN_PRICE,
		})
	end
	table.sort(packs, function(a, b)
		return a.eagles < b.eagles
	end)
	local passes = {}
	for key, entry in PurchasesTable.passes do
		if entry.id > 0 then
			local robux = services.Purchases.price("pass", key)
			table.insert(passes, {
				pass = key,
				name = entry.name,
				robux = robux or EagleGoods.UNKNOWN_PRICE,
				owned = services.Purchases.owns(player, key),
			})
		end
	end
	table.sort(passes, function(a, b)
		return a.name < b.name
	end)
	local items = {}
	for _, row in EagleGoods.storeRows(pouchRobux()) do
		local item = EagleGoods.find(row.item)
		if not (item and ownsCosmetic(player, item)) then
			table.insert(items, row)
		end
	end
	return { eagles = services.Eagles.balance(player) or 0, packs = packs, passes = passes, items = items }
end

-- API ------------------------------------------------------------------------------

function EagleShop.sells(key: string, effect: Effect)
	assert(EagleGoods.find(key) ~= nil, `EagleShop.sells: no item '{key}' in Tables.EagleShop`)
	assert(effects[key] == nil, `EagleShop.sells: '{key}' already has an effect`)
	assert(
		type(effect) == "table" and (type(effect.grant) == "function") ~= (type(effect.screen) == "function"),
		`EagleShop.sells: '{key}' needs a grant function or a screen, not both`
	)
	effects[key] = effect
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
	local effect = effects[item.key] -- only on-sale rows have one (checkTable)
	if effect and effect.screen then
		return effect.screen(player)
	end
	local ok, err = check(player, item)
	if not ok then
		return false, err
	end
	local token = HttpService:GenerateGUID(false)
	offers[player] = { token = token, item = item, expires = os.clock() + OFFER_SECONDS }
	services.UiBridge.open(player, "PurchaseConfirm", {
		item = EagleGoods.label(item),
		eagles = item.eagles,
		robux = EagleGoods.robuxEquivalent(item.eagles, pouchRobux()),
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
	local ok, err = buy(player, offer.item)
	if not ok then
		return false, err
	end
	services.UiBridge.toast(player, `Bought: {offer.item.name}`, "good") -- the popup closes itself on success
	services.UiBridge.set(player, "Store", storeData(player)) -- new total, and an owned cosmetic leaves the list
	return true, nil
end

local function onBuyPack(player: Player, payload: { [string]: any }): (boolean, string?)
	if EaglesTable.packs[payload.product] == nil then
		return false, "Not sold here."
	end
	return services.Purchases.prompt(player, "product", payload.product)
end

-- Lifecycle ------------------------------------------------------------------------

local function sellsCosmetic(item: EagleShopTable.Item)
	local itemKey = item.item :: string -- EagleGoods.problems holds every cosmetic on sale to one
	EagleShop.sells(item.key, {
		canBuy = function(player)
			local room = services.Inventory.roomFor(player, itemKey)
			if room == nil then
				return false, "not loaded"
			end
			if ownsCosmetic(player, item) then
				return false, "owned"
			end
			if room < 1 then
				return false, "bag full"
			end
			return true, nil
		end,
		grant = function(player)
			local result, err = services.Inventory.grant(player, itemKey, 1, Flows.buy(item.key))
			return result ~= nil, err
		end,
	})
end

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
			sellsCosmetic(item)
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
	registerOwnEffects()
end

function EagleShop.start()
	checkTable()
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
		offers[player] = nil
	end)
end

return EagleShop
