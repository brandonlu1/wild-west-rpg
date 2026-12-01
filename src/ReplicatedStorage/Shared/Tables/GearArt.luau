--!strict
--[[
	GearArt: the worn gear meshes, a Model asset (owner account) that
	ArtService loads on the server into ReplicatedStorage.Art.gear, a Folder
	of MeshParts, like MountArt.

	gear   hat, hat band, boot vamp / sole / shaft / trim, spur, gun belt,
	       cartridges, buckle, the two thigh holsters
	       (tools/gear/gear.py; Shared.Tables.GearMesh)
	New shapes = export and upload again, then change the id here.
]]

local GearArt = {
	gear = 88459146696601, -- v2: matte, thigh holsters (v1 72903704277760)
}

return GearArt
