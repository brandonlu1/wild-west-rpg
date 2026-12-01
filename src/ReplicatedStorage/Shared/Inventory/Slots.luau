--!strict
--[[
	Slots: where things are worn or carried. The order here is the order the
	Character screen lists them.

	  gear     clothes and the charm: Gear items give their stats here
	  weapon   the loadout from the Tools and weapons page: one gun until
	           level 15, then a sidearm and a long gun, plus a blade and one
	           throwable
	  look     true where a Cosmetic may be worn over the gear (looks never
	           give stats; Robux never buys power)
	  level    level the slot opens at

	Slot names are saved, so never rename one.
]]

export type Info = {
	label: string,
	group: "gear" | "weapon",
	look: boolean,
	level: number,
}

local Slots = {}

Slots.order = { "Hat", "Top", "Pants", "Boots", "Charm", "Sidearm", "LongGun", "Blade", "Throwable" }

Slots.info = {
	Hat = { label = "Hat", group = "gear", look = true, level = 1 },
	Top = { label = "Top", group = "gear", look = true, level = 1 }, -- shirt, vest or duster
	Pants = { label = "Pants", group = "gear", look = true, level = 1 },
	Boots = { label = "Boots", group = "gear", look = true, level = 1 },
	Charm = { label = "Charm", group = "gear", look = false, level = 1 },
	Sidearm = { label = "Sidearm", group = "weapon", look = false, level = 1 },
	LongGun = { label = "Long gun", group = "weapon", look = false, level = 15 },
	Blade = { label = "Blade", group = "weapon", look = false, level = 1 },
	Throwable = { label = "Throwable", group = "weapon", look = false, level = 1 },
} :: { [string]: Info }

return Slots
