--[[
	MovementController (client)
	The looks of movement, drawn on this device only. The movement itself
	(dash and roll pushes, clip choice) runs in Shared.Movement inside the
	simulation.

	  Dust      a puff at the feet when any character starts a dash or a roll,
	            and a second puff as a roll comes up onto one knee; a small
	            kick when one double jumps (the Double Jump augment)
	  FOV punch a quick widen-and-return when you dash; softer and longer for a
	            roll; a tiny one for each of your own shots; a wide one for
	            your own Brand
	  Buttons   the phone pad's Roll, Crouch and Sprint, and Fire, Aim and
	            Burst while a gun is out (Hud.padButton, phones only), each
	            its input action's Touch binding; Fire shows the gun in hand.
	            The Jump input's is Roblox's own jump button (no new button
	            for Double Jump). Dash, the Brand and Load are the HUD's.
	  Turning   while the simulation holds the character's facing (locked to the
	            camera while aiming, or committed to a roll or slide), Roblox's
	            own turning is switched off from this device as well. Movement
	            sets Humanoid.AutoRotate = false inside the simulation, but that
	            does not last. Measured in play on 2026-11-30: AutoRotate was
	            back on at the start of every step, on the server and the
	            client, and the body turned 20 to 34 degrees toward the move
	            direction each step before Facing turned it back to the
	            camera. Walking forward the two agree; sideways or backward
	            the character shook. Under Server Authority the value this
	            device holds OUTSIDE the simulation is what gets applied each
	            step, on the server too. So here, outside the simulation:
	            AutoRotate off while the facing is held, and
	            UserGameSettings.RotationType set to CameraRelative while it
	            is locked to the camera (what shift lock and first person
	            use). With both, the same test read 0.0 degrees of unwanted
	            turning and AutoRotate off on every step. (The two went in
	            together; AutoRotate alone may be enough.) The step or two
	            between the lock starting in the simulation and the next
	            frame here can still turn once.

	A move is noticed by its DashStart, RollStart or AirJump attribute
	changing. If the server rolls a predicted move back, the puff has already
	played; it's small enough not to matter.

	To build:
	  [ ] Drawn dust flipbook and speed lines (Anime look page) instead of the stock smoke
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Movement = require(ReplicatedStorage.Shared.Movement)
local SmokeFx = require(script.Parent.SmokeController.SmokeFx)

local Config = Movement.Config
local DashLook = Config.DashLook
local RollLook = Config.RollLook
local BrandLook = Config.BrandLook
local DoubleJumpLook = Config.DoubleJumpLook

local MovementController = {}

local localPlayer = Players.LocalPlayer
local controllers -- every other controller, by name (set in init)
-- A move first seen later than this after it began (streamed in, a slow frame) gets no puff.
local FRESH_SECONDS = 0.3
local JUMP_WAIT = 30 -- seconds to wait for the server's Jump input
local lastDashSeen: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local lastRollSeen: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local lastAirJumpSeen: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local rollRecovered: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local lastSlideSeen: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local slideDusted: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local lastBrandSeen: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local lastShotSeen: number? = nil
local lastLongShotSeen: number? = nil
local firstKickAt: number? = nil
local secondKickAt: number? = nil

-- One FOV punch at a time; a new one replaces the last. This module only
-- works out how many degrees the punch adds right now; AimController sets
-- the camera's field of view (base, minus the aim zoom, plus this).
local punch: { startedAt: number, degrees: number, seconds: number }? = nil
local punchDegrees = 0

-- The pad's gun buttons (Fire, Aim, Burst), shown while the pistols or the long gun are out.
local PISTOL_ICON = "revolver"
local LONG_GUN_ICON = "rifle" -- for a long gun whose table names no icon
local gunButtons: { [string]: any } = {} -- Hud.PadButton by action
local gunButtonsShown: boolean? = nil
local fireIcon: string? = nil

local function updateGunButtons()
	local fire = gunButtons.Fire
	if fire == nil then
		return
	end
	local character = localPlayer.Character
	local pistols = character ~= nil and Movement.Equip.isArmed(character)
	local long = if character and not pistols and Movement.LongGun.isOut(character) then Movement.LongGun.of(character) else nil
	local armed = pistols or long ~= nil
	if armed ~= gunButtonsShown then
		gunButtonsShown = armed
		for _, button in gunButtons do
			button.setVisible(armed)
		end
	end
	local icon = if long then long.gun.icon or LONG_GUN_ICON else PISTOL_ICON
	if armed and icon ~= fireIcon then
		fireIcon = icon
		fire.setIcon(icon)
	end
end

-- Turning (see the header). `turnHeld`: was the facing held last frame.
local UserGameSettings = UserSettings():GetService("UserGameSettings")
local turnHeld = false
local cameraLocked = false

local function updateTurning()
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if character == nil or humanoid == nil then
		turnHeld = false
		return
	end
	local locked = character:GetAttribute("AimLock") == true
	local held = locked
		or character:GetAttribute("RollLock") == true
		or character:GetAttribute("SlideLock") == true
		or character:GetAttribute("BrandLock") == true

	if held then
		if humanoid.AutoRotate then
			humanoid.AutoRotate = false
		end
	elseif turnHeld then
		humanoid.AutoRotate = true
	end
	turnHeld = held

	if locked then
		if UserGameSettings.RotationType ~= Enum.RotationType.CameraRelative then
			UserGameSettings.RotationType = Enum.RotationType.CameraRelative
		end
	elseif cameraLocked then
		UserGameSettings.RotationType = Enum.RotationType.MovementRelative
	end
	cameraLocked = locked
end

local function feetPosition(character: Model): Vector3?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if humanoid == nil or root == nil then
		return nil
	end
	return root.Position - Vector3.new(0, humanoid.HipHeight + root.Size.Y / 2, 0)
end

local MOVE_DUST = Color3.fromRGB(196, 168, 128) -- the sand it is kicked from; SmokeFx.dust tones it (Smoke rule 5)

local function dustAt(position: Vector3, count: number)
	local attachment = Instance.new("Attachment")
	attachment.WorldPosition = position
	local dust = Instance.new("ParticleEmitter")
	dust.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	dust.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(1, 3),
	})
	dust.Lifetime = NumberRange.new(0.35, 0.6)
	dust.Speed = NumberRange.new(4, 9)
	dust.SpreadAngle = Vector2.new(80, 15)
	dust.EmissionDirection = Enum.NormalId.Top
	dust.Drag = 6
	dust.Rate = 0
	SmokeFx.style(dust, SmokeFx.dust(MOVE_DUST)) -- soft smoke (Shared.Tables.Smoke)
	dust.Parent = attachment
	attachment.Parent = Workspace.Terrain
	dust:Emit(count)
	Debris:AddItem(attachment, 1)
