--!strict
--[[
	NpcBody: builds a town NPC (Tables.Townsfolk) as an R6 character: the
	classic blocky body in its skin colour, its drawn Shirt and Pants, its
	face, and the few 3D pieces it wears (hats, hair, gear, tools: Tables.
	NpcMesh, meshes in ReplicatedStorage.Art.npcs) welded to the body parts
	they move with. User, 2026-12-04: NPCs are R6 and the town is full of them,
	so the costume is drawn on and only a few shared 3D pieces go on top.

	Built from parts, not Players:CreateHumanoidModelFromDescription (the
	Judge's way): that downloads parts, can fail and only runs on the server,
	and every townsperson must appear. The joints are the standard R6 ones, so
	R6 animations play on it.

	  NpcBody.SCALE              how much bigger than a classic R6 body it is built
	  NpcBody.ROOT_HEIGHT        the root's height over the feet (the talk camera)
	  NpcBody.HEAD_TOP           the head's top over the root (the quest marker)
	  NpcBody.build(key, feet)   -> Model, its feet at `feet` (a CFrame on the
	                               ground, facing its look vector); not parented.
	                               Without the art yet it is built bare; dress
	                               it later.
	  NpcBody.dress(model, key)  welds on the 3D pieces (once the art is in);
	                               returns false if the art isn't loaded
	  NpcBody.loaded()           -> whether the art is in
	  NpcBody.ready(timeout)     -> true once the art is in (yields)

	Each worn piece is marked TownNpc.PIECE (devices hide them on far
	townsfolk: TownsfolkLod).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NpcMesh = require(ReplicatedStorage.Shared.Tables.NpcMesh)
local TownNpc = require(script.Parent.TownNpc)
local Townsfolk = require(ReplicatedStorage.Shared.Tables.Townsfolk)

local NpcBody = {}

local ART_KEY = "npcs"
local LEG_HEIGHT = 2 -- the hips' height: the R6 torso's middle sits 3 studs above the feet
-- Every player stands 5.5 studs (Avatar Settings, Consistent Gameplay scales each R15 avatar to it);
-- a classic R6 body reaches 5.08 at the top of its head mesh. Townsfolk are scaled up to match.
local PLAYER_HEIGHT = 5.5
local CLASSIC_HEIGHT = 5.08
NpcBody.SCALE = PLAYER_HEIGHT / CLASSIC_HEIGHT
-- The root's height over the feet (the torso's middle), for whoever finds the feet from the root.
NpcBody.ROOT_HEIGHT = (LEG_HEIGHT + 1) * NpcBody.SCALE
NpcBody.HEAD_TOP = (CLASSIC_HEIGHT - (LEG_HEIGHT + 1)) * NpcBody.SCALE
local CLASSIC_HEAD_SCALE = Vector3.new(1.25, 1.25, 1.25) -- the classic head mesh on a 2x1x1 head
local DRESSED = "NpcDressed" -- attribute on the model once its 3D pieces are on

-- Body parts, their sizes and where their middles sit from the torso's middle.
local PARTS = {
	{ name = "Torso", size = Vector3.new(2, 2, 1), at = Vector3.zero },
	{ name = "Head", size = Vector3.new(2, 1, 1), at = Vector3.new(0, 1.5, 0) },
	{ name = "Right Arm", size = Vector3.new(1, 2, 1), at = Vector3.new(1.5, 0, 0) },
	{ name = "Left Arm", size = Vector3.new(1, 2, 1), at = Vector3.new(-1.5, 0, 0) },
	{ name = "Right Leg", size = Vector3.new(1, 2, 1), at = Vector3.new(0.5, -2, 0) },
	{ name = "Left Leg", size = Vector3.new(1, 2, 1), at = Vector3.new(-0.5, -2, 0) },
}

-- The standard R6 joints (every R6 animation is made for these), all in the Torso.
local function axes(x: number, y: number, z: number, r00, r01, r02, r10, r11, r12, r20, r21, r22): CFrame
	return CFrame.new(x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22)
end
local JOINTS = {
	{ name = "Neck", part1 = "Head", c0 = axes(0, 1, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0), c1 = axes(0, -0.5, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0) },
	{ name = "Right Shoulder", part1 = "Right Arm", c0 = axes(1, 0.5, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0), c1 = axes(-0.5, 0.5, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0) },
	{ name = "Left Shoulder", part1 = "Left Arm", c0 = axes(-1, 0.5, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0), c1 = axes(0.5, 0.5, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0) },
	{ name = "Right Hip", part1 = "Right Leg", c0 = axes(1, -1, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0), c1 = axes(0.5, 1, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0) },
	{ name = "Left Hip", part1 = "Left Leg", c0 = axes(-1, -1, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0), c1 = axes(-0.5, 1, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0) },
}
local ROOT_JOINT = axes(0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0)

local function art(): Instance?
	local folder = ReplicatedStorage:FindFirstChild("Art")
	return folder and folder:FindFirstChild(ART_KEY)
end

function NpcBody.loaded(): boolean
	return art() ~= nil
end

function NpcBody.ready(timeout: number): boolean
	local deadline = os.clock() + timeout
	while art() == nil and os.clock() < deadline do
		task.wait(0.25)
	end
	return art() ~= nil
end

local function look(key: string): Townsfolk.Look
	local found = Townsfolk.looks[key]
	if found == nil then
		error(`[NpcBody] no townsperson {key}`)
	end
	return found
end

local function bodyPart(name: string, size: Vector3, colour: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = colour
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	return part
end

function NpcBody.build(key: string, feet: CFrame): Model
	local row = look(key)
	local model = Instance.new("Model")
	model.Name = key
	local torsoAt = feet * CFrame.new(0, LEG_HEIGHT + 1, 0)

	local root = bodyPart("HumanoidRootPart", Vector3.new(2, 2, 1), row.skin)
	root.Transparency = 1
	root.Anchored = true
	root.CFrame = torsoAt
	root.Parent = model
	model.PrimaryPart = root

	local parts: { [string]: Part } = {}
	for _, spec in PARTS do
		local part = bodyPart(spec.name, spec.size, row.skin)
		part.CFrame = torsoAt * CFrame.new(spec.at)
		part.Parent = model
		parts[spec.name] = part
	end
	local head = parts.Head
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Head
	mesh.Scale = CLASSIC_HEAD_SCALE
	mesh.Parent = head
	local face = Instance.new("Decal")
	face.Name = "face"
	face.Face = Enum.NormalId.Front
	face.Texture = `rbxassetid://{row.face}`
	face.Parent = head

	local rootJoint = Instance.new("Motor6D")
	rootJoint.Name = "RootJoint"
	rootJoint.Part0 = root
	rootJoint.Part1 = parts.Torso
	rootJoint.C0 = ROOT_JOINT
	rootJoint.C1 = ROOT_JOINT
	rootJoint.Parent = root
	for _, joint in JOINTS do
		local motor = Instance.new("Motor6D")
		motor.Name = joint.name
		motor.Part0 = parts.Torso
		motor.Part1 = parts[joint.part1]
		motor.C0 = joint.c0
		motor.C1 = joint.c1
		motor.Parent = parts.Torso
	end

	local colours = Instance.new("BodyColors")
	for _, name in { "HeadColor3", "TorsoColor3", "LeftArmColor3", "RightArmColor3", "LeftLegColor3", "RightLegColor3" } do
		(colours :: any)[name] = row.skin
	end
	colours.Parent = model
	local shirt = Instance.new("Shirt")
	shirt.ShirtTemplate = `rbxassetid://{row.shirt}`
	shirt.Parent = model
	local pants = Instance.new("Pants")
	pants.PantsTemplate = `rbxassetid://{row.pants}`
	pants.Parent = model

	-- A townsperson stands where it is put: no physics, no name or health over its head.
	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R6
	humanoid.HipHeight = 0
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.EvaluateStateMachine = false
	Instance.new("Animator").Parent = humanoid
	humanoid.Parent = model

	-- ScaleTo grows it about the root (its pivot), so the feet are set back on the ground after.
	model:ScaleTo(NpcBody.SCALE)
	model:PivotTo(feet * CFrame.new(0, NpcBody.ROOT_HEIGHT, 0))
	NpcBody.dress(model, key)
	return model
end

local function wear(model: Model, piece: NpcMesh.Piece, colour: Color3, source: Instance): boolean
	local template = source:FindFirstChild(piece.mesh)
	local rider = model:FindFirstChild(piece.part)
	if template == nil or not template:IsA("MeshPart") or rider == nil or not rider:IsA("BasePart") then
		warn(`[NpcBody] {model.Name}: no {piece.mesh} or {piece.part}`)
		return false
	end
	local meshPart = template:Clone()
	for _, d in meshPart:GetDescendants() do
		if d:IsA("JointInstance") then
			d:Destroy()
		end
	end
	meshPart.Anchored = false
	meshPart.CanCollide = false
	meshPart.CanQuery = false
	meshPart.CanTouch = false
	meshPart.Massless = true
	meshPart.CastShadow = true
	-- The finish (matte, metal, sheen) is the glb's SurfaceAppearance: rough and metal maps over a
	-- clear colour map in Overlay mode, so the part's own Color shows. Kept, as in Avatar.Dress.
	meshPart.Material = Enum.Material.SmoothPlastic
	meshPart.TextureID = ""
	-- Dressing can come after the model was scaled (the art loads late), so a piece takes its scale.
	local scale: number = model:GetScale()
	meshPart.Size = piece.size * scale
	meshPart.Color = colour
	meshPart:SetAttribute(TownNpc.PIECE, true)
	local offset = CFrame.new(piece.at * scale)
	meshPart.CFrame = rider.CFrame * offset
	local weld = Instance.new("Weld")
	weld.Part0 = rider
	weld.Part1 = meshPart
	weld.C0 = offset
	weld.Parent = meshPart
	meshPart.Parent = model
	return true
end

function NpcBody.dress(model: Model, key: string): boolean
	if model:GetAttribute(DRESSED) then
		return true
	end
	local source = art()
	if source == nil then
		return false
	end
	local row = look(key)
	for _, setName in row.sets do
		local pieces = NpcMesh.sets[setName]
		if pieces == nil then
			warn(`[NpcBody] {key}: no set {setName}`)
			continue
		end
		for _, piece in pieces do
			local colour = row.colours[piece.slot]
			if colour == nil then
				warn(`[NpcBody] {key}: no colour for {piece.slot}`)
				colour = row.skin
			end
			wear(model, piece, colour, source)
		end
	end
	if row.hair then
		local piece = NpcMesh.hair[row.hair.key]
		if piece then
			wear(model, piece, row.hair.colour, source)
		else
			warn(`[NpcBody] {key}: no hair {row.hair.key}`)
		end
	end
	model:SetAttribute(DRESSED, true)
	return true
end

return NpcBody
