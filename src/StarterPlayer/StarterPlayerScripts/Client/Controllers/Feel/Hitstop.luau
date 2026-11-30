--!strict
--[[
	Feel.Hitstop: freezing the one who got hit for a few frames (design doc
	section 3). The single biggest signal of weight.

	While frozen:
	  - every animation track on the target is paused, and put back to the
	    speed it had when the freeze ends
	  - the body shakes: sideways on the ground, up and down in the air,
	    starting at the hit's shake distance and easing to nothing by the last
	    frame
	  - the hitbox never moves. Only the visible body is offset, at the joint
	    between the root part and the hips: the Root Motor6D's C0, or on rigs
	    built with AnimationConstraints the root part's RootRigAttachment
	    (measured: moving it 0.5 studs moves the whole body 0.5 and the root
	    part 0.000)

	Visual and local: each device does this to the characters it sees. The
	server never freezes anything. A melee attacker would be slowed to 10%
	here too (Hitstop.slow); guns never freeze the shooter.
]]

local Hitstop = {}

type Stop = {
	left: number,
	total: number,
	shake: number,
	airborne: boolean,
	sign: number,
	speeds: { [AnimationTrack]: number },
	joint: any, -- the Motor6D or the Attachment being offset
	motor: boolean,
	original: CFrame?,
	onEnd: (() -> ())?,
}

local stops: { [Model]: Stop } = {}

-- What to offset to shake the visible body, and its resting value.
local function bodyJoint(model: Model): (any, boolean, CFrame?)
	local lower = model:FindFirstChild("LowerTorso")
	local joint = lower and lower:FindFirstChild("Root")
	if joint and joint:IsA("Motor6D") then
		return joint, true, joint.C0
	end
	if joint and joint:IsA("AnimationConstraint") then
		local root = model:FindFirstChild("HumanoidRootPart")
		for _, attachment in { joint.Attachment0, joint.Attachment1 } do
			if attachment and attachment.Parent == root then
				return attachment, false, attachment.CFrame
			end
		end
	end
	return nil, false, nil
end

local function place(stop: Stop, offset: Vector3)
	if stop.joint == nil or stop.original == nil then
		return
	end
	local value = CFrame.new(offset) * stop.original
	if stop.motor then
		stop.joint.C0 = value
	else
		stop.joint.CFrame = value
	end
end

local function finish(model: Model, stop: Stop)
	place(stop, Vector3.zero)
	for track, speed in stop.speeds do
		if track.IsPlaying then
			track:AdjustSpeed(speed)
		end
	end
	stops[model] = nil
	if stop.onEnd then
		stop.onEnd()
	end
end

-- Freezes `model` for `seconds`, shaking its body `shake` studs. `onEnd` runs
-- on the frame the freeze ends. A hit during a freeze extends it.
function Hitstop.start(model: Model, seconds: number, shake: number, airborne: boolean, onEnd: (() -> ())?)
	local stop = stops[model]
	if stop then
		stop.left = math.max(stop.left, seconds)
		stop.total = math.max(stop.total, stop.left)
		stop.shake = math.max(stop.shake, shake)
		stop.onEnd = onEnd or stop.onEnd
		return
	end
	local speeds: { [AnimationTrack]: number } = {}
	local animator = model:FindFirstChildWhichIsA("Animator", true)
	if animator then
		for _, track in animator:GetPlayingAnimationTracks() do
			speeds[track] = track.Speed
			track:AdjustSpeed(0)
		end
	end
	local joint, motor, original = bodyJoint(model)
	stops[model] = {
		left = seconds,
		total = seconds,
		shake = shake,
		airborne = airborne,
		sign = 1,
		speeds = speeds,
		joint = joint,
		motor = motor,
		original = original,
		onEnd = onEnd,
	}
end

function Hitstop.isStopped(model: Model): boolean
	return stops[model] ~= nil
end

function Hitstop.update(dt: number)
	for model, stop in stops do
		stop.left -= dt
		if stop.left <= 0 or model.Parent == nil then
			finish(model, stop)
			continue
		end
		-- Side to side (or up and down in the air), a frame each way, easing off.
		stop.sign = -stop.sign
		local reach = stop.shake * (stop.left / stop.total) * stop.sign
		place(stop, if stop.airborne then Vector3.new(0, reach, 0) else Vector3.new(reach, 0, 0))
	end
end

return Hitstop
