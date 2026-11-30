--[[
	Movement: the player's own movement under Roblox's Server Authority.

	The same code runs on the server and on each client, inside
	RunService:BindToSimulation(). The server's result is the truth. The client
	runs a few frames ahead for its own character, so a dash feels instant, and
	Roblox rolls it back and replays it if the server disagrees.

	  Server  steps every player's character (that's what other players see)
	  Client  steps only the local player's character (prediction)

	Each step runs Sprint.step (is the sprint input held), Crouch.step (a
	slide if moving fast, a crouch otherwise), then Roll.step and Dash.step
	(each may ask for a push; the roll wins and blocks the dash, the dash
	blocks the roll, and a slide blocks both), then Momentum.step (the ground
	speed climbs and falls over a moment, and letting go coasts to a stop on
	the push), sets the one shared push, runs Equip.step (bare hands or pistol, key 1), Gun.step (aim
	and fire once the pistols are drawn, animation only for now) and
	Facing.step (while the guns are up, face where the camera looks), then
	Animate.step (which clips play). Looks that don't change the game (dust,
	FOV punch, the touch buttons, the aim camera and crosshair) are in the
	client's MovementController and AimController, outside the simulation.

	Rules inside the simulation (Roblox server authority docs):
	  - only members marked "Simulation Access"; no yields, no Destroy
	  - time() for timing (synced and rewound), never tick() or os.clock()
	  - state that must survive a rollback lives in attributes on the character
	  - never keep an AnimationTrack between frames; look it up by animation id

	Needs Workspace.AuthorityMode = Server. Started by Server/Main and
	Client/Main with Movement.start().
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Animate = require(script.Animate)
local Config = require(script.Config)
local Crouch = require(script.Crouch)
local Dash = require(script.Dash)
local Equip = require(script.Equip)
local Facing = require(script.Facing)
local Gun = require(script.Gun)
local GunProp = require(script.GunProp)
local Inputs = require(script.Inputs)
local Momentum = require(script.Momentum)
local Roll = require(script.Roll)
local Sprint = require(script.Sprint)

local ACTIONS = { "Sprint", "Dash", "Roll", "Fire", "Aim", "Equip", "CamStyle", "Crouch" }

export type Rig = {
	player: Player,
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	animator: Animator,
	push: LinearVelocity,
	dashAction: InputAction?,
	rollAction: InputAction?,
	fireAction: InputAction?,
	aimAction: InputAction?,
	sprintAction: InputAction?,
	equipAction: InputAction?,
	camStyleAction: InputAction?,
	crouchAction: InputAction?,
}

local Movement = {}
Movement.Config = Config
Movement.Inputs = Inputs
Movement.Dash = Dash
Movement.Roll = Roll
Movement.Gun = Gun
Movement.Equip = Equip
Movement.Facing = Facing
Movement.Crouch = Crouch
Movement.Momentum = Momentum
Movement.GunProp = GunProp

local WAIT = 10 -- seconds to wait for character parts before giving up on a spawn

local isServer = RunService:IsServer()
local rigs: { [Player]: Rig } = {}
local started = false

-- TEMPORARY (2026-11-30): aim diagnostics, Studio only. While a character is
-- locked to the camera (aiming) and moving, a line is printed to the Output
-- every 30 steps for each direction of travel (fwd, side, back), from the
-- server and from the predicting client. Remove once the "aim glitches when
-- walking sideways or backward" bug is fixed.
--   yawOff      how far the body had turned away from the camera's direction
--               since the last step, before Facing turns it back (degrees)
--   camTurn     how far the camera itself turned in that step
--   autoRotate  steps on which Humanoid.AutoRotate was found switched on
--   resim       steps that were replays after the server corrected the client
--   velOff      angle between the velocity and the move input (degrees)
local AIM_DIAG = RunService:IsStudio()
local diagSide = if isServer then "server" else "client"
local diagBuckets: { [any]: { [string]: any } } = setmetatable({}, { __mode = "k" }) :: any
local diagLastLook: { [any]: Vector3 } = setmetatable({}, { __mode = "k" }) :: any

local function diagFlush(name: string, b: any)
	if b.steps > 0 then
		print(
			string.format(
				"[AimDiag %s] %-4s steps=%d resim=%d | yawOff avg=%.1f max=%.1f | camTurn max=%.1f | autoRotate on=%d | velOff max=%.0f | speed %.1f..%.1f | pace %.1f..%.1f | walkSpeed %.1f..%.1f | notRunning=%d | backpedal on=%d",
				diagSide,
				name,
				b.steps,
				b.resim,
				b.yawSum / b.steps,
				b.yawMax,
				b.camMax,
				b.autoRotate,
				b.velMax,
				b.speedMin,
				b.speedMax,
				b.paceMin,
				b.paceMax,
				b.walkMin,
				b.walkMax,
				b.notRunning,
				b.backpedal
			)
		)
	end
end

