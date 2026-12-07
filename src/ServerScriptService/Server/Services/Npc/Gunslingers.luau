--[[
	Gunslingers (server)
	Armed NPCs that fight (user, 2026-11-30: "make the NPCs run around, roll,
	jump, and shoot at me or each other ... also make them reload"). A few
	stand in a yard at the Gunslingers home on the world map
	(Shared.Tables.WorldMap Homes); each picks the nearest enemy it can see,
	a player or another gunslinger, and duels it:

	  Strafe    side-steps while facing its target, gun up, keeping between
	            KEEP.near and KEEP.far studs away; changes side now and then
	  Relocate  every few seconds, and while reloading, sprints to a new spot
	            around its target (gun down, like a sprinting player)
	  Shoot     a real bullet (Projectiles) every SHOT_GAP seconds while it can
	            see its target, with SPREAD degrees of spread and a little lead.
	            Half pistol damage (NpcTypes.Gunslinger.damageScale)
	  Reload    after the cylinder's six shots (Tables.Guns): the reload clip,
	            no shooting until it ends
	  Roll      sideways out of the line of fire now and then
	  Jump      now and then on the move
	  Brand     now and then (every BRAND_GAP seconds, user 2026-11-30: "make
	            the NPCs also use this move occasionally"), once its target is
	            well inside the Brand's reach and in sight: Dust Devil, the
	            same move players have. It stops, rises, spins and fires both
	            pistols; everyone in the radius is hit, other gunslingers
	            included, at the gunslinger's half damage. It runs the
	            players' own Shared.Movement.Brand each frame (the rise, the
	            hover and the spin), BrandService deals the shots, and clients
	            draw it as they do a player's (the model carries the
	            Brands.USER_TAG tag). Knocked out mid-air, it ends at once.
	  Wander    with nobody in sight, it walks between spots in the yard

	Players are only targets within PLAYER_RANGE, and the yard is far enough
	from the spawn that nobody is shot just for spawning. Players' hitboxes
	come from PlayerHitboxes: a hit takes Humanoid health, and only NPC
	bullets can hit them (no PvP).

	Animation is the players' own: each gunslinger sets the same attributes a
	player's simulation does (Armed, Aiming, FireAt, ReloadAt, Sprinting,
	RollStart, RollDir, Strafe) and Shared.Movement.Animate.step plays the clips.

	Status effects (Shared.Util.NpcStatus): stunned, it holds still with its
	gun down and its roll or Brand under way stops (a reload carries on);
	slowed, it walks slower and shoots, rolls and Brands less often.

	Knocked out (Entities), it vanishes and comes back at a fresh spot after
	RESPAWN seconds. To take them out: set COUNT to 0.

	To build (architecture): this is a stand-in for NpcDirector -> Perception
	-> Brain -> Navigation. Fold it into those once they exist; the numbers
	here belong in NpcTypes then.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Animate = require(ReplicatedStorage.Shared.Movement.Animate)
local Ballistics = require(ReplicatedStorage.Shared.Combat.Ballistics)
local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Dress = require(ReplicatedStorage.Shared.Avatar.Dress)
local Guns = require(ReplicatedStorage.Shared.Tables.Guns)
local HomeGround = require(ReplicatedStorage.Shared.Util.HomeGround)
local Movement = require(ReplicatedStorage.Shared.Movement)
local NpcStatus = require(ReplicatedStorage.Shared.Util.NpcStatus)
local NpcTurn = require(ReplicatedStorage.Shared.Util.NpcTurn)
local Net = require(ReplicatedStorage.Shared.Net)
local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)

local Config = Movement.Config

local Gunslingers = {}

Gunslingers.Needs = { "Entities", "Projectiles", "PlayerHitboxes", "BrandService" }

local COUNT = 4
local NPC_TYPE = "Gunslinger"
local TYPE = NpcTypes[NPC_TYPE]
local HOME = "Gunslingers" -- the yard's home in WorldMap.Homes
local YARD_RADIUS = 25
-- Ground rays start this far above the yard floor (or the point, if higher):
-- never under the ground, even where the pad's edge rises.
local GROUND_CAST_ABOVE = 60
local GROUND_CAST_DEPTH = 300
local COLORS = {
	Color3.fromRGB(140, 60, 48),
	Color3.fromRGB(58, 84, 120),
	Color3.fromRGB(96, 110, 60),
	Color3.fromRGB(120, 90, 140),
}

