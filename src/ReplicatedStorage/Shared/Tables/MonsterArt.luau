--!strict
--[[
	MonsterArt: monster meshes, Model assets (owner account) that ArtService
	loads on the server into ReplicatedStorage.Art.<key>, a Folder of
	MeshParts (plus the bone RootPart of a skinned body), the same as
	VfxArt.MODELS.

	canine    the furred wolf body (coyotes, wolves), tools/monsters/canine.py
	direwolf  the Dire Wolf's body, tools/monsters/canine.py
	snake     the rattlesnake's skinned body and pieces, tools/monsters/snake.py
	scorpion  every shell piece of the scorpions (2026-12-01), made by
	          tools/monsters/scorpion.py; each piece's size and place is
	          Shared.Tables.ScorpionMesh. New shapes = upload the glb again.
	The skinned bodies carry their fur / skin as a SurfaceAppearance (Overlay:
	painted over the part colour, which the game sets per kind).
]]

local MonsterArt = {
	canine = 137533883829538, -- furred, skinned (Shared.Tables.CanineMesh.wolf; v1 117224602585061 smooth, 74134315001830 tube pieces)
	direwolf = 124717459517968, -- hunched desert monster wolf, furred, skinned (Shared.Tables.CanineMesh.dire)
	snake = 127566926216656, -- one skinned body, painted skin (Shared.Tables.SnakeMesh; v1/v2 83851045027600, 138612211740733 segment pieces)
	scorpion = 105774769631529, -- v4: bulky monster, no textures (v1 110238006065034 anatomical; v2/v3 90862462390672, 128393861601946 chitin textures)
}

return MonsterArt
