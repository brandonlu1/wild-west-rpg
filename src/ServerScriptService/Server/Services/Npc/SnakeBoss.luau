--[[
	SnakeBoss (server)
	Old Rattlebarrel, the first boss fight (user, 2026-12-02: "could we make
	our first boss fight? it will be a snake boss ... its tail will be a
	machine gun barrel that it will spin. it will have a few signature
	moves").

	One boss in a sand arena on its home's pad (Shared.Tables.WorldMap
	Homes.SnakeBoss; its numbers are Shared.Monsters.SnakeBoss ARENA). What
	it does (think() picks, THINK seconds apart; frame() runs the timings
	every Heartbeat):
	  Idle     nobody near: lies coiled in the middle, head up, facing the
	           way players come from
	  Taunt    a living player comes within ARENA.aggro of the middle: it
	           rears up and hisses at them, then the fight starts
	  Moves    picked by the target's distance (chooseMove: the strike and
	           the whip up close, the charge, the dive and the Sidewinder
	           further off, more often the further off, and only those once a
	           target has stayed far off ROAM.camp seconds: it goes after
	           them), the dive, the storm, the Sidewinder and High Noon each
	           at most every so often, never the same one twice running; some
	           run straight on into another (followUp: a second strike; a
	           strike or the whip after the charge, the dive or the
	           Sidewinder). Between them (ROAM.gap) it closes in on the target
	           head first, weaving, to ROAM.close studs, faster the further
	           off they are, picking its way clear of its own body
	           (SnakeBossBody.clearHeading), its head turned to watch them
	           (AimAt: SnakeBoss.watchTurn); there, and the last ROAM.ready
	           seconds before a move, it stops and turns to face them, ready.
	           (It used to circle them 22 studs off, and its body, longer than
	           the circle, ran through itself: user, 2026-12-03, "the snake
	           also slithering clips through its own tail".)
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
	    Charge   head low, rattling, then rushes at the target (the root
	             driven on frame by frame), turning after them
	             (CHARGE.steer) until they are behind its head, runs on a
	             moment and brakes: anyone it runs into is hurt and shoved
	             aside. Missed, it stands winded (Recover: the opening); on a
	             hit it goes straight on into a strike or the whip
	    Whip     a player near its tail: only the end of the tail lashes,
	             across a fan round where it lifts (WHIP.arc): anyone in it,
	             within reach and on the ground is hurt and thrown
	             (Movement.Knock) as the gun on its end passes them
	    Storm    Rattle Storm: coiled, its head low and the tail arched high
	             over it like a scorpion's sting, the body still, the gun
	             sweeps a fan of slow bullets across where the target stood
	             and back (SnakeBoss.sprayAim, from sprayBase; real bullets,
	             as the gatling's); enraged, a wider fan for longer
	    Strafe   the Sidewinder: slithers past the target at speed, a little
	             to one side and on beyond them, the gun up at the end of its
	             tail firing one stream at where they were; whoever its front runs
	             into is hurt
	    Noon     High Noon: rears up while rocks rise for cover, a sight
	             line follows one player and locks, then a stream rakes it
	             (real bullets: the rocks stop them). Enough damage to its head
	             before the draw stuns it (Entities onHit)
	    Cloudburst  the gun held straight up fires a stream into the sky;
	             red circles follow every player, stop, and it pours down on
	             them: a hurt each CLOUDBURST.tick to anyone in one (the
	             bullets falling into them are only drawn)
	    Quickdraw  the gun over its back, a red sight line on every player
	             (alone, QUICKDRAW.least on the one); each stops in turn and
	             the stream goes down it, walking on from line to line
	  Coil     a target close by and further round than it can turn where it
	           lies (inPlace): it gathers into its coil and swings round to
	           face them, then goes on into a strike or the whip (followUp)
	  Brood    at BROOD.at of its health, once each a life: coiled, it
	           calls rattlesnakes up out of the sand round the arena (Server
	           Snakes summon) and fires a stream at whoever hangs back every so often
	           from the gun over its back until they are all down; they go
	           when it is knocked out or calms down
	  Sidearm  in the roam, the strike, the volley, the charge and the
	           recover the gun, up at the end of its tail, fires streams
	           of its own (SnakeBoss.SIDE) at whoever hangs back (gunTarget:
	           whoever has hurt it most lately and stands furthest off, not
	           its head's target while there is anyone else); the gatling's
	           stream and the brood's streams go round the group the same way
	           (user, 2026-12-03: "make it shoot the gun more")
	  Group    made for three: its health is set for the players fighting it
	           (SnakeBoss.GROUP), raised as more join, and its brood grows
	           with them ("i want it to be made ideally for a group of 3 to
	           complete with mild difficulty")
	  Firing   one way only, full auto (SnakeBoss.AUTO: user, 2026-12-03:
	           "no short burst style, and no power shot style"): every move
	           that fires streams AUTO.rate rounds a second
	  Enraged  under half health: more globs, longer streams, shorter rests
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

	It turns through Shared.Util.NpcTurn (an AlignOrientation on the root),
	never by writing the root's CFrame while it walks: under server authority
	that stops a Humanoid walking (measured on the coyotes, see NpcTurn), so
	it stalled every frame it turned (user, 2026-12-03: "its a bit glitchy with
	the gun tail, it keeps like...spazzing and flashing all over the place").
	The rushes (the charge, the strike's lunge, the dive) still put the root
	along their path every frame, and set the turn to match. Stretched out,
	it turns in place no further than TWIST from the line its body leaves
	the root along (inPlace): further round, the front of the body swung over
	the rest of it (Shared SnakeBossTrail straighten), its head through its
	own body. A target close by and further round than that has it coil and
	swing round to face them (Coil, below); further off, it slithers round
	to them (slither: no tighter than ROAM.turnRadius at the speed it goes).

	Status effects (Shared.Util.NpcStatus): stunned, it holds still, the
	move under way stops before its hits (a rush or the dive drops where it
	is; a brood whose snakes aren't up yet is called again) and so does the
	sidearm; slowed, it slithers slower and its moves and streams come less
	often.

	Hits on players go through DamageChain.hurtPlayer (armor; a ForceField blocks them),
	except the bullets (the gatling's, the storm's, the strafe's, the
	sidearm's, the brood's, Quickdraw's), which go through Projectiles like
	any NPC shot, and Cloudburst's, which hurt whoever is in a circle.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Ballistics = require(ReplicatedStorage.Shared.Combat.Ballistics)
local Movement = require(ReplicatedStorage.Shared.Movement)
local HomeGround = require(ReplicatedStorage.Shared.Util.HomeGround)
local Net = require(ReplicatedStorage.Shared.Net)
local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)
local NpcOwnership = require(ReplicatedStorage.Shared.Util.NpcOwnership)
local NpcStatus = require(ReplicatedStorage.Shared.Util.NpcStatus)
local NpcTurn = require(ReplicatedStorage.Shared.Util.NpcTurn)
local SnakeBoss = require(ReplicatedStorage.Shared.Monsters.SnakeBoss)
local Body = require(ReplicatedStorage.Shared.Monsters.SnakeBossBody)
local Trail = require(ReplicatedStorage.Shared.Monsters.SnakeBossTrail)

local Fight = {}

Fight.Needs = { "Entities", "PlayerHitboxes", "Projectiles", "Snakes", "DamageChain" }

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
local BR = SnakeBoss.BROOD
local CO = SnakeBoss.COIL
local FOLLOW = SnakeBoss.FOLLOW
local SD = SnakeBoss.SIDE
local CB = SnakeBoss.CLOUDBURST
local QD = SnakeBoss.QUICKDRAW
local GR = SnakeBoss.GROUP

local THINK = 1 / 8
local TURN_RATE = 3 -- radians a second while it slithers (no faster than its speed over ROAM.turnRadius)
local TURN_FAST = 6 -- lining up a move
local TAUNT_GAP = 0.3 -- seconds after the taunt before its first move
local TURN_GUN = 2.5 -- following the target while the gun fires
local TURN_DRAW = 3 -- Quickdraw, from one line to the next (no faster than its coil turns under it: SnakeBossBody.COIL_FOLLOW)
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
local SKIP = 14 -- studs of body (scale 1) behind the root its head may pass close to as it picks its way: the neck and the front of the body swing round with it
local STEER_REACH = 15 -- studs ahead each way it might slither is tried out (SnakeBossBody.clearHeading)
local TWIST = math.rad(70) -- stretched out, it turns in place at most this far from the line its body leaves the root along ...
local LINE_BACK = 8 -- ... taken from this many studs back along its trail
local HOME = "SnakeBoss" -- the arena's home in WorldMap.Homes
-- The moves a stun cuts short; its openings (recover, its own stunned) run on, so a stun never takes one away.
local STUN_ENDS = { taunt = true, gatling = true, volley = true, charge = true, whip = true, storm = true, strafe = true, noon = true, coil = true, brood = true, cloudburst = true, quickdraw = true, strike = true, dive = true }
-- Ground rays start this far above the arena floor (or the point, if higher):
-- never under the ground, even where the pad's edge rises.
local GROUND_CAST_ABOVE = 60
local GROUND_CAST_DEPTH = 300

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
	chargeDir: Vector3, -- the rush: the way it is going ...
	chargeTurned: number, -- ... how far round it has turned after its target ...
	chargeDodged: number?, -- ... when its target got behind its head (seconds into the rush) ...
	chargeStop: number?, -- ... when it began to brake ...
	chargeHit: boolean, -- ... and whether it ran into anyone
	rushing: boolean,
	rushFrom: Vector3?, -- where the root stood as the rush began
	frontBefore: Vector3,
	whip: Body.Whip?, -- where the tail lifts, the fan's start and which way round (WhipAt, WhipFrom, WhipSpin)
	whipT: number, -- the whip's time last frame (how far across the gun was then: SnakeBoss.whipAt)
	spray: number, -- the storm's seconds of fire ...
	sprayAt: Vector3, -- ... the sand under where its target stood (the fan's middle) ...
	sprayArc: number, -- ... the fan ...
	spraySpin: number, -- ... and which way the gun sweeps first (+1 the way bearings grow)
	strafeSpin: number, -- the Sidewinder: which side of its target it passes (+1 its left as it sets off) ...
	passEnd: Vector3?, -- ... where it heads once they are alongside ...
	passDone: number?, -- ... and when it got there (seconds in)
	noonAim: Vector3?, -- where High Noon's sight line ends
	noonSentAt: number,
	headTaken: number, -- damage its head has taken since High Noon began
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
	goal: Vector3?, -- where it slithers to between moves (nil: it stands)
	steer: Vector3?, -- the way it slithers there, clear of its own body (SnakeBossBody.clearHeading) ...
	steerAt: number, -- ... worked out again from here
	walkSpeed: number, -- the speed it was told (slither slows it through a sharp turn)
	farSince: number?, -- since when its target has been ROAM.hurryFrom or further off
	chain: number, -- moves it has run straight on into since it chose one (followUp)
	broods: number, -- times it has called its brood this life
	broodSpots: { Vector3 }, -- where they come up (Brood1..) ...
	brood: { Model }, -- ... the rattlesnakes it called (Server Snakes) ...
	broodOut: boolean, -- ... whether they are up out of the sand ...
	broodDownAt: number?, -- ... and when the last of them went down (seconds in)
	gunAim: Vector3?, -- where the sidearm aims (GunAim) ...
	gunAimSentAt: number,
	gunTarget: Player?, -- ... at whom (gunTarget)
	sideFrom: number?, -- since when the tail has been free for it (nil: it isn't)
	sideNext: number, -- its next stream may open from here ...
	sideAt: number?, -- ... the last one opened (SideAt) ...
	sideShots: number, -- ... and the rounds of it fired
	gatTarget: Player?, -- the gatling's stream: on whom ...
	gatHop: number, -- ... until it walks on to the next ...
	gatSeen: { [Player]: boolean }, -- ... and whom it has been on this time round
	lastCloud: number,
	rain: { Vector3 }, -- Cloudburst's circles (Rain1..) ...
	rainFollow: { Player }, -- ... whom each follows ...
	rainOff: { Vector3 }, -- ... and how far off them (the spare ones)
	rainSentAt: number,
	rainLocked: boolean, -- they stopped following
	rainTicks: number, -- hurts dealt as it pours
	rainDrops: number, -- falling bullets drawn
	lastDraw: number,
	draws: { Vector3 }, -- Quickdraw's lines' far ends (Draw1..) ...
	drawWho: { Player }, -- ... whom each follows ...
	drawShots: { number }, -- ... the rounds fired down each ...
	drawLocked: number, -- ... and how many had stopped when they were last sent
	drawSentAt: number,
	fighters: number, -- the players its health is set for (GROUP)
	status: NpcStatus.State, -- how it obeys a stun or slow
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
local entrance = Vector3.new(0, 0, 1) -- the home's approach: the way players come from
local boss: Npc? = nil
-- Globs in the air and puddles on the ground: they outlast the volley (and
-- the boss being knocked out).
local globs: { Glob } = {}
local puddles: { Puddle } = {}
-- High Noon's cover: they stand a while after the stream.
local rocks: { Rock } = {}
local history: { [Player]: { Sample } } = {}
local threat: { [Player]: number } = {} -- the damage each player has done it lately (GROUP.threatFade)
local baseHealth = 1 -- NpcTypes' health: for three players (GROUP)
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
	local from = Vector3.new(point.X, math.max(point.Y, centre.Y) + GROUND_CAST_ABOVE, point.Z)
	local result = Workspace:Raycast(from, Vector3.new(0, -GROUND_CAST_DEPTH, 0), params)
	return if result then result.Position.Y else centre.Y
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

-- A blow on a player, through their armor (DamageChain).
local function hurt(player: Player, amount: number)
	services.DamageChain.hurtPlayer(player, amount)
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

-- Every living player within `within` studs of the arena's middle.
local function fighters(within: number): { Player }
	local list = {}
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root and flat(root.Position - centre).Magnitude <= within then
			table.insert(list, player)
		end
	end
	return list
end

-- Whom the gun shoots on its own (the sidearm) and the brood's streams go
-- at: whoever has hurt it most lately and stands furthest from `from`,
-- within `range`; `except` (its head's target) only when there is nobody
-- else. The one it shot at last counts a little more, so it doesn't flip
-- between two.
local function gunTarget(npc: Npc, from: Vector3, range: number, except: Player?): Player?
	local best, bestScore, fallback = nil, -math.huge, nil
	for _, player in fighters(ARENA.leash) do
		local root = livingRoot(player) :: BasePart
		local distance = (root.Position - from).Magnitude
		if distance > range then
			continue
		end
		if player == except then
			fallback = player
			continue
		end
		local score = (threat[player] or 0) + distance
		if player == npc.gunTarget then
			score += 10
		end
		if score > bestScore then
			best, bestScore = player, score
		end
	end
	return best or fallback
end

-- Its health for `count` players fighting it (GROUP), the share it has left
-- kept; in a fight only ever raised (someone leaving doesn't heal it).
local function scaleHealth(npc: Npc, count: number)
	if count <= npc.fighters then
		return
	end
	npc.fighters = count
	services.Entities.setMaxHealth(npc.record, baseHealth * SnakeBoss.healthShare(count))
end

-- Back to full health, set for one player (it calmed down, or came back).
local function resetHealth(npc: Npc)
	npc.fighters = 1
	services.Entities.setMaxHealth(npc.record, baseHealth * SnakeBoss.healthShare(1))
	services.Entities.restore(npc.record)
	table.clear(threat)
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
	npc.nextMove = now + NpcStatus.cooldown(npc.model, between(if npc.enraged then ROAM.gapEnraged else ROAM.gap))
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
			part.CanQuery = true -- every bullet stops on it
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

-- Where the brood comes up: round the arena BROOD.ring studs from its
-- middle, spread round it, BROOD.apart or more from every player where it
-- can be (otherwise as far as it can).
local function broodSpots(count: number): { Vector3 }
	local spots = {}
	local turn = roll:NextNumber(0, TAU)
	for i = 1, math.min(count, SnakeBoss.MAX_BROOD) do
		local best, bestRoom = nil, -math.huge
		for try = 0, 7 do
			local bearing = turn + TAU * (i - 1) / count + try * 0.4
			local p = centre + SnakeBoss.dirOf(bearing) * roll:NextNumber(BR.ring[1], BR.ring[2])
			local room = math.huge
			for _, player in Players:GetPlayers() do
				local root = livingRoot(player)
				if root then
					room = math.min(room, flat(root.Position - p).Magnitude)
				end
			end
			if room >= BR.apart then
				best = p
				break
			end
			if room > bestRoom then
				best, bestRoom = p, room
			end
		end
		if best then
			table.insert(spots, Vector3.new(best.X, groundAt(best), best.Z))
		end
	end
	return spots
end

-- Sends its brood away (it was knocked out, or calmed down).
local function dismissBrood(npc: Npc)
	for _, snake in npc.brood do
		services.Snakes.dismiss(snake)
	end
	table.clear(npc.brood)
end

-- Cloudburst's circles: under whom each follows (and its offset from them)
-- until they stop (CLOUDBURST.lock); sent to devices (Rain1..) AIM_SEND
-- apart, or at once (`force`).
local function placeRain(npc: Npc, now: number, force: boolean)
	for i, player in npc.rainFollow do
		local root = livingRoot(player)
		if root then
			local at = root.Position + npc.rainOff[i]
			npc.rain[i] = Vector3.new(at.X, groundAt(at), at.Z)
		end
	end
	if force or now - npc.rainSentAt >= AIM_SEND then
		npc.rainSentAt = now
		for i = 1, SnakeBoss.MAX_RAIN do
			npc.model:SetAttribute("Rain" .. i, npc.rain[i])
		end
	end
end

-- Quickdraw's lines: each where whom it follows was QUICKDRAW.lag ago,
-- chest high, until it stops (SnakeBoss.drawLock); sent to devices
-- (Draw1..) AIM_SEND apart while any still follows, at once as each stops
-- (so devices hold it where the stream will go), or at once (`force`).
local function aimDraws(npc: Npc, now: number, t: number, force: boolean)
	local following = false
	for i, player in npc.drawWho do
		if t < SnakeBoss.drawLock(i) or npc.draws[i] == nil then
			local root = livingRoot(player)
			local was = if root then lagged(player, now - QD.lag) or root.Position else nil
			if was then
				npc.draws[i] = Vector3.new(was.X, groundAt(was) + QD.height, was.Z)
				following = true
			end
		end
	end
	local locked = 0
	while locked < #npc.drawWho and t >= SnakeBoss.drawLock(locked + 1) do
		locked += 1
	end
	if force or locked > npc.drawLocked or (following and now - npc.drawSentAt >= AIM_SEND) then
		npc.drawLocked = locked
		npc.drawSentAt = now
		for i = 1, SnakeBoss.MAX_DRAW do
			npc.model:SetAttribute("Draw" .. i, npc.draws[i])
		end
	end
end

local function startMove(npc: Npc, move: string, now: number, targetRoot: BasePart?)
	if move ~= "coil" then
		npc.lastMove = move -- (the coil isn't one of its moves: it only turns it round)
	end
	npc.goal = nil
	setState(npc, move, now)
	local aim = if targetRoot then targetRoot.Position else npc.root.Position + npc.root.CFrame.LookVector * 20
	if move == "gatling" then
		npc.burst = if npc.enraged then G.burstEnraged else G.burst
		npc.shots = 0
		npc.gatTarget = npc.target
		npc.gatHop = now + G.spin + G.hop
		table.clear(npc.gatSeen)
		if npc.target then
			npc.gatSeen[npc.target :: Player] = true
		end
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
		npc.chargeTurned = 0
		npc.chargeDodged = nil
		npc.chargeStop = nil
		npc.chargeHit = false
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
		npc.passEnd = nil
		npc.passDone = nil
		-- It passes the side of its target that keeps it nearer the arena's middle.
		local to = flat(aim - npc.root.Position)
		local side = if to.Magnitude > 1e-3 then Vector3.new(-to.Unit.Z, 0, to.Unit.X) else Vector3.new(1, 0, 0)
		npc.strafeSpin = if flat(aim + side * F.side - centre).Magnitude <= flat(aim - side * F.side - centre).Magnitude then 1 else -1
		npc.shots = 0
		npc.frontBefore = npc.root.Position + flat(npc.root.CFrame.LookVector).Unit * FRONT
		npc.aimAt = Vector3.new(aim.X, centre.Y + AIM_HEIGHT, aim.Z)
		npc.aimSentAt = -math.huge
		sendAim(npc, now)
	elseif move == "noon" then
		npc.lastNoon = now
		npc.headTaken = 0
		npc.shots = 0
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
	elseif move == "cloudburst" then
		npc.lastCloud = now
		npc.shots = 0
		npc.rainTicks = 0
		npc.rainDrops = 0
		npc.rainLocked = false
		npc.rainSentAt = -math.huge
		npc.rain, npc.rainFollow, npc.rainOff = {}, {}, {}
		local everyone = fighters(ARENA.leash)
		for _, player in everyone do
			if #npc.rainFollow < SnakeBoss.MAX_RAIN then
				table.insert(npc.rainFollow, player)
				table.insert(npc.rainOff, Vector3.zero)
			end
		end
		-- Alone (or two), spare circles round them.
		local i = 0
		while #npc.rainFollow < math.min(CB.least, SnakeBoss.MAX_RAIN) and #everyone > 0 do
			i += 1
			table.insert(npc.rainFollow, everyone[(i - 1) % #everyone + 1])
			table.insert(npc.rainOff, SnakeBoss.dirOf(roll:NextNumber(0, TAU)) * between(CB.spare))
		end
		npc.model:SetAttribute("RainRadius", if npc.enraged then CB.radiusEnraged else CB.radius)
		npc.model:SetAttribute("RainCount", #npc.rainFollow)
		placeRain(npc, now, true)
	elseif move == "quickdraw" then
		npc.lastDraw = now
		npc.drawShots = {}
		npc.drawLocked = 0
		npc.drawSentAt = -math.huge
		npc.draws, npc.drawWho = {}, {}
		-- A line on everyone in reach, furthest first (alone, QUICKDRAW.least on the one).
		local everyone, away = {}, {}
		for _, player in fighters(ARENA.leash) do
			local root = livingRoot(player) :: BasePart
			local distance = flat(root.Position - npc.root.Position).Magnitude
			if distance <= QD.maxRange then
				table.insert(everyone, player)
				away[player] = distance
			end
		end
		table.sort(everyone, function(a, b)
			return away[a] > away[b]
		end)
		if #everyone > 0 then
			for i = 1, math.clamp(#everyone, QD.least, QD.most) do
				table.insert(npc.drawWho, everyone[(i - 1) % #everyone + 1])
			end
		end
		npc.model:SetAttribute("DrawCount", #npc.drawWho)
		aimDraws(npc, now, 0, true)
	elseif move == "brood" then
		npc.broods += 1
		npc.shots = 0
		npc.broodOut = false
		npc.broodDownAt = nil
		npc.aimAt = Vector3.new(aim.X, centre.Y + AIM_HEIGHT, aim.Z)
		npc.aimSentAt = -math.huge
		sendAim(npc, now)
		local extra = (math.max(npc.fighters, #fighters(ARENA.leash)) - 1) * GR.brood -- (more players, more of them)
		local spots = broodSpots(BR.count[math.min(npc.broods, #BR.count)] + extra)
		npc.broodSpots = spots
		for i = 1, SnakeBoss.MAX_BROOD do
			npc.model:SetAttribute("Brood" .. i, spots[i])
		end
		npc.model:SetAttribute("BroodCount", #spots)
	end
end

-- Whether anyone is near its tail (and further from its head): the whip's cue.
local function nearTail(npc: Npc): boolean
	local position = npc.root.Position
	local tailAt = whipBase(npc)
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root then
			local fromTail = flat(root.Position - tailAt).Magnitude
			if fromTail <= W.near and fromTail < flat(root.Position - position).Magnitude then
				return true
			end
		end
	end
	return false
end

-- Which move, for a target `distance` off: up close the strike (facing them:
-- `front`) and the whip (anyone near its tail: `tail`); further off the
-- charge, the dive and the Sidewinder, more often the further off they are
-- (user, 2026-12-03: "all of them are countered by the player simply
-- standing far away"), and only those once a target has stayed far off
-- (`camping`); the dive, the storm, the Sidewinder and High Noon each at
-- most every so often; never the same one twice running (while there is
-- anything else). Cloudburst and Quickdraw find everyone wherever they
-- stand, so they are offered to a camping target too (user, 2026-12-03:
-- "make it shoot the gun more").
local function chooseMove(npc: Npc, distance: number, now: number, tail: boolean, front: boolean, camping: boolean): string?
	local options = {}
	local far = distance >= ROAM.hurryFrom
	local function offer(move: string, low: number, high: number, weight: number)
		local closer = move == "charge" or move == "dive" or move == "strafe" or move == "cloudburst" or move == "quickdraw"
		if distance >= low and distance <= high and (closer or not camping) then
			for _ = 1, weight do
				table.insert(options, move)
			end
		end
	end
	if tail then
		offer("whip", 0, math.huge, 4)
	end
	if front then
		offer("strike", K.minRange, K.maxRange, 3)
	end
	offer("charge", C.minRange, C.maxRange, if far then 4 else 2)
	if now - npc.lastDive >= NpcStatus.cooldown(npc.model, D.cooldown) then
		offer("dive", D.minRange, D.maxRange, if far then 3 else 1)
	end
	offer("gatling", G.minRange, G.maxRange, 2)
	offer("volley", V.minRange, V.maxRange, 1)
	if now - npc.lastStorm >= NpcStatus.cooldown(npc.model, ST.cooldown) then
		offer("storm", ST.minRange, ST.maxRange, 1)
	end
	if now - npc.lastStrafe >= NpcStatus.cooldown(npc.model, F.cooldown) then
		offer("strafe", F.minRange, F.maxRange, if far then 2 else 1)
	end
	if now - npc.lastNoon >= NpcStatus.cooldown(npc.model, NN.cooldown) then
		offer("noon", NN.minRange, NN.maxRange, 1)
	end
	if now - npc.lastCloud >= NpcStatus.cooldown(npc.model, CB.cooldown) then
		offer("cloudburst", CB.minRange, CB.maxRange, 2)
	end
	if now - npc.lastDraw >= NpcStatus.cooldown(npc.model, QD.cooldown) then
		offer("quickdraw", QD.minRange, QD.maxRange, 2)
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

-- What it goes straight on into as `from` ends, if anything (no slither
-- between, no standing ready): a second strike (enraged, a third) at a
-- target still in front and in reach; after the charge, the dive, the
-- Sidewinder or the coil, the whip at anyone by its tail, or a strike at a
-- target in front and in reach.
local function followUp(npc: Npc, from: string, targetRoot: BasePart?): string?
	if targetRoot == nil then
		return nil
	end
	local off = flat(targetRoot.Position - npc.root.Position)
	local facing = flat(npc.root.CFrame.LookVector)
	local inFront = off.Magnitude > 1e-3 and facing.Magnitude > 1e-3 and facing.Unit:Dot(off.Unit) > 0.3
	local inReach = off.Magnitude <= K.maxRange
	local odds = roll:NextNumber()
	if from == "strike" then
		local most = if npc.enraged then 2 else 1
		if npc.chain < most and inFront and inReach and odds < (if npc.enraged then FOLLOW.strikeEnraged else FOLLOW.strike) then
			return "strike"
		end
	elseif from == "charge" or from == "dive" or from == "strafe" or from == "coil" then
		if nearTail(npc) and odds < FOLLOW.whip then
			return "whip"
		end
		if inFront and inReach and odds < FOLLOW.after then
			return "strike"
		end
	end
	return nil
end

-- A move ends: straight on into a follow-up, or a slither between.
local function finish(npc: Npc, now: number, targetRoot: BasePart?)
	local nextMove = followUp(npc, npc.state, targetRoot)
	if nextMove then
		npc.chain += 1
		startMove(npc, nextMove, now, targetRoot)
		return
	end
	endMove(npc, now)
end

-- The line its body leaves the root along, forward (flat, unit): from
-- LINE_BACK studs back along its trail to the root.
local function bodyLine(npc: Npc): Vector3?
	local line = flat(npc.root.Position - Trail.along(npc.trail, LINE_BACK))
	return if line.Magnitude > 1e-3 then line.Unit else nil
end

-- How far round (radians, + to its left) `want` (flat) is from its body's line.
local function offLine(npc: Npc, want: Vector3): number
	local line = bodyLine(npc)
	if line == nil or want.Magnitude < 1e-3 then
		return 0
	end
	local unit = want.Unit
	return math.atan2(line:Cross(unit).Y, line:Dot(unit))
end

-- `want`, turned back to within TWIST of its body's line while it lies
-- stretched out (coiled, it turns any way).
local function inPlace(npc: Npc, want: Vector3): Vector3
	want = flat(want)
	local line = bodyLine(npc)
	if line == nil or want.Magnitude < 1e-3 or SnakeBoss.coiled(npc.state) then
		return want
	end
	local angle = offLine(npc, want)
	if math.abs(angle) <= TWIST then
		return want
	end
	return CFrame.Angles(0, math.sign(angle) * TWIST, 0):VectorToWorldSpace(line)
end

-- The way to slither toward `goal`, clear of its own body
-- (SnakeBossBody.clearHeading, on the body as the server lays it); nil
-- once there.
local function steerFor(npc: Npc, goal: Vector3): Vector3?
	local here = npc.root.Position
	local want = flat(goal - here)
	if want.Magnitude < 1.5 then
		return nil
	end
	local ahead = CFrame.Angles(0, npc.yaw, 0).LookVector
	local facing = flat(npc.root.CFrame.LookVector)
	facing = if facing.Magnitude > 1e-3 then facing.Unit else ahead
	local path = Body.ground(npc.trail, SnakeBoss.base(npc.root.CFrame).Position, ahead, npc.held)
	local head = here + facing * FRONT
	return Body.clearHeading(path, Vector3.new(head.X, centre.Y, head.Z), want.Unit, ROAM.clear, STEER_REACH, SKIP, centre, ARENA.radius - 4)
end

-- Thinking ---------------------------------------------------------------------

local function think(npc: Npc, now: number)
	-- What each player has done it fades (GROUP.threatFade).
	local keep = 0.5 ^ (THINK / GR.threatFade)
	for player, amount in threat do
		threat[player] = if amount * keep > 1 then amount * keep else nil
	end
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
			scaleHealth(npc, #fighters(ARENA.leash))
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
		-- Nobody to fight: after a while it heals, sends its brood away and
		-- goes back to the middle.
		npc.goal = nil
		if now - npc.calmSince < ARENA.calm then
			return
		end
		if npc.record.health < npc.record.maxHealth or npc.fighters ~= 1 then
			resetHealth(npc)
		end
		dismissBrood(npc)
		npc.broods = 0
		if npc.enraged then
			npc.enraged = false
			npc.model:SetAttribute("Enraged", false)
		end
		npc.model:SetAttribute("Alert", false)
		if flat(centre - position).Magnitude < 3 then
			setState(npc, "idle", now)
			return
		end
		npc.goal = centre
		npc.walkSpeed = ROAM.wander
		npc.steer = steerFor(npc, centre)
		return
	end

	npc.calmSince = now
	npc.model:SetAttribute("Alert", true)
	scaleHealth(npc, #fighters(ARENA.leash))
	-- Its brood, at its share of health (once each a life).
	local callAt = BR.at[npc.broods + 1]
	if callAt and npc.record.health <= npc.record.maxHealth * callAt then
		npc.chain = 0
		startMove(npc, "brood", now, targetRoot)
		return
	end
	local toTarget = flat(targetRoot.Position - position)
	local distance = toTarget.Magnitude
	if distance >= ROAM.hurryFrom then
		npc.farSince = npc.farSince or now
	else
		npc.farSince = nil
	end
	if now >= npc.nextMove then
		local facing = flat(npc.root.CFrame.LookVector)
		local front = distance < 1e-3 or (facing.Magnitude > 1e-3 and facing.Unit:Dot(toTarget.Unit) > 0.17)
		local camping = npc.farSince ~= nil and now - (npc.farSince :: number) >= ROAM.camp
		local move = chooseMove(npc, distance, now, nearTail(npc), front, camping)
		if move then
			npc.chain = 0
			npc.farSince = nil
			startMove(npc, move, now, targetRoot)
			return
		end
	end
	-- Close in, ROAM.close studs off the target, weaving side to side, faster
	-- the further off they are; there, and the last moment before a move, it
	-- stands ready (frame turns it to them).
	local ready = now >= npc.nextMove - (if npc.enraged then ROAM.readyEnraged else ROAM.ready)
	local close = if npc.enraged then ROAM.closeEnraged else ROAM.close
	-- (Stopped, it waits until they are ROAM.slack further off before it sets
	-- off again: stopping and starting at one distance wound it round in
	-- small circles after someone circling it.)
	if ready or distance <= close or (npc.goal == nil and distance <= close + ROAM.slack) then
		npc.goal = nil
		if distance <= close + ROAM.slack and math.abs(offLine(npc, toTarget)) > TWIST then
			-- Close by and further round than it can turn where it lies: it
			-- coils and swings round to face them.
			npc.chain = 0
			startMove(npc, "coil", now, targetRoot)
		end
		return
	end
	local to = toTarget.Unit
	local side = Vector3.new(-to.Z, 0, to.X)
	local goal = targetRoot.Position - to * close + side * (ROAM.weave * math.sin(ROAM.weaveRate * now))
	npc.goal = inArena(Vector3.new(goal.X, position.Y, goal.Z), ARENA.radius - 6)
	npc.walkSpeed = if distance >= ROAM.hurryFrom then ROAM.hurry elseif npc.enraged then ROAM.speedEnraged else ROAM.speed
	npc.steer = steerFor(npc, npc.goal :: Vector3)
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

-- Where the gun aims: in the moves that leave its tail free (the
-- sidearm), at whoever hangs back (GunAim); otherwise where the move aims
-- (AimAt).
local function gunAimOf(npc: Npc): Vector3?
	if SnakeBoss.sidearm(npc.state, npc.model:GetAttribute("Alert") == true) then
		return npc.gunAim or npc.aimAt
	end
	return npc.aimAt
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
		local baseAt, onward = Body.holdGun(held, path, ahead, here, npc.root.CFrame, npc.yaw, whip, t, gunAimOf(npc), dt, SnakeBoss.holdCatchFrom(npc.state))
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
	local boxes = Body.boxes(npc.root.CFrame, npc.trail, npc.held, npc.yaw, npc.pose, whip, now - npc.stateAt, gunAimOf(npc))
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

-- Turns it toward `want` at `rate` radians a second, through NpcTurn (an
-- AlignOrientation): writing the root's CFrame under server authority stops
-- its Humanoid walking (Shared.Util.NpcTurn). It turns in place: stretched
-- out, no further than TWIST from its body's line (inPlace).
local function turnToward(npc: Npc, want: Vector3, rate: number, dt: number)
	NpcTurn.toward(npc.root, inPlace(npc, want), rate, dt)
end

-- Head first along `steer` (flat, unit) at up to `speed`: it goes the way
-- it faces, a little slower through a sharp turn, and turns at the rate
-- that keeps it on a circle no tighter than ROAM.turnRadius at the speed it
-- goes, so the body follows its head round (a Humanoid sent straight at a
-- point behind it slides there sideways; slowed right down but turning at
-- full rate, it spun in a circle tighter than the body bends, and the
-- front of the body crossed the rest).
local function slither(npc: Npc, steer: Vector3, speed: number, dt: number)
	local here = npc.root.Position
	local facing = flat(npc.root.CFrame.LookVector)
	facing = if facing.Magnitude > 1e-3 then facing.Unit else steer
	local go = speed * math.clamp(0.7 + 0.3 * facing:Dot(steer), 0.6, 1)
	NpcTurn.toward(npc.root, steer, math.clamp(go / ROAM.turnRadius, 0.5, TURN_FAST), dt) -- (moving: the body follows its head round)
	if math.abs(npc.humanoid.WalkSpeed - go) > 0.05 then
		npc.humanoid.WalkSpeed = go
	end
	npc.humanoid:MoveTo(here + facing * 12)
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

-- A bullet every device draws and nothing more (Cloudburst's, into the sky
-- and coming down); `flash` false: no muzzle flash where it starts.
local function tracer(npc: Npc, origin: Vector3, velocity: Vector3, gun, flash: boolean)
	Net.toAll("Results", {
		kind = "shot",
		origin = origin,
		velocity = velocity,
		drop = gun.bulletDrop,
		life = Ballistics.life(gun),
		model = npc.model,
		flash = if flash then nil else false,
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

-- The sidearm (SnakeBoss.SIDE): while the state leaves its tail free
-- (SnakeBoss.sidearm) and the gun is up at the end of it, a stream at
-- whoever hangs back (gunTarget, picked afresh for each), SIDE.rest apart,
-- from where the tail holds the gun (npc.gunAt, as devices draw it); the
-- gun follows them all the while (GunAim).
local function sidearm(npc: Npc, now: number)
	local alert = npc.model:GetAttribute("Alert") == true
	if not SnakeBoss.sidearm(npc.state, alert) or npc.gunAt == nil or npc.held.tail ~= "rake" or npc.held.tailLift < 0.9 then
		npc.sideFrom = nil
		npc.sideAt = nil
		return
	end
	local from = npc.gunAt :: Vector3
	if npc.sideFrom == nil then
		npc.sideFrom = now
		npc.gunTarget = gunTarget(npc, from, SD.range, npc.target)
	end
	if now >= npc.sideNext and now - (npc.sideFrom :: number) >= SD.raise then
		npc.gunTarget = gunTarget(npc, from, SD.range, npc.target)
		if npc.gunTarget then
			npc.sideAt = now
			npc.sideShots = 0
			npc.sideNext = now + NpcStatus.cooldown(npc.model, SnakeBoss.sideStream(npc.enraged) + (if npc.enraged then SD.restEnraged else SD.rest))
			npc.model:SetAttribute("SideAt", now)
		else
			npc.sideNext = now + 0.25
		end
	end
	local who = npc.gunTarget
	local root = if who then livingRoot(who) else nil
	if who and root then
		local was = lagged(who, now - SD.lag) or root.Position
		npc.gunAim = Vector3.new(was.X, centre.Y + AIM_HEIGHT, was.Z)
		if now - npc.gunAimSentAt >= AIM_SEND then
			npc.gunAimSentAt = now
			npc.model:SetAttribute("GunAim", npc.gunAim)
		end
	end
	local sideAt = npc.sideAt
	if sideAt and npc.gunAim then
		local due = SnakeBoss.streamDue(now - sideAt, SnakeBoss.sideStream(npc.enraged))
		while npc.sideShots < due do
			npc.sideShots += 1
			fireAt(npc, npc.gunAim :: Vector3, SD.gun, SD.spread, from)
		end
	end
end

-- The next player the gatling's stream walks on to: whoever has hurt it
-- most lately and stands furthest off, of those in reach it hasn't been on
-- this time round (all of them been on: round again from the one it is
-- on). Nil: nobody else.
local function nextInStream(npc: Npc): Player?
	for pass = 1, 2 do
		local best, bestScore = nil, -math.huge
		for _, player in fighters(ARENA.leash) do
			local root = livingRoot(player) :: BasePart
			local distance = flat(root.Position - npc.root.Position).Magnitude
			if distance <= G.maxRange and not npc.gatSeen[player] then
				local score = (threat[player] or 0) + distance
				if score > bestScore then
					best, bestScore = player, score
				end
			end
		end
		if best then
			return best
		end
		table.clear(npc.gatSeen)
		if npc.gatTarget then
			npc.gatSeen[npc.gatTarget :: Player] = true
		end
	end
	return nil
end

-- The stream walks from player to player, GATLING.hop seconds on each,
-- its aim crossing the sand between them no faster than GATLING.sweep and
-- firing all the way (user, 2026-12-03: a fight for a group of 3); the
-- coil turns after the aim. Alone, it stays on them.
local function gatling(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	if now >= npc.gatHop then
		npc.gatHop = now + G.hop
		local nextOne = nextInStream(npc)
		if nextOne then
			npc.gatTarget = nextOne
			npc.gatSeen[nextOne] = true
		end
	end
	local who = npc.gatTarget
	local root = if who then livingRoot(who) else nil
	if root == nil then
		who, root = npc.target, targetRoot
		npc.gatTarget = who
	end
	if who and root then
		local was = lagged(who, now - G.lag) or root.Position
		local want = Vector3.new(was.X, centre.Y + AIM_HEIGHT, was.Z)
		local aim = npc.aimAt or want
		local step = want - aim
		local most = G.sweep * dt
		npc.aimAt = if step.Magnitude > most then aim + step.Unit * most else want
		turnToward(npc, (npc.aimAt :: Vector3) - npc.root.Position, TURN_GUN, dt)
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

-- The charge: head low, rattling, it turns to its target; then the rush,
-- the root put on along the way it goes every frame (left to its Humanoid
-- it went nowhere: user, 2026-12-02, "the lunge forwards doesn't move the
-- snake"), turning after its target at CHARGE.steer while they are ahead
-- of it (CHARGE.steerMost in all); once they are behind its head (dodged)
-- it runs on CHARGE.pass seconds and brakes, as it does short of the
-- arena's edge or after CHARGE.rush seconds. Whoever its front passes is
-- run into: hurt once and shoved aside. Missed, it stands winded
-- (`recover`); on a hit it goes on into a follow-up (finish).
local function charge(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	if t < C.windup then
		if targetRoot then
			turnToward(npc, targetRoot.Position - npc.root.Position, TURN_FAST, dt)
		end
		return
	end
	local rushT = t - C.windup
	if not npc.rushing then
		npc.rushing = true
		local ahead = flat(npc.root.CFrame.LookVector)
		npc.chargeDir = if ahead.Magnitude > 1e-3 then ahead.Unit else CFrame.Angles(0, npc.yaw, 0).LookVector
		npc.frontBefore = npc.root.Position + npc.chargeDir * FRONT
		NpcOwnership.claim(npc.root) -- the server must own it to move it
	end
	local here = npc.root.Position
	local dir = npc.chargeDir
	if targetRoot and npc.chargeDodged == nil and npc.chargeStop == nil then
		local off = flat(targetRoot.Position - here)
		if off.Magnitude > 1e-3 then
			local unit = off.Unit
			if dir:Dot(unit) < C.behind then
				npc.chargeDodged = rushT
			else
				local angle = math.atan2(dir:Cross(unit).Y, dir:Dot(unit))
				local most = (if npc.enraged then C.steerEnraged else C.steer) * dt
				local turn = math.clamp(npc.chargeTurned + math.clamp(angle, -most, most), -C.steerMost, C.steerMost) - npc.chargeTurned
				npc.chargeTurned += turn
				dir = CFrame.Angles(0, turn, 0):VectorToWorldSpace(dir)
				npc.chargeDir = dir
			end
		end
	end
	local top = if npc.enraged then C.speedEnraged else C.speed
	if npc.chargeStop == nil then
		local dodged = npc.chargeDodged
		if rushT >= C.rush or (dodged and rushT - dodged >= C.pass) or edgeDistance(here, dir, ARENA.radius - 3) < top * C.brake * 0.5 + 1 then
			npc.chargeStop = rushT
		end
	end
	local speed = top * math.clamp(rushT / C.accel, 0.25, 1)
	local stop = npc.chargeStop
	if stop then
		speed *= 1 - math.clamp((rushT - stop) / C.brake, 0, 1)
	end
	local position = inArena(here + dir * (speed * dt), ARENA.radius - 3)
	npc.root.CFrame = CFrame.lookAt(position, position + dir)
	NpcTurn.snap(npc.root)
	npc.humanoid.WalkSpeed = math.max(speed, 1)
	npc.humanoid:MoveTo(position + dir * 10)
	local fall = npc.root.AssemblyLinearVelocity.Y
	npc.root.AssemblyLinearVelocity = Vector3.new(dir.X * speed, fall, dir.Z * speed)
	-- Whoever the front of it passes is run into: hurt once and shoved aside.
	local front = position + dir * FRONT
	if speed > 4 then
		for _, player in Players:GetPlayers() do
			if npc.hit[player] then
				continue
			end
			local root = livingRoot(player)
			if root and math.abs(root.Position.Y - centre.Y - 3) < 6 and nearSegment(root.Position, npc.frontBefore, front, C.width / 2 + 1) then
				npc.hit[player] = true
				npc.chargeHit = true
				hurt(player, C.damage)
				local side = flat(root.Position - front)
				side -= dir * side:Dot(dir)
				side = if side.Magnitude > 1e-3 then side.Unit else Vector3.new(-dir.Z, 0, dir.X)
				knock(player, (side + dir * 0.6) * C.shove)
				if player == npc.target and npc.chargeDodged == nil then
					npc.chargeDodged = rushT -- through them: it runs on and brakes
				end
			end
		end
	end
	npc.frontBefore = front
	if stop and rushT - stop >= C.brake then
		npc.root.AssemblyLinearVelocity = Vector3.new(0, npc.root.AssemblyLinearVelocity.Y, 0)
		npc.humanoid:MoveTo(position)
		if npc.chargeHit then
			finish(npc, now, targetRoot)
		elseif npc.enraged and npc.chain < 1 and targetRoot and roll:NextNumber() < FOLLOW.recharge then
			-- Enraged, a miss turns straight round into a second charge (once).
			npc.chain += 1
			startMove(npc, "charge", now, targetRoot)
		else
			setState(npc, "recover", now)
		end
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

-- Sidewinder: after the wind-up it slithers past its target at speed (head
-- first, as the roam slithers), heading for a point STRAFE.side studs to
-- one side of them; once they are alongside or behind its head, on
-- STRAFE.beyond studs past them, and it ends there (or after STRAFE.run
-- seconds). The gun up at the end of its tail streams at where they
-- were a moment ago, from where the tail holds it (npc.gunAt, as devices
-- draw it); whoever its front runs into is hurt and shoved aside.
local function strafe(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	local position = npc.root.Position
	if targetRoot and npc.target then
		local was = lagged(npc.target :: Player, now - F.lag) or targetRoot.Position
		npc.aimAt = Vector3.new(was.X, centre.Y + AIM_HEIGHT, was.Z)
	end
	sendAim(npc, now)
	local facing = flat(npc.root.CFrame.LookVector)
	facing = if facing.Magnitude > 1e-3 then facing.Unit else CFrame.Angles(0, npc.yaw, 0).LookVector
	local running = t >= F.windup and npc.passDone == nil
	if t < F.windup then
		npc.humanoid:MoveTo(position)
		if targetRoot then
			turnToward(npc, targetRoot.Position - position, TURN_FAST, dt)
		end
	elseif running then
		local goal = npc.passEnd
		if goal == nil then
			local to = if targetRoot then flat(targetRoot.Position - position) else Vector3.zero
			if to.Magnitude < 1e-3 or facing:Dot(to.Unit) < 0.25 then
				goal = inArena(position + facing * F.beyond, ARENA.radius - 8)
				npc.passEnd = goal
			else
				local side = Vector3.new(-to.Unit.Z, 0, to.Unit.X) * npc.strafeSpin
				local by = (targetRoot :: BasePart).Position + side * F.side
				goal = inArena(Vector3.new(by.X, position.Y, by.Z), ARENA.radius - 6)
			end
		end
		local there = goal :: Vector3
		if (npc.passEnd and flat(there - position).Magnitude < 4) or t >= F.windup + F.run then
			npc.passDone = t
			npc.humanoid:MoveTo(position)
		else
			if now >= npc.steerAt then
				npc.steerAt = now + THINK
				npc.steer = steerFor(npc, there)
			end
			local way = flat(there - position)
			slither(npc, npc.steer or (if way.Magnitude > 1e-3 then way.Unit else facing), F.speed, dt)
		end
	end
	local front = position + facing * FRONT
	if running then
		for _, player in Players:GetPlayers() do
			if npc.hit[player] then
				continue
			end
			local root = livingRoot(player)
			if root and math.abs(root.Position.Y - centre.Y - 3) < 6 and nearSegment(root.Position, npc.frontBefore, front, C.width / 2) then
				npc.hit[player] = true
				hurt(player, F.ram)
				local side = flat(root.Position - front)
				side -= facing * side:Dot(facing)
				side = if side.Magnitude > 1e-3 then side.Unit else Vector3.new(-facing.Z, 0, facing.X)
				knock(player, side * C.shove)
			end
		end
		if npc.aimAt and npc.gunAt then
			local due = SnakeBoss.strafeDue(t, npc.enraged)
			while npc.shots < due do
				npc.shots += 1
				fireAt(npc, npc.aimAt :: Vector3, F.gun, F.spread, npc.gunAt)
			end
		end
	end
	npc.frontBefore = front
	local done = npc.passDone
	if done and t >= done + 0.3 then
		npc.humanoid.WalkSpeed = ROAM.speed
		finish(npc, now, targetRoot)
	end
end

-- The coil: gathered into its coil (coiled, it turns any way: the coil
-- turns under it), slowly until it is mostly wound, it swings round to face
-- its target, then goes on into a strike or the whip, or back to its
-- slither (finish).
local function coil(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	npc.humanoid:MoveTo(npc.root.Position)
	local faced = false
	if targetRoot then
		local to = flat(targetRoot.Position - npc.root.Position)
		turnToward(npc, to, if npc.held.coil >= CO.turnFrom then CO.turn else CO.turnSlow, dt)
		local facing = flat(npc.root.CFrame.LookVector)
		faced = to.Magnitude < 1e-3 or (facing.Magnitude > 1e-3 and facing.Unit:Dot(to.Unit) >= math.cos(CO.faced))
	end
	local behind = math.abs((npc.held.coilYaw - npc.yaw + math.pi) % TAU - math.pi)
	if (t >= CO.least and faced and behind <= CO.caught) or t >= CO.most then
		-- (The coil isn't one of its moves: back to its slither, it keeps the
		-- time its next move was due.)
		local due = npc.nextMove
		finish(npc, now, targetRoot)
		if npc.state == "roam" then
			npc.nextMove = due
		end
	end
end

-- The brood: coiled, it rears up and rattles; at BROOD.emerge the
-- rattlesnakes come up out of the sand where devices were told (Brood1..)
-- and fight (Server Snakes summon); the gun over its back fires a stream at
-- where whoever hangs back was a moment ago every few seconds
-- (SnakeBoss.broodDue, as devices show it), until they are all down (or
-- BROOD.most seconds; any still up fight on).
local function brood(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	-- Each stream at whoever hangs back (gunTarget, picked between streams).
	if npc.shots % SnakeBoss.streamRounds(BR.stream) == 0 then
		npc.gunTarget = gunTarget(npc, npc.root.Position, BR.gun.range, nil) or npc.target
	end
	local who = npc.gunTarget or npc.target
	local root = if who then livingRoot(who) else nil
	if who and root then
		turnToward(npc, root.Position - npc.root.Position, TURN_GUN, dt)
		local was = lagged(who, now - BR.lag) or root.Position
		npc.aimAt = Vector3.new(was.X, centre.Y + AIM_HEIGHT, was.Z)
	end
	sendAim(npc, now)
	if not npc.broodOut and t >= BR.emerge then
		npc.broodOut = true
		for _, spot in npc.broodSpots do
			local snake = services.Snakes.summon(spot, centre, ARENA.radius)
			if snake then
				table.insert(npc.brood, snake)
			end
		end
	end
	if npc.aimAt and t >= BR.fire then
		local due = SnakeBoss.broodDue(t, npc.enraged)
		while npc.shots < due do
			npc.shots += 1
			fireAt(npc, npc.aimAt :: Vector3, BR.gun, BR.spread)
		end
	end
	if npc.broodOut then
		for i = #npc.brood, 1, -1 do
			if not services.Snakes.alive(npc.brood[i]) then
				table.remove(npc.brood, i)
			end
		end
		if #npc.brood == 0 and npc.broodDownAt == nil then
			npc.broodDownAt = t
		end
	end
	local down = npc.broodDownAt
	if (down and t >= down + BR.after and t >= BR.call + 0.5) or t >= BR.most then
		endMove(npc, now)
	end
end

-- Cloudburst: coiled and reared up, the gun held straight up (the tail's
-- brandish) fires a stream into the sky; the circles follow everyone until
-- CLOUDBURST.lock, then stay; from CLOUDBURST.rain it pours: bullets drawn
-- falling into each circle, and a hurt every CLOUDBURST.tick to anyone in
-- one (once a tick, however many circles they stand in).
local function cloudburst(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	if targetRoot then
		turnToward(npc, targetRoot.Position - npc.root.Position, TURN_GUN, dt)
	end
	local gunAt = npc.gunAt
	if t >= CB.fire and gunAt then
		local due = math.min(math.floor((t - CB.fire) * CB.rate) + 1, math.floor(CB.up * CB.rate))
		while npc.shots < due do
			npc.shots += 1
			local up = (npc.gunDir + Vector3.new(roll:NextNumber(-0.08, 0.08), 0, roll:NextNumber(-0.08, 0.08))).Unit
			tracer(npc, gunAt + npc.gunDir * SnakeBoss.MUZZLE_OUT, up * CB.gun.bulletSpeed, CB.gun, true)
		end
	end
	if t < CB.lock then
		placeRain(npc, now, false)
	elseif not npc.rainLocked then
		npc.rainLocked = true
		placeRain(npc, now, true)
	end
	local radius = if npc.enraged then CB.radiusEnraged else CB.radius
	local count = #npc.rainFollow
	local from = CB.rain - CB.height / CB.gun.bulletSpeed
	if t >= from and count > 0 then
		local due = math.min(math.floor((t - from) / CB.pour * CB.drops) + 1, CB.drops) * count
		while npc.rainDrops < due do
			npc.rainDrops += 1
			local at = npc.rain[(npc.rainDrops - 1) % count + 1]
			if at then
				local land = at + SnakeBoss.dirOf(roll:NextNumber(0, TAU)) * (radius * 0.9 * math.sqrt(roll:NextNumber()))
				local top = land + Vector3.new(roll:NextNumber(-4, 4), CB.height, roll:NextNumber(-4, 4))
				tracer(npc, top, (land - top).Unit * CB.gun.bulletSpeed, CB.gun, false)
			end
		end
	end
	if t >= CB.rain then
		local due = math.min(math.floor((t - CB.rain) / CB.tick) + 1, math.ceil(CB.pour / CB.tick - 1e-6))
		while npc.rainTicks < due do
			npc.rainTicks += 1
			local caught: { [Player]: boolean } = {}
			for _, at in npc.rain do
				for _, player in playersNear(at, radius) do
					caught[player] = true
				end
			end
			for player in caught do
				hurt(player, CB.damage)
			end
		end
	end
	if t >= SnakeBoss.cloudburstDone() then
		endMove(npc, now)
	end
end

-- Quickdraw: coiled, the gun over its back aimed at the line it is raking
-- or rakes next (AimAt), the coil turning after it; from
-- SnakeBoss.drawFire the stream goes down each line for QUICKDRAW.stream,
-- from the muzzle (SnakeBoss.muzzle, as devices draw the line).
local function quickdraw(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	aimDraws(npc, now, t, false)
	local count = #npc.drawWho
	local current = count
	for i = 1, count do
		if t < SnakeBoss.drawFire(i) + QD.stream then
			current = i
			break
		end
	end
	local line = npc.draws[current]
	if line then
		npc.aimAt = line
		sendAim(npc, now)
		turnToward(npc, line - npc.root.Position, TURN_DRAW, dt)
	end
	for i = 1, count do
		local aim = npc.draws[i]
		local due = SnakeBoss.streamDue(t - SnakeBoss.drawFire(i), QD.stream)
		while aim and (npc.drawShots[i] or 0) < due do
			npc.drawShots[i] = (npc.drawShots[i] or 0) + 1
			fireAt(npc, aim, QD.gun, QD.spread)
		end
	end
	if t >= SnakeBoss.quickdrawDone(count) then
		endMove(npc, now)
	end
end

-- Where High Noon's sight line starts: its eye, on the head as it is held now.
local function eyeOf(npc: Npc): Vector3
	local base = CFrame.new(SnakeBoss.base(npc.root.CFrame).Position) * CFrame.Angles(0, npc.yaw, 0)
	return base:PointToWorldSpace(npc.headAt * SnakeBoss.SCALE) + base:VectorToWorldSpace(npc.headDir.Unit) * (1.5 * SnakeBoss.SCALE)
end

-- High Noon: the line follows its target (NOON.track) until it locks, then
-- the gun, drawn over its back, rakes it with a stream for NOON.stream
-- (real bullets, from SnakeBoss.muzzle as devices draw the line: the
-- rocks stop them).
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
	local due = SnakeBoss.streamDue(t - NN.fire, NN.stream)
	while npc.shots < due do
		npc.shots += 1
		fireAt(npc, aim, NN.gun, NN.spread)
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
			NpcOwnership.claim(npc.root)
		end
	end
	local dir = npc.strikeDir
	if npc.strikeLunge > 0.05 then
		local u = math.clamp((t - K.draw) / K.dart, 0, 1)
		local position = (npc.rushFrom :: Vector3) + dir * (npc.strikeLunge * SnakeBoss.strikeLunge(t))
		npc.root.CFrame = CFrame.lookAt(position, position + dir)
		NpcTurn.snap(npc.root)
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
		finish(npc, now, targetRoot)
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
		NpcOwnership.claim(npc.root)
	end
	local from, to, dir = npc.diveFrom :: Vector3, npc.diveTo :: Vector3, npc.diveDir
	local u = SnakeBoss.diveFlight(t)
	local peak = D.lift * flat(to - from).Magnitude
	local position = from:Lerp(to, u) + Vector3.new(0, 4 * peak * u * (1 - u), 0)
	npc.root.CFrame = CFrame.lookAt(position, position + dir)
	NpcTurn.snap(npc.root)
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
		finish(npc, now, targetRoot)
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
		-- Head first the way it slithers, clear of its own body (think picks
		-- the way: steer), its head turned to watch its target (AimAt:
		-- SnakeBoss.watchTurn); stopped (close enough, or ready before a
		-- move), it turns to face them.
		if targetRoot then
			npc.aimAt = targetRoot.Position
			sendAim(npc, now)
		end
		local steer = npc.steer
		if npc.goal and steer then
			-- Slowed, scaled here, not on the Humanoid: slither turns slower with it (its turning circle kept) and the Sidewinder keeps its speed.
			slither(npc, steer, npc.walkSpeed * NpcStatus.speedScale(npc.model), dt)
		else
			npc.humanoid:MoveTo(npc.root.Position)
			if targetRoot then
				turnToward(npc, targetRoot.Position - npc.root.Position, TURN_RATE, dt)
			end
		end
	elseif state == "taunt" then
		if targetRoot then
			turnToward(npc, targetRoot.Position - npc.root.Position, TURN_FAST, dt)
		end
		if t >= SnakeBoss.TAUNT.duration then
			npc.nextMove = now + NpcStatus.cooldown(npc.model, TAUNT_GAP)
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
	elseif state == "recover" then
		if t >= C.recover then
			endMove(npc, now)
		end
	elseif state == "coil" then
		coil(npc, now, t, dt, targetRoot)
	elseif state == "brood" then
		brood(npc, now, t, dt, targetRoot)
	elseif state == "cloudburst" then
		cloudburst(npc, now, t, dt, targetRoot)
	elseif state == "quickdraw" then
		quickdraw(npc, now, t, dt, targetRoot)
	elseif state == "strike" then
		strike(npc, now, t, dt, targetRoot)
	elseif state == "dive" then
		dive(npc, now, t, dt, targetRoot)
	end
end

-- A stun lands (NpcStatus): the move under way ends as moves end
-- (endMove), before its hits. Not into its own "stunned": frame, skipped
-- while stunned, times that, so it would outlast the stun.
local function interrupt(npc: Npc, now: number)
	if STUN_ENDS[npc.state] then
		if npc.state == "brood" and not npc.broodOut then
			npc.broods -= 1 -- its snakes never came up: think calls them again once the stun is over
		end
		npc.root.AssemblyLinearVelocity = Vector3.zero -- a rush or the dive stops; in the air it falls
		endMove(npc, now)
	end
	npc.humanoid:MoveTo(npc.root.Position) -- its WalkSpeed isn't zeroed (slither scales the roam's), and setState("roam") keeps the goal
	-- The sidearm's stream ends as when the tail is taken (it would fire the rounds it missed at once after).
	npc.sideFrom, npc.sideAt = nil, nil
	npc.model:SetAttribute("SideAt", nil)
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
				services.DamageChain.hurtPlayer(player, V.burn, "venom")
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
	NpcTurn.snap(npc.root)
	npc.root.AssemblyLinearVelocity = Vector3.zero
	layTrail(npc)
	npc.held = Body.newHeld(npc.yaw) -- coiled and reared, as devices draw it coming back (Look's freshPose)
	npc.weaveSent = -1
	npc.model:SetAttribute("Weave", 0)
	npc.headAt, npc.headDir = SnakeBoss.POSES.restUp.at, SnakeBoss.POSES.restUp.dir.Unit
	-- The server turns it every frame, so the server must own its physics
	-- (see Snakes.standAt).
	NpcOwnership.claim(npc.root)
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
		chargeDir = Vector3.new(0, 0, -1),
		chargeTurned = 0,
		chargeDodged = nil,
		chargeStop = nil,
		chargeHit = false,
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
		passEnd = nil,
		passDone = nil,
		noonAim = nil,
		noonSentAt = -math.huge,
		headTaken = 0,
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
		goal = nil,
		steer = nil,
		steerAt = -math.huge,
		walkSpeed = ROAM.speed,
		farSince = nil,
		chain = 0,
		broods = 0,
		broodSpots = {},
		brood = {},
		broodOut = false,
		broodDownAt = nil,
		gunAim = nil,
		gunAimSentAt = -math.huge,
		gunTarget = nil,
		sideFrom = nil,
		sideNext = 0,
		sideAt = nil,
		sideShots = 0,
		gatTarget = nil,
		gatHop = 0,
		gatSeen = {},
		lastCloud = -math.huge,
		rain = {},
		rainFollow = {},
		rainOff = {},
		rainSentAt = -math.huge,
		rainLocked = false,
		rainTicks = 0,
		rainDrops = 0,
		lastDraw = -math.huge,
		draws = {},
		drawWho = {},
		drawShots = {},
		drawLocked = 0,
		drawSentAt = -math.huge,
		fighters = 1,
		status = NpcStatus.new(),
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

	baseHealth = row.health
	npc.record = services.Entities.add(model, {
		type = SnakeBoss.NPC_TYPE,
		maxHealth = math.round(baseHealth * SnakeBoss.healthShare(1)), -- (set for the players fighting it as it wakes: scaleHealth)
		shapes = Body.HITBOXES,
		-- Who hurts it is who the gun goes after (threat: gunTarget); damage to
		-- its head during High Noon, before the draw, stuns it.
		onHit = function(_, zone: string, amount: number, shooter: Player?)
			if typeof(shooter) == "Instance" and shooter:IsA("Player") then
				threat[shooter] = (threat[shooter] or 0) + amount
			end
			if zone == "Head" and npc.state == "noon" and clock() - npc.stateAt < NN.flash then
				npc.headTaken += amount
			end
		end,
		onDeath = function(record)
			npc.target = nil
			model:SetAttribute("Alert", false)
			sinkRocks(clock())
			dismissBrood(npc)
			setState(npc, "down", clock())
			services.Entities.setTargetable(record, false)
			task.wait(ARENA.downFor)
			setState(npc, "gone", clock())
			root.CanCollide = false
			task.wait(ARENA.respawn)
			standAt(npc, centre)
			resetHealth(npc)
			npc.enraged = false
			model:SetAttribute("Enraged", false)
			npc.broods = 0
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
	centre = HomeGround.centre(HOME)
	entrance = HomeGround.approach(HOME)
	buildArena()
	build()

	Players.PlayerRemoving:Connect(function(player)
		history[player] = nil
		threat[player] = nil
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
		followTrail(npc, now, dt)
		holdBody(npc, now, dt)
		if not stunned then
			sidearm(npc, now)
		end
		placeBoxes(npc, now)
	end)
end

return Fight
