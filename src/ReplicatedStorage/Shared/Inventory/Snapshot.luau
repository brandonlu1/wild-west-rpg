--!strict
--[[
	Inventory.Snapshot: the client's copy of an inventory (Model.snapshot)
	sent as changes. The server sends one whole snapshot, then only a patch
	of what changed since the last thing it sent, so a loot drop that tops
	up one stack sends that stack's new count, not the whole bag.
	Shared.Inventory.Sync numbers the messages and keeps both ends in step.

	  Snapshot.diff(old, new)    -> patch?   nil when nothing the client sees changed
	  Snapshot.apply(old, patch) -> new?, reason?   a new table; `old` is left as
	      it was. nil and the reason when the patch wasn't made against `old` (a
	      count for a record it doesn't have, a place past the end of a list)

	A patch holds only the fields that changed:
	  items        serial -> { key, count } for a new or changed record, just
	               the count when only that changed (a stack topped up or
	               used), false where the record went
	  equipped, looks, locked   key -> new value, or false where it went
	  bag, vault   { append = {...} } when serials were only added at the end,
	               { remove = {...} } when some left and the rest kept their
	               order (a sale, a quest), { put = { index, serial, ... } }
	               when a few places changed (a gear swap), else
	               { set = {...} } (the whole list)
	  anything else (capacity, overflow, stats, ...)   its new value; every
	               such field is always present in a snapshot
]]

local Snapshot = {}

local KEYED = { "equipped", "looks", "locked" }
local LISTS = { "bag", "vault" }
local STRUCTURED = { items = true, equipped = true, looks = true, locked = true, bag = true, vault = true }
-- A place in `put` costs its index and serial on the wire (43 bytes), a place in the
-- whole list the serial alone (34): past about 79% of places changed, `set` is smaller.
local PUT_SHARE_MOST = 0.75

type Record = { [string]: any } -- one of Model.snapshot's items

local function same(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for key, value in a do
		if b[key] ~= value then
			return false
		end
	end
	for key in b do
		if a[key] == nil then
			return false
		end
	end
	return true
end

-- Whether two records share every field but the count.
local function sameButCount(a: Record, b: Record): boolean
	for field, value in a do
		if field ~= "count" and b[field] ~= value then
			return false
		end
	end
	for field in b do
		if a[field] == nil then
			return false
		end
	end
	return true
end

local function wholeIfChanged(before: any, value: any): any
	return if same(before, value) then nil else value
end

-- A stack topped up or used sends just its count; a new or other change, the record.
local function itemChange(before: Record?, record: Record): any
	if before == nil then
		return record
	elseif same(before, record) then
		return nil
	end
	return if sameButCount(before, record) then record.count else record
end

-- Key by key: what `change` says to send for each key in `new` (nil: nothing), false where one went.
local function diffKeyed(
	old: { [string]: any },
	new: { [string]: any },
	change: (before: any, value: any) -> any
): { [string]: any }?
	local changes = {}
	for key, value in new do
		local sent = change(old[key], value)
		if sent ~= nil then
			changes[key] = sent
		end
	end
	for key in old do
		if new[key] == nil then
			changes[key] = false
		end
	end
	return if next(changes) ~= nil then changes else nil
end

-- The serials `old` lost if `new` is `old` minus them, order kept; else nil.
local function removedFrom(old: { string }, new: { string }): { string }?
	local removed = {}
	local j = 1
	for _, id in old do
		if new[j] == id then
			j += 1
		else
			table.insert(removed, id)
		end
	end
	return if j == #new + 1 then removed else nil
end

-- Two lists of one length: the places that differ as { index, serial, ... }
-- (empty when none), or nil when so many changed that the whole list is smaller.
local function changedPlaces(old: { string }, new: { string }): { any }?
	local most = math.floor(#new * PUT_SHARE_MOST)
	local put = {}
	local changed = 0
	for index, id in new do
		if old[index] ~= id then
			changed += 1
			if changed > most then
				return nil
			end
			table.insert(put, index)
			table.insert(put, id)
		end
	end
	return put
end

local function diffList(old: { string }, new: { string }): { [string]: { any } }?
	if #new == #old then
		local put = changedPlaces(old, new)
		if put == nil then
			return { set = table.clone(new) }
		end
		return if #put > 0 then { put = put } else nil
	elseif #new > #old then
		for i, id in old do
			if new[i] ~= id then
				return { set = table.clone(new) }
			end
		end
		return { append = table.move(new, #old + 1, #new, 1, {}) }
	end
	local removed = removedFrom(old, new)
	return if removed then { remove = removed } else { set = table.clone(new) }
end

function Snapshot.diff(old: { [string]: any }, new: { [string]: any }): { [string]: any }?
	local patch = {}
	patch.items = diffKeyed(old.items or {}, new.items or {}, itemChange)
	for _, field in KEYED do
		patch[field] = diffKeyed(old[field] or {}, new[field] or {}, wholeIfChanged)
	end
	for _, field in LISTS do
		patch[field] = diffList(old[field] or {}, new[field] or {})
	end
	for field, value in new do
		if not (STRUCTURED :: any)[field] and not same(old[field], value) then
			patch[field] = value
		end
	end
	for field in old do
		if not (STRUCTURED :: any)[field] and new[field] == nil then
			error(`Snapshot.diff: {field} left the snapshot, and a patch can't clear it`)
		end
	end
	return if next(patch) ~= nil then patch else nil
end

local function applyItems(old: { [string]: Record }, changes: { [string]: any }): ({ [string]: Record }?, string?)
	local items = table.clone(old)
	for id, value in changes do
		if value == false then
			items[id] = nil
		elseif type(value) == "number" then
			local before = old[id]
			if before == nil then
				return nil, `a count for {id}, which the copy doesn't have`
			end
			local record = table.clone(before)
			record.count = value
			items[id] = record
		else
			items[id] = value
		end
	end
	return items, nil
end

local function applyList(old: { string }, changes: { [string]: { any } }): ({ string }?, string?)
	if changes.set then
		return table.clone(changes.set) :: { string }, nil
	elseif changes.append then
		local list = table.clone(old)
		table.move(changes.append, 1, #changes.append, #list + 1, list)
		return list, nil
	elseif changes.put then
		local list = table.clone(old)
		for i = 1, #changes.put, 2 do
			local index = changes.put[i]
			if list[index] == nil then
				return nil, `place {index} is past the end of a list of {#list}`
			end
			list[index] = changes.put[i + 1]
		end
		return list, nil
	end
	local gone = {}
	for _, id in changes.remove do
		gone[id] = true
	end
	local list = {}
	for _, id in old do
		if not gone[id] then
			table.insert(list, id)
		end
	end
	return list, nil
end

function Snapshot.apply(old: { [string]: any }, patch: { [string]: any }): ({ [string]: any }?, string?)
	local new = table.clone(old)
	if patch.items then
		local items, reason = applyItems(old.items or {}, patch.items)
		if items == nil then
			return nil, reason
		end
		new.items = items
	end
	for _, field in KEYED do
		local changes = patch[field]
		if changes then
			local keyed = table.clone(old[field] or {})
			for key, value in changes do
				keyed[key] = if value == false then nil else value
			end
			new[field] = keyed
		end
	end
	for _, field in LISTS do
		local changes = patch[field]
		if changes then
			local list, reason = applyList(old[field] or {}, changes)
			if list == nil then
				return nil, `{field}: {reason}`
			end
			new[field] = list
		end
	end
	for field, value in patch do
		if not (STRUCTURED :: any)[field] then
			new[field] = value
		end
	end
	return new, nil
end

return Snapshot
