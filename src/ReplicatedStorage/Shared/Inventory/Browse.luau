--!strict
--[[
	Inventory.Browse: what the inventory page shows of the player's snapshot.
	Plain functions over plain data, so the tests run them.

	  Browse.left, Browse.right      the page's worn slots, top to bottom
	  Browse.label(slot)             the page's word for a slot
	  Browse.bag(snapshot, catalog, query, slot?) -> { serial }
	      the bag in its own order, narrowed by the search words and by what
	      fits `slot`
	  Browse.compare(item, worn?) -> { { label, value, change } }
	      an item's stats, and how they differ from what is worn in its place
	  Browse.facts(item, gun?) -> { { label, value } }
	      an item's numbers in words, most telling first: a gun's from its
	      Tables/Guns entry, gear's stats as "+N" (the popups show a few)

	Blade and Throwable are left off the page until an item goes in them
	(Browse_Test fails when one does).
]]

local Browse = {}

Browse.left = { "Hat", "Top", "Pants", "Boots", "Charm" }
Browse.right = { "Hands", "Sidearm", "LongGun", "Tool", "Bag" }

local LABELS: { [string]: string } = {
	Hat = "Head",
	Top = "Body",
	Pants = "Pants",
	Boots = "Feet",
	Charm = "Charm",
	Hands = "Hands",
	Sidearm = "Item 1", -- the hotbar's key 1
	LongGun = "Item 2", -- the hotbar's key 2
	Tool = "Tool",
	Bag = "Bag",
}

export type StatRow = { label: string, value: number, change: number }
export type Fact = { label: string, value: string }

function Browse.label(slot: string): string
	return LABELS[slot] or slot
end

local function matches(key: string, def: any, words: string): boolean
	if words == "" then
		return true
	end
	local text = if def then `{def.name} {def.kind} {def.rarity}` else key
	return string.find(string.lower(text), words, 1, true) ~= nil
end

function Browse.bag(snapshot: any, catalog: { [string]: any }, query: string, slot: string?): { string }
	local words = string.lower((string.match(query, "^%s*(.-)%s*$")) or "")
	local shown = {}
	for _, id in snapshot.bag do
		local record = snapshot.items[id]
		local def = record and catalog[record.key]
		if record and (slot == nil or (def and def.slot == slot)) and matches(record.key, def, words) then
			table.insert(shown, id)
		end
	end
	return shown
end

local STATS = {
	{
		label = "Health",
		of = function(def: any): number
			return def.stats and def.stats.maxHealth or 0
		end,
	},
	{
		label = "Armor",
		of = function(def: any): number
			return def.stats and def.stats.armor or 0
		end,
	},
	{
		label = "Bag slots",
		of = function(def: any): number
			return def.space or 0
		end,
	},
}

-- A look goes on over the gear and never changes stats, so it has no rows.
function Browse.compare(item: any, worn: any?): { StatRow }
	local rows = {}
	if item.kind == "Cosmetic" then
		return rows
	end
	for _, stat in STATS do
		local value = stat.of(item)
		local change = value - if worn then stat.of(worn) else 0
		if value ~= 0 or change ~= 0 then
			table.insert(rows, { label = stat.label, value = value, change = change })
		end
	end
	return rows
end

local GUN_FACTS: { { label: string, of: (gun: any) -> string } } = {
	{
		label = "Damage",
		of = function(gun: any): string
			return tostring(gun.damage)
		end,
	},
	{
		label = "Fire rate",
		of = function(gun: any): string
			return `{gun.shotsPerSecond}/s`
		end,
	},
	{
		label = "Rounds",
		of = function(gun: any): string
			return tostring(gun.holds)
		end,
	},
	{
		label = "Reload",
		of = function(gun: any): string
			return `{gun.reloadSeconds} s`
		end,
	},
}

function Browse.facts(item: any, gun: any?): { Fact }
	local facts: { Fact } = {}
	if gun then
		for _, fact in GUN_FACTS do
			table.insert(facts, { label = fact.label, value = fact.of(gun) })
		end
		return facts
	end
	for _, row in Browse.compare(item) do
		table.insert(facts, { label = row.label, value = `+{row.value}` })
	end
	return facts
end

return Browse
