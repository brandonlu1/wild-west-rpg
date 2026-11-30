--!strict
--[[
	Movement config: every movement number and clip in one place.

	Clips are Roblox's default R15 clips for now (read from Studio's default
	Animate script on 2026-11-29). Swap an id here when the Western clip is
	uploaded; nothing else changes. A slot set to nil falls back as noted.

	The design's rules (Tools and weapons page, Anime look page):
	  - Everyone can dash: a quick burst in any direction every 3 s, no invincibility.
	  - Snappy anime timing on signature moves, never on walking. Clips must
	    still bend elbows and knees (the higher DevEx rate needs it).
	  - Animation layers: Idle, Movement, then Action for the dash; Action2 to
	    Action4 stay free for guns, so a shot can play over a run.
]]

local Config = {}

-- Dash. Numbers are a first draft to tune in playtests.
Config.Dash = {
	cooldown = 3, -- seconds from one dash start to the next
	duration = 0.18, -- seconds the push lasts
	speed = 80, -- studs a second during the push (about 14 studs a dash)
	maxForce = 60000, -- horizontal push force; vertical is 0 so gravity still works
	animSeconds = 0.35, -- how long the dash clip owns the body
}

-- Input for the dash. Q and gamepad Y match the Character Controller
-- Library's slot 6, so the dash can move to a CCL ability later unchanged.
Config.Input = {
	contextName = "PlayContext",
	dashAction = "Dash",
	keyboard = Enum.KeyCode.Q,
	gamepad = Enum.KeyCode.ButtonY,
}

-- Speeds the clips were authored at (studs a second, at normal height).
-- Below walkClipSpeed the walk slows down; between the two, walk fades into
-- run; above runClipSpeed the run speeds up. Default R15 clips: 6.4 and 12.8.
Config.Locomotion = {
	walkClipSpeed = 6.4,
	runClipSpeed = 12.8,
	idleBelow = 0.75, -- studs a second; slower than this counts as standing
	climbClipSpeed = 5,
	swimClipSpeed = 10,
	jumpHold = 0.31, -- seconds the jump clip plays before the fall clip takes over
	landSeconds = 0.25, -- how long the land clip owns the body (when there is one)
}

-- Fade times, seconds.
Config.Fade = {
	locomotion = 0.2,
	air = 0.1,
	fall = 0.2,
	dash = 0.05,
	swim = 0.4,
}

local function clip(id: number): string
	return "rbxassetid://" .. id
end

-- One id per slot. nil means "no clip yet" and uses the fallback in brackets.
Config.Clips = {
	idle = clip(507766388),
	walk = clip(913402848),
	run = clip(913376220),
	runBack = nil :: string?, -- [run]
	runLeft = nil :: string?, -- [run]
	runRight = nil :: string?, -- [run]
	jump = clip(507765000),
	fall = clip(507767968),
	land = nil :: string?, -- [none]
	climb = clip(507765644),
	swim = clip(913384386),
	swimIdle = clip(913389285),
	sit = clip(2506281703),
	dashForward = nil :: string?, -- [none: the push alone]
	dashBack = nil :: string?, -- [dashForward]
	dashLeft = nil :: string?, -- [dashForward]
	dashRight = nil :: string?, -- [dashForward]
}

Config.Priority = {
	idle = Enum.AnimationPriority.Idle,
	locomotion = Enum.AnimationPriority.Movement,
	action = Enum.AnimationPriority.Action,
}

-- Client-side look of the dash (Anime look page: "a drawn dust burst at the
-- feet, speed lines and a quick FOV punch").
Config.DashLook = {
	fovPunch = 8, -- degrees added at the peak
	fovSeconds = 0.25,
	dustCount = 14,
}

return Config
