--!strict
--[[
	Quests: every quest as data (design p3: "a handful of objectives (kill,
	gather, deliver, escort) cover most quests"). Shared.Quests.Model holds the
	rules; Services/Quests/Quests runs them. The key is the quest's id, which
	saves and remotes carry, so never rename one.

	  name        what the player sees (the Journal, the HUD's tracked quest)
	  kind        the Journal's kind: Story, Side, Bounty, Daily job, ...
	  giver       the townsperson who offers it (a Tables.Townsfolk.looks key); nil: nobody
	  autoStart   starts by itself once `level` and `needs` are met (the story's opening)
	  level       the level needed to take it (default 1)
	  needs       quest ids that must be done first
	  repeatable  may be taken again once done
	  turnIn      the townsperson it is handed in to; nil: it completes on its last step
	  turnInText  the Journal's line while it waits to be handed in (with turnIn)
	  steps       in order; a step is done when all its objectives are:
	                text        the Journal's line for the step
	                objectives  each { kind, label, ... }:
	                  kill     target (a Tables.NpcTypes key, or a list of them), count;
	                           every player credited with the kill counts it
	                  collect  item (a Tables.Items key), count: have them, worn or in the bag
	                  talk     npc: talk to that townsperson
	                  deliver  item, count, npc: hand them over (taken from the bag)
	                  escort   escort: an id the escort system finishes (Quests.signal)
	                label       the HUD's tracked line, before the count ("Gunslingers 2/5")
	  rewards     xp (a Tables.Experience.sources key), dollars, items { { key, count } };
	              paid once, the moment the quest completes
	  waitingOn   what the game doesn't have yet for this quest (enemies, items); a
	              waiting quest is never offered or started, and Quests_Test lets it
	              name things that don't exist yet

	Sample quests to build the system with; the story's real quests come
	from the design's Act 1.
]]

export type Objective = {
	kind: "kill" | "collect" | "talk" | "deliver" | "escort",
	label: string,
	target: (string | { string })?,
	item: string?,
	count: number?,
	npc: string?,
	escort: string?,
}
export type Step = { text: string, objectives: { Objective } }
export type Rewards = { xp: string?, dollars: number?, items: { { key: string, count: number } }? }
export type Quest = {
	name: string,
	kind: string,
	giver: string?,
	autoStart: boolean?,
	level: number?,
	needs: { string }?,
	repeatable: boolean?,
	turnIn: string?,
	turnInText: string?,
	steps: { Step },
	rewards: Rewards,
	waitingOn: string?,
}

local Quests: { [string]: Quest } = {
	-- The user's first quest (2026-12-04: "stop bandits, gunslingers and
	-- gangsters"). The gunslingers exist (the Sundown Gang's camp, WorldMap
	-- Homes.Gunslingers); the bandits and gangsters follow once they do.
	SundownGunslingers = {
		name = "The Sundown Gang",
		kind = "Story",
		autoStart = true,
		steps = {
			{
				text = "Stop the gunslingers at the Sundown Gang's camp under the southern mesas",
				objectives = { { kind = "kill", target = "Gunslinger", count = 5, label = "Gunslingers" } },
			},
		},
		rewards = { xp = "storyQuest", dollars = 60, items = { { key = "GoldPan", count = 1 } } },
	},
	BanditsAndGangsters = {
		name = "Stop the Bandits and Gangsters",
		kind = "Story",
		giver = "sheriff",
		needs = { "SundownGunslingers" },
		turnIn = "sheriff",
		turnInText = "Report to the sheriff",
		steps = {
			{
				text = "Clear the bandits and gangsters off the roads",
				objectives = {
					{ kind = "kill", target = "Bandit", count = 6, label = "Bandits" },
					{ kind = "kill", target = "Gangster", count = 4, label = "Gangsters" },
				},
			},
		},
		rewards = { xp = "storyQuest", dollars = 120 },
		waitingOn = "bandit and gangster enemies",
	},

	CoyotesAtTheCorral = {
		name = "Coyotes at the Corral",
		kind = "Side",
		giver = "stable_master",
		turnIn = "stable_master",
		turnInText = "Tell the stable master",
		steps = {
			{
				text = "Thin out the coyotes worrying the horses",
				objectives = { { kind = "kill", target = "Coyote", count = 6, label = "Coyotes" } },
			},
		},
		rewards = { xp = "sideQuest", dollars = 40 },
	},
	CopperForTheAssayer = {
		name = "Copper for the Assayer",
		kind = "Side",
		giver = "assayer",
		steps = {
			{
				text = "Mine copper ore in Hollow Mesa's cave",
				objectives = { { kind = "collect", item = "CopperOre", count = 10, label = "Copper ore" } },
			},
			{
				text = "Bring the copper to the assayer",
				objectives = { { kind = "deliver", item = "CopperOre", count = 10, npc = "assayer", label = "Copper delivered" } },
			},
		},
		rewards = { xp = "sideQuest", dollars = 30 },
	},
}

return Quests
