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
	  Moves    picked by the target's distance (the strike and the
	           Sidewinder twice as often, the dive, the storm, the Sidewinder
	           and High Noon each at most every so often, the whip whenever
	           a player is near its tail), never the same one twice running,
	           with a short slither between (ROAM.gap) round the target,
	           ROAM.keep studs off it and weaving in and out, head first
	           along its body (it faces the way it goes), its head turned
	           to watch them (AimAt: SnakeBoss.watchTurn); the last
	           ROAM.ready seconds of it, it stops and turns to face them,
	           ready:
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
	             aside
	    Whip     a player near its tail: only the end of the tail lashes,
	             across a fan round where it lifts (WHIP.arc): anyone in it,
	             within reach and on the ground is hurt and thrown
	             (Movement.Knock) as the gun on its end passes them
	    Storm    Rattle Storm: coiled, its head low and the tail arched high
	             over it like a scorpion's sting, the body still, the gun
	             sweeps a fan of slow bullets across where the target stood
	             and back (SnakeBoss.sprayAim, from sprayBase; real bullets,
	             as the gatling's); enraged, a wider fan for longer
	    Strafe   the Sidewinder: slithers round the target as the roam does,
	             faster and weaving further in and out, the gun up at the end
	             of its tail firing bursts at where they were; whoever its
	             front runs into is hurt
	    Noon     High Noon: rears up while rocks rise for cover, a sight
	             line follows one player and locks, then one huge shot down
	             it, stopped by the first rock. Enough damage to its head
	             before the draw stuns it (Entities onHit)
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
	how it holds itself as they do (how wound the coil is, how deep the S,
	how much neck, how the tail holds the gun: Shared SnakeBossBody.ease),
	lays the coil into the trail when a state that doesn't want it begins
	(SnakeBossBody.bake), sends where along its wave the S is (`Weave`, which
	devices close on) and puts boxes on the body that gives, in its curves,
	coiled, in the air or anywhere between: ten along the body, two on the
	tail and its gun, one on the neck and one on the head
	(SnakeBossBody.boxes), BOX_EVERY seconds. In the dive the trail is laid
	along the arc it flies, so the body and its boxes follow it through the
	air, and falls to the ground once it lands.

	Hits on players come straight off the Humanoid (a ForceField blocks them),
	except the bullets (the gatling's, the storm's, the strafe's), which go
	through Projectiles like any NPC shot.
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
local W = SnakeBoss.WHIP
local K = SnakeBoss.STRIKE
local D = SnakeBoss.DIVE
local ST = SnakeBoss.STORM
local F = SnakeBoss.STRAFE
local NN = SnakeBoss.NOON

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
local WEAVE_SEND = 0.1 -- seconds between Weave updates at most ...
local WEAVE_MOVE = 0.08 -- ... and radians the S must have moved along its wave to be sent again
local NOON_SEND = 1 / 12 -- seconds between NoonAt updates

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
	resolved: { [Player]: boolean }, -- whip: who the tail has passed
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
	whip: Body.Whip?, -- where the tail lifts, the fan's start and which way round (WhipAt, WhipFrom, WhipSpin)
	whipT: number, -- the whip's time last frame (how far across the gun was then: SnakeBoss.whipAt)
	spray: number, -- the storm's seconds of fire ...
	sprayAt: Vector3, -- ... the sand under where its target stood (the fan's middle) ...
	sprayArc: number, -- ... the fan ...
	spraySpin: number, -- ... and which way the gun sweeps first (+1 the way bearings grow)
	strafeSpin: number, -- the Sidewinder: which way round its target it slithers
	noonAim: Vector3?, -- where High Noon's sight line ends
	noonSentAt: number,
	headTaken: number, -- damage its head has taken since High Noon began
	fired: boolean,
	lastStorm: number,
	lastStrafe: number,
	lastNoon: number,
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
	gunAt: Vector3?, -- where the tail holds the gun's back now, and the way it points (SnakeBossBody.placeHold): the strafe fires from it
	gunDir: Vector3,
	weaveSent: number, -- the S's phase last sent (Weave), and when
	weaveSentAt: number,
	welds: { Weld }, -- the hitboxes' (Entities order), so they can be moved
	boxesAt: number,
}

type Glob = { to: Vector3, lands: number }
type Rock = { model: Model, at: CFrame, drop: number, risesAt: number, sinksAt: number }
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
-- High Noon's cover: they stand a while after the shot.
local rocks: { Rock } = {}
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

local function smoothstepOf(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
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

-- Where the end of the tail lifts off the sand for the whip (on the ground,
-- WHIP.length studs of body from its tip, on the body the server boxes),
-- and the way on along the body there.
local function whipBase(npc: Npc): (Vector3, Vector3)
	local here = SnakeBoss.base(npc.root.CFrame).Position
	local ahead = CFrame.Angles(0, npc.yaw, 0).LookVector
	local path = Body.ground(npc.trail, here, ahead, npc.held)
	local d0 = SnakeBoss.SEGMENTS * SnakeBoss.CHORD - W.length - npc.held.neck
	local at = Body.at(path, d0)
	local onward = flat(Body.at(path, d0 + 0.5) - at)
	return Vector3.new(at.X, groundAt(at), at.Z), if onward.Magnitude > 1e-3 then onward.Unit else -ahead
end

-- The whip's fan: round where the tail lifts, centred on the way the body
-- runs on there turned toward `toward` (WHIP.steer at most), lashing from
-- the side nearer where the tail lies now.
local function startWhip(npc: Npc, toward: Vector3?)
	local at, onward = whipBase(npc)
	local on = SnakeBoss.bearing(onward)
	local steer = 0
	if toward then
		local off = flat(toward - at)
		if off.Magnitude > 1e-3 then
			steer = math.clamp((SnakeBoss.bearing(off) - on + math.pi) % TAU - math.pi, -W.steer, W.steer)
		end
	end
	local spin = if steer > 0.02 then 1 elseif steer < -0.02 then -1 elseif roll:NextNumber() < 0.5 then 1 else -1
	local from = (on + steer - spin * W.arc / 2) % TAU
	npc.whip = { at = at, from = from, spin = spin }
	npc.whipT = 0
	npc.model:SetAttribute("WhipAt", at)
	npc.model:SetAttribute("WhipFrom", from)
	npc.model:SetAttribute("WhipSpin", spin)
end

-- High Noon's cover: NOON.rocks boulders round the middle, spread out, not
-- on the boss or on anyone, rising out of the sand (stepRocks).
local function raiseRocks(npc: Npc, now: number)
	local here = flat(npc.root.Position)
	local turn = roll:NextNumber(0, TAU)
	for i = 1, NN.rocks do
		local spot: Vector3? = nil
		for try = 0, 5 do
			local bearing = turn + TAU * (i - 1) / NN.rocks + roll:NextNumber(-0.3, 0.3) + try * 0.5
			local p = centre + SnakeBoss.dirOf(bearing) * roll:NextNumber(NN.rockFrom, NN.rockTo)
			local clear = (flat(p) - here).Magnitude > 16
			for _, player in Players:GetPlayers() do
				local root = livingRoot(player)
				if root and (flat(root.Position) - flat(p)).Magnitude < 7 then
					clear = false
				end
			end
			if clear then
				spot = p
				break
			end
		end
		if spot == nil then
			continue
		end
		local size = NN.rockSize * roll:NextNumber(0.85, 1.15)
		local at = CFrame.new(spot.X, groundAt(spot) + size.Y / 2 - 0.6, spot.Z) * CFrame.Angles(0, roll:NextNumber(0, TAU), 0)
		local model = Instance.new("Model")
		model.Name = "Rock"
		local function piece(name: string, part: BasePart, offset: CFrame, scale: Vector3, shade: number)
			part.Name = name
			part.Size = size * scale
			part.CFrame = at * offset
			part.Material = Enum.Material.Sandstone
			part.Color = Color3.fromRGB(math.round(184 * shade), math.round(138 * shade), math.round(96 * shade))
			part.Anchored = true
			part.CanCollide = true
			part.CanQuery = true -- the shot and every bullet stop on it
			part.CanTouch = false
			part.Parent = model
		end
		local tilt = CFrame.Angles(roll:NextNumber(-0.1, 0.1), 0, roll:NextNumber(-0.1, 0.1))
		piece("Body", Instance.new("Part"), tilt, Vector3.one, 1)
		piece("Side", Instance.new("Part"), CFrame.new(size.X * 0.42, -size.Y * 0.18, size.Z * 0.1) * CFrame.Angles(0, 0.6, 0.15), Vector3.new(0.55, 0.62, 0.7), 0.9)
		piece("Cap", Instance.new("WedgePart"), tilt * CFrame.new(-size.X * 0.12, size.Y * 0.62, 0) * CFrame.Angles(0, math.pi / 2, 0), Vector3.new(0.6, 0.28, 0.7), 1.08)
		model.PrimaryPart = model:FindFirstChild("Body") :: BasePart
		local drop = size.Y * 1.3
		model:PivotTo(at * CFrame.new(0, -drop, 0))
		model.Parent = folder
		table.insert(rocks, { model = model, at = at, drop = drop, risesAt = now, sinksAt = now + NN.rockRise + NN.rockStay })
	end
end

-- Rocks rise out of the sand, stand, sink back and are gone.
local function stepRocks(now: number)
	for i = #rocks, 1, -1 do
		local rock = rocks[i]
		local down
		if now >= rock.sinksAt + NN.rockRise then
			rock.model:Destroy()
			table.remove(rocks, i)
			continue
		elseif now >= rock.sinksAt then
			down = smoothstepOf((now - rock.sinksAt) / NN.rockRise)
		elseif now < rock.risesAt + NN.rockRise then
			down = 1 - smoothstepOf((now - rock.risesAt) / NN.rockRise)
		else
			continue
		end
		rock.model:PivotTo(rock.at * CFrame.new(0, -rock.drop * down, 0))
	end
end

-- All of them back into the sand now (it was knocked out).
local function sinkRocks(now: number)
	for _, rock in rocks do
		rock.sinksAt = math.min(rock.sinksAt, now)
	end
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
	elseif move == "whip" then
		startWhip(npc, if targetRoot then targetRoot.Position else nil)
	elseif move == "storm" then
		npc.lastStorm = now
		npc.spray = if npc.enraged then ST.sprayEnraged else ST.spray
		npc.sprayArc = if npc.enraged then ST.arcEnraged else ST.arc
		npc.spraySpin = if roll:NextNumber() < 0.5 then 1 else -1
		npc.sprayAt = Vector3.new(aim.X, groundAt(aim), aim.Z)
		npc.shots = 0
		npc.aimAt = SnakeBoss.sprayAim(SnakeBoss.base(npc.root.CFrame).Position, npc.sprayAt, 0, npc.sprayArc, npc.spraySpin)
		npc.model:SetAttribute("Spray", npc.spray)
		npc.model:SetAttribute("SprayAt", npc.sprayAt)
		npc.model:SetAttribute("SprayArc", npc.sprayArc)
		npc.model:SetAttribute("SpraySpin", npc.spraySpin)
	elseif move == "strafe" then
		npc.lastStrafe = now
		npc.strafeSpin = npc.circle -- on round the way it was slithering
		npc.shots = 0
		npc.frontBefore = npc.root.Position + flat(npc.root.CFrame.LookVector).Unit * FRONT
		npc.aimAt = Vector3.new(aim.X, centre.Y + AIM_HEIGHT, aim.Z)
		npc.aimSentAt = -math.huge
		sendAim(npc, now)
	elseif move == "noon" then
		npc.lastNoon = now
		npc.headTaken = 0
		npc.fired = false
		npc.noonAim = Vector3.new(aim.X, groundAt(aim) + NN.height, aim.Z)
		npc.noonSentAt = now
		npc.model:SetAttribute("NoonAt", npc.noonAim)
		raiseRocks(npc, now)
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

-- Which move, for a target this far off: the strike and the Sidewinder
-- twice as likely as the others, the dive, the storm, the Sidewinder and
-- High Noon each at most every so often, the whip (three times as likely)
-- when a player is near its tail (`tail`), never the same one twice
-- running (while there is anything else).
local function chooseMove(npc: Npc, distance: number, now: number, tail: boolean): string?
	local options = {}
	local function offer(move: string, low: number, high: number, weight: number)
		if distance >= low and distance <= high then
			for _ = 1, weight do
				table.insert(options, move)
			end
		end
	end
	if tail then
		offer("whip", 0, math.huge, 3)
	end
	offer("strike", K.minRange, K.maxRange, 2)
	offer("gatling", G.minRange, G.maxRange, 1)
	offer("volley", V.minRange, V.maxRange, 1)
	offer("charge", C.minRange, C.maxRange, 1)
	if now - npc.lastDive >= D.cooldown then
		offer("dive", D.minRange, D.maxRange, 1)
	end
	if now - npc.lastStorm >= ST.cooldown then
		offer("storm", ST.minRange, ST.maxRange, 1)
	end
	if now - npc.lastStrafe >= F.cooldown then
		offer("strafe", F.minRange, F.maxRange, 2)
	end
	if now - npc.lastNoon >= NN.cooldown then
		offer("noon", NN.minRange, NN.maxRange, 1)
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
		-- Anyone near its tail (and further from its head)?
		local tail = false
		local tailAt = whipBase(npc)
		for _, player in Players:GetPlayers() do
			local root = livingRoot(player)
			if root then
				local fromTail = flat(root.Position - tailAt).Magnitude
				if fromTail <= W.near and fromTail < flat(root.Position - position).Magnitude then
					tail = true
				end
			end
		end
		local move = chooseMove(npc, distance, now, tail)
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
	-- Slither round the target, ROAM.keep studs off it and weaving in and
	-- out: a step round that circle at a time, the way it last went,
	-- turning back at the arena's edge and now and then; it faces the way it
	-- goes (frame) and its body trails after it.
	local away = flat(position - targetRoot.Position)
	away = if away.Magnitude > 1e-3 then away.Unit else -flat(npc.root.CFrame.LookVector)
	if roll:NextNumber() < ROAM.flip * THINK then
		npc.circle = -npc.circle
	end
	local keep = ROAM.keep + ROAM.weave * math.sin(ROAM.weaveRate * now)
	local function around(): Vector3
		return targetRoot.Position + SnakeBoss.dirOf(SnakeBoss.bearing(away) + npc.circle * ROAM.step) * keep
	end
	local goal = around()
	if flat(goal - centre).Magnitude > ARENA.radius - 6 then
		npc.circle = -npc.circle
		goal = inArena(around(), ARENA.radius - 6)
	end
	npc.humanoid.WalkSpeed = if npc.enraged then ROAM.speedEnraged else ROAM.speed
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
-- how wound the coil is (a state that doesn't want it lays it into the
-- trail first, as devices do: SnakeBossBody.bake), how deep the S, how much
-- body stands in the neck, how the tail holds the gun, where the head is
-- (eased toward each move's pose at the rate devices ease theirs:
-- SnakeBoss.headRate). Where the S is along its wave goes to devices
-- (Weave), which close on it.
local function holdBody(npc: Npc, now: number, dt: number)
	local t = now - npc.stateAt
	local held = npc.held
	local here = SnakeBoss.base(npc.root.CFrame).Position
	local ahead = CFrame.Angles(0, npc.yaw, 0).LookVector
	local shape = Body.shapeFor(npc.state, t, npc.model:GetAttribute("Alert") == true, held.speed, SnakeBoss.watchTurn(here, npc.yaw, npc.aimAt))
	if shape.coil < 0.5 and held.coil > 0.001 then
		Body.bake(held, npc.trail, here, ahead)
	end
	Body.ease(held, shape, npc.yaw, dt)
	local ease = 1 - math.exp(-SnakeBoss.headRate(npc.state, t, npc.globs) * dt)
	npc.headAt = npc.headAt:Lerp(shape.pose.at, ease)
	npc.headDir = npc.headDir:Lerp(shape.pose.dir.Unit, ease)
	npc.pose = { at = npc.headAt, dir = npc.headDir, neck = shape.pose.neck }
	if held.tailLift > 0.001 then
		-- Where the tail holds the gun, eased on its own body as devices ease
		-- it on theirs.
		local path = Body.ground(npc.trail, here, ahead, held)
		local whip = if npc.state == "whip" then npc.whip else nil
		local baseAt, onward = Body.holdGun(held, path, ahead, here, npc.root.CFrame, npc.yaw, whip, t, npc.aimAt, dt, SnakeBoss.holdCatchFrom(npc.state))
		local hold, holdDir = Body.placeHold(held, baseAt, onward)
		npc.gunAt, npc.gunDir = hold, holdDir
	else
		npc.gunAt = nil
	end
	local phase = held.phase % TAU
	local moved = math.abs((phase - npc.weaveSent + math.pi) % TAU - math.pi)
	if moved > WEAVE_MOVE and now - npc.weaveSentAt >= WEAVE_SEND then
		npc.weaveSent, npc.weaveSentAt = phase, now
		npc.model:SetAttribute("Weave", phase)
	end
end

-- The hitboxes where the body lies now (SnakeBossBody.boxes).
local function placeBoxes(npc: Npc, now: number)
	if now < npc.boxesAt then
		return
	end
	npc.boxesAt = now + BOX_EVERY
	local whip = if npc.state == "whip" then npc.whip else nil
	local boxes = Body.boxes(npc.root.CFrame, npc.trail, npc.held, npc.yaw, npc.pose, whip, now - npc.stateAt, npc.aimAt)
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

-- One real bullet from `origin` at `velocity` (Server Projectiles), drawn
-- by every device (EffectsHud, Results "shot").
local function shoot(npc: Npc, origin: Vector3, velocity: Vector3, gun)
	-- Through every character's body parts (the hitboxes stand in for
	-- those) and through its own hitboxes; High Noon's rocks stop it.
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

-- One of the gatling's bullets, from the muzzle at `aim` (or from `from`,
-- the gun's back: the Sidewinder's, the storm's), `spread` degrees about it.
local function fireAt(npc: Npc, aim: Vector3, gun, spread: number, from: Vector3?)
	local origin = if from then from + (aim - from).Unit * SnakeBoss.MUZZLE_OUT else SnakeBoss.muzzle(npc.root.CFrame, aim)
	local offset = aim - origin
	if offset.Magnitude < 1 then
		return
	end
	local direction = Ballistics.spread(offset.Unit, spread, roll:NextNumber(), roll:NextNumber())
	shoot(npc, origin, Ballistics.launch(origin, origin + direction * offset.Magnitude, gun.bulletSpeed, gun.bulletDrop), gun)
end

local function fireBullet(npc: Npc)
	fireAt(npc, npc.aimAt :: Vector3, G.gun, G.spread)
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
		endMove(npc, now)
	end
end

local function whip(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	local move = npc.whip
	if move == nil then
		endMove(npc, now)
		return
	end
	if t >= W.windup then
		-- The gun passes each player once, at the angle round where the tail
		-- lifts they stand at (SnakeBoss.whipAt, as devices draw it): inside
		-- the fan, within reach and on the ground, they're hit.
		local before = SnakeBoss.whipAt(npc.whipT)
		local across = SnakeBoss.whipAt(t)
		npc.whipT = t
		for _, player in Players:GetPlayers() do
			if npc.resolved[player] then
				continue
			end
			local root, humanoid = livingRoot(player)
			if root == nil or humanoid == nil then
				continue
			end
			local offset = flat(root.Position - move.at)
			if offset.Magnitude > W.reach then
				continue
			end
			local rel = ((SnakeBoss.bearing(offset) - move.from) * move.spin) % TAU
			if rel > W.arc or rel > W.arc * across then
				continue -- outside the fan, or not reached yet
			end
			npc.resolved[player] = true
			if rel <= W.arc * before then
				continue -- came in behind the tail
			end
			local lift = (root.Position.Y - move.at.Y) - (humanoid.HipHeight + root.Size.Y / 2)
			if lift < W.clear then
				hurt(player, W.damage)
				knock(player, (if offset.Magnitude > 1e-3 then offset.Unit else SnakeBoss.dirOf(move.from)) * W.throw)
			end
		end
	else
		npc.whipT = t
	end
	if t >= SnakeBoss.whipDone() then
		endMove(npc, now)
	end
end

-- Rattle Storm: the body turns to face the fan's middle while it coils
-- and raises the gun, then holds still; the gun, arched over its body,
-- sweeps across the fan and back (SnakeBoss.sprayAim, as devices draw it),
-- a slow bullet along it every 1/rate seconds from its muzzle (sprayBase,
-- MUZZLE_OUT on along the aim).
local function storm(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	if t < ST.raise then
		turnToward(npc, npc.sprayAt - npc.root.Position, TURN_FAST, dt)
	end
	npc.aimAt = SnakeBoss.sprayAim(SnakeBoss.base(npc.root.CFrame).Position, npc.sprayAt, t, npc.sprayArc, npc.spraySpin)
	if t >= ST.fire then
		local due = math.min(math.floor((t - ST.fire) * ST.rate) + 1, math.floor(npc.spray * ST.rate))
		while npc.shots < due do
			npc.shots += 1
			fireAt(npc, npc.aimAt :: Vector3, ST.gun, ST.spread, SnakeBoss.sprayBase(npc.root.CFrame))
		end
	end
	if t >= SnakeBoss.stormDone(npc.spray) then
		endMove(npc, now)
	end
end

-- Sidewinder: it slithers round its target as the roam does (a step round
-- the circle at a time, MoveTo, facing the way it goes, its body
-- trailing), faster and weaving further in and out, turning back at the
-- arena's edge; the gun up at the end of its tail fires bursts at where
-- they were a moment ago from where the tail holds it (npc.gunAt, as
-- devices draw it); whoever its front runs into is hurt and shoved aside.
local function strafe(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	local position = npc.root.Position
	if targetRoot and npc.target then
		local was = lagged(npc.target :: Player, now - F.lag) or targetRoot.Position
		npc.aimAt = Vector3.new(was.X, centre.Y + AIM_HEIGHT, was.Z)
	end
	sendAim(npc, now)
	local running = t >= F.windup and t < F.windup + F.run
	if targetRoot then
		local away = flat(position - targetRoot.Position)
		away = if away.Magnitude > 1e-3 then away.Unit else -flat(npc.root.CFrame.LookVector).Unit
		local out = F.keep + F.weave * math.sin(F.weaveRate * math.max(t - F.windup, 0))
		local function around(spin: number): Vector3
			return targetRoot.Position + SnakeBoss.dirOf(SnakeBoss.bearing(away) + spin * F.step) * out
		end
		local goal = around(npc.strafeSpin)
		if flat(goal - centre).Magnitude > ARENA.radius - 6 then
			local other = around(-npc.strafeSpin)
			if flat(other - centre).Magnitude <= ARENA.radius - 6 then
				npc.strafeSpin = -npc.strafeSpin
				goal = other
			else
				goal = inArena(goal, ARENA.radius - 6)
			end
		end
		turnToward(npc, goal - position, TURN_FAST, dt)
		if running then
			npc.humanoid.WalkSpeed = F.speed
			npc.humanoid:MoveTo(goal)
		end
	end
	if not running then
		npc.humanoid:MoveTo(position)
	end
	local dir = flat(npc.root.CFrame.LookVector).Unit
	local front = position + dir * FRONT
	if running then
		for _, player in Players:GetPlayers() do
			if npc.hit[player] then
				continue
			end
			local root = livingRoot(player)
			if root and math.abs(root.Position.Y - centre.Y - 3) < 6 and nearSegment(root.Position, npc.frontBefore, front, C.width / 2) then
				npc.hit[player] = true
				hurt(player, F.gun.damage * 2)
				local side = flat(root.Position - front)
				side -= dir * side:Dot(dir)
				side = if side.Magnitude > 1e-3 then side.Unit else Vector3.new(-dir.Z, 0, dir.X)
				knock(player, side * C.shove)
			end
		end
	end
	npc.frontBefore = front
	if npc.aimAt and npc.gunAt then
		local due = SnakeBoss.strafeDue(t, npc.enraged)
		while npc.shots < due do
			npc.shots += 1
			fireAt(npc, npc.aimAt :: Vector3, F.gun, F.spread, npc.gunAt)
		end
	end
	if t >= SnakeBoss.strafeDone() then
		npc.humanoid.WalkSpeed = ROAM.speed
		npc.circle = npc.strafeSpin -- the roam goes on round the same way
		endMove(npc, now)
	end
end

-- Where High Noon's sight line starts: its eye, on the head as it is held now.
local function eyeOf(npc: Npc): Vector3
	local base = CFrame.new(SnakeBoss.base(npc.root.CFrame).Position) * CFrame.Angles(0, npc.yaw, 0)
	return base:PointToWorldSpace(npc.headAt * SnakeBoss.SCALE) + base:VectorToWorldSpace(npc.headDir.Unit) * (1.5 * SnakeBoss.SCALE)
end

-- High Noon: the line follows its target (NOON.track) until it locks, then
-- the shot, from the gun drawn over its back, down the line: it stops at
-- the first rock (or the ground, or NOON.length); anyone within
-- NOON.width of it is hit hard and thrown along it.
local function noon(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	if t < NN.flash and npc.headTaken >= NN.stun then
		npc.model:SetAttribute("NoonAt", nil)
		setState(npc, "stunned", now)
		return
	end
	local aim = npc.noonAim :: Vector3
	if t < NN.lock and targetRoot then
		turnToward(npc, targetRoot.Position - npc.root.Position, TURN_RATE, dt)
		local want = Vector3.new(targetRoot.Position.X, groundAt(targetRoot.Position) + NN.height, targetRoot.Position.Z)
		local eye = eyeOf(npc)
		local most = NN.track * (want - eye).Magnitude * dt
		local gap = want - aim
		aim = if gap.Magnitude > most then aim + gap.Unit * most else want
		npc.noonAim = aim
		if now - npc.noonSentAt >= NOON_SEND then
			npc.noonSentAt = now
			npc.model:SetAttribute("NoonAt", aim)
		end
	elseif t >= NN.lock and npc.model:GetAttribute("NoonAt") ~= aim then
		npc.model:SetAttribute("NoonAt", aim) -- exactly where it locked
	end
	npc.aimAt = aim -- the drawn gun aims down the line (SnakeBossBody.hold "aim")
	if t >= NN.fire and not npc.fired then
		npc.fired = true
		local origin = SnakeBoss.muzzle(npc.root.CFrame, aim)
		local dir = (aim - origin).Unit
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
		params.FilterDescendantsInstances = skip
		local result = Workspace:Raycast(origin, dir * NN.length, params)
		local stop = if result then result.Position else origin + dir * NN.length
		npc.model:SetAttribute("NoonEnd", stop)
		npc.model:SetAttribute("NoonShot", npc.stateAt)
		for _, player in Players:GetPlayers() do
			local root = livingRoot(player)
			if root then
				local along = math.clamp((root.Position - origin):Dot(dir), 0, (stop - origin).Magnitude)
				if (root.Position - (origin + dir * along)).Magnitude <= NN.width then
					hurt(player, NN.damage)
					local push = flat(dir)
					knock(player, (if push.Magnitude > 1e-3 then push.Unit else Vector3.new(0, 0, 1)) * NN.throw)
				end
			end
		end
	end
	if t >= SnakeBoss.noonDone() then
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
		-- Head first the way it slithers (its head turns to watch its target:
		-- SnakeBoss.watchTurn, toward AimAt); stopped and ready before a
		-- move, it turns to face them. (It used to face them all the way
		-- round, sliding sideways: user, 2026-12-02, "it doesn't really give
		-- us that slither around feeling that snakes do".)
		local ready = now >= npc.nextMove - (if npc.enraged then ROAM.readyEnraged else ROAM.ready)
		local going = flat(npc.humanoid.WalkToPoint - npc.root.Position)
		if targetRoot and (ready or going.Magnitude < 2) then
			turnToward(npc, targetRoot.Position - npc.root.Position, TURN_RATE, dt)
		elseif going.Magnitude >= 2 then
			turnToward(npc, going, TURN_RATE, dt)
		end
		if targetRoot then
			npc.aimAt = targetRoot.Position
			sendAim(npc, now)
		end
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
	elseif state == "whip" then
		whip(npc, now, t, dt, targetRoot)
	elseif state == "storm" then
		storm(npc, now, t, dt, targetRoot)
	elseif state == "strafe" then
		strafe(npc, now, t, dt, targetRoot)
	elseif state == "noon" then
		noon(npc, now, t, dt, targetRoot)
	elseif state == "stunned" then
		if t >= SnakeBoss.STUN.duration then
			endMove(npc, now)
		end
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
	npc.weaveSent = -1
	npc.model:SetAttribute("Weave", 0)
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
		whip = nil,
		whipT = 0,
		spray = ST.spray,
		sprayAt = Vector3.zero,
		sprayArc = ST.arc,
		spraySpin = 1,
		strafeSpin = 1,
		noonAim = nil,
		noonSentAt = -math.huge,
		headTaken = 0,
		fired = false,
		lastStorm = -math.huge,
		lastStrafe = -math.huge,
		lastNoon = -math.huge,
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
		gunAt = nil,
		gunDir = Vector3.new(0, 1, 0),
		weaveSent = -1,
		weaveSentAt = -math.huge,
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
		-- Damage to its head during High Noon, before the draw, stuns it.
		onHit = function(_, zone: string, amount: number)
			if zone == "Head" and npc.state == "noon" and clock() - npc.stateAt < NN.flash then
				npc.headTaken += amount
			end
		end,
		onDeath = function(record)
			npc.target = nil
			model:SetAttribute("Alert", false)
			sinkRocks(clock())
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
		stepRocks(now)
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
