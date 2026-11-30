--!strict
--[[
	Movement config: every movement number and clip in one place.

	The Western clips are written in tools/animations/make_clips.py and were
	uploaded on 2026-11-29 under the experience owner's account. Idle, walk,
	run, the dashes, the roll and the pistol aim and fire use them; jump, fall,
	climb, swim and sit use Roblox's default R15 clips. Swap an id here when a
	clip is replaced; nothing else changes. A slot set to nil falls back as noted.

	The design's rules (Tools and weapons page, Anime look page):
	  - Everyone can dash: a quick burst in any direction every 3 s, no invincibility.
	  - Snappy anime timing on signature moves, never on walking. Clips must
	    still bend elbows and knees (the higher DevEx rate needs it).
	  - Animation layers: Idle, Movement, then Action for the dash; Action2 to
	    Action4 stay free for guns, so a shot can play over a run.
]]

local Config = {}

-- Ground speeds, studs a second. Characters walk; holding the Sprint input
-- runs. Roblox's default is 16 and the map's travel times assumed 16 on
-- foot, so the run is a little faster than that.
-- The walk is the speed the cowboy walk clip's planted boots are built for
-- (WALK_COWBOY_SPEED in tools/animations/make_clips.py). R15 legs are 1.93
-- studs long, which caps a swagger-paced walk at about this; a small change
-- here just plays the clip faster or slower, a big one needs a new clip.
Config.Speed = {
	walk = 5.5,
	run = 18,
}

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

-- Pistol, animation only for now (no hits, no ammo). The interval is the
-- starter Peacekeeper's 2.5 shots a second (Tables.Guns). The gun can't come
-- up while running (sprint held and moving) or during a roll.
Config.Gun = {
	shotInterval = 0.4, -- seconds between shots
	fireSeconds = 0.32, -- the Fire clip's length; must stay under shotInterval
	holdAfterShot = 0.9, -- a shot from the hip keeps the gun up this long
}

-- One input action per move. "keyboard" is the keyboard or mouse binding.
-- Dash: Q and gamepad Y match the Character Controller Library's slot 6, so it
-- can move to a CCL ability later unchanged.
-- Roll: E is also Roblox's default key for ProximityPrompts, so interact
-- prompts will need another key (or the roll will) once NPCs have them.
-- Aim: right mouse button also turns Roblox's default camera while held.
-- Sprint: held, not a toggle. Left Ctrl; on a gamepad, clicking the left stick.
Config.Input = {
	contextName = "PlayContext",
	actions = {
		Sprint = { keyboard = Enum.KeyCode.LeftControl, gamepad = Enum.KeyCode.ButtonL3 },
		Dash = { keyboard = Enum.KeyCode.Q, gamepad = Enum.KeyCode.ButtonY },
		Roll = { keyboard = Enum.KeyCode.E, gamepad = Enum.KeyCode.ButtonB },
		Fire = { keyboard = Enum.KeyCode.MouseLeftButton, gamepad = Enum.KeyCode.ButtonR2 },
		Aim = { keyboard = Enum.KeyCode.MouseRightButton, gamepad = Enum.KeyCode.ButtonL2 },
	},
}

-- Speeds the walk and run clips were authored at (studs a second, at normal
-- height): how fast the planted foot slides back, measured in Studio. Each
-- clip plays at ground speed / clip speed, so the feet don't skate. Cowboy
-- walk 5.5 (exact: its boots are pinned to the ground at that speed), anime
-- run 13.8 (Roblox's default walk is 6.4 and run 12.8; the first Western
-- walk was 4.3 and run 12.1).
Config.Locomotion = {
	walkClipSpeed = 5.5,
	runClipSpeed = 13.8,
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
	aim = 0.1, -- raising the gun
	fire = 0.02, -- the shot starts on the aim pose, so it barely needs a fade
}

local function clip(id: number): string
	return "rbxassetid://" .. id
end

-- One id per slot. nil means "no clip yet" and uses the fallback in brackets.
Config.Clips = {
	idle = clip(135298395360363), -- WildWest Idle
	-- Jump and fall are on Roblox's defaults (user, 2026-11-29). The first
	-- Western versions are uploaded and kept: walk 83054715161399,
	-- run 113809246654927, jump 103976602033407, fall 79812819259075,
	-- land 89370147764178 (walkClipSpeed 4.3 / runClipSpeed 12.1 with them).
	-- WildWest Outlaw Walk: exaggerated swagger, left thumb in the belt, right
	-- hand on the gun at the hip, planted boots. (Before it: 131373743113430,
	-- the same boots with the hands just hovering; 133749222003498, which
	-- slid. Roblox's default is 913402848.)
	walk = clip(136756803046217),
	run = clip(95764565386707), -- WildWest Anime Run: arms trailing behind (Roblox default: 913376220)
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
	roll = clip(100956335210794), -- WildWest Shoulder Roll (the straight roll was 115394746536076)
	aim = clip(100535519732121), -- WildWest Pistol Aim (gun arm, shoulders and head only)
	fire = clip(98066912820343), -- WildWest Pistol Fire (gun arm and shoulders only)
}

-- Dash, roll and land on Action; the gun on top, so a shot plays over a run.
Config.Priority = {
	idle = Enum.AnimationPriority.Idle,
	locomotion = Enum.AnimationPriority.Movement,
	action = Enum.AnimationPriority.Action,
	aim = Enum.AnimationPriority.Action2,
	fire = Enum.AnimationPriority.Action3,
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

-- Client-side look of a shot: a small, quick camera kick (your own shots only).
Config.GunLook = {
	fovPunch = 1.5,
	fovSeconds = 0.12,
}

return Config
