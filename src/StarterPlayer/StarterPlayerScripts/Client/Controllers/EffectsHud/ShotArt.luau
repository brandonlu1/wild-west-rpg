--!strict
--[[
	EffectsHud.ShotArt: what a gunshot looks like. The user (2026-11-30):
	bullets as "streams that come out of guns like a trail", and "some flash
	on the guns when it fires".

	Built to the Anime look page of the design: shapes that look drawn
	rather than simulated, "hold, then snap" timing, and nothing big on an
	ordinary shot (the spectacle is saved for finishers and Legendary Brands).

	  Streak  a Beam from where the bullet was a moment ago to where it is
	          now: a white-hot point at the front, tapering to amber and then
	          clear at the back. It grows out of the muzzle, so it reads as a
	          stream leaving the gun, and when the bullet stops the tail runs
	          on into the impact before it goes. Long enough to show where a
	          shot came from and which way it is falling, so a target can see
	          it and dodge; short enough to read as a bullet, not a laser.
	  Flash   a star at the barrel's tip: a white-hot core and flame with
	          amber points around it, turned at random each shot. Full size
	          for two frames, one more frame bigger and see-through, then gone.
	          It rides along with the gun. A blink of light goes with it,
	          left out when flash reduction is on.
	  Smoke   a few drawn puffs (flat circles with a thin outline, not lit by
	          the scene) that pop out of the flash as it goes, swell, drift
	          forward and up, then shrink away. Shrinking rather than fading
	          is what makes smoke read as drawn. Black powder smokes: a
	          Western touch.

	Checked in Edit on 2026-11-30 against a sand wall and the sky, side on
	and from behind the shoulder. Ball-shaped puffs came out blue from the
	sky's light (like soap bubbles) and the engine's smoke texture was too
	faint to see, hence the flat circles. A streak that glows fully washes to
	white and nearly vanishes against a bright sky, hence the low glow.

	Tracer colours are sold as a cosmetic (Tools and weapons page): a colour
	set is one row of COLOURS. Every shot uses TRACER until cosmetics exist.

	EffectsHud makes these, and calls ShotArt.update every frame.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local FeelTuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)

local ShotArt = {}

local FRAME = 1 / 60

ShotArt.COLOURS = {
	Brass = {
		hot = Color3.fromRGB(255, 250, 232), -- the streak's tip; the flash's core and flame
		gold = Color3.fromRGB(255, 196, 80), -- the streak's body
		warm = Color3.fromRGB(255, 100, 16), -- the streak's tail; the flash's points (Neon pales it to orange)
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
	},
	flash = {
		hold = 2.5 * FRAME, -- full size this long
		gone = 4 * FRAME, -- then a bigger, see-through frame, then it snaps off
		grow = 1.3, -- size on that last frame
		fade = 0.45, -- see-through on that last frame
		core = 0.42, -- the ball at the barrel's tip
		flame = 1.2, -- studs the flame reaches forward (give or take 15% a shot)
		flameWidth = 0.32,
		points = 4, -- amber points around the flame
		pointLength = 0.6,
		pointWidth = 0.17,
		pointTilt = 38, -- degrees the points lean forward, from square to the barrel
		brightness = 3,
		range = 9,
	},
	smoke = {
		puffs = 4,
		fill = Color3.fromRGB(246, 241, 230),
		ink = Color3.fromRGB(176, 164, 146), -- the outline
		inkWidth = 1.5, -- pixels
		smallest = 0.42, -- studs across at its biggest, from smallest to biggest
		biggest = 0.7,
		start = 0.4, -- share of that size it appears at
		swell = 0.35, -- share of its life spent swelling; it shrinks away after
		seconds = 0.5, -- give or take 20%
		stagger = 0.015, -- seconds between one puff and the next
		forward = 3.5, -- studs a second along the barrel at first, slowing fast
		rise = 1.4, -- studs a second up
	},
}
ShotArt.LOOK = LOOK

local rng = Random.new()
local folder: Instance = Workspace -- EffectsHud's Workspace.Effects (setFolder)

function ShotArt.setFolder(effects: Instance)
	folder = effects
end

local function piece(size: Vector3, color: Color3, material: Enum.Material): Part
	local part = Instance.new("Part")
	part.Size = size
	part.Color = color
	part.Material = material
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	return part
end

local function ball(across: number, color: Color3, material: Enum.Material): Part
	local part = piece(Vector3.one * across, color, material)
	part.Shape = Enum.PartType.Ball
	return part
end

-- A glowing ellipsoid `length` long down its own Z.
local function spike(width: number, length: number, color: Color3): Part
	local part = piece(Vector3.new(width, width, length), color, Enum.Material.Neon)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = part
	return part
end

-- Streaks --------------------------------------------------------------------

export type Streak = { back: Attachment, front: Attachment, beam: Beam, head: Part }

-- A new streak, both ends at `at` (the muzzle).
function ShotArt.streak(at: Vector3): Streak
	local colours = ShotArt.COLOURS[TRACER]
	local back = Instance.new("Attachment")
	back.Name = "StreakBack"
	back.Position = at -- Terrain sits at the origin, so this is the world position
	back.Parent = Workspace.Terrain
	local front = Instance.new("Attachment")
	front.Name = "StreakFront"
	front.Position = at
	front.Parent = Workspace.Terrain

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
	beam.Parent = folder

	local head = ball(LOOK.streak.head, colours.hot, Enum.Material.Neon)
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

type Flash = { model: Model, follow: BasePart?, offset: CFrame, age: number, faded: boolean }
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

-- The flash as it looks at the start, pointing down -Z from the origin; each
-- shot gets a copy.
local template: Model? = nil
local function flashTemplate(): Model
	if template then
		return template
	end
	local f = LOOK.flash
	local colours = ShotArt.COLOURS[TRACER]
	local model = Instance.new("Model")
	model.Name = "MuzzleFlash"

	local core = ball(f.core, colours.hot, Enum.Material.Neon)
	core.Name = "Core"
	core.CFrame = CFrame.identity
	core.Parent = model
	model.PrimaryPart = core

	local flame = spike(f.flameWidth, f.flame, colours.hot)
	flame.Name = "Flame"
	flame.CFrame = CFrame.new(0, 0, -f.flame / 2)
	flame.Parent = model

	for i = 1, f.points do
		local point = spike(f.pointWidth, f.pointLength, colours.warm)
		point.Name = "Point"
		-- Round the barrel, leaning forward by pointTilt; the base sits at the core.
		point.CFrame = CFrame.Angles(0, 0, 2 * math.pi * (i - 1) / f.points)
			* CFrame.Angles(math.rad(90 - f.pointTilt), 0, 0)
			* CFrame.new(0, 0, -f.pointLength / 2)
		point.Parent = model
	end

	local light = Instance.new("PointLight")
	light.Color = colours.warm
	light.Brightness = f.brightness
	light.Range = f.range
	light.Shadows = false
	light.Parent = core

	template = model
	return model
end

-- One drawn puff: a flat circle with an outline on a billboard, unlit so the
-- sky can't tint it. Its attachment lives in Terrain (which sits at the
-- origin, so its Position is its world position).
local puffTemplate: Attachment? = nil
local function newPuff(): Attachment
	if puffTemplate == nil then
		local s = LOOK.smoke
		local spot = Instance.new("Attachment")
		spot.Name = "Smoke"
		local gui = Instance.new("BillboardGui")
		gui.Name = "Puff"
		gui.LightInfluence = 0
		gui.AlwaysOnTop = false
		gui.Enabled = false
		gui.Parent = spot
		local circle = Instance.new("Frame")
		circle.Size = UDim2.fromScale(1, 1)
		circle.BackgroundColor3 = s.fill
		circle.BorderSizePixel = 0
		circle.Parent = gui
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = circle
		local ink = Instance.new("UIStroke")
		ink.Color = s.ink
		ink.Thickness = s.inkWidth
		ink.Parent = circle
		puffTemplate = spot
	end
	return (puffTemplate :: Attachment):Clone()
