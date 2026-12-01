--!strict
--[[
	GearArt: the worn gear meshes, a Model asset (owner account) that
	ArtService loads on the server into ReplicatedStorage.Art.gear, a Folder
	of MeshParts, like MountArt.

	gear   hat, hat band, boot vamp / sole / shaft / trim, spur, gun belt,
	       cartridges, buckle, holster pouch and plate
	       (tools/gear/gear.py; Shared.Tables.GearMesh)
	New shapes = export and upload again, then change the id here.
]]

local GearArt = {
	gear = 72903704277760,
}

return GearArt
