--!strict
--[[
	Owned: the rules for the Brands a player owns, on their save section
	"brands" (Server Progression/OwnedBrands keeps it):

	  owned   { [key] = { xp = number } }   every Brand they own, with its mastery xp
	  slots   { ["1"] = key?, ["2"] = key? } what sits in each Brand slot (string
	                                         keys: a save can't hold an array with holes)
	  onQ     1 | 2                          which slot is on Q

	Keys are Tables.Brands pool keys. A key that has left the pool stays in
	`owned` (a Brand is never thrown away) but is never carried. Slot 2
	opens with the Second Brand Slot pass (Brands.SLOTS); `open` below is
	how many slots the player has now.

	  Owned.fresh()
	  Owned.repair(save)                  -> save, fixes      fixes broken values; never drops an owned Brand
	  Owned.grant(save, key)              -> isNew            a pool Brand joins; a playable one fills an empty slot 1
	  Owned.equip(save, slot, key, open)  -> problem?         an owned, playable Brand into a slot (trades places if in the other)
	  Owned.swap(save, open)              -> problem?         Q moves to the other slot
	  Owned.carried(save, open)           -> key?             the playable Brand on Q (else the other open slot's)
	  Owned.addXp(save, key, xp)          -> before?, after?  mastery levels around the gain; nil if not owned
]]

local Brands = require(script.Parent.Parent.Tables.Brands)
local Mastery = require(script.Parent.Mastery)

export type Save = {
	owned: { [string]: { xp: number } },
	slots: { [string]: string? }, -- an empty slot has no entry
	onQ: number,
}

local Owned = {}

-- Each slot's key in the save, by slot number.
local SLOT_KEYS = { "1", "2" }
assert(#SLOT_KEYS == Brands.SLOTS.withPass, "Owned: one save key per Brand slot")

local function isSlot(value: any): boolean
	return SLOT_KEYS[value] ~= nil
end

local function otherSlot(slot: number): number
	return 3 - slot -- of two
end

function Owned.fresh(): Save
	return { owned = {}, slots = {}, onQ = 1 }
end

local function finiteNonNegative(value: any): boolean
	return type(value) == "number" and value == value and value >= 0 and value ~= math.huge
end

function Owned.repair(raw: any): (Save, { string })
	local fixes: { string } = {}
	if type(raw) ~= "table" then
		table.insert(fixes, "no brands section: started fresh")
		return Owned.fresh(), fixes
	end
	local save = Owned.fresh()

	if type(raw.owned) == "table" then
		for key, entry in raw.owned do
			if type(key) ~= "string" then
				table.insert(fixes, `dropped an owned Brand under a {typeof(key)} key`)
			elseif type(entry) ~= "table" or not finiteNonNegative(entry.xp) then
				table.insert(fixes, `{key}: broken mastery reset to 0`)
				save.owned[key] = { xp = 0 }
			else
				save.owned[key] = { xp = entry.xp }
			end
		end
	elseif raw.owned ~= nil then
		table.insert(fixes, "owned wasn't a table")
	end

	if type(raw.slots) == "table" then
		for name, key in raw.slots do
			if not table.find(SLOT_KEYS, name) then
				table.insert(fixes, `dropped slot {tostring(name)}`)
			elseif type(key) ~= "string" or save.owned[key] == nil then
				table.insert(fixes, `slot {name} held {tostring(key)}, which isn't owned: emptied`)
			else
				save.slots[name] = key
			end
		end
		if save.slots["1"] ~= nil and save.slots["1"] == save.slots["2"] then
			save.slots["2"] = nil
			table.insert(fixes, "the same Brand sat in both slots: slot 2 emptied")
		end
	elseif raw.slots ~= nil then
		table.insert(fixes, "slots wasn't a table")
	end

	if isSlot(raw.onQ) then
		save.onQ = raw.onQ
	elseif raw.onQ ~= nil then
		table.insert(fixes, `onQ was {tostring(raw.onQ)}: set to 1`)
	end
	return save, fixes
end

-- A key in a slot that can be carried: owned and playable.
local function usable(save: Save, key: string?): boolean
	return key ~= nil and save.owned[key] ~= nil and Brands.get(key) ~= nil
end

function Owned.grant(save: Save, key: string): boolean
	assert(Brands.entry(key) ~= nil, `Owned.grant: '{tostring(key)}' is not in the Brand pool`)
	local isNew = save.owned[key] == nil
	if isNew then
		save.owned[key] = { xp = 0 }
	end
	if Brands.get(key) ~= nil and not usable(save, save.slots["1"]) and save.slots["2"] ~= key then
		save.slots["1"] = key
	end
	return isNew
end

function Owned.equip(save: Save, slot: number, key: string, open: number): string?
	if not isSlot(slot) then
		return "no such slot"
	end
	if slot > open then
		return "that slot isn't open"
	end
	if save.owned[key] == nil then
		return "you don't own that Brand"
	end
	if Brands.get(key) == nil then
		return "that Brand can't be used yet"
	end
	local name = SLOT_KEYS[slot]
	local other = SLOT_KEYS[otherSlot(slot)]
	if save.slots[name] == key then
		return nil
	end
	if save.slots[other] == key then
		save.slots[other] = save.slots[name]
	end
	save.slots[name] = key
	return nil
end

function Owned.swap(save: Save, open: number): string?
	if open < 2 then
		return "you have one Brand slot"
	end
	local other = otherSlot(save.onQ)
	if not usable(save, save.slots[SLOT_KEYS[other]]) then
		return "the other slot is empty"
	end
	save.onQ = other
	return nil
end

function Owned.carried(save: Save, open: number): string?
	local first = if open >= 2 then save.onQ else 1
	local key = save.slots[SLOT_KEYS[first]]
	if usable(save, key) then
		return key
	end
	if open >= 2 then
		local second = save.slots[SLOT_KEYS[otherSlot(first)]]
		if usable(save, second) then
			return second
		end
	end
	return nil
end

function Owned.addXp(save: Save, key: string, xp: number): (number?, number?)
	local entry = save.owned[key]
	if entry == nil or not finiteNonNegative(xp) then
		return nil, nil
	end
	local before = Mastery.levelOf(entry.xp)
	entry.xp += xp
	return before, (Mastery.levelOf(entry.xp))
end

return Owned
