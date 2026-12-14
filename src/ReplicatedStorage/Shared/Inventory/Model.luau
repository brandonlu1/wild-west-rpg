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
	  vault      { serial }        locked storage (Tables.Storage): Robux opens it
	  overflow   { Record & {id?} } what arrived while the bag was full; it
	             moves in as soon as there is room (Model.drain), never lost.
	             At most OVERFLOW_MOST entries (a bound on the save's size):
	             a grant that would need more is refused whole; a record a
	             trade moves in (M.receive) never is: it has nowhere else to go
	  locked     serial -> true    the player's lock: can't be sold, dropped,
	             traded or used up by quests and crafting (the player's own
	             use, a tonic drunk, still may); new loot never tops up a
	             locked stack
	  vaultExpansions  Vault Expansions bought (the pass itself isn't saved: Roblox
	                   knows who owns it, so callers pass `vaultUnlocked` in)
	  starterGiven

	Bag space is Storage.BAG_BASE plus the `space` of the worn gear (the bag
	in the Bag slot). Taking off or swapping a bag never deletes anything:
	what no longer fits moves to overflow. Vault space is Storage.VAULT_BASE
	plus VAULT_STEP per expansion while unlocked; items always come back
	out, even if the pass is gone.

	Every serial is in exactly one of bag, equipped, looks or vault (or
	inside an overflow entry). Model.check lists any break of that rule and
	Model.repair fixes it, keeping everything the player owns.

	Every change checks first and only then writes, so a refused change leaves
	the data exactly as it was. Changes return (ok, error) or (result, error);
	the error is a short code the client can turn into words:
	  "unknown item", "bad count", "not found", "bag full", "overflow full", "wrong slot",
	  "level", "not in bag", "not enough", "already owned", "locked", "vault locked",
	  "vault full", "not in vault", "maxed"

	Model.make(items, slots, storage) builds the same API over another catalog (tests).
	Model.levelNeeded(def, slotInfo) is the level an item needs to go on.
]]

local Items = require(script.Parent.Parent.Tables.Items)
local SlotsModule = require(script.Parent.Slots)
local StorageTable = require(script.Parent.Parent.Tables.Storage)
local Whole = require(script.Parent.Parent.Util.Whole)

export type Record = { key: string, count: number, got: number, from: string }
export type Loose = { id: string?, key: string, count: number, got: number, from: string }
export type Data = {
	items: { [string]: Record },
	bag: { string },
	equipped: { [string]: string },
	looks: { [string]: string },
	vault: { string },
	overflow: { Loose },
	locked: { [string]: boolean },
	vaultExpansions: number,
	starterGiven: boolean,
}
export type Stats = { maxHealth: number, armor: number }

