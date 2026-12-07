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

	t.test("old saves: crafting progress carries to gunsmithing; every trade gets a progress", function()
		local all, fixes = ProfessionLevels.repairAll({ mining = { level = 4, xp = 10 }, crafting = { level = 3, xp = 5 }, gone = {} })
		expect.deepEqual(all.mining, { level = 4, xp = 10 })
		expect.deepEqual(all.gunsmithing, { level = 3, xp = 5 })
		expect.deepEqual(all.leatherworking, ProfessionLevels.fresh())
		expect.deepEqual(all.apothecary, ProfessionLevels.fresh())
		expect.equal(all.crafting, nil)
		expect.equal(#fixes, 2)
		local kept = ProfessionLevels.repairAll({ crafting = { level = 3, xp = 0 }, gunsmithing = { level = 6, xp = 0 } })
		expect.equal(kept.gunsmithing.level, 6) -- the heir's own progress wins
		local empty, none = ProfessionLevels.repairAll(nil)
		expect.equal(#none, 0)
		for _, id in Professions.LIST do
			expect.deepEqual(empty[id], ProfessionLevels.fresh())
		end
	end)

	t.test("within reach of any station", function()
		local points = { Vector3.new(0, 0, 0), Vector3.new(100, 0, 0) }
		expect.truthy(ProfessionLevels.withinReach(Vector3.new(95, 0, 5), points, 12))
		expect.falsy(ProfessionLevels.withinReach(Vector3.new(50, 0, 0), points, 12))
		expect.falsy(ProfessionLevels.withinReach(Vector3.new(0, 0, 0), {}, 12))
	end)
end
