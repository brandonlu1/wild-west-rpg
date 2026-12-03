--[[
	EffectsHud (client)
	Confirmed hit markers, damage numbers, health bars, other players' shots.

	Architecture: A shot is fired.
	Network: listens to Results

	Two jobs. Bullets, impacts and other players' shots are always drawn
	here. What a HIT looks like depends on Shared.Tables.FeelTuning.style:
	  "feel"    handed to the Feel controller (the game-feel design doc)
	  "backup"  the first version, below, kept as it was (user, 2026-11-30:
	            "keep this hit animation as a backup")
	In "feel", your own tracer meeting a target is reported to Feel at once as
	a predicted hit, so the freeze, flash and hit marker don't wait for the
	server.

	The backup look (user, 2026-11-30: a number, a health bar with an
	impact frame, a small knockback, a white flash). The same handful of things
	action RPGs and hero shooters stack on every hit, all inside a fifth of a
	second, so one shot reads as an impact:

	  Number      the damage pops up at the point of impact: it starts small,
	              overshoots, settles, drifts up and to one side and fades. A
	              headshot is bigger, gold, and has a "!". Each one starts a
	              little off the last so a burst doesn't stack into one blob.
	  Flash       the target turns white for a few frames, then fades back.
	  Flinch      the target's body snaps back (the HitFlinch clip, played here
	              on its Animator). The small shove backward is real and comes
	              from the server (DamageChain, Entities knockback).
	  Health bar  appears over a target when it is hit and goes away a few
	              seconds after the last hit. The red fill drops at once; the
	              stretch just lost stays behind in white for a moment (the
	              impact frame), then drains down to meet it. The bar bumps in
	              size on each hit.
	  Hit marker  a small X at the crosshair, for your own hits only: white,
	              gold for a headshot, red for a knock-out.
	  Sparks      a burst at the point of impact; dust where a bullet meets the
	              world; a bigger puff on a knock-out.

	Also draws bullets: EffectsHud.bullet() flies a streak along the same path
	the server's bullet takes (Shared.Combat.Ballistics), and
	EffectsHud.muzzleFlash() puts a flash and smoke on the gun. WeaponController
	calls both for your own shots at once; other players' arrive as Results
	"shot". What they look like is in the ShotArt module inside this one.

	Results messages (from DamageChain, Projectiles and WeaponService):
	  { kind = "hit", target, damage, crit, position, direction, health, maxHealth, shooter, killed }
	  { kind = "impact", position, normal }
	  { kind = "shot", origin, velocity, drop, life, shooter (UserId?), model (an NPC shooter)?, flash? }
	      an NPC whose gun this device draws where the server can't know
	      exactly (Old Rattlebarrel's, at the end of a tail laid here) tells
	      EffectsHud.muzzleFrom where its muzzle is: the tracer leaves from
	      there, on the server's line, and no pistol flash goes with it (its
	      renderer draws the gun's own fire: SnakeBossRenderer Gunfire).
	      `flash` false: the tracer only (its Cloudburst's bullets coming down
	      out of the sky)
	  { kind = "shot", gun, origin, pellets = { velocity }, drop, life, size, shooter }
	      a long gun's (rifle, shotgun): one tracer per pellet and the
	      realistic flame and gunsmoke of LongGunArt (EffectsHud.longShot)

	To build:
	  [ ] Sounds: a hit tick, a heavier headshot, a knock-out (no audio yet)
	  [ ] Health bars in the quiet fight HUD layout (Interface page)
	  [ ] Pool the gui objects instead of making one per number
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Ballistics = require(ReplicatedStorage.Shared.Combat.Ballistics)
local FeelTuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Net = require(ReplicatedStorage.Shared.Net)
local VfxArt = require(ReplicatedStorage.Shared.Tables.VfxArt)
local LongGunArt = require(script.LongGunArt)
local ShotArt = require(script.ShotArt)

local MOST_PELLETS = 16 -- tracers drawn for one of someone else's long-gun shots
local MUZZLE_TRUST = 16 -- studs: a drawn muzzle further than this from where the server's shot left is ignored

local EffectsHud = {}

EffectsHud.Needs = { "Feel" }

local localPlayer = Players.LocalPlayer

-- Every number that shapes the feel, in one place.
local LOOK = {
	number = {
		seconds = 0.9, -- how long a number lives
		pop = 0.09, -- seconds to overshoot
		settle = 0.2, -- seconds to come back to size
		overshoot = 1.4,
		rise = 2.2, -- studs it drifts up
		drift = 0.9, -- studs it drifts to one side
		fadeAt = 0.5, -- seconds before it starts to fade
		size = 26,
		critSize = 38,
		color = Color3.fromRGB(255, 255, 255),
		critColor = Color3.fromRGB(255, 208, 74),
		killColor = Color3.fromRGB(255, 120, 96),
	},
	flash = { hold = 0.05, fade = 0.14 }, -- seconds fully white, then fading
	bar = {
		width = 170,
		hold = 0.35, -- seconds the white stretch stays before draining
		drain = 7, -- how fast it then drains (share of the gap a second)
		bump = 1.14, -- size on a hit
		linger = 6, -- seconds the bar stays after the last hit
		fill = Color3.fromRGB(206, 62, 50),
		chunk = Color3.fromRGB(255, 244, 222),
		back = Color3.fromRGB(30, 22, 16),
	},
	marker = { seconds = 0.14, killSeconds = 0.3, pop = 1.35 },
}

local playerGui: PlayerGui
local effects: Folder -- parts and attachments made here live in Workspace.Effects
local controllers

-- NPC model -> where its gun's muzzle is drawn on this device and the part it
-- rides (EffectsHud.muzzleFrom).
type MuzzleFinder = () -> (Vector3?, BasePart?)
local muzzles: { [Instance]: MuzzleFinder } = setmetatable({}, { __mode = "k" }) :: any

-- Bullets ------------------------------------------------------------------

type Bullet = {
	streak: ShotArt.Streak,
	origin: Vector3,
	velocity: Vector3,
	drop: number,
	age: number,
	life: number,
	params: RaycastParams,
	mine: string?, -- your own bullet: its hit weight, for predicting the hit
	stoppedAt: number?, -- seconds into its flight it hit something or ran out
	stop: Vector3?, -- and where
}
local bullets: { Bullet } = {}

local sparks -- defined below

-- Your own tracer has met something. If it is a target's hitbox (each carries
-- a link to its model), tell Feel at once.
local function predictHit(b: Bullet, result: RaycastResult, direction: Vector3)
	if b.mine == nil or FeelTuning.style ~= "feel" then
		return
	end
	local link = result.Instance:FindFirstChild("Model")
	local model = if link and link:IsA("ObjectValue") then link.Value else nil
	if model == nil or not model:IsA("Model") then
		return
	end
	local headshot = result.Instance.Name == "Head"
	sparks(result.Position, headshot, direction)
	controllers.Feel.onHit({
		target = model,
		weight = b.mine,
		point = result.Position,
		direction = direction,
		headshot = headshot,
		rank = model:GetAttribute("Rank"),
		mine = true,
		attacker = localPlayer.Character,
		predicted = true,
	})
end

-- Flies a streak from `origin` at `velocity`. `skip`: the shooter's character.
-- `mine`: for your own shot, its hit weight ("Gunshot", ...).
-- `flat`: the flat streak (ShotArt.streak), used for a Brand's shots.
function EffectsHud.bullet(
	origin: Vector3,
	velocity: Vector3,
	drop: number,
	life: number,
	skip: Instance?,
	mine: string?,
	flat: boolean?
)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = if skip then { skip, effects } else { effects }
	table.insert(bullets, {
		streak = ShotArt.streak(origin, flat),
		origin = origin,
		velocity = velocity,
		drop = drop,
		age = 0,
		life = life,
		params = params,
		mine = mine,
	})
end

-- A flash and a puff of smoke where a pistol goes off, the barrel pointing
-- along `direction`. `follow`: the pistol (or the shooter's root), which the
-- flash rides along with. `light` false: no blink of light with it.
function EffectsHud.muzzleFlash(position: Vector3, direction: Vector3, follow: BasePart?, light: boolean?)
	ShotArt.flash(position, direction, follow, light)
end

-- A long gun's shot (the rifle, the shotgun): the realistic flame and
-- gunsmoke of LongGunArt at `tip` (-Z out of the barrel). `size` 1 the
-- rifle, larger for the shotgun. The pistols keep muzzleFlash.
function EffectsHud.longShot(tip: CFrame, size: number, follow: BasePart?)
	LongGunArt.shot(tip, size, follow)
end

-- For an NPC whose gun this device draws somewhere the server can't know
-- exactly (Old Rattlebarrel's, at the end of a tail SnakeBossRenderer lays):
-- `find` gives the drawn muzzle and the part it rides, and that NPC's shots
-- (Results "shot" naming its model) start their tracer there, on the
-- server's line, not at the server's own muzzle a few studs off the drawn
-- gun (user, 2026-12-03: "its a bit glitchy with the gun tail, it keeps
-- like...spazzing and flashing all over the place"). They get no pistol
-- flash: whoever draws that gun draws its fire too (a full-auto gun's
-- flame, smoke and brass: SnakeBossRenderer Gunfire). Nil forgets it.
function EffectsHud.muzzleFrom(model: Instance, find: MuzzleFinder?)
	muzzles[model] = find
end

-- The folder effects parts live in (Workspace.Effects), for other controllers' art.
function EffectsHud.folder(): Instance
	return effects
end

local function updateBullets(dt: number)
	for i = #bullets, 1, -1 do
		local b = bullets[i]
		if b.stoppedAt == nil then
			local from = Ballistics.at(b.origin, b.velocity, b.drop, b.age)
			local age = math.min(b.age + dt, b.life)
			local to = Ballistics.at(b.origin, b.velocity, b.drop, age)
			local stretch = to - from
			local result = if stretch.Magnitude > 1e-4 then Workspace:Raycast(from, stretch, b.params) else nil
			if result then
				predictHit(b, result, stretch.Unit)
				-- Partway through this frame's step: when it got there.
				b.stoppedAt = b.age + (age - b.age) * (result.Position - from).Magnitude / stretch.Magnitude
				b.stop = result.Position
			elseif age >= b.life then
				b.stoppedAt = age
				b.stop = to
			end
			b.age = age
		else
			b.age += dt
		end
		-- The streak covers the last moment of the flight. Once the bullet has
		-- stopped, its front stays put and the tail runs on into it.
		local tailAge = math.max(0, b.age - ShotArt.STREAK_SECONDS)
		local stoppedAt = b.stoppedAt
		if stoppedAt and tailAge >= stoppedAt then
			ShotArt.removeStreak(b.streak)
			table.remove(bullets, i)
		else
			local front = b.stop or Ballistics.at(b.origin, b.velocity, b.drop, b.age)
			ShotArt.drawStreak(b.streak, Ballistics.at(b.origin, b.velocity, b.drop, tailAge), front, stoppedAt == nil)
		end
	end
end

-- Particles ----------------------------------------------------------------

local function burst(position: Vector3, configure: (ParticleEmitter) -> (), count: number, seconds: number)
	local attachment = Instance.new("Attachment")
	attachment.WorldPosition = position
	local emitter = Instance.new("ParticleEmitter")
	emitter.Rate = 0
	configure(emitter)
	emitter.Parent = attachment
	attachment.Parent = Workspace.Terrain
	emitter:Emit(count)
	Debris:AddItem(attachment, seconds)
end

-- A hit: the clean white slash (an X on a headshot, ShotArt.impact) along
-- the bullet's `direction`. The spray of small sparkles that used to fly off
-- it is gone (user, 2026-12-01: no small particles).
function sparks(position: Vector3, crit: boolean, direction: Vector3?)
	ShotArt.impact(position, crit, direction)
end

-- Dust: the drawn smoke cloud (VfxArt) tinted sand, unlit so it keeps its
-- flat drawn colours. It swells, then shrinks away rather than fading.
local function dust(position: Vector3, count: number, size: number)
	burst(position, function(e)
		e.Texture = VfxArt.smokePuff
		e.Color = ColorSequence.new(Color3.fromRGB(222, 190, 140))
		e.LightInfluence = 0
		e.Transparency = NumberSequence.new(0)
		e.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, size * 0.35),
			NumberSequenceKeypoint.new(0.35, size),
			NumberSequenceKeypoint.new(1, 0),
		})
		e.Rotation = NumberRange.new(0, 360)
		e.RotSpeed = NumberRange.new(-30, 30)
		e.Lifetime = NumberRange.new(0.35, 0.6)
		e.Speed = NumberRange.new(2, 7)
		e.SpreadAngle = Vector2.new(180, 180)
		e.Drag = 6
	end, count, 1)
end

-- Damage numbers -----------------------------------------------------------

type Number = {
	gui: BillboardGui,
	label: TextLabel,
	stroke: UIStroke,
	scale: UIScale,
	holder: Attachment,
	age: number,
	side: number,
	start: Vector3,
}
local numbers: { Number } = {}
local nextSide = 1

local function commas(n: number): string
	local digits = string.format("%d", math.floor(n + 0.5))
	local out = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return if out:sub(1, 1) == "," then out:sub(2) else out
end

local function showNumber(position: Vector3, damage: number, crit: boolean, killed: boolean)
	local N = LOOK.number
	local holder = Instance.new("Attachment")
	holder.WorldPosition = position
	holder.Parent = Workspace.Terrain

	local gui = Instance.new("BillboardGui")
	gui.Name = "DamageNumber"
	gui.Adornee = holder
	gui.Size = UDim2.fromOffset(260, 80)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.MaxDistance = 300
	gui.ResetOnSpawn = false

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBlack
	label.Text = commas(damage) .. (if crit then "!" else "")
	label.TextSize = if crit then N.critSize else N.size
	label.TextColor3 = if killed then N.killColor elseif crit then N.critColor else N.color
	label.Parent = gui
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(26, 18, 12)
	stroke.Thickness = if crit then 3 else 2
	stroke.Parent = label
	local scale = Instance.new("UIScale")
	scale.Scale = 0.4
	scale.Parent = label
	gui.Parent = playerGui

	-- Each number starts a little to one side of the last and drifts that way.
	nextSide = -nextSide
	local start = Vector3.new(nextSide * (0.25 + math.random() * 0.5), 0.2 + math.random() * 0.4, 0)
	gui.StudsOffsetWorldSpace = start
	table.insert(numbers, {
		gui = gui,
		label = label,
		stroke = stroke,
		scale = scale,
		holder = holder,
		age = 0,
		side = nextSide,
		start = start,
	})
end

local function updateNumbers(dt: number)
	local N = LOOK.number
	for i = #numbers, 1, -1 do
		local n = numbers[i]
		n.age += dt
		local t = n.age
		if t >= N.seconds then
			n.gui:Destroy()
			n.holder:Destroy()
			table.remove(numbers, i)
			continue
		end
		-- Size: small, overshoot, settle.
		local size
		if t < N.pop then
			size = 0.4 + (N.overshoot - 0.4) * (t / N.pop)
		elseif t < N.settle then
			size = N.overshoot + (1 - N.overshoot) * ((t - N.pop) / (N.settle - N.pop))
		else
			size = 1
		end
		n.scale.Scale = size
		-- Path: quick at first, then easing off.
		local travel = 1 - (1 - t / N.seconds) ^ 2
		n.gui.StudsOffsetWorldSpace = n.start + Vector3.new(n.side * N.drift * travel, N.rise * travel, 0)
		local fade = math.clamp((t - N.fadeAt) / (N.seconds - N.fadeAt), 0, 1)
		n.label.TextTransparency = fade
		n.stroke.Transparency = fade
	end
end

-- White flash --------------------------------------------------------------

local flashes: { [Model]: { highlight: Highlight, age: number } } = {}

local function flash(model: Model)
	local f = flashes[model]
	if f == nil then
		local highlight = Instance.new("Highlight")
		highlight.Name = "HitFlash"
		highlight.Adornee = model
		highlight.FillColor = Color3.new(1, 1, 1)
		highlight.OutlineTransparency = 1
		highlight.DepthMode = Enum.HighlightDepthMode.Occluded
		highlight.Parent = effects
		f = { highlight = highlight, age = 0 }
		flashes[model] = f
	end
	f.age = 0
	f.highlight.FillTransparency = 0
	f.highlight.Enabled = true
end

local function updateFlashes(dt: number)
	local F = LOOK.flash
	for model, f in flashes do
		if model.Parent == nil then
			f.highlight:Destroy()
			flashes[model] = nil
		elseif f.highlight.Enabled then
			f.age += dt
			local fade = math.clamp((f.age - F.hold) / F.fade, 0, 1)
			f.highlight.FillTransparency = fade
			if fade >= 1 then
				f.highlight.Enabled = false
			end
		end
	end
end

-- Flinch -------------------------------------------------------------------

local flinchTracks: { [Model]: AnimationTrack } = setmetatable({}, { __mode = "k" }) :: any
local flinchAnimation: Animation? = nil

local function flinch(model: Model)
	local clip = (Movement.Config.Library :: any).hitFlinch
	if clip == nil then
		return
	end
	local track = flinchTracks[model]
	if track == nil then
		local animator = model:FindFirstChildWhichIsA("Animator", true)
		if animator == nil then
			return
		end
		if flinchAnimation == nil then
			flinchAnimation = Instance.new("Animation")
			flinchAnimation.AnimationId = "rbxassetid://" .. clip.id
		end
		track = animator:LoadAnimation(flinchAnimation :: Animation)
		track.Priority = Enum.AnimationPriority.Action
		track.Looped = false
		flinchTracks[model] = track
	end
	track:Play(0.03)
	track.TimePosition = 0
end

-- Health bars --------------------------------------------------------------

type Bar = {
	gui: BillboardGui,
	scale: UIScale,
	fill: Frame,
	chunk: Frame,
	text: TextLabel,
	shown: number, -- the fill, as a share of the bar
	trail: number, -- the white stretch's far end
	holdFor: number,
	bump: number,
	hideIn: number,
}
local bars: { [Model]: Bar } = {}

local function frame(name: string, color: Color3, parent: Instance, zIndex: number): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Size = UDim2.fromScale(1, 1)
	f.ZIndex = zIndex
	f.Parent = parent
	return f
end

local function makeBar(model: Model): Bar?
	local anchor = model:FindFirstChild("Head") or model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
	if anchor == nil then
		return nil
	end
	local B = LOOK.bar
	local gui = Instance.new("BillboardGui")
	gui.Name = "HealthBar"
	gui.Adornee = anchor
	gui.Size = UDim2.fromOffset(B.width + 40, 56)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 2.1, 0)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.MaxDistance = 160
	gui.ResetOnSpawn = false

	local root = Instance.new("Frame")
	root.BackgroundTransparency = 1
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.fromScale(0.5, 0.5)
	root.Size = UDim2.fromOffset(B.width, 46)
	root.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = root

	local function label(name: string, y: number, height: number, size: number): TextLabel
		local l = Instance.new("TextLabel")
		l.Name = name
		l.BackgroundTransparency = 1
		l.Position = UDim2.fromOffset(0, y)
		l.Size = UDim2.new(1, 0, 0, height)
		l.Font = Enum.Font.GothamBold
		l.TextSize = size
		l.TextColor3 = Color3.fromRGB(245, 232, 210)
		l.Parent = root
		local stroke = Instance.new("UIStroke")
		stroke.Color = B.back
		stroke.Thickness = 1.5
		stroke.Parent = l
		return l
	end
	local name = label("Name", 0, 16, 14)
	local level = model:GetAttribute("Level")
	name.Text = (model:GetAttribute("EntityName") or model.Name) .. (if level then "  Lv " .. tostring(level) else "")

	local back = frame("Back", B.back, root, 1)
	back.Position = UDim2.fromOffset(0, 18)
	back.Size = UDim2.new(1, 0, 0, 12)
	local stroke = Instance.new("UIStroke")
	stroke.Color = B.back
	stroke.Thickness = 2
	stroke.Parent = back
	local chunk = frame("Chunk", B.chunk, back, 2)
	local fill = frame("Fill", B.fill, back, 3)

	local text = label("Health", 32, 14, 11)
	gui.Parent = playerGui
	return {
		gui = gui,
		scale = scale,
		fill = fill,
		chunk = chunk,
		text = text,
		shown = 1,
		trail = 1,
		holdFor = 0,
		bump = 1,
		hideIn = 0,
	}
