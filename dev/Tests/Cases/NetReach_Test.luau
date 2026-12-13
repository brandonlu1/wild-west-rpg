-- Tests for ReplicatedStorage.Shared.Net.Reach: which players a hit, an
-- impact or a bullet's flight is sent to (Net.toNear), and the flight's end
-- (Shared.Combat.Ballistics.flightEnd). Players stand in as names; Reach
-- only compares them.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Ballistics = require(ReplicatedStorage.Shared.Combat.Ballistics)
	local Guns = require(ReplicatedStorage.Shared.Tables.Guns)
	local Reach = require(ReplicatedStorage.Shared.Net.Reach)
	local Remotes = require(ReplicatedStorage.Shared.Net.Remotes)
	local expect = t.expect

	local RADIUS = 1024
	local ORIGIN = Vector3.new(0, 0, 0)
	local RIFLE_FLIGHT = Vector3.new(360, 0, 0) -- a rifle bullet's whole flight along x

	local function at(x: number, z: number?): Vector3
		return Vector3.new(x, 0, z or 0)
	end

	t.test("a point reaches players within the radius and no farther", function()
		local near = { at = ORIGIN }
		expect.truthy(Reach.includes(near, "close", at(10), RADIUS))
		expect.truthy(Reach.includes(near, "edge", at(RADIUS), RADIUS))
		expect.falsy(Reach.includes(near, "far", at(RADIUS + 1), RADIUS))
	end)

	t.test("a path reaches players by its start, its end and its middle", function()
		local shot = { at = ORIGIN, to = at(3000) }
		expect.truthy(Reach.includes(shot, "byStart", at(-RADIUS + 1), RADIUS))
		expect.truthy(Reach.includes(shot, "byEnd", at(3000 + RADIUS - 1), RADIUS))
		expect.truthy(Reach.includes(shot, "beside the middle", at(1500, RADIUS - 1), RADIUS))
		expect.falsy(Reach.includes(shot, "far beside the middle", at(1500, RADIUS + 1), RADIUS))
		expect.falsy(Reach.includes(shot, "past the end", at(3000 + RADIUS + 1), RADIUS))
		expect.falsy(Reach.includes(shot, "behind the start", at(-RADIUS - 1), RADIUS))
	end)

	t.test("distance is to the nearest point of the path", function()
		expect.near(Reach.distance(at(50, 30), ORIGIN, RIFLE_FLIGHT), 30, 1e-6)
		expect.near(Reach.distance(at(400), ORIGIN, RIFLE_FLIGHT), 40, 1e-6)
		expect.near(Reach.distance(at(-3, 4), ORIGIN, RIFLE_FLIGHT), 5, 1e-6)
		expect.near(Reach.distance(at(3, 4), ORIGIN, nil), 5, 1e-6)
		expect.near(Reach.distance(at(3, 4), ORIGIN, ORIGIN), 5, 1e-6) -- a path of no length is a point
	end)

	t.test("two players in different places each get only their own fight's shots", function()
		local town, ranch = at(0), at(4000)
		local shotInTown = { at = town, to = town + RIFLE_FLIGHT }
		local shotAtRanch = { at = ranch, to = ranch - RIFLE_FLIGHT }
		expect.truthy(Reach.includes(shotInTown, "townsman", town + at(20), RADIUS))
		expect.falsy(Reach.includes(shotInTown, "rancher", ranch, RADIUS))
		expect.truthy(Reach.includes(shotAtRanch, "rancher", ranch, RADIUS))
		expect.falsy(Reach.includes(shotAtRanch, "townsman", town + at(20), RADIUS))
	end)

	t.test("the shooter always gets their own hit, however far (a sniper)", function()
		local hit = { at = at(5000), also = "sniper" }
		expect.truthy(Reach.includes(hit, "sniper", ORIGIN, RADIUS))
		expect.falsy(Reach.includes(hit, "bystander by the sniper", at(5), RADIUS))
		expect.truthy(Reach.includes(hit, "bystander by the target", at(5005), RADIUS))
	end)

	t.test("no player shooter (an NPC's) changes nothing", function()
		local hit = { at = ORIGIN, also = nil }
		expect.truthy(Reach.includes(hit, "close", at(10), RADIUS))
		expect.falsy(Reach.includes(hit, "far", at(RADIUS * 2), RADIUS))
	end)

	t.test("the excepted player is never sent it, even standing on it", function()
		local shot = { at = ORIGIN, to = RIFLE_FLIGHT, except = "shooter", also = "shooter" }
		expect.falsy(Reach.includes(shot, "shooter", ORIGIN, RADIUS))
		expect.truthy(Reach.includes(shot, "partner", at(2), RADIUS))
	end)

	t.test("a bullet's path runs to where its life runs out (Ballistics.flightEnd)", function()
		local gun = Guns.Peacekeeper
		local velocity = Vector3.new(gun.bulletSpeed, 0, 0)
		local life = Ballistics.life(gun)
		local stop = Ballistics.flightEnd(ORIGIN, velocity, gun)
		expect.near(stop.X, gun.range * 3, 1e-6)
		expect.near(stop.Y, -0.5 * gun.bulletDrop * life * life, 1e-6)
		local shot = { at = ORIGIN, to = stop }
		expect.truthy(Reach.includes(shot, "downrange", stop + at(RADIUS - 20), RADIUS))
	end)

	t.test("Results is only ever sent near (Net.toAll refuses it)", function()
		expect.equal(Remotes.Results.onlyNear, true)
	end)

	t.test("a player with no spot yet (joining mid-fight) gets everything", function()
		expect.truthy(Reach.includes({ at = ORIGIN }, "joining", nil, RADIUS))
		expect.truthy(Reach.includes({ at = ORIGIN, to = RIFLE_FLIGHT }, "joining", nil, RADIUS))
		expect.falsy(Reach.includes({ at = ORIGIN, except = "joining" }, "joining", nil, RADIUS))
	end)
end
