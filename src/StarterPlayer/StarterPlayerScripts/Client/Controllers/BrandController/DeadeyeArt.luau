--[[
	BrandController.DeadeyeArt: what the Deadeye Brand looks like.

	The look the user picked on 2026-12-01 ("lets go with the gold version"),
	previewed in Blender by tools/vfx/deadeye_anime_beam.py and matched to a
	reference screenshot they gave: anime, but not flat cartoon. Crisp
	silhouettes with a colour ramp INSIDE each piece (white-hot -> warm ->
	gold -> ember), light adding up where pieces cross, no black outlines,
	pieces that switch to new shapes every few frames instead of easing. The
	ramps are baked into the textures (tools/vfx/draw_deadeye_gold.py), so
	everything here is tinted white.

	Following the Brand's phases (Shared.Movement.Brand):

	  Rifle    in the right hand from the Brand's sniperIn to sniperOut
	           (meshes from ReplicatedStorage.Art.deadeye, placed by
	           Shared.Tables.DeadeyeArtTable).
	  Wind-up  a ragged burst at the muzzle, crackling (a new drawing every
	           few frames) and growing; filaments streaking in to the muzzle,
	           more and more of them; crescents snapping round it near the
	           end; a gold light building.
	  Release  the burst flares huge for two frames; teardrop sparks and
	           dark debris are thrown out.
	  Beam     a white-hot core seen through a gold glow shell, both swapping
	           shape and width every few frames, its head racing out to the
	           Brand's reach or the first solid thing (BrandService measures
	           hits along the same line); dozens of filaments streaming along
	           it; big tilted crescents snapping round it; sparks peeling off;
	           six glass shields as an arrowhead ahead of the head.
	  End      it pinches out (shell first, then the core) and bursts into
	           sparks along its whole length.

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

-- The ramp's colours (the filaments' ColorSequence; the textures carry the rest).
local HOT = Color3.fromRGB(255, 255, 246)
local WARM = Color3.fromRGB(255, 238, 150)
local GOLDEN = Color3.fromRGB(255, 196, 64)
local EMBER = Color3.fromRGB(255, 132, 36)

