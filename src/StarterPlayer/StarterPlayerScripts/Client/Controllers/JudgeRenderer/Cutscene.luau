--[[
	JudgeRenderer.Cutscene: between the Judge's two halves, and after.
	Only for this device's player if they were in the fight.

	  curtain   (he is down on one knee) the screen goes black; the server
	            moves everyone into the hall behind it (Movement.Warp)
	  cutscene  letterbox, the fiddle music starts, and the camera tells it
	            in three shots (Judge.CUT): wide from the doors coming in,
	            low round his grin as he plays, then he lowers the fiddle and
	            points the bow at you, pushing in. Black at the end
	  phase 2   the black lifts, the camera is the player's again, the
	            music keeps on while they are in the hall
	  fade      (he has bowed) black again while everyone is moved back to
	            the water hole; it lifts outside and the win card shows

	The camera is Scriptable only during the cut scene (the game's aim
	camera and shake leave a Scriptable camera alone).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Judge = require(ReplicatedStorage.Shared.Monsters.Judge)
local JudgeArt = require(ReplicatedStorage.Shared.Tables.JudgeArt)

local Cutscene = {}

local CUT = Judge.CUT
local HALL = Judge.HALL
local FALL = Judge.FALL
local BEATEN = Judge.BEATEN
local S = Judge.SCALE
local BIND = "JudgeCutsceneCamera"
local LIFT = 0.7 -- seconds the black takes to lift
local MUSIC_VOLUME = 0.55
local BAR = 0.11 -- the letterbox bars, a share of the screen's height each

local localPlayer = Players.LocalPlayer
local gui: ScreenGui
local black: Frame
local top: Frame
local bottom: Frame
local music: Sound
local watching = false -- this player is in the cut scene's fight
local cameraOn = false
local shot: (() -> CFrame)? = nil
local lastState = ""
local liftAt = 0 -- os.clock() the black started lifting (after the cut scene, after the fade)

local function smooth(p: number): number
	p = math.clamp(p, 0, 1)
	return p * p * (3 - 2 * p)
end

local function setBlack(alpha: number)
	black.BackgroundTransparency = 1 - math.clamp(alpha, 0, 1)
	black.Visible = alpha > 0.001
end

local function letterbox(on: boolean)
	local info = TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(top, info, { Size = UDim2.fromScale(1, if on then BAR else 0) }):Play()
	TweenService:Create(bottom, info, { Size = UDim2.fromScale(1, if on then BAR else 0) }):Play()
end

local function cameraStart()
	if cameraOn then
		return
	end
	cameraOn = true
	local camera = Workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	RunService:BindToRenderStep(BIND, Enum.RenderPriority.Camera.Value + 10, function()
		if shot then
			Workspace.CurrentCamera.CFrame = shot()
		end
	end)
end

local function cameraStop()
	if not cameraOn then
		return
	end
	cameraOn = false
	shot = nil
	RunService:UnbindFromRenderStep(BIND)
	local camera = Workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Custom
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		camera.CameraSubject = humanoid
	end
end

local function musicTo(volume: number, seconds: number)
	if volume > 0 and not music.IsPlaying then
		music.Volume = 0
		music:Play()
	end
	local tween = TweenService:Create(music, TweenInfo.new(seconds), { Volume = volume })
	tween:Play()
	if volume <= 0 then
		tween.Completed:Once(function()
			if music.Volume <= 0.01 then
				music:Stop()
			end
		end)
	end
end

local function myRoot(): BasePart?
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Is this player near `centre` (flat distance `reach`, and roughly level with it)?
local function near(centre: Vector3?, reach: number): boolean
	local root = myRoot()
	if root == nil or typeof(centre) ~= "Vector3" then
		return false
	end
	local offset = root.Position - centre
	return Vector3.new(offset.X, 0, offset.Z).Magnitude <= reach and math.abs(offset.Y) < 80
end

-- The three shots, built from where he stands (on the stage, facing the doors).
local function shotFor(model: Model, root: BasePart, t: number): CFrame
	local hall = model:GetAttribute("Hall") :: Vector3
	local here = root.Position
	local face = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	face = if face.Magnitude > 1e-3 then face.Unit else Vector3.new(0, 0, 1)
	local side = face:Cross(Vector3.yAxis)
	local head = here + Vector3.new(0, 1.7 * S, 0)
	local shots = CUT.shots
	if t < shots[1].to then
		local p = smooth((t - shots[1].from) / (shots[1].to - shots[1].from))
		local from = hall + Vector3.new(0, 18, HALL.doorZ - 10)
		local to = here + face * 26 + Vector3.new(0, 9, 0)
		return CFrame.lookAt(from:Lerp(to, p), here + Vector3.new(0, 2.5 * S * 0.5 + p * 2, 0))
	elseif t < shots[2].to then
		local p = smooth((t - shots[2].from) / (shots[2].to - shots[2].from))
		local angle = math.rad(-55 + 95 * p)
		local radius = 21 - 5 * p
		local dir = face * math.cos(angle) + side * math.sin(angle)
		local eye = head + dir * radius + Vector3.new(0, -4.5, 0)
		return CFrame.lookAt(eye, head + Vector3.new(0, -0.5, 0))
	end
	local p = smooth((t - shots[3].from) / (shots[3].to - shots[3].from))
	local distance = 30 - 17 * p
	local eye = head + face * distance + side * (2.5 * (1 - p)) + Vector3.new(0, -1 - 0.5 * p, 0)
	return CFrame.lookAt(eye, head + Vector3.new(0, -0.3, 0))
end

function Cutscene.init(parent: Instance)
	gui = Instance.new("ScreenGui")
	gui.Name = "JudgeCutscene"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 60
	gui.Parent = parent
	black = Instance.new("Frame")
	black.Name = "Black"
	black.Size = UDim2.fromScale(1, 1)
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.BorderSizePixel = 0
	black.ZIndex = 5
	black.Visible = false
	black.Parent = gui
	top = Instance.new("Frame")
	top.Name = "Top"
	top.BackgroundColor3 = Color3.new(0, 0, 0)
	top.BorderSizePixel = 0
	top.Size = UDim2.fromScale(1, 0)
	top.Parent = gui
	bottom = top:Clone()
	bottom.Name = "Bottom"
	bottom.AnchorPoint = Vector2.new(0, 1)
	bottom.Position = UDim2.fromScale(0, 1)
	bottom.Parent = gui
	music = Instance.new("Sound")
	music.Name = "JudgeFiddle"
	music.SoundId = "rbxassetid://" .. JudgeArt.sounds.music
	music.Looped = true
	music.Volume = 0
	music.Parent = gui
end

-- True while the cut scene owns the screen (the bar hides).
function Cutscene.busy(): boolean
	return watching
end

-- Every frame, for the Judge. `wasInFight`: this player was in the first
-- half's fight just before the curtain (JudgeRenderer's bar test).
-- Returns true once, as the fight is won (the renderer shows the card).
function Cutscene.update(model: Model, root: BasePart, state: string, t: number, wasInFight: boolean): boolean
	local won = false
	local phase = (model:GetAttribute("Phase") :: number?) or 1
	local hall = model:GetAttribute("Hall") :: Vector3?
	if state ~= lastState then
		if state == "curtain" and wasInFight then
			watching = true
		elseif state == "cutscene" and near(hall, HALL.leash + 20) then
			watching = true -- moved in already (or joined late in the hall)
		end
		if state == "cutscene" and watching then
			letterbox(true)
			musicTo(MUSIC_VOLUME, 1.5)
			cameraStart()
		elseif lastState == "cutscene" then
			letterbox(false)
			cameraStop()
		end
		if lastState == "cutscene" or (state == "gone" and lastState == "fade") then
			liftAt = os.clock()
		end
		if state == "gone" and lastState == "fade" and watching then
			won = true
		end
		lastState = state
	end

	if not watching then
		setBlack(0)
		if music.IsPlaying and not (phase == 2 and near(hall, HALL.leash + 10)) then
			musicTo(0, 1)
		end
		return won
	end

	if state == "curtain" or state == "fallen" then
		setBlack(if state == "curtain" then t / FALL.fade else 0)
	elseif state == "cutscene" then
		shot = function()
			local now = Workspace:GetServerTimeNow()
			local stateAt = (model:GetAttribute("StateAt") :: number?) or now
			return shotFor(model, root, now - stateAt)
		end
		if t < CUT.inFade then
			setBlack(1 - t / CUT.inFade)
		elseif t >= CUT.out then
			setBlack((t - CUT.out) / (CUT.duration - CUT.out))
		else
			setBlack(0)
		end
	elseif state == "beaten" then
		setBlack(0)
	elseif state == "fade" then
		setBlack(t / 0.6)
		if music.IsPlaying then
			musicTo(0, BEATEN.black)
		end
	elseif state == "gone" then
		setBlack(1 - (os.clock() - liftAt) / LIFT)
		if os.clock() - liftAt >= LIFT then
			watching = false
		end
	elseif phase == 2 then
		-- The hall fight: the black lifts as it starts.
		setBlack(1 - (os.clock() - liftAt) / LIFT)
		if not near(hall, HALL.leash + 10) then
			watching = false -- fell, respawned outside
			setBlack(0)
			musicTo(0, 1)
		end
	else
		-- Back outside without a win (the hall emptied and the fight reset).
		watching = false
		setBlack(0)
		musicTo(0, 1)
	end
	return won
end

function Cutscene.stop()
	watching = false
	setBlack(0)
	letterbox(false)
	cameraStop()
	if music.IsPlaying then
		musicTo(0, 0.5)
	end
end

return Cutscene
