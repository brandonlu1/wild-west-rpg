--!strict
--[[
	LookTuning: the game's light and colour grade. The client's Look
	controller applies it.

	The user (2026-12-02), first: "a more prominent filter, one that makes it
	look like an action anime RPG game with more contrast". Then, after four
	fixed time-of-day looks: "its always a single color and it looks like
	sunset ... i want a general light filter, and i will be switching between
	a subtle day night cycle". So it is two parts:

	  filter  always on, the same at every hour, and neutral (no colour tint,
	          so whites stay white and colours stay apart): contrast and a
	          little saturation, crisp shadow edges, glow on Neon, clouds, a
	          light vignette
	  times   the light at each hour of the day and night cycle
	          (Shared.Util.DayClock): sun colour, shadow fill, sky haze. Each
	          keyframe blends smoothly into the next. Day is neutral white
	          light; dawn and dusk lean only a little warm, night a little cool

	LightingStyle stays Soft (design doc page 7: devices drop to it under load
	anyway, so the game looks the same on every phone). It is set in the place.

	Section keys are the property names of the instance they set:
	  lighting    Lighting
	  atmosphere  the Atmosphere in Lighting
	  grade       ColorCorrectionEffect "LookGrade" in Lighting
	  bloom       BloomEffect in Lighting
	  sunRays     SunRaysEffect in Lighting
	  tone        ColorGradingEffect in Lighting (Default keeps shadows deep;
	              Retro is flatter, like pre-2019 Roblox)
	  clouds      the Clouds in Workspace.Terrain
	  vignette    strength 0 to 1 (darkness at the very edge), depth (how far
	              in from the top and bottom, as a share of the screen; the
	              sides use three quarters of it), colour
	A section in a keyframe must have the same keys in every keyframe.

	Roblox's sun rises at 6:00 and sets at 18:00 at any latitude; latitude only
	sets how high it gets (0: 67 degrees at noon, so noon shadows keep some
	length). Tuned by eye in Studio on a test street (Workspace.LookTestSet),
	2026-12-02. Not yet seen on a phone.
]]

local rgb = Color3.fromRGB

export type Vignette = { strength: number, depth: number, colour: Color3 }

export type Light = {
	lighting: { [string]: any },
	atmosphere: { [string]: any },
	sunRays: { [string]: any },
}

export type Keyframe = { hour: number, name: string, light: Light }

local LookTuning = {}

-- Layers, for A/B testing: turn one off to see what it adds.
LookTuning.layers = {
	grade = true,
	bloom = true,
	sunRays = true,
	tone = true,
	clouds = false, -- off: the user turned clouds off (2026-12-02)
	vignette = true,
}

-- Always on, the same at every hour.
LookTuning.filter = {
	lighting = {
		GeographicLatitude = 0,
		ShadowSoftness = 0.05,
		EnvironmentDiffuseScale = 0.7,
		EnvironmentSpecularScale = 0.4,
	},
	atmosphere = { Density = 0.3, Offset = 0.2 },
	grade = { Brightness = 0, Contrast = 0.25, Saturation = 0.15, TintColor = rgb(255, 255, 255) },
	bloom = { Intensity = 0.6, Size = 24, Threshold = 1.05 },
	tone = { TonemapperPreset = Enum.TonemapperPreset.Default },
	clouds = { Cover = 0.5, Density = 0.6, Color = rgb(255, 255, 255) },
	vignette = { strength = 0.4, depth = 0.28, colour = rgb(8, 8, 14) } :: Vignette,
}

-- Clear white sunlight, sky-blue shadow fill, a crisp blue sky.
local DAY: Light = {
	lighting = {
		Brightness = 3,
		ExposureCompensation = 0,
		Ambient = rgb(108, 114, 132),
		OutdoorAmbient = rgb(126, 136, 164),
		ColorShift_Top = rgb(255, 250, 240),
		ColorShift_Bottom = rgb(0, 0, 0),
	},
	atmosphere = { Color = rgb(200, 212, 230), Decay = rgb(106, 120, 150), Glare = 0.15, Haze = 0.5 },
	sunRays = { Intensity = 0.04, Spread = 0.5 },
}

-- The sun just up: a soft peach light, lavender shade, long shadows.
local DAWN: Light = {
	lighting = {
		Brightness = 2.2,
		ExposureCompensation = 0.25,
		Ambient = rgb(100, 98, 124),
		OutdoorAmbient = rgb(126, 122, 158),
		ColorShift_Top = rgb(255, 226, 210),
		ColorShift_Bottom = rgb(0, 0, 0),
	},
	atmosphere = { Color = rgb(210, 204, 214), Decay = rgb(140, 124, 144), Glare = 0.1, Haze = 0.6 },
	sunRays = { Intensity = 0.03, Spread = 0.5 },
}

-- The sun low in the west: a little warm on lit walls, the sky still blue.
local DUSK: Light = {
	lighting = {
		Brightness = 2.6,
		ExposureCompensation = 0.15,
		Ambient = rgb(104, 100, 124),
		OutdoorAmbient = rgb(128, 122, 156),
		ColorShift_Top = rgb(255, 218, 186),
		ColorShift_Bottom = rgb(0, 0, 0),
	},
	atmosphere = { Color = rgb(214, 202, 204), Decay = rgb(150, 120, 132), Glare = 0.25, Haze = 0.7 },
	sunRays = { Intensity = 0.05, Spread = 0.5 },
}

-- Cool moonlight, still easy to see by: subtle, not dark.
local NIGHT: Light = {
	lighting = {
		Brightness = 1.6,
		ExposureCompensation = 0.6,
		Ambient = rgb(70, 80, 112),
		OutdoorAmbient = rgb(90, 106, 156),
		ColorShift_Top = rgb(150, 176, 232),
		ColorShift_Bottom = rgb(0, 0, 0),
	},
	atmosphere = { Color = rgb(120, 135, 170), Decay = rgb(70, 80, 120), Glare = 0, Haze = 0.4 },
	sunRays = { Intensity = 0, Spread = 0.5 },
}

-- In hour order. Between two keyframes the light blends; after the last it
-- blends into the first (past midnight). The warm dawn and dusk tints are
-- over by the time the moon is the light (Roblox switches at 6:00 and 18:00),
-- or moonlight comes out brown.
LookTuning.times = {
	{ hour = 0, name = "Night", light = NIGHT },
	{ hour = 5.7, name = "Night", light = NIGHT },
	{ hour = 6.3, name = "Dawn", light = DAWN },
	{ hour = 7.5, name = "Day", light = DAY },
	{ hour = 16.5, name = "Day", light = DAY },
	{ hour = 17.35, name = "Dusk", light = DUSK },
	{ hour = 18, name = "Night", light = NIGHT },
} :: { Keyframe }

return LookTuning
