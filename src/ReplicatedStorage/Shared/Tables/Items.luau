--!strict
--[[
	Items: one entry per kind of gear, loot or tool ("Shared tables" in the
	architecture). Each copy a player owns is a separate record with its own
	serial in Inventory; this table only holds what every copy has in common.

	Status: shell. Fill from the Gear, loot and inventory system and the Tools
	and weapons page.
]]

export type Item = {
	name: string,
	kind: "Gun" | "Hat" | "Coat" | "Charm" | "Tool" | "Ore" | "Cosmetic",
	rarity: "Common" | "Uncommon" | "Rare" | "Epic" | "Legendary",
	tradeable: boolean, -- TradeRules still checks Roblox's paid-item policy
	gun: string?, -- a key in Tables.Guns when kind is "Gun"
}

local Items: { [string]: Item } = {}

return Items
