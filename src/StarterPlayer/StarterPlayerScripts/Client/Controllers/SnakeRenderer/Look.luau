--!strict
--[[
	SnakeRenderer.Look: one rattlesnake drawn on this device, posed every
	frame by code, from the Blender pieces (tools/monsters/snake.py;
	ReplicatedStorage.Art.snake once ArtService has loaded them, plain
	blocks of the same sizes until then):

	  Slither  the body follows the trail its root has laid, and the trail
	           weaves from side to side as it moves, so every segment travels
	           the same S-path (a real snake's lateral undulation). Standing
	           still, the body stays where it lay
	  Neck     a curve from the root up to the head: low when calm, reared up
	           in an S when a player is near (`Alert`), drawn back for a bite,
	           coiled back then thrown forward for a lunge
	  Head     the jaw swings open and snaps shut on the bite; the tongue
	           flicks out now and then
	  Rattle   the tail tip lifts and shakes while it is alert or winding up
	  Warning  a red disc where a bite will land, a red strip where a lunge
	           will go, while it winds up; both snap off when it strikes

	Shapes at scale 1 (Snake, SnakeMesh); the kind scales them. Timings are
	the kind's (Shared.Monsters.Snake), so the bite lands where the server
	deals it.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Snake = require(ReplicatedStorage.Shared.Monsters.Snake)
local SnakeMesh = require(ReplicatedStorage.Shared.Tables.SnakeMesh)

local Look = {}

local MESH = SnakeMesh.pieces
local RADIUS = SnakeMesh.radius
local N = Snake.SEGMENTS
local NECK = Snake.NECK
local CHORD = Snake.CHORD
local WAVE = 4.5 -- studs (scale 1) per side-to-side weave
local WEAVE = 0.55 -- studs (scale 1) the weave swings to each side at full speed
local WARN = Color3.fromRGB(255, 72, 48)
local UP = Vector3.new(0, 1, 0)

-- Head poses (base frame, scale 1): where the back of the head is, and which way it looks.
local CALM = { at = Vector3.new(0, 1.0, -2.7), dir = Vector3.new(0, -0.12, -1) }
local ALERT = { at = Vector3.new(0, 3.4, -1.2), dir = Vector3.new(0, -0.35, -1) }
local REAR = { at = Vector3.new(0, 3.9, -0.3), dir = Vector3.new(0, -0.1, -1) }
local STRIKE = { at = Vector3.new(0, 1.2, -3.2), dir = Vector3.new(0, -0.38, -1) }
local COIL = { at = Vector3.new(0, 2.0, -0.2), dir = Vector3.new(0, -0.08, -1) }
local THROWN = { at = Vector3.new(0, 1.2, -3.0), dir = Vector3.new(0, -0.15, -1) }
local SPENT = { at = Vector3.new(0, 0.85, -2.6), dir = Vector3.new(0, -0.15, -1) }
local LIMP = { at = Vector3.new(0, 0.55, -2.6), dir = Vector3.new(0, -0.25, -1) }

export type Look = {
	model: Model,
	root: BasePart,
	kind: Snake.Kind,
	meshes: boolean,
	folder: Model,
	shown: boolean,
	segments: { BasePart },
	head: { { part: BasePart, at: Vector3 } },
	jaw: { { part: BasePart, at: Vector3 } },
	tongue: BasePart,
	rattle: BasePart,
	trail: { Vector3 }, -- newest first: ground points (weave included)
	lastRoot: Vector3?,
	speed: number,
	weave: number, -- current swing (studs)
	phase: number,
	headAt: Vector3, -- smoothed pose (base frame, scale 1)
	headDir: Vector3,
	jawOpen: number,
	alert: number,
	tongueAt: number,
	tongueNext: number,
	warn: BasePart?,
	-- for the controller
	state: string,
}

-- Building -----------------------------------------------------------------

local function art(): Instance?
	local folder = ReplicatedStorage:FindFirstChild("Art")
	return folder and folder:FindFirstChild("snake")
end

function Look.meshesReady(): boolean
	return art() ~= nil
end

local function piece(parent: Instance, name: string, color: Color3): BasePart
	local source = art()
	local template = source and source:FindFirstChild(name)
	local p: BasePart
	if template and template:IsA("MeshPart") then
		p = template:Clone()
	else
		p = Instance.new("Part")
		p.Size = MESH[name].size
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
	end
	p.Name = name
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.Massless = true
	p.Parent = parent
	return p
end

local function flatUnit(v: Vector3, fallback: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-4 then f.Unit else fallback
end

-- A fresh trail: an S lying behind the root.
local function layTrail(look: Look)
	local s = look.kind.scale
	local base = Snake.base(look.root.CFrame, look.kind)
	local back = -flatUnit(base.LookVector, Vector3.new(0, 0, -1))
	local side = Vector3.new(-back.Z, 0, back.X)
	look.trail = {}
	local d = 0
	while d <= (N + 4) * CHORD * s do
		table.insert(look.trail, base.Position + back * d + side * (0.7 * s * math.sin(d / (WAVE * s) * 2 * math.pi)))
		d += 0.3 * s
	end
	look.lastRoot = base.Position
	look.phase = 0
	look.weave = 0
end

function Look.new(model: Model, root: BasePart): Look
	local kind = Snake.kind(model:GetAttribute("Variant") :: string?)
	local colors = kind.colors
	local s = kind.scale
	local folder = Instance.new("Model")
	folder.Name = "Look"

	local segments = {}
	for k = 1, N do
		local spiked = kind.spikes and k >= NECK + 1 and k <= N - 4
		segments[k] = piece(folder, if spiked then "SegmentSpiked" else "Segment", if k % 2 == 0 then colors.band else colors.body)
	end
	local head = {}
	local function headPiece(name: string, color: Color3)
		local p = piece(folder, name, color)
		p.Size = MESH[name].size * s
		table.insert(head, { part = p, at = MESH[name].at * s })
		return p
	end
	headPiece("Head", colors.head)
	headPiece("Fangs", colors.fang)
	local eyes = headPiece("Eyes", kind.eyeGlow)
	eyes.Material = Enum.Material.Neon
	if kind.horns then
		headPiece("Horns", colors.horn)
	end
	local jaw = {}
	for _, item in { { "Jaw", colors.jaw }, { "Mouth", colors.mouth } } do
		local p = piece(folder, item[1], item[2])
		p.Size = MESH[item[1]].size * s
		table.insert(jaw, { part = p, at = MESH[item[1]].at * s })
	end
	local tongue = piece(folder, "Tongue", colors.tongue)
	tongue.Transparency = 1
	local rattle = piece(folder, "Rattle", colors.rattle)
	rattle.Size = MESH.Rattle.size * s

	local look: Look = {
		model = model,
		root = root,
		kind = kind,
		meshes = art() ~= nil,
		folder = folder,
		shown = true,
		segments = segments,
		head = head,
		jaw = jaw,
		tongue = tongue,
		rattle = rattle,
		trail = {},
		lastRoot = nil,
		speed = 0,
		weave = 0,
		phase = 0,
		headAt = CALM.at,
		headDir = CALM.dir.Unit,
		jawOpen = 0,
		alert = 0,
		tongueAt = -10,
		tongueNext = 0,
		warn = nil,
		state = "roam",
	}
	layTrail(look)
	folder.Parent = model
	return look
end

function Look.destroy(look: Look)
	look.folder:Destroy()
	if look.warn then
		look.warn:Destroy()
	end
end

-- The trail -----------------------------------------------------------------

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

-- Poses ---------------------------------------------------------------------

type Want = { at: Vector3, dir: Vector3, jaw: number, rate: number, jawRate: number, rattle: number, weave: boolean }

local function lerpPose(a, b, p: number)
	return { at = a.at:Lerp(b.at, p), dir = a.dir:Lerp(b.dir, p) }
end

local function wanted(look: Look, state: string, t: number): Want
	local kind = look.kind
	local pose = lerpPose(CALM, ALERT, look.alert)
	local want: Want = { at = pose.at, dir = pose.dir, jaw = 0, rate = 5, jawRate = 10, rattle = look.alert, weave = true }
	if state == "bite" then
		local b = kind.bite
		want.rattle = 1
		if t < b.strike then
			want.at, want.dir, want.jaw, want.rate = REAR.at, REAR.dir, 0.5, 12
		elseif t < b.hit then
			want.at, want.dir, want.jaw, want.rate, want.jawRate = STRIKE.at, STRIKE.dir, 1.05, 45, 30
		else
			want.jaw, want.jawRate, want.rate = 0, 40, 6
			if t < b.hit + 0.15 then
				want.at, want.dir = STRIKE.at, STRIKE.dir
			end
		end
	elseif state == "lunge" then
		local l = kind.lunge
		want.weave = false
		if t < l.launch then
			want.at, want.dir, want.jaw, want.rate, want.rattle = COIL.at, COIL.dir, 0.55, 8, 1
		elseif t < l.land then
			want.at, want.dir, want.jaw, want.rate, want.jawRate = THROWN.at, THROWN.dir, 1.1, 30, 30
		else
			want.at, want.dir, want.jaw, want.rate, want.jawRate, want.rattle = SPENT.at, SPENT.dir, 0, 4, 40, 0
		end
	elseif state == "down" then
		want.at, want.dir, want.jaw, want.rate, want.rattle, want.weave = LIMP.at, LIMP.dir, 0.45, 5, 0, false
	end
	return want
end

local function approach(c: number, w: number, r: number, dt: number): number
	return c + (w - c) * (1 - math.exp(-r * dt))
end

local function between(a: Vector3, b: Vector3, up: Vector3): (CFrame, number)
	local length = (b - a).Magnitude
	local dir = if length > 1e-4 then (b - a) / length else Vector3.new(0, 0, -1)
	if math.abs(dir:Dot(up)) > 0.98 then
		up = Vector3.new(1, 0, 0)
	end
	return CFrame.lookAt((a + b) / 2, (a + b) / 2 + dir, up), length
end

local function bezier(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: number): Vector3
	local u = 1 - t
	return p0 * (u * u * u) + p1 * (3 * u * u * t) + p2 * (3 * u * t * t) + p3 * (t * t * t)
end

-- The warning on the ground while it winds up (a disc for a bite, a strip for a lunge).
local function warning(look: Look, fx: Instance, state: string, t: number, base: CFrame)
	local kind = look.kind
	local show = false
	local cf, size
	if state == "bite" and t < kind.bite.hit then
		local p = math.clamp(t / kind.bite.hit, 0.1, 1)
		local point = base:PointToWorldSpace(kind.bite.point)
		local d = kind.bite.radius * 2 * p
		cf = CFrame.new(point.X, base.Y + 0.15, point.Z) * CFrame.Angles(0, 0, math.pi / 2)
		size = Vector3.new(0.12, d, d)
		show = true
	elseif state == "lunge" and t < kind.lunge.launch then
		local l = kind.lunge
		local p = math.clamp(t / l.launch, 0.05, 1)
		local start = base:PointToWorldSpace(Vector3.new(0, 0, l.head.Z * 0.5))
		local length = (l.distance + math.abs(l.head.Z) * 0.5 + l.hitRadius) * p
		local ahead = flatUnit(base.LookVector, Vector3.new(0, 0, -1))
		local mid = start + ahead * (length / 2)
		cf = CFrame.lookAt(Vector3.new(mid.X, base.Y + 0.15, mid.Z), Vector3.new(mid.X, base.Y + 0.15, mid.Z) + ahead)
		size = Vector3.new(l.hitRadius * 2, 0.12, length)
		show = true
	end
	if show then
		local part = look.warn
		if part == nil or (state == "bite") ~= (part.Shape == Enum.PartType.Cylinder) then
			if part then
				part:Destroy()
			end
			part = Instance.new("Part")
			part.Shape = if state == "bite" then Enum.PartType.Cylinder else Enum.PartType.Block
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
		shown.Size = size
		shown.CFrame = cf
	elseif look.warn then
		look.warn:Destroy()
		look.warn = nil
	end
end

-- Every frame -----------------------------------------------------------------

function Look.update(look: Look, now: number, dt: number, fx: Instance)
	local model = look.model
	local kind = look.kind
	local s = kind.scale
	local state = (model:GetAttribute("State") :: string?) or "roam"
	local stateAt = (model:GetAttribute("StateAt") :: number?) or now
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
		layTrail(look)
	end

	local base = Snake.base(look.root.CFrame, kind)
	local here = base.Position
	local ahead = flatUnit(base.LookVector, Vector3.new(0, 0, -1))
	local last = look.lastRoot or here
	local moved = Vector3.new(here.X - last.X, 0, here.Z - last.Z)
	if moved.Magnitude > 40 * s then -- put somewhere new (it came back)
		layTrail(look)
		moved = Vector3.zero
	end
	look.lastRoot = here
	if dt > 0 then
		look.speed = approach(look.speed, moved.Magnitude / dt, 10, dt)
	end

	look.alert = approach(look.alert, if model:GetAttribute("Alert") then 1 else 0, 4, dt)
	local want = wanted(look, state, t)

	-- The weave: swings with the distance travelled, so the trail is an S.
	local swing = if want.weave then WEAVE * s * math.clamp(look.speed / (3 * s), 0, 1) else 0
	look.weave = approach(look.weave, swing, 4, dt)
	look.phase += moved.Magnitude / (WAVE * s) * 2 * math.pi
	local heading = if moved.Magnitude > 1e-4 then moved.Unit else ahead
	local side = Vector3.new(-heading.Z, 0, heading.X)
	local lateral = side * (look.weave * math.sin(look.phase))
	local crumb = here + lateral
	local trail = look.trail
	local step = 0.25 * s
	if #trail >= 2 and (crumb - trail[2]).Magnitude < step then
		trail[1] = crumb
	else
		table.insert(trail, 1, crumb)
	end
	local keep = (N + 4) * CHORD * s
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

	-- The head's pose.
	look.headAt = look.headAt:Lerp(want.at, 1 - math.exp(-want.rate * dt))
	look.headDir = look.headDir:Lerp(want.dir.Unit, 1 - math.exp(-want.rate * dt))
	look.jawOpen = approach(look.jawOpen, want.jaw, want.jawRate, dt)

	-- The spine: joints 0 (the back of the head) to N (the tail tip).
	local joints: { [number]: Vector3 } = {}
	joints[NECK] = crumb + UP * (RADIUS[NECK + 1] * s)
	for k = NECK + 1, N do
		local radius = RADIUS[math.min(k, N)] * s
		joints[k] = along(trail, (k - NECK) * CHORD * s) + UP * radius
	end
	-- Rattle up and shaking.
	local raise = math.max(want.rattle, 0)
	local shake = if raise > 0.05 then math.sin(now * 55) * 0.09 * s * raise else 0
	local tailDir = flatUnit(joints[N] - joints[N - 1], -ahead)
	local tailSide = Vector3.new(-tailDir.Z, 0, tailDir.X)
	joints[N - 2] += UP * (0.3 * s * raise)
	joints[N - 1] += UP * (0.75 * s * raise) + tailSide * shake * 0.5
	joints[N] += UP * (1.3 * s * raise) + tailSide * shake

	-- The neck: a curve from the root up to the back of the head.
	local headBase = base:PointToWorldSpace(look.headAt * s) + lateral
	local headDir = base:VectorToWorldSpace(look.headDir).Unit
	local rise = math.clamp(look.headAt.Y * 0.7, 0.2, 2.6) * s
	local p0 = joints[NECK]
	local p1 = p0 + UP * rise + ahead * (0.2 * s)
	local p2 = headBase - headDir * (1.0 * s) - UP * (0.2 * s)
	for k = 0, NECK - 1 do
		joints[k] = bezier(p0, p1, p2, headBase, 1 - k / NECK)
	end

	local parts: { BasePart } = {}
	local frames: { CFrame } = {}
	for k = 1, N do
		local segment = look.segments[k]
		local mesh = MESH[segment.Name]
		local cf, length = between(joints[k - 1], joints[k], UP)
		local r = RADIUS[k] * s
		local stretch = length / ((mesh.chord or 1) * s)
		segment.Size = Vector3.new(mesh.size.X * r, mesh.size.Y * r, mesh.size.Z * s * stretch)
		table.insert(parts, segment)
		table.insert(frames, cf * CFrame.new(mesh.at.X * r, mesh.at.Y * r, mesh.at.Z * s * stretch))
	end

	local headCF = CFrame.lookAt(headBase, headBase + headDir, if math.abs(headDir.Y) > 0.98 then ahead else UP)
	for _, item in look.head do
		table.insert(parts, item.part)
		table.insert(frames, headCF * CFrame.new(item.at))
	end
	local hinge = headCF * CFrame.new(0, -0.16 * s, 0) * CFrame.Angles(-look.jawOpen, 0, 0)
	for _, item in look.jaw do
		table.insert(parts, item.part)
		table.insert(frames, hinge * CFrame.new(item.at))
	end

	-- The tongue: out and back now and then while it slithers about.
	if state == "roam" and now >= look.tongueNext then
		look.tongueAt = now
		look.tongueNext = now + 1.5 + math.random() * 2.5
	end
	local flick = math.clamp((now - look.tongueAt) / 0.4, 0, 1)
	local out = if flick > 0 and flick < 1 then math.sin(flick * math.pi) else 0
	if out > 0.05 and look.jawOpen < 0.3 then
		local mesh = MESH.Tongue
		look.tongue.Transparency = 0
		look.tongue.Size = Vector3.new(mesh.size.X * s, mesh.size.Y * s, mesh.size.Z * s * out)
		table.insert(parts, look.tongue)
		table.insert(frames, headCF * CFrame.new(0, -0.13 * s, -(SnakeMesh.headLength - 0.25) * s) * CFrame.Angles(-0.12, 0, 0) * CFrame.new(mesh.at.X * s, mesh.at.Y * s, mesh.at.Z * s * out))
	else
		look.tongue.Transparency = 1
	end

	local rattleDir = (joints[N] - joints[N - 1])
	rattleDir = if rattleDir.Magnitude > 1e-4 then rattleDir.Unit else -ahead
	table.insert(parts, look.rattle)
	table.insert(frames, CFrame.lookAt(joints[N], joints[N] + rattleDir, if math.abs(rattleDir.Y) > 0.98 then ahead else UP) * CFrame.new(MESH.Rattle.at * s))

	Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	warning(look, fx, state, t, base)
end

return Look
