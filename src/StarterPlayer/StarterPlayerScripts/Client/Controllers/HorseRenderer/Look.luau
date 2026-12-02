--!strict
--[[
	HorseRenderer.Look: one horse drawn on this device: the Blender horse
	(tools/caravan/horse.py), skinned Body and Hair whose bones this moves
	every frame, hooves and eyes on their bones, and its tack (saddle or
	draft harness, by the Tack attribute) on its bones.

	Each frame it works out where the skeleton's joints are (HorseMesh.joints
	in the standing pose), then turns every bone to span its joints:

	  Legs   a gait cycle chosen by ground speed (Horse.GAITS): a four-beat
	         walk, a diagonal trot, a gallop leading with the right fore.
	         Each hoof is planted while it bears weight (it slides back at
	         exactly the ground speed) and arcs forward, folded, in between.
	         Front legs swing from the top of the shoulder blade and fold at
	         the knee; hind legs fold at stifle and hock. A stride too long
	         for a leg tips its pastern (front) or cannon (hind) instead of
	         lifting the hoof off the ground
	  Body   dips into each trot beat, rocks at the gallop, sinks a touch
	         as the legs reach
	  Neck   nods with the walk, pumps at the gallop, lifts when alert. To
	         graze it drops in two bends until the nose is at the grass,
	         tears at it and chews (the jaw is a hinged piece)
	  Acts   Horse.act (the Act / ActAt attributes), on top of all that:
	         neigh  head thrown up, mouth open, the call shaking it
	         rear   the whole body tips up about the hips (Horse.rearCFrame,
	                the same curve the server tips the rider by), fore legs
	                tucked and pawing the air, neighing
	         paw    a fore hoof reaches out and scrapes back, twice
	         shake  head and neck shake side to side; snort: a quick nod
	         Each one's sound plays from the head as it starts
	  Tail   hangs and swishes; streams out at the gallop, flags in a rear
	  Reins  from the bit to the rider's hands (or lying on the neck);
	         a hitched horse's reins and traces are the caravan's to draw
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Horse = require(ReplicatedStorage.Shared.Mounts.Horse)
local HorseMesh = require(ReplicatedStorage.Shared.Tables.HorseMesh)

local Look = {}

local JOINT = HorseMesh.joints
local X_AXIS = Vector3.new(1, 0, 0)
local BONE_ORDER = {
	"Hips", "Spine", "Chest", "Neck1", "Neck2", "Head", "Tail1", "Tail2", "Tail3",
	"FrontUpper.R", "FrontLower.R", "FrontCannon.R", "FrontHoof.R", "HindUpper.R", "HindLower.R", "HindCannon.R", "HindHoof.R",
	"FrontUpper.L", "FrontLower.L", "FrontCannon.L", "FrontHoof.L", "HindUpper.L", "HindLower.L", "HindCannon.L", "HindHoof.L",
}
local LEGS = {
	{ key = "FR", side = ".R", front = true },
	{ key = "FL", side = ".L", front = true },
	{ key = "HR", side = ".R", front = false },
	{ key = "HL", side = ".L", front = false },
}
local S = Horse.SIZE -- every stud below was tuned on the first horse (size 1)
local SMOOTH_HITCHED = 18 -- a hitched horse is moved by an anchored CFrame: ease toward it
local GAIT_BLEND = 0.3 -- seconds to change gait
local REIN_SAG = 0.35 * S
local PIVOT_Y = 3.6 * S -- the body rocks about this height
local JAW_SWING = math.rad(11) -- the chin's swing, fully open
local HINGED = { Jaw = true }
-- The eye pieces (HorseMesh.horse): v4 has all three; v3 had only Eyes (then dark glass).
local EYE_PIECES: { [string]: { color: Color3, material: Enum.Material } } = {
	Eyes = { color = Color3.fromRGB(238, 232, 222), material = Enum.Material.SmoothPlastic },
	Irises = { color = Color3.fromRGB(178, 102, 40), material = Enum.Material.SmoothPlastic },
	Pupils = { color = Color3.fromRGB(14, 10, 10), material = Enum.Material.Glass },
}
if (HorseMesh.horse :: any).Irises == nil then
	EYE_PIECES.Eyes = { color = Color3.fromRGB(20, 16, 14), material = Enum.Material.Glass }
end
-- What an act sounds like (Creator Store audio, free: a "horse system" set).
local SOUNDS: { [string]: { number } } = {
	neigh = { 86618141775037, 117237268224853 },
	rear = { 117237268224853, 86618141775037 },
	snort = { 100730189063836, 74363774935929, 85390195275858 },
	shake = { 85390195275858 },
}

type Rigid = { part: BasePart, bone: string, offset: CFrame, hinged: boolean? }

export type Look = {
	model: Model,
	root: BasePart,
	meshes: boolean,
	folder: Model,
	tackFolder: Folder,
	tack: string,
	coat: Horse.Coat,
	body: MeshPart?,
	hair: MeshPart?,
	rootPart: BasePart?,
	bodyAt: Vector3,
	hairAt: Vector3,
	bones: { [string]: Bone },
	restRot: { [string]: CFrame },
	restWorld: { [string]: CFrame },
	rigid: { Rigid },
	tackRigid: { Rigid },
	reins: { BasePart },
	base: CFrame?,
	lastBase: CFrame?,
	velocity: Vector3,
	speed: number,
	phase: number,
	gait: string,
	fromGait: string,
	blend: number,
	lift: number,
	pitch: number,
	neck: number,
	head: number,
	neckYaw: number,
	jaw: number,
	tailLift: number,
	hingeInHead: Vector3,
	acrossHead: Vector3,
	actAt: number,
	voice: Sound?,
	boneWorld: { [string]: CFrame },
}

local function art(key: string): Instance?
	local folder = ReplicatedStorage:FindFirstChild("Art")
	return folder and folder:FindFirstChild(key)
end

function Look.meshesReady(): boolean
	return art("horse") ~= nil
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

local function approach(c: number, w: number, r: number, dt: number): number
	return c + (w - c) * (1 - math.exp(-r * dt))
end

local function smoothstep(t: number): number
	return t * t * (3 - 2 * t)
end

-- The shortest turn taking direction `a` to direction `b`.
local function turnBetween(a: Vector3, b: Vector3): CFrame
	local dot = math.clamp(a:Dot(b), -1, 1)
	if dot > 0.99999 then
		return CFrame.new()
	end
	local axis = a:Cross(b)
	if axis.Magnitude < 1e-6 then
		axis = if math.abs(a.X) < 0.9 then a:Cross(X_AXIS) else a:Cross(Vector3.new(0, 1, 0))
	end
	return CFrame.fromAxisAngle(axis.Unit, math.acos(dot))
end

local function ik2(a: Vector3, target: Vector3, l1: number, l2: number, pole: Vector3): (Vector3, Vector3)
	local offset = target - a
	local distance = math.clamp(offset.Magnitude, math.abs(l1 - l2) + 1e-3, l1 + l2 - 1e-3)
	local dir = if offset.Magnitude > 1e-4 then offset.Unit else Vector3.new(0, -1, 0)
	local along = (l1 * l1 - l2 * l2 + distance * distance) / (2 * distance)
	local out = math.sqrt(math.max(0, l1 * l1 - along * along))
	local side = pole - dir * pole:Dot(dir)
	side = if side.Magnitude > 1e-4 then side.Unit else X_AXIS
	return a + dir * along + side * out, a + dir * distance
end

--[[
	The leg's lower end above a planted toe: `offset` (toe to fetlock, or toe
	to hock) is tipped about `axis` toward the anchor (shoulder or hip) as far
	as it takes for the anchor to reach it with `reach`. Returns the point and
	the turn used (so the rest of the lower leg tips with it).
]]
local function reachable(anchor: Vector3, toe: Vector3, offset: Vector3, axis: Vector3, reach: number): (Vector3, CFrame)
	local point = toe + offset
	if (point - anchor).Magnitude <= reach then
		return point, CFrame.new()
	end
	local best = CFrame.new()
	local lo, hi = 0, math.rad(70)
	-- Which way to tip: toward the anchor.
	local towards = if (toe + CFrame.fromAxisAngle(axis, 0.1):VectorToWorldSpace(offset) - anchor).Magnitude
			< (point - anchor).Magnitude
		then 1
		else -1
	for _ = 1, 10 do
		local mid = (lo + hi) / 2
		local turn = CFrame.fromAxisAngle(axis, towards * mid)
		if (toe + turn:VectorToWorldSpace(offset) - anchor).Magnitude <= reach then
			hi = mid
			best = turn
		else
			lo = mid
		end
	end
	if hi == math.rad(70) then
		best = CFrame.fromAxisAngle(axis, towards * hi)
	end
	return toe + best:VectorToWorldSpace(offset), best
