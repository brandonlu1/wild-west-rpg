--!strict
--[[
	MountArt: horse and caravan meshes, Model assets (owner account) that
	ArtService loads on the server into ReplicatedStorage.Art.<key>, a Folder
	of MeshParts, like MonsterArt.

	horse    the skinned horse: Body and Hair on one bone set, and the eyes
	         (v4: one smooth stylized body with the hooves in the legs; its
	         shading is vertex colour that multiplies the coat colour)
	saddle   riding tack: blanket, saddle, fenders and stirrups, bridle
	harness  draft tack: collar, hames, back pad, breeching, blinker bridle
	         (all four from tools/caravan/horse.py; Shared.Tables.HorseMesh)
	caravan  the covered wagon and the wagon end of the hitch: front gear and
	         tongue, doubletree, singletree, neck yoke, wheels
	         (tools/caravan/wagon.py; Shared.Tables.CaravanMesh)
	New shapes = export and upload again, then change the id here.
]]

local MountArt = {
	horse = 74992897497104, -- v4.2: stylized, 1.3x bigger (v2 85617975179054, v1 103706108379458)
	saddle = 71039206252115, -- v4.2, fitted to the v4 horse (v2 137066408739974: stirrups raised for R15 legs; v1 135175516646309)
	harness = 76447785267202, -- v4.2, fitted to the v4 horse (v2 101461763946319)
	caravan = 102431264094867,
}

return MountArt
