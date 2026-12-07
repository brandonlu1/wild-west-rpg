-- CFrame.lookAt, CFrame.lookAlong and CFrame.new(eye, target) against the
-- frames Roblox itself returns (measured in Studio, 2026-12-06), edge cases
-- included. Lune 0.10.5 flips them off the axes, so the test tool supplies
-- its own (tools/tests/RobloxCFrame); in Studio this checks Roblox itself.
return function(t)
	local expect = t.expect
	local TOLERANCE = 1e-3 -- Studio's numbers were read to 4 decimals
	local EYE = Vector3.new(1, 2, 3)
	local UP, DOWN = Vector3.new(0, 1, 0), Vector3.new(0, -1, 0)

	local function isNaN(v: Vector3): boolean
		return v.X ~= v.X or v.Y ~= v.Y or v.Z ~= v.Z
	end

	-- The frame sits at EYE facing `direction`, with these Right and Up ({x, y, z}).
	local function expectFrame(frame: CFrame, direction: Vector3, right: { number }, up: { number })
		expect.near((frame.Position - EYE).Magnitude, 0, TOLERANCE)
		expect.near((frame.LookVector - direction.Unit).Magnitude, 0, TOLERANCE)
		expect.near((frame.RightVector - Vector3.new(table.unpack(right))).Magnitude, 0, TOLERANCE)
		expect.near((frame.UpVector - Vector3.new(table.unpack(up))).Magnitude, 0, TOLERANCE)
	end

	local function lookAt(direction: Vector3, up: Vector3?): CFrame
		return CFrame.lookAt(EYE, EYE + direction, up)
	end

	t.test("lookAt: level and slanted looks", function()
		expectFrame(lookAt(Vector3.new(0, 0, -1)), Vector3.new(0, 0, -1), { 1, 0, 0 }, { 0, 1, 0 })
		expectFrame(lookAt(Vector3.new(1, 0, 0)), Vector3.new(1, 0, 0), { 0, 0, 1 }, { 0, 1, 0 })
		local slant = Vector3.new(2, 5, -1)
		expectFrame(lookAt(slant), slant, { 0.4472, 0, 0.8944 }, { -0.8165, 0.4082, 0.4082 })
		expectFrame(lookAt(slant, Vector3.new(0, 2, 0)), slant, { 0.4472, 0, 0.8944 }, { -0.8165, 0.4082, 0.4082 })
	end)

	t.test("lookAt: straight up or down takes x as up; a hair off is a normal frame", function()
		expectFrame(lookAt(UP), UP, { 0, 0, -1 }, { 1, 0, 0 })
		expectFrame(lookAt(DOWN), DOWN, { 0, 0, 1 }, { 1, 0, 0 })
		local nearlyUp = Vector3.new(0.001, 1, 0)
		expectFrame(lookAt(nearlyUp), nearlyUp, { 0, 0, 1 }, { -1, 0.001, 0 })
		expectFrame(lookAt(Vector3.new(0, 1, 1e-6)), Vector3.new(0, 1, 1e-6), { -1, 0, 0 }, { 0, 0, -1 })
		expectFrame(lookAt(Vector3.new(0, 1, 1e-7)), Vector3.new(0, 1, 1e-7), { 0, 0, -1 }, { 1, 0, 0 })
	end)

	t.test("lookAt: a custom up, and one the look runs along", function()
		local north = Vector3.new(0, 0, -1)
		expectFrame(lookAt(north, Vector3.new(1, 0, 0)), north, { 0, -1, 0 }, { 1, 0, 0 })
		expectFrame(lookAt(north, Vector3.new(0.5, 1, 0.3)), north, { 0.8944, -0.4472, 0 }, { 0.4472, 0.8944, 0 })
		expectFrame(lookAt(Vector3.new(0, 0, 1), Vector3.new(0, 0, 1)), Vector3.new(0, 0, 1), { 0, 1, 0 }, { 1, 0, 0 })
		expectFrame(lookAt(north, Vector3.new(0, 0, 1)), north, { 0, -1, 0 }, { 1, 0, 0 })
		expectFrame(lookAt(Vector3.new(1, 0, 0), Vector3.new(1, 0, 0)), Vector3.new(1, 0, 0), { 0, 0, 1 }, { 0, 1, 0 })
	end)

	t.test("lookAt: no up or no look gives NaN where Roblox does", function()
		local noUp = lookAt(Vector3.new(0, 0, -1), Vector3.zero)
		expect.near((noUp.LookVector - Vector3.new(0, 0, -1)).Magnitude, 0, TOLERANCE)
		expect.truthy(isNaN(noUp.RightVector))
		local nowhere = CFrame.lookAt(EYE, EYE)
		expect.truthy(isNaN(nowhere.LookVector))
		expect.near((nowhere.Position - EYE).Magnitude, 0, TOLERANCE)
	end)

	t.test("lookAlong is lookAt along a direction", function()
		for _, direction in { Vector3.new(0, 0, -1), Vector3.new(-3, 0, 4), Vector3.new(2, 5, -1), UP, Vector3.new(0.001, 1, 0) } do
			local along = CFrame.lookAlong(EYE, direction)
			local at = lookAt(direction)
			expect.near((along.RightVector - at.RightVector).Magnitude, 0, TOLERANCE)
			expect.near((along.LookVector - at.LookVector).Magnitude, 0, TOLERANCE)
		end
	end)

	t.test("the two-point CFrame.new takes x as up once the look is steeper than 0.99", function()
		local slant = Vector3.new(2, 5, -1)
		expectFrame(CFrame.new(EYE, EYE + slant), slant, { 0.4472, 0, 0.8944 }, { -0.8165, 0.4082, 0.4082 })
		expectFrame(CFrame.new(EYE, EYE + UP), UP, { 0, 0, -1 }, { 1, 0, 0 })
		local nearlyUp = Vector3.new(0.001, 1, 0)
		expectFrame(CFrame.new(EYE, EYE + nearlyUp), nearlyUp, { 0, 0, -1 }, { 1, -0.001, 0 }) -- lookAt differs here
		local function steep(dot: number): Vector3
			return Vector3.new(math.sqrt(1 - dot * dot), dot, 0)
		end
		expect.near(CFrame.new(EYE, EYE + steep(0.9899)).RightVector.Z, 1, TOLERANCE)
		expect.near(CFrame.new(EYE, EYE + steep(0.9901)).RightVector.Z, -1, TOLERANCE)
		local steepDown = Vector3.new(0.05, -1, 0.02)
		expectFrame(CFrame.new(EYE, EYE + steepDown), steepDown, { 0, 0.02, 0.9998 }, { 0.9988, 0.0499, -0.001 })
	end)

	t.test("CFrame.new from numbers is untouched", function()
		expect.equal(CFrame.new(1, 2, 3).Position, Vector3.new(1, 2, 3))
	end)
end
