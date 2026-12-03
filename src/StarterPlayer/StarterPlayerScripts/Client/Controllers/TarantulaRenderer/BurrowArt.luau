--!strict
--[[
	TarantulaRenderer.BurrowArt: the burrows and the sand.

	  Burrows   on every marker the server puts in the nest (a Part tagged
	            Tarantula.BURROW_TAG at the hole's centre on the ground, its
	            `Scale` the kind's): the Blender BurrowMound (a low rim of dug
	            sand), BurrowSilk (the silk collar and trip lines) and
	            BurrowHole (the dark mouth: the ground is solid, so the hole is
	            a dark disc on it and the tarantula under it is out of sight).
	            Plain discs until the meshes load.
	  Tremble   a burrow shakes (the tarantula about to burst out, or
	            tunnelling up into it) and sand trickles in round the rim.
	  Sand      flat drawn puffs (like the wolves' and the scorpion's) that pop
	            up, drift and shrink: a burst out of a hole, a landing, digging in.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local TarantulaMesh = require(ReplicatedStorage.Shared.Tables.TarantulaMesh)

local BurrowArt = {}

local MESH = TarantulaMesh.pieces
local PIECES = { "BurrowMound", "BurrowSilk", "BurrowHole" }
local WHITE = Color3.new(1, 1, 1)
local SAND = Color3.fromRGB(238, 204, 150)
local SAND_EDGE = Color3.fromRGB(176, 124, 78)
local MOUND = Color3.fromRGB(196, 160, 112)
local HOLE = Color3.fromRGB(22, 17, 14)
local TRICKLE_GAP = 0.09 -- seconds between puffs while sand trickles in

type Burrow = {
	marker: BasePart,
	model: Model,
	parts: { { part: BasePart, offset: CFrame } },
	scale: number,
	tremble: number,
	moving: boolean,
	nextTrickle: number,
}

type Puff = { spot: Attachment, circle: Frame, born: number, life: number, drift: Vector3, at: Vector3 }

local burrows: { [BasePart]: Burrow } = {}
local puffs: { Puff } = {}
local roll = Random.new()
local built = false -- built from the meshes

local function art(): Instance?
	local folder = ReplicatedStorage:FindFirstChild("Art")
	return folder and folder:FindFirstChild("tarantula")
end

local function part(parent: Instance, name: string): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function settle(p: BasePart)
	p.Material = Enum.Material.Plaster -- matte sand and silk, like the tarantula (no shine off the sky)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
end

local function build(marker: BasePart): Burrow
	local scaleValue = marker:GetAttribute("Scale")
	local s = if type(scaleValue) == "number" then scaleValue else 0.75
	local model = Instance.new("Model")
	model.Name = "TarantulaBurrow"
	local parts = {}
	local source = art()
	for _, name in PIECES do
		local template = source and source:FindFirstChild(name)
		if template and template:IsA("MeshPart") then
			local p = template:Clone()
			p.Name = name
			p.Color = WHITE -- the mesh carries its own colours
			p.Size = MESH[name].size * s
			settle(p)
			p.Parent = model
			table.insert(parts, { part = p :: BasePart, offset = CFrame.new(MESH[name].at * s) })
		elseif name == "BurrowMound" then
			local p = part(model, name)
			p.Shape = Enum.PartType.Cylinder
			p.Color = MOUND
			p.Size = Vector3.new(0.3 * s, 5.2 * s, 5.2 * s)
			settle(p)
			table.insert(parts, { part = p, offset = CFrame.new(0, 0.1 * s, 0) * CFrame.Angles(0, 0, math.pi / 2) })
		elseif name == "BurrowHole" then
			local p = part(model, name)
			p.Shape = Enum.PartType.Cylinder
			p.Color = HOLE
			p.Size = Vector3.new(0.1, 2.8 * s, 2.8 * s)
			settle(p)
			table.insert(parts, { part = p, offset = CFrame.new(0, 0.28 * s, 0) * CFrame.Angles(0, 0, math.pi / 2) })
		end
	end
	local burrow: Burrow = { marker = marker, model = model, parts = parts, scale = s, tremble = 0, moving = true, nextTrickle = 0 }
	model.Parent = Workspace
	return burrow
end

local function place(burrow: Burrow, wobble: CFrame)
	local list, frames = {}, {}
	local frame = burrow.marker.CFrame * wobble
	for _, item in burrow.parts do
		table.insert(list, item.part)
		table.insert(frames, frame * item.offset)
	end
	Workspace:BulkMoveTo(list, frames, Enum.BulkMoveMode.FireCFrameChanged)
end

function BurrowArt.add(marker: Instance)
	if not marker:IsA("BasePart") or burrows[marker] then
		return
	end
	burrows[marker] = build(marker)
	built = built or art() ~= nil
end

function BurrowArt.remove(marker: Instance)
	local burrow = burrows[marker :: BasePart]
	if burrow then
		burrow.model:Destroy()
		burrows[marker :: BasePart] = nil
	end
end

-- The meshes arrived after the burrows were drawn as discs: draw them again.
function BurrowArt.refresh()
	if built or art() == nil then
		return
	end
	built = true
	for marker, burrow in burrows do
		burrow.model:Destroy()
		burrows[marker] = build(marker)
	end
end

local function nearest(position: Vector3): Burrow?
	local best, bestDistance = nil, 2.0
	for _, burrow in burrows do
		local offset = burrow.marker.Position - position
		local distance = Vector3.new(offset.X, 0, offset.Z).Magnitude
		if distance < bestDistance then
			best, bestDistance = burrow, distance
		end
	end
	return best
end

-- Sand -------------------------------------------------------------------------

function BurrowArt.puff(at: Vector3, size: number, drift: Vector3, now: number, life: number?)
	local spot = Instance.new("Attachment")
	spot.Position = at -- (in Terrain, at the origin: its position is the world's)
	spot.Parent = Workspace.Terrain
	local gui = Instance.new("BillboardGui")
	gui.LightInfluence = 0
	gui.Size = UDim2.fromScale(size, size)
	local circle = Instance.new("Frame")
	circle.AnchorPoint = Vector2.new(0.5, 0.5)
	circle.Position = UDim2.fromScale(0.5, 0.5)
	circle.Size = UDim2.fromScale(0.4, 0.4)
	circle.BackgroundColor3 = SAND
	circle.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = circle
	local stroke = Instance.new("UIStroke")
	stroke.Color = SAND_EDGE
	stroke.Thickness = 2
	stroke.Parent = circle
	circle.Parent = gui
	gui.Parent = spot
	table.insert(puffs, { spot = spot, circle = circle, born = now, life = life or roll:NextNumber(0.35, 0.55), drift = drift, at = at })
end

-- Out of the hole all at once: a ring of sand thrown up and out.
function BurrowArt.burstOut(hole: Vector3, s: number, now: number)
	for i = 1, 12 do
		local a = (i + roll:NextNumber(-0.3, 0.3)) / 12 * 2 * math.pi
		local out = Vector3.new(math.cos(a), 0, math.sin(a))
		BurrowArt.puff(hole + out * 1.3 * s + Vector3.new(0, 0.3, 0), roll:NextNumber(1.6, 2.6) * s, out * roll:NextNumber(3, 6) + Vector3.new(0, roll:NextNumber(2, 4), 0), now, roll:NextNumber(0.45, 0.7))
	end
	local burrow = nearest(hole)
	if burrow then
		burrow.tremble = 1
	end
end

-- Coming down on the sand.
function BurrowArt.land(at: Vector3, s: number, now: number)
	for i = 1, 6 do
		local a = (i + roll:NextNumber(-0.4, 0.4)) / 6 * 2 * math.pi
		local out = Vector3.new(math.cos(a), 0, math.sin(a))
		BurrowArt.puff(at + out * 2.2 * s + Vector3.new(0, 0.2, 0), roll:NextNumber(1.0, 1.6) * s, out * roll:NextNumber(2, 3.5) + Vector3.new(0, 0.8, 0), now)
	end
end

-- Digging in or climbing out: sand kicked up round the mouth.
function BurrowArt.dig(hole: Vector3, s: number, now: number)
	for i = 1, 7 do
		local a = roll:NextNumber(0, 2 * math.pi)
		local out = Vector3.new(math.cos(a), 0, math.sin(a))
		BurrowArt.puff(hole + out * 1.4 * s + Vector3.new(0, 0.25, 0), roll:NextNumber(0.9, 1.5) * s, out * roll:NextNumber(1.5, 3) + Vector3.new(0, 1.5, 0), now)
	end
end

-- The burrow at `hole` shakes this hard (0..1) this frame, and sand trickles in.
function BurrowArt.tremble(hole: Vector3, amount: number, now: number)
	local burrow = nearest(hole)
	if burrow == nil then
		return
	end
	burrow.tremble = math.max(burrow.tremble, amount)
	if now >= burrow.nextTrickle then
		burrow.nextTrickle = now + TRICKLE_GAP / math.max(amount, 0.3)
		local s = burrow.scale
		local a = roll:NextNumber(0, 2 * math.pi)
		local out = Vector3.new(math.cos(a), 0, math.sin(a))
		BurrowArt.puff(hole + out * 1.5 * s + Vector3.new(0, 0.25 * s, 0), roll:NextNumber(0.5, 0.9) * s, -out * 1.2 + Vector3.new(0, -0.4, 0), now, 0.4)
	end
end

function BurrowArt.update(now: number, dt: number)
	for _, burrow in burrows do
		if burrow.tremble > 0.01 then
			local k = burrow.tremble
			local s = burrow.scale
			place(burrow, CFrame.new(math.sin(now * 47) * 0.05 * s * k, math.abs(math.sin(now * 61)) * 0.03 * s * k, math.cos(now * 53) * 0.05 * s * k))
			burrow.tremble = math.max(0, k - dt * 3)
			burrow.moving = true
		elseif burrow.moving then
			burrow.tremble = 0
			burrow.moving = false
			place(burrow, CFrame.new())
		end
	end
	for i = #puffs, 1, -1 do
		local puff = puffs[i]
		local age = now - puff.born
		if age >= puff.life or age < 0 then
			puff.spot:Destroy()
			table.remove(puffs, i)
		else
			local p = age / puff.life
			local k = if p < 0.25 then 0.4 + 2.4 * p else 1 - (p - 0.25) / 0.75
			puff.circle.Size = UDim2.fromScale(k, k)
			puff.spot.Position = puff.at + puff.drift * age
		end
	end
end

return BurrowArt
