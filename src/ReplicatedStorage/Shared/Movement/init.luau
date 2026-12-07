--[[
	Movement: the player's own movement under Roblox's Server Authority.

	The same code runs on the server and on each client, inside
	RunService:BindToSimulation(). The server's result is the truth. The client
	runs a few frames ahead for its own character, so a dash feels instant, and
	Roblox rolls it back and replays it if the server disagrees.

	  Server  steps every player's character (that's what other players see)
	  Client  steps only the local player's character (prediction)

	Each step first reads a stun (Stun: no jumping, and below no new move
	or draw; a dash or roll under way finishes), then runs Sprint.step (is
	the sprint input held), Knock.step (a hit that throws the character: it
	beats every move but the Brand and blocks new ones while it lasts),
	DoubleJump.step (with that augment, a second jump in the air),
	Crouch.step (a slide if moving fast, a crouch otherwise), then
	Roll.step and Dash.step (each may ask for a push; the roll wins and
	blocks the dash, the dash blocks the roll, and a slide blocks both),
	then Brand.step (the ultimate, Q: it beats every other push and blocks
	the rest while it lasts, and its push also holds the body up in the
	air), then Momentum.step (the ground speed climbs and falls over a
	moment, and letting go coasts to a stop on the push), sets the one
	shared push, runs Equip.step (bare hands, the pistols on key 1 or the
	long gun on key 2, never both), Gun.step (the pistols' aim, fire,
	reload and Burst Fire once they are drawn), LongGun.step (the same for
	the long gun, with its signature on Z) and Facing.step (while either is
	out, face where the camera looks), then Animate.step (which clips
	play). Looks that don't change the game (dust, FOV punch, the touch
	buttons, the aim camera and crosshair) are in the client's
	MovementController and AimController, outside the simulation.

	The Body tree's augments that change these moves (Double Jump, Double
	Roll) are read from the Player's Augments attribute (Progression/Augments)
	into the rig whenever it changes, on both sides, never in the step.

	Roblox syncs only the first 64 attributes on a character, so the press
	edges share one number (Presses), on/off flags are nil when off, and the
	server warns when a character nears the limit (Util/AttributeBudget).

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

local Augments = require(script.Parent.Progression.Augments)
local AttributeBudget = require(script.Parent.Util.AttributeBudget)

local Animate = require(script.Animate)
local Brand = require(script.Brand)
local Config = require(script.Config)
local Crouch = require(script.Crouch)
local Dash = require(script.Dash)
local DoubleJump = require(script.DoubleJump)
local Energy = require(script.Energy)
local Equip = require(script.Equip)
local Facing = require(script.Facing)
local Gun = require(script.Gun)
local Magazine = require(script.Magazine)
local GunProp = require(script.GunProp)
local Inputs = require(script.Inputs)
local Knock = require(script.Knock)
local Warp = require(script.Warp)
local LongGun = require(script.LongGun)
local LongGunProp = require(script.LongGunProp)
local Momentum = require(script.Momentum)
local Ride = require(script.Ride)
local Roll = require(script.Roll)
local Sprint = require(script.Sprint)
local Stun = require(script.Stun)

local ACTIONS = { "Jump", "Sprint", "Dash", "Roll", "Fire", "Aim", "Equip", "EquipLong", "Crouch", "Reload", "Brand", "Burst" }

export type Rig = {
	player: Player,
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	animator: Animator,
	push: LinearVelocity,
	jumpAction: InputAction?, -- Double Jump's press (the Humanoid does the ordinary jump)
	dashAction: InputAction?,
	rollAction: InputAction?,
	fireAction: InputAction?,
	aimAction: InputAction?,
	sprintAction: InputAction?,
	equipAction: InputAction?,
	equipLongAction: InputAction?, -- key 2, the long gun
	crouchAction: InputAction?,
	reloadAction: InputAction?,
	brandAction: InputAction?,
	burstAction: InputAction?,
	mount: Ride.Mount?, -- the horse under the saddle this character sits in (set outside the simulation)
	-- Slotted augments (set outside the simulation, from the Player attribute):
	doubleJump: boolean,
	doubleRoll: boolean,
	attributeWatch: RBXScriptConnection?, -- server: AttributeBudget's count of this character
}

local Movement = {}
Movement.Config = Config
Movement.Inputs = Inputs
Movement.Dash = Dash
Movement.DoubleJump = DoubleJump
Movement.Energy = Energy
Movement.Roll = Roll
Movement.Gun = Gun
Movement.Magazine = Magazine
Movement.Equip = Equip
Movement.Facing = Facing
Movement.Crouch = Crouch
Movement.Momentum = Momentum
Movement.GunProp = GunProp
Movement.LongGun = LongGun
Movement.LongGunProp = LongGunProp
Movement.Brand = Brand
Movement.Ride = Ride
Movement.Knock = Knock
Movement.Warp = Warp
Movement.Stun = Stun

