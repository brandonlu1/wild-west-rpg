-- Tests for the server samples ServerHealth sends once a minute: its Samples
-- arithmetic (frame time average and worst, kilobytes) and Shared.Net.WireSize,
-- Net's estimate of the bytes a remote's arguments take.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ServerScriptService = game:GetService("ServerScriptService")
	local Samples = require(ServerScriptService.Server.Services.Core.ServerHealth.Samples)
	local WireSize = require(ReplicatedStorage.Shared.Net.WireSize)
	local expect = t.expect

	local NUMBER = 9 -- a tag and a double
	local SIXTY_HZ = 1 / 60

	t.test("frame time is the average step and the longest one, in ms", function()
		local tally = Samples.frames()
		for _ = 1, 58 do
			Samples.addFrame(tally, SIXTY_HZ)
		end
		Samples.addFrame(tally, 0.1) -- a spike
		Samples.addFrame(tally, SIXTY_HZ)
		local averageMs, worstMs = Samples.takeFrames(tally)
		expect.equal(averageMs, 18.1) -- (59 / 60 + 0.1) / 60 frames
		expect.equal(worstMs, 100)
	end)

	t.test("taking the frames starts a new tally, and no frames gives no sample", function()
		local tally = Samples.frames()
		expect.deepEqual({ Samples.takeFrames(tally) }, {})
		Samples.addFrame(tally, 0.05)
		Samples.takeFrames(tally)
		Samples.addFrame(tally, SIXTY_HZ)
		local averageMs, worstMs = Samples.takeFrames(tally)
		expect.equal(averageMs, 16.7)
		expect.equal(worstMs, 16.7)
		expect.equal((Samples.takeFrames(tally)), nil)
	end)

	t.test("bytes become kilobytes to one decimal", function()
		expect.equal(Samples.kilobytes(0), 0)
		expect.equal(Samples.kilobytes(1024), 1)
		expect.equal(Samples.kilobytes(1536), 1.5)
		expect.equal(Samples.kilobytes(100), 0.1)
	end)

	t.test("plain values are a type tag and their data", function()
		expect.equal(WireSize.of(), 0)
		expect.equal(WireSize.of(nil), 1)
		expect.equal(WireSize.of(true), 2)
		expect.equal(WireSize.of(12.5), NUMBER)
		expect.equal(WireSize.of(Vector3.new(1, 2, 3)), 13)
		expect.equal(WireSize.of(1, nil), NUMBER + 1) -- a trailing nil is still sent
	end)

	t.test("strings and buffers are their length, then their bytes", function()
		expect.equal(WireSize.of("hit"), 1 + 1 + 3)
		expect.equal(WireSize.of(string.rep("a", 300)), 1 + 2 + 300) -- past 127 the length takes two bytes
		expect.equal(WireSize.of(buffer.create(200)), 1 + 2 + 200)
	end)

	t.test("an array sends only its values; a dictionary its keys too", function()
		expect.equal(WireSize.of({}), 2)
		expect.equal(WireSize.of({ 1, 2, 3 }), 1 + 1 + 3 * NUMBER)
		expect.equal(WireSize.of({ hp = 40 }), 1 + 1 + (1 + 1 + 2) + NUMBER)
		local hit = { kind = "hit", damage = 12, health = 30, position = Vector3.new(0, 5, 0) }
		local keys = (1 + 1 + 4) + (1 + 1 + 6) + (1 + 1 + 6) + (1 + 1 + 8)
		local values = (1 + 1 + 3) + NUMBER + NUMBER + 13
		expect.equal(WireSize.of("Results", hit), (1 + 1 + 7) + 1 + 1 + keys + values)
	end)

	t.test("keys outside the array go as strings, and metatables are ignored", function()
		expect.equal(WireSize.of({ [1000] = true }), 1 + 1 + (1 + 1 + 4) + 2)
		expect.equal(WireSize.of({ [1.5] = true }), 1 + 1 + (1 + 1 + 3) + 2)
		local guarded = setmetatable({ 7 }, {
			__len = function()
				error("Roblox never calls __len")
			end,
			__iter = function()
				error("Roblox never calls __iter")
			end,
		})
		expect.equal(WireSize.of(guarded), 1 + 1 + NUMBER)
	end)

	t.test("a table met twice is counted twice, as Roblox sends it twice", function()
		local shared = { 1 }
		local once = WireSize.of(shared)
		expect.equal(WireSize.of({ shared, shared }), 1 + 1 + 2 * once)
	end)

	t.test("a cycle ends the walk instead of looping forever", function()
		local loop = {}
		loop.a = loop
		loop.b = loop
		expect.truthy(WireSize.of(loop) < 100)
		expect.equal(WireSize.of({ 1 }), 1 + 1 + NUMBER) -- and the walk after it starts clean
	end)
end
