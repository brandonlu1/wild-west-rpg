--!strict
--[[
	TradeService (server)
	Trades between two players on the same server (design p9, F15): both put
	up offers, both confirm, a 3-second lock, then one swap that a crash
	can't split. Items only: no dollars (T51).

	Architecture: Trading and auctions.
	Flow: TradeService -> Inventory -> TradeLog; TradeRules checks first
	Network: the placeholder screens through UiBridge. TradeRequests (Net) is
	kept for the real trade window.

	How a trade runs:
	  ask      PlayerActions.Trade {player} shows the other player the TradeRequest
	           popup. One request out and one in per player; it lapses after
	           Rules.INVITE_SECONDS; after a decline the asker waits ASK_AGAIN_SECONDS
	  open     TradeRequest.Accept {token} opens the Trade screen for both
	  offer    Trade.Add / Trade.Remove {serial}: a bag record that may leave
	           (TradeRules). The server keeps both offers (Shared/Trading/Deal);
	           a client only names serials
	  confirm  Trade.Confirm {rev}: refused when the offers changed since that
	           player's screen was drawn. Both confirmed starts the lock
	  change   any change to an offer (or an offered stack changing in the bag)
	           clears both confirmations and the lock
	  swap     when the lock runs out, everything is checked again and Escrow
	           moves the records by serial (why a crash can't dupe or lose them)
	  cancel   Trade.Cancel (closing the screen), leaving, or IDLE_SECONDS with no
	           change; nothing has moved before the swap, so nothing goes back

	Save section "trades" (Escrow): records waiting between two saves while a
	swap is decided, and the ids of this player's last trades. A save that
	loads with records waiting settles them before the player can trade again.

	Studio only: the F6 sample player card names a made-up player, so its
	Trade button asks the one other player in the test server.

	Not yet: nothing in a live game opens PlayerActions (the player card), so
	live players have no way to start a trade until that card's backend exists.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Deal = require(ReplicatedStorage.Shared.Trading.Deal)
local Items = require(ReplicatedStorage.Shared.Tables.Items)
local Rules = require(ReplicatedStorage.Shared.Trading.Rules)
local Escrow = require(script.Escrow)

local TradeService = {}

TradeService.Needs = { "Saves", "Inventory", "TradeRules", "TradeLog", "UiBridge" }

local SECTION = "trades"
local SWEEP_SECONDS = 5 -- how often lapsed requests and idle trades are looked for
local SETTLE_RETRY_SECONDS = 30 -- a swap whose key couldn't be written is tried again this often
local SETTLE_TRIES = 10 -- then it waits for the player's next load
local INVITE_TEXT = "Wants to trade."

type Invite = { token: string, from: Player, to: Player, ends: number }
type Trade = { deal: Deal.Deal, players: { Player } } -- players[i] offers deal.offers[i]
type BagEntry = { serial: string, key: string, count: number, from: string }
type Intent = (Player, { [string]: any }) -> string? -- answers a Rules code, nil when it worked

local services -- every other service, by name (set in init)
local inviteTo: { [Player]: Invite } = {} -- the request a player is being asked
local inviteFrom: { [Player]: Invite } = {} -- the request a player has sent
local trades: { [Player]: Trade } = {}
local declinedAt: { [Player]: { [Player]: number } } = {} -- who said no to whom, and when
local settling: { [Player]: boolean } = {}
local pushQueued: { [Player]: boolean } = {}

local function newId(): string
	return (string.gsub(HttpService:GenerateGUID(false), "-", ""))
end

local function nameOf(key: string): string
	local def = Items[key]
	return if def then def.name else key
end

local function sideOf(trade: Trade, player: Player): number
	return if trade.players[1] == player then 1 else 2
end

local function otherSide(side: number): number
	return 3 - side -- sides are 1 and 2
end

local function partnerOf(trade: Trade, player: Player): Player
	return trade.players[otherSide(sideOf(trade, player))]
end

local function sectionOf(player: Player): Escrow.Section?
	local save = services.Saves.get(player)
	return save and save[SECTION]
end

local ports: Escrow.Ports = {
	section = sectionOf,
	canWrite = function(player)
		return services.Saves.canWrite(player)
	end,
	saveNow = function(player)
		return services.Saves.saveNow(player)
	end,
	dirty = function(player)
		services.Saves.dirty(player)
	end,
	detach = function(player, serial, id)
		return services.Inventory.detach(player, serial, `trade:{id}`)
	end,
	receive = function(player, loose, id)
		return services.Inventory.receive(player, loose, `trade:{id}`)
	end,
	settle = function(id, proposal)
		return services.TradeLog.settle(id, proposal)
	end,
	now = os.time,
	warn = warn,
}

-- What `player` may offer the other side: bag records that may leave and pass TradeRules.
local function offerable(trade: Trade, player: Player): { BagEntry }
	local other = partnerOf(trade, player)
	local out = {}
	for _, entry in services.Inventory.bag(player) do
		if services.TradeRules.itemProblem(player, other, entry.key, entry.from) == nil then
			table.insert(out, entry)
		end
	end
	return out
end

-- One record of `player`'s, as it stands, if they may still offer it.
local function offerableRecord(trade: Trade, player: Player, serial: string): BagEntry?
	local entry = services.Inventory.giveable(player, serial)
	if entry and services.TradeRules.itemProblem(player, partnerOf(trade, player), entry.key, entry.from) == nil then
		return entry
	end
	return nil
end

-- The screen -------------------------------------------------------------------

local function rows(lines: { Deal.Line }): { any }
	local out = {}
	for _, line in lines do
		table.insert(out, { serial = line.serial, item = line.key, name = nameOf(line.key), count = line.count })
	end
	return out
end

-- Data for the Trade screen (Shared/Screens/Town), as `player` sees it.
local function screenFor(trade: Trade, player: Player): { [string]: any }
	local deal = trade.deal
	local side, other = sideOf(trade, player), otherSide(sideOf(trade, player))
	local offered = {}
	for _, line in deal.offers[side] do
		offered[line.serial] = true
	end
	local bag: { Deal.Line } = {}
	for _, entry in offerable(trade, player) do
		if not offered[entry.serial] then
			table.insert(bag, entry)
		end
	end
	local lockEnds = deal.lockEnds
	return {
		with = trade.players[other].DisplayName,
		youConfirmed = deal.confirmed[side],
		theyConfirmed = deal.confirmed[other],
		lock = if lockEnds then math.max(1, math.ceil(lockEnds - os.clock())) else Rules.LOCK_SECONDS,
		locking = lockEnds ~= nil,
		rev = deal.rev,
		mine = rows(deal.offers[side]),
		theirs = rows(deal.offers[other]),
		bag = rows(bag),
	}
end

-- A screen catches up once, at the end of this frame, however many changes it had.
-- `only`: just that player's screen (their bag changed, the offers didn't).
local function push(trade: Trade, only: Player?)
	for _, player in trade.players do
		if (only == nil or player == only) and not pushQueued[player] then
			pushQueued[player] = true
			task.defer(function()
				pushQueued[player] = nil
				local current = trades[player]
				if current and player.Parent then
					services.UiBridge.set(player, "Trade", screenFor(current, player))
				end
			end)
		end
	end
end

-- Requests ---------------------------------------------------------------------

local function dropInvite(invite: Invite, closePopup: boolean)
	if inviteTo[invite.to] ~= invite then
		return -- dropped already
	end
	inviteTo[invite.to] = nil
	inviteFrom[invite.from] = nil
	if closePopup and invite.to.Parent then
		services.UiBridge.close(invite.to, "TradeRequest")
	end
end

-- Drops the request a player sent and the one they were being asked.
local function dropInvitesOf(player: Player)
	local sent, asked = inviteFrom[player], inviteTo[player]
	if sent then
		dropInvite(sent, true)
	end
	if asked then
		dropInvite(asked, true)
	end
end

-- Why `player` can't start a trade with `other` (a Rules code), or nil.
local function startProblem(player: Player, other: Player): string?
	if other == player then
		return "yourself"
	end
	if trades[player] then
		return "trading"
	end
	if trades[other] then
		return "they're trading"
	end
	local mine, theirs = sectionOf(player), sectionOf(other)
	if mine == nil then
		return "not loaded"
	end
	if theirs == nil then
		return "not here"
	end
	if settling[player] or Escrow.pending(mine) then
		return "settling"
	end
	if settling[other] or Escrow.pending(theirs) then
		return "their settling"
	end
	if not services.TradeRules.canTrade(player) then
		return "level"
	end
	if not services.TradeRules.canTrade(other) then
		return "their level"
	end
	return nil
end

-- The player a PlayerActions card names (its `player` is a UserId).
local function findPlayer(asker: Player, id: string): Player?
	local userId = tonumber(id)
	local found = if userId then Players:GetPlayerByUserId(userId) else nil
	if found == nil and RunService:IsStudio() then
		-- TODO: goes when PlayerActions has a backend; until then the F6 sample card
		-- names a made-up player, so Studio asks the one other player in the test.
		local others = {}
		for _, player in Players:GetPlayers() do
			if player ~= asker then
				table.insert(others, player)
			end
		end
		if #others == 1 then
			found = others[1]
		end
	end
	return found
end

local function onAsk(player: Player, payload: { [string]: any }): string?
	local other = findPlayer(player, payload.player)
	if other == nil then
		return "not here"
	end
	local problem = startProblem(player, other)
	if problem then
		return problem
	end
	if inviteFrom[player] then
		return "asked"
	end
	if inviteTo[other] then
		return "their invite"
	end
	local said = declinedAt[other] and declinedAt[other][player]
	if said and os.clock() - said < Rules.ASK_AGAIN_SECONDS then
		return "asked recently"
	end
	local invite = { token = newId(), from = player, to = other, ends = os.clock() + Rules.INVITE_SECONDS }
	inviteTo[other] = invite
	inviteFrom[player] = invite
	services.UiBridge.open(other, "TradeRequest", { from = player.DisplayName, what = INVITE_TEXT, token = invite.token })
	services.UiBridge.toast(player, `Trade request sent to {other.DisplayName}.`)
	return nil
end

local function openTrade(a: Player, b: Player)
	dropInvitesOf(a)
	dropInvitesOf(b)
	local trade: Trade = { deal = Deal.new(newId(), os.clock()), players = { a, b } }
	trades[a] = trade
	trades[b] = trade
	for _, player in trade.players do
		services.UiBridge.open(player, "Trade", screenFor(trade, player))
	end
end

-- The request `player` is being asked, if `token` names it.
local function inviteFor(player: Player, token: any): Invite?
	local invite = inviteTo[player]
	return if invite and invite.token == token then invite else nil
end

local function onAccept(player: Player, payload: { [string]: any }): string?
	local invite = inviteFor(player, payload.token)
	if invite == nil then
		return "no invite"
	end
	dropInvite(invite, false)
	local asker = invite.from
	if asker.Parent == nil then
		return "not here"
	end
	local problem = startProblem(player, asker)
	if problem then
		services.UiBridge.toast(asker, `{player.DisplayName} couldn't start the trade.`, "bad")
		return problem
	end
	openTrade(asker, player)
	return nil
end

local function onDecline(player: Player, payload: { [string]: any }): string?
	local invite = inviteFor(player, payload.token)
	if invite == nil then
		return nil -- lapsed already; closing the popup is fine
	end
	dropInvite(invite, false)
	declinedAt[player] = declinedAt[player] or {}
	declinedAt[player][invite.from] = os.clock()
	if invite.from.Parent then
		services.UiBridge.toast(invite.from, `{player.DisplayName} doesn't want to trade.`)
	end
	return nil
end

-- Closing ------------------------------------------------------------------------

-- Ends a trade for both: each player in `words` is told why.
local function close(trade: Trade, words: { [Player]: string }, tone: string?)
	for _, player in trade.players do
		if trades[player] == trade then
			trades[player] = nil
		end
		if player.Parent then
			services.UiBridge.close(player, "Trade")
			local text = words[player]
			if text then
				services.UiBridge.toast(player, text, tone)
			end
		end
	end
end

-- Cancels a trade that hasn't started its swap; `by` (if any) isn't told.
local function cancel(trade: Trade, by: Player?, reason: string): boolean
	if trade.deal.swapping then
		return false -- the swap finishes and closes it
	end
	local words = {}
	for _, player in trade.players do
		if player ~= by then
			words[player] = reason
		end
	end
	close(trade, words, "bad")
	return true
end

-- The swap -----------------------------------------------------------------------

-- Settles a player's waiting escrow entries, retrying while the trade key can't be written.
local function settleLater(player: Player)
	if settling[player] then
		return
	end
	settling[player] = true
	task.spawn(function()
		for try = 1, SETTLE_TRIES do
			if player.Parent == nil then
				break
			end
			local ok, left = pcall(Escrow.settle, ports, player)
			if not ok then
				warn(`[Trades] settling {player.UserId} failed: {left}`)
			elseif left == 0 then
				break
			end
			if try < SETTLE_TRIES then
				task.wait(SETTLE_RETRY_SECONDS)
			end
		end
		settling[player] = nil
	end)
end

-- Whether each side can take what the other offers, `extra[side]` more records
-- offered by that side included: a Rules code and whom it concerns, or nil.
local function roomProblem(trade: Trade, extra: { [number]: number }?): (string?, Player?)
	local deal = trade.deal
	for side, player in trade.players do
		local room = services.Inventory.roomForRecords(player)
		if room == nil then
			return "not loaded", player
		end
		local other = otherSide(side)
		local getting = #deal.offers[other] + (extra and extra[other] or 0)
		if not Rules.hasRoom(room, #deal.offers[side], getting) then
			return "no room", player
		end
	end
	return nil, nil
end

-- What the other player reads for a problem that concerns `who`.
local THEIR_SIDE = { ["no room"] = "their room", ["not loaded"] = "not here" }

local function codeFor(viewer: Player, code: string, who: Player?): string
	return if who ~= viewer and THEIR_SIDE[code] then THEIR_SIDE[code] else code
end

-- Why the swap can't run now (a Rules code) and whom it concerns, or nil.
local function swapProblem(trade: Trade): (string?, Player?)
	for side, player in trade.players do
		if player.Parent == nil or sectionOf(player) == nil then
			return "not here", player
		end
		for _, line in trade.deal.offers[side] do
			local entry = offerableRecord(trade, player, line.serial)
			if entry == nil or entry.key ~= line.key or entry.count ~= line.count then
				return "changed", player
			end
		end
	end
	return roomProblem(trade, nil)
end

local function plural(n: number, word: string): string
	return if n == 1 then `1 {word}` else `{n} {word}s`
end

local function swap(trade: Trade)
	local deal = trade.deal
	if not Deal.begin(deal) then
		return
	end
	-- Checked again from the inventories, with no yield before Escrow lifts the records.
	local problem, who = swapProblem(trade)
	if problem then
		Deal.reopen(deal, os.clock())
		for _, player in trade.players do
			if player.Parent then
				services.UiBridge.toast(player, Rules.say(codeFor(player, problem, who)), "bad")
			end
		end
		push(trade)
		return
	end
	local a, b = trade.players[1], trade.players[2]
	local ran, outcome, err = pcall(Escrow.commit, ports, {
		id = deal.id,
		a = a,
		b = b,
		fromA = table.clone(deal.offers[1]),
		fromB = table.clone(deal.offers[2]),
	})
	if not ran then
		warn(`[Trades] swap {deal.id} broke: {outcome}`)
		outcome = "unsettled"
	end
	if outcome == "done" then
		close(trade, {
			[a] = `Trade done. You got {plural(#deal.offers[2], "item")}.`,
			[b] = `Trade done. You got {plural(#deal.offers[1], "item")}.`,
		}, "good")
	elseif outcome == "cancelled" then
		warn(`[Trades] swap {deal.id} cancelled: {err}`)
		local text = "The trade didn't go through. Nothing changed hands."
		close(trade, { [a] = text, [b] = text }, "bad")
	else
		warn(`[Trades] swap {deal.id} not settled yet: {err}`)
		local text = "The trade is still being settled. Your items are safe."
		close(trade, { [a] = text, [b] = text }, "bad")
		settleLater(a)
		settleLater(b)
	end
end

-- Counts the lock down on both screens, then swaps, unless something changes first.
local function runLock(trade: Trade)
	local deal = trade.deal
	local rev = deal.rev
	while true do
		local ends = deal.lockEnds
		if trades[trade.players[1]] ~= trade or deal.rev ~= rev or ends == nil then
			return -- cancelled or changed: the next pair of confirms starts a new lock
		end
		local now = os.clock()
		if Deal.due(deal, now) then
			break
		end
		push(trade)
		task.wait(math.min(1, ends - now))
	end
	swap(trade)
end

-- Offers -------------------------------------------------------------------------

-- An intent that needs the player's trade.
local function inTrade(handler: (Player, Trade, { [string]: any }) -> string?): Intent
	return function(player, payload)
		local trade = trades[player]
		if trade == nil then
			return "no trade"
		end
		return handler(player, trade, payload)
	end
end

local function onAdd(player: Player, trade: Trade, payload: { [string]: any }): string?
	local entry = services.Inventory.giveable(player, payload.serial)
	if entry == nil then
		return "not in bag"
	end
	local side = sideOf(trade, player)
	local problem = services.TradeRules.itemProblem(player, partnerOf(trade, player), entry.key, entry.from)
	if problem then
		return problem
	end
	local roomCode, who = roomProblem(trade, { [side] = 1 })
	if roomCode then
		return codeFor(player, roomCode, who)
	end
	local ok, code = Deal.add(trade.deal, side, entry, os.clock())
	if not ok then
		return code
	end
	push(trade)
	return nil
end

local function onRemove(player: Player, trade: Trade, payload: { [string]: any }): string?
	local ok, code = Deal.remove(trade.deal, sideOf(trade, player), payload.serial, os.clock())
	if not ok then
		return code
	end
	push(trade)
	return nil
end

local function onConfirm(player: Player, trade: Trade, payload: { [string]: any }): string?
	local roomCode, who = roomProblem(trade, nil)
	if roomCode then
		return codeFor(player, roomCode, who)
	end
	local deal = trade.deal
	local wasLocked = deal.lockEnds ~= nil
	local ok, code = Deal.confirm(deal, sideOf(trade, player), payload.rev, os.clock())
	push(trade) -- also redraws a screen that confirmed outdated offers
	if not ok then
		return code
	end
	if not wasLocked and deal.lockEnds ~= nil then
		task.spawn(runLock, trade)
	end
	return nil
end

local function onCancel(player: Player, _payload: { [string]: any }): string?
	local trade = trades[player]
	if trade and not cancel(trade, player, `{player.DisplayName} cancelled the trade.`) then
		return "busy"
	end
	return nil
end

-- An offered record that left the bag, or whose stack changed, changes the offer.
local function onInventoryChanged(player: Player, _gear: boolean)
	local trade = trades[player]
	if trade == nil or trade.deal.swapping then
		return -- mid-swap these are Escrow's own moves, and the swap checked every record
	end
	local side = sideOf(trade, player)
	local held = {}
	for _, line in trade.deal.offers[side] do
		held[line.serial] = offerableRecord(trade, player, line.serial)
	end
	if Deal.refresh(trade.deal, side, held, os.clock()) then
		push(trade)
	else
		push(trade, player) -- only their bag list changed
	end
end

-- Upkeep -------------------------------------------------------------------------

local function sweep()
	local now = os.clock()
	for _, invite in table.clone(inviteFrom) do
		if now >= invite.ends then
			dropInvite(invite, true)
		end
	end
	local idle = {}
	for player, trade in trades do
		if player == trade.players[1] and Deal.idle(trade.deal, now) then
			table.insert(idle, trade)
		end
	end
	for _, trade in idle do
		cancel(trade, nil, "The trade timed out.")
	end
end

local function onLeaving(player: Player)
	local trade = trades[player]
	if trade then
		cancel(trade, player, `{player.DisplayName} left.`) -- mid-swap, Escrow covers the leave
	end
	dropInvitesOf(player)
	declinedAt[player] = nil
	for _, said in declinedAt do
		said[player] = nil
	end
end

local function onLoaded(player: Player, save: any)
	local section, fixes = Escrow.repair(save[SECTION])
	save[SECTION] = section
	if #fixes > 0 then
		warn(`[Trades] repaired {player.UserId}'s trades: {table.concat(fixes, "; ")}`)
		services.Saves.dirty(player)
	end
	if Escrow.pending(section) then
		settleLater(player)
	end
end

function TradeService.init(registry)
	services = registry
	services.Saves.section(SECTION, Escrow.newSection)
end

function TradeService.start()
	-- After Inventory's (Needs order), so settling can hand records to a loaded bag.
	services.Saves.onLoaded(onLoaded)
	services.Inventory.onChanged(onInventoryChanged)
	local intents: { [string]: Intent } = {
		["PlayerActions.Trade"] = onAsk,
		["TradeRequest.Accept"] = onAccept,
		["TradeRequest.Decline"] = onDecline,
		["Trade.Add"] = inTrade(onAdd),
		["Trade.Remove"] = inTrade(onRemove),
		["Trade.Confirm"] = inTrade(onConfirm),
		["Trade.Cancel"] = onCancel,
	}
	for name, handler in intents do
		services.UiBridge.on(name, function(player, payload)
			local code = handler(player, payload)
			if code then
				return false, Rules.say(code)
			end
			return true, nil
		end)
	end
	Players.PlayerRemoving:Connect(onLeaving)
	task.spawn(function()
		while true do
			task.wait(SWEEP_SECONDS)
			sweep()
		end
	end)
end

return TradeService
