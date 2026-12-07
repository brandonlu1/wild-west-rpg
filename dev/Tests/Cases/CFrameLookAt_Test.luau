-- CFrame.lookAt, CFrame.lookAlong and CFrame.new(eye, target) face their
-- target with up kept up, as in Roblox. Lune 0.10.5 flips them off the
-- axes, so the test tool supplies its own (tools/tests/RobloxCFrame); this
-- keeps it honest.
return function(t)
	local expect = t.expect
	local TOLERANCE = 1e-5
	local EYE = Vector3.new(1, 2, 3)
	local DIRECTIONS = {
		Vector3.new(0, 0, -1),
		Vector3.new(1, 0, 0),
		Vector3.new(-3, 0, 4),
		Vector3.new(2, 5, -1),
		Vector3.new(0, 1, 0), -- straight up: any right angle will do
	}
	local BUILDERS = {
		lookAt = CFrame.lookAt,
		lookAlong = function(eye, target)
			return CFrame.lookAlong(eye, target - eye)
		end,
		new = CFrame.new,
	}

	t.test("each look builder faces its target from its eye, square", function()
		for _, build in BUILDERS do
			for _, direction in DIRECTIONS do
				local frame = build(EYE, EYE + direction)
				expect.near((frame.LookVector - direction.Unit).Magnitude, 0, TOLERANCE)
				expect.near((frame.Position - EYE).Magnitude, 0, TOLERANCE)
				expect.near(frame.RightVector:Dot(frame.LookVector), 0, TOLERANCE)
			end
		end
	end)

	t.test("level frames keep up up, right to the look's right", function()
		local east = CFrame.lookAt(Vector3.zero, Vector3.new(1, 0, 0))
		expect.near(east.UpVector.Y, 1, TOLERANCE)
		expect.near(east.RightVector.Z, 1, TOLERANCE) -- facing +x, right is +z
	end)

	t.test("CFrame.new from numbers is untouched", function()
		expect.equal(CFrame.new(1, 2, 3).Position, Vector3.new(1, 2, 3))
	end)
end