end

local function puffDust(character: Model, count: number)
	local feet = feetPosition(character)
	if feet then
		dustAt(feet, count)
	end
end

local function startFovPunch(degrees: number, seconds: number)
	punch = { startedAt = os.clock(), degrees = degrees, seconds = seconds }
end

local function updateFovPunch()
	if punch == nil then
		punchDegrees = 0
		return
	end
	local t = (os.clock() - punch.startedAt) / punch.seconds
	if t >= 1 then
		punch = nil
		punchDegrees = 0
	else
		punchDegrees = punch.degrees * math.sin(math.pi * t)
	end
end

-- Degrees the dash, roll or shot punch adds to the field of view right now.
function MovementController.fovPunch(): number
	return punchDegrees
end

local function watchMoves()
	local now = time()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character == nil then
			continue
		end

		local dashStarted = Movement.Dash.startedAt(character)
		if dashStarted and dashStarted ~= lastDashSeen[character] then
			lastDashSeen[character] = dashStarted
			if now - dashStarted < FRESH_SECONDS then
				puffDust(character, DashLook.dustCount)
				if player == localPlayer then
					startFovPunch(DashLook.fovPunch, DashLook.fovSeconds)
				end
			end
		end

		local rollStarted = Movement.Roll.startedAt(character)
		if rollStarted then
			if rollStarted ~= lastRollSeen[character] then
				lastRollSeen[character] = rollStarted
				if now - rollStarted < FRESH_SECONDS then
					puffDust(character, RollLook.dustCount)
					if player == localPlayer then
						startFovPunch(RollLook.fovPunch, RollLook.fovSeconds)
					end
				end
			end
			local sinceStart = now - rollStarted
			if rollRecovered[character] ~= rollStarted and sinceStart >= RollLook.recoverAt then
				rollRecovered[character] = rollStarted
				if sinceStart < RollLook.recoverAt + FRESH_SECONDS then
					puffDust(character, RollLook.recoverDustCount)
				end
			end
		end

		local airJumped = Movement.DoubleJump.jumpedAt(character)
		if airJumped and airJumped ~= lastAirJumpSeen[character] then
			lastAirJumpSeen[character] = airJumped
			if now - airJumped < FRESH_SECONDS then
				puffDust(character, DoubleJumpLook.dustCount)
			end
		end

		-- Your own Brand (the ultimate): a wide FOV punch as it lifts off. Its
		-- wind, dust and light are BrandController's.
		if player == localPlayer then
			local brandStarted = Movement.Brand.startedAt(character)
			if brandStarted and brandStarted ~= lastBrandSeen[character] then
				lastBrandSeen[character] = brandStarted
				if now - brandStarted < FRESH_SECONDS then
					startFovPunch(BrandLook.fovPunch, BrandLook.fovSeconds)
				end
			end
		end

		-- A slide kicks up dust as it starts, and a little more along the way.
		local slideStarted = Movement.Crouch.slidAt(character)
		if slideStarted then
			if slideStarted ~= lastSlideSeen[character] then
				lastSlideSeen[character] = slideStarted
				slideDusted[character] = slideStarted
				if now - slideStarted < FRESH_SECONDS then
					puffDust(character, Config.Slide.dustCount)
					if player == localPlayer then
						startFovPunch(Config.Slide.fovPunch, Config.Slide.fovSeconds)
					end
				end
			elseif Movement.Crouch.isSliding(character) and now - (slideDusted[character] or 0) > 0.15 then
				slideDusted[character] = now
				puffDust(character, 4)
			end
		end
	end

	-- Your own shots kick the camera a little. The FOV punch is shared, so a
	-- shot doesn't cut into a dash or roll punch that is still playing.
	local character = localPlayer.Character
	local firedAt = character and Movement.Gun.firedAt(character)
	if firedAt and firedAt ~= lastShotSeen then
		lastShotSeen = firedAt
		if now - firedAt < 0.2 then
			-- one kick as each pistol goes off
			firstKickAt = firedAt + (Config.Gun.firstShotAt or 0)
			secondKickAt = if Config.Gun.secondShotAt then firedAt + Config.Gun.secondShotAt else nil
		end
	end
	if firstKickAt and now >= firstKickAt then
		firstKickAt = nil
		if punch == nil then
			startFovPunch(Config.GunLook.fovPunch, Config.GunLook.fovSeconds)
		end
	end
	if secondKickAt and now >= secondKickAt then
		secondKickAt = nil
		if punch == nil then
			startFovPunch(Config.GunLook.fovPunch, Config.GunLook.fovSeconds)
		end
	end
	-- The long gun's shot (key 2): the same kick, a touch bigger for the shotgun.
	local long = character and Movement.LongGun.of(character)
	local longAt = character and Movement.LongGun.firedAt(character)
	if long and longAt and longAt ~= lastLongShotSeen then
		lastLongShotSeen = longAt
		if now - longAt < 0.2 and punch == nil then
			local scale = if long.gun.class == "Shotgun" then 1.6 else 1.2
			startFovPunch(Config.GunLook.fovPunch * scale, Config.GunLook.fovSeconds)
		end
	end
