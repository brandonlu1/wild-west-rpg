--!strict
--[[
	MonsterArt: monster meshes, Model assets (owner account) that ArtService
	loads on the server into ReplicatedStorage.Art.<key>, a Folder of
	MeshParts, the same as VfxArt.MODELS.

	scorpion  every shell piece of the scorpions (2026-12-01), made by
	          tools/monsters/scorpion.py; each piece's size and place is
	          Shared.Tables.ScorpionMesh. New shapes = upload the glb again.
]]

local MonsterArt = {
	scorpion = 128393861601946, -- v3: chitin textures, spines, back thorns, bigger eyes (v1 110238006065034 smooth; v2 90862462390672 small eyes)
}

return MonsterArt
