--!strict
--[[
	Purchases (server)
	Every Robux game pass and developer product (Tables.Purchases): who owns
	which pass this session, granting each product receipt exactly once,
	keeping bought and gifted passes, and showing Roblox's purchase prompt
	when a screen asks for one. Every MarketplaceService call is here.

	Architecture: economy and monetization.
	Flow: MarketplaceService -> Purchases -> Inventory (the Vault), Skills
	(the fifth loadout slot, respec tokens), XpBoosts (2x XP), OwnedBrands
	(2x Brand Mastery, the second slot), StarterPack, Eagles (the four Eagle
	packs); Gifts -> Purchases; Purchases -> Saves (receipts)

	Passes: once the save is in, the passes it keeps apply to any Roblox hasn't
	answered for yet this session, then Roblox is asked (UserOwnsGamePassAsync)
	and its answer wins. A check that fails is tried again every RECHECK_EVERY
	seconds, up to RECHECK_TRIES times. A pass bought in game applies the moment
	the prompt closes. A pass a friend gave stays owned whatever Roblox says.

	A free trial counts as owning a pass, so the save only keeps one that
	GetPassOwnershipAsync said was paid for. That is also what hands over the
	Starter Pack and refuses a sale or a gift.

	Gifts: each pass's giftId is a developer product. Its receipt records an
	unsent gift in the buyer's own save (with the price level they paid at),
	and sendGift moves it to the friend (Services/Economy/Gifts decides who)
	exactly once (Shared.Economy.GiftDelivery). One that couldn't arrive is
	tried again every RECHECK_EVERY seconds and each time its buyer joins.

	Products: the game's one ProcessReceipt. A receipt is granted and
	recorded in the player's save in one step that can't yield
	(Shared.Economy.Receipts), then the save is written (Saves.saveNow); only
	once it has landed is Roblox told PurchaseGranted. So rejoining, a
	server shutting down or two servers can't grant twice, and a crash
	before the write loses the grant and its record together, so Roblox
	asks again. A receipt for a player who isn't here (or isn't loaded)
	waits for the server they are in. While a product's prompt is open or
	its receipt is on the way, it isn't offered again ("busy").

	A product with a most (the Vault Expansion) also marks the purchase in the
	save before the prompt shows (Receipts.reserve), and counts marks against
	what's left, so a crash or a server hop can't sell one that won't fit. A
	mark goes with its receipt, when the prompt closes unbought, or after
	RECEIPT_GRACE of a later visit with no receipt (Roblox sends an unsettled
	receipt again when its buyer joins).

	Prompts: Purchases.prompt checks the item may be offered (created, not
	paid for already, the owning system can take it, not busy) and shows Roblox's
	prompt. The Store tab's Store.BuyPass { pass } intent uses it; product
	buttons on later screens call it from their own intents.
	Errors: "unknown", "not offered", "not loaded", "owned", "busy",
	"vault locked", "maxed", "couldn't save, try again", "prompt failed"

	Prices: every created pass and product's Robux price is read from Roblox
	(GetProductInfoAsync) in the background at start and every PRICE_REFRESH
	seconds, so screens never wait on it. It is the base price: Roblox's price
	tests show each player their own on the client.

	For other services:
	  Purchases.owns(player, passKey)        -> boolean   bought, on trial or gifted
	  Purchases.prompt(player, kind, key)    -> ok, error?   kind "pass" or "product".
	                                            Yields for a pass that reads as owned,
	                                            and for a product with a most
	  Purchases.price(kind, key)             -> Robux?   nil until Roblox has answered
	  Purchases.paid(player, passKey)        -> boolean?   paid for or gifted (not a
	                                            trial); nil if Roblox can't say. A yes is
	                                            kept and applied. Yields
	  Purchases.priceLevels(userIds)         -> userId -> level, or nil. Yields
	  Purchases.giftCredit(player, passKey)  -> unsent gifts, price level paid at
	  Purchases.sendGift(buyer, friend, passKey) -> ok, error?   "not loaded",
	                                            "no gift", "they already have it",
	                                            "busy", "couldn't save, try again",
	                                            "it's on its way to them". Yields
	  Purchases.giftPending(buyer, friendId, passKey) -> is one on its way to them
	  Purchases.onGiftDelivered(fn(buyer, friendId, passKey))  one that was on its
	                                            way has arrived
	  Purchases.onGiftWaiting(fn(buyer, passKey))  a gift was just bought, or was
	                                            unsent when its buyer joined

	To build:
	  [ ] The game's owner creates the passes and products (ids in Tables.Purchases)
	  [ ] Product buttons on the Vault and respec screens (UI hold)
]]

