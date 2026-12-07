-- Tests for creature loot: Shared.Loot's rules over Tables.Drops (damage
-- share, personal rolls, bad-luck protection, the saved section), the
-- damage each player dealt in Entities' kill credit, and a full bag's
-- overflow topping up stacks (Shared.Inventory.Model).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ServerScriptService = game:GetService("ServerScriptService")
	local Loot = require(ReplicatedStorage.Shared.Loot)
	local Drops = require(ReplicatedStorage.Shared.Tables.Drops)
	local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)
	local Model = require(ReplicatedStorage.Shared.Inventory.Model)
	local Entities = require(ServerScriptService.Server.Services.Core.Entities)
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

	t.test("winners are the killers over their share, each once", function()
		local alice, bob, carl = { Name = "Alice" }, { Name = "Bob" }, { Name = "Carl" }
		local kill = {
			killers = { alice, bob, carl, alice },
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
		local misses = {}
		local drops = Loot.roll("Coyote", fixed(0), misses)
		expect.equal(#drops, #Drops.tables.Coyote)
		expect.equal(drops[1].item, "CoyoteHide")
		expect.equal(drops[1].count, Drops.tables.Coyote[1].count[1])
		expect.equal(next(misses), nil)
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

	t.test("boss gear misses build bad-luck protection, and a drop clears it", function()
		local misses = {}
		local _, changed = Loot.roll("SnakeBoss", fixed(0.9999), misses)
		expect.truthy(changed)
		local key = Loot.pityKey("SnakeBoss", "RattlebarrelHat")
		expect.equal(misses[key], 1)
		for _ = 1, 9 do
			Loot.roll("SnakeBoss", fixed(0.9999), misses)
		end
		local hat = entryOf("SnakeBoss", "RattlebarrelHat")
		expect.near(Loot.chance(hat, misses[key]), hat.chance * (1 + 10 * Drops.PITY))

		-- A roll just under the raised chance drops it, though the base chance would miss.
		local drops = Loot.roll("SnakeBoss", fixed(hat.chance * 1.5), misses)
		local got = false
		for _, drop in drops do
			got = got or drop.item == "RattlebarrelHat"
		end
		expect.truthy(got)
		expect.equal(misses[key], nil)
	end)

	t.test("a creature with no table drops nothing and keeps no counts", function()
		local misses = {}
		local drops, changed = Loot.roll("TrainingDummy", fixed(0), misses)
		expect.equal(#drops, 0)
		expect.falsy(changed)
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

	-- Kill credit counts damage ----------------------------------------------

	t.test("a kill reports what each killer dealt, an overkill only what was left", function()
		local alice = { Name = "Alice", Parent = game }
		local bob = { Name = "Bob", Parent = game }
		local model = Instance.new("Model")
		local root = Instance.new("Part")
		root.Name = "HumanoidRootPart"
		root.Position = Vector3.zero -- the kill reports where it fell
		root.Parent = model
		model.PrimaryPart = root
		local record = Entities.add(model, { type = "Coyote", name = "Loot Coyote", level = 4, maxHealth = 100 })
		local kills = {}
		local stop = Entities.onKilled(function(kill)
			if kill.name == "Loot Coyote" then
				table.insert(kills, kill)
			end
		end)
		record.lastHitBy = alice
		Entities.damage(record, 40)
		Entities.heal(record) -- a full heal starts the fight, and the shares, over
		record.lastHitBy = alice
		Entities.damage(record, 30)
		record.lastHitBy = bob
		Entities.damage(record, 500)
		Entities.damage(record, 50) -- dead already: no second kill
		task.wait()
		stop()
		Entities.remove(record)
		model:Destroy()
		expect.equal(#kills, 1)
		expect.equal(kills[1].damage[alice], 30)
		expect.equal(kills[1].damage[bob], 70)
		expect.equal(kills[1].fightHealth, 100)
	end)

	t.test("a fight in two phases measures shares against both pools", function()
		local alice = { Name = "Alice", Parent = game }
		local model = Instance.new("Model")
		local root = Instance.new("Part")
		root.Name = "HumanoidRootPart"
		root.Position = Vector3.zero
		root.Parent = model
		model.PrimaryPart = root
		local record = Entities.add(model, { type = "Judge", name = "Loot Judge", maxHealth = 300 })
		local kills = {}
		local stop = Entities.onKilled(function(kill)
			if kill.name == "Loot Judge" then
				table.insert(kills, kill)
			end
		end)
		record.lastHitBy = alice
		Entities.damage(record, 100)
		record.maxHealth = 500 -- the second half, as the Judge sets it
		Entities.restore(record, true)
		Entities.setMaxHealth(record, 600) -- and a boss that grows with the group
		record.lastHitBy = alice
		Entities.damage(record, 600)
		task.wait()
		stop()
		Entities.remove(record)
		model:Destroy()
		expect.equal(#kills, 1)
		expect.equal(kills[1].fightHealth, 300 + 600)
		expect.equal(kills[1].damage[alice], 700)
	end)

	-- A full bag ---------------------------------------------------------------

	t.test("drops into a full bag top up a waiting stack instead of piling up", function()
		local M = Model.make({
			Hat = { name = "Hat", kind = "Gear", slot = "Hat", rarity = "Common" },
			Hide = { name = "Hide", kind = "Material", rarity = "Common", stack = 10 },
		}, { order = { "Hat" }, info = { Hat = { label = "Hat", group = "gear", look = true, level = 1 } } })
		local data = M.new()
		local n = 0
		local function newId()
			n += 1
			return "id" .. n
		end
		M.grant(data, "Hat", M.capacity(data), "test", 0, newId) -- the bag is full of hats
		expect.equal(M.free(data), 0)
		for _ = 1, 4 do
			M.grant(data, "Hide", 2, "loot", 0, newId)
		end
		expect.equal(#data.overflow, 1)
		expect.equal(data.overflow[1].count, 8)
		M.grant(data, "Hide", 5, "loot", 0, newId) -- 2 more fill that stack, 3 start the next
		expect.equal(#data.overflow, 2)
		expect.equal(data.overflow[1].count, 10)
		expect.equal(data.overflow[2].count, 3)
		local mined = M.grant(data, "Hide", 1, "mining", 0, newId) -- another source keeps its own entry
		expect.equal(#data.overflow, 3)
		expect.equal(#mined.overflowIds, 1)

		-- Overflow stops at its cap: the rest is refused, not piled on.
		while #data.overflow < M.OVERFLOW_MOST do
			M.grant(data, "Hat", 1, "loot", 0, newId)
		end
		local over = M.grant(data, "Hat", 3, "loot", 0, newId)
		expect.equal(over.refused, 3)
		expect.equal(over.overflowed, 0)
		expect.equal(#data.overflow, M.OVERFLOW_MOST)
	end)
end
