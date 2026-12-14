--!strict
--[[
	Economy.Receipts: the rules for granting Robux purchases exactly once,
	as plain functions over a player's purchase book (Saves section
	"purchases"). No Instances, no network: Services/Economy/Purchases and
	the tests share it.

	  receipts  purchaseId -> { product, at, refused?, failed? }   recorded in
	            the same save as the grant, so the two land (or are lost)
	            together. Past RECEIPTS_KEPT the oldest go: Roblox only
	            re-sends a receipt it never heard was granted
	  passes    passKey -> true: owned at the last check that worked (the
	            fallback when Roblox can't be asked)
	  gifted    passKey -> true: a friend gave it to them; owned for good
	  credits   passKey -> { count, level? }: gifts they bought and haven't sent,
	            with the lowest price level they paid at (Economy.Gifting)
	  outbox    giftId -> { pass, to, level? }: gifts on their way to one friend
	            (Economy.GiftDelivery); no longer a credit, so never sent twice
	  awaited   productKey -> { { at } }: a capped product's purchases asked for
	            and not yet in a receipt, so a crash or a server hop can't let
	            more be sold than will fit

	Receipts.addCredit(book, pass, level?), .credit(book, pass) -> count, level?,
	.takeCredit(book, pass) -> taken?
	Receipts.startGift(book, giftId, pass, to) -> parcel?   a credit becomes a parcel
	         .returnGift(book, giftId)    the parcel is a credit again
	         .endGift(book, giftId)       the parcel has arrived
	         .giftPending(book, to, pass) -> a parcel of that pass is going to them

	Receipts.reserve(book, product, room, now, save) -> mark?, error?
	  Before a capped product is offered: `room` is how many more would fit,
	  `save()` -> written? stores the mark before any money can move. Errors:
	  "busy" (every place is spoken for), "couldn't save, try again". Yields.
	         .unreserve(book, product, mark)   closed without buying, or given up on
	         .awaiting(book) -> { product -> { mark } }   a copy of what's marked
	A recorded receipt drops one of its product's marks: the one given to
	process (this visit's open prompt), else the oldest.

	Receipts.process(book, purchaseId, product?, now, grant) -> outcome, why?
	  grant(product) -> ok, error?, retry?   the product's effect; must not
	  yield. `retry` says the refusal passes by itself; any other is for good
	  "duplicate"  already recorded: grant nothing (the caller just saves)
	  "granted"    granted now and recorded
	  "refused"    refused for good: recorded so it never repeats; the caller warns
	  "failed"     the grant threw: recorded anyway, since it may have half
	               happened and a second try could give it twice; the caller warns
	  "retry"      an unknown product or a passing refusal: nothing recorded,
	               so Roblox asks again later
]]

local Whole = require(script.Parent.Parent.Util.Whole)

local Receipts = {}

export type Receipt = { product: string, at: number, refused: string?, failed: string? }
export type Credit = { count: number, level: number? }
export type Parcel = { pass: string, to: number, level: number? }
export type Mark = { at: number }
export type Book = {
	receipts: { [string]: Receipt },
	passes: { [string]: boolean },
	gifted: { [string]: boolean },
	credits: { [string]: Credit },
	outbox: { [string]: Parcel },
	awaited: { [string]: { Mark } },
}
export type Outcome = "duplicate" | "granted" | "refused" | "failed" | "retry"

local RECEIPTS_KEPT = 200

Receipts.RECEIPTS_KEPT = RECEIPTS_KEPT

function Receipts.new(): Book
	return { receipts = {}, passes = {}, gifted = {}, credits = {}, outbox = {}, awaited = {} }
end

function Receipts.addCredit(book: Book, pass: string, level: number?)
	local credit = book.credits[pass]
	if credit == nil then
		book.credits[pass] = { count = 1, level = level }
		return
	end
	credit.count += 1
	if level then
		credit.level = math.min(credit.level or level, level)
	end
end

function Receipts.credit(book: Book, pass: string): (number, number?)
	local credit = book.credits[pass]
	if credit == nil then
		return 0, nil
	end
	return credit.count, credit.level
end

function Receipts.takeCredit(book: Book, pass: string): boolean
	local credit = book.credits[pass]
	if credit == nil then
		return false
	end
	credit.count -= 1
	if credit.count <= 0 then
		book.credits[pass] = nil
	end
	return true
end

function Receipts.startGift(book: Book, giftId: string, pass: string, to: number): Parcel?
	local _, level = Receipts.credit(book, pass)
	if not Receipts.takeCredit(book, pass) then
		return nil
	end
	local parcel = { pass = pass, to = to, level = level }
	book.outbox[giftId] = parcel
	return parcel
end

function Receipts.returnGift(book: Book, giftId: string)
	local parcel = book.outbox[giftId]
	if parcel then
		book.outbox[giftId] = nil
		Receipts.addCredit(book, parcel.pass, parcel.level)
	end
end

function Receipts.endGift(book: Book, giftId: string)
	book.outbox[giftId] = nil
end

function Receipts.giftPending(book: Book, to: number, pass: string): boolean
	for _, parcel in book.outbox do
		if parcel.to == to and parcel.pass == pass then
			return true
		end
	end
	return false
end

function Receipts.unreserve(book: Book, product: string, mark: Mark)
	local marks = book.awaited[product]
	local at = marks and table.find(marks, mark)
	if marks and at then
		table.remove(marks, at)
		if #marks == 0 then
			book.awaited[product] = nil
		end
	end
end

function Receipts.reserve(book: Book, product: string, room: number, now: number, save: () -> boolean): (Mark?, string?)
	local marks = book.awaited[product] or {}
	if #marks >= room then
		return nil, "busy"
	end
	local mark = { at = now }
	table.insert(marks, mark)
	book.awaited[product] = marks
	if not save() then
		Receipts.unreserve(book, product, mark)
		return nil, "couldn't save, try again"
	end
	return mark, nil
end

function Receipts.awaiting(book: Book): { [string]: { Mark } }
	local copy = {}
	for product, marks in book.awaited do
		copy[product] = table.clone(marks)
	end
	return copy
end

-- Records a receipt; past RECEIPTS_KEPT the oldest other one goes.
local function record(book: Book, purchaseId: string, receipt: Receipt, open: Mark?)
	book.receipts[purchaseId] = receipt
	local marks = book.awaited[receipt.product]
	if marks then
		-- In the same save as the grant. Taking an older mark instead would leave this prompt's.
		Receipts.unreserve(book, receipt.product, if open and table.find(marks, open) then open else marks[1])
	end
	local count, oldest, oldestAt = 0, nil, math.huge
	for id, kept in book.receipts do
		count += 1
		if id ~= purchaseId and kept.at < oldestAt then
			oldest, oldestAt = id, kept.at
		end
	end
	if count > RECEIPTS_KEPT and oldest then
		book.receipts[oldest] = nil
	end
end

function Receipts.process(
	book: Book,
	purchaseId: string,
	product: string?,
	now: number,
	grant: (string) -> (boolean, string?, boolean?),
	open: Mark?
): (Outcome, string?)
	if book.receipts[purchaseId] then
		return "duplicate", nil
	end
	if product == nil then
		return "retry", "unknown product"
	end
	local ran, ok, err, retry = pcall(grant, product)
	if not ran then
		local why = tostring(ok)
		record(book, purchaseId, { product = product, at = now, failed = why }, open)
		return "failed", why
	end
	if ok then
		record(book, purchaseId, { product = product, at = now }, open)
		return "granted", nil
	end
	if retry then
		return "retry", err
	end
	local why = err or "refused"
	record(book, purchaseId, { product = product, at = now, refused = why }, open)
	return "refused", why
end

-- Makes loaded data sound; keeps every well-formed receipt (they guard against granting twice).
-- A gift's price level as saved: 0 or unreadable means none.
local function savedLevel(value: any): number?
	local level = Whole.of(value, 0, Whole.MAX)
	return if level > 0 then level else nil
end

function Receipts.repair(raw: any): (Book, { string })
	if type(raw) ~= "table" then
		return Receipts.new(), if raw == nil then {} else { "no purchase book: a new one" }
	end
	local fixes = {}
	local book = Receipts.new()
	for purchaseId, receipt in if type(raw.receipts) == "table" then raw.receipts else {} do
		if type(purchaseId) == "string" and type(receipt) == "table" and type(receipt.product) == "string" then
			book.receipts[purchaseId] = {
				product = receipt.product,
				at = Whole.of(receipt.at, 0, Whole.MAX),
				refused = if type(receipt.refused) == "string" then receipt.refused else nil,
				failed = if type(receipt.failed) == "string" then receipt.failed else nil,
			}
		else
			table.insert(fixes, `receipt {tostring(purchaseId)}: dropped`)
		end
	end
	for _, field in { "passes", "gifted" } do
		for pass, owned in if type(raw[field]) == "table" then raw[field] else {} do
			if type(pass) == "string" and owned == true then
				(book :: any)[field][pass] = true
			end
		end
	end
	for pass, credit in if type(raw.credits) == "table" then raw.credits else {} do
		local count = type(credit) == "table" and Whole.of(credit.count, 0, Whole.MAX)
		if type(pass) == "string" and count and count > 0 then
			book.credits[pass] = { count = count, level = savedLevel(credit.level) }
		else
			table.insert(fixes, `gift {tostring(pass)}: dropped`)
		end
	end
	for giftId, parcel in if type(raw.outbox) == "table" then raw.outbox else {} do
		local to = type(parcel) == "table" and parcel.to
		if type(giftId) == "string" and type(to) == "number" and to % 1 == 0 and type(parcel.pass) == "string" then
			book.outbox[giftId] = { pass = parcel.pass, to = to, level = savedLevel(parcel.level) }
		else
			table.insert(fixes, `gift on its way {tostring(giftId)}: dropped`)
		end
	end
	for product, marks in if type(raw.awaited) == "table" then raw.awaited else {} do
		if type(product) == "string" and type(marks) == "table" then
			local kept = {}
			for _, mark in marks do
				if type(mark) == "table" then
					table.insert(kept, { at = Whole.of(mark.at, 0, Whole.MAX) })
				else
					table.insert(fixes, `mark for {product}: dropped`)
				end
			end
			if #kept > 0 then
				book.awaited[product] = kept
			end
		else
			table.insert(fixes, `marks for {tostring(product)}: dropped`)
		end
	end
	return book, fixes
end

return Receipts
