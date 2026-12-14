-- Tests for ReplicatedStorage.Shared.Inventory.Browse, the inventory page's
-- view of the bag: searching, narrowing to a slot, comparing stats, an item's
-- facts in words, and that every slot an item goes in is on the page.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Browse = require(ReplicatedStorage.Shared.Inventory.Browse)
	local Slots = require(ReplicatedStorage.Shared.Inventory.Slots)
	local Items = require(ReplicatedStorage.Shared.Tables.Items)
	local expect = t.expect

	local CATALOG = {
		Hat = { name = "Plain Hat", kind = "Gear", slot = "Hat", rarity = "Common", stats = { maxHealth = 5 } },
		Duster = { name = "Duster", kind = "Gear", slot = "Top", rarity = "Rare", stats = { armor = 3 } },
		Shirt = { name = "Shirt", kind = "Gear", slot = "Top", rarity = "Common", stats = { maxHealth = 10 } },
		Ore = { name = "Copper Ore", kind = "Material", rarity = "Common", stack = 50 },
		Stetson = { name = "Stetson", kind = "Cosmetic", slot = "Hat", rarity = "Rare" },
	}
	local SNAPSHOT = {
		items = {
			a = { key = "Hat", count = 1 },
			b = { key = "Ore", count = 12 },
			c = { key = "Duster", count = 1 },
			d = { key = "GoneItem", count = 1 },
		},
		bag = { "a", "b", "c", "d" },
	}

	local function joined(list)
		return table.concat(list, " ")
	end

	t.test("an empty search shows the whole bag in its order", function()
		expect.equal(joined(Browse.bag(SNAPSHOT, CATALOG, "   ", nil)), "a b c d")
	end)

	t.test("the search reads names, kinds and rarities, in any case", function()
		expect.equal(joined(Browse.bag(SNAPSHOT, CATALOG, "COPPER", nil)), "b")
		expect.equal(joined(Browse.bag(SNAPSHOT, CATALOG, "material", nil)), "b")
		expect.equal(joined(Browse.bag(SNAPSHOT, CATALOG, "rare", nil)), "c")
		expect.equal(joined(Browse.bag(SNAPSHOT, CATALOG, "zzz", nil)), "")
	end)

	t.test("search words are not read as patterns", function()
		expect.equal(joined(Browse.bag(SNAPSHOT, CATALOG, "%", nil)), "")
	end)

	t.test("an item with no row in Items is still found by its key", function()
		expect.equal(joined(Browse.bag(SNAPSHOT, CATALOG, "gone", nil)), "d")
	end)

	t.test("a picked slot keeps only what fits it", function()
		expect.equal(joined(Browse.bag(SNAPSHOT, CATALOG, "", "Top")), "c")
		expect.equal(joined(Browse.bag(SNAPSHOT, CATALOG, "", "Boots")), "")
	end)

	t.test("comparing shows what changes, losses too", function()
		local rows = Browse.compare(CATALOG.Duster, CATALOG.Shirt)
		expect.equal(#rows, 2)
		expect.equal(rows[1].label, "Health")
		expect.equal(rows[1].value, 0)
		expect.equal(rows[1].change, -10)
		expect.equal(rows[2].change, 3)
	end)

	t.test("with nothing worn the whole stat is the gain", function()
		local rows = Browse.compare(CATALOG.Hat, nil)
		expect.equal(#rows, 1)
		expect.equal(rows[1].change, 5)
	end)

	t.test("a look never compares, whatever gear is under it", function()
		expect.equal(#Browse.compare(CATALOG.Stetson, CATALOG.Hat), 0)
	end)

	t.test("a gun's facts come from its gun entry, most telling first", function()
		local gun = { damage = 22, shotsPerSecond = 2.5, holds = 6, reloadSeconds = 1.15 }
		local facts = Browse.facts({ name = "Peacekeeper", kind = "Gun", rarity = "Common" }, gun)
		local said = {}
		for _, fact in facts do
			table.insert(said, `{fact.label} {fact.value}`)
		end
		expect.equal(table.concat(said, ", "), "Damage 22, Fire rate 2.5/s, Rounds 6, Reload 1.15 s")
	end)

	t.test("gear's facts are its stats as gains; a look and loot have none", function()
		local facts = Browse.facts(CATALOG.Duster)
		expect.equal(#facts, 1)
		expect.equal(facts[1].label, "Armor")
		expect.equal(facts[1].value, "+3")
		expect.equal(#Browse.facts(CATALOG.Stetson), 0)
		expect.equal(#Browse.facts(CATALOG.Ore), 0)
	end)

	t.test("every slot an item goes in is on the page, once", function()
		local shown = {}
		for _, column in { Browse.left, Browse.right } do
			for _, slot in column do
				expect.truthy(Slots.info[slot])
				expect.falsy(shown[slot])
				shown[slot] = true
			end
		end
		local missing = {}
		for key, def in Items do
			if def.slot and not shown[def.slot] then
				table.insert(missing, `{key} ({def.slot})`)
			end
		end
		expect.equal(table.concat(missing, ", "), "")
	end)
end
