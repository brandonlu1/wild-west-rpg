--!strict
--[[
	MountArt: horse and caravan meshes, Model assets (owner account) that
	ArtService loads on the server into ReplicatedStorage.Art.<key>, a Folder
	of MeshParts, like MonsterArt.

	horse    the skinned horse: Body and Hair on one bone set, hooves, eyes
	saddle   riding tack: blanket, saddle, fenders and stirrups, bridle
	harness  draft tack: collar, hames, back pad, breeching, blinker bridle
	         (all four from tools/caravan/horse.py; Shared.Tables.HorseMesh)
	caravan  the covered wagon and the wagon end of the hitch: front gear and
	         tongue, doubletree, singletree, neck yoke, wheels
	         (tools/caravan/wagon.py; Shared.Tables.CaravanMesh)
	New shapes = export and upload again, then change the id here.
]]

local MountArt = {
	horse = 85617975179054, -- v2 (v1 103706108379458 had hoof pieces named like bones)
	saddle = 137066408739974, -- v2: stirrups raised for R15 legs (v1 135175516646309)
	harness = 101461763946319,
	caravan = 102431264094867,
}

return MountArt
