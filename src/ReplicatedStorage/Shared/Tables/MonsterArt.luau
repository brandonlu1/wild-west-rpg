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
	The canine bodies carry their fur as a SurfaceAppearance (Overlay: painted
	over the part colour, which the game sets per kind). The snakes (v4) have
	no texture: the skin, jaw and fangs carry mesh vertex colours (the game
	leaves those parts white); the other pieces take their role's colour.
]]

local MonsterArt = {
	coyote = 118872572937522, -- lean, tall ears, black-tipped tail, furred, skinned (Shared.Tables.CanineMesh.coyote)
	canine = 81091569348028, -- the wolf: heavy, snarling, furred, skinned (Shared.Tables.CanineMesh.wolf)
	direwolf = 104602126425527, -- hunched desert monster wolf, furred, skinned (Shared.Tables.CanineMesh.dire)
	snake = 117246304375871, -- v4, rebuilt from scratch: real scale geometry coloured per scale (mesh vertex colours), head after the user's three references, the jaw the lower half of the head (Shared.Tables.SnakeMesh.snake; v3.3 107725584962081, v3.2 73704462543275, v3.1 87220105576614, v2 110112675776442)
	giantsnake = 126458823160997, -- v4: the same, bigger and thicker, rust red, back spikes (Shared.Tables.SnakeMesh.giant; v3.3 82093885814500, v3.2 120943148395467, v3.1 139950869748831, v2 73706205975680)
	scorpion = 105774769631529, -- v4: bulky monster, no textures (v1 110238006065034 anatomical; v2/v3 90862462390672, 128393861601946 chitin textures)
}

return MonsterArt
