--[[
	BrandController.DeadeyeArt: what the Deadeye Brand looks like.

	The gold look the user picked (2026-12-01), previewed in Blender by
	tools/vfx/deadeye_anime_beam.py and built in 3D from that preview's own
	shapes (user: "i thought we were gonna make the beam and effects 3D through
	blender?"): tools/vfx/deadeye_meshes.py exports them as one Model,
	VfxArt.MODELS.deadeyeMeshes, which ArtService loads into
	ReplicatedStorage.Art.deadeyeMeshes. Crisp shapes, colour blended inside
	(white-hot -> warm -> gold -> ember), no black outlines, shapes switching
	every few frames instead of easing.

	How the blend works in Roblox, which can't run Blender's shaders: nested
	shells. The beam is a white Neon tube inside warm, gold and ember Neon
	tubes, each wider and more see-through, so from any side it is white in the
	middle blending out to ember at the edge; the bursts are nested the same
	way. A crescent is a long gold crescent with a shorter white-hot one inside
	it, so it is white in the middle and gold at the tips. (A texture would
	carry a gradient, but Roblox doesn't let a textured part glow.)

	Following the Brand's phases (Shared.Movement.Brand):

	  Rifle    in the right hand from the Brand's sniperIn to sniperOut
	           (meshes from ReplicatedStorage.Art.deadeye, placed by
	           Shared.Tables.DeadeyeArtTable).
	  Wind-up  a ragged burst at the muzzle, a new shape every few frames,
	           growing; filaments streaking in to the muzzle, more and more;
	           crescents snapping round it near the end; a gold light building.
	  Release  the burst flares huge for two picks; teardrop sparks and dark
	           debris are thrown out.
	  Beam     the nested tubes from the muzzle to the Brand's reach or the
	           first solid thing (BrandService measures hits along the same
	           line), the head racing out, shapes and widths switching every
	           pick; bursts at the muzzle and the head; filaments streaming along
	           it; big tilted crescents snapping round it; sparks peeling off;
	           six glass shields as an arrowhead ahead of the head.
	  End      it pinches out, the outer shells first, and bursts into sparks
	           along its length.

	DeadeyeArt.update(dt, now, folder, users) runs every frame.
]]

local ContentProvider = game:GetService("ContentProvider")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local DeadeyeArtTable = require(ReplicatedStorage.Shared.Tables.DeadeyeArtTable)
local FeelTuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)
local Movement = require(ReplicatedStorage.Shared.Movement)
local VfxArt = require(ReplicatedStorage.Shared.Tables.VfxArt)

local DeadeyeArt = {}

local TAU = 2 * math.pi
local HIDDEN = CFrame.new(0, -10000, 0)
local TEX = VfxArt.DEADEYE_GOLD

-- Neon pushes pale yellows toward lime, so these sit warmer than the
-- preview's (checked in Studio).
local HOT = Color3.fromRGB(255, 250, 235)
local WARM = Color3.fromRGB(255, 184, 96)
local GOLDEN = Color3.fromRGB(255, 142, 36)
local EMBER = Color3.fromRGB(255, 92, 16)

local LOOK = {
	rifle = {
		wood = Color3.fromRGB(104, 66, 42),
		steel = Color3.fromRGB(52, 54, 62),
		brass = Color3.fromRGB(196, 158, 82),
	},
	muzzleGuess = Vector3.new(0.42, 0, -5.4), -- from the root, while the rifle isn't in the hand
	ahead = 0.35, -- studs in front of the muzzle the effect starts
	step = 1 / 20, -- seconds a random pick holds: shapes switch, they don't ease
	-- The nested shells, inside out: colour, radius (studs), see-through.
	-- The outer ones go first when the beam pinches out (`cut`).
	tube = {
		{ colour = HOT, radius = 1.15, transparency = 0, cut = 0.3 },
		{ colour = WARM, radius = 1.55, transparency = 0.6, cut = 0.2 },
		{ colour = GOLDEN, radius = 2.0, transparency = 0.7, cut = 0.1 },
		{ colour = EMBER, radius = 2.5, transparency = 0.8, cut = 0 },
	},
	burstShells = {
		{ colour = HOT, scale = 1, transparency = 0 },
		{ colour = WARM, scale = 1.3, transparency = 0.6 },
		{ colour = GOLDEN, scale = 1.7, transparency = 0.75 },
	},
	charge = {
		burst = { 0.4, 2.4 }, -- radius, start and end of the wind-up
		filaments = { 4, 18 },
		filamentFrom = { 2.5, 6 }, -- studs out they start
		crescentsFrom = 0.45, -- share of the wind-up after which crescents snap round it
		light = { brightness = 5, range = { 6, 18 } },
	},
	flash = { radius = { 4.4, 5.6 }, light = 9, lightRange = 30 },
	beam = {
		race = 0.12, -- seconds for the head to reach its length
		hold = 0.68, -- share of the beam's life before it pinches out
		jitter = 0.08, -- share the widths jump by each pick
		burst = 2.6, -- radius of the burst feeding it at the muzzle
		head = 2.4, -- radius of the burst at the head
		filaments = 44, -- (26 for the first 90-stud beam; more now it is 180, so it stays as dense)
		filamentRadius = { 2.2, 4.4 },
		filamentLength = { 10, 28 },
		filamentSpeed = { 90, 160 },
		filamentWidth = { 0.5, 1.0 }, -- studs across (the mesh is crossed ribbons)
		crescents = 8, -- (5 for the 90-stud beam)
		crescentRadius = { 4.2, 6.4 },
		light = { brightness = 5, range = 22 },
	},
	shields = {
		count = 6,
		size = 2.3, -- scale of the 2-stud panel
		ahead = 2.2,
		out = 2.4,
		lean = math.rad(40),
		jitterTurn = 0.12,
		jitterLean = 0.1,
		colour = Color3.fromRGB(255, 240, 170),
		transparency = 0.55,
	},
	sparks = { start = 24, along = 3, finale = 30 },
	recast = 0.1,
}
DeadeyeArt.LOOK = LOOK

task.spawn(function()
	local ids = {}
	for _, id in TEX do
		table.insert(ids, id)
	end
	pcall(function()
		ContentProvider:PreloadAsync(ids)
	end)
end)

type User = { character: Model, owner: Instance }
-- A piece and its mesh's own size (sizes are set as multiples of it).
type Piece = { part: MeshPart, base: Vector3 }

local states: { [Model]: any } = {}

local function easeOut(u: number): number
	u = math.clamp(u, 0, 1)
	return 1 - (1 - u) ^ 3
end

local function lerp(a: number, b: number, u: number): number
	return a + (b - a) * u
end

-- The same random numbers for one `LOOK.step` window, then new ones.
local function pick(window: number, ...: number): Random
	local seed = window * 7919
	for i, n in { ... } do
		seed = seed * 31 + n * (97 + i)
	end
	return Random.new(seed % 2147483647)
end

local function terrainSpot(name: string): Attachment
	local a = Instance.new("Attachment")
	a.Name = name
	a.Parent = Workspace.Terrain
	return a
end

local function template(folder: string, name: string?): MeshPart?
	local art = ReplicatedStorage:FindFirstChild("Art")
	local source = art and art:FindFirstChild(folder)
	if source == nil then
		return nil
	end
	local found = if name then source:FindFirstChild(name) else source:FindFirstChildWhichIsA("MeshPart", true)
	return if found and found:IsA("MeshPart") then found else nil
end

local function inert(part: BasePart)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.CFrame = HIDDEN
end

-- A copy of one of the Deadeye meshes, glowing Neon in `colour`.
local function piece(name: string, holder: Instance, colour: Color3, transparency: number): Piece?
	local source = template("deadeyeMeshes", name)
	if source == nil then
		return nil
	end
	local part = source:Clone()
	inert(part)
	part.Color = colour
	part.Transparency = transparency
	part.Material = Enum.Material.Neon
	part.TextureID = ""
	part.Parent = holder
	return { part = part, base = source.Size }
end

local function emitter(parent: Attachment, texture: string): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = texture
	e.Rate = 0
	e.Enabled = false
	e.Parent = parent
	return e
end

local function build(user: User, brand: any, started: number, folder: Instance)
	local character = user.character
	local root = character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return nil
	end
	local holder = Instance.new("Folder")
	holder.Name = "Deadeye"

	local rifle = {}
	for _, spec in DeadeyeArtTable.pieces do
		if spec.kind == "rifle" then
			local source = template("deadeye", spec.name)
			if source then
				local part = source:Clone()
				inert(part)
				part.Material = Enum.Material.SmoothPlastic
				part.Color = (LOOK.rifle :: any)[spec.tone]
				part.Parent = holder
				table.insert(rifle, { part = part, spec = spec })
			end
		end
	end

	-- the beam: per shell, one part per tube shape (the shown one swaps)
	local tubes = {}
	for layer, shell in LOOK.tube do
		tubes[layer] = {}
		for v = 0, 2 do
			local p = piece("Tube" .. v, holder, shell.colour, shell.transparency)
			if p then
				table.insert(tubes[layer], p)
			end
		end
	end

	-- the bursts at the muzzle and the head: per shell, one part per shape
	local function burstSet()
		local set = {}
		for layer, shell in LOOK.burstShells do
			set[layer] = {}
			for v = 0, 3 do
				local p = piece("Burst" .. v, holder, shell.colour, shell.transparency)
				if p then
					table.insert(set[layer], p)
				end
			end
		end
		return set
	end

	local filaments = {}
	for i = 1, math.max(LOOK.beam.filaments, LOOK.charge.filaments[2]) do
		local p = piece("Filament" .. (i % 3), holder, if i % 3 == 0 then WARM else GOLDEN, 0.1)
		if p then
			table.insert(filaments, p)
		end
	end
	-- each crescent: a long gold one with a shorter white-hot one inside
	local crescents = {}
	for _ = 1, math.max(LOOK.beam.crescents, 2) do
		local outer = piece("Crescent0", holder, GOLDEN, 0.1)
		local inner = piece("Crescent1", holder, HOT, 0)
		if outer and inner then
			table.insert(crescents, { outer = outer, inner = inner })
		end
	end

	local shields = {}
	local shieldSource = template("deadeyeShield")
	if shieldSource then
		for _ = 1, LOOK.shields.count do
			local part = shieldSource:Clone()
			inert(part)
			part.Material = Enum.Material.Glass
			part.Color = LOOK.shields.colour
			part.Transparency = LOOK.shields.transparency
			part.Parent = holder
			table.insert(shields, part)
		end
	end

	local spot = terrainSpot("DeadeyeMuzzle")
	local light = Instance.new("PointLight")
	light.Color = GOLDEN
	light.Shadows = false
	light.Enabled = false
	light.Parent = spot

	local sparkSpot = terrainSpot("DeadeyeSparks")
	local sparks = emitter(sparkSpot, TEX.teardrop)
	sparks.Orientation = Enum.ParticleOrientation.VelocityParallel
	sparks.LightEmission = 1
	sparks.LightInfluence = 0
	sparks.Brightness = 2
	sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 0) })
	sparks.Squash = NumberSequence.new(1.2)
	sparks.Lifetime = NumberRange.new(0.3, 0.55)
	sparks.Speed = NumberRange.new(10, 26)
	sparks.SpreadAngle = Vector2.new(70, 70)
	sparks.EmissionDirection = Enum.NormalId.Front
	sparks.Acceleration = Vector3.new(0, -30, 0)
	sparks.Drag = 3
	local debrisSpot = terrainSpot("DeadeyeDebris")
	local debris = emitter(debrisSpot, TEX.chunk)
	debris.LightEmission = 0
	debris.LightInfluence = 1
	debris.Size = NumberSequence.new(0.28)
	debris.Lifetime = NumberRange.new(0.45, 0.7)
	debris.Speed = NumberRange.new(8, 16)
	debris.SpreadAngle = Vector2.new(60, 60)
	debris.EmissionDirection = Enum.NormalId.Top
	debris.Acceleration = Vector3.new(0, -50, 0)
	debris.Rotation = NumberRange.new(0, 360)
	debris.RotSpeed = NumberRange.new(-400, 400)

	holder.Parent = folder
	return {
		started = started,
		character = character,
		root = root,
		brand = brand,
		reach = Brands.scaled(brand, user.owner:GetAttribute("Power")).radius,
		holder = holder,
		rifle = rifle,
		tubes = tubes,
		muzzleBursts = burstSet(),
		headBursts = burstSet(),
		filaments = filaments,
		crescents = crescents,
		shields = shields,
		spot = spot,
		light = light,
		sparkSpot = sparkSpot,
		sparks = sparks,
		debrisSpot = debrisSpot,
		debris = debris,
		particleSpots = { sparkSpot, debrisSpot },
		length = 0,
		castAt = -math.huge,
		fired = false,
		finale = false,
		lastSparkWindow = -1,
	}
