--!strict
--[[
	ArmadilloRenderer.Look: Ironsides drawn on this device.

	The Blender boss (tools/monsters/armadillo.py; Tables.ArmadilloMesh;
	ReplicatedStorage.Art.armadillo, Tables.MonsterArt.armadillo): a skinned
	body on bones, rigid pieces riding the bones (shell, crystals, hat,
	cigar, cannon, boots ...), and a separate ball for rolling that shows
	nothing but shell and starsteel (user, 2026-12-04: "when he is rolling, it
	would only show the ball, no eyes, no cigar, no cannon"). Until the art
	arrives it is a STAND-IN of plain blocks in the same places, posed the
	same way; the controller builds it again when the art loads.

	Posing: each bone turns about its joint by a rotation in the model's own
	axes (forward kinematics, `deltas`), carrying its children and pieces;
	the whole body rides the base frame. Warnings, the cannonball in
	flight, dust, sparks and shakes are drawn here too.
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Armadillo = require(ReplicatedStorage.Shared.Monsters.Armadillo)
local ArmadilloMesh = require(ReplicatedStorage.Shared.Tables.ArmadilloMesh)
local CameraShake = require(script.Parent.Parent.Feel.CameraShake)
local Cannon = require(script.Parent.Cannon)
local Combo = require(script.Parent.Combo)
local Ease = require(script.Parent.Ease)
local Reactions = require(script.Parent.Reactions)
local RockArt = require(script.Parent.Parent.ScorpionRenderer.RockArt)

local Look = {}

local MESH = ArmadilloMesh :: any
local S = Armadillo.SCALE
local ROOT_Y = Armadillo.ROOT_Y
local CO = Armadillo.COMBO
local HU = Armadillo.HURL
local PK = Armadillo.PICKUP
local RG = Armadillo.RAGE
local LG = Armadillo.LUNGE
local SWP = Armadillo.SWEEP
local CR = Armadillo.CRASH
local DZ = Armadillo.DAZED
local C = Armadillo.CANNON
local R = Armadillo.ROLL
local P = Armadillo.POUND
local CU = Armadillo.CURL
local ART_KEY = "armadillo"
local UP = Vector3.yAxis
local TAU = 2 * math.pi

local PAINTED = Color3.new(1, 1, 1) -- painted meshes carry their own colours
local STARSTEEL = Color3.fromRGB(104, 212, 250)
local STARSTEEL_ENRAGED = Color3.fromRGB(150, 236, 255)
local EYE = Color3.fromRGB(255, 92, 40)
local EYE_ENRAGED = Color3.fromRGB(255, 36, 24)
local EMBER = Color3.fromRGB(255, 128, 48)
local WARN = Color3.fromRGB(255, 72, 48)
local DUST = Color3.fromRGB(196, 164, 118)
local SMOKE = Color3.fromRGB(120, 116, 110)
local SPARK = Color3.fromRGB(255, 236, 170)
local IRON = Color3.fromRGB(34, 32, 30)
local STAND_IN = {
	hide = Color3.fromRGB(112, 86, 66),
	shell = Color3.fromRGB(52, 50, 48),
	dress = Color3.fromRGB(46, 34, 26),
	brass = Color3.fromRGB(98, 78, 52),
}

local SOUNDS = {
	roar = 9113980319, -- "Creature Mix Giant Crab Monster Roar Growl 1" (ProSoundEffects), played low
	cannon = 86043814502994, -- the Judge's blast, played low
	boom = 9114036511, -- "Deep Impacts 7" (ProSoundEffects): landings, the crash
	rumble = 9125876218, -- "Rock Scrape Deep Bouncy Drags Rumbling Clunk" (ProSoundEffects), looped while it rolls
	clank = 9113634061, -- "Bullets Metallic 4" (ProSoundEffects): a shot glancing off the shell
	shatter = 93220377112152, -- stone breaking: a crystal bursting
	chime = 9119669160, -- a short pop, high: the starsteel
	whoosh = 138269694368715,
}

local WARN_LIFT = 0.15 -- studs warnings float over the ground
local FAN_SLICES = 10
local WALK_STRIDE = 7 -- studs a full step cycle covers
local EYE_FLARE = Color3.fromRGB(255, 236, 200) -- its eyes, white-hot, as a shot hurts it
local SQUINT = 0.55 -- share of its eyes' height that narrows as it flinches
local GRUNT_GAP = 0.8 -- seconds between grunts as it is shot
local GRUNT_LENGTH = 0.45 -- seconds of the roar played as a grunt
local STARS = 3 -- sparks circling its head while dazed
local CANNON_REST_HEIGHT = 2.9 -- studs the cannon's middle sits above the sand, lying on its side
local CANNON_TUMBLE = 2 -- turns end over end as it flies
local HOIST_LIFT = Vector3.new(-1, 5, 2) -- studs the cannon is hoisted (model axes) over its shoulder ...
local HOIST_TIP = 1.1 -- ... and tipped back, radians
local AIM_LINE = 70 -- studs the cannon's aim line runs out along the ground
local SHELL_TRAIL = 0.5 -- chance a frame the flying ball leaves a puff of smoke
local HIT_SHAKE = 0.35 -- the camera's jolt for whoever is close when a blow lands ...
local HIT_SHAKE_REACH = 30 -- ... studs out
local STAR_ORBIT = 2.4 -- studs round
local STAR_RATE = 6 -- radians a second
local STAR_LIFT = 3 -- studs over its hat
local STEP_DUST = 0.4 -- walking at least this hard, its steps kick up dust
local SMOKE_EVERY = { 1.2, 2.6 } -- seconds between puffs off the cigar
local GLANCE_GAP = 0.06 -- seconds between ricochet effects (a fast gun's hits share one)
local SHELL_SIZE = 2.4 -- studs across a cannonball as drawn

type Piece = {
	part: BasePart,
	bone: string?, -- rides this bone (nil: the ball's pieces)
	rest: CFrame, -- in the model's frame at rest (ball pieces: from the ball's middle)
	role: string,
	crystal: number?, -- one of the breakable crystals
	gun: boolean, -- the cannon's: it kicks up in its arm as it fires (Cannon.gunFrame)
}

type Flash = { part: BasePart, born: number, bit: Bit, velocity: Vector3 }

export type Look = {
	model: Model,
	root: BasePart,
	folder: Model,
	meshes: boolean,
	shown: boolean,
	rootPart: BasePart?,
	bones: { Bone }, -- the skinned body's bones, parents first
	restMS: { [string]: CFrame }, -- each bone at rest, in the model's frame
	pieces: { Piece }, -- standing (and the skinned body, on Torso)
	ballPieces: { Piece },
	ballShown: boolean?, -- which set is showing (nil: neither set up yet)
	spin: CFrame, -- the ball's turn about its middle
	lastBase: Vector3?,
	walkPhase: number,
	broken: { boolean },
	enraged: boolean,
	warns: { [string]: BasePart },
	flashes: { Flash },
	shell: { part: BasePart, id: number, from: Vector3, dir: Vector3, at: number }?, -- the cannonball in flight (ShellId)
	shellSeen: number, -- the last ShellId whose flight began here ...
	burstSeen: number, -- ... and the last ShellHitId that burst
	stateAt: number,
	state: string,
	cues: { [string]: boolean },
	smokeNext: number,
	glanceAt: number,
	bounceSeen: number?,
	voice: Sound,
	rumble: Sound,
	muzzleAt: Vector3?,
	muzzleDir: Vector3?, -- the way the muzzle points, as drawn last
	loose: { { part: BasePart, rest: CFrame } }, -- the cannon on its own: thrown, or lying on the sand
	gunWorld: CFrame?, -- where the held cannon was last drawn (its middle)
	loaded: BasePart, -- the ball being loaded into the cannon
	clock: number, -- the time of the last pose (effects are timed by it)
	hitAt: number, -- the last hit that made it flinch (pose clock) ...
	hitPower: number, -- ... and how hard (Reactions.flinch)
	gruntAt: number,
	flared: boolean, -- its eyes were flared or squinting last pose
	eyes: { { part: BasePart, size: Vector3 } },
	stars: { BasePart },
	stepSign: number, -- which way its stride was swinging last pose
}

-- Building ---------------------------------------------------------------------------

local function art(): Instance?
	local folder = ReplicatedStorage:FindFirstChild("Art")
	return folder and folder:FindFirstChild(ART_KEY)
end

function Look.meshesReady(): boolean
	return art() ~= nil
end

local function scaled(frame: CFrame): CFrame
	return CFrame.new(frame.Position * S) * frame.Rotation
end

local function dress(p: BasePart, colour: Color3, role: string)
	p.Color = colour
	-- Matte, as the other monsters; the glowing pieces Neon.
	p.Material = if role == "glow" or role == "eye" or role == "ember" then Enum.Material.Neon else Enum.Material.Fabric
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = role == "paint"
	p.Massless = true
end

local function roleColour(role: string, standIn: Color3?): Color3
	if role == "glow" then
		return STARSTEEL
	elseif role == "eye" then
		return EYE
	elseif role == "ember" then
		return EMBER
	end
	return standIn or PAINTED
end

local function crystalOf(name: string): number?
	local digits = string.match(name, "^Crystal(%d+)$") or string.match(name, "^BallCrystal(%d+)$")
	return if digits then tonumber(digits) else nil
end

-- A stand-in colour for a piece by what it is.
local function standInColour(name: string): Color3
	if string.find(name, "Shell") or string.find(name, "Armour") or string.find(name, "Plate") or string.find(name, "Club") or name == "Ball" then
		return STAND_IN.shell
	elseif name == "Cannon" or name == "Bandolier" then
		return STAND_IN.brass
	elseif string.find(name, "Boot") or name == "Hat" or name == "Cigar" then
		return STAND_IN.dress
	end
	return STAND_IN.hide
end

local function block(look: Look, size: Vector3, colour: Color3, role: string, round: boolean?): BasePart
	local p = Instance.new("Part")
	p.Shape = if round then Enum.PartType.Ball else Enum.PartType.Block
	p.Size = size
	dress(p, colour, role)
	p.Parent = look.folder
	return p
end

-- Plain blocks where the mesh's pieces and bones are.
local function standIn(look: Look)
	for name, info in MESH.bones do
		local from, to = (info.head :: Vector3) * S, (info.tail :: Vector3) * S
		look.restMS[name] = CFrame.lookAt(from, to)
		local length = (to - from).Magnitude
		local width = if name == "Torso" then 6 elseif string.find(name, "Tail") then 1.4 else 2
		local p = block(look, Vector3.new(width, width, math.max(length, 0.5)), STAND_IN.hide, "paint")
		table.insert(look.pieces, { part = p, bone = name, rest = CFrame.lookAt((from + to) / 2, to), role = "paint", gun = false })
	end
	for name, info in MESH.rigid do
		local role = info.role :: string
		local p = block(look, (info.size :: Vector3) * S, roleColour(role, standInColour(name)), role)
		table.insert(look.pieces, { part = p, bone = info.bone, rest = CFrame.new((info.at :: Vector3) * S), role = role, crystal = crystalOf(name), gun = Cannon.isGun(name) })
	end
	local centre = (MESH.ballCentre :: Vector3) * S
	for name, info in MESH.ball do
		local role = info.role :: string
		local round = name == "Ball"
		local size = if round then Vector3.one * (Armadillo.BALL_RADIUS * 2) else (info.size :: Vector3) * S
		local p = block(look, size, roleColour(role, standInColour(name)), role, round)
		table.insert(look.ballPieces, { part = p, rest = CFrame.new((info.at :: Vector3) * S - centre), role = role, crystal = crystalOf(name) })
	end
end

-- The Blender boss: the skinned body on its bones, and the pieces.
local function meshes(look: Look, source: Instance, template: MeshPart, rootTemplate: BasePart)
	look.meshes = true
	local rootPart = rootTemplate:Clone()
	dress(rootPart, PAINTED, "paint")
	rootPart.Transparency = 1
	rootPart.CastShadow = false
	rootPart.Size = Vector3.new(0.2, 0.2, 0.2)
	look.rootPart = rootPart
	for _, item in rootPart:GetDescendants() do
		if item:IsA("Bone") then
			table.insert(look.bones, item)
			item.CFrame = CFrame.new(item.CFrame.Position * S) * item.CFrame.Rotation -- (Size scaling leaves bones alone)
		end
	end
	for _, item in rootTemplate:GetDescendants() do
		if item:IsA("Bone") then
			look.restMS[item.Name] = scaled(rootTemplate.CFrame:ToObjectSpace(item.WorldCFrame))
		end
	end
	rootPart.Parent = look.folder

	-- The skin follows its bones wherever the part is, but it is drawn (and
	-- culled) by the part's box, so the part goes where the body is too.
	local body = template:Clone()
	dress(body, PAINTED, "paint")
	body.Size = template.Size * S
	body.Parent = look.folder
	table.insert(look.pieces, { part = body, bone = nil, rest = scaled(rootTemplate.CFrame:ToObjectSpace(template.CFrame)), role = "paint", gun = false })

	local centre = (MESH.ballCentre :: Vector3) * S
	local function add(name: string, info: any, list: { Piece }, inBall: boolean)
		local partTemplate = source:FindFirstChild(name)
		if partTemplate == nil or not partTemplate:IsA("MeshPart") then
			warn("[ArmadilloRenderer] the art has no piece " .. name)
			return
		end
		local role = info.role :: string
		local p = partTemplate:Clone()
		dress(p, roleColour(role, nil), role)
		p.Size = partTemplate.Size * S
		p.Parent = look.folder
		local rest = scaled(rootTemplate.CFrame:ToObjectSpace(partTemplate.CFrame))
		if inBall then
			rest = CFrame.new(rest.Position - centre) * rest.Rotation
		end
		table.insert(list, { part = p, bone = if inBall then nil else info.bone, rest = rest, role = role, crystal = crystalOf(name), gun = not inBall and Cannon.isGun(name) })
	end
	for name, info in MESH.rigid do
		add(name, info, look.pieces, false)
	end
	for name, info in MESH.ball do
		add(name, info, look.ballPieces, true)
	end
end

local function sound(parent: Instance, id: number, volume: number, looped: boolean?): Sound
	local s = Instance.new("Sound")
	s.SoundId = "rbxassetid://" .. id
	s.Volume = volume
	s.Looped = looped == true
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 24
	s.RollOffMaxDistance = 300
	s.Parent = parent
	return s
end

local function soundAt(position: Vector3, id: number, volume: number, speed: number)
	local holder = Instance.new("Attachment")
	holder.WorldPosition = position
	holder.Parent = Workspace.Terrain
	local s = sound(holder, id, volume)
	s.PlaybackSpeed = speed
	s:Play()
	Debris:AddItem(holder, 8)
end

function Look.new(model: Model, root: BasePart): Look
	local folder = Instance.new("Model")
	folder.Name = "Look"
	Instance.new("AnimationController").Parent = folder -- skinned meshes deform under one
	local look: Look = {
		model = model,
		root = root,
		folder = folder,
		meshes = false,
		shown = true,
		rootPart = nil,
		bones = {},
		restMS = {},
		pieces = {},
		ballPieces = {},
		ballShown = nil,
		spin = CFrame.identity,
		lastBase = nil,
		walkPhase = 0,
		broken = {},
		enraged = false,
		warns = {},
		flashes = {},
		shell = nil,
		shellSeen = (model:GetAttribute("ShellId") :: number?) or 0, -- (one fired before this device saw it isn't replayed)
		burstSeen = (model:GetAttribute("ShellHitId") :: number?) or 0,
		stateAt = -1,
		state = "idle",
		cues = {},
		smokeNext = 0,
		glanceAt = -math.huge,
		bounceSeen = nil,
		voice = sound(root, SOUNDS.roar, 1.4),
		rumble = sound(root, SOUNDS.rumble, 0.9, true),
		muzzleAt = nil,
		muzzleDir = nil,
		loose = {},
		gunWorld = nil,
		loaded = nil :: any, -- (made below)
		clock = 0,
		hitAt = -math.huge,
		hitPower = 0,
		gruntAt = -math.huge,
		flared = false,
		eyes = {},
		stars = {},
		stepSign = 0,
	}
	look.voice.PlaybackSpeed = 0.7
	look.rumble.PlaybackSpeed = 0.8
	local loaded = Instance.new("Part")
	loaded.Name = "LoadedBall"
	loaded.Shape = Enum.PartType.Ball
	loaded.Size = Vector3.one * SHELL_SIZE
	dress(loaded, IRON, "paint")
	loaded.Transparency = 1
	loaded.Parent = folder
	look.loaded = loaded
	for _ = 1, STARS do
		local star = Instance.new("Part")
		star.Name = "DizzyStar"
		star.Size = Vector3.new(0.6, 0.6, 0.6)
		dress(star, SPARK, "glow")
		star.Transparency = 1
		star.Parent = folder
		table.insert(look.stars, star)
	end

	local source = art()
	local template = source and source:FindFirstChild("Body")
	local rootTemplate = source and source:FindFirstChild("RootPart")
	if source and template and template:IsA("MeshPart") and rootTemplate and rootTemplate:IsA("BasePart") then
		meshes(look, source, template, rootTemplate)
	else
		standIn(look)
	end
	local cannonRest: CFrame? = nil
	for _, piece in look.pieces do
		if piece.role == "eye" then
			table.insert(look.eyes, { part = piece.part, size = piece.part.Size })
		end
		if piece.part.Name == "Cannon" then
			cannonRest = piece.rest
		end
	end
	for _, piece in look.pieces do
		if piece.gun and cannonRest then
			local copy = piece.part:Clone()
			copy.Name = "Loose" .. piece.part.Name
			copy.Transparency = 1
			copy.Parent = folder
			table.insert(look.loose, { part = copy, rest = cannonRest:Inverse() * piece.rest })
		end
	end
	folder.Parent = model
	return look
end

local function clearWarns(look: Look)
	for key, part in look.warns do
		part:Destroy()
		look.warns[key] = nil
	end
end

local function clearShells(look: Look)
	local shell = look.shell
	if shell then
		shell.part:Destroy()
		look.shell = nil
	end
end

function Look.destroy(look: Look)
	look.folder:Destroy()
	clearWarns(look)
	clearShells(look)
	for _, flash in look.flashes do
		flash.part:Destroy()
	end
	look.voice:Destroy()
	look.rumble:Destroy()
end

-- Effects ----------------------------------------------------------------------------

-- A flat-coloured bit: born at `at`, it flies at `velocity` (pulled down
-- by `fall`), grows or shrinks from `size` to `sizeTo` and snaps off after
-- `life` seconds (the game's VFX style: nothing fades).
type Bit = {
	at: Vector3,
	colour: Color3,
	neon: boolean,
	round: boolean,
	size: number,
	sizeTo: number,
	life: number,
	velocity: Vector3,
	fall: number,
}

local SPARK_FALL = 30 -- studs a second squared: sparks arc down

local function flash(look: Look, fx: Instance, bit: Bit)
	local p = Instance.new("Part")
	p.Shape = if bit.round then Enum.PartType.Ball else Enum.PartType.Block
	p.Size = Vector3.one * bit.size
	p.Color = bit.colour
	p.Material = if bit.neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.CFrame = CFrame.new(bit.at) * CFrame.Angles(math.random() * TAU, math.random() * TAU, 0)
	p.Parent = fx
	table.insert(look.flashes, { part = p, born = look.clock, bit = bit, velocity = bit.velocity })
end

local function stepFlashes(look: Look, dt: number)
	local now = look.clock
	for i = #look.flashes, 1, -1 do
		local f = look.flashes[i]
		local bit = f.bit
		local u = (now - f.born) / bit.life
		if u >= 1 then
			f.part:Destroy()
			table.remove(look.flashes, i)
			continue
		end
		f.part.Size = Vector3.one * math.max(bit.size + (bit.sizeTo - bit.size) * u, 0.05)
		f.velocity -= Vector3.new(0, bit.fall * dt, 0)
		f.part.CFrame += f.velocity * dt
	end
end

local function dust(look: Look, fx: Instance, at: Vector3, count: number, spread: number, size: number)
	for _ = 1, count do
		local off = Vector3.new(math.random() - 0.5, 0, math.random() - 0.5) * spread
		flash(look, fx, {
			at = at + off,
			colour = DUST,
			neon = false,
			round = true,
			size = size,
			sizeTo = 0,
			life = 0.5 + math.random() * 0.4,
			velocity = off * 1.5 + Vector3.new(0, 3 + math.random() * 3, 0),
			fall = 0,
		})
	end
end

local function sparks(look: Look, fx: Instance, at: Vector3, colour: Color3, count: number, speed: number, size: number)
	for _ = 1, count do
		local dir = Vector3.new(math.random() - 0.5, math.random() * 0.8, math.random() - 0.5)
		dir = if dir.Magnitude > 1e-3 then dir.Unit else UP
		flash(look, fx, {
			at = at,
			colour = colour,
			neon = true,
			round = false,
			size = size,
			sizeTo = 0,
			life = 0.25 + math.random() * 0.2,
			velocity = dir * speed * (0.6 + math.random() * 0.6),
			fall = SPARK_FALL,
		})
	end
end

local function smoke(look: Look, fx: Instance, at: Vector3, size: number, sizeTo: number, life: number, velocity: Vector3)
	flash(look, fx, { at = at, colour = SMOKE, neon = false, round = true, size = size, sizeTo = sizeTo, life = life, velocity = velocity, fall = 0 })
end

-- The ground and camera shake for this player near `point` (none without a character).
local function shake(point: Vector3, strength: number, reach: number)
	local player = Players.LocalPlayer
	local character = player and player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return
	end
	local distance = (root.Position - point).Magnitude
	if distance < reach then
		CameraShake.addTrauma(strength * (1 - distance / reach))
	end
end

local function blast(look: Look, fx: Instance, at: Vector3, radius: number)
	flash(look, fx, { at = at, colour = EMBER, neon = true, round = true, size = radius * 0.5, sizeTo = radius * 1.1, life = 0.18, velocity = Vector3.zero, fall = 0 })
	for _ = 1, 6 do
		local off = Vector3.new(math.random() - 0.5, math.random() * 0.6, math.random() - 0.5) * radius
		smoke(look, fx, at + off, radius * 0.35, 0, 0.7 + math.random() * 0.4, off * 0.8 + Vector3.new(0, 6, 0))
	end
end

-- The cannon going off: a flash out of the muzzle, a burst of smoke along
-- the shot's way that rolls out and rises, and a jolt for anyone near.
local FIRE_FLASH = 5.5 -- studs across the muzzle flash at its biggest
local FIRE_SMOKE = 9 -- puffs of smoke
local FIRE_SHAKE = 0.45
local FIRE_SHAKE_REACH = 70

local function fireBlast(look: Look, fx: Instance, at: Vector3, dir: Vector3)
	flash(look, fx, { at = at + dir * 1.5, colour = EMBER, neon = true, round = true, size = FIRE_FLASH * 0.6, sizeTo = FIRE_FLASH, life = 0.16, velocity = dir * 10, fall = 0 })
	flash(look, fx, { at = at + dir * 3, colour = SPARK, neon = true, round = true, size = FIRE_FLASH * 0.4, sizeTo = 0, life = 0.1, velocity = dir * 30, fall = 0 })
	for k = 1, FIRE_SMOKE do
		local spread = Vector3.new(math.random() - 0.5, math.random() - 0.3, math.random() - 0.5) * 3
		smoke(look, fx, at + dir * (1 + k * 0.6) + spread * 0.3, 1.6 + math.random(), 3.2 + math.random() * 1.5, 1.1 + math.random() * 0.6, dir * (14 - k) + spread + Vector3.new(0, 2.5, 0))
	end
	shake(at, FIRE_SHAKE, FIRE_SHAKE_REACH)
end

-- Warnings ---------------------------------------------------------------------------

local function warnPart(look: Look, fx: Instance, key: string, shape: Enum.PartType?): BasePart
	local part = look.warns[key]
	if part == nil then
		local p = if shape == Enum.PartType.Wedge then Instance.new("WedgePart") else Instance.new("Part")
		if p:IsA("Part") then
			p.Shape = shape or Enum.PartType.Block
		end
		p.Color = WARN
		p.Transparency = 0.45
		p.Material = Enum.Material.SmoothPlastic
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Parent = fx
		look.warns[key] = p
		part = p
	end
	return part :: BasePart
end

local function dropWarn(look: Look, key: string)
	local part = look.warns[key]
	if part then
		part:Destroy()
		look.warns[key] = nil
	end
end

-- A flat red disc on the ground, `share` (0..1) grown.
local function discWarn(look: Look, fx: Instance, key: string, at: Vector3, radius: number, share: number)
	local disc = warnPart(look, fx, key, Enum.PartType.Cylinder)
	local width = radius * 2 * math.clamp(share, 0.15, 1)
	disc.Size = Vector3.new(0.12, width, width)
	disc.CFrame = CFrame.new(at.X, at.Y + WARN_LIFT, at.Z) * CFrame.Angles(0, 0, math.pi / 2)
end

local function stripWarn(look: Look, fx: Instance, key: string, from: Vector3, dir: Vector3, length: number, width: number)
	local strip = warnPart(look, fx, key)
	local mid = from + dir * (length / 2)
	strip.Size = Vector3.new(width, 0.12, math.max(length, 0.2))
	strip.CFrame = CFrame.lookAt(Vector3.new(mid.X, from.Y + WARN_LIFT, mid.Z), Vector3.new(mid.X, from.Y + WARN_LIFT, mid.Z) + dir)
end

-- A wedge laid flat as the right triangle o, m, p (the right angle at m).
local function rightTriangle(part: BasePart, o: Vector3, m: Vector3, p: Vector3)
	local up, back = o - m, p - m
	local y, z = up.Unit, -back.Unit
	part.Size = Vector3.new(0.12, up.Magnitude, back.Magnitude)
	part.CFrame = CFrame.fromMatrix((o + p) / 2, y:Cross(z), y, z)
end

local function fanWarn(look: Look, fx: Instance, centre: Vector3, facing: Vector3, arc: number, radius: number)
	local mid = math.atan2(-facing.X, -facing.Z)
	local function dirOf(angle: number): Vector3
		return Vector3.new(-math.sin(angle), 0, -math.cos(angle))
	end
	local at = centre + Vector3.new(0, WARN_LIFT, 0)
	for i = 1, FAN_SLICES do
		local a0 = mid - arc / 2 + arc * (i - 1) / FAN_SLICES
		local a1 = mid - arc / 2 + arc * i / FAN_SLICES
		local p0, p1 = at + dirOf(a0) * radius, at + dirOf(a1) * radius
		local m = (p0 + p1) / 2
		rightTriangle(warnPart(look, fx, "fan" .. (2 * i - 1), Enum.PartType.Wedge), at, m, p0)
		rightTriangle(warnPart(look, fx, "fan" .. (2 * i), Enum.PartType.Wedge), at, m, p1)
	end
end

local function dropFan(look: Look)
	for i = 1, 2 * FAN_SLICES do
		dropWarn(look, "fan" .. i)
	end
end

local function warnings(look: Look, fx: Instance, state: string, t: number, now: number, base: CFrame)
	local model = look.model
	local ground = base.Position
	local facing = Vector3.new(base.LookVector.X, 0, base.LookVector.Z)
	facing = if facing.Magnitude > 1e-3 then facing.Unit else Vector3.new(0, 0, -1)

	local count = (model:GetAttribute("ComboHits") :: number?) or 2
	local hits = Armadillo.comboHits(count, (model:GetAttribute("ComboHold") :: number?) or 0)
	local fanning = false
	for k = 1, math.min(#hits, 2) do
		fanning = fanning or (state == "combo" and t >= hits[k] - CO.warn and t < hits[k])
	end
	if fanning then
		fanWarn(look, fx, ground, facing, CO.arc, CO.reach)
	else
		dropFan(look)
	end
	if state == "combo" and count >= 3 and t >= hits[2] + 0.1 and t < hits[3] then
		stripWarn(look, fx, "slam", ground, facing, CO.slamReach, CO.slamWidth)
	else
		dropWarn(look, "slam")
	end
	local hurlTo = model:GetAttribute("HurlTo")
	if state == "hurl" and typeof(hurlTo) == "Vector3" and t < HU.windup + HU.flight then
		discWarn(look, fx, "hurl", hurlTo, HU.radius, math.clamp(t / (HU.windup + HU.flight), 0.3, 1))
	else
		dropWarn(look, "hurl")
	end
	if state == "rage" and t >= 0.2 and t < RG.blast then
		discWarn(look, fx, "rage", ground, RG.radius, (t - 0.2) / (RG.blast - 0.2))
	else
		dropWarn(look, "rage")
	end

	if state == "roll" and t >= R.curl and t < Armadillo.rollGo() then
		-- The line it will roll along: on to the rim.
		local arena = model:GetAttribute("Arena")
		local length = 40
		if typeof(arena) == "Vector3" then
			local o = Vector3.new(ground.X - arena.X, 0, ground.Z - arena.Z)
			local b = o:Dot(facing)
			local disc = b * b - (o:Dot(o) - Armadillo.RIM * Armadillo.RIM)
			length = if disc > 0 then math.max(-b + math.sqrt(disc), 0) + Armadillo.BALL_RADIUS else 0
		end
		stripWarn(look, fx, "roll", ground, facing, length, Armadillo.BALL_RADIUS * 2)
	else
		dropWarn(look, "roll")
	end

	local poundAt = model:GetAttribute("PoundAt")
	local hopAt = model:GetAttribute("HopAt")
	if state == "pound" and typeof(poundAt) == "Vector3" then
		local k = Armadillo.hopAt(t)
		local landing = Armadillo.hopLand(k)
		local landed = typeof(hopAt) == "number" and now >= hopAt + P.flight and (model:GetAttribute("Hop") :: number? or 0) >= k
		if t >= P.curl and not landed and t < landing then
			discWarn(look, fx, "pound", poundAt, P.radius, (t - P.curl) / (landing - P.curl))
		else
			dropWarn(look, "pound")
		end
	else
		dropWarn(look, "pound")
	end

	if state == "curl" and t >= Armadillo.curlBurst() - CU.warn and t < Armadillo.curlBurst() then
		discWarn(look, fx, "curl", ground, CU.radius, 1 - (Armadillo.curlBurst() - t) / CU.warn)
	else
		dropWarn(look, "curl")
	end

	-- The cannon's aim line, out along the ground toward whom it aims, until it fires.
	for i = 1, Armadillo.MAX_SHOTS do
		local key = "shot" .. i
		local at = model:GetAttribute("Shot" .. i)
		if state == "cannon" and typeof(at) == "Vector3" and model:GetAttribute("ShotAt" .. i) == nil then
			local way = Vector3.new(at.X - ground.X, 0, at.Z - ground.Z)
			stripWarn(look, fx, key, ground, if way.Magnitude > 1e-3 then way.Unit else facing, AIM_LINE, C.hitRadius * 2)
		else
			dropWarn(look, key)
		end
	end

	local lungeTo = model:GetAttribute("LungeTo")
	if state == "lunge" and t < LG.windup and typeof(lungeTo) == "Vector3" then
		local way = Vector3.new(lungeTo.X - ground.X, 0, lungeTo.Z - ground.Z)
		stripWarn(look, fx, "lunge", ground, if way.Magnitude > 1e-3 then way.Unit else facing, way.Magnitude + LG.rake, LG.rake)
	else
		dropWarn(look, "lunge")
	end

	if state == "sweep" and t < SWP.windup + SWP.spin / 2 then
		discWarn(look, fx, "sweep", ground, SWP.radius, t / (SWP.windup + SWP.spin / 2))
	else
		dropWarn(look, "sweep")
	end
end

-- Posing -----------------------------------------------------------------------------

local smoothstep, window = Ease.smoothstep, Ease.window

-- A turn of the whole body spread up the spine, when the model has one
-- (the rig before had a single rigid Torso).
local SPINE: { { bone: string, share: number } }? = if MESH.bones.Chest
	then { { bone = "Hips", share = 0.3 }, { bone = "Spine", share = 0.3 }, { bone = "Chest", share = 0.4 } }
	else nil

local function rot(x: number, y: number, z: number): CFrame
	return CFrame.Angles(x, y, z)
end

type Pose = { deltas: { [string]: CFrame }, body: CFrame, cannon: Cannon.Pose?, flinch: number }

-- How it holds itself `t` seconds into `state`: each bone's turn about its
-- joint in the model's axes (+X tips a hanging limb forward and a body
-- back), and the whole body's offset.
local function poseFor(look: Look, state: string, t: number, now: number, walking: number): Pose
	local d: { [string]: CFrame } = {}
	local body = CFrame.identity
	local cannon: Cannon.Pose? = nil
	local breathe = math.sin(now * 1.7)
	local phase = look.walkPhase
	local function add(name: string, frame: CFrame)
		if name == "Torso" and SPINE then
			-- One turn of the whole body, bent up the spine instead.
			for _, part in SPINE do
				d[part.bone] = (d[part.bone] or CFrame.identity) * CFrame.identity:Lerp(frame, part.share)
			end
			return
		end
		d[name] = (d[name] or CFrame.identity) * frame
	end

	-- Always: breathing, the tail swaying.
	add("Torso", rot(0.02 * breathe, 0, 0))
	for k = 1, 5 do
		add("Tail" .. k, rot(0, (0.06 + 0.1 * walking) * math.sin(now * 1.6 - k * 0.7), 0))
	end

	-- Walking: the legs stride, the planted arm swings like a crutch, the body rolls.
	if walking > 0 then
		local s = math.sin(phase)
		add("ThighL", rot(0.38 * s * walking, 0, 0))
		add("ThighR", rot(-0.38 * s * walking, 0, 0))
		add("ShinL", rot(-0.5 * math.max(0, math.cos(phase)) * walking, 0, 0))
		add("ShinR", rot(-0.5 * math.max(0, -math.cos(phase)) * walking, 0, 0))
		add("UpperArmL", rot(-0.3 * s * walking, 0, 0))
		add("Torso", rot(0, 0.05 * s * walking, 0.04 * s * walking))
		body = body * CFrame.new(0, -0.3 * math.abs(math.cos(phase)) * walking, 0)
	end

	if state == "taunt" then
		local up = window(t, 0.2, 0.7, 1.7, 2.2)
		add("Torso", rot(0.22 * up, 0, 0))
		add("Neck", rot(0.25 * up, 0, 0))
		add("Jaw", rot(-0.6 * up, 0, 0))
		add("Head", rot(0.3 * up + 0.04 * math.sin(now * 30) * up, 0, 0))
		add("UpperArmL", rot(0.9 * up, 0.3 * up, 0))
		add("ForearmL", rot(0.5 * up, 0, 0))
	elseif state == "combo" then
		-- The whole body: coiled, snapped through, followed through (Combo).
		local count = (look.model:GetAttribute("ComboHits") :: number?) or 2
		body = body * Combo.pose(add, t, count, (look.model:GetAttribute("ComboHold") :: number?) or 0, look.model:GetAttribute("Armed") ~= false)
	elseif state == "hurl" then
		-- Hoisted over its right shoulder with both hands, coiled back; then
		-- the whole body snaps forward through the throw.
		local hoist = window(t, 0, HU.windup * 0.85, HU.windup, HU.windup + 0.01)
		local through = window(t, HU.windup - 0.05, HU.windup + 0.12, HU.windup + 0.35, Armadillo.hurlDone())
		add("Torso", rot(0.28 * hoist - 0.35 * through, -0.45 * hoist + 0.45 * through, 0))
		add("UpperArmR", rot(1.5 * hoist + 0.6 * through, 0, 0.3 * hoist))
		add("UpperArmL", rot(1.7 * hoist + 0.9 * through, -0.8 * hoist, 0))
		add("ForearmL", rot(0.6 * hoist, 0, 0))
		add("Head", rot(-0.1 * hoist, 0.25 * hoist, 0))
		add("Jaw", rot(-0.5 * through, 0, 0))
		add("ThighR", rot(0.25 * hoist, 0, 0))
		add("ThighL", rot(0.35 * through, 0, 0))
		body = body * CFrame.new(0, -0.8 * hoist, 0.6 * hoist - 1.4 * through)
	elseif state == "pickup" then
		-- Stooped over the cannon, both hands down to it, then up with it.
		local stoop = window(t, 0, PK.grab * 0.9, PK.grab + 0.1, PK.duration)
		add("Torso", rot(-0.55 * stoop, 0, 0))
		add("Neck", rot(-0.25 * stoop, 0, 0))
		add("UpperArmL", rot(0.8 * stoop, 0, 0))
		add("UpperArmR", rot(0.8 * stoop, 0, 0))
		add("ThighL", rot(0.4 * stoop, 0, 0))
		add("ThighR", rot(0.4 * stoop, 0, 0))
		body = body * CFrame.new(0, -1.6 * stoop, -0.6 * stoop)
	elseif state == "rage" then
		-- Reared up high, arms out, roaring at the sky, shuddering.
		local up = window(t, 0.1, 0.7, 1.9, RG.duration)
		local shudder = math.sin(now * 38) * 0.04 * up
		add("Torso", rot(0.4 * up + shudder, 0, 0))
		add("Neck", rot(0.3 * up, 0, 0))
		add("Jaw", rot(-0.7 * up, 0, 0))
		add("Head", rot(0.45 * up + shudder, 0, 0))
		add("UpperArmL", rot(0.6 * up, 0.9 * up, 0))
		add("ForearmL", rot(0.4 * up, 0, 0))
		body = body * CFrame.new(0, 0.6 * up, 0)
	elseif state == "cannon" then
		-- Loading each ball, aiming, firing (Cannon); the left arm reaches after the bones are laid (update).
		cannon = Cannon.pose(t, (look.model:GetAttribute("ShotCount") :: number?) or 1)
		add("Torso", rot(cannon.torso, 0, 0))
		add("Neck", rot(cannon.neck, 0, 0))
		add("Head", rot(cannon.head, cannon.headYaw, 0))
		body = body * cannon.body
		Reactions.stumble(add, Cannon.kickShare(cannon))
	elseif state == "stagger" then
		local reel = window(t, 0, 0.15, 0.6, Armadillo.STAGGER.duration)
		add("Torso", rot(0.25 * reel, 0.15 * math.sin(t * 9) * reel, 0))
		add("Head", rot(0.2 * reel, 0.3 * math.sin(t * 11) * reel, 0))
		body = body * CFrame.new(0, 0, 1.2 * reel)
	elseif state == "lunge" then
		-- Crouched to spring, claws up through the leap, raked across as it lands.
		local crouch = window(t, 0, LG.windup * 0.8, LG.windup, LG.windup + 0.1)
		local air = window(t, LG.windup, LG.windup + 0.1, LG.windup + LG.leap - 0.05, LG.windup + LG.leap)
		local landAt = LG.windup + LG.leap
		local across = window(t, landAt - 0.05, landAt + 0.1, landAt + 0.25, Armadillo.lungeDone())
		add("Torso", rot(-0.25 * crouch - 0.15 * air, -0.4 * across, 0))
		add("ThighL", rot(0.35 * crouch - 0.3 * air, 0, 0))
		add("ThighR", rot(0.35 * crouch - 0.3 * air, 0, 0))
		add("ShinL", rot(-0.4 * crouch + 0.4 * air, 0, 0))
		add("ShinR", rot(-0.4 * crouch + 0.4 * air, 0, 0))
		add("UpperArmL", rot(1.0 * air + 0.9 * across, 0.6 * air - 1.1 * across, 0))
		add("Head", rot(-0.15 * crouch, 0, 0))
		body = body * CFrame.new(0, -1.2 * crouch, 0)
	elseif state == "sweep" then
		-- Wound up the other way, then once round with the tail out and up.
		local wind = window(t, 0, SWP.windup, SWP.windup, SWP.windup + 0.1)
		local spinning = math.clamp((t - SWP.windup) / SWP.spin, 0, 1)
		local out = window(t, SWP.windup - 0.1, SWP.windup + 0.05, SWP.windup + SWP.spin, Armadillo.sweepDone())
		add("Torso", rot(-0.12 * wind, 0.5 * wind, 0))
		for k = 1, 5 do
			add("Tail" .. k, rot(0.12 * out, (0.25 * wind - 0.1 * out) * (if k == 1 then 1 else 0.6), 0))
		end
		body = body * CFrame.new(0, -0.8 * wind, 0) * CFrame.Angles(0, -2 * math.pi * smoothstep(spinning), 0)
	elseif state == "down" then
		local slump = smoothstep(t / 0.8)
		add("Torso", rot(-0.35 * slump, 0, 0))
		add("Neck", rot(-0.4 * slump, 0, 0))
		add("Head", rot(-0.3 * slump, 0, 0))
		add("UpperArmL", rot(-0.3 * slump, 0, 0))
		body = body * CFrame.new(0, -2.2 * slump, 0) * CFrame.Angles(0, 0, 0.5 * slump)
	end

	-- Bare-handed, the right arm hangs free instead of clamping the cannon (after its own turns).
	local armed = look.model:GetAttribute("Armed") ~= false
	if not armed then
		Combo.freeRightArm(add, if state == "pickup" then 1 - window(t, PK.grab, PK.grab + 0.3, PK.duration, PK.duration + 1) else 1)
	end

	-- Flinching when shot, reeling dazed, shaking its head clear.
	local flinch = Reactions.flinch(look.clock - look.hitAt, look.hitPower)
	body = body * Reactions.pose(add, state, t, now, flinch)

	-- Into or out of the ball: it hunches down and tucks before the ball shows.
	local tuck = Armadillo.ballShare(state, t)
	if tuck > 0 then
		local hunch = math.min(tuck * 2, 1)
		add("Torso", rot(-0.6 * hunch, 0, 0))
		add("Neck", rot(-0.5 * hunch, 0, 0))
		add("Head", rot(-0.4 * hunch, 0, 0))
		for k = 1, 5 do
			add("Tail" .. k, rot(-0.25 * hunch, 0, 0))
		end
		body = body * CFrame.new(0, -2.5 * hunch, 0)
	end
	return { deltas = d, body = body, cannon = cannon, flinch = flinch }
end

-- Each bone's move from rest in the model's frame (posed = move * rest).
local function solve(deltas: { [string]: CFrame }): { [string]: CFrame }
	local moves: { [string]: CFrame } = {}
	for _, name in MESH.boneOrder do
		local info = MESH.bones[name]
		local parentMove = if info.parent then moves[info.parent] or CFrame.identity else CFrame.identity
		local joint = parentMove * ((info.head :: Vector3) * S)
		local turn = deltas[name]
		moves[name] = if turn then CFrame.new(joint) * turn * CFrame.new(-joint) * parentMove else parentMove
	end
	return moves
end

-- The ball's turn: rolled along the ground as it goes, spun in place as it
-- revs, tumbled over each leap (as the server's crystal hitboxes), still
-- while curled.
local function stepSpin(look: Look, state: string, t: number, base: CFrame, dt: number)
	local here = base.Position
	local moved = if look.lastBase then here - look.lastBase else Vector3.zero
	look.lastBase = here
	if state == "pound" then
		look.spin = Armadillo.poundSpin(t)
	elseif state == "roll" and t < Armadillo.rollGo() then
		local rate = 18 * smoothstep((t - R.curl) / R.rev)
		look.spin = CFrame.Angles(-rate * dt, 0, 0) * look.spin
	elseif state == "roll" or state == "uncurl" then
		local flatMove = Vector3.new(moved.X, 0, moved.Z)
		if flatMove.Magnitude > 1e-4 then
			local axis = base:VectorToObjectSpace(UP:Cross(flatMove).Unit)
			look.spin = CFrame.fromAxisAngle(axis, flatMove.Magnitude / Armadillo.BALL_RADIUS) * look.spin
		end
	else
		look.spin = CFrame.identity
	end
end

local function setShown(pieces: { Piece }, shown: boolean, broken: { boolean })
	for _, piece in pieces do
		local visible = shown and not (piece.crystal and broken[piece.crystal])
		piece.part.Transparency = if visible then 0 else 1
	end
end

local function refreshGlow(look: Look)
	for _, list in { look.pieces, look.ballPieces } do
		for _, piece in list do
			if piece.role == "glow" then
				piece.part.Color = if look.enraged then STARSTEEL_ENRAGED else STARSTEEL
			elseif piece.role == "eye" then
				piece.part.Color = if look.enraged then EYE_ENRAGED else EYE
			end
		end
	end
end

local function cue(look: Look, name: string): boolean
	if look.cues[name] then
		return false
	end
	look.cues[name] = true
	return true
end

-- Sounds and one-off effects as the move reaches them.
local function events(look: Look, fx: Instance, state: string, t: number, now: number, base: CFrame, muzzle: Vector3?)
	local model = look.model
	local ground = base.Position
	if state == "taunt" and t > 0.25 and cue(look, "roar") then
		look.voice.PlaybackSpeed = 0.7
		look.voice:Play()
	elseif state == "combo" then
		local hits = Armadillo.comboHits((model:GetAttribute("ComboHits") :: number?) or 2, (model:GetAttribute("ComboHold") :: number?) or 0)
		for k, at in hits do
			if t >= at - 0.12 and cue(look, "swish" .. k) then
				soundAt(ground, SOUNDS.whoosh, 1.1, if k == 3 then 0.5 else 0.75)
			end
			if t >= at and cue(look, "strike" .. k) then
				if k < 3 then
					dust(look, fx, ground + base.LookVector * 9, 6, 6, 1.6)
					shake(ground + base.LookVector * 6, HIT_SHAKE, HIT_SHAKE_REACH)
				else
					-- The slam: its claws into the sand with all its weight.
					local smash = ground + base.LookVector * 10
					RockArt.impact(smash, 8, 14, 0.9, 80)
					dust(look, fx, ground + base.LookVector * (CO.slamReach / 2), 14, CO.slamReach, 2.4)
					soundAt(smash, SOUNDS.boom, 1.7, 0.75)
				end
			end
		end
	elseif state == "rage" and t >= 0.15 and cue(look, "roar") then
		look.voice.PlaybackSpeed = 0.55
		look.voice:Play()
	elseif state == "rage" and t >= RG.blast and cue(look, "blast") then
		RockArt.impact(ground, RG.radius, 24, 1.2, 140)
		sparks(look, fx, ground + UP * 8, STARSTEEL, 26, 42, 0.8)
		dust(look, fx, ground, 20, RG.radius * 1.4, 2.6)
		soundAt(ground, SOUNDS.boom, 2, 0.5)
	elseif state == "pound" then
		local hopAt = model:GetAttribute("HopAt")
		local hop = model:GetAttribute("Hop")
		local poundAt = model:GetAttribute("PoundAt")
		if typeof(hopAt) == "number" and typeof(hop) == "number" and typeof(poundAt) == "Vector3" then
			if now >= hopAt and cue(look, "leap" .. hop) then
				dust(look, fx, ground, 8, 6, 2)
				soundAt(ground, SOUNDS.whoosh, 1, 0.55)
			end
			if now >= hopAt + P.flight and cue(look, "land" .. hop) then
				RockArt.impact(poundAt, P.radius, 12, 0.8, 70)
				soundAt(poundAt, SOUNDS.boom, 1.6, 0.8)
			end
		end
	elseif state == "curl" and t >= Armadillo.curlBurst() and cue(look, "burst") then
		RockArt.impact(ground, CU.radius, 10, 0.5, 50)
		soundAt(ground, SOUNDS.boom, 1.3, 1.1)
	elseif state == "crash" and cue(look, "crash") then
		-- Smashed into the posts: a burst of sand and splinters behind it, a clang, a jolt.
		local posts = ground - base.LookVector * Armadillo.BALL_RADIUS
		RockArt.impact(posts, 9, 14, 1, 80)
		sparks(look, fx, posts + UP * 3, SPARK, 10, 24, 0.5)
		soundAt(posts, SOUNDS.boom, 1.7, 0.7)
		soundAt(posts, SOUNDS.clank, 1.3, 0.45)
	elseif state == "crash" and t >= CR.duration * 0.9 and cue(look, "crashLand") then
		RockArt.impact(ground, 6, 8, 0.4, 50)
	elseif state == "lunge" and t >= LG.windup and cue(look, "spring") then
		dust(look, fx, ground, 8, 6, 2)
		soundAt(ground, SOUNDS.whoosh, 1.1, 0.6)
	elseif state == "lunge" and t >= LG.windup + LG.leap and cue(look, "rake") then
		RockArt.impact(ground, 5, 8, 0.3, 40)
		soundAt(ground, SOUNDS.whoosh, 1.2, 0.85)
		shake(ground + base.LookVector * 6, HIT_SHAKE, HIT_SHAKE_REACH)
	elseif state == "sweep" and t >= SWP.windup and cue(look, "spin") then
		soundAt(ground, SOUNDS.whoosh, 1.3, 0.5)
	elseif state == "sweep" and t >= SWP.windup + SWP.spin / 2 and cue(look, "sweepHit") then
		dust(look, fx, ground, 12, SWP.radius * 1.2, 2)
		shake(ground, HIT_SHAKE, HIT_SHAKE_REACH)
	elseif state == "down" and t > 0.5 and cue(look, "fall") then
		RockArt.impact(ground, 10, 10, 0.4, 50)
		soundAt(ground, SOUNDS.boom, 1.2, 0.6)
	end

	-- Into and out of the ball: a puff of dust as it swaps.
	if (state == "roll" or state == "pound" or state == "curl") and Armadillo.isBall(state, t) and cue(look, "balled") then
		dust(look, fx, ground, 7, 8, 2.2)
		soundAt(ground, SOUNDS.clank, 0.8, 0.45)
	end

	-- The roll: a rumble while it goes, dust kicked up behind, a clang off the rim.
	local rolling = state == "roll" and t >= Armadillo.rollGo()
	if rolling and not look.rumble.Playing then
		look.rumble:Play()
	elseif not rolling and look.rumble.Playing then
		look.rumble:Stop()
	end
	if rolling and math.random() < 0.5 then
		dust(look, fx, ground - base.LookVector * Armadillo.BALL_RADIUS * 0.6, 1, 4, 1.8)
	end
	local bounceAt = model:GetAttribute("BounceAt")
	if state == "roll" and typeof(bounceAt) == "number" and bounceAt ~= look.bounceSeen then
		look.bounceSeen = bounceAt
		local rim = ground + base.LookVector * -Armadillo.BALL_RADIUS
		RockArt.impact(rim, 6, 8, 0.6, 60)
		soundAt(rim, SOUNDS.boom, 1.3, 1)
		soundAt(rim, SOUNDS.clank, 1, 0.6)
	end

	-- The cannon: fired straight, like a bullet (ShellId), the flash and
	-- smoke out of the muzzle and a kick of dust round its feet; the ball
	-- flies its line until the server says where it burst (ShellHitId).
	local shellId = model:GetAttribute("ShellId")
	if typeof(shellId) == "number" and shellId > look.shellSeen then
		look.shellSeen = shellId
		local from, dir, at = model:GetAttribute("ShellFrom"), model:GetAttribute("ShellDir"), model:GetAttribute("ShellAt")
		if typeof(from) == "Vector3" and typeof(dir) == "Vector3" and typeof(at) == "number" then
			clearShells(look)
			local part = Instance.new("Part")
			part.Shape = Enum.PartType.Ball
			part.Size = Vector3.one * SHELL_SIZE
			part.Color = IRON
			part.Material = Enum.Material.SmoothPlastic
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.Parent = fx
			look.shell = { part = part, id = shellId, from = from, dir = dir, at = at }
			fireBlast(look, fx, muzzle or from, dir)
			soundAt(muzzle or from, SOUNDS.cannon, 1.7, 0.6)
			dust(look, fx, ground, 12, 9, 2.6)
			RockArt.impact(ground, 6, 8, 0.35, 50)
		end
	end
	local shell = look.shell
	if shell then
		local hitId = model:GetAttribute("ShellHitId")
		local hit = model:GetAttribute("ShellHit")
		if typeof(hitId) == "number" and hitId >= shell.id and hitId > look.burstSeen and typeof(hit) == "Vector3" then
			look.burstSeen = hitId
			clearShells(look)
			RockArt.impact(hit, C.splash, 12, 0.7, 70)
			blast(look, fx, hit + UP, C.splash * 0.7)
			soundAt(hit, SOUNDS.boom, 1.6, 0.9)
		else
			local along = math.min((now - shell.at) * C.speed, C.range)
			local at = shell.from + shell.dir * along
			shell.part.CFrame = CFrame.new(at)
			if math.random() < SHELL_TRAIL then
				smoke(look, fx, at, 1, 0, 0.45, Vector3.new(0, 1.5, 0))
			end
			if along >= C.range and now - shell.at > C.range / C.speed + 1 then
				clearShells(look) -- (spent, and no burst came)
			end
		end
	end

end

local function hide(look: Look)
	if look.shown then
		look.shown = false
		look.folder.Parent = nil
	end
	clearWarns(look)
	clearShells(look)
	if look.rumble.Playing then
		look.rumble:Stop()
	end
end

-- Loading the cannon (Cannon): the ball in its paw and down the bore, a
-- clunk as it drops in and a thump as it is punched home; the fuse fizzing
-- while it aims.
local function loading(look: Look, fx: Instance, state: string, t: number, ball: boolean, cannon: Cannon.Pose?, modelFrame: CFrame, moves: { [string]: CFrame }, torsoMove: CFrame, gun: CFrame)
	local held = if cannon and not ball then Cannon.ballAt(moves, torsoMove, cannon) else nil
	if held then
		look.loaded.CFrame = modelFrame * CFrame.new(held)
	end
	look.loaded.Transparency = if held then 0 else 1
	if cannon == nil or state ~= "cannon" then
		return
	end
	local count = (look.model:GetAttribute("ShotCount") :: number?) or 1
	local i = cannon.shot
	if t >= Cannon.dropAt(i, count) and cue(look, "drop" .. i) then
		soundAt(look.muzzleAt or modelFrame.Position, SOUNDS.clank, 0.9, 0.45)
	end
	if t >= Cannon.punchAt(i, count) and cue(look, "punch" .. i) then
		local mouth = look.muzzleAt or modelFrame.Position
		soundAt(mouth, SOUNDS.boom, 0.6, 1.8)
		smoke(look, fx, mouth, 0.8, 2, 0.6, Vector3.new(0, 3, 0))
	end
	if cannon.fuse > 0 and math.random() < 0.3 + 0.7 * cannon.fuse then
		sparks(look, fx, modelFrame * Cannon.fuse(torsoMove, gun), EMBER, 1 + math.floor(cannon.fuse * 2), 7, 0.3)
	end
end

-- What keeps it looking alive (Reactions): its eyes flaring white-hot and
-- narrowing as it flinches, stars circling its head while it reels, dust
-- and a thud under each heavy step, a ring of chimes while it is dazed.
local function living(look: Look, fx: Instance, state: string, t: number, ball: boolean, flinch: number, modelFrame: CFrame, moves: { [string]: CFrame }, walking: number)
	local flaring = flinch > 0 and not ball
	if flaring or look.flared then
		look.flared = flaring
		local base = if look.enraged then EYE_ENRAGED else EYE
		local share = math.clamp(flinch, 0, 1)
		for _, eye in look.eyes do
			eye.part.Color = base:Lerp(EYE_FLARE, share)
			eye.part.Size = Vector3.new(eye.size.X, eye.size.Y * (1 - SQUINT * share), eye.size.Z)
		end
	end

	local dazed = Armadillo.dazedReel(state, t) > 0.05 and not ball
	local over = modelFrame * (moves.Head or CFrame.identity) * ((MESH.rigid.Hat.at :: Vector3) * S + Vector3.new(0, STAR_LIFT, 0))
	for i, star in look.stars do
		if dazed then
			local a = look.clock * STAR_RATE + (i - 1) * 2 * math.pi / STARS
			star.CFrame = CFrame.new(over + Vector3.new(math.cos(a), 0.3 * math.sin(a * 2), math.sin(a)) * STAR_ORBIT) * CFrame.Angles(a, a * 0.7, 0)
		end
		star.Transparency = if dazed then 0 else 1
	end
	if state == "dazed" and t < DZ.open and cue(look, "pop") then
		dust(look, fx, modelFrame.Position, 8, 8, 2.2)
		soundAt(modelFrame.Position, SOUNDS.clank, 0.8, 0.5)
	end
	if dazed and math.random() < 0.06 then
		soundAt(over, SOUNDS.chime, 0.35, 1.7 + math.random() * 0.5)
	end

	-- A step lands each time the stride swings through.
	local sign = if math.sin(look.walkPhase) >= 0 then 1 else -1
	if walking >= STEP_DUST and sign ~= look.stepSign and not ball then
		local foot = if sign > 0 then "FootR" else "FootL"
		local at = modelFrame * (moves[foot] or CFrame.identity) * ((MESH.bones[foot].tail :: Vector3) * S)
		dust(look, fx, at, 3, 2.5, 1.4)
		soundAt(at, SOUNDS.boom, 0.25, 2.2)
	end
	look.stepSign = sign
end

-- A grunt: a moment of its roar, pitched up.
local function grunt(look: Look)
	local s = sound(look.root, SOUNDS.roar, 0.6)
	s.PlaybackSpeed = 1.35 + math.random() * 0.15
	s:Play()
	Debris:AddItem(s, GRUNT_LENGTH)
end

-- It was shot (Results "hit" on its model): it flinches, harder in the
-- face, barely when the shell turns the shot; it grunts when it hurts.
function Look.hit(look: Look, result: any)
	if look.clock - look.hitAt < Reactions.FLINCH_GAP then
		return
	end
	look.hitAt = look.clock
	look.hitPower = if result.glance then 0.35 elseif result.crit then 1.4 else 1
	if not result.glance and look.clock - look.gruntAt >= GRUNT_GAP then
		look.gruntAt = look.clock
		grunt(look)
	end
end

-- The cannon in its hands, or not: drawn under its arm while it has it;
-- thrown, tumbling end over end from where it let go to where it lands,
-- then lying on its side there until it is picked up.
local function looseCannon(look: Look, fx: Instance, state: string, t: number, now: number, ball: boolean, modelFrame: CFrame, torsoMove: CFrame, gun: CFrame)
	local model = look.model
	local armed = model:GetAttribute("Armed") ~= false
	local held = armed and not ball
	-- Every frame: the ball's swap shows and hides all the pieces, the cannon's among them.
	for _, piece in look.pieces do
		if piece.gun then
			piece.part.Transparency = if held then 0 else 1
		end
	end
	local cannonRest: CFrame? = nil
	for _, piece in look.pieces do
		if piece.part.Name == "Cannon" then
			cannonRest = piece.rest
		end
	end
	if held and cannonRest then
		look.gunWorld = modelFrame * torsoMove * gun * cannonRest
	end

	local frame: CFrame? = nil
	local hurledAt, hurlTo = model:GetAttribute("HurledAt"), model:GetAttribute("HurlTo")
	local lying = model:GetAttribute("CannonAt")
	if not armed and state == "hurl" and typeof(hurledAt) == "number" and typeof(hurlTo) == "Vector3" and now < hurledAt + HU.flight and look.gunWorld then
		local from = look.gunWorld :: CFrame
		local u = math.clamp((now - hurledAt) / HU.flight, 0, 1)
		local to = hurlTo + Vector3.new(0, CANNON_REST_HEIGHT, 0)
		frame = CFrame.new(Armadillo.lob(from.Position, to, u, HU.peak)) * from.Rotation * CFrame.Angles(-2 * math.pi * CANNON_TUMBLE * u, 0, 0)
	elseif not armed and typeof(lying) == "Vector3" then
		local yaw = (math.abs(lying.X * 7.3 + lying.Z * 3.1) % (2 * math.pi)) -- (a fixed turn for where it lies)
		frame = CFrame.new(lying + Vector3.new(0, CANNON_REST_HEIGHT, 0)) * CFrame.Angles(0, yaw, math.pi / 2)
	end
	for _, piece in look.loose do
		if frame then
			piece.part.CFrame = frame * piece.rest
		end
		piece.part.Transparency = if frame then 0 else 1
	end

	-- Its landing, and the grab.
	if state == "hurl" and typeof(hurledAt) == "number" and typeof(hurlTo) == "Vector3" then
		if now >= hurledAt and cue(look, "throw") then
			soundAt(modelFrame.Position, SOUNDS.whoosh, 1.4, 0.45)
		end
		if now >= hurledAt + HU.flight and cue(look, "cannonLands") then
			RockArt.impact(hurlTo, HU.radius, 16, 1, 90)
			dust(look, fx, hurlTo, 14, HU.radius * 1.4, 2.6)
			soundAt(hurlTo, SOUNDS.boom, 1.8, 0.6)
			soundAt(hurlTo, SOUNDS.clank, 1.3, 0.4)
		end
	elseif state == "pickup" and t >= PK.grab and cue(look, "grab") then
		soundAt(modelFrame.Position, SOUNDS.clank, 1, 0.5)
		dust(look, fx, modelFrame.Position + modelFrame.LookVector * PK.reach, 6, 5, 1.8)
	end
end

-- A shot glanced off its armour (Results "hit", glance): a spark and a clank.
function Look.glance(look: Look, fx: Instance, at: Vector3)
	local now = os.clock()
	if now - look.glanceAt < GLANCE_GAP then
		return
	end
	look.glanceAt = now
	sparks(look, fx, at, SPARK, 5, 22, 0.3)
	soundAt(at, SOUNDS.clank, 0.7, 0.9 + math.random() * 0.25)
end

function Look.update(look: Look, now: number, dt: number, fx: Instance)
	local model = look.model
	local state = (model:GetAttribute("State") :: string?) or "idle"
	local stateAt = (model:GetAttribute("StateAt") :: number?) or now
	local t = now - stateAt
	look.clock = now
	if stateAt ~= look.stateAt then
		look.stateAt = stateAt
		look.cues = {}
	end
	look.state = state
	stepFlashes(look, dt)

	if state == "gone" then
		hide(look)
		return
	elseif not look.shown then
		look.shown = true
		look.folder.Parent = model
		look.lastBase = nil
	end

	-- Crystals: hidden once broken, bursting as they go.
	local base = look.root.CFrame * CFrame.new(0, -ROOT_Y, 0)
	local refresh = false
	for i, crystal in MESH.crystals do
		local broken = model:GetAttribute("CrystalBroken" .. i) == true
		if broken ~= (look.broken[i] == true) then
			look.broken[i] = broken
			refresh = true
			if broken then
				local at = base:PointToWorldSpace((crystal.stand :: Vector3) * S)
				sparks(look, fx, at, STARSTEEL, 14, 26, 0.7)
				soundAt(at, SOUNDS.shatter, 1.4, 1.2)
				soundAt(at, SOUNDS.chime, 1, 1.6)
			end
		end
	end
	local enraged = model:GetAttribute("Enraged") == true
	if enraged ~= look.enraged then
		look.enraged = enraged
		refreshGlow(look)
	end

	-- Walking: the stride follows how far the root went.
	local speed = Vector3.new(look.root.AssemblyLinearVelocity.X, 0, look.root.AssemblyLinearVelocity.Z).Magnitude
	local walking = if state == "walk" or state == "idle" then math.clamp(speed / 6, 0, 1) else 0
	look.walkPhase = (look.walkPhase + speed * dt / WALK_STRIDE * TAU) % TAU

	local ball = Armadillo.isBall(state, t)
	if ball ~= look.ballShown or refresh then
		look.ballShown = ball
		setShown(look.pieces, not ball, look.broken)
		setShown(look.ballPieces, ball, look.broken)
	end

	local parts: { BasePart } = {}
	local frames: { CFrame } = {}
	local function put(part: BasePart, frame: CFrame)
		table.insert(parts, part)
		table.insert(frames, frame)
	end

	local pose = poseFor(look, state, t, now, walking)
	local modelFrame = base * pose.body
	local moves = solve(pose.deltas)
	local cannon = pose.cannon
	if cannon and cannon.reach > 0 then
		Cannon.reach(pose.deltas, moves.Chest or moves.Torso or CFrame.identity, cannon)
		moves = solve(pose.deltas)
	end
	local gun = Cannon.gunFrame(if cannon then cannon.gun else 0)
	if state == "hurl" then
		-- Hoisted over its shoulder for the throw.
		local hoist = window(t, 0, HU.windup * 0.85, HU.windup, HU.windup + 0.01)
		local clamp = (MESH.rigid.Cannon.at :: Vector3) * S
		gun = CFrame.new(HOIST_LIFT * hoist) * CFrame.new(clamp) * CFrame.Angles(HOIST_TIP * hoist, 0, 0) * CFrame.new(-clamp) * gun
	end

	if not ball then
		if look.meshes then
			if look.rootPart then
				put(look.rootPart, modelFrame)
			end
			local worlds: { [Bone]: CFrame } = {}
			for _, bone in look.bones do
				local rest = look.restMS[bone.Name]
				if rest == nil then
					continue
				end
				local move = moves[bone.Name]
				local world = modelFrame * (if move then move * rest else rest)
				local parentBone = bone.Parent
				local parentWorld = if parentBone and parentBone:IsA("Bone") then worlds[parentBone] or modelFrame else modelFrame
				bone.Transform = (parentWorld * bone.CFrame):ToObjectSpace(world)
				worlds[bone] = world
			end
		end
		for _, piece in look.pieces do
			local move = if piece.bone then moves[piece.bone] else nil
			local carried = if move then move else CFrame.identity
			put(piece.part, modelFrame * carried * (if piece.gun then gun * piece.rest else piece.rest))
		end
	end

	stepSpin(look, state, t, base, dt)
	if ball then
		local middle = base * CFrame.new(Armadillo.BALL_CENTRE) * look.spin
		for _, piece in look.ballPieces do
			put(piece.part, middle * piece.rest)
		end
	end
	Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)

	local torsoMove = moves.Chest or moves.Torso or CFrame.identity -- (what carries the cannon)
	local mouth, axis = Cannon.muzzle(torsoMove, gun)
	look.muzzleAt = if ball then nil else modelFrame * mouth
	look.muzzleDir = modelFrame:VectorToWorldSpace(axis)
	loading(look, fx, state, t, ball, cannon, modelFrame, moves, torsoMove, gun)
	looseCannon(look, fx, state, t, now, ball, modelFrame, torsoMove, gun)
	living(look, fx, state, t, ball, pose.flinch, modelFrame, moves, walking)
	warnings(look, fx, state, t, now, base)
	events(look, fx, state, t, now, base, look.muzzleAt)

	-- A puff off the cigar now and then, standing.
	if not ball and state ~= "down" and now >= look.smokeNext then
		look.smokeNext = now + SMOKE_EVERY[1] + math.random() * (SMOKE_EVERY[2] - SMOKE_EVERY[1])
		local headMove = moves.Head or CFrame.identity
		local tip = modelFrame * headMove * ((MESH.mouth :: Vector3) * S)
		smoke(look, fx, tip, 0.5, 1.6, 1.6, Vector3.new(0, 2.2, 0) + base.LookVector * 0.5)
	end
end

return Look