end

local function hitBar(model: Model, health: number, maxHealth: number)
	local bar = bars[model]
	if bar == nil then
		bar = makeBar(model)
		if bar == nil then
			return
		end
		bars[model] = bar
		local before = (model:GetAttribute("Health") :: number?) or maxHealth
		bar.shown = math.clamp(math.max(before, health) / maxHealth, 0, 1)
		bar.trail = bar.shown
	end
	local B = LOOK.bar
	-- The stretch just lost stays behind in white; the fill drops at once.
	bar.trail = math.max(bar.trail, bar.shown)
	bar.shown = math.clamp(health / maxHealth, 0, 1)
	bar.holdFor = B.hold
	bar.bump = B.bump
	bar.hideIn = B.linger
	bar.gui.Enabled = true
	bar.text.Text = commas(health) .. " / " .. commas(maxHealth)
end

local function updateBars(dt: number)
	local B = LOOK.bar
	for model, bar in bars do
		if model.Parent == nil then
			bar.gui:Destroy()
			bars[model] = nil
			continue
		end
		if not bar.gui.Enabled then
			continue
		end
		-- Follow the real health too, so a target that comes back refills.
		local health = model:GetAttribute("Health") :: number?
		local maxHealth = model:GetAttribute("MaxHealth") :: number?
		if health and maxHealth and maxHealth > 0 then
			local share = math.clamp(health / maxHealth, 0, 1)
			if share > bar.shown then
				bar.shown = share
				bar.trail = share
				bar.text.Text = commas(health) .. " / " .. commas(maxHealth)
			end
		end
		bar.holdFor = math.max(0, bar.holdFor - dt)
		if bar.holdFor <= 0 and bar.trail > bar.shown then
			bar.trail = math.max(bar.shown, bar.trail - math.max(0.02, bar.trail - bar.shown) * B.drain * dt)
		end
		bar.bump += (1 - bar.bump) * math.min(1, dt * 14)
		bar.scale.Scale = bar.bump
		bar.fill.Size = UDim2.fromScale(bar.shown, 1)
		bar.chunk.Size = UDim2.fromScale(bar.trail, 1)
		bar.hideIn -= dt
		if bar.hideIn <= 0 then
			bar.gui.Enabled = false
		end
	end
