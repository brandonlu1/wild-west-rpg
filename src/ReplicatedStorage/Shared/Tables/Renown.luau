--!strict
--[[
	Renown: what Renown levels pay once a player passes the level cap (design
	p4: cosmetics and titles, never power). A data list only: titles and
	cosmetics aren't built yet, so nothing is handed out. The names are
	placeholders until the user picks the real list.

	  Renown.rewards           every reward, by Renown level, ascending
	  Renown.at(renownLevel)   the reward at that Renown level, or nil
]]

export type Reward = {
	renown: number,
	kind: "title" | "cosmetic",
	name: string,
}

local rewards: { Reward } = {
	{ renown = 1, kind = "title", name = "Trail Hand" },
	{ renown = 2, kind = "cosmetic", name = "Weathered Bandana" },
	{ renown = 3, kind = "title", name = "Sagebrush Rider" },
	{ renown = 4, kind = "title", name = "Trail Boss" },
	{ renown = 5, kind = "cosmetic", name = "Silver Spurs" },
	{ renown = 7, kind = "title", name = "Dust Walker" },
	{ renown = 10, kind = "cosmetic", name = "Frontier Duster" },
	{ renown = 12, kind = "title", name = "Mesa Ghost" },
	{ renown = 15, kind = "cosmetic", name = "Gilded Hatband" },
	{ renown = 20, kind = "title", name = "Legend of the Territory" },
}

local byRenown: { [number]: Reward } = {}
for _, reward in rewards do
	byRenown[reward.renown] = reward
end

local Renown = {}

Renown.rewards = rewards

function Renown.at(renownLevel: number): Reward?
	return byRenown[renownLevel]
end

return Renown
