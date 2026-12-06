--[[
	TestKitController.SwingWind: the wind a swing throws. Every number and
	clip timing is in Shared.Tables.SwingWind; the pieces are the Blender
	meshes of VfxArt.MODELS.swingWind (tools/vfx/swing_wind.py), placed by
	their boxes in Shared.Tables.SwingWindMesh.

	  - Frosted Crescent: on a hit, crescents laid in the swing's own plane
	    (found from the blade tip's last few frames), full size on their first
	    frame: a white Neon blade inside an icy halo, an echo further out and a
	    beat later; they sweep on with the swing and are cut away. No
	    sparkles (user, 2026-12-05: "get rid of the sparkles").
	  - Battleground Shells: heavy blows add two counter-spinning domes of wind
	    strokes, a swirl of mist on the ground, a torn shock
	    ring, sand puffs, thrown rocks and a camera shake.
	  - Punches throw a cone of twisted air along the fist.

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
-- `axis` (its own) by spin a second plus `sweep` eased in, holds its look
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
	axis: Vector3,
	spin: number,
	sweep: number,
	look: number,
	pinch: boolean,
}

local pieces: { Piece } = {}
local history: { Vector3 } = {} -- the blade tip's last few positions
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

local function groundBelow(at: Vector3): Vector3?
	local hit = Workspace:Raycast(at + UP * 3, -UP * GROUND_SEARCH, LegendFx.groundParams())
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
	look: number,
	delay: number?,
	axis: Vector3?,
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
	part.Material = Enum.Material.Neon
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
		axis = o.axis or UP,
		spin = o.spin or 0,
		sweep = o.sweep or 0,
		look = o.look,
		pinch = o.pinch == true,
	})
end

-- Crescents in the swing's plane round the chest: the blade's tip at their
-- head (-Z), the swing going their -X, so they sweep on the way it moves.
local function arcs(swinger: Swinger, tip: Vector3, way: Vector3, spec)
	local centre = swinger.root.Position + UP * Tuning.CHEST
	local r = tip - centre
	local normal = r:Cross(way)
	if normal.Magnitude < 1e-3 then
		return -- a straight push: no plane to lay a crescent in
	end
	normal = normal.Unit
	local flat = r - normal * r:Dot(normal)
	if flat.Magnitude < 1e-3 then
		return
	end
	local back = -flat.Unit
	local frame = CFrame.fromMatrix(centre, normal:Cross(back), normal, back)
	local radius = math.max(flat.Magnitude * spec.reach, spec.min)
	for i = 1, spec.count do
		local rr = radius * (1 + ECHO_STEP * (i - 1))
		local origin = frame * CFrame.Angles(0, -ECHO_LAG * (i - 1), 0)
		local k0 = Vector3.new(rr, rr * ARC_THICKNESS, rr)
		local k1 = k0 * 1.08
		local shared = { delay = ECHO_DELAY * (i - 1), sweep = math.rad(spec.sweep) }
		spawnPiece("ArcGlow", origin, k0, k1, spec.life, {
			colour = Tuning.FROST.rim,
			look = Tuning.LOOK.glow,
			delay = shared.delay,
			sweep = shared.sweep,
		})
		spawnPiece("Arc", origin, k0, k1, spec.life, {
			colour = Tuning.FROST.core,
			look = Tuning.LOOK.arc,
			delay = shared.delay,
			sweep = shared.sweep,
		})
	end
end

-- A cone of twisted air from the fist along the punch.
local function cone(tip: Vector3, way: Vector3, spec)
	spawnPiece("Cone", CFrame.lookAt(tip, tip + way), spec.from, spec.to, spec.life, {
		colour = Tuning.SHELL,
		look = Tuning.LOOK.cone,
		axis = Vector3.zAxis,
		spin = spec.spin,
	})
end

-- The battleground dome: two stroke shells spinning opposite ways,
-- flattening as they are cut away.
local function shells(centre: Vector3, spec)
	local origin = CFrame.new(centre) * CFrame.Angles(0, random:NextNumber(0, TAU), 0)
	spawnPiece("Shell", origin, spec.from, spec.to, spec.life, { colour = Tuning.SHELL, look = Tuning.LOOK.shell, spin = spec.spin, pinch = true })
	spawnPiece("ShellB", origin * CFrame.Angles(0, 0.7, 0), spec.from * 0.9, spec.to * 0.9, spec.life * 1.08, {
		colour = Tuning.SHELL,
		look = Tuning.LOOK.shell,
		spin = -spec.spin * 1.4,
		pinch = true,
	})
end

local function mist(centre: Vector3, spec)
	local origin = CFrame.new(centre + UP * 0.08) * CFrame.Angles(0, random:NextNumber(0, TAU), 0)
	spawnPiece("Mist", origin, Vector3.new(spec.from, 1, spec.from), Vector3.new(spec.to, 1, spec.to), spec.life, {
		colour = Tuning.SHELL,
		look = Tuning.LOOK.mist,
		spin = spec.spin,
	})
end

-- Torn rings standing across the swing's way.
local function rings(at: Vector3, way: Vector3, spec)
	for i = 1, spec.count do
		local spot = at + way * spec.spacing * (i - 0.5)
		LegendFx.ring(spot, spec.size * (1 + 0.35 * (i - 1)), Tuning.SHELL, true, nil, way)
	end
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

-- Everything one kind of hit adds, with the blade's tip at `tip` moving
-- along `way` (a unit vector). Ground pieces go on the ground under `groundFrom`.
local function hit(kind: string, swinger: Swinger, tip: Vector3, way: Vector3, groundFrom: Vector3)
	local spec = Tuning.HITS[kind]
	if spec == nil then
		warn(`[SwingWind] no hit kind "{kind}" in Tables.SwingWind.HITS`)
		return
	end
	if spec.arcs then
		arcs(swinger, tip, way, spec.arcs)
	end
	if spec.cone then
		cone(tip, way, spec.cone)
	end
	if spec.rings then
		rings(tip, way, spec.rings)
	end
	local puffsOnGround = spec.puffs ~= nil and spec.puffs.at ~= "tip"
	if spec.shells or spec.mist or spec.ring or spec.rocks or puffsOnGround then
		local ground = groundBelow(groundFrom) or (groundFrom - UP * 3)
		if spec.shells then
			shells(ground, spec.shells)
		end
		if spec.mist then
			mist(ground, spec.mist)
		end
		if spec.ring then
			LegendFx.ring(ground + UP * 0.3, spec.ring.size, Tuning.SHELL, true, spec.ring.life)
		end
		if puffsOnGround then
			puffs(ground, spec.puffs)
		end
		if spec.rocks then
			throwRocks(ground, spec.rocks)
		end
	end
	if spec.puffs and not puffsOnGround then
		puffs(tip, spec.puffs)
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
		place(p.part, p.name, p.origin * CFrame.fromAxisAngle(p.axis, turn), k)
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

	table.insert(history, tip)
	if #history > Tuning.HISTORY then
		table.remove(history, 1)
	end

	-- The swing's way over the last few frames: steadier than one frame's step.
	local way = tip - history[1]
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
