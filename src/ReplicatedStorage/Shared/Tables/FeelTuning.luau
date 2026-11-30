--!strict
--[[
	FeelTuning: every number that shapes how a hit feels, in one place, so it
	can be changed in playtests without touching code. From the design doc
	"Game feel: putting it all together" (user, 2026-11-30); section numbers
	below are that doc's.

	Times written as frames are frames at 60 a second. Code turns them into
	seconds (frames / 60), so the feel is the same at 30, 60 or 120 fps.

	`style` picks what a hit looks like:
	  "feel"    the design doc: hitstop, trauma shake, recoil, flash, ghost health
	            bar, rolling numbers, shaped hit markers, impact frames, sound
	            (the client's Feel controller)
	  "backup"  the first version, kept as it was (the client's EffectsHud):
	            a popping number, a white flash, a flinch and a small shove, a
	            bar with a white stretch, an X at the crosshair
	The server reads it too: in "feel" a hit's knockback comes from its weight
	here (a normal gunshot has none); in "backup" every hit shoves a little.

	Only pistol shots and the test targets exist so far. The rows for melee,
	finishers and explosions are here for when those do; nothing uses them yet.
]]

local FeelTuning = {}

FeelTuning.style = "feel" :: "feel" | "backup"

-- Layers, for A/B testing: turn one off to see what it adds (section 15.4).
FeelTuning.layers = {
	hitstop = true,
	shake = true,
	recoil = true,
	flash = true,
	impactFrame = true,
	numbers = true,
	healthBar = true,
	markers = true,
	sound = true,
}

-- Accessibility defaults (section 14). No settings screen yet: change them here.
FeelTuning.settings = {
	screenShake = 1, -- 0 to 1: scales all camera trauma, recoil and kicks
	flashReduction = false, -- hit flashes become a warm tint; impact frames become tint and speed lines
	reduceMotion = false, -- no speed lines, no slow motion
	damageNumbers = true,
}

export type Weight = {
	stopTarget: number, -- frames the target freezes
	stopAttacker: number, -- frames the attacker slows (melee; guns never freeze the shooter)
	shake: number, -- studs the frozen target's body shakes
	traumaAtk: number, -- camera trauma added for the one who landed it
	traumaTgt: number, -- and for the one who was hit
	flash: number, -- frames fully white
	fade: number, -- frames fading back
	number: number, -- damage number size
	knockback: number, -- studs
	hitstun: number, -- frames the target can't act (0: a flinch over whatever it was doing)
	knockdown: boolean?,
	impactFrame: string?, -- "onKnockout" or "ultimates"
}

-- Section 2: one row per hit weight.
FeelTuning.weights = {
	Gunshot = { stopTarget = 2, stopAttacker = 0, shake = 0.05, traumaAtk = 0.04, traumaTgt = 0.12, flash = 2, fade = 0, number = 1.0, knockback = 0, hitstun = 0 },
	HeavyShot = { stopTarget = 4, stopAttacker = 0, shake = 0.12, traumaAtk = 0.15, traumaTgt = 0.3, flash = 3, fade = 0, number = 1.3, knockback = 2, hitstun = 12 },
	Light = { stopTarget = 3, stopAttacker = 3, shake = 0.06, traumaAtk = 0.08, traumaTgt = 0.15, flash = 2, fade = 0, number = 1.0, knockback = 0.5, hitstun = 14 },
	Medium = { stopTarget = 5, stopAttacker = 5, shake = 0.10, traumaAtk = 0.15, traumaTgt = 0.25, flash = 2, fade = 4, number = 1.15, knockback = 1.5, hitstun = 18 },
	Heavy = { stopTarget = 8, stopAttacker = 8, shake = 0.15, traumaAtk = 0.3, traumaTgt = 0.4, flash = 3, fade = 6, number = 1.3, knockback = 4, hitstun = 24, knockdown = true },
	Finisher = { stopTarget = 12, stopAttacker = 12, shake = 0.20, traumaAtk = 0.45, traumaTgt = 0.55, flash = 3, fade = 8, number = 1.5, knockback = 8, hitstun = 0, knockdown = true, impactFrame = "onKnockout" },
	Explosion = { stopTarget = 6, stopAttacker = 0, shake = 0.15, traumaAtk = 0.8, traumaTgt = 0.8, flash = 3, fade = 0, number = 1.3, knockback = 6, hitstun = 0, knockdown = true, impactFrame = "ultimates" },
} :: { [string]: Weight }

-- Section 2: what stacks on top of a row.
FeelTuning.modifiers = {
	headshot = { stopTarget = 2, number = 1.4 }, -- two more frozen frames; a gold number at this size
	knockout = { atLeast = "Medium", stopTarget = 4 }, -- a knock-out is never lighter than this row, plus four frozen frames
	vehicle = { shake = 0.5 }, -- hitting a horse or vehicle: half the shake, no hitstun
	boss = { knockback = 0.5 }, -- hitting a boss: half the knockback
}
-- Ranks whose knock-out earns an impact frame (section 8.2). Never plain mobs.
FeelTuning.impactFrameRanks = { player = true, elite = true, boss = true }

FeelTuning.attackerSpeedDuringStop = 0.1 -- section 3.1: a melee attacker keeps moving this much
FeelTuning.flinchStartsAt = 2 -- frames into the flinch clip it starts when the freeze ends (section 3.2)
FeelTuning.hitstopBeyond = 60 -- studs: fights further off skip hitstop (section 3.3)
-- Studs of knockback into a shove's speed. A Humanoid brakes a shove quickly;
-- this is a first guess to tune until the slide matches the studs in the table.
FeelTuning.knockbackSpeedPerStud = 8

-- Section 7.1: the camera shake.
FeelTuning.camera = {
	maxOffset = 0.4, -- studs
	maxRoll = 1.5, -- degrees
	frequency = 18, -- noise cycles a second
	decay = 1.6, -- trauma lost a second (a full shake drains in about 0.6 s)
	kickSeconds = 10 / 60, -- a directional kick springs back over this long (section 7.2)
}

-- Section 5.2: recoil by gun class. The camera always comes back to where you
-- aimed: it is feel, never a penalty.
FeelTuning.recoil = {
	Pistol = { pitch = 1.2, yaw = 0.3, recover = 8, trauma = 0 },
	Rifle = { pitch = 1.8, yaw = 0.4, recover = 10, trauma = 0 },
	Shotgun = { pitch = 3.5, yaw = 0.8, recover = 14, trauma = 0.08 },
	Legendary = { pitch = 1.44, yaw = 0.36, recover = 8, trauma = 0 },
}

-- Section 5.3: the mark on the crosshair. Shape and size differ, not only colour.
FeelTuning.markers = {
	body = { size = 24, frames = 4, color = Color3.fromRGB(255, 255, 255) },
	headshot = { size = 30, frames = 6, color = Color3.fromRGB(255, 226, 122), ticks = true },
	knockout = { size = 36, frames = 18, color = Color3.fromRGB(255, 255, 255), expands = true },
}

-- Section 10: health bars.
FeelTuning.healthBar = {
	ghostHold = 30, -- frames the ghost waits after the last hit
	ghostDrain = 20, -- frames it then takes to reach the front bar
	shakePx = 3,
	shakeFrames = 8,
	bigHitPx = 6,
	bigHitShare = 0.15, -- a hit this big (share of max health) shakes harder and flashes the bar
	bigHitFlash = 2, -- frames
	healFill = 24,
	linger = 4, -- seconds an overhead bar stays after the last hit
	above = 3, -- studs over the head
	lowShare = 0.25, -- below this an enemy's bar flashes once
	back = Color3.fromRGB(42, 33, 27), -- #2A211B at 70%
	backTransparency = 0.3,
	ghost = Color3.fromRGB(255, 255, 255),
	enemy = Color3.fromRGB(217, 72, 59), -- ember red #D9483B
}

-- Section 11: damage numbers.
FeelTuning.numbers = {
	mergeWindow = 0.3, -- seconds: hits on one target this close together add into one number
	popScale = 1.4,
	popFrames = 6,
	rollPop = 1.25, -- how far a rolling total pops each time it grows
	life = 0.8,
	fadeLast = 0.3,
	rise = 1.5, -- studs
	sideways = 0.5, -- studs, either way
	maxOnScreen = 8,
	size = 24,
	outline = Color3.fromRGB(42, 33, 27),
	colors = {
		normal = Color3.fromRGB(255, 255, 255),
		crit = Color3.fromRGB(255, 226, 122), -- #FFE27A
		burning = Color3.fromRGB(255, 122, 46),
		poison = Color3.fromRGB(125, 190, 62),
		starsteel = Color3.fromRGB(127, 227, 255),
		healing = Color3.fromRGB(200, 236, 122),
	},
}

-- Section 8: impact frames.
FeelTuning.impactFrame = {
	minGap = 1.5, -- seconds between two on one device (keeps under three flashes a second)
	tint = Color3.fromRGB(255, 214, 150), -- warm
	linesFade = 4, -- frames
}

FeelTuning.input = { buffer = 0.12 } -- section 9 (nothing reads this yet: no move queue exists)

-- Section 12: sound. PLACEHOLDERS: these are sounds that ship inside Roblox,
-- picked by name and length, not by ear, so there is something to react to.
-- Replace each with a real sound; a missing or nil entry is simply silent.
-- Every play varies its pitch by `pitchVary` either way.
FeelTuning.sound = {
	pitchVary = 0.05,
	comboStep = 1.0595, -- one semitone up for each hit of a rolling combo
	comboMax = 4,
	sounds = {
		hitTick = { id = "rbxasset://sounds/clickfast.wav", volume = 0.5, group = "UI" }, -- body hit: a soft tick
		headshot = { id = "rbxasset://sounds/metal.ogg", volume = 0.6, pitch = 1.5, group = "UI" }, -- a bright metallic tink
		knockoutPing = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.55, pitch = 1.2, group = "UI" }, -- the "ka-ching"...
		knockoutThump = { id = "rbxasset://sounds/bass.wav", volume = 0.5, pitch = 0.8, group = "UI" }, -- ...with a low thump
		impactBody = { id = "rbxasset://sounds/hit.wav", volume = 0.3, group = "Impacts" }, -- the thud at the target
		-- gunshot: none yet. It needs mechanics, punch, low end and a tail (section 12.1).
	},
}

return FeelTuning
