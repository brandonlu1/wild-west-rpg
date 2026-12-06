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
	  Sand      soft dust (SmokeController.SmokeFx): a burst out of a hole, a
	            landing, digging in.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local TarantulaMesh = require(ReplicatedStorage.Shared.Tables.TarantulaMesh)
local SmokeFx = require(script.Parent.Parent.SmokeController.SmokeFx)

local BurrowArt = {}

local MESH = TarantulaMesh.pieces
local PIECES = { "BurrowMound", "BurrowSilk", "BurrowHole" }
local WHITE = Color3.new(1, 1, 1)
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

local burrows: { [BasePart]: Burrow } = {}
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

-- The sand is soft dust (SmokeController.SmokeFx; it was flat outlined discs
-- until the user found the smoke "SUPER cartoony", 2026-12-06).
local BURST_RING = 1.3 -- studs out from the hole (x the tarantula's scale) the burst's dust starts
local LAND_RING = 1.1
local DIG_SPREAD = 1.4

-- Out of the hole all at once: sand thrown up and rolling out all round.
function BurrowArt.burstOut(hole: Vector3, s: number, _now: number)
	SmokeFx.burst("ground", hole, { radius = BURST_RING * s, scale = s, count = 12 })
	SmokeFx.burst("rising", hole, { radius = BURST_RING * s, scale = s, count = 5 })
	local burrow = nearest(hole)
	if burrow then
		burrow.tremble = 1
	end
end

-- Coming down on the sand.
function BurrowArt.land(at: Vector3, s: number, _now: number)
	SmokeFx.burst("ground", at, { radius = LAND_RING * s, scale = 0.7 * s, count = 6 })
end

-- Digging in or climbing out: sand kicked up round the mouth.
function BurrowArt.dig(hole: Vector3, s: number, _now: number)
	SmokeFx.burst("puff", hole, { radius = DIG_SPREAD * s, scale = 0.6 * s, count = 4 })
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
		SmokeFx.burst("puff", hole + out * 1.5 * s, { count = 1, scale = 0.3 * s })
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
end

return BurrowArt
