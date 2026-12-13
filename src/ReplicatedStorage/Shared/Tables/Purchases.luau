--!strict
--[[
	Purchases: every Robux game pass and developer product, by key. The key
	is what saves and requests carry, so never rename one. The ids come from
	the game's owner, who creates each pass and product on Roblox and sets
	its price there; an id of 0 means it isn't created yet, and the game
	never offers or grants it. Prices are read from Roblox, never from here.

	  passes     owned once, checked every session (Services/Economy/Purchases)
	  products   bought again and again; each receipt is granted exactly once

	What each does is its owning system's: Vault Unlock opens the Vault and
	each Vault Expansion grows it (Inventory, Tables.Storage); Fifth Slot
	adds a loadout slot and Respec buys a respec token (Skills); the four
	Eagle packs add bought Eagles (Eagles; how many is Tables.Eagles.packs,
	whose keys match these).

	`name` is what the Store tab shows.
]]

export type Entry = { id: number, name: string }

return {
	passes = {
		VaultUnlock = { id = 0, name = "Vault" },
		FifthSlot = { id = 0, name = "Fifth Skill Slot" },
	} :: { [string]: Entry },
	products = {
		VaultExpansion = { id = 0, name = "Vault Expansion" },
		Respec = { id = 0, name = "Respec" },
		Pouch = { id = 0, name = "Pouch of Eagles" },
		Purse = { id = 0, name = "Purse of Eagles" },
		Strongbox = { id = 0, name = "Strongbox of Eagles" },
		BankVault = { id = 0, name = "Bank Vault of Eagles" },
	} :: { [string]: Entry },
}
