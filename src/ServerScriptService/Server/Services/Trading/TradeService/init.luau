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

type Invite = { from: Player, to: Player, ends: number }
type Trade = { deal: Deal.Deal, players: { Player } } -- players[i] offers deal.offers[i]
type BagEntry = { serial: string, key: string, count: number, from: string }

local services -- every other service, by name (set in init)
local invites: { [string]: Invite } = {} -- by token
local inviteTo: { [Player]: string } = {} -- the request a player is being asked
local inviteFrom: { [Player]: string } = {} -- the request a player has sent
local trades: { [Player]: Trade } = {}
local declinedAt: { [Player]: { [Player]: number } } = {} -- who said no to whom, and when
local settling: { [Player]: boolean } = {}
local pushQueued: { [Trade]: boolean } = {}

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
	local other = trade.players[3 - sideOf(trade, player)]
	local out = {}
	for _, entry in services.Inventory.bag(player) do
		if services.TradeRules.itemProblem(player, other, entry.key, entry.from) == nil then
			table.insert(out, entry)
		end
	end
	return out
end

local function bySerial(entries: { BagEntry }): { [string]: BagEntry }
	local map = {}
	for _, entry in entries do
		map[entry.serial] = entry
	end
	return map
end

-- The screen -------------------------------------------------------------------

local function rows(lines: { Deal.Line }): { any }
	local out = {}
	for _, line in lines do
		table.insert(out, { serial = line.serial, name = nameOf(line.key), count = line.count })
	end
	return out
end

-- Data for the Trade screen (Shared/Screens/Town), as `player` sees it.
local function screenFor(trade: Trade, player: Player): { [string]: any }
	local deal = trade.deal
	local side = sideOf(trade, player)
	local offered = {}
	for _, line in deal.offers[side] do
		offered[line.serial] = true
	end
	local bag = {}
	for _, entry in offerable(trade, player) do
		if not offered[entry.serial] then
			table.insert(bag, { serial = entry.serial, name = nameOf(entry.key), count = entry.count })
		end
	end
	local lockEnds = deal.lockEnds
	return {
		with = trade.players[3 - side].DisplayName,
		youConfirmed = deal.confirmed[side],
		theyConfirmed = deal.confirmed[3 - side],
		lock = if lockEnds then math.max(1, math.ceil(lockEnds - os.clock())) else Rules.LOCK_SECONDS,
		rev = deal.rev,
		mine = rows(deal.offers[side]),
		theirs = rows(deal.offers[3 - side]),
		bag = bag,
	}
end

-- Both screens catch up once, at the end of this frame, however many changes it had.
local function push(trade: Trade)
	if pushQueued[trade] then
		return
	end
	pushQueued[trade] = true
	task.defer(function()
		pushQueued[trade] = nil
		for _, player in trade.players do
			if trades[player] == trade and player.Parent then
				services.UiBridge.set(player, "Trade", screenFor(trade, player))
			end
		end
	end)
end

-- Requests ---------------------------------------------------------------------

local function dropInvite(token: string, closePopup: boolean)
	local invite = invites[token]
	if invite == nil then
		return
	end
	invites[token] = nil
	if inviteTo[invite.to] == token then
		inviteTo[invite.to] = nil
	end
	if inviteFrom[invite.from] == token then
		inviteFrom[invite.from] = nil
	end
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
		-- The F6 sample card names a made-up player: ask the one other player in the test.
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

local function onAsk(player: Player, payload: { [string]: any }): (boolean, string?)
	local other = findPlayer(player, payload.player)
	if other == nil then
		return false, Rules.say("not here")
	end
	local problem = startProblem(player, other)
	if problem then
		return false, Rules.say(problem)
	end
	if inviteFrom[player] then
		return false, Rules.say("asked")
	end
	if inviteTo[other] then
		return false, Rules.say("their invite")
	end
	local said = declinedAt[other] and declinedAt[other][player]
	if said and os.clock() - said < Rules.ASK_AGAIN_SECONDS then
		return false, Rules.say("asked recently")
	end
	local token = newId()
	invites[token] = { from = player, to = other, ends = os.clock() + Rules.INVITE_SECONDS }
	inviteTo[other] = token
	inviteFrom[player] = token
	services.UiBridge.open(other, "TradeRequest", { from = player.DisplayName, what = INVITE_TEXT, token = token })
	services.UiBridge.toast(player, `Trade request sent to {other.DisplayName}.`)
	return true, nil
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

local function onAccept(player: Player, payload: { [string]: any }): (boolean, string?)
	local invite = invites[payload.token]
	if invite == nil or invite.to ~= player then
		return false, Rules.say("no invite")
	end
	dropInvite(payload.token, false)
	local asker = invite.from
	if asker.Parent == nil then
		return false, Rules.say("not here")
	end
	local problem = startProblem(player, asker)
	if problem then
		if asker.Parent then
			services.UiBridge.toast(asker, `{player.DisplayName} couldn't start the trade.`, "bad")
		end
		return false, Rules.say(problem)
	end
	openTrade(asker, player)
	return true, nil
end

local function onDecline(player: Player, payload: { [string]: any }): (boolean, string?)
	local invite = invites[payload.token]
	if invite == nil or invite.to ~= player then
		return true, nil -- lapsed already; closing the popup is fine
	end
	dropInvite(payload.token, false)
	declinedAt[player] = declinedAt[player] or {}
	declinedAt[player][invite.from] = os.clock()
	if invite.from.Parent then
		services.UiBridge.toast(invite.from, `{player.DisplayName} doesn't want to trade.`)
	end
	return true, nil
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

