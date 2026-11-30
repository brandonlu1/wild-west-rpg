--!strict
--[[
	Guns: stats once per gun ("Shared tables" in the architecture). Players own
	copies by serial (Inventory); the numbers live here once.

	Columns follow the Tools and weapons page. Range is where damage falls to
	half. Damage a second counts reloads. Robux never buys more damage than
	playing earns: special editions point at the same stats.

	Bullets are real projectiles (Shared.Combat.Ballistics): bulletSpeed is
	studs a second, bulletDrop how fast they fall (studs a second, each
	second), headshot what a hit on the head hitbox multiplies the damage by.
	First-draft numbers to tune in playtests. `weight` is how heavy a normal
	shot from this gun feels (a row of Shared.Tables.FeelTuning.weights).

	Status: only the starter gun is filled in; the other 19 weapons are on the
	Tools and weapons page. Ammo and reloads aren't built: `holds` and
	`reloadSeconds` are not used yet.
]]

export type Gun = {
	name: string,
	class: "Pistol" | "Rifle" | "Shotgun" | "Legendary",
	damage: number,
	shotsPerSecond: number,
	holds: number,
	reloadSeconds: number,
	range: number,
	bulletSpeed: number,
	bulletDrop: number,
	headshot: number,
	weight: string,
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
		bulletSpeed = 200, -- 60 studs in 0.3 s: quick, but you can see it go
		bulletDrop = 20,
		headshot = 2,
		weight = "Gunshot",
		damagePerSecond = 27.5,
		signature = { name = "Fan the Hammer", cooldown = 10, text = "Empty the cylinder in one fast burst." },
	},
}

return Guns