local WAIT = 10 -- seconds to wait for character parts before giving up on a spawn

local isServer = RunService:IsServer()
local rigs: { [Player]: Rig } = {}
local started = false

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

-- The augments are kept on the rig, read when the attribute changes rather than
-- every step. Both sides read the same replicated attribute.
local function readAugments(rig: Rig)
	rig.doubleJump = Augments.has(rig.player, DoubleJump.ID)
	rig.doubleRoll = Augments.has(rig.player, Roll.DOUBLE_ROLL_ID)
end

local function removeRig(player: Player, character: Model?)
	local rig = rigs[player]
	if rig and (character == nil or rig.character == character) then
		if rig.attributeWatch then
			rig.attributeWatch:Disconnect()
		end
		rigs[player] = nil
	end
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

	local rig: Rig = {
		player = player,
		character = character,
		humanoid = humanoid,
		root = root,
		animator = animator,
		push = push,
		jumpAction = actions.Jump,
		dashAction = actions.Dash,
		rollAction = actions.Roll,
		fireAction = actions.Fire,
		aimAction = actions.Aim,
		sprintAction = actions.Sprint,
		equipAction = actions.Equip,
		equipLongAction = actions.EquipLong,
		crouchAction = actions.Crouch,
		reloadAction = actions.Reload,
		brandAction = actions.Brand,
		burstAction = actions.Burst,
		mount = nil,
		doubleJump = false,
		doubleRoll = false,
		attributeWatch = nil,
	}
	readAugments(rig) -- before the rig steps: it errors on a broken attribute
	removeRig(player, nil) -- a rig left from an earlier spawn
	if isServer then
		rig.attributeWatch = AttributeBudget.watch(character)
	end
	rigs[player] = rig
	-- A saddle: Ride drives the horse while seated (Instance.Parent, which
	-- finding the horse needs, has no simulation access, so it's done here).
	local function seatChanged()
		rig.mount = Ride.find(humanoid.SeatPart)
	end
	humanoid:GetPropertyChangedSignal("SeatPart"):Connect(seatChanged)
	seatChanged()
end

local function watchPlayer(player: Player)
	if isServer then
		Inputs.build(player)
		-- Sprint is on Left Shift, which is also Roblox's shift-lock key.
		player.DevEnableMouseLock = false
		-- Camera zoom limits (Config.Camera). Set here on the server: set only
		-- from the client they didn't hold (measured 2026-11-30: the camera sat
		-- at Roblox's default 12.5 studs with a max of 6).
		player.CameraMinZoomDistance = Config.Camera.minZoom
		player.CameraMaxZoomDistance = Config.Camera.maxZoom
		player.CharacterAppearanceLoaded:Connect(function(character)
			GunProp.attach(character)
		end)
	end
	player:GetAttributeChangedSignal(Augments.ATTRIBUTE):Connect(function()
		local rig = rigs[player]
		if rig then
			readAugments(rig)
		end
	end)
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

			-- Moved somewhere else (Warp: the Judge's hall and back) before anything else runs.
			Warp.step(rig)

			local stunned = Stun.step(rig)

			-- In the saddle: the horse moves, not the feet. Nothing that pushes
			-- or turns the character's root may run (it is welded to the horse,
			-- so Facing would spin the horse); the pistols still work.
			if rig.mount and Ride.isRiding(rig) then
				Ride.step(rig, deltaTime)
				Energy.step(character, now, deltaTime, false) -- the rider's own energy only refills
				DoubleJump.step(rig, now, true) -- no air jump, but jumping off starts a fresh time in the air
				if rig.push.Enabled then
					rig.push.Enabled = false
				end
				local firedAt = Gun.firedAt(character)
				local shooting = firedAt ~= nil and now - firedAt < Config.Gun.fireSeconds
				Equip.step(rig, now, shooting or Gun.isBursting(character, now) or LongGun.isBusy(character, now) or stunned)
				local ready = Equip.isReady(character, now)
				Gun.step(rig, now, not ready, ready)
				local longReady = LongGun.isReady(character, now)
				LongGun.step(rig, now, not longReady, longReady)
				Facing.step(rig, false)
				Animate.step(rig, now, deltaTime)
				continue
			end

			Sprint.step(rig)

			-- The Brand (Q) already under way from earlier steps blocks every
			-- other move; one starting this step blocks them from the next.
			local branding = Brand.isActive(character, now)

			-- Thrown by a hit (Knock): no new move can start until it is over.
			local knockVelocity, knockUp = Knock.step(rig, now)
			local knocked = knockVelocity ~= nil

			DoubleJump.step(rig, now, branding or knocked or stunned)

			-- Crouch and slide (Left Ctrl): a slide if moving fast, a crouch otherwise.
			-- A roll or dash already under way blocks both, and a slide blocks them.
			local speed, heading = Momentum.travel(rig)
			local slideVelocity = Crouch.step(
				rig,
				now,
				Sprint.wantsRun(rig),
				Roll.isActive(character, now) or Dash.isActive(character, now) or branding or knocked or stunned,
				speed,
				heading
			)
			local sliding = Crouch.isSliding(character)

			local rollVelocity = Roll.step(
				rig,
				now,
				sliding or Dash.isActive(character, now) or branding or knocked or stunned,
				Momentum.wishSpeed(character)
			)
			local dashVelocity = Dash.step(rig, now, sliding or Roll.isActive(character, now) or branding or knocked or stunned)

			-- After the slide's step, which may hand AutoRotate back as a slide
			-- ends; the Brand holds it off again. It can't start mid Burst Fire
			-- or mid long-gun signature, whose shots are already on their way,
			-- or while thrown.
			local brandVelocity = Brand.step(
				rig,
				now,
				Roll.isActive(character, now)
					or Dash.isActive(character, now)
					or Gun.isBursting(character, now)
					or LongGun.isSignature(character, now)
					or knocked
			)
			branding = brandVelocity ~= nil
			-- A knock beats the player's own moves; the Brand under way beats it.
			if branding then
				knockUp = false
			end
			local carried = brandVelocity or knockVelocity or rollVelocity or dashVelocity or slideVelocity

			-- Walking pace: climbs and falls over a moment. With nothing held and
			-- no move under way it returns the coast for the push to hold. The
			-- Brand's climb and a knock's lift aren't ground speed: only the
			-- flat part is handed on.
			local paceFrom = if brandVelocity or knocked then carried * Vector3.new(1, 0, 1) else carried
			local coast = Momentum.step(rig, deltaTime, paceFrom)
			local velocity = carried or coast

			local push = rig.push
			if velocity then
				push.VectorVelocity = velocity
			end
			if push.Enabled ~= (velocity ~= nil) then
				push.Enabled = velocity ~= nil
			end
			-- Only the Brand and a knock's lift push up and down; everything
			-- else leaves that to gravity.
			local force = Config.Dash.maxForce
			local axes = Vector3.new(force, if branding or knockUp then force else 0, force)
			if push.MaxAxesForce ~= axes then
				push.MaxAxesForce = axes
			end

			local rolling = Roll.isActive(character, now)
			local running = Sprint.isRunning(rig)
			-- Running drains energy: only while actually covering ground (not
			-- pushing into a wall) and not mid roll, dash, knock or Brand, which
			-- paid as they started or aren't the legs. Empty is winded, and
			-- Sprint won't run again until it has recovered.
			local draining = running
				and speed > 4
				and not rolling
				and not Dash.isActive(character, now)
				and not branding
				and not knocked
			Energy.step(character, now, deltaTime, draining)

			-- Bare hands, the pistols (key 1) or the long gun (key 2). Not
			-- mid-roll, not while a shot or signature of either is playing,
			-- and not during the Brand. A swap cuts a reload short (Gun, LongGun).
			local firedAt = Gun.firedAt(character)
			local shooting = firedAt ~= nil and now - firedAt < Config.Gun.fireSeconds
			Equip.step(
				rig,
				now,
				rolling
					or shooting
					or Gun.isBursting(character, now)
					or LongGun.isBusy(character, now)
					or branding
					or stunned
			)

			local ready = Equip.isReady(character, now)
			Gun.step(rig, now, rolling or running or branding or not ready, ready and not rolling and not branding)
			local longReady = LongGun.isReady(character, now)
			LongGun.step(
				rig,
				now,
				rolling or running or branding or not longReady,
				longReady and not rolling and not branding
			)

			-- Pistols or long gun out: the character faces where the camera
			-- looks (Fortnite style, Config.Aim), except while it sprints or
			-- rolls. A slide keeps facing where it goes unless the gun is up.
			-- The Brand turns the body itself.
			Facing.step(
				rig,
				(Equip.isArmed(character) or LongGun.isOut(character))
					and not rolling
					and not running
					and not branding
					and (not sliding or Gun.isRaised(character, now) or LongGun.isRaised(character, now))
			)

			-- Strolling: walking with the guns drawn but down, nothing else going on.
			local planar = rig.root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
			local strolling = planar.Magnitude > Config.Locomotion.idleBelow
				and Equip.isReady(character, now)
				and not running
				and not rolling
				and not branding
				and not Crouch.isCrouched(character)
				and carried == nil
				and not Gun.isRaised(character, now)
				and not Gun.isReloading(character, now)
				and not Gun.isBursting(character, now)
			Gun.flourish(rig, now, strolling)

			Animate.step(rig, now, deltaTime)
		end
	end)
end

return Movement
