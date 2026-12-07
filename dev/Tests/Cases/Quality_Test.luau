-- Tests for this device's quality tier (Shared.Util.Quality): the tier
-- picked from what the device reports, stepping down only when memory stays
-- over the tier's limit, and the distances that follow the tier (RenderLod).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Quality = require(ReplicatedStorage.Shared.Util.Quality)
	local RenderLod = require(ReplicatedStorage.Shared.Util.RenderLod)
	local expect = t.expect

	local AUTOMATIC = 0

	local function device(touch: boolean, console: boolean, level: number): Quality.Device
		return { touch = touch, console = console, savedLevel = level }
	end

	t.test("computers start high, phones and consoles medium", function()
		expect.equal(Quality.pick(device(false, false, AUTOMATIC)), "high")
		expect.equal(Quality.pick(device(true, false, AUTOMATIC)), "medium")
		expect.equal(Quality.pick(device(false, true, AUTOMATIC)), "medium")
	end)

	t.test("a graphics level set by hand caps the tier", function()
		expect.equal(Quality.pick(device(false, false, 2)), "low")
		expect.equal(Quality.pick(device(true, false, 3)), "low")
		expect.equal(Quality.pick(device(false, false, 5)), "medium")
		expect.equal(Quality.pick(device(true, false, 5)), "medium")
		expect.equal(Quality.pick(device(false, false, 10)), "high")
	end)

	t.test("one tier down at a time, low stays low", function()
		expect.equal(Quality.lower("high"), "medium")
		expect.equal(Quality.lower("medium"), "low")
		expect.equal(Quality.lower("low"), "low")
	end)

	t.test("memory over the limit for PRESSED_TICKS checks steps down once", function()
		local limit = Quality.LIMITS.touch.medium
		local watch = Quality.watch()
		for _ = 1, Quality.PRESSED_TICKS - 1 do
			expect.equal(Quality.check(watch, "medium", true, limit + 50), nil)
		end
		expect.equal(Quality.check(watch, "medium", true, limit + 50), "low")
		expect.equal(watch.over, 0)
	end)

	t.test("a single spike doesn't step down", function()
		local limit = Quality.LIMITS.touch.medium
		local watch = Quality.watch()
		for _ = 1, 5 do
			expect.equal(Quality.check(watch, "medium", true, limit + 50), nil)
			expect.equal(Quality.check(watch, "medium", true, limit - 50), nil)
		end
	end)

	t.test("limits are by kind of device, and low has none", function()
		local phone = Quality.LIMITS.touch.medium
		expect.truthy(Quality.pressed("medium", true, phone + 1))
		expect.falsy(Quality.pressed("medium", false, phone + 1)) -- a computer has room
		expect.falsy(Quality.pressed("low", true, 1e6))
	end)

	t.test("creatures are posed every frame less far away on a low tier", function()
		local view = { valid = true, at = Vector3.zero, look = -Vector3.zAxis, half = math.rad(50) }
		local ahead = Vector3.new(0, 0, -(RenderLod.DISTANCES.low.full + 20))
		Quality.set("low")
		local lowRate = RenderLod.rate(view, ahead, 1)
		Quality.set("high")
		local highRate = RenderLod.rate(view, ahead, 1)
		expect.equal(highRate, math.huge)
		expect.equal(lowRate, RenderLod.MID_RATE)
	end)

	t.test("each system reads its own number for the tier", function()
		local byTier = { low = 1, medium = 2, high = 3 }
		Quality.set("medium")
		local medium = Quality.at(byTier)
		Quality.set("high")
		expect.equal(medium, 2)
		expect.equal(Quality.at(byTier), 3)
		expect.throws(function()
			Quality.set("ultra" :: any)
		end)
	end)
end
