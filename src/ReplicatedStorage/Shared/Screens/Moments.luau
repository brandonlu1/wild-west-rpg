--!strict
--[[
	Moments: title cards slammed over the screen (p9: "punchy title cards
	like HIGH NOON"; level up is two seconds and never blocks). Each plays
	the kit's titleCard with { text, sub }. Short words only on the card.
]]

local Make = require(script.Parent.Make)

return {
	Make.moment({
		id = "LevelUp",
		title = "Level up",
		doc = "p9: title card, new skill point, unlocks; two seconds, never blocks. p6: +20 Eagles",
		sample = { text = "LEVEL UP", sub = "Level 13, +1 skill point, +20 Eagles" },
	}),
	Make.moment({
		id = "Renown",
		doc = "p4: after level 30, XP fills Renown levels that pay cosmetics and titles, never power",
		sample = { text = "RENOWN", sub = "Renown 4: title 'Trail Boss'" },
	}),
	Make.moment({
		id = "HighNoon",
		title = "High noon",
		doc = "p9: HIGH NOON title card; p3: Brands switch off, the duel ladder opens",
		sample = { text = "HIGH NOON", sub = "Brands are off for the hour" },
	}),
	Make.moment({
		id = "BountyClaimed",
		title = "Bounty claimed",
		doc = "p9: BOUNTY CLAIMED",
		sample = { text = "BOUNTY CLAIMED", sub = "Cactus Pete, $120" },
	}),
	Make.moment({
		id = "BrandReveal",
		title = "Brand reveal",
		doc = "p9: character cut-ins on Brand rolls, speed lines behind big reveals",
		sample = { text = "DUST DEVIL", sub = "Epic Brand" },
	}),
	Make.moment({
		id = "DuelWin",
		title = "Duel won",
		doc = "p9: character cut-ins on duel wins",
		sample = { text = "FASTEST GUN", sub = "You beat Sam, +$50" },
	}),
}