local PLAYER_RANGE = 45 -- studs: a player this close and in sight is a target
local NPC_RANGE = 70 -- the same for another gunslinger
local KEEP = { near = 14, far = 30 } -- studs it likes to fight from
local STRAFE_STEP = 6 -- studs to the side it aims each strafe move
local SPEED = { strafe = 7, wander = Config.Speed.walk, sprint = Config.Speed.run }
local TURN_RATE = 10 -- radians a second it turns to face its target
local FACE_TO_SHOOT = math.rad(25) -- it only fires once facing this close to its target
local SPREAD = 2.5 -- degrees each shot can stray
local LEAD = 0.6 -- how much of a moving target's travel it aims ahead for
local AIM_HEIGHT = 0.6 -- studs above a target's root: the chest

-- Seconds between things, picked at random in each range.
local SHOT_GAP = { 0.55, 1.1 }
local ROLL_GAP = { 2.5, 5 }
local JUMP_GAP = { 4, 9 }
local RELOCATE_GAP = { 3, 6 }
local FLIP_GAP = { 1.2, 2.8 }
local ROLL_CHANCE = 0.5 -- when a roll is due, how often it actually rolls
-- The Brand (the ultimate): which one, how long between uses, and how far
-- inside its reach the target must be before it is worth using (a share of
-- the radius, so the target can't just step out of it).
local BRAND = "DustDevil"
local BRAND_GAP = { 25, 50 }
local BRAND_CLOSE = 0.7
local BRAND_RETRY = 1 -- seconds before it looks again when one was due but the target was too far or hidden
local THINK = 1 / TYPE.thinkRate

local VANISH_AFTER = 0.25
local RESPAWN = 5
local ARRIVED = 2 -- studs from a goal that count as there

type Npc = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	animator: Animator,
	rig: { [string]: any },
	record: any,
	push: LinearVelocity,
	gun: any,
	ammo: number,
	reloadUntil: number,
	target: Model?,
	mode: string, -- "wander", "strafe" or "relocate"
	goal: Vector3?,
	side: number, -- 1 or -1: which way it strafes
	nextThink: number,
	nextShot: number,
	nextRoll: number,
	nextJump: number,
	nextRelocate: number,
	nextFlip: number,
	rollDir: Vector3?,
	rollUntil: number,
	nextBrand: number,
	branding: boolean, -- its Brand is under way: no thinking, and the push holds it up
	down: boolean, -- knocked out (hidden, not thinking)
	original: { [Instance]: number },
	broken: boolean, -- Animate errored once; it's not tried again
	status: NpcStatus.State, -- how it obeys a stun or slow
}

local services -- every other service, by name (set in init)
local yardCentre: Vector3 -- on the ground, set in start()
local folder: Folder
local npcs: { Npc } = {}
local roll = Random.new()

local function between(range: { number }): number
	return roll:NextNumber(range[1], range[2])
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- Raycasts for sight and the ground skip every body and hitbox.
local function clearParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip = services.Entities.bodies()
	for _, item in services.PlayerHitboxes.characters() do
		table.insert(skip, item)
	end
	local hitboxes = Workspace:FindFirstChild("Hitboxes")
	if hitboxes then
		table.insert(skip, hitboxes)
	end
	table.insert(skip, folder)
	params.FilterDescendantsInstances = skip
	return params
end

local function groundAt(point: Vector3): number
	local from = Vector3.new(point.X, math.max(point.Y, yardCentre.Y) + GROUND_CAST_ABOVE, point.Z)
	local result = Workspace:Raycast(from, Vector3.new(0, -GROUND_CAST_DEPTH, 0), clearParams())
	return if result then result.Position.Y else yardCentre.Y
end