end

-- Hit marker ---------------------------------------------------------------

local marker: { root: Frame, scale: UIScale, bars: { Frame }, left: number, total: number }? = nil

local function makeMarker()
	local gui = Instance.new("ScreenGui")
	gui.Name = "HitMarker"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 6
	local root = Instance.new("Frame")
	root.Name = "Root"
	root.BackgroundTransparency = 1
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.fromScale(0.5, 0.5)
	root.Size = UDim2.fromOffset(44, 44)
	root.Visible = false
	root.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = root
	local pieces = {}
	for _, corner in { Vector2.new(-1, -1), Vector2.new(1, -1), Vector2.new(-1, 1), Vector2.new(1, 1) } do
		local bar = Instance.new("Frame")
		bar.AnchorPoint = Vector2.new(0.5, 0.5)
		bar.Position = UDim2.new(0.5, corner.X * 11, 0.5, corner.Y * 11)
		bar.Size = UDim2.fromOffset(11, 3)
		bar.Rotation = if corner.X * corner.Y > 0 then 45 else -45
		bar.BorderSizePixel = 0
		bar.Parent = root
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(26, 18, 12)
		stroke.Thickness = 1
		stroke.Parent = bar
		table.insert(pieces, bar)
	end
	gui.Parent = playerGui
	marker = { root = root, scale = scale, bars = pieces, left = 0, total = 1 }