end

-- How far the beam runs from `from` along `aim` before something solid stops
-- it. Bodies (anything with a Humanoid) don't stop it.
local function beamLength(state, from: Vector3, aim: Vector3): number
	local skip: { Instance } = { state.holder }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(skip, player.Character)
		end
	end
	for _, name in { "Effects", "FeelEffects", "Hitboxes", "PlayerHitboxes" } do
		local found = Workspace:FindFirstChild(name)
		if found then
			table.insert(skip, found)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	for _ = 1, 4 do
		params.FilterDescendantsInstances = skip
		local hit = Workspace:Raycast(from, aim * state.reach, params)
		if hit == nil then
			return state.reach
		end
		local model = hit.Instance:FindFirstAncestorOfClass("Model")
		if model and model:FindFirstChildOfClass("Humanoid") then
			table.insert(skip, model) -- a body: the beam goes through
		else
			return hit.Distance
		end
	end
	return state.reach
end

local function throwSparks(state, at: Vector3, dir: Vector3, count: number, spread: number?, speed: NumberRange?)
	state.sparkSpot.WorldCFrame = CFrame.lookAt(at, at + dir)
	state.sparks.SpreadAngle = Vector2.new(spread or 70, spread or 70)
	state.sparks.Speed = speed or NumberRange.new(10, 26)
	state.sparks:Emit(count)
