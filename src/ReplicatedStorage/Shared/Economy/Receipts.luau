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

	Receipts.addCredit(book, pass, level?), .credit(book, pass) -> count, level?,
	.takeCredit(book, pass) -> taken?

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
export type Book = {
	receipts: { [string]: Receipt },
	passes: { [string]: boolean },
	gifted: { [string]: boolean },
	credits: { [string]: Credit },
}
export type Outcome = "duplicate" | "granted" | "refused" | "failed" | "retry"

local RECEIPTS_KEPT = 200

Receipts.RECEIPTS_KEPT = RECEIPTS_KEPT

function Receipts.new(): Book
	return { receipts = {}, passes = {}, gifted = {}, credits = {} }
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

-- Records a receipt; past RECEIPTS_KEPT the oldest other one goes.
local function record(book: Book, purchaseId: string, receipt: Receipt)
	book.receipts[purchaseId] = receipt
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
	grant: (string) -> (boolean, string?, boolean?)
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
		record(book, purchaseId, { product = product, at = now, failed = why })
		return "failed", why
	end
	if ok then
		record(book, purchaseId, { product = product, at = now })
		return "granted", nil
	end
	if retry then
		return "retry", err
	end
	local why = err or "refused"
	record(book, purchaseId, { product = product, at = now, refused = why })
	return "refused", why
end

-- Makes loaded data sound; keeps every well-formed receipt (they guard against granting twice).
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
			local level = Whole.of(credit.level, 0, Whole.MAX)
			book.credits[pass] = { count = count, level = if level > 0 then level else nil }
		else
			table.insert(fixes, `gift {tostring(pass)}: dropped`)
		end
	end
	return book, fixes
end

return Receipts
