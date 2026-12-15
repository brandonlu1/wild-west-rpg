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
	of where they opened it, so nobody shops from across the map; walking
	off or losing the character closes it. Every
	intent goes to the counter the player has open on that intent's screen,
	so a second Gunsmith or Stables is only a row in Tables.Vendors. Trades
	are at most one per TRADE_GAP per player. Each trade checks everything
	and then charges and delivers without yielding, so two requests sent at
	once can't spend the same dollars or sell the same item twice.

	  Vendors.open(player, vendorId, keeper?) -> ok, error?   show the counter's
	                                   screen with live data and let the player
	                                   trade; keeper { at, model }: the townsperson
	                                   at the counter, for the talk camera
	  Vendors.leave(player, tellClient)  the counter is closed (Npc/Dialogue,
	                                   which holds a Shop counter as a talk)
	Intents handled (Shared/Screens/Town):
	  Shop.Buy { shop, item }    Shop.Sell { shop, serial }   Shop.Craft { shop, item }
	  Gunsmith.Buy { item }
	  Tailor.Buy { item }        Stables.Buy { horse }        Assay.Sell { ore }
	  Assay.SellAll {}
	Each answers ok, or a short code: "not at the counter", "too fast",
	"not sold here", "level", "not enough", "bag full", "stable full",
	"not in bag", "not bought here", "nothing to sell", "purse full",
	"not loaded", "not made here", "materials".

	Crafting (a Shop counter's MAKE tab) is instant: the fee and the materials
	go and the item arrives in one step, nothing in between yielding, and a
	step that fails puts back everything taken before it. After a trade the open screen gets fresh data.

	To build:
	  [x] The Shop counters' prompts: their keeper's (Npc/Dialogue)
	  [x] Words for each answer (the client's ShopCounter)
	  [ ] Prompts for the Gunsmith, Tailor, Stables and Assay screens
	  [ ] More Shop counters (Doctor, Trapper, Saddler, fence camp, factions):
	      rows in Tables.Vendors with screen = "Shop"
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Screens = require(ReplicatedStorage.Shared.Screens)
local Flows = require(ReplicatedStorage.Shared.Economy.Flows)
local Vendor = require(ReplicatedStorage.Shared.Economy.Vendor)

local Vendors = {}

Vendors.Needs = { "UiBridge", "Wallet", "Inventory", "Stables", "LiveConfig" }

local REACH = 24 -- studs a player may wander from where they opened a counter
local TRADE_GAP = 0.25 -- seconds between one player's trades

type Visit = { vendor: string, at: Vector3 }
export type Keeper = { at: CFrame, model: Model }
type Handler = (Player, string, { [string]: any }) -> (boolean, string?)

local services -- every other service, by name (set in init)
local purchasedListeners: { (Player, string) -> () } = {}
local visits: { [Player]: Visit } = {}
local lastTrade: { [Player]: number } = {}

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- The Experience system keeps it; 1 until a save has loaded (as Inventory reads it).
local function levelOf(player: Player): number
	local level = player:GetAttribute("Level")
	return if type(level) == "number" then level else 1
end

-- The counter this player has open on `screen`, if the counters are open (the
-- live VendorsOpen switch), they are still at it and not trading too fast. A
-- refused trade counts toward the pace too, so spamming a button that fails
-- costs as much as one that works.
local function counterFor(player: Player, screen: string): (string?, string?)
	if not services.LiveConfig.isOn("VendorsOpen") then
		return nil, "closed"
	end
	local visit = visits[player]
	local root = rootOf(player)
	if visit and (root == nil or (root.Position - visit.at).Magnitude > REACH) then
		visits[player] = nil -- walked off: the prompt must open it again
		visit = nil
	end
	if visit == nil or Vendor.get(visit.vendor).screen ~= screen then
		return nil, "not at the counter"
	end
	local now = os.clock()
	if now - (lastTrade[player] or -math.huge) < TRADE_GAP then
		return nil, "too fast"
	end
	lastTrade[player] = now
	return visit.vendor, nil
end

local function viewFor(player: Player, id: string): { [string]: any }?
	return Vendor.view(id, {
		dollars = services.Wallet.balance(player) or 0,
		bag = function()
			return services.Inventory.bag(player)
		end,
		owns = function(key)
			return services.Inventory.countOf(player, key)
		end,
		spendable = function(key)
			return services.Inventory.bagCount(player, key)
		end,
		horses = function()
			return services.Stables.list(player)
		end,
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
	local ok, err = services.Wallet.pay(player, price, Flows.REFUND)
	if ok then
		warn(`[Vendors] {what}; refunded {price}`)
	else
		warn(`[Vendors] {what}; the refund of {price} to {player.UserId} FAILED ({err})`)
	end
end

-- Buying ---------------------------------------------------------------------------

-- Charges `price`, then hands over the goods; nothing in between yields, so
-- both land together. Goods that can't be delivered are refunded.
local function chargeAndDeliver(player: Player, id: string, price: number, what: string, deliver: () -> (any, string?)): (boolean, string?)
	local charged, chargeErr = services.Wallet.charge(player, price, Flows.buy(what))
	if not charged then
		return false, chargeErr
	end
	local delivered, deliverErr = deliver()
	if delivered == nil then
		refund(player, price, `{id} sold {what} but couldn't hand it over ({deliverErr})`)
		return false, deliverErr
	end
	for _, fn in purchasedListeners do
		task.spawn(fn, player, what)
	end
	refresh(player, id)
	return true, nil
end

local function buyItem(player: Player, id: string, key: string): (boolean, string?)
	local dollars = services.Wallet.balance(player)
	local room = services.Inventory.roomFor(player, key)
	if dollars == nil or room == nil then
		return false, "not loaded"
	end
	local price, refused = Vendor.buyItem(id, key, { level = levelOf(player), dollars = dollars, room = room })
	if price == nil then
		return false, refused
	end
	return chargeAndDeliver(player, id, price, key, function()
		return services.Inventory.grant(player, key, 1, `shop:{id}`)
	end)
end

local function buyHorse(player: Player, id: string, coat: string): (boolean, string?)
	local dollars = services.Wallet.balance(player)
	local stalls = services.Stables.free(player)
	if dollars == nil or stalls == nil then
		return false, "not loaded"
	end
	local price, refused = Vendor.buyHorse(id, coat, { level = levelOf(player), dollars = dollars, room = stalls })
	if price == nil then
		return false, refused
	end
	return chargeAndDeliver(player, id, price, `horse:{coat}`, function()
		return services.Stables.add(player, coat)
	end)
end

-- Crafting ------------------------------------------------------------------------------

local function craft(player: Player, id: string, key: string): (boolean, string?)
	local dollars = services.Wallet.balance(player)
	local room = services.Inventory.roomFor(player, key)
	if dollars == nil or room == nil then
		return false, "not loaded"
	end
	local recipe, refused = Vendor.craft(id, key, {
		level = levelOf(player),
		dollars = dollars,
		room = room,
		has = function(material)
			return services.Inventory.bagCount(player, material)
		end,
	})
	if recipe == nil then
		return false, refused
	end
	local charged, chargeErr = services.Wallet.charge(player, recipe.fee, Flows.craft(key))
	if not charged then
		return false, chargeErr
	end
	local taken = {}
	local function undo(what: string, err: string?): (boolean, string?)
		if #taken > 0 then
			services.Inventory.giveBack(player, taken, `uncrafted:{id}`)
		end
		refund(player, recipe.fee, `{id} couldn't make {key}: {what} ({err})`)
		refresh(player, id)
		return false, err
	end
	for _, need in recipe.needs do
		local ok, takeErr, records = services.Inventory.take(player, need.item, need.count, `craft:{id}`)
		if not ok then
			-- Counted just above without a yield, so this is a broken invariant.
			return undo(`took no {need.item}`, takeErr)
		end
		table.move(records :: { any }, 1, #(records :: { any }), #taken + 1, taken)
	end
	local made, grantErr = services.Inventory.grant(player, key, 1, `craft:{id}`)
	if made == nil then
		return undo("couldn't hand it over", grantErr)
	end
	refresh(player, id)
	return true, nil
end

-- Selling ----------------------------------------------------------------------------

-- One bag record, by serial, whole (the Shop's Sell button).
local function sellRecord(player: Player, id: string, serial: string): (boolean, string?)
	local record = services.Inventory.bagRecord(player, serial)
	if record == nil then
		return false, "not in bag"
	end
	local price = Vendor.sellPrice(id, record.key)
	if price == nil then
		return false, "not bought here"
	end
	local total = price * record.count
	if not services.Wallet.canTake(player, total) then
		return false, "purse full"
	end
	local removed, removeErr = services.Inventory.removeFromBag(player, serial, `sold:{id}`)
	if removed == nil then
		return false, removeErr
	end
	local paid, payErr = services.Wallet.pay(player, total, Flows.sell(record.key))
	if not paid then
		-- Checked just above without a yield, so this is a broken invariant.
		warn(`[Vendors] {id} took {record.key} from {player.UserId} but couldn't pay ({payErr})`)
		services.Inventory.giveBack(player, { removed }, `unsold:{id}`)
		return false, payErr
	end
	refresh(player, id)
	return true, nil
end

-- Everything in the bag the counter buys, or only `only` (the Assay's Sell all and Sell).
local function sellAll(player: Player, id: string, only: string?): (boolean, string?)
	if only and Vendor.sellPrice(id, only) == nil then
		return false, "not bought here"
	end
	local held = Vendor.countBag(services.Inventory.bag(player))
	local lines, total = Vendor.quoteSell(id, if only then { [only] = held[only] or 0 } else held)
	if #lines == 0 then
		return false, "nothing to sell"
	end
	if not services.Wallet.canTake(player, total) then
		return false, "purse full"
	end
	local owed = 0
	local sold = {}
	for _, line in lines do
		local ok, takeErr, records = services.Inventory.take(player, line.key, line.count, `sold:{id}`)
		if ok then
			owed += line.dollars
			table.insert(sold, { line = line, records = records })
		else
			warn(`[Vendors] {id} counted {line.count} {line.key} in {player.UserId}'s bag but couldn't take them ({takeErr})`)
		end
	end
	if owed == 0 then
		return false, "nothing to sell"
	end
	-- Paid a line at a time, so each item shows by name on the Economy dashboard;
	-- the purse was checked for the whole total above and nothing here yields.
	for i, sale in sold do
		local line = sale.line
		local paid, payErr = services.Wallet.pay(player, line.dollars, Flows.sell(line.key))
		if not paid then
			-- A broken invariant: give back this line and every one not yet paid.
			local unpaid = {}
			for j = i, #sold do
				table.move(sold[j].records, 1, #sold[j].records, #unpaid + 1, unpaid)
			end
			services.Inventory.giveBack(player, unpaid, `unsold:{id}`)
			warn(`[Vendors] {id} took {line.count} {line.key} from {player.UserId} but couldn't pay ({payErr})`)
			refresh(player, id)
			return false, payErr
		end
	end
	refresh(player, id)
	return true, nil
end

-- API --------------------------------------------------------------------------------

-- Hears every purchase that was paid for and handed over (not one refunded).
function Vendors.onPurchased(fn: (Player, string) -> ())
	table.insert(purchasedListeners, fn)
end

function Vendors.open(player: Player, id: string, keeper: Keeper?): (boolean, string?)
	local vendor = Vendor.get(id)
	assert(vendor ~= nil, `Vendors.open: no vendor '{id}' in Tables.Vendors`)
	if not services.LiveConfig.isOn("VendorsOpen") then
		return false, "closed" -- the live kill switch (Tables.LiveSettings)
	end
	local root = rootOf(player)
	if root == nil then
		return false, "no character"
	end
	if services.Wallet.balance(player) == nil then
		return false, "not loaded"
	end
	local data = viewFor(player, id)
	if data == nil then
		return false, "unknown vendor"
	end
	if keeper then
		data.at = keeper.at
		data.model = keeper.model
	end
	visits[player] = { vendor = id, at = root.Position }
	services.UiBridge.open(player, vendor.screen, data)
	return true, nil
end

function Vendors.leave(player: Player, tellClient: boolean)
	local visit = visits[player]
	visits[player] = nil
	if visit and tellClient then
		services.UiBridge.close(player, Vendor.get(visit.vendor).screen)
	end
end

-- Lifecycle ---------------------------------------------------------------------------

-- Claims `intent` for the counters on its screen: the handler gets the
-- player's open counter there, or the intent is refused before it runs.
local function handle(intent: string, fn: Handler)
	local info = Screens.intent(intent)
	assert(info ~= nil, `Vendors: no button asks for '{intent}' (Shared/Screens)`)
	local screen = info.surface
	services.UiBridge.on(intent, function(player, payload)
		local id, err = counterFor(player, screen)
		if id == nil then
			return false, err
		end
		return fn(player, id, payload)
	end)
end

function Vendors.init(registry)
	services = registry
end

function Vendors.start()
	-- The Shop screen serves every general counter, so its buttons name one:
	-- it must be the one the player has open.
	handle("Shop.Buy", function(player, id, payload)
		if payload.shop ~= id then
			return false, "not at the counter"
		end
		return buyItem(player, id, payload.item)
	end)
	handle("Shop.Sell", function(player, id, payload)
		if payload.shop ~= id then
			return false, "not at the counter"
		end
		return sellRecord(player, id, payload.serial)
	end)
	handle("Shop.Craft", function(player, id, payload)
		if payload.shop ~= id then
			return false, "not at the counter"
		end
		return craft(player, id, payload.item)
	end)
	handle("Gunsmith.Buy", function(player, id, payload)
		return buyItem(player, id, payload.item)
	end)
	handle("Tailor.Buy", function(player, id, payload)
		return buyItem(player, id, payload.item)
	end)
	handle("Stables.Buy", function(player, id, payload)
		return buyHorse(player, id, payload.horse)
	end)
	handle("Assay.Sell", function(player, id, payload)
		return sellAll(player, id, payload.ore)
	end)
	handle("Assay.SellAll", function(player, id)
		return sellAll(player, id)
	end)

	local function watch(player: Player)
		player.CharacterRemoving:Connect(function()
			visits[player] = nil -- died or respawned: away from the counter
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		visits[player] = nil
		lastTrade[player] = nil
	end)
end

return Vendors