end

-- The puffs come out of the flash as it goes, one after another.
local function smoke(position: Vector3, direction: Vector3)
	local s = LOOK.smoke
	for i = 1, s.puffs do
		local spot = newPuff()
		local from = position
			+ direction * (0.2 + 0.3 * (i - 1))
			+ Vector3.new(rng:NextNumber(-0.08, 0.08), 0.05 * i, rng:NextNumber(-0.08, 0.08))
		spot.Position = from
		spot.Parent = Workspace.Terrain
		table.insert(puffs, {
			spot = spot,
			gui = spot:FindFirstChildOfClass("BillboardGui") :: BillboardGui,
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

-- A flash and smoke at `position`, the barrel pointing along `direction`.
-- With `follow` (the pistol, or the shooter's root) the flash keeps its place
-- on that part while it lasts; the smoke stays where it was made.
function ShotArt.flash(position: Vector3, direction: Vector3, follow: BasePart?)
	if direction.Magnitude < 1e-4 then
		return
	end
	direction = direction.Unit
	local at = CFrame.lookAt(position, position + direction) * CFrame.Angles(0, 0, rng:NextNumber() * 2 * math.pi)

	local model = flashTemplate():Clone()
	local flame = model:FindFirstChild("Flame") :: Part
	local length = LOOK.flash.flame * rng:NextNumber(0.85, 1.15)
	flame.Size = Vector3.new(flame.Size.X, flame.Size.Y, length)
	flame.CFrame = CFrame.new(0, 0, -length / 2)
	if FeelTuning.settings.flashReduction then
		local light = (model.PrimaryPart :: Part):FindFirstChildOfClass("PointLight")
		if light then
			light:Destroy()
		end
	end
	model:PivotTo(at)
	model.Parent = folder
	table.insert(flashes, {
		model = model,
		follow = follow,
		offset = if follow then follow.CFrame:ToObjectSpace(at) else at,
		age = 0,
		faded = false,
	})
	smoke(position, direction)
end

-- Every frame, from EffectsHud.
function ShotArt.update(dt: number)
	local f = LOOK.flash
	for i = #flashes, 1, -1 do
		local flash = flashes[i]
		flash.age += dt
		local follow = flash.follow
		if flash.age >= f.gone or (follow and follow.Parent == nil) then
			flash.model:Destroy()
			table.remove(flashes, i)
		else
			if flash.age >= f.hold and not flash.faded then
				flash.faded = true
				flash.model:ScaleTo(f.grow)
				for _, part in flash.model:GetChildren() do
					if part:IsA("BasePart") then
						part.Transparency = f.fade
					end
				end
				local light = (flash.model.PrimaryPart :: Part):FindFirstChildOfClass("PointLight")
				if light then
					light.Enabled = false
				end
			end
			flash.model:PivotTo(if follow then follow.CFrame * flash.offset else flash.offset)
		end
	end

	local s = LOOK.smoke
	for i = #puffs, 1, -1 do
		local puff = puffs[i]
		puff.age += dt
		local u = puff.age / puff.life
		if u >= 1 then
			puff.spot:Destroy()
			table.remove(puffs, i)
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
end

return ShotArt
