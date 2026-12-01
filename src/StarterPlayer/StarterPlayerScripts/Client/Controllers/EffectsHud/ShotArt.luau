--!strict
--[[
	EffectsHud.ShotArt: what a gunshot looks like. The user (2026-11-30):
	bullets as "streams that come out of guns like a trail", and "some flash
	on the guns when it fires". Later that day they asked for the effects as
	drawn pictures, made in one Higgsfield image and put into the game: those
	are Shared.Tables.VfxArt (cut from art/vfx/source_sheet.png).

	Built to the Anime look page of the design: drawn rather than simulated,
	"hold, then snap" timing, and nothing big on an ordinary shot (the
	spectacle is saved for finishers and Legendary Brands).

	  Streak  a Beam from where the bullet was a moment ago to where it is
	          now: a white-hot point at the front, tapering to amber and then
	          clear at the back. It grows out of the muzzle, so it reads as a
	          stream leaving the gun, and when the bullet stops the tail runs
	          on into the impact before it goes. Long enough to show where a
	          shot came from and which way it is falling, so a target can see
	          it and dodge; short enough to read as a bullet, not a laser.
	  Flash   a white glint matching the hit's slash (user, 2026-12-01: "a
	          similar flash on the gun barrel", after the orange drawn star
	          didn't sit with them): a long thin white cut along the barrel
	          crossed by a short one, pointed at every tip, three poses
	          (short and wide, longer, longest and hairline), then cut off;
	          nothing fades. It rides along with the gun. A blink of light on
	          the first pose only, left out when flash reduction is on.
	  Smoke   drawn smoke clouds that pop out of the flash as it goes, swell,
	          drift forward and up, then shrink away (shrinking, not fading, is
	          what makes smoke read as drawn). Black powder smokes.
	  Impact  a clean white slash through the hit point (user's pick,
	          2026-12-01): a thin sliver pointed at both ends, across the body
	          along the bullet's path on screen, in three poses (short and
	          wide, full, longest and hairline) and then cut off, about six
	          frames. A headshot's is bigger with a second cut across it.
	          EffectsHud's sparks() calls ShotArt.impact; Feel's HitFlash does
	          the body itself (flat white, then cut back).

	The drawn art is shown at more than full brightness (`glow`) so the
	scene's Bloom (threshold 2) catches the white-hot parts.

	Tracer colours are sold as a cosmetic (Tools and weapons page): a colour
	set is one row of COLOURS. Every shot uses TRACER until cosmetics exist.

	EffectsHud makes these, and calls ShotArt.update every frame.
]]

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local FeelTuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)
local VfxArt = require(ReplicatedStorage.Shared.Tables.VfxArt)

local ShotArt = {}

local FRAME = 1 / 60

ShotArt.COLOURS = {
	Brass = {
		hot = Color3.fromRGB(255, 250, 232), -- the streak's tip
		gold = Color3.fromRGB(255, 196, 80), -- the streak's body
		warm = Color3.fromRGB(255, 100, 16), -- the streak's tail; the flash's light
	},
}
local TRACER = "Brass"

