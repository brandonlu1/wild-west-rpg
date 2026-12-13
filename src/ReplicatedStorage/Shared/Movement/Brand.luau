--!strict
--[[
	Brand: the player's ultimate, on the Brand input (Q, gamepad L1, or the
	Brand slot on the hotbar). What it does comes from the character's Brand
	(Shared.Tables.Brands). Two kinds.

	Dust Devil (kind "spin"), phases "rise" and "spin":
	  Rise   the character lifts off to `hover` studs above where it started,
	         both pistols out (whether or not they were drawn)
	  Spin   it floats there, spinning, the pistols taking turns to fire;
	         every shot hits everyone in range (BrandService, on the server)
	  Land   the push lets go and it drops back down

	Deadeye (kind "beam"), phases "draw", "charge", "fire", "recover": the
	character drops to one knee where it stands, facing where the camera
	looked as it began (a player) or where it faced (an NPC), takes the rifle
	off its back, charges, and for the "fire" phase a beam runs straight
	ahead, level; everyone it touches is hit once (BrandService). Planted the
	whole time: no drift, no turn. The pistols stay holstered.

	While it lasts nothing else moves the body: no dash, roll, slide, crouch,
	aiming, firing, drawing or reloading. It can't start during a roll or a
	dash. It can start in the air. It is ready again `cooldown` seconds after
	it ends, sooner for a player who has been fighting (Brands.CHARGE). It
	can't start at high noon (Brands.QUIET, by Shared.Util.DayClock); a use
	under way then finishes. A knock-out ends it at once.

	In Studio only, a number attribute "DevBrandCooldown" on Workspace
	replaces every Brand's cooldown (for example 2, to try a Brand again and
	again); clear it to go back.

	Runs inside the simulation on the server and the predicting client. State
	that must survive a rollback is in attributes on the character (the press
	edge is in Presses):
	  Brand         which Brand it carries (a key in Tables.Brands; set by the server)
	  BrandStart    time() the current or last use began
	  BrandFloor    the root's standing height over the ground under it when it
	                began (it hovers above this; Deadeye kneels at it), so a
	                use started mid-jump hovers no higher than one from the ground
	  BrandYaw      the way the body faced when it began, radians
	  BrandLock     true while this module holds Humanoid.AutoRotate off (nil after)
	  BrandEarned   seconds of cooldown the player's damage has earned, all told
	                (written only by the server's BrandService, outside the simulation)
	  BrandSpentAt  BrandEarned as the current or last use began (nil: 0), so
	                what counts toward the next use is BrandEarned - BrandSpentAt

	The body's turn comes straight from the clock (BrandYaw plus the spin
	rate times the time spent spinning), so the server and the predicting
	client always agree on it.

	Returns the velocity the shared push should hold this frame, or nil. While
	it returns one, the push also holds the character up (Movement/init gives
	the push vertical force then).
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Brands = require(script.Parent.Parent.Tables.Brands)
local DayClock = require(script.Parent.Parent.Util.DayClock)
local Presses = require(script.Parent.Presses)
local Stun = require(script.Parent.Stun)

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

local IS_STUDIO = RunService:IsStudio()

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

-- The phase while the power is under way (with the seconds spent in it),
-- nil otherwise. A spin Brand: "rise" or "spin". A beam Brand: "draw",
-- "charge", "fire" or "recover".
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
	if brand.kind == "beam" then
		local draw = brand.drawSeconds or 0
		local charge = draw + (brand.chargeSeconds or 0)
		local beam = charge + (brand.beamSeconds or 0)
		if elapsed < draw then
			return "draw", elapsed
		elseif elapsed < charge then
			return "charge", elapsed - draw
		elseif elapsed < beam then
			return "fire", elapsed - charge
		end
		return "recover", elapsed - beam
	end
	if elapsed < brand.riseSeconds then
		return "rise", elapsed
	end
	return "spin", elapsed - brand.riseSeconds
