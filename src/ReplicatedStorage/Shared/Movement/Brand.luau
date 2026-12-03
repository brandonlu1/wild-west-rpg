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

	The 2026-12-01 Legendaries use the same four phases, planted, facing the
	camera's aim (a player) as they began. Where everything they send out is
	comes from the clock and the start attributes (Brand.trainNose,
	Brand.lassoStage, Brand.cardShotAt, Brand.starAt), so the server deals
	the damage and clients draw it without anything being sent, except Dead
	Man's Hand's targets (BrandService picks them and sends "brandMarks"):
	  Ghost Train (kind "train")  the right pistol points at the sky
	         ("charge"), fires, and a ghost locomotive runs down the aim from
	         behind the shooter ("fire")
	  Roundup (kind "lasso")  a lasso whirls overhead ("charge"), is thrown
	         ahead ("fire"), and through "recover" cinches, holds and slams
	         whoever it caught (Brand.lassoStage)
	  Dead Man's Hand (kind "cards")  cards fanned ("draw") and flung to the
	         targets ("charge"), then the right pistol shoots each ("fire")
	  Sheriff's Star (kind "star")  the star drawn, wound up and thrown; it
	         flies on after the thrower can move again (Brands.lasts), and
	         the cooldown starts when it is home

	The 2026-12-02 Legendaries, the same four phases:
	  Flash Draw (kind "dash")  the hand on the grip ("draw"), coiled
	         ("charge"), then the one Brand that moves the body: for the
	         first actSeconds of "fire" it dashes dashDistance studs along
	         the aim (the push carries it; walls stop it), then stands and
	         holsters; the hits land cutAt after the dash (BrandService)
	  Gun Kata (kind "kata")  both hands to the holsters, coiled; then the
	         body vanishes where it stands (it never moves) while a double
	         of it jumps target to target (Brand.kataJump, Brand.kataShotAt;
	         the targets are BrandService's, "brandKata"); back at
	         Brand.kataBackAt, the guns spun home and clicked in at
	         Brand.kataClickAt
	  Iron Deputy (kind "turret")  thrown down (Brand.turretAt,
	         Brand.turretStage); it stands and shoots after the thrower can
	         move again, and the cooldown starts when it folds up
	  Powder Keg (kind "keg")  set down, kicked (Brand.kegAt), shot
	         (Brand.kegBlastAt)

	The League of Legends inspired pair (2026-12-02):
	  Curtain Call (kind "snipe")  down on one knee with the long rifle; the
	         shots go off at Brand.snipeAt (their targets BrandService's,
	         "brandSnipe")
	  Collateral Damage (kind "slug")  the shotgun up and braced; the slug
	         goes off as "fire" starts and the kick throws the body back
	         (Brand.kickSpeed, the second Brand that moves it); the burst is
	         BrandService's ("brandSlug")

	The anime-styles set (2026-12-02):
	  High Noon (kind "duel")  the bells (Brand.duelTollAt) and the draw
	         (Brand.duelShotAt); who is called out is BrandService's
	         ("brandDuel")
	  Ink Brand (kind "ink")  strokes (Brand.inkStrokeAt) round a circle at
	         Brand.inkCentre, closed (Brand.inkSealAt), erupting
	         (Brand.inkEruptAt)
	  Ricochet (kind "ricochet")  the bolt's run is BrandService's
	         ("brandRicochet")
	  Lights Out (kind "lightsout")  Flash Draw's dash (Brand.dashSpeed),
	         the shot as it ends (Brand.blastAt; "brandLightsOut")

	The ranged Wild West set (2026-12-02): each lands on BrandTarget, where
	the camera looked when it began (Brand.target), and outlives the pose
	(lingerSeconds):
	  Buzzard Circle (kind "buzzards")  the dives (Brand.buzzardDiveAt,
	         buzzardLandAt); who each one takes is BrandService's
	         ("brandBuzzard")
	  Hot Iron (kind "iron")  the slam (Brand.ironSlamAt), the burns
	         (Brand.ironBurnAt)
	  Black Gold (kind "gusher")  the gusher (Brand.gushAt), the second shot
	         (Brand.igniteAt), the burning rain (Brand.gushBurnAt)
	  Telegraph Line (kind "telegraph")  the poles (Brand.telegraphPoles,
	         telegraphPoleAt), the Morse (Brand.telegraphPulses); who each
	         pulse jolts is BrandService's ("brandTelegraph")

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
	  BrandTarget a ranged Brand's spot on the ground, where the camera
	              looked (Brand.target)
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
-- nil otherwise. A spin Brand: "rise" or "spin". Every other kind: "draw",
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
	if brand.kind ~= "spin" then
		local draw = brand.drawSeconds or 0
		local charge = draw + (brand.chargeSeconds or 0)
		local beam = charge + (brand.beamSeconds or brand.spraySeconds or brand.actSeconds or 0)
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

-- The 2026-12-01 Legendaries --------------------------------------------------
-- Pure arithmetic on the attributes Brand.start set (BrandStart, BrandYaw,
-- BrandAt), so the server (BrandService) and every client (BrandController)
-- agree on where everything is without sending it.

-- Is the right pistol in the hand (a train or cards Brand, between pistolIn and pistolOut)?
function Brand.pistolOut(character: Model, now: number): boolean
	local brand = Brand.of(character)
	local started = Brand.startedAt(character)
	if brand == nil or started == nil or brand.pistolIn == nil or not Brand.isActive(character, now) then
		return false
	end
	local elapsed = now - started
	return elapsed >= (brand.pistolIn or 0) and elapsed < (brand.pistolOut or Brands.seconds(brand))
end

-- Where the use under way (or the last one) began on the ground (BrandAt),
-- and its flat aim (BrandYaw). nil if it never started.
function Brand.origin(character: Model): (Vector3?, Vector3)
	local at = character:GetAttribute("BrandAt")
	if typeof(at) ~= "Vector3" then
		return nil, Vector3.new(0, 0, -1)
	end
	return at, Brand.aim(character)
end

-- Ghost Train: how far along the aim the locomotive's nose is from where the
-- shooter stood (BrandAt), `elapsed` seconds into the use. Before the run it
-- waits trainBehind studs back; it carries on past the end of the fire phase
-- (drawn leaving), and stops counting for hits at the reach.
function Brand.trainNose(brand: Brands.Brand, elapsed: number): number
	local running = math.max(0, elapsed - brand.riseSeconds)
	return -(brand.trainBehind or 0) + (brand.trainSpeed or 0) * running
end

-- Roundup: where the loop lands (the middle of the round-up), on the ground
-- the shooter stood on.
function Brand.loopCentre(brand: Brands.Brand, at: Vector3, aim: Vector3): Vector3
	return at + aim * (brand.throwDistance or 0)
end

-- Roundup: the stage of the catch, with the share of it done: "swing",
-- "flying" (the loop in the air), "cinch", "hold", "slam", or nil once over.
function Brand.lassoStage(brand: Brands.Brand, elapsed: number): (string?, number)
	local thrown = brand.riseSeconds
	local landed = thrown + (brand.actSeconds or 0)
	local cinched = landed + (brand.cinchSeconds or 0)
	local held = cinched + (brand.holdSeconds or 0)
	local slammed = held + (brand.slamSeconds or 0)
	if elapsed < 0 then
		return nil, 0
	elseif elapsed < thrown then
		return "swing", elapsed / thrown
	elseif elapsed < landed then
		return "flying", (elapsed - thrown) / math.max(landed - thrown, 1e-3)
	elseif elapsed < cinched then
		return "cinch", (elapsed - landed) / math.max(cinched - landed, 1e-3)
	elseif elapsed < held then
		return "hold", (elapsed - cinched) / math.max(held - cinched, 1e-3)
	elseif elapsed < slammed then
		return "slam", (elapsed - held) / math.max(slammed - held, 1e-3)
	end
	return nil, 0
end

-- Roundup: how high the tied bundle is above the ground through the slam
-- (u: share of the slam done): hauled up fast, a hang at the top, then
-- slammed down. It lands (the damage) SLAM_HIT of the way through.
Brand.SLAM_HIT = 0.72
function Brand.slamHeight(brand: Brands.Brand, u: number): number
	local lift = brand.slamLift or 8
	if u < 0.4 then
		local a = u / 0.4
		return lift * (1 - (1 - a) * (1 - a))
	elseif u < 0.55 then
		return lift
	elseif u < Brand.SLAM_HIT then
		local a = (u - 0.55) / (Brand.SLAM_HIT - 0.55)
		return lift * (1 - a * a)
	end
	return 0
end

-- Dead Man's Hand: seconds into the use that card `n` (1 is the first) is shot.
function Brand.cardShotAt(brand: Brands.Brand, n: number): number
	return brand.riseSeconds + (brand.firstShot or 0) + (n - 1) * (brand.shotGap or 0.15)
end

-- Sheriff's Star: where the star is `elapsed` seconds into the use, thrown
-- from `at` (BrandAt, on the ground) along `aim`, coming home to `home` (the
-- thrower's chest now). Returns the position and its stage ("out", "grind",
-- "back"), or nil while it is in the hand or home again.
Brand.STAR_HEIGHT = 3.4 -- studs above the ground it flies at (the thrower's chest)
function Brand.starAt(brand: Brands.Brand, elapsed: number, at: Vector3, aim: Vector3, home: Vector3?): (Vector3?, string?)
	local t = elapsed - brand.riseSeconds - (brand.throwAt or 0)
	if t < 0 then
		return nil, nil
	end
	local right = Vector3.new(-aim.Z, 0, aim.X)
	local lift = Vector3.new(0, Brand.STAR_HEIGHT, 0)
	local start = at + lift + aim * 1.5 + right * 0.6
	local far = at + lift + aim * (brand.throwDistance or 30)
	local out, grind, back = brand.outSeconds or 0.5, brand.grindSeconds or 1, brand.backSeconds or 0.5
	if t < out then
		local u = t / out
		u = 1 - (1 - u) ^ 3 -- fast off the hand, slowing as it gets there
		return start:Lerp(far, u), "out"
	end
	t -= out
	if t < grind then
		-- grinding in place, wobbling in a small circle
		local w = t * 7
		return far + right * math.sin(w) * 0.8 + aim * (math.cos(w) - 1) * 0.8, "grind"
	end
	t -= grind
	if t < back then
		local u = t / back
		u = u * u -- slow to turn round, fast home
		return far:Lerp(home or start, u), "back"
	end
	return nil, nil
end


-- Flash Draw: is the body dashing `elapsed` seconds in, and how fast (studs
-- a second along the aim)?
function Brand.dashSpeed(brand: Brands.Brand, elapsed: number): number
	local from = brand.riseSeconds
	local act = brand.actSeconds or 0.2
	if (brand.kind ~= "dash" and brand.kind ~= "lightsout") or elapsed < from or elapsed >= from + act then
		return 0
	end
	return (brand.dashDistance or 30) / act
end

-- Curtain Call: seconds into the use shot n (1 is the first) goes off, and
-- how many shots there are.
function Brand.snipeAt(brand: Brands.Brand, n: number): number
	local times = brand.shotTimes
	return brand.riseSeconds + (if times and times[n] then times[n] else (n - 1) * (brand.shotEvery or 0.6))
end

function Brand.snipeCount(brand: Brands.Brand): number
	return if brand.shotTimes then #brand.shotTimes else 4
end

-- Collateral Damage: how fast the kick is throwing the body back `elapsed`
-- seconds in (studs a second, against the aim). Hardest at the shot, easing
-- to nothing over kickSeconds, kickDistance studs in all.
function Brand.kickSpeed(brand: Brands.Brand, elapsed: number): number
	if brand.kind ~= "slug" then
		return 0
	end
	local kick = brand.kickSeconds or 0.3
	local t = elapsed - brand.riseSeconds
	if t < 0 or t >= kick then
		return 0
	end
	return 2 * (brand.kickDistance or 14) / kick * (1 - t / kick)
end

-- High Noon: seconds into the use that bell n tolls, and that the draw is.
function Brand.duelTollAt(brand: Brands.Brand, n: number): number
	local tolls = brand.tolls
	return brand.riseSeconds + (if tolls and tolls[n] then tolls[n] else 0.25 + (n - 1) * 0.6)
end

function Brand.duelShotAt(brand: Brands.Brand): number
	return brand.riseSeconds + (brand.drawAt or 2)
end

-- Ink Brand: seconds into the use that stroke n is shot, that the circle
-- closes and that it erupts; and the circle's centre from where the shooter
-- stood (BrandAt) and the aim.
function Brand.inkStrokeAt(brand: Brands.Brand, n: number): number
	return brand.riseSeconds + (brand.strokeAt or 0.05) + (n - 1) * (brand.strokeGap or 0.17)
end

function Brand.inkSealAt(brand: Brands.Brand): number
	return brand.riseSeconds + (brand.sealAt or 1.05)
end

function Brand.inkEruptAt(brand: Brands.Brand): number
	return brand.riseSeconds + (brand.eruptAt or 1.85)
end

function Brand.inkCentre(brand: Brands.Brand, at: Vector3, aim: Vector3): Vector3
	local flat = Vector3.new(aim.X, 0, aim.Z)
	flat = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
	return at + flat * (brand.inkAhead or 12)
end

-- Lights Out: seconds into the use that the shot goes off (the dash's end).
function Brand.blastAt(brand: Brands.Brand): number
	return brand.riseSeconds + (brand.actSeconds or 0.2)
end

-- The ranged Wild West set ------------------------------------------------------

-- Where a ranged Brand lands (BrandTarget: Brand.start put it where the
-- camera's ray met the ground), or nil if it never started.
function Brand.target(character: Model): Vector3?
	local target = character:GetAttribute("BrandTarget")
	return if typeof(target) == "Vector3" then target else nil
end

-- Buzzard Circle: seconds into the use that bird n (1 is the first) leaves
-- the circle; it lands diveSeconds later.
function Brand.buzzardDiveAt(brand: Brands.Brand, n: number): number
	return brand.riseSeconds + (brand.gatherSeconds or 0.9) + (brand.circleSeconds or 0.9) + (n - 1) * (brand.diveGap or 0.25)
end

function Brand.buzzardLandAt(brand: Brands.Brand, n: number): number
	return Brand.buzzardDiveAt(brand, n) + (brand.diveSeconds or 0.3)
end

-- Hot Iron: seconds into the use that the iron slams, and that burn n
-- (1 is the first) comes.
function Brand.ironSlamAt(brand: Brands.Brand): number
	return brand.riseSeconds + (brand.dropAt or 0.6)
end

function Brand.ironBurnAt(brand: Brands.Brand, n: number): number
	return Brand.ironSlamAt(brand) + n * (brand.burnEvery or 0.5)
end

-- Black Gold: seconds into the use that the gusher erupts, that the second
-- shot lights it, and that burning-rain burn n (1 is the first) comes.
function Brand.gushAt(brand: Brands.Brand): number
	return brand.riseSeconds + (brand.gushAt or 0.3)
end

function Brand.igniteAt(brand: Brands.Brand): number
	return brand.riseSeconds + (brand.igniteAt or 1.3)
end

function Brand.gushBurnAt(brand: Brands.Brand, n: number): number
	return Brand.igniteAt(brand) + n * (brand.burnEvery or 0.4)
end

-- Telegraph Line: where the two poles stand (the first to the shooter's
-- left), across the aim either side of the target.
function Brand.telegraphPoles(brand: Brands.Brand, target: Vector3, aim: Vector3): (Vector3, Vector3)
	local right = Vector3.new(-aim.Z, 0, aim.X)
	right = if right.Magnitude > 1e-3 then right.Unit else Vector3.xAxis
	local half = brand.radius
	return target - right * half, target + right * half
end

-- Seconds into the use that pole n (1 or 2) is shot in.
function Brand.telegraphPoleAt(brand: Brands.Brand, n: number): number
	return brand.riseSeconds + (n - 1) * (brand.poleGap or 0.2)
end

local MORSE = {
	A = ".-", B = "-...", C = "-.-.", D = "-..", E = ".", F = "..-.", G = "--.", H = "....",
	I = "..", J = ".---", K = "-.-", L = ".-..", M = "--", N = "-.", O = "---", P = ".--.",
	Q = "--.-", R = ".-.", S = "...", T = "-", U = "..-", V = "...-", W = ".--", X = "-..-",
	Y = "-.--", Z = "--..",
}

-- Telegraph Line: the message's pulses in order, each { at = seconds into
-- the use it leaves the first pole, long = a dash, letter = which letter of
-- the message it ends (0 if it doesn't) }, and the seconds into the use
-- that STOP snaps the wire. International Morse timing: a dash is three
-- units, one unit between the pulses of a letter, three between letters.
local schedules: { [any]: { pulses: { any }, snapAt: number } } = setmetatable({}, { __mode = "k" }) :: any

function Brand.telegraphPulses(brand: Brands.Brand): ({ any }, number)
	local cached = schedules[brand]
	if cached then
		return cached.pulses, cached.snapAt
	end
	local unit = brand.morseUnit or 0.075
	local t = brand.riseSeconds + (brand.pulsesAt or 0.6)
	local pulses = {}
	local message = string.upper(brand.message or "DRAW")
	for i = 1, #message do
		local code = MORSE[string.sub(message, i, i)]
		if code then
			for j = 1, #code do
				local long = string.sub(code, j, j) == "-"
				table.insert(pulses, { at = t, long = long, letter = if j == #code then i else 0 })
				t += (if long then 3 else 1) * unit
				if j < #code then
					t += unit
				end
			end
			t += 3 * unit
		end
	end
	local snapAt = t + (brand.pulseSeconds or 0.32) + 0.15
	schedules[brand] = { pulses = pulses, snapAt = snapAt }
	return pulses, snapAt
end

-- Gun Kata: seconds into the use that jump n (1 is the first) starts, and
-- that its two shots go off.
function Brand.kataJumpAt(brand: Brands.Brand, n: number): number
	return brand.riseSeconds + (n - 1) * (brand.jumpGap or 0.2)
end

function Brand.kataShotAt(brand: Brands.Brand, n: number): number
	return Brand.kataJumpAt(brand, n) + (brand.kataShot or 0.07)
end

-- Gun Kata: when the body is back (after the last jump) and when the guns
-- click into their holsters (everyone shot is hit again).
function Brand.kataBackAt(brand: Brands.Brand): number
	return brand.riseSeconds + (brand.jumps or 6) * (brand.jumpGap or 0.2)
end

function Brand.kataClickAt(brand: Brands.Brand): number
	return Brand.kataBackAt(brand) + (brand.clickAt or 0.6)
end

-- Gun Kata: the jump under way `elapsed` seconds in (1..jumps) and how far
-- through it (0..1), or nil while the body is not away.
function Brand.kataJump(brand: Brands.Brand, elapsed: number): (number?, number)
	local gap = brand.jumpGap or 0.2
	local into = elapsed - brand.riseSeconds
	if into < 0 or elapsed >= Brand.kataBackAt(brand) then
		return nil, 0
	end
	local n = math.floor(into / gap) + 1
	return n, (into - (n - 1) * gap) / gap
end

-- Iron Deputy: where it stands, on the ground ahead of where the thrower was.
function Brand.turretAt(brand: Brands.Brand, at: Vector3, aim: Vector3): Vector3
	return at + aim * (brand.placeAhead or 5)
end

-- Iron Deputy: the stage it is in `elapsed` seconds into the use, with the
-- share of that stage done: "carried" (on the thrower's back, then thrown:
-- the draw and charge), "unfold", "firing", "fold", or nil once gone.
function Brand.turretStage(brand: Brands.Brand, elapsed: number): (string?, number)
	local landed = brand.riseSeconds
	local unfolded = landed + (brand.unfoldSeconds or 0.4)
	local fired = unfolded + (brand.turretSeconds or 6)
	local gone = fired + (brand.foldSeconds or 0.3)
	if elapsed < 0 then
		return nil, 0
	elseif elapsed < landed then
		return "carried", elapsed / landed
	elseif elapsed < unfolded then
		return "unfold", (elapsed - landed) / math.max(unfolded - landed, 1e-3)
	elseif elapsed < fired then
		return "firing", (elapsed - unfolded) / math.max(fired - unfolded, 1e-3)
	elseif elapsed < gone then
		return "fold", (elapsed - fired) / math.max(gone - fired, 1e-3)
	end
	return nil, 0
end

-- Iron Deputy: seconds into the use that shot n (1 is the first) goes off.
function Brand.turretShotAt(brand: Brands.Brand, n: number): number
	return brand.riseSeconds + (brand.unfoldSeconds or 0.4) + (n - 1) * brand.shotEvery
end

-- Powder Keg: where the keg's middle is `elapsed` seconds in and how far it
-- has rolled (studs; its turn is that over KEG_RADIUS). Set down at the
-- feet halfway through the draw, kicked at the end of the charge, rolling
-- rollDistance studs over rollSeconds (slowing, with little hops), then
-- sitting there until the shot. nil before it is set down and after the blast.
Brand.KEG_RADIUS = 1.1
local KEG_FEET = 1.8 -- studs ahead of the feet it is set down
function Brand.kegAt(brand: Brands.Brand, elapsed: number, at: Vector3, aim: Vector3): (Vector3?, number)
	local set = (brand.drawSeconds or 0.3) * 0.5
	local kicked = brand.riseSeconds
	if elapsed < set or elapsed >= Brand.kegBlastAt(brand) then
		return nil, 0
	end
	local lift = Vector3.new(0, Brand.KEG_RADIUS, 0)
	if elapsed < kicked then
		return at + aim * KEG_FEET + lift, 0
	end
	local u = math.clamp((elapsed - kicked) / (brand.rollSeconds or 0.8), 0, 1)
	local along = KEG_FEET + ((brand.rollDistance or 20) - KEG_FEET) * (1 - (1 - u) * (1 - u))
	local hop = 0.7 * math.abs(math.sin(u * 3 * math.pi)) * (1 - u)
	return at + aim * along + lift + Vector3.new(0, hop, 0), along - KEG_FEET
end

-- Powder Keg: seconds into the use the shot blows it.
function Brand.kegBlastAt(brand: Brands.Brand): number
	return brand.riseSeconds + (brand.shotDelay or 0.85)
end

-- What the hands hold while a Brand is under way: "both" pistols (a spin;
-- a kata between pistolIn and pistolOut),
-- "right" (the right pistol: a train or cards Brand between pistolIn and
-- pistolOut), "none" (the rifle, the gatling, the lasso, the cards, the
-- star), or nil when no Brand is under way.
function Brand.hands(character: Model, now: number): string?
	local brand = Brand.of(character)
	if brand == nil or not Brand.isActive(character, now) then
		return nil
	end
	if brand.kind == "spin" then
		return "both"
	end
	if brand.kind == "kata" then
		return if Brand.pistolOut(character, now) then "both" else "none"
	end
	return if Brand.pistolOut(character, now) then "right" else "none"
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
	return math.max(0, started + Brands.lasts(brand) + brand.cooldown - now)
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

-- A ranged Brand's target (BrandTarget): where the camera's ray meets the
-- world, pulled in to at most aimRange and out to at least aimMin studs
-- across the ground from `at`, then dropped to the ground there. Looking at
-- the sky (no hit), or an NPC with no camera, gives a spot straight ahead.
-- Read the same way on the server (the camera sent with the input) and on
-- the predicting client.
local function aimedGround(brand: Brands.Brand, character: Model, camera: CFrame?, at: Vector3, look: Vector3): Vector3
	local range = brand.aimRange or 60
	local nearest = math.min(brand.aimMin or 10, range)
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
	local spot: Vector3? = nil
	if camera then
		local reach = (camera.Position - at).Magnitude + range + 10
		local hit = workspace:Raycast(camera.Position, camera.LookVector * reach, params)
		spot = if hit then hit.Position else nil
	end
	local offset = if spot then Vector3.new(spot.X - at.X, 0, spot.Z - at.Z) else look * (if camera then range else range * 0.6)
	local direction = if offset.Magnitude > 1e-3 then offset.Unit else look
	local distance = math.clamp(offset.Magnitude, nearest, range)
	local flat = at + direction * distance
	-- dropped from just above where it was aimed (or high, for the sky)
	local top = if spot and distance >= offset.Magnitude - 0.01 then spot.Y + 3 else at.Y + 30
	local drop = Vector3.new(0, -(math.max(top - at.Y, 0) + GROUND_SEARCH), 0)
	-- the ground, not whoever was aimed at: anyone standing there is skipped
	for _ = 1, 4 do
		local down = workspace:Raycast(Vector3.new(flat.X, top, flat.Z), drop, params)
		if down == nil then
			break
		end
		local body = down.Instance:FindFirstAncestorWhichIsA("Model")
		if body == nil or body:FindFirstChildOfClass("Humanoid") == nil then
			return down.Position
		end
		table.insert(skip, body)
		params.FilterDescendantsInstances = skip
	end
	return Vector3.new(flat.X, at.Y, flat.Z)
end

-- Starts the power now, from where the character stands and faces. The
-- press does this (below); so does an NPC that decides to use its Brand
-- (Server Gunslingers), which then calls Brand.step each frame like a player.
function Brand.start(rig: any, now: number)
	local character: Model = rig.character
	local root: BasePart = rig.root
	local look = root.CFrame.LookVector
	-- A beam (and every aimed Brand: the train's line, the lasso's throw, the
	-- cards, the star's throw) goes where a player's camera looks (on the
	-- server, the camera sent with their input, so both sides agree).
	local brand = Brand.of(character)
	if brand and brand.kind ~= "spin" and brand.kind ~= "barrage" and rig.player then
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
	local at = Vector3.new(position.X, ground, position.Z)
	character:SetAttribute("BrandStart", now)
	character:SetAttribute("BrandFloor", standing)
	character:SetAttribute("BrandAt", at)
	character:SetAttribute("BrandYaw", math.atan2(-look.X, -look.Z))
	character:SetAttribute("BrandLock", true)
	if brand and brand.aimRange then
		-- a ranged Brand: where the camera looks, on the ground
		local state = if rig.player then rig.player:GetCameraState() else nil
		character:SetAttribute("BrandTarget", aimedGround(brand, character, state and state.CFrame, at, look))
	end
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

	-- Flash Draw's (and Lights Out's) dash: straight along the aim, from the clock alone.
	local started = Brand.startedAt(character)
	if (brand.kind == "dash" or brand.kind == "lightsout") and started then
		local speed = Brand.dashSpeed(brand, now - started)
		if speed > 0 then
			drift = Brand.aim(character) * speed
		end
	end
	-- Collateral Damage's kick: straight back against the aim.
	if brand.kind == "slug" and started then
		local speed = Brand.kickSpeed(brand, now - started)
		if speed > 0 then
			drift = -Brand.aim(character) * speed
		end
	end

	return drift + Vector3.new(0, vertical, 0)
end

return Brand