-- Every number that shapes the look, in one place.
local LOOK = {
	streak = {
		seconds = 0.05, -- how much of the flight it trails: 10 studs at 200 studs a second
		width = 0.18, -- studs across at the front; it tapers to a point at the back
		head = 0.22, -- the bright ball at the front
		glow = 0.3, -- Beam.LightEmission: more washes it white against a bright sky
		flatWidth = 1.5, -- a flat streak is this much wider, so its solid bands read
	},
	-- The muzzle glint, to match the hit's white slash (user, 2026-12-01): a
	-- long white cut along the barrel crossed by a short one, three poses,
	-- `step` each, then cut off. Flat white, never see-through.
	flash = {
		step = 2 * FRAME,
		poses = {
			{ length = 0.75, width = 1 },
			{ length = 1.1, width = 0.5 },
			{ length = 1.3, width = 0.2 },
		},
		length = 2.2, -- studs, tip to tip, of the cut along the barrel (give or take 10%)
		cross = 0.45, -- the cut across it, this share of that
		width = 0.3, -- studs across the middle
		ahead = 0.55, -- studs past the muzzle its middle sits
		colour = Color3.fromRGB(255, 255, 255),
		brightness = 3, -- the blink of light, on the first pose only
		range = 9,
	},
	smoke = {
		puffs = 3,
		smallest = 0.55, -- studs across at its biggest, from smallest to biggest
		biggest = 0.9,
		start = 0.4, -- share of that size it appears at
		swell = 0.35, -- share of its life spent swelling; it shrinks away after
		seconds = 0.5, -- give or take 20%
		stagger = 0.02, -- seconds between one puff and the next
		forward = 3.5, -- studs a second along the barrel at first, slowing fast
		rise = 1.4, -- studs a second up
	},
	-- The hit: a clean white slash (user, 2026-12-01, picked "Clean white
	-- slash" after the orange spiky burst didn't sit with them). Three poses,
	-- `step` each, then cut off: short and full width, full length and
	-- thinner, longest and a hairline. Each pose it slides on along itself.
	impact = {
		step = 2 * FRAME,
		poses = {
			{ length = 0.7, width = 1 },
			{ length = 1, width = 0.55 },
			{ length = 1.25, width = 0.22 },
		},
		length = 3.2, -- studs, tip to tip at full length
		width = 0.32, -- studs across at its middle
		critScale = 1.4, -- a headshot's is this much bigger
		cross = 0.55, -- and has a second cut across it, this share of the length
		slide = 0.35, -- studs it slides along itself each pose
		tilt = 22, -- degrees it leans off the bullet's path on screen
		forward = 1, -- studs toward the camera, so the body doesn't cut it
		colour = Color3.fromRGB(255, 255, 255),
	},
}
ShotArt.LOOK = LOOK

local rng = Random.new()
local folder: Instance = Workspace -- EffectsHud's Workspace.Effects (setFolder)

function ShotArt.setFolder(effects: Instance)
	folder = effects
end

-- Fetches the drawn textures now, so the first shot doesn't show a blank.
function ShotArt.preload()
	task.spawn(function()
		local ids = {}
		for _, id in VfxArt do
			if type(id) == "string" then
				table.insert(ids, id)
			end
		end
		pcall(function()
			ContentProvider:PreloadAsync(ids)
		end)
	end)
end

local function ball(across: number, color: Color3): Part
	local part = Instance.new("Part")
	part.Shape = Enum.PartType.Ball
	part.Size = Vector3.one * across
	part.Color = color
	part.Material = Enum.Material.Neon
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	return part
end

-- An attachment in Terrain (which sits at the origin, so its CFrame is its
-- place in the world).
local function spot(name: string, at: CFrame): Attachment
	local a = Instance.new("Attachment")
	a.Name = name
	a.CFrame = at
	a.Parent = Workspace.Terrain
	return a
end

-- A drawn picture facing the camera, `across` studs wide, at an attachment.
local function drawn(image: string, across: number, glow: number, parent: Attachment): (BillboardGui, ImageLabel)
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromScale(across, across)
	gui.LightInfluence = 0
	gui.Brightness = glow
	gui.AlwaysOnTop = false
	local label = Instance.new("ImageLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Image = image
	label.Rotation = rng:NextNumber(0, 360)
	label.Parent = gui
	gui.Parent = parent
	return gui, label
end

-- Streaks --------------------------------------------------------------------

export type Streak = { back: Attachment, front: Attachment, beam: Beam, head: Part }

-- A new streak, both ends at `at` (the muzzle). `flat`: the anime look the
-- user asked for on Brands (2026-11-30: "flat anime colors, light that cutts
-- off instead of fading"): three solid bands of colour with hard edges, no
-- see-through tail (it ends by tapering to a point) and no glow.
function ShotArt.streak(at: Vector3, flat: boolean?): Streak
	local colours = ShotArt.COLOURS[TRACER]
	local back = spot("StreakBack", CFrame.new(at))
	local front = spot("StreakFront", CFrame.new(at))

	local beam = Instance.new("Beam")
	beam.Name = "Streak"
	beam.Attachment0 = back
	beam.Attachment1 = front
	beam.FaceCamera = true
	beam.Segments = 1
	beam.Width0 = 0
	beam.Width1 = LOOK.streak.width
	beam.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, colours.warm),
		ColorSequenceKeypoint.new(0.55, colours.gold),
		ColorSequenceKeypoint.new(0.9, colours.hot),
		ColorSequenceKeypoint.new(1, colours.hot),
	})
	beam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.4, 0.3),
		NumberSequenceKeypoint.new(1, 0),
	})
	beam.LightEmission = LOOK.streak.glow
	beam.LightInfluence = 0
	if flat then
		beam.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, colours.warm),
			ColorSequenceKeypoint.new(0.45, colours.warm),
			ColorSequenceKeypoint.new(0.451, colours.gold),
			ColorSequenceKeypoint.new(0.8, colours.gold),
			ColorSequenceKeypoint.new(0.801, colours.hot),
			ColorSequenceKeypoint.new(1, colours.hot),
		})
		beam.Transparency = NumberSequence.new(0)
		beam.LightEmission = 0
		beam.Width1 = LOOK.streak.width * LOOK.streak.flatWidth
	end
	beam.Parent = folder

	local head = ball(LOOK.streak.head, colours.hot)
	head.Name = "StreakHead"
	head.CFrame = CFrame.new(at)
	head.Parent = folder
	return { back = back, front = front, beam = beam, head = head }