local OVERFLOW_MOST = 100 -- entries overflow keeps; past it a grant refuses the rest (a bound on the save's size)
-- Fields older saves carry that nothing reads any more (repair drops them).
local LEGACY_FIELDS = { "extraSlots", "vaultUnlocked" }
local MOST_PER_GRANT = 100000

local RARITY_ORDER = { Legendary = 1, Epic = 2, Rare = 3, Common = 4 }
local KIND_ORDER = { Gun = 1, Gear = 2, Cosmetic = 3, Tool = 4, Material = 5 }

local function levelNeeded(def: any, slotInfo: any): number
	return math.max(def.level or 1, slotInfo.level or 1)
end

local function make(catalog: { [string]: any }, slots: { order: { string }, info: { [string]: any } }, limits: typeof(StorageTable))
	local M = {}
	M.BAG_BASE = limits.BAG_BASE
	M.OVERFLOW_MOST = OVERFLOW_MOST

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
			vault = {},
			overflow = {},
			locked = {},
			vaultExpansions = 0,
			starterGiven = false,
		}
	end

	function M.def(key: string): any
		return catalog[key]
	end

	-- Bag slots a record adds while worn (its item's `space`; 0 for most).
	local function spaceOf(data: Data, id: string?): number
		local record = id and data.items[id]
		local def = record and catalog[record.key]
		return if def and def.space then math.max(0, math.floor(def.space)) else 0
	end

	local function wornSpace(data: Data): number
		local space = 0
		for _, id in data.equipped do
			space += spaceOf(data, id)
		end
		return space
	end

	local function capacityFor(space: number): number
		return math.min(limits.BAG_MOST, limits.BAG_BASE + space)
	end

	function M.capacity(data: Data): number
		return capacityFor(wornSpace(data))
	end

	-- `unlocked`: whether the player owns the Vault Unlock pass this session.
	function M.vaultCapacity(data: Data, unlocked: boolean): number
		return if unlocked then limits.VAULT_BASE + limits.VAULT_STEP * data.vaultExpansions else 0
	end

	-- Free bag slots (0 when the bag is full or, after a repair, over full).
	function M.free(data: Data): number
		return math.max(0, M.capacity(data) - #data.bag)
	end

	-- The one lock rule for stacks: a locked record never takes in or gives
	-- copies, so new loot doesn't lock itself and a locked stack stays whole.
	local function isLocked(data: Data, id: string): boolean
		return data.locked[id] == true
	end
	M.isLocked = isLocked

	local function mergeable(data: Data, id: string?): boolean
		return id == nil or not isLocked(data, id)
	end

	-- The bag's unlocked records of `key`: what quests, crafting, selling and stacking may use.
	local function usable(data: Data, key: string): { string }
		local out = {}
		for _, id in data.bag do
			local record = data.items[id]
			if record and record.key == key and mergeable(data, id) then
				table.insert(out, id)
			end
		end
		return out
	end

	-- Bag stacks of `key` with room that grants and drains may top up.
	local function openStacks(data: Data, key: string, stack: number): { string }
		local out = {}
		if stack > 1 then
			for _, id in usable(data, key) do
				if data.items[id].count < stack then
					table.insert(out, id)
				end
			end
		end
		return out
	end

	-- A waiting record given a new serial because its own collided with an
	-- owned one: the lock can't tell the two apart, so both keep it (a lock
	-- too many never loses anything; one too few could).
	local function shareLock(data: Data, from: string?, to: string)
		if from and data.locked[from] then
			data.locked[to] = true
		end
	end

	-- Serials waiting in overflow (a lock on one is still a lock on something owned).
	local function waitingIds(data: Data): { [string]: boolean }
		local out = {}
		for _, loose in data.overflow do
			if loose.id then
				out[loose.id] = true
			end
		end
		return out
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
		local fits = M.free(data) * stack
		for _, id in openStacks(data, key, stack) do
			fits += stack - data.items[id].count
		end
		return fits
	end

	-- Where a serial is: ("bag", index), ("equipped", slot), ("looks", slot), ("vault", index) or nil.
	function M.where(data: Data, id: string): (string?, any)
		local i = table.find(data.bag, id)
		if i then
			return "bag", i
		end
		local v = table.find(data.vault, id)
		if v then
			return "vault", v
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

	-- A stack of `key` from `from` waiting in overflow with room for more, if any
	-- (never a locked record spilled there).
	local function openOverflow(data: Data, key: string, stack: number, from: string): Loose?
		for _, loose in data.overflow do
			if loose.key == key and loose.from == from and loose.count < stack and mergeable(data, loose.id) then
				return loose
			end
		end
		return nil
	end

	-- New overflow entries giving `count` of `key` from `from` would start.
	local function newOverflowEntries(data: Data, key: string, count: number, from: string, stack: number): number
		local left = count
		for _, id in openStacks(data, key, stack) do
			left -= math.min(stack - data.items[id].count, left)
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
		local copy = M.copy(data)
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

		for _, id in openStacks(data, key, stack) do
			local record = data.items[id]
			if left > 0 then
				local add = math.min(stack - record.count, left)
				record.count += add
				left -= add
				out.placed += add
				table.insert(out.ids, id)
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
			if mergeable(data, loose.id) then -- a locked record moves back in whole, lock and all
				for _, id in openStacks(data, loose.key, stack) do
					local record = data.items[id]
					if loose.count > 0 then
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
					shareLock(data, loose.id, id)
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
		elseif place == "vault" then
			table.remove(data.vault, at)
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
			data.locked[id] = nil
			unplace(data, id)
		end
		return { id = id, key = record.key, count = take, got = record.got, from = record.from }, nil
	end

	-- Copies of `key` takeKey can take: in the bag and not locked (worn and vaulted items never count).
	function M.bagCount(data: Data, key: string): number
		local n = 0
		for _, id in usable(data, key) do
			n += data.items[id].count
		end
		return n
	end

	-- Takes `count` of `key` from the bag (quests, crafting, selling). Worn,
	-- vaulted and locked items are never taken. Smallest stacks go first. All or
	-- nothing. The third result lists what left each stack, for M.giveBack.
	function M.takeKey(data: Data, key: string, count: number): (boolean, string?, { Loose }?)
		if not isCount(count) then
			return false, "bad count", nil
		end
		if M.bagCount(data, key) < count then
			return false, "not enough", nil
		end
		local taken: { Loose } = {}
		local stacks = usable(data, key)
		table.sort(stacks, function(a, b)
			return data.items[a].count < data.items[b].count
		end)
		local left = count
		for _, id in stacks do
			if left <= 0 then
				break
			end
			local take = math.min(left, data.items[id].count)
			table.insert(taken, (M.remove(data, id, take)) :: Loose)
			left -= take
		end
		return true, nil, taken
	end

	-- A whole record into the bag under its own serial, or into overflow when
	-- the bag is full.
	local function putInBagOrOverflow(data: Data, loose: Loose): string
		local id = loose.id :: string
		if M.free(data) > 0 then
			data.items[id] = { key = loose.key, count = loose.count, got = loose.got, from = loose.from }
			table.insert(data.bag, id)
			return "bag"
		end
		table.insert(data.overflow, { id = id, key = loose.key, count = loose.count, got = loose.got, from = loose.from })
		return "overflow"
	end

	-- Returns what was just taken out of this bag (a sale or hand-in that
	-- couldn't finish) with the age and source it had, so a bought copy stays
	-- bought. Back to its own stack or serial where it can. Never refused, as
	-- M.receive: these were the player's a moment ago. Returns where the
	-- copies went, one entry a serial, for the trade log.
	function M.giveBack(data: Data, taken: { Loose }, newId: () -> string): { Loose }
		local landed: { Loose } = {}
		for _, loose in taken do
			local id = loose.id :: string
			local left = loose.count
			local record = data.items[id]
			if record and record.key == loose.key and record.from == loose.from and mergeable(data, id) then
				local def = catalog[loose.key]
				-- Overflow may have topped the stack up since, so it may not all fit.
				local add = math.clamp(if def then stackOf(def) - record.count else left, 0, left)
				record.count += add
				left -= add
				if add > 0 then
					table.insert(landed, { id = id, key = loose.key, count = add, got = record.got, from = loose.from })
				end
			end
			if left <= 0 then
				continue
			end
			if data.items[id] ~= nil or waitingIds(data)[id] then
				id = newId()
			end
			local rest: Loose = { id = id, key = loose.key, count = left, got = loose.got, from = loose.from }
			putInBagOrOverflow(data, rest)
			table.insert(landed, rest)
		end
		return landed
	end

	-- Copies of `key` on the player, in the bag or worn: what a tool's use may
	-- count on (the vault and overflow are not at hand). Locked ones count: a
	-- lock guards against selling, not against the player's own use.
	function M.carried(data: Data, key: string): number
		local n = 0
		for _, ids in { data.bag, data.equipped } :: { { [any]: string } } do
			for _, id in ids do
				local record = data.items[id]
				if record and record.key == key then
					n += record.count
				end
			end
		end
		return n
	end

	-- Wearing -------------------------------------------------------------------

	-- Moves the last `count` bag records to overflow, serials and locks kept
	-- (a smaller bag: nothing is deleted, it waits for room).
	local function spill(data: Data, count: number)
		for _ = 1, count do
			local id = table.remove(data.bag) :: string
			local record = data.items[id]
			data.items[id] = nil
			table.insert(data.overflow, { id = id, key = record.key, count = record.count, got = record.got, from = record.from })
		end
	end

	-- How many bag records won't fit once the worn space changes by `spaceChange`
	-- and the bag holds `bagAfter` records; refused only if some must spill and
	-- overflow can't take them (a repair may already have it past its bound).
	local function overspill(data: Data, bagAfter: number, spaceChange: number): (number?, string?)
		local over = math.max(0, bagAfter - capacityFor(wornSpace(data) + spaceChange))
		if over > 0 and #data.overflow + over > OVERFLOW_MOST then
			return nil, "overflow full"
		end
		return over, nil
	end

	-- Uses up one of what is worn in `slot` (a tonic drunk from the Tool
	-- slot). When the worn stack runs out, the bag's first stack of the same
	-- key moves into the slot, so the hotbar keeps it; with none, the slot
	-- empties, and a worn bag's space goes with it (as taking it off). The
	-- player's own use, so a lock doesn't stop it. Returns what was taken, as
	-- M.remove.
	function M.useWorn(data: Data, slot: string)
		local id = data.equipped[slot]
		if id == nil then
			return nil, "not found"
		end
		local worn = data.items[id]
		local refillAt: number? = nil
		local over = 0
		if worn.count == 1 then
			for index, nextId in data.bag do
				if data.items[nextId].key == worn.key then
					refillAt = index
					break
				end
			end
			if refillAt == nil then
				local spilled, err = overspill(data, #data.bag, -spaceOf(data, id))
				if spilled == nil then
					return nil, err
				end
				over = spilled
			end
		end
		local taken, err = M.remove(data, id, 1)
		if taken == nil then
			return nil, err
		end
		if refillAt then
			data.equipped[slot] = table.remove(data.bag, refillAt)
		end
		spill(data, over)
		return taken, nil
	end

	-- Wears a bag item in its slot (a Cosmetic goes on as the look). If the
	-- slot is taken, the old item takes the new one's place in the bag, so
	-- equipping never needs a free slot. A smaller bag than the one it
	-- replaces sends what no longer fits to overflow.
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
		if level < levelNeeded(def, info) then
			return false, "level"
		end
		local worn = if cosmetic then data.looks else data.equipped
		local old = worn[slot]
		local bagAfter = if old then #data.bag else #data.bag - 1
		local over, err = overspill(data, bagAfter, if cosmetic then 0 else spaceOf(data, id) - spaceOf(data, old))
		if over == nil then
			return false, err
		end
		worn[slot] = id
		if old then
			data.bag[index] = old
		else
			table.remove(data.bag, index)
		end
		spill(data, over)
		return true, nil
	end

	-- Takes off what is in `slot` (the look, if `look`) and puts it at the end
	-- of the bag. Needs a free bag slot, except for a bag: taking one off
	-- (full or not) sends what then doesn't fit to overflow.
	function M.unequip(data: Data, slot: string, look: boolean?)
		local worn = if look then data.looks else data.equipped
		local id = worn[slot]
		if id == nil then
			return false, "not found"
		end
		local space = if look then 0 else spaceOf(data, id)
		if space == 0 and M.free(data) <= 0 then
			return false, "bag full"
		end
		local over, err = overspill(data, #data.bag + 1, -space)
		if over == nil then
			return false, err
		end
		worn[slot] = nil
		spill(data, over)
		table.insert(data.bag, id)
		return true, nil
	end

	-- The vault and the lock -----------------------------------------------------

	function M.toVault(data: Data, id: string, unlocked: boolean)
		local index = table.find(data.bag, id)
		if index == nil then
			return false, "not in bag"
		end
		if not unlocked then
			return false, "vault locked"
		end
		if #data.vault >= M.vaultCapacity(data, unlocked) then
			return false, "vault full"
		end
		table.remove(data.bag, index)
		table.insert(data.vault, id)
		return true, nil
	end

	-- Always allowed with bag room, even without the pass: nothing is held hostage.
	function M.fromVault(data: Data, id: string)
		local index = table.find(data.vault, id)
		if index == nil then
			return false, "not in vault"
		end
		if M.free(data) <= 0 then
			return false, "bag full"
		end
		table.remove(data.vault, index)
		table.insert(data.bag, id)
		return true, nil
	end

	function M.setLocked(data: Data, id: string, locked: boolean)
		if data.items[id] == nil then
			return false, "not found"
		end
		data.locked[id] = if locked then true else nil
		return true, nil
	end

	function M.vaultExpansionsLeft(data: Data): number
		return math.max(limits.VAULT_STEPS_MOST - data.vaultExpansions, 0)
	end

	function M.canExpandVault(data: Data): boolean
		return M.vaultExpansionsLeft(data) > 0
	end

	-- One Vault Expansion bought.
	function M.expandVault(data: Data)
		if not M.canExpandVault(data) then
			return false, "maxed"
		end
		data.vaultExpansions += 1
		return true, nil
	end

	-- Whether a record may leave the player (sold, dropped, traded): in the bag and not locked.
	function M.canGiveAway(data: Data, id: string): (boolean, string?)
		if data.items[id] == nil then
			return false, "not found"
		end
		if table.find(data.bag, id) == nil then
			return false, "not in bag"
		end
		if isLocked(data, id) then
			return false, "locked"
		end
		return true, nil
	end

	-- Throws away `count` (default: all) of a bag record the player may give away.
	function M.discard(data: Data, id: string, count: number?)
		local ok, err = M.canGiveAway(data, id)
		if not ok then
			return nil, err
		end
		return M.remove(data, id, count)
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

	-- Lifts a whole bag record out, serial and all. Worn, vaulted and locked items can't go.
	function M.detach(data: Data, id: string)
		local ok, err = M.canGiveAway(data, id)
		if not ok then
			return nil, err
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
		putInBagOrOverflow(data, loose)
		return true, nil
	end

	-- Room for `records` whole records moved in from elsewhere (M.receive):
	-- free bag slots plus the overflow entries left under OVERFLOW_MOST.
	function M.roomForRecords(data: Data): number
		return M.free(data) + math.max(0, OVERFLOW_MOST - #data.overflow)
	end

	-- Takes in a record that has already left another inventory (a trade):
	-- into the bag under its own serial, or, when the bag is full, into
	-- overflow (serial kept) to move in when room opens, like a drop. Never
	-- refused for a full overflow: the record has nowhere else to go, so
	-- callers check M.roomForRecords first. Returns "bag" or "overflow".
	function M.receive(data: Data, loose: Loose): (string?, string?)
		if type(loose.id) == "string" and waitingIds(data)[loose.id] then
			return nil, "already owned"
		end
		local attached, err = M.attach(data, loose)
		if attached then
			return "bag", nil
		elseif err ~= "bag full" then
			return nil, err
		end
		return putInBagOrOverflow(data, loose), nil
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
		for _, id in data.vault do
			see(id, "vault")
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
		if #data.bag > M.capacity(data) then
			table.insert(problems, `the bag holds {#data.bag}, over its {M.capacity(data)}`)
		end
		local waiting = waitingIds(data)
		for id in data.locked do
			if data.items[id] == nil and not waiting[id] then
				table.insert(problems, `locked {id}, which isn't owned`)
			end
		end
		return problems
	end

	-- A copy to try changes on (canExchange): no table shared with `data`.
	function M.copy(data: Data): Data
		local out = table.clone(data) :: any
		for field, value in data :: any do
			if type(value) == "table" then
				out[field] = table.clone(value)
			end
		end
		for id, record in data.items do
			out.items[id] = table.clone(record)
		end
		for i, loose in data.overflow do
			out.overflow[i] = table.clone(loose)
		end
		return out
	end

	-- Makes loaded data sound. Never deletes a thing the player owns: bad
	-- places go back to the bag, oversized stacks and a bag over its space
	-- spill into overflow, items whose key left the catalog stay in the bag
	-- (unwearable) until a migration deals with them. Returns what it changed,
	-- for the logs.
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
		for _, legacy in LEGACY_FIELDS do
			(data :: any)[legacy] = nil
		end
		data.vaultExpansions = Whole.of(data.vaultExpansions, 0, limits.VAULT_STEPS_MOST)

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
				local extra = record.count - stack
				record.count = stack
				while extra > 0 do
					local take = math.min(stack, extra)
					table.insert(data.overflow, { key = record.key, count = take, got = record.got, from = record.from })
					extra -= take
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
		local function keepListed(list: { any }, name: string): { string }
			local kept = {}
			for _, id in list do
				if type(id) == "string" and data.items[id] and not placed[id] then
					placed[id] = true
					table.insert(kept, id)
				else
					table.insert(fixes, `dropped {tostring(id)} from the {name} list (missing or twice)`)
				end
			end
			return kept
		end
		local bag = keepListed(data.bag, "bag")
		data.vault = keepListed(data.vault, "vault") -- may stay over its size (a lost pass): items still come out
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
					local fresh = newId()
					if type(loose.id) == "string" then
						shareLock(data, loose.id, fresh)
					end
					loose.id = fresh
				end
				table.insert(overflow, loose)
			else
				table.insert(fixes, "dropped a broken overflow entry")
			end
		end
		data.overflow = overflow

		-- More in the bag than it holds (a bag's space changed): the rest waits in overflow.
		local over = #data.bag - M.capacity(data)
		if over > 0 then
			spill(data, over)
			table.insert(fixes, `bag over its space: {over} moved to overflow`)
		end

		-- Locks only on things the player still has.
		local waiting = waitingIds(data)
		for id, on in data.locked do
			if on ~= true or type(id) ~= "string" or (data.items[id] == nil and not waiting[id]) then
				data.locked[id] = nil
			end
		end
		return data, fixes
	end

	-- What the client is sent: the data plus what it can't work out itself.
	function M.snapshot(data: Data, vaultUnlocked: boolean)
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
			vault = table.clone(data.vault),
			locked = table.clone(data.locked),
			capacity = M.capacity(data),
			vaultCapacity = M.vaultCapacity(data, vaultUnlocked),
			vaultUnlocked = vaultUnlocked,
			vaultMaxed = not M.canExpandVault(data),
			overflow = overflow,
			stats = M.stats(data),
		}
	end

	return M
end

local Model = make(Items, SlotsModule, StorageTable)
Model.levelNeeded = levelNeeded
Model.make = make
return Model
