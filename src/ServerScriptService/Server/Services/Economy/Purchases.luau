--!strict
--[[
	Purchases (server)
	Every Robux game pass and developer product (Tables.Purchases): who owns
	which pass this session, granting each product receipt exactly once, and
	showing Roblox's purchase prompt when a screen asks for one.

	Architecture: economy and monetization.
	Flow: MarketplaceService -> Purchases -> Inventory (the Vault), Skills
	(the fifth loadout slot, respec tokens), Eagles (the four Eagle packs);
	Purchases -> Saves (receipts)

	Passes: once the save is in, the last answer that worked (kept in the
	save) applies to any pass Roblox hasn't answered for yet this session,
	then Roblox is asked (UserOwnsGamePassAsync) and its answer wins. A check that fails is tried again every RECHECK_EVERY
	seconds, up to RECHECK_TRIES times. A pass bought in game applies the
	moment the prompt closes.

	Products: the game's one ProcessReceipt. A receipt is granted and
	recorded in the player's save in one step that can't yield
	(Shared.Economy.Receipts), then the save is written (Saves.saveNow); only
	once it has landed is Roblox told PurchaseGranted. So rejoining, a
	server shutting down or two servers can't grant twice, and a crash
	before the write loses the grant and its record together, so Roblox
	asks again. A receipt for a player who isn't here (or isn't loaded)
	waits for the server they are in. While a product's prompt is open or
	its receipt is on the way, it isn't offered again ("busy"), so a second
	purchase can't land on a Vault already at its most.

	Prompts: Purchases.prompt checks the item may be offered (created, not
	owned, the owning system can take it, not busy) and shows Roblox's
	prompt. The Store tab's Store.BuyPass { pass } intent uses it; product
	buttons on later screens call it from their own intents.
	Errors: "unknown", "not offered", "not loaded", "owned", "busy",
	"vault locked", "maxed", "prompt failed"

	Prices: every created pass and product's Robux price is read from Roblox
	(GetProductInfoAsync) in the background at start and every PRICE_REFRESH
	seconds, so screens never wait on it. It is the base price: Roblox's price
	tests show each player their own on the client.

	For other services:
	  Purchases.owns(player, passKey)        -> boolean   this session's answer
	  Purchases.prompt(player, kind, key)    -> ok, error?   kind "pass" or "product"
	  Purchases.price(kind, key)             -> Robux?   nil until Roblox has answered

	To build:
	  [ ] The game's owner creates the passes and products (ids in Tables.Purchases)
	  [ ] Product buttons on the Vault and respec screens (UI hold)
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerStore = require(script.Parent.Parent.Parent.Cloud.PlayerStore)
local EaglesTable = require(ReplicatedStorage.Shared.Tables.Eagles)
local Receipts = require(ReplicatedStorage.Shared.Economy.Receipts)
local PurchasesTable = require(ReplicatedStorage.Shared.Tables.Purchases)

local Purchases = {}

Purchases.Needs = { "Saves", "UiBridge", "Inventory", "Skills", "Eagles" }

local SECTION = "purchases"
local RECHECK_EVERY = 30 -- seconds between pass checks after one fails
local RECHECK_TRIES = 10
-- Seconds a receipt waits for the player's purchases to load: longer than a
-- load can take waiting out another server's lock on the save.
local LOAD_WAIT = PlayerStore.LOCK_SECONDS + 30
local LOAD_POLL = 0.25
local BUSY_FOR = 120 -- seconds an open prompt or a receipt on its way keeps a product off offer
local PRICE_REFRESH = 600 -- seconds between reads of every Robux price

type Product = {
	canOffer: ((Player) -> (boolean, string?))?,
	grant: (Player) -> (boolean, string?, boolean?), -- ok, error, retry; must not yield
}
type Session = {
	owned: { [string]: boolean },
	checked: { [string]: boolean }, -- passes Roblox answered for this session
	busy: { [string]: number }, -- product -> os.clock() it stays off offer until
}

local services -- every other service, by name (set in init)
local sessions: { [Player]: Session } = {}
local loaded: { [Player]: boolean } = {} -- purchases repaired and ready
local passById: { [number]: string } = {}
local productById: { [number]: string } = {}
local prices: { [string]: number } = {} -- "<kind>:<key>" -> Robux, from Roblox

-- The owning systems answer "not loaded" until a player's save is in: that passes by itself.
local function retryUnloaded(ok: boolean, err: string?): (boolean, string?, boolean)
	return ok, err, err == "not loaded"
end

-- What each pass does while owned.
local PASS_EFFECTS: { [string]: (Player, boolean) -> () } = {
	VaultUnlock = function(player, owned)
		services.Inventory.setVaultUnlocked(player, owned)
	end,
	FifthSlot = function(player, owned)
		services.Skills.setPassOwned(player, owned)
	end,
}

-- What each product gives, and when it may be sold.
local PRODUCTS: { [string]: Product } = {
	VaultExpansion = {
		canOffer = function(player)
			if not Purchases.owns(player, "VaultUnlock") then
				return false, "vault locked"
			end
			if not services.Inventory.canExpandVault(player) then
				return false, "maxed"
			end
			return true, nil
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

local PROMPTS = {
	pass = { entries = PurchasesTable.passes, show = MarketplaceService.PromptGamePassPurchase, info = Enum.InfoType.GamePass },
	product = { entries = PurchasesTable.products, show = MarketplaceService.PromptProductPurchase, info = Enum.InfoType.Product },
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
	index(PurchasesTable.products, PRODUCTS, productById, "product")
end


local function bookOf(player: Player): Receipts.Book?
	local save = loaded[player] and services.Saves.get(player)
	return save and save[SECTION]
end

-- Applies a pass's answer; one Roblox gave is kept as the fallback for next time.
local function setOwned(player: Player, pass: string, owned: boolean, fromRoblox: boolean)
	local session = sessions[player]
	if session == nil then
		return -- left while Roblox was answering
	end
	session.owned[pass] = owned
	PASS_EFFECTS[pass](player, owned)
	local book = bookOf(player)
	if fromRoblox then
		session.checked[pass] = true
		if book then
			book.passes[pass] = if owned then true else nil
			services.Saves.dirty(player)
		end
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

local function onLoaded(player: Player, save: any)
	local book, fixes = Receipts.repair(save[SECTION])
	save[SECTION] = book
	if #fixes > 0 then
		warn(`[Purchases] repaired {player.UserId}'s purchases: {table.concat(fixes, "; ")}`)
		services.Saves.dirty(player)
	end
	loaded[player] = true
	local session = sessions[player]
	if session == nil then
		return -- already gone
	end
	for pass, entry in PurchasesTable.passes do
		if entry.id <= 0 then
			continue
		elseif session.checked[pass] then
			book.passes[pass] = if session.owned[pass] then true else nil -- answered (or bought) before the save was in
			services.Saves.dirty(player)
		else
			setOwned(player, pass, book.passes[pass] == true, false)
		end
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
	local outcome, why = Receipts.process(book, purchaseId, product, os.time(), function(key)
		return PRODUCTS[key].grant(player)
	end)
	if outcome == "retry" then
		warn(`[Purchases] receipt {purchaseId} for {player.UserId} waits: {why} (product id {info.ProductId})`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local session = sessions[player]
	if product and session then
		session.busy[product] = nil
	end
	if outcome == "refused" or outcome == "failed" then
		warn(`[Purchases] PAID BUT NOT GRANTED: receipt {purchaseId}, {product} for {player.UserId} ({outcome}: {why})`)
	end
	services.Saves.dirty(player)
	if not services.Saves.saveNow(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet -- the record is in; the next try only saves
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

-- Reads every created pass and product's Robux price; a failed read keeps the last one.
local function readPrices()
	for kind, prompt in PROMPTS do
		for key, entry in prompt.entries do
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
	return session ~= nil and session.owned[pass] == true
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
			return false, "owned"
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
	end
	local shown, err = pcall(prompt.show, MarketplaceService, player, entry.id)
	if not shown then
		session.busy[key] = nil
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
		if not bought and player and product and sessions[player] then
			sessions[player].busy[product] = nil -- closed without buying: on offer again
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
	local function arrive(player: Player)
		sessions[player] = { owned = {}, checked = {}, busy = {} }
	end
	Players.PlayerAdded:Connect(arrive)
	for _, player in Players:GetPlayers() do
		arrive(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		sessions[player] = nil
		loaded[player] = nil
	end)
end

return Purchases
