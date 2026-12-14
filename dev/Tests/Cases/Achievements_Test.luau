-- Tests for ReplicatedStorage.Shared.Quests.Achievements and the real
-- Tables.Achievements.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Shared = ReplicatedStorage.Shared
	local Rules = require(Shared.Quests.Achievements)
	local Table = require(Shared.Tables.Achievements)
	local NpcTypes = require(Shared.Tables.NpcTypes)
	local Places = require(Shared.Tables.Places)
	local expect = t.expect

	local function counting(values)
		return function(counter)
			return values[counter.kind]
		end
	end

	local function row(rows, id)
		for _, r in rows do
			if r.feat == id then
				return r
			end
		end
		error("no row " .. id)
	end

	t.test("a tier can be claimed once it is reached, one at a time", function()
		local data = Rules.new()
		local count = counting({ level = 11 })
		local level = row(Rules.view(data, count), "Level")
		expect.equal(level.need, 5)
		expect.equal(level.have, 5)
		expect.truthy(level.claimable)
		expect.equal(level.prize, "$50")
		local tier = Rules.next(data, "Level", count)
		expect.equal(tier.dollars, 50)
		Rules.mark(data, "Level", tier)
		level = row(Rules.view(data, count), "Level")
		expect.equal(level.need, 10)
		expect.equal(level.claimed, 1)
		expect.truthy(level.claimable)
		Rules.mark(data, "Level", Rules.next(data, "Level", count))
		local none, why = Rules.next(data, "Level", count)
		expect.equal(none, nil)
		expect.equal(why, "not ready")
	end)

	t.test("a finished ladder keeps its title and pays no more", function()
		local data = Rules.new()
		local count = counting({ place = 1 })
		Rules.mark(data, "DeadZone", Rules.next(data, "DeadZone", count))
		expect.deepEqual(data.titles, { "Outcast" })
		local dead = row(Rules.view(data, count), "DeadZone")
		expect.truthy(dead.complete)
		expect.falsy(dead.claimable)
		local _, why = Rules.next(data, "DeadZone", count)
		expect.equal(why, "complete")
	end)

	t.test("nothing is claimed while what it counts hasn't loaded", function()
		local _, why = Rules.next(Rules.new(), "Level", counting({}))
		expect.equal(why, "not loaded")
		local _, why2 = Rules.next(Rules.new(), "Nope", counting({}))
		expect.equal(why2, "unknown")
	end)

	t.test("repair keeps claims and drops junk", function()
		local data, fixes = Rules.repair({ claimed = { Level = 2.7, Bad = "x", Gone = 1 }, titles = { "Outcast", "Outcast", 4 } })
		expect.equal(data.claimed.Level, 2)
		expect.equal(data.claimed.Bad, nil)
		expect.equal(data.claimed.Gone, 1)
		expect.deepEqual(data.titles, { "Outcast" })
		expect.equal(#fixes, 1)
		expect.equal(next(Rules.repair(nil).claimed), nil)
	end)

	t.test("every achievement counts something real and climbs", function()
		local orders = {}
		for id, def in Table do
			expect.equal(orders[def.order], nil)
			orders[def.order] = true
			expect.truthy(def.category == "progress" or def.category == "hunting" or def.category == "exploring")
			for _, target in def.counter.targets or {} do
				if type(NpcTypes[target]) ~= "table" then
					error(`{id}: unknown creature {target}`)
				end
			end
			if def.counter.place and Places.byId[def.counter.place] == nil then
				error(`{id}: unknown place {def.counter.place}`)
			end
			local goal = 0
			for _, tier in def.tiers do
				expect.truthy(tier.goal > goal)
				goal = tier.goal
				expect.truthy((tier.dollars == nil) ~= (tier.title == nil))
			end
		end
	end)
end
