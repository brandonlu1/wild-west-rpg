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
	  Flash   the drawn four-point star facing the camera, over the drawn
	          flame shooting out along the barrel (a Beam), each turned and
	          sized a little differently every shot. Full size for two frames,
	          one more frame bigger and see-through, then gone. It rides along
	          with the gun. A blink of light goes with it, left out when flash
	          reduction is on.
	  Smoke   drawn smoke clouds that pop out of the flash as it goes, swell,
	          drift forward and up, then shrink away (shrinking, not fading, is
	          what makes smoke read as drawn). Black powder smokes.
	  Impact  the drawn starburst where a bullet hits something, popping for
	          three frames; a headshot adds the drawn shockwave ring, widening
	          and fading. EffectsHud's sparks() calls ShotArt.impact.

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
	flash = {
		hold = 2.5 * FRAME, -- full size this long
		gone = 4 * FRAME, -- then a bigger, see-through frame, then it snaps off
		grow = 1.3, -- size on that last frame
		fade = 0.45, -- see-through on that last frame
		star = 1.4, -- studs across the drawn star (give or take 10% a shot)
		forward = 0.45, -- studs the star sits toward the camera, so the barrel can't cut it
		blast = 1.6, -- studs the drawn flame reaches along the barrel (give or take 15%)
		glow = 1.8, -- brightness of the drawn art; past 1 the Bloom picks it up
		brightness = 3, -- the blink of light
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
	impact = {
		burst = 1.2, -- studs across the drawn starburst
		critBurst = 1.8, -- on a headshot
		hold = 2 * FRAME, -- full size this long
		gone = 3.5 * FRAME, -- then bigger and see-through, then gone
		ringFrom = 0.6, -- studs across the headshot ring at first
		ringTo = 3.4, -- and at the end
		ringSeconds = 0.2,
		glow = 1.6,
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

-- Flashes --------------------------------------------------------------------

type Flash = {
	muzzle: Attachment, -- at the barrel's tip, looking down the barrel
	tip: Attachment, -- where the drawn flame ends
	star: BillboardGui,
	starImage: ImageLabel,
	blast: Beam,
	length: number,
	across: number,
	follow: BasePart?,
	offset: CFrame,
	age: number,
	faded: boolean,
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
			age = -(LOOK.flash.hold + s.stagger * (i - 1)),
			life = s.seconds * rng:NextNumber(0.8, 1.2),
		})
	end
end

local function placeFlash(flash: Flash, at: CFrame)
	flash.muzzle.CFrame = at
	flash.tip.CFrame = at * CFrame.new(0, 0, -flash.length)
end

-- A flash and smoke at `position`, the barrel pointing along `direction`.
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

	local muzzle = spot("MuzzleFlash", at)
	local length = f.blast * rng:NextNumber(0.85, 1.15)
	local tip = spot("MuzzleFlashTip", at * CFrame.new(0, 0, -length))

	-- The flame along the barrel: the texture stands up with its narrow end
	-- on top, which a Beam lays at Attachment0 (VfxArt).
	local blast = Instance.new("Beam")
	blast.Name = "Blast"
	blast.Attachment0 = muzzle
	blast.Attachment1 = tip
	blast.Texture = VfxArt.muzzleBlast
	blast.TextureMode = Enum.TextureMode.Stretch
	blast.TextureLength = 1
	blast.TextureSpeed = 0
	blast.FaceCamera = true
	blast.Segments = 1
	blast.Width0 = length / VfxArt.ASPECT.muzzleBlast
	blast.Width1 = blast.Width0
	blast.LightEmission = 0
	blast.LightInfluence = 0
	blast.Brightness = f.glow
	blast.Transparency = NumberSequence.new(0)
	blast.Parent = muzzle

	local across = f.star * rng:NextNumber(0.9, 1.1)
	local star, starImage = drawn(VfxArt.muzzleStar, across, f.glow, muzzle)
	star.StudsOffset = Vector3.new(0, 0, f.forward)
	starImage.Rotation = rng:NextNumber(-20, 20) -- a four-point star: keep it near upright

	if light ~= false and not FeelTuning.settings.flashReduction then
		local blink = Instance.new("PointLight")
		blink.Color = ShotArt.COLOURS[TRACER].warm
		blink.Brightness = f.brightness
		blink.Range = f.range
		blink.Shadows = false
		blink.Parent = muzzle
	end

	table.insert(flashes, {
		muzzle = muzzle,
		tip = tip,
		star = star,
		starImage = starImage,
		blast = blast,
		length = length,
		across = across,
		follow = follow,
		offset = if follow then follow.CFrame:ToObjectSpace(at) else at,
		age = 0,
		faded = false,
	})
	smoke(position, direction)
end

-- Impacts --------------------------------------------------------------------

type Pop = {
	spot: Attachment,
	gui: BillboardGui,
	image: ImageLabel,
	ring: boolean,
	across: number,
	age: number,
}
local pops: { Pop } = {}

-- The drawn starburst where a bullet hits; a headshot adds the shockwave ring.
function ShotArt.impact(position: Vector3, crit: boolean)
	local i = LOOK.impact
	local holder = spot("Impact", CFrame.new(position))
	local across = (if crit then i.critBurst else i.burst) * rng:NextNumber(0.9, 1.1)
	local gui, image = drawn(VfxArt.impactBurst, across, i.glow, holder)
	gui.StudsOffset = Vector3.new(0, 0, 0.3)
	table.insert(pops, { spot = holder, gui = gui, image = image, ring = false, across = across, age = 0 })
	if crit then
		local ringHolder = spot("ImpactRing", CFrame.new(position))
		local ringGui, ringImage = drawn(VfxArt.shockRing, i.ringFrom, i.glow, ringHolder)
		ringGui.StudsOffset = Vector3.new(0, 0, 0.2)
		table.insert(pops, { spot = ringHolder, gui = ringGui, image = ringImage, ring = true, across = i.ringTo, age = 0 })
	end
end

-- Every frame ------------------------------------------------------------------

function ShotArt.update(dt: number)
	local f = LOOK.flash
	for n = #flashes, 1, -1 do
		local flash = flashes[n]
		flash.age += dt
		local follow = flash.follow
		if flash.age >= f.gone or (follow and follow.Parent == nil) then
			flash.muzzle:Destroy()
			flash.tip:Destroy()
			table.remove(flashes, n)
		else
			if flash.age >= f.hold and not flash.faded then
				flash.faded = true
				local grown = flash.across * f.grow
				flash.star.Size = UDim2.fromScale(grown, grown)
				flash.starImage.ImageTransparency = f.fade
				flash.length *= f.grow
				flash.blast.Width0 *= f.grow
				flash.blast.Width1 = flash.blast.Width0
				flash.blast.Transparency = NumberSequence.new(f.fade)
				local light = flash.muzzle:FindFirstChildOfClass("PointLight")
				if light then
					light.Enabled = false
				end
			end
			placeFlash(flash, if follow then follow.CFrame * flash.offset else flash.offset)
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
	for n = #pops, 1, -1 do
		local pop = pops[n]
		pop.age += dt
		if pop.ring then
			local u = pop.age / i.ringSeconds
			if u >= 1 then
				pop.spot:Destroy()
				table.remove(pops, n)
			else
				-- Widens fast and slows; fades over its second half.
				local across = i.ringFrom + (pop.across - i.ringFrom) * (1 - (1 - u) ^ 3)
				pop.gui.Size = UDim2.fromScale(across, across)
				pop.image.ImageTransparency = math.clamp((u - 0.5) * 2, 0, 1)
			end
		elseif pop.age >= i.gone then
			pop.spot:Destroy()
			table.remove(pops, n)
		elseif pop.age >= i.hold then
			local grown = pop.across * 1.3
			pop.gui.Size = UDim2.fromScale(grown, grown)
			pop.image.ImageTransparency = 0.45
		end
	end
end

return ShotArt
