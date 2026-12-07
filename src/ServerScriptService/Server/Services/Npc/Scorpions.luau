--[[
	Scorpions (server)
	A scorpion den: a Mother Scorpion and her brood of small ones (user,
	2026-12-01: "these scorpions will try to stay a distance away from the
	player and will throw things at them. but they will melee if you get too
	close"; then "a smaller scorpion and a mother scorpion, only the mother
	throws boulders").

	The den is a patch of sand with boulders lying about (real cover: they
	block bullets and players). One den, at the Scorpions home on the world
	map (Shared.Tables.WorldMap Homes): the mother and BROOD small ones.

	The mother (think: keepAway):
	  Keep away  with a player in range she backs off inside keep.near studs,
	             closes in past keep.far, and side-steps in between, always
	             turning to face them
	  Boulder    every THROW_GAP seconds: walks to the nearest boulder lying in
	             the den (not one next to the player), picks it up with both
	             claws and throws it in an arc at where the player is heading.
	             With none near, she digs: shakes her body in the sand and
	             boulders push up round her (the front one she throws, the
	             others stay as cover; never under a player). A direct
	             hit does throwDamage; everyone else near where it lands takes
	             splashDamage. Taken boulders grow back elsewhere in the den
	  Sting      a player within her sting reach: the tail rears up and stabs
	             the ground in front. The stinger stays in the sand for most of
	             a second afterwards: the opening
	The small ones (think: chase): run at the nearest player, each to its own
	side of them so a brood surrounds rather than stacks, and sting when in
	reach (quicker than the mother: Variant tempo). No boulders.
	Both: nobody in range, they amble round the den, and heal to full after
	CALM seconds without a fight.

	Status effects (Shared.Util.NpcStatus): stunned, it holds still and its
	sting, grab, dig or throw under way stops (a boulder in its claws is
	dropped and never thrown; like one dropped on a knockout, it regrows
	later); slowed, it walks slower and stings and throws less often.

	Kinds, timings, shapes and where the stinger and boulder land are in
	Shared.Monsters.Scorpion, which devices use to draw the same thing
	(Client ScorpionRenderer). The server's model is only an invisible hull
	with a Humanoid (it walks), the hitboxes, and the attributes clients read:
	Variant, State, StateAt (workspace:GetServerTimeNow()), CarrySeed,
	CarryFrom. Boulder flights are NpcEvents: "boulderThrow" when one leaves
	the claws (enough to draw the whole arc) and "boulderLand" when it hits.

	Players take damage through DamageChain.hurtPlayer (their armor turns
	part, as for NPC bullets); a ForceField blocks it.

	To build: fold into NpcDirector -> Brain once those exist; knockback on
	players (Server Authority movement needs it done in the simulation).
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
local HomeGround = require(ReplicatedStorage.Shared.Util.HomeGround)
local NpcOwnership = require(ReplicatedStorage.Shared.Util.NpcOwnership)
local NpcStatus = require(ReplicatedStorage.Shared.Util.NpcStatus)
local NpcTurn = require(ReplicatedStorage.Shared.Util.NpcTurn)

local Scorpions = {}

Scorpions.Needs = { "Entities", "PlayerHitboxes", "DamageChain" }

local BROOD = 3 -- small scorpions with the mother
local HOME = "Scorpions" -- the den's home in WorldMap.Homes
local DEN_RADIUS = 34
local BOULDERS = 6 -- lying in the den at once
local REGROW = { 6, 10 } -- seconds before a taken boulder grows back

local AGGRO = 60 -- studs: a player this close (and near the den) is a target
local LEASH = DEN_RADIUS + 30 -- it lets go of a player this far from the den
local TURN_RATE = 3.2 -- radians a second (the small ones turn twice as fast)
local TURN_FAST = 5 -- while lining up an attack
local FETCH_REACH = 26 -- a boulder this close to the mother is worth walking to
local FETCH_NEAR_TARGET = 10 -- but not one this close to the player
local FETCH_GIVE_UP = 5 -- seconds walking to one before digging instead
local ARRIVED = 1.0
local THROW_GAP = { 2.5, 4.5 }
local STING_GAP = { 1.2, 2.2 }
local FLIP_GAP = { 1.5, 3.5 }
local LEAD = 0.6 -- share of a moving target's travel she throws ahead
local CALM = 8 -- seconds without a target before it heals
local THINK = 1 / 8
local DOWN_FOR = 2.5 -- seconds lying there knocked out before it vanishes
-- Ground rays start this far above the den floor (or the point, if higher):
-- never under the ground, even where the pad's edge rises.
local GROUND_CAST_ABOVE = 60
local GROUND_CAST_DEPTH = 300

type Rock = { model: Model, position: Vector3, seed: number, claimed: boolean }

type Npc = {
	kind: Scorpion.Kind,
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	record: any,
	state: string,
	stateAt: number,
	target: Player?,
	lastAim: Vector3?, -- where the target last stood (a throw goes there if it is lost)
	mode: string, -- in "roam": "wander", "keep", "fetch" or "chase"
	goal: Vector3?,
	rock: Rock?,
	fetchSince: number,
	side: number,
	angle: number, -- (small ones) which side of the target it goes for
	nextFlip: number,
	nextThrow: number,
	nextSting: number,
	nextThink: number,
	calmSince: number,
	stung: boolean, -- this sting's damage has been dealt
	thrown: boolean, -- this throw's boulder has left
	took: boolean, -- this grab or dig has the boulder in its claws
	risen: number, -- how many of this dig's boulders have come up
	dug: Rock?, -- the dug boulder in front, which she picks up
	carrySeed: number?,
	status: NpcStatus.State, -- how it obeys a stun or slow
}

type Flight = {
	id: number,
	origin: Vector3,
	velocity: Vector3,
	at: number,
	flight: number,
	last: Vector3,
	reach: number, -- boulder centre to a player's root for a direct hit
	damage: number,
	splash: number,
	splashRadius: number,
}

local services
local denCentre: Vector3 -- on the ground, set in start()
local folder: Folder
local rockFolder: Folder
local npcs: { Npc } = {}
local rocks: { Rock } = {}
local flights: { Flight } = {}
local nextFlightId = 0
local roll = Random.new()
local MOTHER = Scorpion.kind("Mother")

local function clock(): number
	return Workspace:GetServerTimeNow()
end

local function between(range: { number }): number
	return roll:NextNumber(range[1], range[2])
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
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
	local from = Vector3.new(point.X, math.max(point.Y, denCentre.Y) + GROUND_CAST_ABOVE, point.Z)
	local result = Workspace:Raycast(from, Vector3.new(0, -GROUND_CAST_DEPTH, 0), params or worldParams())
	return if result then result.Position.Y else denCentre.Y
end

local function inDen(point: Vector3, radius: number): (Vector3, boolean)
	local offset = flat(point - denCentre)
	if offset.Magnitude <= radius then
		return point, false
	end
	local edge = denCentre + offset.Unit * radius
	return Vector3.new(edge.X, point.Y, edge.Z), true
end

local function randomDenSpot(radius: number): Vector3
	local angle = roll:NextNumber(0, 2 * math.pi)
	local reach = radius * math.sqrt(roll:NextNumber())
	return denCentre + Vector3.new(math.cos(angle) * reach, 0, math.sin(angle) * reach)
end

local function setState(npc: Npc, state: string, now: number)
	npc.state = state
	npc.stateAt = now
	npc.stung, npc.thrown, npc.took = false, false, false
	npc.risen = 0
	if npc.dug then
		npc.dug.claimed = false
		npc.dug = nil
	end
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

-- A blow on a player, through their armor (DamageChain).
local function hurt(player: Player, amount: number)
	services.DamageChain.hurtPlayer(player, amount)
end

local function pickTarget(npc: Npc): Player?
	local best, bestDistance = nil, math.huge
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root == nil or flat(root.Position - denCentre).Magnitude > LEASH then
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

-- Boulders in the den (the mother's size) --------------------------------

local function placeRock(position: Vector3, rising: boolean): Rock
	local seed = roll:NextInteger(1, 1e6)
	local radius = MOTHER.boulderRadius
	local model = Boulder.build(seed, true, radius, Boulder.THROW_LOOK)
	local spot = Vector3.new(position.X, groundAt(position) + radius * 0.75, position.Z)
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
			if flat(rock.position - spot).Magnitude < 8 then
				clear = false
			end
		end
		for _, npc in npcs do
			if flat(npc.root.Position - spot).Magnitude < 4 + npc.kind.hull.Z then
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

-- A dig brings a boulder up at `spot` unless something is in the way: it
-- never comes up under a player or a scorpion, outside the den or on top of
-- another boulder.
local function digSpotFree(npc: Npc, spot: Vector3): boolean
	local _, outside = inDen(spot, DEN_RADIUS + 4)
	if outside then
		return false
	end
	local clearance = MOTHER.boulderRadius + 2.5
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root and flat(root.Position - spot).Magnitude < clearance then
			return false
		end
	end
	for _, other in npcs do
		if other ~= npc and flat(other.root.Position - spot).Magnitude < clearance + other.kind.hull.X * 0.5 then
			return false
		end
	end
	for _, rock in rocks do
		if flat(rock.position - spot).Magnitude < MOTHER.boulderRadius * 2.2 then
			return false
		end
	end
	return true
end

-- The nearest free boulder worth fetching.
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

-- Where to stand to take it: the boulder sits at the kind's grab point.
local function standPoint(npc: Npc, rock: Rock): Vector3
	local away = flat(npc.root.Position - rock.position)
	away = if away.Magnitude > 1e-3 then away.Unit else Vector3.new(0, 0, 1)
	return rock.position + away * -npc.kind.grab.point.Z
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

-- Nothing in its claws any more: devices draw a carried boulder while CarrySeed is set.
local function clearCarry(npc: Npc)
	npc.carrySeed = nil
	npc.model:SetAttribute("CarrySeed", nil)
	npc.model:SetAttribute("CarryFrom", nil)
end

-- Thrown boulders --------------------------------------------------------

local function land(flight: Flight, position: Vector3, direct: Player?)
	if direct then
		hurt(direct, flight.damage)
	end
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if player ~= direct and root then
			local offset = root.Position - position
			if flat(offset).Magnitude <= flight.splashRadius and math.abs(offset.Y) < 6 then
				hurt(player, flight.splash)
			end
		end
	end
	Net.toAll("NpcEvents", {
		kind = "boulderLand",
		id = flight.id,
		position = position,
		direct = direct ~= nil,
		splashRadius = flight.splashRadius,
	})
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
			if root and (closestOnSegment(from, position, root.Position) - root.Position).Magnitude <= flight.reach then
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
	local kind = npc.kind
	local origin = Scorpion.releasePoint(npc.root.CFrame, kind)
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
	local flight: Flight = {
		id = nextFlightId,
		origin = origin,
		velocity = velocity,
		at = now,
		flight = seconds,
		last = origin,
		reach = kind.boulderRadius + 1.6,
		damage = kind.throwDamage or 0,
		splash = kind.splashDamage or 0,
		splashRadius = kind.splashRadius or 0,
	}
	table.insert(flights, flight)
	Net.toAll("NpcEvents", {
		kind = "boulderThrow",
		id = flight.id,
		model = npc.model,
		seed = npc.carrySeed or 1,
		radius = kind.boulderRadius,
		origin = origin,
		velocity = velocity,
		at = now,
		flight = seconds,
		landing = aim,
		splashRadius = flight.splashRadius,
	})
	clearCarry(npc)
end

-- The sting lands: everyone near the stinger's point.
local function sting(npc: Npc)
	local kind = npc.kind
	local point = Scorpion.stingPoint(npc.root.CFrame, kind)
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root then
			local offset = root.Position - point
			if flat(offset).Magnitude <= kind.sting.radius + 0.5 and offset.Y > -2 and offset.Y < 6 then
				hurt(player, kind.stingDamage)
			end
		end
	end
end

-- Thinking ----------------------------------------------------------------

local function wander(npc: Npc, now: number)
	dropRock(npc)
	if now - npc.calmSince > CALM and npc.record.health < npc.record.maxHealth then
		services.Entities.restore(npc.record)
	end
	local position = npc.root.Position
	if npc.mode ~= "wander" or npc.goal == nil or flat((npc.goal :: Vector3) - position).Magnitude < ARRIVED * 2 then
		npc.mode = "wander"
		npc.goal = randomDenSpot(DEN_RADIUS - 4)
	end
	npc.humanoid.WalkSpeed = npc.kind.wander
	npc.humanoid:MoveTo(npc.goal :: Vector3)
end

-- The small ones: straight at the player, each to its own side, and sting.
local function thinkChase(npc: Npc, now: number, targetRoot: BasePart)
	local kind = npc.kind
	local position = npc.root.Position
	local toward = flat(targetRoot.Position - position)
	local distance = toward.Magnitude
	if distance <= kind.stingReach and now >= npc.nextSting then
		npc.nextSting = now + NpcStatus.cooldown(npc.model, kind.sting.done + between(STING_GAP) / kind.tempo)
		setState(npc, "sting", now)
		return
	end
	npc.mode = "chase"
	local from = if distance > 1e-3 then -toward.Unit else Vector3.new(0, 0, 1)
	local around = CFrame.Angles(0, npc.angle, 0):VectorToWorldSpace(from)
	local goal = inDen(targetRoot.Position + around * kind.stingReach * 0.6, LEASH)
	npc.goal = goal
	npc.humanoid.WalkSpeed = kind.speed
	npc.humanoid:MoveTo(goal)
end

-- The mother: keep away, fetch and throw boulders, sting up close.
local function thinkMother(npc: Npc, now: number, targetRoot: BasePart)
	local kind = npc.kind
	local keep = kind.keep or { near = 16, far = 34 }
	local position = npc.root.Position
	local toward = flat(targetRoot.Position - position)
	local distance = toward.Magnitude
	local ahead = if distance > 1e-3 then toward.Unit else npc.root.CFrame.LookVector

	-- Too close: the sting.
	if distance <= kind.stingReach and now >= npc.nextSting then
		dropRock(npc)
		npc.nextSting = now + NpcStatus.cooldown(npc.model, kind.sting.done + between(STING_GAP))
		setState(npc, "sting", now)
		return
	end

	-- A boulder for the player, when one is due.
	if kind.throws and now >= npc.nextThrow and distance > kind.stingReach then
		if npc.mode ~= "fetch" then
			local rock = rockToFetch(npc, targetRoot)
			if rock then
				rock.claimed = true
				npc.rock = rock
				npc.mode = "fetch"
				npc.fetchSince = now
			else
				npc.nextThrow = now + NpcStatus.cooldown(npc.model, kind.dig.done + kind.throw.done + between(THROW_GAP))
				setState(npc, "dig", now)
				return
			end
		end
		local rock = npc.rock :: Rock
		local stand = standPoint(npc, rock)
		if flat(stand - position).Magnitude <= ARRIVED then
			npc.nextThrow = now + NpcStatus.cooldown(npc.model, kind.grab.done + kind.throw.done + between(THROW_GAP))
			npc.mode = "keep"
			setState(npc, "grab", now)
			return
		end
		if now - npc.fetchSince > FETCH_GIVE_UP then
			dropRock(npc)
			npc.mode = "keep"
			npc.nextThrow = now + NpcStatus.cooldown(npc.model, kind.dig.done + kind.throw.done + between(THROW_GAP))
			setState(npc, "dig", now)
			return
		end
		npc.goal = stand
		npc.humanoid.WalkSpeed = kind.speed
		npc.humanoid:MoveTo(stand)
		return
	end

	-- Keep her distance: back off, close in, or side-step.
	npc.mode = "keep"
	if now >= npc.nextFlip then
		npc.side = -npc.side
		npc.nextFlip = now + between(FLIP_GAP)
	end
	local sideways = Vector3.new(-ahead.Z, 0, ahead.X) * npc.side
	local closer = if distance > keep.far then 1 elseif distance < keep.near then -1 else 0
	local goal, atEdge = inDen(position + sideways * 5 + ahead * closer * 8, DEN_RADIUS + 6)
	if atEdge then
		npc.side = -npc.side
	end
	npc.goal = goal
	npc.humanoid.WalkSpeed = kind.speed
	npc.humanoid:MoveTo(goal)
end

local function think(npc: Npc, now: number)
	if npc.state ~= "roam" then
		return
	end
	npc.target = pickTarget(npc)
	local targetRoot = npc.target and livingRoot(npc.target :: Player)
	if targetRoot == nil then
		wander(npc, now)
		return
	end
	npc.calmSince = now
	npc.lastAim = targetRoot.Position
	if npc.kind.keepAway then
		thinkMother(npc, now, targetRoot)
	else
		thinkChase(npc, now, targetRoot)
	end
end

-- Every frame -----------------------------------------------------------

local function turnToward(npc: Npc, want: Vector3, rate: number, dt: number)
	want = flat(want)
	local look = flat(npc.root.CFrame.LookVector)
	if want.Magnitude < 1e-3 or look.Magnitude < 1e-3 then
		return
	end
	rate *= if npc.kind.keepAway then 1 else 2
	-- (through a constraint: writing root.CFrame stops a Humanoid walking
	-- under server authority, see Shared.Util.NpcTurn)
	NpcTurn.toward(npc.root, want, rate, dt)
end

local function frame(npc: Npc, now: number, dt: number)
	local kind = npc.kind
	local t = now - npc.stateAt
	local targetRoot = npc.target and livingRoot(npc.target :: Player)
	local toTarget = if targetRoot then targetRoot.Position - npc.root.Position else nil

	if npc.state == "roam" then
		-- (MoveDirection reads zero on the server here: NpcTurn.heading)
		if npc.mode == "fetch" and npc.rock then
			turnToward(npc, NpcTurn.heading(npc.humanoid, npc.root), TURN_RATE, dt)
		elseif toTarget then
			turnToward(npc, toTarget, TURN_RATE, dt)
		else
			turnToward(npc, NpcTurn.heading(npc.humanoid, npc.root), TURN_RATE, dt)
		end
	elseif npc.state == "sting" then
		local s = kind.sting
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
		local g = kind.grab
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
		local d = kind.dig
		if toTarget and t < d.shakeFrom then
			turnToward(npc, toTarget, TURN_RATE, dt)
		end
		-- Boulders break out of the sand round her as she shakes.
		while npc.risen < #d.rises and t >= d.rises[npc.risen + 1] do
			npc.risen += 1
			local base = Scorpion.base(npc.root.CFrame, kind)
			local spot = base:PointToWorldSpace(Scorpion.DIG_SPOTS[npc.risen] * kind.scale)
			local front = npc.risen == 1
			if front or (#rocks < BOULDERS + 2 and digSpotFree(npc, spot)) then
				local rock = placeRock(spot, true)
				if front then
					rock.claimed = true
					npc.dug = rock
				end
			end
		end
		if t >= d.take and not npc.took then
			npc.took = true
			local rock = npc.dug
			if rock and rock.model.Parent then
				npc.carrySeed = rock.seed
				npc.model:SetAttribute("CarryFrom", rock.position)
				npc.model:SetAttribute("CarrySeed", rock.seed)
				npc.dug = nil
				takeRock(rock)
			else
				npc.carrySeed = roll:NextInteger(1, 1e6)
				npc.model:SetAttribute("CarryFrom", nil)
				npc.model:SetAttribute("CarrySeed", npc.carrySeed)
			end
		end
		if t >= kind.dig.done then
			setState(npc, "throw", now)
		end
	elseif npc.state == "throw" then
		local w = kind.throw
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

-- A stun lands: the move under way stops before its hit or throw. A claimed
-- boulder is freed for the others; one in its claws is dropped, not thrown.
local function interrupt(npc: Npc, now: number)
	dropRock(npc)
	clearCarry(npc)
	setState(npc, "roam", now)
end

-- Spawning ----------------------------------------------------------------

local function standAt(npc: Npc, point: Vector3)
	local height = groundAt(point) + npc.kind.rootY
	local spot = Vector3.new(point.X, height, point.Z)
	local towards = flat(denCentre - spot)
	local look = if towards.Magnitude > 1 then spot + towards else spot + Vector3.new(0, 0, -1)
	npc.model:PivotTo(CFrame.lookAt(spot, look))
	NpcTurn.snap(npc.root)
	npc.root.AssemblyLinearVelocity = Vector3.zero
	-- The server steers it (turns the root itself every frame), so the server
	-- must own its physics. Left alone, Roblox hands a monster to the nearest
	-- player's device, the server's turns are overwritten, and it walks on
	-- facing the old way: backwards or sideways (user 2026-12-01: "when the
	-- wolves are idle they walk backwards").
	NpcOwnership.claim(npc.root)
end

local function setPresent(npc: Npc, present: boolean)
	npc.root.CanCollide = present
	services.Entities.setTargetable(npc.record, present)
end

local function build(variant: string, index: number)
	local kind = Scorpion.kind(variant)
	local row = NpcTypes[kind.npcType]
	local model = Instance.new("Model")
	model.Name = if variant == "Mother" then row.name else `{row.name} {index}`
	model:SetAttribute("Variant", variant)

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = kind.hull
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
	head.CFrame = root.CFrame * CFrame.new(0, kind.barHeight, 0)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = head
	weld.Parent = head
	head.Parent = model

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.HipHeight = kind.hipHeight
	humanoid.AutoRotate = false
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.WalkSpeed = kind.wander
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)
	humanoid.Parent = model

	model.Parent = folder

	local now = clock()
	local npc: Npc = {
		kind = kind,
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
		angle = (index - 1) * (2 * math.pi / math.max(BROOD, 1)) - math.pi / 2,
		nextFlip = now + between(FLIP_GAP),
		nextThrow = now + between(THROW_GAP),
		nextSting = now,
		nextThink = now + roll:NextNumber(0, THINK),
		calmSince = now,
		risen = 0,
		dug = nil,
		stung = false,
		thrown = false,
		took = false,
		carrySeed = nil,
		status = NpcStatus.new(),
	}
	standAt(npc, randomDenSpot(DEN_RADIUS * 0.5))
	setState(npc, "roam", now)

	npc.record = services.Entities.add(model, {
		type = kind.npcType,
		maxHealth = row.health,
		shapes = kind.hitboxes,
		onDeath = function(record)
			dropRock(npc)
			npc.target = nil
			clearCarry(npc)
			setState(npc, "down", clock())
			services.Entities.setTargetable(record, false)
			task.wait(DOWN_FOR)
			setState(npc, "gone", clock())
			setPresent(npc, false)
			task.wait(kind.respawn)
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
	local centre = denCentre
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

	denCentre = HomeGround.centre(HOME)
	buildDen()
	for _ = 1, BOULDERS do
		placeRock(freeSpot(), false)
	end
	-- Rocks built before the Blender boulders loaded get them when they do.
	task.spawn(function()
		local art = ReplicatedStorage:WaitForChild("Art", 60)
		if art and art:WaitForChild(Boulder.setFor(Boulder.THROW_LOOK), 60) then
			for _, rock in rocks do
				Boulder.dress(rock.model, rock.seed, MOTHER.boulderRadius)
			end
		end
	end)
	build("Mother", 1)
	for index = 1, BROOD do
		build("Small", index)
	end

	RunService.Heartbeat:Connect(function(dt)
		local now = clock()
		for _, npc in npcs do
			if npc.state == "down" or npc.state == "gone" or npc.model.Parent == nil then
				continue
			end
			local stunned, landed = NpcStatus.step(npc.status, npc.model, npc.root, nil)
			if landed then
				interrupt(npc, now)
			end
			if not stunned then
				if now >= npc.nextThink then
					npc.nextThink = now + THINK
					think(npc, now)
				end
				frame(npc, now, dt)
			end
			NpcStatus.scaleWalk(npc.status, npc.model, npc.humanoid)
		end
		stepFlights(now)
	end)
end

return Scorpions
