--!strict
--[[
	Purchases (server)
	Every Robux game pass and developer product (Tables.Purchases): who owns
	which pass this session, granting each product receipt exactly once, and
	showing Roblox's purchase prompt when a screen asks for one.

	Architecture: economy and monetization.
	Flow: MarketplaceService -> Purchases -> Inventory (the Vault), Skills
	(the fifth loadout slot, respec tokens); Purchases -> Saves (receipts)

	Passes are checked when a player joins (UserOwnsGamePassAsync) and set
	the moment one is bought in game. When Roblox can't be asked, the last
	answer that worked (kept in the save) stands in, and the check is tried
	again every RECHECK_EVERY seconds, RECHECK_TRIES times.

	Products have one ProcessReceipt for the whole game. A receipt is
	granted and recorded in the player's save in one step that can't yield
	(Shared.Economy.Receipts), then the save is written (Saves.saveNow); only
	once it has landed is Roblox told PurchaseGranted. So rejoining, a
	server shutting down or two servers can't grant twice, and a crash
	before the write loses the grant and its record together, so Roblox
	asks again. A receipt for a player not in this server (or still
	loading) waits for the server they are in.

	Requests (PurchaseRequests: op, key) -> ok, error?
	  "pass", key / "product", key: the server checks it may be offered
	  (created, not owned already, the owning system can take it) and then
	  shows Roblox's prompt. Errors: "unknown", "not offered", "owned",
	  "not loaded", "vault locked", "maxed", "prompt failed"

	For other services:
	  Purchases.owns(player, passKey) -> boolean   this session's answer

	To build:
	  [ ] Buttons on the screens that send PurchaseRequests (UI hold)
	  [ ] The game's owner creates the passes and products (ids in Tables.Purchases)
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Receipts = require(ReplicatedStorage.Shared.Economy.Receipts)
local PurchasesTable = require(ReplicatedStorage.Shared.Tables.Purchases)

local Purchases = {}

Purchases.Needs = { "Saves", "Inventory", "Skills" }

local SECTION = "purchases"
local RECHECK_EVERY = 30 -- seconds between pass checks after one fails
local RECHECK_TRIES = 10
local LOAD_WAIT = 30 -- seconds a receipt waits for the player's save

type Product = {
	canOffer: (Player) -> (boolean, string?),
	grant: (Player) -> (boolean, string?), -- must not yield
}
type Session = {
	owned: { [string]: boolean },
	checked: { [string]: boolean }, -- passes Roblox answered for this session
	unsaved: { [string]: boolean }, -- answers to keep once the save is in
}

local services -- every other service, by name (set in init)
local sessions: { [Player]: Session } = {}
local passById: { [number]: string } = {}
local productById: { [number]: string } = {}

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
			return services.Inventory.expandVault(player)
		end,
	},
	Respec = {
		canOffer = function()
			return true, nil
		end,
		grant = function(player)
			return services.Skills.grantRespecToken(player)
		end,
	},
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

local function sessionOf(player: Player): Session
	local session = sessions[player]
	if session == nil then
		session = { owned = {}, checked = {}, unsaved = {} }
		sessions[player] = session
	end
	return session
end

local function bookOf(player: Player): Receipts.Book?
	local save = services.Saves.get(player)
	return save and save[SECTION]
end

-- Applies a pass's answer; a checked one is kept as the fallback for next time.
local function setOwned(player: Player, pass: string, owned: boolean, checked: boolean)
	if player.Parent == nil then
		return -- left while Roblox was answering
	end
	local session = sessionOf(player)
	session.owned[pass] = owned
	PASS_EFFECTS[pass](player, owned)
	if checked then
		session.checked[pass] = true
		local book = bookOf(player)
		if book then
			Receipts.rememberPass(book, pass, owned)
			services.Saves.dirty(player)
		else
			session.unsaved[pass] = owned
		end
	end
end

local function checkPasses(player: Player, try: number)
	if player.Parent == nil then
		return
	end
	local failed = false
	for pass, entry in PurchasesTable.passes do
		if entry.id > 0 and not sessionOf(player).checked[pass] then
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
	local session = sessionOf(player)
	for pass, owned in session.unsaved do
		Receipts.rememberPass(book, pass, owned)
		services.Saves.dirty(player)
	end
	table.clear(session.unsaved)
	-- Passes Roblox hasn't answered for yet: the last answer that worked stands in.
	for pass, entry in PurchasesTable.passes do
		if entry.id > 0 and not session.checked[pass] then
			setOwned(player, pass, Receipts.lastKnownPass(book, pass), false)
		end
	end
end

local function processReceipt(info: any): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(info.PlayerId)
	if player == nil then
		return Enum.ProductPurchaseDecision.NotProcessedYet -- granted where they are
	end
	local save = services.Saves.waitFor(player, LOAD_WAIT)
	if save == nil then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local purchaseId = tostring(info.PurchaseId)
	local product = productById[info.ProductId]
	local outcome, why = Receipts.process(save[SECTION], purchaseId, product, os.time(), function(key)
		return PRODUCTS[key].grant(player)
	end)
	if outcome == "retry" then
		warn(`[Purchases] receipt {purchaseId} for {player.UserId} waits: {why} (product id {info.ProductId})`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if outcome == "refused" then
		warn(`[Purchases] PAID BUT NOT GRANTED: receipt {purchaseId}, {product} for {player.UserId}: {why}`)
	end
	services.Saves.dirty(player)
	if not services.Saves.saveNow(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet -- the record is in; the next try only saves
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

local function prompt(fn: () -> ()): (boolean, string?)
	local ok, err = pcall(fn)
	if not ok then
		warn(`[Purchases] a prompt failed: {err}`)
		return false, "prompt failed"
	end
	return true, nil
end

local function onRequest(player: Player, op: any, key: any): (boolean, string?)
	if op == "pass" and type(key) == "string" and PurchasesTable.passes[key] then
		local id = PurchasesTable.passes[key].id
		if id <= 0 then
			return false, "not offered"
		end
		if Purchases.owns(player, key) then
			return false, "owned"
		end
		return prompt(function()
			MarketplaceService:PromptGamePassPurchase(player, id)
		end)
	elseif op == "product" and type(key) == "string" and PurchasesTable.products[key] then
		local id = PurchasesTable.products[key].id
		if id <= 0 then
			return false, "not offered"
		end
		if bookOf(player) == nil then
			return false, "not loaded"
		end
		local ok, err = PRODUCTS[key].canOffer(player)
		if not ok then
			return false, err
		end
		return prompt(function()
			MarketplaceService:PromptProductPurchase(player, id)
		end)
	end
	return false, "unknown"
end

-- API ------------------------------------------------------------------------------

function Purchases.owns(player: Player, pass: string): boolean
	local session = sessions[player]
	return session ~= nil and session.owned[pass] == true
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
	Net.onInvoke("PurchaseRequests", onRequest)
	Players.PlayerAdded:Connect(function(player)
		checkPasses(player, 1)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(checkPasses, player, 1)
	end
	Players.PlayerRemoving:Connect(function(player)
		sessions[player] = nil
	end)
end

return Purchases
