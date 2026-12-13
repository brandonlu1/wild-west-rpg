--!strict
--[[
	Looks: what a piece of gear looks like on the body (Shared.Avatar.Dress).
	An item names its look with `look` (Tables.Items); several items can share
	the meshes in different colours.

	  pieces   GearMesh piece name -> its colour. Boot pieces go on both legs.
	  hides    the avatar's own accessories (by AccessoryType) hidden while
	           this is worn, so they don't poke through: a hat hides hats and
	           hair, boots hide shoes

	Flat colours, no textures (house style). The gun belt and holsters are
	part of the sidearm, drawn by Movement.GunProp, not here.
]]

export type Look = {
	pieces: { [string]: Color3 },
	hides: { string },
}

local rgb = Color3.fromRGB

local BOOT_HIDES = { "LeftShoe", "RightShoe" }

local Looks: { [string]: Look } = {
	DrifterHat = {
		pieces = { Hat = rgb(176, 138, 92), HatBand = rgb(70, 44, 30) },
		hides = { "Hat", "Hair" },
	},
	BlackStetson = {
		pieces = { Hat = rgb(40, 37, 42), HatBand = rgb(150, 44, 38) },
		hides = { "Hat", "Hair" },
	},
	SilverbellyHat = { -- sold for Eagles (Tables.EagleShop)
		pieces = { Hat = rgb(196, 186, 164), HatBand = rgb(58, 44, 34) },
		hides = { "Hat", "Hair" },
	},
	FrontierHat = { -- the Starter Pack's (Tables.StarterPack)
		pieces = { Hat = rgb(94, 62, 42), HatBand = rgb(44, 116, 110) },
		hides = { "Hat", "Hair" },
	},
	FrontierBoots = {
		pieces = {
			BootVamp = rgb(112, 44, 34),
			BootSole = rgb(30, 22, 17),
			BootShaft = rgb(112, 44, 34),
			BootTrim = rgb(44, 116, 110),
			Spur = rgb(196, 156, 72),
		},
		hides = BOOT_HIDES,
	},
	RidingBoots = {
		pieces = {
			BootVamp = rgb(66, 40, 26), -- darker brown 2026-12-02 (was 110, 64, 38)
			BootSole = rgb(30, 22, 17),
			BootShaft = rgb(66, 40, 26),
			BootTrim = rgb(42, 27, 19),
			Spur = rgb(176, 180, 188),
		},
		hides = BOOT_HIDES,
	},
}

return Looks
