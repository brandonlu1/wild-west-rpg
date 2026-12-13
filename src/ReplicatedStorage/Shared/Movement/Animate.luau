--!strict
--[[
	Animate: picks which clips play on a character each simulation frame.

	Every frame it works out a wanted weight for each clip from what the
	character is doing (state, speed, dash), then makes the Animator match:
	starts what's missing, fades what's no longer wanted, nudges weights and
	speeds. It never keeps an AnimationTrack between frames (a rollback can
	replace them); it looks each one up by animation id.

	Layers (Config.Priority): idle on Idle, locomotion on Movement, dash and
	land on Action, the gun on Action2 and Action3, and the Brand (the
	ultimate, whole body) on Action4, over everything.

	Moves hand over to each other without passing through a standing pose:
	the idle always plays on the bottom layer and the walk fades in over it
	by ground speed (which Momentum changes gradually), the walk and run
	cross-fade by speed, and a roll that is run out of lets go of the body
	early while the run is already cycling underneath it.

	While the character's "Strafe" attribute is true (Facing sets it while
	the character faces the camera instead of where it moves), the walk is
	picked from eight directions: ahead, the side steps, the diagonals, and
	the backward ones, which are forward clips played in reverse.

	The aim and the shot each come as a pair: one clip built for hips that
	face ahead (on the move, where the walk owns the hips) and one for the
	turned hips of the standing stance, which that clip carries itself. The
	pair is cross-faded by the "Stance" attribute: how far the character has
	settled into the standing aim (aim held, legs still), eased at a fixed
	rate here. Both halves are always playing while the gun is up (the unused
	one at a trace of weight) and both pairs take their weights straight
	from that one number, so the hips and the chest built on them stay
	matched and the muzzle stays put.

	The long gun (key 2, Shared.Movement.LongGun) plays its own clips from
	its row in Tables.Guns (slots "<gun>/<role>", Config.LongGunSlots), the
	same way with its own attributes ("LongRaise", "LongStance"):
	  idle      its whole-body idle on the bottom layer while it is out and
	            down (the pistol's idleArmed works the same way)
	  carry     gun down while the legs stride, crouch, slide or leave the
	            ground: its upper-body carry over them (Action2), weighted by
	            the stride, so the walk's arm swing never swings the gun. A
	            carry clip whose id is still pending: the moving aim at
	            Config.LongGun.carryFallback instead
	  aim       the pair aim / aimStand by LongRaise and LongStance
	  fire      the pair fire / fireStand, punched in like the pistol's shot
	  draw, holster, reload  over the legs (Action2)
	  signature on Action3, over everything but the Brand
	A pistol draw queued behind the long gun's holster (ArmedAt in the
	future, Equip) waits for its moment, and so does a long-gun draw.
]]

local Brand = require(script.Parent.Brand)
local Config = require(script.Parent.Config)
local Gun = require(script.Parent.Gun)
local LongGun = require(script.Parent.LongGun)
local Roll = require(script.Parent.Roll)

local Animate = {}

type Want = {
	weight: number,
	speed: number,
	priority: Enum.AnimationPriority,
	fade: number,
	looped: boolean,
	startedAt: number?, -- one-shot clips only: when their window began
	shift: number?, -- seconds a change of weight takes once the clip is playing (default: `fade`)
}

local ONE_SHOT_START_WINDOW = 0.1 -- a one-shot only starts in the first 0.1 s of its window
local PAIR_TRACE = 0.002 -- the least either half of an aim or shot pair weighs, so it is already playing when wanted
local INSTANT = 1 / 240 -- a fade shorter than one simulation step: the weight is simply set

local FALLBACK: { [string]: string } = {
	dashBack = "dashForward",
	dashLeft = "dashForward",
	dashRight = "dashForward",
	idleArmed = "idle",
	runArmed = "run",
	runFast = "run",
	strafeForward = "walk",
	strafeLeft = "walk",
	strafeRight = "walk",
	strafeForwardLeft = "walk",
	strafeForwardRight = "walk",
	slidePistol = "slide",
	slideAimLeft = "slide",
	slideAimRight = "slide",
	slideAimBack = "slide",
	ride = "sit",
}

