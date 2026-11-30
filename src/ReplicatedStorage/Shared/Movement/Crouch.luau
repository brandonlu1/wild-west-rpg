--!strict
--[[
	Crouch and slide, both on the Crouch input (Left Ctrl, gamepad X, or the
	on-screen DUCK button):

	  Slide   pressed while the character is moving faster than
	          Config.Slide.minSpeed (a walk never is; a run is, and so are the
	          moments after letting go of sprint, while Momentum is still
	          carrying the speed): a low slide the way it was travelling,
	          a little faster than it was going, that slows as it goes. The
	          guns work during it, which they don't while sprinting or
	          rolling. If the input is still down when it ends, the character
	          stays crouched.
	  Crouch  held any other time: crouched for as long as the input is down
	          (on the ground, and not rolling or dashing), standing again the
	          moment it is let go. Not a toggle (user, 2026-11-30). Crouched
	          characters move at Config.Crouch.speed (Momentum eases them down
	          to it). Jumping, falling, rolling or dashing stands the
	          character up even while the input is held.

	Looks only for now: the character's physics body keeps its standing height,
	so a crouch or slide doesn't fit under anything a standing character can't,
	and hits still use the fixed hitboxes (HitCheck can read these attributes).

	Runs inside the simulation on the server and the predicting client. State
	is in attributes on the character:
	  Crouched    true while crouched
	  CrouchHeld  was the input down last frame (to catch the press edge)
	  Sliding     true while a slide is carrying the character
	  SlideStart  time() the current or last slide began
	  SlideDir    flat unit direction of that slide
	  SlideSpeed  studs a second that slide started at
	  SlideFace   which way the slide is going from the body's point of view:
	              1 ahead, 2 left, 3 right, 4 backward. Set to 1 here as a
	              slide starts (the body is turned to face it); Animate
	              keeps it up to date as the camera turns the body.
	  SlideLock   true while this module holds Humanoid.AutoRotate off

	Returns the velocity the shared push should hold this frame, or nil.
]]

local Config = require(script.Parent.Config)

local Crouch = {}

local GROUNDED = {
	[Enum.HumanoidStateType.Running] = true,
	[Enum.HumanoidStateType.RunningNoPhysics] = true,
	[Enum.HumanoidStateType.Landed] = true,
}

function Crouch.isCrouched(character: Model): boolean
	return character:GetAttribute("Crouched") == true
end

function Crouch.isSliding(character: Model): boolean
	return character:GetAttribute("Sliding") == true
end

-- The time the current or last slide started, or nil if this character never slid.
function Crouch.slidAt(character: Model): number?
	return character:GetAttribute("SlideStart") :: number?
end

local function set(character: Model, name: string, value: boolean)
	if (character:GetAttribute(name) == true) ~= value then
		character:SetAttribute(name, value)
	end
end

-- `_running`: sprint held and moving. Unused since crouch became a hold (a
-- held crouch beats sprint); kept so Movement/init's call stays the same.
-- `busy`: a roll or dash has the body; no crouching or sliding then.
-- `speed`, `heading`: how fast the character is travelling over the ground and
-- which way (Momentum.travel).
function Crouch.step(
	rig: any,
	now: number,
	_running: boolean,
	busy: boolean,
	speed: number,
	heading: Vector3?
): Vector3?
	local character: Model = rig.character
	local humanoid: Humanoid = rig.humanoid
	local grounded = GROUNDED[humanoid:GetState()] == true

	local held = rig.crouchAction ~= nil and rig.crouchAction:GetState() == true
	local wasHeld = character:GetAttribute("CrouchHeld") == true
	if held ~= wasHeld then
		character:SetAttribute("CrouchHeld", held)
	end

	local sliding = Crouch.isSliding(character)
	local crouched = Crouch.isCrouched(character)
	local started = Crouch.slidAt(character)

	if held and not wasHeld and not busy and not sliding and grounded then
		local ready = started == nil or now - started >= Config.Slide.cooldown
		if speed >= Config.Slide.minSpeed and ready and heading then
			-- Slide: commit to the direction of travel and face it.
			sliding = true
			crouched = false
			started = now
			character:SetAttribute("SlideStart", now)
			character:SetAttribute("SlideDir", heading)
			character:SetAttribute("SlideSpeed", math.min(speed * Config.Slide.boost, Config.Slide.speed))
			character:SetAttribute("SlideFace", 1)
			local position = rig.root.CFrame.Position
			rig.root.CFrame = CFrame.lookAt(position, position + heading)
			humanoid.AutoRotate = false
			character:SetAttribute("SlideLock", true)
		end
	end

	local velocity: Vector3? = nil
	if sliding then
		local elapsed = if started then now - started else math.huge
		local direction = character:GetAttribute("SlideDir") :: Vector3?
		if elapsed < Config.Slide.duration and grounded and not busy and direction then
			-- From the speed it started at down to the same share of it that
			-- Config.Slide.endSpeed is of Config.Slide.speed.
			local from = (character:GetAttribute("SlideSpeed") :: number?) or Config.Slide.speed
			local t = elapsed / Config.Slide.duration
			velocity = direction * from * (1 + (Config.Slide.endSpeed / Config.Slide.speed - 1) * t)
		else
			sliding = false
			-- Still holding the input at the end of a slide: stay down.
			crouched = held and grounded and not busy
		end
	end

	-- Hold to crouch: low while the input is down, up when it's let go. A
	-- held input beats sprint (holding it after a slide keeps the character
	-- low even with sprint held).
	if not sliding then
		crouched = held
	end

	-- Anything that needs the legs stands the character up.
	if crouched and (busy or not grounded) then
		crouched = false
	end

	if not sliding and character:GetAttribute("SlideLock") == true then
		humanoid.AutoRotate = true -- Facing takes it back this same step if the guns are up
		character:SetAttribute("SlideLock", false)
	end
	set(character, "Sliding", sliding)
	set(character, "Crouched", crouched)
	return velocity
end

return Crouch
