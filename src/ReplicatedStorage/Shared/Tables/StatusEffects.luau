--!strict
--[[
	StatusEffects: the four effects of the design (p4: poison, burning, stun,
	slow), for players and creatures alike. The design gives no numbers, so
	these are untuned first guesses; tune them here.

	  label      what the HUD's Effects plates call it (Shared/Screens/Hud)
	  order      its place in that list, lowest first
	  duration   seconds one application lasts
	  maxStacks  how many applications add up (1: another one only renews the timer)
	  tick       seconds between damage ticks; damage is per stack, per tick
	  damageKind what the ticks hurt with (Shared/Combat/Armor: armor turns
	             only blows, so these go through it)
	  speed      the share of their speed the target keeps (0: rooted)
	  stops      the target can't act while it is on
	  immunity   it can't land again while on, nor for this many seconds after
	             it wears off (no stun-lock)

	The rules that use them are in Shared/Combat/Status.
]]

local Armor = require(script.Parent.Parent.Combat.Armor)

export type Def = {
	label: string,
	order: number,
	duration: number,
	maxStacks: number,
	tick: number?,
	damage: number?,
	damageKind: Armor.Kind?,
	speed: number?,
	stops: boolean?,
	immunity: number?,
}

local StatusEffects: { [string]: Def } = {
	Stun = { label = "Stunned", order = 1, duration = 1.5, maxStacks = 1, speed = 0, stops = true, immunity = 3 },
	Burning = { label = "Burning", order = 2, duration = 4, maxStacks = 1, tick = 1, damage = 5, damageKind = "fire" },
	Poison = { label = "Poison", order = 3, duration = 6, maxStacks = 5, tick = 1, damage = 2, damageKind = "venom" },
	Slow = { label = "Slowed", order = 4, duration = 3, maxStacks = 1, speed = 0.6 },
}

return StatusEffects
