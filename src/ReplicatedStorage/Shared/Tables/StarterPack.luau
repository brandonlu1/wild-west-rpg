--!strict
--[[
	StarterPack: what the Starter Pack pass gives, once ever (design p6: "a
	frontier outfit, a horse coat, 300 Eagles and $2,000 to start"). Given by
	Services/Economy/StarterPack.

	`outfit` are Cosmetics in Tables.Items; the horse arrives in the stable
	wearing `horseCoat` (Shared.Mounts.Horse.COATS). Saves record what was
	given by these keys, so never rename one.
]]

return {
	eagles = 300,
	dollars = 2000,
	outfit = { "FrontierHat", "FrontierBoots" },
	horseCoat = "Roan",
}
