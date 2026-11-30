--!strict
--[[
	Feel.CameraShake: what hits and shots do to the camera (design doc
	sections 5.2 and 7).

	  Shake   the trauma model. Each hit adds to a trauma value from 0 to 1; the
	          shake is trauma squared, driven by smooth noise (math.noise,
	          never math.random), and trauma drains over time. Small hits
	          barely register, big ones stack, and it never looks jittery.
	  Recoil  a shot kicks the camera up and a little to one side, then it
	          comes all the way back. Feel, never a penalty: it does not move
	          your aim.
	  Kick    a big hit pushes the camera away from the impact and springs back.

	How it is applied matters. Roblox's camera does not rebuild its direction
	from nothing each frame: it starts from the direction left on
	Workspace.CurrentCamera the frame before. So a rotation written after it
	would be kept and added up, and the aim would drift. This module writes
	its offset after the camera and after AimController (Camera + 2), and puts
	the camera back exactly as it found it just before Roblox's camera runs
	the next frame (Camera - 1). CameraShake.clean() gives that undisturbed
	camera to anything that needs the true aim in between (WeaponController's
	crosshair ray).

	Everything here scales with the screen shake setting; at 0 nothing moves.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Settings = require(script.Parent.Settings)
local Tuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)

local CameraShake = {}

local trauma = 0
local seed = math.random() * 100
local recoil = { pitch = 0, yaw = 0, left = 0, total = 1 }
local kick = { offset = Vector3.zero, left = 0, total = 1 }
local found: CFrame? = nil -- the camera as it was before this frame's offset, while one is applied
local rng = Random.new()

-- Adds to the trauma (0 to 1).
function CameraShake.addTrauma(amount: number)
	if Settings.layer("shake") then
		trauma = math.clamp(trauma + amount, 0, 1)
	end
end

-- A shot's kick: `pitch` degrees up and up to `yaw` degrees either way, back to nothing over `frames`.
function CameraShake.recoil(pitch: number, yaw: number, frames: number)
	if not Settings.layer("recoil") then
		return
	end
	recoil.pitch = pitch
	recoil.yaw = rng:NextNumber(-yaw, yaw)
	recoil.total = math.max(Settings.frames(frames), 1 / 240)
	recoil.left = recoil.total
end

-- Pushes the camera `studs` along `direction` (world space), springing back.
function CameraShake.kick(direction: Vector3, studs: number)
	if not Settings.layer("shake") or direction.Magnitude < 1e-3 then
		return
	end
	kick.offset = direction.Unit * studs
	kick.total = Tuning.camera.kickSeconds
	kick.left = kick.total
end

-- The camera without this module's shake and recoil on it.
function CameraShake.clean(): CFrame
	local camera = Workspace.CurrentCamera
	return found or (if camera then camera.CFrame else CFrame.new())
end

-- Just before Roblox's camera: take last frame's offset back off.
local function undo()
	local camera = Workspace.CurrentCamera
	if found and camera then
		camera.CFrame = found
	end
	found = nil
end

-- After the camera and AimController: this frame's offset.
local function apply(dt: number)
	local camera = Workspace.CurrentCamera
	local C = Tuning.camera
	local scale = Settings.shake()

	local shake = trauma * trauma
	trauma = math.max(trauma - C.decay * dt, 0)
	recoil.left = math.max(recoil.left - dt, 0)
	kick.left = math.max(kick.left - dt, 0)
	if camera == nil or scale <= 0 or (shake <= 1e-5 and recoil.left <= 0 and kick.left <= 0) then
		return
	end

	local t = os.clock() * C.frequency
	-- math.noise runs from about -0.5 to 0.5.
	local x = C.maxOffset * shake * math.noise(seed, t) * 2
	local y = C.maxOffset * shake * math.noise(seed + 17, t) * 2
	local roll = math.rad(C.maxRoll) * shake * math.noise(seed + 43, t) * 2

	-- The kick lands at once and eases back.
	local ease = (recoil.left / recoil.total) ^ 2
	local pitch = math.rad(recoil.pitch) * ease
	local yaw = math.rad(recoil.yaw) * ease
	local push = kick.offset * (kick.left / kick.total) ^ 2

	found = camera.CFrame
	local moved = (found :: CFrame) * CFrame.new(x * scale, y * scale, 0) * CFrame.Angles(pitch * scale, yaw * scale, roll * scale)
	camera.CFrame = moved + push * scale
end

function CameraShake.start()
	RunService:BindToRenderStep("WildWestFeelCameraUndo", Enum.RenderPriority.Camera.Value - 1, undo)
	RunService:BindToRenderStep("WildWestFeelCamera", Enum.RenderPriority.Camera.Value + 2, apply)
end

return CameraShake