-- The walk for each value of the "StrideFace" attribute: the way the
-- character is going from its own point of view, in eighths of a turn
-- clockwise from straight ahead. The forward clips played backward are the
-- three backward ones.
local STRIDES: { { slot: string, direction: number } } = {
	{ slot = "strafeForward", direction = 1 }, -- 1 ahead
	{ slot = "strafeForwardRight", direction = 1 }, -- 2 ahead and right
	{ slot = "strafeRight", direction = 1 }, -- 3 right
	{ slot = "strafeForwardLeft", direction = -1 }, -- 4 back and right
	{ slot = "strafeForward", direction = -1 }, -- 5 back
	{ slot = "strafeForwardRight", direction = -1 }, -- 6 back and left
	{ slot = "strafeLeft", direction = 1 }, -- 7 left
	{ slot = "strafeForwardLeft", direction = 1 }, -- 8 ahead and left
}

-- The armed slide for each value of the "SlideFace" attribute (Crouch) but
-- 1, straight ahead, which slideSlot handles.
local SLIDE_FACES: { [number]: string } = { [2] = "slideAimLeft", [3] = "slideAimRight", [4] = "slideAimBack" }
local SLIDE_FACE_MARGIN = 0.15 -- how much better another direction must fit before the pose changes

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
-- The long guns' one-shot clips, by role.
local LONG_FADE = { draw = "longDraw", holster = "longHolster", reload = "longReload", signature = "longSignature" }
for _, slots in Config.LongGunSlots do
	for role, slot in slots do
		local name = LONG_FADE[role]
		local id = (Config.Clips :: any)[slot]
		if name and id then
			stopFade[id] = (Config.FadeOut :: any)[name]
		end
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
	startedAt: number?,
	shift: number?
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
		shift = shift,
	}
end

-- Moves the number attribute `name` toward `goal`, by at most `up` or `down`
-- this step, and returns it. For values that must change smoothly and
-- survive a rollback. At rest (0) it is nil, so it doesn't hold one of the
-- character's synced attributes (Util/AttributeBudget).
local function ease(character: Model, name: string, goal: number, up: number, down: number): number
	local value = (character:GetAttribute(name) :: number?) or 0
	if value ~= goal then
		value += math.clamp(goal - value, -down, up)
		character:SetAttribute(name, if value == 0 then nil else value)
	end
	return value
end

