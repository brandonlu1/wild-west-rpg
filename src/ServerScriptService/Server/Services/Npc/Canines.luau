--[[
	Canines (server)
	Coyotes and wolves (user, 2026-12-01: "make another one for coyotes and
	wolves please. coyotes will only have one variant but wolves will have
	two"). Three dens, each at its home on the world map (Shared.Tables.WorldMap
	Homes): a coyote den (COYOTES), a wolf den (WOLVES wolves) and the Dire
	Wolf's own den.

	Coyotes (style "coyote"): with a player near, the pack circles them a
	CIRCLE away; one at a time darts in, bites, and runs back out to the
	circle. Under FLEE_AT of its health a coyote runs away until calm.
	Wolves (style "wolf"): hit and run, never parked on top of you (user
	2026-12-01: "make them have like a pounce and back up attack pattern
	instead of just being on top of us. if we get too far, they will lunge
	towards us and bite our legs"). Within reach they snap a bite, then peel
	off to one side (BACKOFF_FOR) out to HOLD and trot round you there; after
	ATTACK_GAP one of the pack darts back in for another bite. Run further
	than LUNGE_FROM and one lunges (the pounce: crouch, leap to just short of
	where you are heading, `PounceTo` so devices draw the landing circle, and
	bite at leg height), then backs off again. One wolf of a den attacks at a
	time. The Dire Wolf howls every HOWL_GAP
	while it has a target: every wolf within HOWL.radius is rallied for
	HOWL.lasts seconds (HOWL.speed times as fast, HOWL.damage times the bite).
	All: wander the den when nobody is near; heal after CALM seconds of calm.
	Moving, every one faces the way it is going; stopped, it faces its
	target (user 2026-12-02: they walked sideways and backwards).

	Status effects (Shared.Util.NpcStatus): stunned, it holds still, its bite,
	pounce, dart or howl under way stops and a latch lets go; slowed, it runs
	slower and bites, darts, pounces and howls less often.

	Kinds, timings and points are Shared.Monsters.Canine; devices draw from
	the same numbers (Client CanineRenderer). Players take damage through
	DamageChain.hurtPlayer (their armor turns part); a ForceField blocks it.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Canine = require(ReplicatedStorage.Shared.Monsters.Canine)
local HomeGround = require(ReplicatedStorage.Shared.Util.HomeGround)
local NpcOwnership = require(ReplicatedStorage.Shared.Util.NpcOwnership)
local NpcStatus = require(ReplicatedStorage.Shared.Util.NpcStatus)
local NpcTurn = require(ReplicatedStorage.Shared.Util.NpcTurn)
local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)

local Canines = {}

Canines.Needs = { "Entities", "PlayerHitboxes", "DamageChain", "StatusEffects" }

local COYOTES = 4
local WOLVES = 3
-- home: the den's entry in WorldMap.Homes.
local DENS = {
	coyote = { home = "Coyotes", radius = 30, color = Color3.fromRGB(214, 180, 128) },
	wolf = { home = "Wolves", radius = 32, color = Color3.fromRGB(176, 160, 132) },
	direWolf = { home = "DireWolf", radius = 32, color = Color3.fromRGB(176, 160, 132) },
}
local LEASH = 28 -- studs past its den's edge it gives up a chase
local CIRCLE = 11 -- studs (scale 1) coyotes circle at
local FLEE_AT = 0.3
local BITE_GAP = { 0.5, 1.1 }
local DART_GAP = { 1.2, 2.6 }
local POUNCE_GAP = { 3.5, 6 }
local HOLD = 9 -- studs (scale 1) wolves back off to and circle at between attacks
local LUNGE_FROM = 12 -- studs (scale 1): further than this, a wolf lunges in (if its pounce is ready)
local LEAD_MAX = 14 -- studs (scale 1): the most it leads a moving target by
local SKID_TURN = 7 -- radians/s it swings round to face its target, skidding
local BACKOFF_FOR = 1.1 -- seconds a wolf peels away after it bites or lands
local PEEL = math.rad(55) -- it peels off this far to one side of straight away (a short turn, not a U-turn)
local ATTACK_GAP = { 1.2, 2.4 } -- seconds a wolf circles before it darts back in
local DART_FOR = 2 -- seconds a dart may take before it gives up and circles again
local HOWL_GAP = { 14, 20 }
local LATCH_HOLD = "Wolves" -- the StatusEffects holder name of the latch's Slow
local PACK_LATCH = 0.7 -- two or more wolves on one player slow them this much more than one
local TURN_RATE = 6
local CALM = 8
local THINK = 1 / 8
local DOWN_FOR = 2.5
-- Ground rays start this far above a den's floor (or the point, if higher):
-- never under the ground, even where the pad's edge rises.
local GROUND_CAST_ABOVE = 60
local GROUND_CAST_DEPTH = 300

type Npc = {
	kind: Canine.Kind,
	den: string,
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	push: LinearVelocity,
	record: any,
	state: string,
	stateAt: number,
	target: Player?,
	mode: string, -- in roam: wander, stalk, circle, dart, retreat, flee
	modeUntil: number,
	goal: Vector3?,
	angle: number, -- where on the circle it runs (coyotes); which way it circles (wolves)
	nextBite: number,
	nextDart: number,
	nextPounce: number,
	nextHowl: number,
	nextThink: number,
	calmSince: number,
	struck: boolean,
	landing: Vector3?,
	skid: Vector3?, -- a missed pounce: the velocity it lands with and skids on
	rallyUntil: number,
	walkSpeed: number, -- the speed it was told to move at (frame() slows it while it turns)
	jawsAt: Vector3?, -- in a pounce's flight: where its jaws were last frame
	latched: Player?, -- in "latch": the player it hangs on
	latchSide: Vector3, -- which side of them, in their root frame
	latchTick: number, -- next bite while latched
	latchDash: any, -- the player's DashStart / RollStart as it latched (a change = broke free)
	latchRoll: any,
	status: NpcStatus.State, -- how it obeys a stun or slow
}

local services
local folder: Folder
local npcs: { Npc } = {}
local denCentres: { [string]: Vector3 } = {} -- on the ground, by DENS key; set in start()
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

local function denCentre(den: string): Vector3
	local centre = denCentres[den]
	assert(centre, "Canines: no den centre for " .. tostring(den))
	return centre
end

-- The ground under `point`, for a canine whose den floor is at `floorY`.
local function groundAt(point: Vector3, floorY: number): number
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
	local from = Vector3.new(point.X, math.max(point.Y, floorY) + GROUND_CAST_ABOVE, point.Z)
	local result = Workspace:Raycast(from, Vector3.new(0, -GROUND_CAST_DEPTH, 0), params)
	return if result then result.Position.Y else floorY
end

local function inDen(den: string, point: Vector3, extra: number): Vector3
	local centre = denCentre(den)
	local radius = DENS[den].radius + extra
	local offset = flat(point - centre)
	if offset.Magnitude <= radius then
		return point
	end
	local edge = centre + offset.Unit * radius
	return Vector3.new(edge.X, point.Y, edge.Z)
end

local function randomDenSpot(den: string, share: number): Vector3
	local angle = roll:NextNumber(0, 2 * math.pi)
	local reach = DENS[den].radius * share * math.sqrt(roll:NextNumber())
	return denCentre(den) + Vector3.new(math.cos(angle) * reach, 0, math.sin(angle) * reach)
end

local endLatch: (npc: Npc) -> ()

local function setState(npc: Npc, state: string, now: number)
	if npc.state == "latch" and state ~= "latch" then
		endLatch(npc)
	end
	if npc.state == "pounce" and state ~= "pounce" then
		-- (out of a pounce any way, even knocked down mid-leap or mid-skid:
		-- the push lets go, or it would slide on forever)
		npc.push.Enabled = false
		npc.skid = nil
	end
	npc.state = state
	npc.stateAt = now
	npc.struck = false
	npc.model:SetAttribute("State", state)
	npc.model:SetAttribute("StateAt", now)
	if state ~= "roam" then
		npc.humanoid:MoveTo(npc.root.Position)
	end
end

local function setMode(npc: Npc, mode: string)
	if npc.mode ~= mode then
		npc.mode = mode
		npc.model:SetAttribute("Mood", if mode == "flee" or mode == "retreat" then "flee" elseif mode == "wander" then "calm" else "stalk")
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

local function pickTarget(npc: Npc): Player?
	local best, bestDistance = nil, math.huge
	local centre = denCentre(npc.den)
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root == nil or flat(root.Position - centre).Magnitude > DENS[npc.den].radius + LEASH then
			continue
		end
		local distance = flat(root.Position - npc.root.Position).Magnitude
		if player == npc.target then
			distance *= 0.8
		end
		if distance < npc.kind.aggro and distance < bestDistance then
			best, bestDistance = player, distance
		end
	end
	return best
end

local function rallied(npc: Npc, now: number): boolean
	return now < npc.rallyUntil
end

local function damageOf(npc: Npc, now: number, base: number): number
	return base * (if rallied(npc, now) then Canine.HOWL.damage else 1)
end

local function speedOf(npc: Npc, now: number, base: number): number
	return base * (if rallied(npc, now) then Canine.HOWL.speed else 1)
end

local function moveTo(npc: Npc, now: number, goal: Vector3, speed: number)
	npc.goal = inDen(npc.den, goal, LEASH)
	npc.walkSpeed = speedOf(npc, now, speed)
	npc.humanoid.WalkSpeed = npc.walkSpeed
	npc.humanoid:MoveTo(npc.goal :: Vector3)
end

-- Is another of the same den going in already (darting, biting, pouncing)?
local function packDarting(npc: Npc): boolean
	for _, other in npcs do
		if other ~= npc and other.den == npc.den and other.state ~= "down" and other.state ~= "gone"
			and (other.mode == "dart" or other.state == "bite" or other.state == "pounce") then
			return true
		end
	end
	return false
end

-- Thinking ----------------------------------------------------------------

local function thinkCoyote(npc: Npc, now: number, targetRoot: BasePart)
	local kind = npc.kind
	local position = npc.root.Position
	local toward = flat(targetRoot.Position - position)
	local distance = toward.Magnitude
	local s = kind.scale

	if npc.record.health < npc.record.maxHealth * FLEE_AT then
		setMode(npc, "flee")
		moveTo(npc, now, position - (if distance > 1e-3 then toward.Unit else Vector3.new(0, 0, 1)) * 14, kind.speed)
		return
	end
	if npc.mode == "retreat" and now < npc.modeUntil then
		return
	end
	if npc.mode == "dart" then
		if distance <= kind.biteReach and now >= npc.nextBite then
			npc.nextBite = now + NpcStatus.cooldown(npc.model, kind.bite.done + between(BITE_GAP))
			setState(npc, "bite", now)
			return
		end
		if now > npc.modeUntil then
			setMode(npc, "circle")
		else
			moveTo(npc, now, targetRoot.Position, kind.speed * 1.15)
			return
		end
	end
	if now >= npc.nextDart and not packDarting(npc) then
		setMode(npc, "dart")
		npc.modeUntil = now + 2.5
		npc.nextDart = now + NpcStatus.cooldown(npc.model, between(DART_GAP) + 2.5)
		moveTo(npc, now, targetRoot.Position, kind.speed * 1.15)
		return
	end
	-- Circle: run round the target, a CIRCLE away.
	setMode(npc, "circle")
	npc.angle += 0.55
	local spot = targetRoot.Position + Vector3.new(math.cos(npc.angle), 0, math.sin(npc.angle)) * CIRCLE * s / 0.7
	moveTo(npc, now, spot, kind.speed * 0.8)
end

-- Latching ----------------------------------------------------------------

-- A player's speed while wolves hang on them: LATCH.slow for one, less for
-- more. One hold for the whole pack, so the count sets its strength.
local function updateSlow(player: Player)
	local count = 0
	for _, other in npcs do
		if other.state == "latch" and other.latched == player then
			count += 1
		end
	end
	if count == 0 then
		services.StatusEffects.release(player, "Slow", LATCH_HOLD)
	else
		services.StatusEffects.hold(player, "Slow", LATCH_HOLD, if count == 1 then Canine.LATCH.slow else Canine.LATCH.slow * PACK_LATCH)
	end
end

local function latchOn(npc: Npc, now: number, player: Player)
	local root = livingRoot(player)
	local character = player.Character
	if root == nil or character == nil then
		return
	end
	local kind = npc.kind
	npc.push.Enabled = false
	npc.root.AssemblyLinearVelocity = Vector3.zero
	local away = flat(npc.root.Position - root.Position)
	away = if away.Magnitude > 1e-3 then away.Unit else -flat(npc.root.CFrame.LookVector).Unit
	npc.latched = player
	npc.latchSide = root.CFrame:VectorToObjectSpace(away)
	npc.latchTick = now + NpcStatus.cooldown(npc.model, kind.latch.tick)
	npc.latchDash = character:GetAttribute("DashStart")
	npc.latchRoll = character:GetAttribute("RollStart")
	-- Carried along by the server (anchored, out of the player's way).
	NpcTurn.release(npc.root)
	npc.root.Anchored = true
	npc.root.CanCollide = false
	hurt(player, damageOf(npc, now, kind.pounceDamage or 0))
	npc.model:SetAttribute("LatchOn", player.UserId)
	npc.model:SetAttribute("LatchSide", npc.latchSide)
	setState(npc, "latch", now)
	updateSlow(player)
end

function endLatch(npc: Npc)
	local player = npc.latched
	npc.latched = nil
	npc.jawsAt = nil
	npc.model:SetAttribute("LatchOn", nil)
	npc.model:SetAttribute("LatchSide", nil)
	npc.root.Anchored = false
	npc.root.CanCollide = true
	npc.root.AssemblyLinearVelocity = Vector3.zero
	NpcTurn.snap(npc.root)
	if player then
		npc.state = "" -- (so it no longer counts)
		updateSlow(player)
	end
end

-- Where a pounce lands: a few studs past where the target will be when it
-- comes down (`untilLand` seconds from now), so they are in its path and the
-- jaws meet them in flight.
local function aimPounce(npc: Npc, targetRoot: BasePart, untilLand: number)
	local kind = npc.kind
	local position = npc.root.Position
	local lead = flat(targetRoot.AssemblyLinearVelocity) * untilLand
	if lead.Magnitude > LEAD_MAX * kind.scale then
		lead = lead.Unit * LEAD_MAX * kind.scale
	end
	local aim = flat(targetRoot.Position + lead - position)
	local reach = math.clamp(aim.Magnitude + kind.pounce.past, kind.pounce.min, kind.pounce.max)
	local spot = position + (if aim.Magnitude > 1e-3 then aim.Unit else flat(npc.root.CFrame.LookVector).Unit) * reach
	local landing = Vector3.new(spot.X, groundAt(spot, denCentre(npc.den).Y), spot.Z)
	if npc.landing == nil or (npc.landing - landing).Magnitude > 0.25 then
		npc.landing = landing
		npc.model:SetAttribute("PounceTo", landing)
	end
end

-- Lunge: a pounce past the target, biting at leg height.
local function lunge(npc: Npc, now: number, targetRoot: BasePart)
	local kind = npc.kind
	npc.nextPounce = now + NpcStatus.cooldown(npc.model, kind.pounce.done + between(POUNCE_GAP))
	npc.nextBite = math.max(npc.nextBite, now + kind.pounce.done)
	npc.landing = nil
	npc.skid = nil
	aimPounce(npc, targetRoot, kind.pounce.land)
	setState(npc, "pounce", now)
end

-- After a bite or a landing: peel away to one side, nose first (it used to
-- walk backwards facing the target, user 2026-12-02), then circle.
local function backOff(npc: Npc, now: number)
	setMode(npc, "backoff")
	npc.modeUntil = now + BACKOFF_FOR
	npc.nextDart = math.max(npc.nextDart, now + NpcStatus.cooldown(npc.model, BACKOFF_FOR + between(ATTACK_GAP)))
	local targetRoot = npc.target and livingRoot(npc.target :: Player)
	if targetRoot then
		local away = flat(npc.root.Position - targetRoot.Position)
		away = if away.Magnitude > 1e-3 then away.Unit else -flat(npc.root.CFrame.LookVector).Unit
		local side = if math.floor(npc.angle) % 2 == 0 then 1 else -1
		away = CFrame.fromAxisAngle(Vector3.yAxis, side * PEEL):VectorToWorldSpace(away)
		moveTo(npc, now, targetRoot.Position + away * HOLD * npc.kind.scale, npc.kind.speed * 0.75)
	end
end

local function thinkWolf(npc: Npc, now: number, targetRoot: BasePart)
	local kind = npc.kind
	local s = kind.scale
	local position = npc.root.Position
	local toward = flat(targetRoot.Position - position)
	local distance = toward.Magnitude
	if kind.howls and now >= npc.nextHowl then
		npc.nextHowl = now + NpcStatus.cooldown(npc.model, between(HOWL_GAP))
		setState(npc, "howl", now)
		return
	end
	if npc.mode == "backoff" and now < npc.modeUntil then
		return
	end
	-- Darting in: bite as soon as it is in reach.
	if npc.mode == "dart" then
		if distance <= kind.biteReach and now >= npc.nextBite then
			npc.nextBite = now + NpcStatus.cooldown(npc.model, kind.bite.done + between(BITE_GAP))
			setState(npc, "bite", now)
			return
		end
		if distance > LUNGE_FROM * s and kind.pounceDamage and distance <= kind.pounce.max - kind.pounce.past and now >= npc.nextPounce then
			lunge(npc, now, targetRoot) -- it got away mid-dart: lunge after it
			return
		end
		if now < npc.modeUntil then
			moveTo(npc, now, targetRoot.Position, kind.speed * 1.15)
			return
		end
		setMode(npc, "hold")
	end
	-- Too far: lunge in if it can, or run in.
	if distance > LUNGE_FROM * s then
		if kind.pounceDamage and distance <= kind.pounce.max - kind.pounce.past and now >= npc.nextPounce and not packDarting(npc) then
			lunge(npc, now, targetRoot)
			return
		end
		setMode(npc, "stalk")
		moveTo(npc, now, targetRoot.Position - toward.Unit * HOLD * s, kind.speed)
		return
	end
	-- Its turn: dart in for a bite.
	if now >= npc.nextDart and not packDarting(npc) then
		setMode(npc, "dart")
		npc.modeUntil = now + DART_FOR
		npc.nextDart = now + NpcStatus.cooldown(npc.model, DART_FOR + between(ATTACK_GAP))
		moveTo(npc, now, targetRoot.Position, kind.speed * 1.15)
		return
	end
	-- Hold: trot round the target at HOLD.
	setMode(npc, "hold")
	-- (half the pack circles one way, half the other)
	local around = math.atan2(-toward.Z, -toward.X) + 0.35 * (if math.floor(npc.angle) % 2 == 0 then 1 else -1)
	local spot = targetRoot.Position + Vector3.new(math.cos(around), 0, math.sin(around)) * HOLD * s
	moveTo(npc, now, spot, kind.speed * 0.55)
end

local function think(npc: Npc, now: number)
	if npc.state ~= "roam" then
		return
	end
	local kind = npc.kind
	npc.target = pickTarget(npc)
	local targetRoot = npc.target and livingRoot(npc.target :: Player)
	if targetRoot == nil then
		if npc.mode == "flee" and now - npc.calmSince < CALM then
			return
		end
		setMode(npc, "wander")
		if now - npc.calmSince > CALM and npc.record.health < npc.record.maxHealth then
			services.Entities.restore(npc.record)
		end
		if npc.goal == nil or flat((npc.goal :: Vector3) - npc.root.Position).Magnitude < 2 then
			npc.goal = randomDenSpot(npc.den, 0.85)
		end
		npc.walkSpeed = kind.wander
		npc.humanoid.WalkSpeed = kind.wander
		npc.humanoid:MoveTo(npc.goal :: Vector3)
		return
	end
	npc.calmSince = now
	if kind.style == "coyote" then
		thinkCoyote(npc, now, targetRoot)
	else
		thinkWolf(npc, now, targetRoot)
	end
end

-- Every frame -------------------------------------------------------------

local function turnToward(npc: Npc, want: Vector3, rate: number, dt: number)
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
		-- Moving, it faces the way it is going, whatever it is doing; stopped
		-- with a target, it faces the target. (It faced the target while it
		-- backed off, circled and darted, so it walked backwards and sideways:
		-- user 2026-12-02 "unless they are leaping, they dont face the
		-- direction they are walking".)
		-- (MoveDirection reads zero on the server here: the walk target says
		-- where it is going)
		local going = NpcTurn.heading(npc.humanoid, npc.root)
		local facing = if going.Magnitude > 1e-3 then going elseif toTarget and npc.mode ~= "wander" then toTarget else Vector3.zero
		turnToward(npc, facing, if npc.mode == "wander" then TURN_RATE else TURN_RATE * 1.5, dt)
		-- Going somewhere it is not facing: turn first, then go (at full
		-- speed it slid sideways or backwards while it turned).
		local heading = flat(npc.root.CFrame.LookVector)
		if heading.Magnitude > 1e-3 and going.Magnitude > 1e-3 then
			local lined = heading.Unit:Dot(going.Unit) -- 1 facing it .. -1 facing away
			npc.humanoid.WalkSpeed = npc.walkSpeed * math.clamp((lined - 0.2) / 0.7, 0.1, 1)
		elseif npc.humanoid.WalkSpeed ~= npc.walkSpeed then
			npc.humanoid.WalkSpeed = npc.walkSpeed
		end
	elseif npc.state == "bite" then
		local b = kind.bite
		if toTarget and t < b.turnUntil then
			turnToward(npc, toTarget, TURN_RATE * 2, dt)
		end
		if t >= b.hit and not npc.struck then
			npc.struck = true
			for _, player in playersNear(Canine.bitePoint(npc.root.CFrame, kind), b.radius) do
				hurt(player, damageOf(npc, now, kind.biteDamage))
			end
		end
		if t >= b.done then
			if kind.style == "wolf" then
				setState(npc, "roam", now)
				backOff(npc, now)
				return
			end
			if kind.style == "coyote" then
				-- Run back out to the circle.
				setMode(npc, "retreat")
				npc.modeUntil = now + 1.1
				if targetRoot then
					local away = flat(npc.root.Position - targetRoot.Position)
					away = if away.Magnitude > 1e-3 then away.Unit else Vector3.new(0, 0, 1)
					moveTo(npc, now, targetRoot.Position + away * CIRCLE * kind.scale / 0.7, kind.speed)
				end
			end
			setState(npc, "roam", now)
		end
	elseif npc.state == "pounce" then
		local p = kind.pounce
		local targetRoot = npc.target and livingRoot(npc.target :: Player)
		-- Crouched: it keeps its eyes on them, re-aiming (the red circle follows).
		if npc.landing and targetRoot and t < p.turnUntil then
			aimPounce(npc, targetRoot, p.land - t)
		end
		local landing = npc.landing
		if landing and t < p.turnUntil then
			turnToward(npc, landing - npc.root.Position, TURN_RATE * 2, dt)
		end
		if landing and t >= p.launch and t < p.land then
			if not npc.push.Enabled then
				local from = npc.root.Position
				local across = flat(landing - from)
				npc.skid = across / p.flight * p.keep
				npc.push.VectorVelocity = across / p.flight
				npc.push.Enabled = true
				npc.humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
				local rise = 0.5 * Workspace.Gravity * p.flight + (landing.Y + kind.rootY - from.Y) / p.flight
				npc.root.AssemblyLinearVelocity = Vector3.new(npc.push.VectorVelocity.X, rise, npc.push.VectorVelocity.Z)
			end
		elseif npc.skid and t >= p.land and t < p.land + p.slide then
			-- Missed: it skids on, easing to a stop, and swings round to face them.
			local u = (t - p.land) / p.slide
			npc.push.VectorVelocity = (npc.skid :: Vector3) * (1 - u) * (1 - u)
			npc.push.Enabled = true
			if targetRoot then
				turnToward(npc, targetRoot.Position - npc.root.Position, SKID_TURN, dt)
			end
		elseif npc.push.Enabled then
			npc.push.Enabled = false
			npc.skid = nil
			npc.root.AssemblyLinearVelocity = Vector3.new(0, npc.root.AssemblyLinearVelocity.Y, 0)
		elseif t >= p.land and targetRoot then
			turnToward(npc, targetRoot.Position - npc.root.Position, SKID_TURN * 0.6, dt)
		end
		-- In flight: its jaws meeting a player (anywhere along their path
		-- since the last frame) clamp onto their leg.
		if landing and t >= p.launch and t < p.land + 0.1 and not npc.struck and kind.latchDamage then
			local jaws = Canine.bitePoint(npc.root.CFrame, kind)
			local from = npc.jawsAt or jaws
			npc.jawsAt = jaws
			for step = 0, 3 do
				local victims = playersNear(from:Lerp(jaws, step / 3), p.radius * 0.75)
				if victims[1] then
					npc.struck = true
					npc.landing = nil
					npc.skid = nil
					npc.model:SetAttribute("PounceTo", nil)
					latchOn(npc, now, victims[1])
					return
				end
			end
		end
		if t >= p.land and not npc.struck then
			npc.struck = true
			-- the jaws, at leg height, just ahead of where it lands
			for _, player in playersNear(Canine.bitePoint(npc.root.CFrame, kind), p.radius) do
				hurt(player, damageOf(npc, now, kind.pounceDamage or 0))
			end
		end
		if t >= p.done then
			npc.landing = nil
			npc.skid = nil
			npc.jawsAt = nil
			npc.model:SetAttribute("PounceTo", nil)
			setState(npc, "roam", now)
			backOff(npc, now)
		end
	elseif npc.state == "latch" then
		local player = npc.latched
		local root = player and livingRoot(player)
		local character = player and player.Character
		local free = root == nil or character == nil
			or t >= kind.latch.hold
			or character:GetAttribute("DashStart") ~= npc.latchDash
			or character:GetAttribute("RollStart") ~= npc.latchRoll
		if free or root == nil then
			setState(npc, "roam", now)
			backOff(npc, now)
			return
		end
		-- Hanging off their leg: it goes where they go.
		local base = Canine.latchBase(root.CFrame, npc.latchSide, kind, groundAt(root.Position, denCentre(npc.den).Y))
		npc.root.CFrame = base * CFrame.new(0, kind.rootY, 0)
		if now >= npc.latchTick then
			npc.latchTick = now + NpcStatus.cooldown(npc.model, kind.latch.tick)
			hurt(player :: Player, damageOf(npc, now, kind.latchDamage or 0))
		end
	elseif npc.state == "howl" then
		if t >= kind.howl.rally and not npc.struck then
			npc.struck = true
			for _, other in npcs do
				if other.kind.style == "wolf" and other.state ~= "down" and other.state ~= "gone"
					and (other.root.Position - npc.root.Position).Magnitude <= Canine.HOWL.radius then
					other.rallyUntil = now + Canine.HOWL.lasts
					other.model:SetAttribute("Rally", other.rallyUntil)
				end
			end
		end
		if t >= kind.howl.done then
			setState(npc, "roam", now)
		end
	end
end

-- A stun lands: the move under way stops and no hit of it lands.
local function interrupt(npc: Npc, now: number)
	if npc.state == "pounce" then
		npc.landing = nil
		npc.jawsAt = nil
		npc.model:SetAttribute("PounceTo", nil)
	end
	if npc.mode == "dart" then
		-- (a dart left on would keep the rest of the pack waiting its turn)
		setMode(npc, if npc.kind.style == "coyote" then "circle" else "hold")
	end
	setState(npc, "roam", now) -- lets go of a latch (and its Slow) and of a pounce's push
end

-- Spawning ----------------------------------------------------------------

local function standAt(npc: Npc, point: Vector3)
	local spot = Vector3.new(point.X, groundAt(point, denCentre(npc.den).Y) + npc.kind.rootY, point.Z)
	local angle = roll:NextNumber(0, 2 * math.pi)
	npc.model:PivotTo(CFrame.lookAt(spot, spot + Vector3.new(math.cos(angle), 0, math.sin(angle))))
	NpcTurn.snap(npc.root)
	npc.root.AssemblyLinearVelocity = Vector3.zero
	-- The server steers it (turns the root itself every frame), so the server
	-- must own its physics. Left alone, Roblox hands a monster to the nearest
	-- player's device, the server's turns are overwritten, and it walks on
	-- facing the old way: backwards or sideways (user 2026-12-01: "when the
	-- wolves are idle they walk backwards").
	NpcOwnership.claim(npc.root)
end

local function makePush(root: BasePart): LinearVelocity
	local attachment = Instance.new("Attachment")
	attachment.Name = "PounceAttachment"
	attachment.Parent = root
	local push = Instance.new("LinearVelocity")
	push.Name = "PouncePush"
	push.Attachment0 = attachment
	push.RelativeTo = Enum.ActuatorRelativeTo.World
	push.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	push.ForceLimitsEnabled = true
	push.ForceLimitMode = Enum.ForceLimitMode.PerAxis
	push.MaxAxesForce = Vector3.new(1e6, 0, 1e6)
	push.Enabled = false
	push.Parent = root
	return push
end

local function build(variant: string, den: string, index: number)
	local kind = Canine.kind(variant)
	local row = NpcTypes[kind.npcType]
	local model = Instance.new("Model")
	model.Name = if variant == "DireWolf" then row.name else `{row.name} {index}`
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

	local head = Instance.new("Part") -- the health bar's anchor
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
		den = den,
		model = model,
		humanoid = humanoid,
		root = root,
		push = makePush(root),
		record = nil,
		state = "roam",
		stateAt = now,
		target = nil,
		mode = "",
		modeUntil = 0,
		goal = nil,
		angle = index * 2 * math.pi / 4,
		nextBite = now,
		nextDart = now + between(DART_GAP),
		nextPounce = now + between(POUNCE_GAP) * 0.5,
		nextHowl = now + between(HOWL_GAP) * 0.5,
		nextThink = now + roll:NextNumber(0, THINK),
		calmSince = now,
		struck = false,
		landing = nil,
		rallyUntil = 0,
		walkSpeed = kind.wander,
		jawsAt = nil,
		latched = nil,
		latchSide = Vector3.zero,
		latchTick = 0,
		latchDash = nil,
		latchRoll = nil,
		status = NpcStatus.new(),
	}
	setMode(npc, "wander")
	standAt(npc, randomDenSpot(den, 0.6))
	setState(npc, "roam", now)

	npc.record = services.Entities.add(model, {
		type = kind.npcType,
		maxHealth = row.health,
		shapes = kind.hitboxes,
		onDeath = function(record)
			npc.target = nil
			npc.push.Enabled = false
			npc.landing = nil
			model:SetAttribute("PounceTo", nil)
			setState(npc, "down", clock())
			services.Entities.setTargetable(record, false)
			task.wait(DOWN_FOR)
			setState(npc, "gone", clock())
			root.CanCollide = false
			task.wait(kind.respawn)
			standAt(npc, randomDenSpot(den, 0.6))
			services.Entities.restore(record)
			npc.goal = nil
			npc.calmSince = clock()
			setMode(npc, "wander")
			root.CanCollide = true
			services.Entities.setTargetable(record, true)
			setState(npc, "roam", clock())
		end,
	})
	if npc.record == nil then
		model:Destroy()
		return
	end
	CollectionService:AddTag(model, Canine.TAG)
	table.insert(npcs, npc)
end

local function buildDen(den: string)
	local centre = denCentre(den)
	local info = DENS[den]
	local patch = Instance.new("Part")
	patch.Name = den .. "Den"
	patch.Shape = Enum.PartType.Cylinder
	patch.Size = Vector3.new(0.2, info.radius * 2 + 8, info.radius * 2 + 8)
	patch.CFrame = CFrame.new(centre.X, groundAt(centre, centre.Y) + 0.1, centre.Z) * CFrame.Angles(0, 0, math.pi / 2)
	patch.Color = info.color
	patch.Material = Enum.Material.SmoothPlastic
	patch.Anchored = true
	patch.CanCollide = false
	patch.CanQuery = false
	patch.CanTouch = false
	patch.Parent = folder
end

function Canines.init(registry)
	services = registry
end

function Canines.start()
	folder = Instance.new("Folder")
	folder.Name = "Canines"
	folder.Parent = Workspace
	for den, info in DENS do
		denCentres[den] = HomeGround.centre(info.home)
		buildDen(den)
	end
	for index = 1, COYOTES do
		build("Coyote", "coyote", index)
	end
	build("DireWolf", "direWolf", 1)
	for index = 1, WOLVES do
		build("Wolf", "wolf", index)
	end

	RunService.Heartbeat:Connect(function(dt)
		local now = clock()
		for _, npc in npcs do
			if npc.state == "down" or npc.state == "gone" or npc.model.Parent == nil then
				continue
			end
			local stunned, landed = NpcStatus.step(npc.status, npc.model, npc.root, npc.push)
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

return Canines
