--!strict
--[[
	Slots: where things are worn or carried. The order here is the order the
	Character screen lists them.

	  gear     clothes, the bag and the charm: Gear items give their stats
	           here; the bag's `space` adds bag slots (Tables.Storage)
	  weapon   the loadout from the Tools and weapons page: one gun until
	           level 15, then a sidearm and a long gun, plus a blade and one
	           throwable
	  tool     the tool the hotbar's tool key takes out (Tables.Tools); one
	           until the tool wheel picks from all of them
	  look     true where a Cosmetic may be worn over the gear (looks never
	           give stats)
	  level    level the slot opens at

	Slot names are saved, so never rename one.
]]

export type Info = {
	label: string,
	group: "gear" | "weapon" | "tool",
	look: boolean,
	level: number,
}

local Slots = {}

Slots.order = { "Hat", "Top", "Hands", "Pants", "Boots", "Bag", "Charm", "Sidearm", "LongGun", "Blade", "Throwable", "Tool" }

Slots.info = {
	Hat = { label = "Hat", group = "gear", look = true, level = 1 },
	Top = { label = "Top", group = "gear", look = true, level = 1 }, -- shirt, vest or duster
	Hands = { label = "Hands", group = "gear", look = true, level = 1 }, -- gloves
	Pants = { label = "Pants", group = "gear", look = true, level = 1 },
	Boots = { label = "Boots", group = "gear", look = true, level = 1 },
	Bag = { label = "Bag", group = "gear", look = false, level = 1 }, -- worn bag: its space adds bag slots
	Charm = { label = "Charm", group = "gear", look = false, level = 1 },
	Sidearm = { label = "Sidearm", group = "weapon", look = false, level = 1 },
	LongGun = { label = "Long gun", group = "weapon", look = false, level = 15 },
	Blade = { label = "Blade", group = "weapon", look = false, level = 1 },
	Throwable = { label = "Throwable", group = "weapon", look = false, level = 1 },
	Tool = { label = "Tool", group = "tool", look = false, level = 1 },
} :: { [string]: Info }

return Slots
