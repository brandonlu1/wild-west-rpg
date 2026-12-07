--!strict
--[[
	Storage: how much room a player has (the user's design, 2026-12-06).
	Play grows what you carry, Robux grows what you keep, so the two never
	need balancing against each other:

	  Bag    BAG_BASE slots plus the `space` of the bag worn in the Bag slot
	         (Tables.Items: crafted or bought with dollars). Clothes give none.
	  Vault  Robux only. The Vault Unlock game pass opens it with VAULT_BASE
	         slots; each Vault Expansion (a developer product, bought again
	         and again) adds VAULT_STEP, up to VAULT_STEPS_MOST times.
	         Vaulted items can't be sold, dropped, traded or used up.
	  Lock   free for everyone: a locked item can't be sold, dropped, traded
	         or used up by quests and crafting either.

	The game pass and product are created by the game's owner; their ids go
	here (0 until then). Prices come from Roblox, never from this table.
]]

return {
	BAG_BASE = 30,
	BAG_MOST = 200, -- a bound on the save's size, whatever bags come later

	VAULT_BASE = 20,
	VAULT_STEP = 10,
	VAULT_STEPS_MOST = 5,

	VAULT_PASS_ID = 0, -- the Vault Unlock game pass
	VAULT_EXPANSION_PRODUCT_ID = 0, -- the Vault Expansion developer product
}
