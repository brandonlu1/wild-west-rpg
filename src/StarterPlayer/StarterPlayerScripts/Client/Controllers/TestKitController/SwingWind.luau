--[[
	TestKitController.SwingWind: the wind a swing throws. Every number and
	clip timing is in Shared.Tables.SwingWind; the slash itself is the drawn
	flipbook of SwingSlash (the YorusDevs way), the rest are the Blender
	meshes of VfxArt.MODELS.swingWind (tools/vfx/swing_wind.py), placed by
	their boxes in Shared.Tables.SwingWindMesh.

	Every piece follows THE WIND RULES written at the top of
	Shared.Tables.SwingWind: air goes the way the thing that pushed it went,
	and nothing turns unless the move turns. Each hit names its kind of push:
	  cut     the drawn slash in the swing's own plane (found from the blade
	          tip's path just before the hit), its head riding the blade,
	          with a few thin wind lines round it
	  spin    the cut's slash, and a swirl at blade height turning with the body
	  thrust  a cone of straight streaks and rings travelling out along it
	  rise    the cut's slash in the upright plane and a cone upward
	  bite    a small slash, dust thrown back out of the bite
	Every swing is heard and felt (rule 8): a sound at the blade, this
	player's camera kicked the way their swing went, and on the ground the
	sand stirred at the feet.
	  plunge  a blade into the ground, kept low (rule 7): a dust crown splashing
	          out and sinking back, dust rolling out along the ground, thin
	          streaks and a torn ring running out flat, rocks thrown low, a
	          cracked mark that stays a moment, a camera shake
	  landing the whole body coming down: a bigger plunge
	  chop    a cut, then a plunge
	No sparkles (user, 2026-12-05: "get rid of the sparkles").

	Driven by the TestKitController each frame:
	  SwingWind.animate(dt)   moves the pieces already out
	  SwingWind.follow(dt, swinger, clip, t, last)   the clip playing: t is its
	        time now, last its time the frame before (t < last when a looping
	        clip wrapped)
	  SwingWind.landed(swinger, clip)   an air move just ended on the ground
	  SwingWind.clear()   no swing any more

	swinger = { character, root, props (name -> prop Model, pivot = grip),
	            grip (side "Right" | "Left") -> CFrame? }

	Everything here is this client's own, like the rest of the TestKit. Until
	ArtService has loaded the meshes (ReplicatedStorage.Art.swingWind) hits
	draw only their dust and rings.
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Controllers = script.Parent.Parent
local CameraShake = require(Controllers.Feel.CameraShake)
local LegendFx = require(Controllers.BrandController.LegendFx)
local SwingSlash = require(script.Parent.SwingSlash)
local JudgeFxMesh = require(ReplicatedStorage.Shared.Tables.JudgeFxMesh)
local SwingWindMesh = require(ReplicatedStorage.Shared.Tables.SwingWindMesh)
local TestKit = require(ReplicatedStorage.Shared.Tables.TestKit)
local Tuning = require(ReplicatedStorage.Shared.Tables.SwingWind)
local VfxArt = require(ReplicatedStorage.Shared.Tables.VfxArt)

local SwingWind = {}

export type Swinger = {
	character: Model,
	root: BasePart,
	props: { [string]: Model },
	grip: (side: string) -> CFrame?,
}

local UP = Vector3.yAxis
local TAU = math.pi * 2
local ART = "swingWind" -- ReplicatedStorage.Art folder (VfxArt.MODELS key)
local ROCK_FOLDER = "boulder" -- ArtService folder holding Rock1..3
local ROCK_NAMES = { "Rock1", "Rock2", "Rock3" }
local CRACKS_FOLDER = "judgeFx" -- the Judge's landing cracks (JudgeFxMesh.Cracks)
local ROLL_LIFT = 3 -- studs a second squared: rolling dust rises as it grows, so its bottom stays on the ground
local GROUND_SEARCH = 30 -- studs down from a hit to look for the ground
local STROKES = { "Stroke1", "Stroke2", "Stroke3" } -- the thin wind lines round the slash
local PALE_EVERY = 3 -- every third thin line is pale blue, the rest white
local LINE_LIFE = { 0.85, 1.2 } -- a thin line's seconds, as shares of the slash's
local FOOT_REACH = 4 -- studs from the root down to the ground for the feet to be on it
local SOUND_NEAR, SOUND_FAR = 25, 220 -- studs: full volume within NEAR, silent past FAR
local SOUND_KEEP = 4 -- seconds a sound's holder is kept

local random = Random.new()

-- A moving piece: grows from k0 to k1 (fast, then settling), turns about
-- its own Y by spin a second plus `sweep` eased in, holds its look
-- until Tuning.CUT of its life and is then cut away; `pinch` also flattens
-- it (Y) as it goes.
type Piece = {
	part: BasePart,
	name: string,
	origin: CFrame,
	k0: Vector3,
	k1: Vector3,
	life: number,
	delay: number,
	age: number,
	spin: number,
	sweep: number,
	look: number,
	pinch: boolean,
}

local pieces: { Piece } = {}
-- The blade tip's recent positions from the swinger's root, by clip time,
-- reaching back Tuning.WAY_WINDOW.
type TipSample = { t: number, at: Vector3 }
local history: { TipSample } = {}
local historyClip: string? = nil -- the clip the samples are from
local rocks: { any } = {}

local function folder(): Folder
	local existing = Workspace:FindFirstChild("SwingWindLocal")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local f = Instance.new("Folder")
	f.Name = "SwingWindLocal"
	f.Parent = Workspace
	return f
end

-- Where the blade is: its base and tip in the world, or nil while it isn't
-- out (a prop not in the hand, a fist with no hand).
local function bladeOf(swinger: Swinger, entry: Tuning.Clip): (Vector3?, Vector3?)
	if entry.blade == "fist" then
		local grip = swinger.grip(entry.hand or "Right")
		if grip == nil then
			return nil, nil
		end
		return grip * Tuning.FIST.base, grip * Tuning.FIST.tip
	end
	local model = swinger.props[entry.blade]
	local shape = TestKit.props[entry.blade]
	if model == nil or model.Parent == nil or shape == nil then
		return nil, nil
	end
	local pivot = model:GetPivot()
	local tip = Vector3.new(shape.tip[1], shape.tip[2], shape.tip[3])
	return pivot * (tip * Tuning.BASE), pivot * tip
end

local function crossed(at: number, last: number, t: number): boolean
	if t >= last then
		return at > last and at <= t
	end
	return at > last or at <= t -- a looping clip wrapped
end

-- The ground under a point, past characters, effects and the swinger's own
-- props (a knife stuck in the ground would otherwise be found first and the
-- ground pieces would hover at its height).
local function groundBelow(swinger: Swinger, at: Vector3): Vector3?
	local params = LegendFx.groundParams()
	local skip: { Instance } = { folder() }
	for _, model in swinger.props do
		table.insert(skip, model)
	end
	params:AddToFilter(skip)
	local hit = Workspace:Raycast(at + UP * 3, -UP * GROUND_SEARCH, params)
	return hit and hit.Position
end

-- Pieces ------------------------------------------------------------------------

local function place(part: BasePart, name: string, origin: CFrame, k: Vector3)
	local box = SwingWindMesh[name]
	part.Size = box.size * k
	part.CFrame = origin * CFrame.new(box.middle * k)
end

type PieceOptions = {
	colour: Color3,
	material: Enum.Material?, -- Tuning.MATERIAL.wind (Neon) unless given
	look: number,
	delay: number?,
	spin: number?,
	sweep: number?,
	pinch: boolean?,
}

local function spawnPiece(name: string, origin: CFrame, k0: Vector3, k1: Vector3, life: number, o: PieceOptions)
	local part = LegendFx.mesh(ART, name)
	if part == nil then
		return
	end
	local delay = o.delay or 0
	part.Material = o.material or Tuning.MATERIAL.wind
	part.Color = o.colour
	part.Transparency = if delay > 0 then 1 else o.look
	place(part, name, origin, k0)
	part.Parent = folder()
	table.insert(pieces, {
		part = part,
		name = name,
		origin = origin,
		k0 = k0,
		k1 = k1,
		life = life,
		delay = delay,
		age = 0,
		spin = o.spin or 0,
		sweep = o.sweep or 0,
		look = o.look,
		pinch = o.pinch == true,
	})
end

-- The swing's plane round the chest: a frame with its -Z at the blade's tip
-- and the swing going its -X (so a turn about its Y goes the way the blade
-- went), and how far out the tip is. Nil for a straight push: no plane.
local function swingFrame(swinger: Swinger, tip: Vector3, way: Vector3): (CFrame?, number)
	local centre = swinger.root.Position + UP * Tuning.CHEST
	local r = tip - centre
	local normal = r:Cross(way)
	if normal.Magnitude < 1e-3 then
		return nil, 0
	end
	normal = normal.Unit
	local flat = r - normal * r:Dot(normal)
	if flat.Magnitude < 1e-3 then
		return nil, 0
	end
	local back = -flat.Unit
	return CFrame.fromMatrix(centre, normal:Cross(back), normal, back), flat.Magnitude
end

-- A frame looking along `way` that never degenerates when `way` is straight
-- up or down (an air stab, an uppercut).
local function along(at: Vector3, way: Vector3): CFrame
	local hint = if math.abs(way.Y) > 0.95 then Vector3.zAxis else UP
	return CFrame.lookAt(at, at + way, hint)
end

-- Cut: the drawn slash (SwingSlash, the YorusDevs way) laid in the swing
-- plane with its head on the blade, riding it while it is still going, and
-- a few thin wind lines round it as sub-effects (plain, lit like the world,
-- no glow). Each line is further in or out (air off every point of the blade
-- and past it), above or below the plane, lagging behind, fanned off the
-- plane behind the blade and a beat later; they snap out from `snap` of
-- their size. Everything drifts on the way the blade went.
local function slash(frame: CFrame, reach: number, spec, groundY: number?, tipNow: (() -> Vector3?)?)
	local radius = math.max(reach * spec.reach, spec.min)
	-- Air does not go into the ground: a steep swing's circle is shrunk to
	-- reach at most `dip` below it. `drop` is how far below the centre the
	-- circle reaches per stud of radius (0 for a flat swing).
	local drop = math.sqrt(math.max(0, 1 - frame.UpVector.Y ^ 2))
	if groundY and drop > 1e-3 then
		local fit = (frame.Position.Y - groundY + spec.dip) / drop
		radius = math.max(math.min(radius, fit), spec.floor)
	end
	local sweep = math.rad(spec.sweep)
	local function line(name: string, origin: CFrame, r: number, colour: Color3, look: number, delay: number, life: number)
		local k1 = Vector3.one * r
		spawnPiece(name, origin, k1 * spec.snap, k1, life, {
			colour = colour,
			material = Tuning.MATERIAL.slash,
			look = look,
			delay = delay,
			sweep = sweep,
		})
	end
	SwingSlash.spawn(frame, radius, spec, tipNow)
	for i = 1, spec.lines do
		local lift = random:NextNumber(-spec.lift, spec.lift) * radius
		local lag = math.rad(random:NextNumber(0, spec.lag))
		local fan = math.rad(random:NextNumber(-spec.fan, spec.fan))
		local origin = frame * CFrame.new(0, lift, 0) * CFrame.Angles(0, -lag, 0) * CFrame.Angles(0, 0, fan)
		local r = radius * random:NextNumber(spec.spread[1], spec.spread[2])
		local colour = if i % PALE_EVERY == 0 then Tuning.FROST.pale else Tuning.FROST.core
		local life = spec.life * random:NextNumber(LINE_LIFE[1], LINE_LIFE[2])
		line(STROKES[random:NextInteger(1, #STROKES)], origin, r, colour, Tuning.LOOK.lines, spec.every * i, life)
	end
end

-- Spin: the body dragging the air round. Mist round the swinger at blade
-- height, turning the way the blade went round the body. Mist's arms trail
-- a turn about its +Y; for the other way it is laid upside down, which
-- mirrors it, and its +Y then points down.
local function swirl(swinger: Swinger, tip: Vector3, frame: CFrame, spec)
	local root = swinger.root.Position
	local origin = CFrame.new(root.X, tip.Y, root.Z) * CFrame.Angles(0, random:NextNumber(0, TAU), 0)
	if frame.UpVector.Y < 0 then
		origin *= CFrame.Angles(0, 0, math.pi)
	end
	spawnPiece("Mist", origin, Vector3.new(spec.from, 1, spec.from), Vector3.new(spec.to, 1, spec.to), spec.life, {
		colour = Tuning.SHELL,
		look = Tuning.LOOK.swirl,
		spin = spec.turn,
	})
end

-- Thrust or rise: the Cone of straight streaks out along the push (no twist).
local function jet(tip: Vector3, way: Vector3, spec)
	spawnPiece("Cone", along(tip, way), spec.from, spec.to, spec.life, { colour = Tuning.SHELL, look = Tuning.LOOK.jet })
end

-- Thrust: torn rings standing across the push, each further along and a beat
-- later, so they travel out with it.
local function rings(at: Vector3, way: Vector3, spec)
	for i = 1, spec.count do
		local spot = at + way * spec.spacing * i
		task.delay(spec.every * (i - 1), LegendFx.ring, spot, spec.size * (1 + 0.3 * (i - 1)), Tuning.SHELL, true, nil, way)
	end
end

-- Bite: dust thrown back out of the bite, against the swing and up, one puff
-- after another further out.
local function kickup(tip: Vector3, way: Vector3, spec)
	local out = (-way + UP * 0.8).Unit
	for i = 1, spec.count do
		local spot = tip + out * spec.distance * (i / spec.count)
		task.delay(0.04 * (i - 1), LegendFx.puff, spot, spec.size * (1 - 0.15 * (i - 1)), Tuning.SAND, 0.7)
	end
end

-- Plunge or landing (rule 7): the dust crown splashes up and out a little
-- round the point and sinks back as it goes. Plain, sand coloured.
local function crown(ground: Vector3, spec)
	local origin = CFrame.new(ground) * CFrame.Angles(0, random:NextNumber(0, TAU), 0)
	spawnPiece("Crown", origin, spec.from, spec.to, spec.life, {
		colour = Tuning.SAND[1],
		material = Tuning.MATERIAL.dust,
		look = Tuning.LOOK.crown,
		pinch = true,
	})
end

-- Plunge or landing (rule 7): dust puffs thrown out along the ground from a
-- ring round the point, slowing as they roll, growing and thinning away.
-- One burst of a cylinder emitter lying flat: Outward sends each puff away
-- from the ring's side, so every puff rolls away from the point.
local function roll(ground: Vector3, spec)
	local rim = LegendFx.part({
		Name = "DustRoll",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.2, spec.radius * 2, spec.radius * 2),
		-- Half an average puff up: lower, and the sand cuts its bottom off flat.
		CFrame = CFrame.new(ground + UP * (spec.size[1] + spec.size[2]) / 4) * CFrame.Angles(0, 0, math.pi / 2),
		Transparency = 1,
	})
	rim.Parent = folder()
	Debris:AddItem(rim, spec.life + 0.5)
	local e = Instance.new("ParticleEmitter")
	e.Texture = VfxArt.smokePuff
	e.Shape = Enum.ParticleEmitterShape.Cylinder
	e.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
	e.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
	e.Rate = 0
	e.Lifetime = NumberRange.new(spec.life * 0.75, spec.life)
	e.Speed = NumberRange.new(spec.speed[1], spec.speed[2])
	e.Drag = 4
	e.Acceleration = UP * ROLL_LIFT
	e.Size = NumberSequence.new(spec.size[1], spec.size[2])
	e.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(Tuning.CUT, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	e.Color = ColorSequence.new(Tuning.SAND[3], Tuning.SAND[1])
	e.LightInfluence = 0
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-40, 40)
	e.Parent = rim
	e:Emit(spec.count)
end

-- Plunge or landing (rule 7): the cracked mark stays on the ground after the
-- dust has gone, then thins away.
local function cracks(ground: Vector3, spec)
	local part = LegendFx.mesh(CRACKS_FOLDER, "Cracks")
	if part == nil then
		return
	end
	local box = JudgeFxMesh.Cracks
	local k = Vector3.new(spec.size / box.size.X, 1, spec.size / box.size.Z)
	part.Size = box.size * k
	part.CFrame = CFrame.new(ground + UP * 0.03) * CFrame.Angles(0, random:NextNumber(0, TAU), 0) * CFrame.new(box.middle * k)
	part.Parent = folder()
	task.delay(spec.stay, function()
		if part.Parent then
			TweenService:Create(part, TweenInfo.new(spec.fade), { Transparency = 1 }):Play()
		end
	end)
	Debris:AddItem(part, spec.stay + spec.fade + 0.1)
end

-- Plunge or landing (rule 7): thin wind streaks running out flat along the ground.
local function rays(ground: Vector3, spec)
	local origin = CFrame.new(ground + UP * 0.08) * CFrame.Angles(0, random:NextNumber(0, TAU), 0)
	spawnPiece("Rays", origin, Vector3.new(spec.from, 1, spec.from), Vector3.new(spec.to, 1, spec.to), spec.life, {
		colour = Tuning.SHELL,
		look = Tuning.LOOK.rays,
	})
end

local function throwRocks(centre: Vector3, count: number)
	local r = Tuning.ROCK
	for _ = 1, count do
		local part = LegendFx.mesh(ROCK_FOLDER, ROCK_NAMES[random:NextInteger(1, #ROCK_NAMES)])
		if part == nil then
			return
		end
		local size = random:NextNumber(r.size[1], r.size[2])
		part.Size = part.Size / math.max(part.Size.X, part.Size.Y, part.Size.Z) * size
		local out = CFrame.Angles(0, random:NextNumber(0, TAU), 0).LookVector
		part.CFrame = CFrame.new(centre + out * 0.8 + UP * 0.3) * CFrame.Angles(random:NextNumber(0, TAU), random:NextNumber(0, TAU), 0)
		part.Parent = folder()
		table.insert(rocks, {
			part = part,
			size = part.Size,
			velocity = out * random:NextNumber(r.out[1], r.out[2]) + UP * random:NextNumber(r.up[1], r.up[2]),
			spin = Vector3.new(random:NextNumber(-12, 12), random:NextNumber(-12, 12), 0), -- radians a second about X and Y
			life = r.life,
			age = 0,
		})
	end
end

-- A grounded swing (rule 4): the step under it stirs the sand at the feet, a
-- small dust ring and a little dust rolling out. Nothing while the swinger
-- is in the air (the jumping spin).
local function footing(swinger: Swinger, spec)
	local root = swinger.root.Position
	local ground = groundBelow(swinger, root)
	if ground == nil or root.Y - ground.Y > FOOT_REACH then
		return
	end
	LegendFx.ring(ground + UP * 0.25, spec.ring, Tuning.SAND[1], true, spec.ringLife)
	roll(ground, spec.dust)
end

-- Rule 8: a one-shot sound at the blade.
local function sound(at: Vector3, spec)
	local id = Tuning.SOUNDS[spec.id]
	if id == nil then
		warn(`[SwingWind] no sound "{spec.id}" in Tables.SwingWind.SOUNDS`)
		return
	end
	local holder = Instance.new("Attachment")
	holder.Name = "SwingWindSound"
	holder.WorldPosition = at
	holder.Parent = Workspace.Terrain
	local s = Instance.new("Sound")
	s.SoundId = "rbxassetid://" .. id
	s.Volume = spec.volume
	s.PlaybackSpeed = random:NextNumber(spec.speed[1], spec.speed[2])
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = SOUND_NEAR
	s.RollOffMaxDistance = SOUND_FAR
	s.Parent = holder
	s:Play()
	Debris:AddItem(holder, SOUND_KEEP)
end

-- Rule 8: this player's own swing kicks their camera the way it went.
local function kick(swinger: Swinger, way: Vector3, studs: number)
	if swinger.character == Players.LocalPlayer.Character then
		CameraShake.kick(way, studs)
	end
end

-- A shake that fades with distance from this player's character.
local function shake(at: Vector3, amount: number)
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		local d = (root.Position - at).Magnitude
		if d < Tuning.SHAKE_REACH then
			CameraShake.addTrauma(amount * (1 - d / Tuning.SHAKE_REACH))
		end
	end
end

-- Everything one kind of push adds (Tables.SwingWind HITS, under the wind
-- rules), with the blade's tip at `tip` moving along `way` (a unit vector).
-- Ground pieces go on the ground under `groundFrom`. `tipNow` gives the
-- blade's tip in later frames, for the slash to ride it.
local function hit(kind: string, swinger: Swinger, tip: Vector3, way: Vector3, groundFrom: Vector3, tipNow: (() -> Vector3?)?)
	local spec = Tuning.HITS[kind]
	if spec == nil then
		warn(`[SwingWind] no hit kind "{kind}" in Tables.SwingWind.HITS`)
		return
	end
	if spec.slash or spec.swirl then
		local frame, reach = swingFrame(swinger, tip, way)
		if frame then
			if spec.slash then
				local ground = groundBelow(swinger, frame.Position)
				slash(frame, reach, spec.slash, ground and ground.Y, tipNow)
			end
			if spec.swirl then
				swirl(swinger, tip, frame, spec.swirl)
			end
		end
	end
	if spec.jet then
		jet(tip, way, spec.jet)
	end
	if spec.rings then
		rings(tip, way, spec.rings)
	end
	if spec.kickup then
		kickup(tip, way, spec.kickup)
	end
	if spec.crown or spec.roll or spec.rays or spec.ring or spec.cracks or spec.rocks then
		local ground = groundBelow(swinger, groundFrom) or (groundFrom - UP * 3)
		if spec.cracks then
			cracks(ground, spec.cracks)
		end
		if spec.crown then
			crown(ground, spec.crown)
		end
		if spec.roll then
			roll(ground, spec.roll)
		end
		if spec.rays then
			rays(ground, spec.rays)
		end
		if spec.ring then
			-- Sand, not white: on the ground the shock ring is a dust ring (a
			-- white one read as a flat painted disc on bright sand).
			LegendFx.ring(ground + UP * 0.3, spec.ring.size, Tuning.SAND[3], true, spec.ring.life)
		end
		if spec.rocks then
			throwRocks(ground, spec.rocks)
		end
	end
	if spec.footing then
		footing(swinger, spec.footing)
	end
	if spec.sound then
		sound(tip, spec.sound)
	end
	if spec.kick then
		kick(swinger, way, spec.kick)
	end
	if spec.shake then
		shake(tip, spec.shake)
	end
end

-- The driver --------------------------------------------------------------------

function SwingWind.animate(dt: number)
	SwingSlash.animate(dt)
	for i = #pieces, 1, -1 do
		local p = pieces[i]
		p.age += dt
		local live = p.age - p.delay
		if live < 0 then
			continue
		end
		local f = live / p.life
		if f >= 1 or p.part.Parent == nil then
			p.part:Destroy()
			table.remove(pieces, i)
			continue
		end
		local eased = 1 - (1 - f) ^ 3
		local k = p.k0:Lerp(p.k1, eased)
		local cut = if f > Tuning.CUT then (f - Tuning.CUT) / (1 - Tuning.CUT) else 0
		if p.pinch then
			k = Vector3.new(k.X, k.Y * (1 - cut), k.Z)
		end
		p.part.Transparency = p.look + (1 - p.look) * cut
		local turn = p.spin * live + p.sweep * eased
		place(p.part, p.name, p.origin * CFrame.Angles(0, turn, 0), k)
	end

	local gravity = Vector3.new(0, -Workspace.Gravity * 0.6, 0)
	for i = #rocks, 1, -1 do
		local r = rocks[i]
		r.age += dt
		local f = r.age / r.life
		if f >= 1 or r.part.Parent == nil then
			r.part:Destroy()
			table.remove(rocks, i)
			continue
		end
		r.velocity += gravity * dt
		r.part.CFrame = (r.part.CFrame + r.velocity * dt) * CFrame.Angles(r.spin.X * dt, r.spin.Y * dt, 0)
		if f > Tuning.CUT then
			r.part.Size = r.size * (1 - (f - Tuning.CUT) / (1 - Tuning.CUT))
		end
	end
end

function SwingWind.follow(_dt: number, swinger: Swinger, clip: string?, t: number, last: number)
	local entry = clip and Tuning.clips[clip]
	if entry == nil then
		SwingWind.clear()
		return
	end
	local _, tip = bladeOf(swinger, entry)
	if tip == nil then
		SwingWind.clear()
		return
	end

	-- The blade's path round the swinger (rule 1): kept from the root, so a
	-- jump, lunge or dash carrying the whole body does not tilt the swing.
	local fromRoot = tip - swinger.root.Position
	-- Samples are only comparable within one pass of one clip.
	local newest = history[#history]
	if historyClip ~= clip or (newest and newest.t > t) then
		table.clear(history)
		historyClip = clip
	end
	table.insert(history, { t = t, at = fromRoot })
	-- Keep exactly one sample at or before the window's start.
	while #history > 1 and history[2].t <= t - Tuning.WAY_WINDOW do
		table.remove(history, 1)
	end

	-- The swing's way over the window: across the last pose jump, not one frame's step.
	local way = fromRoot - history[1].at
	if way.Magnitude < 1e-3 then
		way = swinger.root.CFrame.LookVector
	end
	local function tipNow(): Vector3?
		local _, now = bladeOf(swinger, entry)
		return now
	end
	for _, h in entry.hits do
		if crossed(h[1], last, t) then
			hit(h[2], swinger, tip, way.Unit, tip, tipNow)
		end
	end
end

function SwingWind.landed(swinger: Swinger, clip: string)
	local entry = Tuning.clips[clip]
	if entry == nil or entry.land == nil then
		return
	end
	local _, tip = bladeOf(swinger, entry)
	local feet = swinger.root.Position
	hit(entry.land, swinger, tip or feet, -UP, feet)
end

function SwingWind.clear()
	table.clear(history)
	historyClip = nil
end

return SwingWind
