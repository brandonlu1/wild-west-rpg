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
	arrives.

	The spine is laid like the preview's (tools/monsters/snakeboss.py
	lay_spine; the trail, weave, fold-free straightening and coil are
	SnakeRenderer.Look's), at SnakeBoss.SCALE:
	  Neck     a curve of a set length (per pose) from where the body leaves
	           the ground up to the back of the head: it sets off along the
	           body's own line tipped up NECK_RISE and arrives along the
	           head's line, so it lifts off in a curve and the head runs on
	           from it with no corner: a tall S when it rears out of the
	           coil, short and low when it slithers (user, 2026-12-02: the
	           head should flow from the neck "like a real snake"). Behind it
	           the body lies along the trail or the coil, which starts on its
	           inner ring round the root (COIL_R0) and turns under it after
	           its heading
	  Tail     the end of the tail rises out of the coil as one curve,
	           setting off on along the coil tipped up a little, to hold the
	           gun: straight up like the rattlesnakes' raised rattle
	           at rest (rattling before a charge, higher in the taunt), swung
	           over its back and aimed at `AimAt` in the gatling (its back
	           exactly at SnakeBoss.gunBase, where the server's bullets start
	           from), and laid out low in the sweep, drawn back to one end
	           of SWEEP.arc (centred on the target) and swung half way round
	           across it to where it rests, the coil turning with it
	           (SnakeBoss.sweepTurn, the turn the server hits along)
	  Bends    no joint bends more than MAX_BEND (relax): the foot of the
	           neck, where the tail lifts off and where it meets the gun are
	           rounded off (user, 2026-12-02: "round out whereever the snake
	           body curves in sharp angles ... a real snake would DIE if they
	           did that")
	  Roll     bones on the ground keep their backs up; off the ground each
	           takes its neighbour's roll (snakeboss.py seg_axes), so the
	           neck's S never flips over
	  Gun      the barrels spin up, fire and spin down; tracers and muzzle
	           flashes are EffectsHud's (the server's "shot" results)
	  Tongue   long and forked, from the floor of the mouth, riding the jaw:
	           flicks out now and then, and in the taunt hangs out wiggling
	           while it hisses (user, 2026-12-02: "have a forked tongue that
	           it sticks out and hisses and wiggles")
	  Venom    the volley's globs, splashes and puddles (Venom.luau)
	  Warnings flat red, snapping off when the move lands: the charge's strip,
	           the sweep's half circle (a fan of wedges; a disc under each
	           glob is Venom's)
	  Sounds   hisses, the gun spinning up and firing, spits, splats, the
	           tail's whoosh (free Creator Store sounds; ProSoundEffects ones
	           where there was a good one)
	Enraged, its eyes burn red.

	Every rigid piece is placed from its spot in the model's rest pose (scale
	1) relative to the joint it rides: the head frame looks along the head,
	kept upright; the gun frame runs along the last tail bone with that
	bone's roll. The head and last tail bones of the skinned body use the
	same frames, so skin and pieces agree.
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
local BELLY = 0.8 -- the spine sits this many radii above the ground
local COIL_R0 = 2.0 -- the coil starts on this inner ring round the root (scale 1), where the neck leaves the ground (snakeboss.py COIL_R0)
local COIL_SPEED = 1.5 -- studs/s (scale 1): slower than this, it coils
local COIL_TURN = math.rad(148) -- the coil's spiral turned about the vertical (snakeboss.py COIL_TURN): the neck leaves the inner ring heading back and right and rises in one curve over to the head; the firing tail leaves the coil behind the root, the resting one behind it on the right
local COIL_FOLLOW = 3 -- radians/s: the coil turns under it after its heading this fast at most

-- The neck (studs of body between the root and the back of the head, scale 1).
local NECK_LOW = 3 -- slithering, lunging, limp
local NECK_REARED = 8 -- reared out of the coil in a tall S (snakeboss.py NECK_REARED)
local NECK_REARED_SLITHER = 6 -- reared while slithering: the neck rises from right under the head, not from the coil's inner ring (with 8, the spare length kinked behind the head)
local NECK_RATE = 4 -- how fast body slides out of the coil into the neck and back (Want.neckRate)
local NECK_RISE = 0.36 -- the neck leaves the ground along the body's line tipped up this much a stud (20 degrees; snakeboss.py NECK_RISE)

