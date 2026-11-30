--!strict
--[[
	Guns: stats once per gun ("Shared tables" in the architecture). Players own
	copies by serial (Inventory); the numbers live here once.

	Columns follow the Tools and weapons page. Range is where damage falls to
	half. Damage a second counts reloads. Robux never buys more damage than
	playing earns: special editions point at the same stats.

	Status: shell. Only the starter gun is filled in; the other 19 weapons are on
	the Tools and weapons page.
]]

export type Gun = {
	name: string,
	class: "Pistol" | "Rifle" | "Shotgun" | "Legendary",
	damage: number,
	shotsPerSecond: number,
	holds: number,
	reloadSeconds: number,
	range: number,
	damagePerSecond: number,
	signature: { name: string, cooldown: number, text: string },
}

local Guns: { [string]: Gun } = {
	Peacekeeper = {
		name = "Peacekeeper",
		class = "Pistol",
		damage = 22,
		shotsPerSecond = 2.5,
		holds = 6,
		reloadSeconds = 2.4,
		range = 60,
		damagePerSecond = 27.5,
		signature = { name = "Fan the Hammer", cooldown = 10, text = "Empty the cylinder in one fast burst." },
	},
}

return Guns
