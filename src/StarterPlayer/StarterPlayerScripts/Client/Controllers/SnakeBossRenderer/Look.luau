--!strict
--[[
	SnakeBossRenderer.Look: Old Rattlebarrel drawn on this device.

	The Blender boss (tools/monsters/snakeboss.py; Tables.SnakeBossMesh;
	ReplicatedStorage.Art.snakeboss once it is uploaded and Tables.MonsterArt
	has its id): one skinned body whose bones this lays along the spine every
	frame, plus rigid pieces: jaw, fangs, eyes, hat (on the head), the gun
	and its barrels (on the tail tip), and the tongue's chain. Until that art
	is in the game it is drawn as a STAND-IN of plain parts (balls down the
	spine, a block head with a hat, a gun with three barrels), so the fight
	can be played before the model is approved. The controller builds it
	again when the art arrives.

	The spine works like SnakeRenderer.Look's (the same trail, weave,
	fold-free straightening, coil and neck curve), at SnakeBoss.SCALE. On top:
	  Tail     the last SnakeBoss.RAISE joints lift out of the coil to hold
	           the gun: resting raised behind it, brandished straight up in
	           the taunt, held over the coil and aimed at `AimAt` in the
	           gatling (its back exactly at SnakeBoss.gunBase, where the
	           server's bullets start from), and laid out low and swung once
	           round in the sweep (SnakeBoss.sweepTurn, the turn the server
	           hits along)
	  Gun      the barrels spin up, fire and spin down; tracers and muzzle
	           flashes are EffectsHud's (the server's "shot" results)
	  Tongue   long and forked: flicks out now and then, and in the taunt
	           hangs out wiggling while it hisses (user, 2026-12-02: "have a
	           forked tongue that it sticks out and hisses and wiggles")
	  Venom    the volley's globs, splashes and puddles (Venom.luau)
	  Warnings flat red, snapping off when the move lands: the charge's strip,
	           the sweep's circle (a disc under each glob is Venom's)
	  Sounds   hisses, the gun spinning up and firing, spits, splats, the
	           tail's whoosh (free Creator Store sounds; ProSoundEffects ones
	           where there was a good one)
	Enraged, its eyes burn red.

	Every rigid piece is placed from its spot in the model's rest pose (scale
	1) relative to the joint it rides, through a frame that keeps it upright:
	the head frame looks along the head, the gun frame along the last tail
	bone. The head and last tail bones of the skinned body use the same
	frames, so skin and pieces agree.
]]

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local SnakeBoss = require(ReplicatedStorage.Shared.Monsters.SnakeBoss)
local SnakeBossMesh = require(ReplicatedStorage.Shared.Tables.SnakeBossMesh)

local Venom = require(script.Parent.Venom)

local Look = {}

local MESH = SnakeBossMesh :: any
local S = SnakeBoss.SCALE
local N = SnakeBoss.SEGMENTS
local NECK = SnakeBoss.NECK
local CHORD = SnakeBoss.CHORD
local RAISE = SnakeBoss.RAISE
local G = SnakeBoss.GATLING
local C = SnakeBoss.CHARGE
local SW = SnakeBoss.SWEEP
local RADIUS: { number } = MESH.radius
local UP = Vector3.new(0, 1, 0)
local ART_KEY = "snakeboss"

