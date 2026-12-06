--!strict
--[[
	NpcArt: the townsfolk's 3D pieces (hats, hair, gear, tools), a Model asset
	(owner account) that ArtService loads on the server into
	ReplicatedStorage.Art.npcs, a Folder of MeshParts, like GearArt.

	npcs   every piece in Tables.NpcMesh, named as its `mesh`
	       (tools/npcs/export.py -> art/npcs/Npcs.glb; Avatar.NpcBody wears them)
	New shapes = export and upload again, then change the id here.
]]

local NpcArt = {
	npcs = 136700335731859, -- v1
}

return NpcArt