local MarketplaceService = game:GetService("MarketplaceService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerStore = require(script.Parent.Parent.Parent.Cloud.PlayerStore)
local EaglesTable = require(ReplicatedStorage.Shared.Tables.Eagles)
local GiftDelivery = require(ReplicatedStorage.Shared.Economy.GiftDelivery)
local Gifting = require(ReplicatedStorage.Shared.Economy.Gifting)
local Receipts = require(ReplicatedStorage.Shared.Economy.Receipts)
local PurchasesTable = require(ReplicatedStorage.Shared.Tables.Purchases)

local Purchases = {}

Purchases.Needs = { "Saves", "UiBridge", "Inventory", "Skills", "Eagles", "XpBoosts", "OwnedBrands", "StarterPack" }

local SECTION = "purchases"
local RECHECK_EVERY = 30 -- seconds between pass checks after one fails
local RECHECK_TRIES = 10
local DELIVER_WAIT_MOST = 300 -- seconds: a gift that keeps failing is retried less often, up to this
-- Seconds a receipt waits for the player's purchases to load: longer than a
-- load can take waiting out another server's lock on the save.
local LOAD_WAIT = PlayerStore.LOCK_SECONDS + 30
local LOAD_POLL = 0.25
local BUSY_FOR = 120 -- seconds an open prompt or a receipt on its way keeps a product off offer
local PRICE_REFRESH = 600 -- seconds between reads of every Robux price
local RECEIPT_GRACE = 300 -- seconds into a visit after which a mark with no receipt was never paid

local ON_ITS_WAY = "it's on its way to them"
-- A delivery result not listed here is its own error text.
local GIFT_ERRORS: { [string]: string } = {
	waiting = ON_ITS_WAY,
	["on its way"] = ON_ITS_WAY,
	taken = "they already have it",
	unsaved = "couldn't save, try again",
}

type Product = {
	canOffer: ((Player) -> (boolean, string?))?,
	room: ((Player) -> number)?, -- for a product with a most: how many more would fit
	-- Before a receipt not yet recorded is granted; may yield. Not ready: Roblox asks again.
	prepare: ((Player) -> (boolean, any))?,
	-- ok, error, retry; must not yield
	grant: (Player, prepared: any) -> (boolean, string?, boolean?),
	landed: ((Player) -> ())?, -- the grant is in the written save
}
type Session = {
	owned: { [string]: boolean }, -- Roblox's answer (a free trial is true)
	checked: { [string]: boolean }, -- passes Roblox answered for this session
	busy: { [string]: number }, -- product -> os.clock() it stays off offer until
	marks: { [string]: Receipts.Mark }, -- product -> this visit's mark for its open prompt
	delivering: boolean?, -- their gifts on the way are being tried again
	priceLevel: number?, -- the last Roblox answered
}

local services -- every other service, by name (set in init)
local sessions: { [Player]: Session } = {}
local loaded: { [Player]: boolean } = {} -- purchases repaired and ready
local passById: { [number]: string } = {}
local productById: { [number]: string } = {}
local prices: { [string]: number } = {} -- "<kind>:<key>" -> Robux, from Roblox
local giftListeners: { (Player, string) -> () } = {}
local deliveredListeners: { (Player, number, string) -> () } = {}

-- The player's session, made on first need: the save can load before PlayerAdded reaches us.
local function sessionOf(player: Player): Session
	local session = sessions[player]
	if session == nil then
		session = { owned = {}, checked = {}, busy = {}, marks = {} }
		sessions[player] = session
	end
	return session
end

local function bookOf(player: Player): Receipts.Book?
	local save = loaded[player] and services.Saves.get(player)
	return save and save[SECTION]
end

-- The owning systems answer "not loaded" until a player's save is in: that passes by itself.
local function retryUnloaded(ok: boolean, err: string?): (boolean, string?, boolean)
	return ok, err, err == "not loaded"
end

-- book.passes only ever holds a pass Roblox said was paid for (a free trial owns one too),
-- so it is both the fallback when Roblox can't answer and the proof for what's kept for good.
local function paidFor(book: Receipts.Book, pass: string): boolean
	return book.gifted[pass] == true or book.passes[pass] == true
end

local function tellGiftWaiting(buyer: Player, pass: string)
	for _, fn in giftListeners do
		task.spawn(fn, buyer, pass)
	end
end

-- What each pass does while owned.
local PASS_EFFECTS: { [string]: (Player, boolean) -> () } = {
	VaultUnlock = function(player, owned)
		services.Inventory.setVaultUnlocked(player, owned)
	end,
	FifthSlot = function(player, owned)
		services.Skills.setPassOwned(player, owned)
	end,
	DoubleXp = function(player, owned)
		services.XpBoosts.setPass(player, owned)
	end,
	DoubleMastery = function(player, owned)
		services.OwnedBrands.setMasteryBoost(player, owned)
	end,
	SecondBrandSlot = function(player, owned)
		services.OwnedBrands.setSecondSlot(player, owned)
	end,
	-- Its contents are for keeps, so a free trial doesn't get them.
	StarterPack = function(player, owned)
		local book = bookOf(player)
		if owned and book and paidFor(book, "StarterPack") then
			local ok, err = services.StarterPack.deliver(player)
			if not ok then
				warn(`[Purchases] some of {player.UserId}'s Starter Pack waits: {err}`)
			end
		end
	end,
}

-- What each product gives, and when it may be sold.
local PRODUCTS: { [string]: Product } = {
	VaultExpansion = {
		canOffer = function(player)
			if not Purchases.owns(player, "VaultUnlock") then
				return false, "vault locked"
			end
			if services.Inventory.vaultExpansionsLeft(player) <= 0 then
				return false, "maxed"
			end
			return true, nil
		end,
		room = function(player)
			return services.Inventory.vaultExpansionsLeft(player)
		end,
		grant = function(player)
			return retryUnloaded(services.Inventory.expandVault(player))
		end,
	},
	Respec = {
		grant = function(player)
			return retryUnloaded(services.Skills.grantRespecToken(player))
		end,
	},
}
for pack in EaglesTable.packs do
	PRODUCTS[pack] = {
		grant = function(player)
			return retryUnloaded(services.Eagles.grantPack(player, pack))
		end,
	}
end

-- Every developer product on sale: the table's, and each pass's gift.
local SOLD: { [string]: PurchasesTable.Entry } = table.clone(PurchasesTable.products)
for pass, entry in PurchasesTable.passes do
	local key = PurchasesTable.giftProduct(pass)
	SOLD[key] = { id = entry.giftId, name = `Gift: {entry.name}` }
	PRODUCTS[key] = {
		-- The price rule needs what the buyer paid at, so the receipt waits until it's known.
		prepare = function(player)
			local levels = Purchases.priceLevels({ player.UserId })
			local session = sessions[player]
			local level = levels and levels[player.UserId] or session and session.priceLevel
			return level ~= nil, level
		end,
		grant = function(player, priceLevel): (boolean, string?, boolean?)
			local book = bookOf(player)
			if book == nil then
				return false, "not loaded", true
			end
			Receipts.addCredit(book, pass, priceLevel)
			return true, nil, false
		end,
		landed = function(player)
			tellGiftWaiting(player, pass)
		end,
	}
end

-- priced: what screens show a price for (a gift's is on Roblox's prompt)
local PROMPTS = {
	pass = {
		entries = PurchasesTable.passes :: { [string]: PurchasesTable.Entry },
		priced = PurchasesTable.passes :: { [string]: PurchasesTable.Entry },
		show = MarketplaceService.PromptGamePassPurchase,
		info = Enum.InfoType.GamePass,
	},
	product = { entries = SOLD, priced = PurchasesTable.products, show = MarketplaceService.PromptProductPurchase, info = Enum.InfoType.Product },
}

-- Every pass and product in the table has its effect here, and nothing else does.
local function indexTable()
	local function index(entries: { [string]: PurchasesTable.Entry }, handled: { [string]: any }, byId: { [number]: string }, kind: string)
		for key, entry in entries do
			assert(handled[key], `Purchases: {kind} {key} has no effect`)
			assert(type(entry.id) == "number" and entry.id >= 0 and entry.id == math.floor(entry.id), `Purchases: {kind} {key} has a bad id`)
			if entry.id > 0 then
				assert(byId[entry.id] == nil, `Purchases: {kind} id {entry.id} is used twice`)
				byId[entry.id] = key
			end
		end
		for key in handled do
			assert(entries[key], `Purchases: {kind} effect {key} isn't in Tables.Purchases`)
		end
	end
	index(PurchasesTable.passes, PASS_EFFECTS, passById, "pass")
	index(SOLD, PRODUCTS, productById, "product")
end

-- Puts a pass's effect in step with everything that can make it owned.
local function apply(player: Player, pass: string)
	PASS_EFFECTS[pass](player, Purchases.owns(player, pass))
end

-- Yields until Roblox says whether they paid for a pass they own.
local function settlePaid(player: Player, pass: string)
	local session = sessions[player]
	for _ = 1, RECHECK_TRIES do
		if Purchases.paid(player, pass) ~= nil then
			return
		end
		task.wait(RECHECK_EVERY)
		if sessions[player] ~= session then
			return -- left
		end
	end
end

-- Keeps Roblox's answer for next time. A yes may be a free trial's, so it is
-- only kept once Roblox also says they paid (Purchases.paid records that).
local function keepAnswer(player: Player, pass: string)
	local session, book = sessions[player], bookOf(player)
	if session == nil or book == nil then
		return -- onLoaded comes back to it
	end
	if not session.owned[pass] then
		book.passes[pass] = nil
		services.Saves.dirty(player)
	elseif not paidFor(book, pass) then
		task.spawn(settlePaid, player, pass)
	end
end

-- Applies a pass's answer; one Roblox gave is kept for next time.
local function setOwned(player: Player, pass: string, owned: boolean, fromRoblox: boolean)
	local session = sessions[player]
	if session == nil then
		return -- left while Roblox was answering
	end
	session.owned[pass] = owned
	apply(player, pass)
	if fromRoblox then
		session.checked[pass] = true
		keepAnswer(player, pass)
	end
end

local function checkPasses(player: Player, try: number)
	local failed = false
	for pass, entry in PurchasesTable.passes do
		if player.Parent == nil or sessions[player] == nil then
			return -- left
		end
		if entry.id > 0 and not sessions[player].checked[pass] then
			local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, entry.id)
			if ok then
				setOwned(player, pass, owns == true, true)
			else
				failed = true
				warn(`[Purchases] couldn't check {pass} for {player.UserId} (try {try}): {owns}`)
			end
		end
	end
	if failed and try < RECHECK_TRIES then
		task.delay(RECHECK_EVERY, checkPasses, player, try + 1)
	end
