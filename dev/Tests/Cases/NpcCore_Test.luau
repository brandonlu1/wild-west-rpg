-- Tests for the shared creature core in Shared.Util: NpcGround's circle helpers
-- (same random draws, in the same order, as the copies they replaced), NpcTargets'
-- choice of players, and NpcHull's body. The NpcTargets cases stand in fake
-- players, so they are registered under Lune only; the NpcHull case needs
-- Studio's Humanoid, so it is registered in Studio only (a skipped case never
-- prints a PASS).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Players = game:GetService("Players")
	local NpcGround = require(ReplicatedStorage.Shared.Util.NpcGround)
	local NpcHull = require(ReplicatedStorage.Shared.Util.NpcHull)
	local NpcTargets = require(ReplicatedStorage.Shared.Util.NpcTargets)
	local expect = t.expect

	local underLune = typeof(Players) == "table"

	-- A Random stand-in that hands out scripted numbers and records each call.
	local function scriptedRng(values: { number })
		local calls = {}
		local rng = {}
		function rng.NextNumber(_, low: number?, high: number?)
			table.insert(calls, { low = low, high = high })
			return values[#calls]
		end
		return rng :: any, calls
	end

	local function character(position: Vector3, health: number?)
		local model = Instance.new("Model")
		local root = Instance.new("Part")
		root.Name = "HumanoidRootPart"
		root.Position = position
		root.Parent = model
		local humanoid = Instance.new("Humanoid")
		humanoid.Health = health or 100
		humanoid.Parent = model
		return { Name = "fake", Character = model } :: any
	end

	local function withPlayers(list: { any }, body: () -> ())
		local stub = Players :: any
		local had = stub.GetPlayers
		stub.GetPlayers = function()
			return list
		end
		local ok, problem = pcall(body)
		stub.GetPlayers = had
		if not ok then
			error(problem, 0)
		end
	end

	t.test("clampToCircle leaves a point inside alone and pulls one outside to the edge", function()
		local centre = Vector3.new(10, 5, 10)
		local inside, movedInside = NpcGround.clampToCircle(Vector3.new(12, 7, 10), centre, 4)
		expect.equal(inside, Vector3.new(12, 7, 10))
		expect.equal(movedInside, false)
		local edge, moved = NpcGround.clampToCircle(Vector3.new(30, 9, 10), centre, 4)
		expect.near(edge.X, 14, 1e-6)
		expect.near(edge.Z, 10, 1e-6)
		expect.equal(edge.Y, 9) -- the point's own height is kept
		expect.equal(moved, true)
	end)

	t.test("randomInCircle draws the angle, then the reach, like the copies it replaced", function()
		local rng, calls = scriptedRng({ math.pi / 2, 0.25 })
		local spot = NpcGround.randomInCircle(Vector3.new(100, 3, -50), 8, rng)
		expect.equal(#calls, 2)
		expect.equal(calls[1].low, 0)
		expect.near(calls[1].high, 2 * math.pi, 1e-12)
		expect.equal(calls[2].low, nil)
		-- reach = 8 * sqrt(0.25) = 4, straight along +Z at a quarter turn
		expect.near(spot.X, 100, 1e-9)
		expect.equal(spot.Y, 3)
		expect.near(spot.Z, -46, 1e-9)
	end)

	t.test("livingRoot finds a living character and ignores a downed one", function()
		local alive = character(Vector3.new(0, 0, 0))
		local root, humanoid = NpcTargets.livingRoot(alive)
		expect.truthy(root)
		expect.truthy(humanoid)
		local down = character(Vector3.new(0, 0, 0), 0)
		expect.deepEqual({ NpcTargets.livingRoot(down) }, { nil, nil })
		expect.deepEqual({ NpcTargets.livingRoot({ Character = nil } :: any) }, { nil, nil })
	end)

	if underLune then
		t.test("near keeps players inside the radius and the height band", function()
			local beside = character(Vector3.new(3, 1, 0))
			local onRoof = character(Vector3.new(3, 8, 0))
			local far = character(Vector3.new(30, 0, 0))
			withPlayers({ beside, onRoof, far }, function()
				expect.deepEqual(NpcTargets.near(Vector3.zero, 5), { beside })
				expect.deepEqual(NpcTargets.near(Vector3.zero, 5, { low = -4, high = 9 }), { beside, onRoof })
				expect.deepEqual(NpcTargets.near(Vector3.zero, 5, NpcTargets.ANY_HEIGHT), { beside, onRoof })
			end)
		end)

		t.test("nearest picks the closest inside leash and aggro, and sticks on a near tie", function()
			local a = character(Vector3.new(10, 0, 0))
			local b = character(Vector3.new(11, 0, 0))
			local c = character(Vector3.new(13, 0, 0))
			local outside = character(Vector3.new(2, 0, 40))
			withPlayers({ a, b, c, outside }, function()
				local function chase(from: Vector3, current: any, aggro: number?, stickiness: number?)
					return NpcTargets.nearest({
						from = from,
						current = current,
						leashCentre = Vector3.zero,
						leashRadius = 30,
						aggro = aggro,
						stickiness = stickiness,
					})
				end
				expect.equal(chase(Vector3.zero, nil, 50), a)
				-- b is 10% further, but the current target counts as 0.8 of its distance
				expect.equal(chase(Vector3.zero, b, 50), b)
				-- c is 30% further: a boss (0.7) keeps it, a creature (0.8) lets it go
				expect.equal(chase(Vector3.zero, c, 50, NpcTargets.BOSS_STICKINESS), c)
				expect.equal(chase(Vector3.zero, c, 50), a)
				-- outside the leash circle even though it is the closest to the creature
				expect.equal(chase(Vector3.new(2, 0, 38), nil, 50), a)
				-- nobody inside aggro
				expect.equal(chase(Vector3.zero, nil, 5), nil)
			end)
			local far = character(Vector3.new(25, 0, 0))
			withPlayers({ far }, function()
				-- no aggro given means no limit
				expect.equal(NpcTargets.nearest({ from = Vector3.zero, leashCentre = Vector3.zero, leashRadius = 30 }), far)
				expect.equal(NpcTargets.nearest({ from = Vector3.zero, leashCentre = Vector3.zero, leashRadius = 30, aggro = 20 }), nil)
			end)
		end)
	end

	if not underLune then
		t.test("NpcHull builds the invisible body the services expect", function()
			local hull = NpcHull.build({
				name = "Coyote 1",
				size = Vector3.new(2, 2, 4),
				barHeight = 3,
				hipHeight = 1.5,
				walkSpeed = 10,
			})
			expect.equal(hull.model.Name, "Coyote 1")
			expect.equal(hull.model.PrimaryPart, hull.root)
			expect.equal(hull.root.Name, "HumanoidRootPart")
			expect.equal(hull.root.Size, Vector3.new(2, 2, 4))
			expect.equal(hull.root.CanCollide, true)
			expect.equal(hull.root.Anchored, false)
			expect.equal(hull.head.Name, "Head")
			expect.near((hull.head.Position - hull.root.Position).Y, 3, 1e-4)
			expect.equal(hull.humanoid.HipHeight, 1.5)
			expect.equal(hull.humanoid.WalkSpeed, 10)
			expect.equal(hull.humanoid:GetStateEnabled(Enum.HumanoidStateType.Dead), false)
			expect.equal(hull.humanoid.Parent, hull.model)
			hull.model:Destroy()
		end)
	end
end