local function diagNew(): any
	return {
		steps = 0,
		resim = 0,
		yawSum = 0,
		yawMax = 0,
		camMax = 0,
		autoRotate = 0,
		velMax = 0,
		speedMin = math.huge,
		speedMax = 0,
		paceMin = math.huge,
		paceMax = 0,
		walkMin = math.huge,
		walkMax = 0,
		notRunning = 0,
		backpedal = 0,
	}
end

-- Called just before Facing.step. `locked`: the character is about to be turned to the camera.
local function aimDiag(rig: Rig, locked: boolean)
	local buckets = diagBuckets[rig]
	if buckets == nil then
		buckets = {}
		diagBuckets[rig] = buckets
	end
	local move = rig.humanoid.MoveDirection
	local state = if locked then rig.player:GetCameraState() else nil
	local camera = state and state.CFrame
	if not locked or camera == nil or move.Magnitude < 0.1 then
		for name, b in buckets do
			diagFlush(name, b)
			buckets[name] = nil
		end
		diagLastLook[rig] = nil
		return
	end
	local look = Vector3.new(camera.LookVector.X, 0, camera.LookVector.Z).Unit
	local facing = rig.root.CFrame.LookVector
	facing = Vector3.new(facing.X, 0, facing.Z).Unit
	local along = move.Unit:Dot(look)
	local name = if along > 0.6 then "fwd" elseif along < -0.6 then "back" else "side"
	local b = buckets[name]
	if b == nil then
		b = diagNew()
		buckets[name] = b
	end
	if RunService:IsResimulating() then
		b.resim += 1
		return
	end
	local yawOff = math.deg(math.acos(math.clamp(facing:Dot(look), -1, 1)))
	local last = diagLastLook[rig]
	local camTurn = if last then math.deg(math.acos(math.clamp(last:Dot(look), -1, 1))) else 0
	diagLastLook[rig] = look
	local v = rig.root.AssemblyLinearVelocity
	local flat = Vector3.new(v.X, 0, v.Z)
	local speed = flat.Magnitude
	local velOff = if speed > 0.5 then math.deg(math.acos(math.clamp(flat.Unit:Dot(move.Unit), -1, 1))) else 0
	local pace = (rig.character:GetAttribute("Pace") :: number?) or 0
	local walkSpeed = rig.humanoid.WalkSpeed
	b.steps += 1
	b.yawSum += yawOff
	b.yawMax = math.max(b.yawMax, yawOff)
	b.camMax = math.max(b.camMax, camTurn)
	if rig.humanoid.AutoRotate then
		b.autoRotate += 1
	end
	b.velMax = math.max(b.velMax, velOff)
	b.speedMin = math.min(b.speedMin, speed)
	b.speedMax = math.max(b.speedMax, speed)
	b.paceMin = math.min(b.paceMin, pace)
	b.paceMax = math.max(b.paceMax, pace)
	b.walkMin = math.min(b.walkMin, walkSpeed)
	b.walkMax = math.max(b.walkMax, walkSpeed)
	if rig.humanoid:GetState() ~= Enum.HumanoidStateType.Running then
		b.notRunning += 1
	end
	if rig.character:GetAttribute("Backpedal") == true then
		b.backpedal += 1
	end
	if b.steps >= 30 then
		diagFlush(name, b)
		buckets[name] = nil
	end
end

-- Server: the push the dash and the roll share, one per character.
local function makePush(root: BasePart): LinearVelocity
	local attachment = Instance.new("Attachment")
	attachment.Name = "MoveAttachment"
	attachment.Parent = root

	local push = Instance.new("LinearVelocity")
	push.Name = "MovePush"
	push.Attachment0 = attachment
	push.RelativeTo = Enum.ActuatorRelativeTo.World
	push.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	push.ForceLimitsEnabled = true -- MaxAxesForce only counts with this on
	push.ForceLimitMode = Enum.ForceLimitMode.PerAxis
	push.MaxAxesForce = Vector3.new(Config.Dash.maxForce, 0, Config.Dash.maxForce)
	push.Enabled = false
	push.Parent = root
	return push
end

