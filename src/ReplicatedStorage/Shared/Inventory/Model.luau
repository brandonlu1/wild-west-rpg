--!strict
--[[
	Inventory.Model: the rules of one player's inventory, as plain functions
	over plain data. No Instances, no network, no clock, no randomness: the
	caller passes `now` and `newId`, so the server, the tests and (read only)
	the client all use the same code.

	The data (saved as is, under Saves' "inventory" section):

	  items      serial -> { key, count, got, from }   every record the player owns
	  bag        { serial }        what's in the bag, in display order
	  equipped   slot -> serial    gear and guns being worn or carried
	  looks      slot -> serial    cosmetics worn over the gear
	  overflow   { Record & {id?} } what arrived while the bag was full; it
	             moves in as soon as there is room (Model.drain), never lost.
	             At most OVERFLOW_MOST entries (a bound on the save's size):
	             a grant that would need more is refused whole
	  extraSlots bag slots on top of BAG_BASE (levels, a pass)
	  starterGiven

	Every serial is in exactly one of bag, equipped or looks (or inside an
	overflow entry). Model.check lists any break of that rule and
	Model.repair fixes it, keeping everything the player owns.

	Every change checks first and only then writes, so a refused change leaves
	the data exactly as it was. Changes return (ok, error) or (result, error);
	the error is a short code the client can turn into words:
	  "unknown item", "bad count", "not found", "bag full", "overflow full", "wrong slot",
	  "level", "not in bag", "not enough", "already owned"

	Model.make(items, slots) builds the same API over another catalog (tests).
]]

local Items = require(script.Parent.Parent.Tables.Items)
local SlotsModule = require(script.Parent.Slots)

export type Record = { key: string, count: number, got: number, from: string }
export type Loose = { id: string?, key: string, count: number, got: number, from: string }
export type Data = {
	items: { [string]: Record },
	bag: { string },
	equipped: { [string]: string },
	looks: { [string]: string },
	overflow: { Loose },
	extraSlots: number,
	starterGiven: boolean,
}
export type Stats = { maxHealth: number, armor: number }

local BAG_BASE = 30
local OVERFLOW_MOST = 100 -- entries overflow keeps; past it a grant refuses the rest (a bound on the save's size)
local BAG_MOST = 200 -- extraSlots can't take the bag past this
local MOST_PER_GRANT = 100000

local RARITY_ORDER = { Legendary = 1, Epic = 2, Rare = 3, Common = 4 }
local KIND_ORDER = { Gun = 1, Gear = 2, Cosmetic = 3, Tool = 4, Material = 5 }

local function make(catalog: { [string]: any }, slots: { order: { string }, info: { [string]: any } })
	local M = {}
	M.BAG_BASE = BAG_BASE
	M.OVERFLOW_MOST = OVERFLOW_MOST
	M.BAG_MOST = BAG_MOST

	local function stackOf(def: any): number
		return math.max(1, math.floor(def.stack or 1))
	end

	local function isCount(n: any): boolean
		return type(n) == "number" and n == n and n >= 1 and n <= MOST_PER_GRANT and math.floor(n) == n
	end

	function M.new(): Data
		return {
			items = {},
			bag = {},
			equipped = {},
			looks = {},
			overflow = {},
			extraSlots = 0,
			starterGiven = false,
		}
	end

	function M.def(key: string): any
		return catalog[key]
	end

	function M.capacity(data: Data): number
		return math.min(BAG_MOST, BAG_BASE + data.extraSlots)
	end

	-- Free bag slots (0 when the bag is full or, after a repair, over full).
	function M.free(data: Data): number
		return math.max(0, M.capacity(data) - #data.bag)
	end

	-- How many of `key` the bag takes right now with none of it waiting in
	-- overflow (what a shop checks before selling): the room left on its
	-- stacks plus a full stack per free slot. 0 for an unknown key.
	function M.roomFor(data: Data, key: string): number
		local def = catalog[key]
		if def == nil then
			return 0
		end
		local stack = stackOf(def)
		local room = M.free(data) * stack
		if stack > 1 then
			for _, id in data.bag do
				local record = data.items[id]
				if record and record.key == key and record.count < stack then
					room += stack - record.count
				end
			end
		end
		return room
	end

	-- Where a serial is: ("bag", index), ("equipped", slot), ("looks", slot) or nil.
	function M.where(data: Data, id: string): (string?, any)
		local i = table.find(data.bag, id)
		if i then
			return "bag", i
		end
		for slot, held in data.equipped do
			if held == id then
				return "equipped", slot
			end
		end
		for slot, held in data.looks do
			if held == id then
				return "looks", slot
			end
		end
		return nil, nil
	end

	-- Every copy of `key` the player owns, worn or not.
	function M.countOf(data: Data, key: string): number
		local n = 0
		for _, record in data.items do
			if record.key == key then
				n += record.count
			end
		end
		return n
	end

	-- Total stats of the worn gear (looks never count).
	function M.stats(data: Data): Stats
		local out = { maxHealth = 0, armor = 0 }
		for _, id in data.equipped do
			local record = data.items[id]
			local def = record and catalog[record.key]
			if def and def.stats then
				out.maxHealth += def.stats.maxHealth or 0
				out.armor += def.stats.armor or 0
			end
		end
		return out
	end

	-- Adding ------------------------------------------------------------------

	-- A stack of `key` from `from` waiting in overflow with room for more, if any.
	local function openOverflow(data: Data, key: string, stack: number, from: string): Loose?
		for _, loose in data.overflow do
			if loose.key == key and loose.from == from and loose.count < stack then
				return loose
			end
		end
		return nil
	end

	-- New overflow entries giving `count` of `key` from `from` would start.
	local function newOverflowEntries(data: Data, key: string, count: number, from: string, stack: number): number
		local left = count
		if stack > 1 then
			for _, id in data.bag do
				local record = data.items[id]
				if record and record.key == key and record.count < stack then
					left -= math.min(stack - record.count, left)
				end
			end
		end
		left -= math.min(left, M.free(data) * stack)
		local loose = if left > 0 then openOverflow(data, key, stack, from) else nil
		if loose then
			left -= math.min(stack - loose.count, left)
		end
		return math.ceil(left / stack)
	end

	-- Whether taking every `takes` from the bag and then granting every
	-- `gives` (all from `from`) would all succeed, tried on a copy so nothing
	-- changes (a quest hand-in: the items handed over can make room for the
	-- reward, and several reward items are checked together).
	function M.canExchange(data: Data, takes: { { key: string, count: number } }, gives: { { key: string, count: number } }, from: string): (boolean, string?)
		local items = {}
		for id, record in data.items do
			items[id] = table.clone(record)
		end
		local overflow = {}
		for _, loose in data.overflow do
			table.insert(overflow, table.clone(loose))
		end
		local copy: Data = {
			items = items,
			bag = table.clone(data.bag),
			equipped = table.clone(data.equipped),
			looks = table.clone(data.looks),
			overflow = overflow,
			extraSlots = data.extraSlots,
			starterGiven = data.starterGiven,
		}
		for _, take in takes do
			local ok, err = M.takeKey(copy, take.key, take.count)
			if not ok then
				return false, err
			end
		end
		local n = 0
		local function dryId(): string
			n += 1
			return `dry{n}`
		end
		for _, give in gives do
			local result, err = M.grant(copy, give.key, give.count, from, 0, dryId)
			if result == nil then
				return false, err
			end
		end
		return true, nil
	end

	-- Whether M.grant would take `count` of `key` from `from` (checks only;
	-- the same checks grant makes, so a caller can ask before it commits).
	function M.canGrant(data: Data, key: string, count: number, from: string): (boolean, string?)
		local def = catalog[key]
		if def == nil then
			return false, "unknown item"
		end
		if not isCount(count) then
			return false, "bad count"
		end
		if #data.overflow + newOverflowEntries(data, key, count, from, stackOf(def)) > OVERFLOW_MOST then
			return false, "overflow full"
		end
		return true, nil
	end

	-- Gives `count` of `key`. Stackables top up the stacks already in the bag,
	-- then start new ones; what doesn't fit waits in overflow (topping up a
	-- waiting stack from the same source first). Refused whole ("overflow
	-- full") if overflow would need more than OVERFLOW_MOST entries. Returns
	-- { placed, overflowed, ids, overflowIds } (ids: the bag's serials made
	-- or topped up; overflowIds: overflow's).
	function M.grant(data: Data, key: string, count: number, from: string, now: number, newId: () -> string)
		local ok, err = M.canGrant(data, key, count, from)
		if not ok then
			return nil, err
		end
		local stack = stackOf(catalog[key])
		local out = { placed = 0, overflowed = 0, ids = {}, overflowIds = {} }
		local left = count

		if stack > 1 then
			for _, id in data.bag do
				local record = data.items[id]
				if left > 0 and record and record.key == key and record.count < stack then
					local add = math.min(stack - record.count, left)
					record.count += add
					left -= add
					out.placed += add
					table.insert(out.ids, id)
				end
			end
		end
		while left > 0 do
			local take = math.min(stack, left)
			if M.free(data) > 0 then
				local id = newId()
				data.items[id] = { key = key, count = take, got = now, from = from }
				table.insert(data.bag, id)
				out.placed += take
				table.insert(out.ids, id)
			else
				-- Bag full: top up a waiting stack of it first, so drops farmed
				-- with a full bag don't grow overflow (and the save) one by one.
				local loose = openOverflow(data, key, stack, from)
				if loose then
					take = math.min(stack - loose.count, left)
					loose.count += take
					if loose.id then
						table.insert(out.overflowIds, loose.id)
					end
				else
					local id = newId()
					table.insert(data.overflow, { id = id, key = key, count = take, got = now, from = from })
					table.insert(out.overflowIds, id)
				end
				out.overflowed += take
			end
			left -= take
		end
		return out, nil
	end

	-- Moves overflow into the bag while there is room. Returns how many
	-- entries moved in (topping up a stack counts).
	function M.drain(data: Data, newId: () -> string): number
		local moved = 0
		local keep = {}
		for _, loose in data.overflow do
			local def = catalog[loose.key]
			local stack = if def then stackOf(def) else 1
			if stack > 1 then
				for _, id in data.bag do
					local record = data.items[id]
					if loose.count > 0 and record and record.key == loose.key and record.count < stack then
						local add = math.min(stack - record.count, loose.count)
						record.count += add
						loose.count -= add
					end
				end
			end
			if loose.count <= 0 then
				moved += 1
			elseif M.free(data) > 0 then
				local id = loose.id or newId()
				if data.items[id] ~= nil then
					id = newId() -- the serial was taken meanwhile; never overwrite a record
				end
				data.items[id] = { key = loose.key, count = loose.count, got = loose.got, from = loose.from }
				table.insert(data.bag, id)
				moved += 1
			else
				table.insert(keep, loose)
			end
		end
		data.overflow = keep
		return moved
	end

	-- Removing ----------------------------------------------------------------

	local function unplace(data: Data, id: string)
		local place, at = M.where(data, id)
		if place == "bag" then
			table.remove(data.bag, at)
		elseif place == "equipped" then
			data.equipped[at] = nil
		elseif place == "looks" then
			data.looks[at] = nil
		end
	end

	-- Takes `count` (default: all) from one record, wherever it is. Returns a
	-- copy of what was taken, with its serial, for the trade log.
	function M.remove(data: Data, id: string, count: number?)
		local record = data.items[id]
		if record == nil then
			return nil, "not found"
		end
		local take = count or record.count
		if not isCount(take) or take > record.count then
			return nil, "bad count"
		end
		record.count -= take
		if record.count <= 0 then
			data.items[id] = nil
			unplace(data, id)
		end
		return { id = id, key = record.key, count = take, got = record.got, from = record.from }, nil
	end

	-- Copies of `key` in the bag: exactly what takeKey can take (worn items never count).
	function M.bagCount(data: Data, key: string): number
		local n = 0
		for _, id in data.bag do
			local record = data.items[id]
			if record and record.key == key then
				n += record.count
			end
		end
		return n
	end

	-- Takes `count` of `key` from the bag (quests, crafting, selling). Worn
	-- items are never taken. Smallest stacks go first. All or nothing.
	function M.takeKey(data: Data, key: string, count: number)
		if not isCount(count) then
			return false, "bad count"
		end
		if M.bagCount(data, key) < count then
			return false, "not enough"
		end
		local stacks = {}
		for _, id in data.bag do
			local record = data.items[id]
			if record and record.key == key then
				table.insert(stacks, id)
			end
		end
		table.sort(stacks, function(a, b)
			return data.items[a].count < data.items[b].count
		end)
		local left = count
		for _, id in stacks do
			if left <= 0 then
				break
			end
			local take = math.min(left, data.items[id].count)
			M.remove(data, id, take)
			left -= take
		end
		return true, nil
	end

	-- Wearing -------------------------------------------------------------------

	-- Wears a bag item in its slot (a Cosmetic goes on as the look). If the
	-- slot is taken, the old item takes the new one's place in the bag, so
	-- equipping never needs a free slot.
	function M.equip(data: Data, id: string, level: number)
		local record = data.items[id]
		if record == nil then
			return false, "not found"
		end
		local index = table.find(data.bag, id)
		if index == nil then
			return false, "not in bag"
		end
		local def = catalog[record.key]
		local slot = def and def.slot
		local info = slot and slots.info[slot]
		if def == nil or info == nil then
			return false, "wrong slot"
		end
		local cosmetic = def.kind == "Cosmetic"
		if cosmetic and not info.look then
			return false, "wrong slot"
		end
		if level < math.max(def.level or 1, info.level or 1) then
			return false, "level"
		end
		local worn = if cosmetic then data.looks else data.equipped
		local old = worn[slot]
		worn[slot] = id
		if old then
			data.bag[index] = old
		else
			table.remove(data.bag, index)
		end
		return true, nil
	end

	-- Takes off what is in `slot` (the look, if `look`) and puts it at the end
	-- of the bag. Needs a free bag slot.
	function M.unequip(data: Data, slot: string, look: boolean?)
		local worn = if look then data.looks else data.equipped
		local id = worn[slot]
		if id == nil then
			return false, "not found"
		end
		if M.free(data) <= 0 then
			return false, "bag full"
		end
		worn[slot] = nil
		table.insert(data.bag, id)
		return true, nil
	end

	-- Arranging -----------------------------------------------------------------

	-- Moves a bag item to `index` (clamped to the bag).
	function M.move(data: Data, id: string, index: number)
		local from = table.find(data.bag, id)
		if from == nil then
			return false, "not in bag"
		end
		if type(index) ~= "number" or index ~= index then
			return false, "bad count"
		end
		table.remove(data.bag, from)
		local to = math.clamp(math.floor(index), 1, #data.bag + 1)
		table.insert(data.bag, to, id)
		return true, nil
	end

	-- Sorts the bag: guns, gear, cosmetics, tools, materials; rarest first;
	-- then by name, biggest stack first, then serial (so it is stable).
	function M.sort(data: Data)
		local function rank(id: string)
			local record = data.items[id]
			local def = record and catalog[record.key]
			if def == nil then
				return 99, 99, record and record.key or "", 0
			end
			return KIND_ORDER[def.kind] or 9, RARITY_ORDER[def.rarity] or 9, def.name, record.count
		end
		table.sort(data.bag, function(a, b)
			local ka, ra, na, ca = rank(a)
			local kb, rb, nb, cb = rank(b)
			if ka ~= kb then
				return ka < kb
			elseif ra ~= rb then
				return ra < rb
			elseif na ~= nb then
				return na < nb
			elseif ca ~= cb then
				return ca > cb
			end
			return a < b
		end)
		return true, nil
	end

	-- Moving between players (trades, the auction escrow) ----------------------

	-- Lifts a whole bag record out, serial and all. Worn items can't go.
	function M.detach(data: Data, id: string)
		if data.items[id] == nil then
			return nil, "not found"
		end
		if table.find(data.bag, id) == nil then
			return nil, "not in bag"
		end
		local record = data.items[id]
		data.items[id] = nil
		table.remove(data.bag, table.find(data.bag, id))
		return { id = id, key = record.key, count = record.count, got = record.got, from = record.from }, nil
	end

	-- Puts a detached record into this bag under its own serial. Needs room.
	function M.attach(data: Data, loose: Loose)
		if catalog[loose.key] == nil then
			return false, "unknown item"
		end
		if type(loose.id) ~= "string" or not isCount(loose.count) then
			return false, "bad count"
		end
		if data.items[loose.id] ~= nil then
			return false, "already owned"
		end
		if M.free(data) <= 0 then
			return false, "bag full"
		end
		data.items[loose.id :: string] = { key = loose.key, count = loose.count, got = loose.got, from = loose.from }
		table.insert(data.bag, loose.id :: string)
		return true, nil
	end

	-- Checking and repairing ----------------------------------------------------

	-- Lists every break of the data's rules (empty when it is sound).
	function M.check(data: Data): { string }
		local problems = {}
		local seen: { [string]: string } = {}
		local function see(id: string, where: string)
			if seen[id] then
				table.insert(problems, `{id} is in {seen[id]} and {where}`)
			end
			seen[id] = where
			if data.items[id] == nil then
				table.insert(problems, `{where} holds {id}, which has no record`)
			end
		end
		for _, id in data.bag do
			see(id, "bag")
		end
		for slot, id in data.equipped do
			see(id, "equipped." .. slot)
			local record = data.items[id]
			local def = record and catalog[record.key]
			if def == nil or def.slot ~= slot or def.kind == "Cosmetic" then
				table.insert(problems, `equipped.{slot} holds something that doesn't go there`)
			end
		end
		for slot, id in data.looks do
			see(id, "looks." .. slot)
			local record = data.items[id]
			local def = record and catalog[record.key]
			if def == nil or def.slot ~= slot or def.kind ~= "Cosmetic" then
				table.insert(problems, `looks.{slot} holds something that doesn't go there`)
			end
		end
		for id, record in data.items do
			if seen[id] == nil then
				table.insert(problems, `{id} is owned but in no place`)
			end
			local def = catalog[record.key]
			if not isCount(record.count) or (def and record.count > stackOf(def)) then
				table.insert(problems, `{id} has a bad count`)
			end
		end
		return problems
	end

	-- Makes loaded data sound. Never deletes a thing the player owns: bad
	-- places go back to the bag, oversized stacks spill into overflow, items
	-- whose key left the catalog stay in the bag (unwearable) until a
	-- migration deals with them. Returns what it changed, for the logs.
	function M.repair(raw: any, newId: () -> string): (Data, { string })
		local fixes = {}
		local data: Data = if type(raw) == "table" then raw else M.new()
		if type(raw) ~= "table" then
			table.insert(fixes, "no inventory: started a new one")
		end
		for field, blank in M.new() :: any do
			if type((data :: any)[field]) ~= type(blank) then
				(data :: any)[field] = blank
				table.insert(fixes, `reset {field}`)
			end
		end
		data.extraSlots = math.clamp(math.floor(data.extraSlots), 0, BAG_MOST - BAG_BASE)

		-- Records: a key and a whole count; extra beyond a stack spills.
		for id, record in data.items do
			if type(id) ~= "string" or type(record) ~= "table" or type(record.key) ~= "string" then
				data.items[id] = nil
				table.insert(fixes, `dropped a record with no key ({tostring(id)})`)
				continue
			end
			record.got = if type(record.got) == "number" then record.got else 0
			record.from = if type(record.from) == "string" then record.from else "unknown"
			if type(record.count) ~= "number" or record.count ~= record.count or record.count < 1 then
				data.items[id] = nil
				table.insert(fixes, `dropped {id}: count {tostring(record.count)}`)
				continue
			end
			record.count = math.floor(record.count)
			local def = catalog[record.key]
			local stack = if def then stackOf(def) else math.huge
			if record.count > stack then
				local spill = record.count - stack
				record.count = stack
				while spill > 0 do
					local take = math.min(stack, spill)
					table.insert(data.overflow, { key = record.key, count = take, got = record.got, from = record.from })
					spill -= take
				end
				table.insert(fixes, `{id}: stack over {stack}, the rest went to overflow`)
			end
		end

		-- Places: each serial once, in a place it can be.
		local placed: { [string]: boolean } = {}
		local strays: { string } = {}
		for _, worn in { data.equipped, data.looks } do
			local isLook = worn == data.looks
			for slot, id in worn do
				local record = type(id) == "string" and data.items[id]
				local def = record and catalog[record.key]
				local fits = def ~= nil
					and def.slot == slot
					and (def.kind == "Cosmetic") == isLook
					and not placed[id]
				if not fits then
					worn[slot] = nil
					if record and not placed[id] then
						table.insert(strays, id)
					end
					table.insert(fixes, `took {tostring(id)} out of {slot}`)
				else
					placed[id] = true
				end
			end
		end
		local bag = {}
		for _, id in data.bag do
			if type(id) == "string" and data.items[id] and not placed[id] then
				placed[id] = true
				table.insert(bag, id)
			else
				table.insert(fixes, `dropped {tostring(id)} from the bag list (missing or twice)`)
			end
		end
		for _, id in strays do
			if not placed[id] then
				placed[id] = true
				table.insert(bag, id)
			end
		end
		for id in data.items do
			if not placed[id] then
				placed[id] = true
				table.insert(bag, id)
				table.insert(fixes, `{id} was in no place: put in the bag`)
			end
		end
		data.bag = bag

		-- Overflow entries need a key and a whole count.
		local overflow = {}
		for _, loose in data.overflow do
			if type(loose) == "table" and type(loose.key) == "string" and type(loose.count) == "number" and loose.count >= 1 then
				loose.count = math.floor(loose.count)
				loose.got = if type(loose.got) == "number" then loose.got else 0
				loose.from = if type(loose.from) == "string" then loose.from else "unknown"
				if loose.id ~= nil and (type(loose.id) ~= "string" or data.items[loose.id] ~= nil) then
					loose.id = newId()
				end
				table.insert(overflow, loose)
			else
				table.insert(fixes, "dropped a broken overflow entry")
			end
		end
		data.overflow = overflow
		return data, fixes
	end

	-- What the client is sent: the data plus what it can't work out itself.
	function M.snapshot(data: Data)
		local items = {}
		for id, record in data.items do
			items[id] = { key = record.key, count = record.count }
		end
		local overflow = 0
		for _, loose in data.overflow do
			overflow += loose.count
		end
		return {
			items = items,
			bag = table.clone(data.bag),
			equipped = table.clone(data.equipped),
			looks = table.clone(data.looks),
			capacity = M.capacity(data),
			overflow = overflow,
			stats = M.stats(data),
		}
	end

	return M
end

local Model = make(Items, SlotsModule)
Model.make = make
return Model
