--!strict
--[[
	Economy.GiftDelivery: moves a bought gift to its friend exactly once,
	whatever save fails or server dies on the way. No Instances, no network:
	Services/Economy/Purchases and the tests pass the ports in.

	  1. The credit becomes a parcel for one friend in the buyer's own save,
	     and that save is written. From here it can only go to that friend.
	  2. The pass is left on the friend's save key (Saves.post), which any
	     server may write and the friend's next load reads.
	  3. The parcel is dropped. A crash before that repeats step 2 when the
	     buyer next joins, which changes nothing the second time.

	GiftDelivery.send(ports, buyer, giftId, pass, to) -> result    yields
	GiftDelivery.resume(ports, buyer) -> { { pass, to, result } }  yields;
	  delivers every parcel still in the buyer's save

	Results
	  "sent"            it is on the friend's save
	  "waiting"         paid for and theirs, but not there yet: resume later
	  "taken"           that friend already has one from someone: credit back
	  "unsaved"         the buyer's save failed: nothing sent, credit back
	  "no gift", "on its way", "busy", "not loaded"
]]

local Receipts = require(script.Parent.Receipts)

local GiftDelivery = {}

export type Posted = "left" | "taken" | "failed"
export type Result = "sent" | "waiting" | "taken" | "unsaved" | "no gift" | "on its way" | "busy" | "not loaded"
export type Ports = {
	book: (buyer: any) -> Receipts.Book?, -- nil unless their save is loaded
	canWrite: (buyer: any) -> boolean,
	saveNow: (buyer: any) -> boolean, -- yields
	dirty: (buyer: any) -> (),
	-- Yields. "taken": another gift of that pass is already on their key.
	post: (to: number, pass: string, giftId: string) -> Posted,
}

-- One delivery per buyer at a time, so resume never touches a parcel whose save is in flight.
local delivering: { [any]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function deliver(ports: Ports, buyer: any, book: Receipts.Book, giftId: string): Result
	local parcel = book.outbox[giftId]
	local posted = ports.post(parcel.to, parcel.pass, giftId)
	if posted == "failed" then
		return "waiting"
	end
	if posted == "taken" then
		Receipts.returnGift(book, giftId)
	else
		Receipts.endGift(book, giftId)
	end
	ports.dirty(buyer)
	return if posted == "taken" then "taken" else "sent"
end

function GiftDelivery.send(ports: Ports, buyer: any, giftId: string, pass: string, to: number): Result
	local book = ports.book(buyer)
	if book == nil or not ports.canWrite(buyer) then
		return "not loaded"
	end
	if delivering[buyer] then
		return "busy"
	end
	if Receipts.giftPending(book, to, pass) then
		return "on its way"
	end
	if Receipts.startGift(book, giftId, pass, to) == nil then
		return "no gift"
	end
	delivering[buyer] = true
	ports.dirty(buyer)
	local result: Result
	if ports.saveNow(buyer) then
		result = deliver(ports, buyer, book, giftId)
	elseif ports.canWrite(buyer) then
		Receipts.returnGift(book, giftId) -- nothing has left their save yet
		ports.dirty(buyer)
		result = "unsaved"
	else
		result = "waiting" -- leaving: their last save may carry the parcel, so it stays one
	end
	delivering[buyer] = nil
	return result
end

function GiftDelivery.resume(ports: Ports, buyer: any): { { pass: string, to: number, result: Result } }
	local book = ports.book(buyer)
	local done = {}
	-- A leaving buyer's parcel may not be in their last save: their next join delivers it.
	if book == nil or delivering[buyer] or not ports.canWrite(buyer) then
		return done
	end
	delivering[buyer] = true
	local giftIds = {}
	for giftId in book.outbox do
		table.insert(giftIds, giftId)
	end
	for _, giftId in giftIds do
		local parcel = book.outbox[giftId]
		table.insert(done, { pass = parcel.pass, to = parcel.to, result = deliver(ports, buyer, book, giftId) })
	end
	delivering[buyer] = nil
	return done
end

return GiftDelivery
