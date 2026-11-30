--[[
	TransitionAudit: a development tool, not part of the game. It looks for
	clips that pop, flicker or fight each other where one hands over to the
	next, without pressing Play.

	It runs the real Shared.Movement.Animate against a real R15 rig in Edit
	mode. The rig's Animator and the uploaded clips are real; the humanoid,
	the root part and the character's attributes are stand-ins that a script
	drives (walk, sprint, aim, fire, slide, reload, ...) at 60 steps a second.
	After each step it reads every joint and reports:

	  spikes   a joint that turned more than `limit` degrees, or the hips
	           that moved more than 0.12 studs, in one step, with the clips
	           playing at that moment and their weights
	  restarts a looped clip that was started more than twice in a scenario
	           (a clip being stopped and started over and over)
	  aimOff   the most the pistol pointed away from straight ahead, in
	           degrees, while the gun arm was fully up and no shot was
	           playing (the aim should hold the crosshair through every
	           start, stop and change of direction), and when

	Fast moves that are meant to be fast (the shot's punch, the draw, the
	pistol flip) show up as spikes too; read the clip list to tell which is
	which.

	Rojo syncs this file to ServerStorage.DevAnimations.TransitionAudit. It is
	a ModuleScript in ServerStorage, so it never runs in the game. Run it from
	the Studio command bar or the Studio MCP, in Edit mode:

	    local audit = loadstring(game.ServerStorage.DevAnimations.TransitionAudit.Source)()
	    return audit.run()               -- every scenario
	    return audit.run({ "aimStrafe" }) -- or just some

	It loads Animate, Config and Roll from their current Source (a plain
	require would return whatever Studio cached earlier).
]]

local Players = game:GetService("Players")
local Movement = game:GetService("ReplicatedStorage").Shared.Movement

local STEP = 1 / 60
local JOINTS = {
	"Root", "Waist", "Neck",
	"RightShoulder", "RightElbow", "RightWrist", "LeftShoulder", "LeftElbow", "LeftWrist",
	"RightHip", "RightKnee", "RightAnkle", "LeftHip", "LeftKnee", "LeftAnkle",
}

local Audit = {}

-- Modules from their current Source, with `script` and `require` pointing at
-- the real instances so script.Parent.Config works.
local loaded = {}
local function load(module: ModuleScript)
	if loaded[module] ~= nil then
		return loaded[module]
	end
	local chunk = assert(loadstring(module.Source, module.Name))
	local env = setmetatable({
		script = module,
		require = function(other)
			if other == Movement.Config or other == Movement.Roll then
				return load(other)
			end
			return require(other)
		end,
	}, { __index = getfenv(0) })
	setfenv(chunk, env)
	loaded[module] = chunk()
	return loaded[module]
end

local function makeRig(): Model
	local folder = workspace:FindFirstChild("TransitionAudit")
	if folder then
		folder:Destroy()
	end
	folder = Instance.new("Folder")
	folder.Name = "TransitionAudit"
	folder.Parent = workspace
	local rig = Players:CreateHumanoidModelFromDescription(Instance.new("HumanoidDescription"), Enum.HumanoidRigType.R15)
	local animate = rig:FindFirstChild("Animate")
	if animate then
		animate:Destroy()
	end
	rig.Name = "Rig"
	rig:PivotTo(CFrame.new(0, 400, 0))
	local rootPart = rig:FindFirstChild("HumanoidRootPart") :: BasePart
	rootPart.Anchored = true
	rig.Parent = folder
	return rig
end

