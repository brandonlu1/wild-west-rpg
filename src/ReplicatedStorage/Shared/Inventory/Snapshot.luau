--!strict
--[[
	Inventory.Snapshot: the client's copy of an inventory (Model.snapshot)
	sent as changes. The server sends one whole snapshot, then only a patch
	of what changed since the last thing it sent, so a loot drop that tops
	up one stack sends that one record, not the whole bag.

	  Snapshot.diff(old, new)   -> patch?   nil when nothing the client sees changed
	  Snapshot.apply(old, patch) -> new     a new table; `old` is left as it was

	A patch holds only the fields that changed:
	  items, equipped, looks, locked   key -> new value, or false where it went
	  bag, vault   { append = {...} } when serials were only added at the end,
	               { remove = {...} } when some left and the rest kept their
	               order (a sale, a quest), else { set = {...} } (the whole list)
	  anything else (capacity, overflow, stats, ...)   its new value
]]

local Snapshot = {}

local KEYED = { "items", "equipped", "looks", "locked" }
local LISTS = { "bag", "vault" }
local STRUCTURED = { items = true, equipped = true, looks = true, locked = true, bag = true, vault = true }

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

local function diffKeyed(old: { [string]: any }, new: { [string]: any }): { [string]: any }?
	local changes = {}
	for key, value in new do
		if not same(old[key], value) then
			changes[key] = value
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

local function diffList(old: { string }, new: { string }): { [string]: { string } }?
	if #new >= #old then
		local prefix = true
		for i, id in old do
			if new[i] ~= id then
				prefix = false
				break
			end
		end
		if prefix then
			return if #new == #old then nil else { append = table.move(new, #old + 1, #new, 1, {}) }
		end
	else
		local removed = removedFrom(old, new)
		if removed then
			return { remove = removed }
		end
	end
	return { set = table.clone(new) }
end

function Snapshot.diff(old: { [string]: any }, new: { [string]: any }): { [string]: any }?
	local patch = {}
	for _, field in KEYED do
		patch[field] = diffKeyed(old[field] or {}, new[field] or {})
	end
	for _, field in LISTS do
		patch[field] = diffList(old[field] or {}, new[field] or {})
	end
	for field, value in new do
		if not (STRUCTURED :: any)[field] and not same(old[field], value) then
			patch[field] = value
		end
	end
	return if next(patch) ~= nil then patch else nil
end

function Snapshot.apply(old: { [string]: any }, patch: { [string]: any }): { [string]: any }
	local new = table.clone(old)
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
		if changes and changes.set then
			new[field] = table.clone(changes.set)
		elseif changes and changes.append then
			local list = table.clone(old[field] or {})
			table.move(changes.append, 1, #changes.append, #list + 1, list)
			new[field] = list
		elseif changes and changes.remove then
			local gone = {}
			for _, id in changes.remove do
				gone[id] = true
			end
			local list = {}
			for _, id in old[field] or {} do
				if not gone[id] then
					table.insert(list, id)
				end
			end
			new[field] = list
		end
	end
	for field, value in patch do
		if not (STRUCTURED :: any)[field] then
			new[field] = value
		end
	end
	return new
end

return Snapshot