-- The slither (SnakeRenderer.Look's numbers; the boss slithers wider for its size).
local WAVE = 10
local WEAVE = 0.9
local WEAVE_SIZE = 1.3
local BEND_RADIUS = 2.4
local FIRST_TURN = math.rad(70)
local TURN_RATE = 5 -- radians/s: the head end turns toward the root's heading this fast at most
local ROLL_RATE = 5 -- radians/s: a body bone rolls back toward "back up" this fast at most
local BELLY = 0.8 -- the spine sits this many radii above the ground
local COIL_R0 = 1.3
local COIL_SPEED = 1.5 -- studs/s (scale 1): slower than this, it coils

local SWEEP_N = 11 -- tail joints laid out for the sweep
local SWEEP_TIP = 11 -- studs from the root to the gun's back as the tail sweeps round
local BARREL_SPIN = 40 -- radians a second, flat out
local J0_REST = Vector3.new(0, 1, 0) -- spine joint 0 (the back of the head), rest pose, scale 1
local JN_REST: Vector3 = MESH.gunAxis -- spine joint N (the tail tip: the gun's back)

local WARN = Color3.fromRGB(255, 72, 48)
local EYE = Color3.fromRGB(255, 196, 40)
local EYE_ENRAGED = Color3.fromRGB(255, 52, 30)
local PUPIL = Color3.fromRGB(16, 12, 10)
local PAINTED = Color3.new(1, 1, 1) -- painted meshes carry their own colours
local STAND_IN = {
	skin = Color3.fromRGB(94, 88, 74),
	blotch = Color3.fromRGB(52, 47, 40),
	head = Color3.fromRGB(70, 64, 55),
	jaw = Color3.fromRGB(214, 196, 154),
	mouth = Color3.fromRGB(112, 36, 46),
	fang = Color3.fromRGB(240, 236, 224),
	felt = Color3.fromRGB(46, 40, 36),
	band = Color3.fromRGB(140, 98, 56),
	iron = Color3.fromRGB(58, 56, 54),
	brass = Color3.fromRGB(206, 160, 70),
	steel = Color3.fromRGB(150, 150, 156),
	tongue = Color3.fromRGB(184, 30, 44),
}

local SOUNDS = {
	hiss = { 95722591785076, 125555063571186, 84888504516224, 131702952954629 }, -- short hisses
	taunt = 9119303232, -- "Snake Hiss 5" (ProSoundEffects)
	spinUp = 9114216902, -- a motor spinning up (ProSoundEffects), pitched down for the barrels
	fire = 139941137246408, -- a minigun's fire, looped
	spit = 124167895411967,
	splat = { 96883255758820, 12222152 }, -- a wet goo splat, Roblox's splat
	whoosh = 138269694368715,
}

-- Head poses (base frame, scale 1): where the back of the head is, and which way it looks.
local CALM = { at = Vector3.new(0, 1.2, -2.7), dir = Vector3.new(0, -0.12, -1) }
local REST_UP = { at = Vector3.new(0, 3.0, -0.9), dir = Vector3.new(0, -0.28, -1) }
local FIGHT = { at = Vector3.new(0, 3.9, -1.0), dir = Vector3.new(0, -0.25, -1) } -- the preview's hero pose
local TAUNT = { at = Vector3.new(0, 4.3, -0.4), dir = Vector3.new(0, 0.12, -1) }
local GUN = { at = Vector3.new(-0.5, 3.5, -1.3), dir = Vector3.new(0.05, -0.22, -1) } -- watching down the gun's line
local SPIT_DRAW = { at = Vector3.new(0, 4.2, 0.5), dir = Vector3.new(0, 0.35, -1) }
local SPIT_SNAP = { at = Vector3.new(0, 3.5, -1.8), dir = Vector3.new(0, -0.3, -1) }
local CHARGE_LOW = { at = Vector3.new(0, 1.3, -1.6), dir = Vector3.new(0, -0.08, -1) }
local RUSH = { at = Vector3.new(0, 1.5, -2.9), dir = Vector3.new(0, -0.05, -1) }
local SWEEP = { at = Vector3.new(0, 3.3, -0.7), dir = Vector3.new(0, -0.2, -1) }
local LIMP = { at = Vector3.new(0, 0.55, -2.6), dir = Vector3.new(0, -0.25, -1) }

-- Where the tail holds the gun's back (base frame, scale 1) and which way the gun points.
local HOLD = {
	rest = { at = Vector3.new(3.6, 3.6, 4.0), dir = Vector3.new(0.05, 0.25, -1) }, -- raised behind it, over its shoulder
	brandish = { at = Vector3.new(3.0, 7.0, 2.4), dir = Vector3.new(0.15, 1, -0.3) }, -- straight up
	back = { at = Vector3.new(1.8, 5.0, 5.0), dir = Vector3.new(0, 0.8, -0.5) }, -- drawn back for the charge
}

local BONE_ORDER = { "Seg1", "Head" }
for k = 2, N do
	table.insert(BONE_ORDER, "Seg" .. k)
end

local WIDEST = 0
for _, r in RADIUS do
	WIDEST = math.max(WIDEST, r)
end

-- The coil: SnakeRenderer.Look's spiral (and tools/monsters/snake.py coil_path).
local function coilPoints(count: number): { Vector3 }
	local pitch = 2.6 * WIDEST + 0.12
	local points = {}
	local theta, walked, target = 0, 0, CHORD
	while #points < count do
		local r = COIL_R0 + pitch * theta / (2 * math.pi)
		local dtheta = 0.02
		walked += math.sqrt(r * r + (pitch / (2 * math.pi)) ^ 2) * dtheta
		theta += dtheta
		if walked >= target then
			r = COIL_R0 + pitch * theta / (2 * math.pi)
			table.insert(points, Vector3.new(r * math.sin(theta), 0, r * math.cos(theta)))
			target += CHORD
		end
	end
	return points
end
local COIL_POINTS = coilPoints(N - NECK)

type Piece = { part: BasePart, rest: CFrame, eye: boolean? } -- rest: its place in the model's rest pose (scale 1)

export type Look = {
	model: Model,
	root: BasePart,
	meshes: boolean,
	folder: Model,
	shown: boolean,
	rootPart: BasePart?,
	bones: { [string]: Bone },
	restRot: { [string]: CFrame },
	boneRot: { [string]: CFrame },
	j0: Vector3, -- the head bone's rest point (scale 1)
	head: { Piece },
	jaw: { Piece },
	fangs: { Piece },
	gun: { Piece },
	barrels: { Piece },
	tongue: { Piece }, -- Tongue1, Tongue2, then the fork twice
	spine: { BasePart }, -- the stand-in's balls, joint 0 to N
	yaw: number,
	trail: { Vector3 },
	lastRoot: Vector3?,
	speed: number,
	weave: number,
	phase: number,
	headAt: Vector3,
	headDir: Vector3,
	jawOpen: number,
	coil: number,
	coilYaw: number,
	tailLift: number,
	holdAt: Vector3?, -- the gun's back while held (world, smoothed)
	holdDir: Vector3,
	aim: Vector3?,
	barrelAngle: number,
	barrelSpeed: number,
	tongueOut: number,
	tongueAt: number,
	tongueNext: number,
	enraged: boolean,
	warns: { [string]: BasePart },
	venom: Venom.State,
	voice: Sound?,
	gunLoop: Sound?,
	stateAt: number,
	cues: { [string]: boolean },
	-- for the controller
	state: string,
}

-- Building -------------------------------------------------------------------------

local function art(): Instance?
	local folder = ReplicatedStorage:FindFirstChild("Art")
	return folder and folder:FindFirstChild(ART_KEY)
end

function Look.meshesReady(): boolean
	return art() ~= nil
end

local function flatUnit(v: Vector3, fallback: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-4 then f.Unit else fallback
end

local function dress(p: BasePart, color: Color3)
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.Massless = true
end

local function block(look: Look, list: { Piece }, shape: Enum.PartType, size: Vector3, rest: CFrame, color: Color3): BasePart
	local p = Instance.new("Part")
	p.Shape = shape
	p.Size = size * S
	dress(p, color)
	p.Parent = look.folder
	table.insert(list, { part = p, rest = rest })
	return p
end

-- The stand-in: plain parts in the boss's shape and colours.
local function standIn(look: Look)
	for k = 0, N do
		local ball = Instance.new("Part")
		ball.Shape = Enum.PartType.Ball
		ball.Size = Vector3.one * (RADIUS[math.max(k, 1)] * 2.1 * S)
		dress(ball, if k % 4 == 2 then STAND_IN.blotch else STAND_IN.skin)
		ball.Parent = look.folder
		table.insert(look.spine, ball)
	end
	local Ball, Block, Cylinder = Enum.PartType.Ball, Enum.PartType.Block, Enum.PartType.Cylinder
	local flatDisc = CFrame.Angles(0, 0, math.pi / 2) -- a cylinder's axis (X) stood up
	local alongZ = CFrame.Angles(0, math.pi / 2, 0) -- a cylinder's axis (X) laid along Z
	-- Head: skull, hat, eyes.
	block(look, look.head, Block, Vector3.new(2.4, 1.0, 3.0), CFrame.new(0, 1.2, -1.45), STAND_IN.head)
	block(look, look.head, Cylinder, Vector3.new(0.1, 3.3, 3.3), CFrame.new(-0.04, 1.66, -0.79) * flatDisc, STAND_IN.felt)
	block(look, look.head, Block, Vector3.new(1.56, 0.2, 1.76), CFrame.new(-0.04, 1.82, -0.79), STAND_IN.band)
	block(look, look.head, Block, Vector3.new(1.5, 0.9, 1.7), CFrame.new(-0.04, 2.2, -0.79), STAND_IN.felt)
	for _, side in { -1, 1 } do
		local eye = block(look, look.head, Ball, Vector3.one * 0.44, CFrame.new(side * 0.82, 1.33, -1.84), EYE)
		eye.Material = Enum.Material.Neon
		look.head[#look.head].eye = true
		block(look, look.head, Block, Vector3.new(0.06, 0.3, 0.1), CFrame.new(side * 1.03, 1.34, -1.86), PUPIL)
	end
	-- Jaw and the mouth inside it; fangs.
	block(look, look.jaw, Block, Vector3.new(2.3, 0.45, 2.8), CFrame.new(0, 0.62, -1.45), STAND_IN.jaw)
	block(look, look.jaw, Block, Vector3.new(1.9, 0.1, 2.4), CFrame.new(0, 0.88, -1.45), STAND_IN.mouth)
	for _, side in { -1, 1 } do
		block(look, look.fangs, Block, Vector3.new(0.12, 0.7, 0.12), CFrame.new(side * 0.4, 0.55, -2.5), STAND_IN.fang)
	end
	-- Gun: the receiver and its brass magazine, three barrels and the muzzle ring.
	block(look, look.gun, Block, Vector3.new(1.2, 1.2, 1.8), CFrame.new(0, 1, 28.6), STAND_IN.iron)
	block(look, look.gun, Block, Vector3.new(0.5, 0.9, 1.0), CFrame.new(0, 1.9, 28.7), STAND_IN.brass)
	for i = 0, 2 do
		local a = i * 2 * math.pi / 3
		block(look, look.barrels, Cylinder, Vector3.new(3.32, 0.24, 0.24), CFrame.new(math.cos(a) * 0.27, 1 + math.sin(a) * 0.27, 30.96) * alongZ, STAND_IN.steel)
	end
	block(look, look.barrels, Cylinder, Vector3.new(0.16, 0.95, 0.95), CFrame.new(0, 1, 32.4) * alongZ, STAND_IN.iron)
	-- Tongue: the chain's pieces, sized and placed as the mesh's.
	for _, name in { "Tongue1", "Tongue2", "Fork", "Fork" } do
		local info = MESH.rigid[name]
		block(look, look.tongue, Block, info.size, CFrame.new(info.at), STAND_IN.tongue)
	end
end

-- The Blender boss: the skinned body on its bones, and the rigid pieces.
local function meshes(look: Look, source: Instance, template: MeshPart, rootTemplate: BasePart)
	look.meshes = true
	local body = template:Clone()
	dress(body, PAINTED)
	body.Size = template.Size * S
	local rootPart = rootTemplate:Clone()
	dress(rootPart, PAINTED)
	rootPart.Transparency = 1
	rootPart.CastShadow = false
	rootPart.Size = Vector3.new(0.2, 0.2, 0.2)
	look.rootPart = rootPart
	for _, item in rootPart:GetDescendants() do
		if item:IsA("Bone") then
			look.bones[item.Name] = item
			item.CFrame = CFrame.new(item.CFrame.Position * S) * item.CFrame.Rotation -- Size scaling leaves bone offsets alone
		end
	end
	for _, item in rootTemplate:GetDescendants() do
		if item:IsA("Bone") then
			look.restRot[item.Name] = rootTemplate.CFrame:ToObjectSpace(item.WorldCFrame).Rotation
		end
	end
	local headBone = rootTemplate:FindFirstChild("Head", true)
	if headBone and headBone:IsA("Bone") then
		look.j0 = rootTemplate.CFrame:PointToObjectSpace(headBone.WorldPosition)
	end
	body.CFrame = rootPart.CFrame * CFrame.new(rootTemplate.CFrame:PointToObjectSpace(template.Position) * S)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = rootPart
	weld.Part1 = body
	weld.Parent = body
	rootPart.Parent = look.folder
	body.Parent = look.folder

	local function add(name: string, list: { Piece })
		local partTemplate = source:FindFirstChild(name)
		local info = MESH.rigid[name]
		if partTemplate == nil or not partTemplate:IsA("MeshPart") or info == nil then
			return
		end
		local p = partTemplate:Clone()
		local role = info.role
		dress(p, if role == "eye" then EYE elseif role == "pupil" then PUPIL else PAINTED)
		if role == "eye" then
			p.Material = Enum.Material.Neon
		end
		p.Size = partTemplate.Size * S
		p.Parent = look.folder
		-- Pivot pieces (the tongue's chain) sit `at` from their pivot, wherever the model left them.
		local rest = if info.pivot then CFrame.new(info.at) else rootTemplate.CFrame:ToObjectSpace(partTemplate.CFrame)
		table.insert(list, { part = p, rest = rest, eye = role == "eye" })
	end
	for _, name in { "Eyes", "Pupils", "Hat" } do
		add(name, look.head)
	end
	add("Jaw", look.jaw)
	add("Fangs", look.fangs)
	add("Gun", look.gun)
	add("Barrels", look.barrels)
	for _, name in { "Tongue1", "Tongue2", "Fork", "Fork" } do
		add(name, look.tongue)
	end
end

local function sound(parent: Instance, id: number, volume: number, looped: boolean?): Sound
	local s = Instance.new("Sound")
	s.SoundId = "rbxassetid://" .. id
	s.Volume = volume
	s.Looped = looped == true
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 20
	s.RollOffMaxDistance = 260
	s.Parent = parent
	return s
end

-- A sound once, from `parent` (a part), or from a point in the world.
local function oneShot(parent: Instance, id: number, volume: number, speed: number)
	local s = sound(parent, id, volume)
	s.PlaybackSpeed = speed
	s:Play()
	Debris:AddItem(s, 8)
end

local function oneShotAt(position: Vector3, id: number, volume: number, speed: number)
	local holder = Instance.new("Attachment")
	holder.Parent = Workspace.Terrain
	holder.WorldPosition = position
	oneShot(holder, id, volume, speed)
	Debris:AddItem(holder, 8)
end

local function pick(list: { number }): number
	return list[math.random(1, #list)]
end

-- A fresh trail: an S lying behind the root.
local function layTrail(look: Look)
	local base = SnakeBoss.base(look.root.CFrame)
	local back = -flatUnit(base.LookVector, Vector3.new(0, 0, -1))
	local side = Vector3.new(-back.Z, 0, back.X)
	look.trail = {}
	local d = 0
	while d <= (N + 4) * CHORD * S do
		table.insert(look.trail, base.Position + back * d + side * (0.7 * S * WEAVE_SIZE * math.sin(d / (WAVE * S * WEAVE_SIZE) * 2 * math.pi)))
		d += 0.3 * S
	end
	look.lastRoot = base.Position
	look.phase = 0
	look.weave = 0
end

function Look.new(model: Model, root: BasePart): Look
	local folder = Instance.new("Model")
	folder.Name = "Look"
	Instance.new("AnimationController").Parent = folder -- skinned meshes deform under one
	local facing = root.CFrame.LookVector
	local look: Look = {
		model = model,
		root = root,
		meshes = false,
		folder = folder,
		shown = true,
		rootPart = nil,
		bones = {},
		restRot = {},
		boneRot = {},
		j0 = J0_REST,
		head = {},
		jaw = {},
		fangs = {},
		gun = {},
		barrels = {},
		tongue = {},
		spine = {},
		yaw = math.atan2(-facing.X, -facing.Z),
		trail = {},
		lastRoot = nil,
		speed = 0,
		weave = 0,
		phase = 0,
		headAt = REST_UP.at,
		headDir = REST_UP.dir.Unit,
		jawOpen = 0,
		coil = 1,
		coilYaw = math.atan2(-facing.X, -facing.Z),
		tailLift = 1,
		holdAt = nil,
		holdDir = Vector3.new(0, 0, -1),
		aim = nil,
		barrelAngle = 0,
		barrelSpeed = 0,
		tongueOut = 0,
		tongueAt = -10,
		tongueNext = 0,
		enraged = false,
		warns = {},
		venom = Venom.new(),
		voice = nil,
		gunLoop = nil,
		stateAt = -1,
		cues = {},
		state = "idle",
	}

	local source = art()
	local template = source and source:FindFirstChild("Body")
	local rootTemplate = source and source:FindFirstChild("RootPart")
	if source and template and template:IsA("MeshPart") and rootTemplate and rootTemplate:IsA("BasePart") then
		meshes(look, source, template, rootTemplate)
	else
		standIn(look)
	end

	look.voice = sound(root, SOUNDS.taunt, 1.1)
	look.gunLoop = sound(root, SOUNDS.fire, 0.8, true)
	layTrail(look)
	folder.Parent = model
	return look
end

local function clearWarns(look: Look)
	for key, part in look.warns do
		part:Destroy()
		look.warns[key] = nil
	end
end

function Look.destroy(look: Look)
	look.folder:Destroy()
	clearWarns(look)
	Venom.destroy(look.venom)
	for _, s in { look.voice, look.gunLoop } do
		if s then
			s:Destroy()
		end
	end
end

-- The trail -------------------------------------------------------------------------

-- The point `distance` studs back along the trail (past its end: straight on).
local function along(trail: { Vector3 }, distance: number): Vector3
	local walked = 0
	for i = 1, #trail - 1 do
		local a, b = trail[i], trail[i + 1]
		local step = (b - a).Magnitude
		if walked + step >= distance and step > 1e-5 then
			return a:Lerp(b, (distance - walked) / step)
		end
		walked += step
	end
	local last = trail[#trail]
	local before = trail[math.max(#trail - 1, 1)]
	local dir = if (last - before).Magnitude > 1e-5 then (last - before).Unit else Vector3.new(0, 0, 1)
	return last + dir * (distance - walked)
end

-- The index of a trail point exactly `distance` back along it (one is put
-- in if none is there).
local function pointAt(trail: { Vector3 }, distance: number): number
	local walked = 0
	for i = 1, #trail - 1 do
		local a, b = trail[i], trail[i + 1]
		local step = (b - a).Magnitude
		if walked + step >= distance and step > 1e-5 then
			local f = (distance - walked) / step
			if f < 1e-3 then
				return i
			elseif f > 1 - 1e-3 then
				return i + 1
			end
			table.insert(trail, i + 1, a:Lerp(b, f))
			return i + 1
		end
		walked += step
	end
	return #trail
end

-- No folds (SnakeRenderer.Look's straighten): wherever the path behind the
-- root turns sharper than the body can bend, the rest of it is swung round.
local function straighten(look: Look, ahead: Vector3)
	local trail = look.trail
	local c = CHORD * S
	local maxTurn = CHORD / (BEND_RADIUS * WIDEST)
	local prev = -ahead
	local swung = 0
	local a = trail[1]
	for k = 0, N - NECK - 1 do
		local b = along(trail, (k + 1) * c)
		local dir = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
		if dir.Magnitude > 1e-4 then
			dir = dir.Unit
			local angle = math.atan2(prev:Cross(dir).Y, prev:Dot(dir))
			local limit = if k == 0 then FIRST_TURN else maxTurn
			local turnBy = math.clamp(angle - swung, -limit, limit) - angle
			if math.abs(turnBy) > 1e-4 then
				swung += turnBy
				local turn = CFrame.fromAxisAngle(UP, turnBy)
				local from = pointAt(trail, k * c)
				local pivot = trail[from]
				for j = from + 1, #trail do
					trail[j] = pivot + turn:VectorToWorldSpace(trail[j] - pivot)
				end
				b = pivot + turn:VectorToWorldSpace(b - pivot)
				dir = turn:VectorToWorldSpace(dir)
			end
			prev = dir
		end
		a = b
	end
end

-- Poses -------------------------------------------------------------------------------

type Want = {
	at: Vector3,
	dir: Vector3,
	jaw: number,
	rate: number,
	jawRate: number,
	coil: number?, -- nil: coiled while still, uncoiled while slithering
	coilRate: number,
	weave: boolean,
	tail: string, -- "trail" (follows the body), "rest", "brandish", "back", "aim", "sweep"
	tongue: number, -- out this far and held (0: flicks now and then while calm)
	wiggle: number,
}

local function lerpPose(a, b, p: number)
	return { at = a.at:Lerp(b.at, p), dir = a.dir:Lerp(b.dir, p) }
end

local function wanted(look: Look, state: string, t: number, now: number, alert: boolean): Want
	local want: Want = {
		at = CALM.at,
		dir = CALM.dir,
		jaw = 0,
		rate = 5,
		jawRate = 10,
		coil = nil,
		coilRate = 2.5,
		weave = true,
		tail = "rest",
		tongue = 0,
		wiggle = 0,
	}
	if state == "idle" or state == "roam" then
		-- Coiled and still: head up, slowly looking about. Slithering: head
		-- low, or reared if a fight is on.
		local glance = {
			at = REST_UP.at + Vector3.new(math.sin(now * 0.45) * 0.35, math.sin(now * 0.8) * 0.08, 0),
			dir = REST_UP.dir + Vector3.new(math.sin(now * 0.45 + 0.6) * 0.45, 0, 0),
		}
		local pose = lerpPose(lerpPose(CALM, glance, look.coil), FIGHT, if alert then 1 else 0)
		want.at, want.dir = pose.at, pose.dir
		want.tail = if look.coil > 0.5 then "rest" else "trail"
		if state == "idle" then
			want.coil = 1
		end
	elseif state == "taunt" then
		-- Reared high, jaws open, hissing with the tongue out and wiggling.
		local bob = math.sin(t * 9) * 0.08
		want.at, want.dir = TAUNT.at + Vector3.new(0, bob, 0), TAUNT.dir
		want.jaw, want.rate, want.coil, want.tail = 0.75, 6, 1, "brandish"
		if t > 0.25 and t < SnakeBoss.TAUNT.duration - 0.15 then
			want.tongue, want.wiggle = 1, 1
		end
	elseif state == "gatling" then
		want.at, want.dir, want.jaw, want.coil, want.tail = GUN.at, GUN.dir, 0.15, 1, "aim"
	elseif state == "volley" then
		want.coil, want.weave = 1, false
		local count = (look.model:GetAttribute("GlobCount") :: number?) or SnakeBoss.VOLLEY.count
		local first = SnakeBoss.globAt(1)
		if t < first then
			-- Rearing back, the jaws opening as the venom swells.
			want.at, want.dir, want.rate = SPIT_DRAW.at, SPIT_DRAW.dir, 9
			want.jaw, want.jawRate = 0.2 + 0.8 * math.clamp(t / first, 0, 1), 12
		elseif t < SnakeBoss.globAt(count) + 0.2 then
			-- A snap forward as each glob leaves, drawing back between.
			local since = (t - first) % SnakeBoss.VOLLEY.gap
			if since < 0.16 then
				want.at, want.dir, want.jaw, want.rate, want.jawRate = SPIT_SNAP.at, SPIT_SNAP.dir, 1.3, 40, 40
			else
				local mid = lerpPose(SPIT_DRAW, SPIT_SNAP, 0.4)
				want.at, want.dir, want.jaw, want.rate, want.jawRate = mid.at, mid.dir, 0.8, 18, 20
			end
		else
			want.at, want.dir, want.jaw, want.jawRate = FIGHT.at, FIGHT.dir, 0, 20
		end
	elseif state == "charge" then
		if t < C.windup then
			want.at, want.dir, want.jaw, want.rate, want.coil, want.tail = CHARGE_LOW.at, CHARGE_LOW.dir, 0.3, 8, 1, "back"
		else
			want.at, want.dir, want.jaw, want.jawRate, want.rate = RUSH.at, RUSH.dir, 1.1, 30, 14
			want.coil, want.coilRate, want.weave, want.tail = 0, 10, false, "trail"
		end
	elseif state == "sweep" then
		want.at, want.dir, want.jaw, want.coil, want.coilRate, want.tail = SWEEP.at, SWEEP.dir, 0.5, 1, 5, "sweep"
		if t < SW.windup then
			want.tongue, want.wiggle = 1, 0.8
		end
	elseif state == "down" then
		want.at, want.dir, want.jaw, want.coil, want.weave, want.tail = LIMP.at, LIMP.dir, 0.45, 0, false, "trail"
		want.tongue, want.wiggle = 0.6, 0
	end
	return want
end

local function approach(c: number, w: number, r: number, dt: number): number
	return c + (w - c) * (1 - math.exp(-r * dt))
end

local function bezier(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: number): Vector3
	local u = 1 - t
	return p0 * (u * u * u) + p1 * (3 * u * u * t) + p2 * (3 * u * t * t) + p3 * (t * t * t)
end

-- An orientation with +Y along `dir`, rolled so `hint` stays on its +Z side
-- (`alt` when the two nearly line up).
local function basis(dir: Vector3, hint: Vector3, alt: Vector3): CFrame
	if math.abs(dir:Dot(hint)) > 0.97 then
		hint = alt
	end
	local x = hint:Cross(dir)
	x = if x.Magnitude > 1e-5 then x.Unit else Vector3.new(1, 0, 0)
	local z = x:Cross(dir).Unit
	return CFrame.fromMatrix(Vector3.zero, x, dir, z)
end

-- The smallest rotation taking unit vector `from` onto unit vector `to`.
local function smallestTurn(from: Vector3, to: Vector3): CFrame
	local axis = from:Cross(to)
	local sine = axis.Magnitude
	if sine < 1e-6 then
		return CFrame.identity
	end
	return CFrame.fromAxisAngle(axis / sine, math.atan2(sine, from:Dot(to)))
end

-- A frame at `pos` whose +Z runs along `z`, kept upright: its +Y as near
-- `hint` as it can be (`alt` when `z` nearly lines up with `hint`).
local function frameAlong(pos: Vector3, z: Vector3, hint: Vector3, alt: Vector3): CFrame
	z = z.Unit
	if math.abs(z:Dot(hint)) > 0.97 then
		hint = alt
	end
	local y = (hint - z * hint:Dot(z)).Unit
	return CFrame.fromMatrix(pos, y:Cross(z), y, z)
end

-- Lays the last `count` joints from the one before them (on the coil) out
-- to `tip` (the gun's back), the last tail bone along `dir`, blended in by
-- `lift`. `out`: the way the tail leaves the coil. The curve's handles
-- lengthen until it is as long as the bones it carries (a curve too short
-- bunched the bones up; one too long stretches them, which reads better).
local function layTail(joints: { [number]: Vector3 }, count: number, tip: Vector3, dir: Vector3, out: Vector3, lift: number)
	local k0 = N - count
	local a = joints[k0]
	local last = tip - dir * (CHORD * S)
	local reach = math.max((last - a).Magnitude, 1)
	local bones = (count - 1) * CHORD * S
	local points, lengths = {}, { 0 }
	local function sample(handle: number, steps: number): number
		local p1 = a + out * (handle * 1.3)
		local p2 = last - dir * handle
		local length = 0
		points[1] = a
		for i = 1, steps do
			points[i + 1] = bezier(a, p1, p2, last, i / steps)
			length += (points[i + 1] - points[i]).Magnitude
			lengths[i + 1] = length
		end
		return length
	end
	local low, high = reach * 0.3, math.max(bones, reach)
	if sample(low, 12) < bones then
		for _ = 1, 10 do
			local mid = (low + high) / 2
			if sample(mid, 12) < bones then
				low = mid
			else
				high = mid
			end
		end
	end
	local total = sample(low, 32)
	local j = 1
	for m = 1, count - 1 do
		local target = total * m / (count - 1)
		while j < #lengths - 1 and lengths[j + 1] < target do
			j += 1
		end
		local span = lengths[j + 1] - lengths[j]
		local f = if span > 1e-6 then math.clamp((target - lengths[j]) / span, 0, 1) else 0
		local k = k0 + m
		joints[k] = joints[k]:Lerp(points[j]:Lerp(points[j + 1], f), lift)
	end
	joints[N] = joints[N]:Lerp(tip, lift)
end

-- Warnings ------------------------------------------------------------------------

local function warnPart(look: Look, fx: Instance, key: string, round: boolean): BasePart
	local part = look.warns[key]
	if part == nil then
		local p = Instance.new("Part")
		p.Shape = if round then Enum.PartType.Cylinder else Enum.PartType.Block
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

-- The charge's strip while it winds up, the sweep's circle while the tail draws back.
local function warnings(look: Look, fx: Instance, state: string, t: number, ground: number)
	local model = look.model
	local from, to = model:GetAttribute("ChargeFrom"), model:GetAttribute("ChargeTo")
	if state == "charge" and t < C.windup and typeof(from) == "Vector3" and typeof(to) == "Vector3" then
		local path = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
		local length = path.Magnitude * math.clamp(t / C.aimUntil, 0.05, 1)
		local dir = if path.Magnitude > 1e-3 then path.Unit else Vector3.new(0, 0, -1)
		local mid = Vector3.new(from.X, ground + 0.15, from.Z) + dir * (length / 2)
		local strip = warnPart(look, fx, "strip", false)
		strip.Size = Vector3.new(C.width, 0.12, math.max(length, 0.2))
		strip.CFrame = CFrame.lookAt(mid, mid + dir)
	else
		dropWarn(look, "strip")
	end
	if state == "sweep" and t < SW.windup then
		local d = SW.reach * 2 * math.clamp(t / SW.windup, 0.1, 1)
		local here = look.root.Position
		local circle = warnPart(look, fx, "circle", true)
		circle.Size = Vector3.new(0.12, d, d)
		circle.CFrame = CFrame.new(here.X, ground + 0.14, here.Z) * CFrame.Angles(0, 0, math.pi / 2)
	else
		dropWarn(look, "circle")
	end
end

-- Sounds -----------------------------------------------------------------------------

-- True the first time `name` is asked for in this state.
local function cue(look: Look, name: string): boolean
	if look.cues[name] then
		return false
	end
	look.cues[name] = true
	return true
end

local function hiss(look: Look, volume: number, speed: number)
	local voice = look.voice
	if voice then
		voice.SoundId = "rbxassetid://" .. pick(SOUNDS.hiss)
		voice.Volume = volume
		voice.PlaybackSpeed = speed
		voice.TimePosition = 0
		voice:Play()
	end
end

local function sounds(look: Look, state: string, t: number)
	local root = look.root
	local firing = false
	if state == "taunt" and cue(look, "taunt") then
		local voice = look.voice
		if voice then
			voice.SoundId = "rbxassetid://" .. SOUNDS.taunt
			voice.Volume = 1.2
			voice.PlaybackSpeed = 0.85
			voice.TimePosition = 0
			voice:Play()
		end
	elseif state == "gatling" then
		if cue(look, "spinUp") then
			oneShot(root, SOUNDS.spinUp, 0.9, 0.55)
		end
		local burst = (look.model:GetAttribute("Burst") :: number?) or G.burst
		firing = t >= G.spin and t < G.spin + burst
	elseif state == "charge" and t >= C.windup and cue(look, "rush") then
		oneShot(root, SOUNDS.whoosh, 1, 0.45)
		hiss(look, 1, 0.8)
	elseif state == "sweep" then
		if cue(look, "sweepHiss") then
			hiss(look, 0.9, 1)
		end
		if t >= SW.windup and cue(look, "swing") then
			oneShot(root, SOUNDS.whoosh, 1.2, 0.6)
		end
	elseif state == "down" and cue(look, "down") then
		hiss(look, 1.2, 0.6)
	end
	local loop = look.gunLoop
	if loop and loop.Playing ~= firing then
		if firing then
			loop:Play()
		else
			loop:Stop()
		end
	end
	if state ~= "taunt" and look.voice and look.voice.SoundId == "rbxassetid://" .. SOUNDS.taunt and look.voice.Playing then
		look.voice:Stop()
	end
end

local function venomSound(name: string, at: Vector3)
	if name == "spit" then
		oneShotAt(at, SOUNDS.spit, 0.9, 0.8 + math.random() * 0.2)
	elseif name == "splat" then
		oneShotAt(at, pick(SOUNDS.splat), 1, 0.8 + math.random() * 0.25)
	end
end

-- Every frame -----------------------------------------------------------------------

local function hide(look: Look, fx: Instance, now: number)
	if look.shown then
		look.shown = false
		look.folder.Parent = nil
	end
	clearWarns(look)
	if look.gunLoop and look.gunLoop.Playing then
		look.gunLoop:Stop()
	end
	Venom.update(look.venom, look.model, fx, now, "gone", 0, nil, venomSound)
end

function Look.update(look: Look, now: number, dt: number, fx: Instance)
	local model = look.model
	local state = (model:GetAttribute("State") :: string?) or "idle"
	local stateAt = (model:GetAttribute("StateAt") :: number?) or now
	local t = now - stateAt
	if stateAt ~= look.stateAt then
		look.stateAt = stateAt
		look.cues = {}
	end
	look.state = state

	if state == "gone" then
		hide(look, fx, now)
		return
	elseif not look.shown then
		look.shown = true
		look.folder.Parent = model
		layTrail(look)
	end

	-- The heading eases toward the root's (a Humanoid snaps round).
	local rootBase = SnakeBoss.base(look.root.CFrame)
	local facing = rootBase.LookVector
	if Vector3.new(facing.X, 0, facing.Z).Magnitude > 1e-3 then
		local target = math.atan2(-facing.X, -facing.Z)
		local diff = (target - look.yaw + math.pi) % (2 * math.pi) - math.pi
		local turn = TURN_RATE * dt
		look.yaw += math.clamp(diff * (1 - math.exp(-12 * dt)), -turn, turn)
	end
	local base = CFrame.new(rootBase.Position) * CFrame.Angles(0, look.yaw, 0)
	local here = base.Position
	local ground = here.Y
	local ahead = flatUnit(base.LookVector, Vector3.new(0, 0, -1))
	local last = look.lastRoot or here
	local moved = Vector3.new(here.X - last.X, 0, here.Z - last.Z)
	if moved.Magnitude > 60 * S then -- put somewhere new (it came back)
		layTrail(look)
		moved = Vector3.zero
	end
	look.lastRoot = here
	if dt > 0 then
		look.speed = approach(look.speed, moved.Magnitude / dt, 10, dt)
	end
	local back = moved:Dot(ahead)
	if back < 0 then
		local shift = ahead * back
		for i = 1, #look.trail do
			look.trail[i] += shift
		end
		moved -= shift
	end

	local want = wanted(look, state, t, now, model:GetAttribute("Alert") == true)

	-- The weave: swings with the distance travelled, so the trail is an S.
	local size = S * WEAVE_SIZE
	local swing = if want.weave then WEAVE * size * math.clamp(look.speed / (3 * S), 0, 1) else 0
	look.weave = approach(look.weave, swing, 4, dt)
	look.phase += moved.Magnitude / (WAVE * size) * 2 * math.pi
	local heading = if moved.Magnitude > 1e-4 then moved.Unit else ahead
	local side = Vector3.new(-heading.Z, 0, heading.X)
	local lateral = side * (look.weave * math.sin(look.phase))
	local crumb = here + lateral
	local trail = look.trail
	if #trail >= 2 and (crumb - trail[2]).Magnitude < 0.25 * S then
		trail[1] = crumb
	else
		table.insert(trail, 1, crumb)
	end
	local keep = (N + 4) * CHORD * S
	local walked = 0
	for i = 2, #trail do
		walked += (trail[i] - trail[i - 1]).Magnitude
		if walked > keep then
			for _ = #trail, i + 1, -1 do
				table.remove(trail)
			end
			break
		end
	end
	straighten(look, ahead)

	-- The head's pose.
	look.headAt = look.headAt:Lerp(want.at, 1 - math.exp(-want.rate * dt))
	look.headDir = look.headDir:Lerp(want.dir.Unit, 1 - math.exp(-want.rate * dt))
	look.jawOpen = approach(look.jawOpen, want.jaw, want.jawRate, dt)

	-- The coil: still, the body winds round the neck; it fights from the coil.
	local coilWant = want.coil or (if look.speed < COIL_SPEED * S then 1 else 0)
	if coilWant > 0 and look.coil < 0.02 then
		look.coilYaw = look.yaw
	end
	look.coil = approach(look.coil, coilWant, want.coilRate, dt)

	-- The spine: joints 0 (the back of the head) to N (the tail tip), each its
	-- own distance back along the path the body lies on (the trail, wound
	-- into the coil).
	local coilFrame = CFrame.new(here) * CFrame.Angles(0, look.coilYaw, 0)
	local function bodyAt(d: number): Vector3
		local p = along(trail, d)
		if look.coil > 0.001 then
			local q = d / (CHORD * S)
			local i0 = math.floor(q)
			local a = if i0 <= 0 then Vector3.zero else COIL_POINTS[math.min(i0, #COIL_POINTS)]
			local b = COIL_POINTS[math.clamp(i0 + 1, 1, #COIL_POINTS)]
			p = p:Lerp(coilFrame:PointToWorldSpace(a:Lerp(b, q - i0) * S), look.coil)
		end
		return p
	end
	local joints: { [number]: Vector3 } = {}
	for k = NECK, N do
		joints[k] = bodyAt((k - NECK) * CHORD * S) + UP * (RADIUS[math.clamp(k, 1, N)] * BELLY * S)
	end

	-- The tail: lifted out of the coil to hold the gun, or swung round.
	local aimAttr = model:GetAttribute("AimAt")
	if typeof(aimAttr) == "Vector3" then
		look.aim = if look.aim then (look.aim :: Vector3):Lerp(aimAttr, 1 - math.exp(-14 * dt)) else aimAttr
	end
	local liftWant = if want.tail == "trail" then 0 else 1
	look.tailLift = approach(look.tailLift, liftWant, if want.tail == "sweep" then 12 else 5, dt)
	if want.tail == "sweep" then
		local from = (model:GetAttribute("SweepFrom") :: number?) or 0
		local spin = (model:GetAttribute("SweepSpin") :: number?) or 1
		local angle = from + spin * 2 * math.pi * SnakeBoss.sweepTurn(t)
		local out = SnakeBoss.dirOf(angle)
		local tip = Vector3.new(here.X, ground, here.Z) + out * SWEEP_TIP + UP * (0.9 * S)
		local whip = (SnakeBoss.dirOf(angle - spin * 0.5) + UP * 0.3).Unit
		layTail(joints, SWEEP_N, tip, out, whip, look.tailLift)
		look.holdAt, look.holdDir = tip, out
	elseif look.tailLift > 0.001 then
		local at, dir
		if want.tail == "aim" then
			-- Exactly where the server's bullets start from.
			at = SnakeBoss.gunBase(look.root.CFrame)
			local aim = look.aim
			dir = if aim and (aim - at).Magnitude > 1 then (aim - at).Unit else base.LookVector
			local burst = (model:GetAttribute("Burst") :: number?) or G.burst
			if t >= G.spin and t < G.spin + burst then
				at += Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * (0.07 * S)
			end
		else
			local hold = HOLD[want.tail] or HOLD.rest
			at = base:PointToWorldSpace(hold.at * S)
			dir = base:VectorToWorldSpace(hold.dir).Unit
		end
		local blend = if want.tail == "aim" then 1 - math.exp(-16 * dt) else 1 - math.exp(-7 * dt)
		look.holdAt = if look.holdAt then (look.holdAt :: Vector3):Lerp(at, blend) else at
		look.holdDir = look.holdDir:Lerp(dir, blend).Unit
		layTail(joints, RAISE, look.holdAt :: Vector3, look.holdDir, UP, look.tailLift)
	end

	-- The neck: a curve from the root up to the back of the head.
	local headBase = base:PointToWorldSpace(look.headAt * S) + lateral
	local headDir = base:VectorToWorldSpace(look.headDir).Unit
	local rise = math.clamp(look.headAt.Y * 0.7, 0.2, 2.6) * S
	local p0 = joints[NECK]
	local p1 = p0 + UP * rise + ahead * (0.2 * S)
	local p2 = headBase - headDir * (1.0 * S) - UP * (0.2 * S)
	for k = 0, NECK - 1 do
		joints[k] = bezier(p0, p1, p2, headBase, 1 - k / NECK)
	end

	-- The frames the rigid pieces ride: the head looks along headDir (rest:
	-- -Z), the gun along the last tail bone (rest: +Z).
	local headFrame = frameAlong(joints[0], -headDir, UP, -ahead)
	local tailDir = joints[N] - joints[N - 1]
	tailDir = if tailDir.Magnitude > 1e-4 then tailDir.Unit else -ahead
	local gunFrame = frameAlong(joints[N], tailDir, UP, ahead)

	local parts: { BasePart } = {}
	local frames: { CFrame } = {}
	local function put(p: BasePart, cf: CFrame)
		table.insert(parts, p)
		table.insert(frames, cf)
	end

	if look.meshes then
		-- Bones: the root follows the base frame; each bone spans its joints.
		-- Body bones turn from where they were last frame by the smallest
		-- turn, then roll back toward "back up" at ROLL_RATE at most
		-- (SnakeRenderer.Look's way); the head and the last tail bone take
		-- the pieces' frames.
		local rootCF = CFrame.lookAt(here, here + ahead)
		if look.rootPart then
			look.rootPart.CFrame = rootCF
		end
		local rootRot = rootCF.Rotation
		local boneWorld: { [string]: CFrame } = {}
		for _, name in BONE_ORDER do
			local bone = look.bones[name]
			local rest = look.restRot[name]
			if bone == nil or rest == nil then
				continue
			end
			local world
			if name == "Head" then
				world = CFrame.new(joints[0]) * headFrame.Rotation * rest
			elseif name == "Seg" .. N then
				world = CFrame.new(joints[N - 1]) * gunFrame.Rotation * rest
			else
				local k = tonumber(name:sub(4)) :: number
				local a, b = joints[k - 1], joints[k]
				local restWorld = rootRot * rest
				local span = b - a
				local turned = restWorld
				if span.Magnitude > 1e-4 then
					local dir = span.Unit
					local backUp = basis(dir, UP, ahead) * basis(restWorld.UpVector, UP, ahead):Inverse() * restWorld
					local lastRot = look.boneRot[name]
					if lastRot == nil then
						turned = backUp
					else
						turned = smallestTurn(lastRot.UpVector, dir) * lastRot
						local gap = turned:Inverse() * backUp
						local roll = math.atan2(-gap.RightVector.Z, gap.RightVector.X)
						local level = math.clamp((0.97 - math.abs(dir.Y)) / 0.4, 0, 1)
						local most = ROLL_RATE * dt * level
						turned *= CFrame.Angles(0, math.clamp(roll, -most, most), 0)
					end
					look.boneRot[name] = turned
				end
				world = CFrame.new(a) * turned
			end
			local parentBone = bone.Parent
			local parentCF = if parentBone and parentBone:IsA("Bone") then boneWorld[parentBone.Name] or rootCF else rootCF
			bone.Transform = (parentCF * bone.CFrame):ToObjectSpace(world)
			boneWorld[name] = world
		end
	else
		for k = 0, N do
			local ball = look.spine[k + 1]
			if ball then
				put(ball, CFrame.new(joints[k]))
			end
		end
	end

	-- Head pieces, the jaw on its hinge, the fangs folding as it shuts.
	local j0 = look.j0
	local function onHead(frame: CFrame, rest: CFrame): CFrame
		return frame * CFrame.new((rest.Position - j0) * S) * rest.Rotation
	end
	for _, piece in look.head do
		put(piece.part, onHead(headFrame, piece.rest))
	end
	local hinge = (MESH.hinge - j0) * S
	local jawFrame = headFrame * CFrame.new(hinge) * CFrame.Angles(-look.jawOpen, 0, 0) * CFrame.new(-hinge)
	for _, piece in look.jaw do
		put(piece.part, onHead(jawFrame, piece.rest))
	end
	local open = math.clamp(look.jawOpen / 0.8, 0, 1)
	local fangRoot = (MESH.fangRoot - j0) * S
	local fangFrame = headFrame * CFrame.new(fangRoot) * CFrame.Angles(-(1 - open) * 1.3, 0, 0) * CFrame.new(-fangRoot)
	for _, piece in look.fangs do
		put(piece.part, onHead(fangFrame, piece.rest))
	end

	-- The gun, and its barrels spinning about its axis.
	local spinWant = 0
	if state == "gatling" then
		local burst = (model:GetAttribute("Burst") :: number?) or G.burst
		if t < G.spin then
			spinWant = BARREL_SPIN * math.clamp(t / G.spin, 0, 1)
		elseif t < G.spin + burst then
			spinWant = BARREL_SPIN
		else
			spinWant = BARREL_SPIN * math.clamp(1 - (t - G.spin - burst) / G.cool, 0, 1)
		end
		look.barrelSpeed = spinWant
	else
		look.barrelSpeed = approach(look.barrelSpeed, if state == "taunt" then 22 else 0, 1.5, dt)
	end
	look.barrelAngle = (look.barrelAngle + look.barrelSpeed * dt) % (2 * math.pi)
	local function onGun(frame: CFrame, rest: CFrame): CFrame
		return frame * CFrame.new((rest.Position - JN_REST) * S) * rest.Rotation
	end
	for _, piece in look.gun do
		put(piece.part, onGun(gunFrame, piece.rest))
	end
	local spun = gunFrame * CFrame.fromAxisAngle(Vector3.zAxis, look.barrelAngle)
	for _, piece in look.barrels do
		put(piece.part, onGun(spun, piece.rest))
	end

	-- Eyes burn red once it is enraged.
	local enraged = model:GetAttribute("Enraged") == true
	if enraged ~= look.enraged then
		look.enraged = enraged
		for _, piece in look.head do
			if piece.eye then
				piece.part.Color = if enraged then EYE_ENRAGED else EYE
			end
		end
	end

	-- The tongue: held out and wiggling (the taunt), or a flick now and then.
	local out, wiggle = want.tongue, want.wiggle
	if out <= 0 and (state == "idle" or state == "roam") then
		if now >= look.tongueNext then
			look.tongueAt = now
			look.tongueNext = now + 1.5 + math.random() * 2.5
			if math.random() < 0.4 then
				hiss(look, 0.45, 0.9 + math.random() * 0.2)
			end
		end
		local f = (now - look.tongueAt) / 0.55
		if f > 0 and f < 1 then
			out, wiggle = math.sin(f * math.pi), 0.7
		end
	end
	look.tongueOut = approach(look.tongueOut, out, 16, dt)
	local shown = look.tongueOut > 0.05
	if shown then
		local lengths = MESH.tongue
		local w = math.sin(now * 24) * wiggle
		local flick = math.sin(now * 31 + 1) * 0.12 * wiggle
		local total = lengths.Tongue1 + lengths.Tongue2 + lengths.Fork
		local f0 = headFrame
			* CFrame.new((MESH.mouthTip - j0) * S)
			* CFrame.Angles(-0.2 + flick, 0.25 * w, 0)
			* CFrame.new(0, 0, (1 - look.tongueOut) * total * S)
		local f1 = f0 * CFrame.new(0, 0, -lengths.Tongue1 * S) * CFrame.Angles(0.12 - flick, -0.5 * w, 0)
		local f2 = f1 * CFrame.new(0, 0, -lengths.Tongue2 * S) * CFrame.Angles(0, 0.4 * w, 0)
		local chain = { f0, f1, f2 * CFrame.Angles(0.05, 0.5, 0), f2 * CFrame.Angles(-0.05, -0.5, 0) }
		for i, piece in look.tongue do
			local frame = chain[i]
			if frame then
				put(piece.part, frame * CFrame.new(piece.rest.Position * S) * piece.rest.Rotation)
			end
		end
	end
	for _, piece in look.tongue do
		piece.part.Transparency = if shown then 0 else 1
	end

	Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	warnings(look, fx, state, t, ground)
	local mouth = headFrame:PointToWorldSpace((MESH.mouthTip - j0) * S)
	Venom.update(look.venom, model, fx, now, state, t, mouth, venomSound)
	sounds(look, state, t)
end

return Look
