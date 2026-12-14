--[[
	Horses (server)
	Every horse in the world (2026-12-01): built, mounted, ridden, hitched.

	A horse is an invisible hull (Shared.Mounts.Horse) the device draws the
	Blender horse round (Client HorseRenderer). Players mount with the "Ride"
	prompt (G / d-pad down) and jump to get off; NPCs mount through
	Horses.mount. Who moves it:
	  a player rider  the movement simulation (Shared.Movement.Ride), on the
	                  server and predicted on the rider's device
	  hitched         the caravan it pulls (Caravans), hull anchored
	  anything else   this service's Heartbeat: an NPC's goal (Horses.drive)
	                  or, riderless, a slow wander round its home, grazing
	Acts (Horse.ACTS: neigh, rear, paw, shake, snort): Horses.act starts one
	(the Act / ActAt attributes; devices play it). A loose horse does one now
	and then between strolls. A player rider rears their horse with Roll (E /
	gamepad B): the simulation counts the presses on the rider (RideRear) and
	this service performs it, holding the horse still (Held) and tipping the
	rider back with it through the SeatWeld (Horse.seatWeldC0).
	All three steer with Horse.steer, so a horse handles the same whoever
	holds the reins.

	The test herd: three saddled horses at a hitching rail right of the spawn.

	API (other services):
	  Horses.spawn({ coat, tack, at, name, home })  -> Record
	  Horses.mount(record, humanoid) -> boolean      (NPC or player)
	  Horses.dismount(record)
	  Horses.drive(record, goal: Vector3?, gait: "walk"|"trot"|"gallop")
	  Horses.hitch(record, caravanName) / Horses.unhitch(record)
	  Horses.act(record, name) -> boolean            (false: busy with another)
	  Horses.get(model) -> Record?

	Architecture: Server, next to the NPCs.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Horse = require(ReplicatedStorage.Shared.Mounts.Horse)
local PromptKeys = require(ReplicatedStorage.Shared.Tables.PromptKeys)

local Horses = {}

Horses.Needs = {}

export type Record = {
	model: Model,
	hull: BasePart,
	humanoid: Humanoid,
	seat: Seat,
	push: LinearVelocity,
	prompt: ProximityPrompt,
	home: Vector3,
	rider: Humanoid?,
	player: Player?,
	hitched: string?,
	goal: Vector3?,
	gait: string,
	stamina: number,
	winded: boolean,
	nextWander: number,
	mood: string,
	nextAct: number, -- when a loose horse next does something of its own
	actUntil: number, -- the act it is in ends then (time())
	rearing: boolean,
	rearAsk: RBXScriptConnection?,
}

local PUSH_FORCE = 80000 -- horizontal; gravity and the Humanoid keep it on the ground
local ARRIVE = 2.5 -- studs from a goal counts as there
local WANDER_RADIUS = 10
local WANDER_GAP = { 5, 14 } -- seconds between a riderless horse's strolls
local ACT_GAP = { 7, 18 } -- seconds between a loose horse's acts
local IDLE_ACTS = { "snort", "shake", "paw", "snort", "shake", "paw", "neigh", "neigh", "rear" } -- drawn from evenly
local REAR_BELOW = 5 -- a ridden horse only rears from a stand or a walk (studs a second)
local HERD_AT = Vector3.new(24, 0, 0) -- the hitching rail, right of the spawn (spawn frame)

local records: { [Model]: Record } = {}
local folder: Folder
local roll = Random.new()

local function between(range: { number }): number
	return roll:NextNumber(range[1], range[2])
end

local function setMood(record: Record, mood: string)
	if record.mood ~= mood then
		record.mood = mood
		record.model:SetAttribute("Mood", mood)
	end
end

local function makePush(hull: BasePart): LinearVelocity
	local attachment = Instance.new("Attachment")
	attachment.Name = "StrideAttachment"
	attachment.Parent = hull
	local push = Instance.new("LinearVelocity")
	push.Name = "StridePush"
	push.Attachment0 = attachment
	push.RelativeTo = Enum.ActuatorRelativeTo.World
	push.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	push.ForceLimitsEnabled = true
	push.ForceLimitMode = Enum.ForceLimitMode.PerAxis
	push.MaxAxesForce = Vector3.new(PUSH_FORCE, 0, PUSH_FORCE)
	push.Enabled = false
	push.Parent = hull
	return push
end

local function setSeatWeld(record: Record, rear: number)
	local weld = record.seat:FindFirstChild("SeatWeld")
	if weld and weld:IsA("Weld") then
		weld.C0 = Horse.seatWeldC0(rear)
		weld.C1 = CFrame.new()
	end
end

-- Start an act. False when the horse is in the middle of another.
function Horses.act(record: Record, name: string): boolean
	local length = Horse.ACTS[name]
	local now = time()
	if length == nil or now < record.actUntil or record.hitched then
		return false
	end
	record.actUntil = now + length
	record.model:SetAttribute("Act", name)
	record.model:SetAttribute("ActAt", Workspace:GetServerTimeNow())
	if name == "rear" then
		record.rearing = true
		record.goal = nil
		record.model:SetAttribute("Held", true)
	end
	return true
end

-- A rearing horse: its rider tips back with it; it comes down where it stood.
local function rearFrame(record: Record)
	local at = record.model:GetAttribute("ActAt")
	local t = if type(at) == "number" then Workspace:GetServerTimeNow() - at else math.huge
	if t >= Horse.ACTS.rear then
		record.rearing = false
		record.model:SetAttribute("Held", nil)
		setSeatWeld(record, 0)
		return
	end
	setSeatWeld(record, Horse.rearAmount(t))
end

-- Whoever just sat down or got up.
local function occupantChanged(record: Record)
	local humanoid = record.seat.Occupant
	local model = record.model
	if humanoid then
		local character = humanoid.Parent :: Model
		local player = Players:GetPlayerFromCharacter(character)
		record.rider = humanoid
		record.player = player
		record.goal = nil
		character:SetAttribute(Horse.RIDING_ATTRIBUTE, model.Name)
		model:SetAttribute("Rider", character.Name)
		record.prompt.Enabled = false
		setMood(record, "calm")
		if player then
			-- The simulation carries stamina on the rider while they ride.
			character:SetAttribute("RideStamina", record.stamina)
			character:SetAttribute("RideWinded", record.winded or nil)
			model:SetAttribute("RiderPlayer", player.UserId)
			-- Roll, pressed in the saddle, asks for a rear (Shared.Movement.Ride counts the presses).
			record.rearAsk = character:GetAttributeChangedSignal("RideRear"):Connect(function()
				local velocity = record.hull.AssemblyLinearVelocity
				if Vector3.new(velocity.X, 0, velocity.Z).Magnitude < REAR_BELOW then
					Horses.act(record, "rear")
				end
			end)
		end
		-- The SeatWeld puts the rider's root above the seat (the hip joints on the saddle).
		setSeatWeld(record, 0)
	else
		if record.rearAsk then
			record.rearAsk:Disconnect()
			record.rearAsk = nil
		end
		local old = record.rider
		if old and old.Parent then
			local character = old.Parent :: Model
			if record.player then
				record.stamina = (character:GetAttribute("RideStamina") :: number?) or record.stamina
				record.winded = character:GetAttribute("RideWinded") == true
			end
			character:SetAttribute(Horse.RIDING_ATTRIBUTE, nil)
			character:SetAttribute("RideStamina", nil)
			character:SetAttribute("RideWinded", nil)
			character:SetAttribute("RideRear", nil)
			character:SetAttribute("RideRearHeld", nil)
		end
		record.rider = nil
		record.player = nil
		record.goal = nil
		record.home = record.hull.Position
		record.nextWander = time() + between(WANDER_GAP)
		model:SetAttribute("Rider", nil)
		model:SetAttribute("RiderPlayer", nil)
		record.push.VectorVelocity = Vector3.zero
		record.prompt.Enabled = record.hitched == nil
	end
end

function Horses.spawn(options: { coat: string?, tack: string?, at: CFrame, name: string?, home: Vector3? }): Record
	local coat = options.coat or Horse.COAT_ORDER[roll:NextInteger(1, #Horse.COAT_ORDER)]
	local model = Instance.new("Model")
	model.Name = options.name or `{coat} Horse`
	model:SetAttribute("Coat", coat)
	model:SetAttribute("Tack", options.tack or "saddle")
	model:SetAttribute("Mood", "calm")
	model:SetAttribute("Stamina", Horse.STAMINA.max)

	local hull = Instance.new("Part")
	hull.Name = "HumanoidRootPart"
	hull.Size = Horse.HULL
	hull.Transparency = 1
	hull.CanCollide = true
	hull.CanQuery = false
	hull.CanTouch = false
	hull.CustomPhysicalProperties = PhysicalProperties.new(1.2, 0.3, 0, 1, 1)
	hull.CFrame = options.at * CFrame.new(0, Horse.ROOT_Y, 0)
	hull.Parent = model
	model.PrimaryPart = hull

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.HipHeight = Horse.HIP_HEIGHT
	humanoid.AutoRotate = false
	humanoid.WalkSpeed = 0 -- the StridePush carries it; the Humanoid only holds it up
	humanoid.JumpPower = 0
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, false)
	humanoid.Parent = model

	-- The saddle: a hidden Seat at the rider's hips. CanTouch off, so nobody
	-- sits by bumping into it; Seat:Sit (the prompt, an NPC) still works.
	local seat = Instance.new("Seat")
	seat.Name = "Saddle"
	seat.Size = Vector3.new(1, 0.2, 1)
	seat.Transparency = 1
	seat.CanCollide = false
	seat.CanQuery = false
	seat.CanTouch = false
	seat.Massless = true
	seat:SetAttribute(Horse.SEAT_ATTRIBUTE, true)
	seat.CFrame = hull.CFrame * Horse.seatOffset()
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = hull
	weld.Part1 = seat
	weld.Parent = seat
	seat.Parent = model

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RidePrompt"
	prompt.ActionText = "Ride"
	prompt.ObjectText = model.Name
	PromptKeys.apply(prompt, PromptKeys.rideGamepad)
	prompt.HoldDuration = 0.2
	prompt.MaxActivationDistance = 9 * Horse.SIZE
	prompt.RequiresLineOfSight = false
	prompt.Parent = hull

	local record: Record = {
		model = model,
		hull = hull,
		humanoid = humanoid,
		seat = seat,
		push = makePush(hull),
		prompt = prompt,
		home = options.home or hull.Position,
		rider = nil,
		player = nil,
		hitched = nil,
		goal = nil,
		gait = "walk",
		stamina = Horse.STAMINA.max,
		winded = false,
		nextWander = time() + between(WANDER_GAP),
		mood = "calm",
		nextAct = time() + between(ACT_GAP),
		actUntil = 0,
		rearing = false,
		rearAsk = nil,
	}
	records[model] = record

	seat:GetPropertyChangedSignal("Occupant"):Connect(function()
		occupantChanged(record)
	end)
	seat.ChildAdded:Connect(function(child)
		if child.Name == "SeatWeld" and child:IsA("Weld") then
			child.C0 = Horse.seatWeldC0()
			child.C1 = CFrame.new()
		end
	end)
	prompt.Triggered:Connect(function(player)
		local character = player.Character
		local rider = character and character:FindFirstChildOfClass("Humanoid")
		if rider and rider.Health > 0 and rider.SeatPart == nil then
			Horses.mount(record, rider)
		end
	end)

	model.Parent = folder
	CollectionService:AddTag(model, Horse.TAG)
	return record
end

function Horses.get(model: Model): Record?
	return records[model]
end

function Horses.mount(record: Record, humanoid: Humanoid): boolean
	if record.seat.Occupant or record.hitched or humanoid.SeatPart then
		return false
	end
	record.seat:Sit(humanoid)
	return record.seat.Occupant == humanoid
end

function Horses.dismount(record: Record)
	local rider = record.seat.Occupant
	if rider == nil then
		return
	end
	local weld = record.seat:FindFirstChild("SeatWeld")
	if weld then
		weld:Destroy()
	end
	rider.Sit = false
end

-- An NPC rider's (or anyone's) order: go to `goal` at `gait`; nil stops.
function Horses.drive(record: Record, goal: Vector3?, gait: string?)
	record.goal = goal
	record.gait = gait or "trot"
end

function Horses.hitch(record: Record, caravanName: string)
	Horses.dismount(record)
	record.hitched = caravanName
	record.goal = nil
	record.push.Enabled = false
	record.hull.Anchored = true
	record.prompt.Enabled = false
	record.model:SetAttribute("Hitched", caravanName)
	record.model:SetAttribute("Tack", "harness")
	setMood(record, "calm")
end

function Horses.unhitch(record: Record)
	record.hitched = nil
	record.hull.Anchored = false
	record.home = record.hull.Position
	record.prompt.Enabled = record.seat.Occupant == nil
	record.model:SetAttribute("Hitched", nil)
	record.model:SetAttribute("Tack", "none")
end

-- Where a riderless, unhitched horse wants to go: now and then a stroll
-- near home; in between it grazes.
local function wander(record: Record, now: number)
	local acting = now < record.actUntil
	if record.goal == nil and not acting and now >= record.nextWander then
		local angle = roll:NextNumber(0, 2 * math.pi)
		local reach = roll:NextNumber(3, WANDER_RADIUS)
		record.goal = record.home + Vector3.new(math.cos(angle) * reach, 0, math.sin(angle) * reach)
		record.gait = "walk"
		record.nextWander = now + between(WANDER_GAP)
	elseif record.goal == nil and not acting and now >= record.nextAct then
		-- Standing about: it snorts, shakes, paws the ground, calls, now and then rears.
		Horses.act(record, IDLE_ACTS[roll:NextInteger(1, #IDLE_ACTS)])
		record.nextAct = now + between(ACT_GAP)
		record.nextWander = math.max(record.nextWander, record.actUntil + 1)
	end
	setMood(record, if record.goal then "calm" else "graze")
end

local function frame(record: Record, now: number, dt: number)
	local hull = record.hull
	if record.rider == nil then
		wander(record, now)
	end
	local move = Vector3.zero
	local goal = record.goal
	if goal then
		local offset = Vector3.new(goal.X - hull.Position.X, 0, goal.Z - hull.Position.Z)
		if offset.Magnitude < ARRIVE then
			record.goal = nil
		else
			move = offset.Unit * (if record.gait == "walk" then 0.5 else 1)
		end
	end
	local gallop = record.gait == "gallop" and not record.winded and move.Magnitude > 0
	local velocity = hull.AssemblyLinearVelocity
	local moving = Vector3.new(velocity.X, 0, velocity.Z).Magnitude > 0.1
	if move.Magnitude == 0 and not moving then
		if record.push.Enabled then
			record.push.Enabled = false
		end
	else
		local stride, turned, speed = Horse.steer(hull.CFrame, velocity, move, gallop, dt)
		hull.CFrame = turned
		record.push.VectorVelocity = stride
		if not record.push.Enabled then
			record.push.Enabled = true
		end
		gallop = gallop and speed > Horse.SPEED.trot
	end
	record.stamina, record.winded = Horse.breathe(record.stamina, record.winded, gallop, dt)
end

local function spawnFrame(): CFrame
	local spawn = Workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	local base = if spawn then CFrame.new(spawn.Position) * spawn.CFrame.Rotation else CFrame.new()
	return base * CFrame.new(0, -(if spawn then spawn.Size.Y / 2 else 0), 0)
end

-- The test herd at a hitching rail: three saddled horses, standing nose to the rail.
local function herd()
	local at = spawnFrame() * CFrame.new(HERD_AT)
	local rail = Instance.new("Model")
	rail.Name = "HitchingRail"
	local wood = Color3.fromRGB(120, 84, 52)
	local size = Horse.SIZE -- the rail suits the horse: chest high, room between them
	for _, x in { -6 * size, 0, 6 * size } do
		local post = Instance.new("Part")
		post.Anchored = true
		post.Size = Vector3.new(0.6, 4 * size, 0.6)
		post.CFrame = at * CFrame.new(-2.5, 2 * size, x)
		post.Color = wood
		post.Material = Enum.Material.Wood
		post.Parent = rail
	end
	local bar = Instance.new("Part")
	bar.Anchored = true
	bar.Size = Vector3.new(0.4, 0.4, 13 * size)
	bar.CFrame = at * CFrame.new(-2.5, 3.6 * size, 0)
	bar.Color = wood
	bar.Material = Enum.Material.Wood
	bar.Parent = rail
	rail.Parent = folder
	for i, coat in { "Bay", "Palomino", "Black" } do
		local spot = at * CFrame.new(-2.5 + 6.3 * size, 0, (i - 2) * 4.5 * size) * CFrame.Angles(0, math.pi / 2, 0) -- facing -x: the rail
		Horses.spawn({ coat = coat, tack = "saddle", at = spot, name = `{coat} Horse` })
	end
end

function Horses.init(_registry) end

function Horses.start()
	folder = Instance.new("Folder")
	folder.Name = "Horses"
	folder.Parent = Workspace
	herd()

	RunService.Heartbeat:Connect(function(dt)
		local now = time()
		for _, record in records do
			if record.model.Parent == nil then
				records[record.model] = nil
			elseif record.hitched == nil and record.player == nil then
				frame(record, now, dt)
			end
			if record.rearing then
				rearFrame(record)
			end
		end
		-- The device shows how winded a horse is (rounded, so it isn't sent every frame).
		for _, record in records do
			local shown = math.floor(record.stamina + 0.5)
			if record.player == nil and record.model:GetAttribute("Stamina") ~= shown then
				record.model:SetAttribute("Stamina", shown)
			end
		end
	end)
end

return Horses
