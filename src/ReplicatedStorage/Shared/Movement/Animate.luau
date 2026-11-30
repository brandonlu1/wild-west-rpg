--!strict
--[[
	Animate: picks which clips play on a character each simulation frame.

	Every frame it works out a wanted weight for each clip from what the
	character is doing (state, speed, dash), then makes the Animator match:
	starts what's missing, fades what's no longer wanted, nudges weights and
	speeds. It never keeps an AnimationTrack between frames (a rollback can
	replace them); it looks each one up by animation id.

	Layers (Config.Priority): idle on Idle, locomotion on Movement, dash and
	land on Action. Action2 to Action4 are left for guns.

	Moves hand over to each other without passing through a standing pose:
	the idle always plays on the bottom layer and the walk fades in over it
	by ground speed (which Momentum changes gradually), the walk and run
	cross-fade by speed, and a roll that is run out of lets go of the body
	early while the run is already cycling underneath it.

	While the character's "Strafe" attribute is true (Facing sets it while
	the character faces the camera instead of where it moves), stepping
	backward plays the walk or run cycle in reverse.
]]

local Config = require(script.Parent.Config)
local Roll = require(script.Parent.Roll)

local Animate = {}

type Want = {
	weight: number,
	speed: number,
	priority: Enum.AnimationPriority,
	fade: number,
	looped: boolean,
	startedAt: number?, -- one-shot clips only: when their window began
}

local ONE_SHOT_START_WINDOW = 0.1 -- a one-shot only starts in the first 0.1 s of its window

local FALLBACK: { [string]: string } = {
	dashBack = "dashForward",
	dashLeft = "dashForward",
	dashRight = "dashForward",
	idleArmed = "idle",
	runArmed = "run",
}

-- One unparented Animation per clip id, made once when this module loads.
local animations: { [string]: Animation } = {}
local ourIds: { string } = {}
for _, id in Config.Clips :: { [string]: string } do
	if animations[id] == nil then
		local animation = Instance.new("Animation")
		animation.AnimationId = id
		animations[id] = animation
		table.insert(ourIds, id)
	end
end

-- Seconds each clip takes to fade out once it is no longer wanted.
local stopFade: { [string]: number } = {}
for slot, seconds in Config.FadeOut :: { [string]: number } do
	local id = (Config.Clips :: { [string]: string? })[slot]
	if id then
		stopFade[id] = seconds
	end
end

local function idFor(slot: string): string?
	local clips = Config.Clips :: { [string]: string? }
	local id = clips[slot]
	if id == nil and FALLBACK[slot] then
		id = clips[FALLBACK[slot]]
	end
	return id
end

local function want(
	wanted: { [string]: Want },
	slot: string,
	weight: number,
	speed: number,
	priority: Enum.AnimationPriority,
	fade: number,
	looped: boolean,
	startedAt: number?
)
	if weight <= 1e-3 then
		return
	end
	local id = idFor(slot)
	if id == nil then
		return
	end
	local existing = wanted[id]
	if existing then
		existing.weight += weight -- two slots falling back to one clip share it
		return
	end
	wanted[id] = {
		weight = weight,
		speed = speed,
		priority = priority,
		fade = fade,
		looped = looped,
		startedAt = startedAt,
	}
end