end

-- The neck: it turns about the withers in two bends (the lower neck takes
-- less of the turn than the upper), so a deep drop to graze curves instead
-- of folding at the shoulder. Returns the mid-neck joint, the poll and the
-- upper neck's turn (body frame).
local function neckPose(turn: number, yaw: number): (Vector3, Vector3, CFrame)
	local withers = JOINT.withers
	local lower = CFrame.Angles(0, yaw * 0.5, 0) * CFrame.Angles(turn * 0.72, 0, 0)
	local upper = CFrame.Angles(0, yaw, 0) * CFrame.Angles(turn * 1.28, 0, 0)
	local mid = withers + lower:VectorToWorldSpace(JOINT.neckMid - withers)
	return mid, mid + upper:VectorToWorldSpace(JOINT.poll - JOINT.neckMid), upper
end

-- How far the neck and head turn to graze: the head hangs steeply and the
-- nose stops just above the ground (solved from the joints, whatever the
-- horse's size).
local GRAZE_NECK, GRAZE_HEAD = 0, 0
do
	local headLength = (JOINT.nose - JOINT.poll).Magnitude
	local hang = math.rad(78) -- the head's angle below level
	local pollY = 0.05 * JOINT.withers.Y + headLength * math.sin(hang)
	local lo, hi = math.rad(-120), 0
	for _ = 1, 24 do
		local mid = (lo + hi) / 2
		local _, poll = neckPose(mid, 0)
		if poll.Y > pollY then
			hi = mid
		else
			lo = mid
		end
	end
	GRAZE_NECK = (lo + hi) / 2
	local rest = JOINT.nose - JOINT.poll
	local restBelow = math.atan2(-rest.Y, -rest.Z) -- the head's angle below level, standing
	GRAZE_HEAD = restBelow - GRAZE_NECK - hang -- the head's own pitch is the neck's turn plus this
end

local function clearTack(look: Look)
	for _, item in look.tackRigid do
		item.part:Destroy()
	end
	look.tackRigid = {}
end

local function buildTack(look: Look)
	clearTack(look)
	local tack = (look.model:GetAttribute("Tack") :: string?) or "none"
	look.tack = tack
	if tack ~= "saddle" and tack ~= "harness" then
		return
	end
	local source = art(tack)
	if source == nil then
		look.tack = "" -- try again once it loads
		return
	end
	for name, info in (HorseMesh :: any)[tack] do
		local template = source:FindFirstChild(name)
		local rest = look.restWorld[info.bone]
		if template and template:IsA("MeshPart") and rest then
			local p = template:Clone()
			dress(p, Horse.TACK_COLORS[name] or Horse.LEATHER)
			p.Parent = look.tackFolder
			table.insert(look.tackRigid, { part = p, bone = info.bone, offset = rest:ToObjectSpace(template.CFrame) })
		end
	end
end

local function makeRein(parent: Instance): BasePart
	local p = Instance.new("Part")
	p.Size = Vector3.new(0.05, 0.05, 1)
	dress(p, Horse.LEATHER)
	p.CastShadow = false
	p.Parent = parent
	return p
end

function Look.new(model: Model, root: BasePart): Look
	local coat = Horse.coat(model:GetAttribute("Coat") :: string?)
	local folder = Instance.new("Model")
	folder.Name = "Look"
	Instance.new("AnimationController").Parent = folder -- skinned meshes deform under one
	local tackFolder = Instance.new("Folder")
	tackFolder.Name = "Tack"
	tackFolder.Parent = folder

	local look: Look = {
		model = model,
		root = root,
		meshes = false,
		folder = folder,
		tackFolder = tackFolder,
		tack = "",
		coat = coat,
		body = nil,
		hair = nil,
		rootPart = nil,
		bodyAt = Vector3.zero,
		hairAt = Vector3.zero,
		bones = {},
		restRot = {},
		restWorld = {},
		rigid = {},
		tackRigid = {},
		reins = {},
		base = nil,
		lastBase = nil,
		velocity = Vector3.zero,
		speed = 0,
		phase = math.random(),
		gait = "walk",
		fromGait = "walk",
		blend = 1,
		lift = 0,
		pitch = 0,
		neck = 0,
		head = 0,
		neckYaw = 0,
		jaw = 0,
		tailLift = 0,
		hingeInHead = Vector3.zero,
		acrossHead = X_AXIS,
		actAt = 0,
		voice = nil,
		boneWorld = {},
	}

	local source = art("horse")
	local body = source and source:FindFirstChild("Body")
	local hair = source and source:FindFirstChild("Hair")
	local rootTemplate = source and source:FindFirstChild("RootPart")
	if body and body:IsA("MeshPart") and hair and hair:IsA("MeshPart") and rootTemplate and rootTemplate:IsA("BasePart") then
		look.meshes = true
		local rootPart = rootTemplate:Clone()
		dress(rootPart, coat.coat)
		rootPart.Transparency = 1
		rootPart.CastShadow = false
		rootPart.Size = Vector3.new(0.2, 0.2, 0.2)
		look.rootPart = rootPart
		for _, item in rootPart:GetDescendants() do
			if item:IsA("Bone") then
				look.bones[item.Name] = item
			end
		end
		for _, item in rootTemplate:GetDescendants() do
			if item:IsA("Bone") then
				local world = rootTemplate.CFrame:ToObjectSpace(item.WorldCFrame)
				look.restRot[item.Name] = world.Rotation
				look.restWorld[item.Name] = world
			end
		end
		-- Bones only bend a skinned mesh in the same assembly (measured
		-- 2026-12-01 with the wolf): weld both meshes to the bone root.
		for _, pair in { { body, coat.coat, "body" }, { hair, coat.hair, "hair" } } do
			local template = pair[1] :: MeshPart
			local mesh = template:Clone()
			dress(mesh, pair[2] :: Color3)
			local at = rootTemplate.CFrame:PointToObjectSpace(template.Position)
			mesh.CFrame = rootPart.CFrame * CFrame.new(at)
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = rootPart
			weld.Part1 = mesh
			weld.Parent = mesh
			mesh.Parent = folder
			if pair[3] == "body" then
				look.body = mesh
				look.bodyAt = at
			else
				look.hair = mesh
				look.hairAt = at
			end
		end
		rootPart.Parent = folder
		local headRest = look.restWorld.Head
		local hinge = (HorseMesh :: any).hinge :: Vector3?
		if headRest and hinge then
			look.hingeInHead = headRest:PointToObjectSpace(hinge)
			look.acrossHead = headRest:VectorToObjectSpace(X_AXIS)
		end
		for name, info in HorseMesh.horse do
			local template = (source :: Instance):FindFirstChild(name)
			local rest = look.restWorld[info.bone]
			if template and template:IsA("MeshPart") and rest then
				local p = template:Clone()
				-- The eyes are three pieces (v4: a white, a big amber iris, a shiny pupil); a
				-- jaw is coat, shaded like the body; anything else (the old hooves) is hoof.
				local eye = EYE_PIECES[name]
				dress(p, if eye then eye.color elseif name == "Jaw" then coat.coat else coat.hoof)
				if eye then
					p.Material = eye.material
				end
				p.Parent = folder
				table.insert(look.rigid, {
					part = p,
					bone = info.bone,
					offset = rest:ToObjectSpace(template.CFrame),
					hinged = HINGED[name] == true,
				})
			end
		end
		local voice = Instance.new("Sound")
		voice.Name = "Voice"
		voice.RollOffMode = Enum.RollOffMode.InverseTapered
		voice.RollOffMinDistance = 14
		voice.RollOffMaxDistance = 180
		voice.Volume = 0.9
		voice.Parent = look.body
		look.voice = voice
		buildTack(look)
	end
	for _ = 1, 4 do
		table.insert(look.reins, makeRein(folder))
	end
	folder.Parent = model
	return look
end

function Look.destroy(look: Look)
	look.folder:Destroy()
end

-- World position of a tack point (HorseMesh.bit / hameRing, right side;
-- `side` -1 mirrors it) from the last pose.
function Look.point(look: Look, which: string, side: number): Vector3?
	local rest = if which == "bit" then HorseMesh.bit elseif which == "hame" then HorseMesh.hameRing else nil
	local bone = if which == "bit" then "Head" else "Neck1"
	local world = look.boneWorld[bone]
	local restBone = look.restWorld[bone]
	if rest == nil or world == nil or restBone == nil then
		return nil
	end
	local p = Vector3.new(rest.X * side, rest.Y, rest.Z)
	return world:PointToWorldSpace(restBone:PointToObjectSpace(p))
end

-- Feet ---------------------------------------------------------------------

-- Where one foot is in the horse's ground frame for gait `g` at cycle phase
-- `phase`: z (studs along the body from its standing spot), lift, and how
-- far through its swing it is (0 when planted).
local function footIn(g: Horse.Gait, key: string, phase: number, amount: number): (number, number, number)
	local p = (phase + g.phase[key]) % 1
	local reach = g.stride * g.duty * amount
	if p < g.duty then
		local s = p / g.duty
		return reach * (s - 0.5), 0, 0
	end
	local u = (p - g.duty) / (1 - g.duty)
	return reach * (0.5 - smoothstep(u)), g.lift * amount * math.sin(math.pi * u), u
end

-- Every frame ---------------------------------------------------------------

function Look.update(look: Look, now: number, dt: number)
	local model = look.model
	local tack = (model:GetAttribute("Tack") :: string?) or "none"
	if tack ~= look.tack and look.meshes then
		buildTack(look)
	end
	local body = look.body
	if body == nil then
		return
	end

	-- Where the horse is. A hitched horse's hull is anchored and moved by the
	-- server; its updates come in steps, so ease toward them.
	local target = Horse.base(look.root.CFrame)
	local base = target
	if model:GetAttribute("Hitched") ~= nil and look.base then
		base = (look.base :: CFrame):Lerp(target, 1 - math.exp(-SMOOTH_HITCHED * dt))
	end
	look.base = base
	local ahead = Vector3.new(base.LookVector.X, 0, base.LookVector.Z)
	ahead = if ahead.Magnitude > 1e-4 then ahead.Unit else Vector3.new(0, 0, -1)
	local ground = CFrame.lookAt(base.Position, base.Position + ahead) -- level: hooves stay flat
	if look.lastBase and dt > 0 then
		local moved = (base.Position - (look.lastBase :: CFrame).Position) / dt
		if moved.Magnitude > 150 then
			moved = Vector3.zero
		end
		look.velocity = look.velocity:Lerp(moved, 1 - math.exp(-10 * dt))
	end
	look.lastBase = base
	local speed = math.max(0, Vector3.new(look.velocity.X, 0, look.velocity.Z):Dot(ahead))
	look.speed = speed

	-- Gait and cycle.
	local wantGait = Horse.gaitFor(speed, look.gait)
	if wantGait ~= look.gait then
		look.fromGait = look.gait
		look.gait = wantGait
		look.blend = 0
	end
	look.blend = math.min(1, look.blend + dt / GAIT_BLEND)
	local gait = Horse.GAITS[look.gait]
	local fromGait = Horse.GAITS[look.fromGait]
	local stride = gait.stride + (fromGait.stride - gait.stride) * (1 - look.blend)
	look.phase = (look.phase + speed / stride * dt) % 1
	local amount = math.clamp(speed / 2.5, 0, 1)

	-- Body motion.
	local mood = (model:GetAttribute("Mood") :: string?) or "calm"
	local cycle = look.phase * 2 * math.pi
	local bob, rock, neckBeat = 0, 0, 0
	if look.gait == "walk" then
		bob = -0.04 * math.abs(math.sin(cycle * 2))
		neckBeat = math.rad(4) * math.sin(cycle * 2)
	elseif look.gait == "trot" then
		bob = -0.14 * math.abs(math.sin(cycle * 2))
		neckBeat = math.rad(2) * math.sin(cycle * 2)
	else
		bob = -0.1 + 0.18 * math.sin(cycle)
		rock = math.rad(4) * math.sin(cycle + 0.6)
		neckBeat = math.rad(8) * math.sin(cycle + 1.2)
	end
	local reachSink = -0.18 * S * amount
	look.lift = approach(look.lift, (bob * S * amount) + reachSink, 14, dt)
	look.pitch = approach(look.pitch, rock * amount, 10, dt)

	-- Neck, head and jaw: the act if there is one, else the mood, else the gait.
	local act, actT = Horse.act(model)
	local actAt = (model:GetAttribute("ActAt") :: number?) or 0
	if act and actAt ~= look.actAt then
		look.actAt = actAt
		local ids = SOUNDS[act]
		local voice = look.voice
		if ids and voice and actT < 0.5 then
			voice.SoundId = "rbxassetid://" .. ids[1 + (math.floor(actAt * 7) % #ids)]
			voice.PlaybackSpeed = 0.94 + 0.12 * ((actAt * 3) % 1)
			voice.TimePosition = 0
			voice:Play()
		end
	end
	local rear = 0
	local wantNeck, wantHead, wantYaw, wantJaw = 0, 0, 0, 0
	local neckRate = 3
	if act == "rear" then
		rear = Horse.rearAmount(actT)
		wantNeck, wantHead = math.rad(-14) * rear, math.rad(-8) * rear
		if actT > 0.3 and actT < 1.7 then
			wantJaw = 0.8 + 0.2 * math.sin(actT * 38)
		end
		neckRate = 9
	elseif act == "neigh" then
		local swell = math.clamp(actT / 0.3, 0, 1) * math.clamp((Horse.ACTS.neigh - actT) / 0.4, 0, 1)
		wantNeck = (math.rad(14) + math.rad(1.5) * math.sin(actT * 34)) * swell -- the call shakes it
		wantHead = math.rad(26) * swell
		if actT > 0.25 and actT < 1.6 then
			wantJaw = 0.8 + 0.2 * math.sin(actT * 38)
		end
		neckRate = 10
	elseif act == "paw" then
		wantNeck, wantHead = math.rad(-26), math.rad(6)
		neckRate = 5
	elseif act == "shake" then
		local swell = math.sin(math.pi * math.clamp(actT / Horse.ACTS.shake, 0, 1))
		wantYaw = math.rad(12) * math.sin(actT * 26) * swell
		wantNeck = math.rad(-8) * swell
		neckRate = 14
	elseif act == "snort" then
		local nod = math.sin(math.pi * math.clamp(actT / Horse.ACTS.snort, 0, 1))
		wantNeck, wantHead, wantJaw = math.rad(-14) * nod, math.rad(8) * nod, 0.3 * nod
		neckRate = 12
	elseif mood == "graze" and speed < 0.5 then
		-- Eating: nose at the grass, tearing at it, chewing.
		wantNeck = GRAZE_NECK + math.rad(2) * math.sin(now * 1.7 + look.phase * 6)
		wantHead = GRAZE_HEAD + math.rad(5) * math.sin(now * 3.4 + look.phase * 6)
		wantJaw = 0.3 + 0.3 * math.sin(now * 7.5)
	elseif mood == "alert" then
		wantNeck, wantHead = math.rad(12), math.rad(-6)
	elseif look.gait == "gallop" then
		wantNeck, wantHead = math.rad(-10), math.rad(10)
	end
	look.neck = approach(look.neck, wantNeck, neckRate, dt)
	look.head = approach(look.head, wantHead, neckRate, dt)
	look.neckYaw = approach(look.neckYaw, wantYaw, 30, dt)
	look.jaw = approach(look.jaw, wantJaw, 22, dt)
	look.tailLift = approach(look.tailLift, math.max(if look.gait == "gallop" then 0.9 * amount else 0, rear * 0.7), 4, dt)

	local bodyCF = ground
		* Horse.rearCFrame(rear)
		* CFrame.new(0, PIVOT_Y, 0)
		* CFrame.Angles(look.pitch, 0, 0)
		* CFrame.new(0, -PIVOT_Y + look.lift, 0)
	local function rigidJoint(name: string): Vector3
		return bodyCF:PointToWorldSpace(JOINT[name])
	end

	local P: { [string]: Vector3 } = {}
	for _, name in { "croup", "loin", "back", "withers", "tailRoot" } do
		P[name] = rigidJoint(name)
	end
	-- Neck and head: the neck turns about the withers (in two bends), the head about the poll.
	local neckMid, poll, upperNeck = neckPose(look.neck + neckBeat * amount, look.neckYaw)
	P.neckMid = bodyCF:PointToWorldSpace(neckMid)
	P.poll = bodyCF:PointToWorldSpace(poll)
	local headTurn = upperNeck * CFrame.Angles(look.head - (look.neck + neckBeat * amount) * 0.28, look.neckYaw * 0.4, 0)
	P.nose = bodyCF:PointToWorldSpace(poll + headTurn:VectorToWorldSpace(JOINT.nose - JOINT.poll))

	-- Tail.
	local swish = math.sin(now * 1.3 + look.phase) * 0.35 + math.sin(now * 3.1) * 0.08
	local tl = look.tailLift
	local lengths = {
		(JOINT.tail1 - JOINT.tailRoot).Magnitude,
		(JOINT.tail2 - JOINT.tail1).Magnitude,
		(JOINT.tailTip - JOINT.tail2).Magnitude,
	}
	if act == "shake" then
		swish += math.sin(actT * 20) * 0.5
	end
	P.tail1 = P.tailRoot + bodyCF:VectorToWorldSpace(Vector3.new(swish * 0.4, -1 + tl * 0.9, 0.55 + tl).Unit) * lengths[1]
	P.tail2 = P.tail1 + bodyCF:VectorToWorldSpace(Vector3.new(swish * 0.8, -1 + tl * 0.7, 0.15 + tl * 1.2).Unit) * lengths[2]
	P.tailTip = P.tail2 + bodyCF:VectorToWorldSpace(Vector3.new(swish * 1.1, -1 + tl * 0.5, 0.05 + tl * 1.2).Unit) * lengths[3]

	-- Legs.
	local across = ground.RightVector
	for _, leg in LEGS do
		local x = leg.side
		local zNow, liftNow, swingNow = footIn(gait, leg.key, look.phase, amount)
		local zWas, liftWas, swingWas = footIn(fromGait, leg.key, look.phase, amount)
		local w = smoothstep(look.blend)
		local dz = zWas + (zNow - zWas) * w
		local up = liftWas + (liftNow - liftWas) * w
		local swing = swingWas + (swingNow - swingWas) * w
		local toeName = if leg.front then "toe" .. x else "htoe" .. x
		local rest = JOINT[toeName]
		if act == "paw" and leg.key == "FR" then
			-- Reach out, then scrape back along the ground, about twice.
			local ease = math.clamp(actT / 0.15, 0, 1) * math.clamp((Horse.ACTS.paw - actT) / 0.25, 0, 1)
			local beat = (actT * 1.25) % 1
			if beat < 0.45 then
				local q = smoothstep(beat / 0.45)
				dz += (0.3 - 1.2 * q) * S * ease
				up += math.sin(math.pi * beat / 0.45) * 0.55 * S * ease
				swing = math.max(swing, 0.5 * math.sin(math.pi * beat / 0.45) * ease)
			else
				dz += (-0.9 + 1.2 * (beat - 0.45) / 0.55) * S * ease
			end
		end
		local toe = ground:PointToWorldSpace(Vector3.new(rest.X, up, rest.Z + dz))
		if leg.front and rear > 0.01 then
			-- Up on its hind legs: the fore legs tuck under the chest and paw the air.
			local right = leg.key == "FR"
			local beat = math.sin(now * 9 + (if right then 0 else 2.2)) * 0.35 * S
			local tucked = rest + Vector3.new(0, (if right then 1.25 else 0.85) * S + beat * 0.5, (if right then -0.25 else 0.15) * S - beat)
			toe = toe:Lerp(bodyCF:PointToWorldSpace(tucked), smoothstep(rear))
			swing = math.max(swing, 0.5 * rear)
		end
		-- In the swing the hoof folds back (toe trailing).
		local fold = CFrame.fromAxisAngle(across, -math.sin(math.pi * swing) * (if leg.front then math.rad(95) else math.rad(45)))
		if leg.front then
			local scapula = rigidJoint("scapula" .. x)
			local knee0, fet0, elbow0 = JOINT["knee" .. x], JOINT["fetlock" .. x], JOINT["elbow" .. x]
			local l1 = (knee0 - JOINT["scapula" .. x]).Magnitude
			local l2 = (fet0 - knee0).Magnitude
			local offset = fold:VectorToWorldSpace(ground:VectorToWorldSpace(fet0 - JOINT[toeName]))
			local fetlock = reachable(scapula, toe, offset, across, l1 + l2 - 0.01)
			local knee, reached = ik2(scapula, fetlock, l1, l2, ahead)
			local restDir = bodyCF:VectorToWorldSpace(knee0 - JOINT["scapula" .. x]).Unit
			local turn = turnBetween(restDir, (knee - scapula).Unit)
			P["scapula" .. x] = scapula
			P["elbow" .. x] = scapula + turn:VectorToWorldSpace(bodyCF:VectorToWorldSpace(elbow0 - JOINT["scapula" .. x]))
			P["knee" .. x] = knee
			P["fetlock" .. x] = reached
			P["toe" .. x] = toe
		else
			local hip = rigidJoint("hip" .. x)
			local stifle0, hock0, fet0 = JOINT["stifle" .. x], JOINT["hock" .. x], JOINT["hfetlock" .. x]
			local l1 = (stifle0 - JOINT["hip" .. x]).Magnitude
			local l2 = (hock0 - stifle0).Magnitude
			local hockOffset = fold:VectorToWorldSpace(ground:VectorToWorldSpace(hock0 - JOINT[toeName]))
			local hock, tip = reachable(hip, toe, hockOffset, across, l1 + l2 - 0.01)
			local stifle, reached = ik2(hip, hock, l1, l2, ahead)
			local fetOffset = (tip * fold):VectorToWorldSpace(ground:VectorToWorldSpace(fet0 - JOINT[toeName]))
			P["hip" .. x] = hip
			P["stifle" .. x] = stifle
			P["hock" .. x] = reached
			P["hfetlock" .. x] = toe + fetOffset
			P["htoe" .. x] = toe
		end
	end

	-- Bones: the bone root rides the body frame; every bone is turned to
	-- span its joints. The mesh follows Bone.Transform (a pose on top of the
	-- bone's rest offset); writing WorldCFrame would move the rest instead.
	local rootCF = bodyCF
	if look.rootPart then
		look.rootPart.CFrame = rootCF
	end
	body.CFrame = rootCF * CFrame.new(look.bodyAt)
	if look.hair then
		look.hair.CFrame = rootCF * CFrame.new(look.hairAt)
	end
	local bodyRot = rootCF.Rotation
	local boneWorld = look.boneWorld
	for _, name in BONE_ORDER do
		local bone = look.bones[name]
		local info = HorseMesh.bones[name]
		local rest = look.restRot[name]
		if bone == nil or info == nil or rest == nil then
			continue
		end
		local a, b = P[info.from], P[info.to]
		if a == nil or b == nil then
			continue
		end
		local restRot = bodyRot * rest
		local span = b - a
		local turned = if span.Magnitude > 1e-4 then turnBetween(restRot.UpVector, span.Unit) * restRot else restRot
		local world = CFrame.new(a) * turned
		local parentBone = bone.Parent
		local parentCF = if parentBone and parentBone:IsA("Bone") then boneWorld[parentBone.Name] or rootCF else rootCF
		bone.Transform = (parentCF * bone.CFrame):ToObjectSpace(world)
		boneWorld[name] = world
	end

	-- Rigid pieces and tack ride their bones; the jaw swings on its hinge.
	local parts: { BasePart } = {}
	local frames: { CFrame } = {}
	for _, list in { look.rigid, look.tackRigid } do
		for _, item in list do
			local boneCF = boneWorld[item.bone]
			if boneCF then
				local cf = boneCF * item.offset
				if item.hinged then
					local hinge = look.hingeInHead
					cf = boneCF
						* CFrame.new(hinge)
						* CFrame.fromAxisAngle(look.acrossHead, -look.jaw * JAW_SWING)
						* CFrame.new(-hinge)
						* item.offset
				end
				table.insert(parts, item.part)
				table.insert(frames, cf)
			end
		end
	end

	-- Reins: to the rider's hands, or lying on the neck. A hitched horse's are the caravan's.
	local showReins = tack == "saddle"
	local bitR, bitL = Look.point(look, "bit", 1), Look.point(look, "bit", -1)
	if showReins and bitR and bitL then
		local seat = model:FindFirstChild("Saddle")
		local occupant = seat and seat:IsA("Seat") and seat.Occupant
		local rider = occupant and occupant.Parent
		local handR = rider and rider:FindFirstChild("RightHand")
		local handL = rider and rider:FindFirstChild("LeftHand")
		local withersTop = bodyCF:PointToWorldSpace(JOINT.withers + Vector3.new(0, 0.55 * S, 0))
		local ends = {
			{ bitR, if handR and handR:IsA("BasePart") then handR.Position else withersTop + across * 0.25 * S },
			{ bitL, if handL and handL:IsA("BasePart") then handL.Position else withersTop - across * 0.25 * S },
		}
		for i, pair in ends do
			local a, b = pair[1], pair[2]
			local mid = (a + b) / 2 - Vector3.new(0, REIN_SAG, 0)
			for j, seg in { { a, mid }, { mid, b } } do
				local p = look.reins[(i - 1) * 2 + j]
				local from, to = seg[1], seg[2]
				local len = (to - from).Magnitude
				p.Size = Vector3.new(0.05, 0.05, math.max(len, 0.05))
				table.insert(parts, p)
				table.insert(frames, CFrame.lookAt((from + to) / 2, to))
			end
		end
	end
	for _, p in look.reins do
		local want = if showReins then 0 else 1
		if p.Transparency ~= want then
			p.Transparency = want
		end
	end
	if #parts > 0 then
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

return Look
