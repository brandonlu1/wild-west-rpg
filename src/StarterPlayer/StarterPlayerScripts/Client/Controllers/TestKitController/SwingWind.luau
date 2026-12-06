--[[
	TestKitController.SwingWind: the wind a swing throws. Every number and
	clip timing is in Shared.Tables.SwingWind; the pieces are the Blender
	meshes of VfxArt.MODELS.swingWind (tools/vfx/swing_wind.py), placed by
	their boxes in Shared.Tables.SwingWindMesh.

	Every piece follows THE WIND RULES written at the top of
	Shared.Tables.SwingWind: air goes the way the thing that pushed it went,
	and nothing turns unless the move turns. Each hit names its kind of push:
	  cut     Frosted Crescent: crescents (halo, blade, wisps) in the swing's
	          own plane, found from the blade tip's last few frames; they sweep
	          on the way the blade went, echoes trailing as its wake
	  spin    crescents, and a swirl at blade height turning with the body
	  thrust  a cone of straight streaks and rings travelling out along it
	  rise    crescents in the upright plane and a cone upward
	  bite    small crescents, dust thrown back out of the bite
	  plunge  Battleground Shells for a stab into the ground: straight strokes
	          squeezed out and up, rays along the ground, a torn ring, sand
	          puffs and rocks flying away from the point, a camera shake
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

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Controllers = script.Parent.Parent
local CameraShake = require(Controllers.Feel.CameraShake)
local LegendFx = require(Controllers.BrandController.LegendFx)
local SwingWindMesh = require(ReplicatedStorage.Shared.Tables.SwingWindMesh)
local TestKit = require(ReplicatedStorage.Shared.Tables.TestKit)
local Tuning = require(ReplicatedStorage.Shared.Tables.SwingWind)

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
local GROUND_SEARCH = 30 -- studs down from a hit to look for the ground
local ECHO_STEP = 0.28 -- each echo crescent is this much further out
local ECHO_LAG = math.rad(12) -- and turned back this far behind the swing
local ECHO_DELAY = 0.03 -- and comes this many seconds later
local ARC_THICKNESS = 0.5 -- a crescent's sheet thickness, as a share of its radius scale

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
local history: { Vector3 } = {} -- the blade tip's last few positions, from the swinger's root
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

-- Cut: crescents (icy rim, blade, wisps; plain, not glowing) laid in the swing plane, sweeping on
-- the way the blade went; each echo further out, a beat later and turned
-- back: the wake.
local function arcs(frame: CFrame, reach: number, spec)
	local radius = math.max(reach * spec.reach, spec.min)
	local sweep = math.rad(spec.sweep)
	for i = 1, spec.count do
		local rr = radius * (1 + ECHO_STEP * (i - 1))
		local origin = frame * CFrame.Angles(0, -ECHO_LAG * (i - 1), 0)
		local k0 = Vector3.new(rr, rr * ARC_THICKNESS, rr)
		local k1 = k0 * 1.08
		local delay = ECHO_DELAY * (i - 1)
		local slash = Tuning.MATERIAL.slash -- lit like the world, no glow
		spawnPiece("ArcGlow", origin, k0, k1, spec.life, { colour = Tuning.FROST.rim, material = slash, look = Tuning.LOOK.glow, delay = delay, sweep = sweep })
		spawnPiece("Arc", origin, k0, k1, spec.life, { colour = Tuning.FROST.core, material = slash, look = Tuning.LOOK.arc, delay = delay, sweep = sweep })
		spawnPiece("Strands", origin, k0, k1, spec.life, { colour = Tuning.FROST.core, material = slash, look = Tuning.LOOK.strands, delay = delay, sweep = sweep })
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

-- Plunge: straight strokes squeezed out and up from the ground point (no
-- turn), flattening as they thin away.
local function burst(ground: Vector3, spec)
	local origin = CFrame.new(ground) * CFrame.Angles(0, random:NextNumber(0, TAU), 0)
	spawnPiece("Burst", origin, spec.from, spec.to, spec.life, { colour = Tuning.SHELL, look = Tuning.LOOK.burst, pinch = true })
end

-- Plunge: straight rays running out along the ground.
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

local function puffs(centre: Vector3, spec)
	local yaw = random:NextNumber(0, TAU)
	for i = 1, spec.count do
		local out = CFrame.Angles(0, yaw + i / spec.count * TAU, 0).LookVector
		LegendFx.puff(centre + out * spec.radius + UP * spec.size * 0.3, spec.size * random:NextNumber(0.8, 1.15), Tuning.SAND, 0.8)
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
-- Ground pieces go on the ground under `groundFrom`.
local function hit(kind: string, swinger: Swinger, tip: Vector3, way: Vector3, groundFrom: Vector3)
	local spec = Tuning.HITS[kind]
	if spec == nil then
		warn(`[SwingWind] no hit kind "{kind}" in Tables.SwingWind.HITS`)
		return
	end
	if spec.arcs or spec.swirl then
		local frame, reach = swingFrame(swinger, tip, way)
		if frame then
			if spec.arcs then
				arcs(frame, reach, spec.arcs)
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
	if spec.burst or spec.rays or spec.ring or spec.puffs or spec.rocks then
		local ground = groundBelow(swinger, groundFrom) or (groundFrom - UP * 3)
		if spec.burst then
			burst(ground, spec.burst)
		end
		if spec.rays then
			rays(ground, spec.rays)
		end
		if spec.ring then
			LegendFx.ring(ground + UP * 0.3, spec.ring.size, Tuning.SHELL, true, spec.ring.life)
		end
		if spec.puffs then
			puffs(ground, spec.puffs)
		end
		if spec.rocks then
			throwRocks(ground, spec.rocks)
		end
	end
	if spec.shake then
		shake(tip, spec.shake)
	end
end

-- The driver --------------------------------------------------------------------

function SwingWind.animate(dt: number)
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
	table.insert(history, fromRoot)
	if #history > Tuning.HISTORY then
		table.remove(history, 1)
	end

	-- The swing's way over the last few frames: steadier than one frame's step.
	local way = fromRoot - history[1]
	if way.Magnitude < 1e-3 then
		way = swinger.root.CFrame.LookVector
	end
	for _, h in entry.hits do
		if crossed(h[1], last, t) then
			hit(h[2], swinger, tip, way.Unit, tip)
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
end

return SwingWind
