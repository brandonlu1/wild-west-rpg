--!strict
--[[
	Escrow: moves a trade's items between two saves so that a crash, a leave
	or a shutdown at any moment ends with every serial in exactly one
	inventory. A private part of TradeService: plain code over the ports it
	is given, so the tests can stop it at every step (TradeEscrow_Test).

	Roblox can't write two DataStore keys as one, so each trade is decided
	by one key of its own (TradeLog.settle, Cloud/TradeStore):

	  1. lift     in one step with no yield, both offers leave their bags into an
	              escrow entry in each player's own save (section "trades"), so
	              whichever save of theirs lands next still holds them
	  2. hint     both saves are written now. If either can't be, nothing has
	              been decided: the items go back and the trade is cancelled
	  3. decide   one write to the trade's key: "done", unless a recovering server
	              already wrote "cancelled" there (the first write wins)
	  4. deliver  each side gets the other's records (or, cancelled, its own back)
	              into the bag, or overflow when the bag is full; the entry goes
	A save that loads holding an entry settles it (Escrow.settle): the trade's key
	is written "cancelled" if still empty, so a trade nobody decided can never be
	decided later, and "done" brings the other side's records from the key. The
	hint is why: a player can only be given the other's items once both saves
	know about the trade. A key that can't be read leaves the entry, items and
	all, for the next try; nothing is guessed.

	  Escrow.newSection()                the "trades" save section's default
	  Escrow.repair(raw)                 -> section, fixes
	  Escrow.pending(section?)           -> whether an entry waits to be settled
	  Escrow.commit(ports, swap)         -> "done" | "cancelled" | "unsettled", code?
	      Yields. "unsettled": the key couldn't be written; both entries wait for
	      Escrow.settle
	  Escrow.settle(ports, player)       -> entries still waiting. Yields

	Section "trades": { escrow = { [tradeId] = Entry }, recent = { tradeId } }, the
	last RECENT_KEPT trades this player finished, for support to look up.
]]

local Escrow = {}

local RECENT_KEPT = 20

export type Loose = { id: string?, key: string, count: number, got: number, from: string }
export type Line = { serial: string, key: string, count: number }
export type Record = {
	state: "done" | "cancelled",
	a: number,
	b: number,
	at: number,
	fromA: { Loose }?,
	fromB: { Loose }?,
}
-- owed/outcome: set once the trade is settled; what is still to reach this player.
export type Entry = { partner: number, give: { Loose }, at: number, owed: { Loose }?, outcome: string? }
export type Section = { escrow: { [string]: Entry }, recent: { string } }
export type Outcome = "done" | "cancelled" | "unsettled"

export type Ports = {
	section: (Player) -> Section?, -- the player's "trades" save section; nil once their save is gone
	canWrite: (Player) -> boolean, -- false once their last save is on its way
	saveNow: (Player) -> boolean, -- yields; whether the save landed
	dirty: (Player) -> (),
	detach: (Player, string, string) -> (Loose?, string?), -- (player, serial, tradeId) a whole bag record out
	receive: (Player, Loose, string) -> (string?, string?), -- (player, record, tradeId) into the bag or overflow
	settle: (string, Record) -> (Record?, string?), -- yields; the trade's key
	now: () -> number,
	warn: (string) -> (),
}

-- What TradeService swaps: each side's lines, as shown and confirmed.
export type Swap = { id: string, a: Player, b: Player, fromA: { Line }, fromB: { Line } }

function Escrow.newSection(): Section
	return { escrow = {}, recent = {} }
end