function Audit.run(only: { string }?, limit: number?)
	loaded = {}
	local Config = load(Movement.Config)
	local Animate = load(Movement.Animate)
	local spikeLimit = limit or 22

	local rig = makeRig()
	local animator = (rig:FindFirstChildOfClass("Humanoid") :: Humanoid):FindFirstChildOfClass("Animator") :: Animator
	local joints = {}
	for _, name in JOINTS do
		joints[name] = rig:FindFirstChild(name, true)
	end

	-- Every clip loaded up front, so nothing is still downloading mid-scenario.
	local slotOf: { [string]: string } = {}
	local tracks: { [string]: AnimationTrack } = {}
	for slot, id in Config.Clips do
		if tracks[id] == nil then
			slotOf[id] = slot
			local animation = Instance.new("Animation")
			animation.AnimationId = id
			tracks[id] = animator:LoadAnimation(animation)
		end
	end
	local waited = 0
	local missing = {}
	repeat
		missing = {}
		for id, track in tracks do
			if track.Length == 0 then
				table.insert(missing, slotOf[id])
			end
		end
		if #missing > 0 then
			task.wait(0.1)
			waited += 0.1
		end
	until #missing == 0 or waited > 20

	-- The stand-ins Animate reads.
	local attrs: { [string]: any } = {}
	local character = {
		GetAttribute = function(_, name)
			return attrs[name]
		end,
		SetAttribute = function(_, name, value)
			attrs[name] = value
		end,
	}
	local humanoid = { MoveDirection = Vector3.zero, state = Enum.HumanoidStateType.Running }
	function humanoid:GetState()
		return self.state
	end
	local root = { AssemblyLinearVelocity = Vector3.zero, CFrame = CFrame.new() } -- facing -Z
	local fake = { character = character, humanoid = humanoid, root = root, animator = animator }

	local FORWARD, RIGHT = Vector3.new(0, 0, -1), Vector3.new(1, 0, 0)

	-- What the "player" is doing; a scenario changes these as time passes.
	local S
	local now = 0
	local function reset()
		for _, track in animator:GetPlayingAnimationTracks() do
			track:Stop(0)
		end
		animator:StepAnimations(0.3)
		table.clear(attrs)
		S = { move = Vector3.zero, sprint = false, speed = 0, heading = FORWARD, slideUntil = nil, air = nil }
		humanoid.state = Enum.HumanoidStateType.Running
		root.CFrame = CFrame.new()
	end

	-- Roughly what Momentum does to the ground speed.
	local function stepMovement(t: number)
		local armed = attrs.Armed == true
		local moving = S.move.Magnitude > 0.1
		attrs.Sprinting = S.sprint
		local running = S.sprint and moving and attrs.Sliding ~= true and attrs.Crouched ~= true
		if running and attrs.Aiming then
			attrs.Aiming = false
		end
		attrs.Strafe = armed and not running and (attrs.Sliding ~= true or attrs.Aiming == true)
		if attrs.Sliding == true then
			local started = attrs.SlideStart
			local share = math.clamp((now + t - started) / Config.Slide.duration, 0, 1)
			S.speed = Config.Slide.speed * (1 + (Config.Slide.endSpeed / Config.Slide.speed - 1) * share)
			S.heading = attrs.SlideDir
			if share >= 1 then
				attrs.Sliding = false
			end
		elseif moving then
			local goal = if attrs.Crouched then Config.Crouch.speed elseif S.sprint then Config.Speed.run else Config.Speed.walk
			if S.speed < goal then
				S.speed = math.min(goal, S.speed + Config.Momentum.accel * STEP)
			else
				S.speed = math.max(goal, S.speed - Config.Momentum.ease * STEP)
			end
			S.heading = S.move.Unit
		else
			S.speed = math.max(0, S.speed - math.max(S.speed, Config.Momentum.stopSpeed) * Config.Momentum.friction * STEP)
			if S.speed < Config.Momentum.stopBelow then
				S.speed = 0
			end
		end
		humanoid.MoveDirection = S.move
		root.AssemblyLinearVelocity = S.heading * S.speed
	end

	-- The clips playing right now (the Animator's own list: Animate may be
	-- using tracks of its own, not the ones loaded above).
	local function idOf(track: AnimationTrack): string
		local animation = track.Animation
		return if animation then animation.AnimationId else "?"
	end
	local function playing(): string
		local parts = {}
		for _, track in animator:GetPlayingAnimationTracks() do
			if track.WeightCurrent > 0.02 then
				table.insert(parts, string.format("%s=%.2f", slotOf[idOf(track)] or "?", track.WeightCurrent))
			end
		end
		table.sort(parts)
		return table.concat(parts, " ")
	end

	-- A scenario is a list of { time, action }; each action runs once.
	local function scenario(name: string, seconds: number, steps: { { any } })
		reset()
		now += 50
		local done = {}
		local previous: { [string]: CFrame } = {}
		local wasPlaying: { [string]: boolean } = {}
		local starts: { [string]: number } = {}
		local events = {}
		local open = nil
		local worst = 0
		local aimOff, aimOffAt = 0, 0
		local rightHand = rig:FindFirstChild("RightHand") :: BasePart
		local rootPart = rig:FindFirstChild("HumanoidRootPart") :: BasePart
		for index = 1, math.floor(seconds / STEP) do
			local t = (index - 1) * STEP
			for i, step in steps do
				if not done[i] and t >= step[1] then
					done[i] = true
					step[2](now + t)
				end
			end
			stepMovement(t)
			Animate.step(fake, now + t, STEP)
			animator:StepAnimations(STEP)

			local nowPlaying: { [string]: boolean } = {}
			for _, track in animator:GetPlayingAnimationTracks() do
				if track.IsPlaying then
					local id = idOf(track)
					nowPlaying[id] = true
					if not wasPlaying[id] and track.Looped then
						starts[id] = (starts[id] or 0) + 1
					end
				end
			end
			wasPlaying = nowPlaying

			-- The pistol's muzzle is the hand's -Y. Only judged with the arm
			-- fully up, on its feet, and no shot's recoil playing.
			local shot = attrs.FireAt
			if
				attrs.Raise == 1
				and attrs.Sliding ~= true
				and (shot == nil or now + t - shot > Config.Gun.fireSeconds + 0.05)
			then
				local muzzle = rootPart.CFrame:VectorToObjectSpace(-rightHand.CFrame.UpVector)
				local off = math.deg(math.acos(math.clamp(-muzzle.Z, -1, 1)))
				if off > aimOff then
					aimOff, aimOffAt = off, t
				end
			end

			local hit = nil
			for jointName, joint in joints do
				local transform: CFrame = joint.Transform
				local last = previous[jointName]
				if last then
					local _, angle = (last:Inverse() * transform):ToAxisAngle()
					local degrees = math.deg(angle)
					local moved = (transform.Position - last.Position).Magnitude
					if index > 2 then
						worst = math.max(worst, degrees)
						if degrees > spikeLimit or moved > 0.12 then
							if hit == nil or degrees > hit.degrees then
								hit = { joint = jointName, degrees = degrees, moved = moved }
							end
						end
					end
				end
				previous[jointName] = transform
			end
			if hit then
				if open and t - open.last <= 2.5 * STEP then
					open.last = t
					open.steps += 1
					if hit.degrees > open.degrees then
						open.degrees, open.joint, open.moved = hit.degrees, hit.joint, hit.moved
					end
				else
					open = { at = t, last = t, steps = 1, degrees = hit.degrees, joint = hit.joint, moved = hit.moved, clips = playing() }
					table.insert(events, open)
				end
			end
		end
		table.sort(events, function(a, b)
			return a.degrees > b.degrees
		end)
		local lines = {}
		for i = 1, math.min(#events, 6) do
			local e = events[i]
			table.insert(lines, string.format("t=%.2f for %d steps: %s turned %.0f deg in a step (hips moved %.2f) | %s",
				e.at, e.steps, e.joint, e.degrees, e.moved, e.clips))
		end
		local restarted = {}
		for id, count in starts do
			if count > 2 then
				table.insert(restarted, (slotOf[id] or "?") .. " x" .. count)
			end
		end
		return {
			spikes = #events,
			worstDegrees = math.floor(worst + 0.5),
			top = lines,
			restarts = if #restarted > 0 then table.concat(restarted, ", ") else nil,
			aimOff = if aimOff > 0 then string.format("%.1f deg at t=%.2f", aimOff, aimOffAt) else nil,
		}
	end

	-- Actions.
	local function move(direction: Vector3?)
		return function()
			S.move = if direction then direction.Unit else Vector3.zero
		end
	end
	local function sprint(on: boolean)
		return function()
			S.sprint = on
		end
	end
	local function set(name: string, value: any)
		return function()
			attrs[name] = value
		end
	end
	local function stamp(name: string)
		return function(at: number)
			attrs[name] = at
		end
	end
	local function arm(on: boolean)
		return function(at: number)
			attrs.Armed = on
			attrs.ArmedAt = at
		end
	end
	local function armedAlready()
		attrs.Armed = true
		attrs.ArmedAt = -100
	end
	local function slide(direction: Vector3)
		return function(at: number)
			attrs.Sliding = true
			attrs.SlideStart = at
			attrs.SlideDir = direction.Unit
			attrs.SlideFace = 1
		end
	end
	local function state(value: Enum.HumanoidStateType)
		return function()
			humanoid.state = value
		end
	end
	local function turn(degrees: number)
		return function()
			root.CFrame = CFrame.Angles(0, math.rad(degrees), 0)
		end
	end
	local function roll(direction: Vector3)
		return function(at: number)
			attrs.RollStart = at
			attrs.RollDir = direction.Unit
		end
	end

	local SCENARIOS: { { any } } = {
		{ "bareWalkRunStop", 4.6, {
			{ 0.5, move(FORWARD) }, { 1.5, sprint(true) }, { 3.0, sprint(false) }, { 3.7, move(nil) },
		} },
		{ "bareTurnAround", 3.0, {
			{ 0.3, move(FORWARD) }, { 1.2, move(-FORWARD) }, { 1.3, turn(180) }, { 2.2, move(nil) },
		} },
		{ "drawIdleHolster", 5.0, {
			{ 0.5, arm(true) }, { 4.0, arm(false) },
		} },
		{ "armedIdleFlip", 9.5, { { 0, armedAlready } } },
		{ "armedStrafeAround", 6.5, {
			{ 0, armedAlready }, { 0.5, move(RIGHT) }, { 1.5, move(FORWARD + RIGHT) }, { 2.2, move(FORWARD) },
			{ 2.9, move(FORWARD - RIGHT) }, { 3.6, move(-RIGHT) }, { 4.3, move(-FORWARD - RIGHT) }, { 5.0, move(-FORWARD) },
			{ 5.7, move(nil) },
		} },
		{ "armedLeftRightTaps", 3.5, {
			{ 0, armedAlready }, { 0.4, move(RIGHT) }, { 0.8, move(-RIGHT) }, { 1.2, move(RIGHT) }, { 1.6, move(-RIGHT) },
			{ 2.0, move(nil) }, { 2.3, move(RIGHT) }, { 2.5, move(nil) },
		} },
		{ "aimStandFire", 4.0, {
			{ 0, armedAlready }, { 0.5, set("Aiming", true) }, { 1.2, stamp("FireAt") }, { 1.8, stamp("FireAt") },
			{ 2.6, set("Aiming", false) },
		} },
		{ "aimThenFireAtOnce", 2.5, {
			{ 0, armedAlready }, { 0.5, set("Aiming", true) }, { 0.55, stamp("FireAt") }, { 1.6, set("Aiming", false) },
		} },
		{ "hipFireStanding", 4.0, {
			{ 0, armedAlready }, { 0.5, stamp("FireAt") }, { 0.95, stamp("FireAt") }, { 1.4, stamp("FireAt") },
		} },
		{ "aimStrafe", 6.0, {
			{ 0, armedAlready }, { 0.4, set("Aiming", true) }, { 1.0, move(RIGHT) }, { 1.6, stamp("FireAt") },
			{ 2.2, move(nil) }, { 2.3, stamp("FireAt") }, { 3.0, move(-RIGHT) }, { 3.1, stamp("FireAt") },
			{ 3.8, move(FORWARD) }, { 4.4, move(nil) }, { 5.0, set("Aiming", false) },
		} },
		{ "armedSprintStop", 4.5, {
			{ 0, armedAlready }, { 0.4, move(FORWARD) }, { 1.0, sprint(true) }, { 2.5, sprint(false) }, { 2.6, set("Aiming", true) },
			{ 3.3, move(nil) }, { 4.0, set("Aiming", false) },
		} },
		{ "slideBare", 3.0, {
			{ 0.2, move(FORWARD) }, { 0.2, sprint(true) }, { 1.2, slide(FORWARD) }, { 1.3, sprint(false) }, { 2.4, move(nil) },
		} },
		{ "slideArmedFire", 3.4, {
			{ 0, armedAlready }, { 0.2, move(FORWARD) }, { 0.2, sprint(true) }, { 1.2, slide(FORWARD) }, { 1.25, sprint(false) },
			{ 1.5, stamp("FireAt") }, { 2.6, move(nil) },
		} },
		{ "slideArmedTurnCamera", 3.4, {
			{ 0, armedAlready }, { 0.2, move(FORWARD) }, { 0.2, sprint(true) }, { 1.2, slide(FORWARD) }, { 1.25, sprint(false) },
			{ 1.35, set("Aiming", true) }, { 1.5, turn(-90) }, { 1.75, turn(-180) }, { 2.6, move(nil) }, { 3.0, set("Aiming", false) },
		} },
		{ "slideArmedSideFire", 3.4, {
			{ 0, armedAlready }, { 0.2, move(FORWARD) }, { 0.2, sprint(true) }, { 1.2, slide(FORWARD) }, { 1.25, sprint(false) },
			{ 1.3, turn(-90) }, { 1.45, stamp("FireAt") }, { 2.6, move(nil) },
		} },
		{ "hipFireWalkingSideways", 4.0, {
			{ 0, armedAlready }, { 0.3, move(RIGHT) }, { 1.0, stamp("FireAt") }, { 1.45, stamp("FireAt") }, { 2.2, move(nil) },
			{ 2.3, stamp("FireAt") },
		} },
		{ "reloadWalkAim", 4.5, {
			{ 0, armedAlready }, { 0.3, move(FORWARD) }, { 0.8, stamp("ReloadAt") }, { 1.5, move(nil) }, { 2.0, set("Aiming", true) },
			{ 2.6, stamp("ReloadAt") }, { 2.6, set("Aiming", false) }, { 3.8, set("Aiming", true) },
		} },
		{ "jumpAiming", 3.0, {
			{ 0, armedAlready }, { 0.3, set("Aiming", true) }, { 1.0, state(Enum.HumanoidStateType.Jumping) },
			{ 1.02, state(Enum.HumanoidStateType.Freefall) }, { 1.7, state(Enum.HumanoidStateType.Landed) },
			{ 1.72, state(Enum.HumanoidStateType.Running) },
		} },
		{ "rollIntoRun", 3.0, {
			{ 0.2, move(FORWARD) }, { 0.2, sprint(true) }, { 1.2, roll(FORWARD) }, { 2.4, move(nil) },
		} },
		{ "crouchAiming", 3.5, {
			{ 0, armedAlready }, { 0.3, set("Aiming", true) }, { 1.0, set("Crouched", true) }, { 1.6, move(RIGHT) },
			{ 2.2, move(nil) }, { 2.6, set("Crouched", false) },
		} },
	}

	local results = { notLoaded = if #missing > 0 then table.concat(missing, ", ") else nil }
	for _, entry in SCENARIOS do
		if only == nil or table.find(only, entry[1]) then
			results[entry[1]] = scenario(entry[1], entry[2], entry[3])
			task.wait()
		end
	end
	local folder = workspace:FindFirstChild("TransitionAudit")
	if folder then
		folder:Destroy()
	end
	return results
end

return Audit
