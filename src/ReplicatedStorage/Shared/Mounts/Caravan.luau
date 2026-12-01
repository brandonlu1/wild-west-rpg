--!strict
--[[
	Caravan: what the server and every device agree on about the covered
	wagon and its two-horse team (2026-12-01). The shapes are
	Shared.Tables.CaravanMesh (tools/caravan/wagon.py).

	A caravan is a server Model tagged Caravan.TAG:
	  HumanoidRootPart  the bed's collision box (anchored); the wagon frame
	                    (CaravanMesh's `wagon`) is Caravan.wagonFrame of it
	  Bonnet            the canvas's collision box, welded to it
	  Bench             a Seat for the teamster, welded to it
	  Gear              an invisible anchored part on the ground under the
	                    kingpin, facing along the tongue (the `gear` frame)
	  Team.Left/Right   ObjectValues: the two hitched horses (Horses)
	  Driver            ObjectValue: whoever holds the reins (a Model)
	The server moves all of it (Caravans); the device draws the wagon round
	it (CaravanRenderer) and the traces and reins between wagon and team.

	How it moves (Caravan.follow): the team walks the route; the kingpin is
	dragged behind the team at the tongue's length, and the rear axle behind
	the kingpin at the wheelbase, the way a real wagon tracks inside its
	team on a turn.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CaravanMesh = require(ReplicatedStorage.Shared.Tables.CaravanMesh)
local Horse = require(ReplicatedStorage.Shared.Mounts.Horse)

local Caravan = {}

Caravan.TAG = "Caravan"

-- The wagon was built round the first horse (size 1). A bigger team stands
-- further ahead of the kingpin (its quarters are longer) and wider apart.
Caravan.TONGUE = -CaravanMesh.teamZ + (Horse.SIZE - 1) * 3.1 -- kingpin to the team's middle (studs)
Caravan.TEAM_X = CaravanMesh.teamX * (1 + (Horse.SIZE - 1) * 0.75) -- each horse, off the tongue's line
Caravan.WHEELBASE = CaravanMesh.rearAxle.Z - CaravanMesh.kingpin.Z
Caravan.MAX_LOCK = math.rad(50) -- the front gear's furthest turn from the bed

-- The bed's collision box and where its centre sits in the wagon frame.
Caravan.HULL = Vector3.new(CaravanMesh.bedHalfWidth * 2 + 0.3, CaravanMesh.bedTop - 1.8, CaravanMesh.bedHalfLength * 2)
Caravan.HULL_AT = Vector3.new(0, (CaravanMesh.bedTop + 1.8) / 2, 0)
Caravan.BONNET = Vector3.new(CaravanMesh.bedHalfWidth * 2 + 0.3, CaravanMesh.bonnetTop - CaravanMesh.bedTop, CaravanMesh.bedHalfLength * 2 - 0.6)
Caravan.BONNET_AT = Vector3.new(0, (CaravanMesh.bonnetTop + CaravanMesh.bedTop) / 2, 0)

Caravan.SPEED = 6.5 -- a loaded freight wagon walks
Caravan.ACCEL = 2.5
Caravan.TURN = math.rad(38) -- how fast the team can come round, a second

-- The wagon frame (ground under the bed's middle) from the hull's CFrame, and back.
function Caravan.wagonFrame(hull: CFrame): CFrame
	return hull * CFrame.new(-Caravan.HULL_AT)
end

function Caravan.hullFrame(wagon: CFrame): CFrame
	return wagon * CFrame.new(Caravan.HULL_AT)
end

--[[
	Drag the hitch behind the team. `team` = the ground point between the
	two horses, `kingpin` and `rear` = last frame's ground points. Returns the
	new kingpin and rear axle points (each at its fixed distance behind the
	one ahead of it, keeping the side it was on).
]]
function Caravan.follow(team: Vector3, kingpin: Vector3, rear: Vector3): (Vector3, Vector3)
	local function drag(lead: Vector3, trail: Vector3, length: number): Vector3
		local offset = Vector3.new(trail.X - lead.X, 0, trail.Z - lead.Z)
		if offset.Magnitude < 1e-4 then
			offset = Vector3.new(0, 0, 1)
		end
		local p = lead + offset.Unit * length
		return Vector3.new(p.X, trail.Y, p.Z)
	end
	local k = drag(team, kingpin, Caravan.TONGUE)
	return k, drag(k, rear, Caravan.WHEELBASE)
end

-- The front gear's turn relative to the bed (radians, + = to the right).
function Caravan.lock(gearLook: Vector3, wagonLook: Vector3): number
	local a = Vector3.new(wagonLook.X, 0, wagonLook.Z).Unit
	local b = Vector3.new(gearLook.X, 0, gearLook.Z).Unit
	return math.atan2(-a:Cross(b).Y, a:Dot(b))
end

-- The loop the test caravan drives, in the spawn's frame (+z behind the
-- spawn, between the coyote and wolf dens): a long oval.
function Caravan.route(): { Vector3 }
	local points = {}
	local centreZ, half, radius = 58, 30, 15
	local n = 14
	for k = 0, n do -- the far bend
		local a = math.pi * k / n
		table.insert(points, Vector3.new(radius * math.cos(a), 0, centreZ + half + radius * math.sin(a)))
	end
	for k = 0, n do -- the near bend
		local a = math.pi + math.pi * k / n
		table.insert(points, Vector3.new(radius * math.cos(a), 0, centreZ - half + radius * math.sin(a)))
	end
	return points
end

Caravan.STOPS = { 8, 23 } -- route points where it halts a while (the top of each bend)
Caravan.STOP_SECONDS = 6

return Caravan
