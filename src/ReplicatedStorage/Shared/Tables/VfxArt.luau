--!strict
--[[
	VfxArt: the drawn effect textures, as asset ids.

	Made 2026-11-30: the user asked for the effect pictures in one Higgsfield
	image (Z Image), to put into the game. The sheet is art/vfx/source_sheet.png;
	tools/vfx/cut_sheet.ps1 keys out its green background and cuts it into the
	PNGs beside it, which were uploaded as Image assets under the owner
	account (3976431761). To change one: edit or re-cut the PNG, upload it as a
	new Image asset and swap its id here.

	Square ones are for billboards and particles. The long ones (muzzleBlast,
	dustTrail, slashStreak) are for beams and are stored standing up: a Beam
	lays its texture transposed, the image's top at Attachment0 and its height
	running along the beam (checked in Studio 2026-11-30; the first, lying-down
	uploads showed as a little tent). ASPECT is each one's length along the
	beam over its width across it.
]]

local VfxArt = {
	muzzleStar = "rbxassetid://86586136597282", -- four-point star, white-hot core
	muzzleBlast = "rbxassetid://92743485500750", -- flame cone, barrel end at the top
	impactBurst = "rbxassetid://119721880323166", -- yellow starburst
	shockRing = "rbxassetid://129150158871149", -- broken white ring
	smokePuff = "rbxassetid://130277841866301", -- cream cloud, grey cel shadow (tint it for dust)
	dustTrail = "rbxassetid://81065038670149", -- dust cloud at the top, its tail below (not used yet)
	slashStreak = "rbxassetid://104768307102288", -- thin curved swoosh, start at the top (not used yet)
}

-- Effect meshes: Model assets (owner account) that ArtService loads on the
-- server into ReplicatedStorage.Art.<key>, a Folder of MeshParts.
VfxArt.MODELS = {
	-- The Dust Devil dome's 34 circular wind whirls (2026-12-01), made by
	-- tools/vfx/dust_devil_dome.py; where each sits and how it moves is
	-- Shared.Tables.DustDevilDome. New shapes = upload the glb again.
	-- (97027949361423 is the first, slanted-strand version, no longer used.)
	dustDevilDome = 119920006575909,
}

VfxArt.ASPECT = {
	muzzleBlast = 614 / 247,
	dustTrail = 794 / 307,
	slashStreak = 605 / 74,
}

return VfxArt