end

-- How much of the flight a streak trails behind the bullet, in seconds.
ShotArt.STREAK_SECONDS = LOOK.streak.seconds

-- Puts a streak from `back` to `front`. `flying`: false once the bullet has
-- stopped, which hides the bright ball at the front while the tail runs in.
function ShotArt.drawStreak(streak: Streak, back: Vector3, front: Vector3, flying: boolean)
	streak.back.Position = back
	streak.front.Position = front
	streak.head.CFrame = CFrame.new(front)
	streak.head.Transparency = if flying then 0 else 1
end

function ShotArt.removeStreak(streak: Streak)
	streak.beam:Destroy()
	streak.head:Destroy()
	streak.back:Destroy()
	streak.front:Destroy()
end

-- Cuts ------------------------------------------------------------------------
-- The muzzle glint and the hit slash are both made of cuts: thin flat white
-- slivers, full width at the middle and pointed at both tips. A cut is two
-- Beams from its middle out to its two tips.

type Cut = { tipA: Attachment, tipB: Attachment, beams: { Beam }, along: Vector3, length: number }

local function cut(middle: Attachment, along: Vector3, length: number, colour: Color3): Cut
	local tipA = spot("CutTip", CFrame.new(middle.WorldPosition))
	local tipB = spot("CutTip", CFrame.new(middle.WorldPosition))
	local beams = {}
	for _, tip in { tipA, tipB } do
		local beam = Instance.new("Beam")
		beam.Attachment0 = middle
		beam.Attachment1 = tip
		beam.FaceCamera = true
		beam.Segments = 1
		beam.Color = ColorSequence.new(colour)
		beam.Transparency = NumberSequence.new(0)
		beam.LightEmission = 0
		beam.LightInfluence = 0
		beam.Brightness = 1
		beam.Width1 = 0
		beam.Parent = middle
		table.insert(beams, beam)
	end
	return { tipA = tipA, tipB = tipB, beams = beams, along = along, length = length }
end

-- Lays a cut out from `middle` at `share` of its length and `width` studs
-- across its middle.
local function layCut(c: Cut, middle: Vector3, share: number, width: number)
	local half = c.length * share / 2
	c.tipA.WorldPosition = middle + c.along * half
	c.tipB.WorldPosition = middle - c.along * half
	for _, beam in c.beams do
		beam.Width0 = width
	end
end

local function removeCuts(middle: Attachment, cuts: { Cut })
	middle:Destroy() -- the beams go with it
	for _, c in cuts do
		c.tipA:Destroy()
		c.tipB:Destroy()
	end
end

-- The way across the screen square to `along` (as the camera sees it).
local function screenAcross(along: Vector3): Vector3
	local camera = Workspace.CurrentCamera
	local look = if camera then camera.CFrame.LookVector else Vector3.zAxis
	local across = look:Cross(along)
	return if across.Magnitude > 1e-3 then across.Unit else Vector3.yAxis
end

-- Flashes --------------------------------------------------------------------

type Flash = {
	middle: Attachment,
	cuts: { Cut }, -- [1] along the barrel, [2] across it
	follow: BasePart?,
	offset: CFrame, -- the muzzle, on `follow` (or in the world)
	scale: number,
	age: number,
	shown: number, -- the pose on screen now
}
local flashes: { Flash } = {}

type Puff = {
	spot: Attachment,
	gui: BillboardGui,
	from: Vector3,
	push: Vector3,
	rise: number,
	across: number,
	age: number, -- negative until it appears
	life: number,
}
local puffs: { Puff } = {}

