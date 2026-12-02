--!strict
--[[
	GearArt: the worn gear meshes, a Model asset (owner account) that
	ArtService loads on the server into ReplicatedStorage.Art.gear, a Folder
	of MeshParts, like MountArt.

	gear   hat, hat band, boot vamp / sole / shaft / trim, spur, gun belt,
	       buckle, the two thigh holsters
	       (tools/gear/gear.py; Shared.Tables.GearMesh)
	New shapes = export and upload again, then change the id here.
]]

local GearArt = {
	gear = 112401527733672, -- v4: no cartridges on the belt's back (v3 114392101257288 matte, thigh holsters; v2 88459146696601 imported as AlphaMode Transparency: invisible; v1 72903704277760)
}

return GearArt
