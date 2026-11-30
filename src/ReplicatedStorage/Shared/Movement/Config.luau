--!strict
--[[
	Movement config: every movement number and clip in one place.

	The Western clips are written in tools/animations/make_clips.py and were
	uploaded on 2026-11-29 under the experience owner's account. Idle and the
	dashes use them; walk, run, jump, fall, climb, swim and sit use Roblox's
	default R15 clips. Swap an id here when a clip
	is replaced; nothing else changes. A slot set to nil falls back as noted.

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

-- Roll: a forward tumble. The push starts at `speed` and falls to zero over
-- `duration` (about 12 studs in all). Ground only; no invincibility yet.
Config.Roll = {
	cooldown = 1.2, -- seconds from one roll start to the next
	duration = 0.6, -- seconds the push lasts
	speed = 30, -- studs a second at the start of the push
	animSeconds = 0.7, -- the Roll clip's length; it owns the body this long
}

-- One input action per move. Dash: Q and gamepad Y match the Character
-- Controller Library's slot 6, so it can move to a CCL ability later unchanged.
-- Roll: E is also Roblox's default key for ProximityPrompts, so interact
-- prompts will need another key (or the roll will) once NPCs have them.
Config.Input = {
	contextName = "PlayContext",
	actions = {
		Dash = { keyboard = Enum.KeyCode.Q, gamepad = Enum.KeyCode.ButtonY },
		Roll = { keyboard = Enum.KeyCode.E, gamepad = Enum.KeyCode.ButtonB },
	},
}

-- Speeds the walk and run clips were authored at (studs a second, at normal
-- height). Below walkClipSpeed the walk slows down; between the two, walk
-- fades into run; above runClipSpeed the run speeds up. These match Roblox's
-- default R15 clips (6.4 and 12.8); the Western walk and run were 4.3 and 12.1.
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
	idle = clip(135298395360363), -- WildWest Idle
	-- Walk, run, jump and fall are back on Roblox's defaults (user, 2026-11-29).
	-- The Western versions are uploaded and kept: walk 83054715161399,
	-- run 113809246654927, jump 103976602033407, fall 79812819259075,
	-- land 89370147764178 (set walkClipSpeed 4.3 / runClipSpeed 12.1 with them).
	walk = clip(913402848), -- Roblox default
	run = clip(913376220), -- Roblox default
	runBack = nil :: string?, -- [run]
	runLeft = nil :: string?, -- [run]
	runRight = nil :: string?, -- [run]
	jump = clip(507765000), -- Roblox default
	fall = clip(507767968), -- Roblox default
	land = nil :: string?, -- [none] (Roblox's default jumping has no land clip)
	climb = clip(507765644), -- Roblox default
	swim = clip(913384386), -- Roblox default
	swimIdle = clip(913389285), -- Roblox default
	sit = clip(2506281703), -- Roblox default
	dashForward = clip(87450247094011), -- WildWest DashForward
	dashBack = clip(80493459373323), -- WildWest DashBack
	dashLeft = clip(98917954007278), -- WildWest DashLeft
	dashRight = clip(89634549188865), -- WildWest DashRight
	roll = clip(115394746536076), -- WildWest Roll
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

-- Client-side look of the roll: dust as the hands hit the ground, a second
-- puff as the character comes up on one knee, and a softer, longer FOV punch.
Config.RollLook = {
	fovPunch = 5,
	fovSeconds = 0.5,
	dustCount = 10,
	recoverAt = 0.5, -- seconds into the roll for the second puff
	recoverDustCount = 16,
}

return Config