-- `gunUp`: the aim clip is about to go on top (aiming, or just after a shot).
-- `longIdle`: the long gun's idle slot, while it is out and down.
-- Returns 1 if the character is standing still on its feet (no direction
-- held, not crouched) and 0 otherwise: what the standing aim heads for.
local function groundLocomotion(
	wanted: { [string]: Want },
	rig: any,
	armed: boolean,
	gunUp: boolean,
	longIdle: string?
): number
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

	-- With the pistol out (`armed`) the character stands and runs
	-- differently: its own idle (pistol low in front) and run (pistol up in front).

	-- The standing pose is always there on the bottom layer. The stride fades
	-- in over it as the character gets going and back out as it stops.
	-- The moving aim and shot clips carry the chest and the gun arm on top of
	-- the hips and are built for hips that face forward and stand level, so
	-- with the gun up the plain idle goes underneath. (On the first pistol
	-- idle, which stood turned, the muzzle pointed 15 degrees off the
	-- crosshair standing still and swung every time the legs started or
	-- stopped. The current one only shifts and tips its hips, but it also
	-- poses for ten seconds at a time, which is no base for an aim.)
	local idleSlot = if crouched
		then "crouchIdle"
		elseif armed and not gunUp then "idleArmed"
		elseif longIdle then longIdle
		else "idle"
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
	-- Standing still: on its feet with no direction held. From the input,
	-- not the speed: the speed differs a little between the server and the
	-- predicting client, and this ends up in the "Stance" attribute.
	local standing = if crouched or rig.humanoid.MoveDirection.Magnitude > 0.1 then 0 else 1
	if stride <= 0 then
		return standing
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

	-- Side steps (facing the camera with the pistol out): the walk has a clip
	-- for each of eight ways the character can be going from its own point
	-- of view (STRIDES). The way is read from the move input, not the
	-- velocity (which wobbles, and can differ between the server and the
	-- predicting client), kept in the "StrideFace" attribute, and only
	-- changed when another way fits better by Config.Aim.strideMargin, so an
	-- input held near a boundary can't flick between two clips. Facing
	-- where it moves (bare hands, sprinting) it is always 1, straight ahead.
	local face = 1
	local strafing = character:GetAttribute("Strafe") == true
	if strafing then
		face = (character:GetAttribute("StrideFace") :: number?) or 1
		local move: Vector3 = rig.humanoid.MoveDirection
		if move.Magnitude > 0.1 then
			local l = rig.root.CFrame:VectorToObjectSpace(move.Unit)
			local best, bestFit = face, -math.huge
			local faceFit = 0
			for candidate = 1, 8 do
				local angle = (candidate - 1) * math.pi / 4 -- clockwise from straight ahead
				local fit = l.X * math.sin(angle) - l.Z * math.cos(angle)
				if candidate == face then
					faceFit = fit
				end
				if fit > bestFit then
					best, bestFit = candidate, fit
				end
			end
			if best ~= face and bestFit > faceFit + Config.Aim.strideMargin then
				face = best
			end
		end
	end
	if face ~= ((character:GetAttribute("StrideFace") :: number?) or 1) then
		character:SetAttribute("StrideFace", face)
	end
	-- Facing where it moves, the everyday walk; facing the crosshair, the
	-- walk for that direction (even straight ahead: that one keeps the hips
	-- level, where the everyday walk sways them and the aim with them).
	local walkSlot = if strafing then STRIDES[face].slot else "walk"
	local direction = STRIDES[face].direction

	if crouched then
		-- No crouched side steps yet: the crouch-walk forward, or in reverse
		-- when going backward.
		local warp = math.clamp(speed / Config.Crouch.speed, L.minWarp, 2)
		local backward = face >= 4 and face <= 6
		want(wanted, "crouchWalk", stride, warp * (if backward then -1 else 1), P.locomotion, fade, true)
		return standing
	end

	-- Which run: the pistol's own while armed; the arms-swept-back sprint for
	-- a character with a high enough speed level; otherwise the plain run.
	local speedLevel = (character:GetAttribute("SpeedLevel") :: number?) or 0
	local runSlot = if armed
		then "runArmed"
		elseif speedLevel >= Config.SpeedLevel.animeRun then "runFast"
		else "run"

	-- The run has no side steps (running, the character faces where it goes);
	-- it only shows here for the moment after a sprint, backward if need be.
	local runDirection = if face >= 4 and face <= 6 then -1 else 1
	want(wanted, walkSlot, walkWeight * stride, walkWarp * direction, P.locomotion, fade, true)
	want(wanted, runSlot, runWeight * stride, runWarp * runDirection, P.locomotion, fade, true)
	return standing
end

-- Which slide pose, and whether the aim and shot clips can sit on top of it.
-- Bare hands: the one slide (the body always faces the way it slides).
-- Pistol out: with the gun up the body faces the crosshair, so the slide may
-- be carrying it ahead, sideways or backward; the direction is kept in the
-- "SlideFace" attribute and only changes when another fits clearly better,
-- so a camera held near a diagonal can't flick between two poses.
--
-- Sliding ahead is always the slide on the side of the body: with the gun
-- arm folded up while the gun is down, and with it level and pointing ahead
-- (the bare-handed pose) while the gun is up. Only that arm differs, so
-- raising the gun mid-slide moves the arm and nothing else. Its hips are
-- rolled right over, so the aim and shot clips, which are built for level
-- hips, can't go on top: the pose does the pointing itself and a shot there
-- has no recoil clip. (It used to switch to a kneeling pose that could take
-- them, and firing mid-slide jumped the whole body from lying to kneeling.)
-- The sideways and backward poses keep the hips level and take the clips.
local function slideSlot(rig: any, armed: boolean, gunUp: boolean): (string, boolean)
	if not armed then
		return "slide", false
	end
	local character: Model = rig.character
	local face = (character:GetAttribute("SlideFace") :: number?) or 1
	local direction = character:GetAttribute("SlideDir") :: Vector3?
	if direction then
		local l = rig.root.CFrame:VectorToObjectSpace(direction)
		local fit = { -l.Z, -l.X, l.X, l.Z } -- ahead, left, right, backward
		local best = face
		for candidate = 1, 4 do
			if fit[candidate] > fit[best] then
				best = candidate
			end
		end
		if best ~= face and fit[best] > fit[face] + SLIDE_FACE_MARGIN then
			face = best
			character:SetAttribute("SlideFace", face)
		end
	end
	if face == 1 then
		return if gunUp then "slide" else "slidePistol", false
	end
	return SLIDE_FACES[face], true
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
				track:AdjustWeight(w.weight, w.shift or w.fade)
			end
			if math.abs(track.Speed - w.speed) > 0.01 then
				track:AdjustSpeed(w.speed)
			end
		end
	end
