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
	Idle = 93602914577383, -- his own: a slow heavy breath, head turning, elbows a little bent (loops) [108504632883806 before the elbows and knees]
	Walk = 98189709751758, -- his own heavy stride, 4 studs a cycle at R6 size, the passing knee lifting (loops) [93331012654519 before the elbows and knees]
	Taunt = 134645499521874, -- [98700452468443 before the elbows and knees]
	RifleAim = 113985129400767, -- raises the rifle and holds it at the shoulder [130673939231301 before the elbows and knees]
	RifleKick = 93495147380172, -- the shot's kick [93986858813385 before the elbows and knees]
	Ledger = 90997460454234, -- the ledger open in the left hand, sketching with the right (loops) [119288145564082 before the elbows and knees]
	LedgerSnap = 74831788438812, -- claps it shut and thrusts it out [86841158818930 before the elbows and knees]
	GrabReach = 77256289136085, -- leans in, right arm back [99632247087900 before the elbows and knees]
	GrabFling = 71439347823990, -- lunges, catches, hurls across [95992034772724 before the elbows and knees]
	Heave = 96753715095855, -- bends and pulls the starsteel up over his head (holds) [103899478938710 before the elbows and knees]
	Hurl = 97305611094889, -- throws it [104749482712966 before the elbows and knees]
	Kneel = 133522332018704, -- down on one knee [91913804250987 before the elbows and knees]
	Fiddle = 121633628061222, -- (the bow's joint on the right forearm; 71461381863609 the first elbows upload) plays the fiddle: the bow (Motor6D JudgeBow) strokes across the strings, down then up (loops; 84664825602980 before the real fiddle) [75401164363639 before the elbows and knees]
	FiddlePoint = 111546966077190, -- (the bow's joint on the right forearm; 113135377600045 the first elbows upload) lowers the fiddle and points the bow (89282121196529 before) [112139895625639 before the elbows and knees]
	Jig = 132153476867784, -- the legs only: stamping kicks while he fiddles (loops) [117646678604396 before the elbows and knees]
	Point = 87308172732670, -- points out the accused [116729918818712 before the elbows and knees]
	Flip = 121213591413116, -- flips the coin and watches it [112944792783972 before the elbows and knees]
	Draw = 102692068943182, -- quick-draws and fans the hammer [130078416799859 before the elbows and knees]
	Stagger = 140558548642748, -- reels back [85571170401642 before the elbows and knees]
	Bow = 133161142139181, -- the bow at the end [112385234322417 before the elbows and knees]
	LeapCrouch = 81529273737819, -- v2: sinks slowly into a deep coil, knees folded, fists drawn back (holds) [128468275053788 before the elbows and knees]
	LeapAir = 130284694348432, -- v2: springs straight, tucks the knees with both fists overhead, cocks them back behind his head (holds) [140001488374809 before the elbows and knees]
	LeapLand = 136048100463305, -- v2: both fists hammered into the ground from a wide deep squat, held, then he rises [87039519882652 before the elbows and knees]
	Roar = 82711234078772, -- the enrage: gathers in, then throws his arms and head back [72184474404196 before the elbows and knees]
	-- fight v3, uploaded 2026-12-03
	Run = 134099996299684, -- v2: a bounding stomp, leaning in, knees driven high, bent arms pumping; Judge.RUN_STRIDE (loops; the chase, and roaming far) [82795667484636 before the elbows and knees]
	PistolAim = 117795127878199, -- the pistol from the hip, out level (holds; the upper body, over the walk) [84748179864340 before the elbows and knees]
	PistolKick = 80194643208815, -- a shot: the gun kicks up, the left hand chops across to fan the hammer [100589901732815 before the elbows and knees]
	Lasso = 71493441102602, -- the noose whirled up at his right (loops; the upper body) [97361845763781 before the elbows and knees]
	LassoThrow = 137837941019369, -- thrown with a lunge (holds) [89068111834959 before the elbows and knees]
	Yank = 92167837392404, -- the rope seized in both hands and hauled back (holds) [87380355976154 before the elbows and knees]
	-- the elbows and knees pass, uploaded 2026-12-03 (every clip above re-uploaded with them)
	Stomp = 118987879742976, -- the knee hauled up high, fists up, the foot slammed down at STOMP.windup, held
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
