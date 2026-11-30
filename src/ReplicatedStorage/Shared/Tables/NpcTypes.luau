--!strict
--[[
	NpcTypes: stats once per type ("Shared tables" in the architecture).
	Each live NPC keeps only its own state (health, position, target) and points
	at its type here, so a hundred bandits share one copy of these numbers.

	XP for a kill comes from level: 10 + 3 x level (Experience and levels page).

	Status: shell. Fill from the bestiary on the Western RPG world page.
]]

export type NpcType = {
	name: string,
	level: number,
	health: number,
	brain: string, -- the state table Brain runs for this type
	thinkRate: number, -- Brain updates a second while awake (5 to 10)
	gun: string?, -- a key in Tables.Guns, for NPCs that shoot
}

local NpcTypes: { [string]: NpcType } = {}

return NpcTypes