end

-- Collects the frame's moves for one BulkMoveTo.
type Moves = { parts: { BasePart }, cframes: { CFrame } }

local function move(m: Moves, part: BasePart, cf: CFrame)
	table.insert(m.parts, part)
	table.insert(m.cframes, cf)
end

-- A nested burst at `at`: one shape per shell (`drawing` picks it), all the
-- shells `radius` scaled, turned `spin`. Every other shape is hidden.
local function placeBurst(m: Moves, set, on: boolean, at: Vector3, radius: number, drawing: number, spin: CFrame)
	for layer, shell in LOOK.burstShells do
		for v, p in set[layer] do
			if on and v == (drawing + layer) % #set[layer] + 1 then
				p.part.Size = p.base * (radius * shell.scale)
				move(m, p.part, CFrame.new(at) * spin)
			else
				move(m, p.part, HIDDEN)
			end
		end
	end
end

-- A crescent: the gold one at `cf`, `r` scaled, the white one inside it.
local function placeCrescent(m: Moves, c, cf: CFrame?, r: number)
	if cf == nil then
		move(m, c.outer.part, HIDDEN)
		move(m, c.inner.part, HIDDEN)
		return
	end
	c.outer.part.Size = c.outer.base * r
	c.inner.part.Size = c.inner.base * (r * 0.97)
	move(m, c.outer.part, cf)
	-- the shorter arc shares the circle; nudged a hair toward its middle and
	-- the viewer's side so it sits on top
	move(m, c.inner.part, cf * CFrame.new(0, r * 0.1, 0.03))