local LOOK = {
	rifle = {
		wood = Color3.fromRGB(104, 66, 42),
		steel = Color3.fromRGB(52, 54, 62),
		brass = Color3.fromRGB(196, 158, 82),
	},
	muzzleGuess = Vector3.new(0.42, 0, -5.4), -- from the root, while the rifle isn't in the hand
	ahead = 0.35, -- studs in front of the muzzle the effect starts
	step = 1 / 20, -- seconds a random pick holds: shapes switch, they don't ease
	charge = {
		burst = { 0.7, 3.2 }, -- studs across, start and end of the wind-up
		filaments = { 4, 18 }, -- how many are streaking in, start and end
		filamentFrom = { 2, 5.5 }, -- studs out they start
		crescentsFrom = 0.45, -- share of the wind-up after which crescents snap round it
		light = { brightness = 5, range = { 6, 18 } },
	},
	flash = { size = { 6.5, 9 }, light = 9, lightRange = 30 },
	beam = {
		race = 0.12, -- seconds for the head to reach its length
		hold = 0.68, -- share of the beam's life before it pinches out
		core = { width = 2.5, brightness = 1.6, glow = 1, textureLength = 8, speed = 24 },
		-- glow: LightEmission. Full additive glow washes gold out to cream on a
		-- bright scene (checked in Studio), so only the core gets it
		shell = { width = 4.6, brightness = 1.1, glow = 0.25, textureLength = 10, speed = 16 },
		jitter = 0.07, -- share the widths jump by each pick
		burst = 4.4, -- studs across the burst feeding it at the muzzle
		head = 5.5, -- studs across the burst at the head
		filaments = 22,
		filamentRadius = { 1.7, 4.2 },
		filamentLength = { 8, 24 },
		filamentSpeed = { 90, 160 },
		filamentWidth = { 0.3, 0.6 },
		filamentGlow = 0.35,
		crescents = 5,
		crescentRadius = { 4.2, 6.4 },
		light = { brightness = 5, range = 22 },
	},
	shields = {
		count = 6,
		size = 2.3, -- scale of the 2-stud panel
		ahead = 2.2, -- studs ahead of the head
		out = 2.4, -- studs out from the line
		lean = math.rad(40),
		jitterTurn = 0.12,
		jitterLean = 0.1,
		colour = Color3.fromRGB(255, 240, 170),
		transparency = 0.55,
	},
	sparks = { start = 24, along = 3, finale = 30 },
	recast = 0.1, -- seconds between looks for the first solid thing along the beam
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

-- A Beam with the look's settings: white tint (the colour is in the texture),
-- additive, unlit.
local function beam(a0: Attachment, a1: Attachment, texture: string?): Beam
	local b = Instance.new("Beam")
	b.Attachment0 = a0
	b.Attachment1 = a1
	b.FaceCamera = true
	b.Segments = 1
	if texture then
		b.Texture = texture
		b.TextureMode = Enum.TextureMode.Wrap
	end
	b.Color = ColorSequence.new(Color3.new(1, 1, 1))
	b.Transparency = NumberSequence.new(0)
	b.LightEmission = 1
	b.LightInfluence = 0
	b.Enabled = false
	b.Parent = a0
	return b
end

-- The ragged burst: one drawing of the 2x2 sheet on a billboard.
type Burst = { gui: BillboardGui, image: ImageLabel }

local function burst(parent: Attachment): Burst
	local gui = Instance.new("BillboardGui")
	gui.LightInfluence = 0
	gui.Brightness = 2
	gui.AlwaysOnTop = false
	gui.Enabled = false
	local image = Instance.new("ImageLabel")
	image.BackgroundTransparency = 1
	image.Size = UDim2.fromScale(1, 1)
	image.Image = TEX.burst
	image.ImageRectSize = Vector2.new(512, 512)
	image.Parent = gui
	gui.Parent = parent
	return { gui = gui, image = image }
end

local function showBurst(b: Burst, on: boolean, size: number?, drawing: number?, spin: number?)
	b.gui.Enabled = on
	if on then
		local s = size :: number
		b.gui.Size = UDim2.fromScale(s, s)
		local i = ((drawing or 1) - 1) % 4
		b.image.ImageRectOffset = Vector2.new((i % 2) * 512, math.floor(i / 2) * 512)
		b.image.Rotation = spin or 0
	end
end

-- A crescent: a thin invisible part with the drawing on both faces.
local function crescent(parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = "DeadeyeCrescent"
	part.Size = Vector3.new(1, 1, 0.05)
	part.Transparency = 1
	inert(part)
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = Instance.new("SurfaceGui")
		gui.Face = face
		gui.LightInfluence = 0
		gui.Brightness = 1.6
		gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		gui.CanvasSize = Vector2.new(256, 256)
		local image = Instance.new("ImageLabel")
		image.BackgroundTransparency = 1
		image.Size = UDim2.fromScale(1, 1)
		image.Image = TEX.crescent
		image.Parent = gui
		gui.Parent = part
	end
	part.Parent = parent
	return part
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

	local spot = terrainSpot("DeadeyeMuzzle")
	local tip = terrainSpot("DeadeyeTip")

	-- the beam: the gold shell behind, the white-hot core in front
	local shell = beam(spot, tip, TEX.bodyA)
	shell.TextureLength = LOOK.beam.shell.textureLength
	shell.TextureSpeed = LOOK.beam.shell.speed / LOOK.beam.shell.textureLength
	shell.Brightness = LOOK.beam.shell.brightness
	shell.LightEmission = LOOK.beam.shell.glow
	local core = beam(spot, tip, TEX.coreA)
	core.TextureLength = LOOK.beam.core.textureLength
	core.TextureSpeed = LOOK.beam.core.speed / LOOK.beam.core.textureLength
	core.Brightness = LOOK.beam.core.brightness
	core.LightEmission = LOOK.beam.core.glow
	core.ZOffset = 0.2

	-- filaments: thin tapered streaks, hot at the head cooling to ember
	local filaments = {}
	local count = math.max(LOOK.beam.filaments, LOOK.charge.filaments[2])
	for i = 1, count do
		local head = terrainSpot("DeadeyeFilament")
		local tail = terrainSpot("DeadeyeFilament")
		local b = beam(head, tail, nil)
		b.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, HOT),
			ColorSequenceKeypoint.new(0.1, WARM),
			ColorSequenceKeypoint.new(0.45, GOLDEN),
			ColorSequenceKeypoint.new(1, EMBER),
		})
		b.Brightness = 1.2
		b.LightEmission = LOOK.beam.filamentGlow
		b.Width1 = 0
		b.ZOffset = 0.3
		table.insert(filaments, { beam = b, head = head, tail = tail, index = i })
	end

	-- crescents
	local crescents = {}
	for _ = 1, math.max(LOOK.beam.crescents, 2) do
		table.insert(crescents, crescent(holder))
	end

	-- the burst at the muzzle and at the head
	local muzzleBurst = burst(spot)
	local headBurst = burst(tip)

	-- the six glass shields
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

	-- light
	local light = Instance.new("PointLight")
	light.Color = GOLDEN
	light.Shadows = false
	light.Enabled = false
	light.Parent = spot

	-- sparks (teardrops along their flight) and dark debris
	local sparkSpot = terrainSpot("DeadeyeSparks")
	local sparks = emitter(sparkSpot, TEX.teardrop)
	sparks.Orientation = Enum.ParticleOrientation.VelocityParallel
	sparks.LightEmission = 1
	sparks.LightInfluence = 0
	sparks.Brightness = 2
	sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 0) })
	sparks.Squash = NumberSequence.new(1.2) -- long and thin along the flight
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
		spot = spot,
		tip = tip,
		core = core,
		shell = shell,
		filaments = filaments,
		crescents = crescents,
		muzzleBurst = muzzleBurst,
		headBurst = headBurst,
		shields = shields,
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