end

-- The way a beam Brand fires, level, from the yaw it began with.
function Brand.aim(character: Model): Vector3
	local yaw = (character:GetAttribute("BrandYaw") :: number?) or 0
	return Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
end

-- Is the rifle in the hand (a beam Brand, between sniperIn and sniperOut)?
function Brand.sniperOut(character: Model, now: number): boolean
	local brand = Brand.of(character)
	local started = Brand.startedAt(character)
	if brand == nil or started == nil or brand.kind ~= "beam" or not Brand.isActive(character, now) then
		return false
	end
	local elapsed = now - started
	return elapsed >= (brand.sniperIn or 0) and elapsed < (brand.sniperOut or Brands.seconds(brand))
end

-- What the hands hold while a Brand is under way: "both" pistols (a spin)
-- or "none" (a beam: the rifle), or nil when no Brand is under way.
function Brand.hands(character: Model, now: number): string?
	local brand = Brand.of(character)
	if brand == nil or not Brand.isActive(character, now) then
		return nil
	end
	return if brand.kind == "spin" then "both" else "none"
end

function Brand.isActive(character: Model, now: number): boolean
	return (Brand.phase(character, now)) ~= nil
end

-- The cooldown in force: the Brand's, or Studio's DevBrandCooldown.
function Brand.cooldownOf(brand: Brands.Brand): number
	if IS_STUDIO then
		local dev = Workspace:GetAttribute("DevBrandCooldown")
		if type(dev) == "number" and dev >= 0 then
			return dev
		end
	end
	return brand.cooldown
end

local function numberAttribute(character: Model, name: string): number
	local value = character:GetAttribute(name)
	return if type(value) == "number" and value == value then value else 0
end

-- Seconds of charge this body has earned in all (0 when none).
function Brand.earned(character: Model): number
	return numberAttribute(character, "BrandEarned")
end

-- Seconds of charge earned since the current or last use began, uncapped.
function Brand.unspent(character: Model): number
	return Brand.earned(character) - numberAttribute(character, "BrandSpentAt")
end

-- Seconds of cooldown fighting has taken off since the current or last use
-- began, at most Brands.CHARGE.most of it.
function Brand.charge(character: Model): number
	local brand = Brand.of(character)
	if brand == nil then
		return 0
	end
	return math.clamp(Brand.unspent(character), 0, Brand.cooldownOf(brand) * Brands.CHARGE.most)
end

-- Seconds until the Brand can be used again (0: ready).
function Brand.cooldownLeft(character: Model, now: number): number
	local brand = Brand.of(character)
	local started = Brand.startedAt(character)
	if brand == nil or started == nil then
		return 0
	end
	return math.max(0, started + Brands.lasts(brand) + Brand.cooldownOf(brand) - Brand.charge(character) - now)
end

-- Is it high noon on the day clock, when no Brand can start?
function Brand.isQuiet(): boolean
	return Brands.quietAt(DayClock.hour())
end

-- Real seconds until high noon ends (0 outside it), and how long it lasts.
function Brand.quietLeft(): (number, number)
	local span = DayClock.secondsAt(Brands.QUIET.to) - DayClock.secondsAt(Brands.QUIET.from)
	local hour = DayClock.hour()
	if not Brands.quietAt(hour) then
		return 0, span
	end
	return math.max(0, DayClock.secondsAt(Brands.QUIET.to) - DayClock.secondsAt(hour)), span
end

-- What the Brand slot shows: seconds until Q works again, and the span they
-- count down from (the cooldown, or high noon when that ends later).
function Brand.readyIn(character: Model, now: number): (number, number)
	local brand = Brand.of(character)
	if brand == nil then
		return 0, 0
	end
	local left = Brand.cooldownLeft(character, now)
	local quiet, span = Brand.quietLeft()
	if quiet > left then
		return quiet, span
	end
	return left, Brand.cooldownOf(brand)
end

