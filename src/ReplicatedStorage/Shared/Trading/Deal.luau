--!strict
--[[
	Trading.Deal: one trade between two players as plain data: both offers,
	both confirmations and the lock (design p9: two confirmations and a
	3-second lock; any change resets both). The server owns it
	(TradeService); a client only names serials and confirms.

	  Deal.new(id, now)                     -> Deal
	  Deal.add(deal, side, line, now)       -> ok, code?   side 1 or 2; line { serial, key, count }
	  Deal.remove(deal, side, serial, now)  -> ok, code?
	  Deal.confirm(deal, side, rev, now)    -> ok, code?   rev: the offers that player was shown
	  Deal.refresh(deal, side, held, now)   -> changed     held: serial -> { key, count } of
	                                         what that side may still offer; a line whose
	                                         record left or changed is dropped or updated
	  Deal.due(deal, now)                   -> whether both confirmed and the lock ran out
	  Deal.begin(deal)                      -> ok, code?   the swap starts: no more changes
	  Deal.reopen(deal, now)                the swap was refused before anything moved
	  Deal.idle(deal, now)                  -> whether nothing changed for Rules.IDLE_SECONDS

	Every change to an offer bumps `rev` and clears both confirmations and the
	lock, so a confirm pressed on a screen drawn before the change is refused
	("changed") and nobody can swap an item out under the other's click.
	Codes (Rules.say has the words): "busy", "full", "offered", "not offered",
	"changed", "empty".
]]

local Rules = require(script.Parent.Rules)

export type Line = { serial: string, key: string, count: number }
export type Deal = {
	id: string,
	offers: { { Line } }, -- [1] and [2]
	confirmed: { boolean },
	rev: number,
	lockEnds: number?, -- both confirmed: the swap starts at this time
	swapping: boolean,
	touched: number, -- last change or confirm, for the idle timeout
}

local Deal = {}

function Deal.new(id: string, now: number): Deal
	return {
		id = id,
		offers = { {}, {} },
		confirmed = { false, false },
		rev = 1,
		lockEnds = nil,
		swapping = false,
		touched = now,
	}
end

local function changed(deal: Deal, now: number)
	deal.rev += 1
	deal.confirmed[1] = false
	deal.confirmed[2] = false
	deal.lockEnds = nil
	deal.touched = now
end

local function find(lines: { Line }, serial: string): number?
	for i, line in lines do
		if line.serial == serial then
			return i
		end
	end
	return nil
end

function Deal.add(deal: Deal, side: number, line: Line, now: number): (boolean, string?)
	if deal.swapping then
		return false, "busy"
	end
	local lines = deal.offers[side]
	if find(lines, line.serial) then
		return false, "offered"
	end
	if #lines >= Rules.MOST_PER_SIDE then
		return false, "full"
	end
	table.insert(lines, { serial = line.serial, key = line.key, count = line.count })
	changed(deal, now)
	return true, nil
end

function Deal.remove(deal: Deal, side: number, serial: string, now: number): (boolean, string?)
	if deal.swapping then
		return false, "busy"
	end
	local i = find(deal.offers[side], serial)
	if i == nil then
		return false, "not offered"
	end
	table.remove(deal.offers[side], i)
	changed(deal, now)
	return true, nil
end

function Deal.confirm(deal: Deal, side: number, rev: number, now: number): (boolean, string?)
	if deal.swapping then
		return false, "busy"
	end
	if rev ~= deal.rev then
		return false, "changed"
	end
	if #deal.offers[1] + #deal.offers[2] == 0 then
		return false, "empty"
	end
	deal.confirmed[side] = true
	deal.touched = now
	if deal.confirmed[1] and deal.confirmed[2] and deal.lockEnds == nil then
		deal.lockEnds = now + Rules.LOCK_SECONDS
	end
	return true, nil
end

function Deal.refresh(deal: Deal, side: number, held: { [string]: { key: string, count: number } }, now: number): boolean
	if deal.swapping then
		return false -- the swap checks every record itself
	end
	local lines = deal.offers[side]
	local any = false
	for i = #lines, 1, -1 do
		local line = lines[i]
		local current = held[line.serial]
		if current == nil or current.key ~= line.key then
			table.remove(lines, i)
			any = true
		elseif current.count ~= line.count then
			line.count = current.count -- a stack topped up or used from while offered
			any = true
		end
	end
	if any then
		changed(deal, now)
	end
	return any
end

function Deal.due(deal: Deal, now: number): boolean
	return not deal.swapping and deal.lockEnds ~= nil and now >= deal.lockEnds
end

function Deal.begin(deal: Deal): (boolean, string?)
	if deal.swapping then
		return false, "busy"
	end
	if not (deal.confirmed[1] and deal.confirmed[2]) then
		return false, "changed"
	end
	deal.swapping = true
	return true, nil
end

function Deal.reopen(deal: Deal, now: number)
	deal.swapping = false
	changed(deal, now)
end

function Deal.idle(deal: Deal, now: number): boolean
	return not deal.swapping and now - deal.touched >= Rules.IDLE_SECONDS
end

return Deal