end

local giftPorts: GiftDelivery.Ports = {
	book = bookOf,
	canWrite = function(player)
		return services.Saves.canWrite(player)
	end,
	saveNow = function(player)
		return services.Saves.saveNow(player)
	end,
	dirty = function(player)
		services.Saves.dirty(player)
	end,
	post = function(to, pass, giftId)
		-- They may have bought it themselves since the gift was first tried.
		return services.Saves.post(to, pass, giftId, function(save)
			local book = type(save) == "table" and save[SECTION]
			return type(book) == "table" and paidFor(Receipts.repair(book), pass)
		end)
	end,
}

local function receiveGift(player: Player, book: Receipts.Book, pass: string)
	book.gifted[pass] = true
	services.Saves.dirty(player)
end

-- A gift just left on a friend's key: if they're here they have it at once.
local function landGift(to: number, pass: string)
	local friend = Players:GetPlayerByUserId(to)
	local book = friend and bookOf(friend)
	if friend and book then
		receiveGift(friend, book, pass)
		apply(friend, pass)
	end
end

-- Delivers the buyer's parcels, again and less often while any can't arrive.
local function deliverWaiting(buyer: Player)
	local session = sessions[buyer]
	if session == nil or session.delivering then
		return
	end
	session.delivering = true
	local pause = RECHECK_EVERY
	while sessions[buyer] == session do
		for _, parcel in GiftDelivery.resume(giftPorts, buyer) do
			if parcel.result == "sent" then
				landGift(parcel.to, parcel.pass)
				for _, fn in deliveredListeners do
					task.spawn(fn, buyer, parcel.to, parcel.pass)
				end
			elseif parcel.result == "taken" then
				tellGiftWaiting(buyer, parcel.pass)
			end
		end
		local book = bookOf(buyer)
		if book == nil or next(book.outbox) == nil then
			break
		end
		task.wait(pause)
		pause = math.min(pause * 2, DELIVER_WAIT_MOST)
	end
	session.delivering = nil
