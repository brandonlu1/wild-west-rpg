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
	               else { set = {...} } (the whole list)
	  anything else (capacity, overflow, stats, ...)   its new value
]]

local Snapshot = {}

local KEYED = { "items", "equipped", "looks", "locked" }
local LISTS = { "bag", "vault" }
local STRUCTURED: { [string]: boolean } = {}
for _, field in KEYED do
	STRUCTURED[field] = true
end
for _, field in LISTS do
	STRUCTURED[field] = true
end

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
	local any = false
	for key, value in new do
		if not same(old[key], value) then
			changes[key] = value
			any = true
		end
	end
	for key in old do
		if new[key] == nil then
			changes[key] = false
			any = true
		end
	end
	return if any then changes else nil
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
	end
	return { set = table.clone(new) }
end

function Snapshot.diff(old: { [string]: any }, new: { [string]: any }): { [string]: any }?
	local patch = {}
	local any = false
	for _, field in KEYED do
		local changes = diffKeyed(old[field] or {}, new[field] or {})
		if changes then
			patch[field] = changes
			any = true
		end
	end
	for _, field in LISTS do
		local changes = diffList(old[field] or {}, new[field] or {})
		if changes then
			patch[field] = changes
			any = true
		end
	end
	for field, value in new do
		if not STRUCTURED[field] and not same(old[field], value) then
			patch[field] = value
			any = true
		end
	end
	return if any then patch else nil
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
		end
	end
	for field, value in patch do
		if not STRUCTURED[field] then
			new[field] = value
		end
	end
	return new
end

return Snapshot