-- The puffs come out of the flash as it goes, one after another.
local function smoke(position: Vector3, direction: Vector3)
	local s = LOOK.smoke
	for i = 1, s.puffs do
		local from = position
			+ direction * (0.25 + 0.35 * (i - 1))
			+ Vector3.new(rng:NextNumber(-0.08, 0.08), 0.05 * i, rng:NextNumber(-0.08, 0.08))
		local holder = spot("Smoke", CFrame.new(from))
		local gui = drawn(VfxArt.smokePuff, 0.01, 1, holder)
		gui.Enabled = false
		table.insert(puffs, {
			spot = holder,
			gui = gui,
			from = from,
			push = direction * s.forward * rng:NextNumber(0.6, 1.2)
				+ Vector3.new(rng:NextNumber(-0.4, 0.4), rng:NextNumber(-0.4, 0.4), rng:NextNumber(-0.4, 0.4)),
			rise = s.rise * rng:NextNumber(0.7, 1.3),
			across = rng:NextNumber(s.smallest, s.biggest),
			age = -(LOOK.flash.step + s.stagger * (i - 1)), -- out of the flash after its first drawing
			life = s.seconds * rng:NextNumber(0.8, 1.2),
		})
	end
end

-- Puts a flash in pose `n` (LOOK.flash.poses), at the muzzle where it is now.
local function poseFlash(flash: Flash, n: number)
	local f = LOOK.flash
	local pose = f.poses[n]
	local at = if flash.follow then flash.follow.CFrame * flash.offset else flash.offset
	local barrel = at.LookVector
	local middle = at.Position + barrel * f.ahead * flash.scale
	flash.middle.WorldPosition = middle
	local along, across = flash.cuts[1], flash.cuts[2]
	along.along = barrel
	across.along = screenAcross(barrel)
	layCut(along, middle, pose.length, f.width * pose.width * flash.scale)
	layCut(across, middle, pose.length, f.width * pose.width * flash.scale)
end