-- Makes a loaded section sound. An entry that isn't a table holds nothing and
-- goes; every other entry stays, items and all, even if parts look wrong
-- (settling it warns about what it can't deliver).
function Escrow.repair(raw: any): (Section, { string })
	local fixes = {}
	if type(raw) ~= "table" then
		return Escrow.newSection(), if raw == nil then fixes else { "trades wasn't a table: started a new one" }
	end
	if type(raw.escrow) ~= "table" then
		raw.escrow = {}
		table.insert(fixes, "escrow wasn't a table")
	end
	for id, entry in raw.escrow do
		if type(id) ~= "string" or type(entry) ~= "table" then
			raw.escrow[id] = nil
			table.insert(fixes, `dropped a broken escrow entry {tostring(id)}`)
		elseif type(entry.give) ~= "table" then
			entry.give = {}
			table.insert(fixes, `escrow {id} had no give list`)
		end
	end
	if type(raw.recent) ~= "table" then
		raw.recent = {}
		table.insert(fixes, "recent wasn't a list")
	end
	return raw, fixes
end

function Escrow.pending(section: Section?): boolean
	return section ~= nil and next(section.escrow) ~= nil
end

local function remember(section: Section, id: string)
	table.insert(section.recent, id)
	while #section.recent > RECENT_KEPT do
		table.remove(section.recent, 1)
	end
end

-- What a settled trade owes this player: the other side's records, or its own back.
local function owedFor(userId: number, entry: Entry, record: Record): { Loose }?
	if record.state == "cancelled" then
		return entry.give
	end
	if record.state == "done" then
		if record.a == userId then
			return record.fromB or {}
		elseif record.b == userId then
			return record.fromA or {}
		end
	end
	return nil
end

-- Delivers what a settled entry owes. Whatever can't be delivered stays in the
-- entry (warned), so it is tried again on the next settle instead of lost.
local function finish(ports: Ports, player: Player, id: string, record: Record?)
	local section = ports.section(player)
	local entry = section and section.escrow[id]
	if section == nil or entry == nil then
		return -- their save is gone: it settles on their next load
	end
	if entry.owed == nil then
		local owed = if record then owedFor(player.UserId, entry, record) else nil
		if record == nil or owed == nil then
			ports.warn(`[Trades] {id}: its record doesn't name {player.UserId}; left waiting`)
			return
		end
		entry.owed = table.clone(owed)
		entry.outcome = record.state
	end
	local stuck = {}
	for i, loose in entry.owed :: { Loose } do
		local place, err = ports.receive(player, loose, id)
		if place == nil then
			if err == "not loaded" then
				table.move(entry.owed :: { Loose }, i, #(entry.owed :: { Loose }), #stuck + 1, stuck)
				break -- leaving: their next load delivers the rest
			end
			ports.warn(`[Trades] {id}: {loose.id} couldn't reach {player.UserId}: {err}`)
			table.insert(stuck, loose)
		end
	end
	if #stuck == 0 then
		section.escrow[id] = nil
		if entry.outcome == "done" then
			remember(section, id)
		end
	else
		entry.owed = stuck
	end
	ports.dirty(player)
end

-- Puts lifted records back into their owner's bag (they just left it, so it has room).
local function putBack(ports: Ports, player: Player, lifted: { Loose }, id: string)
	for _, loose in lifted do
		local place, err = ports.receive(player, loose, id)
		if place == nil then
			ports.warn(`[Trades] couldn't put {loose.id} back for {player.UserId}: {err}`)
		end
	end
end

-- Lifts every line out of the bag, exactly as confirmed, or none of them.
local function liftAll(ports: Ports, player: Player, lines: { Line }, id: string): ({ Loose }?, string?)
	local lifted = {}
	for _, line in lines do
		local loose, err = ports.detach(player, line.serial, id)
		if loose then
			table.insert(lifted, loose)
		end
		if loose == nil or loose.key ~= line.key or loose.count ~= line.count then
			putBack(ports, player, lifted, id)
			return nil, err or "changed"
		end
	end
	return lifted, nil
end

function Escrow.commit(ports: Ports, swap: Swap): (Outcome, string?)
	local a, b = swap.a, swap.b
	local sectionA, sectionB = ports.section(a), ports.section(b)
	if sectionA == nil or sectionB == nil or not ports.canWrite(a) or not ports.canWrite(b) then
		return "cancelled", "left"
	end

	-- 1. Lift (no yields from here to the hint).
	local liftedA, errA = liftAll(ports, a, swap.fromA, swap.id)
	if liftedA == nil then
		return "cancelled", errA
	end
	local liftedB, errB = liftAll(ports, b, swap.fromB, swap.id)
	if liftedB == nil then
		putBack(ports, a, liftedA, swap.id)
		return "cancelled", errB
	end
	local now = ports.now()
	sectionA.escrow[swap.id] = { partner = b.UserId, give = liftedA, at = now }
	sectionB.escrow[swap.id] = { partner = a.UserId, give = liftedB, at = now }
	ports.dirty(a)
	ports.dirty(b)

	-- 2. Hint.
	if not ports.saveNow(a) or not ports.saveNow(b) then
		local undecided: Record = { state = "cancelled", a = a.UserId, b = b.UserId, at = now }
		finish(ports, a, swap.id, undecided)
		finish(ports, b, swap.id, undecided)
		return "cancelled", "save failed"
	end

	-- 3. Decide.
	local record, err = ports.settle(swap.id, {
		state = "done",
		a = a.UserId,
		b = b.UserId,
		at = now,
		fromA = liftedA,
		fromB = liftedB,
	})
	if record == nil then
		return "unsettled", err
	end

	-- 4. Deliver.
	finish(ports, a, swap.id, record)
	finish(ports, b, swap.id, record)
	return if record.state == "done" then "done" else "cancelled", nil
end

function Escrow.settle(ports: Ports, player: Player): number
	local section = ports.section(player)
	if section == nil then
		return 0
	end
	local ids = {}
	for id in section.escrow do
		table.insert(ids, id)
	end
	for _, id in ids do
		local entry = section.escrow[id]
		if entry == nil then
			continue
		end
		if entry.owed then
			finish(ports, player, id, nil)
			continue
		end
		local record = ports.settle(id, { state = "cancelled", a = player.UserId, b = entry.partner, at = ports.now() })
		if record and section.escrow[id] == entry and entry.owed == nil then
			finish(ports, player, id, record)
		end
	end
	local left = 0
	for _ in section.escrow do
		left += 1
	end
	return left
end

return Escrow