end

function Animate.step(rig: any, now: number, deltaTime: number)
	local character: Model = rig.character
	local humanoid: Humanoid = rig.humanoid
	local L = Config.Locomotion
	local P = Config.Priority
	local F = Config.Fade
	local wanted: { [string]: Want } = {}

	-- Is the gun up (aiming, or just after a shot)? The legs' idle, the slide
	-- pose and the aim clips all depend on it.
	-- Pistols out. A draw queued behind the long gun's holster (ArmedAt still
	-- ahead, Equip) doesn't count until it starts.
	local queuedAt = character:GetAttribute("ArmedAt") :: number?
	local armed = character:GetAttribute("Armed") == true and (queuedAt == nil or now >= queuedAt)
	local fireAt = character:GetAttribute("FireAt") :: number?
	local reloadAt = character:GetAttribute("ReloadAt") :: number?
	local reloading = armed and reloadAt ~= nil and now - reloadAt < Gun.of(character).reloadSeconds
	local burstAt = character:GetAttribute("BurstAt") :: number?
	local bursting = armed and burstAt ~= nil and now - burstAt < Config.BurstFire.seconds
	local gunUp = armed
		and not reloading
		and not bursting
		and (
			character:GetAttribute("Aiming") == true
			or (fireAt ~= nil and now - fireAt < Config.Gun.holdAfterShot)
		)
	-- The long gun (key 2): out and its draw begun, and is it up.
	local long = LongGun.of(character)
	local longSlots: { [string]: string } = if long then long.slots else {}
	local longOut = long ~= nil and LongGun.isDrawn(character, now)
	local longUp = longOut and LongGun.isRaised(character, now)
	local longIdle = if longOut and not longUp then longSlots.idle else nil
	local function wantLong(role: string, ...)
		local slot = longSlots[role]
		if slot then
			want(wanted, slot, ...)
		end
	end
	-- How much of the character is standing still on its feet (1) and not
	-- striding or doing anything else with its legs (0).
	local standing = 0
	-- How much the legs are striding (0 to 1), on the ground; 1 when they are
	-- doing anything else (in the air, swimming, seated). The long gun's carry.
	local striding = 1

	local state = humanoid:GetState()
	if state == Enum.HumanoidStateType.Dead then
		apply(rig.animator, wanted, now) -- stops all of ours
		return
	elseif state == Enum.HumanoidStateType.Seated then
		-- A saddle (Horse.RIDING_ATTRIBUTE) straddles; anything else is a chair.
		local slot = if rig.character:GetAttribute("Riding") ~= nil then "ride" else "sit"
		want(wanted, slot, 1, 1, P.locomotion, F.locomotion, true)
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
		standing = groundLocomotion(wanted, rig, armed, gunUp, longIdle)
		if character:GetAttribute("Crouched") ~= true then
			local planar = rig.root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
			striding = math.clamp((planar.Magnitude - L.idleBelow) / (L.strideAt - L.idleBelow), 0, 1)
		end
		-- The landing crouch plants both feet, so it only plays when the
		-- character lands slowly; landing at a run goes straight back to running.
		local landAt = character:GetAttribute("LandAt") :: number?
		local drift = rig.root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
		if landAt and now - landAt < L.landSeconds and drift.Magnitude < Config.Speed.walk * 1.5 then
			want(wanted, "land", 1, 1, P.action, F.dash, false, landAt)
			standing = 0 -- the landing crouch has the legs
		end
	end

	local dashStart = character:GetAttribute("DashStart") :: number?
	if dashStart and now - dashStart < Config.Dash.animSeconds then
		want(wanted, dashSlot(rig), 1, 1, P.action, F.dash, false, dashStart)
		standing = 0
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
	local aimOnTop = true -- can the aim and shot clips play over what the body is doing
	if sliding then
		local slot, upright = slideSlot(rig, armed, gunUp)
		-- Dropping into a slide is quick; changing pose within one is gentler.
		local slideStart = character:GetAttribute("SlideStart") :: number?
		local entering = slideStart ~= nil and now - slideStart < 0.1
		want(wanted, slot, 1, 1, P.action, if entering then F.slide else F.slideTurn, true)
		standing = 0
		aimOnTop = upright
	end

	-- The Brand (Q): its clips own the whole body, on the top layer. A held
	-- lift-off pose while it rises, then the spin with both pistols firing
	-- (a loop one right shot and one left shot long, started as the spin
	-- starts, so the recoil kicks land on the shots).
	-- A beam Brand (Deadeye) has one clip for the whole power, started
	-- with it, so its beats land on the simulation's phases.
	local brandPhase = Brand.phase(character, now)
	local branding = brandPhase ~= nil
	if branding then
		local brand = Brand.of(character)
		if brand then
			if brand.clips.whole then
				want(wanted, brand.clips.whole, 1, 1, P.brand, F.brandRise, false, Brand.startedAt(character))
			elseif brandPhase == "rise" then
				want(wanted, brand.clips.rise, 1, 1, P.brand, F.brandRise, true)
			else
				want(wanted, brand.clips.spin, 1, 1, P.brand, F.brandSpin, true)
			end
		end
		standing = 0
	end

	-- Drawing or holstering the pistols (key 1), over the legs, even at a run.
	-- A draw queued behind the long gun's holster waits for its moment.
	local armedAt = character:GetAttribute("ArmedAt") :: number?
	if armedAt and now >= armedAt and not rolling and not branding then
		local E = Config.Equip
		if armed and now - armedAt < E.drawSeconds then
			want(wanted, "draw", 1, 1, P.aim, F.equip, false, armedAt)
		elseif not armed and now - armedAt < E.holsterSeconds then
			want(wanted, "holster", 1, 1, P.aim, F.holster, false, armedAt)
		end
	end

	-- Reloading (R): both arms, the chest and the head, over whatever the
	-- legs are doing, a run included. A roll hides it.
	if reloading and not rolling and not branding then
		want(wanted, "reload", 1, Gun.reloadClipSpeed(character), P.aim, F.aim, false, reloadAt)
	end

	-- Burst Fire (Z): the same layer and the same joints as the reload, the
	-- pistol fanned from the hip over whatever the legs are doing.
	if bursting and not rolling and not branding then
		want(wanted, "burst", 1, 1, P.aim, F.aim, false, burstAt)
	end

	-- The long gun's draw and holster (key 2), reload (R) and signature (Z),
	-- over whatever the legs are doing. A roll or a Brand hides them.
	local longSwitching = false
	local longBusy = false
	if long and not rolling and not branding then
		local longAt = LongGun.switchedAt(character)
		if longAt and now >= longAt then
			if character:GetAttribute("LongOut") == true and now - longAt < long.drawSeconds then
				wantLong("draw", 1, 1, P.aim, F.equip, false, longAt)
				longSwitching = true
			elseif character:GetAttribute("LongOut") ~= true and now - longAt < long.holsterSeconds then
				wantLong("holster", 1, 1, P.aim, F.holster, false, longAt)
			end
		end
		if LongGun.isReloading(character, now) then
			wantLong("reload", 1, long.reloadClipSpeed, P.aim, F.aim, false, character:GetAttribute("LongReloadAt"))
			longBusy = true
		end
		if LongGun.isSignature(character, now) then
			wantLong("signature", 1, 1, P.fire, F.aim, false, LongGun.signatureAt(character))
			longBusy = true
		end
	end

	-- The gun arm, over whatever the legs are doing. Only with the pistols
	-- drawn; not during a roll, and not while running: starting to sprint
	-- lowers a raised gun at once.
	local running = character:GetAttribute("Sprinting") == true
		and humanoid.MoveDirection.Magnitude > 0.1
		and not sliding
		and character:GetAttribute("Crouched") ~= true

	local gunFree = armed and not rolling and not running and aimOnTop and not branding

	-- The paired aim (one pistol). Two numbers, eased here at fixed rates and
	-- kept in attributes, decide the four clips' weights outright; none of
	-- them fades by itself, so they can never disagree.
	--   Raise   how far the gun arm is up, 0 to 1.
	--   Stance  how far the character has settled into the standing duelist
	--           aim, 0 to 1: it heads for the share of the character that is
	--           standing still while the aim input is held, and for 0
	--           otherwise. A shot from the hip stays on the moving aim, whose
	--           hips face ahead like the idle's, so the muzzle is on the
	--           crosshair from the first frame.
	local paired = idFor("aimStand") ~= nil and idFor("fireStand") ~= nil
	local stand = PAIR_TRACE
	if paired then
		local stanceStep = deltaTime / F.stance
		local aiming = character:GetAttribute("Aiming") == true
		local stance = ease(character, "Stance", if aiming then standing else 0, stanceStep, stanceStep)
		local raise = ease(
			character,
			"Raise",
			if gunFree and gunUp then 1 else 0,
			deltaTime / F.aim,
			deltaTime / Config.FadeOut.default
		)
		stand = math.clamp(stance, PAIR_TRACE, 1 - PAIR_TRACE)
		want(wanted, "aim", raise * (1 - stand), 1, P.aim, INSTANT, true, nil, INSTANT)
		want(wanted, "aimStand", raise * stand, 1, P.aim, INSTANT, true, nil, INSTANT)
	end

	if gunFree then
		local raised = gunUp
		if raised and not paired then
			want(wanted, "aim", 1, 1, P.aim, F.aim, true)
		end
		if fireAt and now - fireAt < Config.Gun.fireSeconds then
			if paired then
				-- Neither half goes below a trace, so both start with the shot
				-- and can trade weight while it plays. The shot comes in over
				-- F.fire, worked out here like the rest (a fade of the track's
				-- own would be cut short by the first change of weight).
				local punch = math.clamp((now - fireAt + deltaTime) / F.fire, 0, 1)
				want(wanted, "fire", punch * (1 - stand), 1, P.fire, INSTANT, false, fireAt, INSTANT)
				want(wanted, "fireStand", punch * stand, 1, P.fire, INSTANT, false, fireAt, INSTANT)
			else
				want(wanted, "fire", 1, 1, P.fire, F.fire, false, fireAt)
			end
		end

		-- The gun spin, over the walk. Raising the guns cuts it short.
		local spinAt = character:GetAttribute("SpinAt") :: number?
		if spinAt and not raised and not reloading and not bursting and now - spinAt < Config.Flourish.seconds then
			want(wanted, "gunSpin", 1, 1, P.aim, F.aim, false, spinAt)
		end
	end

	-- The long gun's aim and shot pairs, like the pistol's above, on their
	-- own eased numbers (LongRaise, LongStance). A gun without a standing
	-- pair uses the moving clips alone.
	if long then
		local longFree = longOut and not longSwitching and not rolling and not running and aimOnTop and not branding
		local longPaired = longSlots.aimStand ~= nil and longSlots.fireStand ~= nil
		local stanceStep = deltaTime / F.stance
		local aiming = character:GetAttribute("LongAiming") == true
		local stance = ease(character, "LongStance", if aiming and longPaired then standing else 0, stanceStep, stanceStep)
		local raise = ease(
			character,
			"LongRaise",
			if longFree and longUp then 1 else 0,
			deltaTime / F.aim,
			deltaTime / Config.FadeOut.default
		)
		local stand = if longPaired then math.clamp(stance, PAIR_TRACE, 1 - PAIR_TRACE) else 0
		wantLong("aim", raise * (1 - stand), 1, P.aim, INSTANT, true, nil, INSTANT)
		wantLong("aimStand", raise * stand, 1, P.aim, INSTANT, true, nil, INSTANT)

		local longFireAt = LongGun.firedAt(character)
		if longFree and longFireAt and now - longFireAt >= 0 and now - longFireAt < long.fireSeconds then
			local punch = math.clamp((now - longFireAt + deltaTime) / F.fire, 0, 1)
			wantLong("fire", punch * (1 - stand), 1, P.fire, INSTANT, false, longFireAt, INSTANT)
			wantLong("fireStand", punch * stand, 1, P.fire, INSTANT, false, longFireAt, INSTANT)
		end

		-- The gun down while the legs stride (or crouch, slide, leave the
		-- ground): the carry over them, so the arms stay on the gun. Standing
		-- still the idle holds it.
		if longOut and not longUp and not longSwitching and not longBusy and not rolling and not branding then
			local carry = if sliding or character:GetAttribute("Crouched") == true then 1 else striding
			if longSlots.carry then
				wantLong("carry", carry, 1, P.aim, F.aim, true)
			else
				wantLong("aim", carry * Config.LongGun.carryFallback, 1, P.aim, F.aim, true)
			end
		end
	end

	apply(rig.animator, wanted, now)
end

return Animate