-- `gunUp`: the aim clip is about to go on top (aiming, or just after a shot).
local function groundLocomotion(wanted: { [string]: Want }, rig: any, gunUp: boolean)
	local L = Config.Locomotion
	local P = Config.Priority
	local fade = Config.Fade.locomotion
	local velocity: Vector3 = rig.root.AssemblyLinearVelocity
	local planar = Vector3.new(velocity.X, 0, velocity.Z)
	local speed = planar.Magnitude
	local character: Model = rig.character
	local crouched = character:GetAttribute("Crouched") == true
	if crouched then
		fade = Config.Fade.crouch
	end

	-- With the pistol out the character stands and runs differently: its own
	-- idle (pistol low in front) and run (pistol up in front).
	local armed = character:GetAttribute("Armed") == true

	-- The standing pose is always there on the bottom layer. The stride fades
	-- in over it as the character gets going and back out as it stops.
	-- The pistol idle stands turned, gun side ahead. The aim and shot clips
	-- carry the chest and the gun arm on top of the hips and are built for
	-- hips that face forward, so with the gun up the plain idle goes
	-- underneath; on the pistol idle the muzzle pointed 15 degrees off the
	-- crosshair standing still and swung every time the legs started or stopped.
	local idleSlot = if crouched then "crouchIdle" elseif armed and not gunUp then "idleArmed" else "idle"
	want(wanted, idleSlot, 1, 1, P.idle, fade, true)

	-- How much the legs are striding, from the ground speed. While a
	-- direction is held the stride never goes quite to nothing: turning back
	-- takes the speed through zero for a moment, and if the walk stopped
	-- there it would start again from its first frame (legs snapping to the
	-- idle and back with every change of direction). Kept at a trace, it
	-- carries on in step and only dips. Against a wall that leaves the idle
	-- showing, with the walk turning over unseen underneath.
	local stride = math.clamp((speed - L.idleBelow) / (L.strideAt - L.idleBelow), 0, 1)
	if rig.humanoid.MoveDirection.Magnitude > 0.1 then
		stride = math.max(stride, L.strideTrace)
	end
	if stride <= 0 then
		return
	end

	-- The walk clip alone up to walking speed; the run clip alone from running
	-- speed (which only sprinting reaches); a cross-fade while speeding up or
	-- slowing down between the two. Each clip plays faster or slower so its
	-- stride matches the ground speed.
	local S = Config.Speed
	local runWeight = math.clamp((speed - S.walk) / (S.run - S.walk), 0, 1)
	local walkWeight = 1 - runWeight
	local walkWarp = math.clamp(speed / L.walkClipSpeed, L.minWarp, 2)
	local runWarp = math.clamp(speed / L.runClipSpeed, L.minWarp, 2) -- capped: a dash moves far faster than legs can

	-- Strafing (facing the camera while aiming): there are no sideways or
	-- backward clips yet, so stepping backward plays the same cycle in
	-- reverse, and sideways steps play it forward. Read from the move input,
	-- not the velocity (which wobbles, and can differ between the server and
	-- the predicting client), with a gap between starting and stopping
	-- (Config.Aim.backpedalOn/Off) so it never flips back and forth.
	local backpedal = false
	if character:GetAttribute("Strafe") == true then
		backpedal = character:GetAttribute("Backpedal") == true
		local move: Vector3 = rig.humanoid.MoveDirection
		if move.Magnitude > 0.1 then
			local behind = rig.root.CFrame:VectorToObjectSpace(move.Unit).Z
			if backpedal and behind < Config.Aim.backpedalOff then
				backpedal = false
			elseif not backpedal and behind > Config.Aim.backpedalOn then
				backpedal = true
			end
		end
	end
	if backpedal ~= (character:GetAttribute("Backpedal") == true) then
		character:SetAttribute("Backpedal", backpedal)
	end
	local direction = if backpedal then -1 else 1

	if crouched then
		local warp = math.clamp(speed / Config.Crouch.speed, L.minWarp, 2)
		want(wanted, "crouchWalk", stride, warp * direction, P.locomotion, fade, true)
		return
	end

	want(wanted, "walk", walkWeight * stride, walkWarp * direction, P.locomotion, fade, true)
	want(wanted, if armed then "runArmed" else "run", runWeight * stride, runWarp * direction, P.locomotion, fade, true)
end

local function dashSlot(rig: any): string
	local direction = rig.character:GetAttribute("DashDir") :: Vector3?
	if direction == nil then
		return "dashForward"
	end
	local localDir = rig.root.CFrame:VectorToObjectSpace(direction)
	if math.abs(localDir.X) > math.abs(localDir.Z) then
		return if localDir.X > 0 then "dashRight" else "dashLeft"
	end
	return if localDir.Z > 0 then "dashBack" else "dashForward"
end

local function apply(animator: Animator, wanted: { [string]: Want }, now: number)
	-- Fade out our clips that are no longer wanted. Other tracks (emotes, guns) are left alone.
	for _, id in ourIds do
		if wanted[id] == nil then
			local track = animator:GetTrackByAnimationId(id)
			if track and track.IsPlaying then
				track:Stop(stopFade[id] or Config.FadeOut.default)
			end
		end
	end

	for id, w in wanted do
		local track = animator:GetTrackByAnimationId(id)
		if track == nil or not track.IsPlaying then
			if w.startedAt and now - w.startedAt > ONE_SHOT_START_WINDOW then
				continue -- a one-shot that already ran (or was missed) doesn't restart
			end
			if track == nil then
				track = animator:LoadAnimation(animations[id])
			end
			local t = track :: AnimationTrack
			t.Priority = w.priority
			t.Looped = w.looped
			t:Play(w.fade, w.weight, w.speed)
		else
			if math.abs(track.WeightTarget - w.weight) > 0.01 then
				track:AdjustWeight(w.weight, w.fade)
			end
			if math.abs(track.Speed - w.speed) > 0.01 then
				track:AdjustSpeed(w.speed)
			end
		end
	end
end

