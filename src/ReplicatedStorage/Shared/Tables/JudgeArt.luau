--!strict
--[[
	JudgeArt: the Judge's uploaded pictures, clips and sounds (Server Npc/Judge,
	Client JudgeRenderer). His meshes are MonsterArt.judge (tools/monsters/
	judge.py); each piece's place on the R6 body is Shared.Tables.JudgeMesh.

	faces   the user's three faces (calm, grin, hurt) as image ids: the head
	        MeshPart's TextureID is swapped to change his expression
	        (tools/monsters/judge_face.py). ears: the ears' picture
	clips   R6 Animation ids (tools/animations/judge_clips.py, uploaded
	        2026-12-02). 0 = none: that move plays without a clip. Walk
	        and Idle are Roblox's own R6 clips
	sounds  Creator Store audio (free), picked 2026-12-02
]]

local JudgeArt = {}

-- Image ids (the Decals' pictures). v6, 2026-12-03: the v5 line art over the
-- pictures' own shading turned faint light grey (judge_face.py SHADING
-- "faint", SHADE_STRENGTH 0.15; user: "what if we make the shading light gray
-- and pretty faint instead of gettign rid of it?"); decals 78734685304829,
-- 115162057022456, 134479343974154.
-- Earlier: v5 line art only, no shading at all (SHADING "lines"; images
-- 79511090650034, 76037715281371, 75644795208539; decals 91921905433784,
-- 110900947584734, 122011697894350), v4 every shadow fill turned into its
-- outline, at 0.9 size (images
-- 86978849508536, 115749438112622, 119124054254502; decals 83474601335619,
-- 122469307627187, 104046895861629), v3 grey shading at 0.8 size (images
-- 90182642975677, 123061286496219, 82573657044370), v2 grey only
-- (129559605266625, 85212015547970, 124894000988588), v1 full black
-- (87648827674409, 107377507479828, 132198079897295). Ears: decal 90170186639771.
JudgeArt.faces = {
	calm = 102292579264334,
	grin = 134481416605667,
	hurt = 80184514052649,
}
JudgeArt.ears = 86675477251162

JudgeArt.clips = {
	Idle = 108504632883806, -- his own: a slow heavy breath, head turning (loops; Roblox's R6 idle 180435571 before)
	Walk = 93331012654519, -- his own heavy stride, 4 studs a cycle at R6 size (loops; Roblox's R6 walk 180426354 before)
	Taunt = 98700452468443,
	RifleAim = 130673939231301, -- raises the rifle and holds it at the shoulder
	RifleKick = 93986858813385, -- the shot's kick
	Ledger = 119288145564082, -- the ledger open in the left hand, sketching with the right (loops)
	LedgerSnap = 86841158818930, -- claps it shut and thrusts it out
	GrabReach = 99632247087900, -- leans in, right arm back
	GrabFling = 95992034772724, -- lunges, catches, hurls across
	Heave = 103899478938710, -- bends and pulls the starsteel up over his head (holds)
	Hurl = 104749482712966, -- throws it
	Kneel = 91913804250987, -- down on one knee
	Fiddle = 75401164363639, -- plays the fiddle: the bow (Motor6D JudgeBow) strokes across the strings, down then up (loops; 84664825602980 before the real fiddle)
	FiddlePoint = 112139895625639, -- lowers the fiddle and points the bow (89282121196529 before)
	Jig = 117646678604396, -- the legs only: stamping kicks while he fiddles (loops)
	Point = 116729918818712, -- points out the accused
	Flip = 112944792783972, -- flips the coin and watches it
	Draw = 130078416799859, -- quick-draws and fans the hammer
	Stagger = 85571170401642, -- reels back
	Bow = 112385234322417, -- the bow at the end
	LeapCrouch = 128468275053788, -- sinks and coils before the leap (holds)
	LeapAir = 140001488374809, -- in the air, both fists overhead (holds)
	LeapLand = 87039519882652, -- the landing: the fists smash down, then he rises
	Roar = 72184474404196, -- the enrage: gathers in, then throws his arms and head back
	-- fight v3, uploaded 2026-12-03
	Run = 82795667484636, -- hunched hard over, long strides, fists pumping (loops; the chase, and roaming far)
	PistolAim = 84748179864340, -- the pistol from the hip, out level (holds; the upper body, over the walk)
	PistolKick = 100589901732815, -- a shot: the gun kicks up, the left hand chops across to fan the hammer
	Lasso = 97361845763781, -- the noose whirled up at his right (loops; the upper body)
	LassoThrow = 89068111834959, -- thrown with a lunge (holds)
	Yank = 87380355976154, -- the rope seized in both hands and hauled back (holds)
}

JudgeArt.sounds = {
	music = 113726403994642, -- "Fiddler's Frenzy - 60 - Underscore" (APM): the cut scene and the hall
	rifle = 130570662564570, -- a heavy rifle shot and its bolt
	glint = 9119669160, -- the lock: a short pop
	scribble = 94341868758440,
	snap = 9113819036, -- the ledger clapped shut
	blast = 86043814502994,
	rubble = 93220377112152, -- stone breaking: a rock bursting, the starsteel coming out of the sand
	slam = 94552730819110, -- the starsteel landing
	whoosh = 138269694368715,
	rush = 9113080102, -- a shade rushing past
	coin = 107780908057714,
	revolver = 88054212401153,
	laugh = 85117252069089, -- "super evil chuckle", played low: the taunt
}

return JudgeArt
