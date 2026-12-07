-- Tests for creature loot: Shared.Loot's rules over Tables.Drops (damage
-- share, personal rolls, bad-luck protection, the saved section). The
-- damage each player deals is in EntitiesKills_Test; a full bag's overflow
-- in InventoryModel_Test.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Loot = require(ReplicatedStorage.Shared.Loot)
	local Drops = require(ReplicatedStorage.Shared.Tables.Drops)
	local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)
	local expect = t.expect

	-- The user's design: a few pieces of gear per miniboss or boss, a boss's table 3 to 6 entries.
	local GEAR_LEAST, GEAR_MOST = 2, 6
	local BOSS_ENTRIES_LEAST, BOSS_ENTRIES_MOST = 3, 6

	-- A stand-in for Random: always `roll` (0 to under 1), and the least of every count.
	local function fixed(roll: number)
		return {
			NextNumber = function()
				return roll
			end,
			NextInteger = function(_, least)
				return least
			end,
		}
	end

	local function entryOf(npcType: string, item: string)
		for _, entry in Drops.tables[npcType] do
			if entry.item == item then
				return entry
			end
		end
		error(`no {item} in {npcType}'s table`)
	end

	-- Rules ------------------------------------------------------------------

	t.test("a player needs their tier's share of its health", function()
		local grind, boss = Drops.SHARE.grind, Drops.SHARE.boss
		expect.truthy(Loot.eligible(100 * grind, 100, "grind"))
		expect.falsy(Loot.eligible(100 * grind - 0.01, 100, "grind"))
		expect.truthy(Loot.eligible(10000 * boss, 10000, "boss"))
		expect.falsy(Loot.eligible(10000 * boss - 1, 10000, "boss"))
		expect.throws(function()
			Loot.eligible(50, 100, "legend")
		end)
	end)

	t.test("winners are the killers over their share", function()
		local alice, bob, carl = { Name = "Alice" }, { Name = "Bob" }, { Name = "Carl" }
		local kill = {
			damage = { [alice] = 60, [bob] = 35, [carl] = 5 }, -- Carl only chipped it
			fightHealth = 100,
			reward = "grind",
		}
		local winners = Loot.winners(kill)
		expect.equal(#winners, 2)
		expect.truthy(table.find(winners, alice) and table.find(winners, bob))
		expect.falsy(table.find(winners, carl))
	end)

	t.test("a lucky roll drops every entry, the least of each count", function()
		local drops = Loot.roll("Coyote", fixed(0), {})
		expect.equal(#drops, #Drops.tables.Coyote)
		expect.equal(drops[1].item, "CoyoteHide")
		expect.equal(drops[1].count, Drops.tables.Coyote[1].count[1])
	end)

	t.test("an unlucky roll drops only what is certain", function()
		local drops = Loot.roll("SnakeBoss", fixed(0.9999), {})
		for _, drop in drops do
			expect.equal(entryOf("SnakeBoss", drop.item).chance, 1)
		end
		local certain = 0
		for _, entry in Drops.tables.SnakeBoss do
			certain += if entry.chance >= 1 then 1 else 0
		end
		expect.equal(#drops, certain)
	end)

	-- The items in `drops`, as Loot.settle takes them (all delivered).
	local function landed(drops)
		local set = {}
		for _, drop in drops do
			set[drop.item] = true
		end
		return set
	end

	t.test("boss gear misses build bad-luck protection, and a drop clears it", function()
		local misses = {}
		local key = Loot.pityKey("SnakeBoss", "RattlebarrelHat")
		for _ = 1, 10 do
			local drops = Loot.roll("SnakeBoss", fixed(0.9999), misses)
			expect.truthy(Loot.settle(misses, "SnakeBoss", landed(drops)))
		end
		expect.equal(misses[key], 10)
		local hat = entryOf("SnakeBoss", "RattlebarrelHat")
		expect.near(Loot.chance(hat, misses[key]), hat.chance * (1 + 10 * Drops.PITY))

		-- A roll just under the raised chance drops it, though the base chance would miss.
		local drops = Loot.roll("SnakeBoss", fixed(hat.chance * 1.5), misses)
		local got = landed(drops)
		expect.truthy(got.RattlebarrelHat)
		Loot.settle(misses, "SnakeBoss", got)
		expect.equal(misses[key], nil)
	end)

	t.test("a drop that was never delivered counts as a miss", function()
		local misses = {}
		local key = Loot.pityKey("Judge", "JudgesCoat")
		misses[key] = 4
		local drops = Loot.roll("Judge", fixed(0), misses) -- the coat rolled
		expect.truthy(landed(drops).JudgesCoat)
		Loot.settle(misses, "Judge", {}) -- but the bag couldn't take it
		expect.equal(misses[key], 5)
	end)

	t.test("rolling changes nothing; a creature with no table settles nothing", function()
		local misses = { [Loot.pityKey("SnakeBoss", "RattlebarrelHat")] = 3 }
		Loot.roll("SnakeBoss", fixed(0.9999), misses)
		expect.equal(misses[Loot.pityKey("SnakeBoss", "RattlebarrelHat")], 3)
		expect.equal(#Loot.roll("TrainingDummy", fixed(0), {}), 0)
		expect.falsy(Loot.settle({}, "TrainingDummy", {}))
	end)

	t.test("bosses carry a few pieces of gear, none certain", function()
		for npcType, entries in Drops.tables do
			local row = NpcTypes[npcType]
			if row.reward == "boss" or row.reward == "miniboss" then
				local gear = 0
				for _, entry in entries do
					if entry.pity then
						gear += 1
						expect.truthy(entry.chance < 1)
					end
				end
				expect.truthy(gear >= GEAR_LEAST and gear <= GEAR_MOST)
				if row.reward == "boss" then
					expect.truthy(#entries >= BOSS_ENTRIES_LEAST and #entries <= BOSS_ENTRIES_MOST)
				end
			end
		end
	end)

	t.test("a saved loot section keeps only sound counts for current boss gear", function()
		local key = Loot.pityKey("Judge", "JudgesCoat")
		local saved, fixes = Loot.repair({ misses = { [key] = 7, ["Judge/Gone"] = 3, [Loot.pityKey("Judge", "JudgesHat")] = -2 } })
		expect.equal(saved.misses[key], 7)
		expect.equal(saved.misses["Judge/Gone"], nil)
		expect.equal(#fixes, 2)
		local fresh, none = Loot.repair(nil)
		expect.deepEqual(fresh, { misses = {} })
		expect.equal(#none, 0)
		local _, broken = Loot.repair("junk")
		expect.equal(#broken, 1)
	end)

end
