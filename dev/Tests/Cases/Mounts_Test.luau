-- Tests for ReplicatedStorage.Shared.Mounts: the steering every horse uses
-- (Horse.steer), stamina (Horse.breathe), the gait picked for a speed, and
-- the caravan's hitch geometry (Caravan.follow, Caravan.lock).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Horse = require(ReplicatedStorage.Shared.Mounts.Horse)
	local Caravan = require(ReplicatedStorage.Shared.Mounts.Caravan)
	local expect = t.expect

	local AHEAD = CFrame.lookAt(Vector3.zero, Vector3.new(0, 0, -1))

	local function run(cf, velocity, move, gallop, seconds)
		local speed = 0
		for _ = 1, math.floor(seconds * 60) do
			velocity, cf, speed = Horse.steer(cf, velocity, move, gallop, 1 / 60)
		end
		return velocity, cf, speed
	end

	t.test("a full stick trots, a half stick walks, sprint gallops", function()
		local _, _, trot = run(AHEAD, Vector3.zero, Vector3.new(0, 0, -1), false, 3)
		expect.near(trot, Horse.SPEED.trot, 0.01)
		local _, _, walk = run(AHEAD, Vector3.zero, Vector3.new(0, 0, -0.4), false, 3)
		expect.near(walk, Horse.SPEED.walk, 0.01)
		local _, _, gallop = run(AHEAD, Vector3.zero, Vector3.new(0, 0, -1), true, 4)
		expect.near(gallop, Horse.SPEED.gallop, 0.01)
	end)

	t.test("letting go brakes to a stop", function()
		local _, _, speed = run(AHEAD, Vector3.new(0, 0, -15), Vector3.zero, false, 2)
		expect.equal(speed, 0)
	end)

	t.test("it turns toward the stick, right is right", function()
		local _, cf = run(AHEAD, Vector3.zero, Vector3.new(1, 0, 0), false, 0.25)
		expect.truthy(cf.LookVector.X > 0.1)
		local _, cf2 = run(AHEAD, Vector3.zero, Vector3.new(1, 0, 0), false, 3)
		expect.near(cf2.LookVector.X, 1, 0.01)
	end)

	t.test("it turns slower at a gallop than standing", function()
		local _, standing = run(AHEAD, Vector3.zero, Vector3.new(1, 0, 0), false, 1 / 60)
		local fast = Vector3.new(0, 0, -Horse.SPEED.gallop)
		local _, galloping = Horse.steer(AHEAD, fast, Vector3.new(1, 0, 0), true, 1 / 60)
		expect.truthy(standing.LookVector.X > galloping.LookVector.X)
	end)

	t.test("asked to go back at speed, it checks to a walk", function()
		local velocity, cf = Vector3.new(0, 0, -Horse.SPEED.gallop), AHEAD
		local _, _, speed = run(cf, velocity, Vector3.new(0, 0, 1), true, 0.4)
		expect.truthy(speed < Horse.SPEED.gallop - 5)
	end)

	t.test("it stays upright and in place: steer only turns", function()
		local tilted = CFrame.new(1, 2, 3) * CFrame.Angles(0.3, 0.5, 0.2)
		local _, cf = Horse.steer(tilted, Vector3.zero, Vector3.zero, false, 1 / 60)
		expect.near((cf.Position - tilted.Position).Magnitude, 0, 1e-6)
		expect.near(cf.UpVector.Y, 1, 1e-6)
	end)

	t.test("galloping runs out of wind and only gets it back at `recover`", function()
		local stamina, winded = Horse.STAMINA.max, false
		for _ = 1, 60 * 12 do
			stamina, winded = Horse.breathe(stamina, winded, true, 1 / 60)
		end
		expect.equal(stamina, 0)
		expect.truthy(winded)
		stamina, winded = Horse.breathe(stamina, winded, false, 1)
		expect.truthy(winded)
		for _ = 1, 3 do
			stamina, winded = Horse.breathe(stamina, winded, false, 1)
		end
		expect.falsy(winded)
	end)

	t.test("gait by speed, with a little overlap", function()
		expect.equal(Horse.gaitFor(5, nil), "walk")
		expect.equal(Horse.gaitFor(15, nil), "trot")
		expect.equal(Horse.gaitFor(28, nil), "gallop")
		expect.equal(Horse.gaitFor(10, "walk"), "walk")
		expect.equal(Horse.gaitFor(10, "trot"), "trot")
	end)

	t.test("the hitch keeps the tongue and the wheelbase their length", function()
		local team = Vector3.new(0, 0, -10)
		local kingpin = Vector3.new(0, 0, 0)
		local rear = Vector3.new(0, 0, Caravan.WHEELBASE)
		for step = 1, 200 do
			team += Vector3.new(math.sin(step / 30), 0, -1) * 0.2
			kingpin, rear = Caravan.follow(team, kingpin, rear)
			expect.near((Vector3.new(team.X, 0, team.Z) - Vector3.new(kingpin.X, 0, kingpin.Z)).Magnitude, Caravan.TONGUE, 1e-4)
			expect.near((Vector3.new(kingpin.X, 0, kingpin.Z) - Vector3.new(rear.X, 0, rear.Z)).Magnitude, Caravan.WHEELBASE, 1e-4)
		end
	end)

	t.test("on a bend the wagon tracks inside its team", function()
		local team, kingpin, rear = Vector3.new(0, 0, -Caravan.TONGUE), Vector3.zero, Vector3.new(0, 0, Caravan.WHEELBASE)
		local heading = Vector3.new(0, 0, -1)
		for _ = 1, 120 do -- a steady right-hand bend
			heading = CFrame.Angles(0, -math.rad(0.5), 0):VectorToWorldSpace(heading)
			team += heading * 0.1
			kingpin, rear = Caravan.follow(team, kingpin, rear)
		end
		local lock = Caravan.lock(team - kingpin, kingpin - rear)
		expect.truthy(lock > 0) -- the front gear points further right than the bed
	end)

	t.test("the route is a closed loop the team can follow", function()
		local route = Caravan.route()
		expect.truthy(#route >= 20)
		for i, p in route do
			local q = route[i % #route + 1]
			expect.truthy((q - p).Magnitude < 65)
		end
	end)
end
