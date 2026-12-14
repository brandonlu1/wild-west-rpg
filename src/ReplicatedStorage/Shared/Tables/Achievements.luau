--!strict
--[[
	Achievements: the lifetime goals of the Quests tab, each in tiers claimed
	one at a time. Every count is something the game already saves. The key is
	the id saves carry: never rename one.

	  category  "progress", "hunting" or "exploring"
	  icon      a Ui/GlassArt icon
	  ask       the requirement, {n} standing for the tier's goal
	  counter   what is counted:
	              level                 the player's level
	              jobs                  job board quests finished
	              story                 story quests finished
	              kills  { targets }    lifetime kills of those creatures
	              beasts { targets }    how many of those creatures were ever killed
	              places                places found
	              place  { place }      1 once that place is found
	  tiers     goal and what it pays: dollars, or a title (kept with the save;
	            nothing shows titles over heads yet)
]]

export type Counter = { kind: string, targets: { string }?, place: string? }
export type Tier = { goal: number, dollars: number?, title: string? }
export type Achievement = {
	name: string,
	category: string,
	icon: string,
	ask: string,
	order: number,
	counter: Counter,
	tiers: { Tier },
}

local function kills(...: string): Counter
	return { kind = "kills", targets = { ... } }
end

local Achievements: { [string]: Achievement } = {
	Level = {
		name = "Making a Name", category = "progress", icon = "bolt", ask = "Reach level {n}", order = 1,
		counter = { kind = "level" },
		tiers = { { goal = 5, dollars = 50 }, { goal = 10, dollars = 100 }, { goal = 15, dollars = 200 }, { goal = 20, dollars = 300 }, { goal = 30, title = "Legend" } },
	},
	Jobs = {
		name = "Odd Jobs", category = "progress", icon = "quests", ask = "Finish {n} jobs from the board", order = 2,
		counter = { kind = "jobs" },
		tiers = { { goal = 5, dollars = 50 }, { goal = 25, dollars = 200 }, { goal = 100, title = "Hired Gun" } },
	},
	Story = {
		name = "The Noon Train", category = "progress", icon = "brand", ask = "Finish story quests", order = 3,
		counter = { kind = "story" },
		tiers = { { goal = 1, dollars = 50 }, { goal = 12, title = "Noon Rider" } },
	},
	Coyotes = {
		name = "Coyote Chaser", category = "hunting", icon = "paw", ask = "Kill {n} Coyotes", order = 4,
		counter = kills("Coyote"),
		tiers = { { goal = 10, dollars = 25 }, { goal = 50, dollars = 100 }, { goal = 200, title = "Howler" } },
	},
	Wolves = {
		name = "Wolf Hunter", category = "hunting", icon = "paw", ask = "Kill {n} Wolves", order = 5,
		counter = kills("Wolf"),
		tiers = { { goal = 10, dollars = 50 }, { goal = 50, dollars = 150 }, { goal = 200, title = "Wolfsbane" } },
	},
	Rattlers = {
		name = "Rattler Wrangler", category = "hunting", icon = "venom", ask = "Kill {n} Rattlesnakes", order = 6,
		counter = kills("Rattlesnake", "GiantRattlesnake"),
		tiers = { { goal = 10, dollars = 25 }, { goal = 50, dollars = 100 }, { goal = 200, title = "Snake Eyes" } },
	},
	Gunslingers = {
		name = "Outlaw's Bane", category = "hunting", icon = "revolver", ask = "Kill {n} Gunslingers", order = 7,
		counter = kills("Gunslinger"),
		tiers = { { goal = 10, dollars = 50 }, { goal = 50, dollars = 150 }, { goal = 200, title = "Lawbringer" } },
	},
	Beasts = {
		name = "Big Game", category = "hunting", icon = "skull", ask = "Bring down {n} of the great beasts", order = 8,
		counter = { kind = "beasts", targets = { "SnakeBoss", "Judge", "DireWolf" } },
		tiers = { { goal = 1, dollars = 100 }, { goal = 3, title = "Big Game Hunter" } },
	},
	Places = {
		name = "Trailblazer", category = "exploring", icon = "map", ask = "Discover {n} places", order = 9,
		counter = { kind = "places" },
		tiers = { { goal = 4, dollars = 50 }, { goal = 8, dollars = 150 }, { goal = 12, title = "Trailblazer" } },
	},
	DeadZone = {
		name = "Where Law Ends", category = "exploring", icon = "flag", ask = "Set foot in The Dead Man's Zone", order = 10,
		counter = { kind = "place", place = "DeadMansZone" },
		tiers = { { goal = 1, title = "Outcast" } },
	},
}

return Achievements