-- Why the swap can't run now (a Rules code) and whom it concerns, or nil.
local function swapProblem(trade: Trade): (string?, Player?)
	local deal = trade.deal
	for side, player in trade.players do
		if player.Parent == nil or sectionOf(player) == nil then
			return "not here", player
		end
		local held = bySerial(offerable(trade, player))
		for _, line in deal.offers[side] do
			local entry = held[line.serial]
			if entry == nil or entry.key ~= line.key or entry.count ~= line.count then
				return "changed", player
			end
		end
		local room = services.Inventory.roomForRecords(player)
		if room == nil then
			return "not loaded", player
		end
		local problem = Rules.roomProblem(room, #deal.offers[side], #deal.offers[3 - side])
		if problem then
			return problem, player
		end
	end
	return nil, nil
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
				local code = if player ~= who and problem == "no room" then "their room" else problem
				services.UiBridge.toast(player, Rules.say(code), "bad")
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
		local left = ends - os.clock()
		if left <= 0 then
			break
		end
		push(trade)
		task.wait(math.min(1, left))
	end
	swap(trade)
end

-- Offers -------------------------------------------------------------------------

local function tradeOf(player: Player): (Trade?, string?)
	local trade = trades[player]
	if trade == nil then
		return nil, Rules.say("no trade")
	end
	return trade, nil
end

-- Whether every side can take what the other offers; the code is as `viewer` reads it.
local function roomProblem(trade: Trade, viewer: Player, extra: { [number]: number }?): string?
	local deal = trade.deal
	for side, player in trade.players do
		local room = services.Inventory.roomForRecords(player)
		if room == nil then
			return if player == viewer then "not loaded" else "not here"
		end
		local getting = #deal.offers[3 - side] + (extra and extra[3 - side] or 0)
		if Rules.roomProblem(room, #deal.offers[side], getting) then
			return if player == viewer then "no room" else "their room"
		end
	end
	return nil
end

local function onAdd(player: Player, payload: { [string]: any }): (boolean, string?)
	local trade, err = tradeOf(player)
	if trade == nil then
		return false, err
	end
	local side = sideOf(trade, player)
	local entry = nil
	for _, record in services.Inventory.bag(player) do
		if record.serial == payload.serial then
			entry = record
			break
		end
	end
	if entry == nil then
		return false, Rules.say("not in bag")
	end
	local problem = services.TradeRules.itemProblem(player, trade.players[3 - side], entry.key, entry.from)
		or roomProblem(trade, player, { [side] = 1 })
	if problem then
		return false, Rules.say(problem)
	end
	local ok, code = Deal.add(trade.deal, side, entry, os.clock())
	if not ok then
		return false, Rules.say(code)
	end
	push(trade)
	return true, nil
end

local function onRemove(player: Player, payload: { [string]: any }): (boolean, string?)
	local trade, err = tradeOf(player)
	if trade == nil then
		return false, err
	end
	local ok, code = Deal.remove(trade.deal, sideOf(trade, player), payload.serial, os.clock())
	if not ok then
		return false, Rules.say(code)
	end
	push(trade)
	return true, nil
end

local function onConfirm(player: Player, payload: { [string]: any }): (boolean, string?)
	local trade, err = tradeOf(player)
	if trade == nil then
		return false, err
	end
	local problem = roomProblem(trade, player, nil)
	if problem then
		return false, Rules.say(problem)
	end
	local deal = trade.deal
	local wasLocked = deal.lockEnds ~= nil
	local ok, code = Deal.confirm(deal, sideOf(trade, player), payload.rev, os.clock())
	push(trade) -- also redraws a screen that confirmed outdated offers
	if not ok then
		return false, Rules.say(code)
	end
	if not wasLocked and deal.lockEnds ~= nil then
		task.spawn(runLock, trade)
	end
	return true, nil
end

local function onCancel(player: Player, _payload: { [string]: any }): (boolean, string?)
	local trade = trades[player]
	if trade == nil then
		return true, nil
	end
	if not cancel(trade, player, `{player.DisplayName} cancelled the trade.`) then
		return false, Rules.say("busy")
	end
	return true, nil
end

-- An offered record that left the bag, or whose stack changed, changes the offer.
local function onInventoryChanged(player: Player, _gear: boolean)
	local trade = trades[player]
	if trade == nil then
		return
	end
	local side = sideOf(trade, player)
	Deal.refresh(trade.deal, side, bySerial(offerable(trade, player)), os.clock())
	push(trade)
end

-- Upkeep -------------------------------------------------------------------------

local function sweep()
	local now = os.clock()
	for token, invite in table.clone(invites) do
		if now >= invite.ends then
			dropInvite(token, true)
		end
	end
	local idle = {}
	for _, trade in trades do
		if Deal.idle(trade.deal, now) and not table.find(idle, trade) then
			table.insert(idle, trade)
		end
	end
	for _, trade in idle do
		cancel(trade, nil, "The trade timed out.")
	end
	for player, said in declinedAt do
		for asker, at in table.clone(said) do
			if now - at >= Rules.ASK_AGAIN_SECONDS then
				said[asker] = nil
			end
		end
		if next(said) == nil then
			declinedAt[player] = nil
		end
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
	local bridge = services.UiBridge
	bridge.on("PlayerActions.Trade", onAsk)
	bridge.on("TradeRequest.Accept", onAccept)
	bridge.on("TradeRequest.Decline", onDecline)
	bridge.on("Trade.Add", onAdd)
	bridge.on("Trade.Remove", onRemove)
	bridge.on("Trade.Confirm", onConfirm)
	bridge.on("Trade.Cancel", onCancel)
	Players.PlayerRemoving:Connect(onLeaving)
	task.spawn(function()
		while true do
			task.wait(SWEEP_SECONDS)
			sweep()
		end
	end)
end

return TradeService
