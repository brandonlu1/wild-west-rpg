--!strict
--[[
	SnakeRenderer.Look: one rattlesnake drawn on this device. The Blender
	snake (tools/monsters/snake.py; Tables.SnakeMesh; ReplicatedStorage.Art
	.snake once ArtService has loaded it): ONE skinned body (user,
	2026-12-01: "more like rattle snake monsters instead of caterpillars")
	whose bones this lays along the spine every frame, its skin painted over
	the kind's colour, plus rigid pieces on the bones. Nothing is drawn until
	the art has loaded. The skin is shiny (opaque Glass) and the inside of the
	mouth matte (Plaster: the Palate and Mouth pieces, and the tongue).

	  Slither  the body follows the trail its root has laid, and the trail
	           weaves from side to side as it moves, so every part of it
	           travels the same S-path (a real snake's lateral undulation).
	           Standing still, the body stays where it lay
	  Neck     a curve from the root up to the head: low when calm, reared up
	           in an S when a player is near (`Alert`), drawn back for a bite,
	           coiled back then thrown forward for a lunge
	  Head     the jaw gapes and snaps shut on the bite; the fangs fold flat
	           while the mouth is shut and swing down as it opens; the tongue
	           flicks out now and then
	  Coil     still, the body winds into a flat spiral round the neck: its
	           idle pose (user 2026-12-01: "make the default idle pose
	           animation for the snakes to be coiled up"). Calm, a rattlesnake
	           rests its head low on the coil and the Giant holds its head up,
	           slowly looking about (`headUp`, user 2026-12-02); alert, it rears up from the middle (a
	           rattlesnake's defensive coil). It bites, strikes and spits from
	           the coil and uncoils to move. The spiral keeps the facing it
	           had when it formed
	  Strike   the lunge: the body EXTENDS toward the target, the snake does
	           not travel. The front slides out along the strike line and the
	           rest pays out along its own path (the coil unwinds into the
	           strike), then it draws back (Snake.lungeExtend)
	  Rattle   the tail tip lifts and shakes while it is alert or winding up
	  Spit     rears up high with its head tipped back and its jaws opening
	           while a glob of venom swells in its mouth, snaps its head
	           forward and the glob arcs out (two droplets trailing), pointed
	           along its flight and stretched by its speed, squashing as it
	           lands on `SpitTo`: a splash crown bursts up and droplets fly
	           out, fading, then a puddle spreads, sits while it burns
	           (`PuddleUntil`) and fades away (the user asked for the fade).
	           Only the Giant spits (Snake `spits`). Drawn anime-style (user
	           2026-12-02: "more anime-like instead of cartoony 3D. like
	           genshin impact ... dont make it glossy, make it matte
	           textured"): the meshes carry flat cel bands and painted gleams,
	           the parts are Fabric (matte, a fine grain; SmoothPlastic shone)
	           and a Highlight draws a dark outline round the venom
	  Warning  a red disc where a bite will land, a red strip where a lunge
	           will go, a red disc where a spit will land, while it winds up;
	           all snap off when it strikes

	Bones go through Bone.Transform with Body and RootPart welded (measured:
	the mesh only follows Transform, and only as one assembly). Timings are
	the kind's (Shared.Monsters.Snake), so the bite lands where the server
	deals it.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Snake = require(ReplicatedStorage.Shared.Monsters.Snake)
local SnakeMesh = require(ReplicatedStorage.Shared.Tables.SnakeMesh)

local Look = {}

local N = Snake.SEGMENTS
local NECK = Snake.NECK
local CHORD = Snake.CHORD
-- The weave. It was 4.5 studs a wave and 0.55 a side: that bends the path
-- tighter (radius ~0.9) than the body is thick, so the skin folded into
-- itself on every curve and the snake looked bunched up and small (user
-- 2026-12-01: "the snake slithers overlap with itself so it looks really
-- small"). Now the tightest bend of the weave is ~2.9 body radii.
local WAVE = 10 -- studs (scale 1) per side-to-side weave
local WEAVE = 0.9 -- studs (scale 1) the weave swings to each side at full speed
-- The path is never bent tighter than BEND_RADIUS times the thickest body
-- radius, and the body leaves the back of the head within FIRST_TURN of
-- straight back: a sharp turn or a sideways step used to fold the trail
-- back over itself.
local BEND_RADIUS = 2.4
local FIRST_TURN = math.rad(70)
local WARN = Color3.fromRGB(255, 72, 48)
local UP = Vector3.new(0, 1, 0)
local BELLY = 0.8 -- the spine sits this many radii above the ground
local HINGED = { Jaw = true, Mouth = true }
local ART_KEY = { snake = "snake", giant = "giantsnake" }
local TURN_RATE = 6 -- radians/s: the head end turns toward the root's heading this fast at most
local ROLL_RATE = 5 -- radians/s: a body bone rolls back toward "back up" this fast at most
local BONE_ORDER = { "Seg1", "Head" }
for k = 2, N do
	table.insert(BONE_ORDER, "Seg" .. k)
end

-- Head poses (base frame, scale 1): where the back of the head is, and which way it looks.
local CALM = { at = Vector3.new(0, 1.0, -2.7), dir = Vector3.new(0, -0.12, -1) }
local ALERT = { at = Vector3.new(0, 3.4, -1.2), dir = Vector3.new(0, -0.35, -1) }
local REAR = { at = Vector3.new(0, 3.9, -0.3), dir = Vector3.new(0, -0.1, -1) }
local STRIKE = { at = Vector3.new(0, 1.2, -3.2), dir = Vector3.new(0, -0.38, -1) }
local COIL = { at = Vector3.new(0, 2.0, -0.2), dir = Vector3.new(0, -0.08, -1) }
local THROWN = { at = Vector3.new(0, 1.2, -3.0), dir = Vector3.new(0, -0.15, -1) }
local SPENT = { at = Vector3.new(0, 0.85, -2.6), dir = Vector3.new(0, -0.15, -1) }
local LIMP = { at = Vector3.new(0, 0.55, -2.6), dir = Vector3.new(0, -0.25, -1) }
local SPIT_DRAW = { at = Vector3.new(0, 4.4, 0.5), dir = Vector3.new(0, 0.35, -1) } -- reared high, nose up
local SPIT_SNAP = { at = Vector3.new(0, 3.4, -1.9), dir = Vector3.new(0, -0.3, -1) } -- the head thrown forward
-- Venom (flat colours, like the Brands' effects).
local VENOM = Color3.fromRGB(150, 235, 70)
local VENOM_DARK = Color3.fromRGB(68, 138, 40)
local VENOM_LINE = Color3.fromRGB(20, 50, 34) -- the ink outline
local VENOM_MATERIAL = Enum.Material.Fabric -- matte with a fine grain (user: "dont make it glossy, make it matte textured")
local GLOB = 1.3 -- the glob's width (scale 1): big enough to read and dodge from across the pit
local SPLASH_FOR = 0.55 -- seconds the splash shows (it fades out over most of it)
-- The venom meshes carry their own colours (mesh vertex colours): left white.
local VENOM_PAINTED = true
local COIL_R0 = 1.3 -- studs (scale 1): the spiral's first loop round the neck
local COIL_SPEED = 1.5 -- studs/s (scale 1): slower than this, a snake coils
local COIL_TIME = 1.0 -- seconds to coil up or unwind
local REST = { at = Vector3.new(0, 1.45, -1.5), dir = Vector3.new(0, -0.18, -1) } -- calm and coiled: the head rests on the coil
local REST_UP = { at = Vector3.new(0, 3.0, -0.9), dir = Vector3.new(0, -0.28, -1) } -- the Boss's idle: coiled, head held up, looking about

-- The defensive coil: `count` points (base frame, scale 1, ground level) along
-- a flat spiral round the neck's base, CHORD apart along the curve; loops sit
-- further apart than the body is wide, so they never touch. Same numbers as
-- tools/monsters/snake.py coil_path (its preview renders this coil).
local function coilPoints(radius: { number }, count: number): { Vector3 }
	local widest = 0
	for _, r in radius do
		widest = math.max(widest, r)
	end
	local pitch = 2.6 * widest + 0.12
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

type Rigid = { part: BasePart, bone: string, offset: CFrame, name: string }

export type Look = {
	model: Model,
	root: BasePart,
	kind: Snake.Kind,
	mesh: any, -- SnakeMesh[kind.body]
	radius: { number },
	widest: number, -- the thickest body radius (scale 1)
	yaw: number,
	meshes: boolean,
	folder: Model,
	shown: boolean,
	rootPart: BasePart?,
	bones: { [string]: Bone },
	restRot: { [string]: CFrame },
	boneRot: { [string]: CFrame }, -- each body bone's world rotation last frame
	rigid: { Rigid },
	hingeInHead: Vector3,
	fangRootInHead: Vector3,
	acrossHead: Vector3,
	tongue: Rigid?,
	tongueRoot: CFrame, -- in the head bone's frame: where the tongue leaves the mouth
	tongueSize: Vector3,
	trail: { Vector3 }, -- newest first: ground points (weave included)
	lastRoot: Vector3?,
	speed: number,
	weave: number, -- current swing (studs)
	phase: number,
	headAt: Vector3, -- smoothed pose (base frame, scale 1)
	headDir: Vector3,
	jawOpen: number,
	alert: number,
	extend: number, -- studs the strike reaches out right now
	coil: number, -- 0 slithering .. 1 coiled (eased)
	coilT: number, -- the coil's clock, 0..1, linear
	coilYaw: number, -- the coil's facing, kept from when it formed
	coilPoints: { Vector3 }, -- joints NECK+1..N when coiled (base frame, scale 1)
	tongueAt: number,
	tongueNext: number,
	warn: BasePart?,
	venom: Venom?, -- the spit's parts, made the first time it spits
	-- for the controller
	state: string,
}

type Venom = {
	holder: Model, -- every piece, outlined by `line`
	line: Highlight?,
	glob: BasePart,
	drops: { BasePart }, -- trail the glob in the air
	ring: BasePart, -- the splash ring
	splash: { BasePart }, -- droplets thrown up by the splash
	puddle: BasePart,
	rim: BasePart,
	from: Vector3?, -- where the glob left the mouth (this spit)
	splashFor: number?, -- the StateAt of the spit whose splash is showing
	splashAt: number, -- when it landed
	splashPoint: Vector3,
	turn: number, -- the splash and puddle's turn about the vertical (this spit)
}

-- Building -----------------------------------------------------------------

local function art(body: string): Instance?
	local folder = ReplicatedStorage:FindFirstChild("Art")
	return folder and folder:FindFirstChild(ART_KEY[body] or "snake")
end

function Look.meshesReady(): boolean
	return art("snake") ~= nil and art("giant") ~= nil
end

local function flatUnit(v: Vector3, fallback: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-4 then f.Unit else fallback
end

-- Shiny skin, matte mouth (user, 2026-12-03: "make the snakes shiny except
-- the inside of the mouthes"). Glass, fully opaque, catches the sky like wet
-- scales; SmoothPlastic only had a soft sheen under the game's lighting and
-- Reflectance greyed the colours (compared side by side in Studio). Opaque
-- Glass doesn't refract, so it draws like any other part. The mouth's lining
-- (Palate, the floor in Mouth) and the tongue are matte Plaster.
local SKIN = Enum.Material.Glass
local MATTE: { [string]: boolean } = { Palate = true, Mouth = true, Tongue = true }

local function dress(p: BasePart, color: Color3)
	p.Color = color
	p.Material = SKIN
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.Massless = true
end

-- Painted meshes (the v4 skin, jaw and fangs) carry their own colours as mesh
-- vertex colours, which the part's Color multiplies: those stay white.
local PAINTED = Color3.new(1, 1, 1)

local function roleColor(kind: Snake.Kind, role: string): Color3
	if role == "eye" then
		return kind.eyeGlow
	elseif role == "paint" then
		return PAINTED
	end
	return kind.colors[role] or kind.colors.body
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
		table.insert(look.trail, base.Position + back * d + side * (0.7 * s * look.kind.weave * math.sin(d / (WAVE * s * look.kind.weave) * 2 * math.pi)))
		d += 0.3 * s
	end
	look.lastRoot = base.Position
	look.phase = 0
	look.weave = 0
end

function Look.new(model: Model, root: BasePart): Look
	local kind = Snake.kind(model:GetAttribute("Variant") :: string?)
	local s = kind.scale
	local folder = Instance.new("Model")
	folder.Name = "Look"
	Instance.new("AnimationController").Parent = folder -- skinned meshes deform under one

	local mesh = (SnakeMesh :: any)[kind.body] or (SnakeMesh :: any).snake
	local facing = root.CFrame.LookVector
	local widest = 0
	for _, r in mesh.radius do
		widest = math.max(widest, r)
	end
	local look: Look = {
		model = model,
		root = root,
		kind = kind,
		mesh = mesh,
		radius = mesh.radius,
		widest = widest,
		yaw = math.atan2(-facing.X, -facing.Z),
		meshes = false,
		folder = folder,
		shown = true,
		rootPart = nil,
		bones = {},
		restRot = {},
		boneRot = {},
		rigid = {},
		hingeInHead = Vector3.zero,
		fangRootInHead = Vector3.zero,
		acrossHead = Vector3.new(1, 0, 0),
		tongue = nil,
		tongueRoot = CFrame.new(),
		tongueSize = Vector3.one,
		trail = {},
		lastRoot = nil,
		speed = 0,
		weave = 0,
		phase = 0,
		headAt = CALM.at,
		headDir = CALM.dir.Unit,
		jawOpen = 0,
		alert = 0,
		extend = 0,
		coil = 0,
		coilT = 0,
		coilYaw = 0,
		coilPoints = coilPoints(mesh.radius, N - NECK),
		tongueAt = -10,
		tongueNext = 0,
		warn = nil,
		venom = nil,
		state = "roam",
	}

	local source = art(kind.body)
	local template = source and source:FindFirstChild("Body")
	local rootTemplate = source and source:FindFirstChild("RootPart")
	if template and template:IsA("MeshPart") and rootTemplate and rootTemplate:IsA("BasePart") then
		look.meshes = true
		local body = template:Clone()
		dress(body, if mesh.painted then PAINTED else kind.colors.body)
		body.Size = template.Size * s
		local rootPart = rootTemplate:Clone()
		dress(rootPart, kind.colors.body)
		rootPart.Material = Enum.Material.SmoothPlastic -- invisible: no glass on it
		rootPart.Transparency = 1
		rootPart.CastShadow = false
		rootPart.Size = Vector3.new(0.2, 0.2, 0.2)
		look.rootPart = rootPart
		for _, item in rootPart:GetDescendants() do
			if item:IsA("Bone") then
				look.bones[item.Name] = item
				item.CFrame = CFrame.new(item.CFrame.Position * s) * item.CFrame.Rotation -- Size scaling leaves bone offsets alone
			end
		end
		for _, item in rootTemplate:GetDescendants() do
			if item:IsA("Bone") then
				look.restRot[item.Name] = rootTemplate.CFrame:ToObjectSpace(item.WorldCFrame).Rotation
			end
		end
		body.CFrame = rootPart.CFrame * CFrame.new(rootTemplate.CFrame:PointToObjectSpace(template.Position) * s)
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = rootPart
		weld.Part1 = body
		weld.Parent = body
		rootPart.Parent = folder
		body.Parent = folder

		local headBone = rootTemplate:FindFirstChild("Head", true) :: Bone?
		local headRest = rootTemplate.CFrame:ToObjectSpace(if headBone then headBone.WorldCFrame else CFrame.new())
		look.hingeInHead = headRest:PointToObjectSpace(mesh.hinge)
		look.fangRootInHead = headRest:PointToObjectSpace(mesh.fangRoot)
		look.acrossHead = headRest:VectorToObjectSpace(Vector3.new(1, 0, 0))
		look.tongueRoot = headRest:ToObjectSpace(CFrame.new(mesh.mouthTip))
		for name, info in mesh.rigid do
			local partTemplate = (source :: Instance):FindFirstChild(name)
			local boneTemplate = rootTemplate:FindFirstChild(info.bone, true) :: Bone?
			if partTemplate and partTemplate:IsA("MeshPart") and boneTemplate then
				local p = partTemplate:Clone()
				dress(p, roleColor(kind, info.role))
				p.Size = partTemplate.Size * s
				if info.role == "eye" then
					p.Material = Enum.Material.Neon
				elseif MATTE[name] then
					p.Material = Enum.Material.Plaster
				end
				p.Parent = folder
				local item: Rigid = {
					part = p,
					bone = info.bone,
					offset = boneTemplate.WorldCFrame:ToObjectSpace(partTemplate.CFrame),
					name = name,
				}
				if name == "Tongue" then
					look.tongue = item
					look.tongueSize = partTemplate.Size * s
					p.Transparency = 1
				else
					table.insert(look.rigid, item)
				end
			end
		end
	end
	layTrail(look)
	folder.Parent = model
	return look
end

local function destroyVenom(look: Look)
	local v = look.venom
	if v then
		v.holder:Destroy()
		look.venom = nil
	end
end

function Look.destroy(look: Look)
	look.folder:Destroy()
	if look.warn then
		look.warn:Destroy()
	end
	destroyVenom(look)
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

-- No folds: walk the path back from the root a joint at a time; wherever it
-- turns sharper than the body can bend, swing the rest of the path round
-- the vertical (rigidly, so its length and its S survive) to the sharpest
-- bend allowed, then swing it back joint by joint, as fast as the bend
-- allows, to the way it lay. So a snake turning on the spot curls its
-- front round and leaves the rest of its body where it was, instead of
-- sweeping it round like a stick. The trail keeps the fix, so the body
-- never refolds.
local function straighten(look: Look, ahead: Vector3, s: number)
	local trail = look.trail
	local c = CHORD * s
	local maxTurn = CHORD / (BEND_RADIUS * look.widest)
	local prev = -ahead
	local swung = 0 -- radians (about UP) the rest of the path is turned from where it lay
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

-- Poses ---------------------------------------------------------------------

type Want = { at: Vector3, dir: Vector3, jaw: number, rate: number, jawRate: number, rattle: number, weave: boolean }

local function lerpPose(a, b, p: number)
	return { at = a.at:Lerp(b.at, p), dir = a.dir:Lerp(b.dir, p) }
end

local function wanted(look: Look, state: string, t: number): Want
	local kind = look.kind
	local rest = REST
	if kind.headUp then
		-- Head up, slowly looking about (eased out as it rears up alert).
		local glance = os.clock()
		rest = {
			at = REST_UP.at + Vector3.new(math.sin(glance * 0.45) * 0.35, math.sin(glance * 0.8) * 0.08, 0),
			dir = REST_UP.dir + Vector3.new(math.sin(glance * 0.45 + 0.6) * 0.45, 0, 0),
		}
	end
	local pose = lerpPose(lerpPose(CALM, rest, look.coil), ALERT, look.alert)
	local want: Want = { at = pose.at, dir = pose.dir, jaw = 0, rate = 5, jawRate = 10, rattle = look.alert, weave = true }
	if state == "bite" then
		local b = kind.bite
		want.rattle = 1
		if t < b.strike then
			want.at, want.dir, want.jaw, want.rate = REAR.at, REAR.dir, 0.5, 12
		elseif t < b.hit then
			want.at, want.dir, want.jaw, want.rate, want.jawRate = STRIKE.at, STRIKE.dir, 1.2, 45, 30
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
			want.at, want.dir, want.jaw, want.rate, want.rattle = COIL.at, COIL.dir, 0.6, 8, 1
		elseif t < l.land then
			want.at, want.dir, want.jaw, want.rate, want.jawRate = THROWN.at, THROWN.dir, 1.25, 30, 30
		else
			want.at, want.dir, want.jaw, want.rate, want.jawRate, want.rattle = SPENT.at, SPENT.dir, 0, 4, 40, 0
		end
	elseif state == "spit" then
		local sp = kind.spit
		want.rattle, want.weave = 1, false
		if t < sp.spit then
			-- Rearing back, the jaws opening as the venom swells.
			want.at, want.dir, want.rate = SPIT_DRAW.at, SPIT_DRAW.dir, 9
			want.jaw, want.jawRate = 0.2 + 0.8 * math.clamp(t / sp.spit, 0, 1), 12
		elseif t < sp.spit + 0.3 then
			want.at, want.dir, want.jaw, want.rate, want.jawRate = SPIT_SNAP.at, SPIT_SNAP.dir, 1.3, 40, 40
		else
			want.jaw, want.jawRate, want.rate = 0, 20, 5
		end
	elseif state == "down" then
		want.at, want.dir, want.jaw, want.rate, want.rattle, want.weave = LIMP.at, LIMP.dir, 0.45, 5, 0, false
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
	elseif state == "spit" and t < kind.spit.spit + kind.spit.flight and typeof(look.model:GetAttribute("SpitTo")) == "Vector3" then
		local sp = kind.spit
		local point = look.model:GetAttribute("SpitTo") :: Vector3
		local d = sp.radius * 2 * math.clamp(t / sp.turnUntil, 0.15, 1)
		cf = CFrame.new(point.X, point.Y + 0.15, point.Z) * CFrame.Angles(0, 0, math.pi / 2)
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
		local round = state ~= "lunge"
		if part == nil or round ~= (part.Shape == Enum.PartType.Cylinder) then
			if part then
				part:Destroy()
			end
			part = Instance.new("Part")
			part.Shape = if round then Enum.PartType.Cylinder else Enum.PartType.Block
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

-- Venom ---------------------------------------------------------------------
-- The Blender venom (tools/vfx/venom.py, ReplicatedStorage.Art.venom: Blob,
-- Drop, Splash, Splat; long axis along Z, tail toward +Z) once it has
-- loaded; plain balls and discs until then (user 2026-12-02: "a blob of
-- venom, it will stretch when it is in the air, and it will have an impact
-- splash when it hit the ground, and then fade away").

local function venomPart(fx: Instance, meshName: string?, shape: Enum.PartType, color: Color3): BasePart
	local art = ReplicatedStorage:FindFirstChild("Art")
	local set = art and art:FindFirstChild("venom")
	local template = if meshName and set then set:FindFirstChild(meshName) else nil
	local part: BasePart
	if template and template:IsA("MeshPart") then
		local mesh = template:Clone()
		mesh:SetAttribute("Unit", template.Size / math.max(template.Size.X, template.Size.Y, template.Size.Z))
		-- (painted: white, or the part colour dims the mesh's own colours)
		mesh.Color = if VENOM_PAINTED then Color3.new(1, 1, 1) else color
		mesh.Material = VENOM_MATERIAL
		part = mesh
	else
		local ball = Instance.new("Part")
		ball.Shape = shape
		ball.Color = color
		ball.Material = VENOM_MATERIAL
		part = ball
	end
	part.Transparency = 1
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Parent = fx
	return part
end

-- Size a venom piece: `width` studs at its widest, stretched `along` times
-- along its long axis (Z) and `across` times the other ways.
local function sizeVenom(part: BasePart, width: number, along: number, across: number)
	local unit = part:GetAttribute("Unit")
	if typeof(unit) == "Vector3" then
		part.Size = Vector3.new(unit.X * width * across, unit.Y * width * across, unit.Z * width * along)
	elseif part.Shape == Enum.PartType.Cylinder then
		part.Size = Vector3.new(width * 0.06 * along, width * across, width * across)
	else
		part.Size = Vector3.new(width * across, width * across, width * along)
	end
end

-- A flat piece (splash, puddle) lying on the ground at `at`.
local function lieOnGround(part: BasePart, at: Vector3, turn: number): CFrame
	if part:GetAttribute("Unit") then
		return CFrame.new(at + Vector3.new(0, part.Size.Y * 0.5, 0)) * CFrame.Angles(0, turn, 0)
	end
	return CFrame.new(at + Vector3.new(0, part.Size.X * 0.5, 0)) * CFrame.Angles(0, 0, math.pi / 2)
end

-- Pointing a flying piece along `velocity` (its tail trails).
local function pointAlong(at: Vector3, velocity: Vector3): CFrame
	if velocity.Magnitude < 1e-3 then
		return CFrame.new(at)
	end
	local up = if math.abs(velocity.Unit.Y) > 0.98 then Vector3.new(1, 0, 0) else UP
	return CFrame.lookAt(at, at + velocity, up)
end

local function makeVenom(fx: Instance): Venom
	local holder = Instance.new("Model")
	holder.Name = "Venom"
	holder.Parent = fx
	fx = holder
	local drops, splash = {}, {}
	for _ = 1, 2 do
		table.insert(drops, venomPart(fx, "Drop", Enum.PartType.Ball, VENOM))
	end
	for _ = 1, 7 do
		table.insert(splash, venomPart(fx, "Drop", Enum.PartType.Ball, VENOM))
	end
	local glob = venomPart(fx, "Blob", Enum.PartType.Ball, VENOM)
	glob.CastShadow = true
	-- The ink line round it all (screen-space, crisp at any distance).
	local line = Instance.new("Highlight")
	line.FillTransparency = 1
	line.OutlineColor = VENOM_LINE
	line.OutlineTransparency = 1
	line.DepthMode = Enum.HighlightDepthMode.Occluded
	line.Adornee = holder
	line.Parent = holder
	return {
		holder = holder,
		line = line,
		glob = glob,
		drops = drops,
		ring = venomPart(fx, "Splash", Enum.PartType.Cylinder, VENOM),
		splash = splash,
		puddle = venomPart(fx, "Splat", Enum.PartType.Cylinder, VENOM),
		rim = venomPart(fx, nil, Enum.PartType.Cylinder, VENOM_DARK),
		from = nil,
		splashFor = nil,
		splashAt = -10,
		splashPoint = Vector3.zero,
		turn = 0,
	}
end

-- The glob in the mouth and in the air, the splash, the puddle. `mouth` is
-- where the glob leaves (nil before the head is placed).
local function venom(look: Look, fx: Instance, state: string, t: number, now: number, mouth: Vector3?)
	local kind = look.kind
	local sp = kind.spit
	local s = kind.scale
	local model = look.model
	local to = model:GetAttribute("SpitTo")
	local puddleAt = model:GetAttribute("PuddleAt")
	local puddleUntil = model:GetAttribute("PuddleUntil")
	local spitting = state == "spit" and typeof(to) == "Vector3"
	local puddling = typeof(puddleAt) == "Vector3" and typeof(puddleUntil) == "number" and now < puddleUntil
	local made = look.venom
	if made == nil then
		if not spitting and not puddling then
			return
		end
		made = makeVenom(fx)
		look.venom = made
	end
	local v = made :: Venom
	local stateAt = model:GetAttribute("StateAt")
	local glob = GLOB * s
	local jiggle = math.sin(now * 26) * 0.07

	-- The glob: swelling in the mouth, then flying, stretched by its speed.
	v.glob.Transparency = 1
	for _, drop in v.drops do
		drop.Transparency = 1
	end
	if spitting and mouth and t < sp.spit then
		v.from = nil
		local swell = math.clamp((t - sp.spit * 0.3) / (sp.spit * 0.7), 0, 1)
		if swell > 0 then
			v.glob.Transparency = 0
			sizeVenom(v.glob, glob * (0.3 + 0.7 * swell), 1 + jiggle, 1 - jiggle * 0.5)
			v.glob.CFrame = pointAlong(mouth :: Vector3, model:GetPivot().LookVector)
		end
	elseif spitting and t >= sp.spit and t < sp.spit + sp.flight then
		local target = to :: Vector3
		local from = v.from or mouth or target
		v.from = from
		local across = Vector3.new(target.X - from.X, 0, target.Z - from.Z).Magnitude
		local arc = 1.5 * s + across * 0.18
		local landing = target + UP * (glob * 0.3)
		local function at(u: number): Vector3
			u = math.clamp(u, 0, 1)
			return from:Lerp(landing, u) + UP * (arc * 4 * u * (1 - u))
		end
		local function velocity(u: number): Vector3
			u = math.clamp(u, 0, 1)
			return ((landing - from) + UP * (arc * (4 - 8 * u))) / sp.flight
		end
		local u = (t - sp.spit) / sp.flight
		local vel = velocity(u)
		-- Stretched along its flight the faster it goes (thinner as it
		-- stretches), wobbling, squashed flat as it comes down.
		local stretch = 1 + math.clamp(vel.Magnitude / (34 * s), 0, 1) * 0.9 + jiggle
		local squash = math.clamp((u - 0.88) / 0.12, 0, 1)
		v.glob.Transparency = 0
		sizeVenom(v.glob, glob, stretch * (1 - 0.45 * squash), (1 / math.sqrt(stretch)) * (1 + 0.4 * squash))
		v.glob.CFrame = pointAlong(at(u), vel)
		for i, drop in v.drops do
			local lag = u - 0.09 * i
			if lag > 0 then
				drop.Transparency = 0
				sizeVenom(drop, glob * (0.45 - 0.1 * i), stretch * 1.2, 1 / math.sqrt(stretch * 1.2))
				drop.CFrame = pointAlong(at(lag), velocity(lag))
			end
		end
	else
		v.from = nil
	end

	-- The splash, once per spit, when it lands: a crown bursts up, droplets
	-- fly out, and it all fades.
	if spitting and t >= sp.spit + sp.flight and v.splashFor ~= stateAt then
		v.splashFor = stateAt
		v.splashAt = now
		v.splashPoint = to :: Vector3
		-- The splash sprays on the way the glob was going (its -Z).
		local going = (to :: Vector3) - model:GetPivot().Position
		v.turn = math.atan2(-going.X, -going.Z)
	end
	local since = now - v.splashAt
	local splashing = since >= 0 and since < SPLASH_FOR
	if splashing then
		local p = since / SPLASH_FOR
		local point = v.splashPoint
		local burst = 1 - (1 - math.clamp(p / 0.3, 0, 1)) ^ 3
		local fade = math.clamp((p - 0.3) / 0.7, 0, 1)
		local width = sp.radius * 2 * (0.45 + 0.6 * burst)
		local unit = v.ring:GetAttribute("Unit")
		if typeof(unit) == "Vector3" then
			-- The crown: up fast, then sinking back as it fades.
			local tall = (0.4 + 0.9 * burst) * (1 - 0.6 * fade)
			v.ring.Size = Vector3.new(unit.X * width, unit.Y * width * tall, unit.Z * width)
		else
			sizeVenom(v.ring, width, 1, 1)
		end
		v.ring.CFrame = lieOnGround(v.ring, point, v.turn)
		v.ring.Transparency = 0.05 + 0.95 * fade
		for i, drop in v.splash do
			local angle = (i / #v.splash) * 2 * math.pi + v.turn
			local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
			local reach = sp.radius * (0.7 + 0.25 * math.sin(i * 2.3))
			local height = (2.4 + 0.6 * math.cos(i * 1.7)) * s
			local q = math.clamp(p * 1.15, 0, 1)
			local at = point + out * (reach * q) + UP * (height * 4 * q * (1 - q) + 0.2)
			local vel = out * reach + UP * (height * (4 - 8 * q))
			drop.Transparency = 0.05 + 0.95 * fade
			sizeVenom(drop, glob * 0.38, 1.5, 0.75)
			drop.CFrame = pointAlong(at, vel)
		end
	else
		v.ring.Transparency = 1
		for _, drop in v.splash do
			drop.Transparency = 1
		end
	end

	-- The puddle: spreads out, sits while it burns, fades away.
	if puddling then
		local point = puddleAt :: Vector3
		local left = (puddleUntil :: number) - now
		local age = sp.puddleFor - left
		local spread = 1 - (1 - math.clamp(age / 0.2, 0, 1)) ^ 2
		local fade = 1 - math.clamp(left / 0.9, 0, 1)
		local width = sp.radius * 2 * (0.4 + 0.6 * spread) * (1 - 0.1 * fade)
		local unit = v.puddle:GetAttribute("Unit")
		if typeof(unit) == "Vector3" then
			v.puddle.Size = Vector3.new(unit.X * width, math.max(unit.Y * width, 0.06), unit.Z * width)
			v.rim.Transparency = 1
		else
			sizeVenom(v.puddle, width, 1, 1)
			sizeVenom(v.rim, width + 0.4 * s, 1, 1)
			v.rim.CFrame = lieOnGround(v.rim, point + UP * 0.02, 0)
			v.rim.Transparency = fade
		end
		v.puddle.CFrame = lieOnGround(v.puddle, point + UP * 0.04, v.turn)
		v.puddle.Transparency = fade
	else
		v.puddle.Transparency = 1
		v.rim.Transparency = 1
	end

	-- The outline fades with the most solid piece showing.
	if v.line then
		local solid = 1
		for _, part in v.holder:GetChildren() do
			if part:IsA("BasePart") then
				solid = math.min(solid, part.Transparency)
			end
		end
		v.line.OutlineTransparency = solid
	end

	if not spitting and not puddling and not splashing then
		destroyVenom(look)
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
		destroyVenom(look)
		return
	elseif not look.shown then
		look.shown = true
		look.folder.Parent = model
		layTrail(look)
	end
	if not look.meshes then
		return
	end

	-- The heading eases toward the root's (a Humanoid snaps round).
	local rootBase = Snake.base(look.root.CFrame, kind)
	local facing = rootBase.LookVector
	if Vector3.new(facing.X, 0, facing.Z).Magnitude > 1e-3 then
		local target = math.atan2(-facing.X, -facing.Z)
		local diff = (target - look.yaw + math.pi) % (2 * math.pi) - math.pi
		local turn = TURN_RATE * dt
		look.yaw += math.clamp(diff * (1 - math.exp(-12 * dt)), -turn, turn)
	end
	local base = CFrame.new(rootBase.Position) * CFrame.Angles(0, look.yaw, 0)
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
	-- Backing away (the server keeps it a little off a player who walks
	-- right up to it): the whole body slides back with the root instead of
	-- the trail running forward into its own neck.
	local back = moved:Dot(ahead)
	if back < 0 then
		local shift = ahead * back
		for i = 1, #look.trail do
			look.trail[i] += shift
		end
		moved -= shift
	end

	look.alert = approach(look.alert, if model:GetAttribute("Alert") then 1 else 0, 4, dt)
	local want = wanted(look, state, t)

	-- The weave: swings with the distance travelled, so the trail is an S.
	local size = s * kind.weave -- bigger snakes slither wider and longer
	local swing = if want.weave then WEAVE * size * math.clamp(look.speed / (3 * s), 0, 1) else 0
	look.weave = approach(look.weave, swing, 4, dt)
	look.phase += moved.Magnitude / (WAVE * size) * 2 * math.pi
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
	straighten(look, ahead, s)

	-- The head's pose.
	look.headAt = look.headAt:Lerp(want.at, 1 - math.exp(-want.rate * dt))
	look.headDir = look.headDir:Lerp(want.dir.Unit, 1 - math.exp(-want.rate * dt))
	look.jawOpen = approach(look.jawOpen, want.jaw, want.jawRate, dt)

	-- The coil: still, the body winds round the neck (its idle pose); it
	-- bites, strikes and spits from the coil and uncoils to move.
	local coilWant = 0
	if state == "roam" and look.speed < COIL_SPEED * s then
		coilWant = 1
	elseif (state == "bite" or state == "lunge" or state == "spit") and look.coil > 0.5 then
		coilWant = 1
	end
	if coilWant > 0 and look.coil < 0.02 then
		look.coilYaw = look.yaw
	end
	-- Eased in and out over a second (it went linearly in 0.4 s, and the
	-- Giant's raised head swept several studs in a flash as it uncoiled).
	look.coilT += math.clamp(coilWant - look.coilT, -dt / COIL_TIME, dt / COIL_TIME)
	look.coil = look.coilT * look.coilT * (3 - 2 * look.coilT)

	-- The strike: how far the body reaches out right now (the server bites
	-- along the same number). The root does not move.
	look.extend = if state == "lunge" then Snake.lungeExtend(kind, t) else approach(look.extend, 0, 8, dt)
	local ext = look.extend

	-- The point `d` studs back along the body's own path from the root: the
	-- trail it laid, wound into the coil; d < 0 is out along the strike line.
	local coilFrame = CFrame.new(here) * CFrame.Angles(0, look.coilYaw, 0)
	local coilPts = look.coilPoints
	local function bodyAt(d: number): Vector3
		if d <= 0 then
			local out = -d
			local arc = if ext > 1e-3 then math.sin(math.pi * math.clamp(out / ext, 0, 1)) * 0.45 * s else 0
			return crumb + ahead * out + UP * arc
		end
		local p = along(trail, d)
		if look.coil > 0.001 then
			local q = d / (CHORD * s)
			local i0 = math.floor(q)
			local a = if i0 <= 0 then Vector3.zero else coilPts[math.min(i0, #coilPts)]
			local b = coilPts[math.min(i0 + 1, #coilPts)]
			p = p:Lerp(coilFrame:PointToWorldSpace(a:Lerp(b, q - i0) * s), look.coil)
		end
		return p
	end

	-- The spine: joints 0 (the back of the head) to N (the tail tip). Each
	-- joint sits its own distance back along the path, less the reach: as the
	-- strike goes out the whole body slides forward along itself.
	local joints: { [number]: Vector3 } = {}
	local radius = look.radius
	for k = NECK, N do
		joints[k] = bodyAt((k - NECK) * CHORD * s - ext) + UP * (radius[math.clamp(k, 1, N)] * BELLY * s)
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
	local headBase = (base * CFrame.new(0, 0, -ext)):PointToWorldSpace(look.headAt * s) + lateral
	local headDir = base:VectorToWorldSpace(look.headDir).Unit
	local rise = math.clamp(look.headAt.Y * 0.7, 0.2, 2.6) * s
	local p0 = joints[NECK]
	local p1 = p0 + UP * rise + ahead * (0.2 * s)
	local p2 = headBase - headDir * (1.0 * s) - UP * (0.2 * s)
	for k = 0, NECK - 1 do
		joints[k] = bezier(p0, p1, p2, headBase, 1 - k / NECK)
	end

	-- Bones: the root follows the base frame; each bone spans its joints.
	-- The head turns from its rest pose by the smallest turn. Each body bone
	-- turns from where it was last frame by the smallest turn, then rolls back
	-- toward "back up" at ROLL_RATE at most, less the more upright it stands.
	-- (Setting the roll from "up" every frame flipped the neck 180 degrees when
	-- it stood near vertical, rearing up, so the head glitched as it came down:
	-- user 2026-12-01.)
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
		local a, b
		if name == "Head" then
			a, b = joints[0], joints[0] + headDir * (look.mesh.headLength * s)
		else
			local k = tonumber(name:sub(4)) :: number
			a, b = joints[k - 1], joints[k]
		end
		local parentBone = bone.Parent
		local restWorld = rootRot * rest
		local span = b - a
		local turned = restWorld
		if span.Magnitude > 1e-4 then
			local dir = span.Unit
			local backUp = basis(dir, UP, ahead) * basis(restWorld.UpVector, UP, ahead):Inverse() * restWorld
			local last = look.boneRot[name]
			if name == "Head" then
				turned = smallestTurn(restWorld.UpVector, dir) * restWorld
			elseif last == nil then
				turned = backUp
			else
				turned = smallestTurn(last.UpVector, dir) * last
				-- the roll still to go, about the bone's own axis
				local gap = turned:Inverse() * backUp
				local roll = math.atan2(-gap.RightVector.Z, gap.RightVector.X)
				local level = math.clamp((0.97 - math.abs(dir.Y)) / 0.4, 0, 1)
				local most = ROLL_RATE * dt * level
				turned *= CFrame.Angles(0, math.clamp(roll, -most, most), 0)
			end
			look.boneRot[name] = turned
		end
		local world = CFrame.new(a) * turned
		local parentCF = if parentBone and parentBone:IsA("Bone") then boneWorld[parentBone.Name] or rootCF else rootCF
		bone.Transform = (parentCF * bone.CFrame):ToObjectSpace(world)
		boneWorld[name] = world
	end

	local parts: { BasePart } = {}
	local frames: { CFrame } = {}
	local open = math.clamp(look.jawOpen / 0.8, 0, 1)
	for _, item in look.rigid do
		local boneCF = boneWorld[item.bone]
		if boneCF == nil then
			continue
		end
		local offset = CFrame.new(item.offset.Position * s) * item.offset.Rotation
		local cf
		if HINGED[item.name] then
			local hinge = look.hingeInHead * s
			cf = boneCF * CFrame.new(hinge) * CFrame.fromAxisAngle(look.acrossHead, -look.jawOpen) * CFrame.new(-hinge) * offset
		elseif item.name == "Fangs" then
			-- folded back along the palate while shut, swung down as it opens
			local pivot = look.fangRootInHead * s
			cf = boneCF * CFrame.new(pivot) * CFrame.fromAxisAngle(look.acrossHead, -(1 - open) * 1.3) * CFrame.new(-pivot) * offset
		else
			cf = boneCF * offset
		end
		table.insert(parts, item.part)
		table.insert(frames, cf)
	end

	-- The tongue: out and back now and then while it slithers about.
	if state == "roam" and now >= look.tongueNext then
		look.tongueAt = now
		look.tongueNext = now + 1.5 + math.random() * 2.5
	end
	local flick = math.clamp((now - look.tongueAt) / 0.4, 0, 1)
	local out = if flick > 0 and flick < 1 then math.sin(flick * math.pi) else 0
	local tongue = look.tongue
	if tongue and boneWorld.Head then
		if out > 0.05 and look.jawOpen < 0.3 then
			local at = look.mesh.rigid.Tongue.at
			tongue.part.Transparency = 0
			tongue.part.Size = Vector3.new(look.tongueSize.X, look.tongueSize.Y, look.tongueSize.Z * out)
			local mouth = CFrame.new(look.tongueRoot.Position * s) * look.tongueRoot.Rotation
			table.insert(parts, tongue.part)
			table.insert(frames, boneWorld.Head * mouth * CFrame.Angles(-0.12, 0, 0) * CFrame.new(at.X * s, at.Y * s, at.Z * s * out))
		else
			tongue.part.Transparency = 1
		end
	end

	Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	warning(look, fx, state, t, base)
	local mouth = if boneWorld.Head then boneWorld.Head:PointToWorldSpace(look.tongueRoot.Position * s) else nil
	venom(look, fx, state, t, now, mouth)
end

return Look
