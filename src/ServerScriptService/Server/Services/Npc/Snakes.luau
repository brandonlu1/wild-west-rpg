--[[
	Snakes (server)
	A snake pit: rattlesnakes and a Giant Rattlesnake (user, 2026-12-01:
	"lets make a rattle snake monster. it will slither and will try to lunge
	and bite the player if they get too close. its melee attack will be a
	bite animation, and its special attack will be it lunges forwards and
	tries to bite ... two variants, regular and boss snake").

	One pit, at the Snakes home on the world map (Shared.Tables.WorldMap
	Homes): REGULARS rattlesnakes and one Giant Rattlesnake.

	Summoned snakes: the snake boss's brood (Server SnakeBoss) calls
	summon(at, home, radius) for a rattlesnake standing at `at` that lives in
	a circle of `radius` round `home` instead of the pit. It fights at once,
	going for any player within its leash however far off, and it is gone for
	good once knocked out (it never respawns). alive(model) says whether a
	snake is still up (not knocked out); dismiss(model) takes one away now.
	Every snake keeps its own home, homeRadius and leash: the pit's numbers
	for the pit snakes.

	What a snake does (think() picks, THINK seconds apart; frame() runs the
	timings):
	  Slither  nobody near: winds about the pit, lying coiled a while at
	           each spot it reaches (devices draw it coiled whenever it is
	           still: its idle pose, user 2026-12-01). A player within its aggro
	           range: it turns to face them (devices draw it rearing up and
	           rattling) and slithers in until it can strike
	  Bite     a player within biteReach: rears back and snaps; whoever is
	           within the bite's radius of its bite point takes biteDamage
	  Lunge    a player between lungeMin and lungeMax, now and then: coils
	           back while it lines up (a strip on the ground shows the path),
	           then its body shoots out `distance` studs with its jaws open
	           (a strike: the snake itself stays where it is); anyone its
	           head passes within hitRadius of takes lungeDamage (once). It
	           lies stretched out a moment, then draws back: the opening
	  Spit     a player between spitMin and spitMax when it can't lunge
	           (too far, or the lunge is resting): rears up while a disc
	           follows the player, the disc stops, and a glob of venom lands
	           on it after a flight: spitDamage to whoever is in the splash,
	           then a puddle that burns puddleDamage every tick for anyone
	           standing in it (user 2026-12-01)
	  Calm     no fight for CALM seconds: back to full health

	Kinds, timings and hit points are Shared.Monsters.Snake; devices draw it
	from the same numbers (Client SnakeRenderer). The server's model is an
	invisible hull with a Humanoid, the hitboxes, and the attributes clients
	read: Variant, State, StateAt (workspace:GetServerTimeNow()), Alert (a
	player is near).

	Status effects (Shared.Util.NpcStatus): stunned, it holds still and its
	bite, lunge or spit under way stops; slowed, it slithers slower and
	strikes less often.

	Players take damage through DamageChain.hurtPlayer (their armor turns
	part); a ForceField blocks it. Each strike (bite or lunge) also leaves
	STRIKE_POISON stacks of Poison (design p4: the rattlesnake's poison bite).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)
local Snake = require(ReplicatedStorage.Shared.Monsters.Snake)
local HomeGround = require(ReplicatedStorage.Shared.Util.HomeGround)
local NpcOwnership = require(ReplicatedStorage.Shared.Util.NpcOwnership)
local NpcStatus = require(ReplicatedStorage.Shared.Util.NpcStatus)
local NpcTurn = require(ReplicatedStorage.Shared.Util.NpcTurn)

local Snakes = {}

Snakes.Needs = { "Entities", "PlayerHitboxes", "DamageChain", "StatusEffects" }

local REGULARS = 3
local HOME = "Snakes" -- the pit's home in WorldMap.Homes
local PIT_RADIUS = 32
local LEASH_BEYOND = 26 -- it lets go of a player this far outside its home circle
local LEASH = PIT_RADIUS + LEASH_BEYOND -- the pit snakes': this far from the pit's centre
local TURN_RATE = 3.5
local TURN_FAST = 7
local BITE_GAP = { 0.6, 1.2 }
local LUNGE_GAP = { 3.5, 6 }
local SPIT_GAP = { 4, 7 }
local STRIKE_POISON = 1 -- Poison stacks each bite or lunge leaves (StatusEffects)
local REST = { 6, 12 } -- seconds it lies coiled at each spot it wanders to
local CALM = 8
local THINK = 1 / 8
local DOWN_FOR = 2.5
-- Ground rays start this far above a snake's home floor (or the point, if
-- higher): never under the ground, even where the pad's edge rises.
local GROUND_CAST_ABOVE = 60
local GROUND_CAST_DEPTH = 300

type Npc = {
	kind: Snake.Kind,
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	record: any,
	state: string,
	stateAt: number,
	target: Player?,
	goal: Vector3?,
	nextBite: number,
	nextLunge: number,
	nextSpit: number,
	restUntil: number, -- no target: lies still (coiled) until then
	walkSpeed: number, -- the speed it was told to move at (frame() holds it back while it turns)
	spitTo: Vector3?, -- where the glob will land (on the ground)
	nextThink: number,
	calmSince: number,
	struck: boolean, -- this bite's damage is dealt
	hit: { [Player]: boolean }, -- who this lunge has bitten
	home: Vector3, -- the centre of the circle it lives in, on the ground
	homeRadius: number, -- it wanders within this of home
	leash: number, -- it lets go of a player this far from home
	aggro: number, -- it notices a player this close to itself
	summoned: boolean, -- called into a fight (the boss's brood): never respawns
	status: NpcStatus.State, -- how it obeys a stun or slow
}

-- Where a new snake lives and how it starts.
type Options = {
	label: string?, -- after its NpcTypes name ("2", "(brood)"); nil: the name alone
	home: Vector3, -- on the ground: its Y is the floor ground rays start above
	homeRadius: number,
	leash: number,
	at: Vector3?, -- where it first stands; nil: a random spot near home
	summoned: boolean,
}

local services
local pitCentre: Vector3 -- on the ground, set in start()
local folder: Folder
local npcs: { Npc } = {}
-- Every snake in play, by its model (summon/alive/dismiss look them up here).
-- A snake taken out for good leaves this map and `npcs`.
local byModel: { [Model]: Npc } = {}
-- Venom puddles: they outlast the spit (and the snake being knocked out).
type Puddle = { at: Vector3, radius: number, damage: number, dries: number, nextTick: number, tick: number }
local puddles: { Puddle } = {}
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

-- The ground under `point`, for a snake whose home floor is at `floorY`.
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

-- `point`, pulled back to within `radius` of the snake's home (flat).
local function inHome(npc: Npc, point: Vector3, radius: number): Vector3
	local offset = flat(point - npc.home)
	if offset.Magnitude <= radius then
		return point
	end
	local edge = npc.home + offset.Unit * radius
	return Vector3.new(edge.X, point.Y, edge.Z)
end

-- A random spot within `radius` of the snake's home (at home's height).
local function homeSpot(npc: Npc, radius: number): Vector3
	local angle = roll:NextNumber(0, 2 * math.pi)
	local reach = radius * math.sqrt(roll:NextNumber())
	return npc.home + Vector3.new(math.cos(angle) * reach, 0, math.sin(angle) * reach)
end

local function setState(npc: Npc, state: string, now: number)
	npc.state = state
	npc.stateAt = now
	npc.struck = false
	npc.hit = {}
	npc.model:SetAttribute("State", state)
	npc.model:SetAttribute("StateAt", now)
	if state ~= "spit" and npc.spitTo then
		npc.spitTo = nil
		npc.model:SetAttribute("SpitTo", nil)
	end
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

-- A fanged strike: the blow, and the venom after it.
local function strike(player: Player, amount: number)
	hurt(player, amount)
	services.StatusEffects.apply(player, "Poison", { stacks = STRIKE_POISON })
end

local function pickTarget(npc: Npc): Player?
	local best, bestDistance = nil, math.huge
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root == nil or flat(root.Position - npc.home).Magnitude > npc.leash then
			continue
		end
		local distance = flat(root.Position - npc.root.Position).Magnitude
		if player == npc.target then
			distance *= 0.8
		end
		if distance < npc.aggro and distance < bestDistance then
			best, bestDistance = player, distance
		end
	end
	return best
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

-- Thinking ----------------------------------------------------------------

-- The spit lands on the ground under the target, no further than it reaches.
local function aimSpit(npc: Npc, targetRoot: BasePart)
	local from = npc.root.Position
	local offset = flat(targetRoot.Position - from)
	if offset.Magnitude > npc.kind.spitMax then
		offset = offset.Unit * npc.kind.spitMax
	end
	local point = from + offset
	point = Vector3.new(point.X, groundAt(point, npc.home.Y), point.Z)
	local before = npc.spitTo
	if before == nil or (before - point).Magnitude > 0.3 then
		npc.spitTo = point
		npc.model:SetAttribute("SpitTo", point)
	end
end

local function think(npc: Npc, now: number)
	if npc.state ~= "roam" then
		return
	end
	local kind = npc.kind
	npc.target = pickTarget(npc)
	local targetRoot = npc.target and livingRoot(npc.target :: Player)
	npc.model:SetAttribute("Alert", targetRoot ~= nil)
	local position = npc.root.Position

	if targetRoot == nil then
		if now - npc.calmSince > CALM and npc.record.health < npc.record.maxHealth then
			services.Entities.restore(npc.record)
		end
		if npc.goal and flat((npc.goal :: Vector3) - position).Magnitude < 2 then
			npc.goal = nil
			npc.restUntil = now + between(REST)
		end
		if npc.goal == nil then
			if now < npc.restUntil then
				npc.humanoid:MoveTo(position)
				return
			end
			npc.goal = homeSpot(npc, npc.homeRadius - 4)
		end
		npc.walkSpeed = kind.wander
		npc.humanoid:MoveTo(npc.goal :: Vector3)
		return
	end

	npc.calmSince = now
	local distance = flat(targetRoot.Position - position).Magnitude
	if distance <= kind.biteReach and now >= npc.nextBite then
		npc.nextBite = now + NpcStatus.cooldown(npc.model, kind.bite.done + between(BITE_GAP))
		setState(npc, "bite", now)
		return
	end
	if distance >= kind.lungeMin and distance <= kind.lungeMax and now >= npc.nextLunge then
		npc.nextLunge = now + NpcStatus.cooldown(npc.model, kind.lunge.done + between(LUNGE_GAP))
		npc.nextBite = math.max(npc.nextBite, now + kind.lunge.done)
		setState(npc, "lunge", now)
		return
	end
	if kind.spits and distance >= kind.spitMin and distance <= kind.spitMax and now >= npc.nextSpit then
		npc.nextSpit = now + NpcStatus.cooldown(npc.model, kind.spit.done + between(SPIT_GAP))
		npc.nextLunge = math.max(npc.nextLunge, now + kind.spit.done + 0.8)
		npc.nextBite = math.max(npc.nextBite, now + kind.spit.done)
		setState(npc, "spit", now)
		aimSpit(npc, targetRoot)
		return
	end
	-- Slither in, stopping a little short of the target.
	local away = flat(position - targetRoot.Position)
	away = if away.Magnitude > 1e-3 then away.Unit else Vector3.new(0, 0, 1)
	npc.goal = inHome(npc, targetRoot.Position + away * kind.biteReach * 0.6, npc.leash)
	npc.walkSpeed = kind.speed
	npc.humanoid:MoveTo(npc.goal :: Vector3)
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
		-- Slithering, it faces the way it goes (it used to face the target
		-- while sliding sideways, and wandering it never turned at all:
		-- MoveDirection reads zero on the server here). Still, it faces the
		-- target if it has one.
		local going = NpcTurn.heading(npc.humanoid, npc.root)
		-- (a big snake turns slower: the Giant's raised head swept round too fast)
		turnToward(npc, if going.Magnitude > 1e-3 then going else toTarget, TURN_RATE / math.sqrt(kind.scale), dt)
		-- Turn first, then go: setting off at full speed toward a spot
		-- behind it, it slid sideways while it turned and the Giant's raised
		-- head whipped round at 14 studs/s (user 2026-12-02: "the head
		-- doesn't update and glitches, and the animations are not smooth").
		local heading = flat(npc.root.CFrame.LookVector)
		local lined = if heading.Magnitude > 1e-3 and going.Magnitude > 1e-3 then heading.Unit:Dot(going.Unit) else 1
		local speed = npc.walkSpeed * math.clamp((lined - 0.3) / 0.6, 0, 1)
		if math.abs(npc.humanoid.WalkSpeed - speed) > 0.05 then
			npc.humanoid.WalkSpeed = speed
		end
	elseif npc.state == "bite" then
		local b = kind.bite
		if toTarget and t < b.turnUntil then
			turnToward(npc, toTarget, TURN_FAST, dt)
		end
		if t >= b.hit and not npc.struck then
			npc.struck = true
			for _, player in playersNear(Snake.bitePoint(npc.root.CFrame, kind), b.radius) do
				strike(player, kind.biteDamage)
			end
		end
		if t >= b.done then
			setState(npc, "roam", now)
		end
	elseif npc.state == "lunge" then
		local l = kind.lunge
		if t < l.turnUntil and toTarget then
			turnToward(npc, toTarget, TURN_FAST, dt)
		end
		-- The strike: the snake stays where it is and its body shoots out
		-- along the strip. The head is fast, so its path since the last
		-- frame is checked at a few points.
		if t >= l.launch and t - dt < l.land then
			for step = 0, 3 do
				local at = math.clamp(t - dt * step / 4, l.launch, l.land)
				for _, player in playersNear(Snake.lungeHead(npc.root.CFrame, kind, at), l.hitRadius) do
					if not npc.hit[player] then
						npc.hit[player] = true
						strike(player, kind.lungeDamage)
					end
				end
			end
		end
		if t >= l.done then
			setState(npc, "roam", now)
		end
	elseif npc.state == "spit" then
		local sp = kind.spit
		if t < sp.turnUntil and targetRoot and toTarget then
			turnToward(npc, toTarget, TURN_FAST, dt)
			aimSpit(npc, targetRoot)
		end
		local at = npc.spitTo
		if t >= sp.spit + sp.flight and not npc.struck and at then
			npc.struck = true
			for _, player in playersNear(at, sp.radius) do
				hurt(player, kind.spitDamage)
			end
			table.insert(puddles, { at = at, radius = sp.radius, damage = kind.puddleDamage, dries = now + sp.puddleFor, nextTick = now + sp.tick, tick = sp.tick })
			npc.model:SetAttribute("PuddleAt", at)
			npc.model:SetAttribute("PuddleUntil", now + sp.puddleFor)
		end
		if t >= sp.done then
			setState(npc, "roam", now)
		end
	end
end

-- Puddles burn whoever stands in them, a tick at a time, until they dry.
local function burnPuddles(now: number)
	for i = #puddles, 1, -1 do
		local puddle = puddles[i]
		if now >= puddle.dries then
			table.remove(puddles, i)
		elseif now >= puddle.nextTick then
			puddle.nextTick += puddle.tick
			for _, player in playersNear(puddle.at, puddle.radius) do
				services.DamageChain.hurtPlayer(player, puddle.damage, "venom")
			end
		end
	end
end

-- Spawning ----------------------------------------------------------------

local function standAt(npc: Npc, point: Vector3)
	local spot = Vector3.new(point.X, groundAt(point, npc.home.Y) + npc.kind.rootY, point.Z)
	local look = spot + Vector3.new(roll:NextNumber(-1, 1), 0, roll:NextNumber(-1, 1))
	if flat(look - spot).Magnitude < 1e-3 then
		look = spot + Vector3.new(0, 0, -1)
	end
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

-- Takes a snake out for good (a summoned one knocked out, or one dismissed):
-- its record and hitboxes, its model, and its place in the list. It never
-- runs inside the Heartbeat loop's walk of `npcs` (onDeath gets here after a
-- task.wait, dismiss comes from the boss), and the loop skips dead models.
local function drop(npc: Npc)
	if byModel[npc.model] ~= npc then
		return
	end
	byModel[npc.model] = nil
	local index = table.find(npcs, npc)
	if index then
		table.remove(npcs, index)
	end
	if npc.record then
		services.Entities.remove(npc.record)
	end
	npc.model:Destroy()
end

local function build(variant: string, options: Options): Npc?
	local kind = Snake.kind(variant)
	local row = NpcTypes[kind.npcType]
	local model = Instance.new("Model")
	model.Name = if options.label then `{row.name} {options.label}` else row.name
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
	local summoned = options.summoned
	local npc: Npc = {
		kind = kind,
		model = model,
		humanoid = humanoid,
		root = root,
		record = nil,
		state = "roam",
		stateAt = now,
		target = nil,
		goal = nil,
		nextBite = now,
		nextLunge = now + between(LUNGE_GAP) * 0.5,
		nextSpit = now + between(SPIT_GAP) * 0.5,
		-- A summoned snake is called to fight: it doesn't lie coiled first,
		-- and it looks for a target on the very next frame.
		restUntil = if summoned then now else now + between(REST) * 0.5,
		walkSpeed = kind.wander,
		spitTo = nil,
		nextThink = if summoned then now else now + roll:NextNumber(0, THINK),
		calmSince = now,
		struck = false,
		hit = {},
		home = options.home,
		homeRadius = options.homeRadius,
		leash = options.leash,
		-- Summoned, it goes for anyone within its leash however far off (the
		-- leash check in pickTarget is then the only limit).
		aggro = if summoned then math.huge else kind.aggro,
		summoned = summoned,
		status = NpcStatus.new(),
	}
	standAt(npc, options.at or homeSpot(npc, npc.homeRadius * 0.6))
	setState(npc, "roam", now)
	if summoned then
		model:SetAttribute("Alert", true) -- reared up from the start; think() keeps it honest
	end

	npc.record = services.Entities.add(model, {
		type = kind.npcType,
		maxHealth = row.health,
		shapes = kind.hitboxes,
		onDeath = function(record)
			npc.target = nil
			model:SetAttribute("Alert", false)
			setState(npc, "down", clock())
			services.Entities.setTargetable(record, false)
			task.wait(DOWN_FOR)
			if byModel[model] ~= npc then
				return -- dismissed while it lay knocked out
			end
			setState(npc, "gone", clock())
			root.CanCollide = false
			if npc.summoned then
				drop(npc) -- the brood never comes back
				return
			end
			task.wait(kind.respawn)
			if byModel[model] ~= npc then
				return
			end
			standAt(npc, homeSpot(npc, npc.homeRadius * 0.6))
			services.Entities.restore(record)
			npc.goal = nil
			npc.calmSince = clock()
			root.CanCollide = true
			services.Entities.setTargetable(record, true)
			setState(npc, "roam", clock())
		end,
	})
	if npc.record == nil then
		model:Destroy()
		return nil
	end
	CollectionService:AddTag(model, Snake.TAG)
	table.insert(npcs, npc)
	byModel[model] = npc
	return npc
end

-- A pit snake's options: it lives round the pit.
local function pitOptions(label: string?): Options
	return { label = label, home = pitCentre, homeRadius = PIT_RADIUS, leash = LEASH, summoned = false }
end

-- The pit floor: a patch of sand, so it can be found.
local function buildPit()
	local centre = pitCentre
	local patch = Instance.new("Part")
	patch.Name = "PitSand"
	patch.Shape = Enum.PartType.Cylinder
	patch.Size = Vector3.new(0.2, PIT_RADIUS * 2 + 8, PIT_RADIUS * 2 + 8)
	patch.CFrame = CFrame.new(centre.X, groundAt(centre, centre.Y) + 0.1, centre.Z) * CFrame.Angles(0, 0, math.pi / 2)
	patch.Color = Color3.fromRGB(206, 170, 118)
	patch.Material = Enum.Material.SmoothPlastic
	patch.Anchored = true
	patch.CanCollide = false
	patch.CanQuery = false
	patch.CanTouch = false
	patch.Parent = folder
end

function Snakes.init(registry)
	services = registry
end

function Snakes.start()
	folder = Instance.new("Folder")
	folder.Name = "Snakes"
	folder.Parent = Workspace
	pitCentre = HomeGround.centre(HOME)
	buildPit()
	build("Boss", pitOptions(nil))
	for index = 1, REGULARS do
		build("Regular", pitOptions(tostring(index)))
	end

	RunService.Heartbeat:Connect(function(dt)
		local now = clock()
		burnPuddles(now)
		for _, npc in npcs do
			if npc.state == "down" or npc.state == "gone" or npc.model.Parent == nil then
				continue
			end
			local stunned, landed = NpcStatus.step(npc.status, npc.model, npc.root, nil)
			if landed then
				setState(npc, "roam", now) -- a strike under way stops (its hit never lands)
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

-- Summoned snakes (the snake boss's brood) --------------------------------

-- A rattlesnake standing at `at` (on the ground there) that lives in a
-- circle of `radius` round `home` (on the ground) and fights at once.
-- Knocked out, it is gone for good. Nil if it couldn't be made (or before
-- start()).
function Snakes.summon(at: Vector3, home: Vector3, radius: number): Model?
	if folder == nil then
		return nil
	end
	local npc = build("Regular", {
		label = "(brood)",
		home = home,
		homeRadius = radius,
		leash = radius + LEASH_BEYOND,
		at = at,
		summoned = true,
	})
	return if npc then npc.model else nil
end

-- Whether `model` is a snake still in play and up (not knocked out).
function Snakes.alive(model: Model?): boolean
	local npc = if model then byModel[model] else nil
	if npc == nil or npc.model.Parent == nil or not npc.record.alive then
		return false
	end
	return npc.state ~= "down" and npc.state ~= "gone"
end

-- Takes a snake away now, whatever it is doing (the brood when the fight ends).
function Snakes.dismiss(model: Model?)
	local npc = if model then byModel[model] else nil
	if npc then
		drop(npc)
	end
end

return Snakes
