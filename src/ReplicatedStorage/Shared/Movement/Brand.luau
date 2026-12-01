--!strict
--[[
	Brand: the player's ultimate, on the Brand input (Q, gamepad L1, or the
	Brand slot on the hotbar). What it does comes from the character's Brand
	(Shared.Tables.Brands). Two kinds so far.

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

	Hailstorm (kind "barrage"), the same four phases: the character plants
	its feet and swings out a gatling ("draw"), the barrels spin up
	("charge"), it sprays a round into the sky every shotEvery while the body
	turns ("fire"), then lowers the gun ("recover"). Each round comes back
	down rainDelay seconds after it went up, out the way the gun pointed
	(Brand.round), so the rain follows the spiral; the server deals it
	(BrandService), clients draw it from the same arithmetic. Planted, no
	drift; the pistols stay holstered.

	While it lasts nothing else moves the body: no dash, roll, slide, crouch,
	aiming, firing, drawing or reloading. It can't start during a roll or a
	dash. It can start in the air. It is ready again `cooldown` seconds after
	it ends. A knock-out ends it at once.

	Runs inside the simulation on the server and the predicting client. State
	that must survive a rollback is in attributes on the character:
	  Brand       which Brand it carries (a key in Tables.Brands; set by the server)
	  BrandHeld   was the Brand input down last frame (to catch the press edge)
	  BrandStart  time() the current or last use began
	  BrandFloor  the root's standing height over the ground under it when it
	              began (it hovers above this; Deadeye kneels at it), so a
	              use started mid-jump hovers no higher than one from the ground
	  BrandYaw    the way the body faced when it began, radians
	  BrandAt     where it began: the root's X and Z, and the ground's height
	              under it (a barrage's rain is centred here)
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
	if brand.kind == "beam" or brand.kind == "barrage" then
		local draw = brand.drawSeconds or 0
		local charge = draw + (brand.chargeSeconds or 0)
		local beam = charge + (brand.beamSeconds or brand.spraySeconds or 0)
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

-- A barrage's round number `n` (1 is the first), for the use that began at
-- `started` facing `yaw` from `at` (BrandStart, BrandYaw, BrandAt). Pure
-- arithmetic on those, so the server and every client get the same rain:
--   firedAt  seconds into the use it goes up
--   landsAt  seconds into the use it comes down
--   up       the way it flies up (unit): the gun's aim as it fired
--   ground   where it lands: X and Z, and the ground's height at the start
--            (look for the real ground there from above)
function Brand.round(brand: Brands.Brand, started: number, yaw: number, at: Vector3, n: number)
	local inFire = (n - 1) * brand.shotEvery
	local turned = yaw + 2 * math.pi * brand.turnsPerSecond * inFire
	local flat = Vector3.new(-math.sin(turned), 0, -math.cos(turned))
	local rise = math.rad(brand.elevation or 60)
	local rng = Random.new(math.floor(started * 1000) % 1000003 * 101 + n)
	local inner = brand.innerRadius or 0
	-- Spread evenly over the ring's area (not bunched at the middle), and a
	-- little round the way it was fired.
	local r = math.sqrt(rng:NextNumber(inner * inner / (brand.radius * brand.radius), 1)) * brand.radius
	local spread = rng:NextNumber(-0.35, 0.35)
	local landing = Vector3.new(-math.sin(turned + spread), 0, -math.cos(turned + spread))
	local firedAt = brand.riseSeconds + inFire
	return {
		firedAt = firedAt,
		landsAt = firedAt + (brand.rainDelay or 1),
		up = (flat * math.cos(rise) + Vector3.yAxis * math.sin(rise)).Unit,
		ground = Vector3.new(at.X, at.Y, at.Z) + landing * r,
	}
end

-- The rounds of a character's current or last barrage (empty for any other
-- Brand), with its radius grown by `scale` (Brands.scaled radius / radius).
function Brand.rounds(character: Model, scale: number?): { any }
	local brand = Brand.of(character)
	local started = Brand.startedAt(character)
	local at = character:GetAttribute("BrandAt")
	if brand == nil or brand.kind ~= "barrage" or started == nil or typeof(at) ~= "Vector3" then
		return {}
	end
	local yaw = (character:GetAttribute("BrandYaw") :: number?) or 0
	local list = {}
	for n = 1, Brands.shots(brand) do
		local round = Brand.round(brand, started, yaw, at, n)
		if scale and scale ~= 1 then
			local off = round.ground - at
			round.ground = at + Vector3.new(off.X * scale, 0, off.Z * scale)
		end
		table.insert(list, round)
	end
	return list
end

-- Is the gatling in the hands (a barrage Brand, between gatlingIn and gatlingOut)?
function Brand.gatlingOut(character: Model, now: number): boolean
	local brand = Brand.of(character)
	local started = Brand.startedAt(character)
	if brand == nil or started == nil or brand.kind ~= "barrage" or not Brand.isActive(character, now) then
		return false
	end
	local elapsed = now - started
	return elapsed >= (brand.gatlingIn or 0) and elapsed < (brand.gatlingOut or Brands.seconds(brand))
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
local function standingHeight(rig: any): (number, number)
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
	-- HipHeight may not be readable inside the simulation; R15's is 2.
	local ok, hip = pcall(function()
		return rig.humanoid.HipHeight
	end)
	local hipHeight = if ok and type(hip) == "number" and hip > 0 then hip else 2
	if hit == nil then
		return position.Y, position.Y - hipHeight - root.Size.Y / 2
	end
	-- (the standing root height, and the ground's height)
	return hit.Position.Y + hipHeight + root.Size.Y / 2, hit.Position.Y
end

-- Starts the power now, from where the character stands and faces. The
-- press does this (below); so does an NPC that decides to use its Brand
-- (Server Gunslingers), which then calls Brand.step each frame like a player.
function Brand.start(rig: any, now: number)
	local character: Model = rig.character
	local root: BasePart = rig.root
	local look = root.CFrame.LookVector
	-- A beam fires where a player's camera looks (on the server, the camera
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
	local standing, ground = standingHeight(rig)
	local position = root.CFrame.Position
	character:SetAttribute("BrandStart", now)
	character:SetAttribute("BrandFloor", standing)
	character:SetAttribute("BrandAt", Vector3.new(position.X, ground, position.Z))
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
	elseif brand.kind == "barrage" and phase == "fire" then
		-- turning while it sprays, then holding where the spray ended
		yaw += 2 * math.pi * brand.turnsPerSecond * inPhase
	elseif brand.kind == "barrage" and phase == "recover" then
		yaw += 2 * math.pi * brand.turnsPerSecond * (brand.spraySeconds or 0)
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
