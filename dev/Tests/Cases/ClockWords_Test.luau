-- Tests for ReplicatedStorage.Shared.Util.ClockWords: what the HUD's clock says.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
	local ClockWords = require(ReplicatedStorage.Shared.Util.ClockWords)
	local DayClock = require(ReplicatedStorage.Shared.Util.DayClock)
	local expect = t.expect

	-- The hour `seconds` real seconds before the clock reads `hour`.
	local function before(hour: number, seconds: number): number
		return DayClock.hourAt(DayClock.secondsAt(hour) - seconds)
	end

	t.test("time reads a 12-hour clock in ten-minute steps", function()
		expect.equal(ClockWords.time(16 + 25 / 60), "4:20 PM")
		expect.equal(ClockWords.time(0.5), "12:30 AM")
		expect.equal(ClockWords.time(12), "12:00 PM")
		expect.equal(ClockWords.time(9 + 59 / 60), "9:50 AM")
	end)

	t.test("countdown rounds up so it never shows 0:00 early", function()
		expect.equal(ClockWords.countdown(100), "1:40")
		expect.equal(ClockWords.countdown(0.2), "0:01")
		expect.equal(ClockWords.countdown(-3), "0:00")
	end)

	t.test("day and night show the time under the sun or the moon", function()
		local day = ClockWords.at(9, false)
		expect.equal(day.tone, "day")
		expect.equal(day.icon, "sun")
		local night = ClockWords.at(3, false)
		expect.equal(night.tone, "night")
		expect.equal(night.icon, "rested")
	end)

	t.test("the last two minutes before noon count down in gold", function()
		local soon = ClockWords.at(before(12, 100), false)
		expect.equal(soon.tone, "soon")
		expect.equal(soon.text, "Noon in 1:40")
		expect.equal(ClockWords.at(before(12, ClockWords.SOON + 30), false).tone, "day")
	end)

	t.test("high noon says when Brands come back, short on phones", function()
		local from, to = Brands.QUIET.from, Brands.QUIET.to
		local hour = before(to, 52)
		expect.equal(hour > from, true)
		local noon = ClockWords.at(hour, false)
		expect.equal(noon.tone, "noon")
		expect.equal(noon.text, "High noon · Brands back in 0:52")
		expect.equal(ClockWords.at(hour, true).text, "High noon")
	end)

	t.test("the last two minutes before midnight count down in red", function()
		local late = ClockWords.at(before(24, 90), false)
		expect.equal(late.tone, "late")
		expect.equal(late.text, "Midnight in 1:30")
	end)
end
