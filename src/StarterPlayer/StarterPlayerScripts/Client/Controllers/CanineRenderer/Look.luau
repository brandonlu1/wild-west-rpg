--!strict
--[[
	CanineRenderer.Look: one coyote or wolf drawn on this device: the
	realistic Blender wolf (tools/monsters/canine.py), ONE skinned body whose
	bones this moves every frame, plus a jaw, fangs and eyes that ride the
	head bone and (Dire Wolf) spikes on the chest bone. ReplicatedStorage.Art
	.canine once ArtService has loaded it; nothing is drawn until then.

	Each frame it works out where the skeleton's joints are (CanineMesh.joints
	in the standing pose, scaled per kind), then turns every bone from its
	rest direction to point from its joint to the next:

	  Legs   a trot: diagonal pairs step together; each toe is planted in the
	         world and steps when the body has carried it too far. Front legs
	         bend back at the elbow; hind legs are dog legs (knee forward,
	         hock back). In the air (a pounce) they stretch out
	  Body   bobs with the trot; crouches when stalking, lower still before a
	         pounce; rears up for a howl; lies flat when knocked out
	  Head   draws back and snaps for a bite (the jaw swings shut on the hit);
	         jaws open in a pounce; thrown up for a howl
	  Tail   sways; held out when stalking, tucked when running away
	  Eyes   glow; brighter while rallied by a howl
	  Warning  a red circle where a pounce will land, while it winds up
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Canine = require(ReplicatedStorage.Shared.Monsters.Canine)
local CanineMesh = require(ReplicatedStorage.Shared.Tables.CanineMesh)

local Look = {}

local JOINT = CanineMesh.joints
local UP = Vector3.new(0, 1, 0)
local PIVOT = Vector3.new(0, 3.2, 0)
local WARN = Color3.fromRGB(255, 72, 48)
local JAW_SWING = 0.6 -- radians of jaw drop per unit of a pose's `jaw`
local BONE_ORDER = {
	"Hips", "Spine", "Chest", "Neck", "Head", "Tail1", "Tail2", "Tail3",
	"FrontUpper.R", "FrontLower.R", "FrontPaw.R", "HindUpper.R", "HindLower.R", "Hock.R", "HindPaw.R",
	"FrontUpper.L", "FrontLower.L", "FrontPaw.L", "HindUpper.L", "HindLower.L", "Hock.L", "HindPaw.L",
}
local HEAD_LENGTH = (JOINT.nose - JOINT.neckTop).Magnitude

-- Head poses (body frame, scale 1): the back of the head, and which way it looks.
local POSE = {
	calm = { at = JOINT.neckTop, dir = (JOINT.nose - JOINT.neckTop).Unit },
	stalk = { at = Vector3.new(0, 3.75, -2.95), dir = Vector3.new(0, -0.15, -1) },
	flee = { at = Vector3.new(0, 3.65, -2.85), dir = Vector3.new(0, -0.35, -1) },
	draw = { at = Vector3.new(0, 4.1, -2.55), dir = Vector3.new(0, -0.1, -1) },
	snap = { at = Vector3.new(0, 3.4, -3.4), dir = Vector3.new(0, -0.45, -1) },
	crouch = { at = Vector3.new(0, 3.45, -2.9), dir = Vector3.new(0, -0.1, -1) },
	leap = { at = Vector3.new(0, 4.05, -3.2), dir = Vector3.new(0, -0.05, -1) },
	howl = { at = Vector3.new(0, 4.7, -2.5), dir = Vector3.new(0, 1, -0.75) },
	limp = { at = Vector3.new(0, 1.4, -2.9), dir = Vector3.new(0, -0.3, -1) },
}

type Leg = {
	side: string, -- ".R" or ".L"
	sign: number,
	front: boolean,
	group: number,
	rest: Vector3, -- the toe, base frame, scale 1
	foot: Vector3, -- the toe, world
	from: Vector3,
	to: Vector3,
	stepT: number?,
}

export type Look = {
	model: Model,
	root: BasePart,
	kind: Canine.Kind,
	meshes: boolean,
	folder: Model,
	shown: boolean,
	body: MeshPart?,
	rootPart: BasePart?, -- holds the bones; sits at the body frame's origin
	bodyAt: Vector3, -- the body part's centre in the standing pose (scale 1)
	bones: { [string]: Bone },
	restRot: { [string]: CFrame }, -- each bone's rest rotation, relative to the bone root
	rigid: { { part: BasePart, bone: string, offset: CFrame, jaw: boolean } },
	hingeInHead: Vector3, -- the jaw hinge in the head bone's rest frame (scale 1)
	acrossHead: Vector3, -- the head's left-right axis in the head bone's rest frame
	eyes: BasePart?,
	legs: { Leg },
	lastBase: Vector3?,
	velocity: Vector3,
	travelled: number,
	lastStep: number,
	lift: number,
	pitch: number,
	headAt: Vector3,
	headDir: Vector3,
	jawOpen: number,
	tailLift: number,
	params: RaycastParams,
	warn: BasePart?,
	state: string,
}

local function art(): Instance?
	local folder = ReplicatedStorage:FindFirstChild("Art")
	return folder and folder:FindFirstChild("canine")
end

function Look.meshesReady(): boolean
	return art() ~= nil
end

local function flatUnit(v: Vector3, fallback: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-4 then f.Unit else fallback
end

function Look.plantFeet(look: Look)
	local base = Canine.base(look.root.CFrame, look.kind)
	for _, leg in look.legs do
		leg.foot = base:PointToWorldSpace(leg.rest * look.kind.scale)
		leg.stepT = nil
	end
	look.lastBase = base.Position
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

function Look.new(model: Model, root: BasePart): Look
	local kind = Canine.kind(model:GetAttribute("Variant") :: string?)
	local colors = kind.colors
	local s = kind.scale
	local folder = Instance.new("Model")
	folder.Name = "Look"
	Instance.new("AnimationController").Parent = folder -- skinned meshes deform under one

	local look: Look = {
		model = model,
		root = root,
		kind = kind,
		meshes = false,
		folder = folder,
		shown = true,
		body = nil,
		rootPart = nil,
		bodyAt = Vector3.zero,
		bones = {},
		restRot = {},
		rigid = {},
		hingeInHead = Vector3.zero,
		acrossHead = Vector3.new(1, 0, 0),
		eyes = nil,
		legs = {},
		lastBase = nil,
		velocity = Vector3.zero,
		travelled = 0,
		lastStep = 0,
		lift = 0,
		pitch = 0,
		headAt = POSE.calm.at,
		headDir = POSE.calm.dir,
		jawOpen = 0,
		tailLift = 0.2,
		params = RaycastParams.new(),
		warn = nil,
		state = "roam",
	}
	look.params.FilterType = Enum.RaycastFilterType.Exclude
	look.params.FilterDescendantsInstances = { model }

	-- The asset: `Body` (the skinned mesh), `RootPart` (holds the bones, at
	-- the model's origin in the standing pose) and the rigid pieces.
	local source = art()
	local template = source and source:FindFirstChild("Body")
	local rootTemplate = source and source:FindFirstChild("RootPart")
	if template and template:IsA("MeshPart") and rootTemplate and rootTemplate:IsA("BasePart") then
		look.meshes = true
		local body = template:Clone()
		dress(body, colors.coat)
		body.Size = template.Size * s
		look.body = body
		look.bodyAt = rootTemplate.CFrame:PointToObjectSpace(template.Position)
		local rootPart = rootTemplate:Clone()
		dress(rootPart, colors.coat)
		rootPart.Transparency = 1
		rootPart.CastShadow = false
		rootPart.Size = Vector3.new(0.2, 0.2, 0.2)
		look.rootPart = rootPart
		for _, item in rootPart:GetDescendants() do
			if item:IsA("Bone") then
				look.bones[item.Name] = item
				-- The mesh is scaled through Size, which leaves bone offsets
				-- (studs) alone: scale them to match.
				item.CFrame = CFrame.new(item.CFrame.Position * s) * item.CFrame.Rotation
			end
		end
		-- Rest rotations, read off the template (still in the standing pose).
		for _, item in rootTemplate:GetDescendants() do
			if item:IsA("Bone") then
				look.restRot[item.Name] = rootTemplate.CFrame:ToObjectSpace(item.WorldCFrame).Rotation
			end
		end
		-- Bones only bend a skinned mesh in the same assembly (measured
		-- 2026-12-01: with the importer's joint stripped, the mesh stood still).
		body.CFrame = rootPart.CFrame * CFrame.new(look.bodyAt * s)
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = rootPart
		weld.Part1 = body
		weld.Parent = body
		rootPart.Parent = folder
		body.Parent = folder
		local headBone = rootTemplate:FindFirstChild("Head", true) :: Bone?
		local headRest = rootTemplate.CFrame:ToObjectSpace(if headBone then headBone.WorldCFrame else CFrame.new())
		look.hingeInHead = headRest:PointToObjectSpace(CanineMesh.hinge)
		look.acrossHead = headRest:VectorToObjectSpace(Vector3.new(1, 0, 0))
		for name, info in CanineMesh.rigid do
			if name == "BackSpikes" and not kind.spikes then
				continue
			end
			local partTemplate = (source :: Instance):FindFirstChild(name)
			local boneTemplate = rootTemplate:FindFirstChild(info.bone, true) :: Bone?
			if partTemplate and partTemplate:IsA("MeshPart") and boneTemplate then
				local p = partTemplate:Clone()
				local color = if name == "Jaw" then colors.pale
					elseif name == "Fangs" then colors.tooth
					elseif name == "Eyes" then kind.eyeGlow
					else colors.bone
				dress(p, color)
				p.Size = partTemplate.Size * s
				if name == "Eyes" then
					p.Material = Enum.Material.Neon
					look.eyes = p
				end
				p.Parent = folder
				table.insert(look.rigid, {
					part = p,
					bone = info.bone,
					offset = boneTemplate.WorldCFrame:ToObjectSpace(partTemplate.CFrame),
					jaw = name == "Jaw",
				})
			end
		end
	end

	for _, def in {
		{ side = ".R", sign = 1, front = true, group = 1 },
		{ side = ".L", sign = -1, front = true, group = 2 },
		{ side = ".R", sign = 1, front = false, group = 2 },
		{ side = ".L", sign = -1, front = false, group = 1 },
	} do
		local toe = if def.front then JOINT["toe" .. def.side] else JOINT["htoe" .. def.side]
		table.insert(look.legs, {
			side = def.side,
			sign = def.sign,
			front = def.front,
			group = def.group,
			rest = Vector3.new(toe.X, 0, toe.Z),
			foot = Vector3.zero,
			from = Vector3.zero,
			to = Vector3.zero,
			stepT = nil,
		})
	end
	Look.plantFeet(look)
	folder.Parent = model
	return look
end

function Look.destroy(look: Look)
	look.folder:Destroy()
	if look.warn then
		look.warn:Destroy()
	end
end

-- Poses ---------------------------------------------------------------------

type Want = { pose: { at: Vector3, dir: Vector3 }, jaw: number, lift: number, pitch: number, rate: number, jawRate: number, tail: number, air: boolean, folded: boolean }

local function wanted(look: Look, state: string, t: number, mood: string): Want
	local kind = look.kind
	local want: Want = { pose = POSE.calm, jaw = 0, lift = 0, pitch = 0, rate = 6, jawRate = 12, tail = 0.2, air = false, folded = false }
	if mood == "stalk" then
		want.pose, want.lift, want.pitch, want.tail = POSE.stalk, -0.25, 0.05, 0.45
	elseif mood == "flee" then
		want.pose, want.tail, want.jaw = POSE.flee, -0.9, 0.3
	end
	if state == "bite" then
		local b = kind.bite
		if t < b.snap then
			want.pose, want.jaw, want.rate = POSE.draw, 0.55, 14
		elseif t < b.hit then
			want.pose, want.jaw, want.rate, want.jawRate = POSE.snap, 0.75, 40, 30
		else
			want.jaw, want.jawRate = 0, 45
			if t < b.hit + 0.12 then
				want.pose = POSE.snap
			end
		end
	elseif state == "pounce" then
		local p = kind.pounce
		if t < p.launch then
			want.pose, want.lift, want.pitch, want.jaw, want.rate = POSE.crouch, -0.7, 0.07, 0.3, 10
		elseif t < p.land then
			want.pose, want.lift, want.pitch, want.jaw, want.rate, want.air = POSE.leap, 0, -0.1, 0.75, 18, true
		else
			want.pose, want.lift, want.jaw, want.jawRate = POSE.stalk, -0.45, 0, 45
		end
		want.tail = 0.5
	elseif state == "howl" then
		want.pose, want.pitch, want.lift, want.jaw, want.rate, want.tail = POSE.howl, -0.3, -0.1, 0.45, 5, -0.2
	elseif state == "down" then
		want.pose, want.lift, want.jaw, want.rate, want.tail, want.folded = POSE.limp, -2.0, 0.25, 5, -0.6, true
	end
	return want
end

local function approach(c: number, w: number, r: number, dt: number): number
	return c + (w - c) * (1 - math.exp(-r * dt))
end

local function ik2(a: Vector3, target: Vector3, l1: number, l2: number, pole: Vector3): (Vector3, Vector3)
	local offset = target - a
	local distance = math.clamp(offset.Magnitude, math.abs(l1 - l2) + 1e-3, l1 + l2 - 1e-3)
	local dir = if offset.Magnitude > 1e-4 then offset.Unit else Vector3.new(0, -1, 0)
	local along = (l1 * l1 - l2 * l2 + distance * distance) / (2 * distance)
	local out = math.sqrt(math.max(0, l1 * l1 - along * along))
	local side = pole - dir * pole:Dot(dir)
	side = if side.Magnitude > 1e-4 then side.Unit else Vector3.new(1, 0, 0)
	return a + dir * along + side * out, a + dir * distance
end

-- The shortest turn taking direction `a` to direction `b`.
local function turnBetween(a: Vector3, b: Vector3): CFrame
	local dot = math.clamp(a:Dot(b), -1, 1)
	if dot > 0.99999 then
		return CFrame.new()
	end
	local axis = a:Cross(b)
	if axis.Magnitude < 1e-6 then
		axis = if math.abs(a.X) < 0.9 then a:Cross(Vector3.new(1, 0, 0)) else a:Cross(Vector3.new(0, 1, 0))
	end
	return CFrame.fromAxisAngle(axis.Unit, math.acos(dot))
end

local function groundY(look: Look, point: Vector3): number
	local result = Workspace:Raycast(point + Vector3.new(0, 6, 0), Vector3.new(0, -20, 0), look.params)
	return if result then result.Position.Y else point.Y
end

local function stepLegs(look: Look, base: CFrame, bodyCF: CFrame, want: Want, dt: number, now: number)
	local s = look.kind.scale
	local flatVelocity = Vector3.new(look.velocity.X, 0, look.velocity.Z)
	local speed = flatVelocity.Magnitude
	local stepTime = math.clamp(0.3 * math.sqrt(s) - speed * 0.008, 0.09, 0.32)
	local stepping = { false, false }
	for _, leg in look.legs do
		if leg.stepT then
			stepping[leg.group] = true
		end
	end
	for _, leg in look.legs do
		if want.air then
			local reach = if leg.front then Vector3.new(leg.rest.X, 1.0, -2.9) else Vector3.new(leg.rest.X, 1.3, 2.9)
			leg.foot = leg.foot:Lerp(bodyCF:PointToWorldSpace(reach * s), 1 - math.exp(-18 * dt))
			leg.stepT = nil
			continue
		end
		if want.folded then
			local splay = Vector3.new(leg.rest.X * 2.6, 0, leg.rest.Z * 1.05)
			leg.foot = leg.foot:Lerp(base:PointToWorldSpace(splay * s), 1 - math.exp(-6 * dt))
			leg.stepT = nil
			continue
		end
		if leg.stepT then
			leg.stepT = math.min(1, (leg.stepT :: number) + dt / stepTime)
			local t = leg.stepT :: number
			leg.foot = leg.from:Lerp(leg.to, t * t * (3 - 2 * t)) + UP * (math.sin(math.pi * t) * 0.5 * s)
			if t >= 1 then
				leg.stepT = nil
				leg.foot = leg.to
			end
			continue
		end
		local rest = base:PointToWorldSpace(leg.rest * s)
		local drift = Vector3.new(rest.X - leg.foot.X, 0, rest.Z - leg.foot.Z).Magnitude
		local off = math.abs(leg.foot.Y - rest.Y) > 0.5 * s
		local settle = speed < 0.4 and drift > 0.25 * s and now - look.lastStep > 0.2
		if (drift > 1.0 * s or settle or off) and not stepping[3 - leg.group] then
			local target = rest + flatVelocity * stepTime
			leg.from = leg.foot
			leg.to = Vector3.new(target.X, groundY(look, target), target.Z)
			leg.stepT = 0
			stepping[leg.group] = true
			look.lastStep = now
		end
	end
end

local function warning(look: Look, fx: Instance, state: string, t: number)
	local kind = look.kind
	local to = look.model:GetAttribute("PounceTo")
	if state == "pounce" and t < kind.pounce.land and typeof(to) == "Vector3" then
		local p = math.clamp(t / kind.pounce.land, 0.1, 1)
		local d = kind.pounce.radius * 2 * p
		local part = look.warn
		if part == nil then
			part = Instance.new("Part")
			part.Shape = Enum.PartType.Cylinder
			part.Color = WARN
			part.Transparency = 0.45
			part.Material = Enum.Material.SmoothPlastic
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			part.Parent = fx
			look.warn = part
		end
		local shown = part :: BasePart
		shown.Size = Vector3.new(0.12, d, d)
		shown.CFrame = CFrame.new(to + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, 0, math.pi / 2)
	elseif look.warn then
		look.warn:Destroy()
		look.warn = nil
	end
end

-- Every frame ---------------------------------------------------------------

function Look.update(look: Look, now: number, dt: number, fx: Instance)
	local model = look.model
	local kind = look.kind
	local s = kind.scale
	local state = (model:GetAttribute("State") :: string?) or "roam"
	local stateAt = (model:GetAttribute("StateAt") :: number?) or now
	local mood = (model:GetAttribute("Mood") :: string?) or "calm"
	local t = now - stateAt
	look.state = state

	if state == "gone" then
		if look.shown then
			look.shown = false
			look.folder.Parent = nil
		end
		if look.warn then
			look.warn:Destroy()
			look.warn = nil
		end
		return
	elseif not look.shown then
		look.shown = true
		look.folder.Parent = model
		look.lift, look.pitch = 0, 0
		Look.plantFeet(look)
	end
	local body = look.body
	if body == nil then
		return
	end

	local base = Canine.base(look.root.CFrame, kind)
	local ahead = flatUnit(base.LookVector, Vector3.new(0, 0, -1))
	if look.lastBase and dt > 0 then
		local moved = (base.Position - (look.lastBase :: Vector3)) / dt
		look.velocity = look.velocity:Lerp(moved, 1 - math.exp(-12 * dt))
		look.travelled += Vector3.new(moved.X, 0, moved.Z).Magnitude * dt
		if moved.Magnitude > 120 then
			Look.plantFeet(look)
		end
	end
	look.lastBase = base.Position

	local want = wanted(look, state, t, mood)
	local bob = -math.abs(math.sin(look.travelled / (2.0 * s) * math.pi)) * 0.1 * math.clamp(look.velocity.Magnitude / (6 * s), 0, 1)
	look.lift = approach(look.lift, want.lift + bob, 10, dt)
	look.pitch = approach(look.pitch, want.pitch, 8, dt)
	look.headAt = look.headAt:Lerp(want.pose.at, 1 - math.exp(-want.rate * dt))
	look.headDir = look.headDir:Lerp(want.pose.dir.Unit, 1 - math.exp(-want.rate * dt))
	look.jawOpen = approach(look.jawOpen, want.jaw, want.jawRate, dt)
	look.tailLift = approach(look.tailLift, want.tail, 6, dt)

	local bodyCF = base
		* CFrame.new(PIVOT * s)
		* CFrame.Angles(-look.pitch, 0, 0)
		* CFrame.new(-PIVOT * s)
		* CFrame.new(0, look.lift * s, 0)
	stepLegs(look, base, bodyCF, want, dt, now)

	-- Where every joint is this frame.
	local function rigidJoint(name: string): Vector3
		return bodyCF:PointToWorldSpace(JOINT[name] * s)
	end
	local P: { [string]: Vector3 } = {}
	for _, name in { "croup", "loin", "ribs", "withers", "tailRoot" } do
		P[name] = rigidJoint(name)
	end
	P.neckTop = bodyCF:PointToWorldSpace(look.headAt * s)
	P.nose = P.neckTop + bodyCF:VectorToWorldSpace(look.headDir).Unit * (HEAD_LENGTH * s)

	local sway = math.sin(now * (if mood == "stalk" then 5 else 3)) * (if state == "down" then 0 else 0.3)
	local tailLengths = {
		(JOINT.tail1 - JOINT.tailRoot).Magnitude * s,
		(JOINT.tail2 - JOINT.tail1).Magnitude * s,
		(JOINT.tailTip - JOINT.tail2).Magnitude * s,
	}
	P.tail1 = P.tailRoot + bodyCF:VectorToWorldSpace(Vector3.new(sway * 0.6, look.tailLift - 0.1, 1).Unit) * tailLengths[1]
	P.tail2 = P.tail1 + bodyCF:VectorToWorldSpace(Vector3.new(sway, look.tailLift - 0.55, 1).Unit) * tailLengths[2]
	P.tailTip = P.tail2 + bodyCF:VectorToWorldSpace(Vector3.new(sway * 1.3, look.tailLift - 0.9, 0.9).Unit) * tailLengths[3]

	local yaw = CFrame.lookAt(Vector3.zero, ahead) -- the heading only: paws and pasterns stay level
	for _, leg in look.legs do
		local x = leg.side
		local toe = leg.foot + UP * (JOINT[if leg.front then "toe.R" else "htoe.R"].Y * s)
		if leg.front then
			local shoulder = rigidJoint("shoulder" .. x)
			local wrist = toe + yaw:VectorToWorldSpace((JOINT["wrist" .. x] - JOINT["toe" .. x]) * s)
			local elbow, reached = ik2(shoulder, wrist,
				(JOINT["elbow" .. x] - JOINT["shoulder" .. x]).Magnitude * s,
				(JOINT["wrist" .. x] - JOINT["elbow" .. x]).Magnitude * s,
				-ahead)
			P["shoulder" .. x], P["elbow" .. x], P["wrist" .. x], P["toe" .. x] = shoulder, elbow, reached, toe
		else
			local hip = rigidJoint("hip" .. x)
			local hock = toe + yaw:VectorToWorldSpace((JOINT["hock" .. x] - JOINT["htoe" .. x]) * s)
			local paw = toe + yaw:VectorToWorldSpace((JOINT["hpaw" .. x] - JOINT["htoe" .. x]) * s)
			local knee, reached = ik2(hip, hock,
				(JOINT["knee" .. x] - JOINT["hip" .. x]).Magnitude * s,
				(JOINT["hock" .. x] - JOINT["knee" .. x]).Magnitude * s,
				ahead)
			P["hip" .. x], P["knee" .. x], P["hock" .. x], P["hpaw" .. x], P["htoe" .. x] = hip, knee, reached, paw, toe
		end
	end

	-- The body and the bone root ride the body frame; every bone is turned to
	-- span its joints. The mesh follows Bone.Transform (a pose on top of the
	-- bone's rest offset, Bone.CFrame); writing WorldCFrame would move the
	-- rest offset instead and leave the mesh standing (measured 2026-12-01).
	local rootCF = bodyCF
	if look.rootPart then
		look.rootPart.CFrame = rootCF
	end
	body.CFrame = rootCF * CFrame.new(look.bodyAt * s)
	local bodyRot = rootCF.Rotation
	local boneWorld: { [string]: CFrame } = {}
	for _, name in BONE_ORDER do
		local bone = look.bones[name]
		local info = CanineMesh.bones[name]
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

	-- Rigid pieces ride their bones; the jaw swings about its hinge.
	local parts: { BasePart } = {}
	local frames: { CFrame } = {}
	for _, item in look.rigid do
		local boneCF = boneWorld[item.bone]
		if boneCF == nil then
			continue
		end
		local offset = CFrame.new(item.offset.Position * s) * item.offset.Rotation
		local cf
		if item.jaw then
			local hinge = look.hingeInHead * s
			cf = boneCF * CFrame.new(hinge) * CFrame.fromAxisAngle(look.acrossHead, -look.jawOpen * JAW_SWING) * CFrame.new(-hinge) * offset
		else
			cf = boneCF * offset
		end
		table.insert(parts, item.part)
		table.insert(frames, cf)
	end
	if #parts > 0 then
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
	if look.eyes then
		local rally = model:GetAttribute("Rally") :: number?
		look.eyes.Color = if rally and now < rally then kind.eyeGlow:Lerp(Color3.new(1, 1, 1), 0.4) else kind.eyeGlow
	end
	warning(look, fx, state, t)
end

return Look
