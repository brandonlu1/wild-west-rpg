--[[
	Scorpions (server)
	Giant Scorpions: monsters that keep their distance and throw boulders,
	and sting anyone who gets too close (user, 2026-12-01: "these scorpions
	will try to stay a distance away from the player and will throw things at
	them. but they will melee if you get too close").

	Each lives in a den, a patch of sand with boulders lying about (real
	cover: they block bullets and players). One den, left of the spawn, for
	testing: COUNT scorpions in it.

	What it does (think() picks, THINK seconds apart; frame() runs the timings):
	  Keep away  with a player in range it backs off inside KEEP.near studs,
	             closes in past KEEP.far, and side-steps in between, always
	             turning to face them
	  Boulder    every THROW_GAP seconds: walks to the nearest boulder lying in
	             the den (not one next to the player), picks it up with both
	             claws and throws it in an arc at where the player is heading.
	             With none near, it claws a new one out of the sand. A direct
	             hit does THROW.damage; everyone else near where it lands takes
	             THROW.splash. Taken boulders grow back elsewhere in the den
	  Sting      a player within STING_REACH: the tail rears up and stabs the
	             ground in front (STING.point, STING.radius). Its stinger stays
	             in the sand for most of a second afterwards: the opening
	  Wander     nobody in range: ambles round its den. After CALM seconds
	             without a fight it heals to full

	Timings, shapes and where the stinger and boulder land are in
	Shared.Monsters.Scorpion, which devices use to draw the same thing
	(Client ScorpionRenderer). The server's model is only an invisible hull
	with a Humanoid (it walks), the hitboxes, and the attributes clients read:
	State, StateAt (workspace:GetServerTimeNow()), CarrySeed, CarryFrom.
	Boulder flights are NpcEvents: "boulderThrow" when one leaves the claws
	(enough to draw the whole arc) and "boulderLand" when it hits.

	Players take damage straight off the Humanoid (like PlayerHitboxes does
	for NPC bullets); a ForceField blocks it.

	To build: fold into NpcDirector -> Brain once those exist; dens from the
	world map instead of DEN_OFFSET; knockback on players (Server Authority
	movement needs it done in the simulation).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Boulder = require(ReplicatedStorage.Shared.Monsters.Boulder)
local Net = require(ReplicatedStorage.Shared.Net)
local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)
local Scorpion = require(ReplicatedStorage.Shared.Monsters.Scorpion)

local Scorpions = {}

Scorpions.Needs = { "Entities", "PlayerHitboxes" }

local TYPE = NpcTypes.GiantScorpion
local COUNT = 1
-- The den: this far left of and ahead of the spawn, this wide.
local DEN_OFFSET = Vector3.new(-70, 0, -30)
local DEN_RADIUS = 32
local BOULDERS = 6 -- lying in the den at once
local REGROW = { 6, 10 } -- seconds before a taken boulder grows back

local AGGRO = 60 -- studs: a player this close (and near the den) is a target
local LEASH = DEN_RADIUS + 30 -- it lets go of a player this far from the den
local KEEP = { near = 16, far = 34 } -- the distance it likes to fight from
local STING_REACH = 10.5 -- root to target: close enough for the sting to land
local SPEED = { wander = 4, move = 9 }
local TURN_RATE = 3.2 -- radians a second
local TURN_FAST = 5 -- while lining up an attack
local FETCH_REACH = 24 -- a boulder this close to it is worth walking to
local FETCH_NEAR_TARGET = 10 -- but not one this close to the player
local FETCH_GIVE_UP = 5 -- seconds walking to one before digging instead
local ARRIVED = 1.0
local THROW_GAP = { 2.5, 4.5 }
local STING_GAP = { 1.2, 2.2 }
local FLIP_GAP = { 1.5, 3.5 }
local LEAD = 0.6 -- share of a moving target's travel it throws ahead
local HIT_REACH = Scorpion.BOULDER_RADIUS + 1.6 -- boulder centre to a player's root for a direct hit
local CALM = 8 -- seconds without a target before it heals
local THINK = 1 / TYPE.thinkRate
local DOWN_FOR = 2.5 -- seconds lying there knocked out before it vanishes
local RESPAWN = 15

type Rock = { model: Model, position: Vector3, seed: number, claimed: boolean }

type Npc = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	record: any,
	state: string,
	stateAt: number,
	target: Player?,
	lastAim: Vector3?, -- where the target last stood (a throw goes there if it is lost)
	mode: string, -- in "roam": "wander", "keep" or "fetch"
	goal: Vector3?,
	rock: Rock?,
	fetchSince: number,
	side: number,
	nextFlip: number,
	nextThrow: number,
	nextSting: number,
	nextThink: number,
	calmSince: number,
	stung: boolean, -- this sting's damage has been dealt
	thrown: boolean, -- this throw's boulder has left
	took: boolean, -- this grab or dig has the boulder in its claws
	carrySeed: number?,
}

type Flight = {
	id: number,
	origin: Vector3,
	velocity: Vector3,
	at: number,
	flight: number,
	last: Vector3,
}

local services
local folder: Folder
local rockFolder: Folder
local npcs: { Npc } = {}
local rocks: { Rock } = {}
local flights: { Flight } = {}
local nextFlightId = 0
local roll = Random.new()

local function clock(): number
	return Workspace:GetServerTimeNow()
end

local function between(range: { number }): number
	return roll:NextNumber(range[1], range[2])
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function denCentre(): Vector3
	local spawn = Workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	local frame = if spawn then spawn.CFrame else CFrame.new()
	local point = frame:PointToWorldSpace(DEN_OFFSET)
	return Vector3.new(point.X, 0, point.Z)
end

-- Raycasts skip every body, hitbox and the scorpions themselves.
local function worldParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip = services.Entities.bodies()
	for _, item in services.PlayerHitboxes.characters() do
		table.insert(skip, item)
	end
	for _, name in { "Hitboxes", "PlayerHitboxes" } do
		local item = Workspace:FindFirstChild(name)
		if item then
			table.insert(skip, item)
		end
	end
	table.insert(skip, folder)
	params.FilterDescendantsInstances = skip
	return params
end

local function groundAt(point: Vector3, params: RaycastParams?): number
	local result = Workspace:Raycast(point + Vector3.new(0, 40, 0), Vector3.new(0, -200, 0), params or worldParams())
	return if result then result.Position.Y else 0
end

local function inDen(point: Vector3, radius: number): (Vector3, boolean)
	local centre = denCentre()
	local offset = flat(point - centre)
	if offset.Magnitude <= radius then
		return point, false
	end
	return centre + offset.Unit * radius + Vector3.new(0, point.Y, 0), true
end

local function randomDenSpot(radius: number): Vector3
	local angle = roll:NextNumber(0, 2 * math.pi)
	local reach = radius * math.sqrt(roll:NextNumber())
	return denCentre() + Vector3.new(math.cos(angle) * reach, 0, math.sin(angle) * reach)
end

local function setState(npc: Npc, state: string, now: number)
	npc.state = state
	npc.stateAt = now
	npc.stung, npc.thrown, npc.took = false, false, false
	npc.model:SetAttribute("State", state)
	npc.model:SetAttribute("StateAt", now)
	if state ~= "roam" then
		npc.humanoid:MoveTo(npc.root.Position)
	end
end

-- Players ----------------------------------------------------------------

local function livingRoot(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return nil, nil
	end
	return root, humanoid
end

local function hurt(player: Player, amount: number)
	local _, humanoid = livingRoot(player)
	if humanoid then
		humanoid:TakeDamage(amount)
	end
end

local function pickTarget(npc: Npc): Player?
	local best, bestDistance = nil, math.huge
	local den = denCentre()
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root == nil or flat(root.Position - den).Magnitude > LEASH then
			continue
		end
		local distance = flat(root.Position - npc.root.Position).Magnitude
		if player == npc.target then
			distance *= 0.8
		end
		if distance < AGGRO and distance < bestDistance then
			best, bestDistance = player, distance
		end
	end
	return best
end

-- Boulders in the den ----------------------------------------------------

local function placeRock(position: Vector3, rising: boolean): Rock
	local seed = roll:NextInteger(1, 1e6)
	local model = Boulder.build(seed, true)
	local spot = Vector3.new(position.X, groundAt(position) + Scorpion.BOULDER_RADIUS * 0.75, position.Z)
	model:PivotTo(CFrame.new(spot) * CFrame.Angles(0, roll:NextNumber(0, 2 * math.pi), 0))
	model:SetAttribute("Seed", seed)
	if rising then
		model:SetAttribute("RiseAt", clock()) -- devices draw it pushing up out of the sand
	end
	model.Parent = rockFolder
	CollectionService:AddTag(model, Scorpion.BOULDER_TAG)
	local rock = { model = model, position = spot, seed = seed, claimed = false }
	table.insert(rocks, rock)
	return rock
end

-- A spot in the den clear of other boulders and of every scorpion.
local function freeSpot(): Vector3
	local spot = randomDenSpot(DEN_RADIUS - 3)
	for _ = 1, 12 do
		local clear = true
		for _, rock in rocks do
			if flat(rock.position - spot).Magnitude < 7 then
				clear = false
			end
		end
		for _, npc in npcs do
			if flat(npc.root.Position - spot).Magnitude < 9 then
				clear = false
			end
		end
		if clear then
			break
		end
		spot = randomDenSpot(DEN_RADIUS - 3)
	end
	return spot
end

local function takeRock(rock: Rock)
	local index = table.find(rocks, rock)
	if index then
		table.remove(rocks, index)
	end
	rock.model:Destroy()
	task.delay(between(REGROW), function()
		if #rocks < BOULDERS then
			placeRock(freeSpot(), true)
		end
	end)
end

-- The nearest free boulder worth fetching, and where to stand to take it.
local function rockToFetch(npc: Npc, targetRoot: BasePart?): Rock?
	local best, bestDistance = nil, FETCH_REACH
	for _, rock in rocks do
		if rock.claimed then
			continue
		end
		if targetRoot and flat(rock.position - targetRoot.Position).Magnitude < FETCH_NEAR_TARGET then
			continue
		end
		local distance = flat(rock.position - npc.root.Position).Magnitude
		if distance < bestDistance then
			best, bestDistance = rock, distance
		end
	end
	return best
end

local function standPoint(npc: Npc, rock: Rock): Vector3
	local away = flat(npc.root.Position - rock.position)
	away = if away.Magnitude > 1e-3 then away.Unit else Vector3.new(0, 0, 1)
	return rock.position + away * -Scorpion.GRAB_POINT.Z
end

local function dropRock(npc: Npc)
	if npc.rock then
		npc.rock.claimed = false
		npc.rock = nil
	end
	if npc.mode == "fetch" then
		npc.mode = "keep" -- the next throw picks a boulder again
	end
end

-- Thrown boulders --------------------------------------------------------

local function land(flight: Flight, position: Vector3, direct: Player?)
	if direct then
		hurt(direct, Scorpion.THROW.damage)
	end
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if player ~= direct and root then
			local offset = root.Position - position
			if flat(offset).Magnitude <= Scorpion.THROW.splashRadius and math.abs(offset.Y) < 6 then
				hurt(player, Scorpion.THROW.splash)
			end
		end
	end
	Net.toAll("NpcEvents", { kind = "boulderLand", id = flight.id, position = position, direct = direct ~= nil })
end

local function closestOnSegment(a: Vector3, b: Vector3, p: Vector3): Vector3
	local ab = b - a
	local length = ab:Dot(ab)
	if length < 1e-6 then
		return a
	end
	return a + ab * math.clamp((p - a):Dot(ab) / length, 0, 1)
end

local function stepFlights(now: number)
	if #flights == 0 then
		return
	end
	local params = worldParams()
	for i = #flights, 1, -1 do
		local flight = flights[i]
		local t = now - flight.at
		local position = Scorpion.flightAt(flight.origin, flight.velocity, t)
		local from = flight.last
		local done = false
		-- A player in the way.
		for _, player in Players:GetPlayers() do
			local root = livingRoot(player)
			if root and (closestOnSegment(from, position, root.Position) - root.Position).Magnitude <= HIT_REACH then
				land(flight, closestOnSegment(from, position, root.Position), player)
				done = true
				break
			end
		end
		-- The ground, a wall or another boulder.
		if not done then
			local result = Workspace:Raycast(from, position - from, params)
			if result then
				land(flight, result.Position, nil)
				done = true
			elseif t > flight.flight + 1.5 then
				land(flight, position, nil)
				done = true
			end
		end
		if done then
			table.remove(flights, i)
		else
			flight.last = position
		end
	end
end

local function throw(npc: Npc, now: number)
	local origin = Scorpion.releasePoint(npc.root.CFrame)
	local aim = npc.lastAim or (origin + npc.root.CFrame.LookVector * 20)
	local targetRoot = npc.target and livingRoot(npc.target)
	local distance = flat(aim - origin).Magnitude
	local seconds = math.clamp(0.45 + distance / 45, 0.75, 1.6)
	if targetRoot then
		aim = targetRoot.Position + flat(targetRoot.AssemblyLinearVelocity) * seconds * LEAD
	end
	aim = Vector3.new(aim.X, groundAt(aim), aim.Z)
	distance = flat(aim - origin).Magnitude
	seconds = math.clamp(0.45 + distance / 45, 0.75, 1.6)
	local velocity = Scorpion.launch(origin, aim, seconds)

	nextFlightId += 1
	local flight = { id = nextFlightId, origin = origin, velocity = velocity, at = now, flight = seconds, last = origin }
	table.insert(flights, flight)
	Net.toAll("NpcEvents", {
		kind = "boulderThrow",
		id = flight.id,
		model = npc.model,
		seed = npc.carrySeed or 1,
		origin = origin,
		velocity = velocity,
		at = now,
		flight = seconds,
		landing = aim,
	})
	npc.carrySeed = nil
	npc.model:SetAttribute("CarrySeed", nil)
	npc.model:SetAttribute("CarryFrom", nil)
end

-- The sting lands: everyone near the stinger's point.
local function sting(npc: Npc)
	local point = Scorpion.stingPoint(npc.root.CFrame)
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root then
			local offset = root.Position - point
			if flat(offset).Magnitude <= Scorpion.STING.radius + 0.5 and offset.Y > -2 and offset.Y < 6 then
				hurt(player, Scorpion.STING.damage)
			end
		end
	end
end

-- Thinking ----------------------------------------------------------------

local function think(npc: Npc, now: number)
	if npc.state ~= "roam" then
		return
	end
	npc.target = pickTarget(npc)
	local targetRoot = npc.target and livingRoot(npc.target :: Player)
	local position = npc.root.Position

	if targetRoot == nil then
		dropRock(npc)
		if now - npc.calmSince > CALM and npc.record.health < npc.record.maxHealth then
			services.Entities.restore(npc.record)
		end
		if npc.mode ~= "wander" or npc.goal == nil or flat(npc.goal - position).Magnitude < ARRIVED * 2 then
			npc.mode = "wander"
			npc.goal = randomDenSpot(DEN_RADIUS - 4)
		end
		npc.humanoid.WalkSpeed = SPEED.wander
		npc.humanoid:MoveTo(npc.goal :: Vector3)
		return
	end

	npc.calmSince = now
	npc.lastAim = targetRoot.Position
	local toward = flat(targetRoot.Position - position)
	local distance = toward.Magnitude
	local ahead = if distance > 1e-3 then toward.Unit else npc.root.CFrame.LookVector

	-- Too close: the sting.
	if distance <= STING_REACH and now >= npc.nextSting then
		dropRock(npc)
		npc.nextSting = now + Scorpion.STING.done + between(STING_GAP)
		setState(npc, "sting", now)
		return
	end

	-- A boulder for the player, when one is due.
	if now >= npc.nextThrow and distance > STING_REACH then
		if npc.mode ~= "fetch" then
			local rock = rockToFetch(npc, targetRoot)
			if rock then
				rock.claimed = true
				npc.rock = rock
				npc.mode = "fetch"
				npc.fetchSince = now
			else
				npc.nextThrow = now + Scorpion.DIG.done + Scorpion.THROW.done + between(THROW_GAP)
				setState(npc, "dig", now)
				return
			end
		end
		local rock = npc.rock :: Rock
		local stand = standPoint(npc, rock)
		if flat(stand - position).Magnitude <= ARRIVED then
			npc.nextThrow = now + Scorpion.GRAB.done + Scorpion.THROW.done + between(THROW_GAP)
			npc.mode = "keep"
			setState(npc, "grab", now)
			return
		end
		if now - npc.fetchSince > FETCH_GIVE_UP then
			dropRock(npc)
			npc.mode = "keep"
			npc.nextThrow = now + Scorpion.DIG.done + Scorpion.THROW.done + between(THROW_GAP)
			setState(npc, "dig", now)
			return
		end
		npc.goal = stand
		npc.humanoid.WalkSpeed = SPEED.move
		npc.humanoid:MoveTo(stand)
		return
	end

	-- Keep its distance: back off, close in, or side-step.
	npc.mode = "keep"
	if now >= npc.nextFlip then
		npc.side = -npc.side
		npc.nextFlip = now + between(FLIP_GAP)
	end
	local sideways = Vector3.new(-ahead.Z, 0, ahead.X) * npc.side
	local closer = if distance > KEEP.far then 1 elseif distance < KEEP.near then -1 else 0
	local goal, atEdge = inDen(position + sideways * 5 + ahead * closer * 8, DEN_RADIUS + 6)
	if atEdge then
		npc.side = -npc.side
	end
	npc.goal = goal
	npc.humanoid.WalkSpeed = SPEED.move
	npc.humanoid:MoveTo(goal)
end

-- Every frame -----------------------------------------------------------

local function turnToward(npc: Npc, want: Vector3, rate: number, dt: number)
	want = flat(want)
	local look = flat(npc.root.CFrame.LookVector)
	if want.Magnitude < 1e-3 or look.Magnitude < 1e-3 then
		return
	end
	local angle = math.atan2(look.Unit:Cross(want.Unit).Y, look.Unit:Dot(want.Unit))
	local turn = math.clamp(angle, -rate * dt, rate * dt)
	if math.abs(turn) < 1e-4 then
		return
	end
	npc.root.CFrame = CFrame.new(npc.root.Position) * CFrame.Angles(0, turn, 0) * npc.root.CFrame.Rotation
end

local function frame(npc: Npc, now: number, dt: number)
	local t = now - npc.stateAt
	local targetRoot = npc.target and livingRoot(npc.target :: Player)
	local toTarget = if targetRoot then targetRoot.Position - npc.root.Position else nil

	if npc.state == "roam" then
		if npc.mode == "fetch" and npc.rock then
			turnToward(npc, npc.humanoid.MoveDirection, TURN_RATE, dt)
		elseif toTarget then
			turnToward(npc, toTarget, TURN_RATE, dt)
		else
			turnToward(npc, npc.humanoid.MoveDirection, TURN_RATE, dt)
		end
	elseif npc.state == "sting" then
		local s = Scorpion.STING
		if toTarget and t < s.turnUntil then
			turnToward(npc, toTarget, TURN_FAST, dt)
		end
		if t >= s.hit and not npc.stung then
			npc.stung = true
			sting(npc)
		end
		if t >= s.done then
			setState(npc, "roam", now)
		end
	elseif npc.state == "grab" then
		local g = Scorpion.GRAB
		local rock = npc.rock
		if rock and t < g.turnUntil then
			turnToward(npc, rock.position - npc.root.Position, TURN_FAST, dt)
		end
		if t >= g.take and not npc.took then
			npc.took = true
			if rock and rock.model.Parent then
				npc.carrySeed = rock.seed
				npc.model:SetAttribute("CarryFrom", rock.position)
				npc.model:SetAttribute("CarrySeed", rock.seed)
				takeRock(rock)
			else
				npc.carrySeed = roll:NextInteger(1, 1e6)
				npc.model:SetAttribute("CarrySeed", npc.carrySeed)
			end
			npc.rock = nil
		end
		if t >= g.done then
			setState(npc, "throw", now)
		end
	elseif npc.state == "dig" then
		if toTarget then
			turnToward(npc, toTarget, TURN_RATE, dt)
		end
		if t >= Scorpion.DIG.take and not npc.took then
			npc.took = true
			npc.carrySeed = roll:NextInteger(1, 1e6)
			npc.model:SetAttribute("CarryFrom", nil)
			npc.model:SetAttribute("CarrySeed", npc.carrySeed)
		end
		if t >= Scorpion.DIG.done then
			setState(npc, "throw", now)
		end
	elseif npc.state == "throw" then
		local w = Scorpion.THROW
		local aim = if toTarget then toTarget elseif npc.lastAim then npc.lastAim - npc.root.Position else nil
		if aim and t < w.turnUntil then
			turnToward(npc, aim, TURN_FAST, dt)
		end
		if t >= w.release and not npc.thrown then
			npc.thrown = true
			throw(npc, now)
		end
		if t >= w.done then
			setState(npc, "roam", now)
		end
	end
end

-- Spawning ----------------------------------------------------------------

local function standAt(npc: Npc, point: Vector3)
	local height = groundAt(point) + Scorpion.ROOT_Y
	local spot = Vector3.new(point.X, height, point.Z)
	local towards = flat(denCentre() - spot)
	local look = if towards.Magnitude > 1 then spot + towards else spot + Vector3.new(0, 0, -1)
	npc.model:PivotTo(CFrame.lookAt(spot, look))
	npc.root.AssemblyLinearVelocity = Vector3.zero
end

local function setPresent(npc: Npc, present: boolean)
	npc.root.CanCollide = present
	services.Entities.setTargetable(npc.record, present)
end

local function build(index: number)
	local model = Instance.new("Model")
	model.Name = if COUNT > 1 then `{TYPE.name} {index}` else TYPE.name

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Scorpion.HULL
	root.Transparency = 1
	root.CanCollide = true
	root.CanQuery = false
	root.CanTouch = false
	root.Parent = model
	model.PrimaryPart = root

	-- The health bar's anchor (Feel.HealthBars and the damage numbers look for "Head").
	local head = Instance.new("Part")
	head.Name = "Head"
	head.Size = Vector3.new(0.5, 0.5, 0.5)
	head.Transparency = 1
	head.CanCollide = false
	head.CanQuery = false
	head.CanTouch = false
	head.Massless = true
	head.CFrame = root.CFrame * CFrame.new(0, Scorpion.BAR_HEIGHT, 0)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = head
	weld.Parent = head
	head.Parent = model

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.HipHeight = Scorpion.HIP_HEIGHT
	humanoid.AutoRotate = false
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.WalkSpeed = SPEED.wander
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)
	humanoid.Parent = model

	model.Parent = folder

	local now = clock()
	local npc: Npc = {
		model = model,
		humanoid = humanoid,
		root = root,
		record = nil,
		state = "roam",
		stateAt = now,
		target = nil,
		lastAim = nil,
		mode = "wander",
		goal = nil,
		rock = nil,
		fetchSince = 0,
		side = if roll:NextNumber() < 0.5 then 1 else -1,
		nextFlip = now + between(FLIP_GAP),
		nextThrow = now + between(THROW_GAP),
		nextSting = now,
		nextThink = now + roll:NextNumber(0, THINK),
		calmSince = now,
		stung = false,
		thrown = false,
		took = false,
		carrySeed = nil,
	}
	standAt(npc, randomDenSpot(DEN_RADIUS * 0.5))
	setState(npc, "roam", now)

	npc.record = services.Entities.add(model, {
		name = TYPE.name,
		level = TYPE.level,
		rank = TYPE.rank,
		maxHealth = TYPE.health,
		shapes = Scorpion.HITBOXES,
		onDeath = function(record)
			dropRock(npc)
			npc.target = nil
			npc.carrySeed = nil
			model:SetAttribute("CarrySeed", nil)
			model:SetAttribute("CarryFrom", nil)
			setState(npc, "down", clock())
			services.Entities.setTargetable(record, false)
			task.wait(DOWN_FOR)
			setState(npc, "gone", clock())
			setPresent(npc, false)
			task.wait(RESPAWN)
			standAt(npc, randomDenSpot(DEN_RADIUS * 0.5))
			services.Entities.restore(record)
			npc.mode = "wander"
			npc.goal = nil
			npc.nextThrow = clock() + between(THROW_GAP)
			npc.calmSince = clock()
			setPresent(npc, true)
			setState(npc, "roam", clock())
		end,
	})
	if npc.record == nil then
		model:Destroy()
		return
	end
	CollectionService:AddTag(model, Scorpion.TAG)
	table.insert(npcs, npc)
end

-- The den floor: a patch of sand, so it can be found.
local function buildDen()
	local centre = denCentre()
	local patch = Instance.new("Part")
	patch.Name = "DenSand"
	patch.Shape = Enum.PartType.Cylinder
	patch.Size = Vector3.new(0.2, DEN_RADIUS * 2 + 8, DEN_RADIUS * 2 + 8)
	patch.CFrame = CFrame.new(centre.X, groundAt(centre) + 0.1, centre.Z) * CFrame.Angles(0, 0, math.pi / 2)
	patch.Color = Color3.fromRGB(222, 184, 128)
	patch.Material = Enum.Material.SmoothPlastic
	patch.Anchored = true
	patch.CanCollide = false
	patch.CanQuery = false
	patch.CanTouch = false
	patch.Parent = folder
end

function Scorpions.init(registry)
	services = registry
end

function Scorpions.start()
	folder = Instance.new("Folder")
	folder.Name = "Scorpions"
	folder.Parent = Workspace
	rockFolder = Instance.new("Folder")
	rockFolder.Name = "ScorpionBoulders"
	rockFolder.Parent = Workspace

	buildDen()
	for _ = 1, BOULDERS do
		placeRock(freeSpot(), false)
	end
	for index = 1, COUNT do
		build(index)
	end

	RunService.Heartbeat:Connect(function(dt)
		local now = clock()
		for _, npc in npcs do
			if npc.state == "down" or npc.state == "gone" or npc.model.Parent == nil then
				continue
			end
			if now >= npc.nextThink then
				npc.nextThink = now + THINK
				think(npc, now)
			end
			frame(npc, now, dt)
		end
		stepFlights(now)
	end)
end

return Scorpions
