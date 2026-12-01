--!strict
--[[
	MonsterArt: monster meshes, Model assets (owner account) that ArtService
	loads on the server into ReplicatedStorage.Art.<key>, a Folder of
	MeshParts (plus the bone RootPart of a skinned body), the same as
	VfxArt.MODELS. Every monster has its own model (user, 2026-12-01: "a
	complete revamp of the models for each of these monsters").

	coyote      the coyote's body, tools/monsters/canine.py
	canine      the wolf's body, tools/monsters/canine.py
	direwolf    the Dire Wolf's body, tools/monsters/canine.py
	snake       the rattlesnake's body, tools/monsters/snake.py
	giantsnake  the Giant Rattlesnake's body, tools/monsters/snake.py
	scorpion    every shell piece of the scorpions (2026-12-01), made by
	            tools/monsters/scorpion.py; each piece's size and place is
	            Shared.Tables.ScorpionMesh. New shapes = upload the glb again.
	The skinned bodies carry their fur / skin as a SurfaceAppearance (Overlay:
	painted over the part colour, which the game sets per kind).
]]

local MonsterArt = {
	coyote = 118872572937522, -- lean, tall ears, black-tipped tail, furred, skinned (Shared.Tables.CanineMesh.coyote)
	canine = 81091569348028, -- the wolf: heavy, snarling, furred, skinned (Shared.Tables.CanineMesh.wolf)
	direwolf = 104602126425527, -- hunched desert monster wolf, furred, skinned (Shared.Tables.CanineMesh.dire)
	snake = 110112675776442, -- horned-brow monster rattlesnake, painted skin, skinned (Shared.Tables.SnakeMesh.snake)
	giantsnake = 73706205975680, -- armoured, horn crown, frill, chevron skin, skinned (Shared.Tables.SnakeMesh.giant)
	scorpion = 105774769631529, -- v4: bulky monster, no textures (v1 110238006065034 anatomical; v2/v3 90862462390672, 128393861601946 chitin textures)
}

return MonsterArt
