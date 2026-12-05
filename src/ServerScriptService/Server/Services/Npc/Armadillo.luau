--[[
	Armadillo (server)
	Ironsides, the third boss fight: what it does and what it hits. Moves,
	timings, armour and hitbox layout are Shared.Monsters.Armadillo; devices
	draw it from this model's attributes (Client ArmadilloRenderer).

	Architecture: NPCs move (server side), next to SnakeBoss and Judge.
	Flow: Heartbeat -> think (8 a second: wake, target, pick a move) and
	frame (every step: the move under way) -> hitboxes placed for its form.
	Network: attributes on its model only (State, StateAt, Alert, Enraged,
	Arena, Shot{i}/ShotAt{i}, Bounces/BounceAt, PoundAt/PoundFrom/Hop/HopAt,
	CrystalBroken{i}); bullets and hits go through Projectiles/DamageChain.

	Its arena is temporary sand with a ring of posts (Armadillo.ARENA; user,
	2026-12-04: "its okay to keep a temporary arena for it for now").
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Armadillo = require(ReplicatedStorage.Shared.Monsters.Armadillo)
local Movement = require(ReplicatedStorage.Shared.Movement)
local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)
local HomeGround = require(ReplicatedStorage.Shared.Util.HomeGround)
local NpcOwnership = require(ReplicatedStorage.Shared.Util.NpcOwnership)
local NpcTurn = require(ReplicatedStorage.Shared.Util.NpcTurn)

local Fight = {}

Fight.Needs = { "Entities", "PlayerHitboxes" }

local ARENA = Armadillo.ARENA
local WK = Armadillo.WALK
local SW = Armadillo.SWIPE
local C = Armadillo.CANNON
local R = Armadillo.ROLL
local F = Armadillo.FLIP
local P = Armadillo.POUND
local CU = Armadillo.CURL

local THINK = 1 / 8
local BOX_EVERY = 1 / 15 -- seconds between hitbox moves
local AIM_SEND = 0.1 -- seconds between updates of a following circle (Shot{i}, PoundAt)
local WALK_INSIDE = 6 -- studs inside the sand its walk goals are kept (the posts stand at the edge)
local HOME_NEAR = 3 -- studs from the middle that count as home
local HIT_HEIGHT = 7 -- studs above the ground a player may be and still be hit by a slam or a roll
local CROWD_ANGLE = 0.3 -- cos: a swipe only answers a target this far in front
local POST_SPACING = 6 -- studs between the arena's posts, round the rim (gaps a player walks through)
local POST_SIZE = Vector3.new(1.4, 5, 1.4)
local POST_COLOUR = Color3.fromRGB(92, 64, 42)
local TAU = 2 * math.pi
-- A crystal breaking makes it reel out of these (not mid-roll, mid-leap or on its back).
local REELS_FROM = { walk = true, swipe = true, cannon = true, curl = true, taunt = true }

type Npc = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	record: any,
	state: string,
	stateAt: number,
	alert: boolean,
	home: boolean, -- walking back to the middle after the fight calmed down
	provokedBy: Player?, -- shot it while it waited (from outside its aggro): it wakes for them
	target: Player?,
	nextThink: number,
	nextMove: number,
	lastMove: string?,
	calmSince: number,
	enraged: boolean,
	fighters: number, -- the players its health is set for (GROUP)
	generation: number, -- counts lives: a respawn timer from an older life does nothing
	hit: { [Player]: boolean }, -- who the move under way has hurt
	walking: boolean,
	-- the move under way
	swung: boolean,
	shotCount: number,
	shotsFired: number,
	shotAim: { Vector3 },
	aimSentAt: number,
	knockUntil: number, -- the cannon's shove back is under way until here
	rolling: boolean,
	rollDir: Vector3,
	rollPrev: Vector3,
	rollStop: number?,
	bouncesLeft: number,
	bounces: number,
	hops: number,
	hop: number,
	landedHop: number,
	poundAt: Vector3?,
	hopFrom: Vector3,
	hopTo: Vector3,
	burst: boolean,
	lastCurl: number,
	-- armour
	broken: { boolean },
	brokenCount: number,
	crystalHealth: { number },
	recent: { { t: number, amount: number } }, -- damage taken lately (the curl's trigger)
	-- hitboxes
	welds: { Weld },
	boxesAt: number,
	targetable: boolean,
}

type Shell = { to: Vector3, lands: number }

local services
local folder: Folder
local centre = Vector3.zero -- the arena's middle, on the ground
local entrance = Vector3.new(0, 0, 1) -- the spawn: the way players come from
local boss: Npc? = nil
local shells: { Shell } = {} -- cannonballs in the air: they outlast the move (and the boss)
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

local function flatUnit(v: Vector3, fallback: Vector3): Vector3
	local f = flat(v)
	return if f.Magnitude > 1e-3 then f.Unit else fallback
end

local function spawnFrame(): CFrame
	local spawn = Workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	return if spawn then spawn.CFrame else CFrame.new()
end

-- The rebuilt terrain is not flat at y = 0 round the spawn any more: rays start
-- above whichever is higher, the point or the arena (whose pad the terrain tool
-- levels), and miss to the arena's height.
local GROUND_CAST_ABOVE = 60
local GROUND_CAST_DEPTH = 300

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

-- Players ----------------------------------------------------------------------------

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

-- Everyone within `radius` of `point` (flat), on the ground near it.
local function playersNear(point: Vector3, radius: number): { Player }
	local list = {}
	for _, player in Players:GetPlayers() do
		local root = livingRoot(player)
		if root then
			local offset = root.Position - point
			if flat(offset).Magnitude <= radius and offset.Y > -3 and offset.Y < HIT_HEIGHT then
				table.insert(list, player)
			end
		end
	end
	return list
end

-- Everyone in `radius` of `point` is hurt and thrown out from it.
local function slam(point: Vector3, radius: number, damage: number, throw: number, fallback: Vector3)
	for _, player in playersNear(point, radius) do
		local root = livingRoot(player)
		if root then
			hurt(player, damage)
			knock(player, flatUnit(root.Position - point, fallback) * throw)
		end
	end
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

-- The closest living player within `within` of the arena's middle (its
-- current target counts as a bit closer, so it doesn't flip between two).
local function pickTarget(npc: Npc, within: number): Player?
	local best, bestDistance = nil, math.huge
	for _, player in fighters(within) do
		local root = livingRoot(player) :: BasePart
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

local function groundUnder(position: Vector3): Vector3
	return Vector3.new(position.X, groundAt(position), position.Z)
end

-- Health -----------------------------------------------------------------------------

-- Its health for `count` players fighting it (GROUP), the share it has left
-- kept; in a fight only ever raised (someone leaving doesn't heal it).
local function scaleHealth(npc: Npc, count: number)
	if count <= npc.fighters then
		return
	end
	npc.fighters = count
	services.Entities.setMaxHealth(npc.record, baseHealth * Armadillo.healthShare(count))
end

local function crystalHealth(npc: Npc): number
	return npc.record.maxHealth * Armadillo.CRYSTAL.health
end

local function restoreCrystals(npc: Npc)
	npc.brokenCount = 0
	for i = 1, Armadillo.CRYSTALS do
		npc.broken[i] = false
		npc.crystalHealth[i] = if npc.record then crystalHealth(npc) else 1
		npc.model:SetAttribute("CrystalBroken" .. i, false)
	end
end

-- Back to full health, set for one player, crystals whole (it calmed down, or came back).
local function resetHealth(npc: Npc)
	npc.fighters = 1
	services.Entities.setMaxHealth(npc.record, baseHealth * Armadillo.healthShare(1))
	services.Entities.restore(npc.record)
	restoreCrystals(npc)
	npc.enraged = false
	npc.model:SetAttribute("Enraged", false)
	table.clear(npc.recent)
end

local function recentDamage(npc: Npc, now: number): number
	local total = 0
	for i = #npc.recent, 1, -1 do
		local entry = npc.recent[i]
		if now - entry.t > CU.window then
			table.remove(npc.recent, i)
		else
			total += entry.amount
		end
	end
	return total
end

-- States -----------------------------------------------------------------------------

local function setState(npc: Npc, state: string, now: number)
	npc.state = state
	npc.stateAt = now
	npc.hit = {}
	npc.walking = false
	npc.model:SetAttribute("State", state)
	npc.model:SetAttribute("StateAt", now)
	npc.humanoid:MoveTo(npc.root.Position)
end

local function endMove(npc: Npc, now: number)
	npc.nextMove = now + between(if npc.enraged then WK.gapEnraged else WK.gap)
	setState(npc, "walk", now)
end

local function turnToward(npc: Npc, want: Vector3, rate: number, dt: number)
	NpcTurn.toward(npc.root, flat(want), rate, dt)
end

-- Puts the root at `position` facing `dir` and keeps its Humanoid and
-- velocity going the same way, so devices see it travel, not hop (as
-- SnakeBoss's charge: left to the Humanoid it went nowhere).
local function drive(npc: Npc, position: Vector3, dir: Vector3, velocity: Vector3)
	npc.root.CFrame = CFrame.lookAt(position, position + dir)
	NpcTurn.snap(npc.root)
	npc.humanoid.WalkSpeed = math.max(flat(velocity).Magnitude, 1)
	npc.humanoid:MoveTo(position + dir * 10)
	npc.root.AssemblyLinearVelocity = velocity
end


local function breakCrystal(npc: Npc, i: number)
	if npc.broken[i] then
		return
	end
	npc.broken[i] = true
	npc.brokenCount += 1
	npc.model:SetAttribute("CrystalBroken" .. i, true)
	if REELS_FROM[npc.state] then
		setState(npc, "stagger", clock())
	end
end

local function clearMoveAttributes(npc: Npc)
	for i = 1, Armadillo.MAX_SHOTS do
		npc.model:SetAttribute("Shot" .. i, nil)
		npc.model:SetAttribute("ShotAt" .. i, nil)
	end
	for _, name in { "ShotCount", "Bounces", "BounceAt", "PoundAt", "PoundFrom", "Hop", "HopAt", "Hops" } do
		npc.model:SetAttribute(name, nil)
	end
end

local function startMove(npc: Npc, move: string, now: number)
	npc.lastMove = move
	clearMoveAttributes(npc)
	if move == "swipe" then
		npc.swung = false
	elseif move == "cannon" then
		npc.shotCount = Armadillo.shots(npc.enraged)
		npc.shotsFired = 0
		npc.shotAim = {}
		npc.aimSentAt = -math.huge
		npc.model:SetAttribute("ShotCount", npc.shotCount)
	elseif move == "roll" then
		npc.rolling = false
		npc.rollStop = nil
		npc.bounces = 0
		npc.bouncesLeft = if npc.enraged then R.bouncesEnraged else R.bounces
	elseif move == "pound" then
		npc.hops = Armadillo.hops(npc.enraged)
		npc.hop = 0
		npc.landedHop = 0
		npc.poundAt = nil
		npc.aimSentAt = -math.huge
		npc.model:SetAttribute("Hops", npc.hops)
	elseif move == "curl" then
		npc.burst = false
		npc.lastCurl = now
	end
	setState(npc, move, now)
end

-- A move for its target `distance` studs off, weighted by what suits that
-- range, the last move less likely to come again. Close in, it may curl and
-- burst too, so a player who hugs it is thrown off, not just clawed.
local function chooseMove(npc: Npc, targetRoot: BasePart, distance: number, now: number): string?
	local facing = flatUnit(npc.root.CFrame.LookVector, Vector3.new(0, 0, -1))
	local inFront = facing:Dot(flatUnit(targetRoot.Position - npc.root.Position, facing)) > CROWD_ANGLE
	local far = distance > WK.hurryFrom
	local weights: { [string]: number } = {}
	if distance <= SW.range and inFront then
		weights.swipe = 6
	end
	if distance <= CU.crowdRange and now >= npc.lastCurl + CU.cooldown then
		weights.curl = 2.5
	end
	if distance >= C.minRange then
		weights.cannon = 3
	end
	if distance >= R.minRange then
		weights.roll = if far then 4.5 else 3
	end
	if distance >= P.minRange then
		weights.pound = if far then 3.5 else 2.4
	end
	local total = 0
	for move, weight in weights do
		if move == npc.lastMove then
			weight *= 0.25
			weights[move] = weight
		end
		total += weight
	end
	if total <= 0 then
		return nil
	end
	local pickAt = roll:NextNumber() * total
	for move, weight in weights do
		pickAt -= weight
		if pickAt <= 0 then
			return move
		end
	end
	return nil
end

-- Calmed down: full health again, crystals whole, and it walks home.
local function calmDown(npc: Npc)
	npc.target = nil
	npc.alert = false
	npc.home = true
	npc.model:SetAttribute("Alert", false)
	resetHealth(npc)
	setState(npc, "walk", clock())
end

local function think(npc: Npc, now: number)
	if not npc.alert then
		-- Asleep in the middle, or walking home: a player close by wakes it,
		-- or one who shot it from further off (within the leash).
		local target = pickTarget(npc, ARENA.aggro)
		local provoker = npc.provokedBy
		npc.provokedBy = nil
		if target == nil and provoker and table.find(fighters(ARENA.leash), provoker) then
			target = provoker
		end
		if target then
			npc.target = target
			npc.alert = true
			npc.home = false
			npc.calmSince = now
			npc.model:SetAttribute("Alert", true)
			scaleHealth(npc, #fighters(ARENA.leash))
			clearMoveAttributes(npc)
			setState(npc, "taunt", now)
		end
		return
	end

	scaleHealth(npc, #fighters(ARENA.leash))
	local target = pickTarget(npc, ARENA.leash)
	npc.target = target
	if target == nil then
		if now - npc.calmSince >= ARENA.calm and npc.state == "walk" then
			calmDown(npc)
		end
		return
	end
	npc.calmSince = now

	if not npc.enraged and npc.record.health <= npc.record.maxHealth * Armadillo.ENRAGED then
		npc.enraged = true
		npc.model:SetAttribute("Enraged", true)
	end
	if npc.state ~= "walk" then
		return
	end

	local targetRoot = livingRoot(target) :: BasePart
	if now >= npc.lastCurl + CU.cooldown then
		local pressed = recentDamage(npc, now) >= CU.trigger * npc.record.maxHealth
		local crowded = #playersNear(npc.root.Position, CU.crowdRange) >= CU.crowd
		if pressed or crowded then
			startMove(npc, "curl", now)
			return
		end
	end
	if now < npc.nextMove then
		return
	end
	local move = chooseMove(npc, targetRoot, flat(targetRoot.Position - npc.root.Position).Magnitude, now)
	if move then
		startMove(npc, move, now)
	end
end

-- Moves ------------------------------------------------------------------------------

local function walk(npc: Npc, dt: number, targetRoot: BasePart?)
	local here = npc.root.Position
	local goal: Vector3
	local keep: number
	if npc.home then
		goal, keep = centre, 0
	elseif targetRoot then
		goal, keep = targetRoot.Position, WK.close
	else
		npc.humanoid:MoveTo(here)
		return
	end
	goal = inArena(goal, ARENA.radius - WALK_INSIDE)
	local offset = flat(goal - here)
	local distance = offset.Magnitude
	if npc.home and distance < HOME_NEAR then
		npc.home = false
		setState(npc, "idle", clock())
		return
	end
	if npc.walking and distance <= keep then
		npc.walking = false
	elseif not npc.walking and distance > keep + WK.slack then
		npc.walking = true
	end
	if npc.walking then
		local speed = if distance >= WK.hurryFrom then WK.hurry elseif npc.enraged then WK.speedEnraged else WK.speed
		npc.humanoid.WalkSpeed = speed
		npc.humanoid:MoveTo(goal - offset.Unit * keep)
		turnToward(npc, offset, WK.turn, dt)
	else
		npc.humanoid:MoveTo(here)
		if targetRoot then
			turnToward(npc, targetRoot.Position - here, WK.turn, dt)
		end
	end
end

-- A sweep of its claws: everyone in the fan in front of it when it lands.
local function swipe(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	if t < SW.lock and targetRoot then
		turnToward(npc, targetRoot.Position - npc.root.Position, WK.turnFast, dt)
	end
	if not npc.swung and t >= SW.hit then
		npc.swung = true
		local here = npc.root.Position
		local facing = flatUnit(npc.root.CFrame.LookVector, Vector3.new(0, 0, -1))
		local cosHalf = math.cos(SW.arc / 2)
		for _, player in playersNear(here, SW.reach) do
			local root = livingRoot(player)
			if root then
				local away = flatUnit(root.Position - here, facing)
				if facing:Dot(away) >= cosHalf then
					hurt(player, SW.damage)
					knock(player, away * SW.throw)
				end
			end
		end
	end
	if t >= SW.done then
		endMove(npc, now)
	end
end

-- Whom cannon shot `i` goes at: its target first, then whoever else is
-- fighting, in turn.
local function shotTarget(npc: Npc, i: number): BasePart?
	local list = fighters(ARENA.leash)
	if npc.target then
		local index = table.find(list, npc.target)
		if index then
			table.remove(list, index)
		end
		table.insert(list, 1, npc.target)
	end
	if #list == 0 then
		return nil
	end
	return livingRoot(list[(i - 1) % #list + 1])
end

local function cannon(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	local i = npc.shotsFired + 1
	if i <= npc.shotCount then
		local fireT = Armadillo.shotFire(i, npc.shotCount)
		local aimed = shotTarget(npc, i)
		if aimed then
			turnToward(npc, aimed.Position - npc.root.Position, WK.turnFast, dt)
		end
		if t < fireT - C.lock then
			-- The circle follows whom it aims at until just before it fires.
			if aimed and now - npc.aimSentAt >= AIM_SEND then
				npc.aimSentAt = now
				npc.shotAim[i] = groundUnder(aimed.Position)
				npc.model:SetAttribute("Shot" .. i, npc.shotAim[i])
			end
		elseif t >= fireT then
			npc.shotsFired = i
			local to = npc.shotAim[i] or groundUnder(npc.root.Position + npc.root.CFrame.LookVector * 20)
			npc.model:SetAttribute("Shot" .. i, to)
			npc.model:SetAttribute("ShotAt" .. i, npc.stateAt + fireT)
			table.insert(shells, { to = to, lands = npc.stateAt + fireT + C.flight })
			npc.aimSentAt = -math.huge
			npc.knockUntil = now + C.knockTime
			NpcOwnership.claim(npc.root) -- the server shoves it
		end
	end
	-- Each shot shoves it back along the ground, facing where it fired.
	if now < npc.knockUntil then
		local facing = flatUnit(npc.root.CFrame.LookVector, Vector3.new(0, 0, -1))
		local speed = C.knock / C.knockTime
		local position = inArena(npc.root.Position - facing * (speed * dt), ARENA.radius - WALK_INSIDE)
		npc.root.CFrame = CFrame.lookAt(position, position + facing)
		NpcTurn.snap(npc.root)
		npc.humanoid:MoveTo(position)
		npc.root.AssemblyLinearVelocity = Vector3.new(-facing.X * speed, npc.root.AssemblyLinearVelocity.Y, -facing.Z * speed)
	end
	if t >= Armadillo.cannonDone(npc.shotCount) then
		endMove(npc, now)
	end
end

local function landShells(now: number)
	for i = #shells, 1, -1 do
		local shell = shells[i]
		if now >= shell.lands then
			table.remove(shells, i)
			slam(shell.to, C.radius, C.damage, C.throw, Vector3.new(0, 0, -1))
		end
	end
end

local function nearSegment(p: Vector3, a: Vector3, b: Vector3, r: number): boolean
	local ab = flat(b - a)
	local ap = flat(p - a)
	local length = ab:Dot(ab)
	local u = if length > 1e-6 then math.clamp(ap:Dot(ab) / length, 0, 1) else 0
	return (ap - ab * u).Magnitude <= r
end

-- Curls, revs aimed at its target, then rolls: steering after them while
-- they are ahead, bouncing off the rim `bouncesLeft` times, until the next
-- rim it meets or it runs out of time and skids. Either way it comes out
-- dizzy (then topples onto its back: frame's "dizzy").
local function rollMove(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	local go = Armadillo.rollGo()
	if t < go then
		if t < go - R.lock and targetRoot then
			turnToward(npc, targetRoot.Position - npc.root.Position, WK.turnFast, dt)
		end
		return
	end
	local rushT = t - go
	local here = npc.root.Position
	if not npc.rolling then
		npc.rolling = true
		npc.rollDir = flatUnit(npc.root.CFrame.LookVector, Vector3.new(0, 0, -1))
		npc.rollPrev = here
		NpcOwnership.claim(npc.root) -- the server moves it
	end
	local dir = npc.rollDir
	if targetRoot and npc.rollStop == nil then
		local toward = flatUnit(targetRoot.Position - here, dir)
		if dir:Dot(toward) >= R.ahead then
			local angle = math.atan2(dir:Cross(toward).Y, dir:Dot(toward))
			local most = (if npc.enraged then R.steerEnraged else R.steer) * dt
			dir = CFrame.Angles(0, math.clamp(angle, -most, most), 0):VectorToWorldSpace(dir)
		end
	end
	if npc.rollStop == nil and rushT >= R.rush then
		npc.rollStop = rushT
	end
	local top = if npc.enraged then R.speedEnraged else R.speed
	local speed = top * math.clamp(rushT / R.accel, 0.25, 1)
	local stop = npc.rollStop
	if stop then
		speed *= 1 - math.clamp((rushT - stop) / R.skid, 0, 1)
	end
	local position = here + dir * (speed * dt)
	local out = flat(position - centre)
	if out.Magnitude >= Armadillo.RIM then
		local normal = out.Unit
		local rim = centre + normal * Armadillo.RIM
		position = Vector3.new(rim.X, position.Y, rim.Z)
		if stop == nil and npc.bouncesLeft > 0 then
			npc.bouncesLeft -= 1
			npc.bounces += 1
			dir = flatUnit(dir - normal * (2 * dir:Dot(normal)), -normal)
			npc.model:SetAttribute("Bounces", npc.bounces)
			npc.model:SetAttribute("BounceAt", now)
		elseif stop == nil then
			-- Into the posts: it comes out of the ball dizzy, facing the sand's middle.
			drive(npc, position, -normal, Vector3.zero)
			npc.humanoid:MoveTo(position)
			setState(npc, "dizzy", now)
			return
		end
	end
	npc.rollDir = dir
	local fall = npc.root.AssemblyLinearVelocity.Y
	drive(npc, position, dir, Vector3.new(dir.X * speed, fall, dir.Z * speed))
	if speed > 4 then
		for _, player in Players:GetPlayers() do
			if npc.hit[player] then
				continue
			end
			local root = livingRoot(player)
			if root and math.abs(root.Position.Y - position.Y) < HIT_HEIGHT and nearSegment(root.Position, npc.rollPrev, position, Armadillo.BALL_RADIUS + 1.5) then
				npc.hit[player] = true
				hurt(player, R.damage)
				local side = flat(root.Position - position)
				side -= dir * side:Dot(dir)
				side = flatUnit(side, Vector3.new(-dir.Z, 0, dir.X))
				knock(player, (side + dir * 0.8).Unit * R.throw)
			end
		end
	end
	npc.rollPrev = position
	if stop and rushT - stop >= R.skid then
		npc.root.AssemblyLinearVelocity = Vector3.new(0, npc.root.AssemblyLinearVelocity.Y, 0)
		setState(npc, "dizzy", now)
	end
end

-- Leaps onto its target (the circle follows them while it crouches, then
-- locks at takeoff) and slams down; enraged it leaps again from there.
local function pound(npc: Npc, now: number, t: number, dt: number, targetRoot: BasePart?)
	local k = math.min(Armadillo.hopAt(t), npc.hops)
	local takeoff = Armadillo.hopTakeoff(k)
	if t < takeoff then
		if targetRoot then
			turnToward(npc, targetRoot.Position - npc.root.Position, WK.turnFast, dt)
			if t >= P.curl and now - npc.aimSentAt >= AIM_SEND then
				npc.aimSentAt = now
				npc.poundAt = groundUnder(inArena(targetRoot.Position, Armadillo.RIM))
				npc.model:SetAttribute("PoundAt", npc.poundAt)
			end
		end
		return
	end
	if npc.hop < k then
		npc.hop = k
		npc.hopFrom = npc.root.Position
		local at = npc.poundAt or groundUnder(npc.root.Position + npc.root.CFrame.LookVector * 12)
		npc.hopTo = Vector3.new(at.X, at.Y + Armadillo.ROOT_Y, at.Z)
		npc.model:SetAttribute("PoundAt", at)
		npc.model:SetAttribute("PoundFrom", npc.hopFrom)
		npc.model:SetAttribute("Hop", k)
		npc.model:SetAttribute("HopAt", npc.stateAt + takeoff)
		npc.poundAt = nil
		NpcOwnership.claim(npc.root) -- the server moves it
	end
	local u = math.clamp((t - takeoff) / P.flight, 0, 1)
	local from, to = npc.hopFrom, npc.hopTo
	local dir = flatUnit(to - from, flatUnit(npc.root.CFrame.LookVector, Vector3.new(0, 0, -1)))
	local position = Armadillo.lob(from, to, u, P.peak)
	if u < 1 then
		local velocity = (to - from) / P.flight + Vector3.new(0, 4 * P.peak * (1 - 2 * u) / P.flight, 0)
		drive(npc, position, dir, velocity)
	elseif npc.landedHop < k then
		npc.landedHop = k
		drive(npc, position, dir, Vector3.zero)
		npc.humanoid:MoveTo(position)
		slam(to - Vector3.new(0, Armadillo.ROOT_Y, 0), P.radius, P.damage, P.throw, dir)
	end
	if k == npc.hops and t >= Armadillo.poundDone(npc.hops) then
		setState(npc, "uncurl", now)
	end
end

local function curl(npc: Npc, now: number, t: number)
	if not npc.burst and t >= Armadillo.curlBurst() then
		npc.burst = true
		slam(npc.root.Position, CU.radius, CU.damage, CU.throw, npc.root.CFrame.LookVector)
	end
	if t >= Armadillo.curlDone() then
		endMove(npc, now)
	end
end

local function frame(npc: Npc, now: number, dt: number)
	local t = now - npc.stateAt
	local targetRoot = if npc.target then livingRoot(npc.target) else nil
	local state = npc.state
	if state == "idle" then
		turnToward(npc, entrance - npc.root.Position, WK.turn * 0.3, dt)
	elseif state == "walk" then
		walk(npc, dt, targetRoot)
	elseif state == "taunt" then
		if targetRoot then
			turnToward(npc, targetRoot.Position - npc.root.Position, WK.turnFast, dt)
		end
		if t >= Armadillo.TAUNT.duration then
			npc.nextMove = now + 0.4
			setState(npc, "walk", now)
		end
	elseif state == "swipe" then
		swipe(npc, now, t, dt, targetRoot)
	elseif state == "cannon" then
		cannon(npc, now, t, dt, targetRoot)
	elseif state == "roll" then
		rollMove(npc, now, t, dt, targetRoot)
	elseif state == "pound" then
		pound(npc, now, t, dt, targetRoot)
	elseif state == "curl" then
		curl(npc, now, t)
	elseif state == "dizzy" then
		-- Reeling round on the spot, then it topples onto its back.
		local facing = flatUnit(npc.root.CFrame.LookVector, Vector3.new(0, 0, -1))
		turnToward(npc, CFrame.Angles(0, math.pi / 2, 0):VectorToWorldSpace(facing), Armadillo.DIZZY.spin, dt)
		if t >= Armadillo.DIZZY.duration then
			setState(npc, "flipped", now)
		end
	elseif state == "flipped" then
		if t >= F.duration then
			endMove(npc, now)
		end
	elseif state == "uncurl" then
		if t >= Armadillo.UNCURL.duration then
			endMove(npc, now)
		end
	elseif state == "stagger" then
		if t >= Armadillo.STAGGER.duration then
			endMove(npc, now)
		end
	end
end

-- Hitboxes ---------------------------------------------------------------------------

-- How the ball is turned, for its crystals' hitboxes (nil: rolling or
-- revving, too fast to aim at).
local function ballSpin(npc: Npc, t: number): CFrame?
	if npc.state == "pound" then
		return Armadillo.poundSpin(t)
	elseif npc.state == "roll" then
		return nil
	end
	return CFrame.identity
end

local function placeBoxes(npc: Npc, now: number)
	if now < npc.boxesAt then
		return
	end
	npc.boxesAt = now + BOX_EVERY
	local t = now - npc.stateAt
	local boxes = Armadillo.boxes(Armadillo.formOf(npc.state, t), ballSpin(npc, t), npc.broken)
	for i, weld in npc.welds do
		local box = boxes[i]
		local part = weld.Part1
		if box == nil or part == nil then
			continue
		end
		local shape = if box.round then Enum.PartType.Ball else Enum.PartType.Block
		if part.Shape ~= shape then
			part.Shape = shape -- (before the size: a ball takes the smallest side)
		end
		if part.Size ~= box.size then
			part.Size = box.size
		end
		if weld.C0 ~= box.offset then
			weld.C0 = box.offset
		end
		local query = npc.targetable and box.live
		if part.CanQuery ~= query then
			part.CanQuery = query
		end
	end
end

-- Spawning ---------------------------------------------------------------------------

local function standAt(npc: Npc, point: Vector3)
	local spot = Vector3.new(point.X, groundAt(point) + Armadillo.ROOT_Y, point.Z)
	npc.model:PivotTo(CFrame.lookAt(spot, Vector3.new(entrance.X, spot.Y, entrance.Z)))
	NpcTurn.snap(npc.root)
	npc.root.AssemblyLinearVelocity = Vector3.zero
	NpcOwnership.claim(npc.root) -- the server moves it
end

local function respawn(npc: Npc)
	standAt(npc, centre)
	resetHealth(npc)
	npc.lastMove = nil
	npc.home = false
	npc.calmSince = clock()
	npc.root.CanCollide = true
	npc.targetable = true
	services.Entities.setTargetable(npc.record, true)
	clearMoveAttributes(npc)
	setState(npc, "idle", clock())
end

local function onDeath(npc: Npc)
	npc.target = nil
	npc.alert = false
	npc.generation += 1
	local generation = npc.generation
	npc.model:SetAttribute("Alert", false)
	npc.targetable = false
	services.Entities.setTargetable(npc.record, false)
	setState(npc, "down", clock())
	task.delay(ARENA.downFor, function()
		if npc.generation ~= generation then
			return
		end
		setState(npc, "gone", clock())
		npc.root.CanCollide = false
		task.delay(ARENA.respawn, function()
			if npc.generation == generation then
				respawn(npc)
			end
		end)
	end)
end

local function onHit(npc: Npc, zone: string, amount: number, shooter: Player?)
	if npc.state == "down" or npc.state == "gone" then
		return
	end
	if not npc.alert and typeof(shooter) == "Instance" and shooter:IsA("Player") then
		npc.provokedBy = shooter
	end
	table.insert(npc.recent, { t = clock(), amount = amount })
	local i = if string.sub(zone, 1, 7) == "Crystal" then tonumber(string.sub(zone, 8)) else nil
	if i and not npc.broken[i] then
		-- The crystal takes the shot's own damage (before the weak point's bonus).
		npc.crystalHealth[i] -= amount / Armadillo.ARMOR.crystal
		if npc.crystalHealth[i] <= 0 then
			breakCrystal(npc, i)
		end
	end
end

local function build()
	local row = NpcTypes[Armadillo.NPC_TYPE]
	local model = Instance.new("Model")
	model.Name = row.name
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent -- every device draws it from its root and shows its bar
	model:SetAttribute("Arena", centre)

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Armadillo.HULL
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
	head.CFrame = root.CFrame * CFrame.new(0, Armadillo.BAR_HEIGHT, 0)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = head
	weld.Parent = head
	head.Parent = model

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.HipHeight = Armadillo.HIP_HEIGHT
	humanoid.AutoRotate = false
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.WalkSpeed = WK.speed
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
		alert = false,
		home = false,
		provokedBy = nil,
		target = nil,
		nextThink = now,
		nextMove = now,
		lastMove = nil,
		calmSince = now,
		enraged = false,
		fighters = 1,
		generation = 0,
		hit = {},
		walking = false,
		swung = false,
		shotCount = 0,
		shotsFired = 0,
		shotAim = {},
		aimSentAt = -math.huge,
		knockUntil = -math.huge,
		rolling = false,
		rollDir = Vector3.new(0, 0, -1),
		rollPrev = Vector3.zero,
		rollStop = nil,
		bouncesLeft = 0,
		bounces = 0,
		hops = 0,
		hop = 0,
		landedHop = 0,
		poundAt = nil,
		hopFrom = Vector3.zero,
		hopTo = Vector3.zero,
		burst = false,
		lastCurl = -math.huge,
		broken = {},
		brokenCount = 0,
		crystalHealth = {},
		recent = {},
		welds = {},
		boxesAt = -math.huge,
		targetable = true,
	}
	standAt(npc, centre)
	model:SetAttribute("Enraged", false)
	model:SetAttribute("Alert", false)
	setState(npc, "idle", now)

	baseHealth = row.health
	npc.record = services.Entities.add(model, {
		name = row.name,
		level = row.level,
		rank = row.rank,
		maxHealth = math.round(baseHealth * Armadillo.healthShare(1)), -- (set for the players fighting it as it wakes: scaleHealth)
		shapes = Armadillo.HITBOXES,
		armor = function(_, zone: string, amount: number): number
			local form = Armadillo.formOf(npc.state, clock() - npc.stateAt)
			return amount * Armadillo.armorOf(zone, form, npc.brokenCount)
		end,
		onHit = function(_, zone: string, amount: number, shooter: Player?)
			onHit(npc, zone, amount, shooter)
		end,
		onDeath = function()
			onDeath(npc)
		end,
	})
	if npc.record == nil then
		model:Destroy()
		error("[Armadillo] Entities refused the boss model")
	end
	restoreCrystals(npc)
	-- Welds the hitboxes can be moved on (Entities welds them where they start).
	for i, part in npc.record.hitboxes do
		local fixed = part:FindFirstChildOfClass("WeldConstraint")
		if fixed then
			fixed:Destroy()
		end
		local moving = Instance.new("Weld")
		moving.Part0 = root
		moving.Part1 = part
		moving.C0 = Armadillo.HITBOXES[i].offset
		moving.Parent = part
		npc.welds[i] = moving
	end
	CollectionService:AddTag(model, Armadillo.TAG)
	boss = npc
end

-- The temporary arena: sand, a darker rim, and a ring of posts the rolling
-- ball crashes into (gaps between them to walk through).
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

	local posts = Instance.new("Model")
	posts.Name = "Posts"
	local ring = ARENA.radius + POST_SIZE.X / 2
	local count = math.floor(TAU * ring / POST_SPACING)
	for i = 1, count do
		local angle = TAU * i / count
		local spot = centre + Vector3.new(math.cos(angle), 0, math.sin(angle)) * ring
		local post = Instance.new("Part")
		post.Name = "Post"
		post.Size = POST_SIZE
		post.CFrame = CFrame.new(spot.X, groundAt(spot) + POST_SIZE.Y / 2 - 0.4, spot.Z) * CFrame.Angles(0, angle, roll:NextNumber(-0.06, 0.06))
		post.Color = POST_COLOUR
		post.Material = Enum.Material.Wood
		post.Anchored = true
		post.Parent = posts
	end
	posts.Parent = folder
end

function Fight.init(registry)
	services = registry
end

function Fight.start()
	folder = Instance.new("Folder")
	folder.Name = "Ironsides"
	folder.Parent = Workspace
	local spawn = spawnFrame()
	entrance = spawn.Position
	local point = spawn:PointToWorldSpace(ARENA.offset)
	centre = HomeGround.at(point.X, point.Z, "Ironsides' demo arena")
	buildArena()
	build()

	RunService.Heartbeat:Connect(function(dt)
		local now = clock()
		landShells(now)
		local npc = boss
		if npc == nil or npc.state == "down" or npc.state == "gone" or npc.model.Parent == nil then
			return
		end
		if now >= npc.nextThink then
			npc.nextThink = now + THINK
			think(npc, now)
		end
		frame(npc, now, dt)
		placeBoxes(npc, now)
	end)
end

return Fight
