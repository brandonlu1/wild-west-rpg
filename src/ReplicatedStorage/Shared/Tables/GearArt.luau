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
	gear = 114392101257288, -- v3: matte (Overlay), thigh holsters (v2 88459146696601 imported as AlphaMode Transparency: invisible; v1 72903704277760)
}

return GearArt
