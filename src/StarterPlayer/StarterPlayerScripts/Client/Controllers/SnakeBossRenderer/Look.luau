--!strict
--[[
	SnakeBossRenderer.Look: Old Rattlebarrel drawn on this device.

	The Blender boss (tools/monsters/snakeboss.py; Tables.SnakeBossMesh;
	ReplicatedStorage.Art.snakeboss, uploaded as Tables.MonsterArt.snakeboss,
	2026-12-02): one skinned body whose bones this lays along the spine every
	frame, its lower jaw on a Jaw bone that turns about the hinge, so the
	mouth opens as part of the skin and the throat stretches after it (user,
	2026-12-02: "can you make hte mouth blend into the body instead of being
	a visibly disjointed piece?"); plus rigid pieces: fangs, eyes, hat (on
	the head), the gun and its barrels (on the tail tip), and the tongue's
	chain. Until that art arrives (ArtService loads it a moment after the
	server starts, or never if the asset fails to load) it is drawn as a
	STAND-IN of plain parts (balls down the spine, a block head with a hat,
	a gun with three barrels). The controller builds it again when the art
	arrives. The skin and every piece but the eyes are matte (Fabric, as
	the wolves; user, 2026-12-02: "make the texture of the boss matte").

	In a fight it lies along the path it slithered (the trail, Shared
	SnakeBossTrail, which the server's hitboxes follow too) in deep S curves
	that stay where they were laid as it slides along them, gathering deeper
	when it stops (user, 2026-12-02: "it doesn't make sense for the snake to
	just completely straighten"), its front raised in an S that sways while
	it stands, the gun held up at the end of its tail like a rattle (user,
	2026-12-02: "the snake doesn't always need to be coiled up"). It winds
	into its coil only to sleep, to taunt, and to brace the gatling, the
	storm and High Noon (SnakeBoss.COILED); after, the coil is laid into the
	trail where it lies and it slithers out of it after its head
	(SnakeBossBody.bake), never unrolling. The trail is laid exactly as the
	server lays it (SnakeBoss.followTrail); where the body lies on it (the
	S, kept on the server's: Weave; the coil as far as it is wound) and how
	it holds itself come from Shared SnakeBossBody, eased as the server
	eases them, so the body stays inside the hitboxes the server puts on it.

	The spine is laid like the preview's (tools/monsters/snakeboss.py
	lay_spine; the coil is SnakeRenderer.Look's), at SnakeBoss.SCALE:
	  Neck     a curve of a set length (per pose) from where the body leaves
	           the ground up to the back of the head: it sets off along the
	           body's own line tipped up a little and arrives along the
	           head's line, so it lifts off in a curve and the head runs on
	           from it with no corner: a tall S when it rears out of the
	           coil, short and low when it slithers (user, 2026-12-02: the
	           head should flow from the neck "like a real snake"). Behind it
	           the body lies along the trail or the coil, which leaves the
	           root straight back and turns under it after its heading.
	           Closing in on its target (the roam) or slithering past them
	           (the Sidewinder) the head turns to watch them, and in the
	           storm it follows the gun (SnakeBoss.watchTurn, as the server's
	           head hitbox turns)
	  Tail     the end of the tail rises as one curve from wherever the body
	           lies (the coil, or the end of the body stretched out), setting
	           off on along it tipped up a little, to hold the gun: straight
	           up like the rattlesnakes' raised rattle
	           at rest (rattling before a charge, higher in the taunt), swung
	           over its back and aimed at `AimAt` in the gatling and High
	           Noon's draw (its back exactly at SnakeBoss.gunBase, where the
	           server's bullets start from), arched high over the body like a
	           scorpion's sting and swept across its fan in the storm
	           (SnakeBoss.sprayBase, sprayAim), raised and aimed in at the
	           end of the body in the Sidewinder, and
	           in the whip only its last WHIP.length studs lash across a fan
	           round where it lifts (SnakeBoss.whipAt: the server hits along
	           the same), the rest of the body staying where it lies
	  Strike   the head drawn back over the body, darted out and snapped
	           back (SnakeBoss.strikePose, where the server bites from)
	  Dive     reared up tall, then the body follows its root's arc through
	           the air (the trail is laid in the air), the head leading
	           (SnakeBoss.divePose), and falls to the ground as it lands
	  Bends    no joint bends more than MAX_BEND (relax): the foot of the
	           neck, where the tail lifts off and where it meets the gun are
	           rounded off (user, 2026-12-02: "round out whereever the snake
	           body curves in sharp angles ... a real snake would DIE if they
	           did that")
	  Roll     bones on the ground keep their backs up; off the ground each
	           takes its neighbour's roll (snakeboss.py seg_axes), so the
	           neck's S never flips over
	  Gun      the barrels spin up, fire and spin down; tracers and muzzle
	           flashes are EffectsHud's (the server's "shot" results), started
	           from the muzzle of the gun as drawn here (Look.muzzle,
	           EffectsHud.muzzleFrom): the server's gun is where its own
	           body lies, a little off this one, and its flashes jumped about
	           the drawn gun (user, 2026-12-03: "its a bit glitchy with the
	           gun tail, it keeps like...spazzing and flashing all over the
	           place")
	  Tongue   long and forked, from the floor of the mouth, riding the jaw:
	           flicks out now and then, and in the taunt hangs out wiggling
	           while it hisses (user, 2026-12-02: "have a forked tongue that
	           it sticks out and hisses and wiggles")
	  Venom    the volley's globs, splashes and puddles (Venom.luau)
	  Warnings flat red, snapping off when the move lands: the whip's fan
	           and the storm's (wedges; a disc under each glob is Venom's),
	           the strike's short strip, the dive's circle, High Noon's sight
	           line (trembling, then locked, flashing white before the shot;
	           it stops at the first rock, as the shot does)
	  Impacts  the dive's landing, the whip's crack, High Noon's shot and its
	           rocks rising, its brood bursting out of the sand: a ring of
	           sand, dust and the camera shaken nearby (the Giant Scorpion's,
	           ScorpionRenderer.RockArt.impact)
	  Sounds   hisses, the gun spinning up and firing, spits, splats, the
	           tail's whoosh, High Noon's bell and shot (free Creator Store
	           sounds; ProSoundEffects ones where there was a good one)
	Enraged, its eyes burn red.

	Every rigid piece is placed from its spot in the model's rest pose (scale
	1) relative to the joint it rides: the head frame looks along the head,
	kept upright; the gun frame runs along the last tail bone with that
	bone's roll. The head and last tail bones of the skinned body use the
	same frames, so skin and pieces agree.
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local SnakeBoss = require(ReplicatedStorage.Shared.Monsters.SnakeBoss)
local Body = require(ReplicatedStorage.Shared.Monsters.SnakeBossBody)
local SnakeBossMesh = require(ReplicatedStorage.Shared.Tables.SnakeBossMesh)

local Venom = require(script.Parent.Venom)
local RockArt = require(script.Parent.Parent.ScorpionRenderer.RockArt)

local Look = {}

local MESH = SnakeBossMesh :: any
local S = SnakeBoss.SCALE
local N = SnakeBoss.SEGMENTS
local CHORD = SnakeBoss.CHORD
local G = SnakeBoss.GATLING
local C = SnakeBoss.CHARGE
local W = SnakeBoss.WHIP
local K = SnakeBoss.STRIKE
local D = SnakeBoss.DIVE
local ST = SnakeBoss.STORM
local F = SnakeBoss.STRAFE
local NN = SnakeBoss.NOON
local BR = SnakeBoss.BROOD
local CB = SnakeBoss.CLOUDBURST
local QD = SnakeBoss.QUICKDRAW
local RADIUS: { number } = MESH.radius
local UP = Vector3.new(0, 1, 0)
local ART_KEY = "snakeboss"

-- Where the body lies and how it holds itself (the coil, the neck, the
-- tail): Shared SnakeBossBody, as the server's hitboxes have it.
local BELLY = Body.BELLY

-- No sharp bends (relax; snakeboss.py relax).
local MAX_BEND = math.rad(30) -- most a joint bends between its two bones
local RELAX_PASSES = 8 -- passes a frame (each frame starts from the last one's answer)
local RELAX_TWISTED = 24 -- more while the coil is turned away under the head (it lags as the body turns in place)
local RELAX_KINKED = 48 -- more while a quick change of pose leaves a joint bent sharply: none at KINK_FROM, all KINK_SPAN past it
local KINK_FROM = math.rad(45)
local KINK_SPAN = math.rad(60)
local LIFT_RAMP = 3 -- studs of body (scale 1) on the ground either side of where it leaves it that may lift into the curve
local NECK_GLIDE = 30 -- studs a second a neck joint may move beyond the head's own move (Body.layNeck switching how it stands)
local PHASE_FIX = 6 -- a share a second of the gap to the server's S (Weave) closed

local RATTLE = 0.12 -- studs (scale 1) the raised gun shakes before a charge
local BARREL_SPIN = 40 -- radians a second, flat out
local J0_REST = Vector3.new(0, 1, 0) -- spine joint 0 (the back of the head), rest pose, scale 1
local JN_REST: Vector3 = MESH.gunAxis -- spine joint N (the tail tip: the gun's back)

local WARN = Color3.fromRGB(255, 72, 48)
local FLASH = Color3.new(1, 1, 1) -- High Noon's line, the moment before the shot
local SHOT = Color3.fromRGB(255, 240, 204) -- High Noon's shot
local SHOT_FADE = 0.3 -- seconds the shot's streak hangs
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
	slam = 9114036511, -- "Deep Impacts 7" (ProSoundEffects): the dive's landing, the whip's crack, High Noon's rocks and shot
	bell = 87058958593472, -- "Church Bell Toll" (Daily Sounds): High Noon, three tolls
	bigShot = 7945552098, -- "NTW-20 shot": High Noon's one shot
}

-- Head poses (base frame, scale 1; SnakeBoss.POSES, where the server puts
-- the head's hitbox): where the back of the head is, which way it looks,
-- and how much body stands in the neck.
type Pose = SnakeBoss.Pose
local POSES = SnakeBoss.POSES
local CALM: Pose = POSES.calm
local REST_UP: Pose = POSES.restUp
local FIGHT: Pose = POSES.fight
local READY: Pose = POSES.ready
local TAUNT: Pose = POSES.taunt
local GUN: Pose = POSES.gun
local SPIT_DRAW: Pose = POSES.spitDraw
local SPIT_SNAP: Pose = POSES.spitSnap
local CHARGE_LOW: Pose = POSES.chargeLow
local RUSH: Pose = POSES.rush
local LIMP: Pose = POSES.limp

local BONE_ORDER = { "Seg1", "Head", "Jaw" } -- parents before children
for k = 2, N do
	table.insert(BONE_ORDER, "Seg" .. k)
end

type Piece ={ part: BasePart, rest: CFrame, eye: boolean? } -- rest: its place in the model's rest pose (scale 1)

export type Look = {
	model: Model,
	root: BasePart,
	meshes: boolean,
	folder: Model,
	shown: boolean,
	rootPart: BasePart?,
	bones: { [string]: Bone },
	restRot: { [string]: CFrame },
	j0: Vector3, -- the head bone's rest point (scale 1)
	jawAt: Vector3, -- the Jaw bone's rest point (scale 1): the hinge
	head: { Piece },
	jaw: { Piece },
	fangs: { Piece },
	gun: { Piece },
	barrels: { Piece },
	muzzleAt: Vector3?, -- the gun's muzzle as drawn last frame (nil: the tail is down)
	tongue: { Piece }, -- Tongue1, Tongue2, then the fork twice
	spine: { BasePart }, -- the stand-in's balls, joint 0 to N
	yaw: number,
	trail: { Vector3 },
	lastRoot: Vector3?,
	held: Body.Held, -- how wound the coil is, how much body stands in the neck, how the tail is held: as the server's hitboxes have it
	weaveSeen: number?, -- the server's S phase (Weave) last seen
	phaseFix: number, -- what is left to close of the gap to it
	headAt: Vector3,
	headDir: Vector3,
	jawOpen: number,
	relaxOff: { Vector3 }, -- [k + 1]: how far relax moved joint k last frame (this frame starts there)
	neckWas: { Vector3 }?, -- [k + 1]: neck joint k last frame, in the frame of the body's heading (the glide)
	neckHeadWas: Vector3?, -- the back of the head last frame, in that frame
	aim: Vector3?, -- where the gatling aims (AimAt, eased)
	gunAim: Vector3?, -- where the sidearm aims (GunAim, eased)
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
	-- Fabric: matte, no shine off the sky, as the wolves (user, 2026-12-02:
	-- "make the texture of the boss matte"). SmoothPlastic put a white band
	-- along the body and gloss on the hat; Plaster and Rubber only dimmed it.
	p.Material = Enum.Material.Fabric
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
	-- Head: skull, hat (sitting on the head, as the model's now does), eyes.
	block(look, look.head, Block, Vector3.new(2.4, 1.0, 3.0), CFrame.new(0, 1.2, -1.45), STAND_IN.head)
	block(look, look.head, Cylinder, Vector3.new(0.1, 3.3, 3.3), CFrame.new(-0.04, 1.88, -0.79) * flatDisc, STAND_IN.felt)
	block(look, look.head, Block, Vector3.new(1.56, 0.2, 1.76), CFrame.new(-0.04, 2.04, -0.79), STAND_IN.band)
	block(look, look.head, Block, Vector3.new(1.5, 0.9, 1.7), CFrame.new(-0.04, 2.42, -0.79), STAND_IN.felt)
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
	-- Gun: only the barrels (user, 2026-12-02): the collar round the tail's
	-- end, then six barrels in brass rings, as the model's.
	local z = JN_REST.Z
	block(look, look.gun, Cylinder, Vector3.new(1.27, 1.24, 1.24), CFrame.new(0, 1, z - 0.415) * alongZ, STAND_IN.iron)
	block(look, look.gun, Cylinder, Vector3.new(0.22, 0.94, 0.94), CFrame.new(0, 1, z + 0.33) * alongZ, STAND_IN.brass)
	for i = 0, 5 do
		local a = i * math.pi / 3
		block(look, look.barrels, Cylinder, Vector3.new(3.93, 0.19, 0.19), CFrame.new(math.cos(a) * 0.28, 1 + math.sin(a) * 0.28, z + 2.235) * alongZ, STAND_IN.steel)
	end
	block(look, look.barrels, Cylinder, Vector3.new(0.12, 0.82, 0.82), CFrame.new(0, 1, z + 2.36) * alongZ, STAND_IN.brass)
	block(look, look.barrels, Cylinder, Vector3.new(0.16, 0.86, 0.86), CFrame.new(0, 1, z + 3.92) * alongZ, STAND_IN.brass)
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
	local jawBone = rootTemplate:FindFirstChild("Jaw", true)
	if jawBone and jawBone:IsA("Bone") then
		look.jawAt = rootTemplate.CFrame:PointToObjectSpace(jawBone.WorldPosition)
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
	look.trail = SnakeBoss.layTrail(base)
	look.lastRoot = base.Position
	look.yaw = SnakeBoss.yawOf(base.LookVector)
	look.held.phase = 0
	look.held.plain = math.huge
	look.weaveSeen, look.phaseFix = nil, 0
	look.relaxOff = table.create(N + 1, Vector3.zero)
	look.neckWas, look.neckHeadWas = nil, nil
end

-- The pose it starts in (Look.new's): coiled, reared, the gun up, facing
-- the way the root does. Also on coming back after it was gone: left as it
-- fell, it popped in dead where it respawned and its neck kinked as it rose.
local function freshPose(look: Look)
	local facing = look.root.CFrame.LookVector
	look.yaw = math.atan2(-facing.X, -facing.Z)
	look.held = Body.newHeld(look.yaw)
	look.headAt, look.headDir, look.jawOpen = REST_UP.at, REST_UP.dir.Unit, 0
	look.neckWas, look.neckHeadWas = nil, nil
	look.aim = nil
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
		j0 = J0_REST,
		jawAt = MESH.hinge,
		head = {},
		jaw = {},
		fangs = {},
		gun = {},
		barrels = {},
		muzzleAt = nil,
		tongue = {},
		spine = {},
		yaw = math.atan2(-facing.X, -facing.Z),
		trail = {},
		lastRoot = nil,
		held = Body.newHeld(math.atan2(-facing.X, -facing.Z)),
		weaveSeen = nil,
		phaseFix = 0,
		headAt = REST_UP.at,
		headDir = REST_UP.dir.Unit,
		jawOpen = 0,
		relaxOff = table.create(N + 1, Vector3.zero),
		neckWas = nil,
		neckHeadWas = nil,
		aim = nil,
		gunAim = nil,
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

-- Laying it, following it and keeping it from folding: Shared SnakeBossTrail.

local function wrapAngle(a: number): number
	return (a + math.pi) % (2 * math.pi) - math.pi
end

-- Poses -------------------------------------------------------------------------------

type Want = {
	at: Vector3,
	dir: Vector3,
	jaw: number,
	rate: number,
	jawRate: number,
	shape: Body.Shape, -- how wound the coil is, how much body stands in the neck, how the tail is held (the server's hitboxes have the same)
	shake: number, -- the raised gun rattles this much (0 to 1)
	tongue: number, -- out this far and held (0: flicks now and then while calm)
	wiggle: number,
}

local function lerpPose(a: Pose, b: Pose, p: number): Pose
	return { at = a.at:Lerp(b.at, p), dir = a.dir:Lerp(b.dir, p), neck = a.neck + (b.neck - a.neck) * p }
end

local function setPose(want: Want, pose: Pose)
	want.at, want.dir = pose.at, pose.dir
end

-- `turn`: how far round the head turns to watch its target, in the states
-- it does (SnakeBoss.watchTurn).
local function wanted(look: Look, state: string, t: number, now: number, alert: boolean, turn: number): Want
	local want: Want = {
		at = CALM.at,
		dir = CALM.dir,
		jaw = 0,
		rate = 5,
		jawRate = 10,
		shape = Body.shapeFor(state, t, alert, look.held.speed, turn),
		shake = 0,
		tongue = 0,
		wiggle = 0,
	}
	if state == "idle" then
		-- Asleep in its coil: reared up, slowly looking about.
		setPose(want, {
			at = REST_UP.at + Vector3.new(math.sin(now * 0.45) * 0.35, math.sin(now * 0.8) * 0.08, 0),
			dir = REST_UP.dir + Vector3.new(math.sin(now * 0.45 + 0.6) * 0.45, 0, 0),
			neck = REST_UP.neck,
		})
	elseif state == "roam" then
		if alert then
			-- Stretched out along its trail, the gun held up at the end of its
			-- tail like a rattle. Slithering, the head rides high on a short
			-- neck, turned to watch its target; stopped, the front rises in a
			-- tall S over the body and sways, ready to strike.
			local still = 1 - math.clamp(look.held.speed / (6 * S), 0, 1)
			local sway = math.sin(now * 1.35)
			setPose(want, SnakeBoss.turnPose(lerpPose(FIGHT, {
				at = READY.at + Vector3.new(sway * 0.55, math.sin(now * 2.1) * 0.12, 0),
				dir = READY.dir + Vector3.new(math.sin(now * 1.35 - 0.5) * 0.3, 0, 0),
				neck = READY.neck,
			}, still), turn))
		else
			-- Nobody to fight: low to the ground, the tail laid down.
			setPose(want, CALM)
		end
	elseif state == "taunt" then
		-- Reared high, jaws open, hissing with the tongue out and wiggling,
		-- the gun held higher.
		setPose(want, TAUNT)
		want.at += Vector3.new(0, math.sin(t * 9) * 0.08, 0)
		want.jaw = 0.75
		if t > 0.25 and t < SnakeBoss.TAUNT.duration - 0.15 then
			want.tongue, want.wiggle = 1, 1
		end
	elseif state == "gatling" then
		-- Coils up (it often comes straight off a roam) and the tail rises
		-- out of the coil to swing the gun over.
		setPose(want, GUN)
		want.jaw = 0.15
	elseif state == "volley" then
		-- Spat from the raised S, stretched out.
		local count = (look.model:GetAttribute("GlobCount") :: number?) or SnakeBoss.VOLLEY.count
		local first = SnakeBoss.globAt(1)
		if t < first then
			-- Rearing back, the jaws opening as the venom swells.
			setPose(want, SPIT_DRAW)
			want.jaw, want.jawRate = 0.2 + 0.8 * math.clamp(t / first, 0, 1), 12
		elseif t < SnakeBoss.globAt(count) + 0.2 then
			-- A snap forward as each glob leaves, drawing back between.
			local since = (t - first) % SnakeBoss.VOLLEY.gap
			if since < 0.16 then
				setPose(want, SPIT_SNAP)
				want.jaw, want.jawRate = 1.3, 40
			else
				setPose(want, lerpPose(SPIT_DRAW, SPIT_SNAP, 0.4))
				want.jaw, want.jawRate = 0.8, 20
			end
		else
			setPose(want, FIGHT)
			want.jaw, want.jawRate = 0, 20
		end
	elseif state == "charge" then
		if t < C.windup then
			-- Head down, the raised gun rattling like a rattle.
			setPose(want, CHARGE_LOW)
			want.jaw = 0.3
			want.shake = math.clamp(t / 0.25, 0, 1)
		else
			setPose(want, RUSH)
			want.jaw, want.jawRate = 1.1, 30
		end
	elseif state == "coil" then
		-- Gathered into its coil, rattling, swinging round to face them.
		setPose(want, want.shape.pose)
		want.jaw = 0.35
		want.shake = 1
		want.tongue, want.wiggle = 0.8, 0.6
	elseif state == "recover" then
		-- Winded after the charge, head low and lifting, jaws working.
		setPose(want, want.shape.pose)
		want.jaw, want.jawRate = 0.35 + 0.25 * math.sin(now * 8), 14
	elseif state == "brood" then
		-- Rears up and rattles with its jaws wide, calling them; then low in
		-- its coil under the gun swung over its back.
		setPose(want, want.shape.pose)
		if t < BR.call then
			want.jaw = 0.85
			want.shake = math.clamp(t / 0.2, 0, 1)
			if t > 0.2 then
				want.tongue, want.wiggle = 1, 1
			end
		else
			want.jaw = 0.2
		end
	elseif state == "whip" then
		-- Up and ready, watching its tail lash.
		setPose(want, want.shape.pose)
		want.jaw = 0.45
		if t < W.windup then
			want.tongue, want.wiggle = 1, 0.8
		end
	elseif state == "storm" then
		-- Low in its coil under the arched tail, its face turned to follow
		-- the gun across the fan, jaws open, hissing.
		setPose(want, want.shape.pose)
		want.jaw = if t < ST.fire then 0.35 else 0.75
		if t < ST.fire then
			want.tongue, want.wiggle = 1, 0.6
		end
	elseif state == "strafe" then
		-- Head low, the raised gun rattling; then away round its target,
		-- head high and turned to watch them.
		setPose(want, want.shape.pose)
		if t < F.windup then
			want.jaw = 0.3
			want.shake = math.clamp(t / 0.2, 0, 1)
		else
			want.jaw, want.jawRate = 0.9, 20
		end
	elseif state == "noon" then
		-- Reared up tall, its head bowed and the hat brim down over its eyes
		-- while the bell tolls; at the lock the head comes up to stare down
		-- the line.
		setPose(want, want.shape.pose)
		want.jaw = if t < NN.lock then 0 elseif t < NN.fire then 0.25 else 0.6
	elseif state == "stunned" then
		-- Dazed: head low and lolling, tongue hanging.
		local pose = want.shape.pose
		setPose(want, {
			at = pose.at + Vector3.new(math.sin(now * 2.2) * 0.5, math.sin(now * 3.1) * 0.15, 0),
			dir = pose.dir + Vector3.new(math.sin(now * 2.2 + 0.8) * 0.4, 0, 0),
			neck = pose.neck,
		})
		want.jaw = 0.55
		want.tongue, want.wiggle = 0.7, 0.15
	elseif state == "strike" then
		-- Drawn back over its body, jaws parted and the raised gun rattling;
		-- darted out with its jaws wide, held, then snapped back into its S.
		-- Out, it keeps right on the pose the server bites from.
		setPose(want, SnakeBoss.strikePose(t))
		if t < K.draw then
			want.jaw = 0.35
			want.shake = math.clamp(t / 0.15, 0, 1)
		elseif SnakeBoss.striking(t) then
			want.jaw, want.jawRate = 1.3, 40
		else
			want.jaw, want.jawRate = 0, 14
		end
	elseif state == "dive" then
		-- Reared up tall, hissing, the gun rattling; then it leaps, its head
		-- leading the arc, slams its snout into the sand and holds it there
		-- a moment (the freeze) before it lifts its head back up.
		setPose(want, SnakeBoss.divePose(t))
		local landed = SnakeBoss.diveLandAt()
		if t < D.rear then
			want.jaw = 0.7
			want.shake = math.clamp((t - 0.3) / 0.3, 0, 1)
			if t > 0.2 then
				want.tongue, want.wiggle = 1, 1
			end
		elseif t < landed then
			want.jaw, want.jawRate = 1.2, 20
		elseif t < landed + D.freeze then
			want.jaw, want.jawRate = 0.9, 30
		else
			want.jaw = 0
		end
	elseif state == "cloudburst" then
		-- Reared in its coil, hissing up at the sky as the gun fires into it,
		-- then looking down on them as it pours.
		setPose(want, want.shape.pose)
		if t < CB.rain then
			want.jaw = 0.8
			want.tongue, want.wiggle = 0.8, 0.8
		else
			want.jaw = 0.4
		end
	elseif state == "quickdraw" then
		-- Low in its coil under the gun swung over its back, staring down
		-- each line in turn.
		setPose(want, want.shape.pose)
		want.jaw = 0.15
	elseif state == "down" then
		setPose(want, LIMP)
		want.jaw = 0.45
		want.tongue, want.wiggle = 0.6, 0
	end
	-- How fast the head eases there: the server eases its hitboxes' head the
	-- same way (SnakeBoss.headRate).
	want.rate = SnakeBoss.headRate(state, t, look.model:GetAttribute("GlobCount") :: number?)
	return want
end

local function approach(c: number, w: number, r: number, dt: number): number
	return c + (w - c) * (1 - math.exp(-r * dt))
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

-- The raised tail's curve (the neck: Body.layNeck): Shared SnakeBossBody
-- (the server's hitboxes lay the same ones).
local layCurve, curveAt = Body.layCurve, Body.curveAt

local function smoothstep(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-- A bone's side (basis's X) with its back up; nil when it runs straight up or down.
local function flatSide(y: Vector3): Vector3?
	local x = UP:Cross(y)
	return if x.Magnitude > 1e-4 then x.Unit else nil
end

-- How far a bone's roll may differ from the bone before's: a twist spreads
-- along the body instead of pinching at one joint (rolling straight to
-- back-up flipped a bone over by up to 180 degrees where the coil turned
-- under the neck, and by 60 in the raised tail).
local ROLL_STEP = math.rad(30)

-- Side `x` turned about bone line `y` (both unit, at right angles) toward
-- `toward`, by `most` radians at most.
local function rollToward(x: Vector3, y: Vector3, toward: Vector3, most: number): Vector3
	local angle = math.atan2(x:Cross(toward):Dot(y), x:Dot(toward))
	local turn = math.clamp(angle, -most, most)
	return (x * math.cos(turn) + y:Cross(x) * math.sin(turn)).Unit
end

-- `x` (the bone before's side) turned the least way onto bone line `y`.
local function carry(x: Vector3, y: Vector3): Vector3
	x -= y * x:Dot(y)
	return if x.Magnitude > 1e-6 then x.Unit else (flatSide(y) or Vector3.xAxis)
end

-- carry, then eased toward back-up where the bone lies flat and back-up is
-- the same way round (snakeboss.py seg_axes), ROLL_STEP a bone at most.
local function carrySide(x: Vector3, y: Vector3): Vector3
	x = carry(x, y)
	local flat = flatSide(y)
	if flat then
		local w = math.clamp((0.97 - math.abs(y.Y)) / 0.4, 0, 1) * smoothstep(flat:Dot(x) / 0.5)
		if w > 0 then
			x = rollToward(x, y, flat, w * ROLL_STEP)
		end
	end
	return x
end

-- Each body bone's line and side (Seg k runs from joint k-1 to joint k;
-- snakeboss.py seg_axes). Bones lying on the ground roll back-up, ROLL_STEP
-- a bone at most, so a twist left at the neck's root (the coil turning or
-- spinning under the neck) runs out over a few bones. Off the ground a
-- bone takes its neighbour's side (carrySide): down the neck from the
-- head, which is upright, and up the tail from where it leaves the ground.
-- Back-up alone would flip a bone over as it passes straight down: the
-- lower half of the neck's S would twist. The bone across the neck's root
-- counts as neck, so nothing rolls over as body slides between the coil
-- and the neck. `kRoot`: the neck's last joint; `kBase`: the last joint on
-- the ground.
local function bodyAxes(joints: { [number]: Vector3 }, kRoot: number, kBase: number, fallback: Vector3): ({ Vector3 }, { Vector3 })
	local ys: { Vector3 } = {}
	local xs: { Vector3 } = {}
	for k = 1, N do
		local d = joints[k] - joints[k - 1]
		ys[k] = if d.Magnitude > 1e-5 then d.Unit elseif k > 1 then ys[k - 1] else fallback:Cross(UP)
	end
	xs[1] = flatSide(ys[1]) or fallback
	local neckEnd = math.min(kRoot + 1, kBase)
	for k = 2, neckEnd do
		xs[k] = carrySide(xs[k - 1], ys[k])
	end
	for k = math.max(neckEnd + 1, 2), kBase do
		local carried = carry(xs[k - 1], ys[k])
		local flat = flatSide(ys[k])
		xs[k] = if flat then rollToward(carried, ys[k], flat, ROLL_STEP) else carried
	end
	for k = math.max(kBase + 1, 2), N do
		xs[k] = carrySide(xs[k - 1], ys[k])
	end
	return ys, xs
end

-- No joint bends more than MAX_BEND (snakeboss.py relax): passes over the
-- spine (position based, as cloth and rope solvers do) push a joint toward
-- the line of its two neighbours while it bends more than MAX_BEND (the
-- head's line counts as a bone ahead of joint 0, so the head runs on from
-- the neck), put each bone back to its length and keep every joint off the
-- ground. RELAX_FREE[k + 1] (0 pinned to 1 free) says how far joint k may
-- move, RELAX_FLOOR[k + 1] the lowest its middle may go. A pass only tidies
-- a few joints' worth of bend, so each frame starts from the last one's
-- answer (look.relaxOff: how far it moved each joint from where it was
-- laid) and keeps refining it.
local H_MOST = 2 / 3 * CHORD * math.sin(MAX_BEND / 2) -- (scale 1) a joint's distance from its triangle's middle when it bends MAX_BEND
local RELAX_FREE: { number } = table.create(N + 1, 0)
local RELAX_FLOOR: { number } = table.create(N + 1, 0)
local PTS: { Vector3 } = table.create(N + 2, Vector3.zero) -- [1]: a joint one bone ahead of the head on its line; [k + 2]: joint k
local RAW: { Vector3 } = table.create(N + 2, Vector3.zero)
local WEIGHT: { number } = table.create(N + 2, 0)
local LOW: { number } = table.create(N + 2, 0)
local MOVERS: { number } = table.create(N + 2, 0) -- the joints that may move (PTS indices)
local BENDS: { number } = table.create(N + 2, 0) -- the joints whose bend touches one (the bend's middle)
local BONES: { number } = table.create(N + 2, 0) -- the bones that touch one (the bone's far end)

local function relax(look: Look, joints: { [number]: Vector3 }, headDir: Vector3, passes: number)
	local c = CHORD * S
	local hMost = H_MOST * S
	local m = N + 2
	local off = look.relaxOff
	PTS[1] = joints[0] + headDir * c
	RAW[1] = PTS[1]
	WEIGHT[1] = 0
	LOW[1] = -math.huge
	local nm = 0
	for k = 0, N do
		local i = k + 2
		local w = RELAX_FREE[k + 1]
		local p = joints[k]
		RAW[i] = p
		WEIGHT[i] = w
		LOW[i] = RELAX_FLOOR[k + 1]
		if w > 0 then
			local o = off[k + 1]
			if o.Magnitude < 3 * c then
				p += o
			end
			nm += 1
			MOVERS[nm] = i
		end
		PTS[i] = p
	end
	if nm == 0 then
		for k = 1, N + 1 do
			off[k] = Vector3.zero
		end
		return
	end
	-- The bends and the bones that touch a joint that may move, and the
	-- sharpest of those bends: a kink left by a quick change of pose (the
	-- tail lifting or lying down, the coil unwinding for a lunge) gets more
	-- passes.
	local nb, nn = 0, 0
	local sharpest = 1 -- the least cosine of a bend
	for i = 2, m do
		if i < m and WEIGHT[i - 1] + WEIGHT[i] + WEIGHT[i + 1] > 0 then
			nb += 1
			BENDS[nb] = i
			local a, b = PTS[i] - PTS[i - 1], PTS[i + 1] - PTS[i]
			local la, lb = a.Magnitude, b.Magnitude
			if la > 1e-6 and lb > 1e-6 then
				sharpest = math.min(sharpest, a:Dot(b) / (la * lb))
			end
		end
		if WEIGHT[i - 1] + WEIGHT[i] > 0 then
			nn += 1
			BONES[nn] = i
		end
	end
	passes += math.round(RELAX_KINKED * smoothstep((math.acos(math.clamp(sharpest, -1, 1)) - KINK_FROM) / KINK_SPAN))
	for pass = 1, passes do
		local forward = pass % 2 == 1
		for n = 1, nb do
			local i = BENDS[if forward then n else nb + 1 - n]
			local wa, wb, wd = WEIGHT[i - 1], WEIGHT[i], WEIGHT[i + 1]
			local a, b, d = PTS[i - 1], PTS[i], PTS[i + 1]
			local bulge = b - (a + b + d) / 3
			local h = bulge.Magnitude
			if h > hMost then
				local corr = bulge * ((1 - hMost / h) / (wa + 2 * wb + wd))
				PTS[i - 1] = a + corr * (2 * wa)
				PTS[i + 1] = d + corr * (2 * wd)
				PTS[i] = b - corr * (4 * wb)
			end
		end
		for n = 1, nn do
			local i = BONES[if forward then n else nn + 1 - n]
			local wa, wb = WEIGHT[i - 1], WEIGHT[i]
			local v = PTS[i] - PTS[i - 1]
			local length = v.Magnitude
			if length > 1e-6 then
				local corr = v * ((length - c) / length / (wa + wb))
				PTS[i - 1] += corr * wa
				PTS[i] -= corr * wb
			end
		end
		for n = 1, nm do
			local i = MOVERS[n]
			local w = WEIGHT[i]
			local p = PTS[i]
			if w < 1 then
				p = RAW[i] + (p - RAW[i]) * w
			end
			if p.Y < LOW[i] then
				p = Vector3.new(p.X, LOW[i], p.Z)
			end
			PTS[i] = p
		end
	end
	for k = 0, N do
		local p = PTS[k + 2]
		off[k + 1] = p - joints[k]
		joints[k] = p
	end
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

-- The whip's fan: flat wedges, two to a slice (a slice
-- is split into two right triangles), the warning's red like the rest. A
-- cylinder can only be a whole disc.
local FAN_SLICES = 12

local function warnWedge(look: Look, fx: Instance, key: string): BasePart
	local part = look.warns[key]
	if part == nil then
		local p = Instance.new("WedgePart")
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

-- A wedge laid flat as the right triangle o, m, p (the right angle at m):
-- its tall back edge on m to o, its slope running down to p.
local function rightTriangle(part: BasePart, o: Vector3, m: Vector3, p: Vector3)
	local up, back = o - m, p - m
	local y, z = up.Unit, -back.Unit
	part.Size = Vector3.new(0.12, up.Magnitude, back.Magnitude)
	part.CFrame = CFrame.fromMatrix((o + p) / 2, y:Cross(z), y, z)
end

local function fan(look: Look, fx: Instance, centre: Vector3, from: number, arc: number, radius: number)
	for i = 1, FAN_SLICES do
		local p0 = centre + SnakeBoss.dirOf(from + arc * (i - 1) / FAN_SLICES) * radius
		local p1 = centre + SnakeBoss.dirOf(from + arc * i / FAN_SLICES) * radius
		local m = (p0 + p1) / 2
		rightTriangle(warnWedge(look, fx, "fan" .. (2 * i - 1)), centre, m, p0)
		rightTriangle(warnWedge(look, fx, "fan" .. (2 * i)), centre, m, p1)
	end
end

local function dropFan(look: Look)
	for i = 1, 2 * FAN_SLICES do
		dropWarn(look, "fan" .. i)
	end
end

-- A flat strip on the ground from `from` toward `to`, grown `share` of the way.
local function stripWarn(look: Look, fx: Instance, key: string, from: Vector3, to: Vector3, width: number, share: number, ground: number)
	local path = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	local length = path.Magnitude * share
	local dir = if path.Magnitude > 1e-3 then path.Unit else Vector3.new(0, 0, -1)
	local mid = Vector3.new(from.X, ground + 0.15, from.Z) + dir * (length / 2)
	local strip = warnPart(look, fx, key, false)
	strip.Size = Vector3.new(width, 0.12, math.max(length, 0.2))
	strip.CFrame = CFrame.lookAt(mid, mid + dir)
end

-- Where High Noon's line from `from` along `dir` (unit) stops: at the first
-- thing in the way (a rock, the ground), as the server's shot stops; else
-- NOON.length on.
local function noonStop(look: Look, fx: Instance, from: Vector3, dir: Vector3): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip: { Instance } = { look.model, fx }
	for _, name in { "Hitboxes", "PlayerHitboxes" } do
		local item = Workspace:FindFirstChild(name)
		if item then
			table.insert(skip, item)
		end
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(skip, player.Character)
		end
	end
	params.FilterDescendantsInstances = skip
	local result = Workspace:Raycast(from, dir * NN.length, params)
	return if result then result.Position else from + dir * NN.length
end

-- The charge's strip while it winds up, the whip's fan while the tail
-- draws back, the storm's fan until the first shot, the strike's short
-- strip while it draws its head back, the dive's circle until it lands on
-- it, High Noon's sight line until the shot (from where the server's shot
-- leaves: SnakeBoss.muzzle) and the shot's streak.
local function warnings(look: Look, fx: Instance, state: string, t: number, ground: number)
	local model = look.model
	-- (The charge has no strip: it turns after its target as it rushes.)
	local biteTo = model:GetAttribute("StrikeTo")
	if state == "strike" and t < K.draw and typeof(biteTo) == "Vector3" then
		stripWarn(look, fx, "bite", look.root.Position, biteTo, K.width, math.clamp(t / K.aimUntil, 0.1, 1), ground)
	else
		dropWarn(look, "bite")
	end
	local diveAt = model:GetAttribute("DiveAt")
	if state == "dive" and t < SnakeBoss.diveLandAt() and typeof(diveAt) == "Vector3" then
		local d = D.radius * 2 * math.clamp(t / D.aimUntil, 0.15, 1)
		local disc = warnPart(look, fx, "dive", true)
		disc.Size = Vector3.new(0.12, d, d)
		disc.CFrame = CFrame.new(diveAt.X, ground + 0.15, diveAt.Z) * CFrame.Angles(0, 0, math.pi / 2)
	else
		dropWarn(look, "dive")
	end
	local whipAt = model:GetAttribute("WhipAt")
	local sprayAt = model:GetAttribute("SprayAt")
	if state == "whip" and t < W.windup and typeof(whipAt) == "Vector3" then
		local from = (model:GetAttribute("WhipFrom") :: number?) or 0
		local spin = (model:GetAttribute("WhipSpin") :: number?) or 1
		fan(look, fx, Vector3.new(whipAt.X, ground + 0.14, whipAt.Z), from, spin * W.arc, W.reach * math.clamp(t / W.windup, 0.1, 1))
	elseif state == "storm" and t < ST.fire and typeof(sprayAt) == "Vector3" then
		-- Round the root, across the fan the gun will sweep (SnakeBoss.sprayAim),
		-- out a little past where its bullets come down.
		local here = SnakeBoss.base(look.root.CFrame).Position
		local arc = (model:GetAttribute("SprayArc") :: number?) or ST.arc
		local spin = (model:GetAttribute("SpraySpin") :: number?) or 1
		local off = Vector3.new(sprayAt.X - here.X, 0, sprayAt.Z - here.Z)
		local mid = if off.Magnitude > 1e-3 then SnakeBoss.bearing(off) else 0
		local reach = math.clamp(off.Magnitude, ST.near, ST.far) + 6
		fan(look, fx, Vector3.new(here.X, ground + 0.14, here.Z), mid - spin * arc / 2, spin * arc, reach * math.clamp(t / ST.raise, 0.1, 1))
	else
		dropFan(look)
	end
	-- Cloudburst's circles, from when they open until it has poured:
	-- fainter while they follow, stronger once they stop, flickering as it
	-- pours.
	local rainCount = if state == "cloudburst" then math.min((model:GetAttribute("RainCount") :: number?) or 0, SnakeBoss.MAX_RAIN) else 0
	local rainRadius = (model:GetAttribute("RainRadius") :: number?) or CB.radius
	for i = 1, SnakeBoss.MAX_RAIN do
		local at = model:GetAttribute("Rain" .. i)
		if i <= rainCount and t >= CB.mark and t < CB.rain + CB.pour and typeof(at) == "Vector3" then
			local d = rainRadius * 2 * math.clamp((t - CB.mark) / 0.3, 0.15, 1)
			local disc = warnPart(look, fx, "rain" .. i, true)
			disc.Transparency = if t < CB.lock then 0.55 elseif t < CB.rain then 0.3 else 0.2 + 0.25 * math.random()
			disc.Size = Vector3.new(0.12, d, d)
			disc.CFrame = CFrame.new(at.X, at.Y + 0.15 + i * 0.01, at.Z) * CFrame.Angles(0, 0, math.pi / 2)
		else
			dropWarn(look, "rain" .. i)
		end
	end
	-- Quickdraw's lines, from the muzzle as it would aim down each (where
	-- the server's shot leaves: SnakeBoss.muzzle) on to the sand: trembling
	-- while they follow, steady once they stop, white the moment before the
	-- shot.
	local drawCount = if state == "quickdraw" then math.min((model:GetAttribute("DrawCount") :: number?) or 0, SnakeBoss.MAX_DRAW) else 0
	for i = 1, SnakeBoss.MAX_DRAW do
		local at = model:GetAttribute("Draw" .. i)
		local fire = SnakeBoss.drawFire(i)
		local drawn = false
		if i <= drawCount and t >= QD.mark and t < fire and typeof(at) == "Vector3" then
			local from = SnakeBoss.muzzle(look.root.CFrame, at)
			local lock = SnakeBoss.drawLock(i)
			local shake = if t < lock then QD.tremble else 0
			local to = at + Vector3.new(math.random() - 0.5, (math.random() - 0.5) * 0.5, math.random() - 0.5) * (2 * shake)
			if (to - from).Magnitude > 1 then
				local dir = (to - from).Unit
				local reach = QD.length
				if dir.Y < -1e-3 then
					reach = math.min(reach, (from.Y - ground) / -dir.Y)
				end
				local stop = from + dir * reach
				local flash = t >= fire - 0.12
				local width = if flash then 0.6 elseif t >= lock then 0.3 else 0.18
				local line = warnPart(look, fx, "draw" .. i, false)
				line.Color = if flash then FLASH else WARN
				line.Transparency = if flash then 0 elseif t >= lock then 0.15 else 0.35
				line.Size = Vector3.new(width, width, math.max(reach, 0.2))
				line.CFrame = CFrame.lookAt((from + stop) / 2, stop)
				drawn = true
			end
		end
		if not drawn then
			dropWarn(look, "draw" .. i)
		end
	end
	local noonAt = model:GetAttribute("NoonAt")
	if state == "noon" and t < NN.fire and typeof(noonAt) == "Vector3" then
		-- Trembling at first, steadier as it closes on its target, still once
		-- it locks; white the moment before the shot.
		local from = SnakeBoss.muzzle(look.root.CFrame, noonAt)
		local shake = NN.tremble * math.clamp(1 - t / NN.lock, 0, 1)
		local to = noonAt + Vector3.new(math.random() - 0.5, (math.random() - 0.5) * 0.5, math.random() - 0.5) * (2 * shake)
		if (to - from).Magnitude > 1 then
			local stop = noonStop(look, fx, from, (to - from).Unit)
			local flash = t >= NN.flash
			local width = if flash then 0.7 else 0.2 + 0.12 * math.clamp(t / NN.lock, 0, 1)
			local line = warnPart(look, fx, "noon", false)
			line.Color = if flash then FLASH else WARN
			line.Transparency = if flash then 0 else 0.2
			line.Size = Vector3.new(width, width, math.max((stop - from).Magnitude, 0.2))
			line.CFrame = CFrame.lookAt((from + stop) / 2, stop)
		end
	else
		dropWarn(look, "noon")
	end
	local shotEnd = model:GetAttribute("NoonEnd")
	local since = t - NN.fire
	if state == "noon" and since >= 0 and since < SHOT_FADE and typeof(shotEnd) == "Vector3" and typeof(noonAt) == "Vector3" and model:GetAttribute("NoonShot") == look.stateAt then
		local from = SnakeBoss.muzzle(look.root.CFrame, noonAt)
		local span = shotEnd - from
		local width = 0.3 + 1.5 * (1 - since / SHOT_FADE)
		local streak = warnPart(look, fx, "noonShot", false)
		streak.Color = SHOT
		streak.Transparency = 0.6 * since / SHOT_FADE
		streak.Size = Vector3.new(width, width, math.max(span.Magnitude, 0.2))
		streak.CFrame = CFrame.lookAt(from + span / 2, shotEnd)
	else
		dropWarn(look, "noonShot")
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

-- When the gun fires, seconds into `state`: from, to (nil: it doesn't).
local function fireWindow(model: Model, state: string): (number?, number?)
	if state == "gatling" then
		return G.spin, G.spin + ((model:GetAttribute("Burst") :: number?) or G.burst)
	elseif state == "storm" then
		return ST.fire, ST.fire + ((model:GetAttribute("Spray") :: number?) or ST.spray)
	elseif state == "strafe" then
		return F.windup + F.fire, F.windup + F.run
	elseif state == "brood" then
		return BR.fire, BR.most
	elseif state == "cloudburst" then
		return CB.fire, CB.fire + CB.up
	elseif state == "quickdraw" then
		return QD.raise, SnakeBoss.drawFire(math.max((model:GetAttribute("DrawCount") :: number?) or 1, 1))
	end
	return nil, nil
end

local function firingAt(model: Model, state: string, t: number): boolean
	if state == "strafe" then
		return SnakeBoss.strafeFiring(t, model:GetAttribute("Enraged") == true)
	elseif state == "brood" then
		return SnakeBoss.broodFiring(t, model:GetAttribute("Enraged") == true)
	elseif state == "quickdraw" then
		return false -- one heavy shot down each line, each its own bang (sounds)
	elseif SnakeBoss.sidearm(state, model:GetAttribute("Alert") == true) then
		-- The sidearm's bursts (SideAt).
		return SnakeBoss.sideFiring(model:GetAttribute("SideAt") :: number?, Workspace:GetServerTimeNow(), model:GetAttribute("Enraged") == true)
	end
	local from, to = fireWindow(model, state)
	return from ~= nil and to ~= nil and t >= from and t < to
end

local function sounds(look: Look, state: string, t: number)
	local root = look.root
	local firing = firingAt(look.model, state, t)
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
	elseif state == "charge" and t >= C.windup and cue(look, "rush") then
		oneShot(root, SOUNDS.whoosh, 1, 0.45)
		hiss(look, 1, 0.8)
	elseif state == "whip" then
		if cue(look, "whipHiss") then
			hiss(look, 0.9, 1.05)
		end
		if t >= W.windup and cue(look, "lash") then
			oneShot(root, SOUNDS.whoosh, 1.1, 1.25)
		end
	elseif state == "storm" then
		if cue(look, "stormSpin") then
			oneShot(root, SOUNDS.spinUp, 0.9, 0.5)
		end
	elseif state == "strafe" then
		if cue(look, "strafeHiss") then
			hiss(look, 0.9, 0.9)
		end
		if t >= F.windup and cue(look, "dash") then
			oneShot(root, SOUNDS.spinUp, 0.8, 0.7)
		end
	elseif state == "noon" then
		for i, at in NN.tolls do
			if t >= at and t < at + 0.6 and cue(look, "toll" .. i) then
				oneShot(root, SOUNDS.bell, 1.4, 0.92)
			end
		end
		if t >= NN.fire and t < NN.fire + 0.5 and cue(look, "bigShot") then
			oneShot(root, SOUNDS.bigShot, 1.6, 0.85)
		end
	elseif state == "coil" and cue(look, "coil") then
		hiss(look, 0.9, 1)
	elseif state == "brood" then
		if cue(look, "call") then
			local voice = look.voice
			if voice then
				voice.SoundId = "rbxassetid://" .. SOUNDS.taunt
				voice.Volume = 1.3
				voice.PlaybackSpeed = 0.62
				voice.TimePosition = 0
				voice:Play()
			end
		end
		if t >= BR.call and cue(look, "broodSpin") then
			oneShot(root, SOUNDS.spinUp, 0.9, 0.55)
		end
	elseif state == "stunned" and cue(look, "stunned") then
		hiss(look, 1, 0.55)
	elseif state == "strike" then
		if cue(look, "strikeHiss") then
			hiss(look, 0.8, 1.15)
		end
		if t >= K.draw and cue(look, "dart") then
			oneShot(root, SOUNDS.whoosh, 1, 1.5)
		end
	elseif state == "dive" then
		if cue(look, "diveHiss") then
			local voice = look.voice
			if voice then
				voice.SoundId = "rbxassetid://" .. SOUNDS.taunt
				voice.Volume = 1.1
				voice.PlaybackSpeed = 0.7
				voice.TimePosition = 0
				voice:Play()
			end
		end
		if t >= D.rear and cue(look, "leap") then
			oneShot(root, SOUNDS.whoosh, 1.2, 0.5)
		end
	elseif state == "cloudburst" then
		if cue(look, "cloudSpin") then
			oneShot(root, SOUNDS.spinUp, 0.9, 0.6)
			hiss(look, 0.9, 0.85)
		end
	elseif state == "quickdraw" then
		if cue(look, "drawHiss") then
			hiss(look, 0.8, 0.8)
		end
		for i = 1, math.min((look.model:GetAttribute("DrawCount") :: number?) or 0, SnakeBoss.MAX_DRAW) do
			local fire = SnakeBoss.drawFire(i)
			if t >= fire and t < fire + 0.3 and cue(look, "draw" .. i) then
				oneShot(root, SOUNDS.bigShot, 1.2, 1.05)
			end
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
	if state ~= "taunt" and state ~= "dive" and state ~= "brood" and look.voice and look.voice.SoundId == "rbxassetid://" .. SOUNDS.taunt and look.voice.Playing then
		look.voice:Stop()
	end
end

-- Heavy landings: the dive's head on its circle, the whip's crack (at
-- `gun`, its back), High Noon's rocks rising and its shot striking, each a
-- ring of sand, dust and the camera shaken for whoever is near (the Giant
-- Scorpion's, RockArt.impact), and a deep thud. Once, and not long after
-- (a device that only just started drawing the boss skips it).
local function impacts(look: Look, state: string, t: number, ground: number, gun: Vector3)
	if state == "dive" then
		local landed = SnakeBoss.diveLandAt()
		local at = look.model:GetAttribute("DiveAt")
		if t >= landed and t < landed + 0.4 and typeof(at) == "Vector3" and cue(look, "land") then
			local point = Vector3.new(at.X, ground, at.Z)
			RockArt.impact(point, D.radius, 9, 0.6, 50)
			oneShotAt(point, SOUNDS.slam, 1.3, 0.75)
		end
	elseif state == "brood" then
		if t >= BR.emerge and t < BR.emerge + 0.5 and cue(look, "emerge") then
			local count = (look.model:GetAttribute("BroodCount") :: number?) or 0
			for i = 1, math.min(count, SnakeBoss.MAX_BROOD) do
				local at = look.model:GetAttribute("Brood" .. i)
				if typeof(at) == "Vector3" then
					RockArt.impact(at, 3, 5, 0.2, 40)
					oneShotAt(at, SOUNDS.slam, 0.7, 1.1)
				end
			end
		end
	elseif state == "cloudburst" then
		if t >= CB.rain and t < CB.rain + 0.4 and cue(look, "pour") then
			local count = math.min((look.model:GetAttribute("RainCount") :: number?) or 0, SnakeBoss.MAX_RAIN)
			local radius = (look.model:GetAttribute("RainRadius") :: number?) or CB.radius
			for i = 1, count do
				local at = look.model:GetAttribute("Rain" .. i)
				if typeof(at) == "Vector3" then
					RockArt.impact(at, radius * 0.8, 6, 0.2, 40)
					oneShotAt(at, SOUNDS.slam, 0.5, 1.4)
				end
			end
		end
	elseif state == "whip" then
		local crack = W.windup + W.swing
		if t >= crack and t < crack + 0.4 and cue(look, "crack") then
			local point = Vector3.new(gun.X, ground, gun.Z)
			RockArt.impact(point, 3, 4, 0.15, 30)
			oneShotAt(point, SOUNDS.slam, 0.6, 1.6)
		end
	elseif state == "noon" then
		local arena = look.model.Parent
		if t >= 0.15 and t < 1 and arena and cue(look, "rocks") then
			-- Its cover rising out of the sand (the server's rocks, beside it).
			for _, rock in arena:GetChildren() do
				if rock.Name == "Rock" and rock:IsA("Model") then
					local at = rock:GetPivot().Position
					local point = Vector3.new(at.X, ground, at.Z)
					RockArt.impact(point, 4.5, 6, 0.2, 40)
					oneShotAt(point, SOUNDS.slam, 0.8, 0.55)
				end
			end
		end
		local hit = look.model:GetAttribute("NoonEnd")
		if t >= NN.fire and t < NN.fire + 0.5 and typeof(hit) == "Vector3" and look.model:GetAttribute("NoonShot") == look.stateAt and cue(look, "noonHit") then
			RockArt.impact(hit, 5, 8, 0.5, 70)
			oneShotAt(hit, SOUNDS.slam, 1.2, 0.8)
		end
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

-- The muzzle of the gun as drawn last frame and the part it rides (nil
-- while the tail is down): EffectsHud starts the boss's tracers and muzzle
-- flashes there (EffectsHud.muzzleFrom).
function Look.muzzle(look: Look): (Vector3?, BasePart?)
	if not look.shown then
		return nil, nil
	end
	local piece = look.gun[1]
	return look.muzzleAt, if piece then piece.part else nil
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
		freshPose(look)
		layTrail(look)
	end

	-- Put somewhere new (it came back): the body laid afresh behind it,
	-- heading and all, as the server does.
	local rootBase = SnakeBoss.base(look.root.CFrame)
	local last = look.lastRoot or rootBase.Position
	if Vector3.new(rootBase.Position.X - last.X, 0, rootBase.Position.Z - last.Z).Magnitude > 60 * S then
		layTrail(look)
		last = look.lastRoot
	end
	-- The heading eases toward the root's (a Humanoid snaps round), as the
	-- server's trail and hitboxes do (SnakeBoss.easeYaw).
	look.yaw = SnakeBoss.easeYaw(look.yaw, rootBase.LookVector, dt)
	local base = CFrame.new(rootBase.Position) * CFrame.Angles(0, look.yaw, 0)
	local here = base.Position
	-- The ground: under the root, or in the dive's leap the arena's floor
	-- (the warnings stay on it, and the neck may come down to it).
	local airborne = SnakeBoss.airborne(state, t)
	local ground = here.Y
	local arena = model:GetAttribute("Arena")
	if airborne and typeof(arena) == "Vector3" then
		ground = math.min(ground, arena.Y)
	end
	local ahead = flatUnit(base.LookVector, Vector3.new(0, 0, -1))
	local moved = Vector3.new(here.X - last.X, 0, here.Z - last.Z)
	look.lastRoot = here
	-- The trail, laid as the server lays it (the dive's arc through the air
	-- too, which falls once it lands); the S moves on with the distance
	-- slithered (backing up doesn't count: the body slides back).
	local trail = look.trail
	local held = look.held
	Body.travel(held, moved, SnakeBoss.followTrail(trail, here, moved, ahead, if airborne then nil else dt), dt)

	-- Where it aims (the gun, and the head watching its target): AimAt
	-- eased (High Noon's NoonAt), or in the storm exactly along its fan
	-- (SnakeBoss.sprayAim, as the server shoots along it).
	local sprayAt = model:GetAttribute("SprayAt")
	if state == "storm" and typeof(sprayAt) == "Vector3" then
		look.aim = SnakeBoss.sprayAim(here, sprayAt, t, (model:GetAttribute("SprayArc") :: number?) or ST.arc, (model:GetAttribute("SpraySpin") :: number?) or 1)
	else
		local aimAttr = model:GetAttribute(if state == "noon" then "NoonAt" else "AimAt")
		if typeof(aimAttr) == "Vector3" then
			look.aim = if look.aim then (look.aim :: Vector3):Lerp(aimAttr, 1 - math.exp(-14 * dt)) else aimAttr
		end
	end
	-- Where the sidearm aims: GunAim, eased.
	local gunAttr = model:GetAttribute("GunAim")
	if typeof(gunAttr) == "Vector3" then
		look.gunAim = if look.gunAim then (look.gunAim :: Vector3):Lerp(gunAttr, 1 - math.exp(-14 * dt)) else gunAttr
	end

	local want = wanted(look, state, t, now, model:GetAttribute("Alert") == true, SnakeBoss.watchTurn(here, look.yaw, look.aim))

	-- The head's pose.
	look.headAt = look.headAt:Lerp(want.at, 1 - math.exp(-want.rate * dt))
	look.headDir = look.headDir:Lerp(want.dir.Unit, 1 - math.exp(-want.rate * dt))
	look.jawOpen = approach(look.jawOpen, want.jaw, want.jawRate, dt)

	-- Where along its wave the S is: the server's (Weave), each time it
	-- changes, the gap closed over a few frames (drawn for the first time,
	-- at once). Closing on it every frame pulled the S back toward where it
	-- was when the server sent it.
	local weave = model:GetAttribute("Weave")
	if typeof(weave) == "number" and weave ~= look.weaveSeen then
		local gap = wrapAngle(weave - held.phase)
		if look.weaveSeen == nil then
			held.phase += gap
			look.phaseFix = 0
		else
			look.phaseFix = gap
		end
		look.weaveSeen = weave
	end
	local fix = look.phaseFix * (1 - math.exp(-PHASE_FIX * dt))
	held.phase += fix
	look.phaseFix -= fix

	-- How it holds itself (Shared SnakeBossBody.ease, as the server eases it
	-- for its hitboxes): the body winds into the coil round the root for the
	-- moves that want it (SnakeBoss.coiled); when one that doesn't begins,
	-- the coil is laid into the trail where it lies (Body.bake) and it
	-- slithers out of it after its head. The S deepens as it slows, body
	-- slides between the coil and the neck, and the end of the tail rises
	-- from wherever the body lies to hold the gun, or lies down. The coil
	-- turns under it after its heading.
	if want.shape.coil < 0.5 and held.coil > 0.001 then
		Body.bake(held, trail, here, ahead)
	end
	Body.ease(held, want.shape, look.yaw, dt)
	local whip: Body.Whip? = nil
	local whipAt = model:GetAttribute("WhipAt")
	if state == "whip" and typeof(whipAt) == "Vector3" then
		whip = {
			at = whipAt,
			from = (model:GetAttribute("WhipFrom") :: number?) or 0,
			spin = (model:GetAttribute("WhipSpin") :: number?) or 1,
		}
	end
	local tail = held.tail
	local neck, tailLen = held.neck, held.tailLen
	local total = N * CHORD

	-- The spine: joints 0 (the back of the head) to N (the tail tip). The
	-- body lies along its path (the trail, curled into the coil), each joint
	-- its own distance back along it, lifted so its belly is on the ground;
	-- the first `neck` studs stand up in the neck instead (snakeboss.py
	-- lay_spine).
	local path = Body.ground(trail, here, ahead, held)
	local function bodyAt(d: number): Vector3 -- d: studs (scale 1) behind the root
		return Body.at(path, d)
	end
	local function lift(p: Vector3, k: number): Vector3
		return p + UP * (RADIUS[math.clamp(k, 1, N)] * BELLY * S)
	end
	local joints: { [number]: Vector3 } = {}
	local kRoot = math.floor(neck / CHORD) -- the neck's last joint
	for k = kRoot + 1, N do
		joints[k] = lift(bodyAt(k * CHORD - neck), k)
	end

	-- The neck: `neck` long from where the body leaves the ground up to the
	-- back of the head, arriving along the head's line so the head runs on
	-- from it, bent no more than the body may bend, bowing out to its right
	-- when it has length to spare (Body.layNeck: the server's boxes stand
	-- it the same way, so relax has little left to do there). Where layNeck
	-- switches from one way of standing to another (the coil turning under
	-- it), no joint leaps: in the frame of the body's heading
	-- each moves no further a frame than the head does plus NECK_GLIDE
	-- studs a second, so it glides across in a tenth of a second or so.
	local headBase = base:PointToWorldSpace(look.headAt * S)
	local headDir = base:VectorToWorldSpace(look.headDir).Unit
	local p0 = lift(bodyAt(0), math.round(neck / CHORD))
	local neckJoints = Body.layNeck(p0, Body.neckAlong(path, ahead), headBase, headDir, neck, ahead:Cross(UP))
	local neckWas = look.neckWas
	local headLocal = base:PointToObjectSpace(headBase)
	local headStep = if look.neckHeadWas then (headLocal - look.neckHeadWas).Magnitude else 0
	local most = 1.5 * headStep + NECK_GLIDE * dt
	local neckNow: { Vector3 } = table.create(kRoot + 1)
	for k = 0, kRoot do
		local q = base:PointToObjectSpace(neckJoints[k + 1])
		local w = if neckWas then neckWas[k + 1] else nil
		if w and (q - w).Magnitude > most then
			q = w + (q - w).Unit * most
		end
		neckNow[k + 1] = q
		joints[k] = base:PointToWorldSpace(q)
	end
	look.neckWas, look.neckHeadWas = neckNow, headLocal

	-- The tail: its last `tailLen` studs rise from where they leave the
	-- ground as one curve to the gun's back, the last bone along the gun.
	local kBase = N -- the last joint on the ground
	if held.tailLift > 0.001 then
		-- Where it holds the gun (Shared SnakeBossBody.holdGun, eased as the
		-- server eases it for its hitbox): over its back aimed in the
		-- gatling and High Noon's draw, arched over the body in the storm
		-- (exactly where the server's bullets start from), lashing round in
		-- the whip, raised and aimed in the Sidewinder and at whoever hangs
		-- back in the moves that leave the tail free (the sidearm: GunAim),
		-- upright at the end of the body like a raised rattle otherwise; it
		-- rattles before a charge and shakes as it fires.
		local nudge: Vector3? = nil
		if firingAt(model, state, t) then
			nudge = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * (0.07 * S)
		elseif tail ~= "whip" and want.shake > 0 then
			nudge = base.RightVector * (math.sin(now * 55) * RATTLE * S * want.shake)
		end
		local gunAim = if SnakeBoss.sidearm(state, model:GetAttribute("Alert") == true) then look.gunAim or look.aim else look.aim
		local baseAt, onward = Body.holdGun(held, path, ahead, here, look.root.CFrame, look.yaw, whip, t, gunAim, dt, SnakeBoss.holdCatchFrom(state), nudge)
		local hold, holdDir, tailOut = Body.placeHold(held, baseAt, onward)
		local length = math.max(tailLen - CHORD, 0.5)
		local tailCurve = layCurve(baseAt, tailOut, hold - holdDir * (CHORD * S), holdDir, length * S, held.tailBend)
		local from = total - tailLen
		for k = math.floor(from / CHORD) + 1, N do
			local target = if k == N then hold else curveAt(tailCurve, (k * CHORD - from) / length)
			joints[k] = joints[k]:Lerp(target, look.held.tailLift)
		end
		kBase = math.floor(from / CHORD)
	end

	-- No sharp bends (relax): the neck and a little of the ground either
	-- side of where it leaves it may move, and so may the raised tail and
	-- the ground just before it; the rest lies where it was laid. The gun's
	-- two joints are held where they were laid once the tail is up (bullets
	-- leave from its back, and it is up before the first shot); while it
	-- lifts or lies down they move with the rest, or the gun folds back on
	-- the tail. The more the coil is turned away under the head (it lags as
	-- the body turns in place), the more passes.
	for k = 0, N do
		local s = k * CHORD
		RELAX_FREE[k + 1] = if k == 0 then 0 elseif s <= neck then 1 else 1 - smoothstep((s - neck) / LIFT_RAMP)
	end
	if look.held.tailLift > 0.001 then
		local from = total - tailLen
		local lifted, gunFree = Body.gunFree(look.held.tailLift) -- the server's tail box grows while the gun is free
		for k = kRoot + 1, N do
			local s = k * CHORD
			local w = if k >= N - 1 then gunFree elseif s > from then 1 else 1 - smoothstep((from - s) / LIFT_RAMP)
			RELAX_FREE[k + 1] = math.max(RELAX_FREE[k + 1], w * lifted)
		end
	end
	for k = 0, N do
		RELAX_FLOOR[k + 1] = if k > kRoot and k <= kBase then joints[k].Y else ground + RADIUS[math.clamp(k, 1, N)] * BELLY * S
	end
	local twist = math.abs(wrapAngle(look.held.coilYaw - look.yaw)) * look.held.coil
	relax(look, joints, headDir, RELAX_PASSES + math.round(RELAX_TWISTED * smoothstep(twist / (math.pi / 3))))

	-- Each bone's line and roll, and the frames the rigid pieces ride: the
	-- head looks along headDir (rest: -Z), kept upright; the gun runs along
	-- the last tail bone (rest: +Z) with that bone's roll.
	local ys, xs = bodyAxes(joints, kRoot, kBase, UP:Cross(-ahead))
	local headFrame = frameAlong(joints[0], -headDir, UP, -ahead)
	local gunFrame = CFrame.fromMatrix(joints[N], xs[N], ys[N]:Cross(xs[N]), ys[N])
	-- The muzzle, MUZZLE_OUT on from the gun's back along the gun (the
	-- server's shots leave MUZZLE_OUT on from its own gun's back): where
	-- EffectsHud starts this boss's tracers and flashes (Look.muzzle).
	local gunLine = joints[N] - joints[N - 1]
	look.muzzleAt = if held.tailLift > 0.5 and gunLine.Magnitude > 1e-3 then joints[N] + gunLine.Unit * SnakeBoss.MUZZLE_OUT else nil
	-- The lower jaw turns about the hinge: the model's Jaw bone (the skin of
	-- the throat stretches after it), or the stand-in's jaw blocks.
	local j0 = look.j0
	local hinge = (MESH.hinge - j0) * S
	local jawFrame = headFrame * CFrame.new(hinge) * CFrame.Angles(-look.jawOpen, 0, 0) * CFrame.new(-hinge)

	local parts: { BasePart } = {}
	local frames: { CFrame } = {}
	local function put(p: BasePart, cf: CFrame)
		table.insert(parts, p)
		table.insert(frames, cf)
	end

	if look.meshes then
		-- Bones: the root follows the base frame; each body bone spans its
		-- joints, turned from its rest (lying along the body, back up) onto
		-- its line and side from bodyAxes; the head, the jaw and the last
		-- tail bone take the pieces' frames.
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
			local world: CFrame
			if name == "Head" then
				world = CFrame.new(joints[0]) * headFrame.Rotation * rest
			elseif name == "Jaw" then
				world = jawFrame * CFrame.new((look.jawAt - j0) * S) * rest
			elseif name == "Seg" .. N then
				world = CFrame.new(joints[N - 1]) * gunFrame.Rotation * rest
			else
				local k = tonumber(name:sub(4)) :: number
				local restWorld = rootRot * rest
				local x, y = xs[k], ys[k]
				local posed = CFrame.fromMatrix(Vector3.zero, x, y, x:Cross(y))
				world = CFrame.new(joints[k - 1]) * posed * basis(restWorld.UpVector, UP, ahead):Inverse() * restWorld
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

	-- Head pieces, the stand-in's jaw on its hinge, the fangs folding as it shuts.
	local function onHead(frame: CFrame, rest: CFrame): CFrame
		return frame * CFrame.new((rest.Position - j0) * S) * rest.Rotation
	end
	for _, piece in look.head do
		put(piece.part, onHead(headFrame, piece.rest))
	end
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
	local fireFrom, fireTo = fireWindow(model, state)
	if fireFrom and fireTo then
		-- Up to speed by the first shot, flat out while it fires, then down.
		if t < fireFrom then
			look.barrelSpeed = BARREL_SPIN * math.clamp(t / fireFrom, 0, 1)
		elseif t < fireTo then
			look.barrelSpeed = BARREL_SPIN
		else
			look.barrelSpeed = BARREL_SPIN * math.clamp(1 - (t - fireTo) / G.cool, 0, 1)
		end
	elseif firingAt(model, state, t) then
		look.barrelSpeed = approach(look.barrelSpeed, BARREL_SPIN, 12, dt) -- the sidearm's bursts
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
		-- From the floor of the mouth, riding the jaw (user, 2026-12-02: it
		-- should come "from the bottom of the mouth"); it slides out of its
		-- sheath there. The chain's turns are the preview's (snakeboss.py
		-- tongue()).
		local f0 = jawFrame
			* CFrame.new((MESH.tongueRoot - j0) * S)
			* CFrame.Angles(0.1 + flick, 0.25 * w, 0)
			* CFrame.new(0, 0, (1 - look.tongueOut) * total * S)
		local f1 = f0 * CFrame.new(0, 0, -lengths.Tongue1 * S) * CFrame.Angles(0, -0.5 * w, 0) * CFrame.Angles(-0.12 - flick, 0, 0)
		local f2 = f1 * CFrame.new(0, 0, -lengths.Tongue2 * S) * CFrame.Angles(0, 0.4 * w, 0)
		local chain = {
			f0,
			f1,
			f2 * CFrame.Angles(0, 0.5, 0) * CFrame.Angles(0.1, 0, 0),
			f2 * CFrame.Angles(0, -0.5, 0) * CFrame.Angles(-0.05, 0, 0),
		}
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
	impacts(look, state, t, ground, joints[N])
end

return Look
