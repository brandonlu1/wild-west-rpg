--!strict
-- How the Map page shows each kind of place (Tables/Places): its word, icon and colour.

export type Look = { words: string, icon: string, colour: Color3 }

local function look(words: string, icon: string, hex: string): Look
	return table.freeze({ words = words, icon = icon, colour = Color3.fromHex(hex) })
end

local Kinds: { [string]: Look } = {
	town = look("Town", "town", "9fd4ff"),
	den = look("Creature den", "paw", "f0bd72"),
	["outlaw camp"] = look("Outlaw camp", "tent", "ff9c7a"),
	["boss lair"] = look("Boss lair", "skull", "ff6f66"),
	landmark = look("Landmark", "mesa", "d9d2c4"),
	["lawless land"] = look("Lawless land", "warn", "ff6159"),
}

return table.freeze(Kinds)