-- A point inside the yard (within `radius` of its centre, at the point's height).
local function keepInYard(point: Vector3, radius: number): (Vector3, boolean)
	local offset = flat(point - yardCentre)
	if offset.Magnitude <= radius then
		return point, false
	end
	local edge = yardCentre + offset.Unit * radius
	return Vector3.new(edge.X, point.Y, edge.Z), true
end

local function randomSpot(): Vector3
	local angle = roll:NextNumber(0, 2 * math.pi)
	local reach = YARD_RADIUS * math.sqrt(roll:NextNumber())
	return yardCentre + Vector3.new(math.cos(angle) * reach, 0, math.sin(angle) * reach)
end

local function standAt(npc: Npc, point: Vector3)
	local height = groundAt(point) + npc.humanoid.HipHeight + npc.root.Size.Y / 2
	local spot = Vector3.new(point.X, height, point.Z)
	local towards = flat(yardCentre - spot)
	local look = if towards.Magnitude > 1e-3 then spot + towards else spot + Vector3.new(0, 0, -1)
	npc.model:PivotTo(CFrame.lookAt(spot, look))
	NpcTurn.snap(npc.root)
	npc.root.AssemblyLinearVelocity = Vector3.zero
end

local function setShown(npc: Npc, shown: boolean)
	for item, transparency in npc.original do
		(item :: any).Transparency = if shown then transparency else 1
	end
end

local function isReloading(npc: Npc, now: number): boolean
	return now < npc.reloadUntil
end

local function isRolling(npc: Npc, now: number): boolean
	return now < npc.rollUntil
end

-- Targets ------------------------------------------------------------------

-- Where to aim on a target model, or nil if it can't be shot right now.
local function aimRoot(target: Model): BasePart?
	local root = target:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return nil
	end
	local player = Players:GetPlayerFromCharacter(target)
	if player then
		local humanoid = target:FindFirstChildOfClass("Humanoid")
		return if humanoid and humanoid.Health > 0 then root else nil
	end
	for _, other in npcs do
		if other.model == target then
			return if not other.down and other.record.alive then root else nil
		end
	end
	return nil
end

local function canSee(from: Vector3, to: Vector3, params: RaycastParams): boolean
	return Workspace:Raycast(from, to - from, params) == nil
end

-- The nearest enemy it can see: a player within PLAYER_RANGE or another
-- gunslinger within NPC_RANGE. Keeps its current target while that one is
-- still fair game, unless another is much closer.
local function pickTarget(npc: Npc, params: RaycastParams): Model?
	local eye = npc.root.Position + Vector3.new(0, 1.5, 0)
	local best: Model? = nil
	local bestDistance = math.huge
	local function consider(model: Model, range: number)
		local root = aimRoot(model)
		if root == nil then
			return
		end
		local distance = (root.Position - npc.root.Position).Magnitude
		if model == npc.target then
			distance *= 0.7 -- stick with the one it is already fighting
		end
		if distance < range and distance < bestDistance and canSee(eye, root.Position + Vector3.new(0, AIM_HEIGHT, 0), params) then
			best, bestDistance = model, distance
		end
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			consider(player.Character, PLAYER_RANGE)
		end
	end
	for _, other in npcs do
		if other ~= npc then
			consider(other.model, NPC_RANGE)
		end
	end
	return best
end

-- Actions ------------------------------------------------------------------

local function startRoll(npc: Npc, now: number, direction: Vector3)
	npc.rollDir = direction
	npc.rollUntil = now + Config.Roll.duration
	npc.humanoid:Move(Vector3.zero)
	npc.model:SetAttribute("RollStart", now)
	npc.model:SetAttribute("RollDir", direction)
	local position = npc.root.Position
	npc.root.CFrame = CFrame.lookAt(position, position + direction)
end

local function fire(npc: Npc, now: number, targetRoot: BasePart)
	local gun = npc.gun
	local muzzle = npc.root.CFrame:PointToWorldSpace(Ballistics.MUZZLE)
	local aimPoint = targetRoot.Position + Vector3.new(0, AIM_HEIGHT, 0)
	local flight = (aimPoint - muzzle).Magnitude / gun.bulletSpeed
	aimPoint += flat(targetRoot.AssemblyLinearVelocity) * flight * LEAD
	local offset = aimPoint - muzzle
	if offset.Magnitude < 1e-3 then
		return
	end
	local direction = Ballistics.spread(offset.Unit, SPREAD, roll:NextNumber(), roll:NextNumber())
	local velocity = Ballistics.launch(muzzle, muzzle + direction * offset.Magnitude, gun.bulletSpeed, gun.bulletDrop)

	npc.model:SetAttribute("FireAt", now)
	services.Projectiles.fire({
		origin = muzzle,
		velocity = velocity,
		gun = gun,
		model = npc.model,
		group = services.PlayerHitboxes.BULLET_GROUP,
		skip = services.PlayerHitboxes.characters(),
	})
	Net.toAll("Results", {
		kind = "shot",
		origin = muzzle,
		velocity = velocity,
		drop = gun.bulletDrop,
		life = Ballistics.life(gun),
		model = npc.model,
	})

	npc.ammo -= 1
	if npc.ammo <= 0 then
		npc.reloadUntil = now + npc.gun.reloadSeconds
		npc.model:SetAttribute("ReloadAt", now)
		npc.nextRelocate = now -- run for it while reloading
	end
end

-- The Brand. Starts it if the target is well inside its reach and in sight;
-- says whether it did. From here until it ends, frame() runs the players'
-- own Brand step and think() does nothing.
local function startBrand(npc: Npc, now: number, targetRoot: BasePart, params: RaycastParams): boolean
	local brand = Movement.Brand.of(npc.model)
	if brand == nil or npc.humanoid.FloorMaterial == Enum.Material.Air then
		return false
	end
	local position = npc.root.Position
	local reach = Brands.scaled(brand, npc.model:GetAttribute("Power")).radius
	if flat(targetRoot.Position - position).Magnitude > reach * BRAND_CLOSE then
		return false
	end
	if not canSee(position + Vector3.new(0, 1.5, 0), targetRoot.Position + Vector3.new(0, AIM_HEIGHT, 0), params) then
		return false
	end
	npc.branding = true
	npc.nextBrand = now + NpcStatus.cooldown(npc.model, Brands.seconds(brand) + between(BRAND_GAP))
	npc.humanoid:Move(Vector3.zero)
	npc.model:SetAttribute("Aiming", false)
	npc.model:SetAttribute("Sprinting", false)
	npc.model:SetAttribute("Strafe", false)
	Movement.GunProp.show(npc.model, true, true) -- the left pistol comes out for it
	Movement.Brand.start(npc.rig, now)
	return true
end

-- The Brand is over (it ran out, or the gunslinger was knocked out): the
-- push stops holding it up and the left pistol goes back in its holster.
local function endBrand(npc: Npc)
	npc.branding = false
	npc.push.Enabled = false
	npc.push.MaxAxesForce = Vector3.new(Config.Dash.maxForce, 0, Config.Dash.maxForce)
	Movement.GunProp.show(npc.model, true)
end

-- The Brand cut short (knocked out or stunned): clearing BrandStart stops its
-- shots (BrandService) and its effects on every device.
local function cutBrand(npc: Npc)
	if npc.branding then
		endBrand(npc)
	end
	npc.model:SetAttribute("BrandStart", nil)
	npc.model:SetAttribute("BrandLock", nil)
end

-- Thinking (THINK seconds apart) -----------------------------------------

local function think(npc: Npc, now: number, params: RaycastParams)
	if npc.ammo <= 0 and not isReloading(npc, now) then
		npc.ammo = npc.gun.holds
	end
	if isRolling(npc, now) or npc.branding then
		return
	end

	npc.target = pickTarget(npc, params)
	local targetRoot = npc.target and aimRoot(npc.target)
	local position = npc.root.Position

	-- Pick what to do with the legs.
	if targetRoot == nil then
		if npc.mode ~= "wander" or npc.goal == nil or flat(npc.goal - position).Magnitude < ARRIVED then
			npc.mode = "wander"
			npc.goal = randomSpot()
		end
	elseif now >= npc.nextRelocate and npc.mode ~= "relocate" then
		npc.mode = "relocate"
		local angle = roll:NextNumber(0, 2 * math.pi)
		local reach = roll:NextNumber(KEEP.near, KEEP.far)
		local spot = targetRoot.Position + Vector3.new(math.cos(angle) * reach, 0, math.sin(angle) * reach)
		npc.goal = keepInYard(spot, YARD_RADIUS)
	elseif npc.mode == "relocate" and (npc.goal == nil or flat(npc.goal - position).Magnitude < ARRIVED or now >= npc.nextRelocate + 2.5) then
		npc.mode = "strafe"
		npc.nextRelocate = now + between(RELOCATE_GAP)
	elseif npc.mode ~= "relocate" then
		npc.mode = "strafe"
	end

	if npc.mode == "strafe" and targetRoot then
		if now >= npc.nextFlip then
			npc.side = -npc.side
			npc.nextFlip = now + between(FLIP_GAP)
		end
		local toward = flat(targetRoot.Position - position)
		local distance = toward.Magnitude
		local ahead = if distance > 1e-3 then toward.Unit else Vector3.new(0, 0, -1)
		local sideways = Vector3.new(-ahead.Z, 0, ahead.X) * npc.side
		local closer = if distance > KEEP.far then 1 elseif distance < KEEP.near then -1 else 0
		local goal, atEdge = keepInYard(position + sideways * STRAFE_STEP + ahead * closer * 4, YARD_RADIUS * 1.2)
		if atEdge then
			npc.side = -npc.side -- the yard's edge: strafe back the other way
		end
		npc.goal = goal
	end

	-- Speed, facing and the attributes Animate reads.
	local facingTarget = npc.mode == "strafe" and targetRoot ~= nil
	local sprinting = npc.mode == "relocate"
	npc.humanoid.WalkSpeed = if sprinting then SPEED.sprint elseif npc.mode == "strafe" then SPEED.strafe else SPEED.wander
	npc.humanoid.AutoRotate = not facingTarget
	npc.model:SetAttribute("Strafe", facingTarget)
	npc.model:SetAttribute("Sprinting", sprinting)
	npc.model:SetAttribute("Aiming", facingTarget and not isReloading(npc, now))
	if npc.goal then
		npc.humanoid:MoveTo(npc.goal)
	end

	if targetRoot == nil then
		return
	end

	-- The Brand, now and then, once the target is close enough for it.
	if now >= npc.nextBrand then
		if startBrand(npc, now, targetRoot, params) then
			return
		end
		npc.nextBrand = now + BRAND_RETRY
	end

	-- Roll out of the line of fire, sideways.
	if now >= npc.nextRoll then
		if roll:NextNumber() < ROLL_CHANCE then
			local toward = flat(targetRoot.Position - position)
			local ahead = if toward.Magnitude > 1e-3 then toward.Unit else npc.root.CFrame.LookVector
			local direction = (Vector3.new(-ahead.Z, 0, ahead.X) * npc.side + ahead * roll:NextNumber(-0.4, 0.2)).Unit
			startRoll(npc, now, direction)
			npc.nextRoll = now + NpcStatus.cooldown(npc.model, between(ROLL_GAP))
			return
		end
		npc.nextRoll = now + 0.5
	end

	-- Hop now and then while on the move.
	if now >= npc.nextJump and npc.humanoid.FloorMaterial ~= Enum.Material.Air then
		npc.humanoid.Jump = true
		npc.nextJump = now + between(JUMP_GAP)
	end

	-- Shoot, once facing the target and able to see it.
	if facingTarget and not isReloading(npc, now) and now >= npc.nextShot then
		local toward = flat(targetRoot.Position - position)
		local look = flat(npc.root.CFrame.LookVector)
		local eye = position + Vector3.new(0, 1.5, 0)
		if
			toward.Magnitude > 1e-3
			and look.Magnitude > 1e-3
			and toward.Unit:Dot(look.Unit) >= math.cos(FACE_TO_SHOOT)
			and canSee(eye, targetRoot.Position + Vector3.new(0, AIM_HEIGHT, 0), params)
		then
			fire(npc, now, targetRoot)
			npc.nextShot = now + NpcStatus.cooldown(npc.model, between(SHOT_GAP))
		end
	end
end

-- Every frame: the Brand's or the roll's push, turning to face the target.
local function frame(npc: Npc, now: number, dt: number)
	-- The Brand, while one is under way: the players' own step turns the body
	-- and says what the push should hold, which here also holds it in the air.
	local brandVelocity = if npc.branding then Movement.Brand.step(npc.rig, now, true) else nil
	if brandVelocity then
		npc.push.VectorVelocity = brandVelocity
		npc.push.MaxAxesForce = Vector3.one * Config.Dash.maxForce
		npc.push.Enabled = true
	elseif npc.branding then
		endBrand(npc)
	elseif isRolling(npc, now) and npc.rollDir then
		local t = 1 - (npc.rollUntil - now) / Config.Roll.duration
		npc.push.VectorVelocity = npc.rollDir * Config.Roll.speed * (1 - 0.6 * t)
		npc.push.Enabled = true
		npc.humanoid.AutoRotate = false
	elseif npc.push.Enabled then
		npc.push.Enabled = false
	end

	local targetRoot = npc.target and aimRoot(npc.target)
	-- Turning through a constraint: writing root.CFrame stops a Humanoid
	-- walking under server authority (Shared.Util.NpcTurn). Let go while a
	-- roll, a Brand or AutoRotate turns the body.
	if targetRoot and not npc.humanoid.AutoRotate and not isRolling(npc, now) and not npc.branding then
		NpcTurn.toward(npc.root, targetRoot.Position - npc.root.Position, TURN_RATE, dt)
	elseif npc.humanoid.AutoRotate or isRolling(npc, now) or npc.branding then
		NpcTurn.release(npc.root)
	else
		NpcTurn.toward(npc.root, nil, TURN_RATE, dt)
	end
end

-- Every frame, stunned too: left unstepped, the last clip (a strafe, a run)
-- would loop on in place.
local function animate(npc: Npc, now: number, dt: number)
	if npc.broken then
		return
	end
	local ok, problem = pcall(Animate.step, npc.rig, now, dt)
	if not ok then
		npc.broken = true
		warn("[Gunslingers] animation stopped for " .. npc.model.Name .. ": " .. tostring(problem))
	end
end

-- A stun lands: a roll or Brand under way stops, the legs stop (Animate
-- reads MoveDirection) and the gun comes down, as a stunned player's does.
-- A reload carries on to its end.
local function interrupt(npc: Npc, now: number)
	if now < npc.rollUntil then
		npc.model:SetAttribute("RollStart", nil) -- or Animate tumbles it on the spot
	end
	npc.rollUntil = now
	npc.push.Enabled = false
	if npc.branding then
		cutBrand(npc)
	end
	npc.humanoid:Move(Vector3.zero)
	npc.model:SetAttribute("Aiming", false)
end

-- Spawning -----------------------------------------------------------------

local function makePush(root: BasePart): LinearVelocity
	local attachment = Instance.new("Attachment")
	attachment.Name = "RollAttachment"
	attachment.Parent = root
	local push = Instance.new("LinearVelocity")
	push.Name = "RollPush"
	push.Attachment0 = attachment
	push.RelativeTo = Enum.ActuatorRelativeTo.World
	push.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	push.ForceLimitsEnabled = true
	push.ForceLimitMode = Enum.ForceLimitMode.PerAxis
	push.MaxAxesForce = Vector3.new(Config.Dash.maxForce, 0, Config.Dash.maxForce)
	push.Enabled = false
	push.Parent = root
	return push
end

local function build(index: number)
	local color = COLORS[(index - 1) % #COLORS + 1]
	local description = Instance.new("HumanoidDescription")
	for _, part in { "TorsoColor", "LeftArmColor", "RightArmColor", "LeftLegColor", "RightLegColor" } do
		(description :: any)[part] = color
	end
	description.HeadColor = Color3.fromRGB(226, 186, 150)
	local model = Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	model.Name = `{TYPE.name} {index}`
	-- Roblox's default animation script comes with the rig; ours (Animate.step) plays instead.
	local defaultAnimate = model:FindFirstChild("Animate")
	if defaultAnimate then
		defaultAnimate:Destroy()
	end

	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None -- EffectsHud draws its own bar
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.BreakJointsOnDeath = false
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid

	model.Parent = folder
	Movement.GunProp.attach(model)
	Movement.GunProp.show(model, true) -- pistol in the hand, always
	-- Cowboy gear, the same pieces players wear (Tables.Looks).
	Dress.wear(model, { Hat = if index % 2 == 0 then "BlackStetson" else "DrifterHat", Boots = "RidingBoots" })
	model:SetAttribute("Armed", true)
	-- Its Brand, and the tag that has clients draw it (Tables.Brands).
	model:SetAttribute("Brand", BRAND)
	model:SetAttribute("Power", 1)
	CollectionService:AddTag(model, Brands.USER_TAG)

	local gun = table.clone(Guns[TYPE.gun or "Peacekeeper"])
	gun.damage *= TYPE.damageScale or 1

	local now = time()
	local npc: Npc = {
		model = model,
		humanoid = humanoid,
		root = root,
		animator = animator,
		rig = { character = model, humanoid = humanoid, root = root, animator = animator },
		record = nil,
		push = makePush(root),
		gun = gun,
		ammo = gun.holds,
		reloadUntil = 0,
		target = nil,
		mode = "wander",
		goal = nil,
		side = if roll:NextNumber() < 0.5 then 1 else -1,
		nextThink = now + roll:NextNumber(0, THINK),
		nextShot = now + between(SHOT_GAP),
		nextRoll = now + between(ROLL_GAP),
		nextJump = now + between(JUMP_GAP),
		nextRelocate = now + between(RELOCATE_GAP),
		nextFlip = now + between(FLIP_GAP),
		rollDir = nil,
		rollUntil = 0,
		nextBrand = now + between(BRAND_GAP),
		branding = false,
		down = false,
		original = {},
		broken = false,
		status = NpcStatus.new(),
	}
	standAt(npc, randomSpot())

	for _, item in model:GetDescendants() do
		if (item:IsA("BasePart") or item:IsA("Decal")) and item ~= root then
			npc.original[item] = (item :: any).Transparency
		end
	end

	npc.record = services.Entities.add(model, {
		type = NPC_TYPE,
		maxHealth = TYPE.health,
		onDeath = function(record)
			-- Knocked out: gone for a moment, then back somewhere in the yard.
			npc.down = true
			npc.target = nil
			npc.push.Enabled = false
			-- Knocked out in the middle of its Brand: it ends here, and the body drops.
			cutBrand(npc)
			npc.humanoid:Move(Vector3.zero)
			services.Entities.setTargetable(record, false)
			task.wait(VANISH_AFTER)
			setShown(npc, false)
			task.wait(RESPAWN)
			for _, name in { "FireAt", "ReloadAt", "RollStart", "RollDir", "Aiming", "Sprinting", "Strafe" } do
				model:SetAttribute(name, nil)
			end
			npc.ammo = gun.holds
			npc.reloadUntil = 0
			npc.rollUntil = 0
			npc.nextBrand = time() + between(BRAND_GAP)
			npc.mode = "wander"
			npc.goal = nil
			standAt(npc, randomSpot())
			services.Entities.restore(record)
			services.Entities.setTargetable(record, true)
			setShown(npc, true)
			npc.down = false
		end,
	})
	if npc.record == nil then
		model:Destroy()
		return
	end
	-- Its Brand's shots are dealt by BrandService, at the gunslinger's damage scale.
	services.BrandService.addNpc(model, npc.record, TYPE.damageScale or 1)
	table.insert(npcs, npc)
end

function Gunslingers.init(registry)
	services = registry
end

function Gunslingers.start()
	folder = Instance.new("Folder")
	folder.Name = "Gunslingers"
	folder.Parent = Workspace
	yardCentre = HomeGround.centre(HOME)
	for index = 1, COUNT do
		build(index)
	end

	RunService.Heartbeat:Connect(function(dt)
		local now = time()
		local params: RaycastParams? = nil
		for _, npc in npcs do
			if npc.down or npc.model.Parent == nil then
				continue
			end
			local stunned, landed = NpcStatus.step(npc.status, npc.model, npc.root)
			if landed then
				interrupt(npc, now)
			end
			if not stunned then
				if now >= npc.nextThink then
					npc.nextThink = now + THINK
					params = params or clearParams()
					think(npc, now, params :: RaycastParams)
				end
				frame(npc, now, dt)
			end
			NpcStatus.scaleWalk(npc.status, npc.model, npc.humanoid)
			animate(npc, now, dt)
		end
	end)
end

return Gunslingers
