--[[
	Tarantulas (server)
	The Desert Tarantula's nest: a patch of sand with burrows in it, and the
	tarantula hiding in one of them (user, 2026-12-03: "a desert tarantula
	monster that the player can fight ... It will have a special attack where
	it will hide in a burrow in the ground and then pounce out at the player
	doing damage and clinging on to them"). One nest, at the Tarantulas home
	on the world map (Shared.Tables.WorldMap Homes).

	The fight goes round like this:
	  Lurk     in a burrow, untouchable, sticking out a little: the top of its
	           head and glinting eyes at the rim, its front legs out over it
	           (user, 2026-12-03). It turns to watch whoever comes near.
	           Out of reach of this hole but nearer another, it tunnels there
	           (sand trickles into that hole just before it arrives)
	  Burst    a player within BURST.range of its hole: the sand trembles for
	           BURST.tell seconds, then it leaps out at where they are heading
	  Cling    its jaws meeting a player in flight: it wraps round them (chest
	           or back, whichever side it hit) and bites every CLING.tick, and
	           they move at CLING.slow speed. A dash or a roll throws it off
	           (it lands on its back: the opening), and so does enough damage
	           from anyone; otherwise it lets go after CLING.hold and springs off
	  Open     on the ground: scuttles at them in stop-and-go bursts, bites
	           (rears up in the threat pose first) and pounces (a red circle
	           where it lands; its jaws can catch and cling again)
	  Home     after OPEN.max seconds out, or after losing OPEN.hurt of its
	           health, it runs to the nearest burrow, dives in, and tunnels to
	           the one nearest the player: the ambush starts again
	Nobody about, it waits in its hole and heals after CALM seconds.

	Untouchable while underground (lurk, tunnel, gone, the burst's warning):
	its hitboxes stop answering raycasts and Entities.within skips it, the
	same as the Judge between rounds.

	The server's model is an invisible hull with a Humanoid (it walks in the
	open), the hitboxes and the attributes clients draw from (Shared.Monsters
	.Tarantula has the list). In the air, on a player and underground the
	root is anchored and carried along the same paths clients draw (the leap
	arcs come from LeapFrom/LeapTo/LeapAt/LeapFor/LeapHeight). Players take
	damage through DamageChain.hurtPlayer (armor); a ForceField blocks it.

	Slow: the cling holds a Slow on the player (StatusEffects, one holder per
	tarantula) until it lets go. The wolves' latch holds its own; the
	strongest counts, and neither clears the other's.

	Status effects (Shared.Util.NpcStatus): stunned, it holds still, its bite
	or pounce under way stops, and in the air or on a player it drops to the
	ground; slowed, it scuttles slower and bites and pounces less often.

	To build: fold into NpcDirector -> Brain once those exist.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local HomeGround = require(ReplicatedStorage.Shared.Util.HomeGround)
local NpcOwnership = require(ReplicatedStorage.Shared.Util.NpcOwnership)
local NpcStatus = require(ReplicatedStorage.Shared.Util.NpcStatus)
local NpcTurn = require(ReplicatedStorage.Shared.Util.NpcTurn)
local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)
local Tarantula = require(ReplicatedStorage.Shared.Monsters.Tarantula)

local Tarantulas = {}

Tarantulas.Needs = { "Entities", "PlayerHitboxes", "DamageChain", "StatusEffects" }

local HOME = "Tarantulas" -- the nest's home in WorldMap.Homes
local NEST_RADIUS = 26
local HOLES = { -- the burrows, from the nest's centre (world axes)
	Vector3.new(0, 0, 2),
	Vector3.new(-15, 0, -9),
	Vector3.new(13, 0, -13),
	Vector3.new(17, 0, 8),
	Vector3.new(-9, 0, 16),
}

local AGGRO = 48 -- studs: a player this close (and near the nest) is a target
local LEASH = NEST_RADIUS + 26 -- it lets go of a player this far from the nest
local TURN_RATE = 4 -- radians a second
local TURN_FAST = 8 -- lining up a bite or a pounce
local BITE_GAP = { 0.8, 1.5 }
local SCUTTLE = { 0.45, 0.95 } -- seconds running at them ...
local PAUSE = { 0.15, 0.45 } -- ... then this long stock still (tarantulas stop and go)
local HOME_ARRIVED = 1.6 -- studs from the hole: it dives
local HOME_GIVE_UP = 6 -- seconds running home before it digs in where it stands
local CATCH_BODY = 1.3 -- a player's body, added to the jaws' reach
local FACING_STEP = 0.12 -- radians: a lurker's Facing attribute changes by at least this
local CALM = 8 -- seconds without a target before it heals
local THINK = 1 / 8
-- Ground rays start this far above the nest floor (or the point, if higher):
-- underground points (a burrow, a tunnel) still find the surface above them.
local GROUND_CAST_ABOVE = 60
local GROUND_CAST_DEPTH = 300

type Hole = { position: Vector3, marker: BasePart }

type Leap = { from: Vector3, to: Vector3, height: number, at: number, flight: number, face: Vector3? }

type Npc = {
	kind: Tarantula.Kind,
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	record: any,
	state: string,
	stateAt: number,
	target: Player?,
	hole: Hole, -- the burrow it is in, or is heading for
	facing: Vector3, -- (flat) where a lurker looks out
	leap: Leap?, -- in the air
	launched: boolean, -- this state's leap has started
	landedAt: number?, -- this state's leap is over
	jawsAt: Vector3?,
	struck: boolean, -- this bite's damage is dealt
	clingOn: Player?,
	clingBack: boolean,
	clingTick: number,
	clingDash: any, -- the player's DashStart / RollStart as it grabbed on (a change = thrown off)
	clingRoll: any,
	clingTaken: number, -- damage taken while it hangs on
	openSince: number,
	openHealth: number,
	homeSince: number?, -- running for a burrow since
	scuttleUntil: number,
	pauseUntil: number,
	nextBite: number,
	nextPounce: number,
	nextThink: number,
	calmSince: number,
	tunnelEnd: number,
	tunnelTo: Hole?,
	status: NpcStatus.State, -- how it obeys a stun or slow
}

local services
local nestCentre: Vector3 -- on the ground, set in start()
local folder: Folder
local holes: { Hole } = {}
local npcs: { Npc } = {}
local roll = Random.new()

local LEAP_ATTRIBUTES = { "LeapFrom", "LeapTo", "LeapAt", "LeapFor", "LeapHeight", "LeapFace" }
local LEAPING = { burst = true, pounce = true, hop = true, flip = true }
-- Out of the ground or off a player: its time in the open starts afresh when these end.
local OPENS_ANEW = { burst = true, emerge = true, cling = true, hop = true, flip = true }

local function clock(): number
	return Workspace:GetServerTimeNow()
end

local function between(range: { number }): number
	return roll:NextNumber(range[1], range[2])
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function flatUnit(v: Vector3, fallback: Vector3): Vector3
	local f = flat(v)
	return if f.Magnitude > 1e-3 then f.Unit else fallback
end

-- Raycasts skip every body, hitbox and the tarantulas themselves.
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
	local from = Vector3.new(point.X, math.max(point.Y, nestCentre.Y) + GROUND_CAST_ABOVE, point.Z)
	local result = Workspace:Raycast(from, Vector3.new(0, -GROUND_CAST_DEPTH, 0), params or worldParams())
	return if result then result.Position.Y else nestCentre.Y
end

local function onGround(point: Vector3): Vector3
	return Vector3.new(point.X, groundAt(point), point.Z)
end

local function inNest(point: Vector3, radius: number): Vector3
	local offset = flat(point - nestCentre)
	if offset.Magnitude <= radius then
		return point
	end
	local edge = nestCentre + offset.Unit * radius
	return Vector3.new(edge.X, point.Y, edge.Z)
end

local function closestOnSegment(a: Vector3, b: Vector3, p: Vector3): Vector3
	local ab = b - a
	local length = ab:Dot(ab)
	if length < 1e-6 then
		return a
	end
	return a + ab * math.clamp((p - a):Dot(ab) / length, 0, 1)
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

local function pickTarget(npc: Npc, from: Vector3): Player?
	local best, bestDistance = nil, math.huge
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root == nil or flat(root.Position - nestCentre).Magnitude > LEASH then
			continue
		end
		local distance = flat(root.Position - from).Magnitude
		if player == npc.target then
			distance *= 0.8
		end
		if distance < AGGRO and distance < bestDistance then
			best, bestDistance = player, distance
		end
	end
	return best
end

local function nearestHole(point: Vector3): Hole
	local best, bestDistance = holes[1], math.huge
	for _, hole in holes do
		local distance = flat(hole.position - point).Magnitude
		if distance < bestDistance then
			best, bestDistance = hole, distance
		end
	end
	return best
end

-- The body ------------------------------------------------------------------

-- Whether anything can hurt it: bullets (its hitboxes answer raycasts) and
-- area effects such as Brands (Entities.within only asks `alive`).
local function setTouchable(npc: Npc, on: boolean)
	services.Entities.setTargetable(npc.record, on)
	npc.record.alive = on and npc.record.health > 0
end

-- Carried by the server (anchored, nothing to bump): in the air, on a
-- player, underground.
local function carry(npc: Npc)
	if not npc.root.Anchored then
		NpcTurn.release(npc.root)
		npc.humanoid:MoveTo(npc.root.Position)
		npc.root.AssemblyLinearVelocity = Vector3.zero
		npc.root.Anchored = true
	end
	npc.root.CanCollide = false
end

-- On its own feet at `at` (a ground point), facing `facing`.
local function land(npc: Npc, at: Vector3, facing: Vector3)
	local spot = Vector3.new(at.X, groundAt(at) + npc.kind.rootY, at.Z)
	local look = flatUnit(facing, flatUnit(npc.root.CFrame.LookVector, Vector3.new(0, 0, -1)))
	npc.root.CFrame = CFrame.lookAt(spot, spot + look)
	npc.root.Anchored = false
	npc.root.CanCollide = true
	npc.root.AssemblyLinearVelocity = Vector3.zero
	NpcTurn.snap(npc.root)
	-- The server steers it, so the server must own its physics (Scorpions.standAt).
	NpcOwnership.claim(npc.root)
	npc.humanoid:MoveTo(spot)
end

local function turnToward(npc: Npc, want: Vector3?, rate: number, dt: number)
	if not npc.root.Anchored then
		NpcTurn.toward(npc.root, want, rate, dt)
	end
end

local function setFacing(npc: Npc, want: Vector3, force: boolean?)
	local look = flatUnit(want, npc.facing)
	local turn = math.acos(math.clamp(look:Dot(npc.facing), -1, 1))
	if force or turn >= FACING_STEP then
		npc.facing = look
		npc.model:SetAttribute("Facing", look)
	end
end

-- Hidden in `hole`, down where clients draw the lurker.
local function hideIn(npc: Npc, hole: Hole)
	npc.hole = hole
	carry(npc)
	npc.root.CFrame = Tarantula.rootOf(Tarantula.lurkBase(hole.position, npc.facing, npc.kind), npc.kind)
	npc.model:SetAttribute("Burrow", hole.position)
	npc.model:SetAttribute("Facing", npc.facing)
end

local endCling: (npc: Npc) -> ()

local function setState(npc: Npc, state: string, now: number)
	if npc.state == "cling" and state ~= "cling" then
		endCling(npc)
	end
	if LEAPING[npc.state] then
		npc.leap = nil
		for _, name in LEAP_ATTRIBUTES do
			npc.model:SetAttribute(name, nil)
		end
		npc.model:SetAttribute("PounceTo", nil)
	end
	npc.state = state
	npc.stateAt = now
	npc.struck = false
	npc.launched = false
	npc.landedAt = nil
	npc.jawsAt = nil
	npc.model:SetAttribute("State", state)
	npc.model:SetAttribute("StateAt", now)
	if state ~= "roam" and not npc.root.Anchored then
		npc.humanoid:MoveTo(npc.root.Position)
	end
end

-- Into the open (after a leap, a fall or climbing out).
local function goOpen(npc: Npc, now: number)
	npc.homeSince = nil
	npc.scuttleUntil = now
	npc.pauseUntil = now + between(PAUSE)
	setState(npc, "roam", now)
end

-- Leaps -------------------------------------------------------------------

-- Off it goes from `from` to `to` (ground points), now. `face`: the way it
-- looks when flying backwards.
local function startLeap(npc: Npc, now: number, from: Vector3, to: Vector3, flight: number, height: number, face: Vector3?)
	carry(npc)
	local leap = { from = from, to = to, height = height, at = now, flight = flight, face = face }
	npc.leap = leap
	npc.launched = true
	npc.jawsAt = nil
	local model = npc.model
	model:SetAttribute("LeapFrom", from)
	model:SetAttribute("LeapTo", to)
	model:SetAttribute("LeapAt", now)
	model:SetAttribute("LeapFor", flight)
	model:SetAttribute("LeapHeight", height)
	model:SetAttribute("LeapFace", face)
end

-- Where a leap from `from` comes down: past where the target will be.
local function aimLeap(npc: Npc, from: Vector3, targetRoot: BasePart, longest: number): Vector3
	local kind = npc.kind
	local B = kind.burst
	local guess = Tarantula.leapTime(from, targetRoot.Position, kind)
	local point = flat(targetRoot.Position + targetRoot.AssemblyLinearVelocity * guess * B.lead)
	local across = point - flat(from)
	local direction = flatUnit(across, flatUnit(npc.facing, Vector3.new(0, 0, -1)))
	local reach = math.min(across.Magnitude + B.past, longest)
	return onGround(inNest(flat(from) + direction * reach, LEASH))
end

-- In the air: the root follows the arc. Returns false once it has landed
-- (and stands it on its feet).
local function fly(npc: Npc, now: number): boolean
	local leap = npc.leap
	if leap == nil then
		return false
	end
	local u = (now - leap.at) / leap.flight
	if u < 1 then
		npc.root.CFrame = Tarantula.rootOf(Tarantula.leapBase(leap.from, leap.to, leap.height, u, leap.face), npc.kind)
		return true
	end
	npc.leap = nil
	npc.landedAt = leap.at + leap.flight
	land(npc, leap.to, leap.face or (leap.to - leap.from))
	return false
end

-- Clinging ------------------------------------------------------------------

-- This tarantula's name for the Slow its cling holds on a player (StatusEffects).
local function clingHolder(npc: Npc): string
	return `Tarantula{npc.record.id}`
end

local function clingOn(npc: Npc, now: number, player: Player)
	local root = livingRoot(player)
	local character = player.Character
	if root == nil or character == nil then
		return
	end
	local kind = npc.kind
	-- Whichever side of them it came at: behind them = on their back.
	local from = flat(npc.root.Position - root.Position)
	local back = from:Dot(flat(root.CFrame.LookVector)) < 0
	npc.clingOn = player
	npc.clingBack = back
	npc.clingTick = now + NpcStatus.cooldown(npc.model, kind.cling.tick)
	npc.clingDash = character:GetAttribute("DashStart")
	npc.clingRoll = character:GetAttribute("RollStart")
	npc.clingTaken = 0
	carry(npc)
	setState(npc, "cling", now)
	npc.model:SetAttribute("ClingOn", player.UserId)
	npc.model:SetAttribute("ClingBack", back)
	services.StatusEffects.hold(player, "Slow", clingHolder(npc), kind.cling.slow)
	setTouchable(npc, true)
	hurt(player, kind.burstDamage)
end

function endCling(npc: Npc)
	local player = npc.clingOn
	npc.clingOn = nil
	npc.model:SetAttribute("ClingOn", nil)
	npc.model:SetAttribute("ClingBack", nil)
	if player then
		services.StatusEffects.release(player, "Slow", clingHolder(npc))
	end
end

-- Off the player: "hop" springs off and lands on its feet, "flip" is thrown
-- off and lands on its back.
local function letGo(npc: Npc, now: number, how: string, playerRoot: BasePart?)
	local kind = npc.kind
	local from = Tarantula.base(npc.root.CFrame, kind).Position
	local away = if playerRoot then flat(npc.root.Position - playerRoot.Position) else Vector3.zero
	away = flatUnit(away, flatUnit(-npc.root.CFrame.UpVector, Vector3.new(0, 0, 1)))
	local p = if how == "flip" then kind.flip else kind.hop
	local to = onGround(inNest(from + away * p.back, LEASH))
	setState(npc, how, now)
	startLeap(npc, now, from, to, p.flight, p.height, -away)
end

-- Under the ground ------------------------------------------------------------

local function lurkIn(npc: Npc, now: number, hole: Hole)
	setTouchable(npc, false)
	hideIn(npc, hole)
	setState(npc, "lurk", now)
end

local function startTunnel(npc: Npc, now: number, to: Hole)
	local T = Tarantula.TUNNEL
	local seconds = math.clamp(flat(to.position - npc.hole.position).Magnitude / T.speed, T.min, T.max)
	npc.tunnelTo = to
	npc.tunnelEnd = now + seconds
	setTouchable(npc, false)
	setState(npc, "tunnel", now)
	-- Clients trickle sand into the hole it is heading for (`Burrow`) just
	-- before TunnelEnd. The root stays put until then.
	npc.model:SetAttribute("Burrow", to.position)
	npc.model:SetAttribute("TunnelEnd", npc.tunnelEnd)
end

-- Into the hole it is standing at, head first.
local function dive(npc: Npc, now: number)
	local base = Tarantula.base(npc.root.CFrame, npc.kind)
	carry(npc)
	npc.homeSince = nil
	npc.model:SetAttribute("Burrow", npc.hole.position)
	npc.model:SetAttribute("DiveFrom", base)
	setState(npc, "dive", now)
end

local function goHome(npc: Npc, now: number)
	if npc.homeSince == nil then
		npc.homeSince = now
		npc.hole = nearestHole(npc.root.Position)
	end
	local hole = npc.hole
	local offset = flat(hole.position - npc.root.Position)
	if offset.Magnitude <= HOME_ARRIVED or now - (npc.homeSince :: number) > HOME_GIVE_UP then
		if offset.Magnitude > HOME_ARRIVED then
			-- Stuck: it digs straight down where it is (a hole opens there
			-- for the moment it takes).
			npc.hole = { position = onGround(npc.root.Position), marker = hole.marker }
		end
		dive(npc, now)
		return
	end
	npc.humanoid.WalkSpeed = npc.kind.speed
	npc.humanoid:MoveTo(hole.position)
end

-- Thinking ----------------------------------------------------------------

local function thinkLurk(npc: Npc, now: number)
	local kind = npc.kind
	local hole = npc.hole
	local target = pickTarget(npc, hole.position)
	npc.target = target
	local targetRoot = target and livingRoot(target)
	if targetRoot == nil then
		if now - npc.calmSince > CALM and npc.record.health < npc.record.maxHealth then
			services.Entities.heal(npc.record)
		end
		return
	end
	npc.calmSince = now
	local toward = flat(targetRoot.Position - hole.position)
	setFacing(npc, toward)
	local waited = now - npc.stateAt
	if waited < Tarantula.LURK.min then
		return
	end
	if toward.Magnitude <= kind.burst.range then
		setFacing(npc, toward, true)
		setState(npc, "burst", now)
		return
	end
	-- Out of reach of this hole: another nearer them?
	local best = nearestHole(targetRoot.Position)
	if best ~= hole and flat(best.position - targetRoot.Position).Magnitude + 4 < toward.Magnitude then
		startTunnel(npc, now, best)
		return
	end
	if waited >= Tarantula.LURK.max then
		-- They won't come closer: it climbs out to hunt them.
		setFacing(npc, toward, true)
		setTouchable(npc, true)
		setState(npc, "emerge", now)
	end
end

local function thinkOpen(npc: Npc, now: number)
	local kind = npc.kind
	if npc.homeSince then
		goHome(npc, now)
		return
	end
	local target = pickTarget(npc, npc.root.Position)
	npc.target = target
	local targetRoot = target and livingRoot(target)
	local lost = (npc.openHealth - npc.record.health) / npc.record.maxHealth
	if targetRoot == nil or now - npc.openSince > Tarantula.OPEN.max or lost >= Tarantula.OPEN.hurt then
		goHome(npc, now)
		return
	end
	npc.calmSince = now
	local position = npc.root.Position
	local toward = flat(targetRoot.Position - position)
	local distance = toward.Magnitude
	if distance <= kind.bite.reach and now >= npc.nextBite then
		npc.nextBite = now + NpcStatus.cooldown(npc.model, kind.bite.done + between(BITE_GAP))
		setState(npc, "bite", now)
		return
	end
	if distance >= kind.pounce.min and distance <= kind.pounce.max - kind.burst.past and now >= npc.nextPounce then
		npc.nextPounce = now + NpcStatus.cooldown(npc.model, kind.pounce.crouch + between(kind.pounce.gap))
		setState(npc, "pounce", now)
		npc.model:SetAttribute("PounceTo", aimLeap(npc, position, targetRoot, kind.pounce.max))
		return
	end
	-- Stop and go: a dash at them, a moment stock still, another dash.
	if now >= npc.scuttleUntil and now < npc.pauseUntil then
		npc.humanoid:MoveTo(position)
		return
	end
	if now >= npc.pauseUntil then
		npc.scuttleUntil = now + between(SCUTTLE)
		npc.pauseUntil = npc.scuttleUntil + between(PAUSE)
	end
	local stop = if distance > 1e-3 then targetRoot.Position - toward.Unit * kind.bite.reach * 0.6 else position
	npc.humanoid.WalkSpeed = kind.speed
	npc.humanoid:MoveTo(inNest(stop, LEASH))
end

local function think(npc: Npc, now: number)
	if npc.state == "lurk" then
		thinkLurk(npc, now)
	elseif npc.state == "roam" then
		thinkOpen(npc, now)
	elseif npc.state == "pounce" and not npc.launched then
		local targetRoot = npc.target and livingRoot(npc.target :: Player)
		if targetRoot then
			-- Crouched, it keeps its eyes on them (the red circle follows).
			npc.model:SetAttribute("PounceTo", aimLeap(npc, npc.root.Position, targetRoot, npc.kind.pounce.max))
		end
	end
end

-- A leap's jaws meeting a player since the last frame: it grabs on.
local function tryCatch(npc: Npc, now: number): boolean
	local kind = npc.kind
	local jaws = Tarantula.jawsPoint(Tarantula.base(npc.root.CFrame, kind), kind)
	local from = npc.jawsAt or jaws
	npc.jawsAt = jaws
	local reach = kind.burst.catch + CATCH_BODY
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root and (closestOnSegment(from, jaws, root.Position) - root.Position).Magnitude <= reach then
			clingOn(npc, now, player)
			return true
		end
	end
	return false
end

-- Every frame --------------------------------------------------------------

local function frame(npc: Npc, now: number, dt: number)
	local kind = npc.kind
	local t = now - npc.stateAt
	local state = npc.state
	local targetRoot = npc.target and livingRoot(npc.target :: Player)

	if state == "roam" then
		local want = if targetRoot and not npc.homeSince then targetRoot.Position - npc.root.Position else NpcTurn.heading(npc.humanoid, npc.root)
		turnToward(npc, want, TURN_RATE, dt)
	elseif state == "bite" then
		local b = kind.bite
		turnToward(npc, if targetRoot and t < b.turnUntil then targetRoot.Position - npc.root.Position else nil, TURN_FAST, dt)
		if t >= b.hit and not npc.struck then
			npc.struck = true
			for _, player in playersNear(Tarantula.bitePoint(npc.root.CFrame, kind), b.radius) do
				hurt(player, kind.biteDamage)
			end
		end
		if t >= b.done then
			setState(npc, "roam", now)
		end
	elseif state == "burst" then
		local B = kind.burst
		if not npc.launched then
			if targetRoot then
				setFacing(npc, targetRoot.Position - npc.hole.position)
			end
			if t >= B.tell then
				local from = npc.hole.position - Vector3.new(0, B.from, 0)
				local to = if targetRoot
					then aimLeap(npc, from, targetRoot, B.range + B.past)
					else onGround(npc.hole.position + npc.facing * B.range * 0.5)
				setTouchable(npc, true)
				startLeap(npc, now, from, to, Tarantula.leapTime(from, to, kind), Tarantula.leapHeight(from, to, kind), nil)
			end
		elseif npc.leap then
			if fly(npc, now) and tryCatch(npc, now) then
				return
			end
		elseif npc.landedAt and now >= npc.landedAt + B.done then
			npc.openSince = now
			npc.openHealth = npc.record.health
			goOpen(npc, now)
		end
	elseif state == "pounce" then
		local P = kind.pounce
		local landing = npc.model:GetAttribute("PounceTo") :: Vector3?
		if not npc.launched then
			turnToward(npc, if landing then landing - npc.root.Position else nil, TURN_FAST, dt)
			if t >= P.crouch then
				local from = Tarantula.base(npc.root.CFrame, kind).Position
				local to = landing or onGround(from + npc.root.CFrame.LookVector * P.min)
				npc.model:SetAttribute("PounceTo", to)
				startLeap(npc, now, from, to, Tarantula.leapTime(from, to, kind), Tarantula.leapHeight(from, to, kind), nil)
			end
		elseif npc.leap then
			if fly(npc, now) and tryCatch(npc, now) then
				return
			end
		elseif npc.landedAt then
			npc.model:SetAttribute("PounceTo", nil)
			if now >= npc.landedAt + kind.burst.done then
				goOpen(npc, now)
			end
		end
	elseif state == "cling" then
		local player = npc.clingOn
		local root = player and livingRoot(player)
		local character = player and player.Character
		if root == nil or character == nil then
			letGo(npc, now, "hop", nil)
			return
		end
		if character:GetAttribute("DashStart") ~= npc.clingDash
			or character:GetAttribute("RollStart") ~= npc.clingRoll
			or npc.clingTaken >= kind.cling.breakShare * npc.record.maxHealth then
			letGo(npc, now, "flip", root)
			return
		end
		if t >= kind.cling.hold then
			letGo(npc, now, "hop", root)
			return
		end
		-- Wrapped round them: it goes where they go.
		npc.root.CFrame = Tarantula.rootOf(Tarantula.clingBase(root.CFrame, npc.clingBack), kind)
		if now >= npc.clingTick then
			npc.clingTick = now + NpcStatus.cooldown(npc.model, kind.cling.tick)
			hurt(player :: Player, kind.clingDamage)
		end
	elseif state == "hop" or state == "flip" then
		if npc.leap then
			fly(npc, now)
		elseif npc.landedAt then
			local rest = if state == "flip" then kind.flip.done else kind.hop.done
			if now >= npc.landedAt + rest then
				npc.openSince = now
				npc.openHealth = npc.record.health
				goOpen(npc, now)
			end
		end
	elseif state == "dive" then
		if t >= kind.dive then
			local target = npc.target
			local targetRoot2 = target and livingRoot(target)
			setFacing(npc, if targetRoot2 then targetRoot2.Position - npc.hole.position else npc.facing, true)
			lurkIn(npc, now, npc.hole)
			-- Hunted out of a stuck spot: back to a real burrow underground.
			if table.find(holes, npc.hole) == nil then
				startTunnel(npc, now, nearestHole(if targetRoot2 then targetRoot2.Position else npc.hole.position))
			elseif targetRoot2 then
				local best = nearestHole(targetRoot2.Position)
				if best ~= npc.hole then
					startTunnel(npc, now, best)
				end
			end
		end
	elseif state == "tunnel" then
		if now >= npc.tunnelEnd then
			local to = npc.tunnelTo or npc.hole
			npc.tunnelTo = nil
			npc.model:SetAttribute("TunnelEnd", nil)
			local target = npc.target
			local targetRoot2 = target and livingRoot(target)
			if targetRoot2 then
				setFacing(npc, targetRoot2.Position - to.position, true)
			end
			lurkIn(npc, now, to)
		end
	elseif state == "emerge" then
		if t >= kind.emerge then
			land(npc, Tarantula.emergeBase(npc.hole.position, npc.facing, kind).Position, npc.facing)
			npc.openSince = now
			npc.openHealth = npc.record.health
			goOpen(npc, now)
		end
	end
end

-- A stun lands: the move under way stops (no hit of it lands) and it stands
-- in the open on its feet, as after a move.
local function interrupt(npc: Npc, now: number)
	if not npc.record.alive then
		return -- underground and untouchable: StatusEffects drops the stun
	end
	local state = npc.state
	if state == "emerge" then
		land(npc, Tarantula.emergeBase(npc.hole.position, npc.facing, npc.kind).Position, npc.facing)
	elseif npc.root.Anchored then
		-- In the air, on a player or diving: it drops to the ground where it is (as on death).
		land(npc, Tarantula.base(npc.root.CFrame, npc.kind).Position, flatUnit(npc.root.CFrame.LookVector, npc.facing))
	end
	if OPENS_ANEW[state] then
		npc.openSince = now
		npc.openHealth = npc.record.health
	end
	goOpen(npc, now) -- lets go of a cling (and its Slow) and clears a leap's attributes
end

-- Spawning ----------------------------------------------------------------

local function buildNest()
	local centre = nestCentre
	local params = worldParams()
	local patch = Instance.new("Part")
	patch.Name = "NestSand"
	patch.Shape = Enum.PartType.Cylinder
	patch.Size = Vector3.new(0.2, NEST_RADIUS * 2 + 10, NEST_RADIUS * 2 + 10)
	-- Its top just above the ground (no flicker), under the burrows: at +0.2
	-- it covered the holes' dark mouths and the lurker's legs on the rim.
	patch.CFrame = CFrame.new(centre.X, groundAt(centre, params) + 0.02 - patch.Size.X / 2, centre.Z) * CFrame.Angles(0, 0, math.pi / 2)
	patch.Color = Color3.fromRGB(214, 180, 128)
	patch.Material = Enum.Material.SmoothPlastic
	patch.Anchored = true
	patch.CanCollide = false
	patch.CanQuery = false
	patch.CanTouch = false
	patch.Parent = folder

	local scale = Tarantula.kind("Desert").scale
	for index, offset in HOLES do
		local point = centre + offset
		local position = Vector3.new(point.X, groundAt(point, params), point.Z)
		-- Each burrow's marker: devices draw the mound, the silk and the hole on it.
		local marker = Instance.new("Part")
		marker.Name = `Burrow{index}`
		marker.Size = Vector3.new(1, 1, 1)
		marker.Transparency = 1
		marker.Anchored = true
		marker.CanCollide = false
		marker.CanQuery = false
		marker.CanTouch = false
		marker.CFrame = CFrame.new(position) * CFrame.Angles(0, roll:NextNumber(0, 2 * math.pi), 0)
		marker:SetAttribute("Scale", scale)
		marker.Parent = folder
		CollectionService:AddTag(marker, Tarantula.BURROW_TAG)
		table.insert(holes, { position = position, marker = marker })
	end
end

local function build(variant: string)
	local kind = Tarantula.kind(variant)
	local row = NpcTypes[kind.npcType]
	local model = Instance.new("Model")
	model.Name = row.name
	model:SetAttribute("Variant", variant)

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = kind.hull
	root.Transparency = 1
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.Anchored = true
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
	humanoid.WalkSpeed = kind.speed
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)
	humanoid.Parent = model

	local now = clock()
	local first = holes[roll:NextInteger(1, #holes)]
	local npc: Npc = {
		kind = kind,
		model = model,
		humanoid = humanoid,
		root = root,
		record = nil,
		state = "lurk",
		stateAt = now,
		target = nil,
		hole = first,
		facing = flatUnit(first.position - nestCentre, Vector3.new(0, 0, -1)),
		leap = nil,
		launched = false,
		landedAt = nil,
		jawsAt = nil,
		struck = false,
		clingOn = nil,
		clingBack = false,
		clingTick = 0,
		clingDash = nil,
		clingRoll = nil,
		clingTaken = 0,
		openSince = now,
		openHealth = 0,
		homeSince = nil,
		scuttleUntil = now,
		pauseUntil = now,
		nextBite = now,
		nextPounce = now,
		nextThink = now + roll:NextNumber(0, THINK),
		calmSince = now,
		tunnelEnd = 0,
		tunnelTo = nil,
		status = NpcStatus.new(),
	}
	hideIn(npc, first)
	model.Parent = folder

	npc.record = services.Entities.add(model, {
		type = kind.npcType,
		maxHealth = row.health,
		shapes = kind.hitboxes,
		onHit = function(_record, _zone, amount)
			if npc.state == "cling" then
				npc.clingTaken += amount
			end
		end,
		onDeath = function(record)
			-- Wherever it was (in the air, on a player): it drops to the
			-- ground there, on its back.
			local at = Tarantula.base(root.CFrame, kind).Position
			local look = flatUnit(root.CFrame.LookVector, npc.facing)
			npc.target = nil
			npc.homeSince = nil
			setState(npc, "down", clock())
			land(npc, at, look)
			services.Entities.setTargetable(record, false)
			task.wait(Tarantula.DOWN_FOR)
			setState(npc, "gone", clock())
			local hole = holes[roll:NextInteger(1, #holes)]
			npc.facing = flatUnit(hole.position - nestCentre, Vector3.new(0, 0, -1))
			hideIn(npc, hole)
			task.wait(kind.respawn)
			services.Entities.restore(record)
			npc.calmSince = clock()
			lurkIn(npc, clock(), hole)
		end,
	})
	if npc.record == nil then
		model:Destroy()
		return
	end
	setTouchable(npc, false)
	npc.model:SetAttribute("State", "lurk")
	npc.model:SetAttribute("StateAt", now)
	CollectionService:AddTag(model, Tarantula.TAG)
	table.insert(npcs, npc)
end

function Tarantulas.init(registry)
	services = registry
end

function Tarantulas.start()
	folder = Instance.new("Folder")
	folder.Name = "Tarantulas"
	folder.Parent = Workspace

	nestCentre = HomeGround.centre(HOME)
	buildNest()
	build("Desert")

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
	end)
end

return Tarantulas