end

-- Marks from an earlier visit that no receipt settles in this one were never paid.
local function dropUnpaidMarks(player: Player, book: Receipts.Book)
	if next(book.awaited) == nil then
		return
	end
	local stale, session = Receipts.awaiting(book), sessions[player]
	task.delay(RECEIPT_GRACE, function()
		local current = bookOf(player)
		if current == nil or sessions[player] ~= session then
			return -- left: their next visit starts the wait again
		end
		for product, marks in stale do
			for _, mark in marks do
				Receipts.unreserve(current, product, mark)
			end
		end
		services.Saves.dirty(player)
	end)
end

local function onLoaded(player: Player, save: any)
	local book, fixes = Receipts.repair(save[SECTION])
	save[SECTION] = book
	if #fixes > 0 then
		warn(`[Purchases] repaired {player.UserId}'s purchases: {table.concat(fixes, "; ")}`)
		services.Saves.dirty(player)
	end
	if player.Parent == nil then
		return -- already gone
	end
	loaded[player] = true
	local session = sessionOf(player)
	for pass in services.Saves.mail(player) do
		if PurchasesTable.passes[pass] and not book.gifted[pass] then
			receiveGift(player, book, pass)
		end
	end
	dropUnpaidMarks(player, book)
	for pass, entry in PurchasesTable.passes do
		if session.checked[pass] then
			keepAnswer(player, pass) -- answered (or bought) before the save was in
			apply(player, pass) -- again, now that a gift can count
		elseif entry.id > 0 then
			setOwned(player, pass, book.passes[pass] == true, false)
		elseif book.gifted[pass] then
			apply(player, pass)
		end
	end
	for pass in book.credits do
		if PurchasesTable.passes[pass] then
			tellGiftWaiting(player, pass)
		end
	end
	if next(book.outbox) ~= nil then
		task.spawn(deliverWaiting, player)
	end
	task.spawn(checkPasses, player, 1)
