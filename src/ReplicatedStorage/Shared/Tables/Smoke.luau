--!strict
--[[
	Smoke: every smoke and dust puff in the game, as named presets that
	Client SmokeController.SmokeFx draws with one soft flipbook (VfxArt.SMOKE).

	User, 2026-12-06: the old smoke and dust were "SUPER cartoony" (flat
	three-tone cel puffs, outlined sand discs, solid balls, a drawn puff with
	an ink outline). On the comparison page
	(https://claude.ai/artifact/Fzi6GNx1ZqMf7Qi5GPaW76) they picked the wisp
	look: "lets do wisp for now".

	THE SMOKE RULES (The Strongest Battlegrounds, Red Dead Redemption 2 and
	Roblox VFX tutorials, stepped frame by frame, 2026-12-06):
	  1. No edges and no solid balls: the flipbook's alpha is soft all round.
	  2. Half see-through: a puff fades in over its first tenth, holds at
	     `opacity`, then fades out from `fadeFrom` of its life while its
	     edges break up.
	  3. Burst fast, then crawl: three quarters of its growth comes in the
	     first fifth of its life.
	  4. Lifetimes: footsteps about 0.6 s, gunsmoke 1 to 1.5 s plus one faint
	     haze, impacts 1 to 2 s, big boss clouds longer.
	  5. Colours are set for this place's light (Lighting.Brightness 3, Bloom
	     threshold 1.05): lit pale particles blow out to glowing white
	     (measured in Studio, 2026-12-06), so gunsmoke is a mid grey and dust
	     a dusty brown-grey (SmokeFx.dust turns a sand tone into it); dark
	     smoke is never pure black.
	  6. Ground dust stays low and goes outward (SwingWind rule 7).
	  7. Lit by the world (LightInfluence 0.9), never glowing.

	A preset (studs, seconds, studs a second):
	  pattern   "cone": out along the caller's direction, within `spread` degrees
	            "ring": out across the ground all round, tilted up to `spread` degrees
	            "spray": up and out, within `spread` degrees of straight up
	  colour, count
	  size      { at birth, full grown }
	  life      { shortest, longest }
	  speed     { slowest, fastest }
	  drag      as ParticleEmitter.Drag
	  rise      acceleration up (negative pulls down)
	  opacity, fadeFrom   (rule 2)
	  lift      studs above the given point the puffs start, optional
	  haze      one faint big puff left behind (gunsmoke), optional:
	            { size, life, speed, opacity }
]]

export type Haze = { size: { number }, life: number, speed: number, opacity: number }

export type Preset = {
	pattern: string,
	colour: Color3,
	count: number,
	size: { number },
	life: { number },
	speed: { number },
	spread: number,
	drag: number,
	rise: number,
	opacity: number,
	fadeFrom: number,
	lift: number?,
	haze: Haze?,
}

local Smoke = {}

-- Picked in Studio against the desert in this place's light (rule 5).
Smoke.GUNSMOKE = Color3.fromRGB(170, 167, 162)
Smoke.DUST = Color3.fromRGB(160, 146, 120)
Smoke.DARK = Color3.fromRGB(70, 66, 72)
Smoke.CANNON = Color3.fromRGB(120, 117, 112)

-- SmokeFx.dust: the share of a caller's sand tone kept in the dust colour,
-- and the tones left alone (dark smoke, coloured smoke like embers).
Smoke.TONE_KEPT = 0.25
Smoke.DARK_TONE = 0.35 -- brightness below which a tone is dark smoke
Smoke.VIVID_TONE = 0.6 -- saturation above which a tone is coloured smoke

