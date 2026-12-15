--!strict
--[[
	DialogueController.Shot: the talk's camera, the approved talk screen's
	shot (fantasy-menu-shell scripts/render_dialogue.py, TALK_ORBIT). It
	swings round the townsperson from wherever the player's camera was to a
	shot past the player's side, and the townsperson turns to face the player
	(on this device only). leave swings back and hands the camera back to
	Roblox's at the view it took, so play goes on from the same view.

	The camera is Scriptable only while a talk shows, as in the Judge's cut
	scene: the aim camera leaves a Scriptable camera alone (its shoulder
	framing stays set underneath, so the view handed back doesn't jump).
	Lighting is never touched.

	  Shot.start(at, model?) -> Shot  at: the townsperson's root (the torso's
	                                  middle); model: theirs, turned to face you
	  shot.progress() -> 0..1         how far in the camera is (the shade and the HUD follow it)
	  shot.leave(done?)               swings back (quicker if it wasn't all the way in), then done()
	  shot.stop()                     hands the camera back at once
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local NpcBody = require(ReplicatedStorage.Shared.Avatar.NpcBody)
local Layout = require(script.Parent.Layout)

local BIND = "WildWestTalkCamera"
-- After Roblox's camera and the aim camera (Camera + 1), as the Judge's cut scene.
local PRIORITY = Enum.RenderPriority.Camera.Value + 10
local TIMES = Layout.TIMES

-- The shot, in studs round the townsperson's feet (TALK_ORBIT on the canvas, drawn on a classic
-- R6 body): grown with the body, so the framing stays the canvas's.
local BODY = NpcBody.SCALE
local ORBIT = table.freeze({
	turn = math.rad(-30), -- the eye's angle off the line out to the player, about the up axis
	distance = 6.6 * BODY,
	height = 4.6 * BODY, -- the eye over the feet
	aimUp = 3.8 * BODY, -- it looks at their chest...
	aimRight = 0.9 * BODY, -- ...moved this far right, so they stand left of the answers and the quest card
})
local TALK_FOV = 40 -- degrees, vertical
local WALL_GAP = 0.5 -- studs the eye keeps off a wall behind it
local MIN_ROOM = 2.5 -- studs: with less room than this either side, the camera stays where it was
local LEAVE_FLOOR = 0.05 -- the shortest swing back, as a share of TIMES.leave

type View = { eye: Vector3, target: Vector3, fov: number }

export type Shot = {
	progress: () -> number,
	leave: (done: (() -> ())?) -> (),
	stop: () -> (),
}

-- Each turned townsperson's root as it stood, so a talk started while the last one turns
-- back starts from where they really stand.
local rests: { [BasePart]: CFrame } = {}

local function easeInOut(t: number): number
	t = math.clamp(t, 0, 1)
	return if t < 0.5 then 4 * t * t * t else 1 - (-2 * t + 2) ^ 3 / 2
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function wallParams(model: Model?): RaycastParams
	local ignore: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	if model then
		table.insert(ignore, model)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	return params
end

-- The talk's view of a townsperson at `at` from a player at `from`: the canvas's side first,
-- the other side if a wall stands there, else whichever side lets the eye stay furthest out;
-- nil when walls leave no room for a shot at all.
local function talkView(at: CFrame, from: Vector3, params: RaycastParams): View?
	local feet = at.Position - Vector3.new(0, NpcBody.ROOT_HEIGHT, 0)
	local out = flat(from - feet)
	out = if out.Magnitude > 1e-3 then out.Unit else flat(at.LookVector).Unit
	local chest = feet + Vector3.new(0, ORBIT.aimUp, 0)
	local eye = chest
	local reach = -1
	for _, turn in { ORBIT.turn, -ORBIT.turn } do
		local wanted = feet + CFrame.Angles(0, turn, 0):VectorToWorldSpace(out) * ORBIT.distance + Vector3.new(0, ORBIT.height, 0)
		local move = wanted - chest
		local hit = Workspace:Raycast(chest, move, params)
		if hit == nil then
			eye = wanted
			break
		end
		local clear = math.max(0, hit.Distance - WALL_GAP)
		if clear > reach then
			reach = clear
			eye = chest + move.Unit * clear
		end
	end
	if reach >= 0 and reach < MIN_ROOM then
		return nil
	end
	local look = flat(feet - eye)
	local right = if look.Magnitude > 1e-3 then Vector3.new(-look.Z, 0, look.X).Unit else Vector3.zero
	return { eye = eye, target = chest + right * ORBIT.aimRight, fov = TALK_FOV }
end

-- Swings from view a to view b round the townsperson's up axis (through `centre`), the short way.
local function swing(centre: Vector3, a: View, b: View, t: number): View
	local da, db = a.eye - centre, b.eye - centre
	local angleA, angleB = math.atan2(da.Z, da.X), math.atan2(db.Z, db.X)
	local radiusA, radiusB = flat(da).Magnitude, flat(db).Magnitude
	local turn = (angleB - angleA + math.pi) % (2 * math.pi) - math.pi
	local angle = angleA + turn * t
	local radius = radiusA + (radiusB - radiusA) * t
	local eye = centre + Vector3.new(math.cos(angle) * radius, da.Y + (db.Y - da.Y) * t, math.sin(angle) * radius)
	return { eye = eye, target = a.target:Lerp(b.target, t), fov = a.fov + (b.fov - a.fov) * t }
end

local Shot = {}

function Shot.start(at: CFrame, model: Model?): Shot
	local camera = Workspace.CurrentCamera
	local character = Players.LocalPlayer.Character
	local body = character and character:FindFirstChild("HumanoidRootPart")
	local bodyRoot: BasePart? = if body and body:IsA("BasePart") then body else nil
	local bodyAt = if bodyRoot then bodyRoot.Position else camera.CFrame.Position

	-- Home: the view the talk took, given back as it was (moved with the player, should a
	-- knock back move them).
	local home = camera.CFrame
	local homeFov = camera.FieldOfView
	local focus = math.max(1, (camera.Focus.Position - home.Position).Magnitude)
	local function homeView(): (View, Vector3)
		local shift = if bodyRoot and bodyRoot.Parent then bodyRoot.Position - bodyAt else Vector3.zero
		local eye = home.Position + shift
		return { eye = eye, target = eye + home.LookVector * focus, fov = homeFov }, shift
	end

	local talk = talkView(at, bodyAt, wallParams(model)) or (homeView())
	local centre = at.Position

	-- The townsperson turns to face the player.
	local npcRoot = model and model.PrimaryPart
	local rest: CFrame? = nil
	local facing: CFrame? = nil
	if npcRoot then
		rest = rests[npcRoot] or npcRoot.CFrame
		local restAt = (rest :: CFrame).Position
		local toward = flat(bodyAt - restAt)
		if toward.Magnitude > 1e-3 then
			rests[npcRoot] = rest
			facing = CFrame.lookAt(restAt, restAt + toward.Unit)
		end
	end
	local turned, turnGoal = 0, 1
	local function poseNpc(dt: number)
		if npcRoot == nil or rest == nil or facing == nil or turned == turnGoal then
			return
		end
		local step = dt / TIMES.turn
		turned = if turnGoal > turned then math.min(turnGoal, turned + step) else math.max(turnGoal, turned - step)
		if npcRoot.Parent then
			npcRoot.CFrame = (rest :: CFrame):Lerp(facing :: CFrame, easeInOut(turned))
		end
		if turned == 0 then
			rests[npcRoot] = nil
		end
	end

	camera.CameraType = Enum.CameraType.Scriptable
	local leaving = false
	local stopped = false
	local startedAt = os.clock()
	local duration = TIMES.enter
	local from: View = (homeView())
	local inFrom = 0 -- how far in the camera was when this move started
	local inNow = 0
	local now: View = from
	local onDone: (() -> ())? = nil

	local function stop()
		if stopped then
			return
		end
		stopped = true
		RunService:UnbindFromRenderStep(BIND)
		local _, shift = homeView()
		local cam = Workspace.CurrentCamera
		cam.CFrame = home + shift
		cam.FieldOfView = homeFov
		cam.CameraType = Enum.CameraType.Custom
		if npcRoot and rest then
			if npcRoot.Parent then
				npcRoot.CFrame = rest
			end
			rests[npcRoot] = nil
		end
		local done = onDone
		onDone = nil
		if done then
			done()
		end
	end

	RunService:BindToRenderStep(BIND, PRIORITY, function(dt: number)
		local t = easeInOut((os.clock() - startedAt) / duration)
		if leaving then
			local back = homeView()
			now = swing(centre, from, back, t)
			inNow = inFrom * (1 - t)
		else
			now = swing(centre, from, talk, t)
			inNow = inFrom + (1 - inFrom) * t
		end
		local cam = Workspace.CurrentCamera
		cam.CFrame = CFrame.lookAt(now.eye, now.target)
		cam.FieldOfView = now.fov
		poseNpc(dt)
		if leaving and t >= 1 and turned == 0 then
			stop()
		end
	end)

	return {
		progress = function()
			return inNow
		end,
		leave = function(done: (() -> ())?)
			if stopped then
				if done then
					done()
				end
				return
			end
			local earlier = onDone
			onDone = function()
				if earlier then
					earlier()
				end
				if done then
					done()
				end
			end
			if leaving then
				return
			end
			leaving = true
			turnGoal = 0
			from = now
			inFrom = inNow
			startedAt = os.clock()
			duration = TIMES.leave * math.max(inNow, LEAVE_FLOOR)
		end,
		stop = stop,
	}
end

return Shot
