--!strict
--[[
	LookTuning: the game's light and colour grade, the "filter" that makes it
	read as an action anime RPG (user, 2026-12-02: "a more prominent filter,
	one that makes it look like an action anime RPG game with more contrast").
	The design doc (page 7, "Color grading and glow") ties the grade to the time
	of day, so each look is one time: Golden Hour, High Noon, Dusk Showdown,
	Midnight. The client's Look controller applies them.

	Where the anime feel comes from here:
	  two tones       warm sunlight against blue-violet shadows (Ambient,
	                  OutdoorAmbient, ColorShift_*), not grey shade
	  hard shadows    ShadowSoftness near 0, so shadow edges cut instead of fade
	  punch           ColorCorrection contrast and saturation up
	  glow            Bloom low enough that Neon (starsteel, muzzle flashes,
	                  lanterns) glows, high enough that sand and sky don't
	  sky             puffy Clouds, a dusty horizon from the Atmosphere
	  framing         a soft dark vignette at the screen edges

	LightingStyle stays Soft (the design doc's choice: devices drop to it under
	load anyway, so the game looks the same on every phone). It is set in the
	place, not here.

	Each section's keys are the property names of the instance it sets:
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

	Tuned by eye in Studio on a test street (Workspace.LookTestSet), 2026-12-02.
	Not yet seen on a phone.
]]

local rgb = Color3.fromRGB

export type Vignette = { strength: number, depth: number, colour: Color3 }

export type Look = {
	label: string,
	lighting: { [string]: any },
	atmosphere: { [string]: any },
	grade: { [string]: any },
	bloom: { [string]: any },
	sunRays: { [string]: any },
	tone: { [string]: any },
	clouds: { [string]: any },
	vignette: Vignette,
}

local LookTuning = {}

-- The look the game starts in. There is no day and night cycle yet; when there
-- is, it calls Look.set(name, seconds) instead of this.
LookTuning.current = "GoldenHour"

-- Seconds a change of look takes when Look.set isn't given a time.
LookTuning.fadeSeconds = 2.5

-- The order the Studio-only F7 key steps through.
LookTuning.order = { "GoldenHour", "HighNoon", "DuskShowdown", "Midnight" }

-- Layers, for A/B testing: turn one off to see what it adds.
LookTuning.layers = {
	grade = true,
	bloom = true,
	sunRays = true,
	tone = true,
	clouds = true,
	vignette = true,
}

LookTuning.looks = {
	-- Late afternoon: a low warm sun, long shadows, violet shade. The default.
	GoldenHour = {
		label = "Golden Hour",
		lighting = {
			ClockTime = 16.2,
			GeographicLatitude = 25,
			Brightness = 3.4,
			ExposureCompensation = 0.1,
			Ambient = rgb(64, 66, 100),
			OutdoorAmbient = rgb(96, 100, 170),
			ColorShift_Top = rgb(255, 214, 160),
			ColorShift_Bottom = rgb(60, 44, 120),
			EnvironmentDiffuseScale = 0.6,
			EnvironmentSpecularScale = 0.35,
			ShadowSoftness = 0.05,
		},
		atmosphere = {
			Density = 0.32,
			Offset = 0.2,
			Color = rgb(240, 200, 160),
			Decay = rgb(200, 110, 80),
			Glare = 0.35,
			Haze = 1,
		},
		grade = { Brightness = 0.01, Contrast = 0.32, Saturation = 0.2, TintColor = rgb(255, 248, 238) },
		bloom = { Intensity = 0.85, Size = 26, Threshold = 1 },
		sunRays = { Intensity = 0.06, Spread = 0.55 },
		tone = { TonemapperPreset = Enum.TonemapperPreset.Default },
		clouds = { Cover = 0.55, Density = 0.65, Color = rgb(255, 250, 245) },
		vignette = { strength = 0.5, depth = 0.3, colour = rgb(10, 6, 20) },
	},

	-- The sun nearly overhead: bleached ground, short black-navy shadows, the
	-- hardest contrast. The hour a Brand-holder's power fails.
	HighNoon = {
		label = "High Noon",
		lighting = {
			ClockTime = 13,
			GeographicLatitude = 22,
			Brightness = 3.6,
			ExposureCompensation = -0.05,
			Ambient = rgb(70, 80, 124),
			OutdoorAmbient = rgb(108, 124, 190),
			ColorShift_Top = rgb(255, 240, 210),
			ColorShift_Bottom = rgb(40, 50, 110),
			EnvironmentDiffuseScale = 0.5,
			EnvironmentSpecularScale = 0.3,
			ShadowSoftness = 0.02,
		},
		atmosphere = {
			Density = 0.28,
			Offset = 0.1,
			Color = rgb(250, 232, 200),
			Decay = rgb(214, 168, 120),
			Glare = 0.15,
			Haze = 1.8,
		},
		grade = { Brightness = 0.03, Contrast = 0.36, Saturation = 0.18, TintColor = rgb(255, 250, 240) },
		bloom = { Intensity = 0.6, Size = 22, Threshold = 1.05 },
		sunRays = { Intensity = 0.03, Spread = 0.4 },
		tone = { TonemapperPreset = Enum.TonemapperPreset.Default },
		clouds = { Cover = 0.47, Density = 0.55, Color = rgb(255, 252, 248) },
		vignette = { strength = 0.55, depth = 0.3, colour = rgb(10, 8, 24) },
	},

	-- The sun just above the horizon: coral light, magenta-violet shade, pink
	-- clouds, strong glow and sun rays. For duels and big moments.
	DuskShowdown = {
		label = "Dusk Showdown",
		lighting = {
			ClockTime = 17.2,
			GeographicLatitude = 22,
			Brightness = 3,
			ExposureCompensation = 0.25,
			Ambient = rgb(64, 52, 96),
			OutdoorAmbient = rgb(100, 84, 150),
			ColorShift_Top = rgb(255, 150, 80),
			ColorShift_Bottom = rgb(80, 40, 120),
			EnvironmentDiffuseScale = 0.6,
			EnvironmentSpecularScale = 0.4,
			ShadowSoftness = 0.05,
		},
		atmosphere = {
			Density = 0.36,
			Offset = 0.25,
			Color = rgb(255, 176, 128),
			Decay = rgb(176, 72, 112),
			Glare = 0.8,
			Haze = 1.5,
		},
		grade = { Brightness = 0.02, Contrast = 0.3, Saturation = 0.3, TintColor = rgb(255, 236, 224) },
		bloom = { Intensity = 1, Size = 32, Threshold = 0.95 },
		sunRays = { Intensity = 0.12, Spread = 0.7 },
		tone = { TonemapperPreset = Enum.TonemapperPreset.Default },
		clouds = { Cover = 0.6, Density = 0.7, Color = rgb(255, 236, 226) },
		vignette = { strength = 0.55, depth = 0.32, colour = rgb(20, 6, 24) },
	},

	-- Moonlight: blue-white ground, dark walls, colour drained, glow turned up
	-- so lanterns, starsteel and whatever climbs out of the crater stand out.
	Midnight = {
		label = "Midnight",
		lighting = {
			ClockTime = 0.5,
			GeographicLatitude = 22,
			Brightness = 2,
			ExposureCompensation = 0.75,
			Ambient = rgb(46, 58, 106),
			OutdoorAmbient = rgb(78, 98, 164),
			ColorShift_Top = rgb(160, 196, 255),
			ColorShift_Bottom = rgb(30, 30, 80),
			EnvironmentDiffuseScale = 0.5,
			EnvironmentSpecularScale = 0.5,
			ShadowSoftness = 0.05,
		},
		atmosphere = {
			Density = 0.38,
			Offset = 0.15,
			Color = rgb(80, 100, 160),
			Decay = rgb(40, 44, 96),
			Glare = 0,
			Haze = 0.8,
		},
		grade = { Brightness = 0.02, Contrast = 0.26, Saturation = -0.05, TintColor = rgb(196, 214, 255) },
		bloom = { Intensity = 1.1, Size = 30, Threshold = 0.85 },
		sunRays = { Intensity = 0, Spread = 0.5 },
		tone = { TonemapperPreset = Enum.TonemapperPreset.Default },
		clouds = { Cover = 0.5, Density = 0.6, Color = rgb(150, 170, 220) },
		vignette = { strength = 0.6, depth = 0.34, colour = rgb(4, 6, 20) },
	},
} :: { [string]: Look }

return LookTuning
