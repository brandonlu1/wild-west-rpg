-- Tests for ReplicatedStorage.Shared.Inventory.Model, against its own test
-- catalog (so the placeholder items in Tables.Items can change freely).
-- Covers granting and stacking, the full bag and overflow, wearing and
-- swapping, level gates, removing, trades' detach/attach, sorting, stats,
-- and repairing broken saves without losing anything.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Model = require(ReplicatedStorage.Shared.Inventory.Model)
	local Storage = require(ReplicatedStorage.Shared.Tables.Storage)
	local expect = t.expect

	local CATALOG = {
		Hat = { name = "Hat", kind = "Gear", slot = "Hat", rarity = "Common", stats = { maxHealth = 5 } },
		BigHat = { name = "Big Hat", kind = "Gear", slot = "Hat", rarity = "Epic", level = 10, stats = { maxHealth = 30, armor = 2 } },
		Boots = { name = "Boots", kind = "Gear", slot = "Boots", rarity = "Rare", stats = { armor = 4 } },
		Stetson = { name = "Stetson", kind = "Cosmetic", slot = "Hat", rarity = "Rare" },
		Ring = { name = "Ring", kind = "Cosmetic", slot = "Charm", rarity = "Common" },
		Rifle = { name = "Rifle", kind = "Gun", slot = "LongGun", rarity = "Common" },
		Ore = { name = "Ore", kind = "Material", rarity = "Common", stack = 10 },
		Pouch = { name = "Pouch", kind = "Gear", slot = "Bag", rarity = "Common", space = 2 },
		Pack = { name = "Pack", kind = "Gear", slot = "Bag", rarity = "Rare", space = 5 },
		Tonic = { name = "Tonic", kind = "Tool", slot = "Tool", rarity = "Common", stack = 3 },
		Pick = { name = "Pick", kind = "Tool", slot = "Tool", rarity = "Common" },
	}
	local SLOTS = {
		order = { "Hat", "Boots", "Bag", "Charm", "LongGun", "Tool" },
		info = {
			Hat = { label = "Hat", group = "gear", look = true, level = 1 },
			Boots = { label = "Boots", group = "gear", look = true, level = 1 },
			Bag = { label = "Bag", group = "gear", look = false, level = 1 },
			Charm = { label = "Charm", group = "gear", look = false, level = 1 },
			LongGun = { label = "Long gun", group = "weapon", look = false, level = 15 },
			Tool = { label = "Tool", group = "tool", look = false, level = 1 },
		},
	}
	local M = Model.make(CATALOG, SLOTS, Storage)

	-- Serials 1, 2, 3... so results repeat.
	local function ids()
		local n = 0
		return function()
			n += 1
			return "id" .. n
		end
	end

	-- The same rules with a bare bag of `capacity` slots.
	local function modelWithBag(capacity)
		local limits = table.clone(Storage)
		limits.BAG_BASE = capacity
		return Model.make(CATALOG, SLOTS, limits)
	end

	-- A new inventory and its serials; with `capacity`, under modelWithBag
	-- (the third result: use it as M).
	local function fresh(capacity)
		local model = if capacity then modelWithBag(capacity) else M
		return model.new(), ids(), model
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
		local data, newId, M = fresh(2)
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
		local data, newId, M = fresh(2)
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
		local data, newId, M = fresh(2)
		local result = M.grant(data, "Hat", 5, "test", 0, newId)
		expect.equal(result.placed, 2)
		expect.equal(result.overflowed, 3)
		expect.equal(#data.overflow, 3)
		expect.equal(M.free(data), 0)
	end)

	-- Overflow moves in once room opens, and tops up stacks.
	t.test("drain moves overflow in when there is room", function()
		local data, newId, M = fresh(1)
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
		local data, newId, M = fresh(1)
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
		local data, newId, M = fresh(2)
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
		local data, newId, M = fresh(1)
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
		local data, newId, M = fresh(1)
		local hat = grantOne(data, newId, "Hat")
		M.equip(data, hat, 1)
		local boots = grantOne(data, newId, "Boots")
		local ok, err = M.unequip(data, "Hat")
		expect.falsy(ok)
		expect.equal(err, "bag full")
		expect.equal(data.equipped.Hat, hat)
		M.remove(data, boots)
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

	-- Receive (trades) never turns a record away for a full bag: it waits in
	-- overflow under its own serial, and a serial held anywhere is refused.
	t.test("receive fills the bag, then overflow, serial kept", function()
		local giver, newId = fresh()
		local taker, takerId, model = fresh(1)
		local hat = grantOne(giver, newId, "Hat")
		local boots = grantOne(giver, newId, "Boots")
		expect.equal(model.roomForRecords(taker), 1 + model.OVERFLOW_MOST)
		expect.equal(model.receive(taker, M.detach(giver, hat)), "bag")
		expect.equal(model.receive(taker, M.detach(giver, boots)), "overflow")
		expect.equal(taker.bag[1], hat)
		expect.equal(taker.overflow[1].id, boots)
		expect.equal(model.roomForRecords(taker), model.OVERFLOW_MOST - 1)
		expect.equal(#model.check(taker), 0)
		local again, err = model.receive(taker, { id = boots, key = "Boots", count = 1, got = 0, from = "x" })
		expect.equal(again, nil)
		expect.equal(err, "already owned")
		local _, err2 = model.receive(taker, { id = hat, key = "Hat", count = 1, got = 0, from = "x" })
		expect.equal(err2, "already owned")
		local _, err3 = model.receive(taker, { id = "new", key = "Nope", count = 1, got = 0, from = "x" })
		expect.equal(err3, "unknown item")
		expect.equal(takerId(), "id1") -- receive hands out no serials of its own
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
		local data = M.repair({ items = "oops", bag = 5, extraSlots = 9999, vaultExpansions = 0 / 0 }, ids())
		expect.equal(type(data.items), "table")
		expect.equal(type(data.bag), "table")
		expect.equal(M.capacity(data), M.BAG_BASE) -- the old extraSlots field gives nothing now
		expect.equal((data :: any).extraSlots, nil)
		expect.equal(data.vaultExpansions, 0)
		expect.equal(#M.check(data), 0)
	end)

	-- The snapshot has what the client needs and no save-only fields.
	t.test("snapshot carries capacity, overflow and stats", function()
		local data, newId, M = fresh(1)
		M.equip(data, grantOne(data, newId, "Boots"), 1)
		M.grant(data, "Ore", 15, "test", 0, newId)
		local snap = M.snapshot(data, false)
		expect.equal(snap.capacity, 1)
		expect.equal(snap.overflow, 5)
		expect.equal(snap.stats.armor, 4)
		expect.equal(snap.items[snap.bag[1]].count, 10)
		expect.equal(snap.items[snap.bag[1]].got, nil)
	end)

	-- Overflow stays short: same-source stacks top up, and it has a cap.
	t.test("a full bag tops up a waiting stack from the same source", function()
		local data, newId, M = fresh(1)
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
		local data, newId, M = fresh(1)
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

	-- Bag space (user, 2026-12-06): the worn bag adds its space; clothes add none.
	t.test("the worn bag adds its space to the bag", function()
		local data, newId, M = fresh(2)
		local hat = grantOne(data, newId, "Hat")
		M.equip(data, hat, 1)
		expect.equal(M.capacity(data), 2)
		local pack = grantOne(data, newId, "Pack")
		expect.truthy(M.equip(data, pack, 1))
		expect.equal(M.capacity(data), 7)
		expect.equal(#M.check(data), 0)
	end)

	-- Taking off a bag never deletes: what no longer fits waits in overflow,
	-- serials kept, and moves back in once there is room again.
	t.test("taking off a bag spills to overflow and comes back whole", function()
		local data, newId, M = fresh(2)
		local pack = grantOne(data, newId, "Pack")
		M.equip(data, pack, 1)
		local held = {}
		for _ = 1, 6 do
			table.insert(held, grantOne(data, newId, "Hat"))
		end
		expect.truthy(M.unequip(data, "Bag"))
		expect.equal(M.capacity(data), 2)
		expect.equal(#data.bag, 2)
		expect.equal(data.bag[2], pack) -- the bag itself stays in hand
		expect.equal(#data.overflow, 5)
		expect.equal(data.overflow[1].id, held[6]) -- the last ones go first
		expect.equal(#M.check(data), 0)
		expect.truthy(M.equip(data, pack, 1))
		M.drain(data, newId)
		expect.equal(#data.overflow, 0)
		for _, id in held do
			expect.truthy(table.find(data.bag, id))
		end
	end)

	t.test("a smaller bag spills; a swap overflow can't hold is refused whole", function()
		local data, newId, M = fresh(1)
		local pack = grantOne(data, newId, "Pack")
		M.equip(data, pack, 1)
		local pouch = grantOne(data, newId, "Pouch")
		for _ = 1, 5 do
			grantOne(data, newId, "Hat")
		end
		expect.truthy(M.equip(data, pouch, 1)) -- 6 in a bag of 3: 3 wait
		expect.equal(M.capacity(data), 3)
		expect.equal(#data.bag, 3)
		expect.equal(#data.overflow, 3)

		local full, fullId, F = fresh(1)
		local big = grantOne(full, fullId, "Pack")
		F.equip(full, big, 1)
		local small = grantOne(full, fullId, "Pouch")
		for _ = 1, 5 do
			grantOne(full, fullId, "Hat") -- the bag is full
		end
		for i = 1, F.OVERFLOW_MOST do
			F.grant(full, "Ore", 10, "o" .. i, 0, fullId) -- and so is overflow
		end
		local before = { bag = table.clone(full.bag), overflow = #full.overflow, bagItem = full.equipped.Bag }
		local ok, err = F.equip(full, small, 1)
		expect.falsy(ok)
		expect.equal(err, "overflow full")
		expect.deepEqual(full.bag, before.bag)
		expect.equal(#full.overflow, before.overflow)
		expect.equal(full.equipped.Bag, before.bagItem)
	end)

	-- The lock: free, and a locked item can't leave or be used up.
	t.test("a locked item can't be given away or used up", function()
		local data, newId = fresh()
		local hat = grantOne(data, newId, "Hat")
		local ore = M.grant(data, "Ore", 4, "test", 0, newId).ids[1]
		expect.truthy(M.setLocked(data, hat, true))
		expect.truthy(M.setLocked(data, ore, true))
		local gone, err = M.detach(data, hat)
		expect.equal(gone, nil)
		expect.equal(err, "locked")
		expect.equal(select(2, M.canGiveAway(data, hat)), "locked")
		expect.equal(M.bagCount(data, "Ore"), 0)
		expect.equal(select(2, M.takeKey(data, "Ore", 1)), "not enough")
		-- New ore starts its own stack: loot never locks itself.
		local result = M.grant(data, "Ore", 3, "test", 0, newId)
		expect.falsy(table.find(result.ids, ore))
		expect.equal(data.items[ore].count, 4)
		expect.equal(M.bagCount(data, "Ore"), 3)
		expect.equal(M.roomFor(data, "Ore"), M.free(data) * 10 + 7)
		expect.truthy(M.setLocked(data, hat, false))
		expect.truthy(M.canGiveAway(data, hat))
		expect.equal(select(2, M.setLocked(data, "ghost", true)), "not found")
	end)

	t.test("a lock survives wearing and a spill, and goes with the item", function()
		local data, newId, M = fresh(1)
		local pack = grantOne(data, newId, "Pack")
		M.equip(data, pack, 1)
		local ore = M.grant(data, "Ore", 4, "test", 0, newId).ids[1]
		for _ = 1, 4 do
			grantOne(data, newId, "Hat")
		end
		local hat = data.bag[#data.bag]
		M.setLocked(data, hat, true)
		M.setLocked(data, ore, true)
		M.equip(data, hat, 1)
		expect.truthy(data.locked[hat]) -- worn, still locked
		M.unequip(data, "Hat")
		expect.truthy(data.locked[hat])
		-- Off with the bag: the locked ore spills, and comes back whole, still locked.
		M.unequip(data, "Bag")
		M.grant(data, "Ore", 9, "test", 0, newId) -- unlocked ore waiting too
		M.equip(data, pack, 1)
		M.drain(data, newId)
		expect.equal(data.items[ore].count, 4)
		expect.truthy(data.locked[ore])
		expect.equal(#M.check(data), 0)
		M.remove(data, hat)
		expect.equal(data.locked[hat], nil)
	end)

	-- The vault: Robux opens it; items always come back out.
	t.test("the vault opens with the pass and holds locked storage", function()
		local data, newId = fresh()
		local hat = grantOne(data, newId, "Hat")
		expect.equal(M.vaultCapacity(data, false), 0)
		expect.equal(select(2, M.toVault(data, hat, false)), "vault locked")
		expect.equal(M.vaultCapacity(data, true), Storage.VAULT_BASE)
		expect.truthy(M.toVault(data, hat, true))
		expect.equal(M.where(data, hat), "vault")
		expect.equal(select(2, M.detach(data, hat)), "not in bag")
		expect.equal(select(2, M.equip(data, hat, 99)), "not in bag")
		expect.equal(M.countOf(data, "Hat"), 1)
		expect.equal(M.bagCount(data, "Hat"), 0)
		expect.equal(#M.check(data), 0)
		-- Pass gone: nothing goes in, but it all comes out.
		expect.truthy(M.fromVault(data, hat))
		expect.equal(select(2, M.fromVault(data, hat)), "not in vault")
	end)

	t.test("the vault fills, expands up to its most, and needs bag room to empty", function()
		local data, newId, M = fresh(1)
		for _ = 1, Storage.VAULT_BASE do
			local hat = grantOne(data, newId, "Hat")
			expect.truthy(M.toVault(data, hat, true))
		end
		local extra = grantOne(data, newId, "Hat")
		expect.equal(select(2, M.toVault(data, extra, true)), "vault full")
		expect.equal(select(2, M.fromVault(data, data.vault[1])), "bag full")
		expect.equal(M.vaultExpansionsLeft(data), Storage.VAULT_STEPS_MOST)
		for _ = 1, Storage.VAULT_STEPS_MOST do
			expect.truthy(M.expandVault(data))
		end
		expect.equal(M.vaultExpansionsLeft(data), 0)
		expect.falsy(M.canExpandVault(data))
		expect.equal(select(2, M.expandVault(data)), "maxed")
		expect.equal(M.vaultCapacity(data, true), Storage.VAULT_BASE + Storage.VAULT_STEP * Storage.VAULT_STEPS_MOST)
		expect.truthy(M.toVault(data, extra, true))
	end)

	t.test("repair: the vault, a bag over its space, stray locks", function()
		local raw = M.new()
		raw.items.a = { key = "Hat", count = 1, got = 0, from = "x" }
		raw.items.b = { key = "Boots", count = 1, got = 0, from = "x" }
		raw.bag = { "a" }
		raw.vault = { "a", "b", "ghost" } -- a twice, a serial with no record
		raw.locked = { b = true, gone = true }
		raw.vaultExpansions = 99
		local data = M.repair(raw, ids())
		expect.deepEqual(data.vault, { "b" })
		expect.equal(data.locked.gone, nil)
		expect.truthy(data.locked.b)
		expect.equal(data.vaultExpansions, Storage.VAULT_STEPS_MOST)
		expect.equal(#M.check(data), 0)
	end)

	t.test("check catches a bag over its space; repair spills it", function()
		local data, newId = fresh()
		for _ = 1, 4 do
			grantOne(data, newId, "Hat")
		end
		local S = modelWithBag(2)
		expect.equal(#S.check(data), 1)
		local repaired = S.repair(data, newId)
		expect.equal(#repaired.bag, 2)
		expect.equal(#repaired.overflow, 2)
		expect.equal(#S.check(repaired), 0)
	end)

	t.test("copy shares no table with the data", function()
		local data, newId = fresh()
		local hat = grantOne(data, newId, "Hat")
		M.setLocked(data, hat, true)
		local copy = M.copy(data)
		copy.items[hat].count = 7
		table.insert(copy.bag, "x")
		copy.locked[hat] = nil
		expect.equal(data.items[hat].count, 1)
		expect.equal(#data.bag, 1)
		expect.truthy(data.locked[hat])
	end)

	-- The real tables: only bags have space, every bag has some, and the
	-- biggest bag stays inside the save's bound.
	t.test("real items: space only on bags, every bag has space", function()
		local Items = require(ReplicatedStorage.Shared.Tables.Items)
		local Slots = require(ReplicatedStorage.Shared.Inventory.Slots)
		local most = 0
		for key, def in Items do
			if def.slot == "Bag" then
				expect.equal(def.kind, "Gear")
				expect.truthy(type(def.space) == "number" and def.space >= 1 and def.space == math.floor(def.space), key)
				most = math.max(most, def.space)
			else
				expect.equal(def.space, nil)
			end
		end
		expect.truthy(Slots.info.Bag and table.find(Slots.order, "Bag"))
		expect.truthy(most > 0)
		expect.truthy(Storage.BAG_BASE + most <= Storage.BAG_MOST)
		expect.truthy(Storage.VAULT_BASE > 0 and Storage.VAULT_STEP > 0 and Storage.VAULT_STEPS_MOST >= 1)
	end)

	t.test("a swap that spills nothing works with overflow past its bound", function()
		local data, newId = fresh()
		local hat = grantOne(data, newId, "Hat")
		for i = 1, M.OVERFLOW_MOST + 5 do -- what a repair can leave
			table.insert(data.overflow, { key = "Ore", count = 1, got = 0, from = "r" .. i })
		end
		expect.truthy(M.equip(data, hat, 1))
		expect.truthy(M.unequip(data, "Hat"))
	end)

	t.test("a full worn bag comes off; what doesn't fit waits", function()
		local data, newId, M = fresh(2)
		local pack = grantOne(data, newId, "Pack")
		M.equip(data, pack, 1)
		while M.free(data) > 0 do
			grantOne(data, newId, "Hat")
		end
		expect.truthy(M.unequip(data, "Bag"))
		expect.equal(#data.bag, 2)
		expect.equal(data.bag[2], pack)
		expect.equal(#data.overflow, 6)
		expect.equal(#M.check(data), 0)
		local hat = data.bag[1]
		M.equip(data, hat, 1)
		grantOne(data, newId, "Hat") -- full again
		expect.equal(select(2, M.unequip(data, "Hat")), "bag full") -- no space of its own: still needs a slot
	end)

	t.test("a waiting serial that collides comes back locked, and so does the other", function()
		local data, newId, M = fresh(2)
		local pack = grantOne(data, newId, "Pack")
		M.equip(data, pack, 1)
		for _ = 1, 6 do
			grantOne(data, newId, "Hat")
		end
		local gun = data.bag[#data.bag]
		M.setLocked(data, gun, true)
		M.unequip(data, "Bag") -- the locked hat waits in overflow
		expect.equal(data.overflow[1].id, gun)
		data.items[gun] = { key = "Ore", count = 1, got = 0, from = "x" } -- a clash
		table.insert(data.bag, gun)
		table.remove(data.bag, 1)
		M.equip(data, pack, 1)
		M.drain(data, function()
			return "fresh"
		end)
		expect.truthy(data.items.fresh)
		expect.truthy(data.locked.fresh)
		expect.truthy(data.locked[gun])
	end)

	t.test("discard: only unlocked bag records", function()
		local data, newId = fresh()
		local hat = grantOne(data, newId, "Hat")
		local boots = grantOne(data, newId, "Boots")
		M.equip(data, boots, 1)
		M.setLocked(data, hat, true)
		expect.equal(select(2, M.discard(data, hat)), "locked")
		expect.equal(select(2, M.discard(data, boots)), "not in bag")
		M.setLocked(data, hat, false)
		expect.truthy(M.discard(data, hat))
		expect.equal(data.items[hat], nil)
	end)

	t.test("carried counts the bag and the worn tool, locked too, never the vault", function()
		local data, newId = fresh()
		local pick = grantOne(data, newId, "Pick")
		expect.equal(M.carried(data, "Pick"), 1)
		M.equip(data, pick, 1)
		expect.equal(M.carried(data, "Pick"), 1)
		M.setLocked(data, grantOne(data, newId, "Pick"), true)
		expect.equal(M.carried(data, "Pick"), 2)
		local spare = grantOne(data, newId, "Pick")
		M.setLocked(data, spare, false)
		M.toVault(data, spare, true)
		expect.equal(M.carried(data, "Pick"), 2)
		expect.equal(M.carried(data, "Tonic"), 0)
	end)

	t.test("useWorn uses one from the worn stack, a locked one too", function()
		local data, newId = fresh()
		local stack = M.grant(data, "Tonic", 3, "test", 0, newId).ids[1]
		M.equip(data, stack, 1)
		M.setLocked(data, stack, true)
		local taken = M.useWorn(data, "Tool")
		expect.deepEqual({ taken.id, taken.key, taken.count }, { stack, "Tonic", 1 })
		expect.equal(data.equipped.Tool, stack)
		expect.equal(data.items[stack].count, 2)
	end)

	t.test("useWorn refills the slot from the bag's next stack of the key", function()
		local data, newId = fresh()
		local first = M.grant(data, "Tonic", 1, "test", 0, newId).ids[1]
		M.equip(data, first, 1)
		grantOne(data, newId, "Ore")
		local nextStack = M.grant(data, "Tonic", 2, "test", 0, newId).ids[1]
		local bagBefore = #data.bag
		M.useWorn(data, "Tool")
		expect.equal(data.items[first], nil)
		expect.equal(data.equipped.Tool, nextStack)
		expect.equal(#data.bag, bagBefore - 1)
		expect.equal(table.find(data.bag, nextStack), nil)
		expect.deepEqual(M.check(data), {})
	end)

	t.test("useWorn empties the slot when none are left, and refuses an empty slot", function()
		local data, newId = fresh()
		local only = M.grant(data, "Tonic", 1, "test", 0, newId).ids[1]
		M.equip(data, only, 1)
		expect.truthy(M.useWorn(data, "Tool"))
		expect.equal(data.equipped.Tool, nil)
		expect.equal(select(2, M.useWorn(data, "Tool")), "not found")
		expect.deepEqual(M.check(data), {})
	end)

	t.test("using up a worn bag sends what no longer fits to overflow", function()
		local data, newId, model = fresh(3)
		local pouch = model.grant(data, "Pouch", 1, "test", 0, newId).ids[1]
		model.equip(data, pouch, 1)
		model.grant(data, "Hat", 5, "test", 0, newId)
		expect.equal(#data.bag, 5)
		local last = data.bag[5]
		model.setLocked(data, last, true)
		expect.truthy(model.useWorn(data, "Bag"))
		expect.equal(data.equipped.Bag, nil)
		expect.equal(#data.bag, 3)
		expect.equal(#data.overflow, 2)
		expect.equal(data.overflow[1].id, last)
		expect.truthy(data.locked[last])
		expect.deepEqual(model.check(data), {})
	end)

	t.test("using up a worn bag is refused whole when overflow can't take the spill", function()
		local data, newId, model = fresh(3)
		local pouch = model.grant(data, "Pouch", 1, "test", 0, newId).ids[1]
		model.equip(data, pouch, 1)
		model.grant(data, "Hat", 5 + model.OVERFLOW_MOST - 1, "test", 0, newId)
		local before = model.copy(data)
		local taken, err = model.useWorn(data, "Bag")
		expect.equal(taken, nil)
		expect.equal(err, "overflow full")
		expect.deepEqual(data, before)
	end)

	t.test("using up a worn bag refills from a spare, keeping the space", function()
		local data, newId, model = fresh(3)
		local worn = model.grant(data, "Pouch", 1, "test", 0, newId).ids[1]
		model.equip(data, worn, 1)
		local spare = model.grant(data, "Pouch", 1, "test", 0, newId).ids[1]
		model.grant(data, "Hat", 4, "test", 0, newId)
		expect.truthy(model.useWorn(data, "Bag"))
		expect.equal(data.equipped.Bag, spare)
		expect.equal(#data.bag, 4)
		expect.equal(#data.overflow, 0)
		expect.deepEqual(model.check(data), {})
	end)

	t.test("giveBack restores what takeKey took, sources and serials kept", function()
		local data, newId = fresh()
		local found = M.grant(data, "Ore", 10, "loot:test", 1, newId).ids[1]
		local bought = M.grant(data, "Ore", 4, "shop:test", 2, newId).ids[1]
		local before = M.copy(data)
		local ok, _, taken = M.takeKey(data, "Ore", 9) -- all of the bought stack, part of the found one
		expect.truthy(ok)
		expect.equal(data.items[bought], nil)
		M.giveBack(data, taken, newId)
		expect.deepEqual(data.items, before.items)
		expect.equal(#data.bag, 2)
		expect.equal(data.items[found].from, "loot:test")
		expect.deepEqual(M.check(data), {})
	end)

	t.test("giveBack loses nothing when overflow has since filled the room", function()
		local data, newId, model = fresh(1)
		local stack = model.grant(data, "Ore", 10, "shop:test", 1, newId).ids[1]
		model.grant(data, "Ore", 8, "loot:test", 2, newId) -- waits in overflow
		local ok, _, taken = model.takeKey(data, "Ore", 6)
		expect.truthy(ok)
		model.drain(data, newId) -- as the server does after a take: tops the stack back to 10
		local landed = model.giveBack(data, taken, newId)
		-- The stack is full again, so the copies land under a new serial: the one reported.
		expect.equal(#landed, 1)
		expect.equal(landed[1].id, data.overflow[#data.overflow].id)
		expect.equal(landed[1].count, 6)
		expect.equal(model.countOf(data, "Ore"), 10)
		local waiting = 0
		for _, loose in data.overflow do
			waiting += loose.count
			expect.truthy(loose.id ~= stack)
		end
		expect.equal(waiting, 8) -- 18 before and after: 10 in the bag, the rest waiting
		expect.equal(data.overflow[#data.overflow].from, "shop:test")
		expect.deepEqual(model.check(data), {})
	end)
end