-- The pistols are in the hands for the whole of a spin Brand (a beam Brand
-- holds the rifle instead).
function Brand.gunsOut(character: Model, now: number): boolean
	local brand = Brand.of(character)
	return brand ~= nil and brand.kind == "spin" and Brand.isActive(character, now)
end

local function smooth(u: number): number
	u = math.clamp(u, 0, 1)
	return u * u * (3 - 2 * u)
end

local GROUND_SEARCH = 50 -- studs below the root the ground is looked for
local SKIP_FOLDERS = { "Effects", "FeelEffects", "Hitboxes", "PlayerHitboxes" }

-- The root's height when standing on the ground under the character: every
-- use hovers at the same height whether it started standing or mid-jump
-- (user, 2026-12-01, Dust Devil: "make it always be the same height"). Read
-- the same way on the server and the predicting client. Falls back to the
-- root's own height if there is no ground within GROUND_SEARCH.
local function standingHeight(rig: any): number
	local root: BasePart = rig.root
	local character: Model = rig.character
	local position = root.CFrame.Position
	local skip: { Instance } = { character }
	for _, name in SKIP_FOLDERS do
		local folder = workspace:FindFirstChild(name)
		if folder then
			table.insert(skip, folder)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	params.FilterDescendantsInstances = skip
	local hit = workspace:Raycast(position, Vector3.new(0, -GROUND_SEARCH, 0), params)
	if hit == nil then
		return position.Y
	end
	-- HipHeight may not be readable inside the simulation; R15's is 2.
	local ok, hip = pcall(function()
		return rig.humanoid.HipHeight
	end)
	local hipHeight = if ok and type(hip) == "number" and hip > 0 then hip else 2
	return hit.Position.Y + hipHeight + root.Size.Y / 2
end

-- Starts the power now, from where the character stands and faces, unless
-- it is high noon (then false). The press does this (below); so does an NPC
-- that decides to use its Brand (Server Gunslingers), which then calls
-- Brand.step each frame like a player.
function Brand.start(rig: any, now: number): boolean
	if Brand.isQuiet() then
		return false
	end
	local character: Model = rig.character
	local root: BasePart = rig.root
	local look = root.CFrame.LookVector
	-- A beam goes where a player's camera looks (on the server, the camera
	-- sent with their input, so both sides agree).
	local brand = Brand.of(character)
	if brand and brand.kind == "beam" and rig.player then
		local state = rig.player:GetCameraState()
		local camera = state and state.CFrame
		if camera then
			local flat = Vector3.new(camera.LookVector.X, 0, camera.LookVector.Z)
			if flat.Magnitude > 1e-3 then
				look = flat.Unit
			end
		end
	end
	character:SetAttribute("BrandStart", now)
	-- The fighting charge restarts from here (nil while nothing was earned: one attribute fewer).
	local earned = Brand.earned(character)
	character:SetAttribute("BrandSpentAt", if earned > 0 then earned else nil)
	character:SetAttribute("BrandFloor", standingHeight(rig))
	character:SetAttribute("BrandYaw", math.atan2(-look.X, -look.Z))
	character:SetAttribute("BrandLock", true)
	return true
end

-- `blocked`: a roll or dash has the body, so a press does nothing. (An NPC
-- has no Brand input: nothing is pressed, and this only carries on a Brand
-- that Brand.start began.)
function Brand.step(rig: any, now: number, blocked: boolean): Vector3?
	local character: Model = rig.character
	local humanoid: Humanoid = rig.humanoid
	local root: BasePart = rig.root

	local fresh = Presses.edge(character, "Brand", rig.brandAction)

	local brand = Brand.of(character)
	if brand == nil then
		return nil
	end

	-- Stunned: the press waits for the stun to end.
	local pressed = Stun.press(character, "BrandBuffered", fresh, Stun.isOn(character))
	if
		pressed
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
			character:SetAttribute("BrandLock", nil)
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