function Animate.step(rig: any, now: number)
	local character: Model = rig.character
	local humanoid: Humanoid = rig.humanoid
	local L = Config.Locomotion
	local P = Config.Priority
	local F = Config.Fade
	local wanted: { [string]: Want } = {}

	local state = humanoid:GetState()
	if state == Enum.HumanoidStateType.Dead then
		apply(rig.animator, wanted, now) -- stops all of ours
		return
	elseif state == Enum.HumanoidStateType.Seated then
		want(wanted, "sit", 1, 1, P.locomotion, F.locomotion, true)
	elseif state == Enum.HumanoidStateType.Swimming then
		local speed = rig.root.AssemblyLinearVelocity.Magnitude
		if speed > 1 then
			want(wanted, "swim", 1, speed / L.swimClipSpeed, P.locomotion, F.swim, true)
		else
			want(wanted, "swimIdle", 1, 1, P.locomotion, F.swim, true)
		end
	elseif state == Enum.HumanoidStateType.Climbing then
		local climbSpeed = rig.root.AssemblyLinearVelocity.Y
		want(wanted, "climb", 1, climbSpeed / L.climbClipSpeed, P.locomotion, F.air, true)
	elseif state == Enum.HumanoidStateType.Jumping or state == Enum.HumanoidStateType.Freefall then
		if state == Enum.HumanoidStateType.Jumping then
			character:SetAttribute("JumpAt", now)
		end
		local jumpAt = character:GetAttribute("JumpAt") :: number?
		if jumpAt and now - jumpAt < L.jumpHold then
			want(wanted, "jump", 1, 1, P.locomotion, F.air, true)
		else
			want(wanted, "fall", 1, 1, P.locomotion, F.fall, true)
		end
	else
		if state == Enum.HumanoidStateType.Landed then
			character:SetAttribute("LandAt", now)
		end
		-- Is the gun up (aiming, or just after a shot)? The same test as for
		-- the aim clip further down; the legs' idle depends on it.
		local shotAt = character:GetAttribute("FireAt") :: number?
		local gunUp = character:GetAttribute("Armed") == true
			and (
				character:GetAttribute("Aiming") == true
				or (shotAt ~= nil and now - shotAt < Config.Gun.holdAfterShot)
			)
		groundLocomotion(wanted, rig, gunUp)
		-- The landing crouch plants both feet, so it only plays when the
		-- character lands slowly; landing at a run goes straight back to running.
		local landAt = character:GetAttribute("LandAt") :: number?
		local drift = rig.root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
		if landAt and now - landAt < L.landSeconds and drift.Magnitude < Config.Speed.walk * 1.5 then
			want(wanted, "land", 1, 1, P.action, F.dash, false, landAt)
		end
	end

	local dashStart = character:GetAttribute("DashStart") :: number?
	if dashStart and now - dashStart < Config.Dash.animSeconds then
		want(wanted, dashSlot(rig), 1, 1, P.action, F.dash, false, dashStart)
	end

	-- The roll owns the body for the whole clip (dive, tuck, up on a knee,
	-- stand). Rolled on into a walk or run, it lets go as the feet come under
	-- and fades into the stride that is already cycling underneath, so the
	-- character never stands still in between.
	local rollStart = character:GetAttribute("RollStart") :: number?
	local rollSeconds = if Roll.carriesOn(rig) then Config.Roll.runOutAt else Config.Roll.animSeconds
	local rolling = rollStart ~= nil and now - rollStart < rollSeconds
	if rolling then
		want(wanted, "roll", 1, 1, P.action, F.dash, false, rollStart)
	end

	-- The slide: a held pose for as long as the slide carries the character.
	local sliding = character:GetAttribute("Sliding") == true
	if sliding then
		want(wanted, "slide", 1, 1, P.action, F.slide, true)
	end

	-- Drawing or holstering the pistols (key 1), over the legs, even at a run.
	local armed = character:GetAttribute("Armed") == true
	local armedAt = character:GetAttribute("ArmedAt") :: number?
	if armedAt and not rolling then
		local E = Config.Equip
		if armed and now - armedAt < E.drawSeconds then
			want(wanted, "draw", 1, 1, P.aim, F.equip, false, armedAt)
		elseif not armed and now - armedAt < E.holsterSeconds then
			want(wanted, "holster", 1, 1, P.aim, F.equip, false, armedAt)
		end
	end

	-- The gun arm, over whatever the legs are doing. Only with the pistols
	-- drawn; not during a roll, and not while running: starting to sprint
	-- lowers a raised gun at once.
	local running = character:GetAttribute("Sprinting") == true
		and humanoid.MoveDirection.Magnitude > 0.1
		and not sliding
		and character:GetAttribute("Crouched") ~= true
	if armed and not rolling and not running then
		local fireAt = character:GetAttribute("FireAt") :: number?
		local raised = character:GetAttribute("Aiming") == true
			or (fireAt ~= nil and now - fireAt < Config.Gun.holdAfterShot)
		if raised then
			want(wanted, "aim", 1, 1, P.aim, F.aim, true)
		end
		if fireAt and now - fireAt < Config.Gun.fireSeconds then
			want(wanted, "fire", 1, 1, P.fire, F.fire, false, fireAt)
		end

		-- The gun spin, over the walk. Raising the guns cuts it short.
		local spinAt = character:GetAttribute("SpinAt") :: number?
		if spinAt and not raised and now - spinAt < Config.Flourish.seconds then
			want(wanted, "gunSpin", 1, 1, P.aim, F.aim, false, spinAt)
		end
	end

	apply(rig.animator, wanted, now)
end

return Animate
