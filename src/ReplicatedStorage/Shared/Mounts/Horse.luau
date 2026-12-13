--!strict
--[[
	Horse: what the server, the riding simulation and every device agree on
	about horses (2026-12-01): coats, the invisible hull, the seat, the gaits
	and their speeds, stamina, and the steering every ridden horse uses.

	A horse is a server Model tagged Horse.TAG: an invisible hull
	("HumanoidRootPart", a box round the barrel) with a legless Humanoid, a
	hidden Seat on the saddle, a LinearVelocity ("StridePush") that only a
	player rider drives, and attributes:
	  Coat     a key of Horse.COATS
	  Tack     "saddle" | "harness" | "none" (what the device draws on it)
	  Hitched  the caravan's name while it pulls one (the caravan moves it)
	  Mood     "calm" | "graze" (head down, eating) | "alert" (head up)
	  Act      a short performance on top of the mood, a key of Horse.ACTS:
	           "neigh", "rear" (up on its hind legs, with a neigh), "paw",
	           "shake", "snort". ActAt = workspace:GetServerTimeNow() when it
	           began. Held = true while an act roots the horse to the spot
	  Stamina  0..STAMINA.max (while a player rides, the rider's character
	           carries it as RideStamina so the simulation can roll it back)
	The device draws the Blender horse (Shared.Tables.HorseMesh) round it.

	Steering (Horse.steer) is plain maths on a CFrame and a velocity so the
	server (free and NPC-ridden horses) and BindToSimulation (player riders,
	predicted on the rider's device) move a horse the same way.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local HorseMesh = require(ReplicatedStorage.Shared.Tables.HorseMesh)

local Horse = {}

-- How big the Blender horse is next to the first one (its withers joint was
-- at 4.6 studs). v3 is 1.3: big enough that a rider sits ON it (user,
-- 2026-12-01: "make the horses bigger so it makes sense for us to ride
-- them"). Every size below follows the mesh, so they can't drift apart.
Horse.SIZE = HorseMesh.joints.withers.Y / 4.6
local S = Horse.SIZE

Horse.TAG = "Horse"
Horse.SEAT_ATTRIBUTE = "HorseSeat" -- on the Seat, so the movement code knows a saddle from a chair
Horse.RIDING_ATTRIBUTE = "Riding" -- on a rider's character while seated on a horse

-- The hull: a box round the barrel (studs). The Humanoid holds its bottom
-- HIP_HEIGHT above the ground, so its centre is ROOT_Y up; the horse's own
-- frame (ground under the hull's centre, -z ahead) is Horse.base.
Horse.HULL = Vector3.new(2.2, 2.4, 6.2) * S
Horse.HIP_HEIGHT = 2.6 * S
Horse.ROOT_Y = Horse.HIP_HEIGHT + Horse.HULL.Y / 2

-- Where the rider's hip joints sit (horse frame), and how far above them
-- the rider's HumanoidRootPart is (R15: 1 stud).
Horse.SEAT = HorseMesh.seat
Horse.RIDER_ROOT_ABOVE_HIPS = 1.0

-- Ground speeds (studs a second). A player walks at 6 and sprints at 18.
Horse.SPEED = {
	walk = 7,
	trot = 15,
	gallop = 28,
}
Horse.ACCEL = 14 -- speeding up
Horse.BRAKE = 26 -- slowing down
-- Turn rate (degrees a second) at a standstill and at a full gallop.
Horse.TURN_SLOW = 170
Horse.TURN_FAST = 75
-- Below this share of a full stick (gamepad, touch) a horse only walks.
Horse.WALK_BELOW = 0.6

-- Galloping wears a horse out; anything slower lets it get its wind back.
-- Run dry and it can't gallop again until it has `recover` back.
Horse.STAMINA = {
	max = 100,
	drain = 11, -- a second at a gallop: about 9 seconds from full
	regain = 14, -- a second at anything else
	recover = 35,
}

-- Gaits the device draws: stride = ground covered per cycle, duty = share
-- of the cycle each hoof is down, phase = where each leg is in the cycle
-- (FR, FL, HR, HL). A walk is four-beat lateral, a trot moves diagonal
-- pairs together, the gallop leads with the right fore.
export type Gait = { name: string, stride: number, duty: number, lift: number, phase: { [string]: number } }
Horse.GAITS = {
	walk = { name = "walk", stride = 5.4 * S, duty = 0.64, lift = 0.35 * S, phase = { HL = 0, FL = 0.25, HR = 0.5, FR = 0.75 } },
	trot = { name = "trot", stride = 7.6 * S, duty = 0.46, lift = 0.55 * S, phase = { FL = 0, HR = 0, FR = 0.5, HL = 0.5 } },
	gallop = { name = "gallop", stride = 13.5 * S, duty = 0.32, lift = 0.75 * S, phase = { HL = 0, HR = 0.12, FL = 0.4, FR = 0.52 } },
} :: { [string]: Gait }

-- Which gait a ground speed is drawn with (with a little overlap so a horse
-- right at a boundary doesn't flicker between two).
function Horse.gaitFor(speed: number, current: string?): string
	local walkTop = if current == "walk" then 10.5 else 9.5
	local trotTop = if current == "gallop" then 19.5 else 21
	if speed < walkTop then
		return "walk"
	elseif speed < trotTop then
		return "trot"
	end
	return "gallop"
end

export type Coat = { coat: Color3, hair: Color3, hoof: Color3 }
Horse.COATS = {
	Bay = { coat = Color3.fromRGB(122, 68, 38), hair = Color3.fromRGB(34, 26, 22), hoof = Color3.fromRGB(46, 40, 36) },
	Chestnut = { coat = Color3.fromRGB(150, 78, 40), hair = Color3.fromRGB(118, 58, 30), hoof = Color3.fromRGB(70, 56, 44) },
	Black = { coat = Color3.fromRGB(40, 34, 32), hair = Color3.fromRGB(24, 20, 18), hoof = Color3.fromRGB(36, 32, 30) },
	Palomino = { coat = Color3.fromRGB(206, 160, 92), hair = Color3.fromRGB(238, 228, 204), hoof = Color3.fromRGB(96, 82, 66) },
	Grey = { coat = Color3.fromRGB(178, 174, 168), hair = Color3.fromRGB(92, 90, 88), hoof = Color3.fromRGB(60, 56, 52) },
	Buckskin = { coat = Color3.fromRGB(192, 148, 94), hair = Color3.fromRGB(34, 26, 22), hoof = Color3.fromRGB(46, 40, 36) },
	-- The Starter Pack's: kept out of COAT_ORDER and the stables' list, so it's never wild or for sale.
	Roan = { coat = Color3.fromRGB(110, 116, 132), hair = Color3.fromRGB(30, 30, 36), hoof = Color3.fromRGB(44, 42, 40) },
} :: { [string]: Coat }
Horse.COAT_ORDER = { "Bay", "Chestnut", "Black", "Palomino", "Grey", "Buckskin" }

-- Tack colours (the meshes are one colour each).
Horse.TACK_COLORS = {
	Blanket = Color3.fromRGB(150, 48, 40),
	Saddle = Color3.fromRGB(98, 58, 32),
	Fenders = Color3.fromRGB(70, 42, 26),
	Bridle = Color3.fromRGB(60, 36, 22),
	Collar = Color3.fromRGB(70, 42, 26),
	Hames = Color3.fromRGB(196, 156, 72),
	BackPad = Color3.fromRGB(60, 36, 22),
	Breeching = Color3.fromRGB(60, 36, 22),
	BlinkerBridle = Color3.fromRGB(60, 36, 22),
}
Horse.LEATHER = Color3.fromRGB(70, 42, 26) -- reins and traces

function Horse.coat(name: string?): Coat
	return Horse.COATS[name or "Bay"] or Horse.COATS.Bay
end

-- The horse's own frame: on the ground under the hull's centre, facing where the hull faces.
function Horse.base(root: CFrame): CFrame
	return root * CFrame.new(0, -Horse.ROOT_Y, 0)
end

-- Where the hidden Seat goes (hull frame). The SeatWeld then holds the
-- rider's root RIDER_ROOT_ABOVE_HIPS above it (see Horse.seatWeldC0).
function Horse.seatOffset(): CFrame
	return CFrame.new(Horse.SEAT - Vector3.new(0, Horse.ROOT_Y, 0))
end

-- `rear` (0..1, Horse.rearAmount) tips the rider back with a rearing horse.
function Horse.seatWeldC0(rear: number?): CFrame
	local rest = CFrame.new(0, Horse.RIDER_ROOT_ABOVE_HIPS, 0)
	if rear == nil or rear <= 0 then
		return rest
	end
	local seat = CFrame.new(Horse.SEAT)
	return seat:Inverse() * Horse.rearCFrame(rear) * seat * rest
end

--[[
	Acts (user, 2026-12-01: "give it different animations like neigh, front
	legs up, eating"): how long each lasts, in seconds. The server starts one
	(Server Mounts/Horses: a loose horse now and then, a ridden horse when its
	rider asks for a rear) and devices play it (Client HorseRenderer.Look).
	Eating is the "graze" mood, not an act.
]]
Horse.ACTS = {
	neigh = 2.0, -- head thrown up, mouth open, calling
	rear = 2.6, -- up on its hind legs, fore legs pawing the air, neighing
	paw = 1.8, -- scrapes the ground with a fore hoof
	shake = 1.3, -- shakes its head and neck
	snort = 0.9, -- a quick nod and a blow
} :: { [string]: number }
Horse.REAR_PITCH = math.rad(46) -- how far a rear tips the body up
Horse.REAR_PIVOT = Vector3.new(0, 3.5 * S, 2.0 * S) -- about a point between the hips (horse frame)

-- The act a horse is in the middle of, and how far in (seconds).
function Horse.act(model: Instance): (string?, number)
	local name = model:GetAttribute("Act")
	local at = model:GetAttribute("ActAt")
	if type(name) ~= "string" or type(at) ~= "number" then
		return nil, 0
	end
	local length = Horse.ACTS[name]
	local t = Workspace:GetServerTimeNow() - at
	if length == nil or t < 0 or t >= length then
		return nil, 0
	end
	return name, t
end

-- How far up a rearing horse is (0 standing .. 1 fully up), `t` seconds in:
-- up fast, held, down easy. The server tips the rider by it and devices
-- draw it, so they agree.
function Horse.rearAmount(t: number): number
	local up, hold, down = 0.55, 1.55, 2.45
	if t <= 0 or t >= down then
		return 0
	elseif t < up then
		local p = 1 - t / up
		return 1 - p * p
	elseif t < hold then
		return 1
	end
	local p = (t - hold) / (down - hold)
	return 1 - p * p * (3 - 2 * p)
end

-- The turn (horse frame) that takes the standing horse to that much of a rear.
function Horse.rearCFrame(amount: number): CFrame
	local pivot = Horse.REAR_PIVOT
	return CFrame.new(pivot) * CFrame.Angles(Horse.REAR_PITCH * amount, 0, 0) * CFrame.new(-pivot)
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

--[[
	One step of steering. `move` is where the rider (or the NPC's brain)
	wants to go, flat, length 0..1 (a full stick is 1); `gallop` asks for the
	top gait. Returns the hull's new ground velocity, its new CFrame (turned,
	same position) and the forward speed.

	A horse only goes forward: it turns toward `move` at a rate that falls
	with speed, and checks to a walk to come round when asked to go the other
	way at speed.
]]
function Horse.steer(cf: CFrame, velocity: Vector3, move: Vector3, gallop: boolean, dt: number): (Vector3, CFrame, number)
	local ahead = flat(cf.LookVector)
	ahead = if ahead.Magnitude > 1e-4 then ahead.Unit else Vector3.new(0, 0, -1)
	local speed = math.max(0, flat(velocity):Dot(ahead))
	local wish = flat(move)
	local amount = math.min(wish.Magnitude, 1)

	local target = 0
	if amount > 0.05 then
		target = if gallop then Horse.SPEED.gallop elseif amount < Horse.WALK_BELOW then Horse.SPEED.walk else Horse.SPEED.trot
		local want = wish.Unit
		local across = ahead:Cross(want).Y
		local along = ahead:Dot(want)
		local angle = math.atan2(-across, along) -- + turns right (clockwise seen from above)
		local fast = math.clamp(speed / Horse.SPEED.gallop, 0, 1)
		local rate = math.rad(Horse.TURN_SLOW + (Horse.TURN_FAST - Horse.TURN_SLOW) * fast)
		if along < -0.2 and speed > Horse.SPEED.walk then
			target = Horse.SPEED.walk -- check to come round
		end
		local turn = math.clamp(angle, -rate * dt, rate * dt)
		ahead = CFrame.Angles(0, -turn, 0):VectorToWorldSpace(ahead)
	end

	local rate = if target > speed then Horse.ACCEL else Horse.BRAKE
	if speed < target then
		speed = math.min(target, speed + rate * dt)
	else
		speed = math.max(target, speed - rate * dt)
	end
	local position = cf.Position
	return ahead * speed, CFrame.lookAt(position, position + ahead), speed
end

-- Stamina after `dt` at `speed` (galloping drains it), and whether the
-- horse is still winded.
function Horse.breathe(stamina: number, winded: boolean, galloping: boolean, dt: number): (number, boolean)
	local s = Horse.STAMINA
	if galloping then
		stamina = math.max(0, stamina - s.drain * dt)
	else
		stamina = math.min(s.max, stamina + s.regain * dt)
	end
	if stamina <= 0 then
		winded = true
	elseif winded and stamina >= s.recover then
		winded = false
	end
	return stamina, winded
end

return Horse
