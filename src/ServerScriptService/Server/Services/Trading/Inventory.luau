--!strict
--[[
	Inventory (server)
	Every item has its own serial number, so copies stand out.

	Architecture: Trading and auctions.
	Flow: TradeService -> Inventory -> TradeLog
	Network: InventoryRequests in, Inventory out

	The data lives in the player's save (Saves section "inventory") and the
	rules in Shared.Inventory.Model; this service is the only thing that
	changes it. It repairs the data as it loads, gives the starter kit once,
	answers the client's requests, moves overflow in whenever room opens,
	keeps the client's copy current (one whole snapshot, then a patch of
	only what changed, at most one a frame: Shared.Inventory.Sync) and
	names the worn weapons in Player attributes. Progression/PlayerBody puts
	the gear's armor and health on the character (Inventory.stats).

	Room (the user's design; numbers in Tables.Storage): the bag
	grows with the worn bag's space; the Vault is Robux only (a pass opens
	it, expansions grow it); any item can be locked for free. Locked and
	vaulted items can't be sold, dropped, traded or used up by quests and
	crafting (a locked worn tonic may still be drunk). Whether the
	player owns the pass is kept per session, never saved: Roblox knows.

	For other services:
	  Inventory.grant(player, key, count, why)   -> result?, error?
	      result = { placed, overflowed, ids, overflowIds }; a full bag loses
	      nothing (it waits in overflow and moves in when there is room); a
	      grant overflow can't hold (Model.OVERFLOW_MOST) is refused whole,
	      "overflow full"
	  Inventory.take(player, key, count, why)    -> ok, error?, records?   bag only, never
	      locked; all or nothing; records: what left, for giveBack
	  Inventory.giveBack(player, records, why)   puts back what take or removeFromBag
	      just returned, its source kept (a sale or hand-in that couldn't finish);
	      warns LOST if the player's save isn't loaded
	  Inventory.countOf(player, key)             -> number (anywhere: bag, worn, vault)
	  Inventory.bagCount(player, key)            -> copies take can take (in the bag, unlocked), 0 until loaded
	  Inventory.canExchange(player, takes, gives, why) -> ok, error?   whether taking every
	      { key, count } in takes from the bag, then granting every one in gives, would all
	      succeed (tried on a copy; a quest hand-in)
	  Inventory.roomFor(player, key)             -> how many fit in the bag now,
	      none of it to overflow (shops check it before selling); nil until loaded
	  Inventory.bag(player)                      -> { { serial, key, count, from } } the bag's
	      unlocked records in order, as copies: what may be sold or given away
	      (`from`: the grant's reason, which says how it was got)
	  Inventory.bagRecord(player, serial)        -> { key, count }? one bag record, a copy
	  Inventory.giveable(player, serial)         -> { serial, key, count, from }? one record
	      Inventory.bag would list (in the bag, unlocked), a copy
	  Inventory.removeFromBag(player, serial, why) -> record?, error?   a whole bag
	      record, gone for good (sold, used up); worn and locked items can't go
	  Inventory.worn(player, slot)               -> item key in that slot, or nil
	  Inventory.carries(player, key)             -> copies in the bag or worn, locked
	      ones too (a tool's use: the vault and overflow are not at hand)
	  Inventory.useWorn(player, slot, why)       -> ok, error?   uses up one of what
	      is worn in the slot (a tonic drunk), refilled from the bag's next stack
	  Inventory.appearance(player)               -> { [slot] = look key }: what shows
	      on the body (a cosmetic over the gear in its slot; Tables.Looks)
	  Inventory.stats(player)                    -> { maxHealth, armor }
	  Inventory.detach(player, serial, why)      -> record?, error?   (trades, escrow)
	  Inventory.attach(player, record, why)      -> ok, error?
	  Inventory.receive(player, record, why)     -> place?, error?   a record from a trade:
	      into the bag, or overflow when the bag is full ("bag" or "overflow")
	  Inventory.roomForRecords(player)           -> whole records receive can take
	      (free bag slots plus overflow's room); nil until loaded
	  Inventory.onChanged(fn(player, gear))  gear: whether the worn gear changed
	  The Vault's Robux items, for Services/Economy/Purchases (ids in Tables.Purchases):
	  Inventory.setVaultUnlocked(player, owned)  the Vault Unlock pass, on join
	      (UserOwnsGamePassAsync; fine before the save is in) and on purchase
	  Inventory.vaultExpansionsLeft(player)      -> number    how many more fit (0 until
	                                             loaded): gates the product's prompt
	  Inventory.expandVault(player)              -> ok, error?   one Vault Expansion
	      receipt; "maxed" past Tables.Storage.VAULT_STEPS_MOST
	All return nil/false with "not loaded" until the player's save is in.

	After every gear change (the character's Armor and MaxHealth from the gear
	are Progression/PlayerBody's, through Inventory.stats):
	  Player attribute "Sidearm" (and LongGun, Blade, Throwable)  the worn
	                      item's gun key (Tables.Guns) or item key, for the
	                      weapon code to read

	Requests (InventoryRequests: requestId, op, args):
	  equip { id }               unequip { slot, look? }    move { id, index }
	  sort {}                    discard { id, count? }     lock { id, locked }
	  toVault { id }             fromVault { id }           resync {} (a whole snapshot)
	  devGrant { key, count }    devVault { unlocked }      Studio only, for testing
	Each is answered with ('result', requestId, ok, error).

	Level comes from the Player's "Level" attribute (1 until the Experience
	system sets it).

	To build:
	  [x] Trades through detach/receive (TradeService)
	  [ ] Auctions through detach/attach (MarketService)
	  [x] Bags on sale (the General Store, Tables.Vendors)
	  [ ] Bags as Leatherworking recipes (needs a crafting runtime)
	  [x] Show worn gear and looks on the avatar (Wardrobe + Shared.Avatar.Dress;
	      only items with a `look` show: hats and boots so far)
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Items = require(ReplicatedStorage.Shared.Tables.Items)
local Net = require(ReplicatedStorage.Shared.Net)
local Shared = require(ReplicatedStorage.Shared.Inventory)

local Model = Shared.Model
local Slots = Shared.Slots
local Sync = Shared.Sync

local Inventory = {}

Inventory.Needs = { "Saves", "TradeLog" }

local WEAPON_SLOTS = { "Sidearm", "LongGun", "Blade", "Throwable" }
local REQUEST_STRING_MAX_LENGTH = 64 -- a serial or item key in a request longer than this is junk
local RESYNC_GAP = 2 -- seconds between whole snapshots a client may ask for

local services -- every other service, by name (set in init)

-- sync: what the client's copy was last sent
type State = { data: Model.Data, sync: Sync.Sender }
local states: { [Player]: State } = {}
local vaultOwners: { [Player]: boolean } = {} -- the Vault Unlock pass, this session
local lastResync: { [Player]: number } = {}
local resyncLater: { [Player]: boolean } = {} -- a whole snapshot waiting out RESYNC_GAP
local resync: (Player) -> () -- below, with the requests
local pending: { [Player]: boolean } = {} -- a snapshot to send this frame
local changedListeners: { (Player, boolean) -> () } = {}

local function newId(): string
	return (string.gsub(HttpService:GenerateGUID(false), "-", ""))
end

local function userTag(player: Player): string
	return "user:" .. tostring(player.UserId)
end

local function levelOf(player: Player): number
	local level = player:GetAttribute("Level")
	return if type(level) == "number" then level else 1
end

local function log(serial: string, key: string, count: number, from: string, to: string, why: string)
	services.TradeLog.record({ serial = serial, key = key, count = count, from = from, to = to, why = why, at = os.time() })
end

-- Wearing the gear --------------------------------------------------------------

local function wear(player: Player)
	local state = states[player]
	if state == nil then
		return
	end
	for _, slot in WEAPON_SLOTS do
		local id = state.data.equipped[slot]
		local record = id and state.data.items[id]
		local def = record and Items[record.key]
		player:SetAttribute(slot, if def then def.gun or record.key else nil)
	end
end

-- After every change: overflow moves in if room opened, the save and the
-- client catch up, and listeners hear of it.
local function changed(player: Player, gear: boolean)
	local state = states[player]
	if state and #state.data.overflow > 0 and Model.free(state.data) > 0 then
		Model.drain(state.data, newId)
	end
	pending[player] = true
	services.Saves.dirty(player)
	if gear then
		wear(player)
	end
	for _, fn in changedListeners do
		task.spawn(fn, player, gear)
	end
end

local function flush()
	for player in pending do
		local state = states[player]
		if state and player.Parent then
			local kind, rev, body = Sync.nextMessage(state.sync, Model.snapshot(state.data, vaultOwners[player] == true))
			if kind then
				Net.toPlayer("Inventory", player, kind, rev, body)
			end
		end
	end
	table.clear(pending)
end

-- Loading ------------------------------------------------------------------------

local function giveStarterKit(player: Player, data: Model.Data)
	for key, def in Items do
		if def.starter and not def.retired then
			local result = Model.grant(data, key, def.starter, "starter", os.time(), newId)
			if result then
				for _, id in result.ids do
					log(id, key, def.starter, "world:starter", userTag(player), "starter")
					if def.slot and data.equipped[def.slot] == nil and def.kind ~= "Cosmetic" then
						Model.equip(data, id, 1)
					end
				end
			end
		end
	end
	data.starterGiven = true
end

local function onLoaded(player: Player, save: any)
	local data, fixes = Model.repair(save.inventory, newId)
	save.inventory = data
	if #fixes > 0 then
		warn(`[Inventory] repaired {player.UserId}'s inventory: {table.concat(fixes, "; ")}`)
		services.Saves.dirty(player)
	end
	local state: State = { data = data, sync = Sync.sender() }
	states[player] = state
	if not data.starterGiven then
		giveStarterKit(player, data)
	end
	changed(player, true)
end

-- A whole snapshot next flush, at most one per RESYNC_GAP: one asked for
-- sooner goes out when the gap is up, so the client always catches up.
resync = function(player: Player)
	local state = states[player]
	if state == nil or Sync.sendsWholeNext(state.sync) or resyncLater[player] then
		return -- one is already on its way
	end
	local wait = RESYNC_GAP - (os.clock() - (lastResync[player] or -math.huge))
	if wait > 0 then
		resyncLater[player] = true
		task.delay(wait, function()
			resyncLater[player] = nil
			resync(player)
		end)
		return
	end
	lastResync[player] = os.clock()
	Sync.restart(state.sync)
	pending[player] = true
end

-- Requests -----------------------------------------------------------------------

local function isString(v: any, most: number): boolean
	return type(v) == "string" and #v > 0 and #v <= most
end

local handlers: { [string]: (Player, State, any) -> (boolean, string?, boolean?) } = {}

-- Each returns (ok, error, gearChanged).
handlers.equip = function(player, state, args)
	if not isString(args.id, REQUEST_STRING_MAX_LENGTH) then
		return false, "bad request"
	end
	local ok, err = Model.equip(state.data, args.id, levelOf(player))
	return ok, err, true
end

handlers.unequip = function(_player, state, args)
	if not isString(args.slot, 32) or Slots.info[args.slot] == nil then
		return false, "bad request"
	end
	local ok, err = Model.unequip(state.data, args.slot, args.look == true)
	return ok, err, true
end

handlers.move = function(_player, state, args)
	if not isString(args.id, REQUEST_STRING_MAX_LENGTH) or type(args.index) ~= "number" then
		return false, "bad request"
	end
	return Model.move(state.data, args.id, args.index)
end

handlers.sort = function(_player, state, _args)
	return Model.sort(state.data)
end

handlers.discard = function(player, state, args)
	if not isString(args.id, REQUEST_STRING_MAX_LENGTH) or (args.count ~= nil and type(args.count) ~= "number") then
		return false, "bad request"
	end
	-- Only from the bag and unlocked: nothing worn, vaulted or locked is thrown away by accident.
	local taken, err = Model.discard(state.data, args.id, args.count)
	if taken == nil then
		return false, err
	end
	log(args.id, taken.key, taken.count, userTag(player), "void:discard", "discard")
	return true, nil
end

handlers.lock = function(_player, state, args)
	if not isString(args.id, REQUEST_STRING_MAX_LENGTH) or type(args.locked) ~= "boolean" then
		return false, "bad request"
	end
	return Model.setLocked(state.data, args.id, args.locked)
end

-- A request naming one serial: checks it, then runs `fn`.
local function bySerial(fn: (Player, State, string) -> (boolean, string?)): (Player, State, any) -> (boolean, string?)
	return function(player, state, args)
		if not isString(args.id, REQUEST_STRING_MAX_LENGTH) then
			return false, "bad request"
		end
		return fn(player, state, args.id)
	end
end

handlers.toVault = bySerial(function(player, state, id)
	return Model.toVault(state.data, id, vaultOwners[player] == true)
end)

handlers.fromVault = bySerial(function(_player, state, id)
	return Model.fromVault(state.data, id)
end)

handlers.devGrant = function(player, state, args)
	if not RunService:IsStudio() then
		return false, "bad request"
	end
	if not isString(args.key, REQUEST_STRING_MAX_LENGTH) or type(args.count) ~= "number" then
		return false, "bad request"
	end
	local result, err = Model.grant(state.data, args.key, args.count, "dev", os.time(), newId)
	if result == nil then
		return false, err
	end
	for _, id in result.ids do
		log(id, args.key, args.count, "world:dev", userTag(player), "dev")
	end
	return true, nil
end

-- Studio only: open or shut the Vault without buying it (this session only, never saved).
handlers.devVault = function(player, _state, args)
	if not RunService:IsStudio() or type(args.unlocked) ~= "boolean" then
		return false, "bad request"
	end
	vaultOwners[player] = args.unlocked or nil
	return true, nil
end

local function onRequest(player: Player, requestId: any, op: any, args: any)
	if type(requestId) ~= "number" or type(op) ~= "string" then
		return
	end
	local function answer(ok: boolean, err: string?)
		Net.toPlayer("Inventory", player, "result", requestId, ok, err)
	end
	local state = states[player]
	if state == nil then
		answer(false, "not loaded")
		return
	end
	if op == "resync" then -- the client missed a patch: send it all again, nothing to save
		answer(true)
		resync(player)
		return
	end
	local handler = handlers[op]
	if handler == nil or type(args) ~= "table" then
		answer(false, "bad request")
		return
	end
	local ok, err, gear = handler(player, state, args)
	if ok then
		changed(player, gear == true)
	end
	answer(ok, err)
end

-- API ------------------------------------------------------------------------------

function Inventory.grant(player: Player, key: string, count: number, why: string)
	local state = states[player]
	if state == nil then
		return nil, "not loaded"
	end
	local result, err = Model.grant(state.data, key, count, why, os.time(), newId)
	if result == nil then
		return nil, err
	end
	for _, ids in { result.ids, result.overflowIds } do
		for _, id in ids do
			log(id, key, count, "world:" .. why, userTag(player), why)
		end
	end
	changed(player, false)
	return result, nil
end

function Inventory.take(player: Player, key: string, count: number, why: string): (boolean, string?, { Model.Loose }?)
	local state = states[player]
	if state == nil then
		return false, "not loaded", nil
	end
	local ok, err, taken = Model.takeKey(state.data, key, count)
	if ok then
		log("-", key, count, userTag(player), "void:" .. why, why)
		changed(player, false)
	end
	return ok, err, taken
end

function Inventory.giveBack(player: Player, records: { Model.Loose }, why: string)
	local state = states[player]
	if state == nil then
		warn(`[Inventory] LOST {#records} records of {player.UserId} ({why}): not loaded`)
		return
	end
	for _, landed in Model.giveBack(state.data, records, newId) do
		log(landed.id :: string, landed.key, landed.count, "void:" .. why, userTag(player), why)
	end
	changed(player, false)
end

function Inventory.countOf(player: Player, key: string): number
	local state = states[player]
	return if state then Model.countOf(state.data, key) else 0
end

function Inventory.bagCount(player: Player, key: string): number
	local state = states[player]
	return if state then Model.bagCount(state.data, key) else 0
end

function Inventory.canExchange(player: Player, takes: { { key: string, count: number } }, gives: { { key: string, count: number } }, why: string): (boolean, string?)
	local state = states[player]
	if state == nil then
		return false, "not loaded"
	end
	return Model.canExchange(state.data, takes, gives, why)
end

function Inventory.roomFor(player: Player, key: string): number?
	local state = states[player]
	return if state then Model.roomFor(state.data, key) else nil
end

type BagEntry = { serial: string, key: string, count: number, from: string }

function Inventory.bag(player: Player): { BagEntry }
	local state = states[player]
	local out = {}
	if state == nil then
		return out
	end
	for _, id in state.data.bag do
		local record = state.data.items[id]
		-- In the bag already, so only the lock is left of Model.canGiveAway.
		if record and not Model.isLocked(state.data, id) then
			table.insert(out, { serial = id, key = record.key, count = record.count, from = record.from })
		end
	end
	return out
end

function Inventory.giveable(player: Player, serial: string): BagEntry?
	local state = states[player]
	if state == nil or not Model.canGiveAway(state.data, serial) then
		return nil
	end
	local record = state.data.items[serial]
	return { serial = serial, key = record.key, count = record.count, from = record.from }
end

function Inventory.bagRecord(player: Player, serial: string): { key: string, count: number }?
	local state = states[player]
	local record = state and table.find(state.data.bag, serial) and state.data.items[serial]
	return if record then { key = record.key, count = record.count } else nil
end

-- Lifts a whole bag record out (worn items can't go); `to` names where it
-- went in the trade log: "void:" (gone for good) or "held:" (trades, escrow).
local function lift(player: Player, serial: string, to: string, why: string)
	local state = states[player]
	if state == nil then
		return nil, "not loaded"
	end
	local record, err = Model.detach(state.data, serial)
	if record then
		log(serial, record.key, record.count, userTag(player), to .. why, why)
		changed(player, false)
	end
	return record, err
end

function Inventory.removeFromBag(player: Player, serial: string, why: string)
	return lift(player, serial, "void:", why)
end

function Inventory.worn(player: Player, slot: string): string?
	local state = states[player]
	local id = state and state.data.equipped[slot]
	local record = id and state.data.items[id]
	return record and record.key
end

function Inventory.carries(player: Player, key: string): number
	local state = states[player]
	return if state then Model.carried(state.data, key) else 0
end

function Inventory.useWorn(player: Player, slot: string, why: string): (boolean, string?)
	local state = states[player]
	if state == nil then
		return false, "not loaded"
	end
	local taken, err = Model.useWorn(state.data, slot)
	if taken == nil then
		return false, err
	end
	log(taken.id, taken.key, taken.count, userTag(player), "void:" .. why, why)
	changed(player, true)
	return true, nil
end

function Inventory.appearance(player: Player): { [string]: string }
	local state = states[player]
	local shown = {}
	if state == nil then
		return shown
	end
	for slot, info in Slots.info do
		if info.group ~= "gear" then
			continue
		end
		local id = state.data.looks[slot] or state.data.equipped[slot]
		local record = id and state.data.items[id]
		local def = record and Items[record.key]
		if def and def.look then
			shown[slot] = def.look
		end
	end
	return shown
end

function Inventory.stats(player: Player): Model.Stats
	local state = states[player]
	return if state then Model.stats(state.data) else { maxHealth = 0, armor = 0 }
end

function Inventory.detach(player: Player, serial: string, why: string)
	return lift(player, serial, "held:", why)
end

function Inventory.attach(player: Player, record: Model.Loose, why: string)
	local state = states[player]
	if state == nil then
		return false, "not loaded"
	end
	local ok, err = Model.attach(state.data, record)
	if ok then
		log(record.id :: string, record.key, record.count, "held:" .. why, userTag(player), why)
		changed(player, false)
	end
	return ok, err
end

function Inventory.receive(player: Player, record: Model.Loose, why: string): (string?, string?)
	local state = states[player]
	if state == nil then
		return nil, "not loaded"
	end
	local place, err = Model.receive(state.data, record)
	if place then
		log(record.id :: string, record.key, record.count, "held:" .. why, userTag(player), why)
		changed(player, false)
	end
	return place, err
end

function Inventory.roomForRecords(player: Player): number?
	local state = states[player]
	return if state then Model.roomForRecords(state.data) else nil
end

function Inventory.onChanged(fn: (Player, boolean) -> ())
	table.insert(changedListeners, fn)
end

-- Works before the save is in: ownership is session state, kept apart from the save.
function Inventory.setVaultUnlocked(player: Player, owned: boolean)
	if (vaultOwners[player] == true) ~= owned then
		vaultOwners[player] = owned or nil
		if states[player] then
			pending[player] = true -- only the client's copy changes; nothing to save
		end
	end
end

function Inventory.vaultExpansionsLeft(player: Player): number
	local state = states[player]
	return if state then Model.vaultExpansionsLeft(state.data) else 0
end

function Inventory.expandVault(player: Player): (boolean, string?)
	local state = states[player]
	if state == nil then
		return false, "not loaded"
	end
	local ok, err = Model.expandVault(state.data)
	if ok then
		changed(player, false)
	end
	return ok, err
end

-- Lifecycle ---------------------------------------------------------------------------

function Inventory.init(registry)
	services = registry
	services.Saves.section("inventory", Model.new)
end

function Inventory.start()
	services.Saves.onLoaded(onLoaded)
	Net.on("InventoryRequests", onRequest)
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
		pending[player] = nil
		vaultOwners[player] = nil
		lastResync[player] = nil
		resyncLater[player] = nil
	end)
	RunService.Heartbeat:Connect(flush)
end

return Inventory
