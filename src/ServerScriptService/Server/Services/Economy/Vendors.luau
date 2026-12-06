--!strict
--[[
	Vendors (server)
	The town counters: buying and selling for Dollars, decided here.

	Architecture: Money, shops and vendors.
	Flow: counter prompt -> Vendors.open -> screen; a button -> UiIntents ->
	UiBridge -> Vendors -> Wallet + Inventory (or Stables)

	Rules in Shared.Economy.Vendor, stock and prices in Tables.Vendors.

	A counter only trades with a player the server opened it for
	(Vendors.open, from the counter's prompt) while they stay within REACH
	of where they opened it, so nobody shops from across the map. Trades
	are at most one per TRADE_GAP per player. Each trade checks everything
	and then charges and delivers without yielding, so two requests sent at
	once can't spend the same dollars or sell the same item twice.

	  Vendors.open(player, vendorId) -> ok, error?   show the counter's screen
	                                   with live data and let the player trade
	Intents handled (Shared/Screens/Town):
	  Shop.Buy { shop, item }    Shop.Sell { shop, serial }   Gunsmith.Buy { item }
	  Tailor.Buy { item }        Stables.Buy { horse }        Assay.Sell { ore }
	  Assay.SellAll {}
	Each answers ok, or a short code: "not at the counter", "too fast",
	"not sold here", "level", "not enough", "bag full", "stable full",
	"not in bag", "not bought here", "nothing to sell", "purse full",
	"not loaded". After a trade the open screen gets fresh data.

	To build:
	  [ ] Counter prompts that call Vendors.open (the shopkeeper prompts UI task)
	  [ ] Toasts and words for each answer (same UI task)
	  [ ] More Shop counters (Doctor, Trapper, Saddler, fence camp, factions):
	      rows in Tables.Vendors with screen = "Shop"
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Vendor = require(ReplicatedStorage.Shared.Economy.Vendor)

local Vendors = {}

Vendors.Needs = { "UiBridge", "Wallet", "Inventory", "Stables" }

local REACH = 24 -- studs a player may wander from where they opened a counter
local TRADE_GAP = 0.25 -- seconds between one player's trades
local STABLES = "Stables"
local GUNSMITH = "Gunsmith"
local TAILOR = "Tailor"
local ASSAY = "Assay"

type Visit = { vendor: string, at: Vector3 }

local services -- every other service, by name (set in init)
local visits: { [Player]: Visit } = {}
local lastTrade: { [Player]: number } = {}

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- The Experience system sets it; 1 until then (as Inventory reads it).
local function levelOf(player: Player): number
	local level = player:GetAttribute("Level")
	return if type(level) == "number" then level else 1
end

-- Every trade starts here: at the counter it was opened at, and not too fast.
-- A refused trade counts toward the pace too, so spamming a button that
-- fails costs as much as one that works.
local function gate(player: Player, id: string): string?
	local visit = visits[player]
	local root = rootOf(player)
	if visit == nil or visit.vendor ~= id or root == nil or (root.Position - visit.at).Magnitude > REACH then
		return "not at the counter"
	end
	local now = os.clock()
	if now - (lastTrade[player] or -math.huge) < TRADE_GAP then
		return "too fast"
	end
	lastTrade[player] = now
	return nil
end

local function bagCounts(player: Player): { [string]: number }
	local counts = {}
	for _, record in services.Inventory.bag(player) do
		counts[record.key] = (counts[record.key] or 0) + record.count
	end
	return counts
end

local function viewFor(player: Player, id: string): { [string]: any }?
	local owns = {}
	for _, row in Vendor.get(id).sells or {} do
		owns[row.item] = services.Inventory.countOf(player, row.item)
	end
	return Vendor.view(id, {
		dollars = services.Wallet.balance(player) or 0,
		bag = services.Inventory.bag(player),
		owns = owns,
		horses = services.Stables.list(player),
	})
end

-- Fresh data for the counter's screen after a trade.
local function refresh(player: Player, id: string)
	local data = viewFor(player, id)
	if data then
		services.UiBridge.set(player, Vendor.get(id).screen, data)
	end
end

-- Gives back the price of a sale that couldn't be delivered, and says so.
local function refund(player: Player, price: number, what: string)
	local ok, err = services.Wallet.pay(player, price, "refund")
	if ok then
		warn(`[Vendors] {what}; refunded {price}`)
	else
		warn(`[Vendors] {what}; the refund of {price} to {player.UserId} FAILED ({err})`)
	end
end

-- Buying ---------------------------------------------------------------------------

local function buyItem(player: Player, id: string, key: string): (boolean, string?)
	local err = gate(player, id)
	if err then
		return false, err
	end
	local dollars = services.Wallet.balance(player)
	if dollars == nil then
		return false, "not loaded"
	end
	local price, refused = Vendor.buyItem(id, key, {
		level = levelOf(player),
		dollars = dollars,
		room = services.Inventory.roomFor(player, key),
	})
	if price == nil then
		return false, refused
	end
	-- From here nothing yields: the charge and the delivery land together.
	local charged, chargeErr = services.Wallet.charge(player, price, `buy:{key}`)
	if not charged then
		return false, chargeErr
	end
	local result, grantErr = services.Inventory.grant(player, key, 1, `shop:{id}`)
	if result == nil then
		refund(player, price, `{id} sold {key} but the inventory refused it ({grantErr})`)
		return false, grantErr
	end
	refresh(player, id)
	return true, nil
end

local function buyHorse(player: Player, coat: string): (boolean, string?)
	local err = gate(player, STABLES)
	if err then
		return false, err
	end
	local dollars = services.Wallet.balance(player)
	local stalls = services.Stables.free(player)
	if dollars == nil or stalls == nil then
		return false, "not loaded"
	end
	local price, refused = Vendor.buyHorse(STABLES, coat, {
		level = levelOf(player),
		dollars = dollars,
		room = stalls,
	})
	if price == nil then
		return false, refused
	end
	local charged, chargeErr = services.Wallet.charge(player, price, `buy:horse:{coat}`)
	if not charged then
		return false, chargeErr
	end
	local serial, addErr = services.Stables.add(player, coat)
	if serial == nil then
		refund(player, price, `Stables sold a {coat} but the stable refused it ({addErr})`)
		return false, addErr
	end
	refresh(player, STABLES)
	return true, nil
end

-- Selling ----------------------------------------------------------------------------

-- One bag record, by serial, whole (the Shop's Sell button).
local function sellRecord(player: Player, id: string, serial: string): (boolean, string?)
	local err = gate(player, id)
	if err then
		return false, err
	end
	local record
	for _, held in services.Inventory.bag(player) do
		if held.serial == serial then
			record = held
			break
		end
	end
	if record == nil then
		return false, "not in bag"
	end
	local _, total = Vendor.quoteSell(id, { [record.key] = record.count })
	if total < 1 then
		return false, "not bought here"
	end
	if not services.Wallet.canTake(player, total) then
		return false, "purse full"
	end
	local removed, removeErr = services.Inventory.removeFromBag(player, serial, `sold:{id}`)
	if removed == nil then
		return false, removeErr
	end
	local paid, payErr = services.Wallet.pay(player, total, `sell:{record.key}`)
	if not paid then
		-- Checked just above without a yield, so this is a broken invariant: give the item back.
		local back, backErr = services.Inventory.attach(player, removed, `unsold:{id}`)
		warn(`[Vendors] {id} took {record.key} from {player.UserId} but couldn't pay ({payErr}); returned: {back or backErr}`)
		return false, payErr
	end
	refresh(player, id)
	return true, nil
end

-- Everything in the bag of these keys (the Assay's Sell and Sell all).
local function sellKeys(player: Player, id: string, keys: { string }): (boolean, string?)
	local err = gate(player, id)
	if err then
		return false, err
	end
	local held = bagCounts(player)
	local counts = {}
	for _, key in keys do
		counts[key] = held[key]
	end
	local lines, total = Vendor.quoteSell(id, counts)
	if #lines == 0 then
		return false, "nothing to sell"
	end
	if not services.Wallet.canTake(player, total) then
		return false, "purse full"
	end
	local owed = 0
	local taken = {}
	for _, line in lines do
		local ok, takeErr = services.Inventory.take(player, line.key, line.count, `sold:{id}`)
		if ok then
			owed += line.dollars
			table.insert(taken, line)
		else
			warn(`[Vendors] {id} counted {line.count} {line.key} in {player.UserId}'s bag but couldn't take them ({takeErr})`)
		end
	end
	if owed == 0 then
		return false, "nothing to sell"
	end
	local paid, payErr = services.Wallet.pay(player, owed, `sell:{id}`)
	if not paid then
		-- Checked just above without a yield, so this is a broken invariant: give the goods back.
		for _, line in taken do
			services.Inventory.grant(player, line.key, line.count, `unsold:{id}`)
		end
		warn(`[Vendors] {id} took goods worth {owed} from {player.UserId} but couldn't pay ({payErr}); returned them`)
		return false, payErr
	end
	refresh(player, id)
	return true, nil
end

-- API --------------------------------------------------------------------------------

function Vendors.open(player: Player, id: string): (boolean, string?)
	local vendor = Vendor.get(id)
	assert(vendor ~= nil, `Vendors.open: no vendor '{id}' in Tables.Vendors`)
	local root = rootOf(player)
	if root == nil then
		return false, "no character"
	end
	if services.Wallet.balance(player) == nil then
		return false, "not loaded"
	end
	visits[player] = { vendor = id, at = root.Position }
	services.UiBridge.open(player, vendor.screen, viewFor(player, id))
	return true, nil
end

-- Lifecycle ---------------------------------------------------------------------------

function Vendors.init(registry)
	services = registry
end

-- The Shop screen serves every general counter; its intents name which one.
local function isShopCounter(id: string): boolean
	local vendor = Vendor.get(id)
	return vendor ~= nil and vendor.screen == "Shop"
end

function Vendors.start()
	local UiBridge = services.UiBridge
	UiBridge.on("Shop.Buy", function(player, payload)
		if not isShopCounter(payload.shop) then
			return false, "not at the counter"
		end
		return buyItem(player, payload.shop, payload.item)
	end)
	UiBridge.on("Shop.Sell", function(player, payload)
		if not isShopCounter(payload.shop) then
			return false, "not at the counter"
		end
		return sellRecord(player, payload.shop, payload.serial)
	end)
	UiBridge.on("Gunsmith.Buy", function(player, payload)
		return buyItem(player, GUNSMITH, payload.item)
	end)
	UiBridge.on("Tailor.Buy", function(player, payload)
		return buyItem(player, TAILOR, payload.item)
	end)
	UiBridge.on("Stables.Buy", function(player, payload)
		return buyHorse(player, payload.horse)
	end)
	UiBridge.on("Assay.Sell", function(player, payload)
		local buys = Vendor.get(ASSAY).buys
		if buys == nil or buys[payload.ore] == nil then
			return false, "not bought here"
		end
		return sellKeys(player, ASSAY, { payload.ore })
	end)
	UiBridge.on("Assay.SellAll", function(player, _payload)
		local keys = {}
		for key in Vendor.get(ASSAY).buys or {} do
			table.insert(keys, key)
		end
		return sellKeys(player, ASSAY, keys)
	end)

	Players.PlayerRemoving:Connect(function(player)
		visits[player] = nil
		lastTrade[player] = nil
	end)
end

return Vendors