-- Throws `count` sparks from `at`, pointing roughly along `dir`.
local function throwSparks(state, at: Vector3, dir: Vector3, count: number, spread: number?, speed: NumberRange?)
	state.sparkSpot.WorldCFrame = CFrame.lookAt(at, at + dir)
	state.sparks.SpreadAngle = Vector2.new(spread or 70, spread or 70)
	state.sparks.Speed = speed or NumberRange.new(10, 26)
	state.sparks:Emit(count)
end

local function hideFilaments(state, from: number)
	for i = from, #state.filaments do
		state.filaments[i].beam.Enabled = false
	end
end

local function step(state, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local window = math.floor(elapsed / LOOK.step)
	local p = pick(window, 1)
	local reduced = FeelTuning.settings.flashReduction

	-- the rifle
	local hand = state.character:FindFirstChild("RightHand")
	local grip = hand and hand:FindFirstChild("RightGripAttachment")
	local rifleOut = elapsed >= (brand.sniperIn or 0) and elapsed < (brand.sniperOut or 0)
	local gripCF: CFrame? = nil
	if rifleOut and hand and hand:IsA("BasePart") and grip and grip:IsA("Attachment") then
		gripCF = hand.CFrame * grip.CFrame
	end
	local parts, cframes = {}, {}
	for _, piece in state.rifle do
		table.insert(parts, piece.part)
		table.insert(cframes, if gripCF then gripCF * CFrame.new(piece.spec.at) else HIDDEN)
	end

	local aim = Movement.Brand.aim(state.character)
	local muzzle = if gripCF
		then gripCF * DeadeyeArtTable.muzzle
		else (CFrame.lookAt(state.root.Position, state.root.Position + aim) * LOOK.muzzleGuess)
	local at = muzzle + aim * LOOK.ahead
	state.spot.WorldPosition = at
	local frameCF = CFrame.lookAt(at, at + aim)

	local draw = brand.drawSeconds or 0
	local chargeSeconds = brand.chargeSeconds or 0
	local beamSeconds = brand.beamSeconds or 0
	local c = elapsed - draw
	local f = c - chargeSeconds
	local charging = c >= 0 and c < chargeSeconds
	local firing = f >= 0 and f < beamSeconds

	-- -- the wind-up
	local C = LOOK.charge
	local usedFilaments = 0
	local usedCrescents = 0
	if charging then
		local u = c / chargeSeconds
		local size = lerp(C.burst[1], C.burst[2], u ^ 1.5)
		showBurst(state.muzzleBurst, true, size, window, p:NextNumber(0, 360))
		-- filaments streaking in to the muzzle
		local n = math.floor(lerp(C.filaments[1], C.filaments[2], u))
		for i = 1, math.min(n, #state.filaments) do
			local q = pick(window, 2, i)
			local dir = Vector3.new(q:NextNumber(-1, 1), q:NextNumber(-0.5, 1), q:NextNumber(-1, 1)).Unit
			local within = (elapsed % LOOK.step) / LOOK.step
			local dist = q:NextNumber(C.filamentFrom[1], C.filamentFrom[2]) * (1 - 0.5 * within)
			local len = q:NextNumber(1.2, 2.6)
			local fil = state.filaments[i]
			fil.head.WorldPosition = at + dir * dist
			fil.tail.WorldPosition = at + dir * (dist + len)
			fil.beam.Width0 = q:NextNumber(0.12, 0.22)
			fil.beam.Enabled = true
			usedFilaments = i
		end
		-- crescents snapping round it near the end
		if u > C.crescentsFrom then
			for i = 1, 2 do
				local q = pick(window, 3, i)
				local r = (1.2 + 1.6 * u) * q:NextNumber(0.9, 1.1)
				state.crescents[i].Size = Vector3.new(r * 2, r * 2, 0.05)
				table.insert(parts, state.crescents[i])
				table.insert(cframes, frameCF * CFrame.Angles(0, 0, q:NextNumber(0, TAU)) * CFrame.Angles(q:NextNumber(-0.6, 0.6), 0, 0))
				usedCrescents = i
			end
		end
		if not reduced then
			state.light.Enabled = true
			state.light.Brightness = C.light.brightness * u * u * p:NextNumber(0.85, 1.15)
			state.light.Range = lerp(C.light.range[1], C.light.range[2], u)
		end
	end

	-- -- the release: two frames of a huge flare, sparks and debris
	local F = LOOK.flash
	local flaring = f >= 0 and f < 2 * LOOK.step
	if flaring then
		local size = if f < LOOK.step then F.size[1] else F.size[2]
		if reduced then
			size *= 0.6
		end
		showBurst(state.muzzleBurst, true, size, window + 1, p:NextNumber(0, 360))
	end
	if f >= 0 and not state.fired then
		state.fired = true
		throwSparks(state, at, aim, LOOK.sparks.start, 75)
		state.debrisSpot.WorldPosition = at - Vector3.new(0, 1, 0)
		state.debris:Emit(10)
	end

	-- -- the beam
	local B = LOOK.beam
	local length = 0
	if firing then
		local k = f / beamSeconds
		if now - state.castAt >= LOOK.recast or state.length <= 0 then
			state.castAt = now
			state.length = beamLength(state, at, aim)
		end
		length = math.max(state.length, 1) * easeOut(f / B.race)
		state.tip.WorldPosition = at + aim * math.max(length, 0.5)
		local pinch = math.max(0, (k - B.hold) / (1 - B.hold)) ^ 1.5
		local jitter = 1 + B.jitter * p:NextNumber(-1, 1)
		local variant = window % 2 == 0

		local coreW = B.core.width * jitter * (1 - pinch)
		local shellW = B.shell.width * jitter * (1 - pinch * 1.15)
		state.core.Enabled = coreW > 0.05
		state.core.Width0, state.core.Width1 = coreW, coreW
		state.core.Texture = if variant then TEX.coreA else TEX.coreB
		state.shell.Enabled = shellW > 0.05
		state.shell.Width0, state.shell.Width1 = math.max(shellW, 0), math.max(shellW, 0)
		state.shell.Texture = if variant then TEX.bodyA else TEX.bodyB

		-- the burst feeding it at the muzzle, another at the head
		if not flaring then
			showBurst(state.muzzleBurst, pinch < 0.9, B.burst * (1 - pinch) * p:NextNumber(0.92, 1.08), window, p:NextNumber(0, 360))
		end
		showBurst(state.headBurst, pinch < 0.9, B.head * (1 - pinch) * p:NextNumber(0.9, 1.1), window + 2, p:NextNumber(0, 360))

		-- filaments streaming along it at different radii; some blink out
		-- for a moment (flashes, not bounces)
		if pinch < 0.85 then
			for i = 1, math.min(B.filaments, #state.filaments) do
				local q = Random.new(i * 1009 + 7)
				local angle = q:NextNumber(0, TAU)
				local radius = q:NextNumber(B.filamentRadius[1], B.filamentRadius[2]) * (1 - pinch)
				local span = q:NextNumber(B.filamentLength[1], B.filamentLength[2])
				local speed = q:NextNumber(B.filamentSpeed[1], B.filamentSpeed[2])
				local d = (q:NextNumber(0, length) + speed * f) % math.max(length - span, 1)
				local offset = (frameCF.RightVector * math.cos(angle) + frameCF.UpVector * math.sin(angle)) * radius
				local fil = state.filaments[i]
				fil.head.WorldPosition = at + aim * (d + span) + offset
				fil.tail.WorldPosition = at + aim * d + offset
				fil.beam.Width0 = q:NextNumber(B.filamentWidth[1], B.filamentWidth[2])
				fil.beam.Enabled = pick(window, 4, i):NextNumber() < 0.85
				usedFilaments = i
			end
		end

		-- crescents: tilted arcs wrapping the beam, a new set every pick
		if pinch < 0.7 then
			for i = 1, math.min(B.crescents, #state.crescents) do
				local q = pick(window, 5, i)
				local d = q:NextNumber(5, math.max(6, length - 4))
				local r = q:NextNumber(B.crescentRadius[1], B.crescentRadius[2]) * (1 - pinch)
				local part = state.crescents[i]
				part.Size = Vector3.new(r * 2, r * 2, 0.05)
				table.insert(parts, part)
				table.insert(cframes, CFrame.lookAt(at + aim * d, at + aim * (d + 1))
					* CFrame.Angles(0, 0, q:NextNumber(0, TAU))
					* CFrame.Angles(q:NextNumber(-0.9, 0.9), 0, 0))
				usedCrescents = i
			end
		end

		-- sparks peeling off along it, a few each pick
		if pinch < 0.8 and window ~= state.lastSparkWindow then
			state.lastSparkWindow = window
			for i = 1, LOOK.sparks.along do
				local q = pick(window, 6, i)
				local along = at + aim * q:NextNumber(2, math.max(3, length - 2))
				local out = (frameCF.RightVector * q:NextNumber(-1, 1) + frameCF.UpVector * q:NextNumber(-0.5, 1)).Unit
				throwSparks(state, along + out * shellW * 0.5, (out + aim * 0.6).Unit, 1, 30, NumberRange.new(6, 14))
			end
		end

		-- the end: as it pinches out it bursts into sparks along its length
		if k >= 0.8 and not state.finale then
			state.finale = true
			for i = 1, LOOK.sparks.finale do
				local q = Random.new(i * 37 + 1)
				local along = at + aim * (length * (i - 1 + q:NextNumber()) / LOOK.sparks.finale)
				throwSparks(state, along, Vector3.new(q:NextNumber(-1, 1), q:NextNumber(0, 1), q:NextNumber(-1, 1)).Unit, 1, 60, NumberRange.new(6, 12))
			end
		end

		-- the six glass shields, an arrowhead ahead of the head
		local S = LOOK.shields
		local tipAt = at + aim * length
		for i, part in state.shields do
			if pinch >= 0.6 then
				table.insert(parts, part)
				table.insert(cframes, HIDDEN)
				continue
			end
			local q = pick(window, 7, i)
			local turn = (i - 1) * TAU / S.count + q:NextNumber(-S.jitterTurn, S.jitterTurn)
			local lean = S.lean + q:NextNumber(-S.jitterLean, S.jitterLean)
			local outDir = frameCF.RightVector * math.cos(turn) + frameCF.UpVector * math.sin(turn)
			local normal = (outDir * math.cos(lean) + aim * math.sin(lean)).Unit
			local slant = (aim * math.cos(lean) - outDir * math.sin(lean)).Unit
			local centre = tipAt + aim * S.ahead + outDir * S.out
			local size = S.size * q:NextNumber(0.92, 1.08)
			part.Size = Vector3.new(1.73, 0.16, 2) * size
			table.insert(parts, part)
			table.insert(cframes, CFrame.fromMatrix(centre, normal:Cross(slant), normal, slant))
		end

		if not reduced then
			state.light.Enabled = pinch < 0.9
			local spike = if f < 0.25 then (F.light - B.light.brightness) * (1 - f / 0.25) ^ 2 else 0
			state.light.Brightness = (B.light.brightness + spike) * (1 - pinch)
			state.light.Range = lerp(F.lightRange, B.light.range, math.clamp(f / 0.25, 0, 1))
		end
	else
		state.core.Enabled = false
		state.shell.Enabled = false
		showBurst(state.headBurst, false)
		if not charging and not flaring then
			showBurst(state.muzzleBurst, false)
			state.light.Enabled = false
		end
		for _, part in state.shields do
			table.insert(parts, part)
			table.insert(cframes, HIDDEN)
		end
	end

	hideFilaments(state, usedFilaments + 1)
	for i = usedCrescents + 1, #state.crescents do
		table.insert(parts, state.crescents[i])
		table.insert(cframes, HIDDEN)
	end
	Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
end

local function finish(state)
	for _, fil in state.filaments do
		fil.head:Destroy()
		fil.tail:Destroy()
	end
	for _, spot in state.particleSpots do
		Debris:AddItem(spot, 1) -- let the sparks already out finish
	end
	state.spot:Destroy()
	state.tip:Destroy()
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