end

-- The on-screen binding of a server-built input action, or nil.
local function touchBinding(actionName: string): InputBinding?
	local action = Movement.Inputs.waitFor(localPlayer, actionName, JUMP_WAIT)
	local binding = action and action:FindFirstChild("Touch")
	return if binding and binding:IsA("InputBinding") then binding else nil
end

-- Calls `found` with `parent`'s child named `name`, now and each time one is added.
local function eachChild(parent: Instance, name: string, found: (Instance) -> ())
	parent.ChildAdded:Connect(function(child)
		if child.Name == name then
			found(child)
		end
	end)
	local current = parent:FindFirstChild(name)
	if current then
		found(current)
	end
end

-- The Jump input's Touch binding follows Roblox's own jump button. Roblox's
-- PlayerModule builds it whenever touch controls start and rebuilds it when
-- the screen changes size, so each level is followed rather than waited for.
local function followJumpButton(playerGui: Instance)
	local binding = touchBinding("Jump")
	if binding == nil then
		warn("MovementController: the Jump input has no Touch binding; Double Jump won't work by touch")
		return
	end
	eachChild(playerGui, "TouchGui", function(touchGui)
		eachChild(touchGui, "TouchControlFrame", function(frame)
			eachChild(frame, "JumpButton", function(button)
				if button:IsA("GuiButton") then
					binding.UIButton = button
				end
			end)
		end)
	end)
end

-- The phone pad's movement and gun buttons; Hud makes none on PC.
local function makePadButtons()
	local hud = controllers.Hud
	hud.padButton("Roll", { icon = "roll", label = "Roll" })
	hud.padButton("Crouch", { icon = "crouch" }) -- a slide while running
	hud.padButton("Sprint", { icon = "sprint" })
	for action, spec in {
		Fire = { icon = PISTOL_ICON, fire = true },
		Aim = { icon = "aim", label = "Aim" },
		Burst = { icon = "bullets", label = "Burst" }, -- Burst Fire
	} do
		local button = hud.padButton(action, spec)
		if button then
			gunButtons[action] = button
		end
	end
	gunButtonsShown = nil -- set them on the next frame
end

function MovementController.init(registry)
	controllers = registry
end

function MovementController.start()
	RunService.RenderStepped:Connect(function()
		watchMoves()
		updateFovPunch()
		updateGunButtons()
		updateTurning()
	end)
	makePadButtons()
	task.spawn(function()
		followJumpButton(localPlayer:WaitForChild("PlayerGui"))
	end)
end

return MovementController
