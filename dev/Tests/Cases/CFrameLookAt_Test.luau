-- CFrame.lookAt and CFrame.new(eye, target) face their target with up kept
-- up, as in Roblox. Lune 0.10.5 flips them off the axes, so the test tool
-- (tools/tests/run_case.luau) supplies its own; this keeps it honest.
return function(t)
	local expect = t.expect
	local EYE = Vector3.new(1, 2, 3)
	local DIRECTIONS = {
		Vector3.new(0, 0, -1),
		Vector3.new(1, 0, 0),
		Vector3.new(-3, 0, 4),
		Vector3.new(2, 5, -1),
		Vector3.new(0, 1, 0), -- straight up: any right angle will do
	}

	t.test("lookAt faces its target from its eye", function()
		for _, direction in DIRECTIONS do
			local frame = CFrame.lookAt(EYE, EYE + direction)
			expect.near((frame.LookVector - direction.Unit).Magnitude, 0, 1e-5)
			expect.near((frame.Position - EYE).Magnitude, 0, 1e-6)
			expect.near(frame.RightVector:Dot(frame.LookVector), 0, 1e-5)
		end
	end)

	t.test("the two-point CFrame.new is lookAt", function()
		for _, direction in DIRECTIONS do
			local frame = CFrame.new(EYE, EYE + direction)
			expect.near((frame.LookVector - direction.Unit).Magnitude, 0, 1e-5)
		end
		expect.near(CFrame.new(1, 2, 3).X, 1, 0)
	end)

	t.test("level frames keep up up, right to the look's right", function()
		local east = CFrame.lookAt(Vector3.zero, Vector3.new(1, 0, 0))
		expect.near(east.UpVector.Y, 1, 1e-6)
		expect.near(east.RightVector.Z, 1, 1e-6) -- facing +x, right is +z
	end)
end
