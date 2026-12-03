--[[
	SnakeBoss (server)
	Old Rattlebarrel, the first boss fight (user, 2026-12-02: "could we make
	our first boss fight? it will be a snake boss ... its tail will be a
	machine gun barrel that it will spin. it will have a few signature
	moves").

	One boss in a sand arena ahead of the spawn, past the Gunslingers' yard
	(Shared.Monsters.SnakeBoss ARENA). What it does (think() picks, THINK
	seconds apart; frame() runs the timings every Heartbeat):
	  Idle     nobody near: lies coiled in the middle, head up, facing the
	           way players come from
	  Taunt    a living player comes within ARENA.aggro of the middle: it
	           rears up and hisses at them, then the fight starts
	  Moves    picked by the target's distance (the strike twice as often,
	           the dive at most every DIVE.cooldown seconds), never the same
	           one twice running, with a short slither between (ROAM.gap)
	           round the target, ROAM.keep studs off it, its body trailing;
	           the last ROAM.ready seconds of it, it stops and stands ready:
	    Strike   the head drawn back, then darted out down a short strip (the
	             root lunging on with it for a target further off, frame by
	             frame): whoever the head passes is bitten and shoved back
	    Dive     reared up tall over a circle under the target, then the root
	             is flown along an arc to land short of it, the head slamming
	             down on it: whoever is in it on the ground is hurt and thrown
	    Gatling  the tail gun spins up and fires a stream at where the target
	             was GATLING.lag seconds ago (user: "slightly behind the player
	             so they have time to dodge"), aimed low, so misses kick up
	             the dirt at their heels. Real bullets (Server Projectiles)
	             that only players' hitboxes stop (Server PlayerHitboxes)
	    Volley   globs of venom one after another at where the target is
	             heading; each splashes where it lands and leaves a puddle
	             that burns whoever stands in it until it dries (user: "the
	             venom will leave temporary puddles on the ground that will
	             persist for a few seconds before fading away")
	    Charge   rushes down a strip at the target (the root is driven down
	             it, frame by frame): anyone it runs into is hurt and shoved
	             aside; then, straight after,
	    Sweep    the tail swings across half a circle centred on the target
	             (SWEEP.arc), its far end lagging, then snapping past: anyone
	             in it, within reach and on the ground is hurt and thrown
	             (Movement.Knock) as the tail passes them that far out
	             (SnakeBossBody.sweepAt). Also its answer to a player who hugs
	             it
	  Enraged  under half health: more globs, longer bursts, shorter rests
	  Calm     no living player within ARENA.leash for ARENA.calm seconds:
	           back to full health and back to the middle
	  Down     knocked out: lies limp, hides, comes back ARENA.respawn
	           seconds later at full health

	Devices draw it from the same numbers (Client SnakeBossRenderer). The
	server's model is an invisible hull with a Humanoid, the hitboxes, and the
	attributes clients read (listed in Shared.Monsters.SnakeBoss), plus
	`Arena` (the middle) for the boss bar.

	Hitboxes follow the body: the server lays the same trail behind the root
	as devices do (SnakeBoss.followTrail, from the same eased heading), eases
	how it holds itself as they do (how wound the coil is, how much neck,
	how the tail holds the gun: Shared SnakeBossBody.ease) and puts boxes on
	the body that gives, stretched out, coiled, in the air or anywhere
	between: seven along the body, two on the tail and its gun, one on the
	neck and one on the head (SnakeBossBody.boxes), BOX_EVERY seconds. In the
	dive the trail is laid along the arc it flies, so the body and its boxes
	follow it through the air, and falls to the ground once it lands.

	Hits on players come straight off the Humanoid (a ForceField blocks them),
	except the gatling's bullets, which go through Projectiles like any NPC
	shot.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Ballistics = require(ReplicatedStorage.Shared.Combat.Ballistics)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Net = require(ReplicatedStorage.Shared.Net)
local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)
local SnakeBoss = require(ReplicatedStorage.Shared.Monsters.SnakeBoss)
local Body = require(ReplicatedStorage.Shared.Monsters.SnakeBossBody)

local Fight = {}

Fight.Needs = { "Entities", "PlayerHitboxes", "Projectiles" }

local ARENA = SnakeBoss.ARENA
local ROAM = SnakeBoss.ROAM
local G = SnakeBoss.GATLING
local V = SnakeBoss.VOLLEY
local C = SnakeBoss.CHARGE
local S = SnakeBoss.SWEEP
local K = SnakeBoss.STRIKE
local D = SnakeBoss.DIVE

local THINK = 1 / 8
local TURN_RATE = 3 -- radians a second while it slithers
local TURN_FAST = 6 -- lining up a move
local TURN_GUN = 2.5 -- following the target while the gun fires
local AIM_SEND = 1 / 12 -- seconds between AimAt updates
local AIM_HEIGHT = 1.2 -- the gatling aims this far above the ground: at the shins
local HISTORY = 1 -- seconds of each player's positions kept (the gatling aims behind)
local FRONT = 4 -- studs from the root to the front of its charge
local TAU = 2 * math.pi
local BOX_EVERY = 1 / 15 -- seconds between placing the hitboxes
local BOX_MOVE = 0.15 -- studs a box must have moved to be placed again (each placing is sent to every device)

type Npc = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	record: any,
	state: string,
	stateAt: number,
	target: Player?,
	nextThink: number,
	nextMove: number, -- a move may start from here
	lastMove: string?,
	calmSince: number,
	enraged: boolean,
	hit: { [Player]: boolean }, -- who this move has hurt
	resolved: { [Player]: boolean }, -- sweep: who the tail has passed
	-- the move under way
	aimAt: Vector3?,
	aimSentAt: number,
	burst: number,
	shots: number,
	globs: number,
	globsOut: number,
	chargeFrom: Vector3?,
	chargeTo: Vector3?,
	rushing: boolean,
	rushFrom: Vector3?, -- where the root stood as the rush began
	frontBefore: Vector3,
	sweepFrom: number,
	sweepSpin: number,
	sweptT: number, -- the sweep's time last frame (how far round the tail was then: SnakeBossBody.sweepAt)
	strikeTo: Vector3?, -- the strip's end
	strikeLunge: number, -- studs the root lunges on with the head
	strikeDir: Vector3, -- the way the head darts
	snoutBefore: Vector3, -- where the snout was last frame
	diveAt: Vector3?, -- the circle's middle, on the ground
	diveFrom: Vector3?, -- where the root left the ground ...
	diveTo: Vector3?, -- ... and where it lands
	diveDir: Vector3,
	landed: boolean,
	lastDive: number,
	circle: number, -- which way round its target it slithers (1 or -1)
	-- the body
	trail: { Vector3 }, -- Shared SnakeBossTrail
	trailLast: Vector3,
	yaw: number, -- the body's heading (SnakeBoss.easeYaw), as devices draw it
	held: Body.Held, -- how it holds itself (SnakeBossBody.ease), as devices ease it
	pose: SnakeBoss.Pose, -- where its head is: eased toward SnakeBossBody.Shape.pose as devices ease theirs
	headAt: Vector3, -- (the eased head, in the pose's frame)
	headDir: Vector3,
	tip: number?, -- the sweep's tip bearing, sweeping
	welds: { Weld }, -- the hitboxes' (Entities order), so they can be moved
	boxesAt: number,
}

type Glob = { to: Vector3, lands: number }
type Puddle = { at: Vector3, dries: number, nextTick: number }
type Sample = { t: number, p: Vector3 }

local services
local folder: Folder
local centre = Vector3.zero -- the arena's middle, on the ground
local entrance = Vector3.new(0, 0, 1) -- the spawn: the way players come from
local boss: Npc? = nil
-- Globs in the air and puddles on the ground: they outlast the volley (and
-- the boss being knocked out).
local globs: { Glob } = {}
local puddles: { Puddle } = {}
local history: { [Player]: { Sample } } = {}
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

local function spawnFrame(): CFrame
	local spawn = Workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	return if spawn then spawn.CFrame else CFrame.new()
end

local function groundAt(point: Vector3): number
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
	if folder then
		table.insert(skip, folder)
	end
	params.FilterDescendantsInstances = skip
	local result = Workspace:Raycast(point + Vector3.new(0, 40, 0), Vector3.new(0, -200, 0), params)
	return if result then result.Position.Y else 0
end

-- The point, pulled in to within `radius` of the arena's middle.
local function inArena(point: Vector3, radius: number): Vector3
	local offset = flat(point - centre)
	if offset.Magnitude <= radius then
		return point
	end
	local pulled = centre + offset.Unit * radius
	return Vector3.new(pulled.X, point.Y, pulled.Z)
end

-- How far from `from` along flat unit `dir` until it leaves the circle of
-- `radius` round the middle (0 if it is already outside it).
local function edgeDistance(from: Vector3, dir: Vector3, radius: number): number
	local o = flat(from - centre)
	local b = o:Dot(dir)
	local disc = b * b - (o:Dot(o) - radius * radius)
	if disc < 0 then
		return 0
	end
	return math.max(-b + math.sqrt(disc), 0)
end

-- Players ----------------------------------------------------------------------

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

-- Throws the player (Movement.Knock); `push` is flat, studs a second.
local function knock(player: Player, push: Vector3)
	local character = player.Character
	if character and character:FindFirstChildOfClass("ForceField") == nil then
		Movement.Knock.give(character, push)
	end
end

-- Everyone within `radius` of `point` (flat, and not far above or below).
local function playersNear(point: Vector3, radius: number): { Player }
	local list = {}
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root then
			local offset = root.Position - point
			if flat(offset).Magnitude <= radius and offset.Y > -3 and offset.Y < 6 then
				table.insert(list, player)
			end
		end
	end
	return list
end

-- The closest living player within `within` of the arena's middle (the
-- current target counts as a bit closer, so it doesn't flip between two).
local function pickTarget(npc: Npc, within: number): Player?
	local best, bestDistance = nil, math.huge
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root == nil or flat(root.Position - centre).Magnitude > within then
			continue
		end
		local distance = flat(root.Position - npc.root.Position).Magnitude
		if player == npc.target then
			distance *= 0.7
		end
		if distance < bestDistance then
			best, bestDistance = player, distance
		end
	end
	return best
end

-- Where each player near the arena has been, for the gatling's lag.
local function recordHistory(now: number)
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root == nil or flat(root.Position - centre).Magnitude > ARENA.leash + 30 then
			history[player] = nil
			continue
		end
		local list = history[player]
		if list == nil then
			list = {}
			history[player] = list
		end
		table.insert(list, { t = now, p = root.Position })
		while #list > 2 and now - list[1].t > HISTORY do
			table.remove(list, 1)
		end
	end
end

-- Where `player` was at server time `at`.
local function lagged(player: Player, at: number): Vector3?
	local list = history[player]
	if list == nil or #list == 0 then
		local root = livingRoot(player)
		return if root then root.Position else nil
	end
	for i = #list, 1, -1 do
		local sample = list[i]
		if sample.t <= at then
			local after = list[i + 1]
			if after == nil then
				return sample.p
			end
			local span = after.t - sample.t
			return if span > 1e-4 then sample.p:Lerp(after.p, (at - sample.t) / span) else after.p
		end
	end
	return list[1].p
end

-- States ---------------------------------------------------------------------------

local function setState(npc: Npc, state: string, now: number)
	npc.state = state
	npc.stateAt = now
	npc.hit = {}
	npc.resolved = {}
	npc.rushing = false
	npc.model:SetAttribute("State", state)
	npc.model:SetAttribute("StateAt", now)
	if state ~= "roam" then
		npc.humanoid:MoveTo(npc.root.Position)
	end
end

local function endMove(npc: Npc, now: number)
	npc.nextMove = now + between(if npc.enraged then ROAM.gapEnraged else ROAM.gap)
	npc.humanoid.WalkSpeed = ROAM.speed
	setState(npc, "roam", now)
end

local function sendAim(npc: Npc, now: number)
	local aim = npc.aimAt
	if aim and now - npc.aimSentAt >= AIM_SEND then
		npc.aimSentAt = now
		npc.model:SetAttribute("AimAt", aim)
	end
end

-- The charge's strip: from where it lies, past the target, short of the edge.
local function aimCharge(npc: Npc, targetRoot: BasePart?)
	local here = npc.root.Position
	local from = Vector3.new(here.X, centre.Y, here.Z)
	local ahead = if targetRoot then flat(targetRoot.Position - here) else Vector3.zero
	local reach = ahead.Magnitude + C.overshoot
	if ahead.Magnitude < 1e-3 then
		ahead = flat(npc.root.CFrame.LookVector)
		reach = C.length
	end
	local dir = ahead.Unit
	local length = math.min(C.length, reach, edgeDistance(from, dir, ARENA.radius - 4))
	local to = from + dir * math.max(length, 0)
	local before = npc.chargeTo
	npc.chargeFrom = from
	npc.chargeTo = to
	if before == nil or (before - to).Magnitude > 0.3 then
		npc.model:SetAttribute("ChargeFrom", from)
		npc.model:SetAttribute("ChargeTo", to)
	end
end

local function startSweep(npc: Npc, targetRoot: BasePart?)
	-- Half a turn (S.arc) centred on the target, so the tail reaches them
	-- half way across; behind it is safe.
	local toward = if targetRoot then flat(targetRoot.Position - npc.root.Position) else Vector3.zero
	if toward.Magnitude < 1e-3 then
		toward = flat(npc.root.CFrame.LookVector)
	end
	npc.sweepSpin = S.spin -- always the way that ends where the tail rests (Shared SWEEP.spin)
	npc.sweepFrom = (SnakeBoss.bearing(toward) - npc.sweepSpin * S.arc / 2) % TAU
	npc.sweptT = S.windup
	npc.model:SetAttribute("SweepFrom", npc.sweepFrom)
	npc.model:SetAttribute("SweepSpin", npc.sweepSpin)
end

-- The strike's strip: from where it lies the way it faces, as far as the
-- head reaches, and the lunge on for a target further off (short of the
-- arena's edge).
local function aimStrike(npc: Npc, targetRoot: BasePart?)
	local here = npc.root.Position
	local from = Vector3.new(here.X, centre.Y, here.Z)
	local ahead = flat(npc.root.CFrame.LookVector)
	ahead = if ahead.Magnitude > 1e-3 then ahead.Unit else Vector3.new(0, 0, -1)
	local distance = if targetRoot then flat(targetRoot.Position - here).Magnitude else 0
	npc.strikeLunge = math.clamp(distance + 1 - K.reach, 0, math.min(K.lunge, edgeDistance(from, ahead, ARENA.radius - 4)))
	local to = from + ahead * (K.reach + npc.strikeLunge)
	local before = npc.strikeTo
	npc.strikeTo = to
	if before == nil or (before - to).Magnitude > 0.3 then
		npc.model:SetAttribute("StrikeTo", to)
	end
end

-- The dive's circle: under the target, inside the arena, within reach and
-- no nearer than its head comes down (DIVE.head on from where it lands).
local function aimDive(npc: Npc, targetRoot: BasePart?)
	if targetRoot == nil then
		return
	end
	local here = flat(npc.root.Position)
	local at = flat(targetRoot.Position)
	local away = at - here
	local look = flat(npc.root.CFrame.LookVector)
	local dir = if away.Magnitude > 1e-3 then away.Unit elseif look.Magnitude > 1e-3 then look.Unit else Vector3.new(0, 0, -1)
	at = here + dir * math.clamp(away.Magnitude, D.head + 2, D.reach)
	at = inArena(Vector3.new(at.X, centre.Y, at.Z), ARENA.radius - D.radius * 0.5)
	local before = npc.diveAt
	npc.diveAt = at
	if before == nil or (before - at).Magnitude > 0.3 then
		npc.model:SetAttribute("DiveAt", at)
	end
end

local function startMove(npc: Npc, move: string, now: number, targetRoot: BasePart?)
	npc.lastMove = move
	npc.chargeTo = nil
	setState(npc, move, now)
	local aim = if targetRoot then targetRoot.Position else npc.root.Position + npc.root.CFrame.LookVector * 20
	if move == "gatling" then
		npc.burst = if npc.enraged then G.burstEnraged else G.burst
		npc.shots = 0
		npc.aimAt = Vector3.new(aim.X, centre.Y + AIM_HEIGHT, aim.Z)
		npc.aimSentAt = -math.huge
		npc.model:SetAttribute("Burst", npc.burst)
		sendAim(npc, now)
	elseif move == "volley" then
		npc.globs = if npc.enraged then V.countEnraged else V.count
		npc.globsOut = 0
		npc.aimAt = aim
		npc.model:SetAttribute("GlobCount", npc.globs)
	elseif move == "charge" then
		aimCharge(npc, targetRoot)
	elseif move == "sweep" then
		startSweep(npc, targetRoot)
	elseif move == "strike" then
		npc.strikeTo = nil
		aimStrike(npc, targetRoot)
	elseif move == "dive" then
		npc.diveAt = nil
		npc.landed = false
		npc.lastDive = now
		aimDive(npc, targetRoot)
	end
end

-- Which move, for a target this far off: the strike twice as likely as
-- the others, the dive at most every DIVE.cooldown seconds, never the same
-- one twice running (while there is anything else).
local function chooseMove(npc: Npc, distance: number, now: number): string?
	local options = {}
	local function offer(move: string, low: number, high: number, weight: number)
		if distance >= low and distance <= high then
			for _ = 1, weight do
				table.insert(options, move)
			end
		end
	end
	offer("sweep", 0, S.hug, 1)
	offer("strike", K.minRange, K.maxRange, 2)
	offer("gatling", G.minRange, G.maxRange, 1)
	offer("volley", V.minRange, V.maxRange, 1)
	offer("charge", C.minRange, C.maxRange, 1)
	if now - npc.lastDive >= D.cooldown then
		offer("dive", D.minRange, D.maxRange, 1)
	end
	local others = {}
	for _, move in options do
		if move ~= npc.lastMove then
			table.insert(others, move)
		end
	end
	if #others > 0 then
		options = others
	end
	if #options == 0 then
		return nil
	end
	return options[roll:NextInteger(1, #options)]
end

-- Thinking ---------------------------------------------------------------------

local function think(npc: Npc, now: number)
	if not npc.enraged and npc.record.health <= npc.record.maxHealth * 0.5 then
		npc.enraged = true
		npc.model:SetAttribute("Enraged", true)
	end

	if npc.state == "idle" then
		local target = pickTarget(npc, ARENA.aggro)
		if target then
			npc.target = target
			npc.calmSince = now
			npc.model:SetAttribute("Alert", true)
			setState(npc, "taunt", now)
		end
		return
	end
	if npc.state ~= "roam" then
		return
	end

	npc.target = pickTarget(npc, ARENA.leash)
	local targetRoot = npc.target and livingRoot(npc.target :: Player)
	local position = npc.root.Position
	if targetRoot == nil then
		-- Nobody to fight: after a while it heals and goes back to the middle.
		if now - npc.calmSince < ARENA.calm then
			npc.humanoid:MoveTo(position)
			return
		end
		if npc.record.health < npc.record.maxHealth then
			services.Entities.restore(npc.record)
		end
		if npc.enraged then
			npc.enraged = false
			npc.model:SetAttribute("Enraged", false)
		end
		npc.model:SetAttribute("Alert", false)
		if flat(centre - position).Magnitude < 3 then
			setState(npc, "idle", now)
			return
		end
		npc.humanoid.WalkSpeed = ROAM.wander
		npc.humanoid:MoveTo(centre)
		return
	end

	npc.calmSince = now
	npc.model:SetAttribute("Alert", true)
	local distance = flat(targetRoot.Position - position).Magnitude
	if now >= npc.nextMove then
		local move = chooseMove(npc, distance, now)
		if move then
			startMove(npc, move, now, targetRoot)
			return
		end
	elseif now >= npc.nextMove - (if npc.enraged then ROAM.readyEnraged else ROAM.ready) then
		-- The last moment before a move it stops and stands ready, its front
		-- raised in an S, swaying (devices draw that from its speed), turned
		-- to its target (frame).
		npc.humanoid:MoveTo(position)
		return
	end
	-- Slither round the target, ROAM.keep studs off it: a step round that
	-- circle at a time, the way it last went, turning back at the arena's
	-- edge and now and then; its body trails after it.
	local away = flat(position - targetRoot.Position)
	away = if away.Magnitude > 1e-3 then away.Unit else -flat(npc.root.CFrame.LookVector)
	if roll:NextNumber() < ROAM.flip * THINK then
		npc.circle = -npc.circle
	end
	local function around(): Vector3
		return targetRoot.Position + SnakeBoss.dirOf(SnakeBoss.bearing(away) + npc.circle * ROAM.step) * ROAM.keep
	end
	local goal = around()
	if flat(goal - centre).Magnitude > ARENA.radius - 6 then
		npc.circle = -npc.circle
		goal = inArena(around(), ARENA.radius - 6)
	end
	npc.humanoid.WalkSpeed = ROAM.speed
	npc.humanoid:MoveTo(goal)
end

-- The body -------------------------------------------------------------------------

-- A fresh trail, straight back from where the root stands.
local function layTrail(npc: Npc)
	local base = SnakeBoss.base(npc.root.CFrame)
	npc.trail = SnakeBoss.layTrail(base)
	npc.trailLast = base.Position
	npc.yaw = SnakeBoss.yawOf(base.LookVector)
end

-- The root's path, as devices lay it (Look.update): the body lies back
-- along it, from the same eased heading; in the dive, along the arc it
-- flies, which falls to the ground once it lands.
local function followTrail(npc: Npc, now: number, dt: number)
	local base = SnakeBoss.base(npc.root.CFrame)
	local here = base.Position
	local moved = flat(here - npc.trailLast)
	if moved.Magnitude > 60 * SnakeBoss.SCALE then -- put somewhere new
		layTrail(npc)
		return
	end
	npc.trailLast = here
	npc.yaw = SnakeBoss.easeYaw(npc.yaw, base.LookVector, dt)
	local settle = if SnakeBoss.airborne(npc.state, now - npc.stateAt) then nil else dt
	local rest = SnakeBoss.followTrail(npc.trail, here, moved, CFrame.Angles(0, npc.yaw, 0).LookVector, settle)
	Body.travel(npc.held, moved, rest, dt)
end

-- How it holds itself, eased every frame as devices ease it (Look.update):
-- how wound the coil is, how much body stands in the neck, how the tail
-- holds the gun, where the head is (eased toward each move's pose at the
-- rate devices ease theirs: SnakeBoss.headRate).
local function holdBody(npc: Npc, now: number, dt: number)
	local t = now - npc.stateAt
	local held = npc.held
	local shape = Body.shapeFor(npc.state, t, npc.model:GetAttribute("Alert") == true, held.speed)
	local sweep: Body.Sweep? = if npc.state == "sweep" then { from = npc.sweepFrom, spin = npc.sweepSpin, t = t } else nil
	npc.tip = Body.ease(held, shape, npc.yaw, dt, sweep)
	local ease = 1 - math.exp(-SnakeBoss.headRate(npc.state, t, npc.globs) * dt)
	npc.headAt = npc.headAt:Lerp(shape.pose.at, ease)
	npc.headDir = npc.headDir:Lerp(shape.pose.dir.Unit, ease)
	npc.pose = { at = npc.headAt, dir = npc.headDir, neck = shape.pose.neck }
	if held.tailLift > 0.001 then
		-- Where the tail holds the gun, eased on its own body as devices ease
		-- it on theirs (they lie at another point of the S: near enough).
		local here = SnakeBoss.base(npc.root.CFrame).Position
		local ahead = CFrame.Angles(0, npc.yaw, 0).LookVector
		Body.holdGun(held, Body.ground(npc.trail, here, ahead, held), ahead, here, npc.root.CFrame, npc.tip, t, npc.aimAt, dt)
	end
end

-- The hitboxes where the body lies now (SnakeBossBody.boxes).
local function placeBoxes(npc: Npc, now: number)
	if now < npc.boxesAt then
		return
	end
	npc.boxesAt = now + BOX_EVERY
	local boxes = Body.boxes(npc.root.CFrame, npc.trail, npc.held, npc.yaw, npc.pose, npc.tip, now - npc.stateAt, npc.aimAt)
	for i, weld in npc.welds do
		local box = boxes[i]
		local part = weld.Part1
		if box == nil or part == nil then
			continue
		end
		if (weld.C0.Position - box.offset.Position).Magnitude > BOX_MOVE or weld.C0.LookVector:Dot(box.offset.LookVector) < 0.995 then
			weld.C0 = box.offset
		end
		if (part.Size - box.size).Magnitude > BOX_MOVE then
			part.Size = box.size
		end
	end
end

-- Every frame ----------------------------------------------------------------------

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

local function fireBullet(npc: Npc)
	local aim = npc.aimAt :: Vector3
	local origin = SnakeBoss.muzzle(npc.root.CFrame, aim)
	local offset = aim - origin
	if offset.Magnitude < 1 then
		return
	end
	local gun = G.gun
	local direction = Ballistics.spread(offset.Unit, G.spread, roll:NextNumber(), roll:NextNumber())
	local velocity = Ballistics.launch(origin, origin + direction * offset.Magnitude, gun.bulletSpeed, gun.bulletDrop)
	-- Through every character's body parts (the hitboxes stand in for
	-- those) and through its own hitboxes.
	local skip = services.PlayerHitboxes.characters()
	for _, part in npc.record.hitboxes do
		table.insert(skip, part)
	end
	services.Projectiles.fire({
		origin = origin,
		velocity = velocity,
		gun = gun,
		model = npc.model,
		group = services.PlayerHitboxes.BULLET_GROUP,
		skip = skip,
	})
	Net.toAll("Results", {
		kind = "shot",
		origin = origin,
		velocity = velocity,
		drop = gun.bulletDrop,
		life = Ballistics.life(gun),
		model = npc.model,
	})
end

local function gatling(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	if targetRoot and npc.target then
		turnToward(npc, targetRoot.Position - npc.root.Position, TURN_GUN, dt)
		local was = lagged(npc.target :: Player, now - G.lag) or targetRoot.Position
		npc.aimAt = Vector3.new(was.X, centre.Y + AIM_HEIGHT, was.Z)
	end
	sendAim(npc, now)
	if t >= G.spin and npc.aimAt then
		local due = math.min(math.floor((t - G.spin) * G.rate) + 1, math.floor(npc.burst * G.rate))
		while npc.shots < due do
			npc.shots += 1
			fireBullet(npc)
		end
	end
	if t >= SnakeBoss.gatlingDone(npc.burst) then
		endMove(npc, now)
	end
end

local function launchGlob(npc: Npc, i: number, now: number, targetRoot: BasePart?)
	local aim = npc.aimAt or npc.root.Position
	if targetRoot then
		aim = targetRoot.Position + flat(targetRoot.AssemblyLinearVelocity) * (V.flight * V.lead)
	end
	if i > 1 then
		aim += SnakeBoss.dirOf(roll:NextNumber(0, TAU)) * (V.scatter * math.sqrt(roll:NextNumber()))
	end
	local from = npc.root.Position
	local reach = flat(aim - from)
	if reach.Magnitude > V.reach then
		aim = from + reach.Unit * V.reach
	end
	local point = Vector3.new(aim.X, groundAt(aim), aim.Z)
	npc.aimAt = point
	npc.model:SetAttribute("Glob" .. i, point)
	npc.model:SetAttribute("GlobAt" .. i, now)
	table.insert(globs, { to = point, lands = now + V.flight })
end

local function volley(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	if targetRoot and t < SnakeBoss.globAt(1) then
		turnToward(npc, targetRoot.Position - npc.root.Position, TURN_FAST, dt)
	end
	while npc.globsOut < npc.globs and t >= SnakeBoss.globAt(npc.globsOut + 1) do
		npc.globsOut += 1
		launchGlob(npc, npc.globsOut, now, targetRoot)
	end
	if t >= SnakeBoss.volleyDone(npc.globs) then
		endMove(npc, now)
	end
end

-- Whether flat point `p` is within `r` of the segment from `a` to `b`.
local function nearSegment(p: Vector3, a: Vector3, b: Vector3, r: number): boolean
	local ab = flat(b - a)
	local ap = flat(p - a)
	local length = ab:Dot(ab)
	local u = if length > 1e-6 then math.clamp(ap:Dot(ab) / length, 0, 1) else 0
	return (ap - ab * u).Magnitude <= r
end

local function charge(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	if t < C.aimUntil then
		aimCharge(npc, targetRoot) -- the strip follows the target until it locks
	end
	local from, to = npc.chargeFrom, npc.chargeTo
	if from == nil or to == nil then
		endMove(npc, now)
		return
	end
	local path = flat(to - from)
	local dir = if path.Magnitude > 1e-3 then path.Unit else flat(npc.root.CFrame.LookVector).Unit
	if t < C.windup then
		turnToward(npc, dir, TURN_FAST, dt)
		return
	end
	-- The rush: the root is put along the strip every frame, from where it
	-- stood to the strip's end in C.rush seconds. Left to its Humanoid
	-- (MoveTo at the rush's speed) it went nowhere (user, 2026-12-02: "the
	-- lunge forwards doesn't move the snake"). The Humanoid is still sent the
	-- same way so it doesn't pull back, and the velocity is set to match so
	-- devices see it slide, not hop.
	local speed = path.Magnitude / C.rush
	if not npc.rushing then
		npc.rushing = true
		npc.rushFrom = npc.root.Position
		npc.frontBefore = npc.root.Position + dir * FRONT
		npc.humanoid.WalkSpeed = math.max(speed, ROAM.speed)
		npc.humanoid:MoveTo(to)
		pcall(function()
			npc.root:SetNetworkOwner(nil) -- the server must own it to move it
		end)
	end
	local start = npc.rushFrom :: Vector3
	local u = math.clamp((t - C.windup) / C.rush, 0, 1)
	local position = start:Lerp(Vector3.new(to.X, start.Y, to.Z), u)
	npc.root.CFrame = CFrame.lookAt(position, position + dir)
	local fall = npc.root.AssemblyLinearVelocity.Y
	npc.root.AssemblyLinearVelocity = if u < 1 then Vector3.new(dir.X * speed, fall, dir.Z * speed) else Vector3.new(0, fall, 0)
	-- Whoever the front of it passes is run into: hurt once and shoved aside.
	local front = position + dir * FRONT
	for _, player in Players:GetPlayers() do
		if npc.hit[player] then
			continue
		end
		local root = livingRoot(player)
		if root and math.abs(root.Position.Y - centre.Y - 3) < 6 and nearSegment(root.Position, npc.frontBefore, front, C.width / 2 + 1) then
			npc.hit[player] = true
			hurt(player, C.damage)
			local side = flat(root.Position - front)
			side -= dir * side:Dot(dir)
			side = if side.Magnitude > 1e-3 then side.Unit else Vector3.new(-dir.Z, 0, dir.X)
			knock(player, (side + dir * 0.6) * C.shove)
		end
	end
	npc.frontBefore = front
	if u >= 1 then
		npc.humanoid.WalkSpeed = ROAM.speed
		startMove(npc, "sweep", now, targetRoot) -- straight into the tail sweep
	end
end

local function sweep(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	if t < S.windup then
		if targetRoot then
			turnToward(npc, targetRoot.Position - npc.root.Position, TURN_RATE, dt)
		end
	else
		-- The tail passes each player once, at the angle round the root they
		-- stand at, as far round as it has swept that far out (its far end
		-- lags, then snaps past: SnakeBossBody.sweepAt, as devices draw it):
		-- inside the half circle, within reach and on the ground, they're hit.
		local before = npc.sweptT
		npc.sweptT = t
		for _, player in Players:GetPlayers() do
			if npc.resolved[player] then
				continue
			end
			local root, humanoid = livingRoot(player)
			if root == nil or humanoid == nil then
				continue
			end
			local offset = flat(root.Position - npc.root.Position)
			local out = offset.Magnitude
			if out > S.reach then
				continue
			end
			local rel = ((SnakeBoss.bearing(offset) - npc.sweepFrom) * npc.sweepSpin) % TAU
			if rel > S.arc or rel > Body.sweepAt(out, t, npc.sweepSpin) then
				continue -- outside the half circle, or not reached yet
			end
			npc.resolved[player] = true
			if rel <= Body.sweepAt(out, before, npc.sweepSpin) then
				continue -- came in behind the tail
			end
			local lift = (root.Position.Y - centre.Y) - (humanoid.HipHeight + root.Size.Y / 2)
			if lift < S.clear then
				hurt(player, S.damage)
				knock(player, (if offset.Magnitude > 1e-3 then offset.Unit else SnakeBoss.dirOf(npc.sweepFrom)) * S.throw)
			end
		end
	end
	if t >= SnakeBoss.sweepDone() then
		endMove(npc, now)
	end
end

-- Where the snout is `t` seconds into the strike: its pose on the body's
-- heading, as devices draw it (and the head's hitbox sits).
local function snoutAt(npc: Npc, t: number): Vector3
	local pose = SnakeBoss.strikePose(t)
	local base = CFrame.new(SnakeBoss.base(npc.root.CFrame).Position) * CFrame.Angles(0, npc.yaw, 0)
	local dir = base:VectorToWorldSpace(pose.dir.Unit)
	return base:PointToWorldSpace(pose.at * SnakeBoss.SCALE) + dir * (SnakeBoss.HEAD_LENGTH * SnakeBoss.SCALE)
end

local function strike(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	if t < K.aimUntil then
		if targetRoot then
			turnToward(npc, targetRoot.Position - npc.root.Position, TURN_FAST, dt)
		end
		aimStrike(npc, targetRoot) -- the strip follows until it locks
	end
	if t < K.draw then
		return
	end
	-- The dart: the head shoots out on the body's heading, and the root
	-- lunges on with it for a target further off (put along the way frame
	-- by frame, as the charge's rush).
	if not npc.rushing then
		npc.rushing = true
		npc.rushFrom = npc.root.Position
		local ahead = flat(npc.root.CFrame.LookVector) -- down the strip (aimStrike)
		npc.strikeDir = if ahead.Magnitude > 1e-3 then ahead.Unit else CFrame.Angles(0, npc.yaw, 0).LookVector
		npc.snoutBefore = snoutAt(npc, K.draw)
		if npc.strikeLunge > 0.05 then
			npc.humanoid:MoveTo((npc.rushFrom :: Vector3) + npc.strikeDir * npc.strikeLunge)
			pcall(function()
				npc.root:SetNetworkOwner(nil)
			end)
		end
	end
	local dir = npc.strikeDir
	if npc.strikeLunge > 0.05 then
		local u = math.clamp((t - K.draw) / K.dart, 0, 1)
		local position = (npc.rushFrom :: Vector3) + dir * (npc.strikeLunge * SnakeBoss.strikeLunge(t))
		npc.root.CFrame = CFrame.lookAt(position, position + dir)
		local speed = 3 * (1 - u) ^ 2 * npc.strikeLunge / K.dart
		npc.root.AssemblyLinearVelocity = Vector3.new(dir.X * speed, npc.root.AssemblyLinearVelocity.Y, dir.Z * speed)
	end
	-- Whoever the head passes, out and held, is bitten once and shoved back.
	if SnakeBoss.striking(t) then
		local snout = snoutAt(npc, t)
		for _, player in Players:GetPlayers() do
			if npc.hit[player] then
				continue
			end
			local root = livingRoot(player)
			if root and math.abs(root.Position.Y - snout.Y) < 5 and nearSegment(root.Position, npc.snoutBefore, snout, K.radius + 1) then
				npc.hit[player] = true
				hurt(player, K.damage)
				knock(player, dir * K.shove)
			end
		end
		npc.snoutBefore = snout
	end
	if t >= SnakeBoss.strikeDone() then
		endMove(npc, now)
	end
end

local function dive(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	if t < D.aimUntil then
		aimDive(npc, targetRoot) -- the circle follows the target until it locks
	end
	local at = npc.diveAt
	if at == nil then
		endMove(npc, now)
		return
	end
	if t < D.rear then
		turnToward(npc, at - npc.root.Position, TURN_FAST, dt)
		return
	end
	-- The leap: the root is put along the arc every frame, from where it
	-- stood to DIVE.head short of the circle's middle (the head comes down
	-- on it), as the charge's rush: the Humanoid sent the same way and the
	-- velocity set to match, so devices see it fly, not hop.
	if not npc.rushing then
		npc.rushing = true
		local from = npc.root.Position
		local dir = flat(at - from)
		dir = if dir.Magnitude > 1e-3 then dir.Unit else flat(npc.root.CFrame.LookVector).Unit
		local land = inArena(Vector3.new(at.X, centre.Y, at.Z) - dir * D.head, ARENA.radius - 4)
		npc.diveFrom = from
		npc.diveTo = Vector3.new(land.X, groundAt(land) + SnakeBoss.ROOT_Y, land.Z)
		npc.diveDir = dir
		npc.humanoid:MoveTo(npc.diveTo :: Vector3)
		pcall(function()
			npc.root:SetNetworkOwner(nil)
		end)
	end
	local from, to, dir = npc.diveFrom :: Vector3, npc.diveTo :: Vector3, npc.diveDir
	local u = SnakeBoss.diveFlight(t)
	local peak = D.lift * flat(to - from).Magnitude
	local position = from:Lerp(to, u) + Vector3.new(0, 4 * peak * u * (1 - u), 0)
	npc.root.CFrame = CFrame.lookAt(position, position + dir)
	if u < 1 then
		npc.root.AssemblyLinearVelocity = (to - from) / D.flight + Vector3.new(0, 4 * peak * (1 - 2 * u) / D.flight, 0)
	else
		npc.root.AssemblyLinearVelocity = Vector3.zero
		if not npc.landed then
			-- The slam: everyone in the circle, on the ground, is hurt and
			-- thrown out of it.
			npc.landed = true
			for _, player in playersNear(at, D.radius) do
				local root = livingRoot(player)
				if root then
					hurt(player, D.damage)
					local away = flat(root.Position - at)
					knock(player, (if away.Magnitude > 1e-3 then away.Unit else dir) * D.throw)
				end
			end
		end
	end
	if t >= SnakeBoss.diveDone() then
		endMove(npc, now)
	end
end

local function frame(npc: Npc, now: number, dt: number)
	local t = now - npc.stateAt
	local targetRoot = npc.target and livingRoot(npc.target :: Player)
	local state = npc.state
	if state == "idle" then
		-- Facing the way players come from.
		turnToward(npc, entrance - npc.root.Position, TURN_RATE * 0.3, dt)
	elseif state == "roam" then
		local want = if targetRoot then targetRoot.Position - npc.root.Position else npc.humanoid.MoveDirection
		turnToward(npc, want, TURN_RATE, dt)
	elseif state == "taunt" then
		if targetRoot then
			turnToward(npc, targetRoot.Position - npc.root.Position, TURN_FAST, dt)
		end
		if t >= SnakeBoss.TAUNT.duration then
			npc.nextMove = now + 0.3
			setState(npc, "roam", now)
		end
	elseif state == "gatling" then
		gatling(npc, now, t, dt, targetRoot)
	elseif state == "volley" then
		volley(npc, now, t, dt, targetRoot)
	elseif state == "charge" then
		charge(npc, now, t, dt, targetRoot)
	elseif state == "sweep" then
		sweep(npc, now, t, dt, targetRoot)
	elseif state == "strike" then
		strike(npc, now, t, dt, targetRoot)
	elseif state == "dive" then
		dive(npc, now, t, dt, targetRoot)
	end
end

-- Globs land: a splash, then a puddle that burns, a tick at a time, until it dries.
local function landGlobs(now: number)
	for i = #globs, 1, -1 do
		local glob = globs[i]
		if now >= glob.lands then
			table.remove(globs, i)
			for _, player in playersNear(glob.to, V.radius) do
				hurt(player, V.splash)
			end
			table.insert(puddles, { at = glob.to, dries = glob.lands + V.puddleFor, nextTick = glob.lands + V.tick })
		end
	end
end

local function burnPuddles(now: number)
	for i = #puddles, 1, -1 do
		local puddle = puddles[i]
		if now >= puddle.dries then
			table.remove(puddles, i)
		elseif now >= puddle.nextTick then
			puddle.nextTick += V.tick
			for _, player in playersNear(puddle.at, V.puddleRadius) do
				hurt(player, V.burn)
			end
		end
	end
end

-- Spawning ---------------------------------------------------------------------------

local function standAt(npc: Npc, point: Vector3)
	local spot = Vector3.new(point.X, groundAt(point) + SnakeBoss.ROOT_Y, point.Z)
	local look = Vector3.new(entrance.X, spot.Y, entrance.Z)
	if flat(look - spot).Magnitude < 1e-3 then
		look = spot + Vector3.new(0, 0, -1)
	end
	npc.model:PivotTo(CFrame.lookAt(spot, look))
	npc.root.AssemblyLinearVelocity = Vector3.zero
	layTrail(npc)
	npc.held = Body.newHeld(npc.yaw) -- coiled and reared, as devices draw it coming back (Look's freshPose)
	npc.headAt, npc.headDir = SnakeBoss.POSES.restUp.at, SnakeBoss.POSES.restUp.dir.Unit
	-- The server turns it every frame, so the server must own its physics
	-- (see Snakes.standAt).
	pcall(function()
		npc.root:SetNetworkOwner(nil)
	end)
end

local function build()
	local row = NpcTypes[SnakeBoss.NPC_TYPE]
	local model = Instance.new("Model")
	model.Name = row.name
	model:SetAttribute("Arena", centre)

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = SnakeBoss.HULL
	root.Transparency = 1
	root.CanCollide = true
	root.CanQuery = false
	root.CanTouch = false
	root.Parent = model
	model.PrimaryPart = root

	local head = Instance.new("Part") -- the overhead health bar's anchor
	head.Name = "Head"
	head.Size = Vector3.new(0.5, 0.5, 0.5)
	head.Transparency = 1
	head.CanCollide = false
	head.CanQuery = false
	head.CanTouch = false
	head.Massless = true
	head.CFrame = root.CFrame * CFrame.new(0, SnakeBoss.BAR_HEIGHT, 0)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = head
	weld.Parent = head
	head.Parent = model

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.HipHeight = SnakeBoss.HIP_HEIGHT
	humanoid.AutoRotate = false
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.WalkSpeed = ROAM.speed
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
		state = "idle",
		stateAt = now,
		target = nil,
		nextThink = now,
		nextMove = now,
		lastMove = nil,
		calmSince = now,
		enraged = false,
		hit = {},
		resolved = {},
		aimAt = nil,
		aimSentAt = -math.huge,
		burst = G.burst,
		shots = 0,
		globs = 0,
		globsOut = 0,
		chargeFrom = nil,
		chargeTo = nil,
		rushing = false,
		rushFrom = nil,
		frontBefore = Vector3.zero,
		sweepFrom = 0,
		sweepSpin = S.spin,
		sweptT = S.windup,
		strikeTo = nil,
		strikeLunge = 0,
		strikeDir = Vector3.new(0, 0, -1),
		snoutBefore = Vector3.zero,
		diveAt = nil,
		diveFrom = nil,
		diveTo = nil,
		diveDir = Vector3.new(0, 0, -1),
		landed = false,
		lastDive = -math.huge,
		circle = 1,
		trail = {},
		trailLast = root.Position,
		yaw = 0,
		held = Body.newHeld(0),
		pose = SnakeBoss.POSES.restUp,
		headAt = SnakeBoss.POSES.restUp.at,
		headDir = SnakeBoss.POSES.restUp.dir.Unit,
		tip = nil,
		welds = {},
		boxesAt = -math.huge,
	}
	standAt(npc, centre)
	model:SetAttribute("Enraged", false)
	model:SetAttribute("Alert", false)
	setState(npc, "idle", now)

	npc.record = services.Entities.add(model, {
		name = row.name,
		level = row.level,
		rank = row.rank,
		maxHealth = row.health,
		shapes = Body.HITBOXES,
		onDeath = function(record)
			npc.target = nil
			model:SetAttribute("Alert", false)
			setState(npc, "down", clock())
			services.Entities.setTargetable(record, false)
			task.wait(ARENA.downFor)
			setState(npc, "gone", clock())
			root.CanCollide = false
			task.wait(ARENA.respawn)
			standAt(npc, centre)
			services.Entities.restore(record)
			npc.enraged = false
			model:SetAttribute("Enraged", false)
			npc.lastMove = nil
			npc.calmSince = clock()
			root.CanCollide = true
			services.Entities.setTargetable(record, true)
			setState(npc, "idle", clock())
		end,
	})
	if npc.record == nil then
		model:Destroy()
		return
	end
	-- Welds the hitboxes can be moved on (Entities welds them where they start).
	for i, part in npc.record.hitboxes do
		local fixed = part:FindFirstChildOfClass("WeldConstraint")
		if fixed then
			fixed:Destroy()
		end
		local weld = Instance.new("Weld")
		weld.Part0 = root
		weld.Part1 = part
		weld.C0 = Body.HITBOXES[i].offset
		weld.Parent = part
		npc.welds[i] = weld
	end
	CollectionService:AddTag(model, SnakeBoss.TAG)
	boss = npc
end

-- The arena floor: a sand circle with a darker rim, so it can be found.
local function buildArena()
	local function disc(name: string, width: number, colour: Color3, lift: number)
		local part = Instance.new("Part")
		part.Name = name
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(0.2, width, width)
		part.CFrame = CFrame.new(centre.X, centre.Y + lift, centre.Z) * CFrame.Angles(0, 0, math.pi / 2)
		part.Color = colour
		part.Material = Enum.Material.SmoothPlastic
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Parent = folder
	end
	disc("ArenaRim", ARENA.radius * 2 + 12, Color3.fromRGB(150, 108, 70), 0.08)
	disc("ArenaSand", ARENA.radius * 2 + 6, Color3.fromRGB(200, 164, 112), 0.1)
end

function Fight.init(registry)
	services = registry
end

function Fight.start()
	folder = Instance.new("Folder")
	folder.Name = "SnakeBoss"
	folder.Parent = Workspace
	local spawn = spawnFrame()
	entrance = spawn.Position
	local point = spawn:PointToWorldSpace(ARENA.offset)
	centre = Vector3.new(point.X, groundAt(point), point.Z)
	buildArena()
	build()

	Players.PlayerRemoving:Connect(function(player)
		history[player] = nil
	end)

	RunService.Heartbeat:Connect(function(dt)
		local now = clock()
		recordHistory(now)
		landGlobs(now)
		burnPuddles(now)
		local npc = boss
		if npc == nil or npc.state == "down" or npc.state == "gone" or npc.model.Parent == nil then
			return
		end
		if now >= npc.nextThink then
			npc.nextThink = now + THINK
			think(npc, now)
		end
		frame(npc, now, dt)
		followTrail(npc, now, dt)
		holdBody(npc, now, dt)
		placeBoxes(npc, now)
	end)
end

return Fight
