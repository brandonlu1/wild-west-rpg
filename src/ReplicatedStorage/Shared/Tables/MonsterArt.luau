--!strict
--[[
	MonsterArt: monster meshes, Model assets (owner account) that ArtService
	loads on the server into ReplicatedStorage.Art.<key>, a Folder of
	MeshParts (plus the bone RootPart of a skinned body), the same as
	VfxArt.MODELS. Every monster has its own model (user, 2026-12-01: "a
	complete revamp of the models for each of these monsters").

	coyote      the coyote's body, tools/monsters/canine.py
	canine      the wolf's body, tools/monsters/wolf.py (v4)
	direwolf    the Dire Wolf's body, tools/monsters/wolf.py (v4)
	snake       the rattlesnake's body, tools/monsters/snake.py
	giantsnake  the Giant Rattlesnake's body, tools/monsters/snake.py
	snakeboss   Old Rattlebarrel, the snake boss: one skinned body (Seg1..Seg64,
	            Head, Jaw bones) plus its hat, eyes, fangs, gun, barrels and
	            tongue, tools/monsters/snakeboss.py; sizes and places are
	            Shared.Tables.SnakeBossMesh. Vertex colours, no texture.
	armadillo   Ironsides, the armadillo boss: one skinned body (Hips, Spine,
	            Chest, Neck, Head, Jaw, arm, leg and Tail1..5 bones, a baked
	            colour map) plus the pieces that ride its bones (ShellRear,
	            ShellMid, ShellFront and Crystal1..9 up the spine, JawPlate,
	            hat, cannon, boots ...) and the curled Ball with
	            its BallCrystal1..9, tools/monsters/armadillo.py "export";
	            sizes and places are Shared.Tables.ArmadilloMesh.
	judge       the Judge's clothes, head (with the faces' UVs), ears and
	            feet, tools/monsters/judge.py "export"; each piece's R6 body
	            part and place is Shared.Tables.JudgeMesh. No materials: the
	            game colours them and sets the face picture (JudgeArt).
	scorpion    every shell piece of the scorpions (2026-12-01), made by
	            tools/monsters/scorpion.py; each piece's size and place is
	            Shared.Tables.ScorpionMesh. New shapes = upload the glb again.
	tarantula   the Desert Tarantula's pieces and its burrow (mound, silk,
	            hole), tools/monsters/tarantula.py "export"; sizes and places
	            are Shared.Tables.TarantulaMesh. Vertex colours, no texture.
	The coyote carries its fur as a SurfaceAppearance (Overlay: painted over the
	part colour, which the game sets per kind). The wolves (v4) carry a colour
	map (the MeshPart's TextureID) on Body and Jaw; the game leaves those white. The snakes (v4) have
	no texture: the skin, jaw and fangs carry mesh vertex colours (the game
	leaves those parts white); the other pieces take their role's colour.
]]

local MonsterArt = {
	coyote = 118872572937522, -- lean, tall ears, black-tipped tail, furred, skinned (Shared.Tables.CanineMesh.coyote)
	canine = 135166364123553, -- the wolf, v4.1 (2026-12-01): legs skinned to bend at their joints (loftkit chains; user: "give them joints ... make them move at their joints"); v4 107442883648454: stylized and angry, a tawny desert wolf, one smooth body with fur spikes, a 1024 colour map (Shared.Tables.CanineMesh.wolf; v1 81091569348028)
	direwolf = 126551910505907, -- the Dire Wolf, v4.1 (2026-12-01): legs bend at their joints; v4 125730232001626: stylized and angry, dark brown with rust spike tips, a hump, long fangs and claws (Shared.Tables.CanineMesh.dire; v1 104602126425527)
	snake = 90898911521788, -- v4.3 (2026-12-03): the mouth's lining cut out into its own Palate and Mouth pieces, so the game draws the inside of the mouth matte and the skin shiny (user: "make the snakes shiny except the inside of the mouthes"); same shape. v4.2 122027888954726: head another 10% smaller (snake.py head 0.765; user: "make the head smaller again please. by 10%"). v4.1 110416903234067: head 15% smaller (head 0.85). v4 117246304375871: rebuilt from scratch: real scale geometry coloured per scale (mesh vertex colours), head after the user's three references, the jaw the lower half of the head (Shared.Tables.SnakeMesh.snake; v3.3 107725584962081, v3.2 73704462543275, v3.1 87220105576614, v2 110112675776442)
	giantsnake = 93757117236385, -- v4.3 (2026-12-03): the mouth's lining cut out into Palate and Mouth pieces (matte inside, shiny skin); same shape. v4.2 93407266729122: head another 10% smaller (head 0.9). v4.1 73219610532202: head 13% smaller (head 1.0, was 1.15). v4 126458823160997: the same, bigger and thicker, rust red, back spikes (Shared.Tables.SnakeMesh.giant; v3.3 82093885814500, v3.2 120943148395467, v3.1 139950869748831, v2 73706205975680)
	armadillo = 87285596403610, -- v3 (2026-12-05): v2 without the cigar (user: it breaks Roblox's rules). v2 133534782698239: the spine in three (Hips, Spine, Chest) with the shell split to ride it, and an opening Jaw (user: "bendable spine", "opening jaw"); 23 bones, 88k triangles standing. v1 109069700898948: one rigid Torso, 20 bones; art/monsters/Armadillo.glb
	snakeboss = 132041302239931, -- v4 (2026-12-02): 64 segments, bends rounded to 30 degrees a joint, the bullet belts all the way round the belly (user: "use the real model now")
	judge = 70868392086100, -- v11 (2026-12-03): the duster's tails hang from his waist on their own joints (per side a flap, a back panel and its lower tail), swung back by JudgeRenderer/Coat into the wind he makes, no longer on his legs (140456664750524 had them on the thighs). v10: arms and legs split at the elbows and knees (sleeve, elbow hinge, forearm with the cuff and a fist; thigh, knee hinge, shin with the patch and the foot), the lower halves on JudgeMesh.joints parts so the clips bend them; the fiddle and the bow on the forearms (76405947495169 had them on the upper arms). v9 125245627786601: the v8 head with rounder edges (every crease softened, the face plate corners pulled in). v8 100542288329831: the head simpler, a straight-sided block (no hollow cheeks, no cheekbones, the jaw no wider than the head) with the jutting square chin and its L profile kept, no cleft. v7 121904609650341: a new kind of head, box-modelled and smoothed with creases: a flat face plate, hollow cheeks, a square jaw (its widest part) with crisp corners and an L-shaped profile, a broad square chin with a cleft, a high forehead, a broad flat-topped skull; the hat 8% wider and higher. v6 106984564675938: the ring head, a curved trapezoid (the face leans forward to a deep, wide jaw, no chin knob), the fiddle and bow (props), the bare-chested hall look (outfit 2); no materials (Shared.Tables.JudgeMesh places them on his R6 body; faces are JudgeArt). v5 106408026535949 had the upright face and a small chin that read as pointed; v4 112809228304414 the round head
	scorpion = 105774769631529, -- v4: bulky monster, no textures (v1 110238006065034 anatomical; v2/v3 90862462390672, 128393861601946 chitin textures)
	tarantula = 108196968667527, -- v1 (2026-12-03): simple domed head, fur as a few big locks, 13,392 triangles drawn per tarantula (user: "less usage in memory and better client fps"); art/monsters/Tarantula.glb
}

return MonsterArt
