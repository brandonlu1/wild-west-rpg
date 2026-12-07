-- Tests for ReplicatedStorage.Shared.Inventory.Model, against its own test
-- catalog (so the placeholder items in Tables.Items can change freely).
-- Covers granting and stacking, the full bag and overflow, wearing and
-- swapping, level gates, removing, trades' detach/attach, sorting, stats,
-- and repairing broken saves without losing anything.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Model = require(ReplicatedStorage.Shared.Inventory.Model)
	local expect = t.expect

	local CATALOG = {
		Hat = { name = "Hat", kind = "Gear", slot = "Hat", rarity = "Common", stats = { maxHealth = 5 } },
		BigHat = { name = "Big Hat", kind = "Gear", slot = "Hat", rarity = "Epic", level = 10, stats = { maxHealth = 30, armor = 2 } },
		Boots = { name = "Boots", kind = "Gear", slot = "Boots", rarity = "Rare", stats = { armor = 4 } },
		Stetson = { name = "Stetson", kind = "Cosmetic", slot = "Hat", rarity = "Rare" },
		Ring = { name = "Ring", kind = "Cosmetic", slot = "Charm", rarity = "Common" },
		Rifle = { name = "Rifle", kind = "Gun", slot = "LongGun", rarity = "Common" },
		Ore = { name = "Ore", kind = "Material", rarity = "Common", stack = 10 },
	}
	local SLOTS = {
		order = { "Hat", "Boots", "Charm", "LongGun" },
		info = {
			Hat = { label = "Hat", group = "gear", look = true, level = 1 },
			Boots = { label = "Boots", group = "gear", look = true, level = 1 },
			Charm = { label = "Charm", group = "gear", look = false, level = 1 },
			LongGun = { label = "Long gun", group = "weapon", look = false, level = 15 },
		},
	}
	local M = Model.make(CATALOG, SLOTS)

	-- Serials 1, 2, 3... so results repeat.
	local function ids()
		local n = 0
		return function()
			n += 1
			return "id" .. n
		end
	end

	local function fresh(capacity)
		local data = M.new()
		if capacity then
			data.extraSlots = capacity - M.BAG_BASE
		end
		return data, ids()
	end

	local function grantOne(data, newId, key, level)
		local result = M.grant(data, key, 1, "test", 0, newId)
		return result.ids[1]
	end

	-- A new inventory is empty and passes its own check.
	t.test("a new inventory is empty and sound", function()
		local data = M.new()
		expect.equal(#data.bag, 0)
		expect.equal(M.capacity(data), M.BAG_BASE)
		expect.equal(#M.check(data), 0)
	end)

	-- Each non-stacking copy gets its own serial and bag slot.
	t.test("every non-stacking copy is its own record", function()
		local data, newId = fresh()
		local result = M.grant(data, "Hat", 3, "test", 0, newId)
		expect.equal(result.placed, 3)
		expect.equal(#data.bag, 3)
		expect.equal(M.countOf(data, "Hat"), 3)
		expect.equal(#M.check(data), 0)
	end)

	-- Stackables top up an existing stack before starting a new one.
	t.test("stackables fill the existing stack first", function()
		local data, newId = fresh()
		M.grant(data, "Ore", 4, "test", 0, newId)
		M.grant(data, "Ore", 9, "test", 0, newId)
		expect.equal(#data.bag, 2)
		expect.equal(data.items[data.bag[1]].count, 10)
		expect.equal(data.items[data.bag[2]].count, 3)
	end)

	-- Unknown keys and bad counts are refused and change nothing.
	t.test("grant refuses unknown items and bad counts", function()
		local data, newId = fresh()
		local _, err1 = M.grant(data, "Nope", 1, "test", 0, newId)
		local _, err2 = M.grant(data, "Hat", 0, "test", 0, newId)
		local _, err3 = M.grant(data, "Hat", 1.5, "test", 0, newId)
		expect.equal(err1, "unknown item")
		expect.equal(err2, "bad count")
		expect.equal(err3, "bad count")
		expect.equal(#data.bag, 0)
	end)

	-- roomFor counts stack top-ups plus a full stack per free slot, so a
	-- shop never sells into overflow.
	t.test("roomFor counts stack room and free slots", function()
		local data, newId = fresh(2)
		expect.equal(M.roomFor(data, "Hat"), 2)
		expect.equal(M.roomFor(data, "Ore"), 20)
		M.grant(data, "Ore", 4, "test", 0, newId)
		expect.equal(M.roomFor(data, "Ore"), 16) -- 6 on the stack, 10 in the free slot
		M.grant(data, "Hat", 1, "test", 0, newId)
		expect.equal(M.roomFor(data, "Hat"), 0)
		expect.equal(M.roomFor(data, "Ore"), 6) -- only the stack's top-up
		expect.equal(M.roomFor(data, "Nope"), 0)
		local result = M.grant(data, "Ore", 6, "test", 0, newId)
		expect.equal(result.overflowed, 0) -- exactly what roomFor promised fits
	end)

	-- A quest hand-in: the items handed over can make room for the reward,
	-- several reward items are checked together, and nothing changes.
	t.test("canExchange tries takes then gives on a copy", function()
		local data, newId = fresh(2)
		M.grant(data, "Ore", 10, "test", 0, newId)
		M.grant(data, "Hat", 1, "test", 0, newId) -- the bag is full
		for i = 1, M.OVERFLOW_MOST do
			M.grant(data, "Hat", 1, "o" .. i, 0, newId) -- and so is overflow
		end
		local held = #data.bag + #data.overflow
		expect.falsy(M.canExchange(data, {}, { { key = "Hat", count = 1 } }, "quest"))
		expect.truthy(M.canExchange(data, { { key = "Ore", count = 10 } }, { { key = "Hat", count = 1 } }, "quest"))
		expect.falsy(M.canExchange(data, { { key = "Ore", count = 10 } }, { { key = "Hat", count = 1 }, { key = "Boots", count = 1 } }, "quest"))
		expect.falsy(M.canExchange(data, { { key = "Ore", count = 11 } }, {}, "quest"))
		expect.equal(#data.bag + #data.overflow, held)
		expect.equal(M.countOf(data, "Ore"), 10)
	end)

	-- A full bag sends the rest to overflow instead of losing it.
	t.test("a full bag overflows instead of losing items", function()
		local data, newId = fresh(2)
		local result = M.grant(data, "Hat", 5, "test", 0, newId)
		expect.equal(result.placed, 2)
		expect.equal(result.overflowed, 3)
		expect.equal(#data.overflow, 3)
		expect.equal(M.free(data), 0)
	end)

	-- Overflow moves in once room opens, and tops up stacks.
	t.test("drain moves overflow in when there is room", function()
		local data, newId = fresh(1)
		M.grant(data, "Hat", 1, "test", 0, newId)
		M.grant(data, "Boots", 1, "test", 0, newId)
		expect.equal(#data.overflow, 1)
		M.remove(data, data.bag[1])
		local moved = M.drain(data, newId)
		expect.equal(moved, 1)
		expect.equal(#data.overflow, 0)
		expect.equal(data.items[data.bag[1]].key, "Boots")
		expect.equal(#M.check(data), 0)
	end)

	-- Overflow keeps the serial it was given, so the item's history holds.
	t.test("an overflowed item keeps its serial when it moves in", function()
		local data, newId = fresh(1)
		M.grant(data, "Hat", 1, "test", 0, newId)
		M.grant(data, "Boots", 1, "test", 0, newId)
		local waitingId = data.overflow[1].id
		M.remove(data, data.bag[1])
		M.drain(data, newId)
		expect.equal(data.bag[1], waitingId)
	end)

	-- Wearing moves the item from the bag to its slot.
	t.test("equip moves a bag item into its slot", function()
		local data, newId = fresh()
		local id = grantOne(data, newId, "Hat")
		local ok = M.equip(data, id, 1)
		expect.truthy(ok)
		expect.equal(data.equipped.Hat, id)
		expect.equal(#data.bag, 0)
		expect.equal(#M.check(data), 0)
	end)

	-- Wearing over something swaps the old one into the new one's bag place.
	t.test("equip swaps the old item into the bag spot", function()
		local data, newId = fresh(2)
		local first = grantOne(data, newId, "Hat")
		M.equip(data, first, 1)
		local boots = grantOne(data, newId, "Boots")
		local second = grantOne(data, newId, "Hat")
		local ok = M.equip(data, second, 1)
		expect.truthy(ok)
		expect.equal(data.equipped.Hat, second)
		expect.deepEqual(data.bag, { boots, first })
	end)

	-- Equipping works even with a full bag, because it is a swap.
	t.test("equip works with a full bag", function()
		local data, newId = fresh(1)
		local first = grantOne(data, newId, "Hat")
		M.equip(data, first, 1)
		local second = grantOne(data, newId, "Hat")
		expect.equal(M.free(data), 0)
		expect.truthy(M.equip(data, second, 1))
	end)

	-- Item level and slot level both gate wearing.
	t.test("equip checks the item's and the slot's level", function()
		local data, newId = fresh()
		local big = grantOne(data, newId, "BigHat")
		local rifle = grantOne(data, newId, "Rifle")
		local _, err1 = M.equip(data, big, 9)
		local _, err2 = M.equip(data, rifle, 14)
		expect.equal(err1, "level")
		expect.equal(err2, "level")
		expect.truthy(M.equip(data, big, 10))
		expect.truthy(M.equip(data, rifle, 15))
	end)

	-- Materials have no slot and can't be worn.
	t.test("equip refuses things with no slot", function()
		local data, newId = fresh()
		local ore = grantOne(data, newId, "Ore")
		local ok, err = M.equip(data, ore, 99)
		expect.falsy(ok)
		expect.equal(err, "wrong slot")
		expect.equal(#data.bag, 1)
	end)

	-- Cosmetics go on as the look, leaving the gear (and its stats) in place.
	t.test("a cosmetic is worn as the look over the gear", function()
		local data, newId = fresh()
		local hat = grantOne(data, newId, "Hat")
		M.equip(data, hat, 1)
		local stetson = grantOne(data, newId, "Stetson")
		expect.truthy(M.equip(data, stetson, 1))
		expect.equal(data.equipped.Hat, hat)
		expect.equal(data.looks.Hat, stetson)
		expect.equal(M.stats(data).maxHealth, 5)
	end)

	-- A cosmetic can't go in a slot that takes no looks.
	t.test("a cosmetic can't be worn where looks aren't allowed", function()
		local data, newId = fresh()
		local ring = grantOne(data, newId, "Ring")
		local ok, err = M.equip(data, ring, 1)
		expect.falsy(ok)
		expect.equal(err, "wrong slot")
	end)

	-- Taking off needs a free bag slot and puts the item at the end.
	t.test("unequip needs room and goes to the end of the bag", function()
		local data, newId = fresh(1)
		local hat = grantOne(data, newId, "Hat")
		M.equip(data, hat, 1)
		grantOne(data, newId, "Boots")
		local ok, err = M.unequip(data, "Hat")
		expect.falsy(ok)
		expect.equal(err, "bag full")
		expect.equal(data.equipped.Hat, hat)
		data.extraSlots += 1
		expect.truthy(M.unequip(data, "Hat"))
		expect.equal(data.bag[#data.bag], hat)
	end)

	-- Stats add up the worn gear only.
	t.test("stats sum worn gear and ignore the bag", function()
		local data, newId = fresh()
		M.equip(data, grantOne(data, newId, "BigHat"), 10)
		M.equip(data, grantOne(data, newId, "Boots"), 1)
		grantOne(data, newId, "Hat") -- in the bag: doesn't count
		local stats = M.stats(data)
		expect.equal(stats.maxHealth, 30)
		expect.equal(stats.armor, 6)
	end)

	-- Removing part of a stack leaves the rest; all of it removes the record.
	t.test("remove takes part of a stack or all of it", function()
		local data, newId = fresh()
		local ore = grantOne(data, newId, "Ore")
		M.grant(data, "Ore", 5, "test", 0, newId)
		M.remove(data, ore, 2)
		expect.equal(data.items[ore].count, 4)
		M.remove(data, ore)
		expect.equal(data.items[ore], nil)
		expect.equal(#data.bag, 0)
	end)

	-- Removing more than there is is refused and changes nothing.
	t.test("remove refuses more than the stack holds", function()
		local data, newId = fresh()
		local ore = grantOne(data, newId, "Ore")
		local taken, err = M.remove(data, ore, 2)
		expect.equal(taken, nil)
		expect.equal(err, "bad count")
		expect.equal(data.items[ore].count, 1)
	end)

	-- takeKey is all or nothing and never touches worn items.
	t.test("takeKey is all or nothing and skips worn items", function()
		local data, newId = fresh()
		M.grant(data, "Ore", 12, "test", 0, newId)
		local ok1, err1 = M.takeKey(data, "Ore", 13)
		expect.falsy(ok1)
		expect.equal(err1, "not enough")
		expect.equal(M.countOf(data, "Ore"), 12)
		expect.truthy(M.takeKey(data, "Ore", 11))
		expect.equal(M.countOf(data, "Ore"), 1)

		local hat = grantOne(data, newId, "Hat")
		M.equip(data, hat, 1)
		local ok2 = M.takeKey(data, "Hat", 1)
		expect.falsy(ok2)
		expect.equal(data.equipped.Hat, hat)
	end)

	-- Detach and attach move a record between players with its serial.
	t.test("detach and attach keep the serial", function()
		local a, newA = fresh()
		local b = fresh()
		local hat = grantOne(a, newA, "Hat")
		local record = M.detach(a, hat)
		expect.equal(record.id, hat)
		expect.equal(#a.bag, 0)
		expect.truthy(M.attach(b, record))
		expect.equal(b.bag[1], hat)
		expect.equal(#M.check(a) + #M.check(b), 0)
	end)

	-- Worn items can't be detached; attach refuses a serial already owned.
	t.test("detach refuses worn items and attach refuses duplicates", function()
		local data, newId = fresh()
		local hat = grantOne(data, newId, "Hat")
		M.equip(data, hat, 1)
		local record, err = M.detach(data, hat)
		expect.equal(record, nil)
		expect.equal(err, "not in bag")
		local ok, err2 = M.attach(data, { id = hat, key = "Hat", count = 1, got = 0, from = "x" })
		expect.falsy(ok)
		expect.equal(err2, "already owned")
	end)

	-- Sort puts guns, then gear (rarest first), then cosmetics, then materials.
	t.test("sort orders by kind, then rarity", function()
		local data, newId = fresh()
		local ore = grantOne(data, newId, "Ore")
		local hat = grantOne(data, newId, "Hat")
		local boots = grantOne(data, newId, "Boots")
		local stetson = grantOne(data, newId, "Stetson")
		local rifle = grantOne(data, newId, "Rifle")
		M.sort(data)
		expect.deepEqual(data.bag, { rifle, boots, hat, stetson, ore })
	end)

	-- Move clamps the index into the bag.
	t.test("move reorders and clamps the index", function()
		local data, newId = fresh()
		local a = grantOne(data, newId, "Hat")
		local b = grantOne(data, newId, "Boots")
		M.move(data, a, 99)
		expect.deepEqual(data.bag, { b, a })
		M.move(data, a, -5)
		expect.deepEqual(data.bag, { a, b })
	end)

	-- Repair of a missing save starts a new inventory.
	t.test("repair turns nil into a new inventory", function()
		local data, fixes = M.repair(nil, ids())
		expect.equal(#data.bag, 0)
		expect.truthy(#fixes > 0)
		expect.equal(#M.check(data), 0)
	end)

	-- Repair keeps every owned record while fixing places.
	t.test("repair fixes places without losing items", function()
		local raw = {
			items = {
				a = { key = "Hat", count = 1, got = 0, from = "x" },
				b = { key = "Boots", count = 1, got = 0, from = "x" },
				c = { key = "Ore", count = 3, got = 0, from = "x" },
				d = { key = "Stetson", count = 1, got = 0, from = "x" },
			},
			bag = { "a", "a", "ghost" }, -- a twice, a serial with no record
			equipped = { Boots = "a", Hat = "d" }, -- a hat in the boots slot, a cosmetic as gear
			looks = {},
			overflow = {},
			extraSlots = 0,
			starterGiven = true,
		}
		local data = M.repair(raw, ids())
		expect.equal(#M.check(data), 0)
		for _, id in { "a", "b", "c", "d" } do
			expect.truthy(data.items[id])
		end
		expect.equal(data.equipped.Boots, nil)
		expect.equal(data.equipped.Hat, nil)
		expect.equal(#data.bag, 4)
	end)

	-- An oversized stack spills into overflow; nothing is thrown away.
	t.test("repair spills an oversized stack into overflow", function()
		local raw = M.new()
		raw.items.s = { key = "Ore", count = 25, got = 0, from = "x" }
		raw.bag = { "s" }
		local data = M.repair(raw, ids())
		local total = data.items.s.count
		for _, loose in data.overflow do
			total += loose.count
		end
		expect.equal(data.items.s.count, 10)
		expect.equal(total, 25)
	end)

	-- Items whose key left the catalog stay owned (in the bag), unwearable.
	t.test("repair keeps items the catalog no longer has", function()
		local raw = M.new()
		raw.items.z = { key = "Removed", count = 1, got = 0, from = "x" }
		raw.equipped.Hat = "z"
		local data = M.repair(raw, ids())
		expect.equal(data.equipped.Hat, nil)
		expect.deepEqual(data.bag, { "z" })
		local ok = M.equip(data, "z", 99)
		expect.falsy(ok)
	end)

	-- Bad field types are reset rather than crashing.
	t.test("repair resets fields of the wrong type", function()
		local data = M.repair({ items = "oops", bag = 5, extraSlots = 9999 }, ids())
		expect.equal(type(data.items), "table")
		expect.equal(type(data.bag), "table")
		expect.equal(M.capacity(data), M.BAG_MOST)
		expect.equal(#M.check(data), 0)
	end)

	-- The snapshot has what the client needs and no save-only fields.
	t.test("snapshot carries capacity, overflow and stats", function()
		local data, newId = fresh(1)
		M.equip(data, grantOne(data, newId, "Boots"), 1)
		M.grant(data, "Ore", 15, "test", 0, newId)
		local snap = M.snapshot(data)
		expect.equal(snap.capacity, 1)
		expect.equal(snap.overflow, 5)
		expect.equal(snap.stats.armor, 4)
		expect.equal(snap.items[snap.bag[1]].count, 10)
		expect.equal(snap.items[snap.bag[1]].got, nil)
	end)

	-- Overflow stays short: same-source stacks top up, and it has a cap.
	t.test("a full bag tops up a waiting stack from the same source", function()
		local data, newId = fresh(1)
		M.grant(data, "Hat", 1, "test", 0, newId) -- the bag is full
		for _ = 1, 4 do
			M.grant(data, "Ore", 2, "loot", 0, newId)
		end
		expect.equal(#data.overflow, 1)
		expect.equal(data.overflow[1].count, 8)
		M.grant(data, "Ore", 5, "loot", 0, newId) -- 2 fill that stack, 3 start the next
		expect.equal(#data.overflow, 2)
		expect.equal(data.overflow[1].count, 10)
		expect.equal(data.overflow[2].count, 3)
		local mined = M.grant(data, "Ore", 1, "mining", 0, newId) -- another source keeps its own entry
		expect.equal(#data.overflow, 3)
		expect.equal(#mined.overflowIds, 1)
	end)

	t.test("a grant overflow can't hold is refused whole", function()
		local data, newId = fresh(1)
		M.grant(data, "Hat", 1, "test", 0, newId)
		while #data.overflow < M.OVERFLOW_MOST do
			M.grant(data, "Hat", 1, "test", 0, newId)
		end
		local before = #data.overflow
		local result, err = M.grant(data, "Hat", 1, "test", 0, newId)
		expect.equal(result, nil)
		expect.equal(err, "overflow full")
		expect.equal(#data.overflow, before)
	end)
end
