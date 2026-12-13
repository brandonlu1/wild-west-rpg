-- Tests for this device's quality tier (Shared.Util.Quality): the tier
-- picked from what the device reports, moving with memory only when it
-- stays over (or well under) a limit and never above the starting tier, and
-- the distances that follow the tier (RenderLod).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Quality = require(ReplicatedStorage.Shared.Util.Quality)
	local RenderLod = require(ReplicatedStorage.Shared.Util.RenderLod)
	local expect = t.expect

	local AUTOMATIC = 0
	local SUSTAIN = Quality.SUSTAIN

	-- Runs `fn` at `tier`, then puts back the tier this device had.
	local function atTier<T>(tier: Quality.Tier, fn: () -> T): T
		local had = Quality.tier()
		Quality.set(tier)
		local ok, result = pcall(fn)
		Quality.set(had)
		if not ok then
			error(result, 0)
		end
		return result
	end

	-- `count` checks at `memory`; the last tier any of them moved to, or nil.
	local function checks(watch, tier, kind, memory: number, count: number)
		local moved = nil
		for _ = 1, count do
			moved = Quality.check(watch, tier, kind, memory) or moved
		end
		return moved
	end

	t.test("computers start high, phones and consoles medium", function()
		expect.equal(Quality.pick({ kind = "computer", savedLevel = AUTOMATIC }), "high")
		expect.equal(Quality.pick({ kind = "touch", savedLevel = AUTOMATIC }), "medium")
		expect.equal(Quality.pick({ kind = "console", savedLevel = AUTOMATIC }), "medium")
	end)

	t.test("a graphics level set by hand caps the tier", function()
		expect.equal(Quality.pick({ kind = "computer", savedLevel = 2 }), "low")
		expect.equal(Quality.pick({ kind = "touch", savedLevel = 3 }), "low")
		expect.equal(Quality.pick({ kind = "computer", savedLevel = 5 }), "medium")
		expect.equal(Quality.pick({ kind = "touch", savedLevel = 5 }), "medium")
		expect.equal(Quality.pick({ kind = "computer", savedLevel = 10 }), "high")
	end)

	t.test("memory over the limit for SUSTAIN checks steps down one tier", function()
		local over = Quality.LIMITS.touch.medium + 50
		local watch = Quality.watch("medium")
		expect.equal(checks(watch, "medium", "touch", over, SUSTAIN - 1), nil)
		expect.equal(Quality.check(watch, "medium", "touch", over), "low")
	end)

	t.test("a load that passes doesn't step down", function()
		local limit = Quality.LIMITS.touch.medium
		local watch = Quality.watch("medium")
		for _ = 1, 4 do
			expect.equal(checks(watch, "medium", "touch", limit + 50, SUSTAIN - 1), nil)
			expect.equal(Quality.check(watch, "medium", "touch", limit - 50), nil)
		end
	end)

	t.test("with room again it steps back up, never past the start", function()
		local room = Quality.LIMITS.touch.medium * Quality.RELIEF - 1
		local watch = Quality.watch("medium")
		expect.equal(checks(watch, "low", "touch", room, SUSTAIN), "medium")
		-- Under the limit but not well under: stays.
		expect.equal(checks(watch, "low", "touch", Quality.LIMITS.touch.medium - 1, SUSTAIN * 2), nil)
		-- At the start tier already: no higher.
		expect.equal(checks(watch, "medium", "touch", 1, SUSTAIN * 2), nil)
	end)

	t.test("limits are by kind of device; low has nothing lower", function()
		local phone = Quality.LIMITS.touch.medium + 1
		expect.equal(checks(Quality.watch("medium"), "medium", "touch", phone, SUSTAIN), "low")
		expect.equal(checks(Quality.watch("medium"), "medium", "computer", phone, SUSTAIN), nil)
		expect.equal(checks(Quality.watch("medium"), "medium", "console", phone, SUSTAIN), nil)
		expect.equal(checks(Quality.watch("medium"), "low", "touch", 1e6, SUSTAIN * 2), nil)
		expect.truthy(Quality.LIMITS.console.medium < Quality.LIMITS.computer.high)
	end)

	t.test("the lower of two tiers caps a tier to a new ceiling", function()
		expect.equal(Quality.lowest("high", "low"), "low")
		expect.equal(Quality.lowest("medium", "high"), "medium")
	end)

	t.test("creatures are posed every frame less far away on a low tier", function()
		local view = { valid = true, at = Vector3.zero, look = -Vector3.zAxis, half = math.rad(50) }
		local ahead = Vector3.new(0, 0, -(RenderLod.DISTANCES.low.full + 20))
		local lowRate = atTier("low", function()
			return RenderLod.rate(view, ahead, 1)
		end)
		local highRate = atTier("high", function()
			return RenderLod.rate(view, ahead, 1)
		end)
		expect.equal(highRate, math.huge)
		expect.equal(lowRate, RenderLod.MID_RATE)
	end)

	t.test("each system reads its own number for the tier, and a missing one fails loudly", function()
		local byTier = { low = 1, medium = 2, high = 3 }
		expect.equal(atTier("medium", function()
			return Quality.at(byTier)
		end), 2)
		expect.throws(function()
			atTier("low", function()
				return Quality.at({ medium = 2, high = 3 } :: any)
			end)
		end)
		expect.throws(function()
			Quality.set("ultra" :: any)
		end)
	end)
end
