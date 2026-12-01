--!strict
--[[
	Brand: the player's ultimate, on the Brand input (Q, gamepad L1, or the
	Brand slot on the hotbar). What it does comes from the character's Brand
	(Shared.Tables.Brands). The only active one so far, Dust Devil:

	  Rise   the character lifts off to `hover` studs above where it started,
	         both pistols out (whether or not they were drawn)
	  Spin   it floats there, spinning, the pistols taking turns to fire;
	         every shot hits everyone in range (BrandService, on the server)
	  Land   the push lets go and it drops back down

	While it lasts nothing else moves the body: no dash, roll, slide, crouch,
	aiming, firing, drawing or reloading. It can't start during a roll or a
	dash. It can start in the air. It is ready again `cooldown` seconds after
	it ends. A knock-out ends it at once.

	Runs inside the simulation on the server and the predicting client. State
	that must survive a rollback is in attributes on the character:
	  Brand       which Brand it carries (a key in Tables.Brands; set by the server)
	  BrandHeld   was the Brand input down last frame (to catch the press edge)
	  BrandStart  time() the current or last use began
	  BrandFloor  the root's height when it began (it hovers above this)
	  BrandYaw    the way the body faced when it began, radians
	  BrandLock   true while this module holds Humanoid.AutoRotate off

	The body's turn comes straight from the clock (BrandYaw plus the spin
	rate times the time spent spinning), so the server and the predicting
	client always agree on it.

	Returns the velocity the shared push should hold this frame, or nil. While
	it returns one, the push also holds the character up (Movement/init gives
	the push vertical force then).
]]

local Brands = require(script.Parent.Parent.Tables.Brands)

local Brand = {}

local BLOCKED = {
	[Enum.HumanoidStateType.Dead] = true,
	[Enum.HumanoidStateType.Seated] = true,
	[Enum.HumanoidStateType.Swimming] = true,
	[Enum.HumanoidStateType.Climbing] = true,
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.PlatformStanding] = true,
}

local CLIMB_GAIN = 10 -- how hard the push corrects toward the hover height (per second of error)
local MAX_RISE = 40 -- studs a second, up or down

-- The Brand this character carries, or nil.
function Brand.of(character: Model): Brands.Brand?
	return Brands.get(character:GetAttribute("Brand"))
end

-- The time the current or last use started, or nil.
function Brand.startedAt(character: Model): number?
	return character:GetAttribute("BrandStart") :: number?
end

-- "rise" or "spin" while the power is under way (with the seconds spent in
-- that phase), nil otherwise.
function Brand.phase(character: Model, now: number): (string?, number)
	local brand = Brand.of(character)
	local started = Brand.startedAt(character)
	if brand == nil or started == nil then
		return nil, 0
	end
	local elapsed = now - started
	if elapsed < 0 or elapsed >= Brands.seconds(brand) then
		return nil, 0
	end
	if elapsed < brand.riseSeconds then
		return "rise", elapsed
	end
	return "spin", elapsed - brand.riseSeconds
end

function Brand.isActive(character: Model, now: number): boolean
	return (Brand.phase(character, now)) ~= nil
end

-- Seconds until the Brand can be used again (0: ready).
function Brand.cooldownLeft(character: Model, now: number): number
	local brand = Brand.of(character)
	local started = Brand.startedAt(character)
	if brand == nil or started == nil then
		return 0
	end
	return math.max(0, started + Brands.seconds(brand) + brand.cooldown - now)
end

-- The pistols are in the hands for the whole power.
function Brand.gunsOut(character: Model, now: number): boolean
	return Brand.isActive(character, now)
end

local function smooth(u: number): number
	u = math.clamp(u, 0, 1)
	return u * u * (3 - 2 * u)
end

-- Starts the power now, from where the character stands and faces. The
-- press does this (below); so does an NPC that decides to use its Brand
-- (Server Gunslingers), which then calls Brand.step each frame like a player.
function Brand.start(rig: any, now: number)
	local character: Model = rig.character
	local root: BasePart = rig.root
	local look = root.CFrame.LookVector
	character:SetAttribute("BrandStart", now)
	character:SetAttribute("BrandFloor", root.CFrame.Position.Y)
	character:SetAttribute("BrandYaw", math.atan2(-look.X, -look.Z))
	character:SetAttribute("BrandLock", true)
end

-- `blocked`: a roll or dash has the body, so a press does nothing. (An NPC
-- has no Brand input: nothing is pressed, and this only carries on a Brand
-- that Brand.start began.)
function Brand.step(rig: any, now: number, blocked: boolean): Vector3?
	local character: Model = rig.character
	local humanoid: Humanoid = rig.humanoid
	local root: BasePart = rig.root

	local held = rig.brandAction ~= nil and rig.brandAction:GetState() == true
	local wasHeld = character:GetAttribute("BrandHeld") == true
	if held ~= wasHeld then
		character:SetAttribute("BrandHeld", held)
	end

	local brand = Brand.of(character)
	if brand == nil then
		return nil
	end

	if
		held
		and not wasHeld
		and not blocked
		and Brand.cooldownLeft(character, now) <= 0
		and not BLOCKED[humanoid:GetState()]
	then
		Brand.start(rig, now)
	end

	local phase, inPhase = Brand.phase(character, now)
	if phase ~= nil and humanoid:GetState() == Enum.HumanoidStateType.Dead then
		-- Knocked out mid-air: it ends here, and the body drops.
		character:SetAttribute("BrandStart", now - Brands.seconds(brand))
		phase = nil
	end
	if phase == nil then
		if character:GetAttribute("BrandLock") == true then
			-- Facing takes it back this same step if the pistols are out.
			humanoid.AutoRotate = true
			character:SetAttribute("BrandLock", false)
		end
		return nil
	end

	-- Held off every step: ending a slide this step turns it back on.
	if humanoid.AutoRotate then
		humanoid.AutoRotate = false
	end

	-- The turn: still while rising, then spinning at a steady rate.
	local yaw = (character:GetAttribute("BrandYaw") :: number?) or 0
	if phase == "spin" then
		yaw += 2 * math.pi * brand.turnsPerSecond * inPhase
	end
	local position = root.CFrame.Position
	root.CFrame = CFrame.new(position) * CFrame.Angles(0, yaw, 0)

	-- Height: eased up to the hover over the rise, then held there. The push
	-- follows the eased height and corrects whatever it is off by.
	local floor = (character:GetAttribute("BrandFloor") :: number?) or position.Y
	local u = if phase == "rise" then inPhase / brand.riseSeconds else 1
	local goal = floor + brand.hover * smooth(u)
	local climb = if phase == "rise" then brand.hover * 6 * u * (1 - u) / brand.riseSeconds else 0
	local vertical = math.clamp(climb + (goal - position.Y) * CLIMB_GAIN, -MAX_RISE, MAX_RISE)

	-- Steering: a slow drift the way the move input points.
	local move: Vector3 = humanoid.MoveDirection
	local flat = Vector3.new(move.X, 0, move.Z)
	local drift = if flat.Magnitude > 0.1 then flat.Unit * math.min(flat.Magnitude, 1) * brand.drift else Vector3.zero

	return drift + Vector3.new(0, vertical, 0)
end

return Brand