-- No sharp bends (relax; snakeboss.py relax).
local MAX_BEND = math.rad(30) -- most a joint bends between its two bones
local RELAX_PASSES = 8 -- passes a frame (each frame starts from the last one's answer)
local RELAX_TWISTED = 24 -- more while the coil is turned away under the head (the sweep turns it half way round)
local RELAX_KINKED = 48 -- more while a quick change of pose leaves a joint bent sharply: none at KINK_FROM, all KINK_SPAN past it
local KINK_FROM = math.rad(45)
local KINK_SPAN = math.rad(60)
local LIFT_RAMP = 3 -- studs of body (scale 1) on the ground either side of where it leaves it that may lift into the curve

local RATTLE = 0.12 -- studs (scale 1) the raised gun shakes before a charge
local SWEEP_TAIL = 6.5 -- studs of tail (scale 1) laid out low in the sweep
local SWEEP_TIP = 16.5 -- studs from the root to the gun's back as the tail sweeps round (past the 64-segment coil, about 13.4 out)
local SWEEP_TRAIL = 0.72 -- radians: where the tail leaves the coil, before the tip in the coil's unwinding direction (the tail reaches the tip unstretched and clear of the coil)
local SWEEP_DRAW = 4.5 -- radians/s at most the coil turns as the wind-up draws the tail to the arc's start (the swing peaks near 6)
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

-- Head poses (base frame, scale 1): where the back of the head is, which way
-- it looks, and how much body stands in the neck. The reared ones were laid
-- with snakeboss.py's own spine code and checked for kinks and for the body
-- passing through itself: on the 64-segment coil, relaxed, none bends more
-- than about 33 degrees at a joint. The spit and charge poses stand 8 studs
-- in the neck: with less it could not round the foot of the neck.
type Pose = { at: Vector3, dir: Vector3, neck: number }
local CALM: Pose = { at = Vector3.new(0, 1.25, -2.7), dir = Vector3.new(0, -0.12, -1), neck = NECK_LOW }
local REST_UP: Pose = { at = Vector3.new(0, 5.0, -2.6), dir = Vector3.new(0, -0.28, -1), neck = NECK_REARED } -- the preview's rest pose
local FIGHT: Pose = { at = Vector3.new(0, 4.8, -3.0), dir = Vector3.new(0, -0.3, -1), neck = NECK_REARED }
local TAUNT: Pose = { at = Vector3.new(0, 6.0, -2.0), dir = Vector3.new(0, 0.12, -1), neck = NECK_REARED }
local GUN: Pose = { at = Vector3.new(0, 4.6, -3.0), dir = Vector3.new(0, -0.32, -1), neck = NECK_REARED } -- the preview's firing pose
local SPIT_DRAW: Pose = { at = Vector3.new(0, 6.0, -0.8), dir = Vector3.new(0, 0.35, -1), neck = NECK_REARED }
local SPIT_SNAP: Pose = { at = Vector3.new(0, 4.8, -3.4), dir = Vector3.new(0, -0.3, -1), neck = NECK_REARED }
local CHARGE_LOW: Pose = { at = Vector3.new(0, 3.8, -3.4), dir = Vector3.new(0, -0.5, -1), neck = NECK_REARED } -- head down over its coil
local RUSH: Pose = { at = Vector3.new(0, 1.5, -2.9), dir = Vector3.new(0, -0.05, -1), neck = NECK_LOW }
local SWEEP: Pose = { at = Vector3.new(0, 4.8, -2.4), dir = Vector3.new(0, -0.22, -1), neck = 7 }
local LIMP: Pose = { at = Vector3.new(0, 0.6, -2.8), dir = Vector3.new(0, -0.25, -1), neck = NECK_LOW }

-- How the tail holds the gun (scale 1; snakeboss.py lay_spine's tail):
-- `length` studs rise from where the tail leaves the coil as one curve,
-- setting off on along the coil tipped up by `outRise` (a stud), to the
-- gun's back; `bend` is the start handle's share against the end's
-- (lower: it turns sooner and rounder near the gun). An upright hold stands
-- the gun straight up, `rise` above where the tail left the coil and
-- `ahead` on along it. The gatling's hold is SnakeBoss.gunBase, the sweep's
-- its tip.
type Tail = { length: number, outRise: number?, ahead: number?, rise: number?, bend: number }
local TAILS: { [string]: Tail } = {
	rest = { length = 5, outRise = 0.25, ahead = 2.6, rise = 3.4, bend = 1 }, -- the preview's rest pose: like a raised rattle
	brandish = { length = 6.5, outRise = 0.6, ahead = 2.6, rise = 4.9, bend = 1 }, -- higher, in the taunt
	aim = { length = RAISE, outRise = 0.47, bend = 0.6 }, -- over its back, aimed (the preview's firing pose): it rises behind the root at 25 degrees and arcs over
	sweep = { length = SWEEP_TAIL, outRise = 0.2, bend = 1 }, -- low, out to the tip
}

local BONE_ORDER = { "Seg1", "Head", "Jaw" } -- parents before children
for k = 2, N do
	table.insert(BONE_ORDER, "Seg" .. k)
end

local WIDEST = 0
for _, r in RADIUS do
	WIDEST = math.max(WIDEST, r)
end

-- The coil: a flat spiral round the root from its inner ring (COIL_R0) out,
-- turned COIL_TURN about the vertical (snakeboss.py coil_ground). It starts
-- on the inner ring at COIL_FOOT, where the neck leaves the ground, so the
-- body runs on round that ring into the neck (it used to start at the root
-- in its middle and met the spiral at a right angle). Point i is i * CHORD
-- along it from there (scale 1, the coil's own frame), so a distance along
-- the body finds its place.
local COIL_FOOT = CFrame.Angles(0, COIL_TURN, 0):VectorToWorldSpace(Vector3.new(0, 0, COIL_R0))

local function coilPoints(count: number): { Vector3 }
	local pitch = 2.6 * WIDEST + 0.12
	local turn = CFrame.Angles(0, COIL_TURN, 0)
	local path = { COIL_FOOT }
	local theta, walked, target = 0, 0, CHORD
	while #path < count + 2 do
		local r = COIL_R0 + pitch * theta / (2 * math.pi)
		local dtheta = 0.02
		walked += math.sqrt(r * r + (pitch / (2 * math.pi)) ^ 2) * dtheta
		theta += dtheta
		if walked >= target then
			r = COIL_R0 + pitch * theta / (2 * math.pi)
			table.insert(path, turn:VectorToWorldSpace(Vector3.new(r * math.sin(theta), 0, r * math.cos(theta))))
			target += CHORD
		end
	end
	local points: { Vector3 } = {}
	local seg, before = 1, 0 -- path[seg] is `before` studs from the inner end
	for i = 1, count do
		local d = i * CHORD
		while seg < #path - 1 and before + (path[seg + 1] - path[seg]).Magnitude < d do
			before += (path[seg + 1] - path[seg]).Magnitude
			seg += 1
		end
		local a, b = path[seg], path[seg + 1]
		local step = (b - a).Magnitude
		points[i] = a:Lerp(b, if step > 1e-6 then math.clamp((d - before) / step, 0, 1) else 0)
	end
	return points
end
local COIL_POINTS = coilPoints(N + 4)

-- The coil's point `d` studs (scale 1) along it from its inner end, in its own frame.
local function coilAt(d: number): Vector3
	local q = d / CHORD
	local i0 = math.floor(q)
	local a = if i0 <= 0 then COIL_FOOT else COIL_POINTS[math.min(i0, #COIL_POINTS)]
	local b = COIL_POINTS[math.clamp(i0 + 1, 1, #COIL_POINTS)]
	return a:Lerp(b, math.clamp(q - i0, 0, 1))
end

-- The ground path the body lies on is laid PATH_STEP studs (scale 1) a
-- point from the root, far enough for the whole body (Look.update).
local PATH_STEP = 0.5
local PATH_COUNT = math.ceil((N + 4) * CHORD / PATH_STEP)

-- The coil's heading over each of those steps, in its own frame (0 is +Z,
-- a quarter turn +X, as SnakeBoss.dirOf; turning the coil by a yaw adds it).
local COIL_HEAD: { number } = {}
do
	local last = 0
	for n = 1, PATH_COUNT do
		local a, b = coilAt((n - 1) * PATH_STEP), coilAt(n * PATH_STEP)
		local dx, dz = b.X - a.X, b.Z - a.Z
		last = if dx * dx + dz * dz > 1e-10 then math.atan2(dx, dz) else last
		COIL_HEAD[n] = last
	end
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
	neck: number, -- studs of body (scale 1) standing in the neck, smoothed
	jawOpen: number,
	coil: number,
	coilYaw: number,
	tailLift: number,
	tailLen: number, -- studs of tail (scale 1) risen out of the coil, smoothed
	relaxOff: { Vector3 }, -- [k + 1]: how far relax moved joint k last frame (this frame starts there)
	-- The raised tail, smoothed in the coil's frame (turned coilYaw):
	tailOut: Vector3, -- the way it leaves the ground
	tailBend: number,
	holdAt: Vector3?, -- the gun's back, from where the tail leaves the ground
	holdDir: Vector3, -- the way the gun points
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
	look.relaxOff = table.create(N + 1, Vector3.zero)
end

-- The pose it starts in (Look.new's): coiled, reared, the gun up, facing
-- the way the root does. Also on coming back after it was gone: left as it
-- fell, it popped in dead where it respawned and its neck kinked as it rose.
local function freshPose(look: Look)
	local facing = look.root.CFrame.LookVector
	look.yaw = math.atan2(-facing.X, -facing.Z)
	look.coilYaw = look.yaw
	look.speed = 0
	look.headAt, look.headDir, look.neck = REST_UP.at, REST_UP.dir.Unit, REST_UP.neck
	look.jawOpen, look.coil, look.tailLift = 0, 1, 1
	look.tailLen, look.tailOut, look.tailBend = TAILS.rest.length, UP, 1
	look.holdAt, look.holdDir, look.aim = nil, Vector3.new(0, 0, -1), nil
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
		neck = REST_UP.neck,
		jawOpen = 0,
		coil = 1,
		coilYaw = math.atan2(-facing.X, -facing.Z),
		tailLift = 1,
		tailLen = TAILS.rest.length,
		relaxOff = table.create(N + 1, Vector3.zero),
		tailOut = UP,
		tailBend = 1,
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

-- Points every `step` studs back along the trail from its start (past its
-- end: straight on), in one walk: `count` steps, so count + 1 points.
local function sampleTrail(trail: { Vector3 }, step: number, count: number): { Vector3 }
	local points: { Vector3 } = { trail[1] }
	local i, walked = 1, 0 -- trail[i] is `walked` studs back
	for n = 1, count do
		local d = n * step
		while i < #trail and walked + (trail[i + 1] - trail[i]).Magnitude < d do
			walked += (trail[i + 1] - trail[i]).Magnitude
			i += 1
		end
		if i < #trail then
			local a, b = trail[i], trail[i + 1]
			local length = (b - a).Magnitude
			points[n + 1] = if length > 1e-5 then a:Lerp(b, (d - walked) / length) else a
		else
			local last = trail[#trail]
			local before = trail[math.max(#trail - 1, 1)]
			local dir = if (last - before).Magnitude > 1e-5 then (last - before).Unit else Vector3.new(0, 0, 1)
			points[n + 1] = last + dir * (d - walked)
		end
	end
	return points
end

local function wrapAngle(a: number): number
	return (a + math.pi) % (2 * math.pi) - math.pi
end

-- The ground the body lies on, PATH_STEP studs (scale 1) a point back from
-- where the neck leaves it: the trail (`walk`, from sampleTrail; it starts
-- at the root) curled into the coil round `centre`, turned `coilYaw`, by
-- `coil` (0 to 1); coiled, it starts on the coil's inner ring. The curl blends
-- how sharply the path turns at each step, not where its points are, so
-- every step keeps its length: the body winds up and unwinds without
-- pinching or folding through itself (blending the points did both:
-- joints met and the body folded back 170 degrees). The coil turns ever
-- less from its middle outwards, so a half curl is a looser coil, never a
-- crossing.
local function curl(walk: { Vector3 }, centre: Vector3, coilYaw: number, coil: number): { Vector3 }
	if coil < 0.001 then
		return walk
	end
	local step = PATH_STEP * S
	local foot = centre + CFrame.Angles(0, coilYaw, 0):VectorToWorldSpace(COIL_FOOT * S)
	local points: { Vector3 } = { walk[1]:Lerp(foot, coil) }
	local heading, walkLast, coilLast = 0, 0, 0
	for n = 1, PATH_COUNT do
		local a, b = walk[n], walk[n + 1]
		local dx, dz = b.X - a.X, b.Z - a.Z
		local walkHead = if dx * dx + dz * dz > 1e-10 then math.atan2(dx, dz) else walkLast
		local coilHead = COIL_HEAD[n] + coilYaw
		if n == 1 then
			heading = walkHead + wrapAngle(coilHead - walkHead) * coil
		else
			heading += wrapAngle(walkHead - walkLast) * (1 - coil) + wrapAngle(coilHead - coilLast) * coil
		end
		walkLast, coilLast = walkHead, coilHead
		local p = points[n]
		local y = b.Y + (centre.Y - b.Y) * coil
		points[n + 1] = Vector3.new(p.X + math.sin(heading) * step, y, p.Z + math.cos(heading) * step)
	end
	return points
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
	for k = 0, N - NECK_LOW - 1 do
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
	neck: number,
	neckRate: number, -- how fast body slides between the coil and the neck
	jaw: number,
	rate: number,
	jawRate: number,
	coil: number?, -- nil: coiled while still, uncoiled while slithering
	coilRate: number,
	weave: boolean,
	tail: string, -- "trail" (lies along the body), "rest", "brandish", "aim", "sweep" (TAILS)
	shake: number, -- the raised gun rattles this much (0 to 1)
	tongue: number, -- out this far and held (0: flicks now and then while calm)
	wiggle: number,
}

local function lerpPose(a: Pose, b: Pose, p: number): Pose
	return { at = a.at:Lerp(b.at, p), dir = a.dir:Lerp(b.dir, p), neck = a.neck + (b.neck - a.neck) * p }
end

local function setPose(want: Want, pose: Pose)
	want.at, want.dir, want.neck = pose.at, pose.dir, pose.neck
end

local function wanted(look: Look, state: string, t: number, now: number, alert: boolean): Want
	local want: Want = {
		at = CALM.at,
		dir = CALM.dir,
		neck = CALM.neck,
		neckRate = NECK_RATE,
		jaw = 0,
		rate = 5,
		jawRate = 10,
		coil = nil,
		coilRate = 2.5,
		weave = true,
		tail = "rest",
		shake = 0,
		tongue = 0,
		wiggle = 0,
	}
	if state == "idle" or state == "roam" then
		-- Coiled and still: reared up, slowly looking about. Slithering: head
		-- low, or reared if a fight is on.
		local glance: Pose = {
			at = REST_UP.at + Vector3.new(math.sin(now * 0.45) * 0.35, math.sin(now * 0.8) * 0.08, 0),
			dir = REST_UP.dir + Vector3.new(math.sin(now * 0.45 + 0.6) * 0.45, 0, 0),
			neck = REST_UP.neck,
		}
		setPose(want, lerpPose(lerpPose(CALM, glance, look.coil), FIGHT, if alert then 1 else 0))
		if alert then
			want.neck = NECK_REARED_SLITHER + (NECK_REARED - NECK_REARED_SLITHER) * look.coil
		end
		want.tail = if look.coil > 0.5 then "rest" else "trail"
		if state == "idle" then
			want.coil = 1
		end
	elseif state == "taunt" then
		-- Reared high, jaws open, hissing with the tongue out and wiggling,
		-- the gun held higher.
		setPose(want, TAUNT)
		want.at += Vector3.new(0, math.sin(t * 9) * 0.08, 0)
		want.jaw, want.rate, want.coil, want.tail = 0.75, 6, 1, "brandish"
		if t > 0.25 and t < SnakeBoss.TAUNT.duration - 0.15 then
			want.tongue, want.wiggle = 1, 1
		end
	elseif state == "gatling" then
		-- Coils up quickly (it often comes straight off a roam): the tail
		-- rises out of the coil, and the gun must be up before the first shot.
		setPose(want, GUN)
		want.jaw, want.coil, want.coilRate, want.tail = 0.15, 1, 5, "aim"
	elseif state == "volley" then
		want.coil, want.weave = 1, false
		local count = (look.model:GetAttribute("GlobCount") :: number?) or SnakeBoss.VOLLEY.count
		local first = SnakeBoss.globAt(1)
		if t < first then
			-- Rearing back, the jaws opening as the venom swells.
			setPose(want, SPIT_DRAW)
			want.rate = 9
			want.jaw, want.jawRate = 0.2 + 0.8 * math.clamp(t / first, 0, 1), 12
		elseif t < SnakeBoss.globAt(count) + 0.2 then
			-- A snap forward as each glob leaves, drawing back between.
			local since = (t - first) % SnakeBoss.VOLLEY.gap
			if since < 0.16 then
				setPose(want, SPIT_SNAP)
				want.jaw, want.rate, want.jawRate = 1.3, 40, 40
			else
				setPose(want, lerpPose(SPIT_DRAW, SPIT_SNAP, 0.4))
				want.jaw, want.rate, want.jawRate = 0.8, 18, 20
			end
		else
			setPose(want, FIGHT)
			want.jaw, want.jawRate = 0, 20
		end
	elseif state == "charge" then
		if t < C.windup then
			-- Head down on its coil, the raised gun rattling like a rattle.
			setPose(want, CHARGE_LOW)
			want.jaw, want.rate, want.coil, want.tail = 0.3, 8, 1, "rest"
			want.shake = math.clamp(t / 0.25, 0, 1)
		else
			setPose(want, RUSH)
			want.jaw, want.jawRate, want.rate = 1.1, 30, 14
			want.neckRate = 14 -- the neck comes down off the coil fast, or 8 studs of it bunch up over the lunge
			want.coil, want.coilRate, want.weave, want.tail = 0, 10, false, "trail"
		end
	elseif state == "sweep" then
		setPose(want, SWEEP)
		want.jaw, want.coil, want.coilRate, want.tail = 0.5, 1, 5, "sweep"
		if t < SW.windup then
			want.tongue, want.wiggle = 1, 0.8
		end
	elseif state == "down" then
		setPose(want, LIMP)
		want.jaw, want.coil, want.weave, want.tail = 0.45, 0, false, "trail"
		want.tongue, want.wiggle = 0.6, 0
		want.neckRate = 14 -- the neck lies down as fast as the head drops, or the spare length bunches into kinks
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

-- A cubic from `a`, setting off along `aDir`, to `b`, arriving along
-- `bDir`, `length` long when it can be: its handles grow until it is (a
-- target out of reach leaves it straighter, and longer). `aScale` is the
-- start handle's share against the end's. Its points and their running
-- lengths (snakeboss.py lay_curve).
type Curve = { points: { Vector3 }, lengths: { number } }

local function layCurve(a: Vector3, aDir: Vector3, b: Vector3, bDir: Vector3, length: number, aScale: number): Curve
	local function long(handle: number, steps: number): number
		local p1, p2 = a + aDir * (handle * aScale), b - bDir * handle
		local total, last = 0, a
		for i = 1, steps do
			local p = bezier(a, p1, p2, b, i / steps)
			total += (p - last).Magnitude
			last = p
		end
		return total
	end
	local reach = math.max((b - a).Magnitude, 1e-3)
	local low, high = reach * 0.3, math.max(length, reach) * 1.5
	if long(low, 16) < length then
		for _ = 1, 12 do
			local mid = (low + high) / 2
			if long(mid, 16) < length then
				low = mid
			else
				high = mid
			end
		end
	end
	local p1, p2 = a + aDir * (low * aScale), b - bDir * low
	local points: { Vector3 } = { a }
	local lengths: { number } = { 0 }
	for i = 1, 32 do
		local p = bezier(a, p1, p2, b, i / 32)
		lengths[i + 1] = lengths[i] + (p - points[i]).Magnitude
		points[i + 1] = p
	end
	return { points = points, lengths = lengths }
end

-- The point a share `f` (0 to 1) of the way along a laid curve.
local function curveAt(curve: Curve, f: number): Vector3
	local points, lengths = curve.points, curve.lengths
	local target = lengths[#lengths] * math.clamp(f, 0, 1)
	for i = 2, #lengths do
		if lengths[i] >= target then
			local span = lengths[i] - lengths[i - 1]
			return points[i - 1]:Lerp(points[i], if span > 1e-9 then (target - lengths[i - 1]) / span else 0)
		end
	end
	return points[#points]
end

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

-- The sweep's half circle: a fan of flat wedges, two to a slice (a slice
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

-- The charge's strip while it winds up, the sweep's half circle while the tail draws back.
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
		local from = (model:GetAttribute("SweepFrom") :: number?) or 0
		local spin = (model:GetAttribute("SweepSpin") :: number?) or SW.spin
		local here = look.root.Position
		fan(look, fx, Vector3.new(here.X, ground + 0.14, here.Z), from, spin * SW.arc, SW.reach * math.clamp(t / SW.windup, 0.1, 1))
	else
		dropFan(look)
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
		freshPose(look)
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

	-- The head's pose, and how much body stands in the neck.
	look.headAt = look.headAt:Lerp(want.at, 1 - math.exp(-want.rate * dt))
	look.headDir = look.headDir:Lerp(want.dir.Unit, 1 - math.exp(-want.rate * dt))
	look.neck = approach(look.neck, want.neck, want.neckRate, dt)
	look.jawOpen = approach(look.jawOpen, want.jaw, want.jawRate, dt)

	-- The coil: still, the body winds round the neck; it fights from the coil.
	local coilWant = want.coil or (if look.speed < COIL_SPEED * S then 1 else 0)
	if coilWant > 0 and look.coil < 0.02 then
		look.coilYaw = look.yaw
	end
	look.coil = approach(look.coil, coilWant, want.coilRate, dt)

	-- The tail: how much of it rises out of the coil, and how it bends.
	local spec = TAILS[want.tail]
	if spec then
		look.tailLen = approach(look.tailLen, spec.length, 6, dt)
		look.tailBend = approach(look.tailBend, spec.bend, 6, dt)
	end
	-- A raised tail rises out of the coil, so it is never more raised than
	-- the coil is formed: it rises as the body coils up (the sweep comes
	-- straight after the charge, uncoiled) and lies down as it unwinds
	-- (left up, it folded over the body as a rush or a roam began).
	local liftWant = if spec then look.coil else 0
	local liftRate = if want.tail == "sweep" or want.tail == "aim" then 12 else 5
	look.tailLift = math.min(approach(look.tailLift, liftWant, liftRate, dt), look.coil)
	local neck, tailLen = look.neck, look.tailLen
	local total = N * CHORD
	local d0 = total - tailLen - neck -- where the tail leaves the ground: studs (scale 1) behind the root

	-- The sweep: the tail lies out low to its tip, across SW.arc (half a
	-- turn), and the coil turns with it so the tail always leaves the coil SWEEP_TRAIL before
	-- the tip, the way the coil unwinds (the other way round it would cross
	-- the coil). Otherwise the coil turns after the heading.
	local sweeping = want.tail == "sweep"
	local tipAngle = 0
	if sweeping then
		local from = (model:GetAttribute("SweepFrom") :: number?) or 0
		local spin = (model:GetAttribute("SweepSpin") :: number?) or SW.spin
		tipAngle = from + spin * SW.arc * SnakeBoss.sweepTurn(t)
		local exit = coilAt(d0)
		local yawWant = tipAngle - SWEEP_TRAIL - math.atan2(exit.X, exit.Z)
		if t >= SW.windup then
			look.coilYaw += wrapAngle(yawWant - look.coilYaw)
		else
			-- The wind-up takes the tail to the arc's start, the short way
			-- unless that is most of a half turn the way it is about to swing:
			-- then against the swing, across the arc, so it swings back the
			-- way it came (from rest it is a half turn either way, and round
			-- the back the tail went all the way round). Quick while the coil
			-- is still forming (after a charge), at SWEEP_DRAW once it is
			-- coiled, slower than the swing.
			local lo = -math.pi - spin * 0.15 * math.pi
			local diff = (yawWant - look.coilYaw - lo) % (2 * math.pi) + lo
			local most = (SWEEP_DRAW + 20 * (1 - math.clamp(look.coil, 0, 1))) * dt
			look.coilYaw += math.clamp(diff * (1 - math.exp(-10 * dt)), -most, most)
		end
	else
		local diff = (look.yaw - look.coilYaw + math.pi) % (2 * math.pi) - math.pi
		local most = COIL_FOLLOW * dt
		look.coilYaw += math.clamp(diff, -most, most)
	end

	-- The spine: joints 0 (the back of the head) to N (the tail tip). The
	-- body lies along its path (the trail, curled into the coil), each joint
	-- its own distance back along it, lifted so its belly is on the ground;
	-- the first `neck` studs stand up in the neck instead (snakeboss.py
	-- lay_spine).
	local path = curl(sampleTrail(trail, PATH_STEP * S, PATH_COUNT), here, look.coilYaw, look.coil)
	local function bodyAt(d: number): Vector3 -- d: studs (scale 1) behind the root
		local q = math.max(d, 0) / PATH_STEP
		local i = math.min(math.floor(q), PATH_COUNT - 1)
		return path[i + 1]:Lerp(path[i + 2], q - i) -- past the end: straight on
	end
	local function lift(p: Vector3, k: number): Vector3
		return p + UP * (RADIUS[math.clamp(k, 1, N)] * BELLY * S)
	end
	local joints: { [number]: Vector3 } = {}
	local kRoot = math.floor(neck / CHORD) -- the neck's last joint
	for k = kRoot + 1, N do
		joints[k] = lift(bodyAt(k * CHORD - neck), k)
	end

	-- The neck: a curve `neck` long from where the body leaves the ground
	-- up to the back of the head, setting off along the body's own line
	-- there tipped up NECK_RISE (it lifts off in a curve, no corner) and
	-- arriving along the head's line, so the head runs on from it.
	local headBase = base:PointToWorldSpace(look.headAt * S) + lateral
	local headDir = base:VectorToWorldSpace(look.headDir).Unit
	local start = (flatUnit(bodyAt(0) - bodyAt(0.5), ahead) + UP * NECK_RISE).Unit
	local p0 = lift(bodyAt(0), math.round(neck / CHORD))
	local neckCurve = layCurve(p0, start, headBase, headDir, neck * S, 1)
	for k = 0, kRoot do
		joints[k] = curveAt(neckCurve, 1 - k * CHORD / neck)
	end

	-- The tail: its last `tailLen` studs rise from where they leave the
	-- ground as one curve to the gun's back, the last bone along the gun.
	local aimAttr = model:GetAttribute("AimAt")
	if typeof(aimAttr) == "Vector3" then
		look.aim = if look.aim then (look.aim :: Vector3):Lerp(aimAttr, 1 - math.exp(-14 * dt)) else aimAttr
	end
	local kBase = N -- the last joint on the ground
	if look.tailLift > 0.001 then
		local baseAt = lift(bodyAt(d0), N - math.round(tailLen))
		local onward = flatUnit(bodyAt(d0 + 0.5) - bodyAt(d0), -ahead)
		local at: Vector3, dir: Vector3, out: Vector3
		if sweeping then
			local tip = tipAngle
			if t < SW.windup then
				-- While the coil forms, the tail leaves it wherever the body has
				-- got to, not yet SWEEP_TRAIL before the tip as the formed coil
				-- will: the tip keeps a little ahead of that, round the outside
				-- the way the coil unwinds, so the tail never reaches across the
				-- coil for it (on the 52-segment body it ran the gun through the
				-- neck's ring).
				local flat = baseAt - here
				local leaves = math.atan2(flat.X, flat.Z)
				local lead = (tip - leaves + math.pi) % (2 * math.pi) - math.pi
				tip = leaves + math.clamp(lead, SWEEP_TRAIL * 0.4, SWEEP_TRAIL * 1.6)
			end
			local tipDir = SnakeBoss.dirOf(tip)
			at = Vector3.new(here.X, ground, here.Z) + tipDir * SWEEP_TIP + UP * (0.9 * S)
			dir = tipDir
			out = (onward + UP * (TAILS.sweep.outRise or 0)).Unit
		elseif want.tail == "aim" then
			-- Over its back, exactly where the server's bullets start from.
			at = SnakeBoss.gunBase(look.root.CFrame)
			local aim = look.aim
			dir = if aim and (aim - at).Magnitude > 1 then (aim - at).Unit else base.LookVector
			out = (onward + UP * (TAILS.aim.outRise or 0)).Unit
			local burst = (model:GetAttribute("Burst") :: number?) or G.burst
			if t >= G.spin and t < G.spin + burst then
				at += Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * (0.07 * S)
			end
		else
			-- Upright, out of the coil like a raised rattle (rattling before a charge).
			local hold = spec or TAILS.rest
			at = baseAt + onward * ((hold.ahead or 0) * S) + UP * ((hold.rise or 0) * S)
			dir = UP
			out = (onward + UP * (hold.outRise or 0)).Unit
			if want.shake > 0 then
				at += base.RightVector * (math.sin(now * 55) * RATTLE * S * want.shake)
			end
		end
		-- Exact once the sweep swings and once the gun is raised (bullets
		-- leave from gunBase), eased otherwise.
		local blend = if sweeping
			then (if t >= SW.windup then 1 else 1 - math.exp(-10 * dt))
			elseif want.tail == "aim" then (if t >= G.raise then 1 else 1 - math.exp(-16 * dt))
			else 1 - math.exp(-7 * dt)
		-- Smoothed in the coil's frame from where the tail leaves the ground,
		-- so the gun keeps up as the boss rushes and the coil turns, spins or
		-- lets out body (smoothed in the world, a charge stretched the tail to
		-- three times its length and a turning coil squashed it to a fold).
		local coilRot = CFrame.Angles(0, look.coilYaw, 0)
		local function smooth(last: Vector3?, goal: Vector3, unit: boolean): Vector3
			local w = coilRot:VectorToObjectSpace(goal)
			if last == nil then
				return w
			end
			local v = last:Lerp(w, blend)
			return if not unit then v elseif v.Magnitude > 1e-3 then v.Unit else w
		end
		look.holdAt = smooth(look.holdAt, at - baseAt, false)
		look.holdDir = smooth(look.holdDir, dir, true)
		look.tailOut = smooth(look.tailOut, out, true)
		local hold = baseAt + coilRot:VectorToWorldSpace(look.holdAt :: Vector3)
		if want.tail ~= "aim" then
			-- Within the tail's reach (the sweep's tip before its coil lines
			-- up stretched it to almost twice its length). The gun's hold is
			-- left alone: bullets leave from there.
			local reach = hold - baseAt
			local most = tailLen * CHORD * S * 0.97
			if reach.Magnitude > most then
				hold = baseAt + reach.Unit * most
			end
		end
		local holdDir = coilRot:VectorToWorldSpace(look.holdDir)
		local length = math.max(tailLen - CHORD, 0.5)
		local tail = layCurve(baseAt, coilRot:VectorToWorldSpace(look.tailOut), hold - holdDir * (CHORD * S), holdDir, length * S, look.tailBend)
		local from = total - tailLen
		for k = math.floor(from / CHORD) + 1, N do
			local target = if k == N then hold else curveAt(tail, (k * CHORD - from) / length)
			joints[k] = joints[k]:Lerp(target, look.tailLift)
		end
		kBase = math.floor(from / CHORD)
	end

	-- No sharp bends (relax): the neck and a little of the ground either
	-- side of where it leaves it may move, and so may the raised tail and
	-- the ground just before it; the rest lies where it was laid. The gun's
	-- two joints are held where they were laid once the tail is up (bullets
	-- leave from its back, and it is up before the first shot); while it
	-- lifts or lies down they move with the rest, or the gun folds back on
	-- the tail. The more the coil is turned away under the head (the sweep
	-- spins it), the more passes.
	for k = 0, N do
		local s = k * CHORD
		RELAX_FREE[k + 1] = if k == 0 then 0 elseif s <= neck then 1 else 1 - smoothstep((s - neck) / LIFT_RAMP)
	end
	if look.tailLift > 0.001 then
		local from = total - tailLen
		local lifted = smoothstep(look.tailLift / 0.2)
		local gunFree = 1 - smoothstep((look.tailLift - 0.85) / 0.15)
		for k = kRoot + 1, N do
			local s = k * CHORD
			local w = if k >= N - 1 then gunFree elseif s > from then 1 else 1 - smoothstep((from - s) / LIFT_RAMP)
			RELAX_FREE[k + 1] = math.max(RELAX_FREE[k + 1], w * lifted)
		end
	end
	for k = 0, N do
		RELAX_FLOOR[k + 1] = if k > kRoot and k <= kBase then joints[k].Y else ground + RADIUS[math.clamp(k, 1, N)] * BELLY * S
	end
	local twist = math.abs(wrapAngle(look.coilYaw - look.yaw)) * look.coil
	relax(look, joints, headDir, RELAX_PASSES + math.round(RELAX_TWISTED * smoothstep(twist / (math.pi / 3))))

	-- Each bone's line and roll, and the frames the rigid pieces ride: the
	-- head looks along headDir (rest: -Z), kept upright; the gun runs along
	-- the last tail bone (rest: +Z) with that bone's roll.
	local ys, xs = bodyAxes(joints, kRoot, kBase, UP:Cross(-ahead))
	local headFrame = frameAlong(joints[0], -headDir, UP, -ahead)
	local gunFrame = CFrame.fromMatrix(joints[N], xs[N], ys[N]:Cross(xs[N]), ys[N])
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
end

return Look
