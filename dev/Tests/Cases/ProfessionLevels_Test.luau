-- Tests for ReplicatedStorage.Shared.Progression.ProfessionLevels: XP climbs
-- profession levels to the cap, and saves are repaired.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ProfessionLevels = require(ReplicatedStorage.Shared.Progression.ProfessionLevels)
	local Professions = require(ReplicatedStorage.Shared.Tables.Professions)
	local expect = t.expect

	t.test("XP climbs levels, keeping the rest", function()
		local p, gained = ProfessionLevels.add(ProfessionLevels.fresh(), 99)
		expect.deepEqual(p, { level = 1, xp = 99 })
		expect.equal(gained, 0)
		p, gained = ProfessionLevels.add(p, 1 + 200 + 7)
		expect.deepEqual(p, { level = 3, xp = 7 })
		expect.equal(gained, 2)
	end)

	t.test("nothing past the cap; bad amounts refused", function()
		local p = ProfessionLevels.add(ProfessionLevels.fresh(), 10 ^ 7)
		expect.deepEqual(p, { level = Professions.CAP, xp = 0 })
		expect.throws(function()
			ProfessionLevels.add(p, -1)
		end)
		expect.throws(function()
			ProfessionLevels.add(p, 0.5)
		end)
	end)

	t.test("repair clamps and rolls XP past the bar into levels", function()
		expect.deepEqual(ProfessionLevels.repair(nil), ProfessionLevels.fresh())
		expect.deepEqual(ProfessionLevels.repair({ level = 99, xp = -3 }), { level = Professions.CAP, xp = 0 })
		expect.deepEqual(ProfessionLevels.repair({ level = 1, xp = 105 }), { level = 2, xp = 5 })
	end)
end
