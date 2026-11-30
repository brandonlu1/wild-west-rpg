--!strict
--[[
	Crouch and slide, both on the Crouch input (Left Ctrl, gamepad X, or the
	on-screen DUCK button):

	  Slide   pressed while running (sprint held and moving): a low, fast slide
	          in the direction of travel that slows as it goes. The guns work
	          during it, which they don't while sprinting or rolling. If the
	          input is still down when it ends, the character stays crouched.
	  Crouch  pressed any other time on the ground: toggles a crouch. Crouched
	          characters move at Config.Crouch.speed. Sprinting (with the
	          input released), jumping, falling, rolling or dashing stands the
	          character back up.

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

local function flat(v: Vector3): Vector3?
	local f = Vector3.new(v.X, 0, v.Z)
	if f.Magnitude < 1e-3 then
		return nil
	end
	return f.Unit
end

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

-- `running`: sprint held and moving (before this frame's slide is counted).
-- `busy`: a roll or dash has the body; no crouching or sliding then.
function Crouch.step(rig: any, now: number, running: boolean, busy: boolean): Vector3?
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
		local direction = flat(humanoid.MoveDirection)
		if running and ready and direction then
			-- Slide: commit to the direction of travel and face it.
			sliding = true
			crouched = false
			started = now
			character:SetAttribute("SlideStart", now)
			character:SetAttribute("SlideDir", direction)
			local position = rig.root.CFrame.Position
			rig.root.CFrame = CFrame.lookAt(position, position + direction)
			humanoid.AutoRotate = false
			character:SetAttribute("SlideLock", true)
		elseif not running then
			crouched = not crouched
		end
	end

	local velocity: Vector3? = nil
	if sliding then
		local elapsed = if started then now - started else math.huge
		local direction = character:GetAttribute("SlideDir") :: Vector3?
		if elapsed < Config.Slide.duration and grounded and not busy and direction then
			local t = elapsed / Config.Slide.duration
			velocity = direction * (Config.Slide.speed + (Config.Slide.endSpeed - Config.Slide.speed) * t)
		else
			sliding = false
			-- Still holding the input at the end of a slide: stay down.
			crouched = held and grounded and not busy
		end
	end

	-- Anything that needs the legs stands the character up. Sprinting does too,
	-- unless the crouch input is still down (holding it after a slide keeps
	-- the character low even with sprint held).
	if crouched and (busy or not grounded or (running and not held)) then
		crouched = false
	end

	if not sliding and character:GetAttribute("SlideLock") == true then
		humanoid.AutoRotate = true -- Facing takes it back this same step if the guns are up
		character:SetAttribute("SlideLock", false)
	end
	set(character, "Sliding", sliding)
	set(character, "Crouched", crouched)

	if crouched and humanoid.WalkSpeed ~= Config.Crouch.speed then
		humanoid.WalkSpeed = Config.Crouch.speed
	end
	return velocity
end

return Crouch
