--!strict
--[[
	Economy.Receipts: the rules for granting Robux purchases exactly once,
	as plain functions over a player's purchase book (Saves section
	"purchases"). No Instances, no network: Services/Economy/Purchases and
	the tests share it.

	  receipts  purchaseId -> { product, at, refused? }   recorded in the same
	            save as the grant, so the two land (or are lost) together
	  order     purchaseIds, oldest first; past RECEIPTS_KEPT the oldest go
	            (Roblox only re-sends a receipt it never heard was granted)
	  passes    passKey -> true: owned at the last check that worked, the
	            fallback when Roblox can't be asked

	Receipts.process(book, purchaseId, product?, now, grant) -> outcome
	  "duplicate"  already recorded: grant nothing (the caller just saves)
	  "granted"    granted now and recorded
	  "refused"    the owning system said no for good (the Vault is as big as
	               it gets): recorded so it's never retried; the caller warns
	  "retry"      an unknown product or a passing refusal ("not loaded"):
	               nothing recorded, so Roblox asks again later
	  grant(product) -> ok, error?   the product's effect; must not yield, so
	  nothing can change between the check and the record
]]

local Receipts = {}

export type Receipt = { product: string, at: number, refused: string? }
export type Book = { receipts: { [string]: Receipt }, order: { string }, passes: { [string]: boolean } }
export type Outcome = "duplicate" | "granted" | "refused" | "retry"

local RECEIPTS_KEPT = 200
-- Refusals that pass by themselves; any other refusal is for good.
local PASSING = { ["not loaded"] = true }

Receipts.RECEIPTS_KEPT = RECEIPTS_KEPT

function Receipts.new(): Book
	return { receipts = {}, order = {}, passes = {} }
end

local function record(book: Book, purchaseId: string, receipt: Receipt)
	book.receipts[purchaseId] = receipt
	table.insert(book.order, purchaseId)
	while #book.order > RECEIPTS_KEPT do
		book.receipts[table.remove(book.order, 1) :: string] = nil
	end
end

function Receipts.process(book: Book, purchaseId: string, product: string?, now: number, grant: (string) -> (boolean, string?)): (Outcome, string?)
	if book.receipts[purchaseId] then
		return "duplicate", nil
	end
	if product == nil then
		return "retry", "unknown product"
	end
	local ok, err = grant(product)
	if ok then
		record(book, purchaseId, { product = product, at = now })
		return "granted", nil
	end
	if err and PASSING[err] then
		return "retry", err
	end
	local why = err or "refused"
	record(book, purchaseId, { product = product, at = now, refused = why })
	return "refused", why
end

-- Remembers a pass check that worked, for when the next one can't be made.
function Receipts.rememberPass(book: Book, pass: string, owned: boolean)
	book.passes[pass] = if owned then true else nil
end

function Receipts.lastKnownPass(book: Book, pass: string): boolean
	return book.passes[pass] == true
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
				at = if type(receipt.at) == "number" then receipt.at else 0,
				refused = if type(receipt.refused) == "string" then receipt.refused else nil,
			}
		else
			table.insert(fixes, `receipt {tostring(purchaseId)}: dropped`)
		end
	end
	-- The order: any receipt the saved order missed (oldest first, so they
	-- go first), then the saved order where it agrees.
	local listed: { [string]: boolean } = {}
	local saved = {}
	for _, purchaseId in if type(raw.order) == "table" then raw.order else {} do
		if type(purchaseId) == "string" and book.receipts[purchaseId] and not listed[purchaseId] then
			listed[purchaseId] = true
			table.insert(saved, purchaseId)
		end
	end
	for purchaseId in book.receipts do
		if not listed[purchaseId] then
			table.insert(book.order, purchaseId)
		end
	end
	table.sort(book.order, function(a, b)
		return book.receipts[a].at < book.receipts[b].at
	end)
	table.move(saved, 1, #saved, #book.order + 1, book.order)
	for pass, owned in if type(raw.passes) == "table" then raw.passes else {} do
		if type(pass) == "string" and owned == true then
			book.passes[pass] = true
		end
	end
	return book, fixes
end

return Receipts