local function addRig(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", WAIT) :: Humanoid?
	local root = character:WaitForChild("HumanoidRootPart", WAIT) :: BasePart?
	if humanoid == nil or root == nil then
		return
	end
	local animator = humanoid:WaitForChild("Animator", WAIT) :: Animator?
	if animator == nil then
		return
	end

	local push: LinearVelocity?
	local actions: { [string]: InputAction? } = {}
	if isServer then
		push = makePush(root)
		-- Placeholder revolver in the right hand. It is attached again once
		-- the avatar's own body parts load (see watchPlayer), since those
		-- replace the hand it was welded to.
		if character:WaitForChild("RightHand", WAIT) then
			GunProp.attach(character)
		end
		for _, name in ACTIONS do
			actions[name] = Inputs.find(player, name)
		end
	else
		push = root:WaitForChild("MovePush", WAIT) :: LinearVelocity?
		for _, name in ACTIONS do
			actions[name] = Inputs.waitFor(player, name, WAIT)
		end
	end
	if push == nil or player.Character ~= character then
		return
	end

	rigs[player] = {
		player = player,
		character = character,
		humanoid = humanoid,
		root = root,
		animator = animator,
		push = push,
		dashAction = actions.Dash,
		rollAction = actions.Roll,
		fireAction = actions.Fire,
		aimAction = actions.Aim,
		sprintAction = actions.Sprint,
		equipAction = actions.Equip,
		camStyleAction = actions.CamStyle,
		crouchAction = actions.Crouch,
	}
end

local function removeRig(player: Player, character: Model?)
	local rig = rigs[player]
	if rig and (character == nil or rig.character == character) then
		rigs[player] = nil
	end
end

local function watchPlayer(player: Player)
	if isServer then
		Inputs.build(player)
		-- Sprint is on Left Shift, which is also Roblox's shift-lock key.
		player.DevEnableMouseLock = false
		player.CharacterAppearanceLoaded:Connect(function(character)
			GunProp.attach(character)
		end)
	end
	player.CharacterAdded:Connect(function(character)
		addRig(player, character)
	end)
	player.CharacterRemoving:Connect(function(character)
		removeRig(player, character)
	end)
	if player.Character then
		task.spawn(addRig, player, player.Character)
	end
end

function Movement.start()
	if started then
		return
	end
	started = true

	if isServer then
		Players.PlayerAdded:Connect(watchPlayer)
		Players.PlayerRemoving:Connect(function(player)
			removeRig(player, nil)
		end)
		for _, player in Players:GetPlayers() do
			watchPlayer(player)
		end
	else
		watchPlayer(Players.LocalPlayer)
	end

	-- Rigs leave the table on CharacterRemoving, outside the simulation
	-- (Instance.Parent has no simulation access, so it isn't checked here).
	RunService:BindToSimulation(function(deltaTime: number)
		local now = time()
		for _, rig in rigs do
			local character = rig.character
			Sprint.step(rig)

			-- Crouch and slide (Left Ctrl): a slide if moving fast, a crouch otherwise.
			-- A roll or dash already under way blocks both, and a slide blocks them.
			local speed, heading = Momentum.travel(rig)
			local slideVelocity = Crouch.step(
				rig,
				now,
				Sprint.wantsRun(rig),
				Roll.isActive(character, now) or Dash.isActive(character, now),
				speed,
				heading
			)
			local sliding = Crouch.isSliding(character)

			local rollVelocity =
				Roll.step(rig, now, sliding or Dash.isActive(character, now), Momentum.wishSpeed(character))
			local dashVelocity = Dash.step(rig, now, sliding or Roll.isActive(character, now))
			local carried = rollVelocity or dashVelocity or slideVelocity

			-- Walking pace: climbs and falls over a moment. With nothing held and
			-- no move under way it returns the coast for the push to hold.
			local coast = Momentum.step(rig, deltaTime, carried)
			local velocity = carried or coast

			local push = rig.push
			if velocity then
				push.VectorVelocity = velocity
			end
			if push.Enabled ~= (velocity ~= nil) then
				push.Enabled = velocity ~= nil
			end

			local rolling = Roll.isActive(character, now)
			local running = Sprint.isRunning(rig)

			-- Bare hands or pistols (key 1). Not mid-roll, and not while a shot is playing.
			local firedAt = Gun.firedAt(character)
			local shooting = firedAt ~= nil and now - firedAt < Config.Gun.fireSeconds
			Equip.step(rig, now, rolling or shooting)

			-- Camera style (V): shooter "shoulder" aiming, or the anime "free" camera
			-- (hip shots only, the character keeps facing where it moves).
			Facing.styleStep(rig)
			local free = Facing.isFree(character)

			Gun.step(rig, now, rolling or running or not Equip.isReady(character, now), not free)

			if AIM_DIAG then
				-- TEMPORARY: see aimDiag above. Never allowed to break the step.
				-- (Same test as the Facing.step line below.)
				local locked = Gun.isRaised(character, now) and not rolling and not running and not free
				local ok, problem = pcall(aimDiag, rig, locked)
				if not ok then
					AIM_DIAG = false
					print("[AimDiag " .. diagSide .. "] stopped: " .. tostring(problem))
				end
			end

			-- While the guns are up the character faces where the camera looks.
			Facing.step(rig, Gun.isRaised(character, now) and not rolling and not running and not free)

			-- Strolling: walking with the guns drawn but down, nothing else going on.
			local planar = rig.root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
			local strolling = planar.Magnitude > Config.Locomotion.idleBelow
				and Equip.isReady(character, now)
				and not running
				and not rolling
				and not Crouch.isCrouched(character)
				and carried == nil
				and not Gun.isRaised(character, now)
			Gun.flourish(rig, now, strolling)

			Animate.step(rig, now)
		end
	end)
end

return Movement
