--!strict
--[[
	MonsterArt: monster meshes, Model assets (owner account) that ArtService
	loads on the server into ReplicatedStorage.Art.<key>, a Folder of
	MeshParts, the same as VfxArt.MODELS.

	canine    the skinned wolf body and its rigid pieces (2026-12-01), tools/monsters/canine.py
	snake     every piece of the rattlesnakes (2026-12-01), tools/monsters/snake.py
	scorpion  every shell piece of the scorpions (2026-12-01), made by
	          tools/monsters/scorpion.py; each piece's size and place is
	          Shared.Tables.ScorpionMesh. New shapes = upload the glb again.
]]

local MonsterArt = {
	canine = 117224602585061, -- coyotes and wolves: one skinned body + rigid jaw, fangs, eyes, spikes (tools/monsters/canine.py; Shared.Tables.CanineMesh)
	snake = 138612211740733, -- the rattlesnakes (tools/monsters/snake.py; Shared.Tables.SnakeMesh; v1 83851045027600 thinner)
	scorpion = 105774769631529, -- v4: bulky monster, no textures (v1 110238006065034 anatomical; v2/v3 90862462390672, 128393861601946 chitin textures)
}

return MonsterArt
