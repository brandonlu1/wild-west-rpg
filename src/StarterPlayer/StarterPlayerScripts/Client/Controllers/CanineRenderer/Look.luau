--!strict
--[[
	CanineRenderer.Look: one coyote or wolf drawn on this device. A Blender
	body (tools/monsters/canine.py; Tables.CanineMesh): ONE skinned, furred
	mesh whose bones this moves every frame, plus rigid pieces on the bones
	(jaw, teeth, eyes; the Dire Wolf's spikes and claws). The kind picks the
	body ("wolf" for coyotes and wolves, "dire" for the Dire Wolf) and tints
	the fur (SurfaceAppearance Overlay over the part colour).

	Legs (user, 2026-12-01: "the legs stretch and dont walk correctly"):
	  Gait     a cycle per kind of movement, picked by speed: walk (four
	           beats, legs in turn), trot (diagonal pairs) and gallop (rotary).
	           A foot stands planted in the world for the stance part of its
	           cycle, then swings in an arc to land ahead, so it passes under
	           the hip mid-stance; paws curl back as they swing
	  Lengths  every leg is solved with its bones' own lengths: a target out
	           of reach brings the foot up short, the leg never stretches.
	           The neck and head keep their lengths too
	  Idle     standing, a foot that has drifted (turning on the spot) takes a
	           small step back under the body, one at a time
	Body: bobs with the gait and rocks in a gallop; crouches to stalk, lower
	before a pounce, rears for a howl, lies flat when knocked out. Head: draws
	back and snaps for a bite (the jaw swings shut on the hit), jaws open in a
	pounce, thrown up for a howl. Tail: sways; out when stalking or running,
	tucked when fleeing. Eyes glow, brighter while rallied. A red circle where
	a pounce will land, while it winds up.

	Bones are posed through Bone.Transform (the mesh ignores WorldCFrame
	writes) with Body and RootPart welded (it only bends as one assembly).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Canine = require(ReplicatedStorage.Shared.Monsters.Canine)
local GroundRay = require(ReplicatedStorage.Shared.Util.GroundRay)
local CanineMesh = require(ReplicatedStorage.Shared.Tables.CanineMesh)

local Look = {}

local UP = Vector3.new(0, 1, 0)
local AHEAD = Vector3.new(0, 0, -1)
local PIVOT = Vector3.new(0, 3.2, 0)
local WARN = Color3.fromRGB(255, 72, 48)
local JAW_SWING = 0.6 -- radians of jaw drop per unit of a pose's `jaw`
local ART_KEY = { coyote = "coyote", wolf = "canine", dire = "direwolf" }
local HINGED = { Jaw = true, LowerTeeth = true }
local BONE_ORDER = {
	"Hips", "Spine", "Chest", "Neck", "Head", "Tail1", "Tail2", "Tail3",
	"FrontUpper.R", "FrontLower.R", "FrontPaw.R", "HindUpper.R", "HindLower.R", "Hock.R", "HindPaw.R",
	"FrontUpper.L", "FrontLower.L", "FrontPaw.L", "HindUpper.L", "HindLower.L", "Hock.L", "HindPaw.L",
}

type Gait = { duty: number, stride: number, period: number, fastest: number, lift: number, bob: number, rock: number, offsets: { [string]: number } }
-- stride: studs a cycle covers at scale 1 (bigger animals: times scale). The
-- cycle takes stride / speed seconds, kept between `fastest` and `period`
-- (seconds at scale 1; bigger animals: times sqrt(scale)). A fixed cycle time
-- made slow wolves take long floaty strides while the body sailed on: they
-- looked like they glided (user 2026-12-02: "feel like they are actually
-- stepping on the ground, instead of gliding"); now going faster means
-- quicker steps, and every stance stays within the leg's reach.
-- offsets: when each foot lifts, as a share of the cycle.
local GAITS: { [string]: Gait } = {
	-- Graceful, not prancing (user 2026-12-02: "the wolf step is kinda goofy
	-- now, it should be kinda graceful"): paws skim low, strides reach long,
	-- and the back stays nearly level, so the trot floats. (Lift 0.5 and a
	-- 0.1 bob twice a cycle read as a bouncy high-step.)
	walk = { duty = 0.62, stride = 2.8, period = 1.1, fastest = 0.62, lift = 0.22, bob = 0.03, rock = 0, offsets = { HL = 0, FL = 0.25, HR = 0.5, FR = 0.75 } },
	trot = { duty = 0.46, stride = 4.4, period = 0.78, fastest = 0.46, lift = 0.26, bob = 0.025, rock = 0, offsets = { FR = 0, HL = 0, FL = 0.5, HR = 0.5 } },
	-- A bounding gallop (user 2026-12-02: "almost gallop instead of walking /
	-- running with individual 4 leg movements"): the hind pair pushes off
	-- nearly together, the body flies stretched out, the front pair lands
	-- nearly together, then the hinds swing up under the gathered body.
	gallop = { duty = 0.32, stride = 7.2, period = 0.56, fastest = 0.38, lift = 0.5, bob = 0.13, rock = 0.06, offsets = { HL = 0, HR = 0.07, FL = 0.45, FR = 0.52 } },
}
-- Speeds (studs/s at scale 1) where it changes gait; a little overlap stops flicker.
local WALK_TO_TROT, TROT_TO_WALK = 4.8, 4.0
local TROT_TO_GALLOP, GALLOP_TO_TROT = 8.5, 7.5
-- The gallop's body: where in the cycle it flies stretched out (after the
-- hinds push off, before the fronts land); half a cycle later it is
-- gathered (hinds swinging under). FLEX: studs (scale 1) each end of the
-- spine slides out (stretched) or in (gathered); ARCH: how far the middle of
-- the back rises when gathered.
local GALLOP_STRETCH = 0.38
local GALLOP_FLEX = 0.2
local GALLOP_ARCH = 0.16
-- Moving (studs/s at scale 1): starts above MOVING_ON, stops below MOVING_OFF.
local MOVING_ON, MOVING_OFF = 0.8, 0.35
-- The body turns toward where the root faces at most this fast (radians/s):
-- a Humanoid snaps round, and snapping the body tore the planted feet.
local TURN_RATE = 10 -- above the server's fastest turn (9 rad/s fighting), so the body never trails its heading
-- A planted foot this far (studs, scale 1) from under its hip takes a
-- quick catch-up step instead of the leg overreaching.
local CATCH_UP = 1.5
-- Radians the hock tips forward per stud the hind paw sits behind its
-- standing spot (see the hind leg in Look.update).
local HOCK_TILT = 0.45
-- Radians a swinging hind paw folds forward under the hock at mid-swing, and
-- how far its toes droop back from that (see the hind leg in Look.update).
local HOCK_FLEX = 0.9
local TOE_DROOP = 1.5
local SETTLE_TIME = 0.22
-- Off the ground: higher than this (studs, scale 1) above the ground under it,
-- a wolf takes its leaping pose whatever its state says (the server's leap,
-- a knockback, a ledge), so its paws never stretch down to the floor.
local AIR_HEIGHT = 0.6
-- Where the paws go in the air (base frame of the body, scale 1, offsets
-- from the toe's standing spot): rising, the front legs reach out ahead and
-- the hind legs stretch out behind from the push; falling, the front legs
-- reach down to land and the hind legs tuck up under.
local AIR_RISE = { front = Vector3.new(0, 1.5, -1.5), hind = Vector3.new(0, 1.0, 1.7) }
local AIR_FALL = { front = Vector3.new(0, 0.5, -1.2), hind = Vector3.new(0, 1.3, 0.2) }

-- Head poses: an offset of the back of the head from where it stands at rest
-- (body frame, scale 1), and which way the head points (nil: as at rest).
type Pose = { off: Vector3, dir: Vector3? }
local POSE: { [string]: Pose } = {
	calm = { off = Vector3.zero },
	stalk = { off = Vector3.new(0, -0.6, -0.15), dir = Vector3.new(0, -0.15, -1) },
	flee = { off = Vector3.new(0, -0.65, -0.05), dir = Vector3.new(0, -0.35, -1) },
	draw = { off = Vector3.new(0, -0.15, 0.3), dir = Vector3.new(0, -0.1, -1) },
	snap = { off = Vector3.new(0, -0.85, -0.55), dir = Vector3.new(0, -0.45, -1) },
	crouch = { off = Vector3.new(0, -0.85, -0.1), dir = Vector3.new(0, -0.1, -1) },
	leap = { off = Vector3.new(0, -0.2, -0.4), dir = Vector3.new(0, -0.05, -1) },
	howl = { off = Vector3.new(0, 0.45, 0.3), dir = Vector3.new(0, 1, -0.75) },
	limp = { off = Vector3.new(0, -2.6, -0.1), dir = Vector3.new(0, -0.3, -1) },
	-- clamped on a leg: head down and forward, muzzle into the calf
	latch = { off = Vector3.new(0, -1.05, -0.45), dir = Vector3.new(0, -0.55, -1) },
	-- skidding out of a missed pounce: head low, held up off the ground
	skid = { off = Vector3.new(0, -0.75, -0.15), dir = Vector3.new(0, -0.2, -1) },
}
-- Skidding (a missed pounce): where the paws drag, from their standing spots
-- (scale 1): the fronts braced out ahead, the hinds gathered under it, wide.
local SKID_BRACE = { front = Vector3.new(0, 0, -0.85), hind = Vector3.new(0, 0, -0.45), wide = 1.2 }
local SKID_PUFF_EVERY = 0.08 -- seconds between sand puffs off the dragging paws
local SAND = Color3.fromRGB(238, 204, 150) -- (the scorpion's sand puffs' tones)
local SAND_EDGE = Color3.fromRGB(176, 124, 78)
local puffRoll = Random.new()
local LATCH_TUG = 0.16 -- radians the body wrenches side to side, latched
local LATCH_TUG_RATE = 13

type Leg = {
	key: string, -- FR, FL, HR, HL
	side: string, -- ".R" or ".L"
	front: boolean,
	rest: Vector3, -- the toe on the ground, base frame, scale 1
	foot: Vector3, -- the toe on the ground, world
	from: Vector3,
	to: Vector3,
	swing: boolean,
	q: number, -- how far through its swing (0..1)
	settle: number?, -- seconds into a settling step
	settleTime: number, -- how long that step takes
	lastP: number?, -- where it was in the gait's cycle last frame
	-- A swing keeps the gait numbers it lifted with: a gait change mid-swing
	-- used to move its landing spot and arc at once (the foot popped).
	swingTime: number, -- seconds the swing takes
	lead: number, -- seconds of travel it lands ahead of the hip
	liftHeight: number, -- arc height (scale 1)
	curl: number, -- the paw's curl, eased (0 flat .. 1 fully curled)
	shown: Vector3, -- where the toe is drawn: `foot`, or blended toward the air pose
}

type Rigid = { part: BasePart, bone: string, offset: CFrame, hinged: boolean }

export type Look = {
	model: Model,
	root: BasePart,
	kind: Canine.Kind,
	mesh: any, -- CanineMesh[kind.body]
	meshes: boolean,
	folder: Model,
	shown: boolean,
	body: MeshPart?,
	rootPart: BasePart?,
	bodyAt: Vector3, -- the body part's centre in the standing pose (scale 1)
	bones: { [string]: Bone },
	restRot: { [string]: CFrame }, -- each bone's rest rotation, relative to the bone root
	rigid: { Rigid },
	hingeInHead: Vector3,
	acrossHead: Vector3,
	eyes: BasePart?,
	legs: { Leg },
	gait: string,
	phase: number,
	lastBase: Vector3?,
	velocity: Vector3,
	moving: number, -- 0..1, eases in and out of the gait's body motion
	isMoving: boolean,
	yaw: number, -- the body's heading, eased toward the root's
	lastSettle: number,
	lift: number,
	pitch: number,
	air: number, -- 0 on the ground .. 1 in the air (eased): blends the paws to their air pose
	airborne: boolean, -- off the ground this frame
	wasAir: boolean, -- off the ground last frame
	landDip: number, -- 1 on touching down, eases to 0: the body sinks to take the landing
	bobAmp: number, -- the gait's bob and rock, eased across gait changes
	rockAmp: number,
	gallopMix: number, -- 0..1: how much the body moves like a gallop (eased in and out)
	lastYaw: number, -- for the turn rate
	yawRate: number, -- radians/s it is turning, eased (+ = to its left)
	lastSpeed: number,
	accel: number, -- studs/s/s along its way, eased
	headOff: Vector3,
	headDir: Vector3,
	jawOpen: number,
	tailLift: number,
	skid: number, -- 0..1: skidding out of a missed pounce (eased)
	nextPuff: number,
	puffs: { { spot: Attachment, circle: Frame, born: number, life: number, drift: Vector3, at: Vector3 } },
	ground: GroundRay.GroundRay, -- finds solid ground under a paw
	warn: BasePart?,
	state: string,
}

local function art(body: string): Instance?
	local folder = ReplicatedStorage:FindFirstChild("Art")
	return folder and folder:FindFirstChild(ART_KEY[body] or "canine")
end

function Look.meshesReady(): boolean
	return art("coyote") ~= nil and art("wolf") ~= nil and art("dire") ~= nil
end

local function flatUnit(v: Vector3, fallback: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-4 then f.Unit else fallback
end

function Look.plantFeet(look: Look)
	local base = Canine.base(look.root.CFrame, look.kind)
	for _, leg in look.legs do
		leg.foot = base:PointToWorldSpace(leg.rest * look.kind.scale)
		leg.shown = leg.foot
		leg.swing = false
		leg.settle = nil
	end
	look.lastBase = base.Position
end

local function dress(p: BasePart, color: Color3)
	p.Color = color
	-- Fabric: matte, no shine off the sky (SmoothPlastic looked glossy: user
	-- 2026-12-01, "can we make the wolves not glossy, matte textured?").
	p.Material = Enum.Material.Fabric
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.Massless = true
end

-- A painted part carries its own colours (mesh vertex colours, which the part
-- colour multiplies): it stays white.
local PAINTED = Color3.new(1, 1, 1)

local function roleColor(kind: Canine.Kind, role: string): Color3
	if role == "eye" then
		return kind.eyeGlow
	elseif role == "paint" then
		return PAINTED
	end
	return kind.colors[role] or kind.colors.pale
end

function Look.new(model: Model, root: BasePart): Look
	local kind = Canine.kind(model:GetAttribute("Variant") :: string?)
	local s = kind.scale
	local mesh = (CanineMesh :: any)[kind.body] or (CanineMesh :: any).wolf
	local joint = mesh.joints
	local folder = Instance.new("Model")
	folder.Name = "Look"
	Instance.new("AnimationController").Parent = folder -- skinned meshes deform under one

	local look: Look = {
		model = model,
		root = root,
		kind = kind,
		mesh = mesh,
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
		gait = "walk",
		phase = 0,
		lastBase = nil,
		velocity = Vector3.zero,
		moving = 0,
		isMoving = false,
		yaw = 0,
		lastSettle = 0,
		lift = 0,
		pitch = 0,
		air = 0,
		airborne = false,
		wasAir = false,
		landDip = 0,
		bobAmp = 0,
		rockAmp = 0,
		gallopMix = 0,
		lastYaw = 0,
		yawRate = 0,
		lastSpeed = 0,
		accel = 0,
		headOff = Vector3.zero,
		headDir = (joint.nose - joint.neckTop).Unit,
		jawOpen = 0,
		tailLift = 0.2,
		skid = 0,
		nextPuff = 0,
		puffs = {},
		ground = GroundRay.new(model),
		warn = nil,
		state = "roam",
	}
	local facing = root.CFrame.LookVector
	look.yaw = math.atan2(-facing.X, -facing.Z)

	-- The asset: `Body` (the skinned mesh), `RootPart` (holds the bones, at
	-- the model's origin in the standing pose) and the rigid pieces.
	local source = art(kind.body)
	local template = source and source:FindFirstChild("Body")
	local rootTemplate = source and source:FindFirstChild("RootPart")
	if template and template:IsA("MeshPart") and rootTemplate and rootTemplate:IsA("BasePart") then
		look.meshes = true
		local body = template:Clone()
		dress(body, if (mesh :: any).painted then PAINTED else kind.colors.coat)
		body.Size = template.Size * s
		look.body = body
		look.bodyAt = rootTemplate.CFrame:PointToObjectSpace(template.Position)
		local rootPart = rootTemplate:Clone()
		dress(rootPart, kind.colors.coat)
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
		for _, item in rootTemplate:GetDescendants() do
			if item:IsA("Bone") then
				look.restRot[item.Name] = rootTemplate.CFrame:ToObjectSpace(item.WorldCFrame).Rotation
			end
		end
		-- Bones only bend a skinned mesh in the same assembly.
		body.CFrame = rootPart.CFrame * CFrame.new(look.bodyAt * s)
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = rootPart
		weld.Part1 = body
		weld.Parent = body
		rootPart.Parent = folder
		body.Parent = folder
		local headBone = rootTemplate:FindFirstChild("Head", true) :: Bone?
		local headRest = rootTemplate.CFrame:ToObjectSpace(if headBone then headBone.WorldCFrame else CFrame.new())
		look.hingeInHead = headRest:PointToObjectSpace(mesh.hinge)
		look.acrossHead = headRest:VectorToObjectSpace(Vector3.new(1, 0, 0))
		for name, info in mesh.rigid do
			local partTemplate = (source :: Instance):FindFirstChild(name)
			local boneTemplate = rootTemplate:FindFirstChild(info.bone, true) :: Bone?
			if partTemplate and partTemplate:IsA("MeshPart") and boneTemplate then
				local p = partTemplate:Clone()
				dress(p, roleColor(kind, info.role))
				p.Size = partTemplate.Size * s
				if info.role == "eye" then
					p.Material = Enum.Material.Neon
					look.eyes = p
				end
				p.Parent = folder
				table.insert(look.rigid, {
					part = p,
					bone = info.bone,
					offset = boneTemplate.WorldCFrame:ToObjectSpace(partTemplate.CFrame),
					hinged = HINGED[name] == true,
				})
			end
		end
	end

	for _, def in { { "FR", ".R", true }, { "FL", ".L", true }, { "HR", ".R", false }, { "HL", ".L", false } } do
		local key, side, front = def[1] :: string, def[2] :: string, def[3] :: boolean
		local toe = if front then joint["toe" .. side] else joint["htoe" .. side]
		table.insert(look.legs, {
			key = key,
			side = side,
			front = front,
			rest = Vector3.new(toe.X, 0, toe.Z),
			foot = Vector3.zero,
			from = Vector3.zero,
			to = Vector3.zero,
			swing = false,
			q = 0,
			settle = nil,
			settleTime = SETTLE_TIME,
			lastP = nil,
			swingTime = 0.3,
			lead = 0,
			liftHeight = 0.3,
			curl = 0,
			shown = Vector3.zero,
		})
	end
	Look.plantFeet(look)
	folder.Parent = model
	return look
end

function Look.destroy(look: Look)
	for _, puff in look.puffs do
		puff.spot:Destroy()
	end
	table.clear(look.puffs)
	look.folder:Destroy()
	if look.warn then
		look.warn:Destroy()
	end
end

-- Poses ---------------------------------------------------------------------

type Want = { pose: Pose, jaw: number, lift: number, pitch: number, rate: number, jawRate: number, tail: number, air: boolean, folded: boolean, skid: boolean }

local function wanted(look: Look, state: string, t: number, mood: string): Want
	local kind = look.kind
	local want: Want = { pose = POSE.calm, jaw = 0, lift = 0, pitch = 0, rate = 6, jawRate = 12, tail = 0.2, air = false, folded = false, skid = false }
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
		elseif t < p.land + p.slide then
			-- Missed: skidding on its braced front paws, sitting back on its
			-- haunches, low, jaws still open (user 2026-12-02: "when they land
			-- if they miss ... slide a little and turn their body").
			want.pose, want.lift, want.pitch, want.jaw, want.jawRate, want.rate, want.skid = POSE.skid, -0.8, -0.16, 0.4, 20, 14, true
		else
			want.pose, want.lift, want.jaw, want.jawRate = POSE.stalk, -0.45, 0, 45
		end
		want.tail = if want.skid then 0.15 else 0.5
	elseif state == "latch" then
		-- Jaws clamped (barely open round the leg), low and braced, pulling.
		want.pose, want.jaw, want.jawRate, want.lift, want.pitch, want.rate, want.tail = POSE.latch, 0.16, 40, -0.6, 0.16, 20, 0.55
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

-- Soft reach: past SOFT_FROM of a leg's full length the solved distance only
-- creeps toward full length, and the two bones stretch up to SOFT_STRETCH to
-- make up the difference. A plain solve snaps the knee out from straight in
-- one frame as a stretched foot comes back into reach (0.7 studs measured
-- in a gallop), and the wolf's front legs stand 99% straight, so every bob
-- flicked the elbows (user 2026-12-01: "REALLY glitchy").
local SOFT_FROM = 0.95
local SOFT_STRETCH = 1.025

-- Two bones from `a` toward `target`, lengths l1 then l2, bending toward
-- `pole`. Returns the middle joint and the end (pulled in if out of reach).
local function ik2(a: Vector3, target: Vector3, l1: number, l2: number, pole: Vector3): (Vector3, Vector3)
	local offset = target - a
	local reach = l1 + l2
	local want = offset.Magnitude
	local soft = reach * (1 - SOFT_FROM)
	local solved = want
	if want > reach - soft then
		solved = reach - soft + soft * (1 - math.exp(-(want - (reach - soft)) / soft))
	end
	local stretch = math.clamp(want / math.max(solved, 1e-4), 1, SOFT_STRETCH)
	l1, l2 = l1 * stretch, l2 * stretch
	local distance = math.clamp(solved * stretch, math.abs(l1 - l2) + 1e-3, l1 + l2 - 1e-3)
	local dir = if offset.Magnitude > 1e-4 then offset.Unit else Vector3.new(0, -1, 0)
	local along = (l1 * l1 - l2 * l2 + distance * distance) / (2 * distance)
	local out = math.sqrt(math.max(0, l1 * l1 - along * along))
	local side = pole - dir * pole:Dot(dir)
	side = if side.Magnitude > 1e-4 then side.Unit else Vector3.new(1, 0, 0)
	return a + dir * along + side * out, a + dir * distance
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

local function groundY(look: Look, point: Vector3): number
	return look.ground:y(point)
end

local function pickGait(look: Look, speed: number)
	local v = speed / look.kind.scale
	local g = look.gait
	if g == "walk" and v > WALK_TO_TROT then
		g = "trot"
	end
	if g == "trot" and v < TROT_TO_WALK then
		g = "walk"
	elseif g == "trot" and v > TROT_TO_GALLOP then
		g = "gallop"
	elseif g == "gallop" and v < GALLOP_TO_TROT then
		g = "trot"
	end
	look.gait = g
end

local function stepLegs(look: Look, base: CFrame, bodyCF: CFrame, want: Want, dt: number, now: number)
	local s = look.kind.scale
	local flatVelocity = Vector3.new(look.velocity.X, 0, look.velocity.Z)
	local moving = look.isMoving
	local g = GAITS[look.gait]
	local root = math.sqrt(s)
	local period = math.clamp(g.stride * s / math.max(flatVelocity.Magnitude, 0.1), g.fastest * root, g.period * root)
	if moving then
		look.phase = (look.phase + dt / period) % 1
	end
	local settling = false
	for _, leg in look.legs do
		if leg.settle then
			settling = true
		end
	end
	-- Where a foot cut off mid-swing comes down: under itself, not at its target.
	local function plant(leg: Leg)
		leg.swing = false
		if leg.q > 0.85 then
			leg.foot = leg.to
		else
			leg.foot = Vector3.new(leg.foot.X, groundY(look, leg.foot), leg.foot.Z)
		end
		leg.q = 0
	end
	-- A short step from where the foot is to under its hip.
	local function settle(leg: Leg, rest: Vector3)
		leg.settle = 0
		-- Its length is fixed as it starts. While moving, it takes as long as a
		-- stride's swing; standing, a quick shuffle.
		leg.settleTime = if moving then period * (1 - g.duty) else SETTLE_TIME * math.sqrt(s)
		leg.lead = if moving then period * g.duty * 0.5 else 0
		leg.from = leg.foot
		leg.to = Vector3.new(rest.X, groundY(look, rest), rest.Z)
		look.lastSettle = now
		settling = true
	end
	-- Touching down: every paw lands at once, just ahead of its standing spot
	-- (they used to come down one at a time, the rest hanging in the air).
	if look.wasAir and not look.airborne then
		for _, leg in look.legs do
			local spot = base:PointToWorldSpace(leg.rest * s) + flatVelocity * 0.06
			leg.foot = Vector3.new(spot.X, groundY(look, spot), spot.Z)
			leg.swing, leg.settle, leg.q = false, nil, 0
		end
	end
	for _, leg in look.legs do
		local rest = base:PointToWorldSpace(leg.rest * s)
		if leg.settle and not look.airborne and not want.folded then
			leg.settle = (leg.settle :: number) + dt
			local q = math.min(1, (leg.settle :: number) / leg.settleTime)
			-- (the lead it set off with: the velocity eases, so this never jumps)
			local target = rest + flatVelocity * leg.lead
			leg.to = Vector3.new(target.X, leg.to.Y, target.Z)
			leg.foot = leg.from:Lerp(leg.to, q * q * (3 - 2 * q)) + UP * (math.sin(math.pi * q) * 0.3 * s)
			leg.q = q
			if q >= 1 then
				leg.settle = nil
				leg.foot = leg.to
				leg.q = 0
				leg.swing = false
			end
			continue
		end
		if want.skid and not look.airborne then
			-- Skidding: the paws drag along braced where they are, no steps.
			local brace = if leg.front then SKID_BRACE.front else SKID_BRACE.hind
			local spot = base:PointToWorldSpace((Vector3.new(leg.rest.X * SKID_BRACE.wide, leg.rest.Y, leg.rest.Z) + brace) * s)
			leg.foot = Vector3.new(spot.X, groundY(look, spot), spot.Z)
			leg.swing, leg.settle, leg.q, leg.lastP = false, nil, 0, nil
			continue
		end
		if look.airborne then
			-- The paw leaves its last spot; `shown` blends it to the air pose
			-- (worked out fresh each frame in the body's frame, so it never
			-- trails behind a body falling 50 studs/s: it used to, and the legs
			-- crumpled into the body as it landed).
			leg.swing, leg.settle, leg.q = false, nil, 0
			continue
		end
		if want.folded then
			local splay = Vector3.new(leg.rest.X * 2.4, 0, leg.rest.Z * 1.05)
			leg.foot = leg.foot:Lerp(base:PointToWorldSpace(splay * s), 1 - math.exp(-6 * dt))
			leg.swing, leg.settle, leg.q = false, nil, 0
			continue
		end
		if moving then
			-- The gait's clock only says when a foot lifts; once lifted, its swing
			-- runs on its own clock to the end (a gait change mid-stride used to
			-- jump a swinging foot forward).
			local p = (look.phase + (g.offsets[leg.key] or 0)) % 1
			local last = leg.lastP
			leg.lastP = p
			-- It lifts as its window opens, or at once if it was already open when
			-- it set off (otherwise it would wait a whole cycle and fall behind).
			local lifts = p >= g.duty and (last == nil or last < g.duty or p < last)
			if not leg.swing and lifts then
				leg.swing = true
				leg.from = leg.foot
				leg.q = 0
				leg.swingTime = period * (1 - g.duty)
				leg.lead = period * g.duty * 0.5
				leg.liftHeight = g.lift
			end
			if leg.swing then
				local q = math.min(1, leg.q + dt / leg.swingTime)
				-- Land half a stance ahead of the hip, so the foot passes under it mid-stance.
				local land = rest + flatVelocity * leg.lead
				leg.to = Vector3.new(land.X, groundY(look, land), land.Z)
				-- Half ease-in-out, half ease-out: the paw leaves the ground already
				-- moving forward faster than the body, so it never drifts back behind
				-- the hip after lifting (at a gallop it trailed 1.3 studs further back
				-- and kicked up like a heel), and it still lands softly.
				local e = 0.5 * q * q * (3 - 2 * q) + 0.5 * (1 - (1 - q) * (1 - q))
				-- (the lift peaks early: the paw snaps up off the ground, then
				-- reaches and sets down; an even arc looked mechanical)
				leg.foot = leg.from:Lerp(leg.to, e) + UP * (math.sin(math.pi * q ^ 0.7) * leg.liftHeight * s)
				leg.q = q
				if q >= 1 then
					plant(leg)
				end
			else
				-- Planted, but left too far behind (a sharp turn, a lurch): a quick
				-- catch-up step, never a teleport.
				-- (A stride itself leaves a foot half a stance behind: only beyond that.)
				local stanceHalf = flatVelocity.Magnitude * period * g.duty * 0.5
				if (Vector3.new(rest.X - leg.foot.X, 0, rest.Z - leg.foot.Z)).Magnitude > stanceHalf + CATCH_UP * s then
					settle(leg, rest)
				end
			end
		else
			leg.lastP = nil
			if leg.swing then
				-- Stopped mid-stride: the lifted foot steps down under its hip
				-- (dropping it where it hung popped the whole leg).
				leg.swing = false
				settle(leg, rest)
				continue
			end
			local drift = Vector3.new(rest.X - leg.foot.X, 0, rest.Z - leg.foot.Z).Magnitude
			if drift > 0.3 * s and not settling and now - look.lastSettle > 0.06 then
				settle(leg, rest)
			end
		end
	end
	-- Where each paw is drawn: on the ground, or (in the air) in its leaping
	-- pose for the way the body is going, up or down.
	local vy = look.velocity.Y
	local falling = math.clamp(0.5 - vy / (40 * math.sqrt(s)), 0, 1)
	for _, leg in look.legs do
		if look.air > 0.001 then
			local rise = if leg.front then AIR_RISE.front else AIR_RISE.hind
			local fall = if leg.front then AIR_FALL.front else AIR_FALL.hind
			local pose = leg.rest + rise:Lerp(fall, falling)
			leg.shown = leg.foot:Lerp(bodyCF:PointToWorldSpace(pose * s), look.air)
		else
			leg.shown = leg.foot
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

-- Latched: where it hangs off the player's leg, worked out from where the
-- player is on THIS device (the server's copy of the wolf arrives a network
-- step late and would trail behind the leg it is biting).
local function latchedBase(model: Model, kind: Canine.Kind): CFrame?
	local id = model:GetAttribute("LatchOn")
	local side = model:GetAttribute("LatchSide")
	if type(id) ~= "number" or typeof(side) ~= "Vector3" then
		return nil
	end
	local player = Players:GetPlayerByUserId(id)
	local character = player and player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if root == nil or not root:IsA("BasePart") or humanoid == nil then
		return nil
	end
	local groundY = root.Position.Y - humanoid.HipHeight - root.Size.Y / 2
	return Canine.latchBase(root.CFrame, side, kind, groundY)
end

-- Sand kicked up by the dragging paws: flat drawn puffs (like the scorpion's)
-- that pop up, drift and shrink away.
local function puffAt(look: Look, at: Vector3, size: number, drift: Vector3, now: number)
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
	table.insert(look.puffs, { spot = spot, circle = circle, born = now, life = puffRoll:NextNumber(0.35, 0.55), drift = drift, at = at })
end

function Look.updatePuffs(look: Look, now: number)
	for i = #look.puffs, 1, -1 do
		local puff = look.puffs[i]
		local age = now - puff.born
		if age >= puff.life or age < 0 then
			puff.spot:Destroy()
			table.remove(look.puffs, i)
		else
			local p = age / puff.life
			local k = if p < 0.25 then 0.4 + 2.4 * p else 1 - (p - 0.25) / 0.75
			puff.circle.Size = UDim2.fromScale(k, k)
			puff.spot.Position = puff.at + puff.drift * age
		end
	end
end

-- Every frame ---------------------------------------------------------------

function Look.update(look: Look, now: number, dt: number, fx: Instance)
	local model = look.model
	local kind = look.kind
	local s = kind.scale
	local joint = look.mesh.joints
	local state = (model:GetAttribute("State") :: string?) or "roam"
	local stateAt = (model:GetAttribute("StateAt") :: number?) or now
	local mood = (model:GetAttribute("Mood") :: string?) or "calm"
	local t = now - stateAt
	look.state = state
	Look.updatePuffs(look, now)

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

	-- The body turns toward the root's heading, smoothly. Latched, it is
	-- locked to the leg it bites, wrenching side to side.
	local rootBase = Canine.base(look.root.CFrame, kind)
	local latched = if state == "latch" then latchedBase(model, kind) else nil
	if latched then
		rootBase = latched
	end
	local facing = rootBase.LookVector
	if Vector3.new(facing.X, 0, facing.Z).Magnitude > 1e-3 then
		local target = math.atan2(-facing.X, -facing.Z)
		if latched then
			look.yaw = target + math.sin(now * LATCH_TUG_RATE) * LATCH_TUG
		else
			local diff = (target - look.yaw + math.pi) % (2 * math.pi) - math.pi
			local turn = TURN_RATE * dt
			look.yaw += math.clamp(diff * (1 - math.exp(-14 * dt)), -turn, turn)
		end
	end
	local base = CFrame.new(rootBase.Position) * CFrame.Angles(0, look.yaw, 0)
	local ahead = flatUnit(base.LookVector, AHEAD)
	if look.lastBase and dt > 0 then
		local moved = (base.Position - (look.lastBase :: Vector3)) / dt
		if moved.Magnitude > 120 then
			Look.plantFeet(look)
			moved = Vector3.zero
		end
		-- The replicated velocity is steadier than counting the distance moved
		-- between frames (positions arrive in network steps).
		local replicated = look.root.AssemblyLinearVelocity
		local measured = if replicated.Magnitude > 0.05 then replicated else moved
		look.velocity = look.velocity:Lerp(measured, 1 - math.exp(-8 * dt))
	end
	look.lastBase = base.Position
	local speed = Vector3.new(look.velocity.X, 0, look.velocity.Z).Magnitude
	if look.isMoving then
		look.isMoving = speed / s > MOVING_OFF
	else
		look.isMoving = speed / s > MOVING_ON
	end
	pickGait(look, speed)
	local skidding = state == "pounce" and t >= kind.pounce.land and t < kind.pounce.land + kind.pounce.slide
	if skidding then
		look.isMoving = false -- (no gait: it slides on its braced paws)
	end
	look.skid = approach(look.skid, if skidding then 1 else 0, 12, dt)
	local g = GAITS[look.gait]
	look.moving = approach(look.moving, if look.isMoving then 1 else 0, 6, dt)

	local want = wanted(look, state, t, mood)
	-- Off the ground? (the leap's own window, or really up in the air)
	local height = base.Position.Y - look.ground:y(base.Position, 40)
	look.wasAir = look.airborne
	look.airborne = (want.air or height > AIR_HEIGHT * s) and not want.folded
	look.air = approach(look.air, if look.airborne then 1 else 0, 16, dt)
	if look.airborne then
		-- The body rides its arc: nose up as it rises, down as it comes in.
		local across = math.max(Vector3.new(look.velocity.X, 0, look.velocity.Z).Magnitude, 6 * s)
		want.pitch = math.clamp(-math.atan2(look.velocity.Y, across) * 0.8, -0.5, 0.5)
		want.lift = 0
	elseif look.wasAir then
		look.landDip = 1 -- touched down: sink to take it
	end
	look.landDip = approach(look.landDip, 0, 6, dt)
	local cycle = look.phase * 2 * math.pi
	look.bobAmp = approach(look.bobAmp, g.bob, 5, dt)
	look.rockAmp = approach(look.rockAmp, g.rock, 5, dt)
	-- Walk and trot: two dips a cycle (one per footfall pair). Gallop: one
	-- big bound, highest in the stretched-out flight, lowest gathered, nose
	-- up as it launches off the hinds and down as the fronts take it.
	look.gallopMix = approach(look.gallopMix, if look.gait == "gallop" and look.isMoving and not look.airborne then 1 else 0, 6, dt)
	local gm = look.gallopMix
	local bound = math.cos(cycle - 2 * math.pi * GALLOP_STRETCH) -- 1 stretched .. -1 gathered
	local bob = -look.bobAmp * ((1 - gm) * (0.5 + 0.5 * math.cos(2 * cycle)) + gm * (0.5 - 0.5 * bound)) * look.moving
	-- (the pitch leads the bound a little: nose highest as the hinds drive,
	-- lowest as the fronts take the weight)
	local pitchBound = math.cos(cycle - 2 * math.pi * (GALLOP_STRETCH - 0.1))
	local rock = look.rockAmp * ((1 - gm) * math.sin(cycle) - gm * pitchBound) * look.moving
	local flex = bound * gm * look.moving
	-- Alive in its body (user 2026-12-02: "still looks a little stiff and not
	-- dynamic"): it leans into turns and its spine curves round them, its
	-- weight rolls from side to side with its steps, it dips forward as it
	-- speeds up and sits back as it brakes.
	if dt > 0 then
		local turned = (look.yaw - look.lastYaw + math.pi) % (2 * math.pi) - math.pi
		look.yawRate = approach(look.yawRate, turned / dt, 8, dt)
		look.accel = approach(look.accel, (speed - look.lastSpeed) / dt, 6, dt)
	end
	look.lastYaw, look.lastSpeed = look.yaw, speed
	local pace = math.clamp(speed / (10 * s), 0, 1)
	-- (yawRate + = turning left; roll + = leaning left: into the turn)
	local bank = math.clamp(look.yawRate * pace * 0.09, -0.22, 0.22) * look.moving
		+ math.clamp(look.yawRate * 0.07, -0.3, 0.3) * look.skid -- (swinging round in a skid: leans hard into it)
	local bend = math.clamp(look.yawRate * 0.16, -0.4, 0.4) * look.moving
	local weight = math.sin(cycle) * 0.045 * (1 - gm) * look.moving
	local surge = math.clamp(look.accel / s * 0.012, -0.12, 0.12)
	look.lift = approach(look.lift, want.lift, 10, dt)
	look.pitch = approach(look.pitch, want.pitch + surge, if look.airborne then 14 else 8, dt)
	local poseDir = want.pose.dir or (joint.nose - joint.neckTop)
	look.headOff = look.headOff:Lerp(want.pose.off, 1 - math.exp(-want.rate * dt))
	look.headDir = look.headDir:Lerp(poseDir.Unit, 1 - math.exp(-want.rate * dt))
	look.jawOpen = approach(look.jawOpen, want.jaw, want.jawRate, dt)
	local tailWant = if look.gait == "gallop" and look.moving > 0.5 and mood ~= "flee" then math.max(want.tail, 0.35) else want.tail
	look.tailLift = approach(look.tailLift, tailWant, 6, dt)

	local bodyCF = base
		* CFrame.new(PIVOT * s)
		* CFrame.Angles(-(look.pitch + rock), 0, bank + weight)
		* CFrame.new(-PIVOT * s)
		* CFrame.new(0, (look.lift + bob - 0.55 * look.landDip) * s, 0)
	stepLegs(look, base, bodyCF, want, dt, now)
	if want.skid and speed > 3 * s and now >= look.nextPuff then
		look.nextPuff = now + SKID_PUFF_EVERY
		local flatV = Vector3.new(look.velocity.X, 0, look.velocity.Z)
		for _, leg in look.legs do
			if (leg.front and puffRoll:NextNumber() < 0.7) or puffRoll:NextNumber() < 0.15 then
				local out = Vector3.new(puffRoll:NextNumber(-1, 1), 0, puffRoll:NextNumber(-1, 1))
				puffAt(look, leg.foot + Vector3.new(0, 0.3 * s, 0), puffRoll:NextNumber(1.0, 1.8) * s,
					flatV * 0.25 + out * 1.5 + Vector3.new(0, puffRoll:NextNumber(1, 2.5), 0), now)
			end
		end
	end

	-- Where every joint is this frame. Galloping, the spine stretches and
	-- gathers: the hind end and the front end slide apart and together, and
	-- the middle of the back arches up when gathered.
	local spineMid = (joint.withers.Z + joint.croup.Z) * 0.5
	local spineHalf = math.max(math.abs(joint.croup.Z - joint.withers.Z) * 0.5, 0.1)
	local function bodyJoint(name: string): Vector3
		local at = joint[name]
		local w = math.clamp((at.Z - spineMid) / spineHalf, -1.3, 1.3) -- + hind end, - front end
		if flex ~= 0 then
			local arch = math.max(0, 1 - w * w)
			at += Vector3.new(0, -flex * GALLOP_ARCH * arch, flex * GALLOP_FLEX * w)
		end
		-- curved round a turn: both ends drawn in toward its inside, a bow
		-- (the head and tail follow it further down)
		at += Vector3.new(-bend * 0.45 * (w * w - 0.3), 0, 0)
		return bodyCF:PointToWorldSpace(at * s)
	end
	local P: { [string]: Vector3 } = {}
	for _, name in { "croup", "loin", "ribs", "withers", "tailRoot" } do
		P[name] = bodyJoint(name)
	end
	-- Neck and head at their own lengths.
	-- The head nods with the front footfalls (walk and trot) or steadies
	-- against the bound (gallop: it rises as the body dips), and looks into
	-- turns.
	local nod = (1 - gm) * math.sin(2 * cycle + 0.6) * (if look.gait == "walk" then 0.1 else 0.06)
		+ gm * bound * 0.14
	local headBob = Vector3.new(-bend * 0.9, nod * look.moving, 0)
	local headAim = bodyCF:PointToWorldSpace((joint.neckTop + look.headOff + headBob) * s)
	local neckLength = (joint.neckTop - joint.withers).Magnitude * s
	local toHead = headAim - P.withers
	P.neckTop = P.withers + (if toHead.Magnitude > 1e-4 then toHead.Unit else bodyCF.LookVector) * neckLength
	P.nose = P.neckTop + bodyCF:VectorToWorldSpace(look.headDir).Unit * ((joint.nose - joint.neckTop).Magnitude * s)

	-- The tail: idles in a slow sway, swings with the stride, streams and
	-- whips with the bound, and swings out of a turn.
	local idleSway = math.sin(now * (if mood == "stalk" then 5 else 3)) * (if state == "down" then 0 else 0.3) * (1 - 0.6 * look.moving)
	local strideSway = math.sin(cycle + 1.2) * 0.32 * (1 - gm) * look.moving
	local sway = idleSway + strideSway - bend * 1.2
	local tailUp = look.tailLift + gm * bound * 0.3 * look.moving -- up as it stretches out, down gathered
	local function tailTo(from: Vector3, a: string, b: string, dir: Vector3): Vector3
		return from + bodyCF:VectorToWorldSpace(dir.Unit) * ((joint[b] - joint[a]).Magnitude * s)
	end
	-- (each joint lags the one before it: the swing travels down the tail)
	local lag1 = math.sin(cycle + 0.6) * 0.32 * (1 - gm) * look.moving
	P.tail1 = tailTo(P.tailRoot, "tailRoot", "tail1", Vector3.new(sway * 0.6, tailUp - 0.1, 1))
	P.tail2 = tailTo(P.tail1, "tail1", "tail2", Vector3.new(sway + (lag1 - strideSway) * 0.6, tailUp - 0.55, 1))
	P.tailTip = tailTo(P.tail2, "tail2", "tailTip", Vector3.new((sway + (lag1 - strideSway)) * 1.3, tailUp - 0.9, 0.9))

	local yaw = CFrame.lookAt(Vector3.zero, ahead) -- the heading only: paws stay level
	local right = yaw.RightVector
	for _, leg in look.legs do
		local x = leg.side
		leg.curl = approach(leg.curl, if leg.swing or leg.settle then math.sin(math.pi * leg.q) else 0, 30, dt)
		local swingCurl = leg.curl
		if leg.front then
			local toe = leg.shown + UP * (joint["toe" .. x].Y * s)
			local shoulder = bodyJoint("shoulder" .. x)
			local toWrist = yaw:VectorToWorldSpace((joint["wrist" .. x] - joint["toe" .. x]) * s)
			local elbow, wrist = ik2(shoulder, toe + toWrist,
				(joint["elbow" .. x] - joint["shoulder" .. x]).Magnitude * s,
				(joint["wrist" .. x] - joint["elbow" .. x]).Magnitude * s,
				-ahead)
			-- The paw hangs from the wrist; it curls back as it swings.
			local curl = CFrame.fromAxisAngle(right, -0.9 * swingCurl) -- a soft flick, not a flip
			P["shoulder" .. x], P["elbow" .. x], P["wrist" .. x] = shoulder, elbow, wrist
			P["toe" .. x] = wrist + curl:VectorToWorldSpace(-toWrist)
		else
			local toe = leg.shown + UP * (joint["htoe" .. x].Y * s)
			local hip = bodyJoint("hip" .. x)
			local toPaw = yaw:VectorToWorldSpace((joint["hpaw" .. x] - joint["htoe" .. x]) * s)
			-- The hock opens with the stride: a paw left behind the hip tips the
			-- hock forward (a dog's heel lifting at push-off), a paw reaching ahead
			-- tips it back a little. Held at its standing angle, a trailing leg
			-- could only straighten at the knee and looked bent the wrong way
			-- (user 2026-12-01: "the wolf legs are still so whack").
			-- studs (scale 1) the paw is ahead of where it stands at rest
			local reach = (toe - hip):Dot(ahead) / s + (joint["htoe" .. x].Z - joint["hip" .. x].Z)
			local tilt = math.clamp(-reach * HOCK_TILT, -0.25, 0.8)
			local toHock = CFrame.fromAxisAngle(right, -tilt):VectorToWorldSpace(yaw:VectorToWorldSpace((joint["hock" .. x] - joint["hpaw" .. x]) * s))
			local knee, hock = ik2(hip, toe + toPaw + toHock,
				(joint["knee" .. x] - joint["hip" .. x]).Magnitude * s,
				(joint["hock" .. x] - joint["knee" .. x]).Magnitude * s,
				ahead)
			-- A swinging hind paw folds FORWARD under the hock, toes hanging
			-- down: the opposite of a front paw. (It used the front paw's curl,
			-- so it kicked back behind the hock like a person's heel and the
			-- hock read as a forward knee: user 2026-12-01, "i think the wolve
			-- legs are inverted".)
			local fold = CFrame.fromAxisAngle(right, HOCK_FLEX * swingCurl)
			local droop = CFrame.fromAxisAngle(right, (HOCK_FLEX - TOE_DROOP) * swingCurl)
			local paw = hock - fold:VectorToWorldSpace(toHock)
			P["hip" .. x], P["knee" .. x], P["hock" .. x], P["hpaw" .. x] = hip, knee, hock, paw
			P["htoe" .. x] = paw - droop:VectorToWorldSpace(toPaw)
		end
	end

	-- The bone root rides the body frame (Body is welded to it); every bone
	-- is aimed from its joint to the next by the smallest turn from its rest
	-- direction, so it keeps its rest roll. (Rolling by a hint axis flipped
	-- a galloping shin ~175 degrees in one frame whenever it swung near the
	-- hint and the hint swapped: the leg twisted inside out, user 2026-12-01
	-- "legs are like inverted ... REALLY glitchy". No bone here turns near
	-- 180 degrees from rest, where the smallest turn is undefined.)
	local rootCF = bodyCF
	if look.rootPart then
		look.rootPart.CFrame = rootCF
	end
	local rootRot = rootCF.Rotation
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
		local restWorld = rootRot * rest
		local span = b - a
		local turned = restWorld
		if span.Magnitude > 1e-4 then
			turned = smallestTurn(restWorld.UpVector, span.Unit) * restWorld
		end
		local world = CFrame.new(a) * turned
		local parentBone = bone.Parent
		local parentCF = if parentBone and parentBone:IsA("Bone") then boneWorld[parentBone.Name] or rootCF else rootCF
		bone.Transform = (parentCF * bone.CFrame):ToObjectSpace(world)
		boneWorld[name] = world
	end

	-- Rigid pieces ride their bones; the jaw (and its teeth) swing on the hinge.
	local parts: { BasePart } = {}
	local frames: { CFrame } = {}
	for _, item in look.rigid do
		local boneCF = boneWorld[item.bone]
		if boneCF == nil then
			continue
		end
		local offset = CFrame.new(item.offset.Position * s) * item.offset.Rotation
		local cf
		if item.hinged then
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