Smoke.PRESETS = {
	-- Gunsmoke streams along the shot and is gone in about 1.3 s (Red Dead).
	pistol = {
		pattern = "cone",
		colour = Smoke.GUNSMOKE,
		count = 3,
		size = { 0.6, 2.4 },
		life = { 1.1, 1.5 },
		speed = { 5, 7 },
		spread = 12,
		drag = 2.6,
		rise = 0.5,
		opacity = 0.7,
		fadeFrom = 0.45,
		haze = { size = { 2, 4 }, life = 1.7, speed = 1.5, opacity = 0.25 },
	},
	rifle = {
		pattern = "cone",
		colour = Smoke.GUNSMOKE,
		count = 4,
		size = { 1, 4 },
		life = { 1.4, 1.9 },
		speed = { 7, 11 },
		spread = 10,
		drag = 2.2,
		rise = 0.6,
		opacity = 0.75,
		fadeFrom = 0.45,
		haze = { size = { 3, 6 }, life = 1.9, speed = 2, opacity = 0.3 },
	},
	cannon = {
		pattern = "cone",
		colour = Smoke.CANNON,
		count = 6,
		size = { 2, 7 },
		life = { 1.6, 2.4 },
		speed = { 8, 14 },
		spread = 14,
		drag = 2,
		rise = 0.8,
		opacity = 0.8,
		fadeFrom = 0.5,
		haze = { size = { 5, 10 }, life = 2.6, speed = 2, opacity = 0.3 },
	},
	-- A bullet kicking up the ground.
	hit = {
		pattern = "spray",
		colour = Smoke.DUST,
		count = 4,
		size = { 0.4, 1.8 },
		life = { 0.6, 0.9 },
		speed = { 2, 5 },
		spread = 35,
		drag = 3,
		rise = -2,
		opacity = 0.75,
		fadeFrom = 0.4,
	},
	-- Something killed: a bigger cloud bursting out of where it stood.
	kill = {
		pattern = "spray",
		colour = Smoke.DUST,
		count = 8,
		size = { 1.5, 5 },
		life = { 0.8, 1.2 },
		speed = { 3, 7 },
		spread = 60,
		drag = 3,
		rise = -1,
		opacity = 0.7,
		fadeFrom = 0.4,
	},
	-- A heavy landing, slam or impact: dust rolling out low all round (rule 6).
	ground = {
		pattern = "ring",
		colour = Smoke.DUST,
		count = 10,
		size = { 1.2, 4.5 },
		life = { 1.2, 1.8 },
		speed = { 6, 10 },
		spread = 8,
		drag = 2.6,
		rise = 0.3,
		opacity = 0.8,
		fadeFrom = 0.45,
		lift = 0.8,
	},
	-- A little kick of dust: a footfall, digging, a skid, a stinger tugged out.
	puff = {
		pattern = "spray",
		colour = Smoke.DUST,
		count = 2,
		size = { 0.8, 2.6 },
		life = { 0.55, 0.7 },
		speed = { 1.5, 3 },
		spread = 50,
		drag = 3,
		rise = 0,
		opacity = 0.8,
		fadeFrom = 0.4,
		lift = 0.3,
	},
	-- Rising from a moving body (the Armadillo's rising dust, a dazed pop).
	rising = {
		pattern = "spray",
		colour = Smoke.DUST,
		count = 6,
		size = { 1, 3 },
		life = { 0.8, 1.1 },
		speed = { 2, 4 },
		spread = 40,
		drag = 2.5,
		rise = 1,
		opacity = 0.75,
		fadeFrom = 0.4,
		lift = 0.5,
	},
} :: { [string]: Preset }

-- LegendFx.puff's big cloud (the Judge fight), measured against the size
-- the caller asks for: puffs `size` x share across, one per `studsPerPuff`
-- of it (between `fewest` and `most`), scattered within `offset` x size,
-- moving `speed` x size a second, living `longer` x the asked life.
Smoke.CLOUD = {
	studsPerPuff = 5,
	fewest = 3,
	most = 6,
	size = { 0.35, 0.7 },
	offset = 0.2,
	speed = { 0.05, 0.12 },
	longer = 1.3,
	shortest = 0.6,
	drag = 2,
	rise = 0.3,
	opacity = 0.8,
	fadeFrom = 0.45,
}

return Smoke