end

local function showMarker(crit: boolean, killed: boolean)
	if marker == nil then
		return
	end
	local color = if killed then LOOK.number.killColor elseif crit then LOOK.number.critColor else LOOK.number.color
	for _, bar in marker.bars do
		bar.BackgroundColor3 = color
	end
	marker.total = if killed then LOOK.marker.killSeconds else LOOK.marker.seconds
	marker.left = marker.total
	marker.root.Visible = true
end

local function updateMarker(dt: number)
	if marker == nil or not marker.root.Visible then
		return
	end
	marker.left -= dt
	if marker.left <= 0 then
		marker.root.Visible = false
		return
	end
	-- Starts big and snaps in.
	marker.scale.Scale = 1 + (LOOK.marker.pop - 1) * (marker.left / marker.total) ^ 2
end

-- Results ------------------------------------------------------------------

local function onResult(result: any)
	if typeof(result) ~= "table" then
		return
	end
	if result.kind == "hit" then
		local model = result.target
		if typeof(model) ~= "Instance" or not model:IsA("Model") then
			return -- not streamed in on this device
		end
		if FeelTuning.style == "feel" then
			local shooter = if result.shooter then Players:GetPlayerByUserId(result.shooter) else nil
			local fresh = controllers.Feel.onHit({
				target = model,
				weight = result.weight or "Gunshot",
				point = result.position,
				direction = result.direction,
				damage = result.damage,
				headshot = result.crit,
				knockout = result.killed,
				rank = result.rank,
				mine = result.shooter == localPlayer.UserId,
				attacker = shooter and shooter.Character,
				predicted = false,
				health = result.health,
				maxHealth = result.maxHealth,
			})
			if fresh then
				sparks(result.position, result.crit, result.direction) -- a predicted hit has already had its sparks
			end
			if result.killed then
				dust(model:GetPivot().Position, 26, 6)
			end
			return
		end
		-- The backup look.
		flash(model)
		flinch(model)
		showNumber(result.position, result.damage, result.crit, result.killed)
		hitBar(model, result.health, result.maxHealth)
		sparks(result.position, result.crit, result.direction)
		if result.shooter == localPlayer.UserId then
			showMarker(result.crit, result.killed)
		end
		if result.killed then
			dust(model:GetPivot().Position, 26, 6)
		end
	elseif result.kind == "impact" then
		dust(result.position, 5, 1.6)
	elseif result.kind == "shot" then
		-- A player's shot names the player; an NPC's (Gunslingers) sends its model.
		local shooter = if result.shooter then Players:GetPlayerByUserId(result.shooter) else nil
		local character = (shooter and shooter.Character) or result.model
		if typeof(result.pellets) == "table" then
			-- A long gun's: a tracer per pellet, the flame and smoke at the
			-- barrel of the gun in their hands (LongGunProp), else at the origin.
			for index, velocity in result.pellets do
				if index > MOST_PELLETS then
					break
				end
				if typeof(velocity) == "Vector3" then
					EffectsHud.bullet(result.origin, velocity, result.drop, result.life, character)
				end
			end
			local tip = if typeof(character) == "Instance" and character:IsA("Model")
				then Movement.LongGunProp.tip(character)
				else nil
			local first = result.pellets[1]
			local along = if typeof(first) == "Vector3" and first.Magnitude > 0 then first.Unit else Vector3.zAxis
			EffectsHud.longShot(tip or CFrame.lookAt(result.origin, result.origin + along), result.size or 1)
			return
		end
		-- The server starts every bullet at one spot by the shooter's right
		-- hand (Ballistics.MUZZLE), so that is where their flash goes; an NPC
		-- whose gun is drawn here somewhere else (muzzleFrom) shoots from that.
		local origin: Vector3 = result.origin
		local follow: BasePart? = nil
		local find = if typeof(result.model) == "Instance" then muzzles[result.model] else nil
		if find then
			local ok, drawn, part = pcall(find)
			if ok and typeof(drawn) == "Vector3" and (drawn - origin).Magnitude <= MUZZLE_TRUST then
				origin = drawn
				follow = if typeof(part) == "Instance" and part:IsA("BasePart") then part else nil
			end
		end
		EffectsHud.bullet(origin, result.velocity, result.drop, result.life, character)
		if result.flash ~= false and find == nil then
			local root = character and character:FindFirstChild("HumanoidRootPart")
			EffectsHud.muzzleFlash(origin, result.velocity, follow or (if root and root:IsA("BasePart") then root else nil))
		end
	end
end

function EffectsHud.init(registry)
	controllers = registry
end

function EffectsHud.start()
	playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
	effects = Instance.new("Folder")
	effects.Name = "Effects"
	effects.Parent = Workspace
	ShotArt.setFolder(effects)
	LongGunArt.setFolder(effects)
	ShotArt.preload()
	if FeelTuning.style ~= "feel" then
		makeMarker() -- the backup look's hit marker; Feel has its own
	end
	Net.listen("Results", onResult)
	RunService.RenderStepped:Connect(function(dt)
		updateBullets(dt)
		ShotArt.update(dt)
		updateNumbers(dt)
		updateFlashes(dt)
		updateBars(dt)
		updateMarker(dt)
	end)
end

return EffectsHud