-- A flash and smoke at `position`, the barrel pointing along `direction`:
-- the white glint (user, 2026-12-01: the barrel flash to match the hit's
-- clean white slash), a long cut along the barrel crossed by a short one.
-- With `follow` (the pistol, or the shooter's root) the flash keeps its place
-- on that part while it lasts; the smoke stays where it was made.
-- `light` false leaves out the blink of light: a Brand fires ten shots a
-- second, and a light blinking that fast is a strobe.
function ShotArt.flash(position: Vector3, direction: Vector3, follow: BasePart?, light: boolean?)
	if direction.Magnitude < 1e-4 then
		return
	end
	direction = direction.Unit
	local f = LOOK.flash
	local at = CFrame.lookAt(position, position + direction)
	local scale = rng:NextNumber(0.9, 1.1)

	local middle = spot("MuzzleFlash", at)
	local cuts = {
		cut(middle, direction, f.length * scale, f.colour),
		cut(middle, screenAcross(direction), f.length * f.cross * scale, f.colour),
	}

	if light ~= false and not FeelTuning.settings.flashReduction then
		local blink = Instance.new("PointLight")
		blink.Color = ShotArt.COLOURS[TRACER].warm
		blink.Brightness = f.brightness
		blink.Range = f.range
		blink.Shadows = false
		blink.Parent = middle
	end

	local flash: Flash = {
		middle = middle,
		cuts = cuts,
		follow = follow,
		offset = if follow then follow.CFrame:ToObjectSpace(at) else at,
		scale = scale,
		age = 0,
		shown = 1,
	}
	poseFlash(flash, 1)
	table.insert(flashes, flash)
	smoke(position, direction)
end

-- Impacts --------------------------------------------------------------------

type Slash = { middle: Attachment, from: Vector3, cuts: { Cut }, width: number, age: number, shown: number }
local slashes: { Slash } = {}

-- Which way the cut runs across the screen: along the bullet's path as the
-- camera sees it, leaned by `tilt`; when the bullet came straight down the
-- view (your own shots), a diagonal leaning the way it was going.
local function cutDirection(direction: Vector3?): (Vector3, Vector3)
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return Vector3.xAxis, Vector3.yAxis
	end
	local look, right, up = camera.CFrame.LookVector, camera.CFrame.RightVector, camera.CFrame.UpVector
	local along = Vector3.zero
	if direction and direction.Magnitude > 1e-3 then
		local d = direction.Unit
		along = d - look * d:Dot(look)
	end
	if along.Magnitude < 0.35 then
		local side = if direction and direction:Dot(right) < 0 then -1 else 1
		along = right * side - up * 0.6
	end
	along = along.Unit
	local across = look:Cross(along).Unit
	local tilt = math.rad(LOOK.impact.tilt)
	along = (along * math.cos(tilt) + across * math.sin(tilt)).Unit
	return along, look:Cross(along).Unit
end

-- Puts a slash in its pose `n` (LOOK.impact.poses): each pose it slides on
-- along its main cut.
local function poseSlash(slash: Slash, n: number)
	local i = LOOK.impact
	local pose = i.poses[n]
	local middle = slash.from + slash.cuts[1].along * i.slide * (n - 1)
	slash.middle.WorldPosition = middle
	for _, c in slash.cuts do
		layCut(c, middle, pose.length, slash.width * pose.width)
	end
end

-- A hit: a clean white slash through the hit point (user, 2026-12-01, picked
-- from four: "Clean white slash"). A headshot's is bigger, with a second,
-- shorter cut across it. `direction`: the bullet's, if known.
function ShotArt.impact(position: Vector3, crit: boolean, direction: Vector3?)
	local i = LOOK.impact
	local camera = Workspace.CurrentCamera
	-- In front of the body, so the body doesn't cut it.
	local toCamera = if camera then (camera.CFrame.Position - position) else Vector3.zero
	local from = position + (if toCamera.Magnitude > 1e-3 then toCamera.Unit * i.forward else Vector3.zero)
	local middle = spot("Impact", CFrame.new(from))
	local scale = if crit then i.critScale else 1
	local along, across = cutDirection(direction)
	local cuts = { cut(middle, along, i.length * scale * rng:NextNumber(0.9, 1.1), i.colour) }
	if crit then
		table.insert(cuts, cut(middle, across, i.length * scale * i.cross, i.colour))
	end
	local slash: Slash = { middle = middle, from = from, cuts = cuts, width = i.width * scale, age = 0, shown = 1 }
	poseSlash(slash, 1)
	table.insert(slashes, slash)
end

-- Every frame ------------------------------------------------------------------

function ShotArt.update(dt: number)
	local f = LOOK.flash
	for n = #flashes, 1, -1 do
		local flash = flashes[n]
		flash.age += dt
		local follow = flash.follow
		local pose = math.floor(flash.age / f.step) + 1
		if pose > #f.poses or (follow and follow.Parent == nil) then
			removeCuts(flash.middle, flash.cuts) -- cut off: the light goes with it
			table.remove(flashes, n)
		else
			if pose ~= flash.shown then
				flash.shown = pose
				local light = flash.middle:FindFirstChildOfClass("PointLight")
				if light then
					light.Enabled = false
				end
			end
			poseFlash(flash, pose) -- every frame: it rides along with the gun
		end
	end

	local s = LOOK.smoke
	for n = #puffs, 1, -1 do
		local puff = puffs[n]
		puff.age += dt
		local u = puff.age / puff.life
		if u >= 1 then
			puff.spot:Destroy()
			table.remove(puffs, n)
		elseif u >= 0 then
			-- Swells quickly, then shrinks away, faster and faster.
			local share
			if u < s.swell then
				local k = u / s.swell
				share = s.start + (1 - s.start) * (1 - (1 - k) ^ 2)
			else
				local k = (u - s.swell) / (1 - s.swell)
				share = 1 - k * k
			end
			-- The push along the barrel dies away; the rise keeps going.
			local t = puff.age
			local slow = (1 - math.exp(-5 * t)) / 5
			puff.spot.Position = puff.from + puff.push * slow + Vector3.new(0, puff.rise * t, 0)
			local across = math.max(puff.across * share, 0.01)
			puff.gui.Size = UDim2.fromScale(across, across)
			puff.gui.Enabled = true
		end
	end

	local i = LOOK.impact
	for n = #slashes, 1, -1 do
		local slash = slashes[n]
		slash.age += dt
		local pose = math.floor(slash.age / i.step) + 1
		if pose > #i.poses then
			removeCuts(slash.middle, slash.cuts) -- cut off
			table.remove(slashes, n)
		elseif pose ~= slash.shown then
			slash.shown = pose
			poseSlash(slash, pose)
		end
	end
end

return ShotArt
