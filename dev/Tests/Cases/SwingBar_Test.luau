-- Tests for ReplicatedStorage.Shared.Mining.SwingBar: the needle, where the
-- gold window sits, and the server's verdict on a press, lag allowance
-- included (T48: the server judges mining swings).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local SwingBar = require(ReplicatedStorage.Shared.Mining.SwingBar)
	local expect = t.expect

	local PERIOD = SwingBar.PERIOD
	local SHARE = 0.2

	-- When the needle, on its way right, reaches `share` of the bar (its inverse).
	local function timeAt(startedAt: number, share: number): number
		return startedAt + PERIOD / (2 * math.pi) * math.acos(1 - 2 * share)
	end

	-- The first swing of this bar whose window sits within the bar's left third:
	-- the needle is then well clear of it around the far right.
	local function leftSwing(bar: SwingBar.Bar): number
		for swing = 1, 500 do
			if SwingBar.window(bar.seed, swing, bar.share) + bar.share < 1 / 3 then
				return swing
			end
		end
		error("no window in the left third in 500 swings")
	end

	local bar: SwingBar.Bar = { startedAt = 1000, seed = 123456789, share = SHARE }
	local swing = leftSwing(bar)
	local left = SwingBar.window(bar.seed, swing, SHARE)
	local inWindow = timeAt(bar.startedAt, left + SHARE / 2) -- the needle mid-window
	local farRight = bar.startedAt + PERIOD / 2 -- the needle at the right end

	t.test("the needle starts at the left, reaches the right in half a period and comes back", function()
		expect.near(SwingBar.needle(5, 5), 0, 1e-9)
		expect.near(SwingBar.needle(5, 5 + PERIOD / 4), 0.5, 1e-9)
		expect.near(SwingBar.needle(5, 5 + PERIOD / 2), 1, 1e-9)
		expect.near(SwingBar.needle(5, 5 + PERIOD), 0, 1e-9)
	end)

	t.test("each swing's window lies inside the bar and is the same on both sides", function()
		for _, share in { 0.2, 0.29, 0.5 } do
			for n = 1, 200 do
				local at = SwingBar.window(987654321, n, share)
				expect.truthy(at >= 0 and at + share <= 1)
				expect.equal(SwingBar.window(987654321, n, share), at)
			end
		end
	end)

	t.test("the window moves between swings and between bars, spread over the bar", function()
		local seen, low, high = {}, 0, 0
		for n = 1, 400 do
			local at = SwingBar.window(42, n, 0)
			seen[math.floor(at * 10)] = true
			if at < 0.5 then
				low += 1
			else
				high += 1
			end
		end
		for tenth = 0, 9 do
			expect.truthy(seen[tenth]) -- every tenth of the bar gets a window
		end
		expect.truthy(low > 150 and high > 150)
		expect.truthy(SwingBar.window(42, 1, 0) ~= SwingBar.window(43, 1, 0))
		expect.truthy(SwingBar.window(42, 1, 0) ~= SwingBar.window(42, 2, 0))
	end)

	t.test("a press is good only while the needle is in that swing's window", function()
		expect.equal(SwingBar.isGood(bar, swing, inWindow), true)
		expect.equal(SwingBar.isGood(bar, swing, farRight), false)
		expect.equal(SwingBar.isGood(bar, swing, timeAt(bar.startedAt, left + 1e-6)), true) -- just inside the edge
	end)

	t.test("the lag allowance is twice the ping reading, within its floor and ceiling", function()
		expect.near(SwingBar.allowance(0), SwingBar.MIN_ALLOWANCE, 1e-9)
		expect.near(SwingBar.allowance(0.2), 2 * 0.2 + SwingBar.LAG_SLACK, 1e-9)
		expect.near(SwingBar.allowance(5), SwingBar.MAX_ALLOWANCE, 1e-9) -- a padded ping buys no more
		expect.near(SwingBar.allowance(0 / 0), SwingBar.MIN_ALLOWANCE, 1e-9)
		expect.near(SwingBar.allowance(-1), SwingBar.MIN_ALLOWANCE, 1e-9)
	end)

	t.test("a press time inside the allowance is kept; outside it is moved to the nearer end", function()
		local arrived, allowance = 50, 0.3
		expect.equal(SwingBar.pressAt(49.8, arrived, allowance, 0), 49.8)
		expect.near(SwingBar.pressAt(40, arrived, allowance, 0) :: number, arrived - allowance, 1e-9)
		expect.near(SwingBar.pressAt(60, arrived, allowance, 0) :: number, arrived + SwingBar.CLOCK_SLACK, 1e-9)
		expect.equal(SwingBar.pressAt(49.8, arrived, allowance, 49.9), 49.9) -- never before the bar opened
	end)

	t.test("a press time that isn't a finite number never counts", function()
		expect.equal(SwingBar.pressAt(0 / 0, 50, 0.3, 0), nil)
		expect.equal(SwingBar.pressAt(math.huge, 50, 0.3, 0), nil)
		expect.equal(SwingBar.pressAt(-math.huge, 50, 0.3, 0), nil)
		local good, pressAt = SwingBar.judge(bar, swing, 0 / 0, inWindow, 0.1, nil)
		expect.equal(good, false)
		expect.equal(pressAt, nil)
	end)

	t.test("presses closer than the pace don't count; the device's clock gets a little slack", function()
		expect.equal(SwingBar.paced(nil, 3), true)
		expect.equal(SwingBar.paced(3, 3 + SwingBar.SWING_SECONDS), true)
		expect.equal(SwingBar.paced(3, 3 + SwingBar.SWING_SECONDS - SwingBar.PACE_SLACK / 2), true)
		expect.equal(SwingBar.paced(3, 3.5), false)
		local good, paceAt = SwingBar.judge(bar, swing, inWindow, inWindow + 0.05, 0.1, inWindow - 0.3)
		expect.equal(good, false)
		expect.equal(paceAt, nil)
	end)

	t.test("after a late packet, the next press on pace still counts", function()
		local first = bar.startedAt + 10
		local late = first + 0.5 -- a spike: past this link's allowance, inside the widest
		expect.truthy(late - first > SwingBar.allowance(0.05))
		local _, firstPace = SwingBar.judge(bar, 1, first, late, 0.05, nil)
		expect.equal(firstPace, first)
		local second = first + SwingBar.SWING_SECONDS
		local _, secondPace = SwingBar.judge(bar, 2, second, second + 0.05, 0.05, firstPace)
		expect.equal(secondPace, second)
	end)

	t.test("the pace dates a press back no further than the widest allowance", function()
		expect.near(SwingBar.paceAt(40, 50) :: number, 50 - SwingBar.MAX_ALLOWANCE, 1e-9)
		expect.equal(SwingBar.paceAt(49.8, 50), 49.8)
		expect.equal(SwingBar.paceAt(0 / 0, 50), nil)
	end)

	-- The reading may be one way or a round trip (Roblox doesn't say); both must work.
	local function readings(roundTrip: number): { number }
		return { roundTrip / 2, roundTrip }
	end

	t.test("an honest press in the window is good, on a fast link and a slow one", function()
		for _, roundTrip in { 0.06, 0.3, 0.8, 1 } do
			for _, ping in readings(roundTrip) do
				local arrives = inWindow + roundTrip / 2 + 0.04 -- one way, a frame and the send
				local good, paceAt = SwingBar.judge(bar, swing, inWindow, arrives, ping, nil)
				expect.equal(good, true)
				expect.equal(paceAt, inWindow)
			end
		end
	end)

	t.test("an honest press delayed by jitter of half a round trip is still good", function()
		for _, roundTrip in { 0.06, 0.3 } do
			for _, ping in readings(roundTrip) do
				local arrives = inWindow + roundTrip + 0.04
				expect.equal(SwingBar.pressAt(inWindow, arrives, SwingBar.allowance(ping), bar.startedAt), inWindow)
				expect.equal((SwingBar.judge(bar, swing, inWindow, arrives, ping, nil)), true)
			end
		end
	end)

	t.test("an honest press outside the window is a miss, whatever the lag", function()
		for _, ping in { 0.03, 0.4 } do
			local good = SwingBar.judge(bar, swing, farRight, farRight + ping / 2, ping, nil)
			expect.equal(good, false)
		end
	end)

	t.test("a device can't date a press back to when the needle was in the window", function()
		-- Sent at the far right (needle well clear of the window), claiming the moment it was mid-window.
		expect.equal((SwingBar.judge(bar, swing, inWindow, farRight, 0.05, nil)), false)
		local judgedAt = SwingBar.pressAt(inWindow, farRight, SwingBar.allowance(0.05), bar.startedAt)
		expect.near(judgedAt :: number, farRight - SwingBar.allowance(0.05), 1e-9)
		-- However high its ping, a press is dated at most MAX_ALLOWANCE back.
		local padded = SwingBar.pressAt(inWindow - 5, farRight, SwingBar.allowance(10), bar.startedAt)
		expect.near(padded :: number, farRight - SwingBar.MAX_ALLOWANCE, 1e-9)
	end)
end
