--!strict
--[[
	Purchases: every Robux game pass and developer product, by key. The key
	is what saves and requests carry, so never rename one. The ids come from
	the game's owner, who creates each pass and product on Roblox and sets
	its price there; an id of 0 means it isn't created yet, and the game
	never offers or grants it. Prices are read from Roblox, never from here.

	  passes     owned once, checked every session (Services/Economy/Purchases)
	  products   bought again and again; each receipt is granted exactly once

	What each one does is the owning system's (the user's design, decisions
	of 12-06): Vault Unlock opens the Vault with 20 slots and each Vault
	Expansion adds 10, up to five (Inventory, Tables.Storage); the Fifth
	Slot pass adds a loadout slot and Respec buys a respec token (Skills).
]]

export type Entry = { id: number }

return {
	passes = {
		VaultUnlock = { id = 0 },
		FifthSlot = { id = 0 },
	} :: { [string]: Entry },
	products = {
		VaultExpansion = { id = 0 },
		Respec = { id = 0 },
	} :: { [string]: Entry },
}