end

-- Yields until the player's purchases are repaired; false if they leave or it takes too long.
local function waitLoaded(player: Player): boolean
	local deadline = os.clock() + LOAD_WAIT
	while not loaded[player] do
		if player.Parent == nil or os.clock() > deadline then
			return false
		end
		task.wait(LOAD_POLL)
	end
	return true
end

local function processReceipt(info: any): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(info.PlayerId)
	if player == nil or not waitLoaded(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet -- granted where they are, once loaded
	end
	local book = bookOf(player)
	if book == nil then
		return Enum.ProductPurchaseDecision.NotProcessedYet -- the save is being let go (shutdown)
	end
	local purchaseId = tostring(info.PurchaseId)
	local product = productById[info.ProductId]
	local sold = product and PRODUCTS[product]
	local prepared = nil
	if sold and sold.prepare and book.receipts[purchaseId] == nil then
		local ready
		ready, prepared = sold.prepare(player)
		book = bookOf(player)
		if book == nil or not ready then
			return Enum.ProductPurchaseDecision.NotProcessedYet -- left meanwhile, or Roblox can't say yet
		end
	end
	local session = sessions[player]
	local open = if session and product then session.marks[product] else nil
	local outcome, why = Receipts.process(book, purchaseId, product, os.time(), function(key)
		return PRODUCTS[key].grant(player, prepared)
	end, open)
	if outcome == "retry" then
		warn(`[Purchases] receipt {purchaseId} for {player.UserId} waits: {why} (product id {info.ProductId})`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if product and session then
		session.busy[product] = nil
		if outcome ~= "duplicate" then
			session.marks[product] = nil
		end
	end
	if outcome == "refused" or outcome == "failed" then
		warn(`[Purchases] PAID BUT NOT GRANTED: receipt {purchaseId}, {product} for {player.UserId} ({outcome}: {why})`)
	end
	services.Saves.dirty(player)
	if not services.Saves.saveNow(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet -- the record is in; the next try only saves
	end
	if sold and sold.landed then
		sold.landed(player)
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

-- Reads every created pass and product's Robux price; a failed read keeps the last one.
local function readPrices()
	for kind, prompt in PROMPTS do
		for key, entry in prompt.priced do
			if entry.id > 0 then
				local ok, info = pcall(MarketplaceService.GetProductInfoAsync, MarketplaceService, entry.id, prompt.info)
				local robux = ok and type(info) == "table" and info.PriceInRobux
				if type(robux) == "number" then
					prices[`{kind}:{key}`] = robux
				else
					warn(`[Purchases] couldn't read the price of {kind} {key}: {if ok then "no price" else info}`)
				end
			end
		end
	end
end

-- API ------------------------------------------------------------------------------

function Purchases.price(kind: string, key: string): number?
	return prices[`{kind}:{key}`]
end

function Purchases.owns(player: Player, pass: string): boolean
	local session = sessions[player]
	if session == nil then
		return false
	end
	if session.owned[pass] then
		return true
	end
	local book = bookOf(player)
	return book ~= nil and book.gifted[pass] == true
end

function Purchases.paid(player: Player, pass: string): boolean?
	local entry = PurchasesTable.passes[pass]
	assert(entry, `Purchases.paid: no pass '{pass}'`)
	local book = bookOf(player)
	if book == nil then
		return nil
	end
	if paidFor(book, pass) then
		return true
	end
	if entry.id <= 0 then
		return false
	end
	local ok, ownership = pcall(function()
		return (MarketplaceService :: any):GetPassOwnershipAsync(player, entry.id)
	end)
	if not ok or type(ownership) ~= "table" then
		warn(`[Purchases] couldn't check whether {player.UserId} paid for {pass}: {ownership}`)
		return nil
	end
	if ownership.Owned ~= true then
		return false
	end
	local session, current = sessions[player], bookOf(player)
	if session and current then -- still here after the wait
		session.owned[pass] = true
		current.passes[pass] = true
		services.Saves.dirty(player)
		apply(player, pass)
	end
	return true
end

function Purchases.priceLevels(userIds: { number }): { [number]: number }?
	local ok, answer = pcall(function()
		return (MarketplaceService :: any):GetUsersPriceLevelsAsync(userIds)
	end)
	if not ok then
		warn(`[Purchases] couldn't read price levels: {answer}`)
		return nil
	end
	local levels = Gifting.priceLevels(answer)
	for userId, level in levels do
		local player = Players:GetPlayerByUserId(userId)
		local session = player and sessions[player]
		if session then
			session.priceLevel = level
		end
	end
	return levels
end

function Purchases.giftCredit(player: Player, pass: string): (number, number?)
	local book = bookOf(player)
	if book == nil then
		return 0, nil
	end
	return Receipts.credit(book, pass)
end

function Purchases.sendGift(buyer: Player, friend: Player, pass: string): (boolean, string?)
	local theirs = bookOf(friend)
	if theirs == nil then
		return false, GIFT_ERRORS["not loaded"]
	end
	if theirs.gifted[pass] then
		return false, GIFT_ERRORS.taken
	end
	local result = GiftDelivery.send(giftPorts, buyer, HttpService:GenerateGUID(false), pass, friend.UserId)
	if result == "sent" then
		landGift(friend.UserId, pass)
		return true, nil
	end
	if result == "waiting" then
		task.delay(RECHECK_EVERY, deliverWaiting, buyer) -- the write just failed: not at once
	end
	return false, GIFT_ERRORS[result] or result
end

Purchases.ON_ITS_WAY = ON_ITS_WAY

function Purchases.giftPending(buyer: Player, friendId: number, pass: string): boolean
	local book = bookOf(buyer)
	return book ~= nil and Receipts.giftPending(book, friendId, pass)
end

function Purchases.onGiftDelivered(fn: (Player, number, string) -> ())
	table.insert(deliveredListeners, fn)
end

function Purchases.onGiftWaiting(fn: (Player, string) -> ())
	table.insert(giftListeners, fn)
end

-- A prompt that took no money: the product is on offer again.
local function closeUnbought(player: Player, product: string)
	local session = sessions[player]
	if session == nil then
		return
	end
	session.busy[product] = nil
	local mark, book = session.marks[product], bookOf(player)
	if mark and book then
		session.marks[product] = nil
		Receipts.unreserve(book, product, mark)
		services.Saves.dirty(player)
	end
end

-- Marks a capped product in the written save before its prompt shows. Yields.
local function reserveMark(player: Player, session: Session, product: string, room: number): (boolean, string?)
	local book = bookOf(player)
	if book == nil then
		return false, "not loaded"
	end
	local mark, err = Receipts.reserve(book, product, room, os.time(), function()
		services.Saves.dirty(player)
		return services.Saves.saveNow(player)
	end)
	if mark == nil then
		return false, err
	elseif sessions[player] ~= session then
		return false, "not loaded" -- left while saving
	end
	session.marks[product] = mark
	return true, nil
end

function Purchases.prompt(player: Player, kind: string, key: any): (boolean, string?)
	local prompt = PROMPTS[kind]
	local entry = prompt and type(key) == "string" and prompt.entries[key]
	if not entry then
		return false, "unknown"
	end
	if entry.id <= 0 then
		return false, "not offered"
	end
	local session = sessions[player]
	if not loaded[player] or session == nil then
		return false, "not loaded"
	end
	if kind == "pass" then
		if Purchases.owns(player, key) then
			-- A free trial owns it too, and may still buy it.
			if Purchases.paid(player, key) ~= false then
				return false, "owned"
			end
			session = sessions[player]
			if session == nil then
				return false, "not loaded"
			end
		end
	else
		if (session.busy[key] or 0) > os.clock() then
			return false, "busy"
		end
		local canOffer = PRODUCTS[key].canOffer
		if canOffer then
			local ok, err = canOffer(player)
			if not ok then
				return false, err
			end
		end
		session.busy[key] = os.clock() + BUSY_FOR
		local room = PRODUCTS[key].room
		if room then
			local marked, err = reserveMark(player, session, key, room(player))
			if not marked then
				session.busy[key] = nil
				return false, err
			end
		end
	end
	local shown, err = pcall(prompt.show, MarketplaceService, player, entry.id)
	if not shown then
		closeUnbought(player, key)
		warn(`[Purchases] the {key} prompt failed: {err}`)
		return false, "prompt failed"
	end
	return true, nil
end

-- Lifecycle ------------------------------------------------------------------------

function Purchases.init(registry)
	services = registry
	services.Saves.section(SECTION, Receipts.new)
	indexTable()
end

function Purchases.start()
	services.Saves.onLoaded(onLoaded)
	MarketplaceService.ProcessReceipt = processReceipt
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, bought: boolean)
		local pass = passById[passId]
		if bought and pass then
			setOwned(player, pass, true, true)
		end
	end)
	MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId: number, productId: number, bought: boolean)
		local player = Players:GetPlayerByUserId(userId)
		local product = productById[productId]
		if not bought and player and product then
			closeUnbought(player, product)
		end
	end)
	services.UiBridge.on("Store.BuyPass", function(player, payload)
		return Purchases.prompt(player, "pass", payload.pass)
	end)
	task.spawn(function()
		while true do
			readPrices()
			task.wait(PRICE_REFRESH)
		end
	end)
	Players.PlayerAdded:Connect(sessionOf)
	for _, player in Players:GetPlayers() do
		sessionOf(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		sessions[player] = nil
		loaded[player] = nil
	end)
end

return Purchases
