--!strict
--[[
	Moments: title cards over the screen (p9: "punchy title cards like HIGH
	NOON"; level up is two seconds and never blocks). Notices draws each as
	the menu's window, small (one glass line in a fight). The data is a
	Shared/Notices/Words Moment (Words.check says what one needs); the
	samples use Words' builders where the server does. Short words only.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Items = require(ReplicatedStorage.Shared.Tables.Items)
local Words = require(ReplicatedStorage.Shared.Notices.Words)
local Make = require(script.Parent.Make)

local QUEST_ITEM = "DrifterHat"
local FOUND = "StarsteelShard"

return {
	Make.moment({
		id = "LevelUp",
		title = "Level up",
		doc = "p9: title card, new skill point, unlocks; two seconds, never blocks. p6: +20 Eagles",
		sample = Words.levelUp(13, { points = 1, health = 2, eagles = 20 }),
	}),
	Make.moment({
		id = "SkillUp",
		title = "Skill up",
		doc = "Skill trees (user, 2026-12-06): a trade's level and its points waiting to be spent",
		sample = Words.skillUp("Mining", 4, 1),
	}),
	Make.moment({
		id = "QuestComplete",
		title = "Quest complete",
		doc = "p4: a quest pays XP and money; one that gives an item shows it in its tile",
		sample = Words.questDone("Stop the Bandits and Gangsters", { xp = 380, dollars = 120 }, QUEST_ITEM),
	}),
	Make.moment({
		id = "Discovered",
		title = "Discovered",
		doc = "p4: discovering a place pays XP and marks it on the map",
		sample = Words.discovered("Copper Creek"),
	}),
	Make.moment({
		id = "NewFind",
		title = "New find",
		doc = "The first of an item worth showing off, its render on the stage",
		sample = Words.newFind(FOUND, Items[FOUND].name),
	}),
	Make.moment({
		id = "Renown",
		title = "Renown",
		doc = "p4: after level 30, XP fills Renown levels that pay cosmetics and titles, never power",
		sample = Words.renown(4, "Title: Trail Boss"),
	}),
	Make.moment({
		id = "HighNoon",
		title = "High noon",
		doc = "p9: HIGH NOON title card; p3: Brands switch off, the duel ladder opens",
		sample = { look = "banner", kicker = "The duel hour", title = "High noon", sub = "Brands are off for the hour" },
	}),
	Make.moment({
		id = "BountyClaimed",
		title = "Bounty claimed",
		doc = "p9: BOUNTY CLAIMED",
		sample = { look = "banner", kicker = "Cactus Pete", title = "Bounty claimed", rewards = Words.rewardsFor({ dollars = 120 }) },
	}),
	Make.moment({
		id = "BrandReveal",
		title = "Brand reveal",
		doc = "p9: character cut-ins on Brand rolls, speed lines behind big reveals",
		sample = { look = "banner", kicker = "Epic Brand", title = "Dust Devil" },
	}),
	Make.moment({
		id = "DuelWin",
		title = "Duel won",
		doc = "p9: character cut-ins on duel wins",
		sample = { look = "banner", kicker = "You beat Sam", title = "Fastest gun", rewards = Words.rewardsFor({ dollars = 50 }) },
	}),
}