end

-- A streak from `head` back `length` studs along -dir (the mesh's head is at
-- its +Z end, its length along Z).
local function placeFilament(m: Moves, p: Piece, head: Vector3, dir: Vector3, length: number, width: number)
	p.part.Size = Vector3.new(p.base.X * width, p.base.Y * width, length)
	local centre = head - dir * (length / 2)
	move(m, p.part, CFrame.lookAt(centre, centre - dir))
end

local function step(state, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local window = math.floor(elapsed / LOOK.step)
	local p = pick(window, 1)
	local reduced = FeelTuning.settings.flashReduction
	local m: Moves = { parts = {}, cframes = {} }

	-- the rifle
	local hand = state.character:FindFirstChild("RightHand")
	local grip = hand and hand:FindFirstChild("RightGripAttachment")
	local rifleOut = elapsed >= (brand.sniperIn or 0) and elapsed < (brand.sniperOut or 0)
	local gripCF: CFrame? = nil
	if rifleOut and hand and hand:IsA("BasePart") and grip and grip:IsA("Attachment") then
		gripCF = hand.CFrame * grip.CFrame
	end
	for _, piece in state.rifle do
		move(m, piece.part, if gripCF then gripCF * CFrame.new(piece.spec.at) else HIDDEN)
	end

	local aim = Movement.Brand.aim(state.character)
	local muzzle = if gripCF
		then gripCF * DeadeyeArtTable.muzzle
		else (CFrame.lookAt(state.root.Position, state.root.Position + aim) * LOOK.muzzleGuess)
	local at = muzzle + aim * LOOK.ahead
	state.spot.WorldPosition = at
	local frameCF = CFrame.lookAt(at, at + aim)
	local spin = CFrame.Angles(p:NextNumber(0, TAU), p:NextNumber(0, TAU), p:NextNumber(0, TAU))

	local draw = brand.drawSeconds or 0
	local chargeSeconds = brand.chargeSeconds or 0
	local beamSeconds = brand.beamSeconds or 0
	local c = elapsed - draw
	local f = c - chargeSeconds
	local charging = c >= 0 and c < chargeSeconds
	local firing = f >= 0 and f < beamSeconds
	local flaring = f >= 0 and f < 2 * LOOK.step
	local B = LOOK.beam
	local k = if firing then f / beamSeconds else 1
	local pinch = if firing then math.max(0, (k - B.hold) / (1 - B.hold)) ^ 1.5 else 1

	local usedFilaments, usedCrescents = 0, 0

	-- the muzzle burst: growing through the wind-up, a flare, then feeding the beam
	local burstOn, burstRadius = false, 0
	if charging then
		burstOn, burstRadius = true, lerp(LOOK.charge.burst[1], LOOK.charge.burst[2], (c / chargeSeconds) ^ 1.5)
	elseif flaring then
		burstOn = true
		burstRadius = (if f < LOOK.step then LOOK.flash.radius[1] else LOOK.flash.radius[2]) * (if reduced then 0.6 else 1)
	elseif firing and pinch < 0.9 then
		burstOn, burstRadius = true, B.burst * (1 - pinch) * p:NextNumber(0.92, 1.08)
	end
	placeBurst(m, state.muzzleBursts, burstOn, at, burstRadius, window, spin)

	-- the wind-up
	local C = LOOK.charge
	if charging then
		local u = c / chargeSeconds
		local n = math.floor(lerp(C.filaments[1], C.filaments[2], u))
		for i = 1, math.min(n, #state.filaments) do
			local q = pick(window, 2, i)
			local out = Vector3.new(q:NextNumber(-1, 1), q:NextNumber(-0.5, 1), q:NextNumber(-1, 1)).Unit
			local within = (elapsed % LOOK.step) / LOOK.step
			local dist = q:NextNumber(C.filamentFrom[1], C.filamentFrom[2]) * (1 - 0.5 * within)
			-- flying in: the head toward the muzzle
			placeFilament(m, state.filaments[i], at + out * dist, -out, q:NextNumber(1.4, 2.8), q:NextNumber(0.25, 0.45))
			usedFilaments = i
		end
		if u > C.crescentsFrom then
			for i = 1, math.min(2, #state.crescents) do
				local q = pick(window, 3, i)
				local r = (1.2 + 1.6 * u) * q:NextNumber(0.9, 1.1)
				placeCrescent(m, state.crescents[i], frameCF * CFrame.Angles(0, 0, q:NextNumber(0, TAU)) * CFrame.Angles(q:NextNumber(-0.6, 0.6), 0, 0), r)
				usedCrescents = i
			end
		end
		state.light.Enabled = not reduced
		state.light.Brightness = C.light.brightness * u * u * p:NextNumber(0.85, 1.15)
		state.light.Range = lerp(C.light.range[1], C.light.range[2], u)
	end

	-- the release
	if f >= 0 and not state.fired then
		state.fired = true
		throwSparks(state, at, aim, LOOK.sparks.start, 75)
		state.debrisSpot.WorldPosition = at - Vector3.new(0, 1, 0)
		state.debris:Emit(10)
	end

	-- the beam
	local length = 0
	if firing then
		if now - state.castAt >= LOOK.recast or state.length <= 0 then
			state.castAt = now
			state.length = beamLength(state, at, aim)
		end
		length = math.max(state.length, 1) * easeOut(f / B.race)
	end
	local jitter = 1 + B.jitter * p:NextNumber(-1, 1)
	for layer, shell in LOOK.tube do
		local left = math.max(0, 1 - pinch * (1.3 - shell.cut)) -- the outer shells go first
		local r = shell.radius * jitter * left
		local shape = (window + layer) % #state.tubes[layer] + 1
		for v, piece in state.tubes[layer] do
			if firing and r > 0.04 and v == shape then
				piece.part.Size = Vector3.new(piece.base.X * r, piece.base.Y * r, math.max(length, 0.1))
				move(m, piece.part, frameCF * CFrame.new(0, 0, -length / 2) * CFrame.Angles(0, 0, p:NextNumber(0, TAU)))
			else
				move(m, piece.part, HIDDEN)
			end
		end
	end
	local tipAt = at + aim * length
	placeBurst(m, state.headBursts, firing and pinch < 0.9, tipAt, B.head * (1 - pinch) * p:NextNumber(0.9, 1.1), window + 2, spin)

	if firing then
		-- filaments streaming along it; some blink out for a moment
		if pinch < 0.85 then
			for i = 1, math.min(B.filaments, #state.filaments) do
				local q = Random.new(i * 1009 + 7)
				local angle = q:NextNumber(0, TAU)
				local radius = q:NextNumber(B.filamentRadius[1], B.filamentRadius[2]) * (1 - pinch)
				local span = q:NextNumber(B.filamentLength[1], B.filamentLength[2])
				local speed = q:NextNumber(B.filamentSpeed[1], B.filamentSpeed[2])
				local d = (q:NextNumber(0, length) + speed * f) % math.max(length - span, 1)
				local offset = (frameCF.RightVector * math.cos(angle) + frameCF.UpVector * math.sin(angle)) * radius
				if pick(window, 4, i):NextNumber() < 0.85 then
					placeFilament(m, state.filaments[i], at + aim * (d + span) + offset, aim, span, q:NextNumber(B.filamentWidth[1], B.filamentWidth[2]))
					usedFilaments = math.max(usedFilaments, i)
				else
					move(m, state.filaments[i].part, HIDDEN)
				end
			end
		end
		-- crescents: tilted arcs wrapping the beam, a new set every pick
		if pinch < 0.7 then
			for i = 1, math.min(B.crescents, #state.crescents) do
				local q = pick(window, 5, i)
				local d = q:NextNumber(5, math.max(6, length - 4))
				local r = q:NextNumber(B.crescentRadius[1], B.crescentRadius[2]) * (1 - pinch)
				placeCrescent(m, state.crescents[i], CFrame.lookAt(at + aim * d, at + aim * (d + 1))
					* CFrame.Angles(0, 0, q:NextNumber(0, TAU))
					* CFrame.Angles(q:NextNumber(-0.9, 0.9), 0, 0), r)
				usedCrescents = i
			end
		end
		-- sparks peeling off, a few each pick
		if pinch < 0.8 and window ~= state.lastSparkWindow then
			state.lastSparkWindow = window
			for i = 1, LOOK.sparks.along do
				local q = pick(window, 6, i)
				local along = at + aim * q:NextNumber(2, math.max(3, length - 2))
				local out = (frameCF.RightVector * q:NextNumber(-1, 1) + frameCF.UpVector * q:NextNumber(-0.5, 1)).Unit
				throwSparks(state, along + out * 2.5, (out + aim * 0.6).Unit, 1, 30, NumberRange.new(6, 14))
			end
		end
		-- the end: it bursts into sparks along its length
		if k >= 0.8 and not state.finale then
			state.finale = true
			for i = 1, LOOK.sparks.finale do
				local q = Random.new(i * 37 + 1)
				local along = at + aim * (length * (i - 1 + q:NextNumber()) / LOOK.sparks.finale)
				throwSparks(state, along, Vector3.new(q:NextNumber(-1, 1), q:NextNumber(0, 1), q:NextNumber(-1, 1)).Unit, 1, 60, NumberRange.new(6, 12))
			end
		end
		if not reduced then
			state.light.Enabled = pinch < 0.9
			local F = LOOK.flash
			local spike = if f < 0.25 then (F.light - B.light.brightness) * (1 - f / 0.25) ^ 2 else 0
			state.light.Brightness = (B.light.brightness + spike) * (1 - pinch)
			state.light.Range = lerp(F.lightRange, B.light.range, math.clamp(f / 0.25, 0, 1))
		end
	elseif not charging then
		state.light.Enabled = false
	end

	-- the six glass shields, an arrowhead ahead of the head
	local S = LOOK.shields
	for i, part in state.shields do
		if not firing or pinch >= 0.6 then
			move(m, part, HIDDEN)
			continue
		end
		local q = pick(window, 7, i)
		local turn = (i - 1) * TAU / S.count + q:NextNumber(-S.jitterTurn, S.jitterTurn)
		local lean = S.lean + q:NextNumber(-S.jitterLean, S.jitterLean)
		local outDir = frameCF.RightVector * math.cos(turn) + frameCF.UpVector * math.sin(turn)
		local normal = (outDir * math.cos(lean) + aim * math.sin(lean)).Unit
		local slant = (aim * math.cos(lean) - outDir * math.sin(lean)).Unit
		local centre = tipAt + aim * S.ahead + outDir * S.out
		part.Size = Vector3.new(1.73, 0.16, 2) * (S.size * q:NextNumber(0.92, 1.08))
		move(m, part, CFrame.fromMatrix(centre, normal:Cross(slant), normal, slant))
	end

	for i = usedFilaments + 1, #state.filaments do
		if not firing or pinch >= 0.85 or i > B.filaments then
			move(m, state.filaments[i].part, HIDDEN)
		end
	end
	for i = usedCrescents + 1, #state.crescents do
		placeCrescent(m, state.crescents[i], nil, 0)
	end
	Workspace:BulkMoveTo(m.parts, m.cframes, Enum.BulkMoveMode.FireCFrameChanged)
end

local function finish(state)
	for _, spot in state.particleSpots do
		Debris:AddItem(spot, 1) -- let the sparks already out finish
	end
	state.spot:Destroy()
	state.holder:Destroy()
end

function DeadeyeArt.update(_dt: number, now: number, folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local active = brand ~= nil and brand.kind == "beam" and started ~= nil and Movement.Brand.isActive(character, now)
		local state = states[character]
		if state and (not active or state.started ~= started) then
			finish(state)
			states[character] = nil
			state = nil
		end
		if active and state == nil then
			state = build(user, brand, started :: number, folder)
			states[character] = state
		end
		if state then
			seen[character] = true
			step(state, now)
		end
	end
	for character, state in states do
		if not seen[character] then
			finish(state)
			states[character] = nil
		end
	end
end

return DeadeyeArt
