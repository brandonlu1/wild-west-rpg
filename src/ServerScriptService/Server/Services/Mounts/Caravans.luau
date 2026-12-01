--[[
	Caravans (server)
	The covered wagon and its two-horse team (user, 2026-12-01: "the caravan
	will be pulled by 2 horses"). Shapes and frames: Shared.Mounts.Caravan
	and Shared.Tables.CaravanMesh; the device draws it (CaravanRenderer).

	The test caravan: a teamster on the bench drives a freight wagon round a
	long oval behind the spawn (Caravan.route), halting at the top of each
	bend, with an outrider on a saddled horse riding alongside (an NPC
	mounted through Horses.mount and steered through Horses.drive).

	It moves kinematically: the server walks the team along the route and
	drags the kingpin and the rear axle behind it (Caravan.follow), then
	places the anchored wagon hull, the front gear and both horses' hulls
	(Horses.hitch anchors them) on the ground. No physics joints: nothing to
	shake loose or tip over. The device smooths what it is sent.

	API: Caravans.spawn(at: CFrame, name) -> record (built and hitched, standing still)
	     Caravans.hitch(record, left, right) / Caravans.unhitch(record)

	Architecture: Server. Design: "Caravans and holdups" (coaches, freight
	wagons on fixed routes; robbing comes later).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Animate = require(ReplicatedStorage.Shared.Movement.Animate)
local Caravan = require(ReplicatedStorage.Shared.Mounts.Caravan)
local CaravanMesh = require(ReplicatedStorage.Shared.Tables.CaravanMesh)
local Horse = require(ReplicatedStorage.Shared.Mounts.Horse)

local Caravans = {}

Caravans.Needs = { "Horses" }

type HorseRecord = any

export type Record = {
	model: Model,
	hull: BasePart,
	gear: BasePart,
	bench: Seat,
	left: HorseRecord?,
	right: HorseRecord?,
	team: Vector3, -- the ground point between the horses
	heading: Vector3, -- the team's facing
	kingpin: Vector3,
	rear: Vector3,
	speed: number,
	route: { Vector3 }?,
	target: number,
	haltUntil: number,
}

type Npc = { model: Model, humanoid: Humanoid, rig: any }

local LOOKAHEAD = 7 -- studs ahead of the team the route is aimed at
local ARRIVE = 4

local services
local folder: Folder
local records: { Record } = {}
local npcs: { Npc } = {}
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude

local function refreshFilter()
	local skip: { Instance } = { folder }
	local horses = Workspace:FindFirstChild("Horses")
	if horses then
		table.insert(skip, horses)
	end
	local hitboxes = Workspace:FindFirstChild("Hitboxes")
	if hitboxes then
		table.insert(skip, hitboxes)
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(skip, player.Character)
		end
	end
	params.FilterDescendantsInstances = skip
end

local function groundAt(p: Vector3): number
	local hit = Workspace:Raycast(p + Vector3.new(0, 12, 0), Vector3.new(0, -40, 0), params)
	return if hit then hit.Position.Y else p.Y
end

local function part(name: string, size: Vector3, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Transparency = 1
	p.Anchored = false
	p.CanCollide = true
	p.CanQuery = false
	p.CanTouch = false
	p.Parent = parent
	return p
end

local function weld(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = b
end

local function objectValue(name: string, value: Instance?, parent: Instance): ObjectValue
	local found = parent:FindFirstChild(name)
	local v: ObjectValue
	if found and found:IsA("ObjectValue") then
		v = found
	else
		v = Instance.new("ObjectValue")
		v.Name = name
		v.Parent = parent
	end
	v.Value = value
	return v
end

-- An R15 NPC in work clothes (teamster, outrider), played by the shared Animate.
local function person(name: string, shirt: Color3, pants: Color3): Npc
	local description = Instance.new("HumanoidDescription")
	description.TorsoColor = shirt
	description.LeftArmColor = shirt
	description.RightArmColor = shirt
	description.LeftLegColor = pants
	description.RightLegColor = pants
	description.HeadColor = Color3.fromRGB(222, 180, 142)
	local model = Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	model.Name = name
	local defaultAnimate = model:FindFirstChild("Animate")
	if defaultAnimate then
		defaultAnimate:Destroy()
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.BreakJointsOnDeath = false
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	model.Parent = folder
	local npc: Npc = {
		model = model,
		humanoid = humanoid,
		rig = { character = model, humanoid = humanoid, root = root, animator = animator },
	}
	table.insert(npcs, npc)
	return npc
end

-- Where everything goes this frame, from the team point, kingpin and rear axle.
local function place(record: Record)
	local k, r = record.kingpin, record.rear
	local ky, ry = groundAt(k), groundAt(r)
	local kg, rg = Vector3.new(k.X, ky, k.Z), Vector3.new(r.X, ry, r.Z)
	record.kingpin, record.rear = kg, rg
	-- The wagon frame: ground under the bed's middle, along rear axle -> kingpin.
	local wagonLook = (kg - rg).Unit
	local middle = (kg + rg) / 2
	local wagon = CFrame.lookAt(middle, middle + wagonLook)
	-- The gear frame: on the ground under the kingpin, facing the team.
	local toTeam = Vector3.new(record.team.X - kg.X, 0, record.team.Z - kg.Z)
	local gearLook = if toTeam.Magnitude > 1e-3 then toTeam.Unit else Vector3.new(wagonLook.X, 0, wagonLook.Z).Unit
	local gear = CFrame.lookAt(kg, kg + gearLook)

	local parts: { BasePart } = { record.hull, record.gear }
	local frames: { CFrame } = { Caravan.hullFrame(wagon), gear }
	for side, horse in { [1] = record.right, [-1] = record.left } do
		if horse then
			local at = gear * CFrame.new(side * CaravanMesh.teamX, 0, CaravanMesh.teamZ)
			local y = groundAt(at.Position)
			local spot = CFrame.new(at.X, y, at.Z) * at.Rotation
			table.insert(parts, horse.hull)
			table.insert(frames, spot * CFrame.new(0, Horse.ROOT_Y, 0))
		end
	end
	Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
end

function Caravans.hitch(record: Record, left: HorseRecord, right: HorseRecord)
	local horses = services.Horses
	horses.hitch(left, record.model.Name)
	horses.hitch(right, record.model.Name)
	record.left, record.right = left, right
	local team = record.model:FindFirstChild("Team") or Instance.new("Folder")
	team.Name = "Team"
	team.Parent = record.model
	objectValue("Left", left.model, team)
	objectValue("Right", right.model, team)
	place(record)
end

function Caravans.unhitch(record: Record)
	for _, horse in { record.left, record.right } do
		if horse then
			services.Horses.unhitch(horse)
		end
	end
	record.left, record.right = nil, nil
	local team = record.model:FindFirstChild("Team")
	if team then
		team:Destroy()
	end
	record.speed = 0
end

-- A wagon standing at `at` (ground, facing its way), its team in harness.
function Caravans.spawn(at: CFrame, name: string): Record
	local model = Instance.new("Model")
	model.Name = name
	local hull = part("HumanoidRootPart", Caravan.HULL, model)
	hull.Anchored = true
	hull.CFrame = Caravan.hullFrame(at)
	model.PrimaryPart = hull
	local bonnet = part("Bonnet", Caravan.BONNET, model)
	bonnet.CFrame = at * CFrame.new(Caravan.BONNET_AT)
	bonnet.Massless = true
	weld(hull, bonnet)
	local bench = Instance.new("Seat")
	bench.Name = "Bench"
	bench.Size = Vector3.new(3, 0.2, 1)
	bench.Transparency = 1
	bench.CanCollide = false
	bench.CanQuery = false
	bench.CanTouch = false
	bench.Massless = true
	-- A chair seat: the rider's root goes about 1.5 above the seat's top (Roblox's own SeatWeld).
	bench.CFrame = at * CFrame.new(CaravanMesh.bench - Vector3.new(0, 0.55, 0))
	weld(hull, bench)
	bench.Parent = model
	local gear = part("Gear", Vector3.new(0.4, 0.4, 0.4), model)
	gear.Anchored = true
	gear.CanCollide = false
	gear.CFrame = at * CFrame.new(CaravanMesh.kingpin)
	objectValue("Driver", nil, model)
	model.Parent = folder
	CollectionService:AddTag(model, Caravan.TAG)

	local look = at.LookVector
	local kingpin = at:PointToWorldSpace(CaravanMesh.kingpin)
	local record: Record = {
		model = model,
		hull = hull,
		gear = gear,
		bench = bench,
		left = nil,
		right = nil,
		team = kingpin + look * Caravan.TONGUE,
		heading = Vector3.new(look.X, 0, look.Z).Unit,
		kingpin = kingpin,
		rear = at:PointToWorldSpace(CaravanMesh.rearAxle * Vector3.new(1, 0, 1)),
		speed = 0,
		route = nil,
		target = 1,
		haltUntil = 0,
	}
	table.insert(records, record)
	return record
end

-- The team walks toward a point a little way along the route; the wagon follows.
local function drive(record: Record, now: number, dt: number)
	local route = record.route
	if route == nil or record.left == nil or record.right == nil then
		return
	end
	local goal = route[record.target]
	local offset = Vector3.new(goal.X - record.team.X, 0, goal.Z - record.team.Z)
	if offset.Magnitude < LOOKAHEAD then
		if table.find(Caravan.STOPS, record.target) and record.haltUntil < now - Caravan.STOP_SECONDS then
			record.haltUntil = now + Caravan.STOP_SECONDS
		end
		record.target = record.target % #route + 1
		goal = route[record.target]
		offset = Vector3.new(goal.X - record.team.X, 0, goal.Z - record.team.Z)
	end
	local want = if now < record.haltUntil then 0 else Caravan.SPEED
	if record.speed < want then
		record.speed = math.min(want, record.speed + Caravan.ACCEL * dt)
	else
		record.speed = math.max(want, record.speed - Caravan.ACCEL * 1.6 * dt)
	end
	if record.speed <= 0 then
		return
	end
	-- Turn the team toward the goal at a limited rate.
	if offset.Magnitude > 1e-3 then
		local heading = record.heading
		local wantDir = offset.Unit
		local angle = math.atan2(-heading:Cross(wantDir).Y, heading:Dot(wantDir))
		local turn = math.clamp(angle, -Caravan.TURN * dt, Caravan.TURN * dt)
		record.heading = CFrame.Angles(0, -turn, 0):VectorToWorldSpace(heading)
	end
	record.team += record.heading * record.speed * dt
	record.kingpin, record.rear = Caravan.follow(record.team, record.kingpin, record.rear)
	-- Never let the front gear come round further than the bed allows.
	local wagonLook = record.kingpin - record.rear
	local gearLook = record.team - record.kingpin
	local lock = Caravan.lock(gearLook, wagonLook)
	if math.abs(lock) > Caravan.MAX_LOCK then
		local clamped = math.sign(lock) * Caravan.MAX_LOCK
		local flat = Vector3.new(wagonLook.X, 0, wagonLook.Z).Unit
		local dir = CFrame.Angles(0, -clamped, 0):VectorToWorldSpace(flat)
		record.team = record.kingpin + dir * Caravan.TONGUE
		record.heading = dir
	end
	place(record)
end

-- The outrider keeps beside the team, on its left, a little behind the
-- lead: it aims a few studs past its spot so it keeps walking with the
-- wagon, and reins in when it gets ahead or the wagon halts.
local function escort(rider: { horse: HorseRecord, caravan: Record })
	local caravan = rider.caravan
	local heading = caravan.heading
	local spot = caravan.team - CFrame.lookAt(Vector3.zero, heading):VectorToWorldSpace(Vector3.new(6, 0, -2))
	local horse = rider.horse
	local offset = Vector3.new(spot.X - horse.hull.Position.X, 0, spot.Z - horse.hull.Position.Z)
	local gap = offset.Magnitude
	local ahead = -offset:Dot(heading)
	if ahead > 1.5 or (caravan.speed < 0.5 and gap < 3) then
		services.Horses.drive(horse, nil)
		return
	end
	local gait = if gap > 30 then "gallop" elseif gap > 8 then "trot" else "walk"
	services.Horses.drive(horse, spot + heading * 6, gait)
end

function Caravans.init(registry)
	services = registry
end

function Caravans.start()
	folder = Instance.new("Folder")
	folder.Name = "Caravans"
	folder.Parent = Workspace
	refreshFilter()

	-- The test caravan, standing at the start of its loop.
	local spawn = Workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	local base = if spawn then CFrame.new(spawn.Position - Vector3.new(0, spawn.Size.Y / 2, 0)) * spawn.CFrame.Rotation else CFrame.new()
	local route = {}
	for _, p in Caravan.route() do
		local w = base:PointToWorldSpace(p)
		table.insert(route, Vector3.new(w.X, groundAt(w), w.Z))
	end
	-- The team at route point 1, on the straight heading toward the far bend
	-- (+z in the spawn frame); the wagon behind it.
	local teamAt = route[1]
	local heading = (route[2] - route[1]) * Vector3.new(1, 0, 1)
	heading = if heading.Magnitude > 1e-3 then heading.Unit else base.LookVector
	local straight = base:VectorToWorldSpace(Vector3.new(0, 0, 1))
	local kingpin = teamAt - straight * Caravan.TONGUE
	local middle = kingpin - straight * (-CaravanMesh.kingpin.Z)
	local at = CFrame.lookAt(Vector3.new(middle.X, groundAt(middle), middle.Z), Vector3.new(middle.X, groundAt(middle), middle.Z) + straight)
	local record = Caravans.spawn(at, "Freight Wagon")
	record.route = route
	record.target = 2
	record.heading = Vector3.new(straight.X, 0, straight.Z).Unit
	record.team = Vector3.new(teamAt.X, teamAt.Y, teamAt.Z)

	local horses = services.Horses
	local left = horses.spawn({ coat = "Chestnut", tack = "harness", at = at, name = "Wagon Horse (near)" })
	local right = horses.spawn({ coat = "Bay", tack = "harness", at = at, name = "Wagon Horse (off)" })
	Caravans.hitch(record, left, right)

	-- The teamster takes the bench.
	local teamster = person("Teamster", Color3.fromRGB(176, 140, 96), Color3.fromRGB(70, 62, 56))
	teamster.model:PivotTo(record.bench.CFrame * CFrame.new(0, 3, 0))
	record.bench:Sit(teamster.humanoid)
	objectValue("Driver", teamster.model, record.model)

	-- The outrider, saddled up beside the team.
	local rider = person("Outrider", Color3.fromRGB(120, 54, 44), Color3.fromRGB(58, 52, 48))
	local mountAt = CFrame.new(record.team) * CFrame.lookAt(Vector3.zero, record.heading).Rotation * CFrame.new(-6, 0, 2)
	local mount = horses.spawn({ coat = "Grey", tack = "saddle", at = CFrame.new(mountAt.X, groundAt(mountAt.Position), mountAt.Z) * mountAt.Rotation, name = "Outrider's Horse" })
	rider.model:PivotTo(mount.seat.CFrame * CFrame.new(0, 3, 0))
	horses.mount(mount, rider.humanoid)
	local escorts = { { horse = mount, caravan = record } }

	local lastFilter = 0
	RunService.Heartbeat:Connect(function(dt)
		local now = time()
		if now - lastFilter > 1 then
			lastFilter = now
			refreshFilter()
		end
		for _, caravan in records do
			if caravan.model.Parent then
				drive(caravan, now, dt)
			end
		end
		for _, e in escorts do
			if e.horse.rider then
				escort(e)
			end
		end
		for i = #npcs, 1, -1 do
			local npc = npcs[i]
			if npc.model.Parent == nil then
				table.remove(npcs, i)
			else
				pcall(Animate.step, npc.rig, now, dt)
			end
		end
	end)
end

return Caravans
